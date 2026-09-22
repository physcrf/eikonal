(cl:in-package #:common-lisp-user)

(defpackage #:eikonal.cluffer.standard.line (:nicknames #:cluffer-standard-line)
  (:use #:common-lisp)
  (:export
   #:line
   #:open-line
   #:closed-line
   #:left-sticky-cursor
   #:right-sticky-cursor))
