(cl:in-package #:asdf-user)

(defsystem "eikonal.esclados.io"
  :depends-on ("eikonal.mcclim"
               "eikonal.esclados.utilities"
               "eikonal.esclados.buffer"
               "eikonal.esclados.minibuffer"
               "eikonal.esclados.command.table.manipulation"
               "eikonal.esclados.frame"
               "eikonal.esclados")
  :serial t
  :components
  ((:file "packages")
   (:file "io")))
