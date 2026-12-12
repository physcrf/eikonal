;;;; eikonal.smex — M-x 增强选择器（core 组件）。
;;;;
;;;; 2026-12-01（SM1）：原同级 checkout `../eikonal.smex/` 并入 core。它不再是
;;;; 可安装的运行时包：没有 `eikonal-package.sexp`、没有安装/加载生命周期，也不再
;;;; 依赖 `eikonal.package` / `eikonal.editor.api`。系统排在
;;;; `eikonal.editor/commands` 之后（M-x 的注册表/状态目录/浮层宿主已经定义），
;;;; 由 `eikonal.editor` 伞系统默认加载。
;;;;
;;;; 只依赖编辑器的下层：浮层文字走核心 rich-text 的 text-run / render-node，
;;;; chrome 用 CLIM，face 用 eikonal.theme；不反向依赖 eikonal.editor 伞系统。
(defsystem "eikonal.smex"
  :version "1.0.0"
  :license "BSD"
  :description "M-x enhanced selector: fuzzy matching, usage ranking, overlay"
  :depends-on (;; M-x 的注册表、editor-state-directory 与浮层宿主都在这里。
               "eikonal.editor/commands"
               "eikonal.editor.base"
               ;; 浮层里的文字只走核心 rich-text 的属性/text-run 绘制。
               "eikonal.rich-text"
               "eikonal.document"
               "eikonal.theme"
               ;; display-message 直接来自迷你缓冲（editor.base 不导出它）。
               "eikonal.clim.esa"
               "eikonal.clim"
               ;; CG1.3：候选行/光标用 TYPESET-HIGHLIGHT-RECORD。
               "eikonal.typesetting.clim"
               ;; FM1.4：M-x 的选中项用 eikonal.focus 的 list cursor（唯一指针）。
               "eikonal.focus")
  :serial t
  :components ((:file "packages")
               (:file "smex")))
