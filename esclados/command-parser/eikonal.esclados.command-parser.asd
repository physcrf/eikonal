(cl:in-package #:asdf-user)

(defsystem "eikonal.esclados.command-parser"
  :depends-on ("eikonal.clim")
  :serial t
  :components
  ((:file "packages")
   (:file "command-parser")))
