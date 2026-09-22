(cl:defpackage #:eikonal.clim.view.fundamental (:nicknames #:second-climacs-clim-view-fundamental)
  (:use
   #:common-lisp)

  (:local-nicknames
   (#:edit               #:text.editing)
   (#:base               #:second-climacs-base)
   (#:fundamental-syntax #:second-climacs-syntax-fundamental)
   (#:clim-base          #:second-climacs-clim-base))

  (:export
   #:fundamental-view
   #:display-lines
   ;; Measure the lines again after their text style changed (see the layout
   ;; engine in VIEW.LISP).  An extension that hands lines different fonts or
   ;; sizes calls this with the first line it changed.
   #:invalidate-layout
   #:text-style-function))
