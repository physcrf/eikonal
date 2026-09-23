;;; NULL-ANALYZER：不做任何分析的分析器，它的更新方法什么都不做。
(cl:in-package #:eikonal.base)

;;; A NULL-ANALYZER is an analyzer that does no analysis.

(defclass null-analyzer (analyzer) ())

(defmethod update-analyzer-from-buffer ((analyzer null-analyzer) buffer)
  (declare (ignorable analyzer) (ignore buffer))
  nil)
