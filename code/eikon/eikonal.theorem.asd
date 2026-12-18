;;;; eikonal.theorem — theorem/lemma/definition/proof provider example.
(defsystem "eikonal.theorem"
  :version "0.1.0"
  :license "BSD"
  :description "Theorem-like block kinds and page operators for eikonal"
  :depends-on ("eikonal.eikon" "eikonal.page" "eikonal.typesetting")
  :serial t
  :components ((:module "theorem"
                :serial t
                :components ((:file "packages")
                             (:file "theorem")))))
