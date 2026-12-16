;;;; eikonal.math.calculus -- 微分与向量微积分记号。
;;;;
;;;; 导数（dd/dv/pdv）与向量微积分（grad/divergence/curl/laplacian）。
;;;; 命令是普通函数，只建在 eikonal.math.base 上，返回基本节点。
(defsystem "eikonal.math.calculus"
  :version "1.0.0"
  :license "BSD"
  :description "微分与向量微积分：dd/dv/pdv/grad/divergence/curl/laplacian"
  :depends-on ("eikonal.math.base"
               "eikonal.page")
  :serial t
  :components ((:file "packages")
               (:file "calculus")))
