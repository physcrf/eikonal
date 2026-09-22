(cl:defpackage #:eikonal.clouseau (:nicknames #:clouseau)
  (:use #:clim-lisp #:clim)
  ;; INSPECT is inherited from COMMON-LISP where SBCL locks it; shadow it so
  ;; that eikonal.clouseau:INSPECT is a fresh, definable symbol.
  (:shadow #:inspect)
  (:export #:inspect))
