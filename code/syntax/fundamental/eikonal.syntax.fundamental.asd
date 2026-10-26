(defsystem "eikonal.syntax.fundamental"
  :license "BSD"
  :depends-on ("eikonal.cluffer"
               "eikonal.base")
  :serial t
  :components ((:file "packages")
               (:file "analyzer")
               (:file "view")))
