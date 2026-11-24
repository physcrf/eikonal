;;; 页面 codec 的“这种存储装不下块”特化。
;;;
;;; 泛函数在 eikonal.page；TEXT-DOCUMENT 类在 base，页面系统在 base 之前加载，
;;; 所以这条方法留在 base（PB1 Phase C 的显式环切口）。
(cl:in-package #:eikonal.base)

(defmethod eikonal.page:document-block-capable-p ((document text-document))
  (declare (ignore document))
  nil)
