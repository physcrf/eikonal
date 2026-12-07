;;;; eikonal.theme --- named faces and Emacs-style custom themes.
;;;;
;;;; The system is deliberately a leaf on the GUI side: it knows about CLIM
;;;; colors and text styles, but not about the editor, buffers or packages.  The
;;;; editor depends on it; themes and packages depend on the public API instead.
(defsystem "eikonal.theme"
  :version "1.0.0"
  :license "BSD"
  :description "Faces and loadable custom themes for eikonal"
  :depends-on ("eikonal.clim"
               "asdf")
  :serial t
  :components ((:file "packages")
               (:file "faces")
               (:file "faces-resolve")
               (:file "faces-builtin")
               (:file "theme")
               (:file "loader")))
