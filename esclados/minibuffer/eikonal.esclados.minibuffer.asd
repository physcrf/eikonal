(cl:in-package #:asdf-user)

(defsystem "eikonal.esclados.minibuffer"
  :depends-on ("eikonal.mcclim")
  :serial t
  :components
  ((:file "packages")
   (:file "minibuffer-pane")))
