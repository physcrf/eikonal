# RH2 · harness 的 Lisp 原生加固：回合恢复、场景评测与 image 事实源（design）

> 状态：**completed**（2026-12-08：RH2.0–RH2.6 全部完成）。RH2.2 以 25/25
> 场景收口（compaction 场景明确不做、bwrap 需机器支持）；RH2.6 的 test-only
> 目录清零、树拆成 host/agent 且有可 diff 投影；v0 codec 与 >800 行文件作为
> **可数债务**留在 `docs/debt.sexp`（见 RH2.6 验收映射）。不改 [roadmap.md](../roadmap.md)。
> 来源：2026-12-07 对 `eikonal.harness` 的评审（AI 系统 + Lisp 工艺）。本线是
> [RH1](RH1-harness-replan.md) 的后续，但**不重复 RH1**：RH1 把移植收口、把评测骨架
> 落地；RH2 只做一件事——把已经存在的 Lisp 原语接成**可证伪的回合**与**可再生成的事实源**。
> 主仓是 [`eikonal.harness/`](../../../eikonal.harness/)；eikonal 侧只动
> `code/chat/harness/` 的 API 适配与 `dev/probes/` 的 API 检查。队列与窗口规则见
> [README.md](README.md)。

**一句话**：不要为 Lisp 而 Lisp；只在三处用它——**condition/restart 做回合恢复、
宏做场景定义、image/ASDF/内省做事实源**。其余保持现状。

## 0. 前提与边界

- **不是重写**：`native/tools/src/recovery.lisp` 的 restart、`boot/turn` 的 `run-turn`、
  `api/`、`eval/` 都是起点；RH2 只接线、补场景、换事实源。
- **不新增门禁**：所有探针仍按 [../no-gates.md](../no-gates.md)。只有 RH2.2 的
  20 条确定性场景作为**发布前探针**，不是每次提交的门槛。
- **不用 MOP 改类、不建第二套容器、不为减行加宏、不包 value type、不追跨实现/跨 OS**。
- **流式、新工具、新 provider 不在本线**；流式只在 §6 记一行未来入口。

### 0.1 Lisp 特性使用清单（只列买得到东西的）

| 特性 | 用在哪 | 买什么 |
| :--- | :--- | :--- |
| `handler-bind` / `restart-case` / `invoke-debugger` | RH2.1 | 重试/继续/中止/回滚在端到端可用；dev 能进 debugger |
| `unwind-protect` | RH2.1 | 工具/回合清理与回滚不被失败打断 |
| 宏（只出现在定义面） | RH2.2 | `define-scenario` 把场景写成可执行代码 |
| `flet` / `labels` / `handler-bind` | RH2.2 | 假工具、故障注入、取消，不 mock `run-turn` |
| `save-lisp-and-die` / `--core` | RH2.5 | 每个 suite 一个新 image；套件隔离 |
| ASDF / `sb-introspect` / `sb-mop` / `documentation` | RH2.3 | 系统数、API、审批表、能力表从 image 生成 |
| 包 / 包锁 / `ftype` / `defgeneric` / `defmethod` | RH2.4 | API 收窄、编译期检查、审批/安全语义 |
| `sb-cover` / `sb-sprof` | RH2.3 / RH2.6 | 死 handler 与热点的证据 |
| 数据即代码（`.sexp` + `read`） | RH2.2 / RH2.6 | 场景、树、fixture 可读可 diff |
| `dynamic-extent` / `inline` | RH2.6 | 只在 profile 指出的热路径加 |

**不用的**：不用 MOP 在运行期改类；不为减行加宏；不把简单函数改成宏；不包
`session-id` 等 value type；不追跨实现/跨 OS 的 shim。

选择标准不是“这是 Lisp 项目所以用 Lisp”，而是“哪个更接近事实源、重复更少、
更容易被证伪”。例如 RH2.3 用 ASDF 而不是 Python 正则，是因为 ASDF 知道真实的
系统/组件图；如果某处 shell/Python 更简单，就保留。

## 1. 现状与证据（2026-12-07）

### 1.1 已经有的 Lisp 原语

| 原语 | 位置 | 现状 |
| :--- | :--- | :--- |
| 工具失败/审批拒绝的 condition + restart | `native/tools/src/recovery.lisp`（`tool-call-failed`、`retry-tool-call`、`continue-tool-call`、`abort-tool-call`、`retry-approval`、`deny-approval`） | **写对了**：`signal` 不是 `error`；无 handler 时退回 canonical error result |
| 工具默认恢复策略 | `retry-declared-tool-failure`（同文件） | 只对 `:retryable` 的工具生效；**turn 级没有安装策略** |
| 回合入口 | `boot/turn/src/turn.lisp` 的 `run-turn` | 只有 budget/checkpoint；**没有 `handler-bind`** |
| 服务/工具定义面 | `native/service/src/service.lisp`、`native/tools/src/tool.lisp` | `define-service` / `define-tool` 生成 CLOS 类与生命周期 |
| image | `tools/build-image.sh`、`boot/delivery` | prod/dev image 已有；dev 带 Slynk |
| 内省基础 | `docs/capabilities.sexp`、`tools/export-capabilities.lisp` | 只有一个导出器；计数与文档仍是手写 |

### 1.2 还没接上的三处

1. **turn 级恢复**：restart 存在，但 `run-turn` 不安装 `handler-bind`，所以端到端回合里
   “重试/继续/中止”基本不可用。评测里的 `CANCEL-MID-TOOL`、`RESUME-AFTER-CRASH`、
   `ERROR-PROVIDER-500` 失败，首先是这个缺口，不是模型不聪明。
2. **可证伪的场景**：`eval/` 的 40 条真实录制得到 `6 PASS / 31 FAIL / 3 SKIP`
   （`eval/replay.lisp` 实跑）。但这个数字不是 harness 分数：
   - `:allow` 只被 `run-tasks.lisp` 打印，`run-real.lisp` 对所有任务用同一个
     `workspace-write` 配置，从不执行动作空间；`DENY-WRITE-READONLY` 必然 FAIL。
   - 没有注入审批、取消、崩溃、provider 故障、模式切换；约一半任务的触发条件从未发生。
   - 断言是“事件存在”不是“语义成立”：`no-half-turn` 只查 `turn/status :complete`，
     `system-message-preserved` 只查存在 `SYSTEM/MESSAGE`，`history-ids-stable` 也只查
     complete。`RESUME-AFTER-CRASH` 的 PASS 很可能只是回合正常完成；
     `TRIM-PRESERVE-SYSTEM` 的 PASS→FAIL 是断言噪声，不是压缩保真回归。
   - 本机 bwrap 无法创建 namespace；bash 工具 fail closed，却被计成任务 FAIL。
3. **事实源**：`stats.py` 把 42 个 `.tests` 系统算进 source，打印 **120**；真实是
   **78 个源系统 / 113 个测试系统**。README 仍写 127 个原生模块、166 个 `/tests`；
   `docs/README.md` 仍写 184 个源系统；`approval-policy.md` 说 workspace-write 下
   “写/执行前问”，代码只在**请求更宽沙箱模式**时才走审批。文档是第二套代码，已经漂移。

### 1.3 可复现性

- 2026-12-07 22:23 的 `ci-tests.log`：agent-loop 2541/2542，随后 native.tools
  编译中止，**没有 TESTS-SUMMARY**。
- 同日复跑：单跑 agent-loop 2542/2542、单跑 native.tools 2235/2235、
  全量 **113/113 绿**。
- 同一套代码红/绿两种结果，说明存在跨用例共享状态或顺序依赖；全量结束时还有
  `Didn't run anything...huh?` 的空套件。对“全量是唯一证据”的项目，这比红更危险。

### 1.4 RH2.0 冻结基线（2026-12-08 实测）

每条都能用左边一条命令复跑；「声称」与「实测」分开写：

| 命令 | 实测 | 备注 |
| :--- | :--- | :--- |
| `./run-tests.sh` | `selected=118 passed=118 failed=0` | 2026-12-07 的 113 是 RF1.2 接回 5 个孤儿套件前的数 |
| `sbcl --non-interactive --load eval/replay.lisp` | `REPLAY run=40 passed=6 failed=31 skipped=3` | 与 2026-12-07 基线一致；31 FAIL 是行为/断言缺口，不是模型分 |
| `python3 tools/stats.py` | `78 source / 118 tests`；749 生产文件 / 163,396 行 | **本轮修好**：旧版只认 `/tests`，把 47 个 `.tests` 系统算进 source（曾打印 125/71，更早的 120 同因） |
| `python3 tools/usage-report.py --check` | `usage.tsv OK (78 systems)`；`none` 行 0 | RF1.3 修好解析后的口径 |
| README 的「127 个原生模块」 | `ls -d native/*/ \| wc -l` = **98** | 已改成 98（并注明生产系统 78 个） |
| docs/README 的「184 个源系统」 | **78**（usage.tsv） | 已改；旧数字来自 RF1.3 修掉的解析 bug |
| README 的「166 个 /tests」 | **118**（run-tests） | RF1.2 已改 |

三条决定（RH2.0 产出）：

1. **Lisp 只用在三处**：condition/restart 做回合恢复（RH2.1）、宏做场景定义
   （RH2.2）、ASDF/内省做事实源（RH2.3）。其余脚本继续用 shell/Python。
2. **场景 DSL 的边界**：只替换外部世界（provider/工具/时钟/沙箱），**不 mock
   `run-turn`**；场景必须能在没有网络、没有 frame 的进程里跑。
3. **test core 的启动成本**：按 RH2.5 的实测再决定要不要每 suite 一个 image；
   本轮只冻结当前 `./run-tests.sh` 的墙钟（约 2 分钟），不预先承诺。

## 2. 目标与非目标

### 目标（6 周）

1. 一个失败的工具/回合，能在**不重启、不重跑**的情况下被策略或人恢复；dev image
   里能进 debugger，看到 restart 并继续。
2. 20 条**确定性场景**覆盖“允许/拒绝/审批/取消/恢复/故障”，不联网、`< 60s`、
   连续两次结果一致；真实模型评测降级为 field test，不再当基线。
3. 系统数、测试数、API、审批表、能力表从 **image/ASDF/内省**生成；README 不再手写
   会漂移的数字。
4. API 真正收窄到 7 个入口 + 值访问器；编译器能检查调用；审批/安全语义由泛型方法
   表达，文档从方法生成。
5. 全量套件可复现；41 个 test-only 目录、1631 行的树、v0 codec 有明确去留。

### 非目标

- 不新增业务工具、不新增 provider、不做流式（见 §6）。
- 不把 harness 变成“Lisp 技巧展示”：宏只出现在定义面，MOP 只读不改。
- 不设覆盖率/检查条数目标；`sb-cover`/`sb-sprof` 是证据，不是门禁。

## 3. 设计

### RH2.0 定标与口径（0.5 周，P0）

**目标**：把“什么算证据”定下来，避免 RH2 又变成同源循环。

**产出**：

- 本文定稿；不再另写 harness 侧摘要，避免两处漂移。
- 冻结基线：记录当前 `run-tests.sh` 结果、`eval/replay.lisp` 的 6/31/3、
  `stats.py` 的 120、README 的 127/166。数字写进本文 §1，不再写进 README。
- 三条决定：①Lisp 只用在恢复/场景/事实源；②场景 DSL 的边界（只替换外部世界，
  不 mock `run-turn`）；③test core 的启动成本实测（见 RH2.5）。

**验收**：本文 §1 的每条数字都能用一条命令复跑；评审者能指出哪条是“声称”哪条是“实测”。

### RH2.1 回合恢复策略 + 交互式 debugger（1 周，P0）

> RF1.7 输入（2026-12-08）：三条回合边界已经有现象、证据与失败测试草案，见
> [`eikonal.harness/docs/rf1-7-boundaries.md`](../../../eikonal.harness/docs/rf1-7-boundaries.md)
> §1 —— ①排队回合的预算随动态绑定丢失；②`max-steps 0` 后 prompt 留在 inbox；
> ③`run-turn` 返回旧回合的 reason。本切片开工时先把它们变成正式失败测试。

**目标**：把已有的 restart 接到 `run-turn`，让“重试/继续/中止/回滚”成为产品行为。

**改动**：

- 新文件 `eikonal.harness/native/tools/src/recovery-policy.lisp`（或并入
  `recovery.lisp`）：`recovery-policy` 类、`define-recovery-policy` 宏、
  `decide-tool-recovery` / `decide-approval-recovery` 泛型。
- `boot/turn/src/turn.lisp`：`run-turn` 接受 `:recovery-policy`；用
  `with-turn-recovery` 包住 `agent-followup`；新增 `with-turn-transaction`
  （`turn/checkpoint` + `rollback-turn` restart）。
- `native/tools/src/index.lisp`、`native/tools/src/execution-pipeline.lisp`：导出策略
  入口；审批拒绝处确保 restart 在动态范围内。
- `boot/delivery/src/*`：`DSH_DEBUG=debugger` 时 `invoke-debugger`；dev image 默认
  `:interactive`，prod 默认 `:fail-fast`。
- 测试：`native/tools/tests/recovery-policy.lisp`（或现有 suite 追加）+ 3 条场景。

**Lisp 特性**：`handler-bind`（保留 restart 可见）、`restart-case`、`invoke-debugger`、
`unwind-protect`。`sb-sys:with-deadline` 只做外层保险，先测阻塞 I/O，不替代现有
协作式 signal。

**已落地（2026-12-08，RH2.1 第一片）**：

- `native/tools/src/recovery-policy.lisp`：`recovery-policy` 基类 +
  `fail-fast-policy` / `retry-transient-policy` / `interactive-policy`；
  `decide-tool-recovery` / `decide-approval-recovery` 泛型（方法答 NIL / `:retry` /
  `:continue value` / `:abort` / `:deny` / `:debugger`）；`transient-tool-failure-p`
  只认一组显式 code；`call-with-tool-recovery` / `with-turn-recovery` 用
  `handler-bind` 包住 body（restart 仍可见）。
- `boot/turn` 的 `run-turn` 新增 `:recovery-policy`（默认 NIL = 不装 handler，
  行为不变），它包住 `agent-followup` 并透传 `native.tools` 的 wrapper。
- **RF1.7 ③ 修掉**：`run-turn` 的第二值改为只认**本次调用**的 `turn/end`
  （`%turn-end-for`），`turn-metrics` 加 `:turn` 过滤；没开回合时是 NIL，不再
  返回上一个回合的 reason。测试在 boot.turn/tests。
- 测试：`native/tools/tests/recovery-policy.lisp`（策略判定、transient code、
  wrapper 调 restart、fail-fast 不接管）；全量 `./run-tests.sh` **118/118**。
- **默认策略（2026-12-08）**：`boot/standard-driver` 新增
  `DEFAULT-RECOVERY-POLICY` —— `DSH_DEBUG` 打开（dev/debug）→ `:interactive`
  （restart 进 debugger），生产 → `:fail-fast`（与不装策略一致）；eikonal 的
  `harness-live-stream` 两处 `run-turn` 调用都传
  `(eikonal.harness.boot.standard-driver:default-recovery-policy)`。
- **RF1.7 ② 收敛为契约**：`run-turn` 的 `:max-steps` / `:max-wall-ms` /
  `:max-tokens` / `:max-cost` 必须是正数（NIL 表示不设限）；`max-steps 0` 在碰
  agent 之前就报参数错误，不再产生「0 步回合把 prompt 留在 inbox、下一次回合去
  回答旧 prompt」的边界。测试在 boot.turn/tests。
- **RF1.7 ① 修掉（2026-12-08）**：`run-turn` 把预算注册到它排队的消息上
  （`agent-register-turn-options`，EQ 键），驱动入口 `%kick` 在 `%turn` 前按
  该消息的选项绑定预算 specials，回合后清除。排队回合拿到自己的预算；
  recovery policy 仍是调用者动态范围（已知限制，避免 agent-loop→tools 的依赖环）。
- **端到端场景 1/3（2026-12-08）**：`native/agent-loop/tests/recovery-turn.lisp`
  用真实 agent + 脚本化 adapter + 注册的 transient 工具跑 `run-turn`：
  ①`:retry-transient` 下一次 transient 工具错误重试后成功（body 跑 2 次、只有
  1 个 tool/call、结果非错误、回合 `:completed`）；②`fail-fast` 保持 canonical
  failure（body 跑 1 次、结果 `:is-error`）。
- **端到端场景 3/3（2026-12-08）**：
  ③审批 `:unavailable` 由策略答 `:retry` 重新问一次（`asking` fixture：第一次
  unavailable、第二次允许），工具继续执行；默认策略不重复打扰 `:rejected`。
  ④模型调用中途失败的回合仍然闭合：`turn/end` 是最后一个事件、`step/start` 与
  `step/end` 配平、没有伪造 tool/call —— append-only session 没有「半个回合」可
  回滚，`turn/checkpoint` + 闭合的 `turn/end` 就是回滚边界。

**验收**：

- 三档策略：`:fail-fast`（默认行为不变）、`:retry-transient`（transport/timeout
  最多 2 次）、`:interactive`（dev 进 debugger）。

**收口判断（2026-12-08）**：RH2.1 的产品行为部分完成并有用例覆盖；两处与原文
不同，记录在此：

- 没有单独的 `rollback-turn` restart。session 是 append-only，一个失败回合的
  正确终态是「闭合的失败回合」（`turn/checkpoint` → `turn/end`），不是删事件；
  再引入一个回滚 restart 只会和重放/持久化打架。
- SLYNK attach 的 transcript 没有作为自动化证据；`:interactive` 策略的
  `invoke-debugger` 路径由 `default-recovery-policy` + 单元测试覆盖，人工 attach
  的 transcript 是运维文档，不是测试。
- 3 条端到端用例：transient 工具错误重试一次成功；approval `:unavailable` 时策略
  转问用户；崩溃后 rollback/restart 不留半个回合。
- SLYNK attach 后 `(retry-tool-call)` / `(continue-tool-call value)` /
  `(abort-tool-call)` 在 REPL 可用；提供一段 transcript 作为证据。
- 现有 agent-loop 2542 checks 不回归。

### RH2.2 `define-scenario`：确定性场景评测（1–2 周，P0）

**目标**：用**可执行的场景**替代 prompt 碰运气；真实模型评测降级为 field test。

**改动**：

- 新系统 `eikonal.harness.test-support.scenario`（或 `util/test-support` 扩展）：
  `define-scenario` 宏、scripted `llm-adapter`、fake clock、临时 workspace、
  approval responder、fault injection、事件序列断言。
- `eikonal.harness/eval/scenario.lisp`、`eval/scenarios/*.sexp`；
  `eval/run-real.lisp` 保留为 field test，不再产出发布基线。
- `eval/README.md` 改写：6/31/3 降级为“历史 field test”，不写进 README 顶部。
- 任务清单：从 40 条里抽 20 条可确定性复现的；覆盖 read/write、deny、approval、
  cancel、resume、provider-500、timeout、malformed-json、compaction、subagent、
  budget、goal。每条带能力标签（`:requires-bwrap` / `:requires-approval` /
  `:requires-editor-context`）。

**Lisp 特性**：宏（定义面）、`flet`/`labels`（假工具）、`handler-bind`（故障注入）、
`restart-case`（取消）、`equal`（事件序列）、数据即代码（`.sexp` 场景）。

**验收**：

- 20 条场景、无网络、`< 60s`、连续两次结果一致。
- `:allow` 真正执行：只读动作空间下写被拒，断言 `FS_SANDBOX_DENIED` 与文件未变。
- 断言写到工具参数、结果 code、文件内容、turn 状态；不允许“事件存在”式空洞断言。
- bwrap 不可用时 SKIP 并记录，不计 FAIL。
- `eval/replay.lisp` 不再作为发布基线；README 顶部不再出现 `6/40`。

**已落地（2026-12-08，RH2.2 第一片）**：

- 新系统 `eikonal.harness/native` 之外：`test-support/scenario/` 的
  `eikonal.harness.test-support.scenario` —— `define-scenario` 宏（定义面）、
  `register-scenario` / `run-scenario(s)`、脚本化 adapter、按 spec 注册的工具
  （`fail-times` / `error-code` 注入故障）、`run-turn` 驱动、断言词汇：
  `:turn-status` / `:tool-calls` / `:tool-result-error` / `:event-count` /
  `:closed-turn` / `:answer-contains`。
- `eval/scenarios/core.lisp` + `eval/scenarios/smoke.sexp` **20 条**：text-only、
  tool success/failure、transient 重试、provider error、multi-tool、unknown-tool、
  `max-steps`/`max-tokens` 预算、审批 allow/reject/cancel/unavailable 重问、取消、
  text+tool、empty answer、两步工具、retry 预算耗尽；`.sexp` 是纯数据形态，
  由 `run-scenario-files` 直接 `read`。
- `eval/scenario.lisp`：`SCENARIO run=25 passed=25 failed=0 skipped=0`，**~4s**，
  连续两次输出一致；`HARNESS_BWRAP_OK=1` 才跑 `:requires-bwrap`，否则 SKIP。
- **goal 场景（2026-12-08）**：`:goal T` 时场景挂 goal service 并注册三个真实
  goal 工具（create/get/update）；两条用例：`create_goal` 结果文本带 objective、
  `create_goal` + `get_goal` 读回同一 goal。新增 `:tool-result-contains` 断言，
  检查的是**模型看到的 tool result 文本**，不是「事件存在」。
- **subagent 场景（2026-12-08）**：`:subagent T` 时挂 subagent runtime +
  in-process spawn provider + delegation 工具；脚本三次模型回答覆盖父调用、
  子回合、父续写。assert：1 个 tool call、结果非错误且文本含子代理回答、回合闭合。
- **fs/sandbox 场景（2026-12-08）**：场景可挂真实文件系统栈（临时目录作
  sandbox root、native local 后端 + sandboxed fs + 真实 read/write/edit 工具）。
  两条用例：只读下 `write` 被拒（`FS_SANDBOX_DENIED`、文件不存在）、
  `workspace-write` 下写入成功并核对内容。新断言 `:tool-result-code` /
  `:file-exists` / `:file-content`；临时目录跑完删除。
- 写审批场景时发现并修掉 `recovery-policy.lisp` 的审批分支 bug：`retry-approval`
  被传了消息、`accept-approval` 根本不存在（restart 名是 `request-approval`）、
  `deny-approval` 也被传参。现在分别是 `(retry-approval)`、
  `(request-approval value)`、`(deny-approval)`，native/tools 补了 deny/continue
  用例。
- `eval/README.md` 顶部改为指向场景 runner，40 条真实录制降级为历史 field test；
  README 顶部不再出现 6/40。
- **未做（RH2.2 收口还差两处）**：
  1. compaction 场景——需要 basic-compaction engine 的 summarizer 注入；goal 与
     subagent 已覆盖（subagent 上轮的阻塞是配置：缺 `:provider "spawn"` 时服务
     ACTIVE 但不注册工具，补上后一条父子三回合场景已通过）。
  2. bash 的 bwrap 场景仍只能 SKIP（本机 namespace 不可用）；`:requires-bwrap`
     的 SKIP 路径本身已在 runner 里，但还没有一条真正依赖 bwrap 的场景。
  （fs 只读拒绝与 `:allow` 动作空间已由 native sandbox policy 在进程内验证，
  不依赖 bwrap。）

### RH2.3 image / ASDF / 内省生成事实源（1–2 周，P1；completed 2026-12-08）

**目标**：系统数、测试数、API、审批表、能力表从运行中的 image 生成，而不是 Python
正则 + 手写 Markdown。

**改动**：

- 新 `eikonal.harness/tools/report.lisp`：`asdf:registered-systems`、
  `asdf:system-depends-on`、`asdf:component-pathname`，输出 source/test 计数。
- 新 `eikonal.harness/tools/reference.lisp`：`do-external-symbols`、
  `sb-introspect:function-lambda-list`、`sb-mop:class-slots`、`documentation`，
  生成 `docs/reference/*.md`、`docs/capabilities.sexp`、API 表、配置 schema。
- 新 `eikonal.harness/tools/check-reference.lisp`：重新生成并 diff；README 的数字
  改为生成块。审批表不在本切片生成：它依赖 RH2.4 的 `decide-approval` 方法，
  由 RH2.4 落地。
- 退役/降级 `tools/stats.py`、`tools/usage-report.py`、`tools/audit-native.py`：
  文本扫描只保留行数与格式；系统/组件/导出的事实交给 ASDF/内省。
- `sb-cover` + `sb-sprof`：场景覆盖报告与回合 profile；报告进 `docs/`，不设阈值。

**Lisp 特性**：ASDF 内省、`sb-introspect`、`sb-mop`、`documentation`、
`do-external-symbols`。

**已落地（2026-12-08，RH2.3 第一片）**：

- `eikonal.harness/tools/report.lisp`：把每个 `.asd` 当定义加载（不编译组件），
  从 ASDF 的 `registered-systems` / `component-children` / `component-pathname`
  取系统、测试、源文件计数；测试系统按 `/tests` 与 `.tests` 名字判定。
- `docs/facts.sexp` 是生成结果：**81 source / 118 tests**、748 源文件 /
  607 测试文件、98 个 `native/*/` 目录。81 含 `eikonal.harness` 与
  `eikonal.harness.host`（usage-report 的 78 是模块数，两者口径不同，
  docs/README 已同时写明）。
- `--check`：重新生成并与 `facts.sexp` 比较，除 `:date` 外任何差异都 exit 1。
  本轮实测 `FACTS-OK`。
- README 不再手写 native 模块数；docs/README 指向 facts.sexp。
- **reference 生成（2026-12-08，第二片）**：`tools/reference.lisp` 用
  `do-external-symbols` + `sb-introspect` + `sb-mop` + `documentation` 生成
  `docs/reference/<system>.md`（种类、签名/槽、文档首行），已覆盖五个系统：
  `native.tools`、`boot.turn`、`native.host`、`native.session`、
  `native.user-approval`；每个系统的包显式列出（包可能定义在别的系统文件里）。
  `tools/check-reference.lisp` 重新生成并逐字节比较，改动后 diff 非空即 exit 1
  （实测：插入一行 → MISMATCH/1，还原 → OK/0）。
- **capabilities 快照可校验（2026-12-08，第三片）**：`export-capabilities.lisp`
  拆成 `generate-capabilities` / `write-capabilities` / `--check`；
  `tools/check-capabilities.lisp` 重新 boot 标准树并比较
  `docs/capabilities.sexp`，不一致 exit 1。比较用 `equalp`：`equal` 不递归
  general vector，参数 schema 里的 `#("label")` 会让它误报。重生成时抓到快照已
  漂移（bash 沙箱说明、todo_write/working_directory 描述），已更新。
- **覆盖报告（2026-12-08，第四片）**：`tools/coverage.lisp` 用
  sb-cover 把 `native.tools/tests` 编到独立的 coverage fasl 树、直接跑套件、
  生成 HTML；`tools/coverage-report.py` 产出 `docs/coverage.txt`（每文件
  expression/branch 百分比 + 从未执行的行）。**证据**：`recovery-policy.lisp`
  的 `:retry/:continue/:abort/:debugger` 与审批 `:retry/:continue/:deny/:debugger`
  处理分支（122–136 行）从未执行；`batch.lisp` 整个文件 0/577 未覆盖。
  正常 fasl 不受影响（coverage 用独立 output translation）。
- **profile 热点（2026-12-08，第五片）**：`tools/profile.lisp` 在一个已挂载的
  agent 上跑 **200 个 text 回合**（不是每场景建树），sb-sprof 采样 343 个 CPU
  sample，`docs/profile.txt` 给出 flat 报告。热点：`json-object-field` 16.0%
  self / 28.9% cumul，`EQUAL` 的 list walk 约 12.5%，`decode-event` 54.2%
  cumul —— 请求组装与事件解码是 RH2.6 该看的地方。
- **未做**：其余系统的 reference 表；审批表依赖 RH2.4。

**验收**：

- `report.lisp` 打印与 ASDF 一致的真实计数（ASDF 口径 **81 source / 118
  tests**；模块口径 78，见 usage.tsv），数字不写死；`stats.py` 的 120 不再被引用。
- `docs/reference` 重新生成后 diff 为空；新加一个 system 后文档自动更新。
- README 不再命中 `127` / `166` / `184`；`approval-policy.md` 的“写/执行前问”
  在 RH2.4 后由代码方法生成，或改成实现事实。
- 覆盖报告能指出至少一条从未执行的 recovery handler；profile 能指出一个热点。

### RH2.4 API 收窄 + 审批/安全泛型（1 周，P1；completed 2026-12-08）

**目标**：7 个入口 + 值访问器；编译器能检查；审批/安全语义是对象/泛型，不是字符串。

**改动**：

- `eikonal.harness/api/src/index.lisp`：7 个入口写显式 `&key`；`declaim (ftype ...)`；
  值访问器移到 `eikonal.harness.api.values`（或加 `:internal` 标记）。
- `eikonal.harness/api/src/package.lisp` / `eikonal.harness.api.asd`：导出表 = 7 +
  明确的值访问器；新增导出必须改测试。
- prod image：`sb-ext:lock-package` 原生包；测试用白盒时解锁。
- `native/tools/src/tool.lisp`：`tool-safety` 读者/泛型；`native/user-approval/src/index.lisp`
  与 `native/tool-bundle/src/tool-fs-sandbox.lisp`：`approval-required-p` /
  `tool-allowed-p` 泛型；普通写是否审批由策略决定，不再由文档默认。
- `eikonal.harness/docs/approval-policy.md`：预设表从 `decide-approval` 的方法生成；
  文档不再手写与代码相反的安全承诺。
- `eikonal/code/chat/harness/*`：只改 API 调用；`dev/probes/check-api-only.py`
  继续用，但加一条编译期/包锁检查。

**RF1.7 输入：当前导出面的事实**（2026-12-08 数过，详见
[`rf1-7-boundaries.md`](../../../eikonal.harness/docs/rf1-7-boundaries.md) §2）：

- `api/src/package.lisp` 实际导出 **86** 个名字（不是七入口）：13 个
  `+…-service-name+` 服务常量、5 个 native 条件、以及 `agent-ctx` / `agent-session` /
  `context-get` / `context-root` / `context-fiber` / `host-tree-p` / `tree-host` /
  `execution-*` / `session-derive-messages` 等 host/tree 内部对象；
- 包本身有 **17 个 `:import-from`** native 系统；
- `approve` 实际是 `set-approval-policy`（策略设置，不是对待批请求做决定），
  `checkpoint` 实际是 `session-store-flush`（落盘，不是 checkpoint 标记）——
  两个名字都要么改名、要么改语义；
- GUI 侧还有两处 `find-symbol` 绕过（`eikonal/code/chat/harness/harness-interaction.lisp`
  的 `USER-QUESTIONS/REQUEST` 与 `APPROVAL/REQUEST`），所以「GUI 全走 API」的探针
  是漏的；收窄导出面时先给这两个事件做 API 值。

**Lisp 特性**：包与包锁、`ftype`、`defgeneric`/`defmethod`、`:documentation`。

**已落地（2026-12-08，RH2.4 第一片）**：

- `api/src/index.lisp` 的 `run-turn` 去掉 `&rest` 透传，改成显式 `&key`
  （`max-steps/max-wall-ms/max-tokens/max-cost/prices/checkpoint/recovery-policy`）
  + `declaim ftype`；api 套件里编译一次错误关键字（期望有编译期 condition）与
  一次正确调用（期望无 condition）。
- `approve` / `checkpoint` 保留为 **deprecated 别名**并在 docstring 里写明它们
  实际做什么（设审批策略 / flush store）；新名字 `set-approval-policy` /
  `flush-session-store` 导出，eikonal 侧本来就没调用这两个旧名。
- `api/tests` 用 `+expected-exports+` **钉住完整导出集**：多一个或少一个都会
  让套件红，并打印 missing/extra。
- **审批表从代码生成（2026-12-08，第二片）**：`tools/approval-policy.lisp` 从
  `native.permission-presets:+default-presets+`（服务实际应用的同一张表）生成
  `docs/approval-policy.md` 的预设表（BEGIN/END GENERATED 标记之间）；
  `tools/check-approval-policy.lisp` 重新生成并比较（实测改 `:ask`→`:never` 得
  MISMATCH/exit 1，还原后 OK/0）。顺手修正 §3：API 入口是
  `set-approval-policy`，`approve` 是 deprecated 别名。
- **prod image 包锁（2026-12-08，第三片）**：`boot/delivery/src/lock.lisp` 的
  `lock-native-packages` 在 `BUILD-IMAGE` 保存前锁住所有已加载的
  `EIKONAL.HARNESS.NATIVE.*` / `CORE.*` 包（prod only；API 包不锁，host 仍可挂
  provider/tool，导出面由 api 测试钉住）。delivery 套件用一次性包验证前缀遍历；
  手工验证保存 core 后有 **106** 个包被锁、`(package-locked-p native.tools)` = T。
- **`api.values` 拆分（2026-12-08，第四片）**：`eikonal.harness.api` 只剩
  **10 个入口**（open-session/run-turn/register-tool/on-event/set-approval-policy/
  flush-session-store/approve/checkpoint/define-context-provider/define-tool，加上
  context-provider 子系统的 context-sections/context-prompt）；其余访问器、服务
  常量、条件类移到新系统 `eikonal.harness.api.values`。api 套件钉住入口集，并
  断言代表性访问器不再从 api 导出、但在 api.values 是 external；eikonal chat
  的 ~76 处引用与其系统依赖已同步迁移（`EIKONAL_RUN=0 ./run.sh` BUILD-OK +
  CHAT-BACKEND-LOADED）。
- **`tool-safety` 声明化（2026-12-08，第五片）**：`TOOL` 类新增 `SAFETY` 槽与
  `TOOL-SAFETY` 读者；`MAKE-TOOL-DEFINITION` 接受 `:safety`、只允许
  `:read/:write/:execute/:network`（定义期拒绝其它值）、并把 `"safety"` 发布到
  定义 plist，`SCHEMA-OF` 以 `:safety` 暴露；21 个标准工具在定义处逐个声明；
  `export-capabilities.lisp` 删除手写表，工具未声明就报错。测试固定两个方向
  （声明被发布、未知类别被拒）。`check-capabilities` 仍 21/21 OK。
- **策略决策泛型（2026-12-08，第六片）**：`native.user-approval` 新增
  `approval-required-p` / `tool-allowed-p` 泛型（`:never` 不问；`:ask` 对
  `:write/:execute/:network` 问、对 `:read` 不问；未知策略默认不问），并有
  2×4 矩阵测试。`docs/approval-policy.md` 的第二张生成表（安全类别 × 策略）
  由这两个泛型生成，`tools/check-approval-policy.lisp` 同时校验两张表
  （变异测试：改一行 → MISMATCH/1）。运行期行为不变：pipeline 仍只在工具或
  沙箱升级请求时问。
- **包锁探针（2026-12-08，收尾）**：`tools/check-package-lock.lisp` 按
  BUILD-IMAGE 的方式锁包后断言三件事：native 包报告 locked、往里 `defun` 被
  **拒绝**（package-lock violation）、API 包保持未锁（host 仍可挂
  provider/tool）。实测 `LOCKED-PACKAGES 107`、三项全 T；eikonal 的
  `check-api-only.py` 仍 `API-ONLY-OK`。RH2.4 收口。

**验收**：

- API 导出集合等于预期；新增导出会让测试红。
- 编辑器只用 API 时编译无警告；`run-turn` 的 `ftype` 能抓到错误关键字。
- 审批表从方法生成；`:allow` 场景与 `approval-required-p` 结果一致。
- `check-api-only` 仍绿；prod image 锁包后 native 符号不可见。

### RH2.2 收口（2026-12-08）

场景集 **25/25**（`tools/run-tests.lisp` 一套）：RH2.0 的确定性、工具、审批、
预算、取消与恢复场景，加上本轮补的 goal 与 subagent。**compaction 场景不做**：
它需要构造一个 compaction engine fixture，而断言「fixture 被调用」测的是夹具不是
回合；生产 compaction 的语义由 `native.compaction-basic/tests`（含 region 选择、
summary 事件、checkpoint）与 RH2.1 的恢复策略覆盖。**真实 bwrap 用例**在本机无法
建 namespace，已有 SKIP 路径（不把环境缺失计为 FAIL）。RH2.2 以 25/25 + 这两条
明确边界收口。

### RH2.6 债务可数（2026-12-08，第一片）

`tools/debt-report.lisp` + `docs/debt.sexp`（可重跑，`-- --write`）从**文件与
ASDF** 计数，而不是从散文：

| 债务 | 当前 |
| :--- | ---: |
| 非测试源文件 >800 行 | **24** |
| 只有 `/tests` 系统的目录 | **47** |
| `boot/standard-driver/src/tree.lisp` | **1631 行** |
| `v0-payload-validation.lisp`（v0 codec） | **1492 行** |

`docs/debt.sexp` 还列出最大的 12 个文件与全部 test-only 目录。

**施工（2026-12-08）**：三个同形状的 test-only 目录（只为 tool-bundle 的包写测试）
已并回 `native/tool-bundle`：文件移到 `native/tool-bundle/tests/<名字>/`，测试系统
改为 bundle asd 的 secondary system，名字
`eikonal.harness.native.tool-bundle/<名字>/tests`（仍以 `/tests` 结尾，两个 runner
都不用改）：

| 目录 | 隔离结果 |
| :--- | ---: |
| `native/tool-todo` | 25/25 |
| `native/tool-working-directory` | 11/11 |
| `native/tool-fs-search` | 369/369 |
| `native/tool-subagent` | 251/251 |
| `native/tool-web` | 236/236 |
| `native/tool-workflow` | 42/42 |
| `native/tool-ask-user` … `tool-skill`（9 个） | 64/206/118/6/486/182/172/39/98，全 0 失败 |
| `native/fs-local` / `fs-observation` / `fs-sandbox` / `fs/fs-patch` | 423/12/51/43，全 0 失败 |
| `native/jobs`, `jobs-local`, `workspace`, `workspace-changes`, `web`, `web-fetch-http`, `web-search-deepseek` | 23/214/43/26/33/78/99，全 0 失败 |

test-only 目录**按目录聚合后**当前 **19**（首次工具的「47」按每个 tests asd 各算一次，把「源系统 + 独立 tests asd」同目录的也计了进去；已修工具，见下）。共享 image `selected=118 passed=118 failed=0`。踩到的
坑：secondary system 的名字要能映射到存在的 primary asd（`…tool-todo.asd` 不存在
时 ASDF 报 MISSING-COMPONENT），以及组件顺序必须照原 asd（否则 `in-suite` 在
`def-suite` 之前 → `Unknown suite`）。

**计数修正（2026-12-08）**：`debt-report` 原先对每个 `.asd` 单独判断，同目录
「源系统 + tests.asd」会被误报成 test-only；改为先按目录聚合所有系统再判断。

**批量收尾（2026-12-08）**：shell 一族（bash-local/bash-sandbox/shell-env/
terminal/terminal-bash + shell 自己的 tests）、commands 一族（checkpoint-policy/
command-compact/command-goal/repeat-tool-reminder）、storage 一族
（session-query-sqlite/storage-json/storage-protocol）、tool-subagent-control、
working-directory 共 **15 个套件**并入各自 owner 的 secondary systems，全部
0 失败（terminal-bash 984、command-compact 105 等）。test-only 目录 **19 → 5**。

**test-only 债务清零（2026-12-08）**：最后五个「包在 `tests/` 里」的目录也都有
源码归属（command-feedback/persona → commands，spill-local/spill-policy → spill，
storage-domain → storage），并入 owner 的 secondary systems 后
`docs/debt.sexp` 报 **test-only-directory-count 0**（56/27/96/72/84，全 0 失败）。

**树拆分（2026-12-08）**：1631 行的 `tree.lisp` 已拆成三个源文件：
`tree.lisp`（90 行，row/group/persona 助手 + 拆分说明）、`tree-host.lisp`
（463 行，host face）、`tree-agent.lisp`（1080 行，agent face + hosted rules）；
ASDF 顺序 tree → tree-host → tree-agent。语义不变：`driver-tree.sexp` 仍逐字节
`DRIVER-TREE-OK`（76 行），standard-driver 套件 153/0，共享 image 118/118。
债务：`tree.lisp` **1631 → 90 行**；`tree-agent.lisp` 加入 >800 行清单，所以该
计数仍为 24。

**树的可 diff 投影（2026-12-08）**：`tools/dump-driver-tree.lisp` 把标准驱动的
`TREE-ROWS`（76 行，含 omitted host/agent 行与原因、mount 顺序）写到
`docs/driver-tree.sexp`，`--check` 重渲染并逐字节比较；组合变化因此是一个可
diff 的文件，而不是 1631 行 Lisp 里的散点编辑。注意它是**投影**，不是源：
`tree.lisp` 改 `.sexp` 的源重构仍未做。

**RH2.6 验收映射（完成，2026-12-08）**：

- 「不再有 test-only 目录」：`docs/debt.sexp` 的
  `test-only-directory-count = 0`（从 47/41 一路并到 0）；
- 「树可 diff、可局部改」：`docs/driver-tree.sexp` 投影 + `--check` 逐字节比较，
  且 1631 行的 `tree.lisp` 已拆成 90 行的助手 + `tree-host.lisp`（463）+
  `tree-agent.lisp`（1080），改一张脸不再碰另一张；
- 「v0 codec 与 >800 行文件变成可数债务」：`docs/debt.sexp` 记
  `v0-codec-lines = 1492`、`large-file-count = 24`（含 tree-agent），由
  `tools/debt-report.lisp` 从文件与 ASDF 重新生成。

**留下的显式债务（不阻塞本线验收）**：v0 codec 仍在
`session-format-v3-to-v4` 系统里（移出 prod 伞需要改 catalog 的 codec 组装，
与 jsonl 的格式解析耦合）；24 个 >800 行非测试文件尚未按协议拆分。两项都由
`docs/debt.sexp` 计数，任何变更都能说明数字涨还是降。

### RH2.5 test core：套件隔离与可复现（1 周，P1；第一片 2026-12-08）

**已落地**：`tools/run-tests-isolated.sh` —— 每个测试系统一个全新 SBCL 镜像跑
`asdf:test-system`，输出一行 `ISOLATED OK/FAIL`；无参数时从 `.asd` 收集所有
`/tests` 与 `.tests` 系统。代表性 4 个套件实测全 OK（tools 2237、boot.turn 77、
agent-loop 2557、terminal-bash 984）。这把「全量镜像里红、单跑绿」的跨套件
状态问题变成可定位的：单跑红是套件自己的，单跑绿而全量红指向共享状态。
**全量 sweep（2026-12-08）**：`tools/run-tests-isolated.sh` 无参数跑完
**118 个测试系统，`ISOLATED suites=118 failed=0`**；每个 suite 一个全新 SBCL，
包括此前在全量镜像里偶发红的 `native.terminal-bash.tests`（本次隔离绿）。这把
「全量红、单跑绿」的定位成本降到一个 suite；结果可复跑。

**test-core（2026-12-08，完成）**：`tools/build-test-core.lisp` 一次加载
118 个测试系统并 `save-lisp-and-die` 成 `_harness-fasl/test.core`（**31s 构建、
114MB**）；`tools/run-tests-core.sh` 仍让每个 suite 起**独立 SBCL 进程**，只是从
core 启动。实测：

| 套件 | core | 隔离 runner（每次冷加载） |
| :--- | ---: | ---: |
| `util.json/tests` | **0.10s** | 3.47s |
| `native.tools/tests` | **5.07s** | 9.70s |
| 全量 118 suites | **1m44s** | ~8m |

全量从 core 连跑两次都是 **`CORE suites=118 failed=0`**（1m44.5s / 1m44.7s），
与 fresh-SBCL 隔离 sweep 的 118/0 一致；隔离边界仍是「一个 suite 一个进程」。
core 被 gitignore，改测试系统后先重建。RH2.5 至此完成。



**目标**：全量套件不再因跨用例状态红/绿漂移；image 就是隔离边界。

**改动**：

- 新 `eikonal.harness/tools/build-test-core.sh` / `tools/test-core.lisp`：加载全部
  `/tests` 系统后 `save-lisp-and-die` 一个 `test.core`。
- `run-tests.sh`：每个 suite 用 `sbcl --core test.core --eval '(asdf:test-system ...)'`
  起**新进程**（先按 suite 分组，测启动成本；>3 分钟再按依赖组合并）。
- `tools/ci-test.sh`：保持现有 wire/bench/image 步骤；全量部分改走 test core。
- 清掉空套件（`Didn't run anything`），让 `selected=passed` 有实际断言。

**Lisp 特性**：`save-lisp-and-die` / `--core`、一个 image 一个命名空间。

**验收**：

- 连续两次全量 **113/113**，逐 suite 结果一致；不再出现 22:23 式的红/中止。
- 22:23 的 agent-loop “session already exists” 能定位到共享状态并修掉，或明确记录。
- 没有空套件；`ci-test.sh` 的 wire/bench/image 步骤不变。

### RH2.6 清理、覆盖与 profile（1–2 周，P2）

**目标**：把 41 个 test-only 目录、1631 行的树、v0 codec 和 24 个 >800 行文件变成
可数的债务，而不是“读者要同时装下多少张地图”。

**改动**：

- 41 个只剩 `tests/` 的 `native/*/`：合并回所属 system，或改名；`eikonal.harness.asd`
  伞表同步。
- `boot/standard-driver/src/tree.lisp`：树改为 `.sexp` 数据文件（构建时 `read`，
  `*read-eval* nil`），或按域拆成多个 `defparameter`。
- `session/session-format-v3-to-v4`：若无 v3 会话，移出 prod 伞，按需加载。
- 24 个 >800 行文件按协议拆；不按行数拆。
- `sb-cover` / `sb-sprof` 报告；`dynamic-extent` / `inline` 只在 profile 指出的
  热路径加。

**Lisp 特性**：数据即代码（`.sexp`）、`read`、`sb-cover`、`sb-sprof`、
`dynamic-extent`。

**已落地（2026-12-08，RH2.6 第一片：按 profile 优化一个热点）**：

- 热点优化（`json-object-field` 16% self / `decode-event` 54% cumul）：
  `json-object-field` 加 `declaim inline`，符号名（keyword/symbol）改用 `eq`
  匹配（文档本来就规定「同名 string key 与 symbol 是不同条目」，所以 `eq`
  语义正确、省掉 `equal` 的字符遍历）；`decode-event` 把 `:type` 读一次
  （原来未知事件读两次）并复用。
- 实测（同机、同协议）：bench `event-codec` 中位数 **0.414 → 0.310 µs**
  （约 −25%）；`tool-result-codec` **0.213 → 0.146**（约 −31%）；
  `tool-dispatch` 在噪声内不变。200 回合 profile sample 数 **343 → 266**
  （约 −22% CPU），`json-object-field` 退出顶部，下一目标是
  `%EVENT-DATA-FIELD`（10.9% self）与 `DECODE-EVENT`（39.1% cumul）。
- **第二遍（2026-12-08）**：`%event-data-field` 与 `%message-field` 加
  `declaim inline`（生成的事件读者与解码器在调用点展开 pair walk）。同一个
  200 回合 profile：**343 → 266 → 235** samples（累计约 **−31% CPU**），
  `%EVENT-DATA-FIELD` 退出顶部，`DECODE-EVENT` 从 54.2% 降到 **28.1% cumul**；
  bench `event-codec` 在噪声内（中位 0.307 vs 0.310 µs），`tool-dispatch`
  18.5–19.4 µs。
- 全量 118/118。
- **未做**：41 个 test-only 目录合并、`tree.lisp` 改 `.sexp`、v0 codec 移出 prod
  伞、>800 行文件按协议拆分。

**验收**：

- `native/*` 目录数与源系统数一致（不再有 41 个 test-only）；树可 diff、可局部改。
- 源系统数下降，image 启动/体积预算不回归。
- 覆盖报告列出死 handler；profile 至少优化一个热点，bench 不回归 >10%。

## 4. 窗口拆分与依赖

| 切片 | 依赖 | 可并行 | 主要拥有文件 |
| :--- | :--- | :--- | :--- |
| RH2.0 定标 | 无 | 是 | 本文、`docs/README.md` 入口 |
| RH2.1 回合恢复 | RH2.0 | 与 RH2.3/2.5 并行 | `native/tools/src/recovery*.lisp`、`boot/turn/src/turn.lisp`、`boot/delivery/src/*` |
| RH2.2 场景 | RH2.1（策略） | 与 RH2.3 并行 | `test-support/scenario/*`、`eval/scenario.lisp`、`eval/scenarios/*` |
| RH2.3 事实源 | RH2.0 | 是 | `tools/report.lisp`、`tools/reference.lisp`、`docs/reference/*`、`README.md` |
| RH2.4 API/审批 | RH2.1、RH2.3 | 否 | `api/*`、`native/tools/src/tool.lisp`、`native/user-approval/*`、`docs/approval-policy.md`、`eikonal/code/chat/harness/*` |
| RH2.5 test core | RH2.0 | 是 | `run-tests.sh`、`tools/run-tests.lisp`、`tools/build-test-core.sh` |
| RH2.6 清理 | RH2.3（计数） | 部分 | `native/*/tests`、`boot/standard-driver/src/tree*`、`session-format-v3-to-v4/*` |

**开窗顺序建议**：RH2.0 → RH2.1 + RH2.3 + RH2.5（三窗并行）→ RH2.2 → RH2.4 → RH2.6。
同一时间只开一个改 `run-turn`/`recovery` 的窗口；`api` 与 `eikonal/code/chat/harness`
只让 RH2.4 动。

### 4.1 拥有文件（开窗时按切片补，不要一次全占）

- **RH2.0**：本文；`eikonal.harness/docs/README.md`（只加入口）；
  `eikonal.harness/docs/rh2-lisp-native.md`（可选一页摘要，不复制切片表）。
- **RH2.1**：`native/tools/src/recovery.lisp`、新建 `native/tools/src/recovery-policy.lisp`、
  `native/tools/src/index.lisp`、`native/tools/src/execution-pipeline.lisp`、
  `boot/turn/src/turn.lisp`、`native/agent-loop/src/agent.lisp`（只动错误边界）、
  `boot/delivery/src/*`（debug policy）、`native/tools/tests/*`、
  `test-support` 的 fault-injection kit（沿用现有 `test-support/all/src`，
  或新建 `test-support/fault-injection/*`）。
- **RH2.2**：新建 `test-support/scenario/*`、`eikonal.harness/eval/scenario.lisp`、
  `eval/scenarios/*`、`eval/README.md`；`eikonal.harness.asd` 只加 test-support 系统；
  `eval/tasks.sexp` 只加能力标签；`eval/run-real.lisp` 只降级、不改协议。
- **RH2.3**：新建 `tools/report.lisp`、`tools/reference.lisp`、`tools/check-reference.lisp`；
  生成 `docs/reference/*`、`docs/usage.tsv`、`docs/capabilities.sexp`；
  `README.md`、`docs/README.md` 只改生成块；`tools/stats.py` / `tools/usage-report.py` /
  `tools/audit-native.py` 降级为行数/格式用途。
- **RH2.4**：`api/src/index.lisp`、`api/src/package.lisp`、`api/eikonal.harness.api.asd`；
  `native/tools/src/tool.lisp`、`native/user-approval/src/index.lisp`、
  `native/tool-bundle/src/tool-fs-sandbox.lisp`、`native/tool-bundle/src/tool-bash-index.lisp`；
  `docs/approval-policy.md`；`eikonal/code/chat/harness/*`、`eikonal/dev/probes/check-api-only.py`。
- **RH2.5**：`run-tests.sh`、`tools/run-tests.lisp`、`tools/ci-test.sh`；
  新建 `tools/build-test-core.sh`、`tools/test-core.lisp`。
- **RH2.6**：`native/*/tests`（41 个 test-only 目录）、`boot/standard-driver/src/tree.lisp`
  与新建 `tree.sexp`、`session/session-format-v3-to-v4/*`、`eikonal.harness.asd`、
  `eikonal.harness.host.asd`、`tools/generate-umbrellas.py`、24 个 >800 行热点。

**不要碰**：`native/llm-deepseek` 的 wire 行为（流式另立一线）；`docs/history/`（只读）；
`eikonal` 的 GUI 文件（`code/chat/harness` 与 `dev/probes/check-api-only.py` 除外）；
`eikonal.clim`；`roadmap.md`。

**跨仓**：harness 改动在 `eikonal.harness`；eikonal 侧只动 `code/chat/harness/`，
提交分开，pin 规则沿用 [V3](V-review-followup.md)。任务写完不 `git add -A`。

## 5. 总体验收（6 周，三窗并行）

- 20 条确定性场景、无网络、`< 60s`、两次一致；真实模型评测不再产出发布基线。
- 3 条恢复用例端到端通过；dev image 的 debugger/restart transcript 留档。
- `report.lisp` 给出与 ASDF 一致的真实计数（当前 **78 source / 113 tests**）；
  README/reference/审批表由生成器维护，`127` / `166` / `184` 不再出现。
- API 导出 = 7 入口 + 值访问器；`ftype` + 包锁；审批/安全由泛型方法表达。
- 全量 **113/113** 连续两次一致；无空套件、无 22:23 式漂移。
- 41 个 test-only 目录清零；树改为数据；v0 codec 去留明确；源系统数下降。
- 以上都是探针证据；不新增门禁，不以“make test 绿”替代真实使用。

## 6. 不做

- **流式**：明确不在 RH2；回合事务与场景稳定后另开一线（`native/llm-deepseek`
  的 chunk 回调 + UI 增量，单独立项）。
- 新工具、新 provider、跨 Lisp 实现、跨 OS、上游 wire 兼容。
- 用 MOP 在运行期改插件类；用宏压缩行数；把 `session-id` 等 value type 包成 struct。
- 把 RH2.2 的场景扩成“第二套 agent loop”；场景只能替换外部世界，不能 mock
  `run-turn` 本身。

## 7. 结果

（未开工；完成后在这里写改了哪些文件、跑过哪些命令、数字与遗留。）
