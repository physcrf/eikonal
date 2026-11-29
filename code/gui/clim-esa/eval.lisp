;;; EVAL.LISP --- structured eval entry (EP1 A0).
;;;
;;; One request type and one result type for human eval, agent tools, pages and
;;; config.  A0 implements the live/worker path and the result protocol; child
;;; image dispatch lands in RP1 A1.  The important part for the agent is that
;;; the result is a value (condition, restarts, output, image identity), not a
;;; prose string that has to be parsed again.
;;;
;;; Thread rule: only the frame thread may touch buffers, CLIM sheets or panes.
;;; `:worker` is for pure Lisp; `:frame` goes through EDITOR-CALL-ON-FRAME.
;;; `:child` is reserved for A1 and answers a failed result, not a silent
;;; fallback to the live image.
(cl:in-package #:eikonal.editor.base)

(defvar *eval-log-hook* nil
  "Function (RESULT FORM-TEXT) called after EVAL-STRING/EVAL-BATCH.

EVAL-LOG.LISP installs the append-only shared log; NIL means logging is off.")

(defvar *eval-approval* :none
  "The approval kind of the eval currently being logged.

PLATFORM-LISP-EVAL / PLATFORM-LISP-EVAL-BATCH bind this around EVAL-STRING /
EVAL-BATCH, so an entry can say whether the form ran after a per-call approval
(:ASK) or under a session grant (:SESSION).  A human REPL form leaves :NONE.
Declared here, before those callers compile, so the binding is dynamic.")

;;; ---------------------------------------------------------------------------
;;; Conditions and values
;;; ---------------------------------------------------------------------------

(define-condition eval-error (base:eikonal.error)
  ((text :initarg :text :initform nil :reader eval-error-text))
  (:documentation "Base condition for the eval protocol."))

(define-condition incomplete-form (eval-error)
  ()
  (:report
   (lambda (condition stream)
     (format stream "Incomplete form~@[ in ~s~]" (eval-error-text condition))))
  (:documentation "A reader stopped before the form was complete."))

(define-condition eval-read-error (eval-error)
  ((position :initarg :position :initform nil :reader eval-read-error-position))
  (:report
   (lambda (condition stream)
     (format stream "Trailing or unreadable content~@[ at ~a~]"
             (eval-read-error-position condition))))
  (:documentation "The string held more than one form, or trailing junk."))

(define-condition eval-child-not-implemented (eval-error)
  ()
  (:report (lambda (condition stream)
             (declare (ignore condition))
             (format stream "Child-image eval is not implemented yet (RP1 A1).")))
  (:documentation "A0 answers this instead of silently evaluating in the live image."))

(define-condition eval-timeout (eval-error)
  ()
  (:report (lambda (condition stream)
             (declare (ignore condition))
             (format stream "Eval timed out in the child image.")))
  (:documentation "The child process exceeded the request timeout."))

(define-condition eval-child-error (eval-error)
  ((message :initarg :message :initform "child failed" :reader eval-child-error-message))
  (:report (lambda (condition stream)
             (format stream "Child eval failed: ~a" (eval-child-error-message condition))))
  (:documentation "The child process exited or produced no response."))

(define-condition eval-denied (eval-error)
  ((reason :initarg :reason :initform "denied" :reader eval-denied-reason))
  (:report (lambda (condition stream)
             (format stream "Eval denied: ~a" (eval-denied-reason condition))))
  (:documentation "Approval or policy refused the request."))

(define-condition eval-frame-error (eval-error)
  ((reason :initarg :reason :initform "frame eval failed"
           :reader eval-frame-error-reason)
   (cause :initarg :cause :initform nil :reader eval-frame-error-cause))
  (:report (lambda (condition stream)
             (format stream "Frame eval failed: ~a"
                     (eval-frame-error-reason condition))))
  (:documentation "The frame handoff itself failed (timeout, busy, no process).

CAUSE keeps the original condition so the wire result can say what really
happened instead of flattening it to one string."))

(defstruct (eval-request
             (:constructor make-eval-request
                 (&key form source caller package readtable buffer mode thread
                       policy timeout approval restart generation source-hash
                       save-first)))
  (form nil)
  (source :tool)
  (caller :human)
  (package *package*)
  (readtable *readtable*)
  (buffer nil)
  (mode nil)
  (thread nil)
  (policy :live)
  (timeout 5)
  (approval :none)
  (restart nil)
  (generation nil)
  (source-hash nil)
  (save-first nil))

(defstruct (eval-result
             (:constructor %make-eval-result
                 (&key (status :ok) values printed output condition restarts
                       backtrace warnings image duration source form batch)))
  (status :ok)
  (values nil)
  (printed "")
  (output "")
  (condition nil)
  (restarts nil)
  (backtrace nil)
  (warnings nil)
  (image nil)
  (duration 0)
  (source :tool)
  (form nil)
  (batch nil))

(defmethod print-object ((result eval-result) stream)
  (print-unreadable-object (result stream :type t)
    (format stream "~a~@[ ~a~] ~dms"
            (eval-result-status result)
            (and (eval-result-condition result)
                 (type-of (eval-result-condition result)))
            (eval-result-duration result))))

;;; ---------------------------------------------------------------------------
;;; Small helpers
;;; ---------------------------------------------------------------------------

(defun %eval-now-ms ()
  (round (* 1000 (/ (get-internal-real-time) internal-time-units-per-second))))

(defun %eval-image ()
  "The image identity an agent needs: generation plus the profile it is looking at."
  (let* ((generation (base:with-optional-value (platform-image-generation)))
         (loads (getf generation :loads)))
    (list :generation (or (getf generation :generation) 0)
          :core-id nil
          :source-hash nil
          :stale nil
          :profile :live
          :loaded-systems (loop for load in loads
                                for name = (getf load :name)
                                when name collect name))))

(defun %eval-printed (values)
  (if (null values)
      ""
      (format nil "~{~a~^~%~}"
              (mapcar (lambda (value)
                        (platform-runtime-print value 1000))
                      values))))

(defun %eval-restarts (condition)
  "Capture restart names while the condition is still active."
  (let ((seen '())
        (result '()))
    (dolist (restart (base:with-optional-value (compute-restarts condition)))
      (let* ((raw (base:with-optional-value (restart-name restart)))
             (name (and raw (if (keywordp raw)
                                raw
                                (intern (symbol-name raw) :keyword)))))
        (when (and name (not (member name seen :test #'eq)))
          (push name seen)
          (push (list :name name
                      :label (string-capitalize (symbol-name name))
                      :description (princ-to-string restart))
                result))))
    (nreverse result)))

(defun %eval-condition-code (condition)
  (cond
    ((typep condition 'incomplete-form) "INCOMPLETE_FORM")
    ((typep condition 'eval-read-error) "EVAL_READ_ERROR")
    ((typep condition 'eval-child-not-implemented) "CHILD_EVAL_NOT_IMPLEMENTED")
    ((typep condition 'eval-timeout) "EVAL_TIMEOUT")
    ((typep condition 'eval-child-error) "EVAL_CHILD_ERROR")
    ((typep condition 'eval-frame-error) "EVAL_FRAME_ERROR")
    ((typep condition 'eval-denied) "EVAL_DENIED")
    (t
     (let ((code (base:with-optional-value (command-condition-code condition))))
       (if (or (null code) (string= code "COMMAND_FAILED"))
           "EVAL_FAILED"
           code)))))

(defun %eval-condition-plist (condition)
  (list :class (string-downcase
                (symbol-name (class-name (class-of condition))))
        :message (princ-to-string condition)
        :code (%eval-condition-code condition)
        :position (and (typep condition 'eval-read-error)
                       (eval-read-error-position condition))
        :cause (let ((cause (and (typep condition 'eval-frame-error)
                                 (eval-frame-error-cause condition))))
                 (when (and cause (typep cause 'condition))
                   (%eval-condition-plist cause)))))

(defun %eval-condition-wire (condition)
  "A condition object from this image or an already-serialized child plist."
  (cond ((null condition) nil)
        ((listp condition) condition)
        (t (%eval-condition-plist condition))))

(defun %eval-failure (condition &key form source start output restarts backtrace)
  (%make-eval-result
   :status :failed
   :output (or output "")
   :condition condition
   :restarts (or restarts (and condition (%eval-restarts condition)))
   :backtrace backtrace
   :image (%eval-image)
   :duration (- (%eval-now-ms) (or start (%eval-now-ms)))
   :source source
   :form form))

(defun %eval-success (form values output source start)
  (%make-eval-result
   :status :ok
   :values values
   :printed (%eval-printed values)
   :output output
   :image (%eval-image)
   :duration (- (%eval-now-ms) start)
   :source source
   :form form))

(defun %eval-form-now (form check source &optional package restart)
  "Evaluate FORM on the calling thread, capturing condition, restarts and output.

RESTART, when non-NIL, names an active restart to invoke on the first error.
When *EVAL-DEBUGGER-P* is true and DEBUGGER.LISP installed a chooser, the error
also prompts for a restart while the condition is still active (:RETRY re-runs
the whole form, up to *EVAL-DEBUGGER-RETRY-LIMIT* times).

That is the debugger's \"resume instead of unwind\" path: if the restart
returns and evaluation completes, the result is :OK with the resumed values;
if the restart transfers control (ABORT and friends), it unwinds past this
function like any other nonlocal exit."
  (let ((start (%eval-now-ms))
        (attempt 0))
    (loop
      (let ((condition nil)
            (restarts nil)
            (backtrace nil)
            (invoked nil)
            (retry-p nil)
            (values nil)
            (output ""))
        (handler-case
            (handler-bind ((error (lambda (caught)
                                    (unless condition
                                      (setf condition caught
                                            restarts (%eval-restarts caught)
                                            backtrace (%eval-backtrace-frames))
                                      (when restart
                                        (let ((wanted (string restart)))
                                          (let ((found
                                                  (find-if
                                                   (lambda (candidate)
                                                     (let ((name (base:with-optional-value
                                                                   (restart-name candidate))))
                                                       (and name
                                                            (string-equal
                                                             wanted (symbol-name name)))))
                                                   (base:with-optional-value
                                                    (compute-restarts caught)))))
                                            (when found
                                              (setf invoked t)
                                              (invoke-restart found)))))
                                      (when (and *eval-debugger-p*
                                                 *eval-debugger-choice-function*
                                                 (not invoked))
                                        (let ((choice (%eval-ask-debugger caught restarts)))
                                          (cond
                                            ((integerp choice)
                                             (let ((live (%eval-live-restarts caught)))
                                               (when (< -1 choice (length live))
                                                 (setf invoked t)
                                                 (invoke-restart (nth choice live)))))
                                            ((eq choice :retry)
                                             (setf retry-p t)))))))))
              (when check
                (funcall check form))
              (setf output
                    (with-output-to-string (stream)
                      (let ((*standard-output* stream)
                            (*error-output* stream)
                            (*package* (or (find-package package) *package*)))
                        (setf values (multiple-value-list (eval form)))))))
          (error (caught)
            (unless condition
              (setf condition caught))
            ;; 重启被调用后如果又抛出第二个错误，就不能把它当成成功。
            (setf invoked nil)))
        (cond
          ((and retry-p (< attempt *eval-debugger-retry-limit*))
           (incf attempt))
          ((and condition (not invoked))
           (return (%eval-failure condition
                                  :form form :source source :start start
                                  :output output
                                  :restarts restarts :backtrace backtrace)))
          (t
           (return (%eval-success form values output source start))))))))

;;; ---------------------------------------------------------------------------

(defun eval-form (form &key (source :tool) (caller :human) (package *package*)
                            (thread nil) (policy :live) (timeout 15)
                            (approval :none) (restart nil) (check nil)
                            (profile :workspace))
  "Evaluate FORM and answer an EVAL-RESULT.

The agent defaults to :CHILD; human callers default to :WORKER.  A requested
:CHILD never falls back to the live image: child failure is a failed result."
  (declare (ignore approval policy))
  (let ((package (or (find-package package) *package*))
        ;; 交互 debugger 只服务人：agent / child 的失败必须立刻返回，绝不能
        ;; 卡在 minibuffer 上等一个按键。
        (*eval-debugger-p* (and (not (eq caller :agent)) *eval-debugger-p*)))
   (let ((thread (or thread (if (eq caller :agent) :child :worker))))
    (restart-case
        (case thread
      (:worker
       (%eval-form-now form check source package restart))
      (:frame
       (let ((frame (and (boundp 'eikonal.clim:*application-frame*)
                         (symbol-value 'eikonal.clim:*application-frame*))))
         ;; Headless audits bind *APPLICATION-FRAME* to a default application,
         ;; not an EIKONAL frame; that is "no frame", not a handoff failure.
         (if (and frame (typep frame 'eikonal))
             (handler-case
                 (editor-call-on-frame
                  frame
                  (lambda () (%eval-form-now form check source package restart))
                  ;; DL1 D0: the frame handoff timeout is the request's, not a
                  ;; hardcoded 15s.  Keep the same default so existing callers
                  ;; (C-M-x, :inspect) do not change behaviour.
                  :seconds (or timeout 15))
               ;; EDITOR-CALL-ON-FRAME signals when the application has no
               ;; enabled frame (headless audit, boot window).  Turn that into
               ;; an EVAL-DENIED result; the agent must not get a raw condition
               ;; from a thread handoff.
               (error (condition)
                 (%eval-failure
                  (make-condition 'eval-frame-error
                                  :reason (princ-to-string condition)
                                  :cause condition)
                  :form form :source source)))
             (%eval-failure (make-condition 'eval-denied
                                            :reason "no frame for :frame eval")
                            :form form :source source))))
      (:child
       (%eval-in-child form
                       :source source :package package :profile profile
                       :timeout timeout :check check :restart restart))
      (otherwise
       (%eval-failure (make-condition 'eval-denied
                                      :reason (format nil "unknown eval thread ~s" thread))
                      :form form :source source)))
      (:eval-in-child ()
        :report "改在 child 镜像里重试"
        (%eval-in-child form :source source :package package
                            :profile profile :timeout timeout :restart restart))
      (:abort-eval ()
        :report "取消这次 eval"
        (%eval-failure (make-condition 'eval-denied :reason "aborted by restart")
                       :form form :source source))))))

(defun eval-string (string &key (source :tool) (caller :human)
                               (package *package*) (readtable *readtable*)
                               (thread nil) (policy :live) (timeout 15)
                               (approval :none) (restart nil)
                               (read-eval nil) (check nil)
                               (profile :workspace))
  "Read one form from STRING and evaluate it.  Answers an EVAL-RESULT for read
errors too, so callers never need to catch a reader condition separately."
  (let ((start (%eval-now-ms))
        (eof (list :eof))
        (form nil)
        (condition nil))
    (handler-case
        (multiple-value-bind (value position)
            (let ((*package* (or (find-package package) *package*))
                  (*readtable* readtable)
                  (*read-eval* read-eval))
              (read-from-string string nil eof))
          (cond
            ((eq value eof)
             (setf condition (make-condition 'incomplete-form :text string)))
            ((< position (length string))
             (let ((rest (string-trim '(#\Space #\Tab #\Newline #\Return)
                                      (subseq string position))))
               (unless (zerop (length rest))
                 (setf condition (make-condition 'eval-read-error
                                                 :text string
                                                 :position position)))))
            (t
             (setf form value))))
      (end-of-file ()
        (setf condition (make-condition 'incomplete-form :text string)))
      (error (caught)
        (setf condition caught)))
    (let ((result (if condition
                      (%eval-failure condition :form form :source source :start start)
                      (eval-form form
                                 :source source :caller caller :package package
                                 :thread thread :policy policy :timeout timeout
                                 :approval approval :restart restart :check check
                                 :profile profile))))
      (when *eval-log-hook*
        (funcall *eval-log-hook* result string))
      result)))

(defun eval-batch (forms &key (source :tool) (caller :human) (package *package*)
                            (thread nil) (policy :live) (timeout 15)
                            (approval :none) (check nil)
                            (profile :workspace))
  "Evaluate FORMS in order; answer one EVAL-RESULT whose :batch holds each result."
  (let* ((package (or (find-package package) *package*))
         (start (%eval-now-ms))
         (results (loop for form in forms
                        collect (eval-form form
                                           :source source :caller caller
                                           :package package :thread thread
                                           :policy policy :timeout timeout
                                           :approval approval :check check
                                           :profile profile)))
         (status (if (every (lambda (result)
                              (eq (eval-result-status result) :ok))
                            results)
                     :ok
                     :failed)))
    (let ((result (%make-eval-result
                   :status status
                   :values (mapcar #'eval-result-values results)
                   :printed (format nil "~{~a~^~%~}"
                                    (mapcar #'eval-result-printed results))
                   :output (format nil "~{~a~}" (mapcar #'eval-result-output results))
                   :batch results
                   :image (%eval-image)
                   :duration (- (%eval-now-ms) start)
                   :source source)))
      (when *eval-log-hook*
        (funcall *eval-log-hook* result nil))
      result)))

(defun eval-result-plist (result)
  "The stable wire shape used by agent tools and the socket: no prose parsing."
  (list :status (eval-result-status result)
        :values (mapcar (lambda (value)
                          (platform-runtime-print value 1000))
                        (eval-result-values result))
        :printed (eval-result-printed result)
        :output (eval-result-output result)
        :condition (%eval-condition-wire (eval-result-condition result))
        :restarts (eval-result-restarts result)
        :backtrace (eval-result-backtrace result)
        :warnings (eval-result-warnings result)
        :image (eval-result-image result)
        :duration-ms (eval-result-duration result)
        :source (eval-result-source result)
        :form (and (eval-result-form result)
                   (platform-runtime-print (eval-result-form result) 500))
        :batch (and (eval-result-batch result)
                    (mapcar #'eval-result-plist (eval-result-batch result)))))
