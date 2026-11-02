# 任务与并行窗口

> 状态：current；最后核对：2026-11-02（LF1 大文件拆分完成并归档；新增 ED1、AM1、EC1 三条待办）。
> 当前待办三条：**ED1 `editor-edit`**（agent 按位置改 document，本目录）、
> **AM1 动作空间模式**（planned，完整规划在 harness 仓
> [`action-space-modes-plan.md`](../../../eikonal.harness/docs/action-space-modes-plan.md)）、
> **EC1 包 API 边界收口**（planned，本目录；L3 生态地基里唯一现在该做的一条）。
> ED1 的工具面改动要先定稿，AM1 再罩模式（两者共用工具表与评测指纹）；EC1 与两者不共享
> 文件，但独占 API 版本 12。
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
| [ED1-editor-edit.md](ED1-editor-edit.md) | planned（2026-11-02） | `editor-write` → `editor-edit`：按 document 位置 + revision 校验 + 目标缓冲区事务/回滚 + 对象边界；工作包 ED0–ED3 |
| [AM1 动作空间模式](../../../eikonal.harness/docs/action-space-modes-plan.md) | planned（2026-11-02） | 契约 §2 的四档模式落地：`EIKONAL_CHAT_MODE`、按 agent 作用域的 `tool-runtime-restrict` 裁剪、会话投影、指纹；完整工作包在 harness 仓该文件 |
| [EC1-package-api-boundary.md](EC1-package-api-boundary.md) | planned（2026-11-02） | `eikonal.api` 成为唯一契约面：23 个符号的 37 处 `::` 引用清零、4 个包的 asd 依赖收口、API v11→v12、新增 `check-package-api-boundary`；工作包 EC0–EC4 |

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
- 更早的包迁移/富文本/smex 资料在 [../archive/](../archive/README.md) 与 git 历史里。
