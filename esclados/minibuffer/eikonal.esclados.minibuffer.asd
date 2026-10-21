(cl:in-package #:asdf-user)

(defsystem "eikonal.esclados.minibuffer"
  :depends-on ("eikonal.clim")
  :serial t
  :components
  ((:file "packages")
   (:file "minibuffer-pane")))
