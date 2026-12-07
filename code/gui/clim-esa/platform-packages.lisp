;;;; platform-packages.lisp --- GP1.1 scaffolding: eikonal.editor.platform.
;;;;
;;;; The platform module (eval log, later the rest of eval*/platform*) gets its
;;;; own package so new code cannot reach for editor.base internals by accident.
;;;; Files move here one batch at a time; until then the module imports the
;;;; editor.base symbols it still shares and base call sites name it
;;;; `eikonal.editor.platform:' explicitly.
(cl:in-package #:cl-user)

(defpackage #:eikonal.editor.platform
  (:use #:cl)
  (:local-nicknames (#:base #:eikonal.base)
                    (#:doc #:eikonal.document)
                    (#:edit #:eikonal.text.editing))
  (:import-from #:eikonal.esclados.minibuffer
                #:display-message)
  (:import-from #:eikonal.editor.base
                ;; eval results that the log formats (still owned by base).
                #:eval-result-source
                #:eval-result-status
                #:eval-result-form
                #:eval-result-printed
                #:eval-result-output
                #:eval-result-condition
                #:eval-result-package
                #:eval-result-duration
                #:global-table
                #:bind-key
                ;; eval-socket state/helpers still defined in eval-socket.lisp.
                #:eval-form
                #:eval-string
                #:read-minibuffer-line
                #:save-buffer-file
                #:document-surface-pane-of-frame
                #:document-surface-session
                #:help-find-symbol
                #:with-noted-errors
                #:with-noted-errors
                #:command-required-args
                #:parse-command-argument
                #:help-find-symbol
                #:frame-main-surface-pane
                #:editor-call-command-in-frame
                #:eval-session-plist
                #:eval-session-replay
                #:eval-session-reset
                #:eval-session-transcript-summary
                #:platform-debug-report
                #:platform-eval-child
                #:platform-inspect
                #:platform-render-page
                #:platform-page-root
                #:platform-runtime-print
                #:%eval-shorten-text
                #:%eval-condition-wire
                #:eval-result-plist
                ;; Base-owned process state the log reads/writes through the hook.
                #:*eval-log-hook*
                #:*eval-approval*
                #:*eval-session-id*)
  (:export
   ;; eval-log.lisp
   #:*eval-log-file-name*
   #:*eval-log-max-bytes*
   #:*eval-log-lock*
   #:eval-log-enabled-p
   #:eval-log-path
   #:eval-log-max-bytes
   #:eval-log-backup-path
   #:eval-log-entry
   #:record-eval-log
   #:eval-log-entries
   ;; eval-backtrace.lisp
   #:*eval-backtrace-limit*
   #:*eval-debugger-p*
   #:*eval-debugger-choice-function*
   #:*eval-debugger-retry-limit*
   #:debugger-choice
   #:%eval-backtrace-frames
   #:%eval-live-restarts
   #:%eval-ask-debugger
   ;; eval-results.lisp
   #:eval-result-summary
   #:*eval-result-history*
   #:*eval-result-pane*
   #:*eval-result-buffer*
   #:*last-eval-result*
   #:present-eval-text
   #:present-eval-result
   #:eval-backtrace-text
   #:format-eval-result
   ;; eval-socket-server.lisp
   #:send-eval-socket-response
   #:serve-eval-socket-connection
   #:accept-eval-socket-connections
   #:start-eval-socket
   #:stop-eval-socket
   #:maybe-start-eval-socket
   ;; eval-socket.lisp
   #:*eval-socket-path*
   #:*eval-socket*
   #:*eval-socket-thread*
   #:*eval-socket-token*
   #:*eval-frames*
   #:*eval-frames-lock*
   #:register-eval-frame
   #:unregister-eval-frame
   #:eval-target-frame
   #:eval-socket-path
   #:eval-socket-token-required-p
   #:eval-socket-token-path
   #:%eval-socket-new-token
   #:eval-socket-authorized-p
   #:eval-live-enabled-p
   #:eval-socket-enabled-p
   #:*screenshot-format*
   #:default-screenshot-path
   #:frame-screenshot
   #:eval-load-file
   #:handle-eval-socket-request
   ;; platform-command.lisp
   #:platform-buffer-has-file-p
   #:platform-command-condition-satisfied-p
   #:platform-convert-command-args
   #:platform-call-command
   #:*platform-providers*
   #:register-platform-provider
   #:unregister-platform-provider
   #:find-platform-provider
   #:platform-page-root
   #:platform-render-page
   #:+platform-frame-local-ops+
   #:platform-frame-local-op-p
   #:platform-agent-query
   #:platform-query
   ;; platform-self.lisp (generated from its top-level definitions)
   #:*platform-image-generation*
   #:image-busy
   #:*platform-image-write-timeout*
   #:*platform-image-write-frame-timeout*
   #:*platform-image-write-mutex*
   #:*platform-image-write-owner*
   #:*platform-image-write-depth*
   #:platform-image-write-owner
   #:call-with-image-write
   #:with-image-write
   #:*platform-image-boot-time*
   #:*platform-image-boot-mode*
   #:*platform-image-profile*
   #:*platform-image-id*
   #:*platform-image-loads-limit*
   #:*platform-image-loads*
   #:*platform-image-mutation-generation*
   #:*platform-image-mutations-limit*
   #:*platform-image-mutations*
   #:*platform-image-drift*
   #:*platform-image-suspect*
   #:*platform-image-source-hash*
   #:*platform-image-file-hashes*
   #:*platform-image-state-lock*
   #:platform-image-state
   #:+platform-agent-trust-values+
   #:platform-agent-trust
   #:platform-agent-guarded-p
   #:platform-image-generation
   #:%platform-file-content-hash
   #:%platform-system-component-files
   #:%platform-record-loaded-file
   #:platform-note-image-load
   #:platform-note-image-drift
   #:platform-note-image-mutation
   #:platform-note-image-suspect
   #:%platform-image-core-paths
   #:%platform-image-read-core-meta
   #:platform-image-source-hash
   #:platform-note-image-source-hash
   #:platform-invalidate-image-source-hash
   #:image-identity
   #:platform-image-checkpoint
   #:platform-image-loaded-file-names
   #:platform-image-stale-files
   #:platform-eikonal-root
   #:platform-workspace-root
   #:platform-lisp-build-system
   #:platform-self-query
   ;; platform.lisp (generated)
   #:platform-position-pair
   #:platform-range-pairs
   #:platform-current-pane
   #:platform-current-session
   #:platform-current-state
   #:platform-current-document
   #:+platform-schema-version+
   #:platform-buffer-state
   #:platform-modes
   #:platform-command-policy
   #:platform-page-name
   #:platform-selection
   #:platform-node-details
   #:platform-node-at
   #:platform-node-at-point
   #:platform-document-modified-p
   #:platform-document-summary
   #:platform-command-keys
   #:platform-command-plist
   #:platform-commands
   #:platform-command
   #:platform-normalize-sequence
   #:platform-where-is
   ;; platform-write.lisp (generated)
   #:*platform-runtime-write-enabled*
   #:platform-lisp-write-enabled-p
   #:platform-source-write-enabled-p
   #:+platform-compile-operators+
   #:*platform-write-protected-names*
   #:platform-write-check-name-package
   #:platform-lisp-compile
   #:%platform-lisp-eval
   #:platform-lisp-eval
   #:platform-lisp-eval-batch
   #:*child-replay-limit*
   #:%child-replay-forms
   #:platform-eval-child
   #:platform-lisp-load-system
   #:+platform-load-file-operators+
   #:load-restart-required
   #:+platform-declaim-whitelist+
   #:%defgeneric-lambda-list-restart-p
   #:%defconstant-conflict-p
   #:%declaim-allowed-p
   #:%load-file-check-form
   #:%load-file-check-source
   #:%load-file-into-image
   #:%load-form-into-image
   #:platform-lisp-load-file
   #:%parse-image-test-output
   #:%test-output-summary
   #:platform-run-test-image
   #:platform-write-query
   ;; platform-runtime.lisp (generated)
   #:platform-runtime-available-p
   #:platform-runtime-symbol
   #:platform-runtime-truncate
   #:platform-runtime-print
   #:platform-lisp-kind
   #:platform-lisp-arglist
   #:platform-lisp-describe
   #:platform-source-line
   #:platform-caller-name
   #:platform-lisp-callers
   #:platform-lisp-macroexpand
   #:platform-lisp-class
   #:platform-lisp-system
   #:%platform-symbol-source
   #:%platform-method-name
   #:%platform-method-source
   #:classp
   #:%platform-specializer-name
   #:%platform-method-row
   #:platform-lisp-methods
   #:platform-lisp-who
   #:%slot-direct-property
   #:platform-lisp-slots
   #:%platform-doc-state
   #:platform-lisp-state
   #:%platform-project-arg-present-p
   #:%platform-project-call-args
   #:platform-project-query
   #:platform-runtime-query
   #:lisp-load-file
   #:eval-region
   #:lisp-compile-defun
   #:eval-defun
   #:eval-last-sexp
   #:eval-expression
   #:lisp-refresh-font-lock
   #:%revoke-live-write-grants
   #:live-write-revoke
)
)
