(cl:in-package #:asdf-user)

(defsystem #:eikonal.cluffer.standard-line
  :depends-on (#:eikonal.cluffer.base)
  :serial t
  :components
  ((:file "packages")
   (:file "classes")
   (:file "edit-protocol-implementation")))
