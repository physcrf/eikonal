;;; eikonal.api：给插件用的稳定入口。
;;;
;;; 插件不应该依赖 `EIKONAL.EDITOR.BASE::` 这种内部符号。这个包把定义模式、文件类型、
;;; 命令、按键、视图和钩子所需的最小集合重新导出；插件清单里的 :API-VERSION 就是对着
;;; 这一层说的。CLIM 自己的 `MAKE-TEXT-STYLE` / `+RED+` 等仍从 `EIKONAL.CLIM` 取。
;;;
;;; v2（2026-10-23）加了 document 模型与渲染器协议：节点/文档/位置/范围/注解/片段/
;;; 事务/document 级撤销、缓冲区 <-> document 的桥、NODE-METRICS / RENDER-NODE /
;;; DRAW-DOCUMENT。v3（2026-10-25）加了 face/主题：插件可以写 (theme-face-ink
;;; :markdown-link) 或装饰的 :FACE 名字，换主题不用重载代码。v4（2026-10-26）加了
;;; mode document 能力层与 document session：模式声明允许的能力/codec，命令只走
;;; SESSION-EDIT。v5（2026-10-27）先落 M-x 的窄面：命令表条目/按键/可见性查询、
;;; 选择器 provider 注册/摘除、浮层宿主与状态目录。v12（2026-11-02）加窗口/缓冲区
;;; 原语（editor-window / show-buffer / close-buffer / save-buffer 等）与
;;; MAKE-EDITOR-FRAME / EXTENDED-COMMAND-HISTORY：包不再读 EIKONAL.EDITOR.BASE 的
;;; 内部符号。旧版本插件照旧加载（清单要求 <= 当前版本）。
(cl:defpackage #:eikonal.api
  (:use #:common-lisp)

  (:import-from #:eikonal.base
                #:define-mode
                #:define-minor-mode
                #:define-global-minor-mode
                ;; mode 的 document 能力与 codec（v4）。模式可以只声明能力集合，
                ;; 命令层通过 MODE-ALLOWS-OPERATION-P 检查，不靠“没绑键”。
                ;; v5 起核心不再导出 EIK-DOCUMENT/EIK-MODE；`.eikon` 由
                ;; eikonal.eikon 包通过下面的通用格式注册表提供。
                #:document-format
                #:document-format-name
                #:document-format-types
                #:document-format-mode
                #:document-format-reader
                #:document-format-writer
                #:document-format-serializer
                #:document-format-form-function
                #:document-format-legacy
                #:document-format-legacy-p
                #:document-format-suggested-extension
                #:register-document-format
                #:unregister-document-format
                #:document-format-for-path
                #:document-format-for-type
                #:tree-document-format-p
                #:tree-document
                #:make-tree-document
                #:tree-document-path
                #:tree-document-read-only-p
                #:tree-document-saved-form
                #:tree-document-format
                #:tree-document-comparable-form
                #:tree-document-note-saved
                #:tree-document-modified-p
                #:tree-document-load
                #:tree-document-save
                #:tree-document-save-as
                #:make-block-page
                #:block-page-element-p
                ;; 页面 codec 的公共面（v5）：eikon 包实现 `.eikon` 页面。
                #:make-document-page
                #:document-elements
                #:document-read-only-p
                #:text-run-elements
                #:fragment-document-elements
                #:document-form
                #:document-value-form
                #:load-document
                #:load-document-from-stream
                #:write-document-to-stream
                #:+document-format-version+
                #:+document-read-only-header+
                #:+document-file-type+
                ;; v12：保存钩子按缓冲区跑（markdown 包的保存测试用）。
                #:run-hook-for-buffer
                #:text-mode
                #:text-document-has-objects
                #:text-document-has-objects-document
                #:text-document-has-objects-p
                #:mode-document-capabilities
                #:mode-document-editable-p
                             #:mode-parse-document
                #:mode-serialize-document
                #:mode-allows-operation-p
                #:document-operation-capability
                #:document-node-capability
                #:+document-capability-keywords+
                #:+default-document-capabilities+
                #:+document-operation-capabilities+
                ;; document session（v4）：surface 与 backend 之间唯一的一层。
                #:document-session
                #:make-document-session
                #:make-buffer-document-session
                #:session-document
                #:session-mode
                #:session-backend
                #:session-view-state
                #:session-read-only-p
                #:session-edit
                #:session-undo
                #:session-redo
                #:session-parse
                #:session-serialize
                #:session-object-at
                #:ensure-document-operation
                #:document-operation-read-only-p
                #:document-view-state
                #:make-view-state
                #:view-state-caret
                #:view-state-selection
                #:view-state-scroll
                #:view-state-mark
                ;; 包私有每窗状态（v5）：link 的命中/选中/编辑草稿不挂全局变量。
                #:view-state-package-state
                ;; 窗格 → document session（v5）：包在自己的绘制/命令里找每窗状态。
                #:view-document-session
                #:document-operation-not-allowed
                #:document-operation-not-allowed-mode
                #:document-operation-not-allowed-operation
                #:document-operation-not-allowed-capability
                #:document-operation-not-allowed-node
                #:document-operation-unsupported
                #:document-operation-unsupported-mode
                #:document-operation-unsupported-operation
                #:define-file-type
                #:unregister-file-type
                #:define-file-association
                #:define-interpreter-mode
                #:define-hook
                #:add-hook
                #:before-save-hook
                #:after-save-hook
                #:remove-hook
                #:add-decoration
                #:clear-decorations
                ;; 装饰 / 注解的读写与 document 对象辅助（v2，插件边界）：
                ;; 插件不需要再引用 EIKONAL.BASE 内部符号。
                #:decoration-attributes
                #:decoration-start-line
                #:decoration-end-line
                #:decoration-start-column
                #:decoration-end-column
                #:replace-decorations
                #:make-decoration
                #:line-decoration-list
                #:decoration-covers-p
                #:buffer-decorations
                #:document-decoration-presentation-p
                #:document-decoration-object
                #:insert-nodes-at-cursor
                #:buffer-text
                #:buffer-local-value
                #:make-empty-standard-buffer
                #:standard-buffer
                #:buffer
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
                #:make-block
                #:inline-object
                #:make-inline-object
                #:rich-text-object
                ;; 缺包占位（v5）：包不存在时页面保留原始形式，保存逐字写回。
                #:foreign-object
                #:make-foreign-object
                #:foreign-object-name
                #:foreign-object-source
                #:foreign-object-arguments
                #:document-object-kind
                #:document-object-plain-text
                #:document-object-details
                #:document-object-link-target
                #:inline-resolver-context
                #:make-inline-resolver-context
                #:inline-resolver-context-base-directory
                #:inline-resolver-context-source
                #:inline-resolver-context-mode
                #:register-inline-resolver
                #:unregister-inline-resolver
                #:inline-resolver
                #:call-inline-resolver
                #:builtin-document-object-kind-p
                #:document-object-kind-registered-p
                #:document-object-kind-package
                #:register-document-object-kind
                #:unregister-document-object-kind
                #:*builtin-document-object-kinds*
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
                #:note-document-object-edit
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
                ;; 聊天消息的 document 投影（v2）：一条消息是一个 block 节点，
                ;; 一个会话是一个 simple-document。
                #:message-node
                #:message-node-message
                #:make-message-node
                #:chat-session-document)

  (:import-from #:eikonal.editor.base
                #:define-command
                #:define-user-command
                #:define-internal-command
                #:bind-key
                #:bind-user-key
                #:command-visibility
                #:user-command-p
                #:internal-command-p
                #:legacy-command-p
                #:command-visible-p
                #:global-table
                #:read-minibuffer-line
                ;; M-x（v5）：命令元数据、选择器 provider、浮层宿主与状态目录。
                ;; 包只拿这一窄面，不直接碰 frame/overlay 的内部槽。
                #:command-line-entries-of-table
                #:command-line-names-of-table
                #:command-name
                #:find-command-by-name
                #:command-key-sequences
                #:command-key-string
                #:extended-command-provider
                #:register-extended-command-provider
                #:unregister-extended-command-provider
                #:extended-command-overlay-parent
                #:editor-state-directory
                #:open-path
                #:document-surface-sync-command-table
                #:current-buffer
                #:current-line-number
                #:current-column
                #:cursor-line-number
                #:cursor-column
                #:buffer-line-string
                #:buffer-file
                #:*open-link-function*
                #:*link-opened-hook*
                #:open-link
                #:open-link-externally
                #:open-link-at-position
                #:insert-document
                ;; 行内对象与文档插入（v2，插件边界）：对象插件只需要这些，
                ;; 不需要 EIKONAL.EDITOR.BASE 内部符号。
                #:inline-object-p
                #:inline-object-metrics
                #:inline-object-typeset-box
                #:inline-object-sub-boxes
                #:inline-object-sub-box-source-at
                #:inline-object-click
                #:inline-object-insert-character
                #:inline-object-delete
                #:inline-object-undo
                #:inline-object-redo
                #:draw-inline-object
                #:inline-object-presentation-type
                #:item-at-point
                #:insert-document-object
                #:insert-characters
                #:refresh-current-pane
                ;; 当前 document session / view state（v5）：包的命令与绘制共用，
                ;; 不再用全局“当前公式/当前链接”。
                #:current-document-session
                #:current-view-state
                ;; 只读 document 窗口（v2）：插件可以把缓冲区或自己的 document
                ;; 开到一个独立窗口。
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
                ;; 窗口 / 缓冲区原语（v12）：包的命令与测试不再读
                ;; EIKONAL.EDITOR.BASE 的内部符号；这组是它们真正用到的面。
                #:editor-window
                #:show-buffer
                #:close-buffer
                #:save-buffer
                #:unique-buffer-name
                #:split-window-in-frame
                #:frame-editor-visible-p
                #:set-editor-visible
                #:frame-main-surface-pane
                #:frame-main-surface-extra-panes
                #:return-main-document-surface
                #:open-main-document-surface
                ;; v12：M-x 历史只给只读副本（内部列表仍是 C 类）。
                #:extended-command-history
                ;; 只给 MAKE-EDITOR-FRAME 用；frame 类名本身不导出（C 类）。
                #:eikonal)

  (:import-from #:eikonal.theme
                ;; face 与自定义主题（API v3）：插件可以在行内对象或装饰里写
                ;; face 名字，而不是硬编码颜色；换主题不必重载插件代码。
                #:defface
                #:deftheme
                #:custom-theme-set-faces
                #:custom-theme-set-variables
                #:set-face-attribute
                #:custom-set-faces
                #:face-attribute
                #:face-foreground
                #:face-background
                #:face-text-style
                #:face-ink
                #:face-background-ink
                #:theme-face-text-style
                #:theme-face-ink
                #:theme-face-background-ink
                #:load-theme
                #:enable-theme
                #:disable-theme
                #:find-theme
                #:theme-enabled-p
                #:custom-enabled-themes)

  (:import-from #:eikonal.text.editing
                #:point
                #:move-cursor-to-line
                #:mark
                #:site
                #:mark-active-p
                #:deactivate-mark)

  (:import-from #:eikonal.editor.base
                #:fundamental-table
                ;; 平台查询面（v10）：命令/模式/缓冲区/选区/节点/文档摘要。
                #:platform-query
                #:platform-commands
                #:platform-command
                #:platform-where-is
                #:platform-modes
                #:platform-buffer-state
                #:platform-selection
                #:platform-node-at
                #:platform-node-at-point
                #:platform-render-page
                #:register-platform-provider
                #:unregister-platform-provider
                #:find-platform-provider
                #:platform-call-command
                #:platform-command-policy
                #:platform-runtime-available-p
                #:platform-lisp-describe
                #:platform-lisp-arglist
                #:platform-lisp-callers
                #:platform-lisp-macroexpand
                #:platform-lisp-class
                #:platform-lisp-system
                #:platform-lisp-compile
                #:platform-lisp-eval
                #:platform-lisp-load-system
                #:platform-lisp-load-file
                #:platform-image-generation
                #:platform-lisp-write-enabled-p
                #:platform-lisp-build-system
                #:platform-document-summary)

  (:import-from #:eikonal.esclados.minibuffer
                #:display-message)

  (:import-from #:eikonal.package
                #:define-runtime-package
                #:runtime-api-version
                #:register-package-lifecycle
                #:list-runtime-packages
                #:load-package
                #:unload-package)

  (:import-from #:eikonal.typesetting
                #:typeset-node
                #:typeset-document
                #:typeset-context
                #:typeset-context-metrics
                #:typeset-context-width
                #:box #:make-box #:box-x #:box-width #:box-height #:box-depth #:box-source
                #:text-box #:make-text-box #:text-box-string #:text-box-offsets
                #:text-box-node-index #:text-box-start #:text-box-end
                #:line-box #:line-box-boxes #:line-box-ascent #:line-box-descent #:line-box-y #:text-box-p
                #:line-box-node-first #:line-box-node-last
                #:hbox #:make-hbox #:hbox-children
                #:vbox #:make-vbox #:vbox-children
                #:hbox-from-boxes #:vbox-from-boxes
                #:rule #:kern #:glue
                #:layout #:layout-lines #:layout-width #:layout-height
                #:block-box #:block-box-kind #:block-box-padding
                #:block-box-indent #:block-box-spacing-before
                #:block-box-spacing-after #:block-box-background #:block-box-columns
                #:paginate #:page #:page-start-line #:page-end-line
                #:page-y0 #:page-y1)
  ;; v13：模式 / 钩子原语（EC1 之后包仍在用单冒号引用的那批，逐个补进契约面）。
  (:import-from #:eikonal.base
                #:find-mode
                #:find-mode-for-pathname
                #:find-hook
                #:buffer-mode
                #:buffer-read-only-p
                #:enable-minor-mode
                #:read-only-mode
                #:mode-lighter
                #:buffer-closed-hook
                #:add-hook
                #:document-file-p
                #:file-format-for-path)
  ;; v13：surface / typeset 协议原语（与 v12 的窗口/缓冲区原语同一类：包真的在用）。
  (:import-from #:eikonal.editor.base
                #:set-buffer-mode
                #:document-surface-pane
                #:document-surface-session
                #:document-surface-table
                #:make-clim-metrics
                #:paint-typeset-layout
                #:typeset-object-box
                #:typeset-object-box-children
                #:present-inline-object
                #:animated-inline-object-p
                #:animated-inline-object-frame-token
                #:animated-inline-object-next-delay)
  (:export
   ;; 模式与文件类型
   #:define-mode
   #:define-minor-mode
   #:define-global-minor-mode
   #:define-file-type
   #:unregister-file-type
   #:define-file-association
   #:define-interpreter-mode

   ;; mode 的 document 能力与 codec（v4）：模式声明允许的节点/操作，命令层只调
   ;; SESSION-EDIT，不认具体 mode 类。
   ;; 通用 tree document 与文件格式注册表（v5）：包注册自己的后缀/模式，
   ;; 核心不硬编码 `.eikon`、`.eik` 或 eikon 类。
   #:document-format
   #:document-format-name
   #:document-format-types
   #:document-format-mode
   #:document-format-reader
   #:document-format-writer
   #:document-format-serializer
   #:document-format-form-function
   #:document-format-legacy
   #:document-format-legacy-p
   #:document-format-suggested-extension
   #:register-document-format
   #:unregister-document-format
   #:document-format-for-path
   #:document-format-for-type
   #:tree-document-format-p
   #:tree-document
   #:make-tree-document
   #:tree-document-path
   #:tree-document-read-only-p
   #:tree-document-saved-form
   #:tree-document-format
   #:tree-document-comparable-form
   #:tree-document-note-saved
   #:tree-document-modified-p
   #:tree-document-load
   #:tree-document-save
   #:tree-document-save-as
   #:make-block-page
   #:make-block
   #:block-page-element-p
   #:make-document-page
   #:document-elements
   #:document-read-only-p
   #:text-run-elements
   #:fragment-document-elements
   #:document-form
   #:document-value-form
   #:load-document
   #:load-document-from-stream
   #:write-document-to-stream
   #:+document-format-version+
   #:+document-read-only-header+
   #:+document-file-type+
   #:text-mode
   #:text-document-has-objects
   #:text-document-has-objects-document
   #:text-document-has-objects-p
   #:mode-document-capabilities
   #:mode-document-editable-p
   #:mode-parse-document
   #:mode-serialize-document
   #:mode-allows-operation-p
   #:document-operation-capability
   #:document-node-capability
   #:+document-capability-keywords+
   #:+default-document-capabilities+
   #:+document-operation-capabilities+

   ;; document session（v4）：document + mode + backend + view state；所有编辑
   ;; 走同一个事务路径。
   #:document-session
   #:make-document-session
   #:make-buffer-document-session
   #:session-document
   #:session-mode
   #:session-backend
   #:session-view-state
   #:session-read-only-p
   #:session-edit
   #:session-undo
   #:session-redo
   #:session-parse
   #:session-serialize
   #:session-object-at
   #:ensure-document-operation
   #:document-operation-read-only-p
   #:document-view-state
   #:make-view-state
   #:view-state-caret
   #:view-state-selection
   #:view-state-scroll
   #:view-state-mark
   #:view-state-package-state
   #:view-document-session
   #:document-operation-not-allowed
   #:document-operation-not-allowed-mode
   #:document-operation-not-allowed-operation
   #:document-operation-not-allowed-capability
   #:document-operation-not-allowed-node
   #:document-operation-unsupported
   #:document-operation-unsupported-mode
   #:document-operation-unsupported-operation

   ;; 命令、按键与读输入
   #:define-command
   #:define-user-command
   #:define-internal-command
   #:bind-key
   #:bind-user-key
   #:command-visibility
   #:user-command-p
   #:internal-command-p
   #:legacy-command-p
   #:command-visible-p
   #:global-table
   #:read-minibuffer-line
   #:display-message

   ;; M-x 选择器与命令元数据（v5）：smex 用这一面接管 M-x；卸载后核心回落。
   #:command-line-entries-of-table
   #:command-line-names-of-table
   #:command-name
   #:find-command-by-name
   #:command-key-sequences
   #:command-key-string
   #:extended-command-provider
   #:register-extended-command-provider
   #:unregister-extended-command-provider
   #:extended-command-overlay-parent
   #:editor-state-directory

   ;; 平台查询（v10）：与 C-h 同源的 plist 出口。
   #:platform-query
   #:platform-commands
   #:platform-command
   #:platform-where-is
   #:platform-modes
   #:platform-buffer-state
   #:platform-selection
   #:platform-node-at
   #:platform-node-at-point
   #:platform-render-page
   #:register-platform-provider
   #:unregister-platform-provider
   #:find-platform-provider
   #:platform-call-command
   #:platform-command-policy
   #:platform-runtime-available-p
   #:platform-lisp-describe
   #:platform-lisp-arglist
   #:platform-lisp-callers
   #:platform-lisp-macroexpand
   #:platform-lisp-class
   #:platform-lisp-system
   #:platform-lisp-compile
   #:platform-lisp-eval
   #:platform-lisp-load-system
   #:platform-lisp-load-file
   #:platform-image-generation
   #:platform-lisp-write-enabled-p
   #:platform-lisp-build-system
   #:platform-document-summary
   #:open-path
   #:document-surface-sync-command-table
   #:current-buffer
   #:current-line-number
   #:current-column
   #:cursor-line-number
   #:cursor-column
   #:buffer-line-string
   #:buffer-file
   #:*open-link-function*
   #:*link-opened-hook*
   #:open-link
   #:open-link-externally
   #:open-link-at-position

   ;; 视图（T8d-3：语法视图层已删；只剩 base 模型上的通用访问器）
   #:fundamental-table
   #:buffer

   ;; 窗口 / 缓冲区原语（v12）：pdf 生产代码就靠这一组开/切/存/关窗格；
   ;; 需求已经真实存在，归稳定面（见 documentation/api-stability.md）。
   #:editor-window
   #:show-buffer
   #:close-buffer
   #:save-buffer
   #:unique-buffer-name
   #:split-window-in-frame
   #:frame-editor-visible-p
   #:set-editor-visible
   #:frame-main-surface-pane
   #:frame-main-surface-extra-panes
   #:return-main-document-surface
   #:open-main-document-surface
   ;; v12：包造 frame 的入口（薄封装；不暴露 frame 类名）。
   #:make-editor-frame
   ;; v12：M-x 历史副本。
   #:extended-command-history

   ;; 对象与装饰
   #:add-decoration
   #:clear-decorations
   #:insert-document
   #:buffer-text
   #:buffer-local-value
   #:make-empty-standard-buffer
   #:standard-buffer
   ;; 装饰 / 注解访问器与 document 对象辅助（v2）：对象插件用它读写 span、
   ;; 把对象写进 .eik，不必引用 EIKONAL.BASE。
   #:decoration-attributes
   #:decoration-start-line
   #:decoration-end-line
   #:decoration-start-column
   #:decoration-end-column
   #:replace-decorations
   #:make-decoration
   #:line-decoration-list
   #:decoration-covers-p
   #:buffer-decorations
   #:document-decoration-presentation-p
   #:document-decoration-object
   #:insert-nodes-at-cursor

   ;; 行内对象与光标（v2）：对象插件实现 inline-object 协议所需的最小面。
   #:inline-object-p
   #:inline-object-metrics
   ;; 自带行内盒（公式的 TeX 盒）：TYPESET 优先用它。
   #:inline-object-typeset-box
   #:inline-object-sub-boxes
   #:inline-object-sub-box-source-at
   ;; typeset v6：盒协议与客户端入口。
   #:typeset-node
   #:typeset-document
   #:typeset-context
   #:typeset-context-metrics
   #:typeset-context-width
   #:box
   #:make-box
   #:box-x
   #:box-width
   #:box-height
   #:box-depth
   #:box-source
   #:text-box
   #:make-text-box
   #:text-box-string
   #:text-box-offsets
   #:text-box-node-index
   #:text-box-start
   #:text-box-end
   #:line-box
   #:line-box-boxes
   #:line-box-ascent
   #:line-box-descent
   #:line-box-y
   #:text-box-p
   #:line-box-node-first
   #:line-box-node-last
   #:hbox
   #:make-hbox
   #:hbox-children
   #:vbox
   #:make-vbox
   #:vbox-children
   #:hbox-from-boxes
   #:vbox-from-boxes
   #:rule
   #:kern
   #:glue
   #:layout
   #:layout-lines
   #:layout-width
   #:layout-height
   #:block-box
   #:block-box-kind
   #:block-box-padding
   #:block-box-indent
   #:block-box-spacing-before
   #:block-box-spacing-after
   #:block-box-background
   #:block-box-columns
   #:paginate
   #:page
   #:page-start-line
   #:page-end-line
   #:page-y0
   #:page-y1
   #:inline-object-click
   #:inline-object-insert-character
   #:inline-object-delete
   #:inline-object-undo
   #:inline-object-redo
   #:draw-inline-object
   #:inline-object-presentation-type
   #:item-at-point
   #:insert-document-object
   #:insert-characters
   #:refresh-current-pane
   #:current-document-session
   #:current-view-state
   #:point
   #:move-cursor-to-line
   #:mark
   #:site
   #:mark-active-p
   #:deactivate-mark

   ;; 钩子
   #:define-hook
   #:add-hook
   #:run-hook-for-buffer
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
   ;; v5：link 不再从核心 API 导出（改由 eikonal.link）；这里只有缺包占位与
   ;; 对象种类登记。
   #:foreign-object
   #:make-foreign-object
   #:foreign-object-name
   #:foreign-object-source
   #:foreign-object-arguments
   #:document-object-kind
   #:document-object-plain-text
   #:document-object-details
   #:document-object-link-target
   #:inline-resolver-context
   #:make-inline-resolver-context
   #:inline-resolver-context-base-directory
   #:inline-resolver-context-source
   #:inline-resolver-context-mode
   #:register-inline-resolver
   #:unregister-inline-resolver
   #:inline-resolver
   #:call-inline-resolver
   #:document-object-kind-registered-p
   #:document-object-kind-package
   #:register-document-object-kind
   #:unregister-document-object-kind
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
   #:note-document-object-edit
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

   ;; face 与主题（v3）：对象/模式/装饰可以写 :FACE 名字，主题切换时自动换色。
   #:defface
   #:deftheme
   #:custom-theme-set-faces
   #:custom-theme-set-variables
   #:set-face-attribute
   #:custom-set-faces
   #:face-attribute
   #:face-foreground
   #:face-background
   #:face-text-style
   #:face-ink
   #:face-background-ink
   #:theme-face-text-style
   #:theme-face-ink
   #:theme-face-background-ink
   #:load-theme
   #:enable-theme
   #:disable-theme
   #:find-theme
   #:theme-enabled-p
   #:custom-enabled-themes

   ;; 包自身
   #:define-runtime-package
   #:runtime-api-version
   #:register-package-lifecycle
   #:list-runtime-packages
   #:load-package
   #:unload-package

   ;; v13：模式 / 钩子 / surface / typeset 协议原语。
   #:find-mode
   #:find-mode-for-pathname
   #:find-hook
   #:buffer-mode
   #:buffer-read-only-p
   #:enable-minor-mode
   #:read-only-mode
   #:mode-lighter
   #:buffer-closed-hook
   #:add-hook
   #:document-file-p
   #:file-format-for-path
   #:set-buffer-mode
   #:document-surface-pane
   #:document-surface-session
   #:document-surface-table
   #:make-clim-metrics
   #:paint-typeset-layout
   #:typeset-object-box
   #:typeset-object-box-children
   #:present-inline-object
   #:animated-inline-object-p
   #:animated-inline-object-frame-token
   #:animated-inline-object-next-delay))
