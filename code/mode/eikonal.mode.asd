(defsystem "eikonal.mode"
  :version "1.0.0"
  :license "BSD"
  :description "Hooks, definition sources and mode protocol (PB1 phase C)"
  :depends-on ("eikonal.text.editing" "eikonal.document" "eikonal.buffer")
  :serial t
  :components ((:file "packages")
               (:file "source")
               (:file "hooks")
               (:file "mode")
               (:file "mode-state")
               (:file "mode-active")
               (:file "mode-hooks")
               (:file "mode-variables")
               (:file "mode-document")
               (:file "mode-eval")
               (:file "mode-define")
               (:file "read-only-mode")))
