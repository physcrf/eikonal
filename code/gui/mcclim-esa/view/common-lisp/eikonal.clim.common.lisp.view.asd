(defsystem "eikonal.clim.common.lisp.view"
  :depends-on ("eikonal.clim.base"
               "eikonal.syntax.common.lisp"
               "eikonal.stealth-mixin"
               "eikonal.esclados.command.table.manipulation"
               "eikonal.esclados.frame"
               ;; COM-PRINT-EXPRESSION-TREE, moved here from the core's
               ;; debug table.
               "eikonal.utilities.print-tree")
  :serial t
  :components ((:file "packages")
               (:file "utilities")
               (:file "drawing-utilities")
               (:file "drawing-decorations")
               (:file "drawing-wads")
               (:file "common-lisp-view")
               (:file "common-lisp-command-table")
               #+(or) (:file "indentation")))
