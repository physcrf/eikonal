(cl:in-package #:common-lisp-user)

(defpackage #:eikonal.cluffer.test (:nicknames #:cluffer-test)
  (:use #:common-lisp)
  (:shadow #:delete)
  (:export #:run-tests))
