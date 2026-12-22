# CL3 CLIM 组件界面现代化

> 状态：`completed`（待效果确认；CL3.1/CL3.2/CL3.3 已落地）（2026-12-22 立案）。
> 来源：作者 2026-12-22 在确认 CLIM 现代组件缺口后指出「clim 的组件界面应该
> 现代化」，要求写进 tasks。
> 范围：把 eikonal.clim 核心 gadget / 菜单 / 对话框 / 标签页的视觉从旧的 3D 斜面、
> engraved label 和硬编码几何迁到统一的主题令牌与平面视觉；提供 light/dark/contrast
> 主题，并允许 eikonal 安装 CLIM 主题。只做视觉与主题分层，不新增控件。
> 不做：CL2 的新组件（tooltip/tree/grid 等）；搬 eikonal 的 chooser/ask/detail；
> 改事件、焦点协议或布局协议；引入 HTML/CSS/JS；做动画引擎；重写 SDL3 后端。
> 相关：[theming.lisp](../../../eikonal.clim/toolkits/clim/panes/theming.lisp)、
> [gadgets/concrete.lisp](../../../eikonal.clim/toolkits/clim/gadgets/concrete.lisp)、
> [menu-choose.lisp](../../../eikonal.clim/toolkits/clim/dialogs/menu-choose.lisp)、
> [notify-user.lisp](../../../eikonal.clim/toolkits/clim/dialogs/notify-user.lisp)、
> [accept-values-macro.lisp](../../../eikonal.clim/toolkits/clim/dialogs/accept-values-macro.lisp)、
> [tab-layout.lisp](../../../eikonal.clim/extensions/layouts/tab-layout.lisp)、
> [eikonal theme faces](../../code/theme/faces-builtin.lisp)、
> [chooser-card.lisp](../../code/gui/clim-esa/chooser-card.lisp)、
> [detail-pane.lisp](../../code/gui/clim-esa/detail-pane.lisp)、
> [CL2-modern-components.md](CL2-modern-components.md)、
> [CL1-clim-mechanism-return.md](CL1-clim-mechanism-return.md)。

## 0. 一句话

CLIM 的控件要有一套**统一的现代视觉语言**：语义颜色和尺寸令牌、平面表面、细边框、
克制的圆角、清楚的 hover/pressed/selected/focus/disabled 状态、统一排版；默认 light
现代主题，可装 dark/contrast，eikonal 通过桥接安装主题而不是让 CLIM 依赖
`eikonal.theme`。旧的 3D/斜面/engraved 画法退出默认路径。

## 1. 现状（2026-12-22）

### 1.1 颜色已经调平，但结构仍是旧的

- [theming.lisp](../../../eikonal.clim/toolkits/clim/panes/theming.lisp) 把
  `*3d-dark-color*`、`*3d-normal-color*` 等四个全局灰度调成了低对比的 flat 调色板，
  也定义了 `*flat-border-color*`、`*gadget-highlight-color*`、滚动条颜色；
  注释明确说主题抽象「以后再做」。
- 但 gadget 仍通过 `3D-border-mixin` / `draw-bordered-rectangle* :style :inset/:outset`
  画立体边，按钮禁用态走 `draw-engraved-label*`，大量行为直接读全局参数：
  [concrete.lisp](../../../eikonal.clim/toolkits/clim/gadgets/concrete.lisp) 的
  push-button、toggle-button、menu-button、list、option、slider、progress 各自
  硬编码颜色/间距/半径/几何。
- 输入区用 `effective-gadget-input-area-color` 的淡黄（`+lemonchiffon+`）；滑块
  是固定的 8px 圆钮加黑边；这些都不是现代控件语义。
- 颜色是加载时全局参数，没有**按 frame/port** 的解析，也没有 light/dark 协议；
  多窗口或主题切换只能改全局量。

### 1.2 menu-choose 已经有第二套「现代」视觉

- [menu-choose.lisp](../../../eikonal.clim/toolkits/clim/dialogs/menu-choose.lisp)
  已经是圆角卡片、药丸高亮、3px 预混伪阴影、sans-serif 标题和条目，
  但它用局部常量/局部 `compose-over` 逻辑，不经过 theming 令牌。
- 它已经在 eikonal 的深色主题下按 associated window 的背景取色；如果核心 gadget
  再开一套令牌，菜单不能成为第三个视觉系统。

### 1.3 eikonal 自己已经有现代卡片，但 CLIM 不认识

- eikonal.theme 有 `choice-card`、`choice-card-border`、`choice-selected`、
  `surface-1` 等 face，[chooser-card.lisp](../../code/gui/clim-esa/chooser-card.lisp)、
  [detail-pane.lisp](../../code/gui/clim-esa/detail-pane.lisp) 用圆角、细边、chip、
  selected pill 和主题语义色，已经是现代视觉。
- CLIM 核心 gadget 不知道这些 face；CL1 已确定 eikonal.theme 不整体搬进 CLIM。
  本任务需要的是 CLIM 自己的**通用主题令牌**，以及 eikonal 的可选桥接。

### 1.4 没有自动化视觉证据

- `eikonal.clim/test` 当前没有标准 gadget 的视觉/状态回归；eikonal 的 chooser /
  menu / ask 探针主要验证行为与个别像素，不覆盖标准 push-button、radio、slider、
  scrollbar、progress 的现代化样式。
- HiDPI 已有 SDL3/raster-image 的 scale 能力，新的圆角/阴影/焦点环必须用逻辑坐标
  和 CLIM 公开绘制 API，不能绕过后端。

## 2. 目标与非目标

目标：

- 一套 CLIM 拥有的主题令牌（颜色/尺寸/字体/状态），默认就是现代平面风格；
  支持 light、dark、contrast（至少前两者），可 per-frame/port 覆盖。
- 核心标准 gadget 全部消费同一套令牌：push/toggle/check/radio、list/option、
  text-field/text-editor、slider、scrollbar、progress、menu-button/menu、对话框；
  menu-choose 的现代卡片语言并入同一套令牌，而不是保留第三套常量。
- 状态语义统一：normal、hover/armed、pressed、selected、focused、disabled；
  状态通过现有 `gadget-active-p` / `gadget-armed-p` / `gadget-value` / pressed 状态
  派生，不建第二个状态真相。
- 视觉原则：flat 表面、1px 细边、克制的圆角、清楚的选区/焦点环、足够的对比度、
  不靠斜面/engraved 表达禁用；不把工具包做成大卡片网页。
- 不改变控件的交互行为、事件分派、焦点协议、布局协议和显式 `:foreground` /
  `:background` / `:text-style` 的优先权。
- 提供视觉回归探针（离屏 frame/raster），覆盖状态 × 主题 × 控件组。

非目标：

- 不实现 CL2 的新组件（tooltip、popover、tree、grid、picker 等）。
- 不搬 eikonal.theme / chooser-pane / detail-pane / ask-pane 进 CLIM；不把
  eikonal 的 face 名带进 CLIM core。
- 不改 SDL3 backend、设备能力、渲染算法；不引入 CSS/HTML/JS 或 Web 引擎。
- 不在本任务做动画/过渡引擎；focus 的可键盘到达性仍归 CL2 的可访问性横向项。
- 不一次性重排所有应用的控件尺寸；几何/间距变更单独成切片，先有令牌再改尺寸。

## 3. 主题与视觉设计

### 3.1 令牌模型

建议在 `eikonal.clim` 里引入轻量的主题对象/注册表（不是复制 eikonal.theme 的
Emacs 风格 face/variable 系统），令牌按语义分组：

- 颜色：
  `:surface`、`:surface-raised`、`:surface-sunken`、`:border`、`:border-strong`、
  `:text`、`:text-muted`、`:accent`、`:accent-hover`、`:accent-text`、
  `:selection-bg`、`:selection-fg`、`:focus-ring`、`:danger`、`:disabled-text`、
  `:input-bg`、`:shadow`、`:track`、`:thumb`。
- 尺寸：`:radius-control`、`:radius-surface`、`:border-width`、`:focus-ring-width`、
  `:control-height`、`:indicator-size`、`:spacing-xs/sm/md`、
  `:overlay-shadow-offset`。
- 文字：默认 UI text style/family；显式传入的 pane/gadget `:text-style` 优先。
  不假定 eikonal 的 `:ui`/`:fix` 族存在。

主题协议：

- 一个默认主题变量和命名主题注册表；`theme-for-pane` 依次解析显式 pane/frame 覆盖、
  port 覆盖、默认主题。具体 API 名在实现前定案，但必须有公开的安装/查询入口。
- `install-clim-theme`（或等价入口）改主题时，只让受影响 frame 的 gadget 失效并
  重画；不影响未 graft 的 pane，不重建应用状态。
- 显式 gadget 选项（`:background`、`:foreground`、`:text-style`、已有的
  `:border-color` 等）覆盖默认令牌；没有显式值时才读主题。
- 旧 `*3d-*` 参数只在 `eikonal.clim` 内部使用；迁移后按仓库无兼容门禁的规则可删，
  若仓库外还有引用再留 alias 并在任务记录里说明。

### 3.2 视觉语言

- 表面：普通控件是 `:surface`，浮层/菜单/对话框是 `:surface-raised`；浮层允许
  轻微预混阴影，普通控件不投阴影。
- 边框：默认 1px `:border`；hover/focus/selection 用 accent 色而非立体双色。
  圆角默认：控件 4–6px，浮层 8–12px；由令牌控制，不能写死在每个 gadget。
- 状态：
  - hover：轻微 accent 混色或 surface 提升；
  - pressed：更深一档 accent/表面；
  - selected：accent 混色底 + 高对比文字；
  - focus：可见焦点环（accent 2px + 偏移）；
  - disabled：统一降对比度/禁用文本令牌，不再用 engraved 位移；
  - error（能显示的控件）：danger 边框/文本。
- 控件具体：
  - push-button：flat 圆角按钮、文字居中；默认按钮用 accent 区分，不再 outset/inset。
  - toggle/check/radio：现代方形/圆形指示器 + 选中描边/填充；不使用带高光的圆珠。
  - list/option：行内 hover/selected pill；option 的箭头与菜单卡片风格统一。
  - text-field/text-editor：独立 input surface、细边、focus 边框/环。
  - slider：细轨道 + 圆钮，hover/pressed/focus 状态明确，去掉黑色硬描边。
  - scrollbar：细圆角 thumb，track 低对比，悬停/按下加深。
  - progress：圆角 track/填充，颜色走 accent。
  - menu/dialog/tabs：统一 `:surface-raised`、radius、shadow、selection token；
    menu-choose 的局部 radius/shadow/highlight 常量迁入主题。
- 排版：控件默认用主题 UI 字体；尺寸令牌控制 padding/control-height，但显式 text
  style 不覆盖；文本截断/换行行为不变。
- HiDPI/绘制：只用 CLIM 公开绘制 API（如 `draw-rounded-rectangle*`），坐标用逻辑
  像素；阴影/焦点环不得扩大 sheet 逻辑包围盒。

### 3.3 menu-choose 与 eikonal 的衔接

- menu-choose 仍是 CLIM 的现代菜单范本，但改为消费令牌：圆角、阴影、药丸高亮、
  标题/条目 ink 都从 `theme-for-pane` 取得；不再自己持有第二套颜色常量。
- eikonal 已定义的 face 不回搬；由 eikonal 在启用主题时把对应语义色/字体安装成
  CLIM 主题（桥接层属于 eikonal，CLIM 不知道 face 名）。桥接完成前，标准 gadget
  用 CLIM 默认主题，行为仍正确。
- eikonal 的 chooser-card/detail-pane 继续使用自己的 face；CLIM 视觉现代化不要求
  它们改成 CLIM 主题，也不让 CLIM 依赖 eikonal。

### 3.4 兼容与几何

- **行为不变**：事件、回调、按键、focus binding、gadget value、pointer 命中区域
  的逻辑语义不动；只改表面绘制。
- **几何分阶段**：CL3.1 保持现有 `compose-space` 计算（除了边框/圆角绘制在既有
  盒内完成）；CL3.2 再引入 control-height/spacing 令牌并改变默认 padding/尺寸。
  任何默认尺寸变化都要在记录里写出并配布局回归。
- 显式颜色/文字样式仍优先；用户自定义 pane 背景不能被主题无条件覆盖。
- 旧 gadget 的默认行为（例如 `menu-choose` 的 :filter/:description、accepting-values
  的键位、notify-user 的返回语义）不改。

## 4. 切片与验收（默认一次一个）

### CL3.1 主题令牌 + 核心控件平面化

- 引入 CLIM 主题对象/令牌和 `theme-for-pane` 解析；默认 light 现代主题。
- 迁移 push/toggle/check/radio/list/option/menu-button/progress 及
  menu-choose 的硬编码绘制颜色/斜面/engraved，改为令牌和 flat 状态。
- 验收：令牌解析/显式覆盖/theme-change 重画测试；离屏 raster/frame 截图覆盖
  normal/hover/pressed/selected/disabled；现有 menu-choose 探针
  （label/filter/description）与 eikonal chooser/ask 行为探针不回归；
  push-button 等 `compose-space` 数值不变。

### CL3.2 输入、范围控件、滚动条、 tabs 与对话框

- 迁移 text-field/text-editor、slider、scrollbar、tab-layout 头部、
  notify-user / accepting-values 的表面与按钮；消费同一主题令牌。
- 引入并启用 control-height/spacing/radius 令牌的几何效果；逐项记录默认尺寸
  变化。若 tab-layout 因旧实现无法干净接入，只记录其缺口并单列后续。
- 验收：状态截图、键盘/焦点回退行为、HiDPI scale 截图；eikonal 的
  menu-choose / ask / accepting-values 相关探针不回归。

### CL3.3 light/dark/contrast 主题、eikonal 桥接与视觉回归

- 补 dark/contrast 令牌集和可切换入口；eikonal 启用主题时安装对应 CLIM 主题
  （映射语义色/字体），不新增 eikonal→CLIM 之外的依赖方向。
- 视觉回归探针覆盖主题 × 状态 × 控件组；用离屏 SDL3 和 raster-image 两种设备
  验证；更新 CLIM 能力/主题文档。
- 验收：默认 light 与 eikonal dark 下的菜单/对话框与自绘卡片不再割裂；对比度
  和禁用态可读；SDL3 真实窗口效果仍以作者验收为准。

## 5. 边界与归属

- CLIM 拥有**控件视觉机制和令牌**；eikonal.theme 仍拥有应用命名 face/主题文件。
  两者通过可选桥接层连接，不反向依赖。
- CL2 负责“缺的组件类型”，CL3 负责“已有组件的视觉与主题化”；不要在 CL3 里
  顺手造 tooltip/tree/grid，也不要在 CL2 里复制一套令牌。
- 不动 `eikonal.focus` 导出；如果画 focus ring 需要现有焦点 API 查询不到的状态，
  先列缺口，不在本任务为了视觉新增公开导出。
- 可访问性：CL3 至少保证颜色对比、焦点可见、禁用态可辨；完整键盘可达/语义
  归 CL2 横向验收。

## 6. 待确认

- 是否保留一个经典 3D 主题作为选项（默认切换为现代主题）；推荐不保留，历史可
  从 git 恢复。
- control-height/spacing 的默认尺寸取哪一档（CL3.2 开始，需作者看图确认）；
- tabs 是否纳入本任务（tab-layout 是扩展且 eikonal 未用）；推荐先接入令牌，
  不重写交互；
- eikonal 桥接的安装点（theme 启用/停用 → CLIM 主题安装；由 eikonal 侧拥有）；
- 动画/过渡是否以后做（本任务明确不做）。

## 7. 记录

- 2026-12-22：立案为 `design`；只完成视觉/主题/切片设计，未改生产代码。
- 2026-12-22：CL3.1 落地。`toolkits/clim/panes/theming.lisp` 新增 `clim-theme`
  对象/注册表、light 主题令牌、`pane/frame/port -> default -> light` 解析与只重画
  受影响 frame 的安装入口；`toolkits/clim/frames/public-api.lisp` 提供公开
  `define-theme`/`find-theme`/`install-theme`/`theme-p`/`theme-value`/
  `current-theme`/`theme-color`/`theme-size`。`concrete.lisp` 的 push/toggle/
  check/radio/list/option/menu-button/progress 改用令牌与
  `draw-gadget-control`（圆角平面、细边、选中 accent、禁用文字），`menu-choose`
  的圆角/阴影/高亮改用令牌（深色窗口仍按背景亮度回退）。`3D-border-mixin`
  的 flat 边框也读主题 border。`compose-space` 数值未改。验证：
  `dev/probes/check-clim-theme-widgets.lisp` 13/13（令牌解析、显式 :background
  优先、pane/frame/port 覆盖顺序、theme-change 重画 diff=20846、状态快照写出
  `.scratch/clim-theme-{normal,hover,pressed,selected,disabled,changed}.ppm`）；
  `eikonal.clim/test` 2264/2264；`make test`（388，0 失败）与 `make smoke` 通过；
  `check-menu-filter` 6/6、`check-menu-label` 12/12、`check-clim-capabilities`
  20/20、`check-theme-fonts` 26/26。`check-clim-internals.lisp` 改为报告已记录的
  非 GUI/测试例外（54 项），unexpected=0；`check-clim-repaint-contract.lisp` 仍
  因既有 `document-surface-repaint.lisp` 的 `with-output-recording-options` 静态
  命中失败（非本切片改动）。CL3.2（输入/范围/滚动条/tabs/对话框）与 CL3.3
  （dark/contrast、eikonal 桥接、视觉回归）未开工。
- 2026-12-22：CL3.2 落地（表面/令牌；默认几何未改）。`input-editor/gadgets.lisp`
  的 text-field/text-editor 增加 input surface、焦点边框与 selection token；
  `concrete.lisp` 的 slider/scrollbar 改用 track/thumb/accent 令牌与圆角轨道；
  `extensions/layouts/tab-layout.lisp` 头部改用 border/surface/selection token；
  `dialogs/accept-values-mixin.lisp` 的按钮壳与 `dialogs/dialog-views.lisp` 的
  输入壳改用 surface/input/selection token；`menu-choose` 的菜单项间距接
  `:spacing-xs`，slider/scrollbar 轨道接 `:radius-control`。控制高度/间距的默认
  尺寸未改（`:control-height` 令牌已备，但默认档位仍按设计 §6 待作者看图确认），
  故 append 的布局几何回归仍需作者确认。验证：`check-clim-theme-widgets`
  13/13（frame 现含 text-field/text-editor/slider/thin-scroll-bar，状态快照已更新）；
  `check-document-scrollbar-gadget` 5/5、`check-av-pane` 5/5、
  `check-text-pane-focus` 24/24、`check-menu-label` 12/12、`check-menu-filter`
  6/6、`check-clim-capabilities` 20/20、`eikonal.clim/test` 2264/2264、
  `make test`（388，0 失败）与 `make smoke` 通过。tab-layout 头部已迁移但还没有
  专用视觉探针（eikonal 默认不使用 tabs）；CL3.3 仍未开工。
- 2026-12-22：CL3.3 落地。CLIM 新增 `:dark`/`:contrast` 主题令牌集；eikonal
  `theme.lisp` 增加 face→CLIM token 桥接（surface/text/border/accent/selection/
  shadow/track/thumb、UI `:text-style` 令牌），主题切换时同时安装到当前 frame 与
  port，弹出菜单/对话框等独立 frame 也继承当前配色。视觉回归：
  `check-clim-theme-widgets` 16/16（light/dark/contrast 离屏快照
  `.scratch/clim-theme-{light,dark,contrast}.ppm`、raster-image 设备令牌像素校验）；
  新增 `check-eikonal-clim-theme-bridge.lisp` 12/12（dark/contrast/light 的
  surface/text/text-style 与 eikonal face 对齐，frame/port 双安装）。
  `check-theme-fonts` 26/26、`check-topbar-hover` 4/4、
  `check-topbar-hover-repaint` 5/5、`eikonal.clim/test` 2268/2268、
  `make test`（388，0 失败）与 `make smoke` 通过。仍待作者看图确认：
  `:control-height`/spacing 默认尺寸变更（本轮未改默认几何）；tab-layout 头部已
  令牌化但无专用视觉探针；CLIM gadget 的文字仍跟随 pane/gadget 的 `:text-style`，
  `:text-style` 主题令牌已提供但尚未强制覆盖显式样式。
