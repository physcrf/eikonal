;; dev/audits/manifest.sexp — `dev/check-all.sh --changed` 的文件 → 审计映射。
;;
;; 只映射承重审计；其余列在 `:unmapped` 是显式承认「还没映射」，不是遗漏。
;; 新增审计时必须进 `:audits` 或 `:unmapped` 之一，否则 check-audit-contract 会红。
;;
;; `:paths` 语法：以 / 结尾 = 目录前缀；含 * 或 ? = glob；否则精确路径。
;; 没有任何审计路径命中的代码改动会让 `--changed` 回落 `--full`（宁慢勿漏）。
(:format 1
 :updated "2026-11-10"
 :audits
 (
  (:name text-buffer
   :reason "DS1 P3：text-document 作存储时 buffer 层的建/填/写/session/只读"
   :paths (
           "code/base/text-buffer.lisp"
           "code/base/text-document.lisp"
           "code/base/text-document-edit.lisp"
           "code/base/file-io.lisp"
           "code/base/file-io-write.lisp")
   )
  (:name formula-partial-input
   :reason "MI1：部分结构、自动配对、选区 wrap、标识符"
   :paths (
           "eikonal.math/structure.lisp"
           "eikonal.math/typed-input.lisp"
           "eikonal.math/math-objects.lisp"
           "eikonal.math/noads.lisp"
           "eikonal.math/unicode.lisp")
   )
  (:name formula-caret-selection
   :reason "MI1：公式内 Delete/复合格/Shift 扩选/Esc"
   :paths (
           "eikonal.math/typed-input.lisp"
           "eikonal.math/input-mode.lisp"
           "eikonal.math/structure.lisp"
           "code/gui/clim-esa/escape-command.lisp"
           "code/gui/clim-esa/document-surface-commands.lisp")
   )
  (:name formula-typing-perf
   :reason "MI1 M4：击键延迟门槛"
   :paths (
           "eikonal.math/structure.lisp"
           "eikonal.math/typed-input.lisp"
           "eikonal.math/math-objects.lisp"
           "eikonal.math/noads.lisp"
           "eikonal.math/unicode.lisp")
   )
  (:name document-shape
   :reason "UD2：buffer/tree 后端的 document 形状对偶与块边界"
   :paths (
           "code/base/file-io-page.lisp"
           "code/document/protocol-nodes.lisp"
           "eikonal.eikon/node.lisp"
           "eikonal.eikon/eikonal-document.lisp")
   )
  (:name eikon-roundtrip
   :reason "UD2：scratch → .eikon → 重开 → 再存字节稳定"
   :paths (
           "code/base/file-io-page.lisp"
           "code/base/file-io-write.lisp"
           "eikonal.eikon/")
   )
  (:name storage-boundary
   :reason "DS1 P4 后：GUI/base 零 cluffer 引用、text-editing 的 c: 上限为 0"
   :paths (
           "code/gui/"
           "code/base/"
           "text-editing/")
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
  (:name lisp-mode
   :reason "LM1 L0：核心自带 lisp-mode、buffer-package、eval/defun bounds"
   :paths (
           "code/lisp-mode/"
           "code/base/mode-eval.lisp"
           "code/base/buffer.lisp"
           "code/gui/clim-esa/eikonal.editor.asd")
   )
  (:name eval-protocol
   :reason "EP1 A0：结构化 eval 结果、worker/frame/child 拒绝、平台 plist"
   :paths (
           "code/gui/clim-esa/eval.lisp"
           "code/gui/clim-esa/platform-write.lisp"
           "code/gui/clim-esa/platform-command.lisp"
           "code/chat/harness/harness-tool-registration.lisp")
   )
  (:name inspector
   :reason "RP1 A2：inspect 形状（buffer/decoration/message）与平台 :inspect 分派"
   :paths (
           "code/gui/clim-esa/inspector.lisp"
           "code/gui/clim-esa/eval-backtrace.lisp"
           "code/gui/clim-esa/platform-command.lisp"
           "code/chat/harness/harness-tool-registration.lisp")
   )
  (:name debugger
   :reason "RP1 A4：*Debugger* 事后文本、retry 整个 form、命令注册"
   :paths (
           "code/gui/clim-esa/debugger.lisp"
           "code/gui/clim-esa/eval-results.lisp"
           "code/gui/clim-esa/eval-commands.lisp")
   )
  (:name eval-socket
   :reason "RP1 A5：本地 eval socket 的协议、权限、开关与 stop"
   :paths (
           "code/gui/clim-esa/eval-socket.lisp"
           "code/gui/clim-esa/gui-commands.lisp")
   )
  (:name eval-log
   :reason "RP1 A5：共享 eval log（ok/失败/batch/关闭/socket 读回）"
   :paths (
           "code/gui/clim-esa/eval-log.lisp"
           "code/gui/clim-esa/eval-socket.lisp"
           "code/gui/clim-esa/eval.lisp")
   )
  (:name platform-same-source
   :reason "LM1-B：platform-* 与 help-data 同源"
   :paths (
           "code/gui/clim-esa/platform*.lisp"
           "code/gui/clim-esa/help-data.lisp"
           "code/gui/clim-esa/help-render.lisp")
   )
  (:name chat-goal
   :reason "目标 / 计划 / 待办：M-x 命令、C-c a 键位、顶栏标签与后端命令泛函"
   :paths (
           "code/chat/harness/harness-goal.lisp"
           "code/chat/harness/harness-status.lisp"
           "code/chat/backend.lisp"
           "code/gui/clim-esa/chat/chat-goal-commands.lisp"
           "code/gui/clim-esa/chat/chat-input.lisp"
           "code/gui/clim-esa/ai-status-bar.lisp")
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
 )
