;;; RUN --- load dev/repro scenarios and report failures (LD1.2).
;;;
;;;   sbcl --non-interactive --disable-debugger --load dev/repro/run.lisp
;;;   FILE=edit-context sbcl ... --load dev/repro/run.lisp
;;;
;;; No locks, no fresh processes: scenarios share one image, like the old
;;; audits.  A failure prints `@@@ 失败 [file] check` and the process exits 1.
(cl:in-package #:cl-user)

(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.base" :silent t))
(load (merge-pathnames "scenario.lisp" *load-truename*))

(defun %repro-directory ()
  (uiop:pathname-directory-pathname *load-truename*))

(defun %dated-scenario-p (name)
  "Scenarios are `YYYY-MM-DD-slug.lisp`; the old GT1 scripts are standalone."
  (and (>= (length name) 11)
       (every #'digit-char-p (subseq name 0 4))
       (char= #\- (char name 4))))

(defun %scenario-files ()
  (let ((requested (uiop:getenv "FILE"))
        (all (sort (directory (merge-pathnames "*.lisp" (%repro-directory)))
                   #'string< :key #'namestring)))
    (remove-if
     (lambda (path)
       (let ((name (file-namestring path)))
         (or (not (%dated-scenario-p name))
             (and requested
                  (plusp (length requested))
                  (not (or (string-equal requested name)
                           (string-equal requested
                                         (pathname-name path))
                           (search requested name :test #'char-equal)))))))
     all)))

(let ((failures 0)
      (passed 0))
  (dolist (file (%scenario-files))
    (format t "~&@@@ 场景 [~a]~%" (file-namestring file))
    (handler-case
        (progn (load file) (incf passed))
      (eikonal.repro:scenario-failure (condition)
        (incf failures)
        (format t "~&@@@ 失败 [~a] ~a~@[ — ~a~]~%"
                (or (eikonal.repro:scenario-failure-file condition)
                    (file-namestring file))
                (or (eikonal.repro:scenario-failure-check condition) "?")
                (eikonal.repro:scenario-failure-detail condition)))
      (error (condition)
        (incf failures)
        (format t "~&@@@ 失败 [~a] 场景异常：~a~%"
                (file-namestring file) condition))))
  (format t "~&@@@ REPRO 通过 ~d，失败 ~d（共 ~d 个文件）~%"
          passed failures (length (%scenario-files)))
  (uiop:quit (if (zerop failures) 0 1)))
