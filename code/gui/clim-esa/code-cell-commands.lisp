;;; Executable code cells: output capture, per-document FIFO, Lisp runner and
;;; document-editor commands.
;;;
;;; The worker thread evaluates; the frame thread is the only thread that
;;; replaces the cell's :CODE-OUTPUT children.  The runner itself is intentionally
;;; small: it reads the whole cell first, evaluates forms in order, stops on the
;;; first runtime error, and reports the last form's printed value.
(cl:in-package #:eikonal.editor.surface)

;;; ---------------------------------------------------------------------------
;;; Bounded, ordered output capture
;;; ---------------------------------------------------------------------------

(defparameter *code-cell-output-limit* 262144
  "Default per-cell captured output limit, in characters.")

(defstruct (code-cell-output
             (:constructor %make-code-cell-output
                 (&key (limit *code-cell-output-limit*))))
  (limit *code-cell-output-limit* :type integer)
  (count 0 :type integer)
  ;; Reverse order list of (KIND . string-output-stream).
  (segments nil)
  (truncated nil))

(defclass code-cell-capture-stream
    (sb-gray:fundamental-character-output-stream)
  ((sink :initarg :sink :reader capture-stream-sink)
   (kind :initarg :kind :reader capture-stream-kind)))

(defun %capture-write (output kind text)
  "Append TEXT of KIND to OUTPUT, staying within OUTPUT's character budget."
  (when (and (stringp text) (plusp (length text)))
    (let* ((limit (code-cell-output-limit output))
           (remaining (max 0 (- limit (code-cell-output-count output))))
           (segments (code-cell-output-segments output)))
      (unless (and segments (eq (car (first segments)) kind))
        (setf segments (cons (cons kind (make-string-output-stream)) segments))
        (setf (code-cell-output-segments output) segments))
      (let ((stream (cdr (first segments))))
        (cond
          ((<= (length text) remaining)
           (write-string text stream)
           (incf (code-cell-output-count output) (length text)))
          ((plusp remaining)
           (write-string text stream :end remaining)
           (incf (code-cell-output-count output) remaining)
           (setf (code-cell-output-truncated output) t))
          (t
           (setf (code-cell-output-truncated output) t))))))
  output)

(defmethod sb-gray:stream-write-char ((stream code-cell-capture-stream) character)
  (%capture-write (capture-stream-sink stream)
                  (capture-stream-kind stream)
                  (string character))
  character)

(defmethod sb-gray:stream-write-string ((stream code-cell-capture-stream)
                                        string
                                        &optional (start 0) end)
  (let ((end (or end (length string))))
    (when (< start end)
      (%capture-write (capture-stream-sink stream)
                      (capture-stream-kind stream)
                      (subseq string start end))))
  string)

(defmethod sb-gray:stream-line-column ((stream code-cell-capture-stream))
  (declare (ignore stream))
  nil)

(defun %make-code-cell-capture-streams (output)
  (values (make-instance 'code-cell-capture-stream :sink output :kind :stdout)
          (make-instance 'code-cell-capture-stream :sink output :kind :stderr)
          (make-instance 'code-cell-capture-stream :sink output :kind :trace)))

(defun %code-cell-output-blocks (output)
  (let ((blocks '()))
    (dolist (segment (reverse (code-cell-output-segments output)))
      (let ((text (get-output-stream-string (cdr segment))))
        (when (plusp (length text))
          (push (eikonal.code-cell:make-code-output-block
                 text :stream (car segment))
                blocks))))
    (when (code-cell-output-truncated output)
      (push (eikonal.code-cell:make-code-output-block
             (format nil "输出超过每格上限（~d 字符），已截断。"
                     (code-cell-output-limit output))
             :stream :error)
            blocks))
    (nreverse blocks)))

;;; ---------------------------------------------------------------------------
;;; Per-document queue / transient state
;;; ---------------------------------------------------------------------------

(defstruct code-cell-job
  document
  frame
  pane
  session
  id
  source
  language
  session-name
  timeout
  delivery-function
  (cancel-requested nil)
  (abandoned nil)
  (phase nil)
  (worker nil)
  (started-at 0))

(defstruct code-cell-document-state
  (lock (sb-thread:make-mutex :name "code-cell document queue"))
  (queue nil)
  (running nil)
  (worker nil)
  ;; session name -> package name
  (sessions (make-hash-table :test #'equal))
  ;; cell id -> :queued / :running / :done / :error / :cancelled
  (statuses (make-hash-table :test #'equal)))

(defvar *code-cell-document-states*
  (make-hash-table :test #'eq :weakness :key :synchronized t))
(defvar *code-cell-states-lock*
  (sb-thread:make-mutex :name "code-cell states"))

(defun %get-code-cell-state (document &key create)
  (sb-thread:with-mutex (*code-cell-states-lock*)
    (or (gethash document *code-cell-document-states*)
        (when create
          (setf (gethash document *code-cell-document-states*)
                (make-code-cell-document-state))))))

(defun %code-cell-running-job (document)
  (let ((state (%get-code-cell-state document)))
    (when state
      (let ((mutex (code-cell-document-state-lock state)))
        (sb-thread:with-mutex (mutex)
          (code-cell-document-state-running state))))))

(defun %cancel-code-cell-document (document)
  "Drop queued jobs and interrupt DOCUMENT's running cell.

Called when a document surface is detached from its session.  The running
job's result is marked abandoned and is not written back even if the runner
returns normally after the interrupt.
"
  (let ((state (%get-code-cell-state document)))
    (when state
      (let (queued running worker cancel-p)
        (let ((mutex (code-cell-document-state-lock state)))
          (sb-thread:with-mutex (mutex)
            (setf queued (code-cell-document-state-queue state)
                  (code-cell-document-state-queue state) nil)
            (dolist (job queued)
              (setf (code-cell-job-abandoned job) t)
              (setf (gethash (code-cell-job-id job)
                             (code-cell-document-state-statuses state))
                    :cancelled))
            (setf running (code-cell-document-state-running state))
            (when running
              (setf (code-cell-job-abandoned running) t)
              (setf worker (code-cell-job-worker running))
              (setf cancel-p (eq (code-cell-job-phase running) :evaluating)))))
        (when (and cancel-p worker)
          (with-noted-errors ("code-cell: interrupt worker for cancel")
            (sb-thread:interrupt-thread
             worker
             (lambda ()
               (error 'eikonal.editor.platform:eval-cancelled)))))
        t))))

(defun code-cell-run-status (document id)
  "The transient run state of code cell ID in DOCUMENT, or NIL.

Answers the cell status and the id of the document's running cell."
  (let ((state (%get-code-cell-state document)))
    (when state
      (let ((mutex (code-cell-document-state-lock state)))
        (sb-thread:with-mutex (mutex)
          (values (gethash id (code-cell-document-state-statuses state))
                  (let ((running (code-cell-document-state-running state)))
                    (and running (code-cell-job-id running)))))))))

(defun %code-cell-session-package-name (state session-name)
  (let ((mutex (code-cell-document-state-lock state)))
    (sb-thread:with-mutex (mutex)
      (let ((name (gethash session-name (code-cell-document-state-sessions state))))
        (if (and name (find-package name))
            name
            "CL-USER")))))

(defun %note-code-cell-session-package (state session-name package-name)
  (when (and session-name package-name (find-package package-name))
    (let ((mutex (code-cell-document-state-lock state)))
      (sb-thread:with-mutex (mutex)
        (setf (gethash session-name
                       (code-cell-document-state-sessions state))
              package-name)))))

(defun %enqueue-code-cell-job (job)
  (let* ((document (code-cell-job-document job))
         (state (%get-code-cell-state document :create t))
         (mutex (code-cell-document-state-lock state)))
    (sb-thread:with-mutex (mutex)
      (setf (code-cell-document-state-queue state)
            (append (code-cell-document-state-queue state) (list job)))
      (setf (gethash (code-cell-job-id job)
                     (code-cell-document-state-statuses state))
            :queued)
      (unless (code-cell-document-state-worker state)
        (setf (code-cell-document-state-worker state)
              (sb-thread:make-thread
               (lambda () (%code-cell-worker-loop state))
               :name "code-cell worker"))))
    job))

(defun %refresh-code-cell-status (pane)
  "Force the cell header's status chip to repaint.

The chip lives in a retained block record; changing only the transient status
does not change the content cache key, so a plain refresh would replay the old
chip.  Drop the retained content and ask the frame for a forced pane redisplay;
the latter also works before the content record exists."
  (when pane
    (setf (document-surface-content-record-p pane) nil
          (document-surface-content-record-key pane) :none)
    (let ((frame (with-noted-errors () (eikonal.clim:pane-frame pane))))
      (if frame
          (eikonal.clim:redisplay-frame-pane frame pane :force-p t)
          (document-surface-refresh pane)))))

(defun %announce-code-cell-message (job format-control &rest arguments)
  "Show a message for JOB on the frame thread and refresh its cell state."
  (let ((frame (code-cell-job-frame job))
        (pane (code-cell-job-pane job)))
    (when (and frame (not (code-cell-job-abandoned job)))
      (handler-case
          (eikonal.editor.platform:editor-call-on-frame
           frame
           (lambda ()
             (unless (code-cell-job-abandoned job)
               (apply #'display-message format-control arguments)
               (when pane
                 (%refresh-code-cell-status pane))))
           :seconds 5)
        (error () nil)))))

(defun %announce-code-cell-running (job)
  "Show the :RUNNING transition on the frame thread when a job starts."
  (%announce-code-cell-message job "代码格 ~a 正在运行。"
                              (code-cell-job-id job)))

(defun %request-code-cell-refresh (job)
  "Ask the frame to repaint JOB's pane after a final status update."
  (let ((frame (code-cell-job-frame job))
        (pane (code-cell-job-pane job)))
    (when (and frame pane (not (code-cell-job-abandoned job)))
      (handler-case
          (eikonal.editor.platform:editor-call-on-frame
           frame
           (lambda ()
             (unless (code-cell-job-abandoned job)
               (%refresh-code-cell-status pane)))
           :seconds 5)
        (error () nil)))))

(defun %code-cell-worker-loop (state)
  (let ((mutex (code-cell-document-state-lock state)))
    (unwind-protect
         (loop
           (let ((job nil))
             (sb-thread:with-mutex (mutex)
               (if (code-cell-document-state-queue state)
                   (let ((next (pop (code-cell-document-state-queue state))))
                     (setf job next
                           (code-cell-document-state-running state) next
                           (gethash (code-cell-job-id next)
                                    (code-cell-document-state-statuses state))
                           :running
                           (code-cell-job-worker next) sb-thread:*current-thread*
                           (code-cell-job-phase next) :evaluating))
                   (progn
                     (setf (code-cell-document-state-worker state) nil)
                     (return))))
             ; swallow-ok: running-status notification is display-only; the job state is authoritative
             (ignore-errors (%announce-code-cell-running job))
             (unwind-protect
                  (handler-case
                      (%run-code-cell-job state job)
                    (error (condition)
                      (let ((block (eikonal.code-cell:make-code-output-block
                                    (format nil "代码格运行异常：~a" condition)
                                    :stream :error)))
                        (let ((delivery-lock (code-cell-document-state-lock state)))
                          (sb-thread:with-mutex (delivery-lock)
                            (setf (gethash (code-cell-job-id job)
                                           (code-cell-document-state-statuses state))
                                  :error)))
                        (with-noted-errors ("code-cell: deliver failure output")
                          (%deliver-code-cell-output
                           job (list block) :error
                           (format nil "代码格 ~a 运行异常。" (code-cell-job-id job)))))))
               (sb-thread:with-mutex (mutex)
                 (setf (code-cell-document-state-running state) nil
                       (code-cell-job-worker job) nil
                       (code-cell-job-phase job) nil)))))
      (sb-thread:with-mutex (mutex)
        (when (eq (code-cell-document-state-worker state)
                  sb-thread:*current-thread*)
          (setf (code-cell-document-state-worker state) nil))))))

;;; ---------------------------------------------------------------------------
;;; Lisp runner
;;; ---------------------------------------------------------------------------

(defun %lisp-code-cell-runner
    (&key source package session timeout stdout stderr trace package-updated)
  "The built-in Common Lisp runner for executable code cells."
  (declare (ignore session timeout))
  (let ((*standard-output* stdout)
        (*error-output* stderr)
        (*trace-output* trace)
        (package (or (find-package package) (find-package "CL-USER")))
        (printed "")
        (condition nil))
    (multiple-value-bind (forms read-condition)
        (eikonal.code-cell:read-code-cell-forms source package)
      (if read-condition
          (list :status :failed :condition read-condition :printed ""
                :package (and package (package-name package)))
          (let ((last-index (1- (length forms))))
            (loop for form in forms
                  for index from 0
                  for result =
                    (eikonal.editor.platform:eval-form-noninteractive
                     form :package package :source :code-cell)
                  do (let* ((plist (eikonal.editor.platform:eval-result-plist result))
                            (next (getf plist :package)))
                       (when (and next (find-package next))
                         (setf package (find-package next)))
                       (when package-updated
                         (funcall package-updated
                                  (and package (package-name package)))))
                     (cond
                       ((eq (eikonal.editor.platform:eval-result-status result)
                            :failed)
                        (setf condition
                              (eikonal.editor.platform:eval-result-condition result))
                        (return))
                       ((= index last-index)
                        (setf printed
                              (eikonal.editor.platform:eval-result-printed result)))))
            (list :status (cond
                            ((typep condition
                                    'eikonal.editor.platform:eval-cancelled)
                             :cancelled)
                            ((typep condition
                                    'eikonal.editor.platform:eval-timeout)
                             :timeout)
                            (condition :failed)
                            (t :ok))
                  :condition condition
                  :printed printed
                  :package (and package (package-name package))))))))

(eikonal.code-cell:register-code-cell-runner "lisp" #'%lisp-code-cell-runner)
(eikonal.code-cell:register-code-cell-runner "common-lisp"
                                             #'%lisp-code-cell-runner)

;;; ---------------------------------------------------------------------------
;;; Running one job
;;; ---------------------------------------------------------------------------

(defun %with-code-cell-timeout (timeout thunk)
  (if timeout
      (sb-ext:with-timeout timeout (funcall thunk))
      (funcall thunk)))

(defun %call-code-cell-runner (state job runner stdout stderr trace package-name)
  (let ((thread sb-thread:*current-thread*))
    (sb-thread:with-mutex (eikonal.editor.platform:*active-worker-evals-lock*)
      (push thread eikonal.editor.platform:*active-worker-evals*))
    (unwind-protect
         (handler-case
             (%with-code-cell-timeout
              (code-cell-job-timeout job)
              (lambda ()
                (eikonal.editor.platform:call-with-image-write
                 (lambda ()
                   (funcall runner
                            :source (code-cell-job-source job)
                            :package package-name
                            :session (code-cell-job-session-name job)
                            :timeout (code-cell-job-timeout job)
                            :stdout stdout
                            :stderr stderr
                            :trace trace
                            :package-updated
                            (lambda (name)
                              (%note-code-cell-session-package
                               state (code-cell-job-session-name job) name))))
                 :timeout nil)))
           (sb-ext:timeout ()
             (list :status :timeout :condition nil :printed ""
                   :package nil))
           (eikonal.editor.platform:eval-cancelled (condition)
             (list :status :cancelled :condition condition :printed ""
                   :package nil))
           (error (condition)
             (list :status :failed :condition condition :printed ""
                   :package nil)))
      (sb-thread:with-mutex (eikonal.editor.platform:*active-worker-evals-lock*)
        (setf eikonal.editor.platform:*active-worker-evals*
              (remove thread eikonal.editor.platform:*active-worker-evals*
                      :test #'eq))))))

(defun %code-cell-condition-text (condition)
  (cond
    ((stringp condition) condition)
    (condition (princ-to-string condition))
    (t "未知错误")))

(defun %record-code-cell-outcome (output job outcome)
  (let ((status (getf outcome :status))
        (condition (getf outcome :condition))
        (printed (or (getf outcome :printed) "")))
    (case status
      (:ok
       (when (and (plusp (length printed))
                  (null (getf outcome :result-nodes)))
         (%capture-write output :result printed)))
      (:failed
       (%capture-write output :error
                       (format nil "错误：~a"
                               (%code-cell-condition-text condition))))
      (:cancelled
       (%capture-write output :error "运行已中断。"))
      (:timeout
       (%capture-write output :error
                       (format nil "运行超时（~a 秒）。"
                               (code-cell-job-timeout job))))
      (t
       (%capture-write output :error "运行失败。")))
    (unless (member status '(:ok :failed :cancelled :timeout))
      (setf status :failed))
    status))

(defun %apply-code-cell-output (job blocks)
  "Replace JOB's cell outputs with BLOCKS; called on the frame thread."
  (let* ((document (code-cell-job-document job))
         (session (code-cell-job-session job))
         (cell (and document (eikonal.code-cell:find-code-cell-by-id
                              document (code-cell-job-id job)))))
    (unless (and cell session (eq (base:session-document session) document))
      (return-from %apply-code-cell-output nil))
    (let ((index (top-level-block-index document cell)))
      (unless index
        (return-from %apply-code-cell-output nil))
      (let* ((source (eikonal.code-cell:code-cell-source-node cell))
             (new-cell (doc:make-block
                        :code-cell (cons source blocks)
                        :attributes (doc:node-attributes cell))))
        (replace-top-level-block document index new-cell session)
        new-cell))))

(defun %deliver-code-cell-output (job blocks transient-status message)
  (when (code-cell-job-abandoned job)
    (return-from %deliver-code-cell-output nil))
  (let ((delivery (code-cell-job-delivery-function job)))
    (cond
      (delivery
       (funcall delivery job blocks transient-status message)
       t)
      (t
       (let ((frame (code-cell-job-frame job)))
         (when (and frame
                    (eq (with-noted-errors ()
                          (eikonal.clim:frame-state frame))
                        :enabled))
           (handler-case
               (progn
                 (eikonal.editor.platform:editor-call-on-frame
                  frame
                  (lambda ()
                    (let ((new (%apply-code-cell-output job blocks)))
                      (when (code-cell-job-pane job)
                        ; swallow-ok: refresh after delivery is display-only; result is already stored
                        (ignore-errors
                          (refresh-after-structure-edit
                           (code-cell-job-pane job))))
                      (display-message
                       (if new
                           message
                           (format nil "代码格 ~a 已不在文档中，结果丢弃。"
                                   (code-cell-job-id job))))
                      new))
                  :seconds 15)
                 t)
             (error (condition)
               (declare (ignore condition))
               ;; A closed frame or a busy handoff must not make the worker write
               ;; the document directly.
               nil))))))))

(defun %run-code-cell-job (state job)
  (let* ((output (%make-code-cell-output))
         (language (code-cell-job-language job))
         (runner (eikonal.code-cell:find-code-cell-runner language))
         (session-name (code-cell-job-session-name job))
         (package-name (%code-cell-session-package-name state session-name))
         (outcome nil))
    (multiple-value-bind (stdout stderr trace)
        (%make-code-cell-capture-streams output)
      (setf (code-cell-job-started-at job) (get-internal-real-time))
      (setf outcome
            (if (null runner)
                (list :status :failed
                      :condition (format nil "没有 ~s 语言的执行器。" language)
                      :printed "" :package package-name)
                (%call-code-cell-runner state job runner stdout stderr trace
                                        package-name)))
      (let* ((status (%record-code-cell-outcome output job outcome))
             (transient-status
               (case status
                 (:ok :done)
                 (:cancelled :cancelled)
                 (t :error)))
             (duration-ms
               (round (* 1000
                         (/ (- (get-internal-real-time)
                               (code-cell-job-started-at job))
                            internal-time-units-per-second))))
             (message
               (case status
                 (:ok (format nil "代码格 ~a 运行完成（~d ms）。"
                              (code-cell-job-id job) duration-ms))
                 (:cancelled (format nil "代码格 ~a 已取消。"
                                     (code-cell-job-id job)))
                 (:timeout (format nil "代码格 ~a 运行超时。"
                                   (code-cell-job-id job)))
                 (t (format nil "代码格 ~a 运行失败（~d ms）。"
                            (code-cell-job-id job) duration-ms))))
             (result-block nil)
             (result-error nil))
        (when (getf outcome :package)
          (%note-code-cell-session-package state session-name
                                           (getf outcome :package)))
        (when (and (eq status :ok) (getf outcome :result-nodes))
          (handler-case
              (setf result-block
                    (eikonal.code-cell:make-code-result-block
                     (getf outcome :result-nodes)))
            (error (condition)
              (setf result-error condition))))
        (cond
          (result-error
           (let ((mutex (code-cell-document-state-lock state))
                 (text (format nil "代码格 ~a 的结果节点无效：~a。文档输出未改动。"
                               (code-cell-job-id job) result-error)))
             (sb-thread:with-mutex (mutex)
               (setf (gethash (code-cell-job-id job)
                              (code-cell-document-state-statuses state))
                     :error))
             (%announce-code-cell-message job "~a" text)))
          ((code-cell-job-abandoned job)
           (let ((mutex (code-cell-document-state-lock state)))
             (sb-thread:with-mutex (mutex)
               (setf (gethash (code-cell-job-id job)
                              (code-cell-document-state-statuses state))
                     :cancelled))))
          (t
           (let* ((blocks (append (%code-cell-output-blocks output)
                                  (when result-block (list result-block))))
                  (mutex (code-cell-document-state-lock state)))
             (setf (code-cell-job-phase job) :delivering)
             (%deliver-code-cell-output job blocks transient-status message)
             (sb-thread:with-mutex (mutex)
               (setf (gethash (code-cell-job-id job)
                              (code-cell-document-state-statuses state))
                     transient-status))
             ;; The delivery repaint ran while the cell still said :running.
             ;; Repaint once more after publishing the final status so the header
             ;; chip and the result land in the same visible state.
             (%request-code-cell-refresh job))))))))

;;; ---------------------------------------------------------------------------
;;; Commands
;;; ---------------------------------------------------------------------------

(defun %code-cell-at-caret (session)
  (let* ((document (base:session-document session))
         (caret (base:view-state-caret (base:session-view-state session))))
    (and document caret
         (eikonal.code-cell:nearest-code-cell document caret))))

(defun %code-cell-language (cell)
  (let ((source (eikonal.code-cell:code-cell-source-node cell)))
    (and source (getf (doc:node-attributes source) :language))))

(defun %make-code-cell-job (frame pane session cell)
  (make-code-cell-job
   :document (base:session-document session)
   :frame frame
   :pane pane
   :session session
   :id (eikonal.code-cell:code-cell-id cell)
   :source (eikonal.code-cell:code-cell-source-text cell)
   :language (%code-cell-language cell)
   :session-name (eikonal.code-cell:code-cell-session cell)
   :timeout (eikonal.code-cell:code-cell-timeout cell)))

(defun %document-code-cells (document)
  (remove-if-not #'eikonal.code-cell:code-cell-node-p
                 (coerce (doc:document-nodes document) 'list)))

(defun %code-cell-confirm-run-all (frame count)
  (handler-case
      (multiple-value-bind (answer cancelled-p)
          (eikonal.editor.chat:read-minibuffer-line
           (eikonal.clim:frame-standard-input frame)
           (format nil "运行全部 ~d 个代码格？" count)
           :completions '("yes" "no")
           :default "no")
        (and (not cancelled-p)
             (string-equal
              (string-trim '(#\Space #\Tab #\Newline #\Return) (or answer ""))
              "yes")))
    (error () nil)))

(defun %queue-code-cell-for-cell (frame pane session cell)
  "Validate and enqueue one code CELL; refresh the status chip."
  (base:ensure-document-operation session :execute-code-cell :node cell)
  (%enqueue-code-cell-job (%make-code-cell-job frame pane session cell))
  (when pane
    (%refresh-code-cell-status pane))
  cell)

(defun %queue-code-cells (frame pane session cells)
  "Queue CELLS in document order; answer how many were queued."
  (dolist (cell cells)
    (%queue-code-cell-for-cell frame pane session cell))
  (length cells))

(defun %run-all-code-cells (frame pane session confirm)
  "Queue all top-level code cells after CONFIRM; answer count, :cancelled or NIL.

CONFIRM is called as (CONFIRM FRAME COUNT) when more than one cell exists.  It is a
separate argument so the command's confirmation policy and the queue ordering can
be probed independently of the minibuffer."
  (let ((cells (%document-code-cells (base:session-document session))))
    (cond
      ((null cells) nil)
      ((or (= 1 (length cells))
           (funcall confirm frame (length cells)))
       (%queue-code-cells frame pane session cells))
      (t :cancelled))))

(defun %code-cell-run-button-hit (document layout path x y)
  "Return the code CELL at PATH when (X, Y) is inside its run button."
  (let ((cell (and document path
                   (eikonal.document:document-node-at-path document path))))
    (when (and cell (eikonal.code-cell:code-cell-node-p cell))
      (multiple-value-bind (box bx by)
          (eikonal.typesetting:layout-innermost-block-at-path layout path)
        (when box
          (multiple-value-bind (x1 y1 x2 y2)
              (eikonal.typesetting:code-cell-run-button-rect
               bx by (eikonal.typesetting:box-width box))
            (when (and (<= x1 x x2) (<= y1 y y2))
              cell)))))))

(defun %code-cell-run-button-click (handle event)
  "Consume a click on a :CODE-CELL header's Run control, when it hits one."
  (when (and handle event
             (eikonal.presentation:presentation-handle-p handle))
    (let* ((pane (eikonal.clim:event-sheet event))
           (path (eikonal.presentation:presentation-handle-path handle)))
      (when (and path (typep pane 'document-surface-pane))
        (let* ((session (document-surface-session pane))
               (document (and session (base:session-document session)))
               (layout (and session (document-surface-layout pane))))
          (when (and document layout)
            (multiple-value-bind (layout-x layout-y)
                (document-surface-pane->layout-point
                 (eikonal.clim:pointer-event-x event)
                 (eikonal.clim:pointer-event-y event)
                 (document-surface-scroll-value pane)
                 pane)
              (let ((cell (%code-cell-run-button-hit
                           document layout path layout-x layout-y)))
                (when cell
                  (focus-editor-pane (eikonal.clim:pane-frame pane) pane)
                  (handler-case
                      (%queue-code-cell-for-cell
                       (eikonal.clim:pane-frame pane) pane session cell)
                    (error (condition)
                      (display-message "不能运行代码格：~a" condition)))
                  t)))))))))

(define-user-command (code-cell-run
                      :name "Run code cell"
                      :command-table document-editor
                      :safety :write
                      :approval :never
                      :undo-group nil
                      :agent-callable :no)
    ()
  "运行光标所在代码格。"
  (multiple-value-bind (frame pane session)
      (%document-editor-session-and-pane)
    (cond
      ((null session)
       (display-message "没有编辑中的文档。"))
      ((null pane)
       (display-message "没有可用的编辑窗格。"))
      (t
       (let ((cell (%code-cell-at-caret session)))
         (cond
           ((null cell)
            (display-message "光标不在代码格里。"))
           (t
            (handler-case
                (progn
                  (%queue-code-cell-for-cell frame pane session cell)
                  (display-message "代码格已排队运行（~a）。"
                                   (eikonal.code-cell:code-cell-id cell)))
              (error (condition)
                (display-message "不能运行代码格：~a" condition))))))))))

(define-user-command (code-cell-run-all
                      :name "Run all code cells"
                      :command-table document-editor
                      :safety :write
                      :approval :never
                      :undo-group nil
                      :agent-callable :no)
    ()
  "按文档顺序运行所有顶层代码格。"
  (multiple-value-bind (frame pane session)
      (%document-editor-session-and-pane)
    (cond
      ((null session)
       (display-message "没有编辑中的文档。"))
      ((null pane)
       (display-message "没有可用的编辑窗格。"))
      (t
       (handler-case
           (let ((queued
                   (%run-all-code-cells
                    frame pane session #'%code-cell-confirm-run-all)))
             (case queued
               ((nil) (display-message "文档里没有代码格。"))
               (:cancelled
                (display-message "已取消运行全部代码格。"))
               (t (display-message "已排队运行 ~d 个代码格。" queued))))
         (error (condition)
           (display-message "不能运行代码格：~a" condition)))))))

(define-user-command (code-cell-interrupt
                      :name "Interrupt the running code cell"
                      :command-table document-editor
                      :safety :read
                      :approval :never
                      :agent-callable :no)
    ()
  "中断当前文档正在运行的代码格。"
  (multiple-value-bind (frame pane session)
      (%document-editor-session-and-pane)
    (declare (ignore frame pane))
    (if (null session)
        (display-message "没有编辑中的文档。")
        (let* ((document (base:session-document session))
               (job (%code-cell-running-job document)))
          (cond
            ((null job)
             (display-message "当前没有正在运行的代码格。"))
            (t
             (setf (code-cell-job-cancel-requested job) t)
             (let ((worker (code-cell-job-worker job)))
               (when (and worker (eq (code-cell-job-phase job) :evaluating))
                 (with-noted-errors ("code-cell: interrupt worker for cancel")
                   (sb-thread:interrupt-thread
                    worker
                    (lambda ()
                      (error 'eikonal.editor.platform:eval-cancelled))))))
             (display-message "已请求中断当前代码格。")))))))

(define-user-command (code-cell-clear-output
                      :name "Clear code cell output"
                      :command-table document-editor
                      :safety :write
                      :approval :never
                      :undo-group t
                      :agent-callable :no)
    ()
  "清除光标所在代码格的输出。"
  (multiple-value-bind (frame pane session)
      (%document-editor-session-and-pane)
    (declare (ignore frame))
    (cond
      ((null session)
       (display-message "没有编辑中的文档。"))
      (t
       (let ((cell (%code-cell-at-caret session)))
         (cond
           ((null cell)
            (display-message "光标不在代码格里。"))
           (t
            (handler-case
                (let ((document (base:session-document session)))
                  (base:ensure-document-operation
                   session :clear-code-output :node cell)
                  (if (null (eikonal.code-cell:code-cell-output-nodes cell))
                      (display-message "这个代码格没有输出。")
                      (let* ((source (eikonal.code-cell:code-cell-source-node cell))
                             (new-cell (doc:make-block
                                        :code-cell (list source)
                                        :attributes (doc:node-attributes cell)))
                             (index (top-level-block-index document cell)))
                        (replace-top-level-block document index new-cell session)
                        (when pane
                          (refresh-after-structure-edit pane))
                        (display-message "已清除代码格输出。"))))
              (error (condition)
                (display-message "不能清除输出：~a" condition))))))))))

(defun %code-cell-insert-index (document caret)
  (let* ((path (doc:document-position-path caret))
         (offset (doc:document-position-offset caret))
         (count (doc:document-node-count document))
         (index (doc:document-position-index caret)))
    (if (or (zerop (length path))
            (and (= (length path) 1) (zerop offset)))
        (min index count)
        (min (1+ index) count))))

(define-user-command (insert-code-cell
                      :name "Insert code cell"
                      :command-table document-editor
                      :safety :write
                      :approval :never
                      :undo-group t
                      :agent-callable :no)
    ()
  "在光标处（或光标所在顶层块之后）插入一个空代码格。"
  (multiple-value-bind (frame pane session)
      (%document-editor-session-and-pane)
    (declare (ignore frame))
    (if (null session)
        (display-message "没有编辑中的文档。")
        (handler-case
            (let* ((document (base:session-document session))
                   (caret (base:view-state-caret (base:session-view-state session)))
                   (index (%code-cell-insert-index document caret))
                   (id (eikonal.code-cell:next-code-cell-id document))
                   (cell (eikonal.code-cell:make-code-cell-block
                          "" :language "lisp" :session "default" :id id))
                   (position (doc:make-document-position index 0)))
              (base:ensure-document-operation
               session :insert-code-cell :node cell)
              (base:session-edit session :insert-block
                                 :range (doc:make-document-range position position)
                                 :nodes (list cell))
              (when pane
                (document-surface-set-caret
                 pane (doc:make-document-position-path (vector index 0 0) 0))
                (refresh-after-structure-edit pane))
              (display-message "已插入代码格 ~a。" id))
          (error (condition)
            (display-message "没有插入代码格：~a" condition))))))

(set-key 'code-cell-run 'document-editor
         '((#\c :control) (#\c :control)))

(setf *document-block-action-hook* #'%code-cell-run-button-click)
