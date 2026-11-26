# 任务与并行窗口

> 状态：current；最后核对：2026-11-26。当前门禁、工具数、启动/审计时长以
> [../status.md](../status.md) §1 与 `dev/gate-report.sexp` 的输出为准；本文件只维护
> 窗口与规则，不复制这些数字，避免两处漂移。
> 已完成并归档：DL1 / EP1 / RP1 / LM1 / GS1 / ST1 / LV1 / CP1 / EF1 / ER1 / TD1 /
> DI1 / PB1 / GB1 / G6；每份的当时目标、证据与现行替代见
> [../archive/README.md](../archive/README.md)。LR1 队列已清空，当前没有 in-progress 窗口。
> CB1、BK1、EL1 都已完成窗口判据（等真实窗口验收后归档）；EL1（`.eikon` 单文件大文档）
> 的 P0–P5 已收口；见
> [BK1-eikon-styles.md](BK1-eikon-styles.md)、
> [EL1-eikon-large-files.md](EL1-eikon-large-files.md)。CB1 的 P1/P2 已落地
> （status completed，P3 部分、P4 未开工），见
> [CB1-ebib-citation-object.md](CB1-ebib-citation-object.md) §14。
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

**CB1（completed，2026-11-26）**：`.eikon` 文档与 ebib 的引用联动 —— 新增
`eikonal.ebib.page` 系统，citation 作为行内对象（只存 key / pre / post / form），
author-year 显示，三条入口（文档插入、ebib 列表按 `c`、`C-c C-o`/点击打开）都已接通；
P1/P2 出口判据满足（`check-ebib-page` 40 项、`check-ebib-ui` 23 项、ebib core 65、
eikonal quick 与 eikon `make test` 全绿）。P3 只落了 `citations-in-document`
（含块内路径）与 key 补全，`bibliography-show`/`bibliography-load` 与 P4 未做。
改动、命令、数字与遗留见 [CB1-ebib-citation-object.md](CB1-ebib-citation-object.md) §14。
等真实窗口验收后归档。

**BK1（completed，2026-11-26）**：eikon style 分层与书籍规模 —— `.eikon` 的机制（层级
词表、`:include`、生成块、页头字段、编号原语）进格式/文档模型，形态由 style 解释；
`eikonal.eikon.generic` 与 `eikonal.eikon.book` 是两个 style 系统（同一 checkout，
不新开顶层包）。四条取舍已定：层级 = heading level + style 映射；include 仅章级；
TOC/标题页只存声明；切 style 只换解释。P0–P5（P6 已拆到 EL1）、出口判据、风险与文件所有权都在
[BK1-eikon-styles.md](BK1-eikon-styles.md)。**P0、P1、P2 已落地**（2026-11-26：P0 = 20MiB 尺寸守卫 + 只读预览、O(1)
`modified-p`、autosave 上限 16M 字符、同路径载入去重，`check-eikon-scale` 19 项；
P1 = style 注册表/继承/契约、页头字段持久化、`eikonal.eikon.generic`、未知 style
只读，`check-eikon-style` 26 项；P2 = `:include` 声明/自动或显式加载/缺文件与循环
块级占位/只写脏章、生成块只存声明、标题骨架，`check-eikon-include` 35 项），P0 的
两条降级与 P2 边界见任务文件 §10；P3 book style 未开工，编号规格仍只是数据。页头字段持久化已在
P1 落地（已知字段进 document，未知字段原样写回）。

**EL1（completed，2026-11-26）**：`.eikon` 单文件大文档（20MB+）—— P0–P4 完成，
P5 收口。large 档 4–24MiB 默认可编辑；20MiB 多段页打开 1.9s、滚动 3ms、改一段
36ms、autosave 190ms、保存/重开节点等价；20MiB 单段（>16MiB）与 >24MiB 只读分页，
50MB 正式只读（分页可读完整文件）。行索引 + 惰性盒 + LRU、增量几何复用、流式写、
文本索引/搜索/替换/跳行、折叠过滤均已验；Fenwick/纯视口段落排版保留为非验收优化。
P0–P5、预算与文件所有权见 [EL1-eikon-large-files.md](EL1-eikon-large-files.md)。

**XR1（design，2026-11-26）**：文档对象与文献引用（eikon 原生交叉引用）——引用按
**对象 identity** 指向公式/图片/图/表/标题，编号由文档图在排版时派生；label 只是
序列化句柄，保存前物化（无名目标显示类型 + 会话 identity 码，码不进文件/PDF）。
文献引用（citation）作为**外部目标**（ebib 书级数据库的条目）并入：key 是持久
句柄，author-year 标签/numeric 首次引用编号同样派生，`:bibliography` 是排版期生成
块。五片：X1 身份 + 编号单一来源 + 索引；X2 `reference`/relink/行内渲染；X3 图/表/
代码题注与维护；X4 文献引用与参考文献块；X5 导出投影与兼容。设计、出口判据、测试
矩阵、风险与文件所有权见 [XR1-document-references.md](XR1-document-references.md)。
这是任务文件可以引用、但尚未实现的规划。

阶段与判据归 [../platform-roadmap.md](../platform-roadmap.md)（原平台路线，已降级为
个人排序），缺口归 [../status.md](../status.md) §3。开新窗口时在本文件建
`<任务号>-<短名>.md`，并回填下表；完成后移进归档。

| 序号 | 窗口 | 状态 | 出口判据 | 文件所有权 |
| :--- | :--- | :--- | :--- | :--- |
| CB1 | `.eikon` ↔ ebib 引用联动 | completed | P1/P2 闭环：插入→显示→打开→保存重开（已满足；P3 部分、P4 未开工） | ebib 的 `eikonal.ebib.page`/ui；eikonal 的 hit-test 一行与文档 |
| BK1 | eikon style 分层与书籍规模 | completed（P3 部分推进） | P0 守卫 + P1 style 基础设施 + P2 格式机制闭环（已满足）；P3 book style 第一片已落地，大纲/切章见任务文件 | `.eikon` 内核/generic/book、`code/{file-io,page,document,typesetting}`、autosave、审计与预算 |
| EL1 | `.eikon` 单文件大文档（20MB+） | completed | P0–P4 完成、P5 收口：4–24MiB 默认可编辑，20MiB 多段 1.9s/滚动 3ms/改一段 36ms；20MiB 单段与 >24MiB 只读；50MB 只读分页 | `code/typesetting`（行索引/惰性盒）、`code/{file-io,document}`、`eikonal.eikon` 写路径、surface 的滚动/搜索、`dev/bench` 与 `dev/audits` |
| XR1 | 文档对象与文献引用（eikon 原生交叉引用） | design | X1–X5：引用指向对象 identity、编号派生、label 保存时物化；节/公式/图/表可引用；文献 citation 有 author-year/numeric 与参考文献块；页内与 PDF 号一致，编辑/删除/undo/重开正确 | `code/document`（identity 协议）、`code/typesetting`（编号单一来源/生成块）、`code/gui/clim-esa/base/typeset-paint.lisp`、`eikonal.eikon`（index/reference/figure/导出）、`eikonal.math`（label 归一化/identity 覆盖）、`eikonal.ebib.page`（citation 渲染挂钩）、`dev/audits` 与 `dev/bench` |

### 1.1 窗口规则

- EF1 / ER1 / TD1 / DI1 / PB1 / GB1 已归档；LR1 队列清空。CB1、BK1、EL1 都已完成窗口
  判据（等真实窗口验收后归档）；开窗口前先按任务文件的出口判据确认范围。
  同一时间仍只开一个改共享文件的窗口。
- 一次只开一个改 `document-position` 的窗口（UD1 Stage 1 已归档，约束留给后续路径改动）。
- 每个窗口只改自己拥有的文件，只 `git add` 自己改的文件，禁止 `git add -A`。
- agent 门禁绿后直接提交，不等人看 diff；验收靠人试用窗口（见
  [../platform-roadmap.md](../platform-roadmap.md) §P4）。
- 完成的任务移进 [../archive/](../archive/README.md)，更新 archive 索引，并从本文件
  §1 队列与 [../README.md](../README.md) 的当前任务段移除。

## 2. 已归档（只读引用）

完整索引（每份文档的「当时是什么 / 归档原因 / 现行替代」）在
[../archive/README.md](../archive/README.md)，包括 2026-11-21 归档的
DL1，2026-11-12 之后的 EP1/RP1/LM1/GS1/ST1/LV1，以及更早的
UD1 / WB1 / EV1 / Q1、W1–W4、LP1、DS1 / CL1。

归档文档只读：引用结论时以原文的「结果」一节为准，当前事实以
[../status.md](../status.md) 为准。

## 3. 归档

已完成任务统一在 [../archive/](../archive/README.md)；2026-11 之前的任务文档打包在
`../archive/2026-11-archive-docs.tar.gz`（解包后文件名不变）。
