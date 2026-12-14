(defsystem "eikonal.lisp-mode"
  :version "1.0.0"
  :license "BSD"
  :description "Host Common Lisp major mode (core-shipped, not a package)"
  :depends-on ("eikonal.base" "eikonal.document" "eikonal.theme")
  :serial t
  :components ((:file "packages")
               (:file "reader")
               (:file "structure")
               (:file "faces")
               (:file "font-lock")
               (:file "code-color")
               (:file "completion")
               (:file "mode")
               (:file "paredit")
               (:file "indent")))
