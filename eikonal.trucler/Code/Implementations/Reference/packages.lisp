(cl:in-package #:common-lisp-user)

(defpackage #:eikonal.trucler.reference (:nicknames #:trucler-reference)
  (:use #:common-lisp)
  (:export #:environment
           #:global-environment
           #:client))
