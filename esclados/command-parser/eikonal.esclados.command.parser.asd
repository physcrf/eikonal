(cl:in-package #:asdf-user)

(defsystem "eikonal.esclados.command.parser"
  :depends-on ("eikonal.mcclim")
  :serial t
  :components
  ((:file "packages")
   (:file "command-parser")))
