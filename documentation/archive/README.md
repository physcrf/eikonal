# 归档文档（archive）

> 2026-10-28。归档文档**只读**：保留当时的计划、判断与验收，不再随代码更新。
> 需要当前状态时看 [../status.md](../status.md)、[../architecture.md](../architecture.md)
> 与 [../document-first-plan.md](2026-10-document-migration.md)；要领任务看
> [../tasks/README.md](../tasks/README.md)。
>
> 归档文档里的系统名、包名、命令可能已经变化。例如 `eikonal.typesetting` 现在指
> 核心的文本排版子系统，TeX 数学引擎在 `eikonal.math.typesetting`；Cluffer 正在退为
> 文本叶子后端（迁移期设计与决策见 [2026-10-document-migration.md](2026-10-document-migration.md) 的压缩包）。

## 为什么归档

拆包阶段（P0–P7）已经走完：六个包仓以 `0.1.0` 发布，rich-text 入核，`.eikon` 成为
默认文档格式，link / image / markdown / math / smex / eikon 都已在独立仓。这些计划
文档里的任务与验收全部完成，留在主索引会被误读成待办；统一移到这里，主索引只列
当前有效的文档。

## 内容

| 文档 | 当时是什么 | 归档原因 | 现行替代 |
| --- | --- | --- | --- |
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
