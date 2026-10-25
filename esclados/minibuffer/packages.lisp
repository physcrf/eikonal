(cl:in-package #:common-lisp-user)

(defpackage #:eikonal.esclados.minibuffer 
  (:use #:common-lisp)
  (:export
   #:minibuffer-pane
   #:*minibuffer*
   #:display-message
   #:*message-sticky*
   #:with-minibuffer-stream))
