(in-package #:common-lisp-user)

(defpackage #:eikonal.trucler.native.sbcl (:nicknames #:trucler-native-sbcl)
  (:use #:common-lisp)
  (:import-from #:trucler-native #:client)
  (:export
   #:client
   #:deprecated
   #:always-bound))
