;;;; eikonal.api — the public surface a package may use.
;;;;
;;;; The editor does not depend on it; packages do.  It is therefore a public
;;;; entry system, not a dependency-free leaf: it re-exports command/surface
;;;; entry points, so it pulls the editor (CLIM) stack.  The dependency list
;;;; below mirrors what PACKAGES.LISP actually imports.  `EIKONAL-PACKAGE.SEXP`
;;;; declares the API version this system implements.
(defsystem "eikonal.api"
  :license "BSD"
  :description "Stable package API for eikonal"
  :depends-on ("eikonal.typesetting"
               "eikonal.editor"
               "eikonal.theme"
               "eikonal.package"
               ;; imported directly by PACKAGES.LISP; editor pulls them too, but
               ;; list them so a future editor split cannot silently break API.
               "eikonal.base"
               "eikonal.document"
               "eikonal.chat")
  :components ((:file "packages")
               ;; LM1-D：稳定 / 实验 / 内部三层，以及 api-stability。
               (:file "surface")
               ;; packages.lisp 只放 DEFPACKAGE；v12 的 frame 入口在 frame.lisp。
               (:file "frame")))
