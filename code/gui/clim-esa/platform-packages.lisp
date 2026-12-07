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
   #:format-eval-result))
