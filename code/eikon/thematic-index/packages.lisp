;;; Eikonal thematic-index provider.
(defpackage #:eikonal.thematic-index
  (:use #:common-lisp)
  (:local-nicknames
   (#:api #:eikonal.editor.api)
   (#:doc #:eikonal.document))
  (:export #:index-term
           #:thematic-index
           #:index-entry
           #:make-index-entry
           #:index-entry-term
           #:index-entry-sort-key
           #:index-entry-p))
