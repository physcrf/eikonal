(defsystem "eikonal.editor.fundamental-view"
  :depends-on ("eikonal.syntax.fundamental"
               "eikonal.editor.base"
               ;; VIEW.LISP 直接调 CLUFFER 的接口，显式声明（以前靠 EIKONAL.EDITOR.BASE
               ;; 传递）。
               "eikonal.cluffer"
               "eikonal.stealth-mixin")
  :serial t
  :components ((:file "packages")
               (:file "view")
               (:file "command-table")))
