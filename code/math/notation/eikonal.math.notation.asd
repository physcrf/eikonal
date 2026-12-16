;;;; eikonal.math.notation -- 通用数学记号（括号、范数、量级、不等于）。
;;;;
;;;; 这一层放「不属于任何学科」的记号：物理、化学、概率都要用。命令是普通函数，
;;;; 只建在 eikonal.math.base 的基本构造器上，返回基本节点；页面里存的是展开式。
(defsystem "eikonal.math.notation"
  :version "1.0.0"
  :license "BSD"
  :description "通用数学记号：qty/abs/norm/order/ne（建在 base 的基本命令上）"
  :depends-on ("eikonal.math.base"
               ;; 页面构造器登记（DEFINE-PAGE-OPERATOR）。
               "eikonal.page")
  :serial t
  :components ((:file "packages")
               (:file "notation")))
