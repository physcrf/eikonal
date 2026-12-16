;;;; 包 EIKONAL.MATH.TENSOR：张量指标记号。
(cl:defpackage #:eikonal.math.tensor
  (:use #:common-lisp #:eikonal.math.base)
  (:export
   #:tensor
   #:tens
   #:tensor-product
   #:tprod
   #:*tensor-commands*
   #:tensor-command-names
   #:tensor-command-p))
