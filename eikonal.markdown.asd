;;;; eikonal.markdown — Markdown major mode, shipped as an ordinary package.
;;;;
;;;; 只依赖公共包 API 与 rich-text（属性 / face / text-style）。编辑器核心不依赖
;;;; 这个系统；聊天通过运行时 provider 使用本包的解析/序列化，没装本包时退回纯文本。
(defsystem "eikonal.markdown"
  :license "BSD"
  :description "Markdown major mode for eikonal (package)"
  :depends-on ("eikonal.api" "eikonal.rich-text")
  :serial t
  :components ((:file "packages")
               (:file "faces")
               (:file "markdown")
               (:file "markdown-nodes")
               (:file "view")
               (:file "mode")
               ;; 结构编辑：源码 span 是 truth，命令走 session-edit（见 structure.lisp）。
               (:file "structure")))
