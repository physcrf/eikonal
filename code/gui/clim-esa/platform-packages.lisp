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
                #:with-noted-errors
                #:platform-current-document
                #:command-required-args
                #:parse-command-argument
                #:help-find-symbol
                #:platform-command-policy
                #:frame-main-surface-pane
                #:editor-call-command-in-frame
                #:eval-session-plist
                #:eval-session-replay
                #:eval-session-reset
                #:eval-session-transcript-summary
                #:platform-buffer-state
                #:platform-commands
                #:platform-debug-report
                #:platform-document-summary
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
   #:platform-query))
