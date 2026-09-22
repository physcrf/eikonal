;;;; Minimal stand-in for McCLIM's Clouseau inspector.
;;;;
;;;; Second-Climacs uses CLOUSEAU:INSPECT only in its debug commands
;;;; (com-inspect, com-inspect-buffer, com-inspect-analyzer).  The real
;;;; Clouseau lives in the upstream McCLIM tree (Apps/Clouseau) and does not
;;;; compile against this local, trimmed McCLIM fork, so this stub provides
;;;; the one entry point and forwards it to CLIM:INSPECT.

(defsystem "eikonal.clouseau"
  :description "Stand-in for the Clouseau inspector (debug commands only)."
  :license "LGPL-2.1+"
  :depends-on ("eikonal.mcclim")
  :components ((:file "packages")
               (:file "inspect" :depends-on ("packages"))))
