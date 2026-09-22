(cl:in-package #:asdf-user)

(defsystem "eikonal.esclados.example"
  :depends-on ("eikonal.esclados"
               "eikonal.esclados.info.pane"
               "eikonal.esclados.command.processing"
               "eikonal.esclados.pane"
               "eikonal.esclados.frame"
               "eikonal.esclados.standard.key.bindings"
               "eikonal.esclados.keyboard.macros"
               "eikonal.esclados.help")
  :serial t
  :components
  ((:file "packages")
   (:file "buffer")
   (:file "example-application")
   (:file "commands-and-key-bindings")
   (:file "com-insert-character")
   (:file "com-delete-character")
   (:file "condition-types")))
