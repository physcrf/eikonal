(cl:defpackage #:eikonal.syntax.common.lisp 
  (:use
   #:common-lisp)

  (:shadow
   #:package-name #:symbol-name)

  (:local-nicknames
   (#:edit     #:eikonal.text.editing)
   (#:edit.exp #:eikonal.text.editing.expression)
   (#:ip       #:eikonal.incrementalist)

   (#:base     #:eikonal.base))

  (:export
   #:line-length
   #:item
   #:common-lisp-view
   #:set-common-lisp-mode
   #:view

   #:indent-line

   #:fill-paragraph

   #:print-wad-tree
   #:first-top-level-wad))
