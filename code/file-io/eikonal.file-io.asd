(defsystem "eikonal.file-io"
  :version "1.0.0"
  :license "BSD"
  :description "File format registry and page reader (PB1 phase C)"
  :depends-on ("eikonal.conditions" "eikonal.page" "eikonal.document" "eikonal.buffer" "eikonal.mode")
  :serial t
  :components ((:file "packages")
               (:file "formats")
               (:file "read")
               (:file "core")
               (:file "document-backend")
               (:file "file-io-write")
               (:file "tree-document")
               (:file "tree-document-guard")
               (:file "tree-document-dirty")
               (:file "tree-document-text")))
