;;;; eikonal.math.tensor -- 张量指标记号。
;;;;
;;;; 只建在 eikonal.math.base 上：上/下指标用 SUP/SUB 包在基对象外，返回基本节点。
(defsystem "eikonal.math.tensor"
  :version "1.0.0"
  :license "BSD"
  :description "张量指标记号：tensor/上标下标、tensor-product"
  :depends-on ("eikonal.math.base"
               "eikonal.page")
  :serial t
  :components ((:file "packages")
               (:file "tensor")))
