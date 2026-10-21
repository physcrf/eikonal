(cl:in-package #:asdf-user)

(defsystem "eikonal.esclados.keyboard-macros"
  :depends-on ("eikonal.clim"
               "eikonal.esclados.utilities"
               "eikonal.esclados.command-table-manipulation"
               "eikonal.esclados.command-processing")
  :serial t
  :components
  ((:file "packages")
   (:file "keyboard-macros")))
