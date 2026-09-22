(defsystem "eikonal.syntax.fundamental"
  :depends-on ("eikonal.cluffer"
               "eikonal.base")
  :serial t
  :components ((:file "packages")
               (:file "analyzer")
               (:file "view")))
