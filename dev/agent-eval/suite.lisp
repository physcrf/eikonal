;;; suite.lisp --- task DSL, assertions and offscreen frame for AE1.
;;;
;;; The suite is tool-level: a task calls the same PLATFORM-QUERY ops the agent
;;; tools expose, then asserts the result (and, for edits, the text/file/undo
;;; outcome).  It is not a model benchmark and not part of `make test`.

(defpackage #:eikonal.agent-eval
  (:use #:common-lisp)
  (:local-nicknames (#:doc #:eikonal.document))
  (:export #:run-suite))

(in-package #:eikonal.agent-eval)

(defparameter *suite-directory*
  (uiop:pathname-directory-pathname *load-truename*)
  "Directory of this file, so task loading does not depend on the caller's cwd.")

(defvar *tasks* '())
(defvar *frame* nil)
(defvar *state* nil)
(defvar *tool-calls* 0)
(defvar *current-file* nil)
(defvar *results* '())

(defun add-task (task)
  (setf *tasks* (append *tasks* (list task)))
  task)

(defun make-task (&key name group needs setup call teardown expect expect-error)
  (list :name name :group group :needs needs
        :setup setup :call call :teardown teardown
        :expect expect :expect-error expect-error))

(defun tool-call (op args)
  "Call one platform op; frame-local ops are handed to the frame thread."
  (incf *tool-calls*)
  (if (eikonal.editor.platform:platform-frame-local-op-p op)
      (eikonal.editor.platform:editor-call-on-frame
       *frame*
       (lambda () (eikonal.editor.platform:platform-query op args *frame*))
       :seconds 20)
      (eikonal.editor.platform:platform-query op args *frame*)))

(defun on-frame (thunk)
  (eikonal.editor.platform:editor-call-on-frame *frame* thunk :seconds 20))

(defun wait-until (predicate &key (seconds 20))
  (loop repeat (round (* seconds 200))
        until (funcall predicate)
        do (sleep 0.005))
  (funcall predicate))

(defun start-frame ()
  (when *frame*
    (return-from start-frame t))
  (let ((frame nil))
    (eikonal.clim.sys:make-process
     (lambda ()
       (setf frame (eikonal.editor.api:make-editor-frame))
       (eikonal.clim:run-frame-top-level frame))
     :name "eikonal agent-eval")
    (when (wait-until (lambda ()
                        (and frame
                             (eikonal.editor.api:editor-window frame)
                             (ignore-errors (eikonal.clim:frame-panes frame))))
                      :seconds 30)
      (setf *frame* frame)
      ;; The real run.sh startup registers the frame for socket/screenshot/eval;
      ;; this suite builds the frame directly, so do the same here.
      (ignore-errors (eikonal.editor.platform:register-eval-frame frame))
      (sleep 0.3)
      t)))

(defun stop-frame ()
  (when (and *frame* (eikonal.clim:frame-state *frame*))
    (ignore-errors (eikonal.clim:frame-exit *frame*))
    (ignore-errors
      (wait-until (lambda () (not (eikonal.clim:frame-state *frame*))) :seconds 5)))
  (when (and *frame* (eikonal.clim:frame-state *frame*))
    (ignore-errors
      (eikonal.clim:disown-frame (eikonal.clim:frame-manager *frame*) *frame*)))
  (setf *frame* nil))

(defun prepare-file (name content)
  "Write CONTENT under the eval state dir and open it; answer its path."
  (let ((path (merge-pathnames name *state*)))
    (with-open-file (out path :direction :output :if-exists :supersede
                              :external-format :utf-8)
      (write-string content out))
    (on-frame (lambda () (eikonal.editor.api:open-path (namestring path))))
    (sleep 0.1)
    path))

(defun read-file (path)
  (with-open-file (in path :external-format :utf-8)
    (with-output-to-string (out)
      (loop for character = (read-char in nil nil)
            while character
            do (write-char character out)))))

(defun document-for (path)
  (on-frame (lambda ()
              (eikonal.editor.platform:editor-edit-target
               (namestring path) *frame*))))

(defun buffer-text (path)
  (let ((document (document-for path)))
    (and document (doc:document-plain-text document))))

(defun revision-of (path)
  (let ((document (document-for path)))
    (and document (doc:document-revision document))))

(defun form-by-name (outline name)
  (find name (getf outline :forms)
        :key (lambda (form) (getf form :name))
        :test #'string-equal))

(defun expect-fields (row fields)
  (let ((bad (loop for (key expected) in fields
                   unless (equal (getf row key) expected)
                     collect (list key (getf row key) expected))))
    (if bad
        (values nil (format nil "字段不符：~s" bad))
        (values t nil))))

(defun expect-contains (row field needle)
  (let ((value (getf row field)))
    (if (and value (search needle (princ-to-string value) :test #'char-equal))
        (values t nil)
        (values nil (format nil "~a 里没有 ~s：~s" field needle value)))))

(defun run-task (task)
  (let ((name (getf task :name))
        (start (get-internal-real-time))
        (failures 0)
        (calls 0)
        (ok nil)
        (detail nil))
    (setf *tool-calls* 0
          *current-file* nil)
    (flet ((fail (text)
             (setf ok nil detail text)))
      (cond
        ((and (eq (getf task :needs) :editor) (null *frame*))
         (fail "ENVIRONMENT: offscreen frame 没有起来"))
        (t
         (handler-case
             (progn
               (dolist (thunk (getf task :setup))
                 (funcall thunk))
               (let ((result (funcall (getf task :call))))
                 (if (getf task :expect-error)
                     (if result
                         (fail (format nil "期望报错，实际返回 ~s" result))
                         (fail "期望报错，实际没有报错"))
                     (let ((expect (getf task :expect)))
                       (if expect
                           (multiple-value-setq (ok detail) (funcall expect result))
                           (setf ok t))))))
           (error (condition)
             (let ((text (princ-to-string condition)))
               (if (getf task :expect-error)
                   (if (search (getf task :expect-error) text :test #'char-equal)
                       (setf ok t)
                       (fail (format nil "报错内容不符：~a" text)))
                   (fail (format nil "~a" text)))))))))
    (ignore-errors (dolist (thunk (getf task :teardown)) (funcall thunk)))
    (setf calls *tool-calls*)
    (let* ((ms (round (* 1000.0 (/ (- (get-internal-real-time) start)
                                   internal-time-units-per-second))))
           (record (list :name name :group (getf task :group) :ok ok
                         :calls calls :ms ms :detail detail)))
      (push record *results*)
      (if ok
          (format t "~&@@@ 通过 ~a  [~a]  calls=~a  ~ams~%"
                  name (getf task :group) calls ms)
          (progn
            (incf failures)
            (format t "~&@@@ 失败 ~a  [~a]  ~@[~a~]~%" name (getf task :group) detail)))
      failures)))

(defun task-record (name)
  (find name *results* :key (lambda (record) (getf record :name))
                    :test #'string=))

(defun print-comparison ()
  (let ((source (task-record "source-replace-defun"))
        (manual (task-record "editor-edit-baseline")))
    (format t "~&@@@ 对比（tool-level，没有 model 数据）：~%")
    (when source
      (format t "  source replace: success=~a calls=~a ~ams~%"
              (getf source :ok) (getf source :calls) (getf source :ms)))
    (when manual
      (format t "  editor-edit replace_text: success=~a calls=~a ~ams~%"
              (getf manual :ok) (getf manual :calls) (getf manual :ms)))
    (unless (and source manual)
      (format t "  （对比任务缺失）~%"))))

(defun run-suite ()
  (setf *state* (uiop:ensure-directory-pathname (uiop:getenv "EIKONAL_STATE_DIR"))
        *results* '()
        *tasks* '())
  (ensure-directories-exist *state*)
  (load (merge-pathnames "tasks/query.lisp" *suite-directory*))
  (load (merge-pathnames "tasks/edit.lisp" *suite-directory*))
  (load (merge-pathnames "tasks/recovery.lisp" *suite-directory*))
  (load (merge-pathnames "tasks/session.lisp" *suite-directory*))
  (load (merge-pathnames "tasks/image.lisp" *suite-directory*))
  (let ((frame-up (start-frame))
        (failures 0))
    (unless frame-up
      (format t "~&@@@ 环境失败：offscreen frame 没有起来；编辑器任务会记为 ENVIRONMENT~%"))
    (dolist (task *tasks*)
      (incf failures (run-task task)))
    (setf *results* (nreverse *results*))
    (format t "~&@@@ MODEL-EVAL-SKIPPED: 没有模型凭据/预算，只跑 tool-level suite~%")
    (let ((total (length *results*)))
      (format t "~&@@@ 任务数 = ~a，失败 = ~a，工具调用 = ~a，墙钟 = ~ams~%"
              total failures
              (loop for record in *results* sum (getf record :calls))
              (loop for record in *results* sum (getf record :ms))))
    (print-comparison)
    (stop-frame)
    (ignore-errors
      (uiop:delete-directory-tree *state* :validate t))
    (if (zerop failures)
        (progn (format t "~&@@@ AGENT-EVAL-OK~%") t)
        (progn (format t "~&@@@ AGENT-EVAL-FAILED~%") nil))))
