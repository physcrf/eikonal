(cl:in-package #:common-lisp-user)

(defpackage :eikonal.stealth-mixin (:nicknames :stealth-mixin)
  (:use #:common-lisp)
  (:export
   #:class-stealth-mixins
   #:add-mixin
   #:define-stealth-mixin))
