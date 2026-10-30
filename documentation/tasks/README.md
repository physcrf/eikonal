# 任务与并行窗口

> 状态：current；最后核对：2026-10-31（0.1.9 发布后整理）。
> T1–T9b、D1 的迁移任务已全部完成并归档：
> [archive/2026-10-document-migration.md](../archive/2026-10-document-migration.md)。
> 当前待办只剩 [T8-remove-legacy.md](T8-remove-legacy.md)（旧栈删除的尾巴）与
> [post-T9-backlog.md](post-T9-backlog.md)（迁移之后的缺口清单）。

## 0. 怎么用

1. 挑一个**不依赖其他窗口**的条目，在它自己的窗口里开工。
2. 把对应文件全文给窗口（或让它先读文件），并要求它：
   - 只改「你拥有的文件」；
   - 只 `git add` 自己改的文件，禁止 `git add -A`；
   - 完成后在文件末尾的 **结果** 一节写清改了哪些文件、跑过哪些命令、数字与遗留。
3. 拿不准就把问题写进结果的「阻塞」，不要动共享文件。

## 1. 现有文件

| 文件 | 内容 | 状态 |
| --- | --- | --- |
| [T8-remove-legacy.md](T8-remove-legacy.md) | 删旧栈：聊天旧自绘视图、fundamental view/syntax、旧命中盒 | 进行中（layout 兼容层已删） |
| [post-T9-backlog.md](post-T9-backlog.md) | 迁移之后的缺口：K1、I5 图片、L2 排版、A1 dired、K3 undo、LSP 等 | 持续维护 |

后续顺序与验收见 [../plan-2026-11.md](../plan-2026-11.md)；能力事实见
[../status.md](../status.md)。

平台化的两个并行窗口（P0-a 命令元数据、P1-a 帮助/自省服务化）见
[../plan-2026-11.md](../plan-2026-11.md) §0.1 与 [../platform-roadmap.md](../platform-roadmap.md)；
它们并入 M3/M4，暂不单开任务文件。

## 2. 归档

- **document-first 迁移**（T1–T9b、D1、总规划、旧聊天视图设计、Second Climacs 文档）：
  压缩包 [2026-10-document-migration.tar.gz](../archive/2026-10-document-migration.tar.gz)
  + 索引 [archive/2026-10-document-migration.md](../archive/2026-10-document-migration.md)。
- 更早的包迁移/富文本/smex 资料在 [../archive/](../archive/README.md) 与 git 历史里。
