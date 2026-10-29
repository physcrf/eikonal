;;;; eikonal.api — the public surface a package may use.
;;;;
;;;; It is deliberately a leaf system: the editor does not depend on it, and it
;;;; does not depend on any language package.  `EIKONAL-PACKAGE.SEXP` declares the
;;;; API version this system implements.
(defsystem "eikonal.api"
  :license "BSD"
  :description "Stable package API for eikonal"
  :depends-on ("eikonal.typesetting"
               "eikonal.editor"
               "eikonal.theme"
               "eikonal.package")
  :components ((:file "packages")))
