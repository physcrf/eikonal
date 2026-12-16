;;;; eikonal.math.linear -- 向量/矩阵运算记号。
;;;;
;;;; 转置、逆、行列式、秩、点积、叉积。只建在 eikonal.math.base 上。
(defsystem "eikonal.math.linear"
  :version "1.0.0"
  :license "BSD"
  :description "向量/矩阵运算：transpose/inverse/determinant/rank/dot/cross"
  :depends-on ("eikonal.math.base"
               "eikonal.page")
  :serial t
  :components ((:file "packages")
               (:file "linear")))
