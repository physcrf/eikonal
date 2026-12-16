;;;; eikonal.math.units -- 物理量、单位与数字写法。
;;;;
;;;; 不是 LaTeX siunitx 的镜像：API 是 Lisp 的（数量 + 单位字符串），
;;;; 命令是普通函数，只建在 eikonal.math.base 上，返回基本节点。
(defsystem "eikonal.math.units"
  :version "1.0.0"
  :license "BSD"
  :description "物理量、单位与数字写法：quantity/unit/scientific/angle/uncertain"
  :depends-on ("eikonal.math.base"
               "eikonal.page")
  :serial t
  :components ((:file "packages")
               (:file "units")))
