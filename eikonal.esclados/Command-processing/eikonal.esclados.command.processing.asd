(cl:in-package #:asdf-user)

(defsystem "eikonal.esclados.command.processing"
  :depends-on ("eikonal.mcclim"
               "eikonal.esclados.minibuffer")
  :serial t
  :components
  ((:file "packages")
   (:file "command-processing")))

