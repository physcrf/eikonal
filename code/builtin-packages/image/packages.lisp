;;; 包 EIKONAL.IMAGE：图片既是缓冲区 item，也是 document 对象。编辑器侧符号来自
;;; EIKONAL.API；CLIM 提供位图/pattern 类型。
(defpackage #:eikonal.image
  (:use #:common-lisp)
  (:local-nicknames
   ;; 图片对象只需要公共 API 与 CLIM 的绘图/位图类型。
   (#:api #:eikonal.api))

  (:export
   #:image-object
   #:make-image
   #:make-image-from-bytes
   #:image-object-source
   #:image-object-format
   #:image-object-bytes-p
   #:image-object-alt
   #:image-object-pattern
   #:refresh-image-object
   #:image-object-candidate-path
   #:image-object-at-point
   #:item-at-point))
