;;;; chat-packages.lisp --- GP1.1: eikonal.editor.chat.
;;;;
;;;; The GUI chat module gets its own package so chat code cannot reach for
;;;; editor.base internals by accident.  Files move here batch by batch; the
;;;; module imports the base helpers it still shares and base call sites name
;;;; `eikonal.editor.chat:' explicitly.
(cl:in-package #:cl-user)

(defpackage #:eikonal.editor.chat
  (:use #:cl)
  (:local-nicknames (#:base #:eikonal.base)
                    (#:doc #:eikonal.document)
                    (#:edit #:eikonal.text.editing))
  (:import-from #:eikonal.editor.base
                #:chat-input-newline
                #:chat-input-submit
                #:chat-input-insert
                #:bind-key
                #:global-table
                #:*ui-scale*
                #:+chat-icon-box+
                #:chat-input-clear
                #:chat-input-refresh-full
                #:chat-input-set-text
                #:define-user-command
                #:eikonal
                #:frame-chat-anchor
                #:frame-chat-input-buffer
                #:frame-chat-input-drafts
                #:frame-chat-session
                #:frame-main-surface-pane
                #:frame-main-surface-session
                #:presented-block-url
                #:read-minibuffer-line
                #:refresh-after-structure-edit
                #:register-presented-block
                #:show-chat-session
                #:top-level-block-index)
  (:export
   #:present-block-label
   #:present-block
   #:chat-input-swap-session-draft
   #:chat-live-refresh-yield-p
   #:chat-pending-input-p
   #:%chat-live-refresh-defer
   #:chat-menu-time-label
   #:chat-menu-snippet
   #:chat-session-menu-label
   #:chat-session-from-menu
   #:com-chat-switch-minibuffer
   #:chat-switch-minibuffer
   #:chat-format-duration
   #:chat-format-usage
   #:chat-format-compact-tokens
   #:chat-format-speed
   #:chat-format-cache-hit
   #:chat-format-context-percent
   #:+chat-context-urgent-percent+
   #:chat-context-urgent-p
   #:chat-status-context-span
   #:chat-format-clock-time
   #:+chat-status-hint+
   #:+chat-status-whale-drop+
   #:+chat-status-icon-gap+
   #:+chat-status-stats-max-font-size+
   #:+chat-status-stats-min-font-size+
   #:chat-status-stats-style
   #:chat-status-text))
