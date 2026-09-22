(defsystem "second-climacs-clim-base"
  :depends-on ("mcclim"
               "second-climacs-base"
               "clouseau"
               "stealth-mixin"
               "second-climacs-syntax-fundamental"
               "esclados-standard-key-bindings"
               "esclados-command-table-manipulation"
               "esclados-minibuffer"
               "esclados-frame"
               "esclados-pane"
               "esclados-top-level"
               "esclados-buffer"
               "esclados-io"
               "esclados-utilities")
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
