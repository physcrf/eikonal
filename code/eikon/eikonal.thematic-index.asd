;;;; eikonal.thematic-index — thematic-index provider example.
(defsystem "eikonal.thematic-index"
  :version "0.1.0"
  :license "BSD"
  :description "Invisible index markers and generated thematic-index blocks"
  :depends-on ("eikonal.eikon" "eikonal.page" "eikonal.typesetting")
  :serial t
  :components ((:module "thematic-index"
                :serial t
                :components ((:file "packages")
                             (:file "index")))))
