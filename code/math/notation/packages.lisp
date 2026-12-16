;;;; 包 EIKONAL.MATH.NOTATION：通用数学记号。
;;;;
;;;; 与 calculus/quantum 等领域包分开：本包是「通用记号」——括号、范数、量级、
;;;; 不等于。命令仍然只从 EIKONAL.MATH.BASE 取基本构造器。
(cl:defpackage #:eikonal.math.notation
  (:use #:common-lisp #:eikonal.math.base)
  ;; ABS 与 COMMON-LISP:ABS 同名；本包要的是 LaTeX 的 \abs（自适应绝对值）。
  (:shadow #:abs)
  (:export
   ;; 括号与范数
   #:qty
   #:q
   #:abs
   #:norm
   ;; 量级与关系
   #:order
   #:ord
   #:ne
   ;; 命令表（补全/文档用）
   #:*notation-commands*
   #:notation-command-names
   #:notation-command-p))
