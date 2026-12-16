;;;; 包 EIKONAL.MATH.QUANTUM：Dirac 记号与量子算符。
;;;;
;;;; 只从 EIKONAL.MATH.BASE 取基本构造器。TRACE 与 COMMON-LISP:TRACE 同名：
;;;; 本包要的是 LaTeX physics 的迹算符（tr 默认小写，tr* 大写，:STYLE 仍可选）。
(cl:defpackage #:eikonal.math.quantum
  (:use #:common-lisp #:eikonal.math.base)
  (:shadow #:trace)
  (:export
   ;; Dirac 记号
   #:bra
   #:ket
   #:braket
   #:expval
   #:expval*
   #:ev
   #:ev*
   #:mel
   ;; 算符名与对易子
   #:tr
   #:tr*
   #:trace
   #:trace*
   #:comm
   #:acomm
   ;; 命令表（补全/文档用）
   #:*quantum-commands*
   #:quantum-command-names
   #:quantum-command-p))
