(cl:in-package #:asdf-user)

(defsystem "eikonal.esclados.standard.key.bindings"
  :depends-on ("eikonal.mcclim"
               "eikonal.esclados.command.table.manipulation"
               "eikonal.esclados.frame"
               "eikonal.esclados.minibuffer")
  :serial t
  :components
  ((:file "packages")
   (:file "standard-key-bindings")))
