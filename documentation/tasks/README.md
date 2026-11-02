# 任务与并行窗口

> 状态：current；最后核对：2026-11-02（DM1 document 边界 bug 已修）。
> 当前有 1 个进行中的计划文件（LF1）；DM1 已修并在原文件记录了结果。
> 缺口以 [../status.md](../status.md) §3 为准；
> 后续阶段见 [../platform-roadmap.md](../platform-roadmap.md)。
> 已完成的迁移任务与 0.2.0 计划在 [../archive/](../archive/README.md)。

## 0. 新建任务

1. 挑一个**不依赖其他窗口**的条目，在本目录建 `<任务号>-<短名>.md`，并在
   [../README.md](../README.md) 的「任务与验证」表里登记。
2. 把任务文件全文给窗口（或让它先读文件），并要求它：
   - 只改「你拥有的文件」；
   - 只 `git add` 自己改的文件，禁止 `git add -A`；
   - 完成后在文件末尾的 **结果** 一节写清改了哪些文件、跑过哪些命令、数字与遗留。
3. 拿不准就把问题写进结果的「阻塞」，不要动共享文件。
4. 任务完成后：把文件移到 [../archive/](../archive/README.md)，文件名加
   `YYYY-MM-` 前缀（如 `2026-10-T8-remove-legacy.md`），补归档横幅与
   `../archive/README.md` 的索引行，再从 [../README.md](../README.md) 的当前表里删掉。

## 1. 当前文件

| 文件 | 状态 | 内容 |
| --- | --- | --- |
| [LF1-large-file-split.md](LF1-large-file-split.md) | planned | 拆 `harness` / `document-surface` / `help` / `gui` / `chat` / `file-io` / `windows`，并加文件大小 ratchet |
| [DM1-document-boundary-bugs.md](DM1-document-boundary-bugs.md) | fixed | document 空编辑、tree 空 run、零长 annotation、annotation 事务边界与死代码（结果见文件 §9） |

## 2. 归档

- **document-first 迁移**（T1–T9b、D1、总规划、旧聊天视图设计、Second Climacs 文档）：
  压缩包 [2026-10-document-migration.tar.gz](../archive/2026-10-document-migration.tar.gz)
  + 索引 [archive/2026-10-document-migration.md](../archive/2026-10-document-migration.md)。
- **T8 删除旧栈**：[archive/2026-10-T8-remove-legacy.md](../archive/2026-10-T8-remove-legacy.md)
  （0.2.0 完成）。
- **0.2.0 规划**（原 `plan-2026-11.md`）：
  [archive/2026-10-plan-0.2.0.md](../archive/2026-10-plan-0.2.0.md)。
- **T1–T9 之后的缺口队列**（原 `post-T9-backlog.md`）：
  [archive/2026-10-post-T9-backlog.md](../archive/2026-10-post-T9-backlog.md)。
- 更早的包迁移/富文本/smex 资料在 [../archive/](../archive/README.md) 与 git 历史里。
