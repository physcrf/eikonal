;;;; eikonal.display --- DE2.1 pure display-function runtime and slot framework.
;;;;
;;;; A small, deterministic interpreted language for document display slots.
;;;; It has no eval/read/Lisp calls: only registered builtins, registered pure
;;;; helpers, document-local helper lambdas and user lambdas run here.
(defsystem "eikonal.display"
  :version "1.0.0"
  :license "BSD"
  :description "Restricted pure-function runtime and display slot registry"
  :depends-on ("eikonal.document")
  :serial t
  :components ((:file "packages")
               (:file "runtime")))
