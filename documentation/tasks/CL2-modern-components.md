# CL2 CLIM 现代组件缺口（Web 控件对照）

> 状态：`completed`（CL2.1–CL2.4 均已实现，待效果确认；tabs 增强与 date/time/color/file picker 作为后续可选）（2026-12-22 立案）。
> 来源：作者 2026-12-22 问「clim 还缺哪些现代浏览器常用组件」；对照现有 gadget /
> dialog / layout 后确认清单，要求写进 tasks。
> 范围：盘点 eikonal.clim 已有的经典控件和缺失的现代 Web UI 组件，确定优先级、
> 归属和首批候选。本页先做缺口与边界设计，不承诺一次补齐所有组件。
> 不做：把 eikonal 应用层的 chooser-pane / ask-pane / detail-pane / smex / dired /
> fold / document surface 搬进 CLIM；把所有 Web 组件一股脑塞进 core；重复实现已有
> tab-layout；改 SDL3 后端或引入 HTML/CSS/JS 浏览器引擎。
> 相关：[gadgets/abstract.lisp](../../../eikonal.clim/toolkits/clim/gadgets/abstract.lisp)、
> [gadgets/concrete.lisp](../../../eikonal.clim/toolkits/clim/gadgets/concrete.lisp)、
> [menu-choose.lisp](../../../eikonal.clim/toolkits/clim/dialogs/menu-choose.lisp)、
> [notify-user.lisp](../../../eikonal.clim/toolkits/clim/dialogs/notify-user.lisp)、
> [tab-layout.lisp](../../../eikonal.clim/extensions/layouts/tab-layout.lisp)、
> [composition.lisp](../../../eikonal.clim/toolkits/clim/panes/composition.lisp)、
> [graph-formatting.lisp](../../../eikonal.clim/toolkits/clim/extended-output/graph-formatting.lisp)、
> [clim-capabilities.md](../../../eikonal.clim/documentation/clim-capabilities.md)、
> [CL1-clim-mechanism-return.md](CL1-clim-mechanism-return.md)、
> [MC1-multilevel-chooser.md](MC1-multilevel-chooser.md)、
> eikonal 侧参照：[chooser-pane.lisp](../../code/gui/clim-esa/chooser-pane.lisp)、
> [gui-layout.lisp](../../code/gui/clim-esa/gui-layout.lisp)、
> [detail-pane.lisp](../../code/gui/clim-esa/detail-pane.lisp)、
> [smex](../../code/smex/eikonal.smex.asd)。

## 0. 一句话

CLIM 的**经典单控件**基本够用（按钮、勾选、单选、滑杆、文本框、列表、菜单、进度、
滚动条等），缺的是现代 Web UI 的**组合型/浮层型/数据型**组件：通用 overlay 与
feedback 壳、搜索式输入、树形/披露、交互式数据网格、反馈小件和可访问性语义。
`tab-layout` 已有扩展但偏旧；date/time/color/file picker 更适合作为应用层或可选
扩展，不先塞进 core。

## 1. 现状（2026-12-22）

### 1.1 CLIM 已经有的

- 基础 gadget（[abstract.lisp](../../../eikonal.clim/toolkits/clim/gadgets/abstract.lisp)、
  [concrete.lisp](../../../eikonal.clim/toolkits/clim/gadgets/concrete.lisp)）：
  `push-button`、`toggle-button`、`check-box`、`radio-box`、`slider`、
  `progress-bar`、`scroll-bar`、`text-field`、`text-editor`、`list-pane`、
  `option-pane`、`menu-button`、`menu-bar`、`box-adjuster-gadget` 等。
- 对话框/选择：`menu-choose`（[menu-choose.lisp](../../../eikonal.clim/toolkits/clim/dialogs/menu-choose.lisp)）、
  `accepting-values`/`accept-values-pane`、`notify-user`。
- 输出与布局：`formatting-table`/`table-pane`/`grid-pane`
  （[composition.lisp](../../../eikonal.clim/toolkits/clim/panes/composition.lisp)）、
  graph formatting 的 `tree-output-record`、`box-adjuster-gadget`、rack/scroll pane、
  `sheet-overlay-mixin`/`overlay-pane`、decoration 层。
- 标签页：`tab-layout` 扩展已在
  [tab-layout.lisp](../../../eikonal.clim/extensions/layouts/tab-layout.lisp)，但不在
  主入口默认路径里，eikonal 目前也没有使用；它是老式 tabs，不是现代可关闭/重排/
  拖动的标签栏。
- 指针说明：有 `pointer-documentation-pane`，但它是指针说明区，不是跟随指针的
  tooltip/popover。

### 1.2 eikonal 应用层已有、但 CLIM 没有的参照

- `chooser-pane` / `chooser-card`：可过滤的非阻塞选择卡（在
  [chooser-pane.lisp](../../code/gui/clim-esa/chooser-pane.lisp)）；
- `ask-pane`：应用级表单/对话框（[gui-layout.lisp](../../code/gui/clim-esa/gui-layout.lisp)）；
- `detail-pane`：上列表下详情宿主（[detail-pane.lisp](../../code/gui/clim-esa/detail-pane.lisp)）；
- `smex`：命令选择器；dired：应用级文件浏览；`eikonal.fold`：应用级折叠；
  document surface：应用级富文本/文档视图。

这些依赖 eikonal.focus、theme、document 或应用状态，不能直接当作 CLIM 通用组件；
它们是新组件的 UX 参照和潜在客户，不是本任务要搬的代码。

### 1.3 既有约束

- `eikonal.focus` 导出面冻结在 442；新增组件优先复用现有焦点/拾取 API，确需新
  导出必须单独记录并更新基线。
- CLIM 不依赖 eikonal.document/focus/theme/chat；新组件只能接受通用内容/protocol，
  由调用方提供 document/theme 的适配。
- 单层/旧 gadget 与 chooser 行为不能被新组件改变；GUI 变化需离屏 frame 证据。
- `tab-layout` 已存在，先评估扩展它，不重复造第二套标签页。

## 2. 目标与非目标

目标：

- 按「现代 Web 组件」清单列出缺口、现有基础、优先级和归属，避免把应用层组件
  误当 CLIM 机制。
- 明确首批可做的通用机制：overlay/feedback 壳、搜索式输入、树/披露、交互数据
  网格、反馈小件；可访问性作为每个新组件的验收项，不最后补。
- 新组件保持 document 无关、后端无关，优先使用现有 sheet/overlay/focus/layout
  协议。
- 先做窄而可复用的壳与协议；具体视觉/内容由调用方或主题决定。

非目标：

- 不复制 Bootstrap/浏览器全部组件；不做浏览器引擎、HTML/CSS/JS 解释器。
- 不把 eikonal 现有的应用层组件整体搬入 CLIM。
- 不先做 date/time/color/file picker 等专用高交互控件；这类先看是否有第二个
  消费者和可接受的实现边界。
- 不改 SDL3 后端、事件循环、焦点协议或现有 gadget API 的默认行为。
- 不把无障碍做成一个孤立任务；没有角色/名称/键盘语义的组件不算完成。

## 3. 缺口矩阵与归属

| 类别 | 缺的现代组件 | 现在的基础 | 归属/优先级 |
| :--- | :--- | :--- | :--- |
| 通用浮层与对话框 | tooltip、popover/hover-card、toast/snackbar、drawer/offcanvas、标准右键 context menu、通用 modal 壳（遮罩/标题/任意内容/按钮行/Esc-Enter/focus trap） | `sheet-overlay-mixin`/`overlay-pane`、decoration、`menu-choose`、`notify-user`、`accepting-values`、eikonal overlay host | **P0，CLIM extension**；先做共同的定位/层级/焦点/关闭/超时语义 |
| 搜索式输入 | combobox/autocomplete/datalist、可编辑下拉、tag/chip 多值输入、表单内联校验/错误状态 | `text-field`/`text-editor`、`option-pane`、`menu-button`、输入编辑补全；eikonal `chooser-pane` | **P1，CLIM input extension**；搜索/过滤与通用候选协议，不绑定 document |
| 层级/披露/导航 | 交互式 tree view（展开/折叠/键盘/懒加载/多选）、accordion/details、breadcrumb、pagination、stepper/wizard、sidebar/nav | `tree-output-record`/graph formatting 只绘制；`eikonal.fold` 是应用层；pane 组合可拼 | tree view/accordion **P1**；breadcrumb/pagination/stepper/sidebar **P2 应用组合**，不必 core |
| 数据展示 | 交互式 data grid（排序、列宽、粘性表头、行选择、内联编辑、过滤）、通用虚拟列表 | `formatting-table`/`table-pane`/`grid-pane` 是静态布局；`list-pane` 普通行；eikonal `picker-model` 有应用层虚拟化 | **P1/P2，CLIM extension**；先定义 item/column/编辑/选择协议，避免做成 eikonal 专用表 |
| 标签页 | 可关闭/重排/拖动的现代 tab bar | `tab-layout` 扩展已有（未默认使用、eikonal 未用） | **P2**：先评估/扩展既有 tab-layout，不新建重复系统 |
| 专用输入 | date/time picker、color picker、file picker | CLIM 无专用 gadget；eikonal 用 dired/theme 覆盖局部 | **P2/P3**：应用层或可选扩展优先；file picker 可先用 pane 组合 |
| 反馈小件 | spinner、skeleton/placeholder、badge/chip、alert/banner、empty state | 只有 `progress-bar`；eikonal 视觉 token 是应用层 | **P2**：overlay/feedback 壳之后再做，保持主题无关的默认样式 |
| 布局/交互 | 通用 resizable splitter/dock、可记忆尺寸的 pane、响应式断点 | `box-adjuster-gadget`、rack/layout protocol、manual rack 部分具备 | **P2**：先补 splitter/dock 的最小协议；响应式不是核心控件 |
| 可访问性（横向） | 角色/名称/描述、键盘焦点顺序、屏幕阅读器语义、错误关联 | 有 focus API，但没有 Web/ARIA 式可访问性树 | **横切验收**：每个新组件必须定义键盘可达、焦点可见、标签/描述和状态语义 |

补充判断：

- **context menu** 可用现有 menu-choose / presentation 自己做，但缺一个“右键定位 +
  锚点 + 关闭”的通用壳；先和 tooltip/popover 一起做。
- **modal** 不重复造 `accepting-values`/`notify-user` 的表单逻辑；通用壳只提供
  容器、遮罩、按钮/焦点/关闭语义，内容和校验由调用方。
- **file picker** 不是 CLIM 必须拥有的通用机制；eikonal 的 dired 是应用层对象，
  先不要把 dired 移植成 gadget。
- **tabs** 的缺口是“现代交互和样式”，不是从零实现；先读 tab-layout 的测试和
  设计再决定扩展还是新 extension。

## 4. 首批方向（建议顺序）

### CL2.1 通用 overlay / feedback 壳（P0，先设计再实现）

- 一个通用定位/层级协议：锚点、首选方向、翻转/夹紧到父区、z-order、关闭条件、
  焦点回退；复用现有 overlay/decoration，不新建事件循环。
- 在其上提供最小壳：tooltip、popover、toast、modal dialog；内容由调用方提供
  pane/函数，主题和内容策略不进入壳。
- 验收重点：ESC/点击外部/超时/重新定位/焦点恢复/多层叠加/窗口 resize 的行为；
  纯层几何测试 + 离屏 frame 探针；已有 chooser/ask-pane 不受影响。

### CL2.2 搜索式输入与多值输入（P1）

- 可嵌入的搜索式下拉（输入过滤、候选列表、键盘选择、当前值展示）和
  tag/chip 多值输入；复用 text-field/菜单/键盘协议，不绑定 eikonal 的 chooser。
- 明确候选 source、异步刷新、清除/禁用/空结果和校验错误的接口。

### CL2.3 树/披露与数据网格（P1/P2，分别评估）

- tree view/accordion：先确定 item 节点协议、展开状态由谁持有（组件 vs 调用方）、
  键盘与懒加载，再决定是否是通用扩展。
- data grid：先定列模型/排序/选择/编辑/虚拟化边界；不要先做视觉，避免复制
  formatting-table 的职责。

### CL2.4 反馈小件、tabs、专用 picker、布局（P2/P3）

- spinner/skeleton/badge/alert/empty-state 与 overlay 壳共享生命周期即可；
- tabs 先在 tab-layout 上做评估和交互缺口清单；
- date/time/color/file picker 需要单独判断消费者和归属；
- splitter/dock 先补最小通用协议，响应式布局不进入 core。

## 5. 设计与验收不变量

- **依赖**：eikonal.clim 不依赖 eikonal.*；组件接收 generic items/source/pane，
  不认 document、node、eikonal.theme face、focus context。
- **焦点**：新组件不能私建焦点/事件循环；复用现有 input focus / overlay / focus
  回退；不新增 `eikonal.focus` 导出，确需时单独改 baseline。
- **分层**：overlay/feedback 壳、输入控件、树/网格、专用 picker 分开实现；一个
  组件不同时承担文档模型、主题和布局职责。
- **兼容**：已有 gadget 的默认行为/像素不变；tab-layout 先评估再动。
- **可访问性/键盘**：每个组件交付前至少写清焦点入口、离开、Esc/Enter、标签/状态
  和禁用态；没有键盘路径的“现代组件”不算完成。
- **验证**：纯层测试 + 离屏 frame 证据；涉及 eikonal 使用方时，chooser/ask/detail
  等现有探针不回归。

## 6. 已定与待确认

已固定：

- 本任务不搬 eikonal 应用层组件；它们只做 UX 参照/未来客户。
- tabs 先复用/评估 `tab-layout`；date/time/color/file picker 不先进入 core。
- 先做 overlay/feedback 通用壳，之后才是搜索输入、树/网格和小件。
- 可访问性是每个组件的横切验收项，不做最后补丁。
- CL2.1 overlay 壳只提供容器/生命周期/焦点回退；不提供 modal 默认按钮行或
  focus trap。Enter/acceptance、标签/状态、禁用态由内容 pane 负责，已在
  `overlay-shell.lisp` 的键盘/焦点合同里写明。

待确认（不阻塞 CL2.1 的设计）：

- 哪些组件是作者真正会使用的，需要先删去纯“清单齐全”项；
- tree/grid 的状态由组件持有还是调用方持有（影响 API 与文档模型边界）；
- 是否接受 tabs 作为 extension 增强而非 core；picker 是否作为独立可选包；
- 无障碍的验收粒度（键盘可达/标签/状态即可，还是还要屏幕阅读器桥接）。

## 7. 记录

- 2026-12-22：立案为 `design`；只记录组件缺口、优先级和边界，未改生产代码。
- 2026-12-22：CL2.1a 定位协议 + 非阻塞 overlay shell 生命周期落地。
  `eikonal.clim` 新增 `toolkits/clim/frames/overlay-shell.lisp`（core frames，
  `public-api` 之后）并导出 `overlay-anchor-rectangle`、`overlay-position`、
  `overlay-shell`、`show-overlay-shell`、`hide-overlay-shell`、
  `reposition-overlay-shell`、`overlay-shell-active-p`。
  - 定位协议：父/锚点矩形、`overlay-anchor-rectangle`（支持 sheet、region、
    `(x1 y1 x2 y2)`、`:parent` 与四角关键字），`overlay-position` 支持
    `:below/:above/:right/:left/:center`、gap/margin/align，先尝试首选方向，
    再翻转/夹紧，返回 `(x y actual-direction fits-p)`。
  - 非阻塞 shell：`overlay-shell` 是带 `sheet-overlay-mixin` 的单内容
    composite pane，`show-overlay-shell` 只接受已 graft 的多子 pane 作为父，
    负责 adopt、按内容/显式尺寸定位、`raise-sheet`（z-order）、可选焦点捕获和
    超时；`hide-overlay-shell` 摘除、回退焦点、清 active 并调用 `on-close`；
    `reposition-overlay-shell` 供锚点/父窗格 resize 后重算。超时用现有
    function-event 队列，并复用内部 `frame-wakeup-event` 唤醒空闲 frame；
    Escape 通过现有 `handle-event` 的 `:escape` 关闭，不新增事件循环。
  - 验证：`eikonal.clim/tests/overlay-shell.lisp` 51 项全过（定位翻转/夹紧/
    水平/居中、锚点关键字/坐标表、shell 默认 compose 与拒绝未 graft 父）；
    新增离屏 frame 探针 `dev/probes/check-clim-overlay-shell.lisp` 15/15：
    show parent/active/graft、右上角定位 (432 8 632 108)、show 焦点、0.3s 超时
    关闭 + on-close + 焦点回退、多层 z-order、隐藏下层不影响上层、Escape 关闭、
    sheet 锚点移动后 reposition (300 238)、子宿主 400→500 宽 resize 后
    reposition (292 8 492 108)。CLIM 全量测试 2319/2319；eikonal `make test`
    388/0。
  - 当时未做（后续 CL2.1b 已补）：click-outside 关闭、阻塞/遮罩层、scrim、
    tooltip/popover/toast/modal 默认子类。
- 2026-12-22：CL2.1b 点击外部/阻塞 scrim 与四个默认子类落地。
  - `overlay-scrim`：全父区、透明背景的捕获层，可设置 `:INK`；点击时若 owner
    的 `close-on-outside-click-p` 为真则关闭 owner，否则在 `blocking-p` 下吞掉
    点击但不关闭。`show-overlay-shell` 在 `blocking-p` 或
    `close-on-outside-click-p` 时创建 scrim，先 raise scrim 再 raise shell；
    `hide-overlay-shell` 同时摘除；`reposition-overlay-shell` 同步 resize scrim。
  - 默认子类：`tooltip-shell`（无 scrim/焦点，timeout 4s，align :center）、
    `popover-shell`（click-outside 关闭，取焦点，无 timeout）、
    `toast-shell`（右上角锚点、timeout 4s、无 scrim/焦点）、`modal-shell`
    （居中、blocking、取焦点、无 timeout、半透明黑色 scrim）。
  - 验证：纯层测试 68 项全过（新增子类默认值 17 项）；离屏探针 24/24，新增
    click-outside scrim 全父区 (0 0 640 480)、scrim 位于 shell 之下、点击 scrim
    关闭并摘除、blocking-p 吞点击不关闭、modal 居中 (220 190 420 290)、modal
    scrim 带非透明墨色、modal scrim 吞点击、modal 隐藏摘除 scrim。CLIM 全量
    2336/2336；eikonal `make test` 388/0、`make smoke` 通过。
  - 当时仍未做（后续 CL2.1c 已补 parent resize 自动通知）：交互内容 focus
    trap；click-outside 当前吞掉首次点击，未做“关闭后继续把点击传给下层”；
    半透明 scrim 尚未做逐像素视觉对比（只有结构/墨色检查）。
- 2026-12-22：CL2.1c parent resize 自动重定位。`show-overlay-shell` 把 active
  shell 登记到弱键表 `*overlay-shell-parents*`，`hide-overlay-shell` 注销；
  `(setf sheet-region) :after` 对 `sheet-multiple-child-mixin` 重新定位登记的
  shell，并同步其 scrim。探针 24/24；子宿主 400→500 宽时不再手动调用
  `reposition-overlay-shell`，位置自动从 (192 8 392 108) 变为 (292 8 492 108)。
  CLIM 全量 2336/2336；eikonal `make test` 388/0。当时仍未定：是否提供交互
  focus trap（后决定只提供容器）；仍未做：click-outside 关闭后的点击穿透、
  半透明 scrim 的逐像素视觉对比。
- 2026-12-22：CL2.1 收口为 `completed`（待效果确认）。几何、shell 生命周期、
  scrim/点击外部、四个默认子类、parent resize 自动重定位均已实现；纯层 68/68、
  离屏探针 24/24、CLIM 2336/2336、eikonal `make test` 388/0、`make smoke` 通过。
  键盘/焦点合同已写入 `overlay-shell.lisp`：`:focus-p`/`:focus-sheet` 为入口，
  Esc/`hide` 为离开并回退焦点，Enter/acceptance、标签/状态、禁用态由内容 pane
  负责；不提供默认按钮行或 focus trap。遗留说明：click-outside 当前吞掉首次点击、
  未把点击继续下传；半透明 scrim 目前只有结构/墨色检查，未做逐像素视觉对比。
  下一步进入 CL2.2。
- 2026-12-22：CL2.2a 搜索式输入/标签输入模型层落地。新增 `eikonal.clim`
  core `input-editor/searchable-input.lisp`（`gadgets` 之后）并导出候选/搜索/
  标签 API：
  - 候选协议：`candidate` 类（label/value/disabled-p）与字符串/任意对象的
    默认方法；`candidate-source`（items/filter/limit/async-p/search-function）；
    `candidate-source-search` 默认大小写不敏感子串过滤、limit；
    `candidate-source-start-search`/`cancel-search` 为同步返回与异步请求令牌
    留口，错误走 `on-error`，不把 provider 错误抛给调用方。
  - `searchable-input` 状态：query/candidates/selected-index/value/value-label、
    open/loading、调用方校验 `error` 与 provider `search-error` 分离、
    disabled、allow-custom-value、auto-select-first、limit、generation/request。
    函数：open、close（可恢复 query 到 value-label）、set-query（可顺带打开）、
    refresh、select-next/previous（跳过 disabled、不环绕）、select-candidate、
    accept（选中候选或自定义值）、clear、set-value、set-error、status
    （:disabled/:closed/:loading/:error/:empty/:ready）。异步回调按 generation
    丢弃过期结果，关闭/刷新取消上一请求。
  - `tag-input` 状态：values/query/separators/allow-duplicates/validator/
    error/disabled/on-change；add（trim、重复/校验错误）、remove、set-query、
    commit（按分隔符切分、有效标签追加、失败部分留在 query、只报第一个错误、
    一批只通知一次）、clear。标签当前为字符串。
  - 键盘合同已写进文件头：搜索输入用 query/Up-Down/Enter/Escape；标签输入用
    separator/Enter 提交、空 query 上 Backspace 删末项、chip remove 走
    `tag-input-remove`。本切片未建可视化 pane，也未接 frame。
  - 验证：新增 `tests/searchable-input.lisp` 100 项全过；CLIM 全量
    2436/2436；eikonal `make test` 388/0、`make smoke` 通过。
  - 当时遗留（CL2.2b 已补搜索 pane、键盘/指针映射、状态可视化、离屏探针和
    on-update 接线）：可嵌入文本输入/pane、当前值/空/加载/错误状态可视化、
    离屏 frame 探针、标签 pane、异步回调线程 marshalling、标签候选建议、
    焦点/无障碍细节。
- 2026-12-22：CL2.2b 搜索式输入 pane 落地。新增
  `eikonal.clim` core `frames/searchable-input-pane.lisp`（`overlay-shell` 之后）
  并导出 `searchable-input-pane`、`searchable-input-pane-search-state`、
  `searchable-input-pane-source`、`searchable-input-pane-row-height`、
  `searchable-input-pane-max-rows`、`searchable-input-pane-min-dropdown-width`、
  `searchable-input-pane-open`、`searchable-input-pane-close`、
  `searchable-input-pane-refresh`。
  - pane 继承 `text-field-pane`，保留文本编辑/光标/粘贴；模型
    `searchable-input` 提供过滤、选中、校验/搜索错误和异步 generation。候选
    列表由非阻塞 `overlay-shell` 承载，pane 沿父链找最近
    `sheet-multiple-child-mixin` 作为宿主，锚定文本框、默认下方翻转，候选行
    高/最大行数可配；当前值与 query 在文本框中显示。
  - 键盘：Up/Down 打开/移动（跳过 disabled），Enter 提交选中或自定义值，
    Escape 关闭并恢复 value-label；文本编辑命令触发 query 同步并打开。指针：
    点击文本框聚焦并打开，点击候选行按可见窗口映射选择并提交；焦点离开时
    取消下拉。候选 pane 绘制 loading/empty/error/disabled 状态与选中高亮。
  - 异步：设置模型的 `on-update` 回调，异步结果/错误到达后刷新下拉；回调
    目前在调用线程上更新 UI，线程 marshalling 仍待调用方处理。
  - 验证：新增离屏探针 `dev/probes/check-clim-searchable-input-pane.lisp`
    12/12（graft/focus、输入过滤并打开、下拉位置 (20 46 320 132)、Down 选择、
    Enter 提交 beta、显式 query reopen、Escape 恢复、指针选第三项 gamma、
    焦点丢失关闭、点击输入框重开、程序化关闭）。模型测试 102 项（新增
    on-update 2 项）；CLIM 全量 2438/2438；eikonal `make test` 388/0、
    `make smoke` 通过；CL2.1 离屏探针 24/24 回归。
  - 当时遗留（后续 CL2.2c 已补标签 pane）：标签/芯片输入 pane 与键盘映射；
    仍待：搜索下拉的 click-outside 关闭（当前非阻塞，依赖焦点离开/ESC）、
    候选滚动条/鼠标滚轮、异步线程 marshalling、主题/无障碍标签/状态、
    应用层接入示例。
- 2026-12-22：CL2.2c 标签/芯片输入 pane 落地。新增
  `eikonal.clim` core `frames/tag-input-pane.lisp` 并导出 `tag-input-pane`、
  `tag-input-pane-state`、`tag-input-pane-refresh`。
  - 结构：`tag-input-pane` 是 `vrack-pane`，纵向叠一个 chip strip
    application-pane 和一个 `text-field-pane` 子类；chip strip 根据 tag 宽度
    计算矩形并绘制标签 + `x` 关闭区，pointer press 命中关闭区调用
    `tag-input-remove`。当前 chip strip 固定一行高，超出宽度的标签裁剪；
    wrapping/滚动待做。
  - 键盘：分隔符（`:separators`，默认逗号）提交当前 query 且不插入分隔符；
    Enter 提交非空 query；空 query 上 Backspace 删除最后一个 tag；普通
    Backspace 仍由文本输入编辑器删字符。validator 失败时失败部分留在 query
    且 `tag-input-error` 保留；`on-change` 回调刷新 chip strip 并同步 query。
  - 验证：新增离屏探针 `dev/probes/check-clim-tag-input-pane.lisp` 9/9
    （vrack 与子 pane graft、chip strip 在 query 字段上方、逗号/分号提交、
    validator 失败保留 bad、普通 Backspace 清 query、空 query Backspace 删
    最后 tag、chip 关闭区点击删除）。模型/搜索 pane 回归：CLIM 全量
    2438/2438；eikonal `make test` 388/0、`make smoke` 通过；搜索 pane 12/12、
    标签 pane 9/9、CL2.1 overlay 24/24。
  - CL2.2 收口为 `completed`（待效果确认）。剩余非阻塞项：搜索下拉的
    click-outside 关闭、候选滚动/鼠标滚轮、异步回调线程 marshalling、主题/
    无障碍标签与状态细节、应用层接入示例；标签 strip 的 wrapping/滚动未做。
- 2026-12-22：CL2.3a 树/披露模型与 pane 落地。新增
  `eikonal.clim` core `frames/tree-view.lisp`。
  - 协议决策：`tree-node` 提供 label/children/children-known-p/expandable-p/
    disabled-p/key/data/loader；展开状态归 `tree-view` 持有（按
    `tree-node-key` 存在 hash table），节点可在多个 view 间共享而各自展开。
    loader 首次展开时同步取子节点并缓存；loader 错误存入 `tree-view-error`。
    字符串/任意对象有叶节点默认方法，自定义节点可覆盖协议。
  - 模型：`tree-view-visible-rows` 按展开状态扁平化成
    `tree-view-row`（node/depth/parent）；选择跳过 disabled，支持
    next/previous/first/last/parent/first-child；折叠包含选中子节点的分支时
    选中回退到折叠节点；`tree-view-activate` 有 `on-activate` 回调时调用回调，
    否则 toggle。`on-change` 在展开/折叠/选择变化时通知。
  - pane：`tree-view-pane` 使用 application-pane，按行绘制展开标记/缩进/标签/
    选中高亮，支持 Up/Down/Left/Right/Home/End/Enter/Space；`max-visible-rows`
    与 `scroll-offset` 保持选中行可见；pointer 标题区选择、标记区 toggle，
    pointer-scroll 调整偏移。当前选择只允许当前可见节点，隐藏节点需先展开祖先。
  - 验证：新增 `tests/tree-view.lisp` 69 项（协议、可见行/深度/parent、选择与
    disabled、懒加载一次/空/错误、view 独立展开、回调、叶节点）；新增离屏探针
    `dev/probes/check-clim-tree-view.lisp` 16/16（graft、Down/Up、Right 展开、
    三行视口滚动、Left 折叠/父节点、懒加载一次、Enter 激活、pointer 选中/
    展开）。CLIM 全量 2507/2507；eikonal `make test` 388/0、`make smoke`
    通过；overlay 24/24、搜索 12/12、标签 9/9、树 16/16。
  - 遗留：CL2.3b data grid（列模型/排序/选择/内联编辑/虚拟化边界）；
    accordion 专用视觉、异步懒加载、选中隐藏节点的 reveal、多选/拖放；
    当前 pane 无滚动条（仅键盘/滚轮/选中可见），树节点编辑未做。
- 2026-12-22：CL2.3b data grid 模型与 pane 落地。新增
  `eikonal.clim` core `frames/data-grid.lisp`。
  - 列/行边界：`data-grid-column` 提供 title/key/width/alignment/
    value-function/sort-key/editable-p/set-value；`data-grid` 持有 columns/rows/
    row-key/selection/sort-column/sort-direction/on-change/on-activate。
    `data-grid-cell-value` 默认支持 plist（getf）和 CLOS 对象（slot-value），
    也可用 value-function 覆盖。排序为 stable-sort，同一列再次排序切换升降序，
    不同列默认升序，并保留当前选中行。
  - 选择/编辑边界：行选择支持 row/index/next/previous/first/last；激活走
    on-activate。编辑只定义 `data-grid-set-cell` 的 editable-p + set-value
    回调边界，未做可视化内联编辑器（任务要求先定边界，不先做视觉）。
  - 虚拟化边界：行已物化、固定行高，pane 只绘制 `max-visible-rows` 窗口内
    的行，`scroll-offset` 保持选中行可见；未支持懒数据源、逐单元格 widget、
    横向滚动/列宽拖拽/单元格裁剪。pane 不使用 formatting-table。
  - pane：`data-grid-pane` 绘制表头和行；表头点击排序、行点击选择；键盘
    Up/Down/Home/End/PageUp/PageDown/Enter；pointer scroll 调整视口。
  - 验证：新增 `tests/data-grid.lisp` 52 项（列/plist+CLOS 取值、row-key、
    选择边界、stable sort/升降序、回调、编辑 hook、空表）；新增离屏探针
    `dev/probes/check-clim-data-grid.lisp` 14/14（graft、Down/End/Home、
    表头点击排序/切换方向/换列、行点击、Enter 激活、PageUp/PageDown、
    滚轮）。CLIM 全量 2559/2559；eikonal `make test` 388/0、`make smoke`
    通过；overlay 24/24、搜索 12/12、标签 9/9、树 16/16、data grid 14/14。
  - CL2.3 收口为 `completed`（待效果确认）。剩余非阻塞项：可视化内联编辑、
    横向滚动/列宽拖拽、懒数据源/增量加载、单元格裁剪/省略、多选/键盘单元格
    焦点、排序图标主题化；这些进入后续 CL2.4/后续切片。
- 2026-12-22：CL2.4a 反馈小件落地。新增
  `eikonal.clim` core `frames/feedback.lisp`，导出 `badge-pane`、`alert-pane`、
  `empty-state-pane`、`spinner-pane`、`skeleton-pane` 及其状态/回调接口。
  - `badge-pane`：label/tone，按色调绘制圆角背景与标签；`alert-pane`：
    title/message/tone/dismissible-p/on-dismiss，左侧色条+关闭区；`empty-state-pane`：
    title/message/action-label/action-enabled-p/on-action；`spinner-pane` 与
    `skeleton-pane` 使用共享 `feedback-animation-mixin`，graft 时启动
    pulse timer、degraft/disown 时停止（与 overlay 壳 show/hide 走同一生命周期）。
  - 键盘/焦点合同：badge/spinner/skeleton 为展示型、无焦点路径；alert 指针点击
    聚焦，聚焦时 Escape/Enter/Space 在 dismissible 时关闭，关闭区指针命中同样
    调用 on-dismiss，非 dismissible 忽略；empty-state 指针/键盘聚焦，Enter/Space
    或 action 区指针在 action-enabled-p + on-action 时激活，禁用时绘制 muted 且
    忽略输入。tone 使用现有主题 token（neutral/accent/danger）与 success/
    warning 固定色；`clim-theme-color` 在绘制时读取，支持主题切换重绘。
  - 验证：新增 `tests/feedback.lisp` 35 项（badge 尺寸、alert 声明/回调/内容
    行高、empty-state 激活/禁用、spinner/skeleton 尺寸与 animated-p）；新增
    离屏探针 `dev/probes/check-clim-feedback.lisp` 13/13（graft、alert
    Escape/Enter/关闭区/非 dismissible、empty-state Enter/Space/点击/禁用、
    spinner+skeleton 计时器推进、disown 清 timer、degraft 后相位停止）。CLIM
    全量 2594/2594；eikonal `make test` 388/0、`make smoke` 通过；overlay
    24/24、搜索 12/12、标签 9/9、树 16/16、网格 14/14、反馈 13/13。
  - tabs 评估（未改 `tab-layout`）：现有 `tab-layout-pane` + `tab-bar-pane`
    已通过 presentation `tab-page` / `com-switch-to-tab-page` 支持指针切换，
    页面模型有 title/pane/presentation-type/enabled-callback/drawing-options/
    header-height。交互缺口：header 无焦点入口/键盘 Left-Right-Home-End/
    Enter-Space、无显式焦点环、无关闭按钮与键盘关闭协议、无溢出滚动/拖拽重排、
    无禁用 tab、图标/徽标/标题截断与无障碍标签/状态。决定保留
    `tab-layout` 为 extension 基座，后续只在其上增加可选增强 header，不替换
    现有指针行为。
  - date/time/color/file picker 评估：CLIM core 没有消费者；eikonal 现有
    `eikonal.focus:picker-model` 是应用层 location/chooser 选择器，不是这些通用
    picker。结论：不进入 core；后续若做，应作为独立可选包，并各自定义
    value/presentation/异步来源。
  - 2026-12-22：CL2.4b splitter/dock 最小布局协议落地。新增
    `eikonal.clim` core `frames/splitter.lisp` 与 `frames/dock.lisp`。
    - `splitter-pane`：两子 pane + 可拖动 divider，`orientation`/`ratio`/
      `divider-width`/`min-first`/`min-second`/`label`/`disabled-p`；
      compose-space 合并子需求并保证 min/preferred 一致；allocate-space 按 ratio
      夹紧 min 后分配；pointer press 在 divider 启动 grab、motion 更新 ratio、
      release 结束、Escape 取消回 drag-start；键盘 Left/Right（水平）或
      Up/Down（垂直）/Home/End；`disabled-p` 阻止拖动与键盘变化并绘制 muted。
      overlay 的 focus 入口是 divider 点击或调用方 activate-sheet-input-focus；
      离开由调用方焦点遍历负责；Enter 为 no-op（布局实时生效）。
    - `dock-pane`：center + 可选 top/bottom/left/right 的固定侧栏布局；
      `left-width`/`right-width`/`top-height`/`bottom-height` 可改并立即重排；
      不实现响应式断点与 drag-to-dock；作为布局容器不拥有焦点/键盘路径，
      焦点留在子 pane，`label` 可访问，容器无 disabled 语义（文件头写明）。
    - 验证：新增 `tests/splitter.lisp` 20 项（compose-space、侧栏/最小值、
      accessors、空/单子 pane）与 `tests/dock.lisp` 22 项（五区 compose-space、
      空/仅 center、尺寸/结构）；新增离屏探针
      `dev/probes/check-clim-splitter.lisp` 12/12（初始分配、Right/Left/Home/
      End、divider 拖动、release、Escape 取消、disabled）与
      `dev/probes/check-clim-dock.lisp` 5/5（五区位置、左/上尺寸变更重排、
      label）。CLIM 全量 2636/2636；eikonal `make test` 388/0、`make smoke`
      通过；overlay 24/24、搜索 12/12、标签 9/9、树 16/16、网格 14/14、
      反馈 13/13、splitter 12/12、dock 5/5。
    - CL2.4 收口为 `completed`（待效果确认）。明确后续可选：tabs 增强实现
      （本次只评估，不改 tab-layout 指针行为）；date/time/color/file picker
      （不在 core）；splitter/dock 的响应式与 drag-to-dock 不进入本切片。
