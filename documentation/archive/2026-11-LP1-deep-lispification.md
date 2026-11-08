# LP1 — harness 深层 Lisp 化：从边界对象到协议与 restart

> 状态：completed（2026-11-08）。收口结论与「明确不做」见
> [`../../../eikonal.harness/docs/lispification-status.md`](../../../eikonal.harness/docs/lispification-status.md) §9。
> 上位：[refoundation-roadmap.md](../refoundation-roadmap.md) §4、§7、§8；
> 现状：[`../../../eikonal.harness/docs/lispification-status.md`](../../../eikonal.harness/docs/lispification-status.md)；
> 边界规则：[`../../../eikonal.harness/docs/plist-boundary.md`](../../../eikonal.harness/docs/plist-boundary.md)；
> 条件先例：[`../../../eikonal.harness/RESTARTS-AND-TYPED-BOUNDARIES.md`](../../../eikonal.harness/RESTARTS-AND-TYPED-BOUNDARIES.md)。
> 跨仓：本任务只改 `../eikonal.harness/`；登记在这里是因为队列只有这一处（与 AM1 的
> 登记方式相同）。eikonal 侧不跟着改。

## 0. 一句话

边界已经对象化，下一步把**行为**搬进对象与协议、把**失败**搬进 restart：一个概念一种
表示、失败点可干预、扩展点走泛型函数——而不是加更多宏或 MOP。

## 1. 开工前的核对（2026-11-08 实测）

| 事实 | 数字 / 依据 |
| --- | --- |
| 仍是移植 | 813 个生产 `.lisp` 里 **581** 个头注写 `Port of …`（72%；388 个写 `Differences from the original`） |
| 仍在 WRAP 桶 | 103 系统 / **120,408 行**（73%），`check-lisp-ification-buckets.py --loc` |
| plist 残留 | `getf` **6,845**（status 口径；集中在 `session-format-*`、`session-title`、`persistence`、`llm` service，抽样确认是 wire） |
| 双表示 | `(event cons)` 回退方法 **7** 个；`tool-runtime-execute` 的 `:result-form :typed` **只有测试一个调用点** |
| 条件系统没吃满 | 生产 `restart-case` **2** 处（5 条）、`handler-bind` **4** 处、`signal` **77** 处（多数没有 handler，只是可选通知）；裸 `(error "…")` **209** 处 |
| 可调试性薄 | `print-object` 24 个文件、`describe-object` **9** 处 |
| 文件形态 | `core/tools/src/index.lisp` **2,882** 行；`llm/llm/src/service.lisp` 1,233 行；`core/agent-loop/src/index.lisp` 1,038 行 |
| 门禁现状 | 12 个 Lisp 化守卫全绿；全量 **167** 套件 / **26,097** checks（本机沙箱 HOME 只读时 166/167，唯一红是 fs-sandbox 的 `MKDIR: Read-only file system`；按 `run-tests.sh` 头注给可写 HOME 后该套件 46/46 绿） |

结论：现有迁移把「四个 wire 出口」做对了；本任务不再动出口，只动出口**内部**。

### 1.1 2026-11-08 复核：slice 1 有个前置决定

开工前核对了双表示的载体，发现 `cons` 回退不是遗留，而是**现在的承重结构**：

- `session-events` 默认返回 wire plist（docstring 明说「durable backend 和
  pre-slice-2 readers 需要」），`session-at` 同样；
- `session-append` 冻结并写入的是 plist，`session/event` feed 发出的也是 plist；
- 生产里的 `(turn-start-event-turn event)` 等调用直接吃这些 plist，靠 `cons`
  方法读，不是测试专用。

所以 slice 1 拆成两半：**1a 先决定会话日志是 wire-first 还是 object-first**
（以及 `session-events` 的默认值），**1b 再删回退**。不先做 1a 就删 `cons`，
等于把 18 个 `session-events` + 19 个 `session-at` 调用点连同测试一起炸掉。

**1a 已收口（2026-11-08）**：选 wire 存储 + typed reader，`cons` 方法保留为唯一
seam；决定与规则见
[`../../../eikonal.harness/docs/session-event-boundary.md`](../../../eikonal.harness/docs/session-event-boundary.md)。
因此 slice 1 的出口不再是 `cons` 7→0，而是「codec 外没有事件 plist 直读」。

## 2. 切片

顺序即优先级。每片单独一个窗口、单独一个 tag；片内先写会红的守卫/测试，再改代码。

### slice 0 — 可观测性（2026-11-08 完成）

在动数据表示之前，先让对象在 REPL 里说人话——否则分不清一个事件是 decoded 还是
constructed、一条消息是原始 plist 还是对象。

- `core/session/src/event.lisp`：`print-object`（type / seq / time / decoded-or-
  constructed）与 `describe-object`（envelope + data 形状 + message 摘要）。
- `llm/llm/src/typed-message.lisp`：`print-object`（role / id / block 数 / call-id /
  error）与 `describe-object`（source、tool-call-id、wire 来源）。
- 测试：`core/session/tests/event.lisp` 两条、`llm/llm/tests/typed-message.lisp`
  一条；断言打印**不泄漏 content**。

### slice 1 — 去双入口（已完成：1a 决定 + 1b 迁移）

- **1a 已完成**：决定见 `eikonal.harness/docs/session-event-boundary.md`——
  wire 存储、typed reader、`cons` 是唯一 seam。
- **1b 迁移**：把 codec/seam 之外的 `(getf <event> …)` 全部改走 accessor。
  2026-11-08 已迁 `context/time-context/src/fold.lisp`（projection 不再重拼
  plist）；剩 `schedule/schedule/src/fold.lisp`、`core/session/src/repair.lisp`、
  `session/session-log-deepseek`。
- `llm/llm/src/message.lisp`：`create-*-message` 直接返回对象；`encode-message` 只留在
  provider adapter（`llm-deepseek` 的两个 serialize 文件）。
- `core/tools/src/index.lisp`：`tool-runtime-execute` 默认 `:typed`；plist 只给
  `tools/result` 观察者与 `tool-result-to-plist` 出口。删 `tool-result` 的 `source`
  槽退场条件写进代码注释（R4 的例外只应存在到本片结束）。

出口：`(x cons)` 方法 = 0；`tool-result-from-plist` 只在 codec 目录；生产
`:result-form :typed` ≥ 3 个调用点；`core/session`、`core/tools` 套件全绿。

### slice 2 — condition/restart 变成策略接口（部分完成）

现状是「条件分类表」：739 个 `define-condition`、545 个 `handler-case`，但恢复只有
工具审批一处。本片给失败点加选择：

| 失败点 | restart |
| --- | --- |
| provider 请求 | `retry-request` / `use-fallback-provider` / `abort-turn` |
| 会话日志损坏 | `skip-bad-line` / `truncate-log` / `abort-load` |
| 插件激活失败 | `disable-plugin` / `retry-activation` / `abort-boot` |
| 配置非法 | `use-default` / `edit-and-retry` |
| 工具失败 | 已有 `retry/continue/abort-tool-call`，推广到所有 tool |

同时把 209 处裸 `(error "…")` 收敛成具名 condition（`define-harness-error` 已有，
`core/tools/src/errors.lisp` 是样板）。

出口：生产 `restart-case` ≥ 10；至少 3 个被 `handler-bind` 使用（`refoundation-roadmap`
§7 原本就有这条，现在是 0）；裸 `(error "` < 50；`check-restarts.py` 覆盖新词汇。

### slice 3 — 协议取代回调表（部分完成：event-message）

回应 `RESTARTS-AND-TYPED-BOUNDARIES.md` §4 拒绝 CLOS method combination 的理由：
**方法没有生命周期，但 listener 对象有**。

- 事件瀑布：定义 `listener` 类（带 owner/scope），注册表持有对象；
  `defmethod handle-event ((event turn-start-event) (listener x))`；卸载是
  `unregister-listener`，不是 `fmakunbound`。
- 工具阶段：`:prepare`/`:dispatch`/`:finalize` 从 plist stage 变成 `tool-stage` 上的
  泛型方法（`outcome.lisp` 已有对象，差的是分派）。
- cordis：`reflect` / `fiber` / `epoch` 是 TS 概念名，收成 `service-registry` +
  `plugin-scope`；`plugin-scope` 的 LIFO disposer 已经是现成 Lisp 实现。**不**做热卸载。

出口：三张回调表（event / tool / plugin）改为协议 + 注册表；`cordis` 内不再出现
`reflect`/`epoch` 命名；并发套件与 `boot` 两档全绿。

### slice 4 — 值类型（不做，理由见 status §9.1）

跨模块签名大量裸 `string`：`session-id`、`call-id`、`path`、`timestamp` 能串用。

- `defstruct` 做 `session-id` / `call-id` / `timestamp`（`:constructor` 校验、
  `print-object`、`equalp`）。
- 路径边界用 `path` 对象，`fs-local` 内部保留字符串做 lexical containment（它的
  `~` 展开与 `..` 物理拼写规则依赖字符串，别动）。

出口：`check-exported-signatures.py` 加一条「不导出裸 string 的 ID」；ID 误传在加载期
报错；`fs-local` 的 ASCII/边界套件不变。

### slice 5 — 拆 god files（最后，低收益高冲突）

`core/tools/src/index.lisp`（2,882）→ registry / execution / approval / batch；
`llm/llm/src/service.lisp`（1,233）→ 拆 service；`core/agent-loop/src/index.lisp`（1,038）。

出口：单文件 ≤ 800 行；`index.lisp` 无 `defmethod`，只做 re-export。

## 3. 出口判据（汇总，全部可跑）

| 判据 | 命令 | 现在 → 目标 |
| --- | --- | --- |
| codec 外事件 plist 直读 | 扩 `tools/check-event-data.py` | 3 个文件（5 处）→ 0（`cons` 保留为 seam） |
| 裸字符串 error | 新 `tools/check-plain-errors.py` | 209 → <50 |
| 生产 restart | `tools/check-restarts.py` | 2 → 6 → ≥10，handler-bind 1 → ≥3 |
| plist 预算 | `tools/check-plist-boundary.py` | `session/` 1,786、`llm/` 843；各再降 50%，只允许 codec 文件 |
| 移植头注 | 新 `tools/check-port-headers.py` | 581/813（72%）→ <50% |
| 文件行数 | 新 `tools/check-file-size.py` | 3 个 >1000 行 → 全部 ≤800 |
| 不回归 | `./run-tests.sh` | 167/167 |
| 守卫 | `tools/check-lispification-stage.py` | 全绿 |

数字在开工当天用脚本重测并写进本文件，避免拿旧基线做假目标。

## 4. 文件所有权

- slice 1：`core/session/src/event.lisp`、`llm/llm/src/message.lisp`、
  `core/tools/src/{index,result}.lisp`、`tools/check-event-data.py`。
- slice 2：`core/tools/src/recovery.lisp`、`llm/llm-retry/`、
  `session/session-persistence-jsonl/`、`boot/{app-boot,standard-driver}/`、
  `tools/check-restarts.py`。
- slice 3：`core/session/src/`（listener）、`cordis/src/{reflect,fiber,context}.lisp`、
  `docs/`（协议说明）。
- slice 4：`util/`、`fs/fs-local/src/`、`core/session/src/envelope.lisp`。
- slice 5：`core/tools/src/`、`llm/llm/src/`、`core/agent-loop/src/`。

跨片共享文件（`core/tools/src/index.lisp`）一次只开一个窗口。

## 5. 不做什么

- 不做 MOP 全面改造、不做 reader macro、不做 image dump（roadmap §8 已定）。
- 不为了对象化而取消四个 wire 出口，也不加第五个出口。
- 不把 `defmacro` 数量当 KPI：19 个宏是对的，越多越难 `macroexpand`。
- 不假装核心插件可热卸载；`update-instance-for-redefined-class` 的活重定义等真实需求。
- 不碰 eikonal 的 CLIM/GUI 面。

## 6. 防烂尾

- 每片一个棘轮 + 一个**删除判据**（上表），只许降不许升。
- 双表示带 deadline：代码注释写 `;;; MIGRATION-UNTIL: 2026-12-31`，守卫扫描过期项。
- 每季度公布一次：`Port of` 占比、WRAP 行数、restart 数。不降就承认「移植终态」，
  把 WRAP 桶改名，不让"逐步"永远挂着。

## 7. 结果

### 2026-11-08 — slice 0（可观测性）

- 改了：`core/session/src/event.lisp`、`core/session/tests/event.lisp`、
  `llm/llm/src/typed-message.lisp`、`llm/llm/tests/typed-message.lisp`（+115 行）。
- 跑了：`./run-tests.sh core.session` **1375 checks 全绿**（含两条新测试）；
  `./run-tests.sh core/session llm.llm` 4 套件全绿（含消息打印测试）；
  `tools/check-lispification-stage.py`、`tools/check-event-data.py` 全绿。
- 数字：事件的 `print-object` / `describe-object` 从 0 → 有；打印不泄漏 content。

### 2026-11-08 — slice 1a（表示决定）+ 1b 第一处

- 决定：`eikonal.harness/docs/session-event-boundary.md`——wire 存储 + typed
  reader；`cons` 是唯一 seam，不再以 7→0 为出口。
- 改了：`context/time-context/src/fold.lisp`（`apply-time-context` 走
  `event-type`/`event-time`/`event-data`；projection 直接传事件，不再重拼 plist）、
  `context/time-context/tests/suite.lisp`（decoded-event 一条）。
- 跑了：`./run-tests.sh time-context` **69 checks 全绿**；
  `check-lispification-stage`、`check-event-data`、`check-docstrings` 全绿。
- 复核：`schedule/schedule` 是叶子（加 `core.session` 依赖会反向），保持 wire 契约；
  `repair.lisp` 是 seam 内部，`session-log-deepseek` 是 codec。codec/seam 之外已为 0。
- 守卫：`check-event-data.py` 新增第二组模式（envelope 直读）与具名位置
  （seam / codec / `schedule/schedule`），当前 **192 在具名位置，0 在外**。
- 下一步：slice 2（restart 策略接口）或 slice 3 的 listener 协议。

### 2026-11-08 — slice 1 收口 + slice 3 起步（event-message）

- slice 1：`check-event-data.py` 的 envelope 规则显示 **0 处在具名位置之外**，
  time-context 已迁；按修订后的判据（codec/seam 外无直读）视为完成。
- slice 3 起步：`core/session` 新增 `event-message` 泛型——`user-message-event`、
  `message-envelope-event`、未知类型（NIL）、raw wire plist 各一个方法；
  调用方不用先知道类名。
- 迁了 5 处：`core/session/src/repair.lisp`、`subagent/assistant-output`、
  `compaction/tool-pairing`、`context/agent-instructions`（2 处）。
- 证据：`core.session` **1380 checks**；`subagent`/`compaction`/
  `agent-instructions` 共 11 套件全绿；stage / event-data / exported-signatures /
  package-internals / docstrings 全绿。

### 2026-11-08 — event-message 全量替换 + plugin-scope 可观测

- 余下 10 处 `user-message-event-message` / `message-event-message` 调用改走
  `event-message`：auto-review（3）、skill（1）、goal（3）、agent-loop（1）、
  以及各自的包导入。
- `cordis` 的 `plugin-scope` 增加 `print-object` / `describe-object`（仍持有的
  disposer 数），scope 泄漏在 REPL 里可见。
- 证据：`agent-loop`/`skill`/`goal`/`auto-review` **10 套件全绿**；`cordis` **458
  checks**；stage / package-internals / exported-signatures / docstrings /
  restarts 全绿。

### 2026-11-08 — schemastery 可观测 + meta 读取收口

- `schemastery` 的 `schema` 增加 `print-object`（type string）与
  `describe-object`（type / required / loose / default / badges）——配置错误里
  用户看到的 schema 名，REPL 里也能看到。
- 新增 `meta-entry` 统一 meta plist 的 member 读取（`(VALUES VALUE PRESENT-P)`），
  `meta-default` 改为委托它；describe 因此**没有**新增 `getf`，plist 预算保持
  schemastery 44。
- 证据：`schemastery` **212 checks**；全量 **166/167**（唯一红是 fs-sandbox 的
  只读 HOME 环境项，与基线一致）；stage / plist-boundary / docstrings 全绿。

### 2026-11-08 — slice 5 第一步：run_code 拆出 index.lisp

- `core/tools/src/index.lisp` **2,882 → 2,346 行**；新增
  `core/tools/src/run-code.lisp`（556 行，对应上游 `ptc.ts`）。
- 上游 index/ptc 互相 import；本移植在 index 侧用 `(declaim (ftype function
  create-run-code-tool))` 做前向声明，run-code 在 index 之后加载，循环只值一条声明。
- 证据：`core.tools` **2183 checks**、native/PTC executor 各 6/8 checks；
  `check-warnings.sh --reuse` **WARNINGS-OK project=0**；asd / plist / docstrings /
  stage / package-internals / exported-signatures 全绿。

### 2026-11-08 — slice 5 第二步：scheduler 拆出 index.lisp

- `core/tools/src/index.lisp` **2,346 → 2,102 行**；新增
  `core/tools/src/scheduler.lisp`（257 行：`dispatch-scheduled-execution` …
  `tool-runtime-execute`）。
- INDEX 不引用这一块，BATCH 和 RUN-CODE 引用；加载顺序
  `index → scheduler → dispatch-pool/batch/run-code`，**不需要**前向声明。
- 证据：`core.tools` **2183 checks**、native/PTC executor 6/8；
  `check-warnings.sh --reuse` **WARNINGS-OK project=0**；asd / plist / docstrings /
  stage 全绿。

### 2026-11-08 — slice 5 第三步：execution-pipeline 拆出 index.lisp

- `core/tools/src/index.lisp` **2,102 → 1,631 行**；新增
  `core/tools/src/execution-pipeline.lisp`（486 行：`shape-dispatch-log` …
  `dispatch-tool-body`）。
- INDEX 的 view 构造引用 `shape-dispatch-log`，加 `declaim ftype`；加载顺序
  `index → execution-pipeline → scheduler → dispatch-pool/batch/run-code`。
- 证据：`core.tools` **2183 checks**、native/PTC executor 6/8；
  `check-warnings.sh --reuse` **WARNINGS-OK project=0**；asd / docstrings / stage 绿。

### 2026-11-08 — slice 5 第四步：registry 拆出 index.lisp

- `core/tools/src/index.lisp` **1,631 → 832 行**；新增
  `core/tools/src/registry.lisp`（812 行：`tool-runtime` 服务、per-scope view、
  registration、schema projections）。
- 加载顺序 `index → registry → execution-pipeline → scheduler → batch/run-code`；
  registry 的 view 构造调 `shape-dispatch-log`，前向声明仍在 index。
- 证据：`core.tools` **2183 checks**、native/PTC executor 6/8；
  `check-warnings.sh --reuse` **WARNINGS-OK project=0**；asd / plist / docstrings /
  stage 全绿。

### 2026-11-08 — slice 5 第五步：result-plumbing 拆出，index ≤ 800

- `core/tools/src/index.lisp` **832 → 732 行**（本轮从 1,631 起，共三刀）；
  新增 `core/tools/src/result-plumbing.lisp`（108 行：`%error-result`、
  `tool-aborted-result`、fused signal 等）。
- 加载顺序 `index → result-plumbing → registry → execution-pipeline → scheduler
  → dispatch-pool/batch/run-code`。
- **slice 5 对 core/tools 的「单文件 ≤800」目标达成**；仍 >1000 行的文件是
  `session-format-v0-to-v1/payload-validation.lisp`（1,492）与
  `fs-local/fsio.lisp`（1,450），属 codec/系统调用面，另立窗口。
- 证据：`core.tools` **2183 checks**、native/PTC executor 6/8；
  `check-warnings.sh --reuse` **WARNINGS-OK project=0**；asd / docstrings /
  stage 全绿。

### 2026-11-08 — execution 可观测

- `core/tools/src/execution.lisp` 增加 `print-object` / `describe-object`
  （name / call-id / agent / parent / token / conclude-turn / signal；arguments
  与 signal 不进打印）。
- 证据：`core.tools` **2186 checks**；stage / docstrings 全绿。

### 2026-11-08 — object-first 迁移启动（session reader 棘轮）

- `session-at` 增加 `&key decode`，与 `session-events` 对齐；新增
  `tools/check-session-readers.py` + `tools/session-readers.budget`，统计没写
  `:decode` 的调用点，并接进阶段守卫。
- 首批 10 处显式化：`context/agent-instructions`（3）、`skill`（1）、
  `goal/tool-goal`（1）取对象；`compaction-basic`（3）、`compaction-tool-result-pruner`
  （1）、`compaction-image-offload`（1）显式要 wire。
- 数字：production **36 → 26**，tests 270（未动）。计划是把两边都降到 0，再把
  `session-events` / `session-at` 的默认翻成对象——这样翻转不改变任何调用点行为。
- 证据：`context` / `skill` / `goal` / `compaction` **14 套件全绿**；
  `check-lispification-stage` 全绿。

### 2026-11-08 — object-first batch 2：production reader 全部显式

- 26 处 production 调用点显式化（session-title / session-projection /
  session-log-deepseek / core/session / core/agent-loop / boot/turn / jobs /
  token-meter / compaction-tool-pairing / subagent / auto-review）。
- 发现并记录 **S7**：`fold-surface` 与 `session-projection` 的 `:apply` 是 wire
  层（前者按 key 存在性校验 `surface-op`），喂 typed event 会报
  `surface-marker-missing`；这些消费者显式 `:decode nil`，迁移另开。
- 数字：production **26 → 0**，tests 仍 270。
- 证据：19 套件（agent-loop/compaction/boot/jobs/subagent/auto-review）与 8 个
  session 套件全绿；stage 守卫全绿。

### 2026-11-08 — object-first：tests 也全部显式

- 79 个测试文件、270 处补 `:decode nil`；`SESSION-EVENTS` 有两个 optional，
  省略 `from`/`to` 时补 `0 nil`，否则 `:decode` 会被当成 `from`（第一遍就是这么
  炸出 36 个 `expected REAL` 的）。
- `tools/session-readers.budget`：production **0** / tests **0**。两边调用点都表态，
  默认值可以无行为变化地翻转。
- 证据：全量 **166/167**（唯一红是 fs-sandbox 的只读 HOME 环境项）；`core.session`
  **1380 checks** 全绿。

### 2026-11-08 — object-first 收口：默认返回对象

- `session-events` / `session-at` 默认 `:decode t`；要 wire 显式 `:decode nil`。
  新增 default test 钉住新默认；`fold-surface` / `session-projection` 继续显式
  nil（S7）。
- 读数棘轮完成使命并退役：删除 `tools/check-session-readers.py` 与 budget，
  阶段守卫移除该项。
- 证据：`core.session` **1386 checks**；全量 **166/167**（唯一红为 fs-sandbox 的
  只读 HOME 环境项）。

### 2026-11-08 — slice 2 第一处（插件激活）

- 改了：`cordis/src/{package,registry}.lisp`（导出 `skip-plugin`；`activate-plugin-class`
  外层 `restart-case`；失败/跳过走同一套清理：撤回 service + dispose scope）、
  `cordis/tests/lifecycle.lisp`（两条：默认仍抛错但已清理；`handler-bind` 调
  `skip-plugin` 返回 NIL）、`docs/condition-outcome.md`（§5 增
  `skip-plugin → :skip`，§1/§7 计数 6 条 / 3 个 restart-case）。
- 跑了：`./run-tests.sh cordis/tests` **455 checks 全绿**；
  `check-restarts.py` 显示 6 条 / 3 个 / 文档 6 条；`check-lispification-stage`、
  `check-capability-parity` 全绿。
- 语义：默认不变（不调 restart 就照旧抛错），但失败路径现在**原子**——不会再留下
  半激活插件和已注册的 service。

