(cl:in-package #:asdf-user)

(defsystem "eikonal.esclados.help"
  :depends-on ("eikonal.mcclim"
               "eikonal.esclados.utilities"
               "eikonal.esclados.minibuffer"
               "eikonal.esclados.command.processing"
               "eikonal.esclados.command.table.manipulation"
               "eikonal.esclados.frame")
  :serial t
  :components
  ((:file "packages")
   (:file "help")
   (:file "help-commands")))
