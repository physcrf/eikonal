(cl:in-package #:asdf-user)

(defsystem :eikonal.trucler.native.test
  :depends-on ("eikonal.trucler.base"
               "eikonal.trucler.native")
  :serial t
  :components
  ((:file "packages")
   (:file "lexical-assertions")
   (:file "tests")))
