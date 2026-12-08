(cl:in-package #:asdf-user)

(defsystem "eikonal.esclados.frame"
  :version "1.0.0"
  :depends-on ("eikonal.clim"
               "eikonal.esclados.command-processing"
               "eikonal.clim.esa.pane")
  :serial t
  :components
  ((:file "packages")
   (:file "query")
   (:file "frame-mixin")))
