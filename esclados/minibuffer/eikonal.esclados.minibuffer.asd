(cl:in-package #:asdf-user)

(defsystem "eikonal.esclados.minibuffer"
  :version "1.0.0"
  :depends-on ("eikonal.clim")
  :serial t
  :components
  ((:file "packages")
   (:file "minibuffer-pane")))
