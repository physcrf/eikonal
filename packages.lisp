;;; eikonal.markdown：以插件形式提供的 Markdown 主模式。
;;;
;;; 这个包只通过 `EIKONAL.API` 与 CLIM 的公开绘图类型拿东西，不碰编辑器内部符号；
;;; 它是“语言支持 = 插件”的第一个样例。
(cl:defpackage #:eikonal.markdown
  (:use #:common-lisp #:eikonal.api)
  (:local-nicknames
   (#:clim #:eikonal.clim))
  (:export
   #:markdown-mode
   #:markdown-table
   #:markdown-line-kind
   #:markdown-line-text-style
   ;; 解析/序列化与 document codec
   #:markdown-blocks
   #:markdown-serialize-blocks
   #:markdown-block-nodes
   #:markdown-document
   #:make-markdown-document
   ;; UD1 Stage 2.2/2.3：源保真树与按块最小重写。
   #:markdown-tree-rewrite-block
   #:markdown-block-tree-nodes
   #:markdown-tree-set-table-cell
   #:markdown-tree-insert-table-row
   #:markdown-tree-delete-table-row
   #:markdown-tree-insert-table-column
   #:markdown-tree-delete-table-column
   #:markdown-tree-set-table-align
   #:markdown-tree-convert-line-to-block
   #:markdown-tree-insert-block
   #:markdown-tree-toggle-task
   #:markdown-tree-convert-block-to-paragraph
   #:markdown-tree-load
   #:markdown-tree-write
   #:register-markdown-tree-format
   #:unregister-markdown-tree-format
   #:*inline-resolver-context*
   #:current-inline-resolver-context))
