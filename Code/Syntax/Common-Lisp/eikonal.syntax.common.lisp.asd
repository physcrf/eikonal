(defsystem "eikonal.syntax.common.lisp"
  :depends-on ("eikonal.incrementalist"
               "eikonal.base"
               ; "eikonal.syntax.common.lisp.indentation"
               "eikonal.concrete-syntax-tree"
               "eikonal.utilities.print-tree") ; for debugging
  :serial t
  :components ((:file "packages")
               (:file "expression")
               (:file "view")
               (:file "set-mode")
               (:file "fill-paragraph")
               (:file "debug")))
