# 归档文档（archive）

> 2026-10-31。归档文档**只读**：保留当时的计划、判断与验收，不再随代码更新。
> 需要当前状态时看 [../status.md](../status.md)、[../architecture.md](../architecture.md)
> 与 [2026-10-document-migration.md](2026-10-document-migration.md)；要领任务看
> [../tasks/README.md](../tasks/README.md)。
>
> 归档文档里的系统名、包名、命令可能已经变化。例如 `eikonal.typesetting` 现在指
> 核心的文本排版子系统，TeX 数学引擎在 `eikonal.math.typesetting`；Cluffer 正在退为
> 文本叶子后端（迁移期设计与决策见 [2026-10-document-migration.md](2026-10-document-migration.md) 的压缩包）。

## 为什么归档

拆包阶段（P0–P7）与 document-first 迁移（T1–T9b）已经走完：九个包仓独立，rich-text
入核，`.eikon` 成为默认文档格式；0.2.0（2026-10-31）又删完了旧栈（T8/M0），并收掉
K1、A2、I5。这些计划/任务文档里的目标与验收已经完成，留在主索引会被误读成待办；
统一移到这里，主索引只列当前有效的文档。

## 内容

| 文档 | 当时是什么 | 归档原因 | 现行替代 |
| --- | --- | --- | --- |
| [2026-10-document-migration.md](2026-10-document-migration.md) | document-first 迁移（T1–T9b）的总规划、任务与压缩包索引 | 迁移完成 | [../architecture.md](../architecture.md)、[../status.md](../status.md) |
| [2026-10-plan-0.2.0.md](2026-10-plan-0.2.0.md) | 0.1.9 之后 0.2.0 的范围、波次与验收（原 `plan-2026-11.md`） | 0.2.0 已发布 | [../status.md](../status.md)、[../platform-roadmap.md](../platform-roadmap.md) |
| [2026-10-T8-remove-legacy.md](2026-10-T8-remove-legacy.md) | T8/M0 旧栈删除任务：清单、验收与踩坑（原 `tasks/T8-remove-legacy.md`） | T8 完成 | [../releases/0.2.0.md](../releases/0.2.0.md)、[../status.md](../status.md) §3.1 |
| [2026-11-LF1-large-file-split.md](2026-11-LF1-large-file-split.md) | 大文件拆分 LF1：8 个主目标、下一批 20 个文件、文件大小 ratchet | 全部完成，门禁绿 | [../status.md](../status.md)、[../architecture.md](../architecture.md) |
| [2026-11-ED1-editor-edit.md](2026-11-ED1-editor-edit.md) | `editor-write` → `editor-edit`：revision CAS、快照 ops、单事务/回滚、对象边界 | ED0–ED2 完成并合入 | [../status.md](../status.md)、[../tasks/README.md](../tasks/README.md) |
| [2026-11-EC1-package-api-boundary.md](2026-11-EC1-package-api-boundary.md) | 包 API 边界收口：37 处 `::` → 0、asd 依赖收口、API v12 | EC0–EC3 完成并合入；EC4 未触发 | [../status.md](../status.md)、[../tasks/README.md](../tasks/README.md) |
| [2026-10-post-T9-backlog.md](2026-10-post-T9-backlog.md) | document-first 之后的缺口队列与建议顺序（原 `tasks/post-T9-backlog.md`） | 大部分被 0.2.0 收掉；剩余以 status §3 为准 | [../status.md](../status.md) §3 |
| [package-split-plan.md](package-split-plan.md) | 六个包出树的总体计划、阶段与子规划索引 | 拆分完成 | [../architecture.md](../architecture.md)、[../status.md](../status.md) |
| [package-migration.md](package-migration.md) | image/math/markdown/link 迁移与包系统收口 | P2.1–P2.5 完成 | [../architecture.md](../architecture.md) |
| [smex-packaging.md](smex-packaging.md) | smex 抽包、M-x provider 与核心回落 | P2.4 完成 | [../status.md](../status.md) |
| [rich-text-core.md](rich-text-core.md) | rich-text 入核与统一内容样式管线 | P2.0 完成、收口完成 | [../rich-text.md](../rich-text.md) |
| [missing-object-placeholder.md](missing-object-placeholder.md) | 缺包 `foreign-object` 与逐字保存 | P2.5 完成 | [../document-model.md](../document-model.md) |
| [remaining-work.md](remaining-work.md) | 拆包后的任务队列、归属与估计 | 队列走完 | [../tasks/README.md](../tasks/README.md) |

更早的日期性材料（逐日进度、上游手册、论文、发布说明）在
[../history/](../history/README.md)、[../reference/](../reference) 与
[../releases/](../releases) 下，同样只读。

## 使用约定

- 不要在归档文档里改内容；要修正事实，请改当前文档，并在提交信息里说明。
- 需要引用归档里的结论时，链接写成 `archive/<文件名>`（本目录内直接写文件名）。
- 归档文档的 `> 状态：...` 行保留原文，仅在其上方加了归档横幅。
- 新归档文件名加 `YYYY-MM-` 前缀（如 `2026-10-plan-0.2.0.md`），并在上表补一行。
  移动时只修被移动后失效的相对链接，不改内容。
