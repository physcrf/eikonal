;;; 为 Common Lisp 的 THE 定义缩进自动机（类型说明符加表单），
;;; 并注册其缩进方法。
(cl:in-package #:eikonal.syntax.common.lisp)

(define-indentation-automaton compute-the-indentations
  (tagbody
     (next)
     ;; The current wad is the operator.
     (maybe-assign-indentation 1 4)
     (next)
     ;; The current wad ought to be a type specifier.
     (maybe-assign-indentation 4 2)
     (compute-type-specifier-indentation current-wad nil client)
     (next)
   form
     (maybe-assign-indentation 2 2)
     (compute-form-indentation current-wad nil client)
     (next)
     ;; There should be just one form, but we indent any extraneous
     ;; expressions as forms.
     (go form)))

(define-form-indentation-method
    ('#:common-lisp '#:the) compute-the-indentations)
