(cl:defpackage #:eikonal.rich.text 
  (:use
   #:common-lisp)

  (:local-nicknames
   (#:clim-base #:eikonal.clim.base)
   (#:base      #:eikonal.base))

  (:export
   #:rich-text
   #:make-rich-text
   #:rich-text-text
   #:rich-text-attributes
   #:insert-rich-text))
