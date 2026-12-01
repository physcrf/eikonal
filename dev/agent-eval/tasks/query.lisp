;;; tasks/query.lisp --- AE1 query group.
(in-package #:eikonal.agent-eval)

(defparameter *query-source* "(in-package :cl-user)

(defun query-alpha (x)
  (+ x 1))

(defun query-beta () :beta)
")

(add-task
 (make-task
  :name "lisp-state" :group :query :needs :editor
  :setup (list (lambda ()
                 (setf *current-file* (prepare-file "query-state.txt" "state probe\n"))))
  :call (lambda () (tool-call :lisp-state '()))
  :expect (lambda (row)
            (if (or (getf row :document) (getf row :buffer) (getf row :view))
                (values t nil)
                (values nil (format nil "lisp-state 没有 document/buffer/view：~s" row))))))

(add-task
 (make-task
  :name "lisp-describe" :group :query :needs :headless
  :call (lambda () (tool-call :lisp-describe (list :name "CAR")))
  :expect (lambda (row)
            (if (search "CAR" (or (getf row :name) "") :test #'char-equal)
                (values t nil)
                (values nil (format nil "~s" row))))))

(add-task
 (make-task
  :name "source-outline" :group :query :needs :editor
  :setup (list (lambda ()
                 (setf *current-file* (prepare-file "query-forms.lisp" *query-source*))))
  :call (lambda ()
          (tool-call :lisp-source-outline (list :path (namestring *current-file*))))
  :expect (lambda (row)
            (let ((names (mapcar (lambda (form) (getf form :name))
                                 (getf row :forms))))
              (if (and (= (length names) 3)
                       (equal names '("CL-USER" "QUERY-ALPHA" "QUERY-BETA")))
                  (values t nil)
                  (values nil (format nil "names=~s" names)))))))
