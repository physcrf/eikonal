(defsystem "eikonal.lisp-mode"
  :license "BSD"
  :description "Host Common Lisp major mode (core-shipped, not a package)"
  :depends-on ("eikonal.base" "eikonal.document")
  :serial t
  :components ((:file "packages")
               (:file "mode")
               (:file "reader")))
