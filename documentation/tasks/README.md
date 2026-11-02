# 任务与并行窗口

> 状态：current；最后核对：2026-11-02（AM1 完成；ED1、EC1 已归档）。
> 当前待办：无。AM1 动作空间模式已落地（默认 `:editor-act`，四档可见集 11/15/18/27，
> `check-action-space` 195 项），结果与遗留见 harness 仓
> [`action-space-modes-plan.md`](../../../eikonal.harness/docs/action-space-modes-plan.md) §10。
> ED1（`editor-edit`）与 EC1（包 API 边界）已合入并归档：ED1 的工具表定稿，EC1 把 API 升到 v12。
> DM1 已修、LF1 已拆分完成，结果都在归档文件里。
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
- **LF1 大文件拆分**：[archive/2026-11-LF1-large-file-split.md](../archive/2026-11-LF1-large-file-split.md)
  （8 个主目标 + 下一批 + 文件大小 ratchet，2026-11-02 完成）。
- **ED1 `editor-edit`**：[archive/2026-11-ED1-editor-edit.md](../archive/2026-11-ED1-editor-edit.md)
  （ED0–ED2 完成，33 项平台编辑审计；2026-11-02）。
- **EC1 包 API 边界**：[archive/2026-11-EC1-package-api-boundary.md](../archive/2026-11-EC1-package-api-boundary.md)
  （37 处 `::` → 0、API v12，2026-11-02）。
- **AM1 动作空间模式**：跨仓文档，保留在 harness 仓
  [`action-space-modes-plan.md`](../../../eikonal.harness/docs/action-space-modes-plan.md)
  （四档 / 默认 `:editor-act` / `check-action-space` 195 项，2026-11-02 完成；结果 §10）。
- 更早的包迁移/富文本/smex 资料在 [../archive/](../archive/README.md) 与 git 历史里。
