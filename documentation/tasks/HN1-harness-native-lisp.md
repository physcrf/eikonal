# HN1 eikonal.harness 原生 Lisp 演进

> 状态：`completed（待效果确认）`（2026-12-28 立案；2026-12-29 作者确认全部建议；
> HN1.0–HN1.7 已实现。HN1.3 完成 event 单一表示与 getf 收口；HN1.4 的 driver
> 行树与配置视图迁到服务类元数据和 `defconfig`；HN1.6 完成原生会话格式、
> persistence v5 与 dsh v4 导入/导出；HN1.7 完成原生审计口径；HN1.5 完成
> agent 线程/命令邮箱、跨线程取消与流式、run-turn 自动建 runner、子 agent 独立
> runner 与跨线程 steering；HN1.5.5 最后一段补齐 subagent 与 agent registry 的
> 并发锁和 `agent-send` 调用方评估。验证：全量 harness 120/120、eikonal
> `make test` 388/0、`make smoke` 25/0，详见下方实施记录。）
> 来源：2026-12-28 对同级 `eikonal.harness` 的 Lisp 特性利用审查。结论是：按 harness
> 自己的 I1–I7，`Lisp 化`已经完成并有可观察面；但既然目标只是从移植 dsh 起步，
> 下一步应把内部仍保留的上游形状（每个错误一个条件类、内部 plist、上游行树与 schema、
> 同步移植补偿）换成原生 Lisp agent 内核，而不是继续提高与 dsh 的一致性。
> 范围：同级 `eikonal.harness/` 的架构演进及对应文档/测试；eikonal 侧只做接入
> （公开 API、restart 交互、行/树与配置切换）。不并入 eikonal 的编辑、数学、自修改任务。
> 不做：一次性重写；为形式增加宏/CLOS；把不可信配置或会话内容变成可执行 Lisp；
> 删除现有资产（展开期校验的宏定义面、condition 协议、类型/benchmark、image 部署）；
> 继续承诺与 dsh 的错误名/格式逐项一致。
> 相关：同一审查来源的 eikonal 侧任务 [CR1](CR1-condition-restart-debt.md)、
> [RG1](RG1-registry-state-rollback.md)、[PD1](PD1-protocol-method-discovery.md)；
> AI 工程化与评测的后续见 [HA1](HA1-harness-ai-engineering.md)；
> 集成文档 [chat.md](../chat.md)、[restart-recipe.md](../restart-recipe.md)、
> [runbook.md](../runbook.md)；harness 侧
> [native-contract.md](../../../eikonal.harness/docs/native-contract.md)、
> [native-architecture.md](../../../eikonal.harness/docs/native-architecture.md)、
> [getf-boundary.md](../../../eikonal.harness/docs/getf-boundary.md)、
> [condition-protocol.md](../../../eikonal.harness/docs/condition-protocol.md)、
> [recovery-policies.md](../../../eikonal.harness/docs/recovery-policies.md)、
> [image-deployment.md](../../../eikonal.harness/docs/image-deployment.md)。

## 0. 一句话

从“能跑且高保真的 CL 移植”转为“为 eikonal 长期生长的原生 Lisp agent 内核”：
**控制流交给 condition/restart，内部状态用对象，扩展点用泛型与宏，宿主直接共享
image；dsh 只保留为评测参照和旧会话导入源。**

## 1. 现状与基线

### 1.1 已经成立的部分

- **定义面是真正的 Lisp 优势。** 生产代码 24 个 `defmacro`，集中在
  `define-tool` / `define-service` / `defconfig` / `define-event` /
  `define-harness-error` 等定义宏；`define-tool` 在宏展开期编译参数规格，生成
  args/tool 类、decoder、validator 和 `execute-tool` 方法
  （[tool.lisp](../../../eikonal.harness/native/tools/src/tool.lisp)）；定义宏有
  `macroexpand-1` 负例（[definition-checks.md](../../../eikonal.harness/docs/definition-checks.md)）。
- **对象与生命周期成型。** 332 个 `defgeneric` / 643 个 `defmethod` / 138 个
  `defclass`，服务依赖走构造注入，`activate` / `deactivate` /
  `migrate-state` / `reload-service` 是泛型函数；配置 schema 是
  `closer-mop:funcallable-standard-class` 对象
  （[schema.lisp](../../../eikonal.harness/native/config/src/schema.lisp)）。
- **条件系统已经是协议。** 691 个 `define-condition` 直接定义；619 个
  `handler-case`、11 个 `restart-case` 形式、21 个具名 restart；80+ 处 `signal`
  用于可恢复通知；条件按模块归属，带 `:code`、cause 链与 report
  （[condition-protocol.md](../../../eikonal.harness/docs/condition-protocol.md)、
  [recovery-policies.md](../../../eikonal.harness/docs/recovery-policies.md)）。
- **部署与性能用到实现能力。** prod/dev image 用 `save-lisp-and-die`，启动不读
  ASDF、不编译；dev image 带 Slynk 与 debugger hook；热重载有状态迁移；热路径有
  `ftype` / `check-type` / 类型声明和 13 个 benchmark
  （[image-deployment.md](../../../eikonal.harness/docs/image-deployment.md)、
  [type-conventions.md](../../../eikonal.harness/docs/type-conventions.md)）。
- **eikonal 已在同一 image 中调用。** `eikonal.harness.api` 已有 10 个入口，
  eikonal 聊天后端直接使用 `boot.turn` 等系统；这是下一步加厚公开 API 的基础。

### 1.2 立案时看到的未完成面

静态盘点（2026-12-28；harness HEAD `247344a`；`tools/audit-native.py` 报
57 systems / 724 files / 166,980 lines）：

- I1 的 `getf` 在 allowlist 之外仍有 **4,556 处 / 691 文件**；
  [getf-boundary.md](../../../eikonal.harness/docs/getf-boundary.md) 承认
  `agent-preset-registry`、`agent-loop`、`commands`、`skill` 中的内部 plist
  仍可对象化。
- 619 个 `handler-case` 对 11 个 `restart-case` 形式；22 个可恢复 site、
  21 个具名 restart 中，大多数没有默认生产 handler；17 个 handler-case site
  仍在 review 桶。
- 332 个泛型中 209 个只有一个方法；生产代码没有 `define-method-combination`
  和 `:around`；MOP 基本只在配置 schema；以 condition 类型为特化器的泛型方法
  只有个位数。
- session event 类已存在，但 reader 仍保留 `(defmethod ... ((event cons)))`
  的 plist 回退；`runtime-context` 的 commit/input 仍是 plist；内部存在
  “对象 + plist”双表示。
- [agent-loop/src/index.lisp](../../../eikonal.harness/native/agent-loop/src/index.lisp)
  的同步实现带着删除 `await` 后的补偿形状（延迟 disposal、构造器内联启动等）；
  `nothing is awaited` 成为生命周期设计的前提。
- standard/minimal driver 的树仍按上游 bundle 的行/id/inject 形状组织；
  harness 配置仍扩同一种 JS schema 式组合器。
- eikonal 的
  [eikonal.chat.harness.asd](../../code/chat/harness/eikonal.chat.harness.asd)
  除 `api` 外还直接依赖 `boot.minimal`、`boot.standard-driver`、`boot.turn`、
  `native.session-persistence` 等内部系统。
- 文档与代码头仍大量以“与上游的差异”作为维护口径
  （`docs/PORT-DIFF.md`、模块头的 “Differences from the original”）。

数字是本次立案快照；开工先重跑，不把任何单一数字当成永久基线。

### 1.3 判断

按 harness 自定的 I1–I7，它已到“Lisp 化完成态”；按“充分利用 Lisp”看，则是
**定义面和部署面强、运行时数据表示与恢复协议深度偏弱、并发模型未利用**。
HN1 补的是后者，不回头重写前者。

## 2. 目标与非目标

### 2.1 目标

1. 先写一页原生契约：域对象、失败决策归属、执行模型、信任边界、公开 API 和
   仍需互操作的格式。
2. 把 condition/restart 从“错误分类 + 少数策略接缝”升级为宿主可参与的控制平面：
   模型请求失败、上下文超限、turn 预算耗尽等都能 signal，并由宿主选择 restart；
   默认仍是 fail-fast，决策被记录。
3. 内部只保留一种表示：对象在内部流动，plist/JSON 只出现在 wire codec；事件、
   commit/input、工具结果逐步收口。
4. 组合与配置回归 Lisp：可信组合在源码里编译，运行时只保留动态加载所需的树层；
   harness 配置由 CLOS/`defconfig` 驱动，schema 系统只为 LLM 工具参数保留 JSON
   Schema 生成职责。
5. eikonal 只依赖公开 API；编辑器可以直接操作对象、读取 restart、在失败现场恢复，
   并利用 live image 重定义定义面。
6. 审计和评测从“与 dsh 的差异”转为“原生不变量 + 能力/成本/恢复体验”；dsh
   继续作为对照和 importer。

### 2.2 非目标

- 不一次性重写 691 个条件类或 4,556 处 getf；按切片和模块收口。
- 不为“更 Lisp”而新增宏、CLOS、MOP 或方法组合。
- 不让不可信输入进入可执行 Lisp；保留配置读取的 `*read-eval* nil` 与
  “不 load、只 read”的边界。
- 不追求 Common Lisp 可移植性；SBCL + Linux + image 仍是明确范围。
- 不为没有并发需求的场景引入通用事件循环；执行模型按 3 节确认后再做。
- 不把 eikonal 侧的 CR1/RG1/PD1 或编辑/数学任务揉进 HN1；只在 HN1.1/HN1.2
  的接入边界上协调。

## 3. 设计决定（2026-12-29 作者确认按建议）

| 决定 | 选项 | 建议 | 影响 |
| :--- | :--- | :--- | :--- |
| 执行模型 | 保持同步 / agent 线程 + 命令邮箱 | 先确认 eikonal 是否需要回合中取消、流式重绘、多会话并行：需要则选线程；不需要则保持同步并删除等待移植补偿 | agent 生命周期、disposal、subagent、审批/恢复跨线程协议 |
| 公开 API | 继续让 eikonal 依赖 boot/native / 加厚 `api` 为唯一入口 | 加厚 [api](../../../eikonal.harness/api/src/index.lisp)，eikonal 只依赖 API | 聊天后端依赖面、版本稳定、未来替换实现 |
| 会话格式 | 继续演进 dsh JSONL / 原生版本化格式 | dsh JSONL 降为 importer/exporter；原生格式记录 typed event 与 restart 决策 | 持久化、迁移、是否还有外部消费者 |
| 配置校验 | 继续扩展 schema 组合器 / CLOS slot + `defconfig` | 工具参数 JSON Schema 保留；harness 自身配置由 CLOS/`defconfig` 生成校验 | `schema.lisp` 是否继续增长、配置契约 |
| 错误分类 | 每个上游错误 code 一个条件类 / 语义条件 + code 数据 | 只有处理或外部投影确实不同的失败才建类 | 条件类数量、错误投影与测试 |
| 组合方式 | 保留上游行树 / `defpreset`/`defharness` 宏 | 组合在源码编译期生成；行树只保留动态加载和 reload 所需部分，依赖顺序从服务元数据推导 | standard/minimal driver、loader、reload 测试 |

作者 2026-12-29 确认全部按建议执行。执行模型一项按 eikonal 现状判为需要：chat 有
回合中打断、live streaming 与多会话；因此选 agent 线程 + 命令邮箱，HN1.5 落地。
当前同步 `run-turn` 与 `start-turn` 线程包装保留为过渡，不再以等待移植补偿作为
生命周期前提。其余五项：API 加厚、dsh JSONL 降为 importer/exporter、harness 配置
用 CLOS/`defconfig`、语义条件类 + code 数据、源码级组合宏。

## 4. 切片

| 切片 | 内容 | 主要落点 | 依赖 / 并行 |
| :--- | :--- | :--- | :--- |
| HN1.0 原生契约与基线 | 写一页原生契约并记录本次 audit/静态计数；确认上表六项决定；冻结新的“上游一致性”需求 | harness `docs/`、本页 | 无；阻塞 HN1.5/HN1.6，以及 HN1.2 跨线程部分 |
| HN1.1 公开 API 加厚 | eikonal 聊天后端从 boot/native 收敛到 `api`；补 agent/session/tool/event/approval/recovery 对象级入口；HTTP host 只是适配层 | `api/src/index.lisp`、eikonal [eikonal.chat.harness.asd](../../code/chat/harness/eikonal.chat.harness.asd) 及其调用点 | 依赖 HN1.0 的 API 范围；可与 HN1.3 并行，API 不暴露临时 plist |
| HN1.2 条件/restart 控制平面 | 先做模型请求失败与 turn 预算耗尽：`restart-case` 建选项，`handler-bind` 由宿主装策略；eikonal 用 `compute-restarts` 展示选择；选中项写入 session 事件；默认 fail-fast | `native/llm`、`native/agent-loop`、`boot/turn`、`native/tools/src/recovery-policy.lisp`、eikonal 聊天交互 | 若 HN1.5 选线程，先约定 handler 所在线程与 UI 通信协议；与 HN1.3 在 agent-loop 约定文件边界 |
| HN1.3 单一内部表示 | 完成 event 对象化：移除 reader 的 cons 回退（decode 边界保留 raw）；为事件类特化 `handle-event`；runtime-context commit/input 对象化；优先降低 `agent-preset-registry`/`agent-loop`/`commands`/`skill` 的 getf | `native/session/src/event.lisp`、`native/agent-loop/src/runtime-context.lisp`、`native/session-persistence-jsonl` 等 | 依赖 HN1.0 的“对象内部、codec 边界”决定；可与 HN1.1 并行 |
| HN1.4 原生组合与配置 | standard/minimal driver 的上游行树改为原生组合宏/函数；依赖顺序从服务类元数据推导，避免类与行双声明；harness 配置改为 CLOS/`defconfig` 生成校验；保留工具参数 JSON Schema 与 reload 所需树层 | `boot/standard-driver/src/tree*.lisp`、`native/config`、`native/service`、`native/host/src/loader.lisp` | 依赖 HN1.0 的组合/信任决定；先定配置协议，避免与 HN1.2 同时改 loader |
| HN1.5 执行模型 | 按 HN1.0 决定：需要流式/可取消/多会话则改为 agent 线程 + 命令邮箱、subagent 子树、条件 handler 与 UI 跨线程对话；保持同步则删除等待移植补偿并写清同步契约 | `native/agent-loop/src/agent.lisp`、`index.lisp`、`native/host/src/fiber.lisp`、`boot/turn`、`native/subagent` | HN1.0 决定；大切片，建议 HN1.1–HN1.3 稳定后开 |
| HN1.6 会话格式 | dsh JSONL 降为 importer/exporter；定义原生版本化格式（s-expr 或保留 JSONL，按消费者决定），记录 typed event 与 restart 决策；旧 v3→v4 codec 只服务导入 | `session/session-format-*`、`native/session-persistence-jsonl`、`docs/` | 依赖 HN1.0 的格式/消费者决定；HN1.3 对象化后开工 |
| HN1.7 审计与评测 | `audit-native.py` 的 I1–I7 更新为原生不变量（双表示残留、restart 覆盖、配置 schema 范围、API 边界、reload/live-redefinition）；`PORT-DIFF` 与模块头“Differences from the original”停止作为日常约束；A/B 预算、任务集与重复试验归 HA1，本切片只处理 harness 内部审计与文档口径 | `tools/audit-native.py`、`docs/PORT-DIFF.md`、模块头 | 随各切片更新；不要求一次性清理全部旧头；与 HA1.0/HA1.1 协调 |

## 5. 实施记录

- 2026-12-28：立案。仅创建本任务页并登记索引；未改 `eikonal.harness` 或 eikonal
  生产代码。等待作者确认第 3 节的六项决定。
- 2026-12-29：作者确认第 3 节全部建议并按建议开工。完成 **HN1.0**：
  - 新增 `eikonal.harness/docs/native-contract.md` 并在
    `eikonal.harness/docs/README.md` 索引；写明域对象、失败决定归属、执行模型
    （agent 线程 + 命令邮箱，HN1.5 落地）、信任边界、公开 API、保留的互操作格式、
    源码级组合与配置校验口径。
  - 冻结“上游一致性”：dsh 只作语义参考与 JSONL importer/exporter；新增上游兼容
    需求必须证明外部消费者并作为显式格式工作记录，不再作为日常维护约束。
  - 2026-12-29 复跑基线（HEAD `247344a`）：`python3 tools/audit-native.py` 报
    57 systems / 724 files / 166,980 lines，I1 outside-allowlist getf 4,556
    sites / 691 files，I2 restart=22/resignal=251/codec=76/isolation=171/review=17，
    I3 context-get=9，I4 schemastery refs=0，I5 3/3，I6 save-lisp-and-die=1，
    I7 bench=13；`python3 tools/stats.py` 报 59 source / 119 tests、768 prod files、
    169,032 prod lines、getf 6,221。
  - 本切片只改 harness 文档与任务页，不改生产代码；HN1.1/1.2 待按切片推进。
- 2026-12-29：完成 **HN1.1**（公开 API 加厚）：
  - `eikonal.harness.api` 新增 `resolve-config`、`boot-tree`、`dispose-tree`、
    `resume-agent`、`turn-transcript`、`default-recovery-policy`；API 系统显式依赖
    minimal/standard driver，不再由宿主点名 boot 系统。API 测试更新到新导出面。
  - `eikonal.harness.api.values` 补齐宿主值：agent-loop/attachments/compaction/jobs/
    sessions/session-persistence/session-projection-cache/approval/working-directory
    服务名、settings/llm 符号、compaction 动作与结果访问器、
    `session-already-owned-error`、`manual-compaction-error` 族，以及
    `user-questions/request`、`approval/request` 事件符号；后两个事件符号由各自的
    native 包导出。
  - eikonal 聊天后端（backend/deployment/live-poll/live-stream/compact/delegation/
    tool-registration-platform/interaction）改为只经 `eikonal.harness.api` 与
    `.api.values` 使用 harness；`eikonal.chat.harness.asd` 去掉对
    boot.minimal / boot.standard-driver / boot.turn / native.session-persistence 的
    直接依赖。approval/user-questions 事件订阅不再用 `find-symbol` 查内部包名。
  - 验证：harness `eikonal.harness.api/tests` 97 项（API 86 + context 11）通过；boot.turn、boot.minimal、
    boot.standard-driver 测试系统通过；eikonal `make test` 388/0、`make smoke`
    25/0、`check-session-owned` 6/0、`check-merged-approval` OK、`tool-surface-check`
    OK。另跑 `check-approval-surface` 的唯一失败是既有的 `repair-verify` 覆盖缺口
    （24/25 工具入表），与本次依赖迁移无关，未改。
  - 同批复跑 `tools/audit-native.py`（源码含本仓同期 HA1.0 eval 改动）：
    57 systems / 724 files / 167,089 lines；I1 getf 6,156（outside 4,558 sites /
    691 files），I2–I7 与 HN1.0 复跑一致；`tools/stats.py`：768 prod files /
    169,141 prod lines / getf 6,223。
- 2026-12-29：完成 **HN1.2**（条件/restart 控制平面，先做模型请求失败与 turn 预算耗尽）：
  - harness：`native/agent-loop` 新增 `turn-budget-exhausted` condition 与
    `continue-turn` restart（可抬高 step/token/cost/wall 上限，无 handler 时仍以
    `:kind :budget` 收尾）；`provider-request-failed` 增加 `:attempt` 计数。
    `native/tools` 新增 `decide-model-request-recovery` /
    `decide-turn-budget-recovery`，`retry-transient-policy` 只自动重试 transient
    模型失败，`interactive-policy` 进 debugger，默认 fail-fast。
  - `boot/turn` 的 turn wrapper 对两种条件安装 `handler-bind`：调用策略、执行所选
    restart，并在执行前把决定写成 typed `:turn/recovery` session 事件（kind、
    decision、attempt、detail；decline 记 `FAIL-FAST`）。默认无 policy 时不安装
    handler，行为与事件都不变。
  - `api.values` 导出条件类/槽、restart 名、policy 类与 decision 泛型、事件构造器；
    eikonal 新 `code/chat/harness/harness-recovery.lisp` 提供聊天策略：用
    `compute-restarts` 取真实 restart 及 report，经既有提问面板让用户选，再交回
    harness 执行并记账。自动续跑额度（`EIKONAL_BUDGET_CONTINUE`）保留优先：额度
    内先 decline 以让 `RUN-TURN` 续段，额度用尽才提问；模型失败总是提问，无界面时
    按 fail-fast。改 `harness-live-stream` 的两处 `:recovery-policy` 接入。
  - 测试：harness 新增失败注入用例（无 policy 默认不变且无事件、transient 模型失败
    重试且记录、fail-fast 记录、policy 抬高预算续跑、host 直接 handler-bind 续跑）；
    `native.agent-loop` 2585 项、`native.tools` 主套件 2,285 项、LLM/session/title/boot 三档
    系统全通过。eikonal 新增 `check-recovery-policy` 14/0、`check-recovery-send`
    12/0（真实聊天后端：模型失败重试、预算续跑、决策进 session，并用 GUI 的
    `question-card-text` / `option-labels` 确认恢复请求画得出卡片与选项）；`make test`
    388/0、`make smoke` 25/0、`check-mode-prompt` 65/0、`check-mode-switch` 9/0、
    `check-session-owned` 6/0、`check-merged-approval` OK。
  - 文档与审计：`docs/recovery-policies.md`、`docs/condition-outcome.md`、
    `docs/native-architecture.md`、`docs/native-roadmap.md` 的 restart 口径更新为
    22 条唯一 restart / 27 个 clause / 12 个 `restart-case`；复跑 audit：
    57 systems / 724 files / 167,413 lines，I1 getf 6,162（outside 4,564 sites /
    691 files），I2–I7 其余不变；stats：768 prod files / 169,465 prod lines /
    getf 6,229。
  - 顺带修复 `native/tools/tests/recovery-policy.lisp`：补 `(in-suite tools-suite)`
    让它真正运行（此前缺 `in-suite`，恢复策略用例一直在套件外）；更新其过期审批
    夹具（调用必须带 agent）与 `let*` 作用域、restart 参数，并补上
    `call-with-tool-recovery` 审批 `:continue` 路径缺失的 `request-approval`
    包装函数。该文件现有用例全部通过，`native.tools/tests` 主套件 2,285 项。
- 2026-12-29：开始 **HN1.3**，先做 `runtime-context` 的 commit/decision input
  对象化（event reader 的 `cons` 回退尚未移除）：
  - `native/agent-loop/src/runtime-context.lisp` 新增 `system-prompt-node`、
    `system-prompt-commit`（message + surface-op + source-event-seqs）、
    `system-prompt-decision-input`（in-history + starts-series，构造器
    `make-system-prompt-decision-input`）与 `runtime-context-snapshot`；
    `system-prompt-projection-project` 返回 commit 对象并读 decision input 对象，
    `make-runtime-context-projection` / `%context-projection-follow` 用
    `event-message` 读 typed message，不再解 `event-data` 的 message plist。
  - `native/agent-loop/src/agent.lisp` 的 driver 改读 accessor；agent-loop 包导出
    commit/decision-input 类、accessor 与构造器。
  - `native/agent-loop/tests/system-prompt-projection.lisp` 改用对象与 accessor，
    并新增接口类型测试；`native.agent-loop` 2,592 项通过，全量 harness 测试
    `119/119` 系统通过。复跑 audit：57 systems / 724 files / 167,490 lines，
    I1 getf 6,148（outside 4,550 sites / 691 files），其余不变；stats：768 prod
    files / 169,542 prod lines / getf 6,215 / plist 2,433。
  - 这是 HN1.3 的第一段：`event.lisp` 中 typed reader 的 `cons` 回退、
    `handle-event` 分派特化、其余 getf 收口仍待继续。
- 2026-12-29：完成 HN1.3 第二段（typed event reader 单一表示）：
  - `native/session/src/event.lisp` 移除 `define-event` 生成的 slot/presence
    reader 的 `cons` 回退及 message reader 的 `cons` 回退；typed reader 只读
    `decode-event` 解出的对象。新增 `assistant-attempt` typed event
    （`assistant/attempt` 的 turn/step/stream），`message-event-turn` /
    `-step` / `-stream` 对它生效，subagent 与 token-meter 的 attempt 流读取走
    对象。
  - 内部 raw 边界收紧：session projection 的 listener 边界先 `decode-event`
    再 fold（`%drive`、`%build-cell`、`%advance-cell`），各 projection unit
    收到对象；inbox splice 对 `session-append` 返回的 wire event decode 后再读
    inserted；subagent activation/lifecycle 的 epoch 事件、session repair 的
    loaded log、goal-round-driver/shell-fence/runtime-context listener、compaction
    region、deepseek acceptance scan、session store fork 检查都在读 typed 字段前
    decode。对应测试夹具改成 decoded events，并修了 `fold-request-header`、
    `assistant-output`、consumed-work 与直接 projection apply 的夹具。
  - 验证：全量 harness `119/119` 系统通过；audit 57 systems / 724 files /
    167,480 lines，I1 getf 6,148（outside 4,550 sites / 691 files），I2–I7 不变；
    stats 768 prod files / 169,532 prod lines / getf 6,215 / plist 2,433；
    `docs/reference/eikonal.harness.native.session.md` 已重生成。
  - HN1.3 余项：`handle-event` 分派特化与其余 getf 收口；envelope 访问器仍可在
    codec 边界读 wire plist。
- 2026-12-29：完成 HN1.3 的 `handle-event` 分派：
  - `define-event` 为每个事件类生成 `handle-event` 方法；`handle-event` 新增
    `cons` 方法，在 decode 边界先 `decode-event` 再交给 handler，handler 总是
    拿到 typed event；message 类与未知事件由 `session-event` 默认方法覆盖。
    `native/session/tests/event.lisp` 增加 raw plist 入口用例。
  - session projection、runtime-context、goal-round-driver、shell fence 的
    `session/event` listener 改用 `handle-event`，不再各自 `decode-event`；
    inbox/repair/store 等本地边界仍显式 decode。
  - 验证：全量 harness `119/119` 系统通过；audit 57 systems / 724 files /
    167,499 lines，I1 getf 6,148（outside 4,550 sites / 691 files），其余不变；
    stats 768 prod files / 169,551 prod lines / getf 6,215 / plist 2,433。
  - HN1.3 余项：优先降低 `agent-preset-registry`/`agent-loop`/`commands`/`skill`
    的 getf。类级 `handle-event` 方法目前统一调用 handler，类特定行为需要时再加。
- 2026-12-29：HN1.3 getf 收口，先做 `agent-instructions` 的状态记录：
  - `InstructionVersionState`、`InstructionVersionUpdate`、
    `InstructionBaselineState` 改为对象，版本缓存、baseline 构造与 reconcile
    路径改用 accessor；change 与渲染项仍是 plist，保持消息源里的 wire 形状。
  - 测试夹具改用对象构造器与 accessor；`agent-preset-registry/tests` 156 项通过。
  - 验证：全量 harness `119/119` 系统通过；audit 57 systems / 724 files /
    167,600 lines，I1 getf 6,131（outside 4,533 sites / 691 files），其余不变；
    stats 768 prod files / 169,652 prod lines / getf 6,198 / plist 2,428。
  - HN1.3 余项：继续降低 `agent-preset-registry`/`agent-loop`/`commands`/`skill`
    的 getf，优先 change、渲染项、文件记录与 plan-mode 状态记录。
- 2026-12-29：HN1.3 getf 收口，继续对象化 instruction change：
  - 新增 `InstructionChange` 类及 action/scope/path/digest accessor；change 与
    版本/baseline 记录一起移到新的 `instructions-records.lisp`，让记录定义先于
    render 加载。
  - baseline 状态、reconcile、可见变更与替换逻辑改用 change 对象；消息源的
    `:changes` 与渲染输出在边界用 `instruction-change-plist` /
    `%as-instruction-change` 编解码，`render-instruction-changes` 入口同时接受
    plist 与对象。
  - 测试夹具改用对象构造器与 accessor；`agent-preset-registry/tests` 156 项、
    全量 harness `119/119` 系统通过。验证：audit 57 systems / 725 files /
    167,689 lines，I1 getf 6,103（outside 4,505 sites / 692 files），其余不变；
    stats 769 prod files / 169,741 prod lines / getf 6,170 / plist 2,425。
  - HN1.3 余项：继续降低 `agent-preset-registry`/`agent-loop`/`commands`/`skill`
    的 getf，优先渲染项、文件记录与 plan-mode 状态记录。
- 2026-12-29：HN1.3 getf 收口，对象化 instruction 文件记录：
  - 新增 `InstructionFile`/`LoadedInstructionFile`（绝对/显示路径、target、
    version、size、chain、content）与 `InstructionTruncation`，accessor 取代
    discovery、读取、render 与 state 路径上的 getf；发现/探测/加载与渲染输出
    都返回对象。
  - 修复 unavailable probe 在可见状态已移除时继续穿透到 nil 文件的问题：该
    scope 现在直接跳过；`agent-instructions` 测试的 unavailable 用例覆盖此路径。
  - 验证：`agent-preset-registry/tests` 156 项、全量 harness `119/119` 系统通过
    （`terminal-bash` 一次偶发失败，单跑与复跑均通过）；audit 57 systems / 725
    files / 167,809 lines，I1 getf 6,046（outside 4,448 sites / 692 files）；
    stats 769 prod files / 169,861 prod lines / getf 6,113 / plist 2,414。
  - HN1.3 余项：继续降低 `agent-preset-registry`/`agent-loop`/`commands`/`skill`
    的 getf，优先渲染结果/项记录与 plan-mode 状态记录。
- 2026-12-29：HN1.3 getf 收口扩展到 `native/skill`：
  - skill-filesystem 的 root、directory entry、locator、原始文本、解析文档与
    已解析 skill 记录改为类，`skill-filesystem-records.lisp` 在 yaml/index 之前
    加载；provider 扫描与加载路径改用 accessor，`parse-frontmatter` 的公开
    plist 输出保持不变，只在内部解码为 `frontmatter-document`。
  - 验证：`native.skill` 与 `native.skill/skill-filesystem` 两套测试、全量
    harness `119/119` 系统通过；audit 57 systems / 726 files / 167,929 lines，
    I1 getf 6,009（outside 4,411 sites / 693 files），其余不变；stats 770 prod
    files / 169,981 prod lines / getf 6,076 / plist 2,401。
  - HN1.3 余项：继续降低 `agent-preset-registry`/`agent-loop`/`commands`/`skill`
    的 getf，优先 `agent-loop`/`commands` 的内部请求与 plan-mode 记录，以及
    `agent-preset-registry` 的渲染结果记录。
- 2026-12-29：完成 HN1.3 收尾并结束本切片：
  - 新增 `InstructionRenderItem` 与 `InstructionBaselineSet`；state 构造渲染项、
    load-baseline 结果改用对象，render 入口保持接受 plist 项，
    `render-instruction-changes` 内部按对象处理；公开渲染结果仍是 plist 信封。
  - HN1.3 完成判定：event reader 单一表示、`handle-event` 分派、runtime-context
    commit/input 对象化，以及 `agent-preset-registry`/instructions 与 skill 的
    getf 收口完成。`agent-loop` 余下 getf 在 pre-step decision、model
    prepared-call、request/header、inbox projection state 等跨 seam 或持久 wire
    形状上；`commands` 的 plan-mode state 是持久 projection state；这些随
    HN1.4/HN1.5/HN1.6 的协议对象化处理，不在 HN1.3 硬改。
  - 验证：`agent-preset-registry/tests` 156 项、全量 harness `119/119` 系统通过；
    audit 57 systems / 726 files / 167,985 lines，I1 getf 5,996（outside 4,398
    sites / 693 files）；stats 770 prod files / 170,037 prod lines / getf 6,063 /
    plist 2,395。
  - 下一步：HN1.4，native 组合与配置。
- 2026-12-29：开始 **HN1.4**，先收口 minimal driver 的行注入：
  - `boot/minimal` 的行树去掉全部 `:inject`，各节点构造器把依赖写入服务实例的
    `:dependencies`；loader 在依赖未挂载时把行置 pending 并重试。host 新增 bundle
    行按服务依赖调度的用例，minimal 测试固定行树无 `:inject` 且 agent-registry
    的依赖为 session-projections。
  - 记录边界：尝试把依赖提升到 `define-service` 类默认值后，只挂部分服务的单测
    fixture 全部要求生产 seam（多套系统失败），因此本轮保留驱动节点传入实例元数据；
    类/组合元数据分离与 standard driver 迁移留待下一步。
  - 验证：`boot.minimal`、`native.host` 与全量 harness `119/119` 系统通过；audit
    57 systems / 726 files / 168,000 lines，I1 getf 5,996（outside 4,398 sites /
    693 files），其余不变；stats 770 prod files / 170,052 prod lines / getf 6,063 /
    plist 2,395。
  - HN1.4 余项：standard driver 行树同样去掉 `:inject`；确定类/组合元数据分离；
    driver 配置迁到 CLOS/`defconfig`；源码级组合面与动态加载/reload 树层。
- 2026-12-29：HN1.4 配置迁移，两个 driver 的配置视图改为 `defconfig`：
  - `boot/minimal` 的 `minimal-config` 与 `boot/standard-driver` 的
    `driver-config` 由 defstruct 改为 `defconfig` 生成的 CLOS 类；非空字符串、
    可选字符串、端口/权限模式、绝对路径列表等约束用 deftype 表达，
    `resolve-config` 构造视图即完成校验，删除手写检查与 closed-set 依赖。
  - 公开 `resolve-config` 仍返回组合用 plist（API/eikonal 边界迁移留待后续）；
    组合元数据（`:extra-rows`/`:patches`、策略覆盖）由视图过滤掉。
  - 测试改为断言 `defconfig` 生成的 `config-type-error`；`boot.minimal`、
    `boot.standard-driver`、API 测试与全量 harness `119/119` 系统通过。audit
    57 systems / 726 files / 168,007 lines，I1 getf 5,977（outside 4,379 sites /
    693 files）；stats 770 prod files / 170,059 prod lines / getf 6,044 /
    plist 2,395。
  - HN1.4 余项：standard driver 行树同样去掉 `:inject`；确定类/组合元数据分离；
    评估 `resolve-config` 公开边界是否直接返回 CLOS 配置；源码级组合面与动态
    加载/reload 树层。
- 2026-12-29：HN1.4 standard driver 的 host face 开始迁移：
  - `boot/standard-driver` 的 host 行树中 `agent`、`sandbox-policy`、
    `llm-retry`、`tools`、`tool-executor-native`、`llm-deepseek`、`agent-loop`
    去掉 `:inject`，对应节点构造器把依赖写入服务实例元数据；standard driver
    测试断言这些行无 `:inject`，并检查 `agent-registry` 与 `tool-runtime` 的
    `service-dependencies` 来自实例元数据。
  - 验证：`boot.standard-driver` 与全量 harness `119/119` 系统通过；audit 57
    systems / 726 files / 168,014 lines，I1 getf 5,977（outside 4,379 sites /
    693 files）；stats 770 prod files / 170,066 prod lines / getf 6,044 /
    plist 2,395。
  - HN1.4 余项：standard driver 其余 host 行与 agent face（含 preset 依赖聚合）
    迁移；类/组合元数据分离；公开配置对象边界；组合宏与动态加载/reload 树层。
- 2026-12-29：HN1.4 standard driver host face 收尾：
  - 其余 host 行去掉 `:inject`，对应节点构造器把依赖写入服务实例元数据；
    `permission` 是已知例外——`permission-preset-service` 在构造期校验必需的
    构造参数，因此该行暂留 `:inject`，已在代码与测试中标注。
  - standard driver 测试断言 host 行除 `permission` 外均无 `:inject`，并检查
    `agent-registry`/`tool-runtime` 的 `service-dependencies`。
  - 验证：`boot.standard-driver` 与全量 harness `119/119` 系统通过；audit 57
    systems / 726 files / 168,051 lines，I1 getf 5,977（outside 4,379 sites /
    693 files）；stats 770 prod files / 170,103 prod lines / getf 6,044 /
    plist 2,395。
  - HN1.4 余项：agent face（含 preset 依赖聚合）；把 `permission` 服务构造期检查
    移到 activation，或让 loader 在构造前获知依赖；类/组合元数据分离；公开配置
    对象边界；组合宏与动态加载/reload 树层。
- 2026-12-29：HN1.4 standard driver 的 agent face 依赖迁移：
  - 新增 `+agent-node-dependencies+` 节点依赖表（agent 节点符号到依赖名），节点
    构造器把同一份依赖写入服务实例元数据；`agent-face-dependencies` 改为读取该
    表，preset 行仍声明由它推导出的 root 服务 union。
  - agent rows（含 `persona` 与 `tool-todo`）全部移除 `:inject`；standard driver
    测试断言 agent rows 无 `:inject`，并检查 preset union 包含
    `tool-runtime`/`system-prompt`、排除 compaction 与 tool-result-pruner。
  - 验证：`boot.standard-driver` 与全量 harness `119/119` 系统通过；audit 57
    systems / 726 files / 168,111 lines，I1 getf 5,980（outside 4,382 sites /
    693 files），其余不变；stats 770 prod files / 170,163 prod lines / getf 6,047 /
    plist 2,395。
  - HN1.4 余项：把节点依赖表收进服务类/组合元数据；`permission` 构造期依赖；
    公开配置对象边界；preset 计算注入与动态加载/reload 树层；组合宏。
- 2026-12-29：HN1.4 处理 standard driver host face 的最后一个例外：
  - `permission-preset-service` 的依赖与配置校验从 `INITIALIZE-INSTANCE` 移到
    `ACTIVATE` 开头；standard driver 的 `permission` 行去掉最后一个 `:inject`，
    host face 所有行都改由服务实例依赖调度。
  - standard driver 测试改为断言全部 host 行无 `:inject`。
  - 验证：`native.commands`、`boot.standard-driver`（10/10）与全量 harness
    `119/119` 系统通过；audit 57 systems / 726 files / 168,106 lines，I1 getf
    5,980（outside 4,382 sites / 693 files），其余不变；stats 770 prod files /
    170,158 prod lines / getf 6,047 / plist 2,395。
  - HN1.4 余项：节点依赖表收进服务类/组合元数据；preset 计算注入与动态加载/
    reload 树层；公开配置对象边界；组合宏。
- 2026-12-29：HN1.4 收尾 standard driver 的 preset 行计算注入：
  - `%agent-preset-integration-service` 构造器把 `agent-presets` 服务与
    `agent-face-dependencies` 的并集写入服务实例依赖；`preset-standard` 行去掉
    计算出的 `:inject`，standard driver 的 host/agent/preset 行树均无 `:inject`。
  - standard driver 测试补 preset 行无 `:inject` 的断言；全量 harness `119/119`
    系统通过。audit 57 systems / 726 files / 168,108 lines，I1 getf 5,980
    （outside 4,382 sites / 693 files）；stats 770 prod files / 170,160 prod lines /
    getf 6,047 / plist 2,395。
  - HN1.4 余项：节点依赖表收进服务类/组合元数据；公开配置对象边界；组合宏；
    动态加载/reload 树层。
- 2026-12-29：HN1.4 开始把模块配置迁到 `defconfig`（shell-env）：
  - `shell-env` 的可选 `:dsh-home` 配置改由 `defconfig` 生成
    `shell-env-config`/`make-shell-env-config` 校验；服务构造器只接受配置对象，
    standard driver 的 host/agent 节点在组合层把行 plist 转成对象。
  - 删除 `+config-schema+`/`validate-config`；shell-env 测试新增非法类型与未知
    字段的拒绝断言，shell-env 与 tool-bash fixture 改为传配置对象。
  - 验证：`native.shell/shell-env/tests`、`native.tool-bundle/tool-bash/tests`、
    `boot.standard-driver` 与全量 harness `119/119` 系统通过；audit 57 systems /
    726 files / 168,096 lines，I1 getf 5,979（outside 4,381 sites / 693 files）；
    stats 770 prod files / 170,148 prod lines / getf 6,046 / plist 2,394。
  - HN1.4 余项：节点依赖表收进服务类/组合元数据；其余模块配置继续迁
    `defconfig`；公开配置对象边界；组合宏；动态加载/reload 树层。
- 2026-12-29：HN1.4 继续迁模块配置：`sandbox-policy` 的 `:mode`/
  `:workspace-root`/`:extra-roots` 改由 `defconfig` 生成 `sandbox-policy-config`
  校验（mode 关键字闭集、workspace-root 可选字符串、extra-roots 接受 list 或
  vector）；服务构造读配置对象并强制 workspace root 绝对；删除旧的
  `+mode-schema+`/`+config-schema+`/`validate-config`/`resolve-configuration`。
  standard 与 minimal driver 的节点、sandbox-policy testkit 在组合层把行 plist
  转成对象；全量 harness `119/119` 系统通过。audit 57 systems / 726 files /
  167,818 lines，I1 getf 5,933（outside 4,335 sites / 693 files）；stats 770 prod
  files / 169,887 prod lines / getf 6,000 / plist 2,367。
  - HN1.4 余项：节点依赖表收进服务类/组合元数据；其余模块配置继续迁
    `defconfig`；公开配置对象边界；组合宏；动态加载/reload 树层。
- 2026-12-29：HN1.4 继续迁模块配置：`user-approval` 的 `:policy`
  （`(:member :ask :never)`，默认 `:ask`）改由 `defconfig` 生成 `approval-config`
  校验；服务读配置对象，`%effective-policy` 用 `approval-config-policy`；删除旧的
  `+policy-schema+`/`+config-schema+`/`validate-config`/`resolve-configuration` 与
  构造期校验。permission-presets 读取审批默认策略改走 `approval-config-policy`。
  standard driver 的 host/agent 节点与各测试/scenario 夹具在组合层把行 plist 转成
  配置对象；全量 harness `119/119` 系统通过。audit 57 systems / 726 files /
  167,828 lines，I1 getf 5,938（outside 4,340 sites / 693 files）；stats 770 prod
  files / 169,895 prod lines / getf 6,005 / plist 2,368。
  - HN1.4 余项：节点依赖表收进服务类/组合元数据；其余模块配置继续迁
    `defconfig`；公开配置对象边界；组合宏；动态加载/reload 树层。
- 2026-12-29：HN1.4 继续迁模块配置：`tool-workflow-sequential` 的
  `:tool-name` 与 `:provider`（非空字符串）改由 `defconfig` 生成
  `tool-workflow-sequential-config` 校验；注册函数与 tool definition 读配置对象；
  standard driver 的 hosted 节点与 scenario 夹具构造对象；删除旧的
  `+config-schema+`/`resolve-config`。在 tool-workflow 测试中补该配置类的默认值、
  显式值与空字符串拒绝断言；全量 harness `119/119` 系统通过。audit 57 systems /
  726 files / 167,860 lines，I1 getf 5,940（outside 4,342 sites / 693 files）；
  stats 770 prod files / 169,925 prod lines / getf 6,007 / plist 2,369。
  - HN1.4 余项：节点依赖表收进服务类/组合元数据；其余模块配置继续迁
    `defconfig`；公开配置对象边界；组合宏；动态加载/reload 树层。
- 2026-12-29：HN1.4 继续迁模块配置：`storage-domain` 的必填 `:backend` 与
  `:routes`（字符串 plist）改由 `defconfig` 生成 `storage-domain-config` 校验；
  facility 的 `%facility-route` 改读配置对象；删除旧的 `+config-schema+`/
  `validate-config`/`resolve-config`。standard driver 的 host/agent 节点、
  storage-domain 与 session-projection 测试夹具在组合层把行 plist 转成对象；
  storage-domain 的 `build-harness` helper 因 defconfig 重复键后出现者覆盖，
  改为把默认值放在显式配置之前以保持显式配置优先。全量 harness `119/119` 系统
  通过。audit 57 systems / 726 files / 167,859 lines，I1 getf 5,944（outside
  4,346 sites / 693 files）；stats 770 prod files / 169,921 prod lines / getf 6,011 /
  plist 2,371。
  - HN1.4 余项：节点依赖表收进服务类/组合元数据；其余模块配置继续迁
    `defconfig`；公开配置对象边界；组合宏；动态加载/reload 树层。
- 2026-12-29：HN1.4 继续迁模块配置：`credentials-local` 的可选 `:path` 与
  `:dsh-home` 改由 `defconfig` 生成 `credentials-local-config` 校验；服务
  activate 与 `resolve-spec` 读配置对象；删除旧的 `+config-schema+`/
  `validate-config`/`%resolve-configuration`。standard driver 的 host/agent 节点
  与 credentials 测试夹具在组合层把行 plist 转成对象，resolve-spec 测试改传对象；
  全量 harness `119/119` 系统通过。audit 57 systems / 726 files / 167,871 lines，
  I1 getf 5,946（outside 4,348 sites / 693 files）；stats 770 prod files /
  169,933 prod lines / getf 6,013 / plist 2,372。
  - HN1.4 余项：节点依赖表收进服务类/组合元数据；其余模块配置继续迁
    `defconfig`；公开配置对象边界；组合宏；动态加载/reload 树层。
- 2026-12-29：HN1.4 继续迁模块配置：`web` runtime 的 `:search-provider`/
  `:fetch-provider` 改由 `defconfig` 生成 `web-config` 校验（可选字符串）；服务
  activate 读配置对象并保留环境回退；删除旧的 `+config-schema+`/`validate-config`/
  `%resolve-config`。standard driver 的 host/agent 节点与 web testkit、测试 mount
  helper 在组合层把行 plist 转成对象；全量 harness `119/119` 系统通过。audit
  57 systems / 726 files / 167,875 lines，I1 getf 5,948（outside 4,350 sites /
  693 files）；stats 770 prod files / 169,937 prod lines / getf 6,015 / plist 2,373。
  - HN1.4 余项：节点依赖表收进服务类/组合元数据；其余模块配置继续迁
    `defconfig`；公开配置对象边界；组合宏；动态加载/reload 树层。
- 2026-12-29：HN1.4 继续迁模块配置：`tool-workflow` 的 `:tool-name` 与
  `:max-result-chars` 改由 `defconfig` 生成 `tool-workflow-config` 校验（结果上限
  为不小于 1 的数值）；服务与 `workflow-tool-definition` 读配置对象；删除旧的
  `+config-schema+`/`resolve-tool-workflow-config`。standard driver 的 hosted 节点
  与测试 mount helper 在组合层把行 plist 转成对象。
  - 顺带修复 `native.config` 的条件报告：`make-condition`/`error` 路径不运行
    `initialize-instance :after`，导致 `config-type-error`/`config-missing-field`/
    `config-unknown-field` 只报告默认消息；现在由 `config-error-message` 的专用
    方法按字段生成小写字段名的消息，并补配置测试断言字段名出现在报告中。
  - 验证：全量 harness `119/119` 系统通过。audit 57 systems / 726 files / 167,884
    lines，I1 getf 5,950（outside 4,352 sites / 693 files）；stats 770 prod files /
    169,945 prod lines / getf 6,017 / plist 2,374。
  - HN1.4 余项：节点依赖表收进服务类/组合元数据；其余模块配置继续迁
    `defconfig`；公开配置对象边界；组合宏；动态加载/reload 树层。
- 2026-12-29：HN1.4 继续迁模块配置：`working-directory` 的可选
  `:default-directory` 改由 `defconfig` 生成 `working-directory-config` 校验；
  服务 activate 读配置对象，并在注册前用专用条件
  `working-directory-not-absolute-error` 拒绝相对路径（此前遗留为
  `validation-error`）；删除旧的 `+config-schema+`/`validate-config`/
  `%resolve-config`。standard driver 的 host/agent 节点、workspace 测试、tool-fs/
  tool-working-directory/ptc 测试与 scenario 夹具在组合层把行 plist 转成对象；
  全量 harness `119/119` 系统通过。audit 57 systems / 726 files / 167,882 lines，
  I1 getf 5,955（outside 4,357 sites / 693 files）；stats 770 prod files /
  169,943 prod lines / getf 6,022 / plist 2,376。
  - HN1.4 余项：节点依赖表收进服务类/组合元数据；其余模块配置继续迁
    `defconfig`；公开配置对象边界；组合宏；动态加载/reload 树层。
- 2026-12-29：HN1.4 继续迁模块配置：`spill-policy` 的 `:max-inline-tokens`
  改由 `defconfig` 生成 `spill-policy-config` 校验（可选数字，默认 NIL 即禁用
  保留）；`register-spill-policy` 与服务 activate 读配置对象，非负整数检查仍保留
  以维持自定义错误；删除旧的 `+config-schema+`/`check-config`/
  `resolve-spill-policy-config`。standard driver 的 host/agent 节点在组合层把行
  plist 转成对象，spill-policy 测试 mount helper 改传对象；全量 harness `119/119`
  系统通过。audit 57 systems / 726 files / 167,896 lines，I1 getf 5,957（outside
  4,359 sites / 693 files）；stats 770 prod files / 169,955 prod lines / getf 6,024 /
  plist 2,378。
  - HN1.4 余项：节点依赖表收进服务类/组合元数据；其余模块配置继续迁
    `defconfig`；公开配置对象边界；组合宏；动态加载/reload 树层。
- 2026-12-29：HN1.4 继续迁模块配置：`tool-subagent-control` 的
  `:send-message-tool-name`/`:interrupt-agent-tool-name` 与 `list_agents` 的
  `:tool-name` 改由 `defconfig` 生成两个配置类校验；apply 函数在缺省 config 时
  构造默认对象，服务与 standard driver 的 hosted 节点在组合层把行 plist 转成
  对象；subagent testkit 也在构造服务前转对象；删除旧的 `+config-schema+`/
  `+list-agents-config-schema+` 与两个 resolve 函数。全量 harness `119/119` 系统
  通过；audit 57 systems / 726 files / 167,906 lines，I1 getf 5,958（outside
  4,360 sites / 693 files）；stats 770 prod files / 169,965 prod lines / getf 6,025 /
  plist 2,379。
  - HN1.4 余项：节点依赖表收进服务类/组合元数据；其余模块配置继续迁
    `defconfig`；公开配置对象边界；组合宏；动态加载/reload 树层。
- 2026-12-29：HN1.4 继续迁模块配置：`persona` 的 `:prefix`/`:suffix`/`:complete`/
  `:include-runtime-context` 改由 `defconfig` 生成 `persona-config` 校验；服务与
  `register-persona` 读配置对象，runtime-context 的 presence 回退改为配置默认值；
  删除旧的 `+config-schema+`/`check-config`；standard driver 的 hosted 与显式节点
  在组合层把行 plist 转成对象，persona 测试 mount helper 与直接 register 用例改传
  对象。顺带移除 `persona-index.lisp` 生产代码中每注册一次就向 `*error-output*`
  打印 `PERSONA prompts=...` 的遗留调试输出；全量 harness `119/119` 系统通过。
  audit 57 systems / 726 files / 167,913 lines，I1 getf 5,964（outside 4,366 sites /
  693 files）；stats 770 prod files / 169,968 prod lines / getf 6,031 / plist 2,383。
  - HN1.4 余项：节点依赖表收进服务类/组合元数据；其余模块配置继续迁
    `defconfig`；公开配置对象边界；组合宏；动态加载/reload 树层。
- 2026-12-29：HN1.4 继续迁模块配置：`tool-present` 的 `:max-files` 改由
  `defconfig` 生成 `tool-present-config` 校验（默认 8）；服务 activate 读配置
  对象，正整数检查仍保留以维持 `TOOL-PRESENT-CONFIG-ERROR`；删除旧的
  `+config-schema+`/`validate-config`/`%config-field`。standard driver 的 hosted
  与显式节点在组合层把行 plist 转成对象，测试 mount helper 与直接调用
  `apply-tool-present` 的用例改传对象；全量 harness `119/119` 系统通过。audit
  57 systems / 726 files / 167,925 lines，I1 getf 5,968（outside 4,370 sites /
  693 files）；stats 770 prod files / 169,980 prod lines / getf 6,035 / plist 2,384。
  - HN1.4 余项：节点依赖表收进服务类/组合元数据；其余模块配置继续迁
    `defconfig`；公开配置对象边界；组合宏；动态加载/reload 树层。
- 2026-12-29：HN1.4 继续迁模块配置：`tool-skill` 的
  `:catalog-description-max-length` 改由 `defconfig` 生成 `tool-skill-config`
  校验（默认 500）；`register-tool-skill` 与 service activate 读配置对象，正整数
  且不低三的语义检查仍保留以维持自定义错误；删除旧的
  `+config-schema+`/`validate-config`/`resolve-tool-skill-config`。standard driver
  的 hosted 与显式节点在组合层把行 plist 转成对象，测试 mount helper 改传对象；
  全量 harness `119/119` 系统通过。audit 57 systems / 726 files / 167,938 lines，
  I1 getf 5,969（outside 4,371 sites / 693 files）；stats 770 prod files /
  169,993 prod lines / getf 6,036 / plist 2,385。
  - HN1.4 余项：节点依赖表收进服务类/组合元数据；其余模块配置继续迁
    `defconfig`；公开配置对象边界；组合宏；动态加载/reload 树层。
- 2026-12-29：HN1.4 继续迁模块配置：`spill-local` 的 `:root` 与
  `:cleanup-period-days` 改由 `defconfig` 生成 `local-spill-store-config`
  校验（root 可选字符串，清理天数非负整数默认 30）；服务 activate 直接读配置
  对象，standard driver 的 host/agent 节点在组合层把行 plist 转成对象；删除旧的
  `+config-schema+`/`validate-config`/`resolve-configuration`。spill-local 测试
  改为配置对象构造并在配置边界断言非法清理天数；全量 harness `119/119` 系统
  通过。audit 57 systems / 726 files / 167,963 lines，I1 getf 5,971（outside
  4,373 sites / 693 files）；stats 770 prod files / 170,018 prod lines / getf 6,038 /
  plist 2,387。
  - HN1.4 余项：节点依赖表收进服务类/组合元数据；其余模块配置继续迁
    `defconfig`；公开配置对象边界；组合宏；动态加载/reload 树层。
- 2026-12-29：HN1.4 继续迁模块配置：`skill-registry` 的
  `:collect-cache-max-entries` 改由 `defconfig` 生成 `skill-registry-config`
  校验（默认 128）；服务 initialize 直接读配置对象，正数语义检查仍保留以维持
  自定义错误；删除旧的 `+config-schema+`/`validate-config`。skill testkit 与
  standard driver 的 host/agent 节点在组合层把行 plist 转成对象；测试 fixture
  改用配置对象；全量 harness `119/119` 系统通过。audit 57 systems / 726 files /
  167,978 lines，I1 getf 5,973（outside 4,375 sites / 693 files）；stats 770 prod
  files / 170,033 prod lines / getf 6,040 / plist 2,388。
  - HN1.4 余项：节点依赖表收进服务类/组合元数据；其余模块配置继续迁
    `defconfig`；公开配置对象边界；组合宏；动态加载/reload 树层。
- 2026-12-29：HN1.4 继续迁模块配置：`storage-json` 的必填 `:root` 改由
  `defconfig` 生成 `storage-json-config` 校验；服务 activate 直接读配置对象的
  root，standard driver 的 host/agent 节点在组合层把行 plist 转成对象；删除旧的
  `+config-schema+`/`validate-config`/`resolve-configuration`。storage 与
  session-projection 测试 fixture 改为传配置对象；全量 harness `119/119` 系统
  通过。audit 57 systems / 726 files / 167,984 lines，I1 getf 5,974（outside
  4,376 sites / 693 files）；stats 770 prod files / 170,036 prod lines / getf 6,041 /
  plist 2,389。
  - HN1.4 余项：节点依赖表收进服务类/组合元数据；其余模块配置继续迁
    `defconfig`；公开配置对象边界；组合宏；动态加载/reload 树层。
- 2026-12-29：HN1.4 继续迁模块配置：`subagent-spawn-in-process` 与
  `subagent-fork-in-process` 的 `:provider-name` 改由 `defconfig` 生成配置类
  校验（默认 `"spawn"`/`"fork"`）；服务与 apply 函数读配置对象，standard driver
  的 agent face 节点在组合层把行 plist 转成对象；删除旧的
  `+config-schema+`/`validate-config`/`resolve-...-config`。测试改为断言默认值、
  显式名称与非法类型在配置对象构造时拒绝；全量 harness `119/119` 系统通过。
  audit 57 systems / 726 files / 168,000 lines，I1 getf 5,975（outside 4,377
  sites / 693 files）；stats 770 prod files / 170,052 prod lines / getf 6,042 /
  plist 2,390。
  - HN1.4 余项：节点依赖表收进服务类/组合元数据；其余模块配置继续迁
    `defconfig`；公开配置对象边界；组合宏；动态加载/reload 树层。
- 2026-12-29：HN1.4 继续迁模块配置：`tool-bash` 的
  `:enable-run-in-background` 改由 `defconfig` 生成 `tool-bash-config` 校验；
  服务、`register-bash`/`bash-tool` 读配置对象，agent face 的 hosted 与显式
  节点在组合层把行 plist 转成对象；删除旧的 `+config-schema+`/`check-config` 与
  presence 回退。测试改为断言默认值、显式关闭及非法类型在配置对象构造时拒绝；
  全量 harness `119/119` 系统通过。audit 57 systems / 726 files / 168,046 lines，
  I1 getf 5,977（outside 4,379 sites / 693 files）；stats 770 prod files /
  170,098 prod lines / getf 6,044 / plist 2,392。
  - HN1.4 余项：节点依赖表收进服务类/组合元数据；其余模块配置继续迁
    `defconfig`；公开配置对象边界；组合宏；动态加载/reload 树层。
- 2026-12-29：HN1.4 继续迁模块配置：`session-log-deepseek` 的 `enabled` 布尔
  配置改由 `defconfig` 生成 `session-log-deepseek-config` 校验；服务与
  `apply-session-log-deepseek` 读取配置对象，standard driver 的 host/agent
  节点在组合层把行 plist 转成对象；删除旧的 `+config-schema+`/`validate-config`/
  `resolve-session-log-deepseek-config`。测试改为断言默认值、显式关闭与非法类型
  在组合构造时拒绝；全量 harness `119/119` 系统通过。audit 57 systems / 726 files /
  168,072 lines，I1 getf 5,978（outside 4,380 sites / 693 files）；stats 770 prod
  files / 170,124 prod lines / getf 6,045 / plist 2,393。
  - HN1.4 余项：节点依赖表收进服务类/组合元数据；其余模块配置继续迁
    `defconfig`；公开配置对象边界；组合宏；动态加载/reload 树层。
- 2026-12-29：修复 HN1.4 配置迁移引出的聊天输入报错：
  - 症状：聊天界面发送消息后返回
    `configuration field extra-roots expects absolute-root-list, got #(...)`。
  - 根因：eikonal 在交给树前把 `:extra-roots` 折成 vector（loader 与
    sandbox-policy 需要），但建/续 agent 时又把这份 config 交回
    `eikonal.harness.api:open-session`；`standard-driver` 的 `driver-config`
    用 `absolute-root-list` 校验，旧定义只接受 list。
  - 改法：`absolute-root-list` 同时接受 list 或 vector（元素仍必须是非空绝对路径
    字符串）；standard-driver 测试补 vector 接受与相对路径拒绝用例，eikonal 注释
    同步；删除旧的 `+config-schema+` 等不变。
  - 验证：standard-driver 测试通过，harness 全量 `119/119` 系统通过；eikonal
    `make test`（388 checks / 0 fail）与 `make smoke`（25 / 0）通过；带 vector
    `:extra-roots` 的 `resolve-config` 直接复核通过。
- 2026-12-29：HN1.4 继续迁模块配置：`workflow-ptc` 的 `:provider`/
  `:max-total-agents`/`:max-items-per-call` 改由 `defconfig` 生成
  `workflow-ptc-config` 校验（provider 字符串，两个上限为不小于 1 的数值）；
  service activate 存储配置对象，child runner 与 execute-plan 用 accessor；删除旧
  的 `+config-schema+`/`resolve-engine-config`。standard driver 的 hosted 节点与
  workflow-ptc、tool-workflow 测试夹具在组合层转对象；全量 harness `119/119` 系统
  通过。audit 57 systems / 726 files / 167,818 lines，I1 getf 5,927（outside
  4,329 sites / 693 files）；stats 770 prod files / 169,887 prod lines / getf 5,994 /
  plist 2,365。
  - HN1.4 余项：节点依赖表收进服务类/组合元数据；其余模块配置继续迁
    `defconfig`；公开配置对象边界；组合宏；动态加载/reload 树层。
- 2026-12-29：HN1.4 继续迁模块配置：`sandbox-policy-local` 的
  `:runner-command`/`:runner-failure-signatures`/`:probe-timeout-ms` 改由
  `defconfig` 生成 `local-sandbox-provider-config` 校验（两个数组字段接受 list
  或 vector，probe 为非负整数）；服务构造读配置对象并保留 runner 与签名的
  cross-field 检查；删除旧的 `+config-schema+`/`validate-config`。standard
  driver 的 host/agent 节点与 sandbox-local 测试夹具在组合层转对象；全量 harness
  `119/119` 系统通过，eikonal `make test` 388/0、`make smoke` 25/0 通过。audit
  57 systems / 726 files / 167,813 lines，I1 getf 5,924（outside 4,326 sites /
  693 files）；stats 770 prod files / 169,882 prod lines / getf 5,991 / plist 2,364。
  - HN1.4 余项：节点依赖表收进服务类/组合元数据；其余模块配置继续迁
    `defconfig`；公开配置对象边界；组合宏；动态加载/reload 树层。
- 2026-12-29：HN1.4 继续迁模块配置：`bash-sandbox` 的 `:cwd`/`:timeout-ms`/
  `:max-timeout-ms`/`:max-output-bytes`/`:max-spill-bytes`/`:grace-ms` 改由
  `defconfig` 生成 `bash-sandbox-executor-config` 校验（cwd 可选字符串，其余为
  数值，数值边界断言保留）；服务 `resolve-configuration` 读配置对象并仍返回
  executor 内部使用的 plist；删除旧的 `+config-schema+`/`validate-config`。
  standard driver 的 host/agent 节点与 bash-sandbox 测试夹具在组合层转对象；全量
  harness `119/119` 系统通过，eikonal `make test` 388/0、`make smoke` 25/0 通过。
  audit 57 systems / 726 files / 167,813 lines，I1 getf 5,924（outside 4,326 sites /
  693 files）；stats 770 prod files / 169,882 prod lines / getf 5,991 / plist 2,364。
  - HN1.4 余项：节点依赖表收进服务类/组合元数据；其余模块配置继续迁
    `defconfig`；公开配置对象边界；组合宏；动态加载/reload 树层。
- 2026-12-29：HN1.4 继续迁模块配置：`session-projection-cache` 的
  `:write-every-events`/`:write-interval-ms` 改由 `defconfig` 生成
  `session-projection-cache-config` 校验（两字段必填正整数）；服务 activation 经
  `resolve-configuration` 读配置对象并保留内部 plist，删除旧的
  `+config-schema+`/`resolve-config`。standard driver 的 host/agent 节点与测试夹具在
  组合层构造对象；全量 harness `119/119` 系统通过，eikonal `make test` 388/0、
  `make smoke` 25/0 通过。audit 57 systems / 726 files / 167,810 lines，I1 getf
  5,922（outside 4,324 sites / 693 files）；stats 770 prod files / 169,879 prod
  lines / getf 5,989 / plist 2,363。
  - HN1.4 余项：节点依赖表收进服务类/组合元数据；其余模块配置继续迁
    `defconfig`；公开配置对象边界；组合宏；动态加载/reload 树层。
- 2026-12-29：HN1.4 继续迁模块配置：`web-fetch-http` 的
  `:max-response-bytes`/`:max-body-chars`/`:timeout-ms`/`:max-redirects`/
  `:user-agent`/`:block-private-addresses`/`:resolve-addresses`/`:fetch` 改由
  `defconfig` 生成 `web-fetch-http-config` 校验（数值字段保留源码断言消息）；
  `%resolve-limits` 读配置对象，删除旧的 `+config-schema+`/`validate-config`。
  standard driver 的 host/agent 节点与 web-fetch 测试夹具在组合层构造对象；全量
  harness `119/119` 系统通过，eikonal `make test` 388/0、`make smoke` 25/0 通过。
  audit 57 systems / 726 files / 167,805 lines，I1 getf 5,914（outside 4,316 sites /
  693 files）；stats 770 prod files / 169,874 prod lines / getf 5,981 / plist 2,362。
  - HN1.4 余项：节点依赖表收进服务类/组合元数据；其余模块配置继续迁
    `defconfig`；公开配置对象边界；组合宏；动态加载/reload 树层。
- 2026-12-29：HN1.4 继续迁模块配置：`attachment-local` 的
  `:dsh-home`/`:max-image-bytes`/`:max-images-per-message`/
  `:max-message-image-bytes`/`:max-image-pixels`/`:max-image-dimension`/
  `:normalized-image-max-pixels`/`:normalized-image-max-dimension`/
  `:normalized-image-max-bytes`/`:image-compression-concurrency` 改由 `defconfig`
  生成 `attachment-local-config` 校验；`resolve-configuration` 读配置对象并保留
  concurrency 范围断言。standard driver 的 host/agent 节点与 attachment 测试夹具在
  组合层构造对象；删除旧的 `+config-schema+`/`validate-config`。全量 harness
  `119/119` 系统通过，eikonal `make test` 388/0、`make smoke` 25/0 通过。audit
  57 systems / 726 files / 167,811 lines，I1 getf 5,903（outside 4,305 sites /
  693 files）；stats 770 prod files / 169,880 prod lines / getf 5,970 / plist 2,361。
  - HN1.4 余项：节点依赖表收进服务类/组合元数据；其余模块配置继续迁
    `defconfig`；公开配置对象边界；组合宏；动态加载/reload 树层。
- 2026-12-29：HN1.4 继续迁模块配置：`tool-fs` 的
  `:read-limit`/`:read-max-line-length`/`:read-max-bytes`/
  `:read-stream-min-size`/`:read`/`:read-image`/`:write`/`:edit`/
  `:apply-patch` 改由 `defconfig` 生成 `tool-fs-config` 校验；
  `resolve-tool-fs-config` 读配置对象并返回注册用 plist，删除旧的
  `+config-schema+`/`check-config`。standard driver 的 agent 节点、tool-fs 测试夹具与
  scenario 注册在组合层构造对象；全量 harness `119/119` 系统通过，eikonal
  `make test` 388/0、`make smoke` 25/0 通过。audit 57 systems / 726 files /
  167,820 lines，I1 getf 5,903（outside 4,305 sites / 693 files）；stats 770 prod
  files / 169,889 prod lines / getf 5,970 / plist 2,361。
  - HN1.4 余项：节点依赖表收进服务类/组合元数据；其余模块配置继续迁
    `defconfig`；公开配置对象边界；组合宏；动态加载/reload 树层。
- 2026-12-29：HN1.4 继续迁模块配置：`tool-web` 的
  `:search`/`:fetch`/`:search-max-results`/`:search-max-queries`/
  `:search-summary-max-chars`/`:fetch-timeout-ms`/`:search-timeout-ms`/
  `:fetch-max-output-chars` 改由 `defconfig` 生成 `tool-web-config` 校验；
  `register-tool-web` 读配置对象并保留正整数/非负整数断言，删除旧的
  `+config-schema+`/`validate-config`/`%config-field`。standard driver 的 agent 节点与
  tool-web 测试夹具在组合层构造对象；全量 harness `119/119` 系统通过，eikonal
  `make test` 388/0、`make smoke` 25/0 通过。audit 57 systems / 726 files /
  167,810 lines，I1 getf 5,901（outside 4,303 sites / 693 files）；stats 770 prod
  files / 169,879 prod lines / getf 5,968 / plist 2,361。
  - HN1.4 余项：节点依赖表收进服务类/组合元数据；其余模块配置继续迁
    `defconfig`；公开配置对象边界；组合宏；动态加载/reload 树层。
- 2026-12-29：HN1.4 继续迁模块配置：`tool-fs-search` 的
  `:sample-over-cap-glob-results`/`:glob-max-results`/`:grep-max-matches`/
  `:grep-max-line-bytes`/`:search-meta-max-bytes`/`:raw-output-max-bytes`/
  `:grace-ms`/`:stderr-max-bytes`/`:timeout-ms` 改由 `defconfig` 生成
  `tool-fs-search-config` 校验（required boolean 保留必填语义）；
  `resolve-tool-fs-search-config` 读配置对象并返回注册用 plist，删除旧的
  `+config-schema+`/`check-config`。standard driver 的 agent 节点与测试夹具在组合层
  构造对象；required 测试改为断言 maker 拒绝并验证 resolved plist。全量 harness
  `119/119` 系统通过，eikonal `make test` 388/0、`make smoke` 25/0 通过。audit
  57 systems / 726 files / 167,823 lines，I1 getf 5,901（outside 4,303 sites /
  693 files）；stats 770 prod files / 169,892 prod lines / getf 5,968 / plist 2,361。
  - HN1.4 余项：节点依赖表收进服务类/组合元数据；其余模块配置继续迁
    `defconfig`；公开配置对象边界；组合宏；动态加载/reload 树层。
- 2026-12-29：HN1.4 继续迁模块配置：`tool-bash-persistent` 的
  `:backend-type`/`:timeout-ms`/`:max-output-chars`/`:description` 改由
  `defconfig` 生成 `tool-bash-persistent-config` 校验；`resolve-config` 读配置对象
  并保留 description 的默认常量，`validate-config` 仍断言解析后的 plist；删除旧的
  `+config-schema+`/`check-config`。minimal driver 节点与测试夹具在组合层构造对象，
  schema 默认测试改读 accessor；全量 harness `119/119` 系统通过，eikonal
  `make test` 388/0、`make smoke` 25/0 通过。audit 57 systems / 726 files /
  167,818 lines，I1 getf 5,897（outside 4,299 sites / 693 files）；stats 770 prod
  files / 169,887 prod lines / getf 5,964 / plist 2,360。
  - HN1.4 余项：节点依赖表收进服务类/组合元数据；其余模块配置继续迁
    `defconfig`；公开配置对象边界；组合宏；动态加载/reload 树层。
- 2026-12-29：HN1.4 继续迁模块配置：`tool-result-pruner` 的
  `:threshold-chars`/`:head-chars`/`:tail-chars` 改由 `defconfig` 生成
  `tool-result-pruner-config` 校验；`resolve-config` 读配置对象并保留跨字段
  head+marker+tail 预算断言，删除旧的 `+config-schema+`/`+config-keys+` 与
  `%resolve-config` 包装。standard driver 的 agent 节点与 pruner 测试夹具在组合层
  构造对象，直接调用 resolve 的测试改为先经 maker；全量 harness `119/119` 系统
  通过，eikonal `make test` 388/0、`make smoke` 25/0 通过。audit 57 systems / 726
  files / 167,791 lines，I1 getf 5,894（outside 4,296 sites / 693 files）；stats
  770 prod files / 169,860 prod lines / getf 5,961 / plist 2,359。
  - HN1.4 余项：节点依赖表收进服务类/组合元数据；其余模块配置继续迁
    `defconfig`；公开配置对象边界；组合宏；动态加载/reload 树层。
- 2026-12-29：HN1.4 继续迁模块配置：`tool-jobs` 的
  `:wait-timeout-ms`/`:max-wait-timeout-ms`/`:completion-delivery`/
  `:max-consecutive-wakes`/`:inline-output-bytes` 改由 `defconfig` 生成
  `tool-jobs-config` 校验；`resolve-tool-jobs-config` 读配置对象并保留 bounds 与
  跨字段 issues 返回；删除旧的 `+config-schema+`。standard driver 的 agent 节点、
  tool-jobs 测试夹具与 tool-subagent 夹具在组合层构造对象，直接调用 resolve 的
  测试改为先经 maker；全量 harness `119/119` 系统通过，eikonal `make test` 388/0、
  `make smoke` 25/0 通过。audit 57 systems / 726 files / 167,790 lines，I1 getf
  5,889（outside 4,291 sites / 693 files）；stats 770 prod files / 169,859 prod
  lines / getf 5,956 / plist 2,359。
  - HN1.4 余项：节点依赖表收进服务类/组合元数据；其余模块配置继续迁
    `defconfig`；公开配置对象边界；组合宏；动态加载/reload 树层。
- 2026-12-29：HN1.4 继续迁模块配置：`skill-filesystem` 的
  `:provider-name`/`:include-default-roots`/`:dsh-home`/`:agents-home`/
  `:custom-skill-dirs`/`:bundled-skill-dir` 改由 `defconfig` 生成
  `skill-filesystem-config` 校验（provider 名保留非空，skill 目录接受 list/vector）；
  `resolve-skill-filesystem-config` 读配置对象并重构 provider 读取的 plist，缺席的
  可选 home 与 bundled 目录被省略以保留 presence 语义；删除旧的
  `+config-schema+`/`validate-config`。standard driver 的 agent 节点、测试夹具与
  直接 register 测试在组合层构造对象；全量 harness `119/119` 系统通过，eikonal
  `make test` 388/0、`make smoke` 25/0 通过。audit 57 systems / 726 files /
  167,809 lines，I1 getf 5,889（outside 4,291 sites / 693 files）；stats 770 prod
  files / 169,878 prod lines / getf 5,956 / plist 2,362。
  - HN1.4 余项：节点依赖表收进服务类/组合元数据；其余模块配置继续迁
    `defconfig`；公开配置对象边界；组合宏；动态加载/reload 树层。
- 2026-12-29：HN1.4 继续迁模块配置：`token-meter` 的空配置改为
  `(defconfig token-meter-config)`（零字段）；删除旧的
  `+config-schema+`/`resolve-config` 与 activation 中的校验调用，未知键由 defconfig
  拒绝。standard driver 的 host/agent 节点与测试夹具在组合层构造对象；全量 harness
  `119/119` 系统通过，eikonal `make test` 388/0、`make smoke` 25/0 通过。audit
  57 systems / 726 files / 167,793 lines，I1 getf 5,889（outside 4,291 sites /
  693 files）；stats 770 prod files / 169,862 prod lines / getf 5,956 / plist 2,362。
  - HN1.4 余项：节点依赖表收进服务类/组合元数据；其余模块配置继续迁
    `defconfig`；公开配置对象边界；组合宏；动态加载/reload 树层。
- 2026-12-29：HN1.4 继续迁模块配置：`system-prompt` 的
  `:include-harness-identity`/`:include-runtime-context`/`:persona-prefix`/
  `:persona-suffix`/`:tool-order` 改由 `defconfig` 生成 `system-prompt-config`
  校验（两个开关保留默认 t 与显式 nil 语义，tool-order 接受 list/vector 或 nil）；
  `resolve-configuration` 读配置对象并返回构造用的 plist，删除旧的
  `+config-schema+`/`validate-config`。standard/minimal driver 的节点、测试夹具与
  testkit 在组合层构造对象，直接构造 system-prompt 的测试改为先经 maker；全量
  harness `119/119` 系统通过，eikonal `make test` 388/0、`make smoke` 25/0 通过。
  audit 57 systems / 726 files / 167,798 lines，I1 getf 5,889（outside 4,291 sites /
  693 files）；stats 770 prod files / 169,869 prod lines / getf 5,956 / plist 2,363。
  - HN1.4 余项：节点依赖表收进服务类/组合元数据；其余模块配置继续迁
    `defconfig`；公开配置对象边界；组合宏；动态加载/reload 树层。
- 2026-12-29：HN1.4 继续迁模块配置：`tools`（tool runtime）的
  `:max-tool-retry-attempts` 改由 `defconfig` 生成 `tools-config` 校验；新增
  `make-tool-runtime-config` 组合层包装，在 maker 前保留 `:mode` 与
  `:max-parallel-sub-calls` 的 `removed-tool-config-error` 拒绝；registry 读配置对象并
  删除旧的 `+config-schema+`/`validate-config`。standard/minimal driver、testkit 与
  测试夹具构造对象；全量 harness `119/119` 系统通过，eikonal `make test` 388/0、
  `make smoke` 25/0 通过。audit 57 systems / 726 files / 167,789 lines，I1 getf
  5,888（outside 4,290 sites / 693 files）；stats 770 prod files / 169,862 prod
  lines / getf 5,955 / plist 2,363。
  - HN1.4 余项：节点依赖表收进服务类/组合元数据；其余模块配置继续迁
    `defconfig`；公开配置对象边界；组合宏；动态加载/reload 树层。
- 2026-12-29：HN1.4 继续迁模块配置：`fs-local` 的
  `:cwd`/`:diff-basis-max-bytes` 改由 `defconfig` 生成
  `local-file-system-config` 校验；`resolve-configuration` 读配置对象并保留
  diff-basis 取值范围断言，`fs-sandbox` 复用同一配置对象与 resolver 保持显式 cwd
  语义；删除旧的 `+config-schema+`/`validate-config`。standard driver、fs 测试、
  tool/workspace/tools/instructions 测试与 scenario 在组合层构造对象；全量 harness
  `119/119` 系统通过，eikonal `make test` 388/0、`make smoke` 25/0 通过。audit
  57 systems / 726 files / 167,800 lines，I1 getf 5,886（outside 4,288 sites /
  693 files）；stats 770 prod files / 169,877 prod lines / getf 5,953 / plist 2,363。
  - HN1.4 余项：节点依赖表收进服务类/组合元数据；其余模块配置继续迁
    `defconfig`；公开配置对象边界；组合宏；动态加载/reload 树层。
- 2026-12-29：HN1.4 继续迁模块配置：`permission-presets` 的 `:presets`/
  `:default-preset` 改由 `defconfig` 生成 `permission-presets-config` 校验（preset 表
  用本包谓词检查名称/沙箱/审批/标签，默认表仍取 +default-presets+）；
  `%resolve-configuration` 读配置对象并返回构造用的 plist，删除旧的
  `+config-schema+`/`validate-config` 与预设 spec schema。standard driver 的
  host/agent 节点与测试夹具在组合层构造对象；全量 harness `119/119` 系统通过，
  eikonal `make test` 388/0、`make smoke` 25/0 通过。audit 57 systems / 726 files /
  167,796 lines，I1 getf 5,890（outside 4,292 sites / 693 files）；stats 770 prod
  files / 169,873 prod lines / getf 5,957 / plist 2,362。
  - HN1.4 余项：节点依赖表收进服务类/组合元数据；其余模块配置继续迁
    `defconfig`；公开配置对象边界；组合宏；动态加载/reload 树层。
- 2026-12-29：HN1.4 继续迁模块配置：`agent-instructions` 的
  `:dsh-home`/`:project-root-markers`/`:max-bytes`/`:max-source-bytes`/
  `:instruction-file-candidates`/`:local-instruction-file-candidates` 改由
  `defconfig` 生成 `agent-instructions-config` 校验（max-bytes 必填、max-source-bytes
  正整数、三个数组接受 list/vector）；`resolve-service-config` 读配置对象并转成内部
  resolver 的 plist，删除旧的 `+config-schema+`/`validate-config`。standard driver 的
  agent 节点与测试夹具在组合层构造对象，schema 默认测试改读 accessor；全量 harness
  `119/119` 系统通过，eikonal `make test` 388/0、`make smoke` 25/0 通过。audit
  57 systems / 726 files / 167,804 lines，I1 getf 5,890（outside 4,292 sites /
  693 files）；stats 770 prod files / 169,881 prod lines / getf 5,957 / plist 2,362。
  - HN1.4 余项：节点依赖表收进服务类/组合元数据；其余模块配置继续迁
    `defconfig`；公开配置对象边界；组合宏；动态加载/reload 树层。
- 2026-12-29：HN1.4 继续迁模块配置：`tool-subagent` 的
  `:provider`/`:tool-name`/`:model-selection`/`:enable-run-in-background`/
  `:background-mode`/`:agent-options`/`:agent-preset`/`:allowed-agent-presets`/
  `:max-depth` 改由 `defconfig` 生成 `tool-subagent-config` 校验（provider 非空，
  agent-options/深度/预设 ID 的嵌套约束由本包谓词检查）；新增
  `resolve-tool-subagent-config` 把配置对象转成现有入口读取的 plist 并省略缺席的可选
  成员，删除旧的 `+config-schema+`/`validate-config`。standard driver 的 agent 节点与
  subagent testkit 在组合层构造对象，配置测试改为 maker + accessor；全量 harness
  `119/119` 系统通过，eikonal `make test` 388/0、`make smoke` 25/0 通过。audit
  57 systems / 726 files / 167,866 lines，I1 getf 5,894（outside 4,296 sites /
  693 files）；stats 770 prod files / 169,945 prod lines / getf 5,961 / plist 2,365。
  - HN1.4 余项：节点依赖表收进服务类/组合元数据；其余模块配置继续迁
    `defconfig`；公开配置对象边界；组合宏；动态加载/reload 树层。
- 2026-12-29：HN1.4 继续迁模块配置：`web-search-deepseek` 的
  `:api-key`/`:api-key-env`/`:base-url`/`:model`/`:api-version`/`:max-tokens`/
  `:max-uses`/`:fetch` 改由 `defconfig` 生成 `web-search-deepseek-config` 校验；
  `resolve-configuration` 读配置对象并返回 provider 选项投影的 plist，`%assert-config`
  保留 max-tokens/max-uses 的 schema 数值范围与步长文案；删除旧的
  `+config-schema+`/`validate-config`。standard driver 的 host/agent 节点与 web-search
  测试夹具在组合层构造对象；全量 harness `119/119` 系统通过，eikonal `make test`
  388/0、`make smoke` 25/0 通过。audit 57 systems / 726 files / 167,884 lines，I1 getf
  5,894（outside 4,296 sites / 693 files）；stats 770 prod files / 169,963 prod lines /
  getf 5,961 / plist 2,365 / json-object-field 285。
  - HN1.4 余项：节点依赖表收进服务类/组合元数据；其余模块配置继续迁
    `defconfig`；公开配置对象边界；组合宏；动态加载/reload 树层。
- 2026-12-29：HN1.4 继续迁模块配置并补上 settings 需要的 schema 投影：`native/config`
  新增 `config-schema->schema`，把 `defconfig` 的类型化字段（类型、默认值、必填、
  `(:member ...)` 联合）转成原生 schema 对象，供 settings 这类只收原生 schema 的消费方
  使用；`config-field` 记录默认值是否显式给出。`bash-local` 的
  `:cwd`/`:timeout-ms`/`:max-timeout-ms`/`:max-output-bytes`/`:max-spill-bytes`/
  `:grace-ms` 改由 `defconfig` 生成 `bash-local-config` 校验，`resolve-configuration`
  读对象并返回现有入口读取的 plist（`:cwd` 缺席时省略），删除旧的
  `+config-schema+`/`validate-config`；`bash` settings section 改注册从同一声明派生的
  原生 schema。bash-local 与 tool-bash 测试夹具在组合层构造对象；全量 harness
  `119/119` 系统通过，eikonal `make test` 388/0、`make smoke` 25/0 通过。audit
  57 systems / 726 files / 167,953 lines，I1 getf 5,894（outside 4,296 sites /
  693 files）；stats 770 prod files / 170,032 prod lines / getf 5,961 / plist 2,366 /
  json-object-field 285。
  - HN1.4 余项：节点依赖表收进服务类/组合元数据；其余模块配置继续迁
    `defconfig`；公开配置对象边界；组合宏；动态加载/reload 树层。
- 2026-12-29：HN1.4 继续迁模块配置并让 `defconfig` 生成原生 schema 投影：
  `defconfig` 除类型化 `CONFIG-SCHEMA` 外还生成 `<name>-native-schema`；字段可用
  `:schema` 提供完整原生投影（`(:member ...)`、类型、默认值、必填仍由转换器派生），
  `:schema :none` 使字段不进入原生 schema，`config-schema->schema` 相应增加字段覆盖。
  `bash-local` 的 settings section 改用生成的 `bash-local-config-native-schema`。
  `llm-deepseek` 的 21 个字段（20 个旧字段加组合层 `:fetch`）改由 `defconfig` 生成
  `llm-deepseek-config` 校验；生成的 `llm-deepseek-config-native-schema` 保留旧
  schema 的数值界限、嵌套模型目录、retry policy 与默认值，并作为 settings section
  和激活期校验；删除旧的 `+config-schema+`/`validate-config`。`%config-plist` 把
  配置对象转成 `resolve-adapter-options` 与 settings 读取的 plist（缺席可选字段
  省略），`%assert-config` 用生成的原生 schema 保留 `VALIDATION-ERROR`。standard
  driver 的 host/agent 节点、minimal driver 与测试夹具在组合层构造对象。新增
  `defconfig` 投影与配置对象默认值测试；全量 harness `119/119` 系统通过，
  eikonal `make test` 388/0、`make smoke` 25/0 通过。audit 57 systems / 726 files /
  168,109 lines，I1 getf 5,894（outside 4,296 sites / 693 files）；stats 770 prod
  files / 170,188 prod lines / getf 5,961 / plist 2,372 / json-object-field 285。
  `llm-deepseek` 是最后一个直接声明独立 `+config-schema+` 的模块。
  - HN1.4 余项：节点依赖表收进服务类/组合元数据；其余仍直接或以 `defconfig-view`
    声明配置 schema 的模块（agent-loop、subagent、terminal-bash、jobs-local、
    agent-preset-registry、session-title、session-persistence-jsonl、
    tool-subagent-model-selection、tool-goal）继续迁 `defconfig`；公开配置对象边界；
    组合宏；动态加载/reload 树层。
- 2026-12-29：HN1.4 继续迁模块配置：`session-title` 的基础标题服务与 `first-prompt`
  标题提供者配置改由 `defconfig` 生成 `session-title-config` 与 `first-prompt-config`
  校验；基础服务的三个标题界限在类型化配置中成为必填，保留自定义 resolver 的文案，
  `first-prompt` 的五个上限必填、路由对可选，生成的 native schema 与旧字段一致；
  两者都通过 `%config-plist` 把配置对象转成 resolver 读取的 plist。standard driver 的
  session-title 与 first-prompt 节点、测试夹具在组合层构造对象；删除旧的
  `+session-title-config-schema+`、`+first-prompt-config-schema+` 与
  `validate-first-prompt-config`。新增配置对象缺字段与默认值测试；全量 harness
  `119/119` 系统通过，eikonal `make test` 388/0、`make smoke` 25/0 通过。audit
  57 systems / 726 files / 168,177 lines，I1 getf 5,894（outside 4,296 sites /
  693 files）；stats 770 prod files / 170,256 prod lines / getf 5,961 / plist 2,375 /
  json-object-field 285。
  - HN1.4 余项：节点依赖表收进服务类/组合元数据；其余仍直接或以 `defconfig-view`
    声明配置 schema 的模块（agent-loop、subagent、terminal-bash、jobs-local、
    agent-preset-registry、session-persistence-jsonl、tool-subagent-model-selection、
    tool-goal）继续迁 `defconfig`；公开配置对象边界；组合宏；动态加载/reload 树层。
- 2026-12-29：HN1.4 继续迁模块配置：`jobs-local` 的
  `:id-mode`/`:max-concurrent-jobs-per-owner` 从 `defconfig-view` 改由 `defconfig`
  生成 `jobs-local-config` 校验；原生投影保留 id 模式的联合与并发上限的
  step/bounds 默认值，删除旧的 `+config-schema+`/`validate-config`，
  `resolve-configuration` 读配置对象并保留正整数/NaN 检查与 issue 形状。standard
  driver 的 jobs-local 节点、测试自带 hosted-service 与 tool-jobs/tool-bash/
  tool-subagent/jobs-local 夹具在组合层构造对象；全量 harness `119/119` 系统通过，
  eikonal `make test` 388/0、`make smoke` 25/0 通过。audit 57 systems / 726 files /
  168,167 lines，I1 getf 5,893（outside 4,295 sites / 693 files）；stats 770 prod
  files / 170,246 prod lines / getf 5,960 / plist 2,376 / json-object-field 285。
  - HN1.4 余项：节点依赖表收进服务类/组合元数据；其余仍直接或以 `defconfig-view`
    声明配置 schema 的模块（agent-loop、subagent、terminal-bash、
    agent-preset-registry、session-persistence-jsonl、
    tool-subagent-model-selection、tool-goal）继续迁 `defconfig`；公开配置对象边界；
    组合宏；动态加载/reload 树层。
- 2026-12-29：HN1.4 继续迁模块配置：`tool-goal` 的
  `:blocked-after-consecutive-rounds` 改由 `defconfig` 生成 `tool-goal-config`
  校验，原生投影保留 step/bounds/default，删除旧的 `+tool-goal-config-schema+`；
  `resolve-tool-goal-config` 读配置对象并保留正整数检查与 GOAL_TOOL_CONFIG_ERROR。
  standard driver 的 goal-tool 节点与测试夹具在组合层构造对象；全量 harness
  `119/119` 系统通过，eikonal `make test` 388/0、`make smoke` 25/0 通过。audit
  57 systems / 726 files / 168,180 lines，I1 getf 5,893（outside 4,295 sites /
  693 files）；stats 770 prod files / 170,259 prod lines / getf 5,960 / plist 2,376 /
  json-object-field 285。
  - HN1.4 余项：节点依赖表收进服务类/组合元数据；其余仍直接或以 `defconfig-view`
    声明配置 schema 的模块（agent-loop、subagent、terminal-bash、
    agent-preset-registry、session-persistence-jsonl、
    tool-subagent-model-selection）继续迁 `defconfig`；公开配置对象边界；组合宏；
    动态加载/reload 树层。
- 2026-12-29：HN1.4 继续迁模块配置：`session-persistence-jsonl` 的
  `:root`/`:compression` 改由 `defconfig` 生成 `jsonl-session-persistence-config`
  校验；`:root` 必填、`:compression` 默认 `:zstd`，原生投影与旧 schema 等价；删除旧的
  `+jsonl-config-schema+`/`validate-jsonl-config`，服务直接读取配置对象，同时保留
  直接 `:root`/`:compression` initargs 的折叠。standard driver 的 jsonl 节点、jsonl
  测试 hosted-service 与 subagent/agent-loop 测试夹具在组合层构造对象；全量 harness
  `119/119` 系统通过，eikonal `make test` 388/0、`make smoke` 25/0 通过。audit
  57 systems / 726 files / 168,179 lines，I1 getf 5,891（outside 4,295 sites /
  693 files）；stats 770 prod files / 170,258 prod lines / getf 5,958 / plist 2,376 /
  json-object-field 285。
  - HN1.4 余项：节点依赖表收进服务类/组合元数据；其余仍直接或以 `defconfig-view`
    声明配置 schema 的模块（agent-loop、subagent、terminal-bash、
    agent-preset-registry、tool-subagent-model-selection）继续迁 `defconfig`；公开
    配置对象边界；组合宏；动态加载/reload 树层。
- 2026-12-29：HN1.4 继续迁模块配置：`tool-subagent` 的
  `subagent-model-selection-config` 偏好服务配置改由 `defconfig` 生成
  `subagent-model-selection-preference-config` 校验；`:enabled` 默认 nil、
  `:allowed-models` 默认空数组，生成的原生 schema 保留路由数组元素形状并成为
  settings section；删除旧的 `+subagent-model-selection-settings-schema+`/
  `+subagent-model-selection-config-schema+` 与未被调用的
  `validate-model-selection-config`。entry 读取配置对象，standard driver 节点与
  subagent testkit 在组合层构造对象；全量 harness `119/119` 系统通过，eikonal
  `make test` 388/0、`make smoke` 25/0 通过。audit 57 systems / 726 files /
  168,180 lines，I1 getf 5,891（outside 4,295 sites / 693 files）；stats 770 prod
  files / 170,262 prod lines / getf 5,958 / plist 2,376 / json-object-field 285。
  - HN1.4 余项：节点依赖表收进服务类/组合元数据；其余仍直接或以 `defconfig-view`
    声明配置 schema 的模块（agent-loop、subagent、terminal-bash、
    agent-preset-registry）继续迁 `defconfig`；公开配置对象边界；组合宏；
    动态加载/reload 树层。
- 2026-12-29：HN1.4 继续迁模块配置：`subagent` 的 `:max-depth`/
  `:max-active-subagents` 从 `defconfig-view` 改由 `defconfig` 生成
  `subagent-config` 校验；原生投影保留 step/bounds/default，settings section 改用
  生成的 `subagent-config-native-schema`；删除旧的 `+config-schema+`/
  `validate-config` 与 `subagent-config-p`，`resolve-subagent-config` 读配置对象并
  保留 `validation-error`。standard driver 的 subagent-runtime 节点与 subagent
  testkit 在组合层构造对象；全量 harness `119/119` 系统通过，eikonal `make test`
  388/0、`make smoke` 25/0 通过。audit 57 systems / 726 files / 168,188 lines，
  I1 getf 5,891（outside 4,295 sites / 693 files）；stats 770 prod files /
  170,272 prod lines / getf 5,958 / plist 2,377 / json-object-field 285。
  - HN1.4 余项：节点依赖表收进服务类/组合元数据；其余仍直接或以 `defconfig-view`
    声明配置 schema 的模块（agent-loop、terminal-bash、agent-preset-registry）继续迁
    `defconfig`；公开配置对象边界；组合宏；动态加载/reload 树层。
- 2026-12-29：HN1.4 继续迁模块配置：`agent-loop` 的
  `:max-parallel-tool-calls`/`:agents`/`:dispatch-timeout-seconds` 从
  `defconfig-view` 改由 `defconfig` 生成 `agent-loop-settings` 校验；原生投影保留
  step/bounds/default，settings section 继续使用只含用户可改字段的
  `+settings-schema+`；删除旧的 `+config-schema+`/`validate-config` 与
  `agent-loop-settings-p`，`resolve-configuration` 读配置对象并保留
  `validation-error`。standard/minimal driver 的 agent-loop 节点、agent-loop testkit
  与测试夹具在组合层构造对象；全量 harness `119/119` 系统通过，eikonal
  `make test` 388/0、`make smoke` 25/0 通过。audit 57 systems / 726 files /
  168,194 lines，I1 getf 5,891（outside 4,295 sites / 693 files）；stats 770 prod
  files / 170,279 prod lines / getf 5,958 / plist 2,378 / json-object-field 285。
  - HN1.4 余项：节点依赖表收进服务类/组合元数据；其余仍直接或以 `defconfig-view`
    声明配置 schema 的模块（terminal-bash、agent-preset-registry）继续迁
    `defconfig`；公开配置对象边界；组合宏；动态加载/reload 树层。
- 2026-12-29：HN1.4 继续迁模块配置：`terminal-bash` 的 15 个字段从
  `defconfig-view` 改由 `defconfig` 生成 `terminal-bash-config` 校验；原生投影保留
  dialect/数值默认与 array/const 形态，`check-config`/`resolve-config`/
  `validate-config` 保留并通过对象/plist 转换读取配置；删除旧的 `+config-schema+`
  导出，新增配置类/maker/accessor 导出，`%as-config` 保留旧视图忽略额外键的容忍度
  （merged row 测试）。minimal driver 的 terminal-bash 节点与 terminal-bash 测试
  夹具在组合层构造对象；全量 harness `119/119` 系统通过，eikonal `make test`
  388/0、`make smoke` 25/0 通过。audit 57 systems / 726 files / 168,269 lines，
  I1 getf 5,891（outside 4,295 sites / 693 files）；stats 770 prod files /
  170,354 prod lines / getf 5,958 / plist 2,382 / json-object-field 285。
  - HN1.4 余项：节点依赖表收进服务类/组合元数据；其余仍直接或以 `defconfig-view`
    声明配置 schema 的模块（agent-preset-registry、goal）继续迁 `defconfig`；公开
    配置对象边界；组合宏；动态加载/reload 树层。
- 2026-12-29：HN1.4 继续迁模块配置：`goal` 的 `:default-max-goal-rounds` 改由
  `defconfig` 生成 `goal-config` 校验；原生投影保留 default，自定义
  `resolve-max-goal-rounds` 保留 GOAL_INVALID_MAX_ROUNDS 文案；删除旧的
  `+goal-config-schema+`，`resolve-config` 读配置对象。standard driver 的
  goal-service 节点与 goal testkit 在组合层构造对象；全量 harness `119/119` 系统
  通过，eikonal `make test` 388/0、`make smoke` 25/0 通过。audit 57 systems /
  726 files / 168,279 lines，I1 getf 5,891（outside 4,295 sites / 693 files）；
  stats 770 prod files / 170,365 prod lines / getf 5,958 / plist 2,382 /
  json-object-field 285。
  - HN1.4 余项：节点依赖表收进服务类/组合元数据；剩余模块配置 schema 为
    `agent-preset-registry`（service/preset/default-model 三个面）；session-title
    的共享 provider 字段 schema 与 agent-loop 的 settings 子集 schema 保留；
    公开配置对象边界；组合宏；动态加载/reload 树层。
- 2026-12-29：HN1.4 继续迁模块配置：`agent-preset-registry` 的三个配置面改由
  `defconfig` 校验：`agent-preset-registry-config`（default 必填非空、
  selected-default 可选）、`agent-preset-config`（preset 行 id/plugins 必填、
  name/description/order 可选）与 `selection-config`（provider/model 必填、
  reasoning-effort 不入组合投影）；settings section 继续使用包含
  reasoning-effort 的 `+settings-schema+`；保留 `validate-config`（preset 行返回
  校验后 plist 或 AGENT-PRESET-CONFIGURATION-ERROR）与
  `%assert-config`/`resolve-configuration`（validation-error），删除旧的
  `+agent-preset-registry-config-schema+`/`+agent-preset-config-schema+`/
  `+config-schema+` 与 `selection-config-p`。standard driver 的 agent-presets、
  agent-preset-integration、agent-default-model 节点与 default-model 测试夹具在组合层
  构造对象；全量 harness `119/119` 系统通过，eikonal `make test` 388/0、`make smoke`
  25/0 通过。audit 57 systems / 726 files / 168,354 lines，I1 getf 5,891（outside
  4,295 sites / 693 files）；stats 770 prod files / 170,440 prod lines / getf 5,958 /
  plist 2,390 / json-object-field 285。
  - HN1.4 余项：节点依赖表收进服务类/组合元数据；各模块部署/服务配置 schema 已迁完
    `defconfig`（session-title 的共享 provider 字段 schema 与 agent-loop/
    agent-preset-registry 的 settings 子集 schema 保留）；公开配置对象边界；组合宏；
    动态加载/reload 树层。
- 2026-12-29：HN1.4 把 agent 节点依赖表收进服务类/组合元数据：`define-service`
  新增 `:requires`（类定义加载时求值并校验的服务名列表），生成
  `service-dependency-names` 类元数据；18 个 agent 服务类声明各自依赖（含字符串
  服务名 `"fs"`），tool-result-pruner 因 compaction-basic 包加载顺序把元数据方法
  放在包建立后的 index 中。standard driver 删除 `+agent-node-dependencies+` 表，
  新增 `define-agent-node`/`agent-node-service-class` 组合元数据，节点构造器与
  `agent-face-dependencies` 通过服务类元数据推导依赖。native.service 增加元数据
  测试，standard-driver 增加依赖来源断言；reference 文档重新生成（`define-service`
  lambda list 与旧的 tools 配置导出）。全量 harness `119/119` 系统通过，eikonal
  `make test` 388/0、`make smoke` 25/0 通过。audit 57 systems / 726 files /
  168,423 lines，I1 getf 5,891（outside 4,295 sites / 693 files）；stats 770 prod
  files / 170,509 prod lines / getf 5,958 / plist 2,390 / json-object-field 285。
  - HN1.4 余项：host face 的 hosted-rule `:dependencies` 仍内联（依赖声明尚未统一到
    服务类 `:requires`）；共享 settings/policy schema 保留；公开配置对象边界；组合宏；
    动态加载/reload 树层。
- 2026-12-29：HN1.4 把 host face 节点依赖收进服务类元数据：35 个 host 节点构造器
  不再内联依赖列表，改为读取对应服务类的 `:requires`；33 个 `define-service` 类
  声明依赖，`local-job-registry` 与 `agent-presets-service` 两个 `defclass` 服务补
  `service-dependency-names` 方法；standard driver 新增 `service-class-dependencies`
  组合辅助函数。`native.commands` 为 `checkpoint-policy` 的类元数据补上
  `session-persistence` 系统依赖。standard-driver 测试断言根上下文中带类元数据的
  服务实例依赖与类声明一致，并覆盖 `defclass` 与字符串服务名。全量 harness
  `119/119` 系统通过，eikonal `make test` 388/0、`make smoke` 25/0 通过。audit 57
  systems / 726 files / 168,503 lines，I1 getf 5,891（outside 4,295 sites / 693
  files）；stats 770 prod files / 170,589 prod lines / getf 5,958 / plist 2,390 /
  json-object-field 285。
  - HN1.4 余项：共享 settings/policy schema 保留；公开配置对象边界；组合宏；动态
    加载/reload 树层。
- 2026-12-29：HN1.4 完成公开配置对象边界：两个 driver 的 `resolve-config` 返回
  `DRIVER-CONFIG`/`MINIMAL-CONFIG` 对象，并在 `COMPOSITION` 槽保留 extra rows、
  patches 与部署策略；`native.config` 新增 `config-option` 协议，API 新增
  `configuration-option`。`boot.turn`、`boot-tree` 与 eikonal 聊天后端改用配置
  对象读取字段和组合项；eikonal 的委派行改为在解析前并入 `:config-overrides`，
  extra-roots 的 vector 归一化移回 standard driver。配置对象补 `print-object`。
  测试覆盖配置对象类型、组合项保留、API 导出，以及 minimal 树的配置对象启动。
  全量 harness `119/119` 系统通过，eikonal `make test` 388/0、`make smoke` 25/0
  通过，标准树探针 `check-chat-service-preflight` 10/0。audit 57 systems / 726
  files / 168,630 lines，I1 getf 5,890（outside 4,293 sites / 693 files）；stats
  770 prod files / 170,716 prod lines / getf 5,957 / plist 2,394 /
  json-object-field 283。
  - HN1.4 余项：共享 settings/policy schema 保留；组合宏；动态加载/reload 树层。
- 2026-12-29：HN1.4 组合宏：`native.host` 新增 `defharness`，在宏展开期校验
  行 id（非空字符串且唯一）、构造器（非关键字符号）、选项与 group 结构；支持
  `:bind`、`:row`（`:service-config`/`:provide`/`:publishes`）、`:group`
  （`:isolate` 与嵌套行），展开为返回 loader 行树的函数。行树仍保留给动态行、
  patch 与 reload，依赖继续由服务类元数据提供。minimal driver 的 `%tree-rows` 与
  standard driver 的 `agent-rows` 迁移到 `defharness`，standard 删除
  `native-todo-row` 与不再使用的 `group` 辅助函数；host face 与 preset 包装仍用
  `row`。native.host 参考文档重新生成，测试覆盖宏展开反例、group 行和可挂载
  组合；audit I5 的 driver rows 改为统计两个 driver 的 `(row ...)`/`(:row ...)`
  服务包行（不计 group 容器），现为 91。全量 harness `119/119` 系统通过，
  eikonal `make test` 388/0、`make smoke` 25/0 通过，标准树探针
  `check-chat-service-preflight` 10/0。audit 57 systems / 727 files / 168,761
  lines，I1 getf 5,890（outside 4,293 sites / 694 files）；stats 771 prod files /
  170,847 prod lines / getf 5,957 / plist 2,343 / json-object-field 283。
  - HN1.4 余项：共享 settings/policy schema 保留；standard host face/preset 包装
    仍用 `row` 辅助函数；动态加载/reload 树层。
- 2026-12-29：HN1.4 host face 组合宏：`defharness` 的 `:row` 构造器扩展为可接受
  非空符号列表（多服务 bundle，拒绝 nil/空表）。standard driver 的 `host-rows`
  55 个行迁移到 `defharness`；`:bind` 承载原 `let*` 配置绑定，
  `command-feedback` 用双构造器与 `:provide` 映射，permission 与 system-prompt
  等行的注释保留；行 id、构造器与 64 行注释已与旧实现核对一致。`row` 辅助函数
  现在只供 `preset-rows` 的 `preset-standard`/`persona` 包装使用。新增多服务行与
  非法构造器（nil/空表/非符号）的宏展开测试。全量 harness `119/119` 系统通过，
  eikonal `make test` 388/0、`make smoke` 25/0 通过，标准树探针 10/0。audit 57
  systems / 727 files / 168,729 lines，I1 getf 5,890（outside 4,293 sites / 694
  files）；stats 771 prod files / 170,815 prod lines / getf 5,957 / plist 2,288 /
  json-object-field 283。
  - HN1.4 余项：共享 settings/policy schema 保留；`preset-rows` 包装仍用 `row`
    辅助函数；动态加载/reload 树层。
- 2026-12-29：HN1.4 `defpreset` 与 preset 包装：standard-driver 新增并导出
  `defpreset`，由宏展开期校验单变量 lambda list、`:id`/`:plugins`/
  `:persona-config` 必填项与 `:row-id`/`:name`/`:description`/`:order` 可选项；
  它生成 `AGENT-PRESET-INTEGRATION-SERVICE` 的 preset 行、persona 行与
  persona 在前的 plugin 向量，`:row-id` 默认由 `:id` 导出（现为
  `preset-standard`）。`preset-rows` 迁移到 `defpreset`，删除 `row` 辅助函数，
  tree.lisp 只保留 persona 默认文本与 `persona-prefix`。新增 positive preset
  row 结构测试与 malformed 宏展开反例。全量 harness `119/119` 系统通过，
  eikonal `make test` 388/0、`make smoke` 25/0 通过，标准树探针 10/0。audit 57
  systems / 727 files / 168,798 lines，I1 getf 5,890（outside 4,293 sites / 694
  files），I5 driver rows 91；stats 771 prod files / 170,884 prod lines / getf
  5,957 / plist 2,283 / json-object-field 283。
  - HN1.4 余项：共享 settings/policy schema 保留；动态加载/reload 树层。
- 2026-12-29：**HN1.4 完成**：
  - 组合：minimal 与 standard 的上游行树已全部由 `defharness`/`defpreset` 源码级
    组合宏生成；依赖顺序来自服务类元数据；`row`/`group` 辅助函数已删除；preset
    包装由 `defpreset` 生成。
  - 配置：两个 driver 的 `resolve-config` 返回 CLOS 配置对象；模块部署配置已迁到
    `defconfig`；共享 settings/policy schema 有意保留（session-title 共享 provider
    字段、agent-loop/agent-preset-registry 的 settings 子集）。
  - 树层：loader 的 host-tree/entry 行树保留为动态行、patch、诊断与 reload 的
    运行时层；行内只保留 loader 需要的字段（`:id`/`:name`/`:config`/`:provide`/
    `:publishes`，group 行另有 `:group`/`:isolate`），不再重复服务依赖或 `:inject`。
  - 验证：全量 harness `119/119` 系统通过（含 standard/minimal 启动、reload 与
    native.tools 的 JSON Schema 测试）；以 tools/delivery/minimal/standard-driver/host
    定向复跑 `11/11`；eikonal `make test` 388/0、`make smoke` 25/0；标准树探针 10/0；
    audit 57 systems / 727 files / 168,798 lines，I1 getf 5,890（outside 4,293 sites /
    694 files），I5 driver rows 91；stats 771 prod files / 170,884 prod lines / getf
    5,957 / plist 2,283 / json-object-field 283。
  - 下一步：HN1.5 执行模型、HN1.6 会话格式；HN1.7 审计口径随切片更新。
- 2026-12-29：**HN1.5.1**（agent 线程与命令邮箱）：
  - `native/agent-loop` 新增 `runner.lisp`：每 agent 一个 runner 线程与一条 FIFO
    命令邮箱（`:call` 运行 turn 驱动工作，`:steer`/`:inject` 是输入命令）；提交
    返回 ticket，可带超时等待，拒绝在等待线程上重新抛出；`ensure-agent-runner`
    惰性建线程，agent 销毁时停止 runner（不等待、丢弃未开始命令并拒绝其 ticket）。
  - `%turn` 在每一步开始前与步结束后都调用 `agent-pump-commands`：只有当前线程
    就是 runner 线程时，输入命令才会被取出并在本线程应用，因此 steering 能进入
    正在跑的回合（步结束后那次让它赶在本回合收尾判定之前），非 runner 线程调用
    不会抢走命令。
  - `boot/turn` 的 `start-turn` 改为向 agent 线程提交 `:call`，不再每次起新线程；
    `turn-job` 保留原有访问器，等待走 ticket，`turn-job-cancel` 行为不变。同步
    `run-turn` 仍直接执行，作为过渡入口。
  - 新增 `docs/agent-thread.md`（线程所有权、命令、取消、流式、subagent、条件与
    关闭协议），并在 native-contract、concurrency-contract 与 docs 索引登记。
  - 测试：agent-loop 新增 7 个 runner 用例（顺序、失败回传、超时、停止丢弃、
    线程身份、输入命令优先取出、mailbox steer 进入 agent 线程上运行的回合）；
    boot.turn 的 start-turn 对角改为“非 agent 同步拒绝”。全量 harness `119/119`
    系统通过；eikonal `make test` 388/0、`make smoke` 25/0、标准树探针 10/0。
    audit 57 systems / 728 files / 169,139 lines，I1 getf
    5,890（outside 4,293 sites / 695 files），I5 native systems 38 / driver rows 91；
    stats 772 prod files / 171,225 prod lines / getf 5,957 / plist 2,282 /
    json-object-field 283。
  - 余：同步 `run-turn` 走 runner；取消的 inbox 清理与排队 `:call` 的丢弃入邮箱；
    eikonal 回合线程改为提交与事件泵（流式所有权）。
- 2026-12-29：**HN1.5.2**（同步入口、取消与 eikonal 流式接入邮箱）：
  - `run-turn` 在 `agent` 已有 runner 且当前线程不是它时，把整段
    `%run-turn-inline` 作为 `:call` 提交并等待结果；没有 runner 时留在调用线程
    （过渡路径），在 runner 线程上直接 inline，避免自提交死锁。预算在提交前同步
    校验。
  - runner 恢复 `:cancel` 输入命令；新增 `agent-runner-cancel`：先在调用线程立即
    abort 当前活动信号，再在邮箱锁下丢弃已排队命令（ticket 以拒绝结算），最后排
    `:cancel` 给 agent 线程做 inbox 清理。`agent-cancel` 方法在“有 runner 且不在
    其线程”时走这条路径，否则 inline；`:keep-inbox` 经一个读取点保持语义。
  - `run-turn`/`start-turn` 新增 `:turn-wrapper`：宿主的 `handler-bind` 通过它装到
    真正跑回合的 agent 线程上；`%compose-turn-wrapper` 把 recovery policy 放内层、
    宿主 wrapper 放外层。API 导出 `start-turn` 与 `turn-job*` 访问器。
  - eikonal：`run-turn-streaming` 改用 `api:start-turn`，回合进行中的
    `session/event` 回调在 agent 线程上做行投影（会话派生缓存的读写与推进回合
    同线程），回合线程等 `turn-job-wait` 并做收尾补拍；去掉 0.3 秒回落轮询线程。
    审批重试改由 `approval-retry-turn-wrapper` 作为 `:turn-wrapper`，并把动态绑定
    的用户提问回答器带到 agent 线程；非流式路径同样传 `:turn-wrapper`。
  - 测试：runner 套件新增 3 个用例（run-turn 走已有 runner、`:turn-wrapper` 在
    agent 线程上装 handler、取消丢弃排队命令并中止当前回合），共 10 个；API 导出
    面更新到新入口。全量 harness `119/119` 通过；eikonal `make test` 388/0、
    `make smoke` 25/0、标准树探针 10/0、`check-recovery-send` 12/0；
    `check-approval-surface` 25 项 1 失败，仍是既有的 `repair-verify` 覆盖缺口，
    与本切片无关。audit 57 systems / 728 files / 169,350 lines，I1 getf 5,890
    （outside 4,293 sites / 695 files），I5 native systems 38 / driver rows 91；
    stats 772 prod files / 171,436 prod lines / getf 5,957 / plist 2,282 /
    json-object-field 283。
  - 余：让 `run-turn` 对所有 agent 自动建 runner（过渡路径退场）；eikonal 非流式
    路径与多会话继续收口；subagent 子树与 UI 跨线程协议的余项。
- 2026-12-29：**HN1.5.3**（run-turn 自动建 runner）：
  - `run-turn` 对真实 agent 先 `ensure-agent-runner` 再提交（在 runner 线程上仍
    直接 inline）；非 agent 参数（`nil` 等参数校验探针）留在调用线程并按原样
    失败。预算仍在提交前同步校验。
  - recovery-turn 的 host-handler 用例改为经 `:turn-wrapper` 装
    `turn-budget-exhausted` handler；新增
    `run-turn-starts-a-runner-when-missing` 用例（不预建 runner，断言 turn 在
    agent 线程上跑且 runner 随后存在）。
  - eikonal 非流式路径因此也进入 agent 线程（调用点无需改动）；新增验证
    `check-gtempo-persona` 10/0、`check-agent-context-budget` 8/0。
  - 验证：全量 harness `119/119`；eikonal `make test` 388/0、`make smoke` 25/0、
    标准树探针 10/0；audit 57 systems / 728 files / 169,351 lines，I1 getf 5,890
    （outside 4,293 sites / 695 files），I5 native systems 38 / driver rows 91；
    stats 772 prod files / 171,437 prod lines / getf 5,957 / plist 2,282 /
    json-object-field 283。
  - 余：subagent 子 agent 仍由 run 线程同步驱动（无独立 runner；parent/子跨线程
    steering 与子 agent 接入 runner 是 HN1.5.4）；`agent-followup`/`steer`/`inject`
    的跨线程路由评估。
- 2026-12-29：**HN1.5.4**（有 runner 的 agent 跨线程 send 与维护任务路由）：
  - `agent-send` 方法在调用线程不是 agent 的 runner 线程时改走邮箱：新增 `:send`
    输入命令（payload `(message target wakeup)`），由 pump 在 step 边界或 runner
    空闲时应用。目标忙（含 maintenance）或非唤醒发送时排队后立即返回；目标空闲
    且唤醒时提交 `:call` 等这一回合结束再返回，保持同步驱动“醒来即跑完”的
    契约。
  - `agent-when-idle` 现在把 runner 邮箱里待处理的命令也算作未空闲；
    `agent-run-maintenance` 从别的线程调用也走邮箱串行化（agent 不空闲时仍同步报 `agent-busy-error`）。
  - 取消时被丢弃的输入命令 ticket 按“已完成”结算，`:call` 仍以拒绝结算。
  - subagent：评估并试做了给每个子 agent 建独立 runner（setup 中 ensure runner、
    `drive-published-run` 用 `agent-call` 在子线程驱动），但 subagent 的投递/结算
    契约是同步的（`submit-admitted` 依赖消息返回前已入 inbox、子回合已跑完），
    其测试还依赖动态 cancel trace 与同步告警；本轮回退这些改动，子 agent 继续由
    run 线程同步驱动（单写者），父/子跨线程 steering 作为已知限制记录，独立
    runner 的异步化列为 HN1.5.5。
  - 测试：runner 套件新增 3 个用例（公开 `agent-steer` 跨线程经邮箱进入运行中
    回合、空闲时 `agent-followup` 等到回合结束并在 agent 线程执行、
    `agent-run-maintenance` 在 agent 线程执行）；`:send` 加入输入命令分区测试。
    全量 harness `119/119` 通过；eikonal `make test` 388/0、`make smoke` 25/0、
    标准树探针 10/0、`check-recovery-send` 12/0；audit 57 systems / 728 files /
    169,420 lines，I1 getf 5,890（outside 4,293 sites / 695 files），I5 native
    systems 38 / driver rows 91；stats 772 prod files / 171,506 prod lines /
    getf 5,957 / plist 2,282 / json-object-field 283。
  - 余：HN1.5.5 subagent 投递/结算异步化与子 agent 独立 runner；HN1.6 会话格式。
- 2026-12-29：**HN1.7**（原生不变量审计口径）：
  - `tools/audit-native.py` 在 I1–I7 上增加原生观察面：I2 的 `restart-case` /
    `decide-*-recovery` / `:turn/recovery` 站点，I3 的 `:requires`，I4 的
    `defconfig`，I5 的 `defharness`/`defpreset`；新增 `API boundary` 行（api 导出
    数 + eikonal 聊天后端在 api/api.values/util 之外的 ASDF 依赖与源码引用）和
    `reload/live` 行（reload 测试数、矩阵行、`smoke-reload` 是否存在、
    `migrate-state` 方法数）。修正 `exported_symbols` 把注释词计入导出数的问题
    （当前 api 导出 25）。
  - 退役 RH3.5 的 `tools/audit-budget.txt` 预算棘轮：它跟踪的 `api_exports`、
    `handler_case` 等数字按 HN1.1/HN1.2/HN1.5 的设计增长或已回不到旧值；
    `tools/nightly.sh` 的 audit 步骤改为只报告。审计脚本现在是纯报告（无
    `--budget`、无阈值）。
  - 口径文档：`docs/native-architecture.md` §1.2 记录上述观察面、预算退役与上游
    兼容新需求的入口；`docs/PORT-DIFF.md` 头注明它与模块头 “Differences from the
    original” 是语义出处/历史记录，不是每次变更的对齐约束，新增上游兼容按
    native-contract §6 处理。
  - 验证：`python3 tools/audit-native.py` 输出 57 systems / 728 files /
    169,420 lines，I1 getf 5,890（outside 4,293 sites / 695 files），API boundary：
    api exports=25、eikonal 越界依赖 0 / 源码引用 0，reload/live：reload tests=8、
    matrix rows=18、smoke-reload=present；本切片只改工具与文档，Lisp 代码未动，
    复跑全量 harness `119/119`、eikonal `make test` 388/0。
  - 余：HN1.5.5 subagent 异步化；HN1.6 会话格式。
- 2026-12-29：**HN1.6.1**（会话格式设计决定与已知事件词表）：
  - 新增 `docs/session-format.md`（harness 侧）：原生会话格式定为版本化 JSONL
    （首个原生版本 v5，dsh 停在 v4）；头沿用现有字段、事件行沿用 typed event 的
    wire 行，恢复/审批决策是普通 typed event；dsh v0–v4 迁移链只做导入，v4 导出
    是显式操作；s-expr 因不可信内容与受限 reader 的成本被否。文档记录 HN1.6.2
    （v5 codec/migration/catalog 与 persistence 切换）和 HN1.6.3（显式
    importer/exporter）。
  - 修复已知事件词表：`:turn/recovery` 已由 `define-event` 定义并被 boot/turn
    写入，但不在 `+known-session-event-types+` 中；带恢复决策的会话在持久化读回时
    会被拒为 “unknown event type”。补入词表。
  - 回归测试：`native/session` 增加“每个有 decoder 的事件类型都在已知词表里”；
    session-format catalog 增加恢复 `:turn/recovery` 事件的 restore 用例；
    session-persistence-jsonl 增加持久化后读回恢复决策事件的 roundtrip 用例。
  - 验证：定向 `session-persistence-jsonl session-format` 2/2、
    `session-format session` 11/11；全量 harness `119/119`；eikonal `make test`
    388/0、`make smoke` 25/0、标准树探针 10/0；audit 57 systems / 728 files /
    169,421 lines，I1 getf 5,890（outside 4,293 sites / 695 files），I2 的
    `:turn/recovery` 站点=2；stats 772 prod files / 171,507 prod lines / getf
    5,957 / plist 2,282 / json-object-field 283。
  - 余：HN1.6.2 原生 v5 与 persistence 切换；HN1.6.3 dsh 导出；HN1.5.5 subagent
    异步化。
- 2026-12-29：**HN1.6.2**（原生 v5 会话格式落地）：
  - `+session-format-version+` 升到 5；新增原生 v4→v5 edge、v5 codec 与 v5 校验。
    v5 沿用 v4 的头/事件形状，codec 改写版本后委托 v4；v4→v5 事件行透传、继承
    cut 保持源位置；v4 输入中声称 v5 的 delivery marker 被拒绝，v4 标记经源代校验
    并保留到 v5 artifact（在 v5 中不再活跃）。
  - v5 头/artifact/relationship 校验与 v4 共用实现，delivery 归属按代参数化；
    catalog 现在组合 v0–v5 codec 与 v0→v5 链，current version 直接取
    `+session-format-version+`。persistence 写入 v5；读取 v4 日志经链导入后，
    续写时发布 v5 successor。
  - 测试：catalog 当前版本期望与 v0–v4 fixture 头版本升到 5；native session 的
    无效版本用例改用 6；新增 v5 header/artifact/delivery 校验、v4→v5 迁移
    roundtrip/拒绝 v5 marker/保留 v4 marker、persistence 读取 v4 与写 v5 successor
    用例。
  - 验证：全量 harness `119/119`；eikonal `make test` 388/0、`make smoke` 25/0、
    标准树探针 10/0；audit 57 systems / 730 files / 169,697 lines，I1 getf 5,894
    （outside 4,297 sites / 697 files）；stats 774 prod files / 171,783 prod lines /
    getf 5,961 / plist 2,282 / json-object-field 283；doc-drift、asd-coverage、
    umbrellas、reference、port-shape 与 eikonal doc-refs 均通过。
  - 余：HN1.6.3 dsh v4 显式 importer/exporter；HN1.5.5 subagent 异步化。
- 2026-12-29：**HN1.6.3**（dsh v4 显式导入/导出与迁移探针）：
  - `native/session-persistence-jsonl` 新增 `dsh-exchange.lisp`：
    `import-dsh-session` 接受 dsh JSONL 文本或 UTF-8 octets，经 catalog 的
    strict/current restore 返回当前 v5 artifact 与源版本；`export-dsh-session`
    把 v5 artifact 写成 dsh v4 JSONL，并报告本 build 声明而 dsh v4 未知的事件。
    dsh v4 词表取自 `@deepseek-ai/dsh-session` 0.4.0-rc.1
    `known-event-types.ts`（66 项）；当前原生独有类型为
    `:action-space/selected`、`:turn/checkpoint`、`:turn/recovery`。
  - 导出策略：默认 `:native-events :mark-ignorable` 标 `ignorable` 并返回
    `(:version :event-count :native-events :native-event-types :marked-ignorable)`
    报告；`:refuse` 抛 `dsh-session-export-error` 并携带全部条目；默认沿用持久化
    写端的凭据脱敏（`:redact nil` 可关闭）。输入 artifact 在导出前按 v5 校验，且
    不被修改。
  - 导入保持严格：本 build 未声明的 dsh 必需事件（例如 `team/mode`）仍按未知必需
    事件拒绝，不静默降级；dsh v4 已知而本 build 未移植的 4 类事件
    （`action-cards/decision`、`environment/change`、`team/mode`、
    `workspace-root/change`）在 `docs/session-format.md` 记录为功能缺口。新增迁移
    探针 `tools/check-dsh-exchange.lisp`（13 项，0 失败）。
  - 测试：新增 v0/v2/v4 导入、octets 等价、未知必需事件拒绝、可忽略外部事件保留、
    dsh v4 词表基线、导出标记/报告/拒绝、无原生独有事件、脱敏与导出再导入
    roundtrip 用例。
  - 验证：全量 harness `119/119`；eikonal `make test` 388/0、`make smoke` 25/0、
    标准树探针 10/0；audit 57 systems / 731 files / 170,058 lines，I1 getf 5,908
    （outside 4,311 sites / 698 files）；stats 775 prod files / 172,144 prod lines /
    getf 5,975 / plist 2,285 / json-object-field 283；doc-drift、asd-coverage、
    umbrellas、reference、port-shape 与 eikonal doc-refs 均通过。
  - 余：HN1.5.5 subagent 异步化。
- 2026-12-29：**HN1.5.5（第一段）**（one-shot 子 agent 独立 runner）：
  - `start-in-process-run` 在子 agent 发布后调用 `ensure-agent-runner`；
    `drive-published-run` 仍同步等待结果，但子回合在子 agent 的 runner 线程上执行，
    父线程不再写子会话日志。父回合的动态 turn 预算经子消息的 turn options
    显式传播；recovery handler / turn wrapper 不跨线程继承。subagent 系统新增对
    `native.agent-loop` 的依赖。
  - 测试：spawn provider 套件新增用例，脚本化 adapter 记录回答模型调用的线程，
    断言该线程等于子 agent 的 runner 线程；另一个用例断言父的 max-steps 预算会
    阻止子回合打开 step；现有 subagent 测试通过，one-shot run 测试补上 dispose。
  - 余项：continuable 子 agent 仍无独立 runner。给它们加 runner 会改变
    settlement/通知时序，subagent 测试里的动态 cancel trace、维护期通知与同步结算
    断言需要与异步契约一起改造，留作 HN1.5.5 余项。one-shot 子回合不继承父的
    recovery handler / turn wrapper；是否为子回合提供独立 recovery policy 待定。
  - 验证：全量 harness `119/119`；eikonal `make test` 388/0、`make smoke` 25/0、
    标准树探针 10/0；check-warnings project=0；audit 57 systems / 731 files /
    170,083 lines，I1 getf 5,909（outside 4,312 sites / 698 files）；stats 775
    prod files / 172,169 prod lines / getf 5,976 / plist 2,286 /
    json-object-field 283；doc-drift、asd-coverage、umbrellas、port-shape 通过。
  - 下一步：HN1.5.5 余项（continuable 异步投递/结算与跨线程 steering）。
- 2026-12-30：**HN1.5.5（第二段）**（continuable 子 agent 独立 runner 与跨线程
  steering）：
  - `materialize-tracked` 在 observer start 后为每个 continuable 子 agent 调用
    `ensure-agent-runner`；子回合、取消与 inbox 写都在它自己的 runner 线程上。
    `agent-send` 保持 HN1.5.4 的同步驱动契约：目标空闲且唤醒时等待回合完成，目标
    忙时排 `:send` 命令。
  - `agent-pump-commands` 改为一次取一条输入命令再应用；`%agent-run-maintenance-direct`
    结束时也应用维护期间排队的输入命令。维护期间到达的通知因此会逐条进入 inbox，
    并在维护调用返回前跑完（保持同步驱动的“返回即稳定”），而不是留在邮箱里等下一轮。
  - 测试夹具改为线程共享：`*cancel-trace*`/`*warnings*` 加递归锁并改为全局安装，
    `*inbox-interceptor*` 新增 `with-inbox-interceptor` 全局安装（`agent-followup`/
    `agent-steer` 仍兼容线程内动态绑定）。新增用例：continuable 子回合在自身 runner
    线程、从另一线程 steer 运行中的子回合、从另一线程 interrupt 运行中的子回合。
  - 验证：`./run-tests.sh subagent` 3/3（seam **1101 checks**、control 66、
    delegation 250）；`native.agent-loop/tests` 通过；全量 harness **120/120**；
    `check-warnings project=0 errors=0`；doc-drift/asd-coverage/umbrellas/port-shape
    通过；audit 58 systems / 736 files / 170,688 lines，I1 getf=5,959（outside
    4,362 sites / 703 files）；stats 780 prod files / 172,777 prod lines /
    getf 6,026 / plist 2,306 / json-object-field 283。
  - 余：subagent registry/inbox/pool 的并发锁，以及 `child-lock-run` 从“深度标记”
    到真正互斥的边界（多子 runner 并发结算的临界区尚未加锁；当前仍靠单驱动标记与
    同步等待契约）。one-shot 子回合不继承 recovery handler / turn wrapper；
    其余 `agent-send` 空闲唤醒调用方尚未逐一评估。
  - 下一步：HN1.5.5 线程安全收口（registry 元数据/池/关闭事务锁）与全量验收。

- 2026-12-30：**HN1.5.5（第三段 / 收口）**（subagent 与 agent registry 并发锁、调用方评估）：
  - subagent 共享状态加锁：`subagent-inbox` 的关闭事务用锁记忆化（并发 close 只跑一次
    teardown）；`activation-pool` 的槽位表与 `child-lock` 的深度表各自加短临界区锁；
    `continuable-activation-registry` 增加递归 `state-lock`，保护 resident/root-pools/
    closing-scopes/owned-children/announced/settlement-requested/busy/recheck/draining/
    disposed-p。`request-settlement`/`%settlement-drive` 的领取与退出放在同一临界区，
    空队列时清 busy 与清 recheck 原子，避免丢通知。所有权 releaser 与 `%finish-disposal`
    先在锁内改状态/取快照，再在锁外请求结算。
  - agent registry 的 `%store`/`%order` 与 announce/detach 的 flag 检查加递归
    `store-lock`；监听器派发与 `%emit-disposed` 都在锁外，修复其“并发创建同 ID 只有
    一个条目能发布”的既有承诺。
  - `child-lock-run` 经评估保留“递归深度标记”语义并保护其深度表：阻塞互斥会与子
    runner 上的同步投递/结算互相等待而死锁；同一 agent 的 inbox/会话写仍由 runner
    线程串行化（见 `eikonal.harness/docs/agent-thread.md`）。
  - 新增并发用例：agent registry 同 ID 两线程竞争只发布一个、24 个不同 ID 并发
    enter/detach 不丢条目或顺序成员；subagent 4 个子 agent 并发启动/结算后 resident
    清空、槽位归零；同一子 agent 两线程并发 close 只 teardown 一次。并发用例重复
    多轮通过。
  - `agent-send` 调用方评估：`boot/turn` 与 one-shot `drive-published-run` 依赖同步
    唤醒（投递返回即回合完成）；`working-directory`/`user-approval`/`plan-mode` 只用
    `agent-inject`（不唤醒、不等待）；`goal-round-driver` 通常运行在目标 runner 的
    status/inbox 监听器内（同线程直接执行）；`command-goal` 附件提交与 `tool-jobs`
    的唤醒路径在目标空闲时会等回合，但调用方是命令/通知线程且目标空闲，无环，维持
    契约；eikonal 侧不直接调用这些泛型。不引入非阻塞唤醒 API，保留 HN1.5.4 的同步
    契约。
  - 验证：subagent 3/3（seam **1109 checks**、control 66、delegation 250）；
    `native.agent/tests` **128 checks**；`native.agent-loop/tests` **2680 checks**；
    全量 harness **120/120**；`check-warnings project=0 errors=0`；doc-drift/
    asd-coverage/umbrellas/port-shape 通过；eikonal `make test` **388/0**、`make smoke`
    **25/0**、`make doc-refs` 通过；audit 58 systems / 736 files / 170,825 lines，
    I1 getf=5,959（outside 4,362 sites / 703 files）；stats 780 prod files / 172,914
    prod lines / getf 6,026 / plist 2,306 / json-object-field 283。
  - 收口：HN1.5.5 完成，HN1 全部子项完成。

## 6. 验证与证据

- 每个 harness 切片：跑受影响的 `/tests` 系统（`cd ../eikonal.harness &&
  ./run-tests.sh <systems>`），并重跑 `python3 tools/audit-native.py` 记录 I1–I7
  的变化；涉及启动/重载的切片跑 image 探针。
- HN1.1 / HN1.2 的 eikonal 接入：跑 eikonal `make test`、`make smoke`；GUI 交互变化
  要有真实窗口或离屏 frame 证据。
- HN1.2 必须有失败注入用例，证明“无 handler 时默认行为不变”和“有 handler 时
  可选用 restart，且决策留在 session/审计里”。
- HN1.4 必须验证 standard/minimal driver 启动、状态迁移与 reload；工具 JSON Schema
  输出不变。
- HN1.6 必须验证 dsh 会话导入、原生格式 roundtrip/resume、旧格式导出与版本迁移。
- 按各仓现有 no-gates / 证据规则执行，不把这些探针改成 CI 门禁；文档引用用
  `make doc-refs` 检查。
