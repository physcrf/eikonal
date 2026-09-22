(cl:defpackage #:eikonal.eclector.readtable.simple.test (:nicknames #:eclector.readtable.simple.test)
  (:use
   #:common-lisp
   #:fiveam))

(cl:in-package #:eclector.readtable.simple.test)

(def-suite :eclector.readtable.simple
  :in :eclector.readtable)
