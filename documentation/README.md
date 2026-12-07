# eikonal 文档索引

> 2026-12-07（大规模归档 batch3：A/K/L/N/O/Q/R/S/T/U 十份已完成任务压缩进 archive，`tasks/` 只剩 D/V；同日登记 V 线：三方评审落地，V0–V5）。2026-12-06（光标移动 path/kernel 收口；状态页补“光标移动一致性”一行）。2026-12-04（收敛线 B/C/E/F/G/H/I 与 B5 审计归档为 batch2；E4/H2–H4 决定记录与三份冻结历史压缩为两包；tasks/ 剩 A（completed）/D（human-acceptance）与 K/L/N/O（completed））。2026-12-03（路线图任务拆到 tasks/；2026-11 剩余归档打包成 batch5、2026-12 归档打包成 batch，索引收口）。2026-12-01（PJ1 项目索引归档；LD1 调试/打磨归档；2026-11-30 的 LR2–LR18 / BF1 / CR1 / GF1 / GT1 / RD1 / IMG1 收口与归档；旧归档 batch3 打包、0.3–0.4.1 发布说明移入 archive）。**先看定位，再看状态，最后按角色选文档。**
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
| [roadmap.md](roadmap.md) | 收敛路线图（2026-12）：A–I 九条线、唯一验收场景、波次与依赖；任务清单在 [tasks/](tasks/README.md)；**当前路线图** | design |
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

### 当前任务

当前没有开工的窗口。A/K/L/N/O/Q/R/S/T/U 已完成并归档（2026-12-07，
[2026-12-archive-batch3.tar.gz](archive/2026-12-archive-batch3.tar.gz)）；归档后
`tasks/` 里有二十一条：D（human-acceptance）、V（completed，V0–V5）、TM1（completed，
界面设置协议）、DO1（completed，文档卡片/表格/代码框）、RH1（completed，
RH1.0–RH1.4）、RH2（design，harness 的 Lisp 原生加固，未开工）、CM1（completed，
CM1.1–CM1.6）、KN1（completed，K0–K4）、
PF1（completed，`.eikon` 页格式）、GM1（design，未开工）、DP1（design，未开工）、
TX1（design，未开工）、DT1（design，未开工）、ER2（design，未开工）、
TR1（design，未开工）、CK1（completed，检查器清理）、PK1（design，打包与发布）、
PS1（design，持久化与冒烟）、IN1（design，派生缓存）、GP1（design，GUI 包切分）。
分别见
[tasks/D-editor-correctness.md](tasks/D-editor-correctness.md)、
[tasks/V-review-followup.md](tasks/V-review-followup.md)、
[tasks/TM1-theme-settings.md](tasks/TM1-theme-settings.md)、
[tasks/DO1-document-cards.md](tasks/DO1-document-cards.md)、
[tasks/RH1-harness-replan.md](tasks/RH1-harness-replan.md)、
[tasks/RH2-lisp-native.md](tasks/RH2-lisp-native.md)、
[tasks/CM1-caret-motion.md](tasks/CM1-caret-motion.md)、
[tasks/KN1-gesture-names.md](tasks/KN1-gesture-names.md)、
[tasks/PF1-page-preamble.md](tasks/PF1-page-preamble.md)、
[tasks/GM1-gui-modernization.md](tasks/GM1-gui-modernization.md)、
[tasks/DP1-document-path-edit.md](tasks/DP1-document-path-edit.md)、
[tasks/TX1-transaction-context.md](tasks/TX1-transaction-context.md)、
[tasks/DT1-document-property-tests.md](tasks/DT1-document-property-tests.md)、
[tasks/ER2-error-restarts.md](tasks/ER2-error-restarts.md)、
[tasks/TR1-workbench-traces.md](tasks/TR1-workbench-traces.md)、
[tasks/RF1-regression-fixes.md](tasks/RF1-regression-fixes.md)、
[tasks/CK1-checker-cleanup.md](tasks/CK1-checker-cleanup.md)、
[tasks/PK1-packaging-release.md](tasks/PK1-packaging-release.md)、
[tasks/PS1-persistence-smoke.md](tasks/PS1-persistence-smoke.md)、
[tasks/IN1-derived-caches.md](tasks/IN1-derived-caches.md)、
[tasks/GP1-gui-packages.md](tasks/GP1-gui-packages.md)。B/C/E/F/G/H/I 已在
2026-12-04 归档（[batch2](archive/2026-12-archive-batch2.tar.gz)），路线图本身见
[roadmap.md](roadmap.md)。V 是 2026-12-07 新登记的三方评审落地线，建议先开 V0；
V 不设门禁（[no-gates.md](no-gates.md) 不变）。RH1 主仓是
[`eikonal.harness/`](../../eikonal.harness/)，eikonal 侧只动 `code/chat/harness/`
的 API 迁移，建议先开 RH1.0（冻结与评测骨架）。RH2 是 RH1 的后续：把已有的
condition/restart 接到 `run-turn`、用 `define-scenario` 替代 prompt 评测、用
image/ASDF/内省生成数字与 API 表，并收窄 API、隔离套件；不为 Lisp 而 Lisp，
不新增门禁，建议先开 RH2.0（定标）。DP1/TX1/DT1/ER2/TR1 是 2026-12-07 Lisp 视角
复审转出的五条结构/测试线（均 design、未开工）：DP1 先做 DP1.0 复核 D3 的根路径
边界，TX1/DT1 可并行，ER2/TR1 独立；建议顺序见
[tasks/README.md](tasks/README.md) §1。同日还有 RF1（日终复核转出的修复线，P0）：
先修扁平表、`C-S-M`/clim、V0 `document-p` 与跨仓套件，再收口孤儿测试、
`usage-report` 解析与 manifest/pin 元数据；不重做设计，结构性结论仍归 DP1/RH2。
KN1 的 K0（数字键字符 + `S-` 前缀 +
修饰键序）已落地未提交，K1 起才动结构，且跨 `eikonal.clim` 仓，提交与 pin 见该文 §4。
SF1/SP1/IM2/AE1 已完成并归档（2026-12-01）：

- [SF1 · 源码 form 的定位/查询/整块替换](archive/2026-12-archive-batch.tar.gz)：
  `lisp-source-outline` / `lisp-source-form` / `lisp-source-replace-form`。
- [SP1 · session 持久化 + 显式重放](archive/2026-12-archive-batch.tar.gz)：
  package/transcript 快照与 `lisp-session-replay`。
- [IM2 · image 可复现实验](archive/2026-12-archive-batch.tar.gz)：`lisp-checkpoint`
  重建配方 + child `:replay-session`。
- [AE1 · agent 工具面评测](archive/2026-12-archive-batch.tar.gz)：tool-level
  suite（`make agent-eval`，不进 `make test`）；model-level 未做。

[AS1 · agent session + transcript](archive/2026-12-archive-batch.tar.gz) 已完成并归档
（2026-12-01）：`lisp-eval` / `eval-batch` 按对话持久 package，`lisp-session` /
`lisp-transcript` 只读，`lisp-session-reset` 清 package/history（不是 image 回滚）；
不做完整 REPL，也不起第二个进程。结果见归档文 §7。

AT1（array/table）已完成并归档，见 [archive/2026-12-AT1-array-and-table.md](archive/2026-12-archive-batch.tar.gz)
——数学阵列补齐到 LaTeX `array` 水平（规则线/间距/单元格样式/跨度/行列命令），
文档表格收口 `:aligns` 并按列对齐导出 `tabular`。

SM1（`eikonal.smex` 并入 core）已完成并归档（2026-12-01），见
[archive/2026-12-SM1-smex-merge.md](archive/2026-12-archive-batch.tar.gz)：
M-x 增强选择器随 `eikonal.editor` 默认加载，不再是对等可安装包；包索引八→七。

MG1（`eikonal.image` 并入 `eikonal.eikon`）已完成并归档（2026-12-03），见
[archive/2026-12-MG1-image-merge.md](archive/2026-12-archive-batch.tar.gz)：
系统名与 Lisp 包名保留，图片子系统随 `eikon` 包分发，命令与 teardown 归 `eikon`；
包索引七→六。

[PJ1 · eikonal.project](archive/2026-12-archive-batch.tar.gz) 已完成并归档
（2026-12-01，ASDF 项目索引与文件元数据查询；入口见
[help-system.md §11](help-system.md)）。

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
