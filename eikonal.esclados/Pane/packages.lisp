(cl:in-package #:common-lisp-user)

(defpackage #:eikonal.esclados.pane (:nicknames #:esclados-pane)
  (:use #:common-lisp)
  (:export
   #:pane-mixin
   #:previous-command
   #:command-table))
