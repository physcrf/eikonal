# W4 — 命令交接：帧线程 handoff 的 accessor 与重绘断言

> 状态：design（2026-11-07 建立，未开工）。由 W3 的「删 frame 交接包装」复核暴露。
> 上位：[refoundation-roadmap.md](../refoundation-roadmap.md) §3.4、Cut 2；
> 前序：[W3-cut2-command-outcome.md](W3-cut2-command-outcome.md) §4。

## 0. 一句话

`EDITOR-CALL-ON-FRAME` 用 `eikonal.clim::frame-process` 判断「是否已在 frame 线程」，
但这个符号不存在（真源是 `eikonal.clim.internals::frame-process`），所以
reads / edits / commands 的交接**一直走直接调用**；修正 accessor 后，命令确实回到
frame 线程，但连续的 `check-restarts` 会触发 CLIM minibuffer 的 updating-output
断言（`ADD-OUTPUT-RECORD` 要求记录为空）。W3 因此没有删除
`COM-EDITOR-CALL-COMMAND` 包装。

## 1. 证据（2026-11-07）

- `code/gui/clim-esa/editor-tools.lisp` 的 `editor-call-on-frame` 里写的是
  `(eikonal.clim::frame-process frame)`；加载后该符号 `fboundp` 为 NIL，
  `ignore-errors` 把它变成 NIL，判断永远走 direct 分支。
- 最小探针（`sbcl` 里 make-frame + run-frame-top-level）打印：
  `reading=NIL depth=NIL proc=NIL`，随后 `execute-frame-command` 的
  `(document-frame-command)` 调用返回 NIL（事件进了 queue），命令体没跑。
- 把 accessor 改成 `eikonal.clim.internals::frame-process` 并把比较改成
  `eikonal.clim.sys:current-process` 后：
  - `command-contract` 142 项、`command-outcome` 13 项全绿；
  - `restarts` 单独跑 17 项全绿；
  - 但 `command-contract,command-outcome,restarts` 连跑时，`restarts` 在
    `com-editor-bridge-read` → `redisplay-frame-panes` → minibuffer 的
    `ADD-OUTPUT-RECORD :BEFORE` 断言 `(zerop (output-record-count record))`
    失败（连续两次复现，2026-11-07 00:05 / 00:08）。
- 结论：交接本身是对的，但 CLIM 的 minibuffer 重绘在「命令在 frame 线程失败并
  显示消息」时不是重入安全的；不能在 Cut 2 里顺手打开。

## 2. 出口

- `editor-call-on-frame` 用正确的 frame 进程 accessor；reads / edits / commands
  在真实 frame 上有可观测的交接（审计能断言 `com-editor-bridge-read`）。
- 失败命令在 frame 线程显示迷你缓冲消息时，`restarts` 连跑稳定（至少 5 次）。
- `check-command-contract` / `check-command-outcome` / `check-restarts` 全绿；
  全量 `--full` 全绿。
- 满足后再删 `COM-EDITOR-CALL-COMMAND` 与 `pending-editor-command`。

## 3. 文件所有权

- `code/gui/clim-esa/editor-tools.lisp`（`editor-call-on-frame`、命令交接）
- `code/gui/clim-esa/gui-commands.lisp`（如需要，minibuffer 重绘边界）
- `dev/audits/check-command-contract.lisp`、`check-restarts.lisp`
- 不碰 `eikonal.clim/`：如果必须改 CLIM，另立窗口并跟上游同步。

## 4. 不做什么

- 不为过审计放宽 `ADD-OUTPUT-RECORD` 的断言。
- 不在本窗口重写 CLIM 的 updating-output；先查是不是 eikonal 的
  `mini:display-message` 在命令中途重入了 redisplay。
