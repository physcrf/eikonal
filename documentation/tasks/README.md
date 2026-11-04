# 任务与并行窗口

> 状态：current；最后核对：2026-11-04（0.3.1 已发布；EV1 评测加难进行中；
> Q1 工程健康度规划中）。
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
| [EV1-eval-harder.md](EV1-eval-harder.md) | Tier B 评测集加难（P2 判据的最后一格）：hard 集与 oracle 自检已落地，待真模型标定 | 进行中 |
| [Q1-engineering-health.md](Q1-engineering-health.md) | 工程健康度：测试信息量（变异自检/属性测试/fuzz）、冷启动与连续性、两条架构缝、文档漂移；安全与 API 明确不做 | 规划中 |

新任务按 §0 建立，完成后按 §0.4 归档。

## 2. 归档

已完成任务统一在 [../archive/](../archive/README.md)；2026-11 之前的任务文档打包在
`../archive/2026-11-archive-docs.tar.gz`（解包后文件名不变）。
