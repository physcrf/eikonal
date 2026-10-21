(cl:in-package #:asdf-user)

(defsystem "eikonal.esclados.buffer"
  :depends-on ("eikonal.clim"
               "eikonal.esclados.utilities")
  :serial t
  :components
  ((:file "packages")
   (:file "buffer")))
