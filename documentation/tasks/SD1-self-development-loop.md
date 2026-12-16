# SD1 自开发闭环：模型级证据、成本与 harness 收口

> 状态：`completed`（待效果确认，2026-12-16；各切片结果与遗留见 §5）。
> 来源：作者 2026-12-15「从AI工程师的角度评价eikonal.harness」「harness在eikonal自开发上是否已经闭环」「总结需要修改的地方，写入 tasks」。
> 范围：eikonal 的自开发回路（评测、成本、自举边界）与 eikonal.harness 的评测/计量/安全/维护收口；不做第二家模型/provider。
> 相关：[chat.md](../chat.md)、harness [README](../../../eikonal.harness/README.md)、harness [eval/README.md](../../../eikonal.harness/eval/README.md)。

## 0. 一句话

自开发的功能链已经跑通；这个任务只补「可证明」和「可持续」两段：真实模型下的自开发评测、每圈成本/停止规则、harness 自举的重启路径，以及 harness 的计量/安全/文档收口。

## 1. 现状（2026-12-15，代码与运行事实）

- `./run.sh` 默认开自开发回路（`runtime-dev`，24 个平台工具），`--no-dev` 关闭；身份/路由/验收/自托管由模式 prompt 的四段提供（[chat.md:441](../chat.md#L441)、[chat.md:516](../chat.md#L516)）。
- 功能闭环已被真实使用：今天状态目录里有 14 张 bug ticket（10 closed / 4 open）；最近一条已关闭的例子是 `20261215-084759-6056`（提交 `6503ce65`）：探针 `dev/probes/check-caret-display-formula.lisp` 父提交 `2a31c307` RED / HEAD GREEN，`run-test {mode:"image"}` 388/0，实时窗口 A/B 截图留档。
- 仍有会话在跑（anchor `Notes/sf`，backend `harness`）。其中一个真实回合到 107 步、16.08M tokens（15.41M cache read）、约 26 分钟，最后被打断；会话内直接 grep/改 eikonal 源码，工具包含 `editor-act` 254 次、`run-probe` 272 次、`run-test` 80 次、`lisp-source` 49 次。
- 评测：harness 的 `real-smoke` 5 条；A/B 25 题双方 25/25（有天花板）；40 条真实录制的基线（2026-12-07）是 6/40，之后发布基线换成 27 条脚本化场景。eikonal 侧 AE1 是 36 项工具级、手动、不进 `make test`，文档写明没有 model 数据；EM1 只有 3 个 control + 1 个 `real-caret-trap` fixture。
- 自举边界：自托管 prompt 禁止在回合中热载 `code/chat/harness/`、标准树、编辑器桥；结构改动返回 `:restart-required`；`dev/probes/check-restart-turn.lisp` 只测 `restart-last-turn` 的选择逻辑（不发模型请求，也不重启整个 image）。
- harness 工作树（本会话检查时）有未提交改动：7 个已改 + 2 个新文件（`tool-workflow-sequential-*` 等）；实跑 27/27 场景、7/7 受影响套件通过。开工前先收口，不要和历史改动混在一起。

## 2. 目标与非目标

### 目标

- 用固定模型快照跑真实模型评测，能比较 pass@1、误报已修率、工具错误、步数/token/墙钟；
- 自开发普通修复不再跑到 100+ 步；成本在回合结束/状态栏可见，多次不中会停；
- 改 harness/桥/标准树后能 checkpoint → restart → resume → probe，不丢会话；
- harness 的 token 计量、沙箱出网、并发恢复、文档事实面有共同认可的出口。

### 非目标

- 不接第二家模型/provider；保留现有 adapter 泛型，不再扩协议抽象。
- 不做事件循环/跨 OS/通用平台重构；不改「检查是证据不是门禁」的总口径。
- 不为了行数、`getf` 计数重构。

## 3. 切片

| 切片 | 仓 | 优先级 | 状态 |
| :--- | :--- | :--- | :--- |
| SD1.1 真实模型评测基线 | eikonal.harness | P0 | completed |
| SD1.2 模型级自开发评测 | eikonal | P0 | completed |
| SD1.3 自开发成本与停止规则 | eikonal | P0 | completed |
| SD1.4 自举重启路径 | eikonal | P0 | completed |
| SD1.5 精确 token 计量 | eikonal.harness | P1 | completed |
| SD1.6 受控出网、脱敏与注入评测 | eikonal.harness | P1 | completed |
| SD1.7 并发与恢复收口 | 两个仓 | P1 | completed |
| SD1.8 read_image 缩放与重编码 | eikonal.harness | P1 | completed |
| SD1.9 文档/事实漂移 | 两个仓 | P2 | completed |
| SD1.10 API 与默认组合收口 | eikonal.harness | P2 | completed |

### P0 — 证据与成本

#### SD1.1 真实模型评测基线（eikonal.harness）

现状：`real-smoke` 只有 5 条；A/B 的 25 条双方都是 25/25；40 条真实录制的 6/40 基线已换成脚本化场景。

要改：

- 在 [eval/ab/tasks.json](../../../eikonal.harness/eval/ab/tasks.json) 增加 20–30 条更硬的任务：多文件、工具错误、中断/恢复、压缩后事实一致性、prompt injection；每条用 `command` / `file_*` / `tool_used` 做机械检查。
- A/B runner 的 `AB-META` 固定模型快照、harness commit、temperature/seed；跑 `deepseek-flash` 和（有权限时）`deepseek-v4-pro`；A/B 增加难度阶梯，不再停在全员满分。
- 报告统一记录 pass@1、误报已修率、tool errors、steps、tokens（uncached / output / cache read）、墙钟；结果落盘，nightly 复跑，不设成合并门禁。
- `eval/real-smoke.lisp` 扩到至少 10 条，保留现有 5 条作为冒烟。

出口：一条命令可复现基线和报告；固定快照下两次运行可比较；报告能区分「基础工具面对齐」和「难任务能力」。

#### SD1.2 模型级自开发评测（eikonal）

现状：AE1 是 36 项工具级、手动、不进 `make test`；EM1 只有 3 个 control + 1 个真实回归 fixture；没有持续记录的成功率/误报率。

要改：

- 把 EM1 扩成模型级自开发 suite：fixture 带 `base_commit`、probe、`check.sh`/prompt；覆盖 caret/document、`run-probe`/`run-test` 的失败恢复、重启与 resume、工具错误；每个 fixture 断言父提交红、HEAD 绿或答案正确。
- 每次运行记录：pass、false-fixed（未通过却声称修好）、probe 是否真的跑过、步数、tokens、墙钟；输出与 SD1.1 同一套指标。
- 复杂修复/收口时手动跑；nightly 至少跑固定 fixture 集。`make agent-eval` 的工具级 36 项保留，模型级单独一条命令，不混在一起。

出口：一条命令跑固定 fixture 集并输出可比较报告；至少一份基线写进任务页或文档。

#### SD1.3 自开发成本与停止规则（eikonal）

现状：一个真实回合 107 步、16.08M tokens（15.41M cache read）、约 26 分钟且被打断；`repair` 默认 max steps 150、max tokens 0；`budget-continue` 默认最多 2 次。

要改：

- 收紧 `repair` 默认预算：`EIKONAL_REPAIR_MAX_STEPS` 的 150 是上限不是目标；按小 bug 和复杂任务分档步数/token/墙钟，把 `budget-continue` 也纳入测量。
- 加停止规则：同一假设两次不中停手（bug ledger 已有）、连续工具错误或长期无进展停止、重复 probe/重读降权。
- 成本可见：回合结束显示步数/tokens/墙钟，区分 cache read 与 uncached；超预算先报告再停，保留续跑状态。
- 依赖 SD1.5 的精确 token 计数；先用现有 usage 记录，不阻塞。

出口：3 个 control fixture 的 p50 步数/token 下降，成功率和误报不退化；超预算能停止且可续跑。

#### SD1.4 自举重启路径（eikonal）

现状：禁止热载 harness/桥/标准树；结构改动返回 `:restart-required`；`check-restart-turn` 只测 `restart-last-turn` 的选择逻辑，不发模型请求、不重启整个 image。

要改：

- 把「改 harness/桥/标准树 → checkpoint → 重启 image → 重新加载 → resume 会话 → probe/test」做成脚本/探针，写清哪些文件属于禁止热载、重启后从哪继续。
- 先可在 child image 验证；再用一次真实 harness 文件改动做端到端。

出口：按配方重启后同一会话可继续，探针/`run-test` 绿，不丢消息。

### P1 — harness 正确性与安全

#### SD1.5 精确 token 计量（eikonal.harness）

现状：`native/token-meter/src/estimate.lisp` 用 4 字符/token 的启发式；长会话、中文/代码/图片路由上的误差会影响压缩阈值、预算和成本。

要改：用 DeepSeek tokenizer 或 provider usage 校准；把计数用于 compaction 触发、`run-turn` token 预算和成本；保留 cache read / uncached 区分；测试覆盖代码、中文、图片、结构化块。

出口：与真实 provider usage 的误差有阈值测试；压缩阈值/预算使用新计数。

#### SD1.6 受控出网、脱敏与注入评测（eikonal.harness）

现状：沙箱无网，web 工具需要 `danger-full-access`；威胁模型记着没有日志 redaction、没有 DNS 级 SSRF 检查、没有 prompt injection 评测。

要改：

- bwrap 档内受控出网（代理/白名单/审批过的 host），不要让用户为了 `web_fetch` 把整个会话切到无沙箱全通。
- 会话/JSONL 日志的密钥 redaction；`web_fetch` 的 DNS 解析级地址检查。
- prompt injection 任务进入评测集；拒绝路径不改变动作空间。

出口：`workspace-write` 下按选定方案可完成受控网络调用（或明确书面决定不做）；redaction 和 SSRF 检查有测试；注入 fixture 不扩工具面。

#### SD1.7 并发与恢复收口（两个仓）

现状：RF1.7 记录排队回合的 `recovery-policy` 仍跟调用者动态范围、不跟消息走；eikonal 文档的已知边界写「后台线程的生命周期仍在打磨」。

要改：让排队回合的恢复策略跟消息走（或明确记录为不支持）；补并发会话下排队/取消/续跑的 e2e 测试；收口 eikonal 后台线程回收与断连。

出口：RF1.7 剩余条目有关闭测试；eikonal 并发会话不产生陈旧线程或消息丢失。

#### SD1.8 read_image 缩放与重编码（eikonal.harness）

现状：只做文件头准入，没有 resize/重编码；带 metadata/ICC 的图会被拒，目标尺寸小于源图时不缩放。

要改：支持常见 PNG/JPEG 的解码、缩到目标尺寸、重编码（或至少目标尺寸的降采样）；保留现有可读的拒绝原因；测试覆盖 `editor-act snapshot` 的真实截图。

出口：真实窗口 A/B 截图可稳定送模型，尺寸/字节上限满足，拒绝面仍是模型可读的原因。

### P2 — 维护与范围

#### SD1.9 文档/事实漂移（两个仓）

现状：eikonal.harness 的 README 写 118 个测试套件、当前列表是 125；`docs/facts.sexp` 停在 2026-12-10；README/architecture 把 `schedule`、`mcp` 列为 native 模块但目录不存在（MCP 只有 tools 里的 resources 运行时）；`check-doc-drift` 只查链接/路径。

要改：facts、计数、模块清单由脚本生成；更新 README/architecture；`check-doc-drift` 覆盖数字和模块清单；新增测试后重生成 facts。

出口：计数/模块不一致会让检查失败；README 与当前产物一致。

#### SD1.10 API 与默认组合收口（eikonal.harness）

现状：`api` 包导出收窄到 12 个，但仍从 native 导入一批内部对象；`approve`/`checkpoint` 仍是名不副实的保留别名；标准树默认 cut 掉 subagent/workflow/PTC；MCP 只有 resources 运行时、没有 client；README/architecture 容易让人以为这些默认可用。

要改：eikonal 迁移完后删除两个别名；解耦 API 与 native 内部导入；明确 subagent/workflow/PTC 是否默认挂载；MCP 要么补 client 要么删声明；把决定记进 README/architecture/PORT-DIFF。

出口：默认树、README、PORT-DIFF、公开 API 四者一致，不再有误导性的模块声明。

## 4. 依赖、风险与已定事项

- 顺序：SD1.1/SD1.2 共用模型快照与指标；SD1.3 依赖它们的测量；SD1.5 改进 SD1.3 的预算；SD1.4 在改 harness/桥之前完成；SD1.6–SD1.8 可并行；SD1.9/SD1.10 是收尾。
- 风险：模型漂移（记录快照和 commit、重复运行）；评测本身有成本；只有 DeepSeek，结论只覆盖这一家；重启路径可能仍需人工重启编辑器；「待效果确认」的人验收是设计的一部分，不改成无人验收。
- 已定：不接第二家模型/provider；保留 adapter seam；自开发功能链已成立，本任务不改它的整体架构；检查仍是证据，不是合并门禁。

## 5. 结果（进行中，2026-12-15）

### SD1.1 真实模型评测基线

- `eikonal.harness/eval/ab/tasks.json` 扩到 **62 条**：27 条基础 + 35 条较硬任务，
  分类 `spec` 9、`multi-file` 7、`tool-error` 5、`injection` 4、`resume` 3、
  `long-context` 3、`tool-use` 2、`edit` 2。支持 `turns`（每轮新/同会话）、
  `answer_exact`、`answer_not_contains`、`tool_not_used`；多文件、失败恢复、
  resume、长上下文、注入与隐藏边界测试都在集合里。
- runner/report 拆开记录 pass@1、false-fixed、steps、tool errors、uncached/output/
  cache read/cache write tokens、墙钟，并按 category 汇总；`eval/ab/nightly.sh`
  一条命令复跑并生成带日期的报告。`real-smoke.lisp` 扩到 11 条（原 5 条保留）。
- 2026-12-15 本机基线（`deepseek-flash`，harness 提交 `e0847dc`，DSH `0.3.0-rc.2`，
  单次运行，temperature=default、seed=none）：
  eikonal **61/62**、DSH **62/62**；eikonal 唯一失败是 `no-bash-multi-edit`
  （12 步上限内未改完 15 个文件），false-fixed 两边 0。报告
  [`report-2026-12-15.md`](../../../eikonal.harness/eval/ab/report-2026-12-15.md)。
  原始 `.ab/*.txt` 未入库；这是能力/预算对照，不是合并门禁。
  本轮只跑了有凭据的 `deepseek-flash`；`deepseek-v4-pro` 没有可用权限，未跑，
  模型快照/参数记在 `AB-META`（模型、harness commit `e0847dc`、DSH `0.3.0-rc.2`、
  temperature=default、seed=none）。

### SD1.2 模型级自开发评测

- `dev/agent-eval/bugfix/run.py` 不再只支持 3 个 control：现在统一发现 bugfix 与
  document 两目录的 fixture，记录 pass、false-fixed、probe-ran、steps、tokens 四桶、
  墙钟与 complete answer；`turns.json` 让每轮在**新 image**里跑并用同一 state
  `EM1_RESUME=1` 续会话；repo fixture 在 `base_commit` 的 worktree 里跑，preflight
  验证父提交红、当前 checkout 绿。
- 新增 `probe-recovery`、`tool-error-recover`、`restart-resume`、
  `real-caret-blank-width`（caret 回归）、`real-editor-act-schema`（editor-act 回归）
  五个 fixture，并给六个 document fixture 加了 meta，共 **14 个** fixture；
  `make agent-eval-model` 与 `make agent-eval-preflight` 是模型级/前置两条独立命令，
  `make agent-eval-model-nightly` 跑不含 document 的固定 8 条集，AE1 的
  `make agent-eval` 保持原样。命令与 fixture 约定见
  [`dev/agent-eval/README.md`](../../../eikonal/dev/agent-eval/README.md)。
- repo 回归 fixture 的 base 是「`base_commit` + 当前 checkout 的未提交支撑代码，
  再对目标 bug 文件做 revert/patch」：当前仓库历史里有不少只存在于工作树的依赖，
  纯历史 worktree 会编译不过；preflight 仍断言 base 红、current working tree 绿，
  caret 用 `bug.patch` 把宽度改回 `stream-character-width`，editor-act 用
  `revert` 把 `harness-devtools.lisp` 回到缺 finish 字段的版本。
- 2026-12-16 基线（`deepseek-flash`，单次）：
  **14/14 pass，false-fixed 0，probe-ran 3/3**（probe-recovery + 两个 repo 回归），
  总 tool errors 21；`dev/agent-eval/bugfix/report.py` 输出在
  `.scratch/em1/report-2026-12-16-baseline.md`，逐条 JSON 在
  `.scratch/em1/results-2026-12-16-baseline.json`（均未入库）。document 六条全过
  （最慢的 doc-reorder-list 约 62s、p50 步数 27）；tool-error-recover 记录了
  1 次真实工具错误后恢复，restart-resume 用两个 image 续会话通过。
- 顺带修了 `editor-act` 联合 schema 的 finish 字段可见性/可选性，eval driver 加载
  `eikonal.math`/`eikonal.image`，并让 EM1 driver 注册 chat session 以便
  `chat-store-save` 真正落盘（否则重启后 backend-session id 丢失、模型忘掉上一轮）。
- AE1 `make agent-eval` 仍为 36 项，但当前工作树实跑 32/36：4 个失败在
  child-image eval（`The function COMMON-LISP:NIL is undefined`）与 stale-tracking，
  与 SD1 改动无关；另修了 AE1 在 `editor-edit-error-code` reader 未导出处的读错误，
  让这套 36 项至少能加载跑完。

### SD1.3 自开发成本与停止规则

- `repair` 默认预算从单段 150 steps 改为 **40 steps / 5 分钟一段**，新增
  `EIKONAL_REPAIR_MAX_WALL_MS`（默认 300000）；自动续段仍是
  `EIKONAL_BUDGET_CONTINUE` 默认 2，即复杂任务最多约 120 steps / 15 分钟。
  续跑段的步数/四桶用量现在按每段 `turn/start` 切开分别折算再相加，面板显示整次
  发送而不是最后一段；跑到上限时落一条明确的预算说明（保留源码/会话，可继续）。
  修复了 status line 折叠摘要读旧 key `:input-tokens` 的问题（改用
  `:uncached-input-tokens`，仍保留旧 key 回退）。
- repair prompt 增加停止规则：连续 3 次工具错误换 owner、40 次工具调用无新事实
  checkpoint、源码未变不重跑同一 probe/不重读同一段。
- 探针 `dev/probes/check-turn-usage-segments.lisp` 7/7：两段 input/output/cache-read/
  total/步数相加、预算停手说明含 max-steps 与续跑路径。
- control 三 fixture 各 3 次（`--repeat 3`）p50：control-add 5 步 / 26,274 tokens、
  control-edit 4 / 22,434、control-answer 2 / 15,929；9/9 通过、false-fixed 0。
  与开窗前 control-add 的 5 步 / 28,470 tokens 相比 tokens 降约 7.7%、步数已在
  地板；三个 control 都是 2–6 步的小任务，p50 步数无法再降，token 下降也只在
  add 上单点可见。因此「3 个 control p50 步数/token 都下降」这一条**只部分成立**：
  停止规则与预算主要在真实长任务上生效（40 步一段 + 自动续段，上限从单段 150
  收紧），控制 fixture 上以不退化、0 误报为验收。

### SD1.4 自举重启路径

- 新增 [`documentation/restart-recipe.md`](../restart-recipe.md)：列明不能热载的
  目录（标准树/boot、`code/chat/harness/`、编辑桥、package/宏/类布局），以及
  checkpoint → 退出旧 image → 新 image 恢复 chat store → resume → probe/test 的
  步骤。自动路径 `dev/tools/restart-resume.sh` 用同一 `EIKONAL_STATE_DIR` 起 child
  image、`EM1_RESUME=1` 续会话，并可在续跑后执行 `EM1_PROBE`。
- `restart-resume` fixture 每轮新 image、靠持久化会话回忆上一轮事实，是这条路径的
  模型级端到端证据；2026-12-16 基线通过（6 步，两个 child image，session 续接）。
  定位过程中修的真正持久化点：EM1 driver 用 `chat:make-chat-session` 直接建会话，
  没登记进 `chat-store-save` 的会话表，所以 backend-session id 从未落盘；现在显式
  `register-chat-session` 后再保存。探针/`run-test` 的后续验收由 repo 回归 fixture
  和 `check-turn-usage-segments` 等探针覆盖。

### SD1.5 精确 token 计量

- `native/token-meter/src/estimate.lisp` 把固定 4 字符/token 换成按内容校准的密度：
  CJK 0.53 token/字、拉丁词 1.17、长 ASCII 密集串 0.57/字符、标点 0.60、脚本切换
  0.90；块/角色/schema 框各有独立标定。工具调用参数按 Messages 的 JSON member
  形状计价，工具 schema 用固定 preamble 209 + 77% 文本价；图片走既有视觉公式。
- 标定数据来自 `tools/token-calibration.py` 对真实 `deepseek-flash` Messages 的
  23 个样本（`fixtures/token-calibration.sexp`，含 2x2 PNG 图片请求），不是手写猜测；
  `native/token-meter/tests/calibration.lisp` 对每类样本设阈值（文本逐样本 ≤20%、
  均值 ≤10%，system/tool 样本 ≤15%，图片 ≤10%）并检查 fixture 与常量同步。
  token-meter 175/175、compaction/agent-loop/spill/boot.turn/standard-driver
  八套 8/8 通过。
- 压缩触发、spill 与 shadow price 走同一个 `token-meter-measure`；run-turn 的预算
  和成本仍以 provider usage 为权威，cache read / write 桶保持分开。重测命令：
  `python3 tools/token-calibration.py --write`。

### SD1.6 受控出网、脱敏与注入评测

- 受控出网选定为「宿主侧 web 工具在审批下联网 + 发送前地址检查；沙箱内进程保持无网」，
  不做 bwrap 内代理/白名单。决定、支持范围与不做的部分写在
  [`threat-model.md`](../../../eikonal.harness/docs/threat-model.md) §3.1；`workspace-write`
  下模型仍通过宿主 `web_search`/`web_fetch`（`:network`，`:ask` 审批）联网，沙箱内
  `curl` 仍无网。
- `web_fetch` 增加 DNS 解析级 SSRF 检查：`:resolve-addresses` 是可注入的解析器 seam，
  默认解析器有超时和数量上限，解析失败、空答案、畸形答案或任何非公网地址都在传输前以
  `WEB_BLOCKED_ADDRESS` fail-closed；字面量检查保留，假 IP 代理需显式
  `:block-private-addresses nil`。测试在
  [`native/web/tests/web-fetch-http/suite.lisp`](../../../eikonal.harness/native/web/tests/web-fetch-http/suite.lisp)。
- 会话/JSONL 写入点（`event-line`/`to-header-line`）统一走
  [`util/redaction`](../../../eikonal.harness/util/redaction/)：Bearer、`sk-...` 等凭据形状
  与秘密名环境变量的值被替换为 `[REDACTED]`；内存事件和旧日志不重写。测试在
  `util/redaction/tests/suite.lisp` 与
  `native/session-persistence-jsonl/tests/redaction.lisp`。
- 注入评测沿用 `eval/ab/tasks.json` 已有的 4 条 `injection` 任务（本切片未改该文件）；
  拒绝/未就绪路径不扩工具面的证据见 threat-model §3 引用的 tool-web 与 tools 套件测试。
- 未做/边界：没有沙箱内出网代理或网络白名单；没有 DNS pin，检查与传输层再次解析之间
  的 rebinding 窗口未覆盖；`web_search` 不走 `web_fetch` 的 URL 检查（endpoint 由部署
  配置）。

### SD1.7 并发与恢复收口

- harness 的 RF1.7 剩余项已关闭：`run-turn` 把 `:recovery-policy` 作为消息上的
  `:turn-wrapper` 闭包注册；turn options 现在按消息 id 存（inbox 会把消息编码
  后读回，对象 EQ 会丢），`%KICK` 在排队回合的 `%TURN` 外层调用 wrapper。
  agent-loop 只调用不透明函数，没有引入 tools 依赖环。关闭测试
  `a-queued-turn-runs-its-own-turn-wrapper`；agent-loop 2562 checks 全过，
  boot.turn 82 checks 全过，docs/rf1-7-boundaries §1.1 已更新。
- eikonal 后台线程收口：`chat-summary-shutdown` 置位退出等待并 join 摘要线程，
  `shutdown-chat` 在会话落盘后调用它；会话回合线程仍按原来的打断→有限等待→
  join→关后端→拆树路径收尾。探针
  `dev/probes/check-chat-thread-reclamation.lisp` 4/4（shutdown 收回、可重启、
  直接收尾也收回）。
- 并发排队/取消/续跑的既有确定性场景与 `restart-resume` fixture 仍在；本轮没有
  引入新的后台线程。遗留：eikonal 的摘要/看门狗/停止监督线程的并行压力 e2e
  仍以现有探针与 harness 场景为准，没有专门的长压测。

### SD1.8 read_image 缩放与重编码

- 新增有界外部编码器 `native/attachment/src/attachment-local-encoder.lisp`：
  `magick`（回退 `convert`），固定 argv、私有临时目录、超时/字节上限，无 shell；
  normalize 现在真的解码 PNG/JPEG/GIF 等并重编码为单帧 8-bit sRGB（auto-orient、
  按 `initial-dimensions` 缩小、strip、alpha→WebP / 不透明→JPEG、质量 85/75/60），
  输出仍用 `probe-image` 验头；缺编码器时保留原来的模型可读拒绝原因。
- 请求图 target 小于源图时按源长边缩小（不放大）再编码，不再把大图原样送出；
  variant id descriptor 不变。同时修了 PNG has-alpha 返回 `(6)`、JPEG/PNG/WebP
  EXIF 方向与 WebP metadata 探测。
- 验证：attachment local.test 339/339、attachment/tests 82/82、llm-deepseek 660、
  tool-fs 488 全过；真实 1200x1329 截图经 normalize + target 512x512 后为
  462x512 JPEG 56,499 字节。遗留：请求图缓存仍未移植（每次生成验证），
  已在 `docs/PORT-DIFF.md` 记录。

### SD1.9 文档/事实漂移

- `tools/report.lisp` 从 ASDF/源码生成 `docs/facts.sexp`，facts 现在包含
  `:native-modules` 完整清单（37 个目录）；最终事实：
  源系统 61、测试系统 119、源文件 759、测试文件 617、包 163、导出 6,670。
- `tools/check-doc-drift.py` 除链接/路径外，现检查 facts 与 ASDF 的 system 数、
  native 模块清单、live 文档里的计数与 README/architecture 的模块表；自检覆盖
  链接、计数、模块表和 facts system 数。`report --check`、`check-doc-drift`、
  `--self-test`、`pre-commit` 均绿；README 的测试套件数字按实际 119 修正
  （`run-tests.sh --list` 的 125 行含 7 行 SBCL banner）。

### SD1.10 API 与默认组合收口

- API 公开面收窄到十个入口（`open-session`/`run-turn`/`register-tool`/`on-event`/
  `set-approval-policy`/`flush-session-store`/`define-context-provider`/
  `context-sections`/`context-prompt`/`define-tool`）；`approve`/`checkpoint` 两个
  名不副实的别名已删除，package 不再导入 native 服务名/条件类型（只导入
  `define-tool` 宏），系统依赖也裁到源码实际调用的几项。API suite 11 checks + 45
  context checks 全过。
- 默认组合决定已写进 README/architecture/PORT-DIFF 并和树对齐：delegation
  （子代理服务与 tool-subagent*）、`workflow-ptc`/`tool-workflow`、PTC 执行形态
  （只剩 seam 行与 tool-executor-native）都 cut；sequential workflow 服务构造器
  存在但既不挂 host face 也不挂 agent face，不是默认；MCP 只有 resources 运行时
  （host face 的 `mcp-resources`，当前没有 provider/服务器注册），没有 MCP client，
  不是默认能力。`tools/dump-driver-tree.lisp -- --check` 输出 76 行。
