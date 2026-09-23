;;; 为 PROG1 定义缩进自动机，并一并注册给 MULTIPLE-VALUE-PROG1、
;;; MULTIPLE-VALUE-CALL、UNWIND-PROTECT、WHEN、UNLESS。
(cl:in-package #:eikonal.syntax.common.lisp)

(define-indentation-automaton compute-prog1-indentations
  (tagbody
     (next)
     ;; The current wad is the operator.
     (maybe-assign-indentation 1 4)
     (next)
     ;; The current wad ought to be the first form to be indented a
     ;; bit more.
     (maybe-assign-indentation 4 2)
     (compute-form-indentation current-wad nil client)
     (next)
   form
     ;; We should now be among the remaining forms.
     (maybe-assign-indentation 2 2)
     (compute-form-indentation current-wad nil client)
     (next)
     (go form)))

(define-form-indentation-method
    ('#:common-lisp '#:prog1) compute-prog1-indentations)

(define-form-indentation-method
    ('#:common-lisp '#:multiple-value-prog1) compute-prog1-indentations)

(define-form-indentation-method
    ('#:common-lisp '#:multiple-value-call) compute-prog1-indentations)

(define-form-indentation-method
    ('#:common-lisp '#:unwind-protect) compute-prog1-indentations)

(define-form-indentation-method
    ('#:common-lisp '#:when) compute-prog1-indentations)

(define-form-indentation-method
    ('#:common-lisp '#:unless) compute-prog1-indentations)
