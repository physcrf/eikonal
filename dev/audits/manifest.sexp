;; dev/audits/manifest.sexp — `dev/check-all.sh --changed` 的文件 → 审计映射。
;;
;; 只映射承重审计；其余列在 `:unmapped` 是显式承认「还没映射」，不是遗漏。
;; 新增审计时必须进 `:audits` 或 `:unmapped` 之一，否则 check-audit-contract 会红。
;;
;; `:paths` 语法：以 / 结尾 = 目录前缀；含 * 或 ? = glob；否则精确路径。
;; 没有任何审计路径命中的代码改动会让 `--changed` 回落 `--full`（宁慢勿漏）。
(:format 1
 :updated "2026-11-09"
 :audits
 (
  (:name document-write-paths
   :reason "document 写路径契约（session-edit 是唯一入口）"
   :paths (
           "code/document/"
           "code/base/document-adapter.lisp"
           "code/base/document-edits.lisp"
           "code/base/document-session.lisp"
           "code/base/document-session-edit.lisp"
           "code/base/document-session-positions.lisp"
           "code/base/document-session-tree.lisp"
           "code/gui/clim-esa/document-editor.lisp")
   )
  (:name text-buffer
   :reason "DS1 P3：text-document 作存储时 buffer 层的建/填/写/session/只读"
   :paths (
           "code/base/text-buffer.lisp"
           "code/base/text-document.lisp"
           "code/base/text-document-edit.lisp"
           "code/base/file-io.lisp"
           "code/base/file-io-write.lisp")
   )
  (:name storage-boundary
   :reason "DS1 P3/P4：Cluffer 只能缩，不能扩散（GUI 零引用、base 白名单）"
   :paths (
           "code/gui/"
           "code/base/"
           "text-editing/")
   )
  (:name document-cursor
   :reason "DS1 P2：document cursor 与 cluffer cursor 的 text.editing 操作一致"
   :paths (
           "code/base/document-cursor.lisp"
           "code/base/document-cursor-edit.lisp"
           "text-editing/code/accessors.lisp"
           "text-editing/code/site.lisp"
           "code/document/")
   )
  (:name document-conformance
   :reason "DS1 P1：cluffer buffer 与 text-document 的同一组操作逐项一致"
   :paths (
           "code/base/text-document.lisp"
           "code/base/text-document-edit.lisp"
           "code/base/document-adapter.lisp"
           "code/document/"
           "dev/bench/ds1-baseline.lisp")
   )
  (:name document-unification
   :reason "UD1：.md/.eikon 同一棵树、raw span 往返"
   :paths (
           "code/document/"
           "code/rich-text/"
           "code/gui/clim-esa/document-*.lisp")
   )
  (:name tree-editing
   :reason "UD1 Stage 4：树文档块内编辑与撤销"
   :paths (
           "code/document/"
           "code/base/tree-document.lisp"
           "code/base/document-session-tree.lisp"
           "code/gui/clim-esa/document-editor.lisp"
           "code/typesetting/")
   )
  (:name block-edit-fuzz
   :reason "UD1 Stage 4.5：随机编辑 + 序列化/撤销回归"
   :paths (
           "code/document/"
           "code/base/tree-document.lisp"
           "code/gui/clim-esa/document-surface-*.lisp"
           "code/gui/clim-esa/document-block-actions.lisp")
   )
  (:name command-contract
   :reason "LM1-A：命令元数据是唯一来源"
   :paths (
           "code/api/"
           "code/gui/clim-esa/platform*.lisp"
           "code/gui/clim-esa/command-visibility-finalize.lisp"
           "code/gui/clim-esa/extended-command*.lisp")
   )
  (:name command-outcome
   :reason "Cut 2：一条命令路径 + outcome/restart 协议"
   :paths (
           "code/gui/clim-esa/command-outcome.lisp"
           "code/gui/clim-esa/gui-commands.lisp"
           "code/gui/clim-esa/editor-tools.lisp"
           "code/gui/clim-esa/platform-command.lisp")
   )
  (:name restarts
   :reason "Cut 2 slice 2：失败点 restart 与 :recovery 重调"
   :paths (
           "code/gui/clim-esa/command-outcome.lisp"
           "code/base/document-session.lisp"
           "code/gui/clim-esa/files.lisp")
   )
  (:name api-surface
   :reason "LM1-D：eikonal.api 三层导出表"
   :paths (
           "code/api/")
   )
  (:name platform-same-source
   :reason "LM1-B：platform-* 与 help-data 同源"
   :paths (
           "code/gui/clim-esa/platform*.lisp"
           "code/gui/clim-esa/help-data.lisp"
           "code/gui/clim-esa/help-render.lisp")
   )
  (:name chat-surface
   :reason "聊天 surface 的布局/光标/折叠/主题"
   :paths (
           "code/gui/clim-esa/chat/"
           "code/chat/"
           "code/fold/")
   )
  (:name word-motion
   :reason "WB1：词边界一个协议"
   :paths (
           "code/gui/clim-esa/base/word-boundary.lisp"
           "code/gui/clim-esa/word-motion.lisp"
           "code/gui/clim-esa/document-surface-motion.lisp"
           "code/base/document-session-positions.lisp")
   )
  (:name undo
   :reason "document 事务/撤销（命令分组）"
   :paths (
           "code/document/undo.lisp"
           "code/document/transaction.lisp"
           "code/base/document-session-edit.lisp"
           "code/gui/clim-esa/document-editor-kill.lisp")
   ))
 :no-audit-paths
 (
  "documentation/"
  "README.md"
  "CHANGELOG.md"
  "AGENTS.md"
  "STYLE.md"
  "COMPATIBILITY.md"
  "MIGRATION.md"
  "NOTICE"
  "LICENSE-BSD"
  ".gitignore"
  "dev/README.md"
  "dev/bootstrap.md"
  "dev/audits/README.md"
  )
 :unmapped
 (
  audit-contract fold font-metrics glyph-dump info markdown-images document-model document-bypass
  annotation-authority layout-authority extension-neutrality document-format-retire document-projection typesetting-parity typesetting-pages typesetting-blocks
  typeset-surface layout-incremental layout-perf dired document-capabilities document-eik foreign-objects link-open
  render-nodes block-frame caret-repaint document-window window-position document-editor document-editor-window document-surface
  main-surface document-transaction document-properties document-paths soft-wrap chat-replay perf-budget visual-baseline
  edit-fuzz tree-annotations chat-document chat-log chat-presentation chat-harness editor-tools platform-query action-space
  platform-page ai-status-bar platform-command platform-edit platform-runtime platform-write runtime-recovery versions
  agent-eval platform-self self-hosting approval-bridge modes text-mode session-undo file-io
  completion init-file chat-render-cache chat-fold chat-history chat chat-empty-reply chat-interrupt
  chat-live-reasoning chat-questions chat-resume chat-stall chat-store chat-stream chat-summary chat-heading-font
  chat-icons chat-inspect chat-status body-font chat-frame-cleanup decoration-editing extended-command runtime-registry
  transcript-buffer buffer-switch chat-reasoning ime chat-transcript-pane chat-input isearch help
  xref window-switch package-runtime packages package-lock theme package-document keybindings
  command-layer kill-ring chat-markdown markdown-preview block-caret markdown-file markdown-surface markdown-rendered
  chat-send extended-command-fallback
  ))
