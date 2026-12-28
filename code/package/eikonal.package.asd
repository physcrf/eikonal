;;;; eikonal.package --- Emacs package.el-style archives, dependencies and installs.
;;;;
;;;; It sits above ASDF: ASDF builds, this system answers "which versions exist,
;;;; what depends on what, what is installed, and what is active at runtime".
(defsystem "eikonal.package"
  :version "1.0.0"
  :license "BSD"
  :description "Emacs package.el-style package manager for eikonal"
  :depends-on ("eikonal.base"
               "eikonal.selfmod"
               "eikonal.conditions"
               "asdf")
  :serial t
  :components ((:file "packages")
               (:file "version")
               (:file "descriptor")
               (:file "archive")
               (:file "manifest")
               (:file "registry")
               (:file "registry-state")
               ;; transaction defines PACKAGE-DEV-DIRECTORY, which the top-level
               ;; registry-define scan uses through DISCOVER-PACKAGES.
               (:file "transaction")
               (:file "registry-define")
               (:file "registry-load")
               (:file "installed")
               (:file "lock")
               (:file "lock-verify")
               (:file "auto-load")
               (:file "install")
               (:file "report")))
