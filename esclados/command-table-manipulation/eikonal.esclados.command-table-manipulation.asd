(cl:in-package #:asdf-user)

(defsystem "eikonal.esclados.command-table-manipulation"
  :depends-on ("eikonal.clim")
  :serial t
  :components
  ((:file "packages")
   (:file "command-table-manipulation")))
