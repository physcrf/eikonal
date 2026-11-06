# 任务与并行窗口

> 状态：current；最后核对：2026-11-06（0.3.1 已发布；EV1 / Q1 / UD1 / WB1 均已归档；
> 当前没有待开工的任务，新工作按 `status.md` §3 缺口排队）。
> LM1 地基最后一公里与 CH1 聊天输入框/焦点地基均已完成并归档，见
> [../archive/](../archive/README.md)；缺口以 [../status.md](../status.md) §3 为准，
> 后续阶段见 [../platform-roadmap.md](../platform-roadmap.md)。
> AM1 动作空间模式的跨仓文档在
> [`eikonal.harness/docs/action-space-modes-plan.md`](../../../eikonal.harness/docs/action-space-modes-plan.md)。

## 0. 任务状态与规则

状态词汇：

- **design**：规划完成，未开工；文件可以引用，不要当成已实现。
- **in-progress**：已开窗口、有未提交改动；同一时间只让一个窗口改它。
- **completed**：工作项完成，等效果判据或归档；不再开新窗口。
- **output**：某任务的产出文档；只读引用，不单独开窗口。

新建/执行：

1. 挑一个**不依赖其他窗口**的条目，在本目录建 `<任务号>-<短名>.md`，并在
   [../README.md](../README.md) 的「任务与验证」表里登记。
2. 把任务文件全文给窗口（或让它先读文件），并要求它：
   - 只改「你拥有的文件」；
   - 只 `git add` 自己改的文件，禁止 `git add -A`；
   - 完成后在文件末尾的 **结果** 一节写清改了哪些文件、跑过哪些命令、数字与遗留。
3. 拿不准就把问题写进结果的「阻塞」，不要动共享文件。
4. 任务完成后：把文件移进 [../archive/](../archive/README.md)（大批次直接追加到
   `2026-11-archive-docs.tar.gz`），更新归档索引，再从 [../README.md](../README.md)
   的「已归档」表里删掉。

## 1. 当前任务（待开工/进行中）

当前没有待开工任务。已完成的任务已移入 [../archive/](../archive/README.md)（见 §2）；
新工作按 [../status.md](../status.md) §3 缺口排队，阶段见
[../platform-roadmap.md](../platform-roadmap.md)。

### 1.1 窗口规则

- 一次只开一个改 `document-position` 的窗口（UD1 Stage 1 已归档，约束留给后续路径改动）。
- 每个窗口只改自己拥有的文件，只 `git add` 自己改的文件，禁止 `git add -A`。
- 完成的任务移进 [../archive/](../archive/README.md)，更新归档索引，再从
  [../README.md](../README.md) 的「已归档」表里删掉。

## 2. 已归档（只读引用）

| 文档 | 内容 | 状态 |
| --- | --- | --- |
| [2026-11-UD1-unified-document.md](../archive/2026-11-UD1-unified-document.md) | 统一 document 与可编辑块：`.md`/`.eikon` 同一套模型、路径位置、源保真 codec；可编辑代码块/表格 | 已完成（2026-11-05） |
| [2026-11-WB1-word-boundary.md](../archive/2026-11-WB1-word-boundary.md) | 词边界统一：C-左/右、`M-d`/`M-BS`/`M-@` 共用 `next-word-boundary`；buffer/document 两个适配器；默认 Unicode，中文分词可选 | 已完成（core，2026-11-05）；分词器包外置 |
| [2026-11-EV1-eval-harder.md](../archive/2026-11-EV1-eval-harder.md) | Tier B 评测集加难（P2 判据的最后一格）：hard 12 任务 × 3 = 36/36 仍饱和；五次换题型都没区分度，结论见 §1.8 | 已收口（判据未满足） |
| [2026-11-Q1-engineering-health.md](../archive/2026-11-Q1-engineering-health.md) | 工程健康度：变异自检、属性测试/fuzz、冷启动与恢复、两条架构缝、文档漂移。A1–A7、B1–B7、C1/C2、D1–D4 全部落地；只剩效果判据要等两个版本回看 | 已完成（2026-11-05） |
| [2026-11-Q1-A1-audit-inventory.md](../archive/2026-11-Q1-A1-audit-inventory.md) | Q1-A1 产出：20 个审计盘点 + 12 个升级候选 | 只读 |
| [2026-11-Q1-B6-inventory.md](../archive/2026-11-Q1-B6-inventory.md) | Q1-B6 产出：16 个无消费者/低消费者候选与删除风险 | 只读 |
| [2026-11-Q1-B7-drill.md](../archive/2026-11-Q1-B7-drill.md) | Q1-B7 产出：按只读文档写最小包的冷启动演练与卡点 | 只读 |

归档文档只读；引用结论时以原文的「结果」一节为准，事实以
[../status.md](../status.md) 为准。

## 3. 归档

已完成任务统一在 [../archive/](../archive/README.md)；2026-11 之前的任务文档打包在
`../archive/2026-11-archive-docs.tar.gz`（解包后文件名不变）。
