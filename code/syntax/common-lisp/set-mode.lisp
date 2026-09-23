;;; 把视图切换到 Common Lisp 模式：分析器换成 cache，
;;; 视图类改为 common-lisp-view。
(cl:in-package #:eikonal.syntax.common.lisp)

(defun set-common-lisp-mode (view)
  (change-class (base:analyzer view) 'cache)
  (change-class view 'common-lisp-view))
