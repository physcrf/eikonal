(defsystem "eikonal.code-cell"
  :version "1.0.0"
  :license "BSD"
  :description "Executable code-cell model, page normalization and shape rules"
  :depends-on ("eikonal.document" "eikonal.page")
  :serial t
  :components ((:file "packages")
               (:file "code-cell")))
