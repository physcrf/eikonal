# NB3 可执行代码格界面现代化

> 状态：`completed`（待效果确认）（2026-12-24 立案、实现并验证）。
> 来源：作者 2026-12-24 在 NB1/NB2 完成后说“这个运行代码框界面做现代化一点”。
> 范围：NB1/NB2 顶层 `:code-cell` 的显示层：整宽卡片、语言徽标、状态 chip、
> 可点击运行按钮、输出分区标签、点击运行、状态刷新与主题适配；不改变文档模型、
> page 格式、runner 语义或执行顺序。
> 不做：普通代码块/Markdown 代码格改版、富输出或流式输出、run-all 的 UI 重构、
> Jupyter kernel、复制/导出按钮、持久化运行状态。
> 相关：[NB1-code-cells.md](NB1-code-cells.md)、[NB2-loom-code-cells.md](NB2-loom-code-cells.md)、
> [eikon-mode.md](../eikon-mode.md)、[block-frames.lisp](../../code/typesetting/clim/block-frames.lisp)、
> [engine.lisp](../../code/typesetting/engine.lisp)、
> [document-surface-paint.lisp](../../code/gui/clim-esa/document-surface-paint.lisp)、
> [code-cell-commands.lisp](../../code/gui/clim-esa/code-cell-commands.lisp)。

## 0. 一句话

把代码格画成现代 notebook cell：整宽圆角卡片，抬头有语言徽标、状态 chip 和可点击
“运行”；源码不再套第二层代码卡，输出按流带标签。

## 1. 现状

- NB1 的 `:code-cell` 外块没有自己的框；源码块仍画一层带 18px 语言抬头的代码卡，输出 `:code-output` 块没有框/标签。
- 运行入口只有 `C-c C-c` / M-x；运行状态只通过短暂消息显示，格头没有可点击按钮和
  持久状态。
- NB1 当时把“格头运行按钮/状态 chip”列为未承诺后续。

## 2. 设计与实现口径

- 排版：代码格占满内容宽；抬头 32px，卡片 padding 12px，控制高 22px，运行按钮宽
  52px。源码块在格内只保留文字，不再画自己的卡/抬头；输出块预留 20px 标签区。
- 卡片：圆角 10px、`chat-code` 底、`chat-code-border` 边、`overlay-shadow` 软阴影；
  抬头左侧语言 pill，右侧状态 chip 与“运行”按钮；颜色全部走 theme face，适配
  light/dark/contrast。
- 输出：每个 `:code-output` 块上沿细分隔条 + 中文流标签（输出/错误/跟踪/结果），
  颜色按 stream/trace/result/error 区分。
- 交互：复用 outer code-cell 的 block presentation；点击命中运行按钮矩形时由
  `code-cell-commands` 的点击 hook 聚焦窗格并入队，不改现有 `C-c C-c`。运行按钮
  几何由 typesetting 导出，GUI 命中与绘制共用一份常量。
- 状态：GUI 绘制时绑定代码格状态函数，读 NB1 的瞬态状态表（就绪/排队中/运行中/
  完成/错误/已取消/已有结果）；入队、开始、完成时刷新格头。导出没有瞬态表，显示
  “就绪”。
- 导出：格壳、语言徽标、输出标签与控件由共享 typesetting 绘制，SVG/PNG 也能得到
  同一视觉；点击只发生在 GUI。

## 3. 验收

- 离屏 frame：代码格显示整宽现代卡片；点击抬头“运行”能启动格，状态从运行中变完成
  并写入结果；运行/完成截图各一张。
- 默认 light、dark、contrast 主题不破配色；语言/状态/输出标签走 face。
- NB1 检查、NB2 Loom 检查、`make test`、`make test-fast`、`make doc-refs` 继续通过。

## 4. 记录

- 2026-12-24：立案（`in-progress`）。新增本页并在 [tasks/README.md](README.md) 登记。

## 5. 实现记录（2026-12-24）

**完成范围**：

- typesetting：新增 `:code-cell` 整宽卡片（圆角 10px、软阴影、`chat-code` 底）、
  32px 抬头、12px padding；嵌套在代码格里的源码 `:code` 块不再画第二层卡片和语言
  抬头。`:code-output` 增加 20px 标签区与按流分隔条。
- 抬头：左侧语言 pill；GUI 状态 chip（就绪/排队中/运行中/完成/错误/已取消/已有
  结果）；右侧“运行”按钮。点击经 block presentation、`code-cell-commands` 的
  block-click hook 和共享几何命中，聚焦窗格后入队；`C-c C-c` 不变。
- 状态刷新：GUI 绘制时绑定代码格状态函数；入队、开始、完成/拒绝时强制重绘（丢弃保留内容记录），运行中/完成的格头 chip 自动更新。
- 导出：格壳、语言、输出标签与控件由共享 typesetting 绘制；SVG/PNG 导出 smoke 通过
  （代码格文件可生成 `<svg>`，无错误注释）。点击只在 GUI 生效，导出中的控件是静态
  外观；瞬态状态在导出显示“就绪”。
- 新增 [check-code-cell-ui.lisp](../../dev/probes/check-code-cell-ui.lisp)：离屏 frame 中
  点击“运行”启动 `sleep` 格，验证 running/完成状态标签、运行态状态函数、结果 3；
  running/完成截图不靠探针强制重绘，确认格头 chip 会自动更新。

**主要改动**：

- [engine.lisp](../../code/typesetting/engine.lisp)：代码格/输出块布局、共享运行按钮
  几何、源码块去重框。
- [block-frames.lisp](../../code/typesetting/clim/block-frames.lisp)：代码格卡片、语言
  pill、状态 chip、运行按钮、输出标签。
- [box.lisp](../../code/typesetting/box.lisp)、
  [packages.lisp](../../code/typesetting/packages.lisp)：`block-box-stream` 与几何常量。
- [document-surface-paint.lisp](../../code/gui/clim-esa/document-surface-paint.lisp)：
  状态函数绑定。
- [document-block-actions.lisp](../../code/gui/clim-esa/document-block-actions.lisp)、
  [code-cell-commands.lisp](../../code/gui/clim-esa/code-cell-commands.lisp)：块点击
  hook、运行按钮命中、入队与刷新。
- [eikon-mode.md](../eikon-mode.md)：界面的当前口径。

**验证**：

- 新 UI 探针 10 项通过（含运行态状态函数）；NB1 模型 39、求值 49、frame 23 通过；Loom 16、frame 8 通过。
- `make test`：388 项核心检查、失败 0；`make test-fast`：539 项、失败 0。
- SVG/PNG 导出 smoke 通过；`make doc-refs` 通过。
- light/dark/contrast 三种主题各拍离屏截图并核对了卡片、语言/状态 chip、运行按钮与
  输出标签的可读性。
- 截图：`.scratch/code-cell-ui-running.ppm`、`.scratch/code-cell-ui-done.ppm`；
  主题对照：`.scratch/code-cell-ui-done-dark.ppm`、
  `.scratch/code-cell-ui-done-contrast.ppm`。

**说明/遗留**：

- 运行按钮与状态 chip 在导出中为静态外观，点击/瞬态状态仅 GUI。
- 只读页面的运行按钮仍显示，点击按现有能力检查拒绝并给消息；未做禁用态视觉。
- 未新增复制/清空/导出按钮；`run-all` 的 UI 未改。
- 验证期间 `eikonal.loom` 全包检查被 `loom` 仓库外部未提交改动
  （`src/integrate/definite.lisp` 括号不匹配）阻断；Loom 代码格探针 16/8 仍通过，
  本任务未改 `loom`。
