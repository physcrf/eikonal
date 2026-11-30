# LD1 · Lisp 原生调试/打磨任务窗口

> 状态：completed（2026-11-30；从路线图移入任务窗口，同日完成 LD1.0–LD1.7 并归档）。
> 来源：功能框架基本搭齐，后续以 debug/打磨为主；用户要求“让 AI 充分利用 Lisp
> 特性”。前置是 GT1（2026-11-30）：批处理门禁已换成 `make test` +
> `dev/checks/`，`dev/repro/` 已留给本路线的场景库。**本路线不新增门禁。**
> 2026-11-30 用户要求把路线图 LD1 移入 `tasks/` 并完成；同日执行 LD1.0–LD1.7。
> 定位：**调试/打磨执行窗口**；能力事实以 [../status.md](../status.md) 为准，任务窗口
> 规则见 [../tasks/README.md](../tasks/README.md)。拥有文件：本文、`../../dev/repro/**`、
> `../../dev/metrics/**`、`../../Makefile`、`../../run.sh`、`../../AGENTS.md`、
> `code/gui/clim-esa/debug-report.lisp`、`command-outcome.lisp`、`debugger.lisp`、
> `gui-commands.lisp`、`platform-{runtime,command}.lisp`、`eval-agent.lisp`、
> `input-trace.lisp`、`base/packages.lisp`、`code/base/document-invariants.lisp`、
> `code/document/{invariants,transaction}.lisp`、`code/typesetting/clim/errors.lisp`、
> `code/chat/harness/harness-{tool-registration*,mode}.lisp`，以及文档入口
> （`../README.md`、`../status.md`、`../tasks/README.md`、`../../dev/README.md`）。
> 执行记录表见 §11；完成后按任务规则归档。

## 0. 一句话

把 AI 的工作单位从“文件/函数”变成“条件 + 场景 + 状态差”：condition 是数据，
restart 是恢复协议，image 是工作台，macro 是场景 DSL。目标是让 AI 在秒级循环里
复现、定位、补丁、重试、存场景，而不是“读 57 万行 + 重启 + 等批处理验收”。

## 1. 现状与缺口

### 1.1 已有的零件

- `make test`：4 条核心数据完整性检查（377 条）+ `eikonal.document/tests`（28）
  + `eikonal.typesetting/tests`（185），in-process、无锁、<10s；`make smoke`
  是 offscreen 窗口冒烟；`dev/probes/` 接手手动工具。
- `dev/repl.sh`：eval / `--compile` / `--load` / `--describe` / `--apropos` /
  `--macroexpand` / `--find-definition` / `--disassemble` / `--restart` /
  `--history` / `--snap` / `--trace`。
- 命令结果协议：`command-outcome` 带 `:status` / `:condition` / `:recoveries` /
  `:undo-group`；`execute-command` 收 `:recovery`，失败后可带同一个 restart 名重调。
- 自省工具：`lisp-describe` / `lisp-arglist` / `lisp-callers` / `lisp-class` /
  `lisp-macroexpand`、`eval-log`、`image-status`。
- 现场数据：`input-trace`（最近输入 + 焦点迁移）、`eval-session` 历史、
  `document-invariants`（DI1）、部分 `print-object` / `describe-object`。
- 视觉：`--snap` 活窗口截图；`make smoke` 可离屏开/编辑/撤销/存。

### 1.2 缺口

- `dev/repro/` 是空目录：没有场景格式、没有 runner、没有“修前失败/修后通过”的
  最小复现库。
- 错误现场是散的：condition 在 `debugger`，restart 在 `command-outcome`，
  输入在 `input-trace`，状态在 document/undo，没有一份合并的 `debug-report`。
- `debugger.lisp` 还是 post-mortem：栈展开后 restart 不可调用，AI 不能“补丁后
  retry 同一条命令”。
- 自省缺 `lisp-methods`（`compute-applicable-methods`）、`lisp-who-references` /
  `lisp-who-binds` / `lisp-who-sets`、`lisp-slots`、`lisp-state`。
- strict 模式不存在：`ignore-errors` 仍是很多路径的默认，坏状态可能被吞掉。
- 打磨没有统一度量：`sb-sprof` / `sb-cover` / `room` / `gc` / `--snap` diff 没有
  接成命令，也没有 baseline。
- 没有 live-patch 纪律：镜像里改过的定义可能没同步回源码。

## 2. 设计原则

1. **Condition 是数据。** `:report` 给人看；槽给 AI 读。新增条件尽量带
   `document` / `position` / `revision` / `operation` / `expected` / `actual`。
2. **Restart 是恢复协议。** 只收关键字；`:retry` 在补丁后重跑命令体，`:continue`
   带值继续，`:skip` 取消，`:abort` 回命令边界，`:use-value` 取替代值。
3. **Image 是工作台。** 函数体/方法改动 live patch；宏/类/槽/包/asd 重启。镜像里
   改过的定义必须同步回源码，不允许“只存在于 image 的定义”。
4. **Macro 只用在场景层。** 核心继续用函数和泛型，保证可 trace、describe、
   重定义；scenario DSL 控制在 ~150 行，不做框架。
5. **自省输出有界。** 默认限 `:limit` / `:summary` / `:truncated`；AI 的瓶颈是
   上下文，不是信息量。
6. **不新增门禁。** 验证 = 场景 + 活镜像 + 指标；`make test` 只回答“数据会不会坏 /
   契约会不会断”。

## 3. 阶段

### LD1.0 协议与基线（0.5–1 天）

**做什么：**

- 写 `documentation/debugging.md`（人类 + AI 共用）：四个协议、一个修 bug 循环、
  一个 polish 判据。
- 写 `dev/repro/README.md`：文件命名、头部四段（现象/复现/期望/修复）、runner 用法。
- 记 `dev/metrics/baseline.sexp`：startup（warm/cold）、p95 按键、整页刷新、
  alloc/按键、GC 次数。机器相关，标注日期与 commit。

**交付：** 上述三份文档/数据。

**验收：** `debug-report` schema、restart 名、scenario 格式、metrics 字段固定；
没有代码改动。

### LD1.1 `debug-report`（1–2 天）

**做什么：**

- 新增 `code/gui/clim-esa/debug-report.lisp`（要用 `input-trace`、
  `command-outcome`、document 状态，放 editor 层；纯协议部分可下沉 `code/base`）。
- `condition->plist` 泛型：类、消息、槽；`:report` 仍是人的视图。
- `debug-report` 合并：condition / restarts / backtrace（≤20 帧）/ `input-trace`
  （≤20 事件）/ `*command-outcome*` / document state（class、revision、edit-epoch、
  node 数、undo 深度、annotation 数）/ 最近 eval（≤10）。
- 平台查询 `:debug-report` + harness 工具 `lisp-debug-report`；文本视图给人，
  plist 给 AI。

**交付：** 新文件、`condition->plist`、工具注册、`documentation/debugging.md` 的
schema 节。

**验收：** 故意在事务外调 `document-insert`；报告 <8KB，含 restarts、document
state、最近输入、最近命令；正常路径零额外成本（只在失败/debug 时组装）。

### LD1.2 Scenario DSL + 复现库（2 天）

**做什么：**

- `dev/repro/scenario.lisp`（~150 行）：`with-editor-scenario`、`insert`、`delete`、
  `undo`、`redo`、`goto`、`select`、`call-command`、`assert-document-text`、
  `assert-node-count`、`assert-undo-depth`、`assert-no-condition`、`snapshot`、
  `compare-snapshot`。
- `dev/repro/run.lisp`：`make repro FILE=...` / `make repro-all`；失败打印
  `@@@ 失败 [文件名] 检查名`，非零退出。
- 三个真实 bug 各一个 `dev/repro/<date>-<slug>.lisp`；头部写现象/复现/期望/修复。

**交付：** DSL、runner、Makefile 目标、三个场景。

**验收：** 三个场景修前失败、修后通过；总运行 <10s；不引入锁/报告/fresh-process。

### LD1.3 自省工具（2 天）

**做什么：**

- `lisp-methods`：`compute-applicable-methods` + qualifiers + `find-definition-source`；
  回答“这个泛型在 text-buffer 上实际跑哪个方法”。
- `lisp-who-references` / `lisp-who-binds` / `lisp-who-sets`：`sb-introspect` 家族，
  和现有 `lisp-callers` 同形。
- `lisp-slots`：类槽、initargs、reader、类型、initform；结构化。
- `lisp-state`：document / buffer / transaction / surface / mode 的状态 plist；
  复用 `describe-object` / `print-object`，没有就补。

**交付：** `platform-runtime.lisp`、`eval-agent.lisp`、harness 工具注册。

**验收：** 三个查询（“哪个方法”“谁引用”“槽是什么”）<5s、<8KB，带 `:count` /
`:truncated`。

### LD1.4 strict 模式 + 运行时断言（2 天）

**做什么：**

- `*strict-document-checks*` 默认 NIL；`run.sh --dev` 或 `EIKONAL_STRICT=1` 时绑 T。
- `document-insert` / `document-delete` / `document-replace` 入口检查：事务打开、
  位置边界、document 身份、只读；违反时 `document-invariant-error` 带槽。
- strict 下事务提交后跑 `document-invariants`；失败带 document/revision/操作。
- `with-noted-errors` 在 strict 下改成 `cerror`（`:continue` / `:abort`），
  不再静默吞。
- 命令失败时 `command-outcome` 附 `:debug-report`（仅 strict）。

**交付：** `document-invariants.lisp`、document 写入口、`run.sh`、`with-noted-errors`
调用点。

**验收：** 故意非法编辑给 slots + restarts；默认关时 `make test` / `make smoke`
行为不变；strict 开销可接受（场景运行 <2×）。

### LD1.5 Live restart 半场（3–4 天；可拆 LD2）

**做什么：**

- 命令边界包 `restart-case`：`:retry`（重跑命令体）、`:continue`（带值）、
  `:skip`（取消）、`:abort`（回边界）。
- `debugger` 从 post-mortem 推进到“条件活着”：显示 condition/restarts/backtrace/
  state；人和 agent 都能在条件未展开时补丁，再调 `:retry`。
- agent 路径：`execute-command` 已支持 `:recovery`；补“补丁后重调同一命令”的
  文档与测试。
- 事务边界要保证 retry 不重复提交 undo group；先在只读/可回滚命令上做。

**交付：** `command-outcome.lisp`、`debugger.lisp`、`gui-commands.lisp`。

**验收：** 一条中途失败的命令，补丁后 `:retry` 成功，document/undo 不重复、不丢；
已提交的事务不被二次提交。

### LD1.6 打磨度量（2 天）

**做什么：**

- `make profile FORM=...`：`sb-sprof` CPU/alloc，top N + p95。
- `make cover`：`sb-cover` 跑 `make test` 或一个场景，输出 HTML；找死代码。
- `make snap-diff BEFORE AFTER`：`--snap` 截图像素 diff（容差 + 区域）。
- `dev/metrics/`：baseline、最近一次结果、compare 脚本；更新只在验收后。

**交付：** Makefile 目标、`dev/metrics/`、compare 脚本。

**验收：** 三个 polish 项有 before/after（p95、alloc、GC、像素 diff、删除行数），
至少一个指标改善且无 >10% 回归。

### LD1.7 文档与总验收（1 天）

**做什么：**

- `documentation/debugging.md` 定稿：修 bug 循环、polish 判据、工具索引、例子。
- `AGENTS.md` 加“调试/打磨”小节：先问 image、live patch 同步源码、scenario 优先。
- `dev/repro/README.md` 补“怎么加场景”。
- 总验收：3 个真实 bug + 3 个 polish 项，用同一套流程，证据齐全。

**交付：** 文档、AGENTS 更新、结果记录。

**验收：** `make test` / `make smoke` 绿；`dev/repro/` ≥5 个场景；没有新增门禁；
3 个 bug 有修前/修后，3 个 polish 有数字。

## 4. 协议草案

### 4.1 `debug-report`

```lisp
(:format 1
 :time "2026-11-30T20:00:00+08:00"
 :condition (:class document-boundary-error :message "..." :slots (...))
 :restarts ((:name :retry :description "...") ...)
 :backtrace ((:index 0 :function "..." :source ("file" . 123)) ...) ; <=20
 :command (:name com-... :args (...) :status :failed :code "...")
 :input ((:kind :key :detail "..." :time ...) ...)                  ; <=20
 :document (:class text-buffer :revision 42 :edit-epoch 43
            :nodes 120 :undo-depth 3 :annotations 8)
 :evals ((:form "..." :result "...") ...)                           ; <=10
 :truncated (:backtrace t :input nil))
```

### 4.2 Scenario

```lisp
(with-editor-scenario (:name "undo-after-insert" :file "tmp/doc.md")
  (insert "abc")
  (undo)
  (assert-document-text "abc")
  (assert-undo-depth 0)
  (snapshot "after-undo"))
```

文件头四段：现象 / 复现 / 期望 / 修复（`fixed-by` 可后填）。

### 4.3 Restart 名

`:retry` / `:continue` / `:skip` / `:abort` / `:use-value` / `:recompile`。
`command-outcome` 只收关键字名；`execute-command :recovery` 用同一个名字。

### 4.4 Live patch 纪律

- 改函数体/方法：`--compile` 看 warning → `--load` → 重跑场景/命令。
- 改宏/类/槽/包/asd：重启，或 MOP 迁移（谨慎，仅非核心数据）。
- 镜像里改过的定义，同一会话内同步回源码；`--history` 是复核证据。
- 不允许“只在 image 里存在”的定义进入验收。

### 4.5 指标

startup（warm/cold）、p95 按键、整页刷新、alloc/按键、GC 次数、场景运行时间、
debug-report 大小、删除行数、像素 diff。`dev/metrics/baseline.sexp` 记录日期与
commit；只接受“至少一项改善，且无 >10% 回归”的 polish。

## 5. 顺序与窗口

| 窗口 | 内容 | 估时 | 依赖 |
| :--- | :--- | :--- | :--- |
| A | LD1.0–LD1.2：协议 + `debug-report` + scenario DSL + 3 bug | 4–5 天 | GT1 的 `make test` / `dev/checks/` |
| B | LD1.3–LD1.4：自省 + strict | 4 天 | A 的 `debug-report` |
| C | LD1.5：live restart | 3–4 天 | B 的 strict/restart 协议；可拆 LD2 |
| D | LD1.6–LD1.7：度量 + 文档 + 总验收 | 3 天 | A–C |

**第一个 48 小时：** 不写全套工具；先做 `dev/repro/scenario.lisp` + 一个真实 bug 的
`debug-report`。如果这两样能把“复现—定位—验收”说清楚，再固化成宏和工具。

## 6. 验收判据

- 3 个真实 bug：scenario 修前失败、修后通过；`debug-report` 有 condition/restarts/
  state/input；修复点有 before/after。
- 3 个 polish：指标 before/after（p95、alloc、GC、像素 diff、删除行数），至少一项
  改善且无 >10% 回归。
- live restart 至少演示一次：命令中途失败 → 补丁 → `:retry` → 同一 document/undo
  状态继续。
- `make test` + `make smoke` 绿；`dev/repro/` ≥5 个场景；没有新增门禁。
- 文档：`documentation/debugging.md`、`dev/repro/README.md`、AGENTS 更新。

## 7. 非目标

- 不重建批处理门禁；不加锁/报告/fresh-process 编排。
- 不写通用测试框架；scenario DSL 控制在 ~150 行。
- 不在生产路径常开 instrumentation；strict 默认关。
- 不做完整的 MOP 活迁移；结构改动仍重启。
- 不追求“每个错误都有 restart”；只在命令边界和可恢复状态上做。

## 8. 风险

- **live restart 的事务语义**：retry 可能重复插入/重复提交 undo。先在只读或可回滚
  命令上做，再扩到编辑命令；每条命令要有“可重试”判据。
- **strict 模式开销**：断言只进 dev 档，生产默认关；用场景运行时间对比确认 <2×。
- **AI 过度打补丁**：活镜像改完必须同步源码；“没有只存在于 image 的定义”写进
  AGENTS.md；`--history` 留证。
- **报告过大**：`debug-report` 默认限 20 帧/20 事件/10 eval，带 `:truncated`；
  超限先摘要再展开。
- **scenario DSL 膨胀**：超过 150 行就停，先证明 3 个 bug 值得，再抽象。

## 9. 与其他路线的关系

- **GT1**：前置。批处理门禁已换成 `make test` + `dev/checks/`；本路线不复活门禁。
- **RD1（渲染）**：LD1.6 的 p95/刷新/像素 diff 是 RD1 的输入；RD1 的改动用 LD1 的
  scenario + snap 验证。
- **tasks**：LD1 是 roadmap；某个窗口真要开工时，再落
  `documentation/tasks/LD1-<phase>.md`，按 tasks/README 的规则登记。
- **status**：LD1 不复制能力事实；能力/缺口以 [../status.md](../status.md) 为准。

## 10. 开放问题

- `debug-report` 放 `eikonal.editor.base` 还是 `eikonal.base`？它要 `input-trace` /
  `command-outcome`，倾向 editor 层；纯协议（condition->plist）可下沉。
- live restart 跑在 frame 线程还是 agent 线程？事务/undo 的 owner 怎么标？
- scenario DSL 用 headless buffer 还是真 frame？哪些命令必须真 frame（accept、
  键位、鼠标）？可能分两层：headless 场景 + `make smoke` 的窗口场景。
- metrics baseline 是否机器相关？建议存“比值 + 日期 + 机器标签”，不要只存绝对值。
- 是否把 `dev/repro/` 纳入 `make test`？**不。** 它是按需场景库，不是门禁；只在
  改动对应模块时手动跑。

## 11. 执行记录

| 阶段 | 交付 | 状态 | 证据 |
| :--- | :--- | :--- | :--- |
| LD1.0 | `documentation/debugging.md`、`dev/repro/README.md`、`dev/metrics/baseline.sexp` | ✅ | `make docs` 绿；baseline：warm 2222ms、key p95 0ms、layout p95 1ms、alloc 181651 B/key、GC 0（SBCL 2.6.0 / TRX40） |
| LD1.1 | `debug-report`、`condition->plist`、`:debug-report` / `lisp-debug-report` | ✅ | 新文件 `code/gui/clim-esa/debug-report.lisp`（≤8KB，超限截 evals/input/backtrace/message/args）；场景 `debug-report-timezone` / `debug-report-postmortem` 5/5 |
| LD1.2 | scenario DSL、runner、3 个真实 bug 场景 | ✅ | `dev/repro/scenario.lisp` + `run.lisp`；`make repro-all` 5/5（3 个 bug 场景 + undo/annotation 2 个回归） |
| LD1.3 | `lisp-methods` / `lisp-who-*` / `lisp-slots` / `lisp-state` | ✅ | 平台查询 + 7 个 harness 工具；`print-object` 311 方法，50 条上限 44654→9064 B；`text-buffer` 32 槽；场景 `lisp-slots-finalize` |
| LD1.4 | strict 模式默认关、运行时可开、入口断言 | ✅ | `run.sh --strict` / `EIKONAL_STRICT=1`；`*EIKONAL-STRICT*` + `*STRICT-DOCUMENT-TRANSACTIONS*`；`with-noted-errors` 在 strict 下 `cerror`；失败 outcome 附 `:debug-report`；默认路径不变（377/377） |
| LD1.5 | 命令边界 live restart + debugger | ✅ | `execute-command` 提供 `:RETRY/:CONTINUE/:SKIP/:ABORT`；`M-x lisp-command-restart-toggle` 开人侧提示；探针 `dev/probes/check-live-restart.lisp` 7/7（失败→补丁→retry 成功，attempts=2） |
| LD1.6 | `make profile` / `make cover` / `make snap-diff`、metrics 对比 | ✅ | `make metrics/metrics-compare/polish/profile/cover/snap-diff`；baseline→latest 无 >10% 回归；polish：methods 44654→9064 B、report args 100421→920 B、正常路径 433µs→0；cover HTML 生成；snap-diff 1/5000 px |
| LD1.7 | `debugging.md` 定稿、AGENTS 调试小节、总验收 | ✅ | `debugging.md`、`AGENTS.md` §调试/打磨、`status.md` §1；`make test` 377/377、`make smoke` 5/5、repro 5/5、live 7/7 |

## 12. 结果

### 改了哪些文件

- 文档/任务：`documentation/debugging.md`（新）、`documentation/README.md`、
  `status.md`、`tasks/README.md`、`AGENTS.md`、本文、`dev/repro/README.md`、
  `dev/metrics/{baseline,polish}.sexp`。
- 调试工具：`code/gui/clim-esa/debug-report.lisp`（新）、`command-outcome.lisp`、
  `debugger.lisp`、`gui-commands.lisp`、`platform-{runtime,command}.lisp`、
  `help-data.lisp`、`base/packages.lisp`、`eikonal.editor.asd`；
  `code/document/{undo,packages}.lisp`、`code/typesetting/clim/errors.lisp`。
- 场景/指标：`dev/repro/{scenario,run}.lisp`、5 个 `dev/repro/2026-11-30-*.lisp`、
  `dev/metrics/{measure,compare,polish,profile,cover}.lisp`、`snap-diff.py`；
  `Makefile`、`run.sh`、`run.lisp`；探针 `dev/probes/check-live-restart.lisp`。

### 跑过哪些命令与数字

- `make test`：377/377，绿；`make smoke`：5/5，绿。
- `make repro-all`：5/5（3 个 bug 场景 + 2 个回归场景）。
- `dev/probes/check-live-restart.lisp`：7/7（`:retry` 后 attempts=2，新事务）。
- `make metrics` + `make metrics-compare`：startup 2222→约 2305ms（+3.7%）、
  key p95 0、layout p95 1ms、alloc 181651→182682 B/key（+0.6%），无 >10% 回归。
- `make polish`：lisp-methods 44654→9064 B；debug-report command args
  100421→920 B；正常路径 debug-report 开销 433µs→0。
- `make cover`：document/typesetting 重编译 + 套件（197/197）→ HTML
  `dev/metrics/cover/`；`make snap-diff` 自测 1/5000 px。
- `make docs`：链接与退役术语绿。

### 找到并修掉的真实 bug（每个都有场景/探针）

1. `%DEBUG-TIME-STRING` 把时区小时当分钟（+08:00 打成 -00:08）→
   `2026-11-30-debug-report-timezone.lisp`。
2. `lisp-slots` 对未 finalize 的类返回 0 槽；修 finalize 后又在
   `slot-definition-readers` 上对 effective slot 报错 → `2026-11-30-lisp-slots-finalize.lisp`。
3. 事后 `debug-report` 混入当前栈的 restarts/backtrace →
   `2026-11-30-debug-report-postmortem.lisp`。
4. `lisp-methods` 对 `(eql ...)` specializer 直接 `symbol-name` 崩 → 修
   `%PLATFORM-SPECIALIZER-NAME`（`make polish` 覆盖 `print-object`）。
5. `help-find-symbol` 在非 eikonal frame 上调 `find-applicable-command-table`，
   每次加载打印一条错误 → 加 `(typep frame 'eikonal)` 守卫。

### 遗留

- `eikonal.eikon` 的 `check-eikon-include` 旧路径断言仍红（与 LD1 无关；
  独立脚本，未改）。
- live restart 只在 agent 路径 + 离屏探针验证；真实窗口里的人侧提示
  （`lisp-command-restart-toggle`）没有人工验收。
- `debug-report` 的结构化 backtrace 是 SBCL 专有；其他 Lisp 只留文本。
- metrics 的 p95 粒度是毫秒，小文档多为 0–1ms；baseline 机器相关。
- strict 只在 `--strict` / `EIKONAL_STRICT=1` 开，没有跟着默认 `--dev` 自动开
  （避免每个键都跑全文档不变量）。
