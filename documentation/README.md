# eikonal 文档索引

> 2026-11-14。**先看定位，再看状态，最后按角色选文档。**
> 定位：eikonal 是**个人工作室**：作者 = 唯一用户 = 唯一维护者，不是对外平台
> （[architecture.md §1.0](architecture.md) / §1.4）。
> 开发模型：**作者 = 唯一用户 = 唯一维护者**（[architecture.md §1.4](architecture.md)）。
> 历史阶段参考：[platform-roadmap.md](platform-roadmap.md)（2026-11-07 降级为个人排序）。
> 状态、缺口、验证结果只在 [status.md](status.md) 维护；变更摘要只在
> [../CHANGELOG.md](../CHANGELOG.md) 维护。
>
> 统一模型口径（已落地，UD1 Stage 0–5）：`.md` / `.eikon` 是同一套 document 模型的
> mode/codec，块是一等节点、格式只是序列化。见
> [document-model.md §1.1](document-model.md)、[roadmap.md §3.0](roadmap.md)、[UD1](archive/2026-11-UD1-unified-document.md)。
>
> 主索引只列**当前有效**的文档；完成或过时的计划统一在
> [archive/](archive/README.md)，更早的历史材料在 [history/](history/README.md)。
>
> **事实来源**：可数的当前事实（工具数 / API / 审计数 / 导出 / `ignore-errors`）由
> [../tools/check-doc-facts.py](../tools/check-doc-facts.py) 在结构门禁里对账；易变的
> 运行计数（连续绿天数、单次审计 checks）不写死，写“以脚本输出为准”。
> 0.2.0 与 0.3.x 的已完计划（T8、0.2.0 规划、迁移后缺口队列、LF1/ED1/EC1）统一在归档。

## 我该读哪篇

| 你是 | 先读 | 再读 |
| --- | --- | --- |
| 用户 / 想跑起来 | [trial.md](trial.md) | [../README.md](../README.md)、[status.md](status.md) |
| 想写模式或包 | [extending.md](extending.md) | [mode-system.md](mode-system.md)、[package-system.md](package-system.md)、[package-index.md](package-index.md) |
| 想改工作台核心 | [architecture.md](architecture.md) | [platform-roadmap.md](platform-roadmap.md)、[roadmap.md](roadmap.md)、[engineering-roadmap.md](engineering-roadmap.md)、[editing-roadmap.md](editing-roadmap.md)、[2026-11-refoundation-roadmap.md](archive/2026-11-refoundation-roadmap.md)、[document-model.md](document-model.md) |
| 想接 agent / 自省 | [platform-roadmap.md](platform-roadmap.md)（P1–P2，历史参考） | [help-system.md](help-system.md)、[command-layer.md](command-layer.md) |
| 想换主题 / 装包 | [theme.md](theme.md) | [package-system.md](package-system.md)、[extending.md](extending.md) |
| 想改聊天 | [chat.md](chat.md) | [architecture.md](architecture.md) |
| 想接任务 / 开窗口干活 | [tasks/README.md](tasks/README.md) | [status.md](status.md) §3、[platform-roadmap.md](platform-roadmap.md) |
| 想改排版 | [typesetting.md](typesetting.md) | [document-model.md](document-model.md) |
| 想查历史 | [history/README.md](history/README.md) | [../CHANGELOG.md](../CHANGELOG.md) |
| 想调试 / 跑审计 | [../dev/README.md](../dev/README.md) | [../dev/audits/README.md](../dev/audits/README.md) |

## 总纲与路线

| 文档 | 内容 | 状态 |
| --- | --- | --- |
| [architecture.md](architecture.md) | 定位（§1.0）、开发模型（§1.4）、分层、核心对象、包与运行时、关键决策 | current |
| [platform-roadmap.md](platform-roadmap.md) | 工作台分层（L0–L3）、P0–P4 阶段与判据；原平台路线，2026-11-07 降级，P3 对外目标取消 | reframed |
| [roadmap.md](roadmap.md) | document-first 编辑面骨架、不变量、数据真相（md/eikon 同一套模型，已落地）与 mode 能力模型 | current |
| [engineering-roadmap.md](engineering-roadmap.md) | 工程健康度 Q2（验证可信 / 失败可见 / 面积机制）与排序；判据、依赖与并发预算 | current |
| [editing-roadmap.md](editing-roadmap.md) | 编辑面 Q3（Genera 线：`accept` / 块 presentation / displayer / 文档槽 / agent handle）；依赖、出口与止损 | design |
| [status.md](status.md) | 能力矩阵、已知缺口、验证结果、工作台视角 | current |

## 工作台地基

| 文档 | 内容 | 状态 |
| --- | --- | --- |
| [command-layer.md](command-layer.md) | 用户命令 / 内部命令 / 公共函数、可见性与迁移 | current |
| [api-stability.md](api-stability.md) | `eikonal.api` 的共享 / 实验 / 内部三层 + 不导出的 `:private`、收缩规则与升级流程 | current |
| [help-system.md](help-system.md) | `C-h` 帮助系统：人类侧自省面；agent 的 platform 查询与它同源（LM1） | current |
| [document-model.md](document-model.md) | document 节点/位置/注解/片段/事务；块是一等节点、`.md`/`.eikon` 同一套模型、格式是 codec（UD1 已落地） | current |
| [document-contract.md](document-contract.md) | 目标 A → D（DS1 G0）：document 是唯一编辑契约，存储也换成节点；写路径、属性权威、后端契约、块内路径位置（UD1 已落地） | current |
| [mode-system.md](mode-system.md) | 模式对象模型、定义形式、组合规则 | current |
| [rich-text.md](rich-text.md) | decorations / segment / 行内对象框架 | current |
| [theme.md](theme.md) | face 规格、主题文件、叠加/停用与绘制接线 | current |
| [package-system.md](package-system.md) | 归档、版本约束、依赖事务、安装/升级/删除 | current |
| [extending.md](extending.md) | 加语言 / 加对象 / 包清单与运行时、主题、打包 | current |
| [extension-protocol.md](extension-protocol.md) | 插件扩展协议：core 只认协议、插件自注册；行内对象与块 kind 的共同词汇 | current |

## 应用层

| 文档 | 内容 | 状态 |
| --- | --- | --- |
| [typesetting.md](typesetting.md) | 文本排版内核：盒、metrics、查询、增量、分页/块盒、扩展点 | current |
| [chat.md](chat.md) | 聊天模型、窗格、后端、按键 | current |
| [dired.md](dired.md) | dired 目录编辑器：数据模型、键位、文件操作与阶段 | current |
| [eikon-mode.md](eikon-mode.md) | `.eikon` 全量文档模式、格式 v3、嵌入文档；旧 `.eik` 已退役 | current |
| [image.md](image.md) | 图片对象、位图/SVG 后端、缓存/尺寸/插入与 PDF 边界 | design（P0–P5 已落地，PDF 边界仍设计） |
| [link-system.md](link-system.md) | 链接对象/文本链接、打开入口、点击/跟随、编辑与主题 | current |
| [soft-wrap.md](soft-wrap.md) | 软换行：断行机会、贪心规则、与行粒度的边界 | design（前两个切片已落地） |
| [autosave.md](autosave.md) | 自动保存与崩溃恢复：范围、快照格式、恢复命令、边界 | current |
| [formula-nodes.md](formula-nodes.md) | K1 公式节点写路径：设计与落地规划 | design（K1a–K1d 已落地，L5 另立） |

## 任务与验证

任务状态与窗口规则见 [tasks/README.md](tasks/README.md)；这里只列入口。

### 当前任务（待开工/进行中）

DS1（单一存储：去掉 cluffer，document 成为唯一存储）已 **完成**（2026-11-10，
P0–P4 全部落地；门禁结果以 `dev/.gate.log` 为准），见
[archive/2026-11-DS1-single-storage.md](archive/2026-11-DS1-single-storage.md)。当前主线是
[engineering-roadmap.md](engineering-roadmap.md) 的 Q2（验证可信 / 失败可见 / 面积），
只剩 B4 连续绿是墙钟项；它重开的 [document-contract.md](document-contract.md) §6 已按
G0 修订（§6.1）。

2026-11-12 另立三个窗口（2026-11-13 均收口为 **completed**）：[EP1](tasks/EP1-eval-protocol.md)（eval 协议）、
[RP1](tasks/RP1-repl-image.md)（agent 的 eval/test 闭环 + image）、
[LM1](tasks/LM1-lisp-mode.md)（核心自带的宿主 Lisp 模式，不新开仓库）。排序按 **AI
收益**：先把 agent 的结构化 eval / child / test 闭环做通，人的 REPL 与 font-lock 后置；
依赖、出口与文件所有权见 [tasks/README.md](tasks/README.md) §1。三者已收口
（completed），状态以各文件末尾「结果」为准。

2026-11-13 **GS1**（[tasks/GS1-gate-speed.md](tasks/GS1-gate-speed.md)）与 **ST1**
（[tasks/ST1-startup-fast.md](tasks/ST1-startup-fast.md)）建立并同日收口：门禁文档里的
56m/50m 是冷 fasl 缓存数字，warm 全量 **221–236s / 140 项 / 0 失败**（最新 234s）；
`--core` 白名单 120/140（**170–173s**），`--core --fast` 跳过 11 个慢/边缘审计
（**129 项 / 131s**），`--full` 仍 140；启动 warm 源码
**7.5s**、`--core` **3.5s**。`--core` 改为预检 + 过期/损坏回退源码（core + 开窗的
`MEMORY-FAULT` 已在 eikonal.clim 修掉）；默认仍走源码，测试/门禁不变。

2026-11-14 新立 **LV1**（[tasks/LV1-live-session.md](tasks/LV1-live-session.md)，**completed**，V0–V2 已落地；V3 可选未做）：
把 live 写的审批从逐 form 降到每会话一次（首次批准可选「本会话内允许」），并加
`eval-batch` 一次跑一组 form；部署闸、`runtime-dev` 档位与默认关闭不变，
harness 的审批词表不动。出口见 [tasks/README.md](tasks/README.md) §1。

W1–W4、LP1、DS1、CL1、再奠基路线与更早的 UD1/WB1/EV1/Q1 均已完成并归档，完整索引见
[archive/README.md](archive/README.md)。新工作按 [status.md](status.md) §3 缺口排队。

### 已归档（只读引用）

| 文档 | 内容 | 状态 |
| --- | --- | --- |
| [2026-11-UD1-unified-document.md](archive/2026-11-UD1-unified-document.md) | 统一 document 与可编辑块：md/eikon 同一套模型、路径位置、源码保真；可编辑代码块/表格 | 已完成（2026-11-05） |
| [2026-11-WB1-word-boundary.md](archive/2026-11-WB1-word-boundary.md) | 词边界统一：C-左/右、M-d/M-BS/M-@ 共用一套边界；默认 Unicode，中文分词可选 | 已完成（core，2026-11-05） |
| [2026-11-EV1-eval-harder.md](archive/2026-11-EV1-eval-harder.md) | Tier B 评测加难：12 任务 × 3 = 36/36 仍饱和，判据未满足 | 已收口 |
| [2026-11-Q1-engineering-health.md](archive/2026-11-Q1-engineering-health.md) | 工程健康度：变异自检/属性测试/fuzz、冷启动、两条架构缝、文档漂移；安全与 API 不做 | 完成（2026-11-05） |
| [2026-11-W1-cut3a-gate-report.md](archive/2026-11-W1-cut3a-gate-report.md) | Cut 3a 第一片：`gate-report.sexp`、`manifest.sexp`、`--changed` | 完成（2026-11-06） |
| [2026-11-W2-cut1d-tree-surface.md](archive/2026-11-W2-cut1d-tree-surface.md) | Cut 1d：树 surface 的 IME / 搜索回归 | 完成（2026-11-06） |
| [2026-11-W3-cut2-command-outcome.md](archive/2026-11-W3-cut2-command-outcome.md) | Cut 2：`command-outcome`、恢复选择器、5 条 restart | 完成（2026-11-06，tag `cut-2`） |
| [2026-11-W4-command-handoff.md](archive/2026-11-W4-command-handoff.md) | 命令交接：frame accessor 与 minibuffer 重绘断言 | 完成（2026-11-08） |
| [2026-11-LP1-deep-lispification.md](archive/2026-11-LP1-deep-lispification.md) | harness 深层 Lisp 化：object-first、restart、event-message、拆 god files | 完成（2026-11-08） |
| [2026-11-DS1-single-storage.md](archive/2026-11-DS1-single-storage.md) | 单一存储：Cluffer/standard-buffer/adapter 删除，document 节点树成为唯一存储 | 完成（2026-11-10） |
| [2026-11-CL1-remove-cluffer-from-clim.md](archive/2026-11-CL1-remove-cluffer-from-clim.md) | eikonal.clim 的 Edward input editor 去掉 Cluffer，改树内 line-buffer | 完成（2026-11-10，0.4.1） |
| [2026-11-refoundation-roadmap.md](archive/2026-11-refoundation-roadmap.md) | 再奠基：内容/控制/验证三条主干 + harness Lisp 化；Cut 0–4、3b/3c、P0/P1/P2 | 收口（2026-11-08） |

### 产出（只读引用）

| 文档 | 内容 | 状态 |
| --- | --- | --- |
| [2026-11-Q1-A1-audit-inventory.md](archive/2026-11-Q1-A1-audit-inventory.md) | Q1-A1 产出：20 个审计盘点 + 12 个升级候选 | 只读 |
| [2026-11-Q1-B6-inventory.md](archive/2026-11-Q1-B6-inventory.md) | Q1-B6 产出：16 个删除/保留候选与风险 | 只读 |
| [2026-11-Q1-B7-drill.md](archive/2026-11-Q1-B7-drill.md) | Q1-B7 产出：只读文档写最小包的演练与卡点 | 只读 |

## 仓库级

| 文档 | 内容 | 状态 |
| --- | --- | --- |
| [restore-drill.md](restore-drill.md) | 干净机器恢复演练：依赖、构建、门禁与卡点 | current |
| [../CHANGELOG.md](../CHANGELOG.md) | 里程碑与用户可见变化 | current |
| [../COMPATIBILITY.md](../COMPATIBILITY.md) | 三仓版本与门禁 scope | current |

## 归档与历史

| 位置 | 内容 | 状态 |
| --- | --- | --- |
| [archive/README.md](archive/README.md) | 已完成计划的索引；旧计划文档打包在 [2026-11-archive-docs.tar.gz](archive/2026-11-archive-docs.tar.gz)，迁移任务另有独立包 | archive |
| [history/README.md](history/README.md) | 逐日进度/验证日志与更早材料的索引；2026-11 验证/收口记录在 [history/2026-11-verification-log.md](history/2026-11-verification-log.md) 与 [history/2026-11-completed-work.md](history/2026-11-completed-work.md)，更早打包在 [2026-11-history-logs.tar.gz](history/2026-11-history-logs.tar.gz) | archive |
| [reference/README.md](reference/README.md) | 增量解析论文等只读参考；源码打包在 [2026-11-reference-materials.tar.gz](reference/2026-11-reference-materials.tar.gz) | archive |
| [releases/](releases) | 0.4.1 / 0.4.0 / 0.3.1 / 0.3.0 发布说明；0.1.0–0.2.1 已移入 [archive/releases/](archive/releases/) | archive |

## 约定

- 每篇文档头写一行状态：`current` / `design` / `archive`，以及最后核对日期。
- 「N 项审计 / N 个文件」不写死；写「以 `<命令>` 输出为准」。
- 状态、变更、教程各只有一个事实源：`status.md`、`CHANGELOG.md`、`extending.md`。
- 工作台层的事实仍归 `status.md`；`platform-roadmap.md` 只写阶段与判据，不复制能力表。
- 归档/历史文档只读，不再按当前代码改写；主索引不列它们，只在上面两张表里给入口。
