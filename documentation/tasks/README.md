# 任务与并行窗口

> 状态：current；最后核对：2026-11-30。当前门禁、工具数、启动/审计时长以
> [../status.md](../status.md) §1 与 `dev/gate-report.sexp` 的输出为准；本文件只维护
> 窗口与规则，不复制这些数字，避免两处漂移。
> 已完成并归档：DL1 / EP1 / RP1 / LM1 / GS1 / ST1 / LV1 / CP1 / EF1 / ER1 / TD1 /
> DI1 / PB1 / GB1 / G6 / CB1 / BK1 / EL1 / LR1 / MC2 / XR1 / HX1 / CD1 / EX1 /
> EX2 / EX3 / EX4 / AQ1；每份的当时目标、证据与现行替代见
> [../archive/README.md](../archive/README.md)。当前没有 in-progress 窗口；
> **CR1 已完成（2026-11-30；CR1.1/1.6 接受现状）**、**GF1 已完成（2026-11-30）**。
> CR1.1/1.6 的后续规划在 [../rendering-roadmap.md](../rendering-roadmap.md)（RD1，design）。
> 2026-11-29/30 的 LR2–LR18 与 BF1 已完成，文件仍在本目录，尚未归档。
> AM1 动作空间模式的跨仓文档在
> [`eikonal.harness/docs/action-space-modes-plan.md`](../../../eikonal.harness/docs/action-space-modes-plan.md)。

## 0. 任务状态与规则

状态词汇：

- **design**：规划完成，未开工；文件可以引用，不要当成已实现。
- **in-progress**：已开窗口、有未提交改动；同一时间只让一个窗口改它。
- **completed**：工作项完成，等效果判据或归档；不再开新窗口。
- **output**：某任务的产出文档；只读引用，不单独开窗口。

新建/执行：

1. 挑一个**不依赖其他窗口**的条目，在本目录建 `<任务号>-<短名>.md`，并在
   [../README.md](../README.md) 的「任务与验证」表里登记。
2. 把任务文件全文给窗口（或让它先读文件），并要求它：
   - 只改「你拥有的文件」；
   - 只 `git add` 自己改的文件，禁止 `git add -A`；
   - 完成后在文件末尾的 **结果** 一节写清改了哪些文件、跑过哪些命令、数字与遗留。
3. 拿不准就把问题写进结果的「阻塞」，不要动共享文件。
4. 任务完成后：把文件移进 [../archive/](../archive/README.md)，更新归档索引，再从
   [../README.md](../README.md) 的「任务与验证」段里移除。较大的批次追加到对应的
  `.tar.gz`（2026-11-21 的批次见 `2026-11-archive-batch2.tar.gz`）。

## 1. 任务队列与最近任务

**GF1 已完成（2026-11-30）**：数学字形回退——`\uparrow`（cmsy 34）不再被当成
码位 34 画成 `#`。根因是 `symbol-slot-glyph-unicode` 只查 `*symbols*`、漏了
`*extra-symbols*`；已补查两张表，并让 `CM-GLYPH-CODE` 对 family 1/2/3 查不到时
返回 NIL、GUI/SVG 画缺字盒并只 warn 一次。审计
`check-math-glyph-fallback` 43/43（手动审计）。结果见
[2026-11-GF1-math-glyph-fallback.md](2026-11-GF1-math-glyph-fallback.md)。

**CR1 已完成（2026-11-30）**：光标/选区重画。CR1.2 回归探针、CR1.3 块内路径索引、
CR1.4 带块选区按 y 带剪枝、CR1.5 整块刷新分解、CR1.7 拖选差量重画已落地；
CR1.1 滚动 blit / CR1.6 公式键入经用户决定接受现状，转
[../rendering-roadmap.md](../rendering-roadmap.md)（RD1，design，未开工）。入口见
[2026-11-CR1-caret-repaint-followup.md](2026-11-CR1-caret-repaint-followup.md)。

**BF1 已完成（2026-11-30）**：代码审计修复四个复现 bug，见
[2026-11-BF1-code-audit-fixes.md](2026-11-BF1-code-audit-fixes.md)。

**LR18 已完成（2026-11-30）**：frame-layout 模型合并宽度权威，见
[2026-11-LR18-frame-layout-model.md](2026-11-LR18-frame-layout-model.md)。

**LR17 已完成（2026-11-30）**：lisp 缩进的 M-x 入口，见
[2026-11-LR17-indent-command.md](2026-11-LR17-indent-command.md)。

**LR16 已完成（2026-11-30）**：其余重排调用点收进 `relayout-frame`，见
[2026-11-LR16-relayout-call-sites.md](2026-11-LR16-relayout-call-sites.md)。

**LR15 已完成（2026-11-30）**：lisp-mode 缩进第一片，见
[2026-11-LR15-lisp-indent.md](2026-11-LR15-lisp-indent.md)。

**LR14 已完成（2026-11-30）**：可见性切换的单一重排入口，见
[2026-11-LR14-relayout-entry.md](2026-11-LR14-relayout-entry.md)。

**LR13 已完成（2026-11-30）**：聊天列宽只留 frame 槽，见
[2026-11-LR13-chat-width-truth.md](2026-11-LR13-chat-width-truth.md)。

**LR12 已完成（2026-11-30）**：行索引 freshness，200k 行连续插入
21.1→3.9 ms，见 [2026-11-LR12-line-index-freshness.md](2026-11-LR12-line-index-freshness.md)。

**LR11 已完成（2026-11-30）**：注解投影文档不再写 stale 槽，见
[2026-11-LR11-annotation-projection.md](2026-11-LR11-annotation-projection.md)。

**LR10 已完成（2026-11-30）**：caret 的唯一公开 setter，见
[2026-11-LR10-caret-point-sync.md](2026-11-LR10-caret-point-sync.md)。

**LR9 已完成（2026-11-30）**：splice 分配优化与 200k 行基准，见
[2026-11-LR9-splice-allocation.md](2026-11-LR9-splice-allocation.md)。完整存储
重写未做，先 profile。

**LR8 已完成（2026-11-30）**：lisp-mode 结构化高亮第一片，见
[2026-11-LR8-lisp-mode-structural.md](2026-11-LR8-lisp-mode-structural.md)。

**LR7 已完成（2026-11-30）**：聊天列显隐的布局回滚，见
[2026-11-LR7-chat-layout-rollback.md](2026-11-LR7-chat-layout-rollback.md)。

**LR6 已完成（2026-11-30）**：绘制从可见行开始，见
[2026-11-LR6-paint-visible-range.md](2026-11-LR6-paint-visible-range.md)。

**LR5 已完成（2026-11-30）**：lisp-mode 的 form 边界与 IN-PACKAGE 扫描按
revision 缓存，见 [2026-11-LR5-lisp-mode-cache.md](2026-11-LR5-lisp-mode-cache.md)。

**LR4 已完成（2026-11-30）**：API 面单一来源，见
[2026-11-LR4-api-surface-generation.md](2026-11-LR4-api-surface-generation.md)。
manifest v2 是唯一手写来源，`:export` 与 `*api-surface*` 由
`tools/api-manifest.py --write` 生成。

**LR3 已完成（2026-11-30）**：session backend 协议化，见
[2026-11-LR3-backend-protocol.md](2026-11-LR3-backend-protocol.md)。公开
`session-backend` 保持关键字返回，内部改持 backend 对象并用 CLOS 分派；
不建门禁。

**LR2 已完成 P0（2026-11-29）**：Lisp 评价第二轮的核心加固，见
[2026-11-LR2-core-hardening.md](2026-11-LR2-core-hardening.md)。事务/撤销的内容
快照、`define-page-function`、API docstring 守卫、注解/路径边界与纯清理已落地；
**不建门禁、不加审计**。backend/布局/存储/lisp-mode 留作后续窗口。

**HX1 已归档（2026-11-27）**：`eikonal.link` 并入 core 的 `eikonal.hyperlink`
（core 默认加载，旧包/旧类/旧构造器/旧命令全删）；`document-reference` 全链改名
`cross-reference`。结果与出口判据见
[../archive/2026-11-HX1-hyperlink.md](../archive/2026-11-HX1-hyperlink.md)。
**CD1 已归档（2026-11-27）**：在 `eikonal.clim` 内补齐 2D **设备**能力——文字仿射
变换、线型（dash/cap/join）、变换/裁剪缓存、离屏光栅设备、字体回退链、设备接口与
能力测试。CLIM 只做设备，不做 PNG/JPEG/WebP 编码、不做 SVG/PDF、不做分页；导出归
`eikonal.export`。结果与门禁见
[../archive/2026-11-CD1-clim-device-capabilities.md](../archive/2026-11-CD1-clim-device-capabilities.md)。

**EX1 已归档（2026-11-27）**：`eikonal.export` 的 **PNG / SVG / LaTeX** 输出层
落地。EX1.1 把 metrics/painter/行内对象/块框下沉到 `eikonal.typesetting.clim`，
GUI 与导出共用一份遍历；PNG 走离屏 raster 设备，SVG 走矢量 painter，LaTeX 复用
XR1 语义投影（薄封装）。结果、偏差（LaTeX 实现仍在 eikonal.eikon、公式 SVG 未做）
与遗留见 [../archive/2026-11-EX1-export-layer.md](../archive/2026-11-EX1-export-layer.md)。

**GC1 已归档**（2026-11-22，真实窗口冒烟通过）：GUI/公式批次收口完成 —— 三仓提交、
file-size 棘轮恢复、full 当时 146/146（307s，0 重跑）；归档前 quick
21/21 复绿，窗口起窗 + 截图确认。见
[../archive/2026-11-GC1-gui-batch-closeout.md](../archive/2026-11-GC1-gui-batch-closeout.md)
§7。**新功能/新 GUI 修复可以排在 GC1 之后开窗**；同一时间仍只让一个窗口改它拥有的文件。

**UD2 已归档**（2026-11-22，full 148/148 后）：buffer 与 tree 两种存储对同一份页面
投影出同一种 document 形状，命令层不再按后端分支；两条新审计
（`check-document-shape` 32 项、`check-eikon-roundtrip` 16 项）已进场。结果见
[../archive/2026-11-UD2-buffer-tree-parity.md](../archive/2026-11-UD2-buffer-tree-parity.md) §7.1。

**MI1 已归档**（2026-11-23，full 151/151 后）：数学输入层从「字符串解析器」改为
「部分结构 + 显式结构命令 + 增量编辑」；`M-f`/`M-s`、自动配对、标识符、按键与性能
门槛都落地。键位实测表（TeXmacs 2.1.4 源码）与结果见
[../archive/2026-11-MI1-math-input.md](../archive/2026-11-MI1-math-input.md) §7；它接续
[eikonal.math/docs/math-editing-roadmap.md](../../../eikonal.math/docs/math-editing-roadmap.md)
的 P4。

**MI3 已归档**（2026-11-25）：typed-run 输入层收口（纯 token 分类器、单一
`commit-formula-token`、run 身份/undo、模板逃逸开关、随机键性质测试）与 MC1c
（编辑引擎读写节点）一起完成；`eikonal.math make test` 27 个脚本 + typesetting
全绿。设计与结果见
[archive/2026-11-MI3-typed-run-input.md](../archive/2026-11-MI3-typed-run-input.md)。
`tasks/` 当前没有 in-progress 窗口。

**MC1 已归档**（2026-11-25）：数学公式从 quoted-list AST 改成构造器 + 语义节点；
`big` 是算符原子、去掉 body 槽，积分体作为兄弟节点；页面 `eikonal-use` 受控
import 允许省略 provider 前缀。§7 六条出口判据全部满足：节点-only 公开 API、
无 legacy 迁移、页面 import、内容审计、quapi 重写、math 测试 27/27 + typesetting。
MC1c（编辑引擎内部迁节点）不在 §7，已按
[eikonal.math/docs/math-editing-roadmap.md](../../../eikonal.math/docs/math-editing-roadmap.md)
§12 与 MI3.2 合并，在 MI3 窗口完成。结果见
[../archive/2026-11-MC1-math-constructors.md](../archive/2026-11-MC1-math-constructors.md)。
`tasks/` 当前没有 in-progress 窗口。

**EF1 已归档**（2026-11-24）：`.eikon` 格式 v1 落地 —— 真 CL reader、页头
`eikonal-version`/`eikonal-requires`、页面操作符白名单、缺 provider/运行时失败的
`placeholder-object`，删掉手写扫描器与 legacy；39 项格式测试、link/image/math/latex
测试、quick 门禁与 `make docs` 全绿。见
[../archive/2026-11-EF1-eikon-format-v1.md](../archive/2026-11-EF1-eikon-format-v1.md)。
ER1、TD1、DI1 与 PB1（包边界）也已于同日归档；GB1（GUI 拆分）于 2026-11-25
归档。LR1 队列已清空，当前没有 in-progress 窗口。

**2026-11-24 规划**：LR1（Lisp 评价后的 P1–P5 还债队列）已全部归档（ER1 / PB1 /
GB1 / DI1 / TD1），队列清空。
CP3（公式 presentation）已于 2026-11-24 归档：source box →
子式/算子 handle、点击/键盘 accept、formula-describe/copy、wrap/replace（含 undo）、
算子字形投影；见 [../archive/2026-11-CP3-formula-presentation.md](../archive/2026-11-CP3-formula-presentation.md)。
CP3b/CP3c 的增量也在这份归档里，没有单独任务文件。CP2b/CP2/CP1 都已归档；
`eikonal.math` 工作树仍有未提交改动，本轮只改新 `presentation.lisp`。
GC1 / UD2 / MI1 都已归档；新任务按 §0 的流程新建文件并回填下表；一次只让一个窗口改
它拥有的文件。

**MI2 已归档**（2026-11-24）：逐键增量数学输入引擎，去掉 MI1 每键重解析整串的
做法；44 项中间态审计、math `make test` 全绿后归档。见
[../archive/2026-11-MI2-incremental-input.md](../archive/2026-11-MI2-incremental-input.md)。

**MR1 已归档**（2026-11-24）：`eikonal.math` 设计审查的 P0-A–E 全部修复，P1 双实现
收敛（输入前端、提交、状态拆分、坐标、internal 包、缓存），P2 错误条件/全局状态/
测试路径/文档/打包收口；`make test` 18 个 check 脚本、typesetting 665/665，
`make docs` 绿。见
[../archive/2026-11-MR1-math-design-review.md](../archive/2026-11-MR1-math-design-review.md)。


CP3（公式 presentation）已于 2026-11-24 归档：子式/算子 source box、accept、
describe/copy、wrap/replace 与 undo；`check-formula-presentation` 25 项，真实窗口验证。

CP2b（结构化文本折叠）已于 2026-11-23 归档：heading/list-item 折叠、layout 跳过、
光标自动展开、`C-c TAB` 与 `…` 标记；`check-block-fold` 12 项，真实窗口验证。

CP2（结构化文本 presentation）已于 2026-11-23 归档：P0–P2 的类型/命令/Markdown 写回
落地，`check-structured-presentation` 31 项，真实窗口验证标题/列表/代码语言/表格/link；
P3 折叠见归档文 §5.3。

CP1（CLIM presentation 脊柱）已于 2026-11-23 归档：P0 的 handle/kind/record 与 P1 的
accept（点击/键盘路径/Esc/候选高亮）落地，`describe-block` 与 `table-insert-row` 两个
用例在真实窗口验证；`check-presentation` 手动审计 48 项。P2/P3/P4 见归档文 §9.3。

DL1（把 image/eval 接回开发环路）已于 2026-11-21 归档：
D0–D5 落地，`check-eval-frame` 与 `check-eval-agent` 进门禁，`dev/repl.sh`
端到端跑通；原 §5 的四个现象回放判据当天已被 `c2a8e2cf` / `cc233a1d` 修掉，不再
作为阻塞。文件在 [../archive/2026-11-DL1-dev-loop.md](../archive/2026-11-DL1-dev-loop.md)。

**XR1 已归档**（2026-11-27）：文档对象与文献引用完成 —— 引用按对象 identity
指向公式/图/表/标题，编号由 `document-numbering`/引用索引在排版时派生；label 只是
保存句柄，保存前物化；citation 作为外部目标并入同一索引，numeric 首次引用编号、
`:bibliography` 生成块；LaTeX 导出用字面号 + `\hyperlink`/`\hyperref`，不依赖
`\ref`/`\cite`。同日完成第一轮审查修复（identity 共享、include 编号、figure
不计公式号、bibliography 时序、numeric 显示、XeLaTeX/caption 导出）。
`eikonal.eikon make test` 9 个脚本全绿；`eikonal.math make test` 39 个脚本全绿；
新审计 object identity 24、document numbering 16、reference index 26、reference
render 11、citation reference 18、bibliography 8、export refs 11、PDF 5。目标、
证据与边界见
[../archive/2026-11-XR1-document-references.md](../archive/2026-11-XR1-document-references.md)、
[../archive/2026-11-XR1-review-fixes.md](../archive/2026-11-XR1-review-fixes.md)。

**MC2 已归档**（2026-11-26）：数学格模型收口完成 —— 命名算符
（`\prod`/`\sum`/`sin`/`lim`）成为 head path 0 上的可停原子格，scripts/body
仍是子格；`formula-cell-index` 统一真实盒与复合格合成盒，`formula-cell-box`/
`formula-ink-box` 显式化；fence 定界符 v1 保持结构。`eikonal.math make test`
39 个脚本全绿（typesetting 665/665），`check-formula-cell-invariant` 1889 项。
目标、证据与遗留见
[../archive/2026-11-MC2-math-cell-model.md](../archive/2026-11-MC2-math-cell-model.md)。

阶段与判据归 [2026-11-platform-roadmap.md](../archive/2026-11-platform-roadmap.md)（原平台路线，已降级为
个人排序），缺口归 [../status.md](../status.md) §3。开新窗口时在本文件建
`<任务号>-<短名>.md`，并回填下表；完成后移进归档。

当前 `tasks/` 没有 in-progress 窗口；CR1、GF1 已完成。RD1 是文档路线图（design），不是任务窗口。

2026-11-28 本批归档（详见 [../archive/README.md](../archive/README.md)）：

- **AQ1** 审批/提问选择框：先立 choice/overlay 再画可能失败的卡片，命令
  `unwind-protect` 保证错误/取消都交回后端；活窗口假审批截图与 abort 收尾，
  审计 `check-approval-choice` 13/13。
- **EX2/EX3** 窗格 SVG：`C-u` 路径、20 次资源、`compare-pane-svg.py`
  （sample 1120×846 mean 0.1441 / ink 0.9706 / shift (0,0)）、CFF 轮廓
  （Noto CJK 全 `<path>`）、`check-export-pane-svg` 31/31。
- **EX4** LaTeX 可编译：`:engine :pdflatex/:xelatex`、`:citations
  :hyperlink/:cite`、quapi 6+24 标题、pdflatex 两遍 0 error、审计
  `check-eikon-latex-compile` 24/24。

### 1.1 窗口规则

- EF1 / ER1 / TD1 / DI1 / PB1 / GB1 / CB1 / BK1 / EL1 / LR1 / MC2 / XR1 / HX1 / EX1
  / EX2 / EX3 / EX4 / AQ1 已归档；当前没有 in-progress 窗口（CR1、GF1 已完成；
  CR1.1/1.6 转 RD1）。
  开窗口前先按任务文件的出口判据确认范围；同一时间仍只开一个改共享文件的窗口。
- 一次只开一个改 `document-position` 的窗口（UD1 Stage 1 已归档，约束留给后续路径改动）。
- 每个窗口只改自己拥有的文件，只 `git add` 自己改的文件，禁止 `git add -A`。
- agent 门禁绿后直接提交，不等人看 diff；验收靠人试用窗口（见
  [2026-11-platform-roadmap.md](../archive/2026-11-platform-roadmap.md) §P4）。
- 完成的任务移进 [../archive/](../archive/README.md)，更新 archive 索引，并从本文件
  §1 队列与 [../README.md](../README.md) 的当前任务段移除。

## 2. 已归档（只读引用）

完整索引（每份文档的「当时是什么 / 归档原因 / 现行替代」）在
[../archive/README.md](../archive/README.md)，包括 2026-11-21 归档的
DL1，2026-11-12 之后的 EP1/RP1/LM1/GS1/ST1/LV1，2026-11-26 归档的
CB1/BK1/EL1/LR1，以及更早的 UD1 / WB1 / EV1 / Q1、W1–W4、LP1、DS1 / CL1。

归档文档只读：引用结论时以原文的「结果」一节为准，当前事实以
[../status.md](../status.md) 为准。

## 3. 归档

已完成任务统一在 [../archive/](../archive/README.md)；2026-11 之前的任务文档打包在
`../archive/2026-11-archive-docs.tar.gz`（解包后文件名不变）。
