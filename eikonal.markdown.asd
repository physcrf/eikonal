;;;; eikonal.markdown — Markdown major mode, shipped as an ordinary package.
;;;;
;;;; 依赖公共包 API、document 协议与 rich-text（属性 / face / text-style）。编辑器核心不依赖
;;;; 这个系统；聊天通过运行时 provider 使用本包的解析/序列化，没装本包时退回纯文本。
(defsystem "eikonal.markdown"
  :license "BSD"
  :description "Markdown major mode for eikonal (package)"
  :depends-on ("eikonal.api"
               "eikonal.editor.api" "eikonal.document" "eikonal.rich-text"
               ;; UD3.3：Markdown 文档就是 core 的唯一文档类 eikonal-document。
               "eikonal.eikon"
               ;; Q1: `.eikon` 页面正文打印器（write-page-form）。
               "eikonal.page")
  :serial t
  :components ((:file "packages")
               (:file "faces")
               (:file "markdown")
               (:file "canonical")
               (:file "markdown-nodes")
               ;; Q1：Markdown → `.eikon` 页面正文（公式可注入）。
               (:file "eikon")
               ;; UD1 Stage 2.2：同一份解析结果的 block 节点投影（:MARKDOWN-TREE codec）。
               (:file "tree")
               (:file "view")
               (:file "mode")
               ;; 旧 span 结构编辑（structure.lisp）已删：`.md` 走树文档，结构命令
               ;; 在 tree.lisp / mode.lisp（UD1 Stage 5）。
               ))
