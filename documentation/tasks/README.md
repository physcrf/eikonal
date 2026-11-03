# 任务与并行窗口

> 状态：current；最后核对：2026-11-03（0.3.0 发布；当前一条待办 LM1）。
> 当前待办：**LM1 地基最后一公里**（命令契约、自省同源、document 写路径边界、
> API 稳定/实验分层）。已完成的迁移/拆分/动作空间任务见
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

| 文件 | 状态 | 内容 |
| --- | --- | --- |
| [LM1-foundation-last-mile.md](LM1-foundation-last-mile.md) | design | 地基最后一公里：命令元数据唯一源、自省同源、document 写路径边界、API 稳定/实验分层 |

## 2. 归档

已完成任务统一在 [../archive/](../archive/README.md)；2026-11 之前的任务文档打包在
`../archive/2026-11-archive-docs.tar.gz`（解包后文件名不变）。
