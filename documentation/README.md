# eikonal 文档索引

> 2026-12-08（IS1 image 自开发闭环：IS1.0–1.5 落地，IS1.6 headless 探针 43/0；真实窗口回合待 SDL wakeup 修复。NL1 原生文献库 design 登记，未开工。D 窗口项由作者接受；GP1/IN1/RH2/DP1/TX1/DT1/ER2/TR1/RF1/CK1/PK1/PS1/PF2 等已完成）。2026-12-07（大规模归档 batch3：A/K/L/N/O/Q/R/S/T/U 十份已完成任务压缩进 archive，`tasks/` 只剩 D/V；同日登记 V 线：三方评审落地，V0–V5）。2026-12-06（光标移动 path/kernel 收口；状态页补“光标移动一致性”一行）。2026-12-04（收敛线 B/C/E/F/G/H/I 与 B5 审计归档为 batch2；E4/H2–H4 决定记录与三份冻结历史压缩为两包；tasks/ 剩 A（completed）/D（human-acceptance）与 K/L/N/O（completed））。2026-12-03（路线图任务拆到 tasks/；2026-11 剩余归档打包成 batch5、2026-12 归档打包成 batch，索引收口）。2026-12-01（PJ1 项目索引归档；LD1 调试/打磨归档；2026-11-30 的 LR2–LR18 / BF1 / CR1 / GF1 / GT1 / RD1 / IMG1 收口与归档；旧归档 batch3 打包、0.3–0.4.1 发布说明移入 archive）。**先看定位，再看状态，最后按角色选文档。**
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
| [mode-system.md](mode-system.md) | 模式对象模型、定义形式、组合规则 | current |
| [interaction-state.md](interaction-state.md) | 焦点/光标/临时窗口的单一真相与 Esc 分派；owner 栈迁移契约 | design |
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
2026-12-07 的验收快照（当时的命令与数字，历史记录）见
[verification-2026-12-07.md](verification-2026-12-07.md)。

### 当前任务

**IS1**（image 自开发闭环）、**NL1**（原生文献库）、**TF1**（字体接进主题）、
**SM2**（M-x 选择器延迟）、**GP2**（BASE 包导出壳清理）与 **CM2**（光标模型续）
均已完成并随 batch4 归档；**CG1**（CLIM 根基回归）与 **EX5**（`eikonal.export`
收进 core）已于 2026-12-09 完成并随 batch5 归档；**CG2**（CG1 补完）同日
完成并随 batch6 归档。**当前没有活跃任务**，开新窗按
[tasks/README.md](tasks/README.md) §0。

**GP2（BASE 包导出壳清理，completed）**：`EIKONAL.EDITOR.BASE` 曾在 GP1.1 拆包后
仍导出 123 个三态全无的名字，`eikonal.editor.api` 一度把 `EVAL-FORM` /
`EVAL-RESULT-*` 当已绑定导入。2026-12-08 清理完成：删 103 个空壳、保留 26 个
设计符，BASE missing 123 → 0；新增 `dev/probes/check-package-bindings.lisp`
（严格模式 0 missing）；`make test` 383/0、`make smoke` 22/0。任务文件已随
batch4 归档（包内 `2026-12-GP2-package-export-cleanup.md`）。

**CM2（光标模型续，completed）**：surface 上下文的 buffer point 直写已收进
`SESSION-SET-CARET` / `GOTO-BUFFER-LINE-COLUMN`（`check-caret-point` 严格模式
surface 直写 0，运行时 16/16）；公式里 C-k 清当前格（保留槽）、C-↑/C-↓ 先退出
公式再走文档段落，新增 `INLINE-OBJECT-KILL` / `-PARAGRAPH`（模型 24/0、真实
`.eikon` surface 33/0）。任务文件已随 batch4 归档（包内
`2026-12-CM2-caret-model-continuation.md`）。

**CG1（CLIM 根基回归，完成/带偏差）**：不追上游、CLIM 是 GUI 根基；主轴是“每个关注点
一个可写真相、缓存只做只读派生”（显示=record、交互=presentation、
焦点=input context、几何=layout protocol、光标=view-state-caret）。2026-12-09
CG1.0–1.7 全部结项：迷你缓冲走 `accept`、对话框走 `accepting-values`/
`menu-choose`/`notify`、document/chat 走 output record、点击走 presentation
translator、布局/滚动条/任务按钮用 layout protocol/gadget，`esclados` 收编为
`eikonal.clim.esa`。CG1 当时的缺口（拖拽 translator、surface 上的 CLIM
`accept`、焦点 input context、`presentation-accept`、`%place-windows`）在 CG2
里补了前三项并删掉 `presentation-accept`；拖拽 translator 与 `%place-windows`
仍保留。详情见 [batch5](archive/2026-12-archive-batch5.tar.gz) /
[batch6](archive/2026-12-archive-batch6.tar.gz)，读者摘要见
[clim-foundation.md](clim-foundation.md)。

**EX5（输出层归一，完成）**：`eikonal.export` 按 core 内部输出层落在
`code/export/`，保留四个系统名与懒加载、API 不变，不注册第七个包；旧同级
checkout 已打 tag/bundle 并退役。任务文件随 batch5 归档。

**CG2（CG1 补完，完成/带偏差）**：CG1 归档时留下的四处偏差。CG2.1 完成
（surface CLIM `accept`、C-g 取消/焦点锁、M-x 节点参数、删自研
`presentation-accept.lisp`，`check-surface-accept` 10/0）；CG2.2 把聊天刷新改走
记录重画（追加 ~150ms → ~91–101ms），消息级跨帧 cache 因 record 只占 11ms 而未做；
CG2.3 实测 735KB 文档后保留 scene 分支（record 滚动 p95 122ms vs scene 14ms）；
CG2.4 权限盾牌成为 presentation，`%place-windows` 保留为 manual-rack adapter。
任务文件随 batch6 归档。

其余任务（D/V/TM1/DO1/RH1/RH2/CM1/KN1/PF1/PF2/GM1/DP1/TX1/DT1/ER2/TR1/RF1/
CK1/PK1/PS1/IN1/GP1/GP2/CM2/CG1/EX5/IS1/NL1/TF1/SM2 与已归档的 A–I 等）均已完成；D 的窗口项由作者 2026-12-08
接受关闭。逐条状态、证据与归档入口只维护在
[tasks/README.md](tasks/README.md) 与 [archive/README.md](archive/README.md)，
这里不再抄写。路线图（A–I）已全部收口，见 [roadmap.md](roadmap.md)。

### 最近任务（均已归档）

2026-11-28～12-01 的批次全部完成并归档；每份的目标、证据、
边界与现行替代见 [archive/README.md](archive/README.md) 的对应小节，这里只留一行。

| 归档日 | 窗口 | 一句话 |
| :--- | :--- | :--- |
| 2026-12-01 | [PJ1](archive/2026-12-archive-batch.tar.gz) | `eikonal.project` 项目索引查询面：ASDF 图 + 文件元数据、反向依赖、check、快照与 agent/人工入口 |
| 2026-11-30 | LR2–LR18、BF1、CR1、GF1、GT1、RD1、IMG1、LD1 | 核心/后端/API/布局/存储/绘制/lisp-mode 收口；代码审计四 bug、光标局部重画、数学字形回退；GT1 拆门禁，验证下沉到 `make test` |
| 2026-11-28 | AQ1、EX2、EX3、EX4 | 审批选择框；pane SVG 导出/对齐；LaTeX 导出可编译 |
| 2026-11-27 | XR1（含审查修复）、HX1、CD1、EX1 | 引用/编号、hyperlink 并入 core、CLIM 设备能力、导出层 |
| 2026-11-26 | CB1、BK1、EL1、LR1、MC2 | citation 对象、eikon style、`.eikon` 大文档、Lisp 还债队列、数学格 |
| 2026-11-25 | MC1、MI3、GB1、G6 | 数学构造器、typed-run 输入层、GUI 拆分、Markdown profile |
| 2026-11-24 | EF1、ER1、TD1、DI1、PB1、CP3、MI2、MR1 | `.eikon` v1、错误恢复、小账、不变量、包边界、公式 presentation、增量输入、数学审查 |
| 2026-11-23 | CP1、CP2、CP2b、MI1 | presentation 脊柱、结构化文本、折叠、数学输入 |
| 2026-11-22 | GC1、UD2 | GUI/公式批次收口、buffer/tree 对偶 |
| 2026-11-21 | DL1 | 开发环路（活窗口 eval/截图/事件环/失败现场） |
| 2026-11-14 | EP1、RP1、LM1、GS1、ST1、LV1 | eval 协议/闭环、Lisp 模式、门禁与启动速度、live 会话 |
| 更早 | UD1、WB1、DS1、CL1、W1–W4、LP1 等 | 打包在 batch2/docs 包内 |

- 当前没有 in-progress 任务；[LD1 Lisp 原生调试/打磨](archive/2026-11-archive-batch5.tar.gz)
  已完成并归档（debug-report、scenario DSL、live restart、metrics）。
  [IMG1 图片/绘图](archive/2026-11-archive-batch5.tar.gz)
  已完成并归档（provider facade、SVG/PDF/DSL、LaTeX assets）。
  [RD1 渲染/重画](archive/2026-11-archive-batch5.tar.gz) 已完成并归档
  （scene 唯一绘制路径、整帧 p95 12ms）。
- 2026-11-30 的 GT1 结果（拆门禁、4 条检查、`make test` 数字）见
  [archive/2026-11-GT1-gate-teardown.md](archive/2026-11-archive-batch5.tar.gz)。
- 2026-11-28 批的审计数（AQ1 13/13、EX2/EX3 31/31、EX4 24/24）在 archive 对应小节。

### 已归档（只读引用）

完整索引与「当时是什么 / 归档原因 / 现行替代」在 [archive/README.md](archive/README.md)：
2026-11 的 LM1、MI1、UD1、refoundation 与 decisions 仍可读（被现行文档、AGENTS 或
代码注释直接引用）；2026-10 的 document-migration 也保留为可读摘要（另有独立包）；
其余 33 份 2026-11 归档（AQ1/BK1/CB1/CD1/CP1/CP2/CP2b/CR1/
EF1/EL1/EX1/EX3/EX4/G6/GT1/HX1/IMG1/LD1/LR1/MC1/MC2/MI2/MI3/MR1/RD1/UD2/WB1/
XR1/XR1-review 与四份已清空路线图）在 `archive/2026-11-archive-batch5.tar.gz`；
2026-12 的 AE1/AS1/AT1/IM2/MG1/PJ1/SF1/SM1/SP1 在
`archive/2026-12-archive-batch.tar.gz`；2026-12-04 归档的
B/C/E/F/G/H/I 与 B5 审计在 `archive/2026-12-archive-batch2.tar.gz`，
E4 系统合并审计与 H2–H4 决策记录在
`archive/2026-12-archive-decisions.tar.gz`。更早的 EP1/RP1/GS1/ST1/LV1、Q1 与
DI1/TD1/ER1/GB1/PB1 在 `archive/2026-11-archive-batch3.tar.gz`，
LR2–LR18/BF1/GF1/CP3/DL1/EX2/GC1 在 `archive/2026-11-archive-batch4.tar.gz`，
0.1.0–0.4.1 发布说明在 `archive/2026-11-archive-releases-0.1-0.2.tar.gz` 与
`archive/2026-11-archive-releases-0.3-0.4.tar.gz`；更早的 CL1/DS1、W1–W4、LP1、CH1
等 18 份在 `archive/2026-11-archive-batch2.tar.gz`，5 份代码审查报告在
`archive/2026-11-archive-reviews.tar.gz`。所有索引都在 archive/README.md。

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
