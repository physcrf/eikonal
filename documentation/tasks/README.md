# 任务与并行窗口

> 状态：current；最后核对：2026-11-05（0.3.1 已发布；EV1 与 Q1 已收口；
> 当前队列：UD1、WB1；两份都是 design，尚未开工）。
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
   的当前表里删掉。

## 1. 当前任务（待开工/进行中）

| 任务 | 内容 | 当前状态 | 估算 |
| --- | --- | --- | --- |
| [UD1-unified-document.md](UD1-unified-document.md) | 统一 document 与可编辑块：`.md`/`.eikon` 同一套模型、路径位置、源保真 codec；分 6 个 Stage，可按切片停 | Stage 0 文档已对齐；0.3–0.6 未做；代码未开工 | 20–30 窗口 |
| [WB1-word-boundary.md](WB1-word-boundary.md) | 词边界统一：C-左/右、`M-d`/`M-BS`/`M-@` 共用 `next-word-boundary`；buffer/document 两个适配器；默认 Unicode，中文分词可选 | design；Stage 0–5 未做 | MVP 4–6；完整 6–9；+分词 3–5 |

### 1.1 建议顺序

- **WB1 MVP 先做**（4–6 窗口）：用户可见、范围可控、不依赖 UD1；先消掉“中文整句跳”
  和“移动/删词不一致”。
- **UD1 Stage 0 可并行**（1–2 窗口）：只动文档/审计，不碰运行时代码；Stage 1 起是
  `document-position` 大改，单独排窗口。
- **不要同一窗口同时改 `document-position`**：UD1 Stage 1 与 WB1 Stage 2 都碰位置转换，
  排队或先合并 UD1 Stage 1。
- **WB1 Stage 3/4 可后置**：code/path/cell provider 与中文分词不影响 MVP 交付；分词
  建议单独立项/单独发版。

## 2. 已收口（保留引用）

| 任务 | 内容 | 状态 |
| --- | --- | --- |
| [EV1-eval-harder.md](EV1-eval-harder.md) | Tier B 评测集加难（P2 判据的最后一格）：hard 12 任务 × 3 = 36/36 仍饱和；五次换题型都没区分度，结论见 §1.8 | 已收口（判据未满足） |
| [Q1-engineering-health.md](Q1-engineering-health.md) | 工程健康度：变异自检、属性测试/fuzz、冷启动与恢复、两条架构缝、文档漂移。A1–A7、B1–B7、C1/C2、D1–D4 全部落地；只剩效果判据要等两个版本回看 | 已完成（2026-11-05） |

> 为什么还留在这里：`status.md`、`roadmap.md`、`platform-roadmap.md` 仍引用这两份
> 原文；下一次归档批次统一移进 [../archive/](../archive/README.md) 并同步改链接，
> 不单独搬运。两份都**不再开新窗口**。

## 3. 产出（只读引用）

| 文档 | 内容 | 状态 |
| --- | --- | --- |
| [Q1-A1-audit-inventory.md](Q1-A1-audit-inventory.md) | Q1-A1 产出：20 个审计盘点 + 12 个升级候选 | 只读 |
| [Q1-B6-inventory.md](Q1-B6-inventory.md) | Q1-B6 产出：16 个无消费者/低消费者候选与删除风险 | 只读 |
| [Q1-B7-drill.md](Q1-B7-drill.md) | Q1-B7 产出：按只读文档写最小包的冷启动演练与卡点 | 只读 |

产出文档不单独开窗口；引用结论时以原文的「结果」一节为准。

## 4. 归档

已完成任务统一在 [../archive/](../archive/README.md)；2026-11 之前的任务文档打包在
`../archive/2026-11-archive-docs.tar.gz`（解包后文件名不变）。
