(cl:in-package #:asdf-user)

(defsystem "eikonal.trucler"
  :description "Library for managing lexical environments."
  :author "Robert Strandh <robert.strandh@gmail.com>"
  :license "FreeBSD, see file LICENSE.text"
  :depends-on ("eikonal.trucler.base" "eikonal.trucler.native")
  :in-order-to ((test-op (test-op "eikonal.trucler.native.test"))))
