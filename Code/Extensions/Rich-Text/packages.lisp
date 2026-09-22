(cl:defpackage #:eikonal.rich.text (:nicknames #:second-climacs-rich-text)
  (:use
   #:common-lisp)

  (:local-nicknames
   (#:clim-base #:second-climacs-clim-base)
   (#:base      #:second-climacs-base))

  (:export
   #:rich-text
   #:make-rich-text
   #:rich-text-text
   #:rich-text-attributes
   #:insert-rich-text))
