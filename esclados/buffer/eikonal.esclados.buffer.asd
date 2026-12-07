(cl:in-package #:asdf-user)

(defsystem "eikonal.esclados.buffer"
  :version "1.0.0"
  :depends-on ("eikonal.clim"
               "eikonal.esclados.utilities")
  :serial t
  :components
  ((:file "packages")
   (:file "buffer")))
