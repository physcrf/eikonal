;;;; eikonal.markdown — Markdown major mode, shipped as a plugin.
;;;;
;;;; It depends only on the public plugin API (plus CLIM for text styles), not on
;;;; editor internals.  The editor does not depend on this system.
(defsystem "eikonal.markdown"
  :description "Markdown major mode for eikonal (plugin)"
  :depends-on ("eikonal.api")
  :serial t
  :components ((:file "packages")
               (:file "view")
               (:file "mode")))
