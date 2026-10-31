;;;; eikonal.markdown — Markdown major mode, shipped as an ordinary package.
;;;;
;;;; 只依赖公共包 API 与 rich-text（属性 / face / text-style）。编辑器核心不依赖
;;;; 这个系统；聊天通过运行时 provider 使用本包的解析/序列化，没装本包时退回纯文本。
(defsystem "eikonal.markdown"
  :license "BSD"
  :description "Markdown major mode for eikonal (package)"
  :depends-on ("eikonal.api"
               "eikonal.rich-text"
               ;; 源码直接使用这些包；api 虽然会带进来，但声明出来才不会被
               ;; 未来的拆分静默打断。
               "eikonal.base"
               "eikonal.document"
               "eikonal.clim"
               "eikonal.editor")
  :serial t
  :components ((:file "packages")
               (:file "markdown")
               (:file "markdown-nodes")
               (:file "view")
               (:file "mode")
               ;; 结构编辑：源码 span 是 truth，命令走 session-edit（见 structure.lisp）。
               (:file "structure")))
