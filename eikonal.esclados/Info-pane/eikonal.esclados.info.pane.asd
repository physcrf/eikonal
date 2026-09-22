(cl:in-package #:asdf-user)

(defsystem "eikonal.esclados.info.pane"
  :depends-on ("eikonal.mcclim")
  :serial t
  :components
  ((:file "packages")
   (:file "info-pane")))
