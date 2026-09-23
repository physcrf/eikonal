(defsystem "eikonal.base"
  :depends-on ("eikonal.cluffer"

               "eikonal.text.editing")
  :serial t
  :components ((:file "packages")
               (:file "buffer")
               (:file "decorations")
               (:file "standard-buffer")
               (:file "analyzer")
               (:file "view")
               (:file "view-name")
               (:file "application")
               (:file "conditions")))
