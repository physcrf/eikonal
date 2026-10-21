;;;; Image extension: an image as one buffer item and one document object.
;;;;
;;;; Decoding is deferred to first measure/draw, so reading a document does not
;;;; require the bitmap reader or the image file to be present.  A missing image
;;;; draws a placeholder and still saves back its source.
(defsystem "eikonal.image"
  :depends-on ("eikonal.editor.base"
               "eikonal.clim"
               "eikonal.base"
               "eikonal.cluffer")
  :serial t
  :components ((:file "packages")
               (:file "image")))
