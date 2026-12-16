(defsystem "eikonal.buffer-storage"
  :version "1.0.0"
  :license "BSD"
  :description "Text buffer/document storage (PB1 phase C)"
  :depends-on ("eikonal.focus" "eikonal.buffer" "eikonal.mode" "eikonal.document"
               "eikonal.text.editing"
               ;; document-motion.lisp / document-cursor.lisp 直接继承
               ;; eikonal.conditions:eikonal.error。
               "eikonal.conditions")
  :serial t
  :components ((:file "text-document")
               (:file "text-document-edit-mixed")
               (:file "text-document-edit")
               ;; DC1：纯层位置运动引擎（不写 cursor、不认识 GUI）。
               (:file "document-motion")
               ;; FM2 S4b CE2：表格单位的纯层移动（:cell/:row/:column/:table）。
               (:file "document-table-motion")
               (:file "document-cursor")
               (:file "document-cursor-edit")
               (:file "document-cursor-move")
               ;; UC1.4：vendored site 在 live document cursor 上的可写投影。
               (:file "document-site")
               (:file "text-buffer")
               (:file "text-buffer-decorations")
               (:file "buffer-document-neutral")
               (:file "derived-buffer")))
