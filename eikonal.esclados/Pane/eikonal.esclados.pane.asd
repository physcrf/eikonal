(cl:in-package #:asdf-user)

(defsystem "eikonal.esclados.pane"
  :depends-on ("eikonal.mcclim")
  :serial t
  :components
  ((:file "packages")
   (:file "pane-mixin")))
