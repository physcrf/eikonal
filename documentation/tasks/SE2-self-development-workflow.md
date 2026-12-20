# SE2 自开发模式：活镜像状态、验收独立性与重启闭环

> 状态：`completed`（2026-12-20 开窗；SE2.1–SE2.5 完成，待作者效果确认）。
> 来源：作者 2026-12-20 对 eikonal 自开发模式的评价；明确**不考虑团队化**，按单人、可信本机、
> 用户发起 agent 执行的工作流收敛。
> 范围：自开发模式（`runtime-dev` / `runtime-dev-lite` 与 `run.sh` 的 dev 回路）的活镜像状态
> 可回滚性、验收证据独立性、重启后的续验体验、自述数字与个人回路记录。不改 SE1 的边界/TCB
> 方向，不重做 package/harness/GUI。
> 相关：[SE1](SE1-self-modification-extension.md)、[self-modification.md](../self-modification.md)、
> [no-gates.md](../no-gates.md)、[runbook.md](../runbook.md)、
> [dev/self-modification.sexp](../../dev/self-modification.sexp)、[run.sh](../../run.sh)、
> [harness-tool-registration-platform.lisp](../../code/chat/harness/harness-tool-registration-platform.lisp)。
>
> 本页只登记规划，不是已开窗的实现记录。开工前由作者确认切片与顺序；结果写回 §5。

## 0. 一句话

在单人可信环境里，把自开发模式从「机制齐全」推进到「日常可靠」：热改的状态代价看得见，
验收不容易自证，重启后能接着验证；不把它做成团队平台或安全沙箱。

## 1. 评价结论与基线

2026-12-20 评价结论（本任务的来源）：

- 自开发模式是自洽的个人 Lisp 工作台：默认 `run.sh` 即 `runtime-dev` + 自开发回路，活 image、
  验证闭环、pending-restart/supervisor 和扩展能力沉淀都契合作者工作流；按这个定位评价
  8.5–9/10。
- 不要求外部 capability broker/OS 隔离、多用户权限或自动自演化；当前「用户发起、agent 执行、
  owner 最终验收」的边界可接受。
- 仍需解决的不是团队安全，而是个人回路的三类摩擦：状态回滚不完整、验收可能自证、重启后
  续验不连贯；另外自述数字应尽量由代码生成。

当前基线（2026-12-20，本机）：

| 项 | 现状 |
| :--- | :--- |
| `run.sh` 默认 | `runtime-dev` + 自开发回路；`--no-dev` / 标准模式可关 |
| 平台工具 | `runtime-dev` 24 个；`runtime-dev-lite` 7 个；`lisp-inspect` 22 个 op |
| SE1 探针 | `make self-modification` 42/0，supervisor 重启演练通过 |
| 评价确认的强项 | live image 自我模型、冷/热验证分层、pending-restart/supervisor、能力注册与扩展提升、边界与 TCB 清单的诚实说明 |
| 已知自述漂移 | SE1 任务页写 19 个 `lisp-inspect` op（当前 22）；harness 侧平台契约写 27 个平台工具（当前 eikonal 实现 24） |

评价中确认的强项：

1. **活 image 优势**：`lisp-inspect` 直接查真实定义、方法、槽、hook、扩展与镜像身份，改函数后
   能在当前窗口立即使用。
2. **验证闭环**：`run-probe` 的独立子进程/独立 FASL 与 state、`repair-verify` 的父红/头绿、
   函数级回滚、pending-restart 与截图/证据等级，解决的是「别被模型自证骗了」。
3. **结构变化边界**：函数级补丁可热应用，宏、package、类布局、`.asd` 走重启；方向务实。
4. **扩展路径**：开发扩展 → 事务加载 → capability 注册 → owner 批准 → promote，不要求每次
   扩展都改核心。
5. **范围克制**：自动自修改不启用，保留 owner 最终验收；文档明确当前工具层拒绝不是任意
   `lisp-eval` 的安全边界。

本任务**不做**：

- 不做团队化、多用户、多租户或对外平台；不改变 `run.sh` 默认自开发档。
- 不做外部 capability broker/OS 隔离（SE1.1 的目标），也不以其作为本任务前置。
- 不做自动自修改/自演化，不启用自动路径白名单。
- 不重做 package/harness/GUI；不引入 CI 或提交门禁。

## 2. 切片

### SE2.1 活镜像状态覆盖与回滚诚实性（高，优先）

**目标**：让「哪些热改能完整回滚、哪些必须重启、哪些状态根本不在快照里」可见；不把函数级
回滚说成语义级回滚。

**做法**：

1. 盘点 live image 修改会触及的状态：fdefinition/setf/generic methods、全局 special、hook/
   command/mode/type 注册表、package/ASDF、缓存、线程/定时器。
2. 在 [self-modification.md](../self-modification.md) 或等价稳定文档中列覆盖表：
   live 可回滚 / 需重启 / 不可回滚；说明 `checkpoint` 仍是 load recipe，不是镜像快照。
3. 让 `lisp-source {op:"repair-attempt"}`（及相邻回滚入口）区分完整恢复、部分恢复与
   `:restart-required`；快照没有覆盖的状态不得报告「已恢复」。
4. 可选：选一两个高价值状态类做试点（例如命令/hook 注册表或少量全局 special），先写清
   恢复语义再实现；不追求全镜像快照。

**验收**：

- 覆盖表存在，且与实际快照范围一致；至少一个「未覆盖状态」的负例被明确拒绝/标记。
- 试点状态类有「修改—失败—恢复」探针；`make self-modification` 的 42 项与 supervisor 演练
  不回归。
- 不改 SE1 的边界/TCB 口径；GUI 可见行为若有变化，附离屏 frame 或真实窗口证据。

**范围外**：完整 image dump/restore；恢复线程、定时器或所有全局状态；外部隔离。

### SE2.2 验收独立性与探针溯源（高）

**目标**：让「agent 自检」和「用户验收」在证据上分得开；不依赖外部 TCB 也能看见哪些探针/
证据是 agent 自己写的。

**做法**：

1. `run-probe` / `repair-verify` 的返回与 finish 证据记录探针来源：路径、SHA256、agent 还是
   owner 编写、以及探针是否在本次回合内被改动。
2. 证据/摘要中显式标记 `self-check` 与 `owner-acceptance`；agent 改过的探针不得被当作独立
   验收，但可以继续作为自检。
3. 对 L2/L3 的重要改动，提供让 owner 指定验收探针的入口；若暂不做入口，至少保持来源可见。
4. 不把「记录作者」当成安全边界；仍按 SE1 的边界/TCB 口径处理真正的保护面。

**验收**：

- 同一探针改动前后，证据里的哈希/作者/来源发生变化；证据缺失或探针缺失时明确失败。
- `repair-verify` 和 `editor {op:"finish"}` 的摘要能一眼看出证据是自检还是用户验收。
- 现有自开发探针与 GUI 证据流程不回归；不新增 CI/门禁。

**范围外**：外部 verifier/OS 隔离；要求所有探针不可修改；重写 finish 证据门。

### SE2.3 重启后的续验体验（中）

**目标**：SE1 的 pending-restart/supervisor 已能重启；本片补上「重启后知道为什么停、改了
什么、下一步验什么」的个人闭环。

**做法**：

1. 让 `last-restart` / `lisp-inspect {op:"self"}` 保留并展示原因、操作、目标、session id 与
   待验证项；不要只留下一个泛化的重启时间。
2. 重启后的运行时快照/prompt 能提示：这是 pending-restart 的结果、哪些验证还没做、接着从哪里
   继续。
3. 检查会话、文档与 autosave 恢复路径；若需人工执行命令，把命令写进提示而不是依赖记忆。
4. 若自动续跑风险较大，默认只展示和提示，由用户发起下一回合；把是否自动续验留给作者确认。

**验收**：

- 至少一个结构改动触发 pending-restart → supervisor 重启的探针，重启后能看到非空的
  `last-restart` 语义信息与待验证项，session/文档恢复可核对。
- 连续触发不会产生重启循环；普通退出仍不重启。
- 不改 supervisor 的外部进程边界；不新增 OS 权限要求。

**范围外**：自动提交、自动应用边界/TCB、自动批准；团队部署的重启协调。

### SE2.4 自述数字从代码生成（低风险，可并行）

**目标**：消除「文档里的工具数/op 数与当前实现不一致」这类自述漂移；不改变运行行为。

**做法**：

1. 以 `+ACTION-SPACE-*` 与 `+LISP-INSPECT-OPS+` 等现有定义为唯一来源，生成/校验工具数、op 数
   和名称清单；沿用现有 `lisp-inspect {op:"self"}` / runtime snapshot 作为运行时口径。
2. 修正已知漂移：SE1 任务页的 19 个 op、harness 侧平台契约的 27 个平台工具，以及
   `chat.md` / 模式注释里的旧数字。
3. 文档只引用生成物或生成命令；不手写第二份计数。生成检查可以作为探针，不升级成门禁。

**验收**：

- eikonal 当前文档、模式注释与 `lisp-inspect` 自模型对同一组数字一致；跨仓契约若需要更新，
  明确记录版本/提交。
- 修改工具表后，生成检查能指出旧数字；`make doc-refs` / 现有探针通过。

**范围外**：把文档检查升级为提交门禁；重写 lisp-inspect 输出格式。

### SE2.5 个人自开发回路记录（低，可选）

**目标**：用轻量、本地的记录回答「自开发模式实际怎么用、哪里在浪费」，不做对外评测。

**做法**：

1. 在现有 `audit` / `modifications` / runtime snapshot 上追加每次 repair-attempt 或 repair-verify
   的关键事实：live 还是 cold、父红/头绿、是否回滚、是否重启、耗时、工具步数。
2. 提供本地可读摘要（命令或 `lisp-inspect` op 之一），不采集网络数据、不做自动决策。
3. 由作者按需查看；不把统计作为提交/合并条件。

**验收**：

- 跑过几次真实自开发后能回答回滚率、重启次数、常见失败形态；原始记录可人工阅读。
- 无额外后台进程、无外部遥测；no-gates 口径不变。

**范围外**：正式 benchmark、自动调参、自动修改策略。

## 3. 顺序与并行

- 默认顺序：**SE2.1 → SE2.2 → SE2.3 → SE2.5**；**SE2.4** 只动定义/文档/生成脚本，可在任意
  切片间隙并行。
- SE2.1 先写覆盖表与诚实状态，再决定是否做状态类试点；不先实现大快照。
- SE2.2 与 SE1 的边界/TCB 工作有交集时，以「证据溯源/体验」为界，不把外部隔离提前引入。
- 每片结束把改动文件、命令、数字与遗留写回 §5；每片保持可逆。

## 4. 待确认与风险

- [ ] 是否按本任务切片开工，以及 SE2.1/SE2.2 的优先级是否按建议。
- [ ] SE2.1 若做试点，选哪个状态类（命令/hook 注册表、全局 special、或其他）；是否接受只做
  覆盖声明、暂不新增快照。
- [ ] SE2.2 对 L2/L3 是否要求 owner-authored 验收探针，还是只记录来源与哈希。
- [ ] SE2.3 重启后默认只提示，还是允许自动发起下一回合继续验证。
- [ ] SE2.5 的记录范围与本地格式；是否值得做。
- 风险：给全局状态加快照可能引入更难排查的陈旧状态；探针作者标记不是安全边界，只能减少
  自证；SE1 仍在推进，改 selfmod/pending-restart 时需约定文件边界。
- 本任务不把外部 TCB/OS 隔离作为前置；若要做，回到 SE1.1，不在此扩展。

## 5. 结果

2026-12-20：SE2.1 完成。`selfmod-definition-coverage` 给出表单类别的覆盖分类；
`repair-attempt` 输出 `DEFINITION COVERAGE` 与 `ROLLBACK-STATUS`
（`:COMPLETE` / `:PARTIAL` / `:FAILED` / `:SKIPPED` / `:NOT-NEEDED` /
`:RESTART-REQUIRED`），`defparameter` 等未覆盖表单失败回滚只报 `:PARTIAL`，结构性改动报
`:RESTART-REQUIRED`；`revert-last-turn` 的结果追加 `:rollback-status`；
[self-modification.md](../self-modification.md) 新增 §5.1 活镜像状态覆盖表，明确
checkpoint 不是镜像快照。`check-repair-attempt` 21/0（含未覆盖 special 变量负例、覆盖
分类、`:COMPLETE`/`:PARTIAL`/`:RESTART-REQUIRED` 输出）。未选状态类做快照试点（任务页
标为可选），只做覆盖声明与诚实状态。

| 切片 | 状态 | 改动文件 | 验证命令与结果 | 遗留 |
| :--- | :--- | :--- | :--- | :--- |
| SE2.1 | 完成 | `code/selfmod/definition.lisp`、`code/selfmod/packages.lisp`、`code/chat/harness/harness-tool-registration-platform.lisp`、`code/gui/clim-esa/eval-agent.lisp`、`documentation/self-modification.md`、`dev/probes/check-repair-attempt.lisp`、`dev/probes/check-source-checkpoint.lisp` | `check-repair-attempt` 21/0；`make self-modification` 42/0 + supervisor 通过；`check-source-checkpoint` 10/0、`check-image-revert` 18/0、`check-image-transaction`、`check-package-checkpoint` 2/0、`check-source-checkpoint-buffer` 7/0、`check-source-checkpoint-buffer-unsaved` 8/0；`make test` 388/0、`make test-fast` 通过 | 未做状态类快照试点；真实窗口无 GUI 变化 |
| SE2.2 | 完成 | `code/chat/harness/harness-tool-registration-platform.lisp`、`documentation/self-modification.md`、`dev/probes/check-probe-provenance.lisp`、`dev/probes/check-repair-verify.lisp` | `run-probe`/`repair-verify`/`repair-attempt` 输出 `PROBE-SOURCE`（路径、SHA256、作者、本回合是否改动、`self-check`/`owner-acceptance`）；finish 读取探针来源并写入证据，缺探针 `NOT ACCEPTED`；`check-probe-provenance` 7/0、`check-repair-verify` 24/0（顺带修正 runtime-dev 含 repair-verify 的旧断言）、`check-finish-evidence` 9/0、`check-scene-finish` 25/0、`check-repair-attempt` 21/0 | 未对 L2/L3 强制 owner-authored 探针（只记录来源）；作者判定是 mtime 启发式，非安全边界 |
| SE2.3 | 完成 | `code/selfmod/pending-restart.lisp`、`code/selfmod/packages.lisp`、`code/selfmod/self-model.lisp`、`code/gui/clim-esa/platform-write.lisp`、`code/chat/harness/harness-editor-tools.lisp`、`code/chat/harness/harness-tool-registration-platform.lisp`、`code/chat/harness/harness-mode-prompt.lisp`、`code/chat/harness/harness-devtools.lisp`、`dev/self-supervisor.sh`、`dev/probes/check-restart-continuation.lisp`、`dev/probes/check-self-supervisor.sh`、`dev/probes/check-session-persist.lisp`、`documentation/self-modification.md` | agent 工具绑定 session key；结构拒绝写入 session 与待验证项；supervisor 把完整请求复制到 `last-restart.sexp`；`last-restart` 摘要与 self 快照/模式提示展示原因/操作/目标/session/待验证项（保留旧式 `last-restart.sexp` 回退）；默认只提示、不自动续跑。`check-restart-continuation` 7/0、supervisor 演练通过（完整请求保留）、`make self-modification` 42/0、`check-session-persist` 14/0（修正旧内部函数名）、`check-autosave-startup` 通过 | 自动发起下一回合未做（按任务页默认只提示，留给作者确认） |
| SE2.4 | 完成 | `dev/tools/tool-surface.lisp`、`Makefile`（`tool-surface`/`tool-surface-check`）、`documentation/generated/tool-surface.md`、`documentation/chat.md`、`documentation/tasks/SE1-self-modification-extension.md`、`code/chat/harness/harness-mode.lisp`、`code/chat/harness/harness-devtools.lisp`、`dev/probes/check-tool-surface.lisp`、`../eikonal.harness/docs/platform-contract.md` | 生成物从 `+ACTION-SPACE-*` 与 `+LISP-INSPECT-OPS+` 生成：八档数量（runtime-dev 24、runtime-dev-lite 7、lisp-inspect 22 op）；文档/注释引用生成物并移除旧 19/27/18 等手写数；`make tool-surface-check` 通过；`check-tool-surface` 39/0（含过期生成物报 STALE 且退出非零）；`make doc-refs` 1478 文件 0 失败 | 跨仓 harness 平台契约在工作树更新（引用 eikonal 生成物，核对于 eikonal 09248db5），未改 harness pin；自动生成检查仍是按需探针，不是门禁 |
| SE2.5 | 完成 | `code/selfmod/audit.lisp`、`code/selfmod/packages.lisp`、`code/selfmod/self-model.lisp`、`code/chat/harness/harness-tool-registration-platform.lisp`、`code/chat/harness/harness-devtools.lisp`、`dev/probes/check-selfdev-loop-log.lisp`、`documentation/self-modification.md` | `repair-attempt`/`repair-verify` 追加 `<state>/selfmod/loop-log.sexp`（live/cold、探针结果、回滚状态、定义恢复、重启请求、head/parent/tests/ok、耗时）；`selfmod-loop-summary-text` 与 `lisp-inspect self` 给出回滚率/重启次数/失败分布，原始 sexp 可读；`check-selfdev-loop-log` 11/0（fake platform 真走两条 repair-attempt + 一次 repair-verify，并核对回滚率 1/2、restarts=1、self 快照含摘要） | 工具步数未采集（现有工具层无回合级计数）；只写本地、无网络/后台；工具记录不是提交门禁 |
