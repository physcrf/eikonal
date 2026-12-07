(defsystem "eikonal.api"
  :version "1.0.0"
  :license "BSD"
  :description "Stable package API for eikonal (protocol + entry points, PB1)"
  :depends-on ("eikonal.base"
               "eikonal.document"
               "eikonal.theme"
               "eikonal.package")
  :components ((:file "packages")
               ;; PB1：只保留协议/入口的 surface；旧 383 个导出的完整面在
               ;; eikonal.editor.api 里。
               (:file "surface")))
