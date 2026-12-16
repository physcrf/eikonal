;;; 页面 codec 的“这种存储装不下块”特化。
;;;
;;; 泛函数在 eikonal.page；TEXT-DOCUMENT 类在 base，页面系统在 base 之前加载，
;;; 所以这条方法留在 base（PB1 Phase C 的显式环切口）。
(cl:in-package #:eikonal.base)

(defmethod eikonal.page:document-block-capable-p ((document text-document))
  (declare (ignore document))
  nil)


;;; Lisp 侧的 base 页面构造入口；页面文件里写 `(document …)`，不是这个符号。
(defun document (&rest elements)
  "造一个页面（EIKONAL.PAGE:DOCUMENT 的 Lisp 入口）。"
  (apply #'eikonal.page:document elements))
