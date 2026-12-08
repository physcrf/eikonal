(cl:in-package #:asdf-user)

(defsystem "eikonal.esclados.standard-key-bindings"
  :version "1.0.0"
  :depends-on ("eikonal.clim"
               "eikonal.clim.esa.command-table-manipulation"
               "eikonal.esclados.frame"
               "eikonal.clim.esa.minibuffer")
  :serial t
  :components
  ((:file "packages")
   (:file "standard-key-bindings")))
