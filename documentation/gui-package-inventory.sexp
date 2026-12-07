(:files 218 :edges
 ((:from :chat :to :chrome :count 58 :symbols
   (%frame-document-panes *chat-input-height* *chat-panel-width*
                          *chat-scroll-height* *chat-status-height*
                          *chat-text-style* *font-size* *info-pane-text-style*
                          *reading-extended-command* *status-pane-height*
                          *ui-font-size* *ui-scale* *window-width* bind-key
                          buffer-for-name buffer-of-pane close-all-overlays
                          close-overlay close-temporary-window define-command
                          define-internal-command define-user-command design-px
                          draw-ui-icon editor-window eikonal
                          erase-buffer-document focus-frame-on focus-target
                          focus-target-kind gesture-char-or-key-name
                          gesture-character gesture-command-modifier-p
                          gesture-control-key-p gesture-meta-key-p
                          insert-characters insert-document make-new-buffer
                          make-read-only-session note-input-trace-transition
                          open-overlay open-read-only-document-session
                          open-temporary-window presented-block-url
                          refresh-after-structure-edit refresh-ai-status-bar
                          refresh-focus-panes
                          refresh-read-only-document-session
                          register-presented-block set-buffer-mode
                          set-chat-visible set-editor-visible show-buffer
                          sync-chat-transcript-surface-width
                          top-level-block-index ui-ai-line-height
                          unique-buffer-name vrack-pane))
  (:from :chat :to :platform :count 2 :symbols
   (begin-source-checkpoint-turn end-source-checkpoint-turn))
  (:from :chat :to :surface :count 32 :symbols
   (current-buffer current-line-number document-surface-base-text-style
                   document-surface-caret document-surface-caret-in-viewport-p
                   document-surface-caret-moved document-surface-caret-pixels
                   document-surface-caret-rect document-surface-clear-mark
                   document-surface-content-height-for
                   document-surface-content-origin-x document-surface-display
                   document-surface-ensure-caret-visible
                   document-surface-invalidate-layout document-surface-layout
                   document-surface-move document-surface-pane
                   document-surface-pane-of-frame
                   document-surface-position-from-flat document-surface-refresh
                   document-surface-repaint-rect document-surface-scroll
                   document-surface-scroll-limit document-surface-selection
                   document-surface-set-caret document-surface-set-selection
                   document-surface-sync-buffer-point
                   document-surface-unit-range document-surface-view-scrolled
                   document-surface-wrap-width
                   register-document-surface-motion-unit scroll))
  (:from :chrome :to :chat :count 36 :symbols
   (*last-chat-frame* buffer-ai-text buffer-object-bearing-p
    chat-backend-status-cached chat-composer-expanded-p chat-fit-directory
    chat-fit-text chat-header-model-name chat-input-refresh
    chat-layout-input-focusable-p chat-layout-intent chat-live-pane
    chat-pane-lock chat-transcript-buffer-focus chat-transcript-surface-pane
    chats-buffer-p chats-frame chats-table cycle-chat-session
    editor-page-buffer editor-page-description
    editor-page-session-by-designator editor-session-description
    frame-chat-anchor frame-page-sessions install-editor-bridge-selector
    make-chat-rack note-chat-frame note-editor-bridge read-minibuffer-line
    refresh-chat-panel refresh-chat-status refresh-chat-task-bar
    refresh-chat-transcript replace-buffer-text show-chat-session))
  (:from :chrome :to :platform :count 36 :symbols
   (%eval-backtrace-frames %platform-file-content-hash %position< %position<=
                           %text-position *eval-debugger-choice-function*
                           *eval-debugger-p* *last-eval-result* apropos-symbols
                           debugger-choice editor-apply-edit editor-edit-fail
                           editor-edit-target eval-backtrace-text eval-form
                           eval-log-entries eval-result-plist
                           eval-result-summary image-identity
                           lisp-describe-symbol maybe-start-eval-socket
                           platform-current-document platform-current-session
                           platform-current-state platform-eikonal-root
                           platform-frame-local-op-p platform-image-stale-files
                           platform-note-image-source-hash
                           platform-project-query platform-query
                           platform-runtime-print platform-runtime-truncate
                           present-eval-result register-eval-frame
                           stop-eval-socket unregister-eval-frame))
  (:from :chrome :to :surface :count 62 :symbols
   (%document-surface-normalize-range %typeset-link-at
                                      *document-surface-style-base-context*
                                      *document-surface-style-stream*
                                      current-buffer current-column
                                      current-document-session
                                      current-line-number
                                      current-surface-window
                                      document-main-mode-p
                                      document-surface-apply-caret
                                      document-surface-backspace-range
                                      document-surface-base-text-style
                                      document-surface-caret
                                      document-surface-caret-pixels
                                      document-surface-clear-mark
                                      document-surface-current-pane
                                      document-surface-delete-range-after
                                      document-surface-display
                                      document-surface-document
                                      document-surface-editable-p
                                      document-surface-ensure-caret-visible
                                      document-surface-flat-position
                                      document-surface-focus-pane
                                      document-surface-frame-session
                                      document-surface-invalidate-layout
                                      document-surface-layout
                                      document-surface-line-end-offset
                                      document-surface-line-start-offset
                                      document-surface-move
                                      document-surface-object-box-at-pixel
                                      document-surface-pane
                                      document-surface-pane-of-frame
                                      document-surface-pane-x->layout-x
                                      document-surface-pane-y->content-y
                                      document-surface-position-at-pixel-position
                                      document-surface-position-from-flat
                                      document-surface-range-plain-text
                                      document-surface-refresh
                                      document-surface-request-refresh
                                      document-surface-scroll-limit
                                      document-surface-selection
                                      document-surface-set-caret
                                      document-surface-set-selection
                                      document-surface-set-session
                                      document-surface-style-context
                                      document-surface-sync-buffer-point
                                      document-surface-sync-command-table
                                      document-surface-try-inline-object-delete
                                      document-surface-try-inline-object-insert
                                      document-surface-try-inline-object-newline
                                      document-surface-view-height
                                      document-word-range
                                      install-main-document-surface
                                      main-surface-current-pane
                                      main-surface-show-buffer
                                      open-main-document-surface
                                      open-tree-main-surface
                                      register-document-surface-motion-unit
                                      repaint-pane-rects
                                      return-main-document-surface scroll))
  (:from :platform :to :chat :count 3 :symbols
   (editor-page-buffer editor-page-description read-minibuffer-line))
  (:from :platform :to :chrome :count 45 :symbols
   (%replace-buffer-from-source %string-document-nodes bind-key
                                buffer-external-change-p buffer-file
                                clear-input-trace command-condition-code
                                command-failed command-metadata
                                command-outcome-ok-p command-required-args
                                command-source-string command-visibility
                                command-visible-p define-user-command
                                editor-buffer-by-designator
                                editor-call-command-in-frame
                                editor-call-on-frame editor-edit-in-frame
                                editor-window eikonal find-buffer-for-object
                                help-all-commands help-command-bindings
                                help-command-display-name
                                help-command-source-line help-find-symbol
                                help-line-at-character-offset
                                help-out-missing-note help-sequence-string
                                help-show-topic help-symbol-source-info
                                image-status input-trace-entries-plist
                                open-path parse-command-argument
                                platform-debug-report platform-inspect
                                read-command-argument read-path-into-buffer
                                save-buffer-file show-buffer
                                split-window-in-frame user-command-p
                                with-help-errors))
  (:from :platform :to :surface :count 6 :symbols
   (canonical-document-position current-buffer current-document-session
                                current-surface-window document-surface-pane
                                document-surface-pane-of-frame))
  (:from :surface :to :chat :count 2 :symbols
   (document-surface-question-choice-click read-minibuffer-line))
  (:from :surface :to :chrome :count 67 :symbols
   (%document-editor-session-and-pane *collect-presentation-segments-p*
                                      *default-text-style* *editor-pane-width*
                                      *font-epoch* *font-size*
                                      *presentation-document*
                                      *presentation-segments* *style-epoch*
                                      *ui-scale* bind-key block-fold-hidden-key
                                      block-fold-hidden-nodes block-fold-state
                                      block-fold-unfold-position
                                      define-buffer-command define-command
                                      define-command-specializations
                                      define-internal-command
                                      define-user-command
                                      document-editor-current
                                      document-word-boundary-kind
                                      editor-scroll-height editor-window
                                      eikonal file-writable-p focus-target
                                      font-profile font-profile-family-name
                                      inline-object-at-position
                                      inline-object-caret-p
                                      inline-object-copy-object
                                      inline-object-delete inline-object-enter
                                      inline-object-extend-selection
                                      inline-object-insert-character
                                      inline-object-move inline-object-newline
                                      inline-object-position-at
                                      inline-object-select-internal
                                      isearch-document-surface
                                      link-value-at-position
                                      make-read-only-session
                                      mode-word-boundary-subword-p
                                      note-pane-presentation-segments
                                      open-document-session open-link
                                      open-raw-source open-tree-document-path
                                      paint-block-fold-indicators
                                      paint-presentation-candidates
                                      presentation-accept-active-p
                                      presentation-accept-click
                                      refresh-editor-info-pane relayout-frame
                                      ui-body-font-size ui-body-padding
                                      ui-heading-scale ui-line-leading
                                      ui-measure-doc-em ui-prose-line-leading
                                      ui-prose-paragraph-gap window-buffer
                                      window-group-of word-boundary-offset
                                      yank-fragment-into-session
                                      yank-source-fragment)))
 :cycles
 ((:chrome :platform) (:chat :platform) (:chat :surface) (:chrome :surface)
  (:chat :chrome)))
