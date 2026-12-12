# eikonal 文档索引

> 状态：current；最后核对：2026-12-12。**先看定位，再看状态，最后按角色选文档。**
> 定位：eikonal 是**个人工作室**：作者 = 唯一用户 = 唯一维护者，不是对外平台
> （[architecture.md §1.0](architecture.md) / §1.4）。历史阶段参考
> [2026-11-platform-roadmap.md](archive/2026-11-archive-batch5.tar.gz)（2026-11-07 降级为个人排序）。
> 状态、缺口、验证结果只在 [status.md](status.md) 维护；变更摘要只在
> [../CHANGELOG.md](../CHANGELOG.md) 维护。
> 
> 统一模型口径（已落地，UD1 Stage 0–5）：`.md` / `.eikon` 是同一套 document 模型的
> mode/codec，块是一等节点、格式只是序列化。G6（2026-11-25）起 `.md` 分 source /
> document 两模式：非规范默认 source（文本即真相），canonical 走树文档、规范写回。
> 见 [document-model.md §1.1](document-model.md)、[archive/2026-11-roadmap.md §3.0](archive/2026-11-archive-batch5.tar.gz)、
> [UD1](archive/2026-11-UD1-unified-document.md)、[G6](archive/2026-11-archive-batch5.tar.gz)。
> 
> 主索引只列**当前有效**的文档；完成或过时的计划统一在
> [archive/](archive/README.md)，更早的历史材料在 [history/](history/README.md)。
> 
> **事实来源**：2026-11-23 起不再用 `check-doc-facts` 把计数/版本手抄进文档并对账；
> 易变事实（工具数 / API / 检查数 / 导出）以源码与按需探针的输出为准。
> 文档的「最后核对」是这一页的编辑日。2026-12-07 起没有文档检查器
> （`make docs` 已删除）；链接与退役术语靠人工核对。
> 易变的运行计数（连续绿天数、单次检查数）不写死，写“以探针输出为准”。
> 本仓不设门禁，验证口径见 [`no-gates.md`](no-gates.md)。
> 0.2.0 与 0.3.x 的已完计划（T8、0.2.0 规划、迁移后缺口队列、LF1/ED1/EC1）统一在归档。

## 我该读哪篇

| 你是 | 先读 | 再读 |
| :--- | :--- | :--- |
| 用户 / 想跑起来 | [trial.md](trial.md) | [../README.md](../README.md)、[status.md](status.md) |
| 想写模式或包 | [extending.md](extending.md) | [mode-system.md](mode-system.md)、[package-system.md](package-system.md)、[package-index.md](package-index.md) |
| 想改工作台核心 | [roadmap.md](roadmap.md)、[architecture.md](architecture.md)、[systems.md](systems.md) | [2026-11-platform-roadmap.md](archive/2026-11-archive-batch5.tar.gz)、[2026-11-roadmap.md](archive/2026-11-archive-batch5.tar.gz)、[2026-11-engineering-roadmap.md](archive/2026-11-archive-batch5.tar.gz)、[2026-11-editing-roadmap.md](archive/2026-11-archive-batch5.tar.gz)、[2026-11-refoundation-roadmap.md](archive/2026-11-refoundation-roadmap.md)、[document-model.md](document-model.md) |
| 想接 agent / 自省 | [2026-11-platform-roadmap.md](archive/2026-11-archive-batch5.tar.gz)（P1，历史参考） | [help-system.md](help-system.md)、[command-layer.md](command-layer.md) |
| 想换主题 / 装包 | [theme.md](theme.md) | [package-system.md](package-system.md)、[extending.md](extending.md) |
| 想改聊天 | [chat.md](chat.md) | [architecture.md](architecture.md) |
| 想接任务 / 开窗口干活 | [roadmap.md](roadmap.md)、[tasks/README.md](tasks/README.md) | [status.md](status.md) §3、[2026-11-platform-roadmap.md](archive/2026-11-archive-batch5.tar.gz) |
| 想改排版 | [typesetting.md](typesetting.md) | [document-model.md](document-model.md) |
| 想改 document / 表格 / 公式 / 光标 | [model-and-interaction.md](model-and-interaction.md) | [tables.md](tables.md)、[math-mode.md](math-mode.md)、[caret.md](caret.md) |
| 想改光标 / 输入交互 | [caret.md](caret.md) | [interaction-state.md](interaction-state.md)、[soft-wrap.md](soft-wrap.md)、[typesetting.md](typesetting.md) |
| 想改焦点模型 / 指针 / 投影 | [focus-model.md](focus-model.md) | [caret.md](caret.md)、[interaction-state.md](interaction-state.md)、[clim-foundation.md](clim-foundation.md) |
| 想查历史 | [history/README.md](history/README.md) | [../CHANGELOG.md](../CHANGELOG.md) |
| 想调试 / 跑检查 | [debugging.md](debugging.md)、[no-gates.md](no-gates.md) | [../dev/README.md](../dev/README.md)、[../dev/checks/README.md](../dev/checks/README.md) |

## 总纲与路线

| 文档 | 内容 | 状态 |
| :--- | :--- | :--- |
| [architecture.md](architecture.md) | 定位（§1.0）、开发模型（§1.4）、分层、核心对象、包与运行时、关键决策 | current |
| [roadmap.md](roadmap.md) | 收敛路线图（2026-12）：A–I 九条线、唯一验收场景、波次与依赖；任务清单在 [tasks/](tasks/README.md)；A–I 已全部收口（D 于 2026-12-08 接受） | completed |
| [2026-11-platform-roadmap.md](archive/2026-11-archive-batch5.tar.gz) | 工作台分层（L0–L3）、P0/P1/P3/P4 阶段与判据；原平台路线，2026-11-07 降级，P3 对外目标取消 | archived（2026-11-27） |
| [2026-11-roadmap.md](archive/2026-11-archive-batch5.tar.gz) | document-first 编辑面骨架、不变量、数据真相与 mode 能力模型 | archived（2026-11-27） |
| [2026-11-engineering-roadmap.md](archive/2026-11-archive-batch5.tar.gz) | 工程健康度 Q2（验证可信 / 失败可见 / 面积机制）；判据、依赖与并发预算 | archived（2026-11-27） |
| [2026-11-editing-roadmap.md](archive/2026-11-archive-batch5.tar.gz) | 编辑面 Q3（Genera 线：`accept` / 块 presentation / displayer / 文档槽 / agent handle） | archived（2026-11-27） |
| [archive/2026-11-RD1-rendering-repaint.md](archive/2026-11-archive-batch5.tar.gz) | 渲染/重画（RD1）：刷新入口/脏区队列、retained scene、滚动/公式刷新、输入调度 | completed（2026-11-30 归档） |
| [archive/2026-11-IMG1-image-drawing.md](archive/2026-11-archive-batch5.tar.gz) | 图片/绘图（IMG1）：统一 `image-object`/provider、SVG/PDF/DSL、LaTeX figure 导出与 assets | completed（2026-11-30 归档） |
| [archive/2026-11-LD1-lisp-native-debug.md](archive/2026-11-archive-batch5.tar.gz) | 调试/打磨（LD1）：`debug-report`、scenario DSL、自省工具、strict 模式、live restart、打磨度量 | completed（2026-11-30 归档） |
| [status.md](status.md) | 能力矩阵、已知缺口、验证结果、工作台视角 | current |

## 工作台地基

| 文档 | 内容 | 状态 |
| :--- | :--- | :--- |
| [debugging.md](debugging.md) | 调试/打磨协议：condition/restart、`debug-report`、scenario DSL、strict、指标 | current |
| [no-gates.md](no-gates.md) | 不设门禁：探针与门禁的分界、验收口径、可逆/可见/半径/删/短批次 | current |
| [command-layer.md](command-layer.md) | 用户命令 / 内部命令 / 公共函数、可见性与迁移 | current |
| [api-stability.md](api-stability.md) | `eikonal.api` 的共享 / 实验 / 内部三层 + 不导出的 `:private`、收缩规则与升级流程 | current |
| [help-system.md](help-system.md) | `C-h` 帮助系统：人类侧自省面；agent 的 platform 查询与它同源（LM1） | current |
| [document-model.md](document-model.md) | document 节点/位置/注解/片段/事务；块是一等节点、`.md`/`.eikon` 同一套模型、格式是 codec（UD1 已落地） | current |
| [document-contract.md](document-contract.md) | 目标 A → D（DS1 G0）：document 是唯一编辑契约，存储也换成节点；写路径、属性权威、后端契约、块内路径位置（UD1 已落地） | current |
| [model-and-interaction.md](model-and-interaction.md) | 模型与交互的统一口径：共享词汇、所有权、跨主题不变量；不是合并文档 | current |
| [focus-model.md](focus-model.md) | 焦点模型：L0–L3（navigable/cursor/binding/projection）+ L4 记录；`eikonal.focus` 协议形态（值 vs 身份、location/geometry/damage/focus-plan、conditions/restarts、with-focus-transition）；C1–C31；GUI 运行时合同（OS/frame 焦点、原子转移、damage 代数/坐标、可见性、事件路由、IME、异步/布局、覆盖层、picker、可观测/视觉 QA） | design（FM1.0 产出；FM1.1+ 实现） |
| [tables.md](tables.md) | 表格：table/row/cell 模型、单元格段落规则、列宽/折行、路径位置与上下导航 | current |
| [math-mode.md](math-mode.md) | 数学模式：公式对象/公式树/结构光标的所有权与进入退出；节点细节指 formula-nodes | current |
| [mode-system.md](mode-system.md) | 模式对象模型、定义形式、组合规则 | current |
| [caret.md](caret.md) | 光标设计入口：caret cell（缝隙 + side）、移动总函数、不变量与验收；位置的规范定义仍指回 document-model | current |
| [interaction-state.md](interaction-state.md) | 焦点/临时窗口与 Esc 分派的单一真相；owner 栈迁移契约（光标模型见 caret.md） | design |
| [rich-text.md](rich-text.md) | decorations / segment / 行内对象框架 | current |
| [theme.md](theme.md) | face 规格、主题文件、叠加/停用与绘制接线 | current |
| [hidpi.md](hidpi.md) | HiDPI 审计与方案：drawable/window ratio、`EIKONAL_HIDPI` opt-in、原生 2x 未完成 | current（T3b 第一切片） |
| [package-system.md](package-system.md) | 归档、版本约束、依赖事务、安装/升级/删除 | current |
| [extending.md](extending.md) | 加语言 / 加对象 / 包清单与运行时、主题、打包 | current |
| [extension-protocol.md](extension-protocol.md) | 插件扩展协议：core 只认协议、插件自注册；行内对象与块 kind 的共同词汇 | current |

## 应用层

| 文档 | 内容 | 状态 |
| :--- | :--- | :--- |
| [typesetting.md](typesetting.md) | 文本排版内核：盒、metrics、查询、增量、分页/块盒、扩展点 | current |
| [chat.md](chat.md) | 聊天模型、窗格、后端、目标/计划/待办入口、按键 | current |
| [dired.md](dired.md) | dired 目录编辑器：数据模型、键位、文件操作与阶段 | current |
| [eikon-mode.md](eikon-mode.md) | `.eikon` 全量文档模式、v1 页头/白名单/占位、嵌入文档；旧 `.eik` 已退役 | current |
| [image.md](image.md) | 图片对象、位图/SVG 后端、缓存/尺寸/插入与 PDF 边界 | design（P0–P5 已落地；IMG1 已归档） |
| [hyperlink-system.md](hyperlink-system.md) | 超链接对象/文本链接、open-link follow、每窗历史、与 cross-reference 的分工 | current（HX1：core 组件，旧 eikonal.link 已删） |
| [soft-wrap.md](soft-wrap.md) | 软换行：断行机会、贪心规则、与行粒度的边界 | design（前两个切片已落地） |
| [autosave.md](autosave.md) | 自动保存与崩溃恢复：范围、快照格式、恢复命令、边界 | current |
| [formula-nodes.md](formula-nodes.md) | K1 公式节点写路径：设计与落地规划 | design（K1a–K1d 已落地，L5 另立） |

## 任务与验证

任务状态与窗口规则见 [tasks/README.md](tasks/README.md)；这里只列入口。
2026-12-07 的验收快照（当时的命令与数字，历史记录）已归档到
[history/2026-12-verification-snapshots.tar.gz](history/2026-12-verification-snapshots.tar.gz)
（包内 `2026-12-07-verification.md`）。

### 当前任务

**当前任务：FM1 焦点模型（收口；2026-12-12 DC1 后重新规划为 FM1.7.0–FM1.7.8，见任务页 §9）。** FM1.0 产出
[focus-model.md](focus-model.md)：L0–L3 模型（navigable/cursor/binding/projection）、
CL 协议形态（deftype/值 vs 身份/conditions/with-focus-transition）、C1–C31、以及
OS/frame 焦点、单事件路由与原子转移、damage 代数/坐标空间、IME、异步/布局、
picker widget、视觉 QA 等 GUI 运行时合同；`caret.md`/`interaction-state.md`/
`focus-state-machine.md`/`model-and-interaction.md` 已按职责边界加链接。FM1.1
已落地 `code/focus/` 的 `eikonal.focus` 纯层系统（类型/条件/cursor 默认方法、
`focus-plan`+journal+`with-focus-transition`、`damage-between`/`cursor-delta`、
离屏 `focus-frame`），套件 199/0，探针 23/0，微基准每键 p95 0.93µs（10MB+4 分窗）。
FM1.2 纯层已落 `picker.lisp`，单选/多选问题框已改成 `:question` modal binding（`question-focus.lisp`，离屏探针 42/0）；自由文本、局部 damage、golden/IME 仍未收；FM1.3 已落分窗点击换焦点、`C-x o`、关闭 active pane 回退与 OS focus-gained/lost 状态与 port focus 还原（离屏探针 23/0、15/0、8/0 多 frame）；FM1.4 把 M-x/补全/isearch 选中项收成 cursor、补全 async 请求收进 async-session 并给 M-x/isearch 加 modal binding（探针 11/0、10/0、11/0、12/0）；FM1.6 纯层统一性矩阵 33/0（含 modal pop 修），OS/frame 焦点与失焦行为未做。
2026-12-12 DC1 落地后 FM1 重新规划：原 FM1.2–FM1.6 不再按编号续做，剩余收进
FM1.7.0–FM1.7.8（GUI 运动去重、caret 直写迁移、对象命中/preview、record role/
IME/局部 damage、读循环统一、OS DPI/WM + 入库的 L3 harness、ASK-PANE 自绘表单），
完成判据与顺序见
[2026-12-12-FM1-focus-pointer-model.md](tasks/2026-12-12-FM1-focus-pointer-model.md) §9。
ASK-PANE 的自绘表单已从 FM1.7.7 拆出为
[FM3](tasks/2026-12-12-FM3-ask-pane-form.md)（design，未开工）；FM1 收口不依赖它。
FM2 全局焦点管理器已完成（带偏差，2026-12-12）：`code/focus/manager.lisp`
落 context registry + modal LIFO + 有界 history，GUI 接 pane 切换与
question/I-search/M-x/ASK-PANE 的 enter/leave，document 实现
character/word/line/paragraph navigable；套件 414/0，7 个新探针全绿。偏差
（manager 仍 per-frame、restore-target 保留、真实表格/数学适配器与 S5 清理
未做、活窗 L3 未跑）见
DC1 document cursor 纯层运动基底已完成（2026-12-12）：`document-motion.lisp` 把
position/单位/边界收成一个引擎，`edit:move`、`apply-from-cursor`、`map-items`、
`items`、`region`、`delete`、`mark-object` 与 `eikonal.focus` 的 document navigable
都只是适配器；units 546/0、parity 313/0、fuzz 1000 步 0 失败、`make test` 383/0。
偏差（line 列保留 vs focus 行首、paragraph forward 口径、tree line 与 GUI 去重未做）
见 [2026-12-12-DC1-document-cursor-pure-motion.md](tasks/2026-12-12-DC1-document-cursor-pure-motion.md) §7.3。见
[2026-12-12-FM1-focus-pointer-model.md](tasks/2026-12-12-FM1-focus-pointer-model.md)。
EM1（带偏差）、EM2（带偏差）、EM3（负结果）均已完成；新工作先按
[tasks/README.md](tasks/README.md) §0 建任务文件。 EM1 与
EM3 均已完成（带偏差）。EM3 最终在隔离 clone 上用 S6+S7 修好并提交（109 calls / 104 steps /
142.6k tokens），但仍比 DSH 同 fixture 贵（77 / 62 / 106.2k），负结果见
[2026-12-11-EM3-live-first-repair.md](tasks/2026-12-11-EM3-live-first-repair.md) §5。
EM2 占位见
[2026-12-11-EM2-product-standard-mode.md](tasks/2026-12-11-EM2-product-standard-mode.md)。
EM1 的模式 prompt/预算见
[2026-12-11-EM1-own-standard-mode.md](tasks/2026-12-11-EM1-own-standard-mode.md)；
EM2 占位见
[2026-12-11-EM2-product-standard-mode.md](tasks/2026-12-11-EM2-product-standard-mode.md)，
不先于 EM1 开工。CG3（CLIM 单一显示真相：
[2026-12-CG3-clim-single-truth.md](tasks/2026-12-CG3-clim-single-truth.md)）已完成
（带偏差，2026-12-10），见文件 §9；CG2 已随
[batch6](archive/2026-12-archive-batch6.tar.gz) 归档，CG1/EX5 随
[batch5](archive/2026-12-archive-batch5.tar.gz) 归档。任务状态、证据与归档入口只在
[tasks/README.md](tasks/README.md) 与 [archive/README.md](archive/README.md) 维护；
本页不复制已完成窗口的细节，避免两处漂移。

### 最近任务（均已归档）

2026-11～12 的窗口与批次全部完成并归档；每份的目标、证据、边界与现行替代见
[archive/README.md](archive/README.md)。本页不再抄写最近任务表——那是 archive 索引
的重复副本，容易漂移。

## 仓库级

| 文档 | 内容 | 状态 |
| :--- | :--- | :--- |
| [restore-drill.md](restore-drill.md) | 干净机器恢复演练：依赖、构建、检查与卡点 | current |
| [../CHANGELOG.md](../CHANGELOG.md) | 里程碑与用户可见变化 | current |
| [../COMPATIBILITY.md](../COMPATIBILITY.md) | 三仓版本与验证 scope | current |
| [clim-fork.md](clim-fork.md) | CLIM fork 锁点、本地 patch、最小冒烟与 freeze 决定 | current |
| [focus-state-machine.md](focus-state-machine.md) | D5 焦点/可见性写点审计与收口顺序 | audit |
| [runbook.md](runbook.md) | 从零重建：依赖、构建、启动、验证、恢复、故障（H5） | current |
| [permissions.md](permissions.md) | B7/H4 授权分权表（eval/源码写/shell/包安装） | current |

B5 supervisor 审计（打包）、E4 系统合并审计与 H2–H4 决策记录已移入
[archive/](archive/README.md)：前者在
[2026-12-archive-batch2.tar.gz](archive/2026-12-archive-batch2.tar.gz)，后两者在
[2026-12-archive-decisions.tar.gz](archive/2026-12-archive-decisions.tar.gz)。

## 归档与历史

| 位置 | 内容 | 状态 |
| :--- | :--- | :--- |
| [archive/README.md](archive/README.md) | 已完成计划的索引；旧计划文档打包在 [2026-11-archive-docs.tar.gz](archive/2026-11-archive-docs.tar.gz)，迁移任务另有独立包 | archive |
| [history/README.md](history/README.md) | 逐日进度/验证日志与更早材料的索引；2026-11 验证/收口记录在 [history/2026-11-verification-log.md](history/2026-12-history-frozen.tar.gz) 与 [history/2026-11-completed-work.md](history/2026-12-history-frozen.tar.gz)，更早打包在 [2026-11-history-logs.tar.gz](history/2026-11-history-logs.tar.gz) | archive |
| [reference/README.md](reference/README.md) | 增量解析论文等只读参考；源码打包在 [2026-11-reference-materials.tar.gz](reference/2026-11-reference-materials.tar.gz) | archive |
| [releases/README.md](releases/README.md) | 0.8.0 / 0.4.1 / 0.4.0 / 0.3.1 / 0.3.0 发布说明索引；0.1.0–0.4.1 打包在 [2026-11-archive-releases-0.1-0.2.tar.gz](archive/2026-11-archive-releases-0.1-0.2.tar.gz) 与 [2026-11-archive-releases-0.3-0.4.tar.gz](archive/2026-11-archive-releases-0.3-0.4.tar.gz) | archive |

## 约定

- **状态头**：每篇 `current` / `design` / `reframed` 文档头必须有
  `状态：…；最后核对：YYYY-MM-DD`；新文档必须进本索引。
- **单一事实源**：能力/缺口/检查数只在 [status.md](status.md)；变更只在
  [../CHANGELOG.md](../CHANGELOG.md)；教程只在 [extending.md](extending.md)。
  其他文档不复制「143/143」「N 项检查」这类易变数字，写「以 `make test` 输出为准」。
- **归档只读**：`archive/`、`history/`、`releases/`、`tasks/` 的每份 `.md` 必须进各自
  `README.md`；主索引只给入口。归档文档不改写，事实修正写回当前文档。
- **人工核对**：状态头、索引覆盖、链接、退役术语、API/包/审计计数都要手工维护；
  2026-12-07 起连 `make docs` 也已删除。新增或改名文档时按本页规则补索引。
- **历史快照进 history**：一次性的验收快照、逐日验证长段、已完成任务表不在
  `documentation/` 根留正文；压进 `history/*.tar.gz` 并在 `history/README.md` 记一行。
  当前文档只保留结论与入口，避免「最近更新」长段年久失修。
- **不复制归档索引**：任务的「当时是什么 / 为什么归档 / 现行替代」只在
  `archive/README.md` 维护；本页与 `tasks/README.md` 只给入口。
- **探针名是历史记录**：文档里的 `check-*.lisp` 可能是当时的探针，现已退役；
  现行名单以 `dev/probes/` 的实际文件与 `run-all.sh` 为准，不在文档里维护第二份清单。
