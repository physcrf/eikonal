# LV1 — live 会话式连续写：一次授权 + 批量求值

> 状态：**completed**；2026-11-14 建立，同日 V0–V2 落地（会话授权、gate 顺序、关闭清理、
> `eval-batch`、`:approval :session`、撤销命令与状态栏 `live` 标签）。V3（`:buffer` 直读）
> 是可选增量，未做。
> **排序按 AI 收益**：live 写的价值在连续迭代，不在单次 form。逐 form 审批把
> 「改 → eval → 再改」切成一问一答，AI 的循环被打断；本任务把审批从「每次」降到
> 「每会话一次」，并把多 form 合成一次工具往返。
> 上位：[EP1](2026-11-EP1-eval-protocol.md)（eval 协议）、[RP1](2026-11-RP1-repl-image.md)（live/child/image）、
> [LM1](2026-11-LM1-lisp-mode.md)（buffer 的包与 defun 边界）。
> 相关：[chat.md](../chat.md) §5（动作空间与审批）、[status.md](../status.md) §3（缺口）。

## 0. 一句话

给 live 写一个**会话级授权**：首次批准时多一个「本会话内允许」，之后同类工具不再弹；
再加一个 `eval-batch` 工具，一次批准跑一组 form。部署闸、`runtime-dev` 档位、默认关闭
这三条都不变。

## 1. 现状（代码事实）

| 事实 | 依据 |
| :--- | :--- |
| live 写要过部署闸 `EIKONAL_AGENT_RUNTIME_WRITE=1` | [platform-write.lisp](../../code/gui/clim-esa/platform-write.lisp) 的 `platform-lisp-write-enabled-p` |
| 四个 live 工具（V1 起加 `eval-batch`）**无条件**返回 `:ask`，不看权限档 | [harness-platform-query.lisp](../../code/chat/harness/harness-platform-query.lisp) 的 `%editor-command-gate` |
| 审批面板只有「允许一次 / 拒绝」 | [harness-interaction.lisp](../../code/chat/harness/harness-interaction.lisp) 的 `approval-question` |
| 回答折成 harness 的封闭词表 `:allowed-once` / `:rejected` / `:cancelled` | 同文件 `approval-answer-outcome` |
| live eval 的结果把审批写成 `:approval :ask` | `platform-lisp-eval` → `eval-string`；日志字段见 `eval-result-plist` |
| `eval-batch` 已有 core API（按序求值、`:batch` 带逐 form 结果） | [eval.lisp](../../code/gui/clim-esa/eval.lisp) 的 `eval-batch` |
| `eval-batch` 没有暴露成 agent 工具 | `runtime-dev` 的工具表里没有它，见 [harness-mode.lisp](../../code/chat/harness/harness-mode.lisp) |
| 没有 grant 的存储、撤销或状态显示 | 全仓 grep 无 `live-grant` 一类入口 |

链条是：gate 返回 `:ask` → tools 层的 approval 服务派发 `approval/request` → eikonal 的
answerer 问界面 → 折回 `:allowed-once` → 执行。grant 最自然的落点是 \*\*gate 与 answerer
之间的 eikonal 侧\*\*，不动 harness 的封闭词表。

## 2. 目标 / 非目标

**目标：**

- 会话级授权：一次批准后，本会话的 `lisp-eval` / `lisp-compile` / `lisp-load-system` /
  `lisp-load-file` 不再逐次询问；**默认仍然关**，由人在审批面板显式选择。
- 批量入口：`eval-batch` 工具，一次批准、一组 form、逐 form 结构化结果。
- 授权可撤销、可看见；eval 日志能区分「本次人工批准」与「会话授权」。
- 授权按**会话**隔离：另一个对话、子代理、重启后的新 agent 都不继承。

**非目标：**

- 不改 harness 的 approval 词表，不给 approval 服务加新 outcome。
- 不做默认开启，不做「免审批」的部署档；`EIKONAL_AGENT_RUNTIME_WRITE` 仍是硬闸。
- 不给 `editor-call-command`（尤其 `revert-buffer`）发会话授权，它保持逐次问。
- 不改变 child 的定位：`run-test` / `run-audit` / 默认 `eval` 仍是 child，不审批。
- 不尝试热装 `defclass` / 命令表 / `eval-when`；`lisp-load-file` 的白名单不变，
  结构性改动仍然重启。

## 3. 设计

### 3.1 授权对象与生命周期

- 表放在 `eikonal.chat.harness`：`*live-write-grants*`，**键是 agent 对象**（`eq`），
  值是该 agent 是否已获会话授权。一把自己的锁，不复用 backend 锁（gate 手里没有 backend）。
- 为什么按 agent 而不是工作区：一个工作区一棵树，多个对话共享树；授权必须止于对话。
  为什么不是 session id：gate 从 `exec` 只能安全拿到 agent，反查 session 要走 backend；
  agent 本来就是「一次对话一个」，关闭时也正好清理。
- 一个授权覆盖这组 live 工具（V1 起含 `eval-batch`），不按工具细分：用户的意图是「连续写」，不是「只许 eval
  不许 load」。提示文案必须把范围写全。
- 创建：审批面板选「本会话内允许」。清除：`chat-backend-close` → `backend-dispose-agent`
  （会话关闭时按 agent 撤销）、显式撤销命令（V2）、树被回收/重启（进程没了自然没有）。**不设 TTL**：会话就是 TTL，避免「批了但过期了」
  这种第二类意外；空闲超时留到有真实需求再加。
- resume 之后是新 agent 对象，授权不继承；重连后第一次写会再问一次，这是有意的。

### 3.2 闸门顺序

`%editor-command-gate` 对这组 live 工具改成：

1. 不是 live 工具 → 原逻辑（`editor-call-command` 仍按命令元数据问）。
2. `platform-lisp-write-enabled-p` 为假 → `:deny`，理由写「部署闸未开」，**不问**。
   这同时修掉现在「先弹一次、再报 RUNTIME\_COMPILE\_REFUSED」的无效提问。
3. `live-write-granted-p`（`(getf exec :agent)`）为真 → `:allow`。
4. 否则 `:ask`，与今天一致。

### 3.3 审批面板的第三个选项

- `approval-question` 只在 `tool-name` 属于这组 live 工具时追加第三项
  「本会话内允许」，描述写明「本会话的 eval/compile/load 不再询问，关会话或重启失效」。
  其他审批（含 `revert-buffer`）仍然只有两项。
- `answer-approval-outcome` 保持返回 harness 的封闭词表：选第三项时先
  `grant-live-write`，再返回 `:allowed-once`。**harness 不知道 grant 的存在**，也就不需要
  改它的协议。
- 界面取消仍是 `:cancelled`，拒绝仍是 `:rejected`，语义不变。

### 3.4 批量入口

- 新工具 `eval-batch`（只进 `runtime-dev`）：
  - `forms`：字符串数组，`1..20` 条，超出拒绝；
  - `package`：可选，缺省 `CL-USER`；
  - `timeout`：单条 form 的上限，缺省沿用 core 的 15s；
  - 一次工具调用 → 一次审批（有 grant 则免）→ 逐 form 结果。
- 新平台查询 `:eval-batch`（worker 线程，不进 frame）：调 core 的 `eval-batch`，
  固定 `:source :tool`、`:caller :agent`、`:policy :live`、\`:check
  \#'platform-write-check-form`；返回 `(:status :batch (...) :image ...)\`。
- 结果给模型的部分要收窄：每条只留 `:form` / `:status` / `:printed` /
  `:condition` / `:restarts`，不要把每条的 `:image` 重复 20 遍。
- V0 按 core 的语义**全部执行**，不在第一条错误处停；停不停由模型看结果决定。
  真有需要再加 `stop-on-error`（那会改 core 的 `eval-batch`，不放进第一版）。
- `lisp-eval` 保留，单 form 的快捷方式；两者共用同一道 gate 与同一个 grant。

### 3.5 可观测

- grant 命中时，工具包装层把 `:approval :session` 传给平台查询；
  `platform-lisp-eval` 与新的 batch helper 接受 `&key (approval :ask)`，写进
  `eval-string` / `eval-batch` 的 `:approval`，最终落 eval log。
  **不允许**在 grant 命中时仍记 `:ask`——日志不能撒谎。
- grant 的创建与撤销用 `cordis:logger-info` 记一行（agent id / 范围 / 触发方式）。
- 状态栏（V2）显示一个 `live` 短标签，只在当前会话有 grant 时出现；与人侧的
  `rdev` 档位标签并列，不替代它。
- `lisp-generation` / `image-status` 不变：授权不等于「已验证」，generation 仍然只在
  compile/load 时增长。

### 3.6 明确不做

- 不把 grant 放进 harness 的 approval 服务，也不扩 `:allowed-once` 之外的值。
- 不对 `editor-call-command`、文件写、shell 发 grant。
- 不让子代理继承；action-space 的 deny 已经把 `lisp-*` 从子代理拿掉，grant 只是第二道。
- 不在 live 上做「跑测试」的捷径；测试仍走 child，避免污染 live 状态。

## 4. 阶段

### V0 — grant 管线（1 天量级）

- `*live-write-grants*` + `grant-live-write` / `live-write-granted-p` /
  `revoke-live-write`；gate 的新顺序；answerer 的第三选项；`chat-backend-close` 清理。
- 出口：同一会话第二次 `lisp-eval` 不再弹；另开一个会话仍然弹；部署闸关时直接拒绝、
  不弹；`revert-buffer` 仍然弹。

### V1 — `eval-batch` + 日志（1–2 天量级）

- `:eval-batch` 平台查询、`eval-batch` 工具、`runtime-dev` 工具表、approval 透传、
  eval log 的 `:approval :session`。
- 出口：10 条 form 一次批准跑完；逐条有 status/printed/condition；日志能看出是会话授权。

### V2 — 撤销与状态（半天量级）

- `M-x live-write-revoke`（清当前会话；没有会话上下文时清全部）与状态栏 `live` 标签。
- 出口：撤销后下一次写重新弹；标签随 grant 出现/消失。

### V3 — buffer 直读（可选，依赖 LM1 接线）

- `eval-batch` / `lisp-eval` 接受 `:buffer`（+ 可选 `:defun`），用
  `mode-defun-bounds` 取 form、`buffer-package` 取包；AI 不必把刚写的代码再粘贴一遍。
- 出口：编辑 → 「eval 这个 defun」一次往返，包正确；`run-test` 仍走盘上文件。

## 5. 文件所有权

| 文件 | 动作 |
| :--- | :--- |
| `code/chat/harness/harness-live-grant.lisp` | grant 表、工具集、gate 开合判断（新文件） |
| `code/chat/harness/harness-interaction.lisp` | 第三选项、回答折返、grant 创建 |
| `code/chat/harness/harness-platform-query.lisp` | gate 顺序、`:eval-batch` 分派 |
| `code/chat/harness/harness-tool-registration.lisp` | `eval-batch` 工具、approval 透传 |
| `code/chat/harness/harness-backend.lisp` | 会话关闭时按 agent 清 grant（`backend-dispose-agent`） |
| `code/chat/harness/harness-deployment.lisp` | `chat-backend-close` 走上面那条清理 |
| `code/chat/harness/harness-mode.lisp` | `runtime-dev` 工具表 |
| `code/gui/clim-esa/platform-write.lisp` | `&key approval`、batch helper |
| `code/gui/clim-esa/platform-command.lisp` | `:eval-batch` 分派 |
| `code/gui/clim-esa/eval-commands.lisp`（V2） | 撤销命令 |
| `dev/audits/check-approval-bridge.lisp` | grant 行为 |
| `dev/audits/check-agent-eval.lisp` | 工具表 / 指纹 / 日志 |
| `dev/audits/check-action-space.lisp` | 33 → 34 的档位表 |
| `dev/audits/check-eval-log.lisp` | `:approval :session` |
| `documentation/chat.md`、`status.md`、`tasks/README.md`、`README.md` | 口径与计数 |

**不碰**：`eikonal.harness` 的 approval 词表与 execution pipeline；`eval.lisp` 的
`eval-batch` 语义；`lisp-load-file` 的白名单；child 的默认策略。

## 6. 验收

- `check-approval-bridge`：第三项只在 live 工具出现；选它后同会话第二个 live 调用不再问；
  另一会话仍问；撤销后恢复询问；部署闸关时不弹、直接失败。
- `check-agent-eval`：`eval-batch` 在 `runtime-dev` 表里；工具指纹更新；
  `lisp-eval` 的日志在 grant 下是 `:approval :session`。
- `check-action-space`：`runtime-dev` 从 33 到 34；deny 集不误伤 `eval-batch`。
- `check-eval-log`：会话授权条目可读回。
- 手动：同一会话连续 20 条 form 只批准一次；另开对话重新批准；重启后全部失效。
- `make check` 全绿；`check-doc-facts` 不因工具计数变化而红（同步改 chat.md / status.md）。

## 7. 风险

- **授权面过大**：一次点击等于本会话任意代码执行。缓解：默认关、按会话、四工具限定、
  可见可撤销、部署闸仍在、日志留痕；提示文案必须写清「不再是单次」。
- **子代理泄漏**：grant 按 agent 对象查，子代理是另一个 agent；action-space 的 deny
  已经把 `lisp-*` 藏掉。测试要断言「父会话有 grant 时子代理仍看不到工具」。
- **resume 失忆**：续聊是新 agent，会重新问。可接受；不要为了省一次点击把 grant
  挂到 session id 上，那会跨 agent 泄漏。
- **卡死**：live 没有硬超时（EP1 的兜底是重启）；`eval-batch` 的 `timeout` 是单条上限，
  不保证能中断一个死循环。文档要写明「卡住就重启」。
- **日志失真**：如果 grant 命中却仍记 `:ask`，审计就失去意义；V1 的透传是硬要求。
- **结构性改动**：`defclass` / 命令表 / `eval-when` 仍拒；用户已接受重启，不要借 grant
  放松 `lisp-load-file` 的白名单。

## 8. 结果

### 2026-11-14 — V0 落地

- **新文件** `code/chat/harness/harness-live-grant.lisp`：`+live-write-tools+`（四个工具）、
  `+live-grant-label+`、按 agent 的 `*live-write-grants*` 与独立的锁；
  `live-write-tool-p` / `live-write-gate-open-p` / `live-write-granted-p` /
  `grant-live-write` / `revoke-live-write` / `revoke-all-live-writes`。
  表按 **agent 对象**（`eq`）存，不按工作区或会话 id：授权止于一条对话，续聊是新 agent。
- **asd**：在 `harness-mode` 之后、`harness-backend` 之前加 `harness-live-grant`，让
  backend 的清理能直接调它。
- **审批面板**（`harness-interaction.lisp`）：live 写工具多一个「本会话内允许」；选它先
  `grant-live-write`，再按 harness 的封闭词表返回 `:allowed-once`。`revert-buffer` 等其他
  审批仍然只有「允许一次 / 拒绝」。
- **gate**（`harness-platform-query.lisp`）：live 工具按「部署闸没开 → `:deny`（不再弹无用
  审批）；有 grant → `:allow`；否则 `:ask`」判。编辑器没加载时 `live-write-gate-open-p`
  按开算，真正的闸仍在工具自己身上。
- **清理**（`harness-backend.lisp`）：`backend-dispose-agent` 在摘掉 agent 时撤销 grant；
  `chat-backend-close` 委托给它，所以关会话即失效。
- **审计**：`check-approval-bridge` 从 20 项加到 **26 项**——三个选项、非 live 工具仍两项、
  grant 命中/外溢/撤销、gate 的 `:ask`/`:allow`、选第三项后记 grant。
- **行为变化**：部署闸关着时，live 写不再先弹一次「继续吗」再报错，而是直接
  `RUNTIME_COMPILE_REFUSED` 风格的拒绝。`check-agent-eval` / `check-action-space` /
  `check-platform-query` 已按新契约更新断言（后者另加「闸关着时是 `:deny`」一条）。

**验证（V0）**：`check-approval-bridge` 单独跑 26/0；\`./dev/check-all.sh --only
'approval-bridge,agent-eval,action-space,eval-protocol,eval-log,platform-query,platform-write'
--jobs 1` 退出 0。`check-style.py --tracked`（457 文件，0 问题）、`check-file-size.py\`、
`check-doc-links.py` 均绿。

### 2026-11-14 — V1 落地

- **`eval-batch` 工具**（`code/chat/harness/harness-eval-batch.lisp`，新文件；asd 里排在
  `harness-platform-query` 之后）：`forms` 1–20 个字符串、可选 `package` / `timeout`，
  一次审批跑一组；结果只留每条 `form/status/printed/condition/restarts`，不把
  `:image` 重复 20 遍。工具从 `harness-tool-registration` 拆出来，是因为后者已到
  **797 行**，加这个工具会越过 800 行预算——不是放宽 allowlist。
- **平台入口**：`:eval-batch` → `platform-lisp-eval-batch`；`%read-batch-form` 用
  `*read-eval* nil` 读，只允许一个 form（尾随空白可以），1–20 条之外直接拒绝；
  `eval-batch` 固定 `:source :tool` / `:caller :agent` / `:policy :live` /
  `:check #'platform-write-check-form`。
- **授权覆盖**：`+live-write-tools+` 加 `eval-batch`，所以「本会话内允许」对它同样生效；
  `live-write-approval-kind` 让工具把 `:session` / `:ask` 传给平台入口。
- **日志**：`*eval-approval*` 定义在 `eval.lisp`（在 `platform-write` 之前编译，必须是
  special，否则 `let` 只是词法绑定）；eval log 每条多一个 `:approval` 字段。
  `platform-lisp-eval` / `--batch` 绑定它，日志因此能区分「本次人工批准」与「会话授权」。
- **计数**：平台工具 33 → **34**，`runtime-dev` 的写/审计增量 8 → 9；chat.md /
  status.md / tasks README 同步。
- **审计**：`check-approval-bridge` 28 项（+日志 kind 两条）；`check-action-space`
  34、`check-eval-log` 10（新增 `:session` 条目断言）；`check-agent-eval` /
  `check-platform-query` 的 runtime-dev 表随 34 更新。顺手修了 `check-eval-log`
  的固定状态目录：它只删 `eval-log.sexp`、不删轮转出来的 `.1`，重复跑会把上一轮的
  backup 算进这一轮的 entry 数。

**验证（V1）**：\`./dev/check-all.sh --only 'approval-bridge,action-space,eval-log'
--jobs 1`与`--only 'platform-write,eval-protocol,agent-eval' --jobs 1\` 均退出 0；
`check-eval-log` 单独跑 10/0；`check-style.py --tracked` 458 文件 0 问题；
`check-file-size` 287 文件 / 7 条 allowlist；`check-doc-links` / `check-doc-facts` /
`check-retired-terms` 绿。

### 2026-11-14 — V2 落地

- **撤销命令**：`M-x live-write-revoke`（`global-table`，`:safety :write`、
  `:approval :never`、`:agent-callable :no`）。聊天后端是可选的（`EIKONAL_CHAT=0` 时
  不在），所以命令按名字找 `REVOKE-ALL-LIVE-WRITES`，不让 editor 硬依赖 harness。
  一次撤销所有会话的 grant；下一次 eval/compile/load 重新询问。
- **状态栏**：`chat-backend-status` 增加 `:live-write`（读 grant 表，不装树），
  `ai-status-data` 透传，顶栏在动作空间标签旁画一个 `live`。它不替代 `rdev`：一个是
  动作空间档，一个是审批状态；撤销后 0.25s 刷新即消失。
- **审计**：`check-approval-bridge` 加 `revoke-all` 清多会话一条；`check-command-layer`
  断言命令是用户命令、agent 不可调用、按 M-x 名字找得到；`check-platform-write` 加
  `eval-batch` 的逐条结果、21 条拒绝、一条塞两个 form 拒绝（31 项）。
- **子代理隔离**：grant 按 agent 对象存，`check-approval-bridge` 有「不外溢」断言；
  工具可见性仍由 `check-action-space` 的子代理用例守着。

**验证（V2）**：\`./dev/check-all.sh --only
'approval-bridge,command-layer,ai-status-bar,chat-status' --jobs 1\` 退出 0；
`check-platform-write` 单独跑 31/0；静态检查同 V1。

**遗留**：V3（`:buffer` / `:defun` 直读，接 LM1 的包与 defun 边界）是可选增量，未做。
效果判据之外的已知边界：live 没有硬超时，卡住仍要重启；`lisp-load-file` 的白名单不变。
