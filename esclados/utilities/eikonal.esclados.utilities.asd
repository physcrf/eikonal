(cl:in-package #:asdf-user)

(defsystem "eikonal.esclados.utilities"
  :depends-on ("eikonal.mcclim")
  :serial t
  :components
  ((:file "packages")
   (:file "utils")
   (:file "build-menu")
   (:file "define-menu-table")
   (:file "name-mixin")
   (:file "gesture-name")))
