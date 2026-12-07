# 任务与并行窗口

> 状态：current；最后核对：2026-12-07。当前验证方式、工具数与启动时长以
> [../status.md](../status.md) §1 与 `make test` 的输出为准；本文件只维护窗口与规则，
> 不复制这些数字，避免两处漂移。
> 已完成并归档：DL1 / EP1 / RP1 / LM1 / GS1 / ST1 / LV1 / CP1 / EF1 / ER1 / TD1 /
> DI1 / PB1 / GB1 / G6 / CB1 / BK1 / EL1 / LR1 / MC2 / XR1 / HX1 / CD1 / EX1 /
> EX2 / EX3 / EX4 / AQ1 / LD1 / PJ1 / AT1 / AS1；2026-12-04 又把收敛线
> B / C / E / F / G / H / I 七份任务文件与 B5 审计打包归档
> （[../archive/2026-12-archive-batch2.tar.gz](../archive/2026-12-archive-batch2.tar.gz)），
> E4 系统合并审计与 H2–H4 决策记录打包进 archive/2026-12-archive-decisions.tar.gz；每份的当时目标、证据与
> 现行替代见 [../archive/README.md](../archive/README.md)。SF1 / SP1 / IM2 / AE1 已完成
> （2026-12-01，已归档）；收敛路线图只剩 A（completed）与 D（human-acceptance）在本目录，
> 另有 K（双向链接，completed）、L（40MB 大文档，completed）、N（knowledge 根基，
> completed）、O（大文档中段编辑，completed）、Q（wiki 分层，completed）、
> R（字体作用域，completed）与 S（评审落地，design）见 §1；2026-11-29/30 的 LR2–LR18、BF1 与 2026-11-30 的 CR1、GF1、GT1、RD1、IMG1、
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
  `.tar.gz`（2026-11-21 的批次见 `2026-11-archive-batch2.tar.gz`）。

## 1. 任务队列与最近任务

**2026-12-06 范围冻结解除**：新功能/新包可以开窗，不再要求先完成收敛 release；
开窗前仍按 §0 建任务文件、登记队列、只改自己拥有的文件。

**当前队列（2026-12-07 更新）**：收敛线九条里，B/C/E/F/G/H/I 已完成并归档，A
已完成（A6 离屏 frame 20/20）；D 为 human-acceptance（代码项全完，窗口清单移交人工）；
K（knowledge 双向链接）已完成 B0–B7/B9 基线/B10；B8 生成块与 183k 页是条件阶段，
明确未做。L（40MB 中文大文档）已完成 L0–L9（单段只读与首排 5.3s 正式接受）。
N（knowledge 根基加固）已落地 N0–N6/N8：真实语料 smoke + `corpus-check` 基线
（888 页/3,434 link/396 预期 unresolved）、sources 小样本夹具、RAG 前置/范围消息、
生成器稳定 id + rename alias + slug 冲突 issue、`:explicit` anchor、ui 只走
`editor.api`、`wiki-reindex` 命令；888 页与 1,296 页（含 sources，本地重建
408 本/504MB/33s）基线都实测，183k 页常驻方案未做。
O（大文档中段编辑延迟）同日复核后新开，已落地 O0/O1：40MB flat 页中段键入重排 p50
99–114ms（修前 2.5–5.0s），节点数不增；p95 175–242ms 仍是整页盒克隆/GC，O2/O3/O4
条件项未做。R（字体作用域）是 2026-12-06 的设计项，已按 P0–P5 落地（completed；
`make font-scopes` 12/0）。S（评审落地）是 2026-12-06 外部评审转出的工程债线，见
[S-review-plan.md](S-review-plan.md)：S0 可重放现场、S1 吞错分类、S2
motion/typeset 拆分、S3 事实源、S4 大文件 spike、S5 三 checkout 核对；
2026-12-06 S0–S5 已全部落地（completed；只做按需探针、不设门禁）。T（GUI 质量）
是同日 GUI/工程评审转出的视觉系统线，见 [T-gui-quality.md](T-gui-quality.md)：
T0 视觉基线、T1 token、T2 字体层级、T3 HiDPI、T4 错误面、T5 视觉安全带；
2026-12-07 作者接受（completed；T0/T1/T2/T4/T5 完成，T3b 第一切片落地，
原生 1.5x/2x 渲染 deferred，未验证）。U（image 链路闭合）是同日活镜像/自开发
链路评审转出的工程线，见 [U-image-chain-closure.md](U-image-chain-closure.md)：
U0 身份/出处、U1 变更入账、U2 撤销闭合、U3 写锁、U4 权限 fail-closed、U5 stale
语义、U6 replay 保真、U7 启动、U8 语义/词汇收口；2026-12-06 U0–U8 已全部落地
（completed）。V（三方评审落地）是 2026-12-07 联合评审转出的工程线，见
[V-review-followup.md](V-review-followup.md)：V0 视觉证据、V1 `:face` 契约、
V2 错误边界、V3 1.0.0/三仓 pin、V4 热路径（条件）、V5 结构/双路径（条件）；
**只登记、未开工**，建议先开 V0（V1 的像素证据依赖它）；只做按需探针、不设门禁。
开窗前先看
[N-knowledge-foundation.md](N-knowledge-foundation.md) 与
[O-large-edit-latency.md](O-large-edit-latency.md)：

| 线 | 任务文件 | 状态 | 优先级 |
| :--- | :--- | :--- | :--- |
| A 页面格式与真实语料 | [A-page-dialect.md](A-page-dialect.md) | completed（A1–A8 落地；A6 离屏 frame 20/20） | P0 |
| D 编辑器正确性债 | [D-editor-correctness.md](D-editor-correctness.md) | human-acceptance（D1–D10 代码项完成；窗口清单移交人工） | P1 |
| K knowledge 双向链接 | [K-wiki-backlinks.md](K-wiki-backlinks.md) | completed（B0–B7/B9 基线/B10；B8/183k 条件阶段未做） | P2 |
| L 大文档 40MB 中文 | [L-large-40mb-cjk.md](L-large-40mb-cjk.md) | completed（L0–L9 收口；单段只读与首排 5.3s 已接受） | P1 |
| N knowledge 根基加固 | [N-knowledge-foundation.md](N-knowledge-foundation.md) | completed（N0–N6/N8 落地；1,296 页基线已测；183k 未做） | P0 |
| O 大文档中段编辑延迟 | [O-large-edit-latency.md](O-large-edit-latency.md) | completed（O0/O1 落地；p50 99–114ms、p95 175–242ms，O2/O3/O4 未做） | P0 |
| Q wiki 依赖 markdown+math | [Q-wiki-markdown-split.md](Q-wiki-markdown-split.md) | completed（Q0–Q4 落地；408 本重转 1296 页/0 unresolved） | P0 |
| R 字体作用域 | [R-font-scopes.md](R-font-scopes.md) | completed（P0–P5 落地；font-scopes 12/0） | P2 |
| S 评审落地：现场/吞错/结构 | [S-review-plan.md](S-review-plan.md) | completed（S0–S5 落地；只做按需探针，不设门禁） | P1 |
| T GUI 质量：视觉/字体/错误面 | [T-gui-quality.md](T-gui-quality.md) | completed（作者接受；T0/T1/T2/T4/T5 完成，T3a 审计完成，T3b 第一切片落地；原生 1.5x/2x 渲染 deferred，未验证；T1 四文件指标 13→0；不含启动速度） | P2 |
| U image 链路：自证/写锁/撤销 | [U-image-chain-closure.md](U-image-chain-closure.md) | completed（U0–U8 落地；探针与未跑项见 §8；不设门禁） | P0 |
| V 三方评审落地：证据/错误/发布 | [V-review-followup.md](V-review-followup.md) | design（V0–V5；建议先开 V0；不设门禁） | P0 |

K/L/N/O 不在 A–I 收敛线内：K 是 2026-12-04 「knowledge 链接对象化」的后续设计，
L 是同日的 40MB 中文承重优化，N/O 是同日的根基复核；四者开窗前都先隔离
`eikonal.math`/page codec 等并发改动。Q 是同日作者定的分层重构：wiki 依赖
`eikonal.markdown` + `eikonal.math`，Markdown→`.eikon` 的通用转换（含公式）放进
markdown，OCR README/分页/artifact 等职责外移到新的 `ingest`，wiki 不再 OCR；
只写了设计，未开工。R 是 2026-12-06 的字体作用域设计：分区/模式/文段三条粒度
共用 font profile（profile id = CLIM family 关键字），已按 P0–P5 落地；同 Q，不改
roadmap。S 是同日外部评审转出的工程债线，同 Q/R 不改 roadmap；S0–S5 已落地
（completed），只做按需探针、不设退出判据。T 是同日 GUI/工程评审转出的视觉系统线，
同 Q/R/S 不改 roadmap；2026-12-07 作者接受（completed，T3b 原生渲染 deferred）；
启动速度不在本轮（作者 2026-12-06 决定）。U 是同日活镜像/自开发链路评审转出的
工程线，同 Q/R/S/T 不改 roadmap；U0–U8 已落地（completed）。V 是 2026-12-07
三方联合评审转出的工程线，同 Q/R/S/T/U 不改 roadmap；只登记、未开工，建议先开 V0，
只做按需探针、不设门禁。

已归档的 B/C/E/F/G/H/I 在
[../archive/2026-12-archive-batch2.tar.gz](../archive/2026-12-archive-batch2.tar.gz)；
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
