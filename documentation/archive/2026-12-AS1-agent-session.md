# AS1 · agent session + transcript：镜像内 agent 的持续会话与可读记录

> 状态：**completed**（2026-12-01；结果见 §7，已归档）。
> 来源：讨论「AI 在 eikonal 里应该常驻一个 REPL」。
> 结论：**不做完整 REPL**。做 **per-agent eval session**（package/history/reset）+
> **只读 transcript**。REPL 的壳（prompt、阻塞读、交互 debugger）对人方便，对 agent
> 是过度设计；session 与 transcript 才是它缺的里子。
> 任务窗口规则见 [README.md](README.md)；能力事实以 [../status.md](../status.md) 为准。
> **本窗口不新增日常门禁**；验证走 `make test` + 一个手动探针。
>
> 拥有文件（开工时）：本文、`code/gui/clim-esa/eval-agent.lisp`、
> `code/gui/clim-esa/eval.lisp`、`code/gui/clim-esa/platform-write.lisp`、
> `code/gui/clim-esa/platform-command.lisp`、`code/gui/clim-esa/eval-repl.lisp`
> （只读 transcript 视图，如复用）、`code/chat/harness/harness-tool-registration-*.lisp`、
> `code/chat/harness/harness-mode.lisp`、`code/chat/harness/harness-editor-tools.lisp`
> （只加 session id 透传）、`code/chat/persona.lisp`（只加一条规则）、
> `dev/probes/check-agent-session.lisp`、`documentation/chat.md`、
> `documentation/status.md`（工具数与能力矩阵）、`AGENTS.md`（开发环路一句）、
> `documentation/README.md`、`documentation/tasks/README.md`。

## 0. 一句话

给镜像内 agent 一个**按对话隔离的 eval 会话**（记住 package、记录历史、可 reset），
再加一份**人和 agent 都能读的 transcript**；不实现 REPL 的交互外壳，也不起第二个进程。

## 1. 现状与缺口

### 1.1 已经有的

- 同进程：chat agent 与编辑器在同一个 SBCL image；工具走 `platform-query`。
- `lisp-eval` / `eval-batch`；`runtime-dev` 下免逐次审批
  （`harness-live-grant.lisp`）。
- `eval-session`：name / package / history（最多 50 条），socket 的
  `dev/repl.sh --session` 在用（`eval-agent.lisp`、`eval-socket.lisp`）。
- `*Lisp REPL*`：人的 buffer（打开 / 求值 / 历史 / 清空），命令全部
  `:agent-callable :no`。
- `eval-log`：全局 append-only 记录，可读、可轮转；所有来源混在一起。
- `lisp-state` / `lisp-debug-report` / `lisp-*` 只读查询。

### 1.2 缺口

- `lisp-eval` 每次 `eval-string` 都临时绑定 package；`(in-package ...)` 不跨调用保留，
  下一次 eval 又回到线程默认包。
- `eval-batch` 也不把前一个 form 的 package 传给后一个；`(in-package :foo)` 后接
  `(defun ...)` 会在原包读，和人的 REPL 行为不一致。
- 没有 per-agent / per-chat-session 的 package + history；`eval-session` 只服务 socket。
- 没有 per-session transcript；全局 `eval-log` 回答不了「这次会话做了什么」。
- 没有 reset 边界；scratch 状态和包状态会跨任务泄漏。定义是 image 全局的，详见 §3.5。
- 相关 bug：`:lisp-state` 没在 `+platform-frame-local-ops+` 里，agent 在回合线程调用
  读不到 frame/document/buffer 状态（见 §3.7）。

### 1.3 为什么不做完整 REPL

完整 REPL 的昂贵部分不是求值，是生命周期：谁持有线程、阻塞在 `read` 上怎么办、
多个 agent 怎么隔离、debugger 卡住谁、内存怎么回收、坏了怎么回滚。eikonal 的模型是
「同一个 attached image + 函数调用」，完整 REPL 会把问题从函数调用退化成进程/协议/
调度问题；agent 的 eval 现在还是非交互的（`*eval-debugger-p*` 对 agent 关），失败立即
返回。交互式 debugger 对 agent 的收益不值这个复杂度。

## 2. 非目标

- **不**做交互式 REPL 循环、prompt、阻塞读、交互式 debugger。
- **不**起独立 REPL 进程、不连目标 image、不做 MCP / 外部协议。
- **不**承诺跨进程重启保留 session（v1 只在内存；`eval-log` 的记录另算）。
- **不**在 reset 时清全局定义 / 已加载系统 / 用户全局变量。
- **不**在本窗口补全 MOP 反射或任意对象 inspect（另立任务）。
- **不**改 `EIKONAL_AGENT_RUNTIME_WRITE` 或审批默认值。

## 3. 设计

### 3.1 分层与所有权

- **`eikonal.editor.base`**：session 存储 + transcript 记录 + `eval-result` 的 package
  字段。不依赖 harness/chat 类型。
- **`platform-query`**：新增 `:lisp-session`、`:lisp-transcript`、
  `:lisp-session-reset` 三个 op。
- **`eikonal.chat.harness`**：只做工具注册、动作空间、把 `chat-session-id` 透传成
  `:session-id`；不把 session 逻辑放进 harness core。

### 3.2 session 模型

- 复用 `eval-session`，增加 `transcript` 槽；v1 只持久 package，不持久 readtable
  （readtable 变异少见，留开放问题）。
- key：`chat:<chat-session-id>`；直接调用者（无 chat session）用 `default`，
  与 socket 的 `default` 共享，但 socket 的既有行为不变。
- 默认 package：v1 固定 `CL-USER`；开放问题：是否用当前编辑页的 package 作为初始值
  （需要 frame 线程的 `buffer-package`，会引入一次桥查询）。
- **package 捕获**：`eval-result` 增加 `package` 槽，`%eval-form-now` 在成功/失败
  返回前记录 `(package-name *package*)`；`eval-result-plist` 暴露 `:package`。
  session 层用这个值更新 package，而不是靠解析 `(in-package ...)`。
- **`eval-batch`**：逐 form 把上一个结果的 package 作为下一个 form 的 package；
  batch 结束时用最后一个 form 的结果更新 session。
- **锁**：每个 session 一把锁；同一 session 的 eval 串行，transcript 追加也走它。
- **生命周期**：session 按 `:session-id` 懒创建；设上限（例如 64 个）并按最后使用
  时间淘汰；chat 会话关闭时尽量显式清，清不到就靠上限兜底。

### 3.3 transcript

- 每条：`:time` `:form` `:status` `:package` `:printed` `:output` `:condition`
  `:duration-ms` `:approval`；字符串按 `eval-log` 的规则截断（约 1000 字符）。
- 上限 200 条，环形/截断；`reset` 时追加一条 `:reset` 标记，默认**保留**已有记录
  （记录是审计，不是可变状态）。
- `:lisp-transcript` 查询返回最新 N 条（默认 20，可 `:limit` / `:offset`），
  不返回整份 eval-log。
- 人侧：`M-x lisp-transcript` 打开只读 `*Lisp Transcript*` buffer；格式复用
  `eval-repl.lisp` 的 `lisp-repl-result-text` 风格；agent 侧工具只读文本，不写 buffer。
- 可选：`eval-log` 的 entry 加 `:session`（动态 `*eval-session-id*`），便于事后按
  会话过滤；不改现有 entry 的读者。

### 3.4 工具面与动作空间

| 工具 | 分区 | 作用 |
|---|---|---|
| `lisp-session` | `runtime-read` | 当前 session 的 id/package/history 条数/是否可 reset |
| `lisp-transcript` | `runtime-read` | 当前 session 的最近 N 条 eval 记录 |
| `lisp-session-reset` | `runtime-dev` | 清 package/history；默认保留 transcript |

- `runtime-read` 32 → 34，`runtime-dev` 46 → **49**（原文写 48，漏算了
  `lisp-session-reset`；落地按实际注册名核对：46 + 2 个只读 + 1 个 dev = 49）；
  `harness-mode.lisp` 的注释与
  `documentation/chat.md` 的工具数一起改。
- `lisp-eval` / `eval-batch` 的 schema 不变；session 由工具层自动带上，不让模型传
  session id。
- `lisp-transcript` 结果有上限，超限提示用 `:offset` 或先 reset；不自动 spill 整份。

### 3.5 reset 语义

`lisp-session-reset` 清：

- package → 默认 `CL-USER`；
- history / transcript 的“当前游标”（默认保留记录，追加 reset 标记）；
- session 的 scratch 变量**不保证**清（它们可能是用户/agent 用 `defparameter` 建的
  全局对象）。

明确写入文档：reset 不是 image 回滚；定义、已加载系统、全局变量都还在，要干净 image
就重启。这样避免“reset 后以为回到初始状态”的误解。

### 3.6 提示词

- lisp-master persona 加一条（英文，与现有人设同语言）：
  “When the answer depends on live image state (definitions, classes, methods,
  buffer/document), query it with the `lisp-*` tools or `lisp-eval` before guessing.
  Use eval to test; do not mutate the document through eval.”
- `AGENTS.md` 开发环路加一句：agent 的 `lisp-eval` 默认走当前对话的 session，
  `(in-package ...)` 会保留到下一次调用；reset 用 `lisp-session-reset`。
- 不改 `persona.lisp` 的身份首行，不加新身份。

### 3.7 相关修复：`lisp-state` 的 frame-local 接线

`:lisp-state` 读 `*application-frame*` / `current-window`，但不在
`+platform-frame-local-ops+` 里；聊天回合在后台线程，`platform-query` 也没把 `frame`
传下去。按代码读，agent 调它大概率全是 NIL。

修法：把 `:lisp-state` 加进 `+platform-frame-local-ops+`，分派时
`(platform-lisp-state frame)`；单独提交，并在探针里断言 document/buffer/view 至少
有一项非 NIL。

## 4. 工作包与顺序

| 包 | 内容 | 估算 |
|---|---|---|
| AS1.0 | 修 `lisp-state` 的 frame-local 接线（单独提交） | 0.5 天 |
| AS1.1 | `eval-result` 的 package 捕获 + `eval-batch` 逐 form 传递 | 0.5–1 天 |
| AS1.2 | session 存储（key/锁/上限）+ `lisp-session` / `lisp-session-reset` | 1 天 |
| AS1.3 | transcript 记录 + `lisp-transcript` 工具 + `M-x lisp-transcript` 只读 buffer | 1–2 天 |
| AS1.4 | 动作空间、工具数、`chat.md` / `status.md` / persona / `AGENTS.md` | 0.5 天 |
| AS1.5 | `dev/probes/check-agent-session.lisp` + 实机证据 | 0.5 天 |

顺序理由：先修状态查询，再让 package 可捕获，再做 session，最后做 transcript 和
文档；每一步都能独立验证。

## 5. 出口判据

- `make test` 全绿（记录实际数字）；改 UI 跑 `make smoke` 5/5。
- 探针 `dev/probes/check-agent-session.lisp`（手动，不进 `make test`）覆盖：
  1. 同一 session 里 `(in-package :eikonal.editor.base)` 后，下一次 eval 不传
     `:package` 也在该包；
  2. 另一个 session 仍在 `CL-USER`；
  3. `eval-batch` 里 `in-package` 后的定义在目标包；
  4. `lisp-session-reset` 后回到 `CL-USER`，transcript 仍有 reset 标记；
  5. transcript 的 form/status/package 与 eval-log 一致；
  6. `lisp-state` 在 agent 路径下能读到 document/buffer/view。
- 实机：在一个 chat 会话里让 agent 连续 eval，确认 package 保留、transcript 可读、
  另一个对话不串。
- `EIKONAL_CHAT_MODE=editor-act` 下新工具不可见；`--no-dev` 行为不变。
- 结果写进本文 §7：改了哪些文件、跑了哪些命令、数字、遗留。

## 6. 风险与开放问题

- **package 捕获的边界**：form 在 `(in-package ...)` 之后报错，package 是否已变；
  `(setf *package* ...)`、`load` 改变包的情况要测。失败时也要记录当前包。
- **session 泄漏**：上限 + 最后使用时间淘汰；chat 关闭时显式清更好，但桥可能已拆，
  不能依赖它。
- **transcript 的敏感信息**：form/output 可能带路径、环境变量；只落本地、权限 0600，
  按 `eval-log` 的先例。
- **并发**：同一 session 串行；不同 session 可并行；锁粒度不要变成全局锁。
- **复用 `eval-session`**：socket 的 `default` 行为不能变；agent 用 `chat:<id>` 前缀
  隔离。若 socket 与 agent 共用一个名字，必须显式区分。
- **reset 的语义**：定义/全局变量清不掉；文档要写清，避免“reset = 回滚”的误解。
- **readtable / `*default-pathname-defaults*`**：v1 不持久；如果实际任务需要，另开
  小项，不要顺手扩。
- **工具数已漂移**：`status.md` 写 31/45，`harness-mode.lisp` 现在是 32/46（PJ1 加了
  `lisp-project`）；落地时先按实际注册名核对，再一起校正三处数字。
- **`lisp-state` 修复可能暴露别的 frame-local op**：顺手审计
  `+platform-frame-local-ops+`，只修同类，不扩面。

## 7. 结果

**完成（2026-12-01）。AS1.0–AS1.5 全部落地；出口判据见 §5，16/16 探针通过。**

### 7.1 改了哪些文件

- `code/gui/clim-esa/eval.lisp`：session 模型从 `eval-agent.lisp` 移到这里（
  `platform-write.lisp` 在 `eval-agent.lisp` 之前编译，session helper 不能晚定义）。
  `eval-result` 增 `package` 槽；`%eval-form-now` 用 `unwind-protect` 在成功、失败、
  非局部退出时都记录 form 留下的 `*package*`；`eval-batch` 逐 form 传递 package。
  新增 `eval-session-eval-string` / `eval-session-eval-batch`（批量**逐 form 读取**，
  `in-package` 才真的作用到下一 form 的 read）/ `eval-session-transcript-summary` /
  `eval-session-reset`。session 上限 64（按最后使用时间淘汰）、transcript 上限 200、
  每个 session 一把**递归**锁（嵌套 eval 不自杀），表锁只保护哈希表。
- `code/gui/clim-esa/eval-agent.lisp`：移走 session 段，其余不动。
- `code/gui/clim-esa/platform-write.lisp`：`%platform-lisp-eval` /
  `platform-lisp-eval-batch` 带 `:session-id` 走 session；`%read-batch-form` 移到
  `eval.lisp`（批量必须按演化中的包逐个读）。
- `code/gui/clim-esa/platform-command.lisp`：`platform-query` 新增 `:lisp-session` /
  `:lisp-transcript` / `:lisp-session-reset`；AS1.0 的 `:lisp-state` 也在本文件。
- `code/gui/clim-esa/platform-runtime.lisp`：AS1.0，`platform-lisp-state` 按传入的
  frame 取 pane/session/document/buffer/view，不再依赖 `*APPLICATION-FRAME*` /
  `current-window`（无 frame 的人类命令仍有动态变量回落）。
- `code/gui/clim-esa/eval-log.lisp`：entry 增 `:session` / `:package`；截断函数改名
  `%eval-shorten-text` 并与 transcript 共用。
- `code/gui/clim-esa/eval-child.lisp`：child 响应的 `:package` 带回父 image（1 行）。
- `code/gui/clim-esa/eval-repl.lisp`：`M-x lisp-transcript` 打开只读
  `*Lisp Transcript*` buffer，按当前对话取 session。
- `code/chat/harness/harness-editor-tools.lisp`：`%editor-session-key` 生成
  `chat:<chat-session-id>`；eval 层不认识 chat 类型。
- `code/chat/harness/harness-platform-query.lisp`：只有 session 类 op 附加
  `:session-id`，其余查询形状不变。
- `code/chat/harness/harness-tool-registration-platform.lisp`：`lisp-session` /
  `lisp-transcript`（runtime-read）与 `lisp-session-reset`（runtime-dev）。
- `code/chat/harness/harness-mode.lisp`：四档 11 / 15 / **34** / **49**。
- `code/chat/persona.lisp`：lisp-master 加一条「先查活 image 再猜」。
- `AGENTS.md`：开发环路补 session/reset 语义。
- `documentation/chat.md` / `documentation/status.md`：工具数（34/49）与 session 语义。
- `dev/probes/check-agent-session.lisp`：新增手动探针（不进 `make test`）。
- `documentation/tasks/README.md` / `documentation/README.md` /
  `documentation/archive/README.md`：归档 AS1。

### 7.2 跑过的命令与数字

- `make test`：**TEST-OK**，失败 0。document 28/28、typesetting 197/197；4 条核心检查
  380 条（document 238 + transaction 63 + paths 44 + api 35）。注：`status.md` 之前写的
  185/377 是旧数，本次按实际输出记录。
- `make smoke`：**SMOKE-OK**，5/5（离屏开/编辑/撤销/存盘）。
- `EIKONAL_RUN=0 ./run.sh`：**BUILD-OK**，`CHAT-BACKEND-LOADED: harness (STANDARD)`；
  最后一次（热缓存）`BUILD-WARNINGS: 0 own compile`；更早一次全量重编译 8 条，
  逐条核对**没有**本窗口改的文件（只在 harness-goal / live-stream / status /
  tool-registration-edit）。
- `make docs`：文档链接、退役术语、项目索引（48 系统 / 414 文件）、系统图（34）全过。
- `dev/probes/check-agent-session.lisp`：**16/16，AGENT-SESSION-OK**——package 跨调用
  保留、第二个 session 不串、batch 内 `in-package` 后的 defun 落在
  `EIKONAL.EDITOR.BASE`、reset 回 CL-USER 且 transcript 有 `:reset` 标记、
  transcript 的 form/status/package 与 eval-log 一致、bridge 下 `lisp-state` 读到
  document/buffer/view。
- harness 侧核对（`asdf:load-system "eikonal.chat.harness"` 后直接调
  `%editor-tool-group-4` 与 `action-space-allowed-tools`）：group 4 = **11** 个工具，
  `lisp-session` / `lisp-transcript` / `lisp-session-reset` 都在；runtime-read
  **34**、runtime-dev **49**。这次核对还抓到一个结构错误——两个渲染 helper 的
  `defun` 最初写进了 `%editor-tool-group-4` 的 `(list ...)` 体，DEFUN 的返回值
  （符号）会变成组里的元素；已把 helper 移到 group 函数之前，复测 11/34/49。
- 已单独提交 AS1.0（`d994d724 fix(gui): lisp-state reads frame-derived state on the
  agent path`），其余作为一个 AS1 提交。

### 7.3 遗留与边界

- **工具数**：设计 §3.4 原估 runtime-dev 48，实际 49（46 + 3）。已按实际注册名校正
  `harness-mode.lisp`、`chat.md`、`status.md`；`status.md` 原来写的 31/45 一并修正。
- **human batch 的读包**：`eval-batch` 接收**已读**的 forms，`in-package` 只能改变求值
  包，不能改变符号已 intern 的包；字符串批量路径（agent）已逐 form 读。人类 region
  batch 的语义保持原样，不在本窗口扩。
- **socket 与 agent 的 `default`**：无 chat session 的直接调用者与 socket 的
  `default` 共享 session；socket 的求值路径本身未改，`note-eval-session` 仍在事后记录。
  socket 求值没有绑定 `*eval-session-id*`，因此它的 eval-log `:session` 为 NIL
  （transcript 仍按请求的 session 记录）。
- **reset 不是回滚**：定义、已加载系统、全局变量都不清，文档与工具描述都写明了。
  readtable / `*default-pathname-defaults*` v1 不持久（§6 开放问题，未扩）。
- **session 生命周期**：64 个上限 + LRU 淘汰；chat 关闭时没有显式清理（桥可能已拆），
  靠上限兜底。
- **并发**：`_eikonal-fasl` 与隔壁 `eikonal.harness` 会话共用；构建期间对方在改
  native/compat，本窗口用 `make test`/`make smoke`/探针和最后的 BUILD-OK 复核，未改
  对方文件。
- **实机 chat 回合未跑**：`editor-act` 下新工具不可见由 allow-list 结构保证（三个
  工具只加在 runtime-read / runtime-dev 列表，`+action-space-editor-act-extra-tools+`
  未动），`--no-dev` 行为未改；但“在真实模型对话里连续 eval”这条需要模型凭据/网络，
  本机没有跑，用探针里两条 `chat:` session + 编辑器桥路径代替。给人验收时按 §5
  最后一条在活窗口里试。

