(cl:in-package #:asdf-user)

(defsystem "eikonal.esclados.top.level"
  :depends-on ("eikonal.mcclim"
               "eikonal.esclados.utilities"
               "eikonal.esclados.command.processing"
               "eikonal.esclados.minibuffer"
               "eikonal.esclados.frame"
               "eikonal.esclados.command.parser")
  :serial t
  :components
  ((:file "packages")
   (:file "top-level")))
