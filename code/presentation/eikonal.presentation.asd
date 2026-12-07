(defsystem "eikonal.presentation"
  :version "1.0.0"
  :license "BSD"
  :description "Node -> presentation projection: handles, kinds, and the CLIM-free type map."
  ;; The projection is a document concern: it names nodes and paths, never a
  ;; window.  EIKONAL.CLIM only enters in the editor glue, which defines the
  ;; actual presentation types and records them while painting.
  :depends-on ("eikonal.document")
  :serial t
  :components ((:file "packages")
               (:file "kinds")
               (:file "node-presentation")
               (:file "handle")))
