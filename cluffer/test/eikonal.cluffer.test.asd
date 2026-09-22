(cl:in-package #:asdf-user)

(defsystem #:eikonal.cluffer.test
  :depends-on (#:eikonal.cluffer)
  :serial t
  :components
  ((:file "packages")
   (:file "utilities")
   (:file "test-simple-line")
   (:file "test-standard-line")
   (:file "test-simple-buffer")
   (:file "test-standard-buffer")
   (:file "test-update-protocol")
   (:file "test-edit-protocol")
   (:file "test"))
  :perform (test-op (operation component)
             (uiop:symbol-call '#:eikonal.cluffer.test '#:run-tests)))
