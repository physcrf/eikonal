;;;; eikonal.math.quantum -- Dirac 记号与量子算符。
;;;;
;;;; bra/ket/braket/ev/mel、迹与对易子。命令是普通函数，只建在
;;;; eikonal.math.base 上，返回基本节点。
(defsystem "eikonal.math.quantum"
  :version "1.0.0"
  :license "BSD"
  :description "Dirac 记号与算符：bra/ket/braket/ev/mel/tr/tr*/comm/acomm"
  :depends-on ("eikonal.math.base"
               "eikonal.page")
  :serial t
  :components ((:file "packages")
               (:file "quantum")))
