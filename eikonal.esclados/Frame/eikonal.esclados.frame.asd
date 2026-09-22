(cl:in-package #:asdf-user)

(defsystem "eikonal.esclados.frame"
  :depends-on ("eikonal.mcclim"
               "eikonal.esclados.command.processing"
               "eikonal.esclados.pane")
  :serial t
  :components
  ((:file "packages")
   (:file "query")
   (:file "frame-mixin")))
