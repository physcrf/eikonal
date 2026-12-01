;;; Package for the core-shipped host Common Lisp major mode.
(cl:defpackage #:eikonal.lisp-mode
  (:use #:common-lisp)
  (:local-nicknames
   (#:base #:eikonal.base)
   (#:edit #:eikonal.text.editing)
   (#:doc  #:eikonal.document)
   (#:theme #:eikonal.theme))
  (:export
   #:lisp-mode
   #:read-buffer-form
   #:buffer-package-from-text
   #:refresh-buffer-package
   #:source-form-index
   #:definition-name
   #:definition-operator-p
   #:%skip-trivia
   #:%skip-block-comment
   #:font-lock-buffer))
