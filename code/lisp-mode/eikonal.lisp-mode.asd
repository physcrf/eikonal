(defsystem "eikonal.lisp-mode"
  :license "BSD"
  :description "Host Common Lisp major mode (core-shipped, not a package)"
  :depends-on ("eikonal.base" "eikonal.document" "eikonal.theme")
  :serial t
  :components ((:file "packages")
               (:file "reader")
               (:file "faces")
               (:file "font-lock")
               (:file "completion")
               (:file "mode")
               (:file "indent")))
