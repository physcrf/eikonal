(cl:in-package #:asdf-user)

(defsystem "eikonal.esclados.buffer"
  :depends-on ("eikonal.mcclim"
               "eikonal.esclados.utilities")
  :serial t
  :components
  ((:file "packages")
   (:file "buffer")))
