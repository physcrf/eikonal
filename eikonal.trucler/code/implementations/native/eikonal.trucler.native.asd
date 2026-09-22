(cl:in-package #:asdf-user)

(defsystem "eikonal.trucler.native"
  :depends-on ("eikonal.trucler.base")
  :in-order-to ((test-op (test-op "eikonal.trucler.native.test")))
  :serial t
  :components
  ((:file "packages")
   (:file "client")
   (:file "methods")

   (:module "ccl"
    :if-feature :ccl
    :components
    ((:file "packages")
     (:file "utilities")
     (:file "query-classes")
     (:file "describe-block")
     (:file "describe-function")
     (:file "describe-optimize")
     (:file "describe-declarations")
     (:file "describe-tag")
     (:file "describe-variable")
     (:file "global-environment")
     (:file "global-environment-p")))

   (:module "sbcl"
    :if-feature :sbcl
    :components
    ((:file "packages")
     (:file "utilities")
     (:file "query-classes")
     (:file "describe-block")
     (:file "describe-function")
     (:file "describe-optimize")
     (:file "describe-declarations")
     (:file "describe-tag")
     (:file "describe-variable")
     (:file "global-environment")
     (:file "global-environment-p")))))
