(cl:defpackage #:eikonal.clim.view.fundamental 
  (:use
   #:common-lisp)

  (:local-nicknames
   (#:edit               #:eikonal.text.editing)
   (#:base               #:eikonal.base)
   (#:fundamental-syntax #:eikonal.syntax.fundamental)
   (#:clim-base          #:eikonal.clim.base))

  (:export
   #:fundamental-view
   #:display-lines
   ;; Measure the lines again after their text style changed (see the layout
   ;; engine in VIEW.LISP).  An extension that hands lines different fonts or
   ;; sizes calls this with the first line it changed.
   #:invalidate-layout
   #:text-style-function))
