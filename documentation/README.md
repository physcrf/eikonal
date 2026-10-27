# eikonal 文档索引

> 2026-10-25。**先看状态**，再按角色选文档。
> 状态、缺口、验证结果只在 [status.md](status.md) 维护；变更摘要只在
> [../CHANGELOG.md](../CHANGELOG.md) 维护。

## 我该读哪篇

| 你是 | 先读 | 再读 |
| --- | --- | --- |
| 用户 / 想跑起来 | [../README.md](../README.md) | [status.md](status.md) |
| 想写模式或包 | [extending.md](extending.md) | [mode-system.md](mode-system.md)、[document-model.md](document-model.md) |
| 想换主题 / 装包 | [theme.md](theme.md) | [package-system.md](package-system.md)、[extending.md](extending.md) |
| 想改编辑器核心 | [architecture.md](architecture.md) | [roadmap.md](roadmap.md)、[document-model.md](document-model.md)、[rich-text.md](rich-text.md) |
| 想改聊天 | [chat.md](chat.md) | [architecture.md](architecture.md) |
| 想查历史 | [history/progress-log.md](history/progress-log.md) | [../CHANGELOG.md](../CHANGELOG.md) |
| 想调试 / 跑审计 | [../dev/README.md](../dev/README.md) | [../dev/audits/README.md](../dev/audits/README.md) |

## 当前文档

| 文档 | 内容 | 状态 |
| --- | --- | --- |
| [architecture.md](architecture.md) | 分层、核心设计、包与运行时、关键决策 | current |
| [roadmap.md](roadmap.md) | document-first 目标骨架、mode 能力分层、阶段与验收 | design |
| [command-layer.md](command-layer.md) | 用户命令 / 内部命令 / 公共函数与迁移 | current |
| [document-model.md](document-model.md) | document 节点/位置/注解/片段/事务与迁移 | current |
| [status.md](status.md) | 能力矩阵、已知缺口、验证结果 | current |
| [extending.md](extending.md) | 加语言 / 加对象 / 包清单与运行时、主题、打包 | current |
| [theme.md](theme.md) | face 规格、主题文件、叠加/停用与绘制接线 | current |
| [package-system.md](package-system.md) | 归档、版本约束、依赖事务、安装/升级/删除 | current |
| [package-split-plan.md](package-split-plan.md) | 包拆分总览、阶段与子规划索引 | design |
| [rich-text-core.md](rich-text-core.md) | rich-text 入核与统一内容样式管线 | design |
| [package-migration.md](package-migration.md) | image/math/markdown/link 迁移与包系统收口 | design |
| [smex-packaging.md](smex-packaging.md) | smex 抽包、M-x provider 与核心回落 | design |
| [missing-object-placeholder.md](missing-object-placeholder.md) | 缺包 `foreign-object` 与逐字保存 | design |
| [remaining-work.md](remaining-work.md) | 拆包后的任务队列、原目标 1/3/4 归属、验收与估计 | current |
| [mode-system.md](mode-system.md) | 模式对象模型、定义形式、组合规则 | current |
| [rich-text.md](rich-text.md) | decorations / segment / 行内对象框架 | current |
| [image.md](image.md) | 图片对象、位图/SVG 后端、缓存/尺寸/插入与 PDF 边界（规划） | design |
| [link-system.md](link-system.md) | 链接对象/文本链接、打开入口、点击/跟随、编辑与主题（规划） | design |
| [eikon-mode.md](eikon-mode.md) | `.eikon` 全量文档模式、格式 v3、嵌入文档、P2.6 | design |
| [chat.md](chat.md) | 聊天模型、窗格、后端、按键 | current |
| [help-system.md](help-system.md) | `C-h` 帮助系统 | current |
| [../CHANGELOG.md](../CHANGELOG.md) | 里程碑与用户可见变化 | current |
| [../COMPATIBILITY.md](../COMPATIBILITY.md) | 三仓版本与门禁 scope | current |
| [history/progress-log.md](history/progress-log.md) | 2026-09～10 的逐日进度日志 | archive |
| [history/chat-transcript-design.md](history/chat-transcript-design.md) | 聊天窗格迁移设计稿（已偏离） | archive |
| [history/second-climacs-book/](history/second-climacs-book/) | Second-Climacs LaTeX 手册 | archive |
| [reference/papers/](reference/papers/) | 增量解析论文（与已删除的语言支持相关） | archive |

## 约定

- 每篇文档头写一行状态：`current` / `design` / `archive`，以及最后核对日期。
- 「N 项审计 / N 个文件」不写死；写「以 `<命令>` 输出为准」。
- 状态、变更、教程各只有一个事实源：`status.md`、`CHANGELOG.md`、`extending.md`。
- 历史文档只读，不再按当前代码改写；链接失效时以 git 历史为准。
