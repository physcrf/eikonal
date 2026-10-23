;;;; eikonal.api — the public surface a plugin may use.
;;;;
;;;; It is deliberately a leaf system: the editor does not depend on it, and it
;;;; does not depend on any language plugin.  `EIKONAL-PLUGIN.SEXP` declares the
;;;; API version this package implements.
(defsystem "eikonal.api"
  :description "Stable plugin API for eikonal"
  :depends-on ("eikonal.editor"
               "eikonal.extensions")
  :components ((:file "packages")))
