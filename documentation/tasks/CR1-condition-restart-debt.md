# CR1 条件恢复债务与吞错审计收口

> 状态：`completed`（待效果确认）（2026-12-28 立案并完成 CR1.0–CR1.5；2026-12-30 核对 §7）。
> 来源：2026-12-28 对 eikonal 的 Lisp 特性利用审查。结论是条件分类、错误表面和
> restart 协议已经成形，但生产路径上仍有一批显式 `swallow-debt`，且当前审计口径
> 与 [error-policy.md](../error-policy.md) 的记录已经不一致。
> 范围：既有 `swallow-debt` 的逐点收口；未标注 `ignore-errors` 的审计和归类；修正
> 审计脚本/文档基线；在需要恢复的生产者处补 `handler-case` 报告或命名 restart。
> 不做：把已批准的清理/元数据吞错一律改掉；给每个错误都造 restart；重写条件分类；
> 把审计改成 CI 门禁；在没有恢复语义的地方用 restart 掩盖失败。
> 相关：[error-policy.md](../error-policy.md)、[error-surface.md](../error-surface.md)、
> [command-layer.md](../command-layer.md)、
> [error-policy.lisp](../../code/conditions/error-policy.lisp)、
> [self-modification.md](../self-modification.md)、
> [harness-tool-registration-platform.lisp](../../code/chat/harness/harness-tool-registration-platform.lisp)、
> [eval-agent.lisp](../../code/gui/clim-esa/eval-agent.lisp)、
> [math/structure.lisp](../../code/math/structure.lisp)。

## 0. 一句话

条件系统缺的不是第四种条件类，而是让每个失败点明确回答：谁能恢复、恢复后还能不能
留下证据、恢复不了时由谁报告。

## 1. 现状与基线

### 1.1 2026-12-28 的审计输出

在当前工作树运行：

```sh
python3 dev/tools/count-swallows.py --debt-list
```

得到：

```text
SWALLOWS total=953 approved=832 debt=51 unannotated=70
```

`--debt-list` 列出 51 个显式债务；70 个未标注点不在这个列表里。
[error-policy.md](../error-policy.md) 仍记录
`approved=835, debt=50, unannotated=0`（`total=885`）。这是本次立案时看到的
文档/工作树差异，不把任何一个数字当成永久基线；开工先重跑并记录新结果。

审计脚本是手动探针，不是门禁。它的作用是让“哪里还在吞错、为什么吞”可见，
不是把数字压到零。

### 1.2 51 个显式债务的分组

按代码位置和风险分组如下；数字是 2026-12-28 工作树的静态计数。

| 组 | 数量 | 位置 | 主要风险 |
| :--- | ---: | :--- | :--- |
| A 自修改、安全与证据 | 18 | `harness-deployment` 4、`harness-platform-query` 3、`harness-tool-registration-platform` 7、`eval-child` 2、`eval` 2 | 权限收敛、保护路径识别、pending-restart/loop log、provenance 失败后留下不安全或不可信的现场 |
| B 包与会话回滚 | 16 | `eval-agent` 14、`package/installed` 1、`package/transaction` 1 | checkpoint/恢复目录、回滚扫描、revert 后缓冲区恢复失败会留下半成品 |
| C 编辑与公式主路径 | 15 | `editor-edit-apply` 1、`math/structure` 5、`math/eikon-formula-commands` 2、`math/formula-nodes` 3、`math/input-engine` 3、`math/input-mode` 1 | 漏插入/漏替换/漏删、丢撤销、光标或提交状态与文档不一致 |
| D 派生显示数据 | 2 | `eikon/display` 1、`eikon/image/dsl-data` 1 | 刷新失败后目录、编号或绘图数据陈旧 |

合计 51。每个位置的原注释已经写明“失败会留下什么”，这是本任务的输入，不是
重新猜测的依据。

### 1.3 70 个未标注点

它们包括生产代码和测试代码；例如 `restart-lifecycle.lisp`、`api/editor/frame.lisp`、
`math/formula.lisp`、`code-cell-commands.lisp`、`tabs.lisp`，以及若干测试文件。
审计脚本目前只排除名为 `test` 的路径部件，不排除名为 `tests` 的目录；这会直接影响
“生产点”和“测试点”的读数。

处理原则是先分开生产/测试口径，再决定测试中的 `ignore-errors` 是批准、补标注还是
保留为测试专用容忍。不能通过修改过滤规则来让生产债务看起来变少。

### 1.4 已经成立的部分

- 条件根 `eikonal.error`、`eikonal-bug`、`eikonal-user-error`、
  `eikonal-environment-error` 已独立成低层系统；
- 命令边界会把条件、`:code` 和命名 restart 收进 `COMMAND-OUTCOME`，GUI 与 agent
  都能选恢复项；
- `noted-error` 有去重、错误 inbox 和 backtrace 开关，适合“报告一次，不打断主流程”；
- `:swallow-ok` / `:swallow-debt` 两类注释已经形成可审计的约定。

本任务只是补齐最后一公里，不重写这些框架。

## 2. 目标与非目标

### 2.1 目标

1. 对 A–D 四组的每个债务点做出明确决定，而不是继续让它只带一个“以后处理”注释。
2. 安全、证据和主写路径的失败有可见报告或可选择的恢复，不把失败写成成功。
3. 保留 `ignore-errors` 的合法位置：清理、可选探测、显示降级、缓存失效；这些位置
   必须有理由和标注。
4. 未标注点被归类为生产/测试，并给出决定；不新增未标注吞错。
5. 每个真正改成 restart 的位置，都有失败注入探针证明恢复项和失败现场都存在。

### 2.2 非目标

- 不把 832 个已批准点改成 restart；它们中的大多数是清理或探针。
- 不为消除债务而改变业务行为，例如把可以继续显示的内容强制失败。
- 不把条件统一转成字符串或 `COMMAND-OUTCOME` 里的摘要；条件对象仍是边界协议。
- 不让 `eikonal-bug` 被 restart 或 `ignore-errors` 静默吞掉。
- 不把审计脚本接入 CI；验证仍按项目的按需探针/no-gates 规则执行。

## 3. 每个点的处理原则

| 现场 | 选择 | 约束 |
| :--- | :--- | :--- |
| 请求合法但当前不可接受 | `eikonal-user-error` | 一行摘要，不默认附 backtrace |
| 外部环境拒绝，调用方可以换策略 | `eikonal-environment-error` | 生产者在能命名恢复点时提供 restart |
| 可选元数据、清理、显示降级 | 带 `swallow-ok` 理由的 `ignore-errors` | 只说清“为什么可以吞”，不写空泛理由 |
| 需要观察但不想展开栈 | `handler-bind` + 记录/报告 | 不把控制流交给未经验证的恢复 |
| 需要转成项目条件或用户可见失败 | 带 `:report` 的 `handler-case` | 保留原条件作为 cause 时不得丢 context |
| 调用方能重试/跳过/改用备选 | 生产者的 `restart-case` | restart 名稳定、`:report` 清楚；对外沿用命令边界的恢复选择 |

补充规则：

- **恢复位置由失败点决定，不按调用方便决定。** 内层知道哪些状态还完整，就在内层
  建立 restart；命令边界只收拢和呈现，不替生产者猜恢复语义。
- **恢复成功不抹掉现场。** `COMMAND-OUTCOME` 可以按策略重置成功，但错误 inbox、
  自修改审计或证据记录保留原始失败，避免“恢复一次出现两条失败”或“恢复后看不出
  曾失败”。
- **安全/证据路径 fail-closed。** 权限收敛、保护路径识别、pending-restart、loop-log、
  provenance/source-hash 的吞错不能只是换成日志；无法继续时应明确拒绝或请求重启。
- **显示刷新可以降级，但必须留下陈旧标记。** 显示失败若只影响重绘，可以保留，
  但下次刷新/打开应有机会重算；现在无法判断是否陈旧的路径优先报告。
- **测试点单独处理。** 测试中的吞错若用于故意构造失败，标为测试范围并说明；不要
  把测试豁免混进生产 `swallow-ok` 数字。

## 4. 切片

### CR1.0 审计口径与基线

- 重跑 `count-swallows.py`，记录 total/approved/debt/unannotated；
- 明确 `tests` 目录是否属于测试豁免；如果调整脚本，同时输出调整前后的生产/测试
  计数，保证不是靠过滤制造“零债务”；
- 更新 `error-policy.md` 的基线数字和口径；
- 把“文档里写 0 未标注、工作树实际 70”作为开工事实处理，不先争论数字。

出口：基线可复现，债务和未标注都能按生产/测试分开看。

### CR1.1 A 组：自修改、安全与证据（18）

先做，因为失败会留下错误权限、缺失证据或漏重启。重点位置：

- `harness-deployment` 的会话权限收敛；
- `harness-platform-query` 的保护路径/受保护命令识别；
- `harness-tool-registration-platform` 的定义快照、pending-restart、loop-log、finish
  verdict；
- `eval-child` 的 provenance/source-hash；
- `eval.lisp` 的 worker 超时/中止后的继续状态。

对于保护路径识别和权限收敛，优先 fail-closed 或带 report 的拒绝；对于可以重读
服务/会话查询的点，才建立查找/设置 restart。不得把安全边界上的 `ignore-errors`
简单改成 `handler-case` 后继续执行。

### CR1.2 B 组：包与会话回滚（16）

处理 `eval-agent` 的包目录 checkpoint/恢复、revert 后缓冲区恢复、回滚目录扫描，以及
`package/installed` 的启动发现和 `package/transaction` 的 promote/rename。

这些位置有些会与 RG1 的注册表快照相邻，但本任务只负责失败的报告/恢复选择；注册表
状态本身的快照与还原归 RG1。先约定两者不重复吞掉同一个失败。

### CR1.3 C 组：编辑与公式主路径（15）

处理编辑应用和公式插入/替换/删除/提交路径中的 session/document 探测失败。

典型问题不是“可以继续”，而是“继续后用户看到成功但文档没改”。这些路径优先在
命令边界给出用户可见失败；只有调用方具有明确重试/换目标/放弃语义时才加 restart。

### CR1.4 D 组：派生显示数据（2）

处理生成块和图片绘图数据刷新。这里允许显示降级，但要记录过期，不能把陈旧数据当作
新数据继续传播。预计这两个点可以经过作者确认后保留为带理由的 `swallow-ok`，而不是
强行改成可重试操作。

### CR1.5 未标注点（70）

- 先分开生产/测试；
- 生产点按第 3 节四选一，不能只补一句模糊标注；
- 测试点决定是测试专用豁免还是同样补标注；
- 如有新债务，登记到本页而非只留在注释里。

本切片的目标不是减少所有 `ignore-errors` 的数量，而是让每个点都有明确归属。

建议顺序：CR1.0 → CR1.1 → CR1.2 → CR1.3 → CR1.4 → CR1.5。A、B 两组不能因为
“暂时不影响显示”而跳过。

## 5. 实现与验证记录

### 5.1 CR1.0 审计口径（已完成）

- `dev/tools/count-swallows.py` 现在把路径中含 `test`/`tests` 的部件单独归入测试范围，
  同时打印 `SWALLOWS`（生产）与 `TESTS`（测试）两组数字；`--list` / `--debt-list`
  默认列生产点，新增 `--test-list` / `--test-debt-list`。
- 改前（旧脚本、未分测试）：`total=953 approved=832 debt=51 unannotated=70`。
- 同日 A 组与测试范围标注后：`SWALLOWS total=900 approved=813 debt=33 unannotated=54`；
  `TESTS total=35 approved=35 debt=0 unannotated=0`。
- 全部切片完成后：`SWALLOWS total=849 approved=849 debt=0 unannotated=0`；
  `TESTS total=35 approved=35 debt=0 unannotated=0`。
- 测试范围的 5 个未标注点都是测试自身临时目录/文件清理，已补 `swallow-ok` 理由；
  没有通过过滤规则减少生产债务。

### 5.2 CR1.1 A 组：自修改、安全与证据（已完成）

| 点 | 原行为 | 选择 | 证据/探针 |
| :--- | :--- | :--- | :--- |
| `harness-deployment` 权限收敛（4） | 服务/会话查询与 set 失败被 `ignore-errors` 吞掉，会话留在旧权限 | 新增 `harness-permission-reconcile-error`；服务存在时查询/set 失败 fail-closed；极简档没有服务才无操作 | `check-error-policy` 覆盖错误条件与阶段；`check-repair-attempt` / `make test` 回归 |
| `harness-platform-query` 保护路径识别（3） | 路径识别/解析失败会被当作普通命令放行 | 移除吞错；解析失败仍进入候选检查，异常上抛到 pre-execute 边界 | 代码走查；安全边界 fail-closed |
| `harness-tool-registration-platform`（7） | 定义快照、pending-restart 请求、loop-log、finish pending/scene 查询静默吞错 | 定义快照对 defun/defgeneric/defmethod/defmacro 失败中止；非覆盖表单记录 `DEFINITION SNAPSHOT: FAILED`；restart 请求与 loop-log 失败进入输出；finish pending 查询上抛，scene 失败使截图证据拒绝；摘要失败保留 raw fallback 并标 `swallow-ok` | `check-repair-attempt` 21/0；`check-registry-state` 24/0；输出出现 `LOOP-LOG: FAILED` |
| `eval-child`（2） | provenance/source-hash 读不到时返回 NIL | 改为直接读取，失败上抛，不携带 NIL 证据 | `make test` 回归；provenance 读取路径不再吞错 |
| `eval.lisp` worker watchdog（2） | 超时 interrupt 失败被吞；终止 watchdog 被吞 | interrupt 失败改 `with-noted-errors` 报告；终止 watchdog 是清理，标 `swallow-ok` | 代码走查 |
| `harness-delegation`（3 个未标注） | 能力门禁读执行上下文失败会放行 | 门禁失败返回 `DELEGATION_GATE_ERROR` deny，不调用 next | 代码走查 |
| `harness-live-stream`（2 个未标注） | 清/写 restart-ready 失败被吞 | 清 marker 走 `with-noted-errors`；mark 失败记录 noted-error 并保留 pending；`selfmod-mark-restart-ready` 写盘失败不再伪造 `:ready` 审计 | 代码走查 |
| `selfmod/pending-restart`（3 个未标注） | 三个 marker/record 清理吞错 | 均为 best-effort 清理，补 `swallow-ok` 理由 | 代码走查 |
| `platform-command`（3 个未标注） | 命令建议元数据读取吞错 | 建议候选是可选元数据，补 `swallow-ok` 理由 | 代码走查 |

### 5.3 CR1.2 B 组：包与会话回滚（已完成）

- `record-package-checkpoint`：`cp -a` 失败清理半成品并报
  `PACKAGE_CHECKPOINT_FAILED`；`note-package-change` 不再吞 hook 错误（checkpoint 是
  回滚前提，失败阻止本次变更）。
- `%restore-package-checkpoint`：rm/cp/marker 清理逐步用 `handler-case` 收集
  `(:stage :reason)`，返回 `(values restored-p failures)`；不再把部分包目录恢复当成功。
- `%refresh-reverted-buffers`：读盘/替换失败进入 failures；写时间只是元数据，保留
  `swallow-ok`。返回 `(values count failures)`。
- `%revert-last-turn-raw`：目录扫描直接上抛；路径读取/受影响文件解析/包恢复/刷新失败
  收集到结果 `:failed`；`%revert-rollback-status` 在 `:failed` 非空时返回 `:partial`；
  `revert-last-turn` 命令显示失败数与前一条原因。
- `package-initialize` 的启动发现改 `with-noted-errors`；`package-promote` 的 rename
  失败报 `PACKAGE_PROMOTE_FAILED`，不留下静默的半 promote。

### 5.4 CR1.3 C 组与 CR1.4 D 组（已完成）

- C 组：公式插入/替换/提交/删除、token 写入、键入路径、模式切换、事务 owner/光标同步
  的 session/document 探测改为直接查询；失败交给命令边界或调用方，不再静默退回
  “无 session/原地重排”。`editor-edit-apply` 的 goal 光标映射失败使整批事务回滚，
  不再半应用。未新增命名 restart；这些路径已有命令边界的条件呈现。
- D 组：生成块刷新失败走 `with-noted-errors`（下一次排版 prepare 会重试）；绘图数据
  refresh 失败记录 noted-error，并把相关数据文件从 file cache 移除以保证下一轮 sweep
  会再次重试，而不是永久陈旧。

### 5.5 CR1.5 未标注点与验证

- 剩余 54 个生产未标注点逐点补了理由或改为报告：可选 UI/主题/焦点查询、显示刷新、
  清理、回退路径标 `swallow-ok`；worker watchdog、markdown 键绑定、restart 生命周期
  的关键失败改 `with-noted-errors` 或直接上抛。
- 测试范围 5 个未标注点标为测试自身临时目录/文件清理的 `swallow-ok`。
- 探针：`check-error-policy` 8/0（权限收敛、保护路径、delegation 门禁、快照失败兜底、
  revert 分类/缓冲区失败、package hook 传播）；`check-source-checkpoint` 10/0、
  `check-package-checkpoint` 2/0、`check-repair-attempt` 21/0、
  `check-registry-state` 24/0、`check-self-modification` 42/0；
  `make test` 388/0、`make doc-refs` 0 失败。真实窗口/自开发会话手试待作者确认。

## 6. 验收口径

- `count-swallows.py` 的显式债务清零，或每个剩余点都由作者明确改判为批准并写明理由；
- 未标注点为 0，且生产/测试口径分开；
- A 组的安全/证据路径在失败注入时不会 fail-open，也不会把处理结果写成成功；
- B/C 组的关键失败在命令边界可见，或由生产者提供了实际可选的 restart；
- 错误 inbox、`noted-error` 去重、`COMMAND-OUTCOME` 的恢复项和原有命令语义不回归；
- 相关探针和 `make test` 通过；GUI/交互路径按项目规则另做真实窗口或离屏 frame 证据；
- 文档中的审计基线更新，任务页留下每点的决定和验证记录。

## 7. 已决与剩余待确认

实施前的四个问题已按 §5 实施记录收口，当前无新增待作者确认的设计项：

- `tests` 目录算独立的测试口径（不混进生产 `swallow-ok`），测试代码也逐点标注；
  已在 §5.1 落地。
- D 组派生显示刷新允许降级为报告并让下一次刷新/排版重试，不直接拒绝继续，也不留
  永久陈旧；已在 §5.4 落地。
- 70 个未标注点并入 CR1 一起归类，没有拆成独立审计任务；生产/测试均已在 §5.5
  收口。
- 恢复成功后仍保留失败证据：按现有 policy 执行（错误 inbox、selfmod 审计、证据文件
  各自保留原始失败）；实现中的具体落点见 §5.2（如 scene 失败拒绝截图证据、
  restart-ready 写盘失败保留 pending）。遇到重复记录再另案收口。
