;;;; eikonal.glossary — glossary/definition-list provider example.
(defsystem "eikonal.glossary"
  :version "0.1.0"
  :license "BSD"
  :description "Semantic glossary blocks and entries for eikonal"
  :depends-on ("eikonal.eikon" "eikonal.page" "eikonal.typesetting")
  :serial t
  :components ((:module "glossary"
                :serial t
                :components ((:file "packages")
                             (:file "glossary")))))
