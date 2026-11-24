(defsystem "eikonal.editor.api"
  :license "BSD"
  :description "PB1 editor/chat API package (old eikonal.api surface)"
  :depends-on ("eikonal.typesetting"
               "eikonal.editor"
               "eikonal.theme"
               "eikonal.package"
               "eikonal.base"
               "eikonal.document"
               "eikonal.chat"
               "eikonal.esclados.minibuffer")
  :serial t
  :components ((:file "packages")
               (:file "frame")))
