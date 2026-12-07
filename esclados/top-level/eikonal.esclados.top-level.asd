(cl:in-package #:asdf-user)

(defsystem "eikonal.esclados.top-level"
  :version "1.0.0"
  :depends-on ("eikonal.clim"
               "eikonal.esclados.utilities"
               "eikonal.esclados.command-processing"
               "eikonal.esclados.minibuffer"
               "eikonal.esclados.frame"
               "eikonal.esclados.command-parser")
  :serial t
  :components
  ((:file "packages")
   (:file "top-level")))
