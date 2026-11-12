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
  (let* ((generation (ignore-errors (platform-image-generation)))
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
    (dolist (restart (ignore-errors (compute-restarts condition)))
      (let* ((raw (ignore-errors (restart-name restart)))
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
    ((typep condition 'eval-denied) "EVAL_DENIED")
    (t
     (let ((code (ignore-errors (command-condition-code condition))))
       (if (or (null code) (string= code "COMMAND_FAILED"))
           "EVAL_FAILED"
           code)))))

(defun %eval-condition-plist (condition)
  (list :class (string-downcase
                (symbol-name (class-name (class-of condition))))
        :message (princ-to-string condition)
        :code (%eval-condition-code condition)
        :position (and (typep condition 'eval-read-error)
                       (eval-read-error-position condition))))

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

(defun %eval-form-now (form check source &optional package)
  "Evaluate FORM on the calling thread, capturing condition, restarts and output."
  (let ((start (%eval-now-ms))
        (condition nil)
        (restarts nil)
        (backtrace nil)
        (values nil)
        (output ""))
    (handler-case
        (handler-bind ((error (lambda (caught)
                                (unless condition
                                  (setf condition caught
                                        restarts (%eval-restarts caught)
                                        backtrace
                                        (ignore-errors
                                          (with-output-to-string (stream)
                                            (sb-debug:print-backtrace
                                             :stream stream :count 20))))))))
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
          (setf condition caught))))
    (if condition
        (%eval-failure condition
                       :form form :source source :start start :output output
                       :restarts restarts :backtrace backtrace)
        (%eval-success form values output source start))))

;;; ---------------------------------------------------------------------------
;;; Child image (RP1 A1, first slice)
;;;
;;; A child is a fresh SBCL process that reads one request, optionally loads the
;;; workspace, evaluates one form and writes an EVAL-RESULT plist.  It is an
;;; image boundary, not an OS sandbox: files, network and subprocesses keep the
;;; same trust model as the agent's shell tool.
;;; ---------------------------------------------------------------------------

(defun %eval-child-root ()
  (or (ignore-errors (platform-eikonal-root))
      (error "Cannot locate the eikonal checkout for child eval.")))

(defun %eval-child-script ()
  (merge-pathnames "dev/eval-child.lisp" (%eval-child-root)))

(defun %eval-core-path ()
  "The dumped editor core, or NIL when disabled/stale/missing.

EIKONAL_CORE=0 disables it; any other non-empty value is a path override.
A core older than EVAL.LISP is refused until REBUILD (make-core.lisp); source
is the truth, the core is a cache."
  (let ((value (uiop:getenv "EIKONAL_CORE")))
    (cond
      ((and value (string= value "0")) nil)
      ((and value (plusp (length value))) value)
      (t
       (let* ((root (platform-eikonal-root))
              (path (merge-pathnames "eikonal.core"
                                     (merge-pathnames "_eikonal-fasl/" root))))
         (when (probe-file path)
           (handler-case
               (if (fboundp 'image-status)
                   ;; Full metadata/source-hash check when IMAGE.LISP is loaded.
                   (unless (getf (image-status) :stale) path)
                   ;; Old core/image: fall back to the cheap mtime check.
                   (let ((core-date (file-write-date path))
                         (source-date (file-write-date
                                       (merge-pathnames
                                        "code/gui/clim-esa/eval.lisp" root))))
                     (and core-date source-date
                          (>= core-date source-date)
                          path)))
             (error () nil))))))))

(defun %eval-child-directory ()
  (let ((directory (merge-pathnames "eval-child/"
                                    (merge-pathnames "_eikonal-fasl/"
                                                     (%eval-child-root)))))
    (ensure-directories-exist directory)
    directory))

(defun %eval-child-path (prefix)
  (merge-pathnames (format nil "~a-~a-~a"
                           prefix (get-universal-time) (random 1000000))
                   (%eval-child-directory)))

(defun %eval-file-text (path)
  (if (probe-file path)
      (with-open-file (in path :direction :input :external-format :utf-8)
        (with-output-to-string (out)
          (loop for character = (read-char in nil nil)
                while character
                do (write-char character out))))
      ""))

(defun %write-eval-child-request (path form package profile)
  (with-open-file (out path :direction :output :if-exists :supersede
                            :external-format :utf-8)
    (let ((*print-circle* t)
          (*print-readably* t)
          (*print-pretty* nil))
      ;; The form travels as text: the child reads it only after the workspace
      ;; packages exist.  Reading a package-qualified form in a bare CL-USER
      ;; image would fail before QUICKLOAD even starts.
      (write (list :form-text (with-output-to-string (form-out)
                                (write form :stream form-out))
                   :package (package-name (or (find-package package) *package*))
                   :profile profile)
             :stream out)
      (terpri out))
    path))

(defun %read-eval-child-response (path)
  (when (probe-file path)
    (with-open-file (in path :direction :input :external-format :utf-8)
      (let ((*read-eval* nil))
        (read in nil nil)))))

(defun %wait-eval-child (process timeout)
  (let ((deadline (+ (get-internal-real-time)
                     (* timeout internal-time-units-per-second))))
    (loop
      (unless (sb-ext:process-alive-p process)
        (return :done))
      (when (> (get-internal-real-time) deadline)
        (ignore-errors (sb-ext:process-kill process :sigkill))
        (return :timeout))
      (sleep 0.01))))

(defun %eval-result-from-child (plist form source start profile)
  (let ((image (copy-list (or (getf plist :image) '()))))
    (setf (getf image :profile) profile)
    (%make-eval-result
   :status (or (getf plist :status) :failed)
   :values nil
   :printed (or (getf plist :printed) "")
   :output (or (getf plist :output) "")
   :condition (getf plist :condition)
   :restarts (getf plist :restarts)
   :backtrace (getf plist :backtrace)
   :warnings (getf plist :warnings)
   :image image
   :duration (or (getf plist :duration-ms) (- (%eval-now-ms) start))
   :source source
   :form form)))

(defun eval-in-child (form &key (source :child) (package *package*)
                           (profile :workspace) (timeout 15) (check nil))
  "Evaluate FORM in a fresh SBCL process and answer an EVAL-RESULT.

PROFILE is :WORKSPACE (load eikonal.editor before eval) or :CORE (bare CL).
The check function runs in this image before the process is spawned, so the
symbol gate is not delegated to the child."
  (let ((start (%eval-now-ms))
        (request (%eval-child-path "request"))
        (response (%eval-child-path "response"))
        (stdout (%eval-child-path "stdout"))
        (stderr (%eval-child-path "stderr"))
        (process nil)
        (timed-out-p nil))
    (let ((timeout (or timeout 15)))
      (unwind-protect
           (progn
             (handler-case
                 (progn
                   (when check (funcall check form))
                 (%write-eval-child-request request form package profile))
             (error (condition)
               (return-from eval-in-child
                 (%eval-failure condition :form form :source source :start start))))
           (handler-case
               (setf process
                 (let ((core (and (eq profile :workspace) (%eval-core-path))))
                   (sb-ext:run-program "sbcl"
                                       (append
                                        (when core
                                          (list "--core" (namestring core)))
                                        (list "--non-interactive" "--load"
                                              (namestring (%eval-child-script))))
                                       :wait nil
                                       :search t
                                       :input nil
                                       :output (namestring stdout)
                                       :error (namestring stderr)
                                       :environment
                                       (append
                                        (list
                                         (format nil "EIKONAL_EVAL_REQUEST=~a"
                                                 (namestring request))
                                         (format nil "EIKONAL_EVAL_RESPONSE=~a"
                                                 (namestring response)))
                                        (remove-if
                                         (lambda (entry)
                                           (or (search "EIKONAL_EVAL_REQUEST=" entry)
                                               (search "EIKONAL_EVAL_RESPONSE=" entry)))
                                         (sb-ext:posix-environ))))))
             (error (condition)
               (return-from eval-in-child
                 (%eval-failure condition :form form :source source :start start))))
           (setf timed-out-p (eq :timeout (%wait-eval-child process timeout)))
           (ignore-errors (sb-ext:process-wait process))
           (cond
             (timed-out-p
              (%eval-failure (make-condition 'eval-timeout)
                             :form form :source source :start start
                             :output (%eval-file-text stdout)))
             (t
              (let ((plist (%read-eval-child-response response)))
                (if plist
                    (%eval-result-from-child plist form source start profile)
                    (%eval-failure
                     (make-condition
                      'eval-child-error
                      :message (format nil "exit ~a; no response"
                                       (ignore-errors
                                         (sb-ext:process-exit-code process))))
                     :form form :source source :start start
                     :output (concatenate 'string
                                          (%eval-file-text stdout)
                                          (%eval-file-text stderr))))))))
      (when process
        (ignore-errors (sb-ext:process-kill process :sigkill)))
      (dolist (path (list request response stdout stderr))
        (ignore-errors (delete-file path)))))))

;;; ---------------------------------------------------------------------------
;;; Audit runner (RP1 A1)
;;;
;;; Audits are still plain scripts that print @@@ lines.  The agent should not
;;; parse that prose, so RUN-AUDIT spawns the script in a child SBCL and turns
;;; the @@@ lines into :checks / :failures / :failed-names.  The log stays on
;;; disk for a human or a follow-up read.
;;; ---------------------------------------------------------------------------

(defun %audit-script-path (name)
  (unless (and (stringp name)
               (plusp (length name))
               (every (lambda (character)
                        (or (alphanumericp character) (char= character #\-)))
                      name))
    (error "AUDIT_NAME_INVALID: ~s" name))
  (let ((path (merge-pathnames (format nil "dev/audits/check-~a.lisp" name)
                               (platform-eikonal-root))))
    (unless (probe-file path)
      (error "AUDIT_NOT_FOUND: ~a" path))
    path))

(defun %audit-log-directory ()
  (let ((directory (merge-pathnames "eval-audit/"
                                    (merge-pathnames "_eikonal-fasl/"
                                                     (platform-eikonal-root)))))
    (ensure-directories-exist directory)
    directory))

(defun %parse-audit-log (text)
  (let ((checks 0)
        (failures 0)
        (failed '()))
    (with-input-from-string (in text)
      (loop for line = (read-line in nil nil)
            while line
            do (cond
                 ((search "@@@ 通过 " line)
                  (incf checks))
                 ((search "@@@ 失败 " line)
                  (incf checks)
                  (incf failures)
                  (push (string-trim '(#\Space #\Tab #\Return)
                                     (subseq line (length "@@@ 失败 ")))
                        failed)))))
    (values checks failures (nreverse failed))))

(defun run-audit (name &key (timeout 180))
  "Run DEV/AUDITS/CHECK-<NAME>.LISP in a child SBCL; answer a structured plist."
  (let* ((timeout (or timeout 180))
         (start (%eval-now-ms))
         (script (%audit-script-path name))
         (stamp (format nil "~a-~a" name (get-universal-time)))
         (directory (%audit-log-directory))
         (log (merge-pathnames (format nil "~a.log" stamp) directory))
         (error-log (merge-pathnames (format nil "~a.err" stamp) directory))
         (process nil)
         (timed-out-p nil))
    (unwind-protect
         (progn
           (setf process
                 (let ((core (%eval-core-path)))
                   (sb-ext:run-program
                    "sbcl"
                    (append
                     (when core
                       (list "--core" (namestring core)))
                     (list "--non-interactive" "--load" (namestring script)))
                    :wait nil
                    :search t
                    :input nil
                    :output (namestring log)
                    :error (namestring error-log)
                    :environment
                    (append
                     (when core
                       (list (format nil "EIKONAL_CORE=~a" (namestring core))))
                     (remove-if
                      (lambda (entry) (search "EIKONAL_CORE=" entry))
                      (sb-ext:posix-environ))))))
           (setf timed-out-p (eq :timeout (%wait-eval-child process timeout)))
           (ignore-errors (sb-ext:process-wait process))
           (let* ((text (concatenate 'string
                                     (%eval-file-text log)
                                     (%eval-file-text error-log)))
                  (exit (and (not timed-out-p)
                             (ignore-errors
                               (sb-ext:process-exit-code process)))))
             (multiple-value-bind (checks failures failed-names)
                 (%parse-audit-log text)
               (list :name name
                     :status (if (and (not timed-out-p)
                                      (zerop failures)
                                      (plusp checks)
                                      exit
                                      (zerop exit))
                                 :ok
                                 :failed)
                     :checks checks
                     :failures failures
                     :failed-names failed-names
                     :duration-ms (- (%eval-now-ms) start)
                     :exit exit
                     :log-path (namestring log)
                     :error-path (namestring error-log)
                     :timed-out timed-out-p))))
      (when process
        (ignore-errors (sb-ext:process-kill process :sigkill))))))

;;; ---------------------------------------------------------------------------
;;; Test runner (RP1 A1)
;;;
;;; RUN-AUDIT covers dev/audits scripts.  RUN-TEST covers FiveAM suites in a
;;; named system; the child loads the system, runs the suite and writes a
;;; structured result (tests / failures / failed names).  Keeping the two
;;; separate matters: an audit checks the built editor, a test checks a unit
;;; layer without a frame.
;;; ---------------------------------------------------------------------------

(defun %test-child-script ()
  (merge-pathnames "dev/test-child.lisp" (platform-eikonal-root)))

(defun %test-log-directory ()
  (let ((directory (merge-pathnames "eval-test/"
                                    (merge-pathnames "_eikonal-fasl/"
                                                     (platform-eikonal-root)))))
    (ensure-directories-exist directory)
    directory))

(defun %write-test-request (path system suite package)
  (with-open-file (out path :direction :output :if-exists :supersede
                            :external-format :utf-8)
    (let ((*print-circle* t)
          (*print-readably* t))
      (write (list :system system :suite suite :package package) :stream out)
      (terpri out))
    path))

(defun run-test (system &key suite package (timeout 120))
  "Run a FiveAM SUITE from SYSTEM in a child SBCL; answer a structured plist."
  (unless (and (stringp system)
               (plusp (length system))
               (string-equal "eikonal" system :end2 (min 7 (length system))))
    (error "TEST_SYSTEM_REFUSED: ~s" system))
  (let* ((timeout (or timeout 120))
         (start (%eval-now-ms))
         (stamp (format nil "~a-~a" (substitute #\- #\/ system)
                        (get-universal-time)))
         (directory (%test-log-directory))
         (request (merge-pathnames (format nil "~a.req" stamp) directory))
         (response (merge-pathnames (format nil "~a.res" stamp) directory))
         (log (merge-pathnames (format nil "~a.log" stamp) directory))
         (error-log (merge-pathnames (format nil "~a.err" stamp) directory))
         (process nil)
         (timed-out-p nil))
    (unwind-protect
         (progn
           (%write-test-request request system suite package)
           (setf process
                 (let ((core (%eval-core-path)))
                   (sb-ext:run-program "sbcl"
                                     (append
                                      (when core
                                        (list "--core" (namestring core)))
                                      (list "--non-interactive" "--load"
                                            (namestring (%test-child-script))))
                                     :wait nil
                                     :search t
                                     :input nil
                                     :output (namestring log)
                                     :error (namestring error-log)
                                     :environment
                                     (append
                                      (list (format nil "EIKONAL_TEST_REQUEST=~a"
                                                    (namestring request))
                                            (format nil "EIKONAL_TEST_RESPONSE=~a"
                                                    (namestring response)))
                                      (remove-if
                                       (lambda (entry)
                                         (or (search "EIKONAL_TEST_REQUEST=" entry)
                                             (search "EIKONAL_TEST_RESPONSE=" entry)))
                                       (sb-ext:posix-environ))))))
           (setf timed-out-p (eq :timeout (%wait-eval-child process timeout)))
           (ignore-errors (sb-ext:process-wait process))
           (let* ((plist (%read-eval-child-response response))
                  (exit (and (not timed-out-p)
                             (ignore-errors
                               (sb-ext:process-exit-code process)))))
             (cond
               (timed-out-p
                (list :system system :suite suite :status :failed
                      :tests 0 :failures 0 :failed-names nil
                      :duration-ms (- (%eval-now-ms) start)
                      :timed-out t :exit exit
                      :log-path (namestring log)
                      :error-path (namestring error-log)))
               (plist
                (let ((clean (copy-list plist)))
                  (setf (getf clean :duration-ms) (- (%eval-now-ms) start)
                        (getf clean :exit) exit
                        (getf clean :log-path) (namestring log)
                        (getf clean :error-path) (namestring error-log))
                  clean))
               (t
                (list :system system :suite suite :status :failed
                      :tests 0 :failures 0 :failed-names nil
                      :duration-ms (- (%eval-now-ms) start)
                      :exit exit
                      :log-path (namestring log)
                      :error-path (namestring error-log)
                      :output (concatenate 'string
                                           (%eval-file-text log)
                                           (%eval-file-text error-log)))))))
      (when process
        (ignore-errors (sb-ext:process-kill process :sigkill))))))

;;; ---------------------------------------------------------------------------
;;; Public entry points
;;; ---------------------------------------------------------------------------

(defun eval-form (form &key (source :tool) (caller :human) (package *package*)
                            (thread nil) (policy :live) (timeout 15)
                            (approval :none) (restart nil) (check nil)
                            (profile :workspace))
  "Evaluate FORM and answer an EVAL-RESULT.

The agent defaults to :CHILD; human callers default to :WORKER.  A requested
:CHILD never falls back to the live image: child failure is a failed result."
  (declare (ignore approval restart))
  (let ((package (or (find-package package) *package*)))
   (let ((thread (or thread (if (eq caller :agent) :child :worker))))
    (case thread
      (:worker
       (%eval-form-now form check source package))
      (:frame
       (let ((frame (and (boundp 'eikonal.clim:*application-frame*)
                         (symbol-value 'eikonal.clim:*application-frame*))))
         (if frame
             (handler-case
                 (editor-call-on-frame
                  frame
                  (lambda () (%eval-form-now form check source package))
                  :seconds 15)
               ;; EDITOR-CALL-ON-FRAME signals when the application has no
               ;; enabled frame (headless audit, boot window).  Turn that into
               ;; an EVAL-DENIED result; the agent must not get a raw condition
               ;; from a thread handoff.
               (error (condition)
                 (%eval-failure
                  (make-condition 'eval-denied
                                  :reason (princ-to-string condition))
                  :form form :source source)))
             (%eval-failure (make-condition 'eval-denied
                                            :reason "no frame for :frame eval")
                            :form form :source source))))
      (:child
       (eval-in-child form
                      :source source :package package :profile profile
                      :timeout timeout :check check))
      (otherwise
       (%eval-failure (make-condition 'eval-denied
                                      :reason (format nil "unknown eval thread ~s" thread))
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
    (if condition
        (%eval-failure condition :form form :source source :start start)
        (eval-form form
                   :source source :caller caller :package package
                   :thread thread :policy policy :timeout timeout
                   :approval approval :restart restart :check check
                   :profile profile))))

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
    (%make-eval-result
     :status status
     :values (mapcar #'eval-result-values results)
     :printed (format nil "~{~a~^~%~}" (mapcar #'eval-result-printed results))
     :output (format nil "~{~a~}" (mapcar #'eval-result-output results))
     :batch results
     :image (%eval-image)
     :duration (- (%eval-now-ms) start)
     :source source)))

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

(defun eval-result-summary (result)
  "One line for a human-facing pane; agent tools use EVAL-RESULT-PLIST."
  (case (eval-result-status result)
    (:ok (if (plusp (length (eval-result-printed result)))
             (eval-result-printed result)
             "OK"))
    (:failed
     (let ((condition (%eval-condition-wire (eval-result-condition result))))
       (format nil "~a: ~a"
               (getf condition :code)
               (getf condition :message))))
    (otherwise (string-downcase (symbol-name (eval-result-status result))))))
