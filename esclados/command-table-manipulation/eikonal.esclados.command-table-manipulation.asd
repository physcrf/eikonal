(cl:in-package #:asdf-user)

(defsystem "eikonal.esclados.command-table-manipulation"
  :version "1.0.0"
  :depends-on ("eikonal.clim")
  :serial t
  :components
  ((:file "packages")
   (:file "command-table-manipulation")))
