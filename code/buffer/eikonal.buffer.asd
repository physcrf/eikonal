(defsystem "eikonal.buffer"
  :version "1.0.0"
  :license "BSD"
  :description "Buffer protocol (PB1 phase C)"
  :depends-on ("eikonal.text.editing" "eikonal.document" "eikonal.conditions")
  :serial t
  :components ((:file "packages")
               (:file "buffer")
               (:file "decorations")
               (:file "decorations-edit")))
