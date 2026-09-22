(defsystem "eikonal.clim.base"
  :depends-on ("eikonal.mcclim"
               "eikonal.base"
               "eikonal.clouseau"
               "eikonal.stealth-mixin"
               "eikonal.syntax.fundamental"
               "eikonal.esclados.standard.key.bindings"
               "eikonal.esclados.command.table.manipulation"
               "eikonal.esclados.minibuffer"
               "eikonal.esclados.frame"
               "eikonal.esclados.pane"
               "eikonal.esclados.top.level"
               "eikonal.esclados.buffer"
               "eikonal.esclados.io"
               "eikonal.esclados.utilities")
  :serial t
  :components ((:file "packages")
               (:file "inline-object")
                 (:file "document")
               (:file "climacs-clim-view")
               (:file "esa-buffer")
               (:file "text-pane")
               (:file "with-current-cursor")
               (:file "cursor-visibility")
               ;; Command tables
               (:file "macros")
               (:file "insert-table")
               (:file "delete-table")
               (:file "motion-table")
               (:file "search-table")
               (:file "transform-table")
               (:file "paredit-table")
               (:file "debug-table")
               (:file "global-command-table")))
