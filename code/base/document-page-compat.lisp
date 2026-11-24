;;; 页面 codec 的“这种存储装不下块”特化。
;;;
;;; 泛函数在 eikonal.page；TEXT-DOCUMENT 类在 base，页面系统在 base 之前加载，
;;; 所以这条方法留在 base（PB1 Phase C 的显式环切口）。
(cl:in-package #:eikonal.base)

(defmethod eikonal.page:document-block-capable-p ((document text-document))
  (declare (ignore document))
  nil)


;;; 页面形式的历史入口：EF1 写出的形式是 (eikonal.base:document …)。页面类现在
;;; 住在 eikonal.page，这个函数保留 base 的符号/导出，供写盘与旧页面读取。
(defun document (&rest elements)
  "造一个页面（EIKONAL.PAGE:DOCUMENT 的兼容入口）。"
  (apply #'eikonal.page:document elements))

(eikonal.page:define-page-operator 'eikonal.base:document
                                   :provider :core
                                   :documentation "造一个页面（base 兼容入口）。")
