(cl:in-package #:common-lisp-user)

(defpackage #:eikonal.cluffer.simple.line (:nicknames #:cluffer-simple-line)
  (:use #:common-lisp)
  (:export
   #:line
   #:left-sticky-cursor
   #:right-sticky-cursor))
