;;;; 生成 golden PNG；只在有意改变外观时手动跑。
;;;;
;;;;   sbcl --non-interactive --load tests/generate-goldens.lisp
(cl:in-package #:cl-user)

(load (merge-pathnames "../../eikonal/dev/bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (asdf:load-system "eikonal.export")
  (asdf:load-system "eikonal.export/tests"))

(let ((directory eikonal.export.tests::*golden-directory*))
  (ensure-directories-exist directory)
  (dolist (case (eikonal.export.tests::golden-cases))
    (let ((pathname (merge-pathnames (format nil "~a.png" (car case)) directory)))
      (eikonal.export.tests::export-golden (cdr case) pathname)
      (format t "~&~a -> ~a~%" (car case) pathname))))
(format t "~&GOLDENS-WRITTEN~%")
