;;;; 包 EIKONAL.MATH.CHEMISTRY：化学式与反应式记号。
(cl:defpackage #:eikonal.math.chemistry
  (:use #:common-lisp #:eikonal.math.base)
  (:export
   #:formula
   #:reaction
   #:rxn
   #:isotope
   #:iso
   #:state
   #:charge
   #:chg
   #:*chemistry-commands*
   #:chemistry-command-names
   #:chemistry-command-p))
