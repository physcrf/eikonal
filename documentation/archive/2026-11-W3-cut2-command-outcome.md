# W3 — Cut 2：一条命令路径与结果协议

> 状态：completed（2026-11-06；slice 1/2a/2b 全部落地：outcome 协议、恢复选择器、
> `:recovery` 重调、5 条 restart。真实窗口的交互式选择器验收由人做。
> 「删 frame 交接包装」经 2026-11-07 复核不可随本 Cut 做，已拆到
> [2026-11-W4-command-handoff.md](2026-11-W4-command-handoff.md)）。
> 上位：[refoundation-roadmap.md](../refoundation-roadmap.md) §3.4、Cut 2；
> [roadmap.md](../roadmap.md) 不变量 3；
> 缺口：[status.md](../status.md) §3.1。

## 0. 一句话

保留 CLIM 的 `DEFINE-COMMAND` 和命令循环，在外面加一层**结果协议**：键盘、M-x/脚本、
agent 都从同一个 `EXECUTE-FRAME-COMMAND` 边界过，成功给值、取消给 `:cancelled`、
失败给 `condition + restarts`——不抛字符串，也不丢恢复项。

## 1. 开工前的核对（2026-11-06）

| 事实 | 依据 |
| --- | --- |
| 命令边界已经唯一 | `code/gui/clim-esa/gui-commands.lisp` 的 `:around` 是撤销分组/document 事务/after-command-hook 的唯一入口 |
| 失败被吞 | 该 `:around` 的 `handler-case` 只报迷你缓冲；agent 路径靠 `com-editor-call-command` 另存条件，两条语义 |
| 命令返回值被丢 | `esclados/frame/frame-mixin.lisp` 的 `:around` 用 `(call-next-method)` 的副作用值返回，成功值到不了调用方 |
| 没有 restart 词汇 | `code/` 里 `restart-case` = 0；恢复只能重试或重启 image |

## 2. 切片

### slice 1（已落地，2026-11-06）

- `code/gui/clim-esa/command-outcome.lisp`：`COMMAND-OUTCOME` 类 + `COMMAND-FAILED`
  条件 + `*COMMAND-OUTCOME*` 动态绑定 + `EXECUTE-COMMAND`；结果形状与 refoundation
  §5.2 的工具结果同形（`:status/:value/:code/:message/:recoveries/:undo-group`）。
- `gui-commands.lisp`：命令边界填结果对象——`handler-bind` 先记条件与 `:recoveries`，
  `handler-case` 再按原样报到迷你缓冲；普通（非帧交接）命令把最近结果留在 frame 槽。
- `editor-tools.lisp` / `platform-command.lisp`：agent 路径改走 `EXECUTE-COMMAND`；
  成功返回 `:status/:value`（旧字段不变），命令体失败抛 `COMMAND-FAILED`（条件带 outcome）。
- `esclados/frame/frame-mixin.lisp`：命令 `:around` 用 `multiple-value-prog1` 透传返回值。
- 新审计 `dev/audits/check-command-outcome.lisp`（13 项）：成功值、失败码/message、
  restart 进 `:recoveries`、frame 最近结果、platform 成功/失败/拒绝。

### slice 2a（已落地，2026-11-06）

- 恢复选择器：`*COMMAND-RESTART-CHOOSER*`（NIL / `:prompt` / 函数）；人机交互时
  迷你缓冲列出 `:recoveries`，选中就 `INVOKE-RESTART`，命令从失败点继续。
  真实窗口在 `run.lisp` 里设成 `:prompt`；审计默认 NIL，不会挂。
- agent 侧：`EXECUTE-COMMAND` / `PLATFORM-CALL-COMMAND` 加 `:recovery` 参数——先拿
  `:recoveries`，再带同一个名字重调，失败点上就调那个 restart（`editor-call-command`
  工具也加了 `recovery` 参数）。
- restart 1（只读）：`ensure-document-operation` 的只读拒绝挂 `:allow-once`；
  mode 能力拒绝**不**挂恢复项（那是边界，不是状态）。
- restart 2（保存冲突）：`save-buffer-file` 的盘上更新检查改成
  `FILE-SAVE-CONFLICT` + `:overwrite` / `:save-as` / `:cancel`，不再在命令体里自己
  读 yes/no。
- 新审计 `check-restarts`（10 项）：`:recoveries`、`:recovery` 重调、只读恢复、保存冲突
  不写盘 / 恢复后写盘。

### slice 2b（已落地，2026-11-06）

- restart 3（坏页面）：`open-tree-main-surface` 的解析失败挂 `:open-source`，以纯文本
  只读打开源码（`open-raw-source`）；`open-path` 只在**没有**恢复项时才报错退出。
- restart 4（包加载失败）：`load-package` 的 ASDF 加载失败挂 `:skip`，包标
  `:failed` + "skipped by restart"，启动继续。
- restart 5（autosave）：`autosave-entries` 读损坏快照时挂 `:discard`，删掉这一份
  再继续读；启动时的计数用 `ignore-errors`，不会因为坏快照打断开窗。
- 剩：删 `editor-call-command-in-frame` 的 frame 交接包装（refactor，不阻塞本出口）。

## 3. 出口判据

- 键盘/agent/脚本走同一条路径；
- 5 条失败可恢复；
- 新增 `check-restarts`；
- 现有 `command-contract` / `platform-command` / `undo` / `document-editor-window` 全绿。

## 4. 结果（slice 1，2026-11-06）

- 改动：`command-outcome.lisp`（新）、`gui-commands.lisp`、`gui.lisp`（frame 槽）、
  `editor-tools.lisp`、`platform-command.lisp`、`base/packages.lisp`（导出）、
  `eikonal.editor.asd`、`esclados/frame/frame-mixin.lisp`、`check-all.sh`、`manifest.sexp`。
- 审计：`check-command-outcome` 13 项；`command-contract` 142、`platform-command` 10、
  `editor-tools` 31、`undo` 47、`document-editor-window` 21 全绿。
- 门禁：`./dev/check-all.sh --full` **CHECK-ALL-OK**，125 个审计，13m33s。
- slice 2a：`check-restarts` 10 项（合成 restart 的 `:recovery` 重调、只读
  `:allow-once`、保存冲突 `:overwrite`/`:cancel`）；`run.lisp` 把真实窗口的选择器
  设成 `:prompt`。
- 数字：`check-command-outcome` 13、`check-restarts` 10、`command-contract` 142、
  `platform-command` 10、`file-io` 全绿；全量 `--full` 126 个审计 **CHECK-ALL-OK**（13m37s）。
- slice 2b：`check-restarts` 17 项（含坏页面 `:open-source`、包加载 `:skip`、损坏快照
  `:discard`）；全量 `--full` 126 个审计 **CHECK-ALL-OK**。
- 遗留：真实窗口里交互式选择器的验收由人做；`%COMMAND-RECOVERIES` 只收关键字
  命名的 restart（本项目的约定）。
- 2026-11-07 复核「删 `editor-call-command-in-frame` 的 frame 交接包装」：**暂不做**。
  `editor-call-on-frame` 里的 `eikonal.clim::frame-process` 是未定义符号（真源在
  `eikonal.clim.internals`），所以交接一直走直接调用；修正 accessor 后命令确实回到
  frame 线程，但 `check-restarts` 连续跑时触发 CLIM minibuffer 的
  `ADD-OUTPUT-RECORD` 断言（两次复现）。证据、出口与文件所有权见
  [2026-11-W4-command-handoff.md](2026-11-W4-command-handoff.md)。
