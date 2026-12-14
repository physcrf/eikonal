;;;; eikonal.math.physics -- 物理命令（仿 LaTeX physics 包），建在 eikonal.math.base
;;;; 的基本命令上：命令是普通函数，用 base 的构造器（SEQ/VAR/FRAC/SUP/DELIM/…）
;;;; 返回基本节点，因此排版与 LaTeX 导出都不需要新方法。
(defsystem "eikonal.math.physics"
  :version "1.0.0"
  :license "BSD"
  :description "物理学的常用数学命令（仿 LaTeX physics）：qty/abs/norm/dv/pdv/bra/ket/braket/ev/mel/Tr/comm/..."
  :depends-on ("eikonal.math.base"
               ;; 页面构造器登记（DEFINE-PAGE-OPERATOR）。
               "eikonal.page")
  :serial t
  :components ((:file "packages")
               (:file "physics")))
