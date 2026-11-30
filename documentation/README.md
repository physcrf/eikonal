# eikonal 文档索引

> 2026-11-30（LR2–LR18 / BF1 收口；状态/索引/任务表对齐）。**先看定位，再看状态，最后按角色选文档。**
> 定位：eikonal 是**个人工作室**：作者 = 唯一用户 = 唯一维护者，不是对外平台
> （[architecture.md §1.0](architecture.md) / §1.4）。历史阶段参考
> [2026-11-platform-roadmap.md](archive/2026-11-platform-roadmap.md)（2026-11-07 降级为个人排序）。
> 状态、缺口、验证结果只在 [status.md](status.md) 维护；变更摘要只在
> [../CHANGELOG.md](../CHANGELOG.md) 维护。
> 
> 统一模型口径（已落地，UD1 Stage 0–5）：`.md` / `.eikon` 是同一套 document 模型的
> mode/codec，块是一等节点、格式只是序列化。G6（2026-11-25）起 `.md` 分 source /
> document 两模式：非规范默认 source（文本即真相），canonical 走树文档、规范写回。
> 见 [document-model.md §1.1](document-model.md)、[roadmap.md §3.0](archive/2026-11-roadmap.md)、
> [UD1](archive/2026-11-UD1-unified-document.md)、[G6](archive/2026-11-G6-format-profile.md)。
> 
> 主索引只列**当前有效**的文档；完成或过时的计划统一在
> [archive/](archive/README.md)，更早的历史材料在 [history/](history/README.md)。
> 
> **事实来源**：2026-11-23 起不再用 `check-doc-facts` 把计数/版本手抄进文档并对账；
> 易变事实（工具数 / API / 审计数 / 导出）以源码与本地 `dev/gate-report*.sexp` 为准。
> 文档的「最后核对」是这一页的编辑日；「最近一次 full」只在状态页保留一行，且不再
> 和 full 报告日期绑死。手动跑 `make docs` 只检查链接与退役术语。易变的运行计数
> （连续绿天数、单次审计 checks）不写死，写“以脚本输出为准”。
> 0.2.0 与 0.3.x 的已完计划（T8、0.2.0 规划、迁移后缺口队列、LF1/ED1/EC1）统一在归档。

## 我该读哪篇

| 你是 | 先读 | 再读 |
| :--- | :--- | :--- |
| 用户 / 想跑起来 | [trial.md](trial.md) | [../README.md](../README.md)、[status.md](status.md) |
| 想写模式或包 | [extending.md](extending.md) | [mode-system.md](mode-system.md)、[package-system.md](package-system.md)、[package-index.md](package-index.md) |
| 想改工作台核心 | [architecture.md](architecture.md) | [2026-11-platform-roadmap.md](archive/2026-11-platform-roadmap.md)、[2026-11-roadmap.md](archive/2026-11-roadmap.md)、[2026-11-engineering-roadmap.md](archive/2026-11-engineering-roadmap.md)、[2026-11-editing-roadmap.md](archive/2026-11-editing-roadmap.md)、[2026-11-refoundation-roadmap.md](archive/2026-11-refoundation-roadmap.md)、[document-model.md](document-model.md) |
| 想接 agent / 自省 | [2026-11-platform-roadmap.md](archive/2026-11-platform-roadmap.md)（P1，历史参考） | [help-system.md](help-system.md)、[command-layer.md](command-layer.md) |
| 想换主题 / 装包 | [theme.md](theme.md) | [package-system.md](package-system.md)、[extending.md](extending.md) |
| 想改聊天 | [chat.md](chat.md) | [architecture.md](architecture.md) |
| 想接任务 / 开窗口干活 | [tasks/README.md](tasks/README.md) | [status.md](status.md) §3、[2026-11-platform-roadmap.md](archive/2026-11-platform-roadmap.md) |
| 想改排版 | [typesetting.md](typesetting.md) | [document-model.md](document-model.md) |
| 想查历史 | [history/README.md](history/README.md) | [../CHANGELOG.md](../CHANGELOG.md) |
| 想调试 / 跑审计 | [../dev/README.md](../dev/README.md) | [../dev/audits/README.md](../dev/audits/README.md) |

## 总纲与路线

| 文档 | 内容 | 状态 |
| :--- | :--- | :--- |
| [architecture.md](architecture.md) | 定位（§1.0）、开发模型（§1.4）、分层、核心对象、包与运行时、关键决策 | current |
| [2026-11-platform-roadmap.md](archive/2026-11-platform-roadmap.md) | 工作台分层（L0–L3）、P0/P1/P3/P4 阶段与判据；原平台路线，2026-11-07 降级，P3 对外目标取消 | archived（2026-11-27） |
| [2026-11-roadmap.md](archive/2026-11-roadmap.md) | document-first 编辑面骨架、不变量、数据真相与 mode 能力模型 | archived（2026-11-27） |
| [2026-11-engineering-roadmap.md](archive/2026-11-engineering-roadmap.md) | 工程健康度 Q2（验证可信 / 失败可见 / 面积机制）；判据、依赖与并发预算 | archived（2026-11-27） |
| [2026-11-editing-roadmap.md](archive/2026-11-editing-roadmap.md) | 编辑面 Q3（Genera 线：`accept` / 块 presentation / displayer / 文档槽 / agent handle） | archived（2026-11-27） |
| [rendering-roadmap.md](rendering-roadmap.md) | 渲染/重画后续（RD1）：output record/presentation 平移、滚动 blit、公式键入增量重排 | design（未开工） |
| [status.md](status.md) | 能力矩阵、已知缺口、验证结果、工作台视角 | current |

## 工作台地基

| 文档 | 内容 | 状态 |
| :--- | :--- | :--- |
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
| [image.md](image.md) | 图片对象、位图/SVG 后端、缓存/尺寸/插入与 PDF 边界 | design（P0–P5 已落地，PDF 边界仍设计） |
| [hyperlink-system.md](hyperlink-system.md) | 超链接对象/文本链接、open-link follow、每窗历史、与 cross-reference 的分工 | current（HX1：core 组件，旧 eikonal.link 已删） |
| [soft-wrap.md](soft-wrap.md) | 软换行：断行机会、贪心规则、与行粒度的边界 | design（前两个切片已落地） |
| [autosave.md](autosave.md) | 自动保存与崩溃恢复：范围、快照格式、恢复命令、边界 | current |
| [formula-nodes.md](formula-nodes.md) | K1 公式节点写路径：设计与落地规划 | design（K1a–K1d 已落地，L5 另立） |

## 任务与验证

任务状态与窗口规则见 [tasks/README.md](tasks/README.md)；这里只列入口。

### 最近任务与计划（2026-11-29/30）

当前没有 in-progress 窗口；**CR1 已完成（2026-11-30；CR1.1/1.6 接受现状）**，
**GF1 已完成（2026-11-30）**。CR1.1/1.6 的后续规划见
[rendering-roadmap.md](rendering-roadmap.md)（RD1，design，未开工）。

- **GF1 数学字形回退**（[tasks/2026-11-GF1-math-glyph-fallback.md](tasks/2026-11-GF1-math-glyph-fallback.md)）：
  completed（2026-11-30）。`\uparrow`/`\downarrow`（cmsy 34/35）不再显示成 `#`；
  `SYMBOL-SLOT-GLYPH-UNICODE` 补查 `*EXTRA-SYMBOLS*`，`CM-GLYPH-CODE` 对
  family 1/2/3 查不到时返回 NIL，GUI/SVG 画缺字盒并只 warn 一次。审计
  `check-math-glyph-fallback` 43/43；截图见任务文件。

- **CR1 光标/选区重画**（[tasks/2026-11-CR1-caret-repaint-followup.md](tasks/2026-11-CR1-caret-repaint-followup.md)）：
  completed（2026-11-30）。普通方向键 2–8ms、公式 2–6ms、选区 9–12ms、拖选
  3–12ms；CR1.2 回归探针、CR1.3 路径索引、CR1.4 选区按 y 带剪枝、CR1.5 刷新
  分解、CR1.7 拖选差量重画已落地。CR1.1 滚动 blit / CR1.6 公式键入经用户决定
  接受现状，后续规划见 [rendering-roadmap.md](rendering-roadmap.md)（RD1）。

- **BF1 代码审计修复**（[tasks/2026-11-BF1-code-audit-fixes.md](tasks/2026-11-BF1-code-audit-fixes.md)）：
  completed（2026-11-30）。修掉缩进删正文、块注释/字符字面量括号、空块路径、
  swap-node 行索引四个复现 bug。

- **LR18 frame-layout 模型**（[tasks/2026-11-LR18-frame-layout-model.md](tasks/2026-11-LR18-frame-layout-model.md)）：
  completed（2026-11-30）。宽度/可见性收进纯 `frame-layout`，`relayout-frame`
  算一次，sync/place 消费；两阶段函数保留。

- **LR17 缩进 M-x 入口**（[tasks/2026-11-LR17-indent-command.md](tasks/2026-11-LR17-indent-command.md)）：
  completed（2026-11-30）。`lisp-indent-line` 用户命令接到 `MODE-INDENT-LINE`；
  TAB 绑定未做。

- **LR16 其余重排调用点**（[tasks/2026-11-LR16-relayout-call-sites.md](tasks/2026-11-LR16-relayout-call-sites.md)）：
  completed（2026-11-30）。`resize-chat-column`、`dired-info-relayout` 也走
  `relayout-frame`；`windows-events` 的便宜 resize 路径保留。

- **LR15 lisp-mode 缩进第一片**（[tasks/2026-11-LR15-lisp-indent.md](tasks/2026-11-LR15-lisp-indent.md)）：
  completed（2026-11-30）。`mode-indent-line` 有实现：括号栈 + DEF* 身体 +2；
  尚未接 TAB/RET。

- **LR14 单一重排入口**（[tasks/2026-11-LR14-relayout-entry.md](tasks/2026-11-LR14-relayout-entry.md)）：
  completed（2026-11-30）。可见性切换统一走 `relayout-frame`；内部三套布局未合并。

- **LR13 聊天列宽单一来源**（[tasks/2026-11-LR13-chat-width-truth.md](tasks/2026-11-LR13-chat-width-truth.md)）：
  completed（2026-11-30）。删掉 `*chat-column-width*` 全局副本，frame 槽是唯一真相；
  退出时从当前 frame 读宽度。

- **LR12 行索引 freshness**（[tasks/2026-11-LR12-line-index-freshness.md](tasks/2026-11-LR12-line-index-freshness.md)）：
  completed（2026-11-30）。编辑路径更新过 line-starts 后外层 `:after` 不再清掉；
  200k 行连续插入 21.1→3.9 ms/次。

- **LR11 注解投影**（[tasks/2026-11-LR11-annotation-projection.md](tasks/2026-11-LR11-annotation-projection.md)）：
  completed（2026-11-30）。text-buffer 的 annotations 是 decorations 投影，
  `map-document-annotations` 不再写没人读的槽。

- **LR10 caret 唯一 setter**（[tasks/2026-11-LR10-caret-point-sync.md](tasks/2026-11-LR10-caret-point-sync.md)）：
  completed（2026-11-30）。`session-set-caret` 统一写 caret + buffer point；
  GUI 不再直接 setf。

- **LR9 splice 分配优化**（[tasks/2026-11-LR9-splice-allocation.md](tasks/2026-11-LR9-splice-allocation.md)）：
  completed（2026-11-30）。一次分配 + 三段 replace；200k 行插入 49→46 ms。
  完整存储重写未做，先 profile。

- **LR8 lisp-mode 结构化高亮**（[tasks/2026-11-LR8-lisp-mode-structural.md](tasks/2026-11-LR8-lisp-mode-structural.md)）：
  completed（2026-11-30）。`DEF*` 名字与 `IN-PACKAGE`/`DEFPACKAGE` 的包名有了
  结构 face；跨行与缩进仍留后续。

- **LR7 聊天列布局回滚**（[tasks/2026-11-LR7-chat-layout-rollback.md](tasks/2026-11-LR7-chat-layout-rollback.md)）：
  completed（2026-11-30）。`set-chat-visible` 出错时恢复主行/info 行孩子、可见标志
  与焦点；真实窗口回滚路径尚未演练。

- **LR6 绘制从可见行开始**（[tasks/2026-11-LR6-paint-visible-range.md](tasks/2026-11-LR6-paint-visible-range.md)）：
  completed（2026-11-30）。`paint-typeset-layout` 用 line-index 二分先求可见行区间；
  无 clip 时仍整篇遍历。

- **LR5 lisp-mode 读缓存**（[tasks/2026-11-LR5-lisp-mode-cache.md](tasks/2026-11-LR5-lisp-mode-cache.md)）：
  completed（2026-11-30）。`defun` 边界按 revision 缓存；`in-package` 扫描加
  弱哈希缓存；结构化 font-lock 仍留作后续。

- **LR4 API 面单一来源**（[tasks/2026-11-LR4-api-surface-generation.md](tasks/2026-11-LR4-api-surface-generation.md)）：
  completed（2026-11-30）。manifest v2 一处手写，`:export` 与 `*api-surface*`
  由工具生成；不再靠比对发现漂移。

- **LR3 backend 协议化**（[tasks/2026-11-LR3-backend-protocol.md](tasks/2026-11-LR3-backend-protocol.md)）：
  completed（2026-11-30）。公开 `session-backend` 仍返回关键字，内部改持对象、
  用泛函数分派；GUI 与兄弟包不改。

- **LR2 核心加固**（[tasks/2026-11-LR2-core-hardening.md](tasks/2026-11-LR2-core-hardening.md)）：
  completed（2026-11-29，P0）。事务内容快照、`define-page-function`、API docstring
  守卫、注解/路径边界与纯清理已落地；backend/布局/存储/lisp-mode 留作后续窗口。

2026-11-28 归档的一批：

- **AQ1 审批/提问选择框**（[archive/2026-11-AQ1-approval-choice.md](archive/2026-11-AQ1-approval-choice.md)）：
  先立 choice/overlay 再画可能失败的卡片；命令错误/取消/abort 都清 pending。
- **EX2/EX3 窗格 SVG**（[archive/2026-11-EX2-pane-svg-export.md](archive/2026-11-EX2-pane-svg-export.md)、
  [archive/2026-11-EX3-pane-svg-parity.md](archive/2026-11-EX3-pane-svg-parity.md)）：
  `M-x export-pane-svg`、`C-u` 路径、CFF 轮廓、公式逐字、资源审计与
  `compare-pane-svg.py`。
- **EX4 LaTeX 可编译**（[archive/2026-11-EX4-latex-export-compile.md](archive/2026-11-EX4-latex-export-compile.md)）：
  `:engine` 分叉、ASCII 数学、`:cite`、`check-eikon-latex-compile`。

**EX1 已完成（2026-11-27）**：`eikonal.export` 输出层（PNG / SVG / LaTeX）落地。
EX1.1 把 metrics/painter/行内对象/块框下沉到 `eikonal.typesetting.clim`，GUI 与
导出共用一份遍历；PNG 走 CLIM 光栅设备，SVG 走矢量 painter，LaTeX 复用 XR1 语义
投影（薄封装）。结果、偏差与遗留见
[archive/2026-11-EX1-export-layer.md](archive/2026-11-EX1-export-layer.md)。

**HX1 已完成（2026-11-27）**：`eikonal.link` 并入 core 的 `eikonal.hyperlink`
（core 默认加载，不再是独立安装包/清单/仓库）；`document-reference` 及整条
`reference-*` API 硬改名为 `cross-reference`。旧包名/旧类/旧构造器/旧命令全部删除，
`.eikon` 保持 v1，但旧名字页面不再兼容。目标、证据与结果见
[archive/2026-11-HX1-hyperlink.md](archive/2026-11-HX1-hyperlink.md)。

**CD1 已归档（2026-11-27）**：`eikonal.clim` 的设备能力一次补齐——文字仿射变换、
线型、变换/裁剪缓存、离屏光栅设备、字体回退链、设备接口与 golden 测试。CLIM 只做
设备，不做 PNG/JPEG/WebP 编码、不做 SVG/PDF、不做分页；不移植上游。能力矩阵见
`../eikonal.clim/documentation/clim-capabilities.md`，结果与门禁见
[archive/2026-11-CD1-clim-device-capabilities.md](archive/2026-11-CD1-clim-device-capabilities.md)。

**MC2 已归档**（2026-11-26）：数学格模型收口完成 —— 命名算符
（`\prod`/`\sum`/`sin`/`lim`）成为 head path 0 上的可停原子格，scripts/body
仍是子格；`formula-cell-index` 统一真实盒与复合格合成盒，`formula-cell-box`/
`formula-ink-box` 显式化；fence 定界符 v1 保持结构。`eikonal.math make test`
39 个脚本全绿，`check-formula-cell-invariant` 1889 项。目标、证据与遗留见
[archive/2026-11-MC2-math-cell-model.md](archive/2026-11-MC2-math-cell-model.md)。

**XR1 已归档**（2026-11-27）：文档对象与文献引用完成 —— 引用按 identity 指向
公式/图/表/标题，编号由 `document-numbering`/引用索引在排版时派生；label 只是保存
句柄，保存前物化；citation 并入同一索引（numeric 首次引用编号、`:bibliography`
生成块）；LaTeX 导出用字面号 + `\hyperlink`/`\hyperref`，不依赖 `\ref`/`\cite`。
同日完成第一轮审查修复（identity 与公式共用 id 空间、include 子树参与编号、figure
不消耗公式号、bibliography 先加载、numeric 缺 key/括号/切 style、XeLaTeX/caption
导出）；`eikonal.eikon make test` 9 个脚本、`eikonal.math make test` 39 个脚本、
`eikonal.ebib` 65+40+23 项全绿。证据与边界见
[archive/2026-11-XR1-document-references.md](archive/2026-11-XR1-document-references.md)
与 [archive/2026-11-XR1-review-fixes.md](archive/2026-11-XR1-review-fixes.md)。

**2026-11-26 已归档**：CB1（`.eikon` ↔ ebib citation）、BK1（style 分层与书籍规模）、
EL1（`.eikon` 单文件大文档 20MB+）与 LR1（Lisp 评价还债队列）已移入
[archive/](archive/README.md)；各自的结果、遗留与现行替代见归档索引。

当前没有 in-progress 任务；CR1、GF1 已完成，CR1.1/1.6 转 RD1（design）。
MI3（typed-run 输入层收口）与 MC1c（编辑引擎节点迁移）已于 2026-11-25 一起归档：见
[archive/2026-11-MI3-typed-run-input.md](archive/2026-11-MI3-typed-run-input.md)；
设计背景在
[eikonal.math/docs/math-editing-roadmap.md](../../eikonal.math/docs/math-editing-roadmap.md)
§11/§12。

**MC1 已归档**（2026-11-25）：数学公式改用构造器 + 语义节点，去掉 quoted-list
parser 和迁移入口；页面算符是字符原子（`(seq (var "a") #\= (var "b"))`，`=`/`+`
不分组），`big` 变成算符原子、body 由兄弟节点承担；页面 `eikonal-use` 受控
import 允许省略 `eikonal.math:` 前缀。§7 出口判据全部满足；MC1c（编辑引擎内部迁节点）
已在 MI3 窗口完成。结果见
[archive/2026-11-MC1-math-constructors.md](archive/2026-11-MC1-math-constructors.md)。

LR1 队列已清空：ER1 / TD1 / DI1 / PB1 / GB1 与 G6 已归档（2026-11-24/25），
PB1 见 [archive/2026-11-PB1-package-boundary.md](archive/2026-11-PB1-package-boundary.md)，
GB1 见 [archive/2026-11-GB1-gui-split.md](archive/2026-11-GB1-gui-split.md)，
G6 见 [archive/2026-11-G6-format-profile.md](archive/2026-11-G6-format-profile.md)。

**EF1（已归档，2026-11-24）**：`.eikon` v1 —— 真 reader、页头 `requires`、操作符
白名单、运行时占位；`check-eikon-format` 39 项，见
[archive/2026-11-EF1-eikon-format-v1.md](archive/2026-11-EF1-eikon-format-v1.md)。

### 最近任务（均已归档）

**MR1（已归档，2026-11-24）**：`eikonal.math` 设计审查的 P0-A–E、P1 双实现收敛与
P2 收口全部完成；`make test` 18 个脚本、typesetting 665/665，`make docs` 绿。见
[archive/2026-11-MR1-math-design-review.md](archive/2026-11-MR1-math-design-review.md)。


**MI2（已归档，2026-11-24）**：数学增量输入引擎，去掉 MI1 每键重解析整串的做法；
44 项中间态审计、math `make test` 全绿。见
[archive/2026-11-MI2-incremental-input.md](archive/2026-11-MI2-incremental-input.md)。

**CP3（已归档，2026-11-24）**：公式 presentation —— source box → 子式/算子
handle、点击/键盘 accept、formula-describe/copy、wrap/replace（含 undo）、算子
字形投影。`check-formula-presentation` 25 项，真实窗口验证。见
[archive/2026-11-CP3-formula-presentation.md](archive/2026-11-CP3-formula-presentation.md)。

**CP2b（已归档，2026-11-23）**：结构化文本折叠（heading / list-item）——view-state
折叠、layout 跳过隐藏节点、光标自动展开、`C-c TAB`/M-x 与 `…` 标记。
`check-block-fold` 12 项，真实窗口验证。见
[archive/2026-11-CP2b-block-fold.md](archive/2026-11-CP2b-block-fold.md)。

**CP2（已归档，2026-11-23）**：结构化文本 presentation + 编辑命令 —— heading /
list-item / code-block / quote / link 类型，标题升降、列表缩进、块移动、代码语言、
表格插删行/列与排序、link-open，以及 Markdown 属性编辑写回。`check-structured-presentation`
31 项，Markdown 写回测试 49 项，真实窗口验证。P3 折叠见归档文 §5.3。
[archive/2026-11-CP2-structured-text.md](archive/2026-11-CP2-structured-text.md)。

**CP1（已归档，2026-11-23）**：CLIM presentation 脊柱的 P0（handle/kind/可见盒 record）
与 P1（accept：点击/键盘路径/Esc/候选高亮）；`describe-block` 与新建的
`table-insert-row` 两个 typed-arg 用例在真实窗口验证，`check-presentation` 48 项。
P2 结构化文本 / P3 公式 / P4 文档收口见归档文 §9.3。范围、结果与验收见
[archive/2026-11-CP1-clim-presentation.md](archive/2026-11-CP1-clim-presentation.md)。

**GC1（已归档，2026-11-22）**：GUI/公式批次收口 —— 三仓提交、file-size 棘轮恢复、
full 当时 146/146（307s，0 重跑）；归档前旧 quick 21/21 复绿、真实窗口起窗
冒烟通过。范围、结果与验收见
[archive/2026-11-GC1-gui-batch-closeout.md](archive/2026-11-GC1-gui-batch-closeout.md)。

**UD2（已归档，2026-11-22）**：buffer 与 tree 两种存储对同一份 `.eikon` 页面投影出
同一种 document 形状，命令层不再按后端分支；页面元素 ↔ 节点一套映射，两条新审计
（`check-document-shape` / `check-eikon-roundtrip`）已进场。结果见
[archive/2026-11-UD2-buffer-tree-parity.md](archive/2026-11-UD2-buffer-tree-parity.md) §7.1。

**MI1（已归档，2026-11-23）**：数学输入层从「完整字符串解析器」改为部分结构 +
显式结构命令 + 增量编辑；`M-f`/`M-s` 是 TeXmacs 的分数/根号入口，连续字母是标识符，
500 节点击键 p95 约 3–6ms。范围、键位实测表（TeXmacs 2.1.4 源码）与结果见
[archive/2026-11-MI1-math-input.md](archive/2026-11-MI1-math-input.md) §7。

GC1 / UD2 / MI1 都已归档，没有正在改文件的窗口。
DL1（把 RP1 的 eval 面接回开发环路：活窗口 eval、截图、
事件环、失败现场）已于 2026-11-21 归档：D0–D5 落地，`check-eval-frame` 与
`check-eval-agent`（25）进门禁，`dev/repl.sh` 端到端跑通；原 §5 的四个现象回放
判据当天已被 `c2a8e2cf` / `cc233a1d` 修掉，不再作为阻塞。文件在
[archive/2026-11-DL1-dev-loop.md](archive/2026-11-DL1-dev-loop.md)。队列与规则见
[tasks/README.md](tasks/README.md) §1，能力现状、缺口与门禁/工具数一律以
[status.md](status.md) §1/§3 为准，阶段顺序归
[2026-11-engineering-roadmap.md](archive/2026-11-engineering-roadmap.md)（Q2-A/B/C 已全部收口）。

2026-11-21 归档 **DL1**；2026-11-12 至 11-14 的 **EP1 / RP1 / LM1 / GS1 / ST1 / LV1**
均已完成并归档：eval 协议、agent 的 eval/test 闭环、宿主 Lisp 模式、门禁与启动速度、
live 会话式连续写。每份的当时目标、验收证据与现行替代见
[archive/README.md](archive/README.md)；主索引不再复述它们的数字，避免与 status 两处漂移。

### 已归档（只读引用）

完整索引与「当时是什么 / 归档原因 / 现行替代」在 [archive/README.md](archive/README.md)：
2026-11 的 DL1、UD1、Q1 工程健康总报告、EP1 / RP1 / LM1 / GS1 / ST1 / LV1、
refoundation、WB1 与 decisions 可读；更早的 CL1/DS1、W1–W4、LP1、CH1 等 18 份已打进
`archive/2026-11-archive-batch2.tar.gz`，索引仍在本页；2026-11 的 5 份代码审查报告
打包在 `archive/2026-11-archive-reviews.tar.gz`（索引同样在 archive/README.md）。

## 仓库级

| 文档 | 内容 | 状态 |
| :--- | :--- | :--- |
| [restore-drill.md](restore-drill.md) | 干净机器恢复演练：依赖、构建、门禁与卡点 | current |
| [../CHANGELOG.md](../CHANGELOG.md) | 里程碑与用户可见变化 | current |
| [../COMPATIBILITY.md](../COMPATIBILITY.md) | 三仓版本与门禁 scope | current |

## 归档与历史

| 位置 | 内容 | 状态 |
| :--- | :--- | :--- |
| [archive/README.md](archive/README.md) | 已完成计划的索引；旧计划文档打包在 [2026-11-archive-docs.tar.gz](archive/2026-11-archive-docs.tar.gz)，迁移任务另有独立包 | archive |
| [history/README.md](history/README.md) | 逐日进度/验证日志与更早材料的索引；2026-11 验证/收口记录在 [history/2026-11-verification-log.md](history/2026-11-verification-log.md) 与 [history/2026-11-completed-work.md](history/2026-11-completed-work.md)，更早打包在 [2026-11-history-logs.tar.gz](history/2026-11-history-logs.tar.gz) | archive |
| [reference/README.md](reference/README.md) | 增量解析论文等只读参考；源码打包在 [2026-11-reference-materials.tar.gz](reference/2026-11-reference-materials.tar.gz) | archive |
| [releases/README.md](releases/README.md) | 0.8.0 / 0.4.1 / 0.4.0 / 0.3.1 / 0.3.0 发布说明索引；0.1.0–0.2.1 已移入 [archive/releases/](archive/releases/) | archive |

## 约定

- **状态头**：每篇 `current` / `design` / `reframed` 文档头必须有
  `状态：…；最后核对：YYYY-MM-DD`；新文档必须进本索引。
- **单一事实源**：能力/缺口/门禁数只在 [status.md](status.md)；变更只在
  [../CHANGELOG.md](../CHANGELOG.md)；教程只在 [extending.md](extending.md)。
  其他文档不复制「143/143」「N 项审计」这类易变数字，写「以 `make docs` /
  本地 full 报告为准」。
- **归档只读**：`archive/`、`history/`、`releases/`、`tasks/` 的每份 `.md` 必须进各自
  `README.md`；主索引只给入口。归档文档不改写，事实修正写回当前文档。
- **自动对账**：`make docs` 校验状态头、索引覆盖、API/包/审计计数、链接与退役术语；
  新增或改名文档时先跑它。
