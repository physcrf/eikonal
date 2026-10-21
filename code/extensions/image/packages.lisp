;;; 图片扩展的包：image-object 是一个缓冲区 item，也是一个行内对象。
(cl:in-package #:cl-user)

(defpackage #:eikonal.image
  (:use #:common-lisp)
  (:local-nicknames
   (#:base #:eikonal.base)
   (#:clim-base #:eikonal.editor.base))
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
