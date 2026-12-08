(defsystem "eikonal.editor.api"
  :version "1.0.0"
  :license "BSD"
  :description "PB1 editor/chat API package (old eikonal.api surface)"
  :depends-on ("eikonal.typesetting"
               "eikonal.editor"
               "eikonal.editor/surface"
               ;; PJ1：PACKAGES.LISP 直接 import 这两个包（经 editor 传递可达，
               ;; 但不是直接依赖）；project-check 抓到的两处漏写。
               "eikonal.editor.base"
               "eikonal.page"
               "eikonal.theme"
               "eikonal.package"
               "eikonal.base"
               "eikonal.document"
               "eikonal.chat"
               "eikonal.clim.esa.minibuffer")
  :serial t
  :components ((:file "packages")
               (:file "frame")))
