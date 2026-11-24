(defsystem "eikonal.file-io"
  :license "BSD"
  :description "File format registry and page reader (PB1 phase C)"
  :depends-on ("eikonal.core" "eikonal.page" "eikonal.document")
  :serial t
  :components ((:file "packages")
               (:file "formats")
               (:file "read")))
