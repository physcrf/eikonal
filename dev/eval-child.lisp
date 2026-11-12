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

(defun basic-eval (form package)
  "Bare-CL fallback for :PROFILE :CORE; the workspace path reuses EVAL-FORM."
  (let ((start (get-internal-real-time))
        (condition nil)
        (values nil)
        (output ""))
    (handler-case
        (handler-bind ((error (lambda (caught)
                                (unless condition
                                  (setf condition caught)))))
          (setf output
                (with-output-to-string (stream)
                  (let ((*standard-output* stream)
                        (*error-output* stream)
                        (*package* package))
                    (setf values (multiple-value-list (eval form)))))))
      (error (caught)
        (unless condition
          (setf condition caught))))
    (list :status (if condition :failed :ok)
          :values (mapcar (lambda (value) (format nil "~s" value)) values)
          :printed (if values
                       (format nil "~{~a~^~%~}"
                               (mapcar (lambda (value) (format nil "~s" value))
                                       values))
                       "")
          :output output
          :condition (condition-plist condition)
          :restarts nil
          :backtrace nil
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
                                  :thread :worker)))
            (write-response response-path (funcall result-plist result)))
          (write-response response-path (basic-eval form target-package))))))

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
             :backtrace nil
             :warnings nil
             :image (list :generation 0 :core-id nil :source-hash nil
                          :stale nil :profile :core :loaded-systems nil)
             :duration-ms 0
             :source :child)))))
(sb-ext:quit :unix-status 0)
