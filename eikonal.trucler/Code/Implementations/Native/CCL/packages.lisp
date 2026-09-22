(in-package #:common-lisp-user)

(defpackage #:eikonal.trucler.native.ccl (:nicknames #:trucler-native-ccl)
  (:use #:common-lisp)
  (:import-from #:trucler-native #:client)
  (:export
   #:client))
