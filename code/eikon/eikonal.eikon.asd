;;;; eikonal.eikon — eikonal 全量文档模式（.eikon）。
;;;;
;;;; 普通运行时包：通过 EIKONAL.API 注册文件格式、模式与命令；核心不引用本包。
;;;; 公式来自 math 包，链接对象来自 core 的 hyperlink 组件；图片对象原先是对等的
;;;; image 包，MG1 起随本包分发（系统名仍是 eikonal.image，源码在 image/），
;;;; SK2 起 sketch 也收进 image 子系统（源码 image/sketch/，系统定义
;;;; eikonal.sketch.asd 在包根），eikon 只做文档级组合。
(defsystem "eikonal.eikon"
  :version "1.0.0"
  :license "BSD"
  :description "eikonal 全量文档模式（.eikon）"
  :depends-on ("eikonal.api"
               "eikonal.editor.api"
               ;; 源码直接引用 document/CLIM/editor 包；eikonal.base 由
               ;; eikonal.api 的传递依赖带出，不再单独声明（EC1 §2.3）。
               "eikonal.document"
               ;; EIKONAL.EDITOR came in transitively with EIKONAL.EDITOR.API;
               ;; the package imports only the API, so the direct edge is gone.
               "eikonal.clim")
  :serial t
  :components ((:file "packages")
               (:file "style")
               (:file "node")
               (:file "eikonal-document")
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
               (:file "eikonal-mode")
               (:file "commands")))
