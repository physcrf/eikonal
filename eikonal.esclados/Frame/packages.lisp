(cl:in-package #:common-lisp-user)

(defpackage #:eikonal.esclados.frame (:nicknames #:esclados-frame)
  (:use #:common-lisp)
  (:local-nicknames (#:cmd #:esclados-command-processor)
                    (#:pane #:esclados-pane))
  (:export
   #:*esclados-instance*
   #:buffers
   #:present-buffer
   #:current-buffer
   #:windows
   #:present-window
   #:current-window
   #:*previous-command*
   #:frame-mixin
   #:minibuffer
   #:find-applicable-command-table
   #:applicable-command-table))
