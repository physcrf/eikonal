;;; Package EIKONAL.BASE: `(:use #:common-lisp)`, the local nicknames used by the
;;; editing layer, and the exported base protocol symbols for buffers, analyzers,
;;; views, windows, applications, decorations, and friends.
(cl:defpackage #:eikonal.base
  (:use
   #:common-lisp)

  (:import-from #:eikonal.core
                #:eikonal.error)

  (:import-from #:eikonal.page
                #:*page-requires*
                #:*page-strict*
                #:+page-format-version+
                #:collect-page-providers
                #:define-page-operator
                #:document
                #:document-elements
                #:document-read-only-p
                #:eval-page-elements
                #:eval-page-form
                #:make-document-page
                #:make-page-header
                #:page-error
                #:page-form-error
                #:page-form-error-form
                #:page-form-providers
                #:page-form-source
                #:page-header
                #:page-header-body-start
                #:page-header-error
                #:page-header-missing
                #:page-header-read-only-p
                #:page-header-requires
                #:page-header-version
                #:page-operator-entry
                #:page-operator-not-allowed
                #:page-operator-not-allowed-form
                #:page-operator-not-allowed-operator
                #:page-operator-not-registered
                #:page-operator-not-registered-operator
                #:page-operator-p
                #:page-operator-provider
                #:page-provider-declared-p
                #:page-provider-not-declared
                #:page-provider-not-declared-form
                #:page-provider-not-declared-operator
                #:page-provider-not-declared-provider
                #:page-version-unsupported
                #:page-version-unsupported-version
                #:read-page-header
                #:read-page-header-from-string
                #:too-many-placeholders
                #:write-page-header                #:%handle-package-error
                #:%header-line-p
                #:%literal-page-value-p
                #:%page-operator-provider
                #:%page-placeholder
                #:%page-provider-name
                #:%page-readtable
                #:%parse-header-line
                #:%parse-read-only
                #:%presentation-annotation-at
                #:%stub-package-taken-over-p
                #:%text-run-elements
                #:*page-current-provider*
                #:*page-operators*
                             #:block-page-element-p
                             #:document-accepts-page-elements-p
                #:document-block-capable-p
                #:document-block-child-elements
                #:document-decoration-object
                #:document-decoration-presentation-p
                #:document-form
                #:document-form-equal
                #:document-from-page
                #:document-node-from-page-element
                #:document-node-page-elements
                #:document-nodes-from-page-elements
                #:document-of-buffer
                #:document-page-elements
                #:document-page-form
                #:document-page-incompatible
                #:document-page-incompatible-document
                #:document-page-incompatible-elements
                #:document-plain-value-p
                #:document-self-evaluating-p
                #:document-value-form
                #:element-form
                #:ensure-document-accepts-page-elements
                             #:fragment-document-elements
                #:literal-form
                #:literal-form-source
                #:make-block-page
                #:make-literal-form
                             #:page-elements-with-blocks-p
                                          #:text-run-elements
                #:too-many-placeholders-count
)

  (:import-from #:eikonal.file-io
                #:+document-file-type+
                #:+document-format-version+
                #:*file-formats*
                #:register-file-format
                #:unregister-file-format
                #:file-format-for-path
                #:document-file-p
                #:load-document
                #:load-document-from-stream)

  (:import-from #:eikonal.mode
                #:hook
                #:hook-p
                #:hook-name
                #:hook-documentation
                #:hook-entries
                #:hook-local-entries
                #:hook-functions
                #:define-hook
                #:register-hook
                #:find-hook
                #:all-hooks
                #:add-hook
                #:remove-hook
                #:clear-hook
                #:run-hook
                #:run-hook-for-buffer
                #:before-read-hook
                #:after-read-hook
                #:before-save-hook
                #:after-save-hook
                #:buffer-closed-hook
                #:after-command-hook
                #:definition-source
                #:source-location-p
                #:source-location-string
                #:%call-mode-lifecycle
                #:%ensure-mode-instance
                #:%expand-mode-definition
                #:%mode-allows-document-operation-p
                #:%mode-class-designator
                #:%mode-hook-name
                #:%mode-variable-in-list
                #:%unquote
                #:*command-table-generation*
                #:*global-editor-variables*
                #:*global-minor-modes*
                #:*mode-definition-counter*
                #:*mode-error-reporter*
                #:*modes*
                #:+default-document-capabilities+
                #:+document-capability-keywords+
                #:+document-operation-capabilities+
                #:active-minor-mode-names
                #:active-minor-modes
                #:active-mode-command-tables
                #:all-active-modes
                #:all-minor-modes
                #:all-modes
                #:all-registered-modes
                #:buffer-character-offset
                #:buffer-comment-syntax
                #:buffer-mode-state
                #:buffer-package
                #:define-global-minor-mode
                #:define-minor-mode
                #:define-mode
                #:disable-minor-mode
                #:document-node-capability
                #:document-operation-capability
                #:drop-mode-state
                #:editor-variable
                #:enable-minor-mode
                #:ensure-mode-object
                #:enter-mode
                #:find-mode
                #:global-editor-variable
                #:global-minor-mode
                #:install-mode-keys
                #:invalidate-buffer-command-table
                #:leave-mode
                #:make-mode-state
                #:minor-mode
                #:minor-mode-active-p
                #:mode
                #:mode-allows-operation-p
                #:mode-before-p
                #:mode-defun-bounds
                #:mode-document-capabilities
                #:mode-document-editable-p
                #:mode-enter
                #:mode-evaluate
                #:mode-indent-line
                #:mode-leave
                #:mode-mixin
                #:mode-name-of
                #:mode-parse-document
                #:mode-serialize-document
                #:mode-state
                #:mode-summary
                #:mode-summary-string
                #:mode-symbol-at-point
                #:mode-variable
                #:note-global-mode-change
                #:order-modes
                #:read-only-mode-disable
                #:read-only-mode-enable
                #:register-mode
                #:report-mode-error
                #:run-minor-mode-hook
                #:run-mode-hook
                #:run-mode-leave-hook
                #:toggle-minor-mode
                #:unregister-mode
                #:with-optional-value
                #:%entry-depth
                #:%entry-function
                #:%insert-entry
                #:*hooks*
                #:buffer-command-table-cache
                #:buffer-command-table-generation
                #:buffer-editor-variables
                #:buffer-minor-modes
                #:buffer-mode
                #:buffer-mode-states
                #:ensure-hook
                #:hook-key
                #:minor-mode-disable-hook
                #:minor-mode-enable-hook
                #:mode-command-table
                #:mode-comment-syntax
                #:mode-definition-order
                #:mode-description
                #:mode-documentation
                #:mode-hook
                #:mode-key-bindings
                #:mode-leave-hook
                #:mode-lighter
                #:mode-name
                #:mode-parent
                #:mode-priority
                #:mode-source
                #:mode-state-class
                #:mode-variables
                #:state-buffer
                #:state-mode)

  (:import-from #:eikonal.buffer
                #:buffer
                #:buffer-saved-document
                #:buffer-file-format
                #:buffer-name
                #:%buffer-package
                #:buffer-filepath
                #:buffer-file-write-time
                #:buffer-file-saved-p
                #:buffer-change-generation
                #:buffer-read-only-p
                #:buffer-lazy-layout-p
                #:buffer-properties
                #:buffer-local-value
                #:note-whole-buffer-change
                #:*allow-read-only-edit*
                #:check-buffer-writable                #:add-decoration
                #:adjust-decorations-for-deletion
                #:adjust-decorations-for-insertion
                #:adjust-decorations-for-line-join
                #:adjust-decorations-for-line-split
                #:adjust-decorations-for-region-deletion
                #:adjust-decorations-for-string-insertion
                #:buffer-decorations
                #:clear-decorations
                #:consume-decoration-change
                #:decorated-buffer-mixin
                #:decoration-attributes-at
                #:decoration-change-line
                #:decoration-change-serial
                #:decoration-covers-p
                #:decoration-p
                #:decoration
                #:decoration-attributes
                #:decorations
                #:line-decoration-list
                #:make-decoration
                #:map-decorations
                #:map-position-after-line-join
                #:map-position-after-line-split
                #:map-position-after-region-deletion
                #:map-position-after-string-insertion
                #:note-decoration-change
                #:remove-decorations-with-tag
                #:replace-decorations
                #:decoration-start-line
                #:decoration-start-column
                #:decoration-end-line
                #:decoration-end-column
)

  (:local-nicknames
   (#:edit        #:eikonal.text.editing)
   ;; The document protocol (see DOCUMENTATION/DOCUMENT-MODEL.MD).  A short
   ;; nickname keeps method definitions readable without exporting protocol
   ;; symbols from here.
   (#:doc         #:eikonal.document))

  (:export
   #:buffer
   #:make-empty-standard-buffer
   #:fill-buffer-from-stream
   ;; A buffer projected through the document protocol: positions, ranges and
   ;; fragments (see BUFFER-DOCUMENT-NEUTRAL.LISP).
   #:buffer-fragment
   #:insert-nodes-at-cursor
   ;; DS1 P1：document 自己拥有纯文本的 backend（见 TEXT-DOCUMENT.LISP）。
   #:text-document
   #:make-text-document-from-string
   #:make-text-document-from-stream
   #:write-text-document-to-stream
   #:document-line-invariant-error
   #:document-line-invariant-error-check
   #:document-line-invariant-error-detail
   #:check-document-line-index
   #:check-document-invariants-strict
   #:text-document-line-count
   #:text-document-line-text
   #:text-document-position
   #:text-document-line-column
   #:document-position-line-column
   #:document-line-column-position
   ;; DS1 P3：正文存 document 的 buffer（见 TEXT-BUFFER.LISP）。
   #:text-buffer
   #:make-empty-text-buffer
   #:make-text-buffer-from-string
   ;; 默认 scratch：空缓冲区，外部表示记成 :DOCUMENT（eikon 页面）。
   #:make-scratch-buffer
   #:text-buffer-from-stream
   #:fill-text-buffer-from-stream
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
   #:make-decoration
   #:replace-decorations
   #:add-decoration
   #:clear-decorations
   #:remove-decorations-with-tag
   #:consume-decoration-change
   #:line-decoration-list
   #:decoration-attributes-at
   #:decoration-covers-p
   #:adjust-decorations-for-insertion
   #:adjust-decorations-for-string-insertion
   #:adjust-decorations-for-deletion
   #:adjust-decorations-for-region-deletion
   #:adjust-decorations-for-line-split
   #:adjust-decorations-for-line-join
   ;; Undo/redo: primitive edits go into the open document transaction;
   ;; C-_ walks document history only.
   #:with-undo-suppressed
   #:*document-command-context-p*
   #:*undo-recording*
   ;; Kill ring: the Emacs-style global store for kills and copies (see
   ;; KILL-RING.LISP).  Entries are document fragments, each optionally carrying
   ;; origin records (buffer, mode, line/column) so a kill can be traced back.
   #:*kill-ring*
   #:*kill-ring-index*
   #:+kill-ring-max+
   #:*kill-ring-append-next*
   #:*last-command*
   #:kill-ring-changed-hook
   #:kill-ring-empty-p
   #:kill-ring-length
   #:kill-ring-contents
   #:kill-ring-current
   #:kill-ring-current-text
   #:kill-ring-current-origin
   #:kill-ring-current-origins
   #:kill-ring-push
   #:kill-ring-rotate
   #:kill-ring-reset
   #:kill-ring-reset-index
   #:kill-ring-note-yank
   #:kill-ring-clear-yank
   #:*kill-ring-yank-buffer*
   #:*kill-ring-yank-start*
   #:*kill-ring-yank-end*
   ;; A kill's provenance: where the fragment came from, and the GUI hook that
   ;; jumps back to it (see KILL-RING.LISP).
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
   #:open-kill-ring-origin
   ;; Fragments back into a buffer (see FRAGMENT-BUFFER.LISP): a paste inserts a
   ;; fragment's nodes as items and its annotations as decorations.
   #:insert-fragment
   #:fragment-text
   ;; Modes: a named state a buffer can be in - which command table its keystrokes
   ;; are looked up in, what its editor variables default to, and which view
   ;; displays it (see MODE.LISP).  A major mode plus any number of minor modes.
   #:mode
   #:minor-mode
   #:global-minor-mode
   #:mode-name
   #:mode-description
   #:mode-documentation
   #:mode-priority
   #:mode-lighter
   #:mode-parent
   #:mode-variables
   #:mode-command-table
   #:mode-hook
   #:mode-leave-hook
   #:mode-source
   #:mode-definition-order
   #:mode-state-class
   #:mode-comment-syntax
   #:buffer-comment-syntax
   #:mode-indent-line
   #:mode-key-bindings
   #:install-mode-keys
   #:install-mode-keys-hook
   #:mode-summary
   #:mode-summary-string
   ;; Document capabilities and sessions (see MODE.LISP / DOCUMENT-SESSION.LISP):
   ;; a mode declares the nodes/operations it allows, and the session binds a
   ;; document, its mode and a backend together.
   #:+document-capability-keywords+
   #:+default-document-capabilities+
   #:+document-operation-capabilities+
   #:document-operation-capability
   #:document-node-capability
   ;; Generic tree document + file-format registry (v5): the core names no
   ;; concrete format class.
   #:document-format
   #:document-format-name
   #:document-format-types
   #:document-format-mode
   #:document-format-reader
   #:document-format-writer
   #:document-format-serializer
   #:document-format-form-function
   #:document-format-suggested-extension
   #:document-format-description
   #:register-document-format
   #:unregister-document-format
   #:unregister-document-formats-for-package
   #:document-format-package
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
   #:page-elements-with-blocks-p
   ;; UD2 unified page codec: one mapping between page elements and nodes.
   #:document-node-from-page-element
   #:document-nodes-from-page-elements
   #:document-from-page
   #:document-node-page-elements
   #:document-block-child-elements
   #:document-page-elements
   #:document-page-form
   #:document-block-capable-p
   #:document-accepts-page-elements-p
   #:ensure-document-accepts-page-elements
   #:document-page-incompatible
   ;; Public page-codec surface (the eikon package uses it for its own format):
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
   #:text-mode-state
   #:text-mode-state-forced-read-only-p
   #:text-document-has-objects
   #:text-document-has-objects-document
   #:text-document-has-objects-p
   #:mode-document-capabilities
   #:mode-document-editable-p
   #:mode-parse-document
   #:mode-serialize-document
   #:mode-allows-operation-p
   #:document-session
   #:make-document-session
   #:make-buffer-document-session
   #:session-document
   #:session-mode
   #:session-backend
   #:session-view-state
   #:session-read-only-p
   #:page-read-only-p
   #:page-read-only-reason
   ;; 页面身份：这一页背后的文件/目录（见 DOCUMENT-SESSION.LISP 末节）。
   #:document-pathname
   #:document-chat-anchor-override
   #:session-pathname
   ;; UD2: backend-independent document operations (modified/read-only/save/format).
   #:document-modified-p
   #:document-read-only
   #:document-saveable-p
   #:document-save
   #:document-format-label
   #:session-edit
   #:session-undo
   #:session-redo
   #:session-parse
   #:session-serialize
   #:session-object-at
   #:session-command-table-override
   #:ensure-document-operation
   #:document-operation-read-only-p
   #:document-view-state
   #:make-view-state
   #:view-state-caret
   #:view-state-selection
   #:view-state-scroll
   #:view-state-mark
   ;; Per-window package-private state: link hit/selection/edit drafts and math
   ;; formula edit state live here, not in globals.
   #:view-state-package-state
   ;; Pane -> document session: packages use it to find the current view state
   ;; without touching UI internals.
   #:view-document-session
   #:document-operation-not-allowed
   #:document-operation-not-allowed-mode
   #:document-operation-not-allowed-operation
   #:document-operation-not-allowed-capability
   #:document-operation-not-allowed-node
   #:document-operation-unsupported
   #:document-operation-unsupported-mode
   #:document-operation-unsupported-operation
   ;; Per-buffer state: a mode declares :STATE-CLASS, created on entry and
   ;; dropped on leave (see MODE.LISP).
   #:mode-state
   #:state-mode
   #:state-buffer
   #:make-mode-state
   #:mode-enter
   #:mode-leave
   #:buffer-mode-state
   #:buffer-mode-states
   #:enter-mode
   #:leave-mode
   #:drop-mode-state
   #:*mode-error-reporter*
   #:report-mode-error
   #:define-mode
   #:define-minor-mode
   #:read-only-mode
   #:define-global-minor-mode
   #:register-mode
   #:unregister-mode
   #:find-mode
   #:all-modes
   #:all-registered-modes
   #:all-minor-modes
   #:ensure-mode-object
   #:mode-variable
   #:mode-mixin
   #:buffer-mode
   #:buffer-editor-variables
   #:buffer-minor-modes
   #:buffer-command-table-cache
   #:buffer-command-table-generation
   #:*command-table-generation*
   #:note-global-mode-change
   #:minor-mode-active-p
   #:active-minor-modes
   #:all-active-modes
   #:active-mode-command-tables
   #:active-minor-mode-names
   #:invalidate-buffer-command-table
   #:enable-minor-mode
   #:disable-minor-mode
   #:toggle-minor-mode
   #:run-mode-hook
   #:run-mode-leave-hook
   #:run-minor-mode-hook
   #:editor-variable
   #:global-editor-variable
   ;; File types: which major mode a path opens in (see FILE-TYPE.LISP).
   #:define-file-type
   #:define-file-association
   #:define-file-associations
   #:define-interpreter-mode
   #:register-file-type
   #:register-file-name-association
   #:register-interpreter-mode
   #:unregister-file-type
   #:unregister-file-name-association
   #:unregister-interpreter-mode
   #:find-mode-for-pathname
   #:all-file-type-associations
   ;; Directory-local mode overrides: `.eikonal-modes` in a project directory
   ;; (see DIRECTORY-MODES.LISP).
   #:+directory-modes-filename+
   #:directory-modes-file
   #:read-directory-modes
   #:find-directory-mode-for-pathname
   #:all-directory-modes-files
   ;; Hooks: named callback lists, global plus an optional buffer-local layer
   ;; (see HOOKS.LISP).
   #:hook
   #:hook-p
   #:hook-name
   #:hook-documentation
   #:hook-entries
   #:hook-local-entries
   #:hook-functions
   #:define-hook
   #:register-hook
   #:find-hook
   #:all-hooks
   #:add-hook
   #:remove-hook
   #:clear-hook
   #:run-hook
   #:run-hook-for-buffer
   ;; File/buffer lifecycle hooks (see HOOKS.LISP).
   #:before-read-hook
   #:after-read-hook
   #:before-save-hook
   #:after-save-hook
   #:buffer-closed-hook
   #:after-command-hook
   ;; Definition sources: where a mode/extension came from (see SOURCE.LISP).
   #:definition-source
   #:source-location-p
   #:source-location-string
   ;; Objects: a directory or a file (see OBJECT.LISP).  An object is just a path
   ;; plus its kind; it owns no file contents.  It is the thing a chat session is
   ;; anchored at, so it can tell which directory it lives in and which
   ;; directories are above it.
   #:editor-object
   #:object-path
   #:object-kind
   #:object-name
   #:object-directory
   #:directory-ancestors
   #:directory-name
   #:directory-pathname-p
   #:make-object
   #:register-object
   #:find-object
   #:all-objects
   ;; Reading and writing files (see FILE-IO.LISP): the text of a buffer, whether
   ;; it differs from what is on disk, and the eikonal document format (.eikon).  An
   ;; .eikon file is a runnable form -- loading it runs it and yields a DOCUMENT
   ;; (a page); objects in it are written through the standard MAKE-LOAD-FORM,
   ;; so extensions say how their objects are built back by adding a method.
   #:buffer-text
   #:clear-buffer-text
   #:truncate-buffer-at
   #:buffer-modified-p
   #:buffer-saved-document
   #:buffer-change-generation
   #:buffer-name
   #:buffer-filepath
   #:buffer-file-write-time
   #:buffer-file-saved-p
   #:buffer-file-format
   #:buffer-read-only-p
   #:buffer-local-value
   #:buffer-lazy-layout-p
   #:note-whole-buffer-change
   #:*allow-read-only-edit*
   #:check-buffer-writable
   #:note-buffer-saved
   #:document-file-p
   #:register-file-format
   #:unregister-file-format
   #:file-format-for-path
   #:*file-formats*
   #:document
   #:document-of-buffer
   #:document-decoration-object
   #:document-decoration-presentation-p
   #:document-plain-value-p
   #:write-buffer-to-stream
   #:call-with-atomic-output-file
   ;; Completion: a provider answers "what can be completed at point", the GUI
   ;; decides how to show it (see COMPLETION.LISP).
   #:completion-position
   #:completion-position-line
   #:completion-position-column
   #:make-completion-position
   #:completion-spec
   #:completion-spec-start
   #:completion-spec-end
   #:completion-spec-collection
   #:completion-spec-kind
   #:completion-spec-annotation
   #:completion-spec-documentation
   #:completion-spec-exit
   #:completion-spec-async
   #:make-completion-spec
   #:completion-functions
   #:completion-at-point
   #:completion-line-string
   #:completion-region-string
   #:completion-prefix-match-p
   #:+completion-styles+
   #:completion-styles
   #:completion-smart-case-p
   #:completion-flex-match-p
   #:completion-match-p
   #:completion-common-prefix
   #:completion-rank
   #:completion-sort
   #:completion-candidates
   #:completion-filter
   #:completion-request-candidates
   #:+completion-candidate-limit+
   #:replace-completion-region
   #:completion-word-character-p
   #:+completion-word-line-window+
   #:completion-buffer-words
   #:completion-path-character-p
   #:completion-path-token
   #:completion-file-paths
   #:completion-session
   #:completion-session-buffer
   #:completion-session-pane
   #:completion-session-line
   #:completion-session-start-column
   #:completion-session-spec
   #:completion-session-prefix
   #:completion-session-items
   #:completion-session-index
   #:completion-session-scroll
   #:completion-session-pending
   #:completion-session-token
   #:make-completion-session
   #:completion-session-for-pane
   #:eikonal.error
   #:buffer-package
   #:buffer-character-offset
   #:mode-symbol-at-point
   #:with-optional-value
   #:mode-evaluate
   #:mode-defun-bounds))

;;; EIKONAL.PLACEHOLDER: the read-failure mechanism.  A page form may name a
;;; package that is not loaded; the real reader signals PACKAGE-ERROR, this
