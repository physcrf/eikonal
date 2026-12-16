;;;; 包 EIKONAL.MATH.CALCULUS：微分与向量微积分。
;;;;
;;;; 命令只从 EIKONAL.MATH.BASE 取基本构造器。DIVERGENCE 的短别名 DIV 只在
;;;; Lisp 侧用；LaTeX 导出仍由节点决定（∇·），不会变成 \div（除号）。
(cl:defpackage #:eikonal.math.calculus
  (:use #:common-lisp #:eikonal.math.base)
  (:export
   ;; 微分
   #:dd
   #:dv
   #:pdv
   ;; 向量微积分
   #:grad
   #:divergence
   #:div
   #:curl
   #:rot
   #:laplacian
   #:lap
   ;; 命令表（补全/文档用）
   #:*calculus-commands*
   #:calculus-command-names
   #:calculus-command-p))
