(in-package #:common-lisp-user)

(defpackage #:eikonal.trucler.native.sbcl 
  (:use #:common-lisp)
  (:import-from #:eikonal.trucler.native #:client)
  (:export
   #:client
   #:deprecated
   #:always-bound))
