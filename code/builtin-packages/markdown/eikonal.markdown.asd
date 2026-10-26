;;;; eikonal.markdown — Markdown major mode, shipped as a package.
;;;;
;;;; It depends only on the public package API (plus CLIM for text styles), not on
;;;; editor internals.  The editor does not depend on this system.
(defsystem "eikonal.markdown"
  :license "BSD"
  :description "Markdown major mode for eikonal (package)"
  :depends-on ("eikonal.api")
  :serial t
  :components ((:file "packages")
               (:file "view")
               (:file "mode")
               ;; 结构编辑：源码 span 是 truth，命令走 session-edit（见 structure.lisp）。
               (:file "structure")))
