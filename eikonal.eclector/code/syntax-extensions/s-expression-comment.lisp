(cl:defpackage #:eikonal.eclector.syntax.extensions.s.expression.comment (:nicknames #:eclector.syntax-extensions.s-expression-comment)
  (:use
   #:cl)

  (:export
   #:s-expression-comment))

(cl:in-package #:eclector.syntax-extensions.s-expression-comment)

(defun s-expression-comment (stream sub-char parameter)
  (declare (ignore sub-char))
  (let* ((client eikonal.eclector.base:*client*)
         (suppress (eikonal.eclector.reader:state-value client '*read-suppress*))
         (count (if (null parameter) 1 parameter)))
    (flet ((discard ()
             (loop repeat count do (eikonal.eclector.reader:read stream t nil t))))
      (setf eikonal.eclector.reader:*skip-reason* :s-expression-comment)
      (if suppress
          (discard)
          (eikonal.eclector.reader:call-with-state-value
           client #'discard '*read-suppress* t))))
  (values))
