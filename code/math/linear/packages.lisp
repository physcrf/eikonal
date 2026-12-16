;;;; 包 EIKONAL.MATH.LINEAR：向量/矩阵运算记号。
(cl:defpackage #:eikonal.math.linear
  (:use #:common-lisp #:eikonal.math.base)
  (:export
   #:transpose
   #:trans
   #:inverse
   #:inv
   #:determinant
   #:rank
   #:rk
   #:dot
   #:cross
   #:*linear-commands*
   #:linear-command-names
   #:linear-command-p))
