# 任务与并行窗口

> 状态：current；最后核对：2026-12-08。当前验证方式、工具数与启动时长以
> [../status.md](../status.md) §1 与 `make test` 的输出为准；本文件只维护窗口与规则，
> 不复制这些数字，避免两处漂移。
> 已完成并归档：DL1 / EP1 / RP1 / LM1 / GS1 / ST1 / LV1 / CP1 / EF1 / ER1 / TD1 /
> DI1 / PB1 / GB1 / G6 / CB1 / BK1 / EL1 / LR1 / MC2 / XR1 / HX1 / CD1 / EX1 /
> EX2 / EX3 / EX4 / AQ1 / LD1 / PJ1 / AT1 / AS1；2026-12-04 又把收敛线
> B / C / E / F / G / H / I 七份任务文件与 B5 审计打包归档
> （[../archive/2026-12-archive-batch2.tar.gz](../archive/2026-12-archive-batch2.tar.gz)），
> E4 系统合并审计与 H2–H4 决策记录打包进 archive/2026-12-archive-decisions.tar.gz；每份的当时目标、证据与
> 现行替代见 [../archive/README.md](../archive/README.md)；2026-12-07 又把
> A/K/L/N/O/Q/R/S/T/U 十份已完成任务打包为
> [batch3](../archive/2026-12-archive-batch3.tar.gz)；batch3 时 `tasks/` 只剩
> D（human-acceptance）与 V（design），此后又登记了本轮各条。SF1 / SP1 / IM2 / AE1 已完成（2026-12-01，已归档）；
> 2026-11-29/30 的 LR2–LR18、BF1 与 2026-11-30 的 CR1、GF1、GT1、RD1、IMG1、
> LD1 已全部归档（2026-11-30 批次）。
> AM1 动作空间模式的跨仓文档在
> [`eikonal.harness/docs/history/2026-12-harness-history.tar.gz`](../../../eikonal.harness/docs/history/2026-12-harness-history.tar.gz)（`action-space-modes-plan.md`）。

## 0. 任务状态与规则

状态词汇：

- **design**：规划完成，未开工；文件可以引用，不要当成已实现。
- **in-progress**：已开窗口、有未提交改动；同一时间只让一个窗口改它。
- **completed**：工作项完成，等效果判据或归档；不再开新窗口。
- **output**：某任务的产出文档；只读引用，不单独开窗口。

新建/执行：

1. 挑一个**不依赖其他窗口**的条目，在本目录建 `<任务号>-<短名>.md`（路线图条目已按
   A–I 建好线级文件，拆窗口时在文件里补「拥有文件」），并在 §1 队列里登记。
2. 把任务文件全文给窗口（或让它先读文件），并要求它：
   - 只改「你拥有的文件」；
   - 只 `git add` 自己改的文件，禁止 `git add -A`；
   - 完成后在文件末尾的 **结果** 一节写清改了哪些文件、跑过哪些命令、数字与遗留。
3. 拿不准就把问题写进结果的「阻塞」，不要动共享文件。
4. 任务完成后：把文件移进 [../archive/](../archive/README.md)，更新归档索引，再从
   §1 队列与 [../README.md](../README.md) 的当前任务段里移除。较大的批次追加到对应的
  `.tar.gz`（2026-12-07 的批次见
  [../archive/2026-12-archive-batch3.tar.gz](../archive/2026-12-archive-batch3.tar.gz)）。

## 1. 任务队列与最近任务

**2026-12-06 范围冻结解除**：新功能/新包可以开窗，不再要求先完成收敛 release；
开窗前仍按 §0 建任务文件、登记队列、只改自己拥有的文件。

**当前队列（2026-12-08 更新）**：只剩 **IS1**（in-progress：IS1.0–IS1.5 已落地，
IS1.6 的 headless 探针已落地；真实窗口回合被 frame edit 交接超时挡住）。此前的收口是：

- **D**（编辑器正确性债）：D1–D10 代码项 + 自动证据（test TEST-OK、smoke 22/0、
  check-cursor-motion 23/0、typing 4.30–4.55 ms/stroke），窗口项由用户于 2026-12-08
  接受关闭；
- **GP1**（GUI 包切分）：platform / chat / surface 三包迁移完成，`in-package
  eikonal.editor.base` 213→99，GP1.2/1.3 决定不做；
- **IN1**（派生缓存与坐标）：IN1.0–1.2 + IN1.3 path 入口/边界，其余记为债务。

下一项新工作仍先在本目录建任务文件、登记队列再开窗（规则见 §0）。
A/K/L/N/O/Q/R/S/T/U 已全部归档
（[batch3](../archive/2026-12-archive-batch3.tar.gz)）；B/C/E/F/G/H/I 在
[batch2](../archive/2026-12-archive-batch2.tar.gz)。D 见
[D-editor-correctness.md](D-editor-correctness.md)；V 见
[V-review-followup.md](V-review-followup.md)：V0 视觉证据、V1 `:face` 契约、
V2 错误边界、V3 1.0.0/三仓 pin、V4 热路径（条件）、V5 结构/双路径（条件）；
V0–V5 已完成（见上表）；以下为登记时笔记。只做按需探针、不设门禁。
历史证据、边界与未做项在 [../archive/README.md](../archive/README.md)：

| 线 | 任务文件 | 状态 | 优先级 |
| :--- | :--- | :--- | :--- |
| D 编辑器正确性债 | [D-editor-correctness.md](D-editor-correctness.md) | completed（D1–D10 + 自动证据；用户 2026-12-08 接受窗口项，2026-12-08） | P1 |
| V 三方评审落地：证据/错误/发布 | [V-review-followup.md](V-review-followup.md) | completed（V0–V5；不设门禁） | P0 |
| RF1 2026-12-07 复核修复：回归、证据与元数据 | [RF1-regression-fixes.md](RF1-regression-fixes.md) | completed（RF1.0–RF1.7，2026-12-08；RF1.7 输入交 RH2.1/RH2.4） | P0 |
| TM1 界面设置收进 theme（Lisp 原生协议 + 默认主题 + 组件 spec） | [TM1-theme-settings.md](TM1-theme-settings.md) | completed（TM1.1–TM1.5） | P1 |
| DO1 卡片/表格/代码框：文档对象 + 绘制协议 | [DO1-document-cards.md](DO1-document-cards.md) | completed（DO1.1–1.5） | P1 |
| RH1 harness 重规划：从移植到产品内核 | [RH1-harness-replan.md](RH1-harness-replan.md) | completed（RH1.0–RH1.4） | P0 |
| RH2 harness 的 Lisp 原生加固：回合恢复/场景评测/image 事实源 | [RH2-lisp-native.md](RH2-lisp-native.md) | completed（RH2.0–2.6，2026-12-08；场景 25/25、test-core 118/118、test-only 0、tree 拆分 + 可 diff 投影） | P0 |
| CM1 光标移动/删除语义收敛 | [CM1-caret-motion.md](CM1-caret-motion.md) | completed（CM1.1–CM1.6） | P1 |
| KN1 按键表收敛：一个规范事件/一张名字表/一个描述函数 | [KN1-gesture-names.md](KN1-gesture-names.md) | completed（K0–K4） | P1 |
| PF1 `.eikon` 页格式：导言 + definitions + pagedata，无前缀命名空间 | [PF1-page-preamble.md](PF1-page-preamble.md) | completed（PF1.0–PF1.6） | P0 |
| GM1 阅读版式、聊天选择框与界面细节（不含 tab / HiDPI） | [GM1-gui-modernization.md](GM1-gui-modernization.md) | completed（GM1.1a/1.1b/1.2/1.3+1.3b，2026-12-08 复核；1.4 不做） | P1 |
| DP1 document 写路径：嵌套注解 / 跨块 fragment | [DP1-document-path-edit.md](DP1-document-path-edit.md) | completed（DP1.0–DP1.2 + DP1.4，2026-12-08；DP1.3 判定不开） | P0 |
| TX1 事务上下文：一个值 + 线程归属 | [TX1-transaction-context.md](TX1-transaction-context.md) | completed（TX1.1–TX1.5，2026-12-08） | P0 |
| DT1 document 代数的 property tests | [DT1-document-property-tests.md](DT1-document-property-tests.md) | completed（DT1.1–1.3，2026-12-08；L1–L13，100 seed + 32.5 万例探针） | P1 |
| ER2 模型层条件与 restart | [ER2-error-restarts.md](ER2-error-restarts.md) | completed（ER2.1–ER2.5，2026-12-08；plain-error 40/44，结果带 condition/restarts） | P1 |
| TR1 工作台端到端轨迹 | [TR1-workbench-traces.md](TR1-workbench-traces.md) | completed（轨迹一 12/0、轨迹二 5/0、轨迹三 11/0，2026-12-08） | P2 |
| CK1 检查器清理：不留“只报告”的假绿 | [CK1-checker-cleanup.md](CK1-checker-cleanup.md) | completed（2026-12-07） | P0 |
| PK1 打包与发布演练：让 1.0.0 真的能装 | [PK1-packaging-release.md](PK1-packaging-release.md) | completed（PK1.0 归档 + PK1.1 演练 + PK1.2 tag/pin，2026-12-08） | P1 |
| PS1 持久化与冒烟探针：chat store / autosave / smoke | [PS1-persistence-smoke.md](PS1-persistence-smoke.md) | completed（PS1.0 24/24、PS1.1 9/0、PS1.2 smoke 22/22，2026-12-08） | P1 |
| IN1 派生缓存与坐标收敛 | [IN1-derived-caches.md](IN1-derived-caches.md) | completed（IN1.0/1.1/1.2 + IN1.3 path 入口/边界；块内编辑按 DP1.3 不做、调用点作债务，2026-12-08） | P1 |
| GP1 GUI 包切分：surface / chat / platform 三个包 | [GP1-gui-packages.md](GP1-gui-packages.md) | completed（GP1.0 + GP1.1：213→99，三模块全部移出 base；GP1.2/1.3 决定不做，2026-12-08） | P2 |
| IS1 image 自开发闭环：一个写入口、一个读入口、一个已验证代 | [IS1-image-selfdev-loop.md](IS1-image-selfdev-loop.md) | in-progress（2026-12-08：IS1.0–1.5 落地；IS1.6 headless 探针 43/0，真窗口被 frame edit 交接超时挡住） | P1 |
| PF2 `.eikon` 页面：run 级样式与注解的序列化 | [PF2-page-run-styles.md](PF2-page-run-styles.md) | completed（G1/G2/G3，2026-12-08；注解段 6/0 + eikon 端到端 4/0） | P1 |

> 下表之后按登记日期保留的段落是**开窗时的笔记**（“建议先开…”“未开工”等）；2026-12-08
> 复核时表内条目均已 completed，只有 IS1 为 in-progress。状态以本表为准。

IS1 是 2026-12-08 从 12-07 真实自开发会话复盘转出的 image 闭环。**2026-12-08
开窗：IS1.0（事务层、code-generation、verified-generation、change 记录）与
IS1.1（单 reader，`doc:` 局部昵称文件可 load）、IS1.2（eval 内字面 load 入账）、
IS1.3（run-test 已验证代）、IS1.4（revert inverse）、IS1.5（根谓词 + 工具/persona）已落地**，工具结果开始带
`:change`；IS1.6 的 headless 端到端探针已落地（43/0），真实窗口回合仍被
`lisp-source replace-form` 的 frame edit 交接超时挡住（`tr1-source-loop` 同样失败）。
真实会话里
`lisp-load` 在带 `doc:` 局部昵称的文件上两次失败（`Package DOC does not exist`），
agent 退回 `lisp-eval (load ...)`，18 次 load 后 generation 仍是 0；
`run-test {mode:"image"}` 的 generation 1 来自它自己 load `eikonal.test`。
目标是换成一个写入口、一个读入口、一个已验证代，让
`replace-form load:true → run-test → image-status(verified) → revert` 成为一条真实
回合；GP1 已完成，可开窗。详见 [IS1](IS1-image-selfdev-loop.md)。

2026-12-07 检查器清理（CK1）后，旧任务文件里出现的 `make docs` / `make style`
/ `make error-policy` / `make manifest-check` / `make release-check` 都是**当时的
记录**；这些命令与脚本已删除，不要照跑。当前只保留 `make test` / `make test-fast`
/ `make smoke` 与 `dev/probes/`（见 [../no-gates.md](../no-gates.md) §7）。

V 是 2026-12-07 三方联合评审转出的工程线，同 Q/R/S/T/U 不改 roadmap；V0–V5
已完成（见上表），只做按需探针、不设门禁。

RH1 是 harness 侧重规划（2026-12-07 登记，前提是不再追随上游）：主仓是
[`eikonal.harness`](../../../eikonal.harness/)，eikonal 侧只动 `code/chat/harness/`
的 API 迁移；不改 [roadmap.md](../roadmap.md)。建议先开 RH1.0（冻结与评测骨架），
它不先做，后面的行数/API/上下文都无法证伪。

RH2 是 RH1 的后续，只做“已存在的 Lisp 原语接线”，不重写：①把
`native/tools/src/recovery.lisp` 的 restart 接到 `run-turn` 的 `handler-bind`，
让重试/继续/中止/回滚在端到端可用，dev image 能进 debugger；②用 `define-scenario`
把 40 条 prompt 评测换成 20 条确定性场景（`:allow` 真正执行、注入审批/取消/崩溃/
provider 故障），真实模型评测降级为 field test；③用 image/ASDF/`sb-introspect`
生成系统数、API、审批表，替换会漂移的手写数字与 Python 正则；④`ftype`/包锁收窄
API，`test core` 隔离套件，最后清理 41 个 test-only 目录与 v0 codec。**不为 Lisp
而 Lisp**：宏只出现在定义面，MOP 只读不改，不新增门禁。建议先开 RH2.0（定标），
再并行 RH2.1/RH2.3/RH2.5；RH2.2 依赖 RH2.1 的策略。

CM1 是作者 2026-12-07「退格依然不行…光标的移动逻辑也应该统一」转出的收敛线：
界面的键位已经统一（都走 document），没统一的是**位置表示 / 移动单位 / 删除范围**
三层语义。不改 [roadmap.md](../roadmap.md)。建议先开 CM1.1（no-op 可见，只碰
`document-editor-commands.lisp`），它做完，同类报障才分得清「逻辑错」与「键没到」。
另注：[../interaction-state.md](../interaction-state.md) §3 声称的
`:line-edge` / `:word` / `:paragraph` 三个移动单位**代码里没有注册**（漂移见 CM1 §1.1）。

KN1 是作者 2026-12-07「按 `C-S-2` 却提示 `C-2` 没有绑定」转出的收敛线：问题不在拼
字符串，而在**同一个键的「长什么样」被五处各自决定**（匹配层、未绑定消息、帮助页、
M-x 短名、后端补字符）。参照 Emacs 的三件套（规范事件 / `function-key-map` 解码层 /
单一 `key-description`），目标是**入口归一一次、之后只读一个答案**。K0（数字键字符 +
`S-` 前缀 + 修饰键序）已落地；K1 起才动结构。**跨仓**：K0 已改
`eikonal.clim`（`silex/windowing/standard-keys.lisp`、`tests/keyboard.lisp`、
`eikonal.clim.asd`），提交时与 eikonal 仓分开，pin 规则见 V3。与 CM1 是两条独立线：
CM1 只碰 `code/gui/clim-esa` 的光标语义，KN1 碰键名与匹配。

PF1 是作者 2026-12-07「能不能像 pdf 那样把图片内容放 document 后面」「文档里面最好
不用写包」转出的格式线：把 `.eikon` 从「`;;;` 注释头 + 恰好一个形式」改成**四段纯文本**
（preamble / definitions / document / pagedata），图片字节以 base64 随文件走、正文用
`(definition quartic)` 引用，包前缀靠「命名空间 = 操作符白名单」消失。**不做历史兼容**
（旧注释头文件打不开，迁移只留一次性工具），格式版本仍是 1。建议先开 PF1.0：它不动文件
格式，先补「数据表自求值」并修掉 `:attributes (:level 1)` 那条活 bug（今天载入直接报
`The function :LEVEL is undefined.`）。三处格式细节已定（2026-12-07 按推荐）：
pagedata 写端只产 base64、读端两种编码都认；旧笔记走 `tools/migrate-page-preamble.py`
一次性迁移（PF1.6，不进格式、不进读路径）；任务号保持 PF1。不改
[roadmap.md](../roadmap.md)。

GM1 是作者 2026-12-07「eikonal 的 CLIM 界面不是很现代化」转出的视觉线，同日按作者
决定收窄为**阅读版式、聊天选择框与色阶/细节**：prose 字体/行距/版心、选择框按 DSH web
QuestionComposer 的解剖重做视觉（卡片、选项 pill、序号徽标、推荐 chip、每项说明，
键盘语义不变）、三层表面色与浮层伪阴影；**不做 tab/顶部组头，也不做原生 HiDPI**
（HiDPI 的审计与方案留在 [../hidpi.md](../hidpi.md)，作为未来独立线）。侧栏降为可选、
默认不做。建议先开 GM1.1（prose 字体与行距，1 窗，可用 `repro-shot` 出前后图），再开
GM1.2（选择框）。不改 [roadmap.md](../roadmap.md)。

**2026-12-07 Lisp 视角复审转出五条**（DP1/TX1/DT1/ER2/TR1；登记时均 design，现已全部 completed；
不改 [roadmap.md](../roadmap.md)）：DP1 先做 DP1.0 决策复核，回答「D3
（2026-12-03）的根路径边界是否要改」——**不假设 D3 是错的**，复核结论为
「不需要」就以「维持 D3 + 删掉半实现」关闭；TX1 与 DT1 可以并行（TX1.1 是结构体
改造，DT1.1 是生成器 + L1–L4）；ER2 与 TR1 独立，ER2 的线程条件与 TX1.3 同窗。
建议顺序：**DP1.0（0.5 窗，先定方向）→ TX1.1 + DT1.1（并行）→
DP1.1/DP1.2（若 DP1.0 为「是」）→ TX1.3/ER2.3 → ER2.1/ER2.2 → TR1.1**。
五条都只做按需探针、不设门禁；P2 的 `package` 改名与 annotation 投影缓存
**未立项**，等这五条有结论再单独登记。

RF1 是同一天**日终复核**转出的修复线（**completed**，2026-12-08，P0）：只修已经发生的回归、
失真的证据和会误导判断的元数据——扁平 `:table` 排版崩溃、`C-S-M` 匹配与 clim 套件红、
V0 的 `document-p` 未接线、7 个孤儿测试系统与 sandbox 证据、`usage-report` 解析、
manifest/pin 元数据、PF1 边角与 CM1↔DP1 边界。它**不重做设计**：结构性结论仍归
DP1/RH2/DT1/ER2/TR1；建议先开 **RF1.0（P0 回归）** 与 **RF1.1（V0 证据）**，
再并行 RF1.2/RF1.3，元数据收口放 RF1.4。全部按需探针，不新增门禁。

已归档的 B/C/E/F/G/H/I 在
[../archive/2026-12-archive-batch2.tar.gz](../archive/2026-12-archive-batch2.tar.gz)；
A/K/L/N/O/Q/R/S/T/U 在
[../archive/2026-12-archive-batch3.tar.gz](../archive/2026-12-archive-batch3.tar.gz)；
E4 系统合并审计与 H2–H4 决策记录在 archive/2026-12-archive-decisions.tar.gz，索引见
[../archive/README.md](../archive/README.md)。

路线图本身（唯一验收场景、原则、波次与依赖）见 [../roadmap.md](../roadmap.md)；
每条线的现状/条目/判据只在对应任务文件里维护。

**共同不做**：远程/MCP 接入、完整 REPL/交互式 debugger、in-image 回滚（理由见
各文 §2；架构口径见 [../architecture.md](../architecture.md) §1.2 与
[../../../eikonal.harness/docs/history/2026-12-harness-history.tar.gz](../../../eikonal.harness/docs/history/2026-12-harness-history.tar.gz) §1.8）。

SF1 · 源码 form 的定位/查询/整块替换已完成（2026-12-01，A1）：`source-form-index`
（注释/字符串/`#| |#`/`#;`/`#+` 夹具、`*read-eval*` 关）、
`lisp-source-outline` / `lisp-source-form` / `lisp-source-replace-form`
（revision CAS、dry-run、一个事务一个 undo 组、未打开文件先 open），动作空间
36/52。结果见 [../archive/2026-12-SF1-source-forms.md](../archive/2026-12-archive-batch.tar.gz) §7；A2 子 form/重命名另拆。

SP1 · session 持久化 + 显式重放已完成（2026-12-01）：package/transcript 每会话
快照（0600、临时文件 + rename、懒读回、坏文件 `.corrupt`），
`lisp-session-replay` 显式重放成功条目（默认最近 20，dry-run 可选，过写闸，
`:replay-of` 标记），不自动重放定义；动作空间 36/53。结果见
[../archive/2026-12-SP1-session-persistence.md](../archive/2026-12-archive-batch.tar.gz) §7。

IM2 · image 可复现实验已完成（2026-12-01）：装载历史有界 64 条，
`lisp-checkpoint` 给代数、`:truncated` 与从冷 image 的重建配方；`eval` 的
`:replay-session` 在 workspace child 先重放本对话成功条目（默认最近 20），再求值
目标，`:core` + replay 拒绝；子进程定义不回流主 image。动作空间 37/54。结果见
[../archive/2026-12-IM2-image-repro.md](../archive/2026-12-archive-batch.tar.gz) §7。

AE1 · agent 工具面评测已完成 tool-level 层（2026-12-01）：`make agent-eval` 跑
21 项（query 3 / edit 7 / recovery 2 / session 4 / image 5），不进 `make test`；
有 tool-level 调用次数/耗时对比，明确标注没有 model 数据。model-level
（success@1/tokens）未做。结果见 [../archive/2026-12-AE1-agent-evaluation.md](../archive/2026-12-archive-batch.tar.gz) §7。

AS1 · agent session + transcript 已完成并归档（2026-12-01）：给镜像内 agent 一个
按对话隔离的 eval session（package/history/transcript/reset），工具
`lisp-session` / `lisp-transcript` / `lisp-session-reset`；不做完整 REPL。结果见
[../archive/2026-12-AS1-agent-session.md](../archive/2026-12-archive-batch.tar.gz) §7。

AT1 · array 与表格已完成并归档（2026-12-01）：数学阵列的 `array*`
（`:rules` / `:colsep` / `:rowsep` / `:cell-style` / 列跨度）、`layout-grid`
内核、`array`/`aligned` 模板与行列命令，文档表格 `:aligns` 单真源与 `tabular`
列规格；AT1.6 `math-align`（行号/行级断页）出了设计并拆独立窗口。结果见
[../archive/2026-12-AT1-array-and-table.md](../archive/2026-12-archive-batch.tar.gz) §8。

其余队列为空（2026-11-30）：LD1 Lisp 原生调试/打磨已完成并归档，任务文件在
[../archive/2026-11-LD1-lisp-native-debug.md](../archive/2026-11-archive-batch5.tar.gz)
（从 `../lisp-native-debug-roadmap.md` 移入；`debug-report`、scenario DSL、
自省工具、strict 模式、live restart、打磨度量）。
IMG1 图片/绘图已完成并归档，任务文件在
[../archive/2026-11-IMG1-image-drawing.md](../archive/2026-11-archive-batch5.tar.gz)
（从 `../image-roadmap.md` 路线图移入，统一 `image-object`/provider、SVG/PDF include、
DSL 代码绘图、LaTeX figure 导出）。
RD1 渲染/重画已完成并归档，任务文件在
[../archive/2026-11-RD1-rendering-repaint.md](../archive/2026-11-archive-batch5.tar.gz)。
GT1（门禁拆除与验证下沉）已完成并归档，任务文件在
[../archive/2026-11-GT1-gate-teardown.md](../archive/2026-11-archive-batch5.tar.gz)。
现行验证入口是 `make test`（4 条核心检查 + 纯层套件）、`make smoke` 与
`dev/repro/`。

2026-11-29/30 的 LR2–LR18、BF1 与 2026-11-30 的 CR1、GF1 已全部完成并归档；每份的
目标、证据、边界与现行替代见
[../archive/README.md](../archive/README.md) 的「2026-11-30 收口批次」。
CR1.1/1.6 的后续规划已由 RD1 完成：
[../archive/2026-11-RD1-rendering-repaint.md](../archive/2026-11-archive-batch5.tar.gz)。

### 更早的已完成任务（只读）

已完成窗口不再复述结果；每份的目标、证据、边界与现行替代见
[../archive/README.md](../archive/README.md)。按归档日：

| 归档日 | 窗口 |
| :--- | :--- |
| 2026-11-30 | LR2–LR18、BF1、CR1、GF1、GT1、RD1、IMG1 |
| 2026-11-28 | AQ1、EX2、EX3、EX4 |
| 2026-11-27 | XR1（含第一轮审查修复）、HX1、CD1、EX1；四份清空的路线图移入 archive |
| 2026-11-26 | CB1、BK1、EL1、LR1、MC2 |
| 2026-11-25 | MC1、MI3、GB1、G6 |
| 2026-11-24 | EF1、ER1、TD1、DI1、PB1、CP3、MI2、MR1 |
| 2026-11-23 | CP1、CP2、CP2b、MI1 |
| 2026-11-22 | GC1、UD2 |
| 2026-11-21 | DL1 |
| 2026-11-14 | EP1、RP1、LM1、GS1、ST1、LV1 |
| 更早 | UD1、WB1、DS1、CL1、W1–W4、LP1 等（batch2/docs 包内） |

- CR1.1/1.6 的后续规划由 [RD1](../archive/2026-11-archive-batch5.tar.gz) 完成并归档。
- 2026-11-28 批次的审计数与遗留（AQ1 13/13、EX2/EX3 31/31、EX4 24/24）在
  [../archive/README.md](../archive/README.md) 对应小节，不在这里重复。

### 1.1 窗口规则

- EF1 / ER1 / TD1 / DI1 / PB1 / GB1 / CB1 / BK1 / EL1 / LR1 / MC2 / XR1 / HX1 / EX1
  / EX2 / EX3 / EX4 / AQ1 / LR2–LR18 / BF1 / CR1 / GF1 / GT1 / RD1 / IMG1 /
  PJ1、AT1、AS1 已归档；SF1/SP1/IM2/AE1 已完成并归档；LD1 已归档。
  开窗口前先按任务文件的出口判据确认范围；同一时间仍只开一个改共享文件的窗口。
- 一次只开一个改 `document-position` 的窗口（UD1 Stage 1 已归档，约束留给后续路径改动）。
- 每个窗口只改自己拥有的文件，只 `git add` 自己改的文件，禁止 `git add -A`。
- `make test` 绿后直接提交，不等人看 diff；验收靠人试用窗口（见
  [2026-11-platform-roadmap.md](../archive/2026-11-archive-batch5.tar.gz) §P4）。
  需要窗口栈的改动跑 `make smoke` 或在活镜像里试。
- 完成的任务移进 [../archive/](../archive/README.md)，更新 archive 索引，并从本文件
  §1 队列与 [../README.md](../README.md) 的当前任务段移除。

## 2. 已归档（只读引用）

完整索引（每份文档的「当时是什么 / 归档原因 / 现行替代」）在
[../archive/README.md](../archive/README.md)。2026-11-14～11-25 的 EP1/RP1/GS1/ST1/
LV1/Q1、DI1/TD1/ER1、GB1/PB1 已打进
[../archive/2026-11-archive-batch3.tar.gz](../archive/2026-11-archive-batch3.tar.gz)；
LM1、UD1、WB1 仍可读；Q1 报告、DS1/CL1、W1–W4、LP1 等在包内。2026-12-04 的
B/C/E/F/G/H/I 七份任务文件与 B5 supervisor 审计打进
[../archive/2026-12-archive-batch2.tar.gz](../archive/2026-12-archive-batch2.tar.gz)；
E4 系统合并审计与 H2–H4 决策记录作为决定记录留在 archive 下可读。

归档文档只读：引用结论时以原文的「结果」一节为准，当前事实以
[../status.md](../status.md) 为准。

## 3. 归档

已完成任务统一在 [../archive/](../archive/README.md)；2026-11 之前的任务文档打包在
`../archive/2026-11-archive-docs.tar.gz`，2026-11-14～11-25 的旧窗口打包在
`../archive/2026-11-archive-batch3.tar.gz`（解包后文件名不变）。2026-12-04 的
B/C/E/F/G/H/I 与 B5 审计打包在 `../archive/2026-12-archive-batch2.tar.gz`；
E4/H2–H4 两份决定记录与其它 2026-12 任务分开，打进 archive/2026-12-archive-decisions.tar.gz。
