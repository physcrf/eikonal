(defsystem "eikonal.clim.fundamental.view"
  :depends-on ("eikonal.syntax.fundamental"
               "eikonal.clim.base"
               "eikonal.stealth-mixin")
  :serial t
  :components ((:file "packages")
               (:file "view")
               (:file "command-table")))
