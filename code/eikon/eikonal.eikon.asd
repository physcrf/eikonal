;;;; eikonal.eikon — eikonal 全量文档模式（.eikon）。
;;;;
;;;; core 内的 eikonal 文档栈：通过 EIKONAL.API 注册文件格式、模式与命令。
;;;; 公式来自 math 子系统，链接对象来自 core 的 hyperlink 组件，图片/sketch 来自
;;;; image 子系统；eikon 只做文档级组合，不依赖这些内容子系统。
(defsystem "eikonal.eikon"
  :version "1.0.0"
  :license "BSD"
  :description "eikonal 全量文档模式（.eikon）"
  :depends-on ("eikonal.api"
               "eikonal.editor.api"
               "eikonal.conditions"
               ;; `.eikon` pages opt out of the prose reading measure; the
               ;; decision lives beside the document class.
               "eikonal.editor/surface"
               ;; 源码直接引用 document/CLIM/editor 包；eikonal.base 由
               ;; eikonal.api 的传递依赖带出，不再单独声明（EC1 §2.3）。
               "eikonal.document"
               "eikonal.display"
               "eikonal.typesetting"
               ;; EIKONAL.EDITOR came in transitively with EIKONAL.EDITOR.API;
               ;; the package imports only the API, so the direct edge is gone.
               "eikonal.clim")
  :serial t
  :components ((:file "packages")
               (:file "style")
               ;; DE1.4/EX1: provider-owned block export/generation hooks.
               (:file "export-hooks")
               (:file "generated-hooks")
               (:file "cross-reference-hooks")
               (:file "prefix-hooks")
               (:file "node")
               (:file "eikonal-document")
               ;; DE1.3: inline footnote with its content document.
               (:file "footnote")
               (:file "anchor")
               (:file "include")
               (:file "generated")
               ;; XR1 X1: 引用索引（label/identity/编号派生）。
               (:file "index")
               ;; XR1 X2: 引用对象与渲染/relink。
               (:file "cross-reference")
               (:file "navigation")
               (:file "citations")
               (:file "bibliography")
               ;; DE2.3: page :functions/:helpers + style/heading display slots.
               (:file "display")
               (:file "eikonal-mode")
               (:file "commands")))
