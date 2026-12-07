(cl:in-package #:asdf-user)

(defsystem "eikonal.esclados.pane"
  :version "1.0.0"
  :depends-on ("eikonal.clim")
  :serial t
  :components
  ((:file "packages")
   (:file "pane-mixin")))
