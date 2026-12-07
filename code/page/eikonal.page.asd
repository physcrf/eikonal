(defsystem "eikonal.page"
  :version "1.0.0"
  :license "BSD"
  :description "Page objects, header, whitelist and placeholders (PB1 phase C)"
  :depends-on ("eikonal.conditions" "eikonal.document")
  :serial t
  :components ((:file "packages")
               (:file "page-header")
               (:file "page-whitelist")
               (:file "document")
               (:file "page-codec")
               (:file "page-nodes")
               (:file "placeholder")
               ;; MC1d：eikonal-use / 页面包 / 受控 import（用 placeholder 的判据）。
               (:file "page-package")
               ;; PF1.1: the first form is (preamble ...), not a ;;; header.
               (:file "page-preamble")
               ;; PF1.3: (definitions (NAME EXPR)…) and (definition NAME).
               (:file "page-definitions")
               ;; PF1.2: (pagedata (NAME :FORMAT PAYLOAD)…) and (data-ref NAME).
               (:file "page-pagedata")
               ;; PF1.0: namespace built from *PAGE-OPERATORS*, not package exports.
               (:file "page-namespace")))
