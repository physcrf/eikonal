(cl:in-package #:asdf-user)

(defsystem "eikonal.esclados.command-processing"
  :version "1.0.0"
  :depends-on ("eikonal.clim"
               "eikonal.esclados.utilities"
               "eikonal.esclados.minibuffer")
  :serial t
  :components
  ((:file "packages")
   (:file "command-processing")))

