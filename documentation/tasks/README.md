# 任务与并行窗口

> 状态：current；最后核对：2026-11-05（0.3.1 已发布；EV1 三次重复跑完、仍饱和；
> Q1 工程健康度收口；新增 UD1 统一 document 规划）。
> LM1 地基最后一公里与 CH1 聊天输入框/焦点地基均已完成并归档，见
> [../archive/](../archive/README.md)；缺口以 [../status.md](../status.md) §3 为准，
> 后续阶段见 [../platform-roadmap.md](../platform-roadmap.md)。
> AM1 动作空间模式的跨仓文档在
> [`eikonal.harness/docs/action-space-modes-plan.md`](../../../eikonal.harness/docs/action-space-modes-plan.md)。

## 0. 新建任务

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

## 1. 当前文件

| 任务 | 内容 | 状态 |
| --- | --- | --- |
| [EV1-eval-harder.md](EV1-eval-harder.md) | Tier B 评测集加难（P2 判据的最后一格）：hard 12 任务 × 3 = 36/36 仍饱和；五次换题型（含弱模型与对抗性 oracle）都没区分度，结论与替代方案见 §1.8 | 工作项完成（判据未满足，已收口） |
| [Q1-engineering-health.md](Q1-engineering-health.md) | 工程健康度：变异自检、属性测试/fuzz、冷启动与恢复、两条架构缝、文档漂移。A1–A7、B1–B7、C1/C2、D1–D4 全部落地；只剩效果判据要等两个版本回看 | 工作项完成（2026-11-05） |
| [UD1-unified-document.md](UD1-unified-document.md) | 统一 document 与可编辑块：`.md`/`.eikon` 同一套模型、路径位置、源保真 codec；分 6 个 Stage，可中途按切片停 | design（文档已对齐，代码未开工） |
| [Q1-A1-audit-inventory.md](Q1-A1-audit-inventory.md) | Q1-A1 产出：20 个审计盘点 + 12 个升级候选（不单独归档，等 Q1 收口） | 产出 |
| [Q1-B6-inventory.md](Q1-B6-inventory.md) | Q1-B6 产出：16 个无消费者/低消费者候选与删除风险（不单独归档） | 产出 |
| [Q1-B7-drill.md](Q1-B7-drill.md) | Q1-B7 产出：按只读文档写最小包的冷启动演练与卡点（不替代 P3 判据） | 产出 |

新任务按 §0 建立，完成后按 §0.4 归档。

## 2. 归档

已完成任务统一在 [../archive/](../archive/README.md)；2026-11 之前的任务文档打包在
`../archive/2026-11-archive-docs.tar.gz`（解包后文件名不变）。
