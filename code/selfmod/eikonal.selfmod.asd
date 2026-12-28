;;;; eikonal.selfmod --- boundary, audit, pending restart and capability registry.
(defsystem "eikonal.selfmod"
  :version "1.0.0"
  :license "BSD"
  :description "Self-modification boundary, audit, pending-restart and capability metadata (SE1)"
  :depends-on ("asdf" "uiop" "bordeaux-threads")
  :serial t
  :components ((:file "packages")
               (:file "audit")
               (:file "manifest")
               (:file "pending-restart")
               (:file "capability")
               (:file "state")
               (:file "self-model")
               (:file "definition")))
