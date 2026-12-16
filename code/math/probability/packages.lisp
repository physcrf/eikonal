;;;; 包 EIKONAL.MATH.PROBABILITY：概率与统计记号。
(cl:defpackage #:eikonal.math.probability
  (:use #:common-lisp #:eikonal.math.base)
  (:export
   #:expect
   #:variance
   #:covariance
   #:cov
   #:standard-deviation
   #:std
   #:probability
   #:prob
   #:conditional
   #:cprob
   #:normal
   #:binomial
   #:poisson
   #:uniform
   #:*probability-commands*
   #:probability-command-names
   #:probability-command-p))
