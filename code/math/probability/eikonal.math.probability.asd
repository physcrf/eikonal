;;;; eikonal.math.probability -- 概率与统计记号。
;;;;
;;;; 期望/方差/协方差/概率/条件概率与几个常见分布的记号。只建在
;;;; eikonal.math.base 上；黑板体 E/P 用 base 的 MATHBB（核心字体能力）。
(defsystem "eikonal.math.probability"
  :version "1.0.0"
  :license "BSD"
  :description "概率与统计记号：expect/variance/covariance/probability/conditional/normal/..."
  :depends-on ("eikonal.math.base"
               "eikonal.page")
  :serial t
  :components ((:file "packages")
               (:file "probability")))
