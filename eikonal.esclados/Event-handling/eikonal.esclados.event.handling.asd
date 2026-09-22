(cl:in-package #:asdf-user)

(defsystem "eikonal.esclados.event.handling"
  :depends-on ("eikonal.mcclim")
  :serial t
  :components
  ((:file "packages")
   (:file "event-handling")))
