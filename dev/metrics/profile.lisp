;;; PROFILE --- sb-sprof on one FORM (LD1.6).
;;;
;;;   FORM='(…)' MODE=cpu sbcl --non-interactive --load dev/metrics/profile.lisp
(cl:in-package #:cl-user)
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(require :sb-sprof)
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor.api" :silent t))

(let* ((text (uiop:getenv "FORM"))
       (mode (intern (string-upcase (or (uiop:getenv "MODE") "cpu")) :keyword))
       (form (and text (plusp (length text))
                  (read-from-string text))))
  (unless form
    (format t "~&用法：FORM='(form)' MODE=cpu|alloc~%")
    (uiop:quit 2))
  (format t "~&=== profile ~(~a~)：~s ===~%" mode form)
  (sb-sprof:with-profiling (:max-samples 5000
                            :sample-interval 0.001
                            :mode mode
                            :report :flat
                            :loop nil)
    (eval form))
  (uiop:quit 0))
