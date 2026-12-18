;;; 包 EIKONAL.IMAGE：图片既是缓冲区 item，也是 document 对象。编辑器侧符号来自
;;; EIKONAL.API；CLIM 提供位图/pattern 类型。
(defpackage #:eikonal.image
  (:use #:common-lisp)
  (:local-nicknames
   ;; 图片对象只需要公共 API 与 CLIM 的绘图/位图类型。
   (#:api #:eikonal.editor.api))

  (:export
   #:image-object
   #:make-image
   #:image
   #:make-image-from-bytes
   #:image-object-source
   #:image-object-resolved-source
   #:image-object-format
   #:image-object-bytes-p
   #:image-object-alt
   #:image-object-width
   #:image-object-max-width
   #:image-object-pattern
   #:image-object-page
   #:image-object-dpi
   #:image-object-export-spec
   #:image-object-dependencies
   #:image-object-latex-asset
   #:image-object-export-hash
   #:image-export-error
   #:image-export-error-message
   #:image-object-provider
   #:image-provider
   #:image-provider-name
   #:image-provider-formats
   #:image-provider-package
   #:register-image-format-provider
   #:unregister-image-format-provider
   #:find-image-format-provider
   #:image-object-async-p
   #:image-object-decode-state
   #:image-object-start-async-decode
   #:image-object-wait
   #:refresh-image-object
   #:image-object-candidate-path
   #:image-object-failure-reason
   #:image-object-at-point
   #:*image-base-directory*
   #:item-at-point
   ;; P5.3：格式分派与解码缓存。
   #:+image-format-extensions+
   #:image-format-extension
   #:cached-image-pattern
   #:cache-image-pattern
   #:pathname-image-format
   #:sniff-image-format
   #:image-dimensions-from-header
   #:+max-image-file-bytes+
   #:+max-image-pixels+
   #:+image-pattern-cache-byte-limit+
   #:ensure-bitmap-backend
   #:clear-image-pattern-cache
   #:*image-pattern-cache*
   #:+image-pattern-cache-limit+
   ;; APNG：解码、动画模型与播放。
   #:apng-source-p
   #:decode-apng-file
   #:decode-apng-bytes
   #:image-animation
   #:make-image-animation
   #:image-animation-p
   #:image-animation-frames
   #:image-animation-delays
   #:image-animation-cumulative
   #:image-animation-loop-count
   #:image-animation-total-duration
   #:image-animation-canvas-width
   #:image-animation-canvas-height
   #:image-animation-byte-size
   #:image-animation-frame-count
   #:image-animation-frame-at
   #:image-animation-next-frame-delay
   #:image-animation-finished-p
   #:image-object-animation
   #:image-object-animated-p
   #:image-object-current-pattern
   #:image-object-animation-frame-index
   #:image-object-animation-next-delay
   #:image-object-animation-reset
   #:image-object-animation-pause
   #:image-object-animation-resume
   #:image-object-apng-source-p
   #:*image-animation-enabled*
   #:*image-animation-cache*
   #:clear-image-animation-cache
   #:+max-image-animation-frames+
   ;; IMG-R4：内置代码绘图 DSL。
   #:make-drawing
   #:drawing
   #:parse-drawing
   #:drawing->svg
   #:drawing-source->svg
   #:invalidate-drawing-render-cache
   #:drawing-error
   #:drawing-error-message
   #:+drawing-max-source-bytes+
   #:+drawing-max-shapes+
   #:+max-image-animation-bytes+
   #:+image-animation-cache-byte-limit+
   #:+image-animation-cache-limit+))
