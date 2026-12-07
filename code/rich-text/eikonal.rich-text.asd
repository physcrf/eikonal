;;;; eikonal.rich-text — 核心内容样式系统。
;;;;
;;;; 不再是可安装包：由 eikonal.editor 依赖加载，负责 text-run 属性、face/ink、
;;;; text-style 与 rich-text 对象的绘制。依赖 editor.base（行内对象/渲染泛型/
;;;; 命令表）、base（decoration/document 辅助）和 clim（绘制）。
(defsystem "eikonal.rich-text"
  :version "1.0.0"
  :license "BSD"
  :description "Rich text objects and the single content-style pipeline"
  :depends-on ("eikonal.editor.base"
               "eikonal.clim"
               ;; PACKAGES.LISP 直接 import 这三个包（以前靠 editor.base 传递）。
               "eikonal.base"
               "eikonal.document"
               "eikonal.text.editing")
  :serial t
  :components ((:file "packages")
               (:file "rich-text")))
