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
                #:*editor-thread*)
  (:import-from #:eikonal.typesetting.clim
                #:animated-inline-object-frame-token
                #:animated-inline-object-next-delay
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
                #:inline-object-p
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

  (:import-from #:eikonal.esclados.pane
                #:pane-mixin)
  (:import-from #:eikonal.esclados.top-level
                #:frame-standard-output-stream
                #:top-level)

  (:import-from #:eikonal.esclados.command-table-manipulation
                #:set-key)

  (:import-from #:eikonal.esclados.minibuffer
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
   ;; 字体 profile（R-font-scopes）：注册一套命名字体，或给当前视图选一套。
   #:define-font-profile
   #:set-window-font-profile
   #:set-window-view-style-function
   #:global-table
   #:motion-table
   #:ascii-insert-table
   #:insert-table
   #:delete-table
   ;; 纯文本命令表（GLOBAL-COMMAND-TABLE.LISP）：帮助/补全/聊天输入框/line view 都用。
   #:fundamental-table
   ;; Word-boundary kind (WB1 Stage 3): a mode may answer :CODE/:PATH/... per offset.
   #:mode-word-boundary-kind
   #:mode-word-boundary-provider
   #:mode-word-boundary-subword-p
   #:document-word-boundary-kind
   #:list-size
   #:push-to-prefix
   #:pop-from-prefix
   #:push-to-suffix
   #:pop-from-suffix
   #:prefix-to-suffix
   #:suffix-to-prefix
   #:adjust-prefix-and-suffix
   #:scavenge
   #:make-mode-analyzer
   ;; Which view a buffer should use: ask its mode (see MODE.LISP).
   #:make-mode-view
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
   #:command-table
   #:left-gutter
   #:with-current-cursor
   #:register-document-surface-motion-unit
   #:document-editor
   #:document-surface-repaint-inline-object
   #:document-surface-pointer-inside-p
   #:document-surface-caret-affinity
   #:document-surface-caret-goal
   #:document-surface-caret-repaint-deferred-p
   #:document-surface-drag-anchor
   #:document-surface-drag-origin-x
   #:document-surface-drag-origin-y
   #:document-surface-scrollbar-drag
   #:document-surface-scrollbar-hover
   #:document-surface-whole-lines-p
   #:%document-surface-milliseconds-since
   #:%document-surface-session-editable-p
   #:*default-text-style*
   #:*document-surface-clip-band*
   #:*document-surface-last-display-ms*
   #:*document-surface-last-layout-ms*
   #:*document-surface-last-refresh-ms*
   #:*document-surface-refresh-count*
   #:*document-surface-refresh-defer-count*
   #:*document-surface-refresh-instrumentation*
   #:*document-surface-scene-rebuild-count*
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
   #:document-surface-frame-session
   #:document-surface-gutter-width
   #:document-surface-hover-action
   #:document-surface-line-number-cache
   #:document-surface-line-number-cache-layout
   #:document-surface-line-numbers
   #:document-surface-pane-layout
   #:document-surface-paragraph-style
   #:document-surface-scene-cache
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
   #:inline-animation-tick-generation
   #:inline-animation-tick-pane
   #:note-pane-presentation-segments
   #:paint-block-fold-indicators
   #:presentation-accept-active-p
   #:document-surface-default-paragraph-style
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
   #:chat-input-insert
   #:chat-input-submit
   #:chat-input-newline
   #:chat-input-swap-session-draft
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
   #:document-surface-caret-moved
   #:focus-frame-on
   #:focus-target-kind
   #:frame-chat-input
   #:frame-chat-live-pane
   #:frame-chat-live-refresh-queued
   #:frame-chat-live-shown-p
   #:frame-chat-rack
   #:frame-chat-refresh-queued
   #:frame-chat-ui-lock
   #:refresh-chat-live-pane
   #:replace-buffer-text
   #:chat-transcript-surface-pane
   #:chat-input-pane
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
   #:com-motion-mark-word
   #:com-motion-word-backward
   #:com-motion-word-extend
   #:com-motion-word-forward
   #:frame-chat-focus
   #:frame-chat-transcript-surface-pane
   #:new-chat
   #:refresh-chat-status
   #:set-font-size
   #:toggle-chat-group
   #:chat-input-table
   #:chat-surface-table
   #:*chat-input-history*
   #:*chat-question-choice-records*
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
   #:chat-composer-pane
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
   #:chat-status-pane
   #:vrack-pane
   #:chat-input-invalidate
   #:chat-layout-input-focusable-p
   #:chat-layout-transition
   #:refresh-focus-panes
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
   #:%make-question-choice
   #:*ui-font-size*
   #:chat-persona
   #:com-chat-persona
   #:frame-user-question
   #:pending-question-choice
   #:question-choice-chosen
   #:question-choice-index
   #:question-choice-labels
   #:question-choice-question
   #:*info-pane-text-style*
   #:*chat-status-height*
   #:frame-chat-buffer-scroller
   #:*chat-scroll-height*
   #:frame-chat-content-width
   #:sync-chat-transcript-surface-width
   #:frame-chat-transcript-surface-active-p
   #:define-command-specializations)

  (:export
   ;; Which pane draws the caret: only the one the keys go to (see GUI.LISP).
   #:caret-shown-p)

  ;; Layout protocol: (line, column) <-> pixels.  A view may specialize any of
  ;; these; the default methods are the fixed grid (see EIKONAL.CLIM.VIEW.LISP).
  (:export
   #:view-stream
   #:view-buffer
   #:view-text-dimensions
   #:view-text-style
   #:view-line-top
   #:view-line-height
   #:view-line-width
   #:view-layout-height
   #:view-layout-width
   #:view-line-at-y
   #:view-column-x
   #:view-column-at-x
   #:view-position-at-pixel
   #:view-position-pixels
   #:view-inline-object-at-pixel
   #:view-wrap-width
   ;; A grey placeholder drawn while the buffer is empty (chat input box).
   #:view-placeholder)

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
   #:inline-object-caret-p
   #:inline-object-at-position
   #:inline-object-delete
   #:inline-object-move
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
   #:animated-inline-object-p
   #:animated-inline-object-frame-token
   #:animated-inline-object-next-delay
   #:draw-inline-object
   #:foreign-object-ink
   #:present-inline-object
   #:present-text-span
   #:insert-document
   #:open-path
   #:save-buffer-file
   #:save-buffer-as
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
   #:register-link-scheme
   #:unregister-link-scheme
   #:link-value-at-position
   ;; Read one free-form line: for package commands that ask for an argument
   ;; (see CHAT-INPUT.LISP).
   #:read-minibuffer-line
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
   #:document-surface-scroll-to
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
   #:document-surface-copy-selection-or-node
   #:document-surface-unit-range
   #:document-surface-write-file
   #:document-surface-move-by-paragraph
   #:document-surface-move-by-word
   #:document-surface-line-edge
   #:document-surface-flat-position
   #:document-surface-position-from-flat
   #:document-surface-click
   #:document-surface-link-at
   #:document-surface-position-at-pixel
   #:document-surface-object-box-at-pixel
   #:document-surface-object-editable-p
   #:document-surface-display
   #:document-surface-refresh
   #:document-surface-request-refresh
   #:document-surface-refresh-pending-p
   #:document-surface-reset-refresh-counts
   #:document-surface-invalidate-layout
   #:document-surface-move-caret
   #:document-surface-command-table-designator
   #:document-surface-sync-command-table
   #:document-surface-table
   #:open-document-session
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
   #:eval-form
   #:eval-string
   #:eval-batch
   #:eval-in-child
   #:eval-result
   #:eval-result-status
   #:eval-result-values
   #:eval-result-printed
   #:eval-result-output
   #:eval-result-condition
   #:eval-result-restarts
   #:eval-result-backtrace
   #:eval-result-warnings
   #:eval-result-image
   #:eval-result-duration
   #:eval-result-package
   #:platform-runtime-print
   #:%eval-shorten-text
   #:platform-page-root
   #:platform-render-page
   #:platform-inspect
   #:platform-eval-child
   #:platform-document-summary
   #:platform-debug-report
   #:platform-commands
   #:platform-buffer-state
   #:eval-session-transcript-summary
   #:eval-session-reset
   #:eval-session-replay
   #:eval-session-plist
   #:editor-call-command-in-frame
   #:frame-main-surface-pane
   #:platform-command-policy
   #:help-find-symbol
   #:parse-command-argument
   #:command-required-args
   #:platform-current-document
   #:%eval-condition-wire
   #:split-window-in-frame
   #:show-buffer
   #:*eval-session-id*
   #:*eval-approval*
   #:*eval-log-hook*
   #:eval-result-source
   #:eval-result-form
   #:eval-result-batch
   #:eval-result-plist
   #:eval-result-summary
   #:eval-request
   #:make-eval-request
   #:incomplete-form
   #:eval-error
   #:eval-denied
   #:image-status
   #:image-status-plist
   #:write-core-metadata))
