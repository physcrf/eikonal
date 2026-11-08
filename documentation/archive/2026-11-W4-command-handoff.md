# W4 — 命令交接：帧线程 handoff 的 accessor 与重绘断言

> 状态：completed（2026-11-08 收口；同日归档）。由 W3 的「删 frame 交接包装」复核暴露。
> 上位：[refoundation-roadmap.md](../refoundation-roadmap.md) §3.4、Cut 2；
> 前序：[2026-11-W3-cut2-command-outcome.md](2026-11-W3-cut2-command-outcome.md) §4。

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

## 5. 结果（2026-11-08）

**第二层根因**：`ENABLE-FRAME` 先把 `frame-state` 置成 `:enabled`，
`RUN-FRAME-TOP-LEVEL` 之后才绑定 process 槽；审计的 `wait-until` 只看
`:enabled`，于是在 NIL process 的窗口里把 `editor-call-on-frame` 走成
direct 分支——门禁全绿，但交接从未发生（也在生产启动窗口里留了同一个竞态）。
修法：`%frame-process-or-wait` 在 `:enabled` 后最多等 2 秒让 process 出现；
审计的等待条件同时要求 process 非 NIL。

**代码**

- `editor-tools.lisp`：`editor-call-on-frame` 改用
  `eikonal.clim.internals::frame-process` 与 `eikonal.clim.sys:current-process`；
  新增 `%frame-process-or-wait`；`editor-call-command-in-frame` 改骑
  `COM-EDITOR-BRIDGE-READ`（`:seconds 15`），命令/读/编辑共用同一个帧入口与
  忙判据。
- 删除：`COM-EDITOR-CALL-COMMAND` 命令、`PENDING-EDITOR-COMMAND` 结构、
  `FRAME-EDITOR-COMMAND` 槽（`gui.lisp`）、`WAIT-FOR-EDITOR-COMMAND`；
  `command-outcome.lisp` 的交接命令名单只剩 `com-editor-bridge-read`。
- 四个审计的 `close-frame`（document-surface / markdown-surface / edit-fuzz /
  image-animation-surface）改用同一 accessor，teardown 才真正等 frame 线程。

**证据**

- `check-command-contract` 142 → **147 项**，新增 5 项断言：frame 有独立线程、
  thunk 在 frame 线程执行、调用线程没有执行 thunk、返回值取回、命令在 frame
  线程执行且经过 `com-editor-bridge-read`。
- `check-restarts` 17 项 **连跑 5/5 绿**（每次独立进程，无
  `ADD-OUTPUT-RECORD` 断言）；`command-contract,command-outcome,restarts`
  三审计连跑 **3/3 CHECK-ALL-OK**。
- 2026-11-07 记录的 minibuffer updating-output 断言在本轮 8 次运行中没有复现；
  agent 路径失败本来就不弹迷你缓冲。若真实窗口再遇，按 §4 的约束查
  `mini:display-message` 的命令中途重绘，不要放宽断言。

**遗留**

- 真实窗口的 reads/edits/commands 人工验收（本窗口只做离屏 frame）。
- 全量 `--full`（2026-11-08 09:44–09:58）**126/127**：唯一红是 `chat-empty-reply`
  加载 `eikonal.chat.harness` 时 `core/tools/src/execution-pipeline.lisp` 正好被
  harness 窗口的拆文件重构移走（瞬时态）；10:00 单跑 **1/1 绿**（33 checks），
  eikonal 自身审计 126 项全绿。`--workspace` 未跑（harness 窗口在改）。
- `documentation/tasks/README.md` 的 W4 行已在本窗口改为 completed；W4 文件已于 2026-11-08 归档。

