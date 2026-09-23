;;; 包 EIKONAL.BASE 的定义：`(:use #:common-lisp)`、editing 相关的 local nickname，
;;; 以及缓冲区、分析器、视图、窗口、应用、装饰等基础协议符号的导出清单。
(cl:defpackage #:eikonal.base
  (:use
   #:common-lisp)

  (:local-nicknames
   (#:edit        #:eikonal.text.editing)
   (#:edit.search #:eikonal.text.editing.search))

  (:export
   #:buffer
   #:standard-buffer
   #:make-empty-standard-buffer
   #:fill-buffer-from-stream
   ;; Decorations: attributes attached to a span of the buffer (see
   ;; DECORATIONS.LISP).  The layout asks a buffer for them, extensions add
   ;; them.
   #:decoration
   #:decoration-start-line
   #:decoration-start-column
   #:decoration-end-line
   #:decoration-end-column
   #:decoration-attributes
   #:decorated-buffer-mixin
   #:buffer-decorations
   #:add-decoration
   #:clear-decorations
   #:consume-decoration-change
   #:line-decoration-list
   #:decoration-attributes-at
   #:adjust-decorations-for-insertion
   #:adjust-decorations-for-deletion
   #:adjust-decorations-for-line-split
   #:adjust-decorations-for-line-join
   #:analyzer
   #:update-analyzer-from-buffer
   #:update-analyzer
   #:null-analyzer
   #:view
   #:view-class
   #:view-name
   #:site
   #:window
   #:update-view-from-analyzer
   #:update-view
   #:hide-view
   #:expose-view
   #:fundamental-view
   #:update-window-from-view
   #:update-window
   #:application
   #:views
   #:climacs-error))
