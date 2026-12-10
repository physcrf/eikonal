;;; eikonal.markdown：以插件形式提供的 Markdown 主模式。
;;;
;;; 这个包只通过 `EIKONAL.API` 与 CLIM 的公开绘图类型拿东西，不碰编辑器内部符号；
;;; 它是“语言支持 = 插件”的第一个样例。
(cl:defpackage #:eikonal.markdown
  (:use #:common-lisp)
  (:import-from #:eikonal.editor.api
                #:add-decoration #:add-hook #:annotation
                #:annotation-attributes #:bind-key #:buffer #:buffer-file
                #:buffer-line-string #:buffer-local-value #:buffer-text
                #:call-inline-resolver #:clear-decorations #:current-buffer
                #:current-line-number #:defface #:define-file-type
                #:define-hook #:define-mode #:document
                #:document-add-change-listener #:document-annotations
                #:document-clear-undo-history #:document-delete
                #:document-end-position #:document-insert
                #:document-line-column-position #:document-node-at
                #:document-node-count #:document-nodes #:document-parse
                #:document-plain-text #:document-position-index
                #:document-position-offset #:document-range-end
                #:document-range-start #:document-remove-change-listener
                #:document-replace #:document-serialize #:fundamental-table
                #:inline-object #:inline-resolver #:layout #:line-break
                #:make-block #:make-buffer-document-session
                #:make-document-position #:make-document-range
                #:make-inline-object #:make-inline-resolver-context
                #:make-line-break #:make-text-document #:make-text-run
                #:mode-document-capabilities #:mode-parse-document
                #:mode-serialize-document #:move-cursor-to-line #:node
                #:node-attributes #:node-block-kind #:node-children
                #:node-kind #:node-object #:node-plain-text #:node-text
                #:node-with-attributes #:open-document-window #:point #:rule
                #:session-edit #:simple-document #:text-editing-table
                #:theme-face-text-style
                #:tree-document #:with-document-transaction)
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
   #:markdown-block-shape
   #:markdown-canonical-serialize
   #:markdown-canonical-shape
   #:markdown-canonical-fixed-point-p
   #:markdown-block-profile
   #:*markdown-block-profile*
   #:markdown-block-supported-p
   #:markdown-block-preserved-p
   #:markdown-block-editable-p
   #:markdown-check-block-representable
   #:markdown-block-nodes
   #:markdown-document
   #:make-markdown-document
   ;; UD1 Stage 2.2/2.3：源保真树与按块最小重写。
   #:markdown-block-tree-nodes
   #:markdown-code-tree-nodes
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
   #:make-markdown-tree-document
   #:markdown-tree-serialize-canonical
   #:markdown-enhance-document
   #:markdown-source-document
   #:markdown-tree-load
   #:markdown-tree-write
   ;; Q1：Markdown → `.eikon` 页面正文（公式可注入）。
   #:markdown->eikon
   #:markdown-string->eikon
   #:eikon-diagnostic
   #:eikon-diagnostic-kind
   #:eikon-diagnostic-latex
   #:eikon-diagnostic-message
   #:register-markdown-tree-format
   #:unregister-markdown-tree-format
   #:*inline-resolver-context*
   #:current-inline-resolver-context))
