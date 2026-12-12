;;; The eikonal.editor.base package: the CLIM-side core exports (view and layout
;;; protocol, text pane, command tables, inline objects) plus local nicknames.
(cl:in-package #:common-lisp-user)

(defpackage #:eikonal.editor.base
  (:use #:common-lisp)
  ;; EX1.1: 度量/绘制遍历/行内对象协议在 eikonal.typesetting.clim。
  ;; 不用整包 :use：只 import 这些文件实际用到/被外部按 editor.base:: 引用的短名字。
  (:import-from #:eikonal.base
                #:check-editor-thread
                #:note-editor-thread
                #:*editor-thread*
                ;; link.lisp 读 session 的文档/视图状态（2026-12-08 补齐）。
                #:session-document
                #:session-view-state
                #:view-state-caret
                #:view-state-selection)
  ;; lisp-indent-command.lisp 按缓冲区 mode 缩进（eikonal.mode 是 base 的依赖）。
  (:import-from #:eikonal.mode
                #:buffer-mode
                #:mode-name)
  (:import-from #:eikonal.typesetting.clim
                #:animated-inline-object-frame-token
                #:animated-inline-object-next-delay
                #:animated-inline-object-tick
                #:animated-inline-object-p
                #:box-object
                #:box-object-ascent
                #:box-object-descent
                #:box-object-name
                #:box-object-width
                #:call-with-typeset-presentation-scope
                #:clim-base-text-style
                #:clim-metrics
                #:clim-metrics-stream
                #:clim-style-context
                #:draw-inline-object
                #:draw-typeset-inline-object
                #:foreign-object-ink
                #:inline-object-break-pieces
                #:inline-object-click
                #:inline-object-metrics
                #:inline-object-mouse-down
                #:inline-object-mouse-move
                #:inline-object-mouse-p
                #:inline-object-mouse-up
                #:inline-object-hover
   #:inline-object-hover-p
                #:inline-object-p
                #:inline-object-pointer-leave
                #:inline-object-presentation-type
                #:inline-object-redo
                #:inline-object-sub-box-source-at
                #:inline-object-sub-boxes
                #:inline-object-typeset-box
                #:inline-object-undo
                #:make-box-object
                #:make-clim-metrics
                #:make-render-context
                #:note-painted-inline-object
                #:note-painted-text-presentation
                #:note-typeset-block-presentation
                #:note-typeset-object-presentation
                #:note-typeset-text-presentation
                #:paint-inline-object-piece
                #:paint-typeset-layout
                #:render-context
                #:render-context-attributes
                #:render-context-background-ink
                #:render-context-ink
                #:render-context-presentation
                #:render-context-strikethrough
                #:render-context-text-style
                #:render-text
                #:text-attributes-ink
                #:text-attributes-text-style
                #:text-attributes-underline-p
                #:text-render-metrics
                #:typeset-object-box
                #:typeset-object-box-children
                #:typeset-object-box-object
                #:typeset-object-piece-box
                #:typeset-painter
                #:typeset-painter-baseline
                #:typeset-painter-stream)

  ;; 条件根与 noted-error 策略现在在 eikonal.conditions（系统图最底层）。
  (:import-from #:eikonal.conditions
                #:clear-noted-errors
                #:noted-error-count
                #:noted-error-last
                #:noted-error-summary
                #:with-noted-errors)

  (:import-from #:eikonal.clim.esa.pane
                #:pane-mixin)
  (:import-from #:eikonal.clim.esa.top-level
                #:frame-standard-output-stream
                #:top-level)

  (:import-from #:eikonal.clim.esa.command-table-manipulation
                #:set-key)

  (:import-from #:eikonal.clim.esa.minibuffer
                #:clear-minibuffer-prompt
                #:display-message
                #:show-minibuffer-prompt)

  (:import-from #:eikonal.base
                #:buffer-filepath
                #:buffer-file-write-time
                #:buffer-file-saved-p)

  ;; 页面路径只有一个泛型：tree document 的实现在 eikonal.file-io，缓冲区实现
  ;; 在 base；两边特化同一个 EIKONAL.DOCUMENT:DOCUMENT-PATHNAME。
  (:import-from #:eikonal.document
                #:document-pathname)

  (:local-nicknames
   (#:edit               #:eikonal.text.editing)
   ;; Command processing: `COMMAND-FOR-UNBOUND-GESTURES` lives here - the hook for
   ;; gestures no command table claims (see the input-line section of CHAT.LISP).

   ;; Only language-neutral systems are named here.  The core must not depend
   ;; on any language extension: language support is an extension that is
   ;; loaded separately (see EIKONAL.PACKAGE.RUNTIME.ASD in the repository root).
   (#:base               #:eikonal.base)
   ;; PB1: short nickname for the document protocol; GUI files no longer spell
   ;; EIKONAL.DOCUMENT: in full.
   (#:doc                #:eikonal.document))

  (:export
   #:eikonal
   ;; The user's init file ~/.eikonal.d/config.lisp (like .emacs): see
   ;; INIT-FILE.LISP and EIKONAL in GUI.LISP.
   #:load-init-file
   #:init-file-pathname
   ;; The global UI scale, so a package outside this one that states a pixel
   ;; constant can derive it from the same number (see BASE/UI-SCALE.LISP).
   #:*ui-scale*
   #:set-initial-font-size
   ;; 正文字体族（BASE/CJK-FONT.LISP）：初始化文件里换成本机字体。
   #:set-body-font-family
   ;; 聊天框独立字体族（BASE/UI-SCALE.LISP + CJK-FONT.LISP）。
   #:set-chat-font-family
   ;; 聊天里代码块/行内代码的字体族；底栏与迷你缓冲也跟着它（2026-12-08）。
   #:set-chat-code-font-family
   ;; 聊天转录 surface 选哪个 profile（:chat；没设聊天族时回 :prose）。
   #:chat-transcript-font-profile
   ;; 字体 profile（R-font-scopes）：注册一套命名字体，或给当前视图选一套。
   #:define-font-profile
   #:set-window-font-profile
   #:set-window-view-style-function
   #:global-table
   #:motion-table
   #:ascii-insert-table
   #:delete-table
   ;; 纯文本命令表（GLOBAL-COMMAND-TABLE.LISP）：帮助/补全/聊天输入框/line view 都用。
   #:fundamental-table
   ;; Word-boundary kind (WB1 Stage 3): a mode may answer :CODE/:PATH/... per offset.
   #:mode-word-boundary-kind
   #:mode-word-boundary-provider
   #:mode-word-boundary-subword-p
   #:document-word-boundary-kind
   #:document-word-boundary-kind-at
   ;; Which view a buffer should use: ask its mode (see MODE.LISP).
   #:install-mode-key-bindings
   ;; The buffer's effective command table: minor + major + global minor
   ;; stacked (see MODE.LISP).
   #:effective-command-table
   ;; Command sources: which file defines a command (see COMMAND-SOURCE.LISP).
   #:define-command
   ;; User / internal command visibility (see COMMAND-SOURCE.LISP).
   #:define-user-command
   #:define-internal-command
   #:register-user-command
   #:register-internal-command
   #:command-visibility
   #:user-command-p
   #:internal-command-p
   #:command-visible-p
   #:com-command-name-p
   ;; Key-binding entry point for packages and modes (see MACROS.LISP).
   #:bind-key
   #:bind-user-key
   #:register-command-source
   #:command-source
   #:command-source-string
   #:all-command-sources
   ;; Command metadata: safety / approval / undo group / agent-callable
   ;; (see COMMAND-SOURCE.LISP).  The platform policy reads only this table.
   #:register-command-metadata
   #:unregister-command-metadata
   #:command-metadata
   #:command-declared-p
   #:all-command-metadata
   #:split-command-declaration
   #:command-metadata-key-p
   ;; Switch mode: replace the view in every pane that shows the buffer (see MODE.LISP).
   #:set-buffer-mode
   #:current-cursor
   #:current-buffer-cursor
   #:with-current-cursor
   #:register-document-surface-motion-unit
   #:document-editor
   #:document-surface-repaint-inline-object
   #:document-surface-pointer-inside-p
   #:document-surface-caret-affinity
   #:document-surface-caret-goal
   #:document-surface-caret-prefix
   #:document-surface-caret-repaint-deferred-p
   #:document-surface-drag-anchor
   #:document-surface-drag-origin-x
   #:document-surface-drag-origin-y
   #:document-surface-whole-lines-p
   #:%document-surface-milliseconds-since
   #:%document-surface-session-editable-p
   #:*default-text-style*
   #:*document-surface-clip-band*
   #:*document-surface-last-layout-ms*
   #:*document-surface-last-refresh-ms*
   #:*document-surface-refresh-count*
   #:*document-surface-refresh-defer-count*
   #:*document-surface-refresh-instrumentation*
   #:*editor-pane-width*
   #:+document-surface-line-number-gutter+
   #:+document-surface-line-number-text-style+
   #:+document-surface-selection-ink+
   #:document-surface-action-regions
   #:document-surface-animation-generation
   #:document-surface-animation-objects
   #:document-surface-animation-pending-p
   #:document-surface-background-painter
   #:document-surface-block-frame-kinds
   #:document-surface-buffer-document-p
   #:document-surface-content-origin-x
   #:document-surface-current-pane
   #:document-surface-focus-pane
   #:document-surface-foreground-painter
   #:document-surface-overlay-painter
   #:document-surface-frame-session
   #:document-surface-gutter-width
   #:document-surface-hover-action
   #:document-surface-line-number-cache
   #:document-surface-line-number-cache-layout
   #:document-surface-line-numbers
   #:document-surface-pane-layout
   #:document-surface-paragraph-style
   #:document-surface-wrap-width
   #:editor-scroll-height
   #:make-document-layout-box
   #:ui-body-padding
   #:font-profile
   #:font-profile-family-name
   #:font-profile-code-family
   #:font-profile-metrics
   #:font-profile-name
   #:*font-epoch*
   #:*font-size*
   #:*style-epoch*
   #:block-fold-hidden-key
   #:block-fold-hidden-nodes
   #:block-fold-state
   #:document-surface-cache-mismatch-actual
   #:document-surface-cache-mismatch-document
   #:document-surface-cache-mismatch-expected
   #:ui-heading-scale
   #:ui-line-leading
   #:ui-prose-line-leading
   #:ui-prose-paragraph-gap
   #:layout-document
   #:layout-revision
   #:layout-epoch
   #:layout-width
   #:layout-annotation-count
   #:layout-node-count
   #:layout-font-key
   #:layout-typeset-p
   #:layout-line-break
   #:layout-justify
   #:layout-cjk-spacing
   #:layout-hidden-key
   #:typeset-metrics
   #:%document-surface-command-table-designator-for-session
   #:document-editor-command-table-override
   #:%document-surface-normalize-range
   #:document-editor-current
   #:document-editor-pane
   #:document-surface-backspace-range
   #:document-surface-delete-range-after
   #:document-view-panes
   #:frame-chat-caret-activity-at
   #:read-path-argument
   #:tree-document-session-read-only-p
   #:yank-fragment-into-session
   #:yank-source-fragment
   #:+inline-object-caret-gap+
   #:scroll
   #:ui-body-font-size
   #:ui-measure-doc-em
   #:*collect-presentation-segments-p*
   #:*presentation-document*
   #:*presentation-segments*
   #:canonical-document-position
   #:document-selection-text-range
   #:focus-target
   #:focus-target-caret-pane
   #:note-frame-ime-anchor
   #:apply-focus-target-port-focus
   #:maybe-refresh-ui-scale
   #:scale-poll-schedule
   #:frame-ime-anchor
   #:inline-animation-tick-generation
   #:inline-animation-tick-pane
   #:note-pane-presentation-segments
   #:paint-block-fold-indicators
   #:%document-child-count-at
   #:%document-first-leaf-position
   #:%document-last-leaf-position
   #:%document-next-sibling-position
   #:%document-position-after-path
   #:%document-position-before-top
   #:%document-previous-sibling-position
   #:%document-range-editable-p
   #:%document-same-top-p
   #:%document-surface-move-path-position
   #:%document-text-end-before-break
   #:%document-text-position-p
   #:%document-text-start-after-break
   #:document-caret-description
   #:text-editing-table
   #:%buffer-offset-position
   #:%buffer-point-offset
   #:block-at-caret
   #:block-fold-collapse-all-blocks
   #:block-fold-expand-all-blocks
   #:block-fold-toggle
   #:block-foldable-p
   #:block-folded-p
   #:frame-main-surface-original-session
   #:pane-presentation-segments
   #:plist-set-key
   #:plist-without-key
   #:presentation-argument-value
   #:top-level-block-index
   #:block-move-down
   #:block-move-up
   #:block-with-attributes
   #:current-surface-window
   #:heading-demote
   #:heading-level
   #:heading-promote
   #:heading-with-level
   #:list-indent
   #:list-outdent
   #:mark-block-attributes-edited
   #:refresh-after-structure-edit
   #:replace-top-level-block
   #:structure-edit-target
   #:+chat-icon-box+
   #:chat-input-clear
   #:chat-input-refresh-full
   #:chat-input-set-text
   #:frame-chat-anchor
   #:frame-chat-input-buffer
   #:frame-chat-input-drafts
   #:frame-chat-session
   #:frame-main-surface-session
   #:presented-block-url
   #:register-presented-block
   #:show-chat-session
   #:*chat-text-style*
   #:*chat-transcript-snapshots*
   #:*reading-extended-command*
   #:*window-width*
   #:+chat-transcript-cursor-ink+
   #:+chat-transcript-side-margin+
   #:chat-live-pane-width-cache
   #:chat-live-pane-width-cache-key
   #:chat-message-transcript-text
   #:chat-meta-ink
   #:chat-presentation-region-at
   #:chat-transcript-header
   #:frame-chat-input
   #:frame-chat-live-pane
   #:frame-chat-live-refresh-queued
   #:frame-chat-live-shown-p
   #:frame-chat-rack
   #:frame-chat-refresh-queued
   #:frame-chat-ui-lock
   #:refresh-chat-live-pane
   #:replace-buffer-text
   #:refresh-chat-transcript
   #:ui-ai-line-height
   #:%frame-document-panes
   #:chat-copy-markdown
   #:chat-focus-transcript
   #:chat-goal-input-cancel
   #:chat-goal-input-mode-p
   #:chat-input-history
   #:chat-input-mode
   #:chat-input-send
   #:chat-input-toggle-editor
   #:chat-interrupt
   #:chat-layout
   #:chat-layout-focus
   #:chat-layout-intent
   #:chat-scroll-transcript-to-bottom
   #:chat-session-document-for-display
   #:chat-surface-message-at-caret
   #:chat-surface-message-range
   #:chat-surface-pane
   #:chat-surface-scroll-by
   #:chat-toggle-folded
   #:chat-transcript-buffer
   #:chat-transcript-buffer-redraw
   #:chat-transcript-buffer-scroll-bottom
   #:chat-transcript-buffer-scroll-down
   #:chat-transcript-buffer-scroll-up
   #:chat-transcript-buffer-shown-p
   #:chat-transcript-follow
   #:chat-transcript-surface-follow-p
   #:chat-transcript-surface-refresh
   #:chat-transcript-surface-scroll-bottom
   #:chat-write
   #:com-chat-animate-whale
   #:com-chat-copy-markdown
   #:com-chat-focus-transcript
   #:com-chat-interrupt
   #:com-chat-refresh
   #:com-chat-refresh-all
   #:com-chat-refresh-live
   #:com-chat-refresh-status
   #:com-chat-scroll-to-bottom
   #:com-chat-surface-follow
   #:com-chat-surface-toggle-fold
   #:com-chat-toggle-folded
   #:com-chat-transcript-buffer
   #:com-chat-transcript-follow
   #:com-chat-write
   #:com-describe-chat-message
   #:com-focus-chat-input
   #:frame-chat-focus
   #:frame-chat-transcript-surface-pane
   #:new-chat
   #:refresh-chat-status
   #:set-font-size
   #:toggle-chat-group
   #:chat-input-table
   #:chat-surface-table
   #:*chat-input-history*
   #:*chat-registry-lock*
   #:*chat-session-frames*
   #:*chat-transcript-follow*
   #:*last-chat-frame*
   #:chat-status-button-region
   #:chat-status-send-region
   #:close-all-overlays
   #:frame-buffer-order
   #:frame-chat-live-reasoning-seen
   #:frame-chat-status
   #:stop-chat-clock
   #:chats-table
   #:*chat-input-height*
   #:*chat-panel-width*
   #:*status-pane-height*
   #:+chat-transcript-right-ink-slack+
   #:chat-composer-focus-state
   #:chat-composer-input-empty-p
   #:chat-composer-task-regions
   #:chat-task-bar-draw
   #:chat-task-bar-visible-p
   #:frame-chat-composer
   #:frame-chat-composer-expanded-p
   #:frame-chat-visible-p
   #:frame-editor-visible-p
   #:install-chat-transcript-pane
   #:make-chat-input-pane
   #:make-new-buffer
   #:vrack-pane
   #:chat-input-invalidate
   #:chat-layout-input-focusable-p
   #:chat-layout-transition
   #:set-editor-visible
   #:+chat-whale-frame-duration+
   #:chat-message-presentation
   #:chat-status-whale-record
   #:chat-transcript-scrolled-up-p
   #:draw-ui-icon
   #:chat-status-hover-p
   #:chat-status-pressed-p
   #:chat-goal-cancel-if-active
   #:reset-chat-input-history
   #:chat-task-bar-model
   #:chat-task-bar-signature-of
   #:frame-chat-task-bar-signature
   #:with-chat-pane-lock
   #:maybe-enable-chat-transcript-surface
   #:refresh-ai-status-bar
   #:frame-chat-pane-lock
   #:frame-chat-input-intent
   #:goal
   #:goal-clear
   #:goal-pause
   #:goal-resume
   #:goal-status
   #:plan-mode
   #:todos
   #:chat-user-message-p
   #:com-chat-composer-restore
   #:com-chat-reclaim-trees
   #:com-chat-store-error
   #:com-chat-transcript-ignore
   #:gesture-character
   #:gesture-command-modifier-p
   #:restart-last-turn
   #:%make-pending-question
   #:*ui-font-size*
   #:chat-persona
   #:com-chat-persona
   #:frame-user-question
   #:*info-pane-text-style*
   #:*chat-status-height*
   #:frame-chat-buffer-scroller
   #:*chat-scroll-height*
   #:frame-chat-content-width
   #:sync-chat-transcript-surface-width
   #:frame-chat-transcript-surface-active-p
   #:define-command-specializations
   #:com-document-window-quit
   #:com-document-window-refresh
   #:com-document-window-scroll-bottom
   #:com-document-window-scroll-down
   #:com-document-window-scroll-page-down
   #:com-document-window-scroll-page-up
   #:com-document-window-scroll-top
   #:com-document-window-scroll-up
   #:document-window-animation-tick-generation
   #:document-window-animation-tick-pane
   #:document-window-builder
   #:document-window-document-pane
   #:document-window-follow-bottom-p
   #:document-window-help-link-index
   #:document-window-pane-animation-generation
   #:document-window-pane-animation-objects
   #:document-window-pane-animation-pending-p
   #:document-window-pane-content-height
   #:document-window-pane-scroll
   #:document-window-pane-text-boxes
   #:document-window-pane-typeset-layout
   #:document-window-pane-typeset-metrics
   #:document-window-source
   #:document-window-source-epoch
   #:define-buffer-command
   #:document-editor-editor-pane
   #:document-editor-help-link-index
   #:document-editor-refresh-builder
   #:read-only-document-mode
   #:editor-window
   #:file-writable-p
   #:frame-main-surface-auto-p
   #:frame-main-surface-extra-panes
   #:frame-main-surface-fallback-buffer
   #:frame-main-surface-line-view-p
   #:frame-main-surface-old-command-table
   #:frame-main-surface-old-window
   #:frame-main-surface-tree-document
   #:open-raw-source
   #:open-tree-document-path
   #:relayout-frame
   #:window-buffer
   #:window-group-of
   #:main-document-surface-table
   #:main-line-view-table
   ;; FOCUS-TARGET 在 surface 包里按名字找这三张表；导出后 surface 才能 import。
   #:completion-table
   #:frame-chat-transcript-document-session
   #:frame-chat-transcript-document
   #:frame-chat-transcript-surface-session
   #:frame-chat-status-cache
   #:%focus-target-command-table
   #:%temporary-window-of-frame
   #:buffer-of-pane
   #:editor-area-visible-p
   #:focus-target-buffer
   #:focus-target-frame
   #:focus-target-overlays
   #:focus-target-owner
   #:focus-target-pane
   #:focus-target-present-pane
   #:focus-target-session
   #:frame-chat-info
   #:frame-chat-overlays
   #:frame-completion-session
   #:frame-editor-info
   #:frame-focus-owners
   #:frame-help-full-window-p
   #:search-test-for
   #:source-pager-load-page
   #:source-pager-state
   #:source-pager-total-characters
   #:block-fold-unfold-position
   #:isearch-document-surface
   #:refresh-editor-info-pane
   #:word-boundary-offset)

  (:export
   ;; Which pane draws the caret: only the one the keys go to (see GUI.LISP).
   #:caret-shown-p)


  ;; Inline objects: buffer items that are not characters and draw themselves
  ;; inside a line - an image, a formula, or anything else an extension
  ;; provides (see INLINE-OBJECT.LISP).
  (:export
   #:inline-object-p
   #:inline-object-metrics
   #:inline-object-typeset-box
   #:inline-object-sub-boxes
   #:inline-object-sub-box-source-at
   #:inline-object-click
   #:inline-object-insert-character
   #:inline-object-newline
   #:inline-object-kill
   #:inline-object-paragraph
   #:inline-object-caret-p
   #:inline-object-at-position
   #:inline-object-delete
   #:inline-object-move
   #:inline-object-line-edge
   #:inline-object-extend-selection
   ;; MI1: a package can run before the built-in Esc routing (leave a formula).
   #:register-focus-escape-handler
   #:unregister-focus-escape-handler
   #:inline-object-enter
   #:inline-object-copy-object
   #:inline-object-break-pieces
   #:paint-inline-object-piece
   #:inline-object-undo
   #:inline-object-redo
   #:inline-object-mouse-p
   #:inline-object-mouse-down
   #:inline-object-mouse-move
   #:inline-object-mouse-up
   #:inline-object-hover
   #:inline-object-hover-p
   #:inline-object-pointer-leave
   #:animated-inline-object-p
   #:animated-inline-object-frame-token
   #:animated-inline-object-next-delay
   #:animated-inline-object-tick
   #:draw-inline-object
   #:foreign-object-ink
   #:present-inline-object
   #:present-text-span
   #:present-node-segment
   #:insert-document
   #:open-path
   #:save-buffer-file
   #:save-buffer-as
   #:current-buffer
   #:current-line-number
   #:current-column
   #:cursor-line-number
   #:cursor-column
   #:set-buffer-caret-line-column
   #:buffer-line-string
   #:buffer-file
   #:*open-link-function*
   #:*link-opened-hook*
   #:open-link
   #:open-link-externally
   #:open-link-at-position
   #:register-link-scheme
   #:unregister-link-scheme
   #:link-value-at-position
   ;; Read one free-form line: for package commands that ask for an argument
   ;; (see CHAT-INPUT.LISP).
   #:read-minibuffer-line
   ;; CG1.2: non-blocking minibuffer notification with an exit-box callback.
   #:notify
   ;; CG1.2: inline accepting-values forms (one field / several fields).
   #:ask
   #:ask-field-prompt-text
   #:ask-fields
   #:choose-one
   #:choose-many
   #:ask-async
   #:ask-pane
   #:ask-pane-submit
   #:ask-pane-close
   #:overlay-bottom-gap
   #:ask-pane-result
   #:ask-pane-cancelled
   #:ask-pane-done-p
   ;; FM3 F3.1：自绘表单的字段模型 + FORM-CURSOR。
   #:make-ask-form
   #:ask-form-fields
   #:ask-form-field-count
   #:ask-form-field
   #:ask-form-current-field
   #:ask-form-index
   #:ask-form-current-text
   #:ask-form-insert-character
   #:ask-form-backspace
   #:ask-form-delete
   #:ask-form-move-caret
   #:ask-form-toggle-boolean
   #:ask-form-goto-field
   #:ask-form-next-field
   #:ask-form-previous-field
   #:ask-form-validate
   #:ask-form-result
   #:ask-form-submit
   #:ask-form-cancel
   #:ask-form-done-p
   #:ask-form-submitted-p
   #:ask-form-cancelled-p
   #:ask-form-invalid
   #:ask-form-navigable
   #:ask-form-cursor
   #:ask-field-name
   #:ask-field-prompt-text
   #:ask-field-type
   #:ask-field-current-value
   #:ask-field-caret
   #:ask-field-error
   #:ask-field-required
   #:ask-field-validate
   #:ask-field-text-p
   ;; M-x: command metadata, the selector provider registry, the overlay host
   ;; and the state directory (API v5 exports this narrow face).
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
   #:extended-command-history
   #:read-extended-command-fallback
   #:item-at-point
   #:refresh-current-pane
   #:refresh-document-panes
   #:insert-document-object
   #:insert-characters
   #:erase-buffer-document
   #:inline-object-presentation-type
   #:box-object
   #:box-object-name
   #:box-object-width
   #:box-object-ascent
   #:box-object-descent
   #:make-box-object
   ;; Node renderers: one way to draw a document node (see RENDERER.LISP).  The
   ;; editor's text segments go through RENDER-TEXT; TS typeset uses the same
   ;; primitives, and NODE-METRICS / RENDER-NODE remain for node dispatch.
   #:render-context
   #:make-render-context
   #:render-context-text-style
   #:render-context-ink
   #:render-context-background-ink
   #:render-context-presentation
   #:render-context-attributes
   #:text-render-metrics
   #:content-text-style
   #:content-ink
   #:text-attributes-text-style
   #:text-attributes-ink
   #:render-text
   #:render-inline-object
   #:node-metrics
   #:render-node
   ;; Reusable document surface: one session + layout/caret/selection/scroll.
   #:*document-surface-line-break*
   #:*document-surface-justify-p*
   #:*document-surface-cjk-spacing-p*
   #:document-surface-pane
   #:document-surface-pane-of-frame
   #:document-surface-session
   #:document-surface-set-session
   #:current-document-session
   #:current-view-state
   #:document-surface-document
   #:document-surface-editable-p
   #:document-surface-layout
   #:document-surface-content-height
   #:document-surface-scroll-limit
   #:document-surface-scroll
   #:document-surface-ensure-caret-visible
   #:document-surface-caret
   #:document-surface-set-caret
   #:document-surface-selection
   #:document-surface-set-selection
   #:document-surface-mark
   #:document-surface-set-mark
   #:document-surface-clear-mark
   #:document-surface-select-object
   #:document-surface-copy
   ;; surface 的 C-x h / C-c C-w
   #:document-surface-select-all
   #:document-surface-unit-range
   #:document-surface-move-by-paragraph
   #:document-surface-line-edge
   #:document-surface-position-from-flat
   #:document-surface-click
   #:document-surface-object-box-at-pixel
   #:document-surface-object-editable-p
   #:document-surface-display
   #:document-surface-refresh
   #:document-surface-request-refresh
   #:document-surface-refresh-pending-p
   #:document-surface-reset-refresh-counts
   #:document-surface-invalidate-layout
   #:document-surface-table
   ;; T5a: typeset metrics/paint（CLIM 后端留在 GUI，不进 typeset 引擎）。
   #:clim-metrics
   #:make-clim-metrics
   #:typeset-object-box
   #:typeset-object-box-object
   #:typeset-object-box-children
   #:paint-typeset-layout
   #:note-painted-inline-object
   ;; Editable document view: text-run editing primitives and the frame opener.
   #:document-editor-session
   #:open-document-editor
   ;; Cut 2: command outcome protocol (one command path + outcome/restart vocabulary).
   #:command-outcome
   #:command-outcome-status
   #:command-outcome-command
   #:command-outcome-args
   #:command-outcome-value
   #:command-outcome-condition
   #:command-outcome-code
   #:command-outcome-message
   #:command-outcome-recoveries
   #:command-outcome-undo-group
   #:command-outcome-plist
   #:command-outcome-ok-p
   #:command-outcome-failed-p
   #:command-outcome-cancelled-p
   #:command-failed
   #:command-failed-outcome
   #:make-command-outcome
   #:record-command-failure
   #:execute-command
   #:*command-interactive-p*
   #:*command-restart-chooser*
   #:*command-outcome*)
  ;; EP1 A0: structured eval.  The API facade re-exports these in v14; the
  ;; editor-side names are exported here so audits and the tool layer do not
  ;; need double colons.
  (:export
   #:platform-runtime-print
   #:platform-page-root
   #:platform-render-page
   #:platform-inspect
   #:platform-eval-child
   #:platform-debug-report
   #:editor-call-command-in-frame
   #:frame-main-surface-pane
   #:help-find-symbol
   #:parse-command-argument
   #:command-required-args
   #:split-window-in-frame
   #:show-buffer)
  ;; GP1.1 拆分后 chat / platform / surface 仍在用的 base 入口。2026-12-08 补齐：
  ;; 这些名字原来只在 base 内部，消费包写出来会读到各自包里的同名符号，运行时
  ;; 报 undefined function；导出后才能 :import-from 到消费包。
  (:export
   #:buffer-external-change-p
   #:buffer-for-name
   #:%chat-call
   #:close-overlay
   #:close-temporary-window
   #:command-condition-code
   #:command-outcome-backtrace
   #:delete-window-in-frame
   #:design-px
   #:editor-buffer-by-designator
   #:find-buffer-for-object
   #:frame-chat-clock-thread
   #:frame-chat-clock-token
   #:frame-chat-input-intent-draft
   #:frame-editor-edit
   #:frame-editor-read
   #:frame-last-command-outcome
   #:frame-user-question-lock
   #:frame-user-question-queue
   #:gesture-char-or-key-name
   #:gesture-control-key-p
   #:gesture-meta-key-p
   #:help-all-commands
   #:help-binding-sequence
   #:help-command-bindings
   #:help-command-display-name
   #:help-command-source-line
   #:help-line-at-character-offset
   #:help-out-missing-note
   #:help-sequence-string
   #:help-show-topic
   #:help-symbol-source-info
   #:inline-object-position-at
   #:inline-object-select-internal
   #:open-overlay
   #:open-temporary-window
   #:parse-presentation-path-string
   #:presentation-argument-target-pane
   #:presentation-argument-kind
   #:read-presentation-argument
   #:presentation-handle-at-layout-path
   #:presentation-kind-label
   #:read-path-into-buffer
   #:%replace-buffer-from-source
   #:set-chat-visible
   #:%string-document-nodes
   #:unique-buffer-name
   #:with-help-errors))
