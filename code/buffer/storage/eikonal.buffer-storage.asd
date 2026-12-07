(defsystem "eikonal.buffer-storage"
  :version "1.0.0"
  :license "BSD"
  :description "Text buffer/document storage (PB1 phase C)"
  :depends-on ("eikonal.buffer" "eikonal.mode" "eikonal.document" "eikonal.text.editing")
  :serial t
  :components ((:file "text-document")
               (:file "text-document-edit-mixed")
               (:file "text-document-decoration-hooks")
               (:file "text-document-edit")
               (:file "document-cursor")
               (:file "document-cursor-edit")
               (:file "document-cursor-move")
               (:file "text-buffer")
               (:file "text-buffer-decorations")
               (:file "buffer-document-neutral")
               (:file "derived-buffer")))
