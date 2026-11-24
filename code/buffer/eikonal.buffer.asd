(defsystem "eikonal.buffer"
  :license "BSD"
  :description "Buffer protocol (PB1 phase C)"
  :depends-on ("eikonal.text.editing")
  :serial t
  :components ((:file "packages")
               (:file "buffer")))
