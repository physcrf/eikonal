(cl:defpackage #:eikonal.clouseau 
  (:use #:eikonal.clim.lisp #:eikonal.clim)
  ;; INSPECT is inherited from COMMON-LISP where SBCL locks it; shadow it so
  ;; that eikonal.clouseau:INSPECT is a fresh, definable symbol.
  (:shadow #:inspect)
  (:export #:inspect))
