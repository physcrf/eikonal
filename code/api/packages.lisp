;;; eikonal.api：给插件用的稳定入口。
;;;
;;; 插件不应该依赖 `EIKONAL.EDITOR.BASE::` 这种内部符号。这个包把定义模式、文件类型、
;;; 命令、按键、视图和钩子所需的最小集合重新导出；插件清单里的 :API-VERSION 就是对着
;;; 这一层说的。CLIM 自己的 `MAKE-TEXT-STYLE` / `+RED+` 等仍从 `EIKONAL.CLIM` 取。
;;;
;;; v2（2026-10-23）加了 document 模型与渲染器协议：节点/文档/位置/范围/注解/片段/
;;; 事务/document 级撤销、缓冲区 <-> document 的桥、NODE-METRICS / RENDER-NODE /
;;; DRAW-DOCUMENT。v1 插件照旧加载（清单要求 <= 当前版本）。
(cl:defpackage #:eikonal.api
  (:use #:common-lisp)

  (:import-from #:eikonal.base
                #:define-mode
                #:define-minor-mode
                #:define-global-minor-mode
                #:define-file-type
                #:define-file-association
                #:define-interpreter-mode
                #:define-hook
                #:add-hook
   #:before-save-hook
   #:after-save-hook
                #:before-save-hook
                #:after-save-hook
                #:remove-hook
                #:add-decoration
                #:clear-decorations
                #:buffer-text
   #:buffer-local-value
                #:buffer-local-value
                #:make-empty-standard-buffer
                #:standard-buffer
                #:analyzer
                #:buffer
                #:define-extension
                ;; 缓冲区 <-> document 的桥（v2）：同一份正文，既可用缓冲区的
                ;; (行,列) 地址，也可用节点的缝隙地址。
                #:buffer-fragment
                #:insert-fragment
                #:buffer-document-position
                #:document-position-buffer-location
                #:buffer-document-range
                ;; kill 的来源（v2，增补）：片段从哪来，以及跳回它的界面钩子。
                #:kill-ring-origin
                #:kill-ring-origin-p
                #:make-kill-ring-origin
                #:kill-ring-origin-buffer
                #:kill-ring-origin-name
                #:kill-ring-origin-path
                #:kill-ring-origin-mode
                #:kill-ring-origin-start
                #:kill-ring-origin-end
                #:kill-ring-origin-start-line
                #:kill-ring-origin-start-column
                #:kill-ring-origin-end-line
                #:kill-ring-origin-end-column
                #:kill-ring-origin-description
                #:kill-ring-current-origin
                #:kill-ring-current-origins
                #:open-kill-ring-origin)

  (:import-from #:eikonal.document
                #:node
                #:node-kind
                #:node-children
                #:node-text
                #:node-object
                #:node-block-kind
                #:node-attributes
                #:node-with-attributes
                #:node-equal
                #:node-plain-text
                #:text-run
                #:make-text-run
                #:line-break
                #:make-line-break
                #:inline-object
                #:make-inline-object
   #:rich-text-object
   #:math-formula-object
   #:image-object
   #:link-object
   #:make-link
   #:rich-text-object
   #:math-formula-object
   #:image-object
   #:link-object-label
   #:rich-text-object
   #:math-formula-object
   #:image-object
   #:link-object-url
   #:rich-text-object
   #:math-formula-object
   #:image-object
   #:link-object-title
   #:make-link-node
   #:document-object-kind
                #:rich-text-object
                #:math-formula-object
                #:image-object
                #:rich-text-object
   #:math-formula-object
   #:image-object
   #:link-object
                #:make-link
                #:rich-text-object
                #:math-formula-object
                #:image-object
                #:rich-text-object
   #:math-formula-object
   #:image-object
   #:link-object-label
                #:rich-text-object
                #:math-formula-object
                #:image-object
                #:rich-text-object
   #:math-formula-object
   #:image-object
   #:link-object-url
                #:rich-text-object
                #:math-formula-object
                #:image-object
                #:rich-text-object
   #:math-formula-object
   #:image-object
   #:link-object-title
                #:make-link-node
                #:document-object-kind
                #:make-node-from-element
                #:document
                #:document-node-count
                #:document-parse
                #:document-serialize
                #:document-node-at
                #:document-nodes
                #:document-character-count
                #:document-plain-text
                #:document-end-position
                #:document-revision
                #:document-insert
                #:document-delete
                #:document-replace
                #:document-fragment
                #:document-annotations
                #:document-add-annotation
                #:document-clear-annotations
                #:document-add-change-listener
                #:document-remove-change-listener
                #:document-position
                #:document-position-index
                #:document-position-offset
                #:make-document-position
                #:position=
                #:position<
                #:position<=
                #:document-range
                #:document-range-start
                #:document-range-end
                #:make-document-range
                #:range-empty-p
                #:annotation
                #:annotation-start
                #:annotation-end
                #:annotation-attributes
                #:make-annotation
                #:annotation-empty-p
                #:annotation-covers-p
                #:annotation-attributes-at
                #:document-fragment-p
                #:document-fragment-nodes
                #:document-fragment-annotations
                #:document-fragment-plain-text
                #:document-fragment-origins
                #:make-document-fragment
                #:fragment-with-origins
                #:fragment-node-count
                #:fragment-character-count
                #:fragment-empty-p
                #:fragment-concatenate
                #:slice-nodes
                #:with-document-transaction
                #:with-document-edit
                #:call-with-document-transaction
                #:document-transaction
                #:document-transaction-document
                #:document-transaction-edits
                #:document-undo
                #:document-redo
                #:document-undoable-p
                #:document-redoable-p
                #:document-clear-undo-history
                #:+document-undo-limit+
                #:document-error
                #:document-error-document
                #:document-boundary-error
                #:document-boundary-error-position
                #:document-immutable-error
                #:document-immutable-error-operation
                #:simple-document
                #:make-simple-document
                #:make-text-document
                #:document-from-elements)

  (:import-from #:eikonal.chat
                ;; Chat document projection (v2): a message becomes a block node,
                ;; a session becomes a simple-document.
                #:message-node
                #:message-node-message
                #:make-message-node
                #:chat-session-document
   #:markdown-document-blocks
   #:markdown-document-mark-block-edited
   #:mark-markdown-block-edited
                #:markdown-document-blocks
                #:markdown-document-mark-block-edited
                #:mark-markdown-block-edited)

  (:import-from #:eikonal.editor.base
                #:define-command
                #:bind-key
                #:read-minibuffer-line
                #:make-eikonal.clim.view
                #:current-buffer
   #:current-line-number
   #:current-column
   #:buffer-line-string
   #:buffer-file
   #:*open-link-function*
                #:current-line-number
                #:current-column
                #:buffer-line-string
   #:buffer-file
                #:buffer-file
   #:*open-link-function*
                #:*open-link-function*
                #:insert-document
                ;; Document windows (v2): a plugin can open a read-only view of a
                ;; buffer or a document of its own.
                #:open-document-window
                ;; 渲染器协议（v2）：插件给新节点类加 NODE-METRICS /
                ;; RENDER-NODE 方法就能画。
                #:render-context
                #:make-render-context
                #:render-context-text-style
                #:render-context-ink
                #:render-context-background-ink
                #:render-context-presentation
                #:render-context-attributes
                #:text-render-metrics
                #:render-text
                #:render-inline-object
                #:node-metrics
                #:render-node
                #:draw-document)

  (:import-from #:eikonal.editor.fundamental-view
                #:fundamental-table
                #:fundamental-view
                #:text-style-function
                #:invalidate-layout)

  (:import-from #:eikonal.syntax.fundamental
                #:view)

  (:import-from #:eikonal.esclados.minibuffer
                #:display-message)

  (:import-from #:eikonal.extensions
                #:plugin-api-version
                #:register-plugin-lifecycle
                #:list-plugins
                #:load-plugin
                #:unload-plugin)

  (:export
   ;; 模式与文件类型
   #:define-mode
   #:define-minor-mode
   #:define-global-minor-mode
   #:define-file-type
   #:define-file-association
   #:define-interpreter-mode

   ;; 命令、按键与读输入
   #:define-command
   #:bind-key
   #:read-minibuffer-line
   #:display-message
   #:current-buffer
   #:current-line-number
   #:current-column
   #:buffer-line-string
   #:buffer-file
   #:*open-link-function*

   ;; 视图
   #:view
   #:fundamental-view
   #:fundamental-table
   #:text-style-function
   #:invalidate-layout
   #:make-eikonal.clim.view
   #:analyzer
   #:buffer

   ;; 对象与装饰
   #:add-decoration
   #:clear-decorations
   #:insert-document
   #:buffer-text
   #:buffer-local-value
   #:make-empty-standard-buffer
   #:standard-buffer

   ;; 钩子
   #:define-hook
   #:add-hook
   #:before-save-hook
   #:after-save-hook
   #:remove-hook

   ;; document 模型（v2）：节点/文档/位置与范围/注解/片段/事务/document 级撤销。
   ;; 插件可以组装一个 document、按节点边界编辑，再用下面的渲染器协议画出来。
   ;; BLOCK 节点类没有重新导出（名字会与 CL:BLOCK 撞）；要 block 节点就用
   ;; MAKE-NODE-FROM-ELEMENT，或者直接依赖 EIKONAL.DOCUMENT。
   #:node
   #:node-kind
   #:node-children
   #:node-text
   #:node-object
   #:node-block-kind
   #:node-attributes
   #:node-with-attributes
   #:node-equal
   #:node-plain-text
   #:text-run
   #:make-text-run
   #:line-break
   #:make-line-break
   #:inline-object
   #:make-inline-object
   #:rich-text-object
   #:math-formula-object
   #:image-object
   #:link-object
   #:make-link
   #:rich-text-object
   #:math-formula-object
   #:image-object
   #:link-object-label
   #:rich-text-object
   #:math-formula-object
   #:image-object
   #:link-object-url
   #:rich-text-object
   #:math-formula-object
   #:image-object
   #:link-object-title
   #:make-link-node
   #:document-object-kind
   #:make-node-from-element
   #:document
   #:document-node-count
   #:document-parse
   #:document-serialize
   #:document-node-at
   #:document-nodes
   #:document-character-count
   #:document-plain-text
   #:document-end-position
   #:document-revision
   #:document-insert
   #:document-delete
   #:document-replace
   #:document-fragment
   #:document-annotations
   #:document-add-annotation
   #:document-clear-annotations
   #:document-add-change-listener
   #:document-remove-change-listener
   #:document-position
   #:document-position-index
   #:document-position-offset
   #:make-document-position
   #:position=
   #:position<
   #:position<=
   #:document-range
   #:document-range-start
   #:document-range-end
   #:make-document-range
   #:range-empty-p
   #:annotation
   #:annotation-start
   #:annotation-end
   #:annotation-attributes
   #:make-annotation
   #:annotation-empty-p
   #:annotation-covers-p
   #:annotation-attributes-at
   #:document-fragment-p
   #:document-fragment-nodes
   #:document-fragment-annotations
   #:document-fragment-plain-text
   #:document-fragment-origins
   #:make-document-fragment
   #:fragment-with-origins
   #:fragment-node-count
   #:fragment-character-count
   #:fragment-empty-p
   #:fragment-concatenate
   #:slice-nodes
   #:with-document-transaction
   #:with-document-edit
   #:call-with-document-transaction
   #:document-transaction
   #:document-transaction-document
   #:document-transaction-edits
   #:document-undo
   #:document-redo
   #:document-undoable-p
   #:document-redoable-p
   #:document-clear-undo-history
   #:+document-undo-limit+
   #:document-error
   #:document-error-document
   #:document-boundary-error
   #:document-boundary-error-position
   #:document-immutable-error
   #:document-immutable-error-operation
   #:simple-document
   #:make-simple-document
   #:make-text-document
   #:document-from-elements

   ;; 只读 document 窗口（v2）
   #:open-document-window

   ;; 聊天消息的 document 投影（v2）
   #:message-node
   #:message-node-message
   #:make-message-node
   #:chat-session-document
   #:markdown-document-blocks
   #:markdown-document-mark-block-edited
   #:mark-markdown-block-edited

   ;; 缓冲区 <-> document 的桥（v2）
   #:buffer-fragment
   #:insert-fragment
   #:buffer-document-position
   #:document-position-buffer-location
   #:buffer-document-range

   ;; kill 的来源（v2，增补）：片段的来源缓冲区/模式/位置，以及跳回它的界面钩子。
   #:kill-ring-origin
   #:kill-ring-origin-p
   #:make-kill-ring-origin
   #:kill-ring-origin-buffer
   #:kill-ring-origin-name
   #:kill-ring-origin-path
   #:kill-ring-origin-mode
   #:kill-ring-origin-start
   #:kill-ring-origin-end
   #:kill-ring-origin-start-line
   #:kill-ring-origin-start-column
   #:kill-ring-origin-end-line
   #:kill-ring-origin-end-column
   #:kill-ring-origin-description
   #:kill-ring-current-origin
   #:kill-ring-current-origins
   #:open-kill-ring-origin

   ;; 节点渲染器（v2）：给节点类加 NODE-METRICS / RENDER-NODE 方法，或者用
   ;; DRAW-DOCUMENT 整篇画。
   #:render-context
   #:make-render-context
   #:render-context-text-style
   #:render-context-ink
   #:render-context-background-ink
   #:render-context-presentation
   #:render-context-attributes
   #:text-render-metrics
   #:render-text
   #:render-inline-object
   #:node-metrics
   #:render-node
   #:draw-document

   ;; 插件自身
   #:define-extension
   #:plugin-api-version
   #:register-plugin-lifecycle
   #:list-plugins
   #:load-plugin
   #:unload-plugin))
