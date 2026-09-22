(defsystem "eikonal.base"
  :depends-on ("eikonal.cluffer"

               "eikonal.text.editing")
  :serial t
  :components ((:file "packages")
               (:file "buffer")
               (:file "decorations")
               (:file "standard-buffer")
               (:file "analyzer")
               (:file "null-analyzer")
               (:file "view")
               (:file "view-class")
               (:file "view-name")
               (:file "fundamental-view")
               (:file "window")
               (:file "application")
               (:file "conditions")))
