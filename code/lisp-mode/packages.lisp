;;; Package for the core-shipped host Common Lisp major mode.
(cl:defpackage #:eikonal.lisp-mode
  (:use #:common-lisp)
  (:local-nicknames
   (#:base #:eikonal.base)
   (#:doc  #:eikonal.document)
   (#:theme #:eikonal.theme))
  (:export
   #:lisp-mode
   #:read-buffer-form
   #:buffer-package-from-text
   #:refresh-buffer-package
   #:font-lock-buffer))
