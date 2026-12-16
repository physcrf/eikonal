;;;; eikonal.math.chemistry -- 化学式与反应式记号。
;;;;
;;;; 化学式/反应式写成字符串解析成基本节点（直立的元素符号 + 下标 + 上标电荷）；
;;;; 同位素与物态有单独的命令。只建在 eikonal.math.base 上。
(defsystem "eikonal.math.chemistry"
  :version "1.0.0"
  :license "BSD"
  :description "化学记号：formula/reaction/isotope/state/charge"
  :depends-on ("eikonal.math.base"
               "eikonal.page")
  :serial t
  :components ((:file "packages")
               (:file "chemistry")))
