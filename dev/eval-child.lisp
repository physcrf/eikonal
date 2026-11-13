;;; eval-child.lisp --- one-shot child image for EVAL-FORM (:CHILD).
;;;
;;; The parent writes a request plist to EIKONAL_EVAL_REQUEST and waits for a
;;; response plist at EIKONAL_EVAL_RESPONSE.  The child never shares memory with
;;; the editor: it either loads the workspace (eikonal.editor) or stays a bare
;;; CL image.  Everything it prints to stdout/stderr is diagnostic only; the
;;; structured answer is the response file.
(cl:in-package #:cl-user)

(defun env (name)
  (let ((value (sb-ext:posix-getenv name)))
    (and value (plusp (length value)) value)))

(defun read-request (path)
  (with-open-file (in path :direction :input :external-format :utf-8)
    (let ((*read-eval* nil))
      (read in nil nil))))

(defun write-response (path plist)
  (when path
    (with-open-file (out path :direction :output :if-exists :supersede
                              :external-format :utf-8)
      (let ((*print-circle* t)
            (*print-readably* t)
            (*print-pretty* nil))
        (write plist :stream out)
        (terpri out)))))

(defun condition-plist (condition)
  (when condition
    (list :class (string-downcase
                  (symbol-name (class-name (class-of condition))))
          :message (princ-to-string condition)
          :code "EVAL_FAILED")))

;;; RP1 A2: the bare :CORE child has no eikonal.editor, so it carries its own
;;; structured frames/restarts instead of borrowing EVAL-BACKTRACE.

(defun probe (thunk)
  (handler-case (funcall thunk) (error () nil)))

(defun debug-frame-plist (frame index)
  (let ((debug-fun (probe (lambda () (sb-di:frame-debug-fun frame))))
        (location (probe (lambda () (sb-di:frame-code-location frame)))))
    (list :index index
          :function (and debug-fun
                         (probe (lambda ()
                                  (princ-to-string
                                   (sb-di:debug-fun-name debug-fun)))))
          :source (and location
                       (not (sb-di:code-location-unknown-p location))
                       (probe (lambda ()
                                (sb-di:debug-source-namestring
                                 (sb-di:code-location-debug-source location)))))
          :line nil
          :form (and location
                     (not (sb-di:code-location-unknown-p location))
                     (probe (lambda ()
                              (sb-di:code-location-form-number location)))))))

(defun child-backtrace (&key (limit 20))
  (handler-case
      (let ((frames '())
            (frame (sb-di:top-frame)))
        (dotimes (index limit (nreverse frames))
          (unless frame
            (return (nreverse frames)))
          (push (debug-frame-plist frame index) frames)
          (setf frame (probe (lambda () (sb-di:frame-down frame))))))
    (error () nil)))

(defun child-restarts (condition)
  (let ((seen '()) (result '()))
    (dolist (restart (probe (lambda () (compute-restarts condition))))
      (let ((raw (probe (lambda () (restart-name restart)))))
        (when raw
          (let ((name (if (keywordp raw)
                          raw
                          (intern (symbol-name raw) :keyword))))
            (unless (member name seen :test #'eq)
              (push name seen)
              (push (list :name name
                          :label (string-capitalize (symbol-name name))
                          :description (princ-to-string restart))
                    result))))))
    (nreverse result)))

(defun find-child-restart (designator condition)
  (let ((wanted (string designator)))
    (find-if (lambda (restart)
               (let ((name (probe (lambda () (restart-name restart)))))
                 (and name (string-equal wanted (symbol-name name)))))
             (probe (lambda () (compute-restarts condition))))))

(defun basic-eval (form package restart)
  "Bare-CL fallback for :PROFILE :CORE; the workspace path reuses EVAL-FORM."
  (let ((start (get-internal-real-time))
        (condition nil)
        (restarts nil)
        (backtrace nil)
        (invoked nil)
        (values nil)
        (output ""))
    (handler-case
        (handler-bind ((error (lambda (caught)
                                (unless condition
                                  (setf condition caught
                                        restarts (child-restarts caught)
                                        backtrace (child-backtrace))
                                  (when restart
                                    (let ((found (find-child-restart restart caught)))
                                      (when found
                                        (setf invoked t)
                                        (invoke-restart found))))))))
          (setf output
                (with-output-to-string (stream)
                  (let ((*standard-output* stream)
                        (*error-output* stream)
                        (*package* package))
                    (setf values (multiple-value-list (eval form)))))))
      (error (caught)
        (unless condition
          (setf condition caught))
        (setf invoked nil)))
    (list :status (if (and condition (not invoked)) :failed :ok)
          :values (mapcar (lambda (value) (format nil "~s" value)) values)
          :printed (if values
                       (format nil "~{~a~^~%~}"
                               (mapcar (lambda (value) (format nil "~s" value))
                                       values))
                       "")
          :output output
          :condition (condition-plist condition)
          :restarts restarts
          :backtrace backtrace
          :warnings nil
          :image (list :generation 0 :core-id nil :source-hash nil
                       :stale nil :profile :core :loaded-systems nil)
          :duration-ms (round (* 1000 (/ (- (get-internal-real-time) start)
                                         internal-time-units-per-second)))
          :source :child)))

(defun run (request-path response-path)
  (let* ((request (and request-path (read-request request-path)))
         (form-text (getf request :form-text))
         (package-name (getf request :package))
         (restart (getf request :restart))
         (profile (or (getf request :profile) :workspace)))
    (when (eq profile :workspace)
      (load (merge-pathnames "child-bootstrap.lisp" *load-truename*))
      (handler-bind ((warning #'muffle-warning))
        (ql:quickload "eikonal.editor" :silent t)))
    ;; Resolve the package only after the workspace exists; a fresh child has
    ;; no EIKONAL.* packages before QUICKLOAD.
    (let* ((target-package (or (find-package package-name) *package*))
           (*package* target-package)
           (*read-eval* nil)
           (form (read-from-string form-text))
           (editor (find-package '#:eikonal.editor.base)))
      (if editor
          (let* ((eval-form (symbol-function (find-symbol "EVAL-FORM" editor)))
                 (result-plist (symbol-function
                                (find-symbol "EVAL-RESULT-PLIST" editor)))
                 (result (funcall eval-form form
                                  :source :child
                                  :caller :agent
                                  :package target-package
                                  :thread :worker
                                  :restart restart)))
            (write-response response-path (funcall result-plist result)))
          (write-response response-path (basic-eval form target-package restart))))))

(let* ((request-path (env "EIKONAL_EVAL_REQUEST"))
       (response-path (env "EIKONAL_EVAL_RESPONSE")))
  (handler-case
      (run request-path response-path)
    (error (condition)
      (write-response
       response-path
       (list :status :failed
             :values nil
             :printed ""
             :output ""
             :condition (condition-plist condition)
             :restarts nil
             :backtrace (child-backtrace)
             :warnings nil
             :image (list :generation 0 :core-id nil :source-hash nil
                          :stale nil :profile :core :loaded-systems nil)
             :duration-ms 0
             :source :child)))))
(sb-ext:quit :unix-status 0)
