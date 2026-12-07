;;;; PS1.0: chat store suite lives beside the chat model, not under CLIM.
(cl:defpackage #:eikonal.chat.tests
  (:use #:cl #:fiveam)
  (:import-from #:eikonal.chat
                #:make-chat-session
                #:chat-append-message
                #:chat-message-role
                #:chat-message-text
                #:chat-session-id
                #:chat-session-message-count
                #:chat-session-messages
                #:chat-session-pathname)
  (:export #:run-chat-store-tests))

(in-package #:eikonal.chat.tests)

(def-suite :chat-store
  :description "PS1.0 chat store round-trip, truncation and failure visibility")
