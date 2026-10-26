;;;; Image package: an image as one buffer item and one document object.
;;;;
;;;; Decoding is deferred to first measure/draw, so reading a document does not
;;;; require the bitmap reader or the image file to be present.  A missing image
;;;; draws a placeholder and still saves back its source.
(defsystem "eikonal.image"
  :license "BSD"
  ;; 对象插件只依赖公共 API 与 CLIM 的位图/绘图类型。
  :depends-on ("eikonal.api"
               "eikonal.clim")
  :serial t
  :components ((:file "packages")
               (:file "image")))
