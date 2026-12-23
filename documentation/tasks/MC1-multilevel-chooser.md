# MC1 多层级选择框（钻取式）

> 状态：`completed`（待效果确认；2026-12-22 立案，MC1.1 已落地）。
> 来源：作者 2026-12-22 确认「CLIM 有标准选择组件，但 eikonal 当前的自绘选择框
> 不在 CLIM」后，要求设计多层级的选择框并写进 tasks。
> 范围：在 eikonal 现有的非阻塞 chooser-pane / chooser-card 上增加**钻取式层级**
> （选择分支 → 进入子级 → 可返回），复用同一张卡、同一个 overlay 和同一个焦点
> binding；首版支持静态 `:children` 与单选，不新增 frame/窗口。
> 不做：同一张卡内树形展开/折叠、跨层多选树、跨层全树搜索、异步子级加载（首版
> 不放）、CLIM 标准 gadget 替换、把 chooser 搬进 eikonal.clim、为选择器新增焦点
> 导出接口。
> 相关：[chooser-pane.lisp](../../code/gui/clim-esa/chooser-pane.lisp)、
> [chooser-card.lisp](../../code/gui/clim-esa/chooser-card.lisp)、
> [prompt.lisp](../../code/gui/clim-esa/prompt.lisp)、
> [picker.lisp](../../code/focus/picker.lisp)、
> [focus-model.md](../focus-model.md)、
> [command-layer.md](../command-layer.md)、
> [MD1-detail-pane.md](MD1-detail-pane.md)、
> [CL1-clim-mechanism-return.md](CL1-clim-mechanism-return.md)、
> 既有探针：[check-chooser-pane.lisp](../../dev/probes/check-chooser-pane.lisp)、
> [check-chooser-card.lisp](../../dev/probes/check-chooser-card.lisp)、
> [check-chooser-mouse.lisp](../../dev/probes/check-chooser-mouse.lisp)、
> [check-chooser-migration.lisp](../../dev/probes/check-chooser-migration.lisp)、
> [check-chooser-reopen.lisp](../../dev/probes/check-chooser-reopen.lisp)。

## 0. 一句话

给现有「单层列表选择卡」加一个**层级栈**：条目带 `:children` 就是分支，Enter /
右方向 / 点击进入下一层，Left / 空筛选时 Backspace 返回上一层；父层的筛选、光标、
滚动保持不动；叶子节点的 `:value` 仍按现有回调返回。**一张浮层、一个焦点
binding、一层列表**，不新开 pane，也不改 eikonal.focus 导出面。

## 1. 现状（2026-12-22）

### 1.1 chooser 目前是单层的

- [chooser-pane.lisp](../../code/gui/clim-esa/chooser-pane.lisp) 的
  `chooser-pane-state` 只有一份 `items` / `session` / `picker` / `cursor` /
  `marks` / `viewport-height` / `card-rect`；`choose-from-list` 在打开时一次性
  根据 items 建 session、picker、list-cursor，并把 pane 尺寸定死。
- `chooser-pane-current-item`、`chooser-pane-filtered-items`、
  `chooser-pane-sync-session-filter`、绘制和键/鼠标处理都直接读这一份 items。
  当前没有层级、父路径或「进入子级」概念。
- 条目是 plist（`:label` / `:value` / `:description` / `:current-p` /
  `:disabled-p` / `:kind` / `:display-label` 等），目前没有 `:children` 键。
- `choose-from-prompt` / `prompt-session` 的筛选、marks、actions 都按单个 source
  工作；它可以直接复用，但本任务首版不把层级塞进 prompt-session（见 §4.3）。

### 1.2 层级不能靠 focus 的 navigable-enter

- `eikonal.focus` 有 `navigable-enter` 协议，但 `list-navigable` 只有行和
  `:item` unit，没有子 navigable；它的导出面**冻结在 442**
  （[focus-model.md](../focus-model.md) §8），本任务不新增公开导出。
- 现有 chooser 用 `list-cursor` + `picker-model` 解耦过滤、光标、滚动；同一时刻
  只有一个 active list cursor。层级应由 chooser 宿主自己维护栈，不改
  `eikonal.focus`。

### 1.3 视觉与几何是单层假设

- [chooser-card.lisp](../../code/gui/clim-esa/chooser-card.lisp) 的标题区只有
  eyebrow + title + 筛选串；行只画标签/说明/徽标/chip，没有分支箭头。
- `chooser-card-height`、`chooser-items-height`、`chooser-card-row-at-y`、
  `chooser-pane-row-at-pane-y` 都按当前 items 和固定头部高度算；进入子级后如果
  items 行数/说明行高变化，卡片高度和滚动视口都要重算。
- 已有探针大量直接读 `chooser-pane-state-*` 内部访问器
  （例如 items/session/picker/card-rect），所以这些访问器在层级化后必须语义上
  指向**当前层**，或者一次性同步更新探针。

### 1.4 边界不变

这是 eikonal 侧的应用组件，不是 CLIM 机制；CL1 的结论不变。多层级功能也不改变
焦点协议、document 模型、主题和真实窗口/overlay 栈。

## 2. 目标与非目标

目标：

- MC1.1 条目可带静态 `:children`；分支可进入子级，叶子按现有 `choose-from-list`
  回调返回其 `:value`。
- 只保留**一个** chooser overlay / pane / focus binding；进入/返回层级不新开
  frame、不叠多个 chooser-pane，不 pop 再 push modal。
- 返回父层时，父层的筛选输入、光标位置、滚动和 marks（若存在）原样恢复；子层
  在返回后丢弃（重进子层从默认项开始）。
- 有可见的分支提示（行右侧 `›`）与当前路径（面包屑），底部提示能随「当前项是
  分支/叶子」「能否返回」变化。
- 键盘、鼠标、数字直选、Home/End、Esc 的单层行为保持兼容；单层 items 无
  `:children` 的调用路径与现在一致。
- 新逻辑有纯层探针 + 离屏 frame 探针；`eikonal.focus` 导出基线与现有 chooser
  探针不回归。

非目标：

- 不在同一张卡片内做可展开/折叠的树视图；不显示多列层级列表。
- 不做跨层多选/半选父节点；首版层级模式只做单选。多选 + 分支直接拒绝打开或
  明确报不支持，不静默混用。
- 不做跨层搜索（只在当前层按当前层标签过滤）。
- 不做点击面包屑返回（首版路径只读；返回走 Left / 空输入 Backspace）。
- 不做异步/懒加载子级；`:children-function` 仅作为后续扩展口留在 §4.1。
- 不改变 `choose-from-list` 现有回调形态 `(value cancelled)`；不强制把路径塞成
  第二返回值。
- 不把 chooser 标准组件搬进 CLIM；不新增 `eikonal.focus` 或 `eikonal.clim`
  导出。

## 3. 交互设计

### 3.1 条目与层级

- 条目 plist 增加 `:children`：非空 chooser 条目 plist 列表即**分支**；没有
  `:children`，或 `:children` 为空列表，即**叶子**。
  ```lisp
  (choose-from-list
   (list (list :label "主题" :value :themes
               :children (list (list :label "浅色" :value :light)
                               (list :label "深色" :value :dark)))
         (list :label "退出" :value :quit))
   :title "做什么")
  ```
- 分支条目不直接返回值；分支的 `:value` 仅作为该分支的身份/路径信息，不会被
  当成最终结果。禁用条目（`:disabled-p`）不能进入也不能选。
- 子级条目的字段与根层同形（label/description/chip/current/disabled 等），
  子级也允许再有 `:children`。
- 路径标签取 `:display-label`，没有则 `:label`；最终结果仍取叶子的 `:value`。
  回调签名保持 `(value cancelled)`；需要路径的调用方可以读取 state 的
  path 访问器（仅供探针/嵌入代码），不改变现有回调契约。

### 3.2 键、鼠标与导航

| 输入 | 当前项是分支 | 当前项是叶子 |
| :--- | :--- | :--- |
| `Enter` / 右方向 | 进入该分支子层 | 提交并关闭（现有单选语义） |
| `Left`（筛选输入为空） | 返回上一级；根层无操作 | 同左 |
| `Left`（筛选输入非空） | 不离开当前层（筛选输入没有光标编辑，本版不支持） | 同左 |
| `Backspace`（筛选输入非空） | 删除筛选字符 | 同左 |
| `Backspace`（筛选输入为空） | 返回上一级；根层无操作 | 同左 |
| `Esc` | 取消整张选择框（不是仅返回一级） | 同左 |
| 上/下/Home/End/数字 | 在当前层移动/跳转；分支上数字不自动进入 | 数字保持现有单选行为 |

返回父层只丢弃当前子层；父层的 `session` 输入、`picker` 滚动、`cursor`
位置和 marks（若根层本来是多选）保持不动。再次进入同一分支从该子层的
默认项（当前实现就是第 0 项）开始，不回放上次的子层状态。

鼠标：点击只移动当前项，不进入分支也不提交叶子；`Enter`/右方向才进入分支或
提交叶子。hover 只作用于当前层；选择卡上显示手指指针。`Tab` 仍走
根层 session 的 actions（单层保持现状），子层 session 没有 actions。路径面包屑
首版只显示，不参与命中。数字直选在分支上只移动高亮，避免用户按数字时意外进入
深一层；叶子上的既有行为不变。

### 3.3 视觉

- 分支行右侧增加一个稳定的 `›`（或等价的 chevron）提示；现有 chips 保持在它
  左边。行的命中矩形不变。
- 深度 > 1 时，标题区下方增加一条面包屑行：只显示从根到当前分支路径上的
  标签（`深色 › 语法`），不带重复的根 title；过长时保留当前尾段并截断中段。
- 底部提示在现有 `↑/↓ 选择 / Enter 确认 / Esc 取消` 基础上加层级态：
  分支上 Enter 是「进入」，深度 > 1 时有「← 返回」；`filter-p` 时保留输入筛选
  提示。
- 以上新增视觉都只对带层级的 items 生效；单层选择卡应保持像素/行为不变，
  避免让已有调用方的卡片高度变化。

## 4. 数据模型与状态

### 4.1 条目扩展与 API

- `choose-from-list` 的 items 直接增加 `:children`，不新增入口函数。
  `:multi-select t` 与任何带 `:children` 的条目同时出现时，打开时报明确的不支持
  错误（不要打开一张语义不清的卡）。
- `:prompt-session` 与层级 items 同时出现时报不支持（见 §4.3）。
- 首版只支持静态列表。预留 `:children-function` 作为后续同步懒加载入口：
  单参数函数，参数是父条目，返回子条目列表；它不在 MC1.1 的验收范围内，
  不能在首版偷偷调用它。
- 新 helper 只在 chooser-card/pane 内部：
  `chooser-item-children`（取子项）、`chooser-item-branch-p`（非空子项）、
  路径标签/当前层访问器。不要为这些新增 focus 或 CLIM 公开导出。
- 结果接收者不变：叶子 `:value`、多选（无层级时）的值列表、取消标志都不变。

### 4.2 层级状态（概念结构）

建议把单层字段收进 `chooser-level`，state 持有一个从根到当前的栈；现有
`chooser-pane-state-items/session/picker/cursor/marks/title/eyebrow/viewport-height`
等访问器在语义上读**当前层**（必要时改为转发函数，或同步更新探针）：

```lisp
(defstruct chooser-level
  parent          ; 上一级 chooser-level；根为 NIL
  branch-item     ; 打开本层的分支条目；根为 NIL
  items           ; 本层未过滤条目
  session         ; 本层 prompt-session（输入/过滤）
  picker           ; 本层 picker（滚动/虚拟化）
  marks           ; 本层 marks；层级模式单选用不上
  location        ; 本层的光标 location 快照
  viewport-height ; 本层行区视口
  path            ; 从根 branch-item 到本层的路径（或由 parent 链派生）
  )

(defstruct chooser-pane-state
  ...               ; frame/pane/callback/done/cancelled/root 参数/几何参数
  levels            ; 根在前、当前在后的栈
  current           ; 当前 chooser-level
  cursor            ; 全卡共享的唯一 list-cursor
  ...)
```

- **一个 cursor**：层级切换不新设 cursor，只把当前 cursor 的 location 换成
  子层 navigable 的位置；父层的 location 存在 `chooser-level` 里。这样现有
  `ask-pane-focus-frame` 和唯一 `:chooser` modal binding 不需要为每层 push/pop，
  也不会碰 `eikonal.focus` 的导出面。
- **每层一个 session/picker**：子层用子 items 建 `make-prompt-session` 和
  `make-picker-model`（共享同一个 cursor），读写自己的输入、过滤结果、滚动；
  父层对象留在栈里。`chooser-pane-sync-session-filter` 只作用于当前层。
- 分支/叶子判断只读当前层的原始 items；过滤后的 picker 行通过
  `:source-index` 映射回原始条目，沿用现有结构。
- 路径是 branch-item 的显示标签，不依赖过滤结果；返回时只弹出当前层，父栈
  不重建。

### 4.3 与 prompt-session / actions 的边界

- 单层调用仍走现有 `prompt-session` 路径（包括 `choose-from-prompt`、actions、
  marks、异步 source）；不能为了层级化重写它们。
- 层级模式由 `choose-from-list` 的 items 驱动：每层建最小 prompt session 做输入/
  过滤，子层没有 actions/marks；根层调用方若传了 `:prompt-session`，则层级
  不支持，报错而不猜测 source 的子级语义。
- 根层的 `:actions`/marks 只有单层时有效；层级模式的 `Tab` 在子层无 action，
  不改变既有单层 actions 行为。

### 4.4 几何与重画

- 打开时的可用高度、父区域、anchor/anchor-align、gap 等几何输入不能只做局部
  变量；要收进 state，供进入/返回子层后用同一套规则重算卡片高度、视口和 pane
  位置。
- 进入/返回只触发一次当前 chooser-pane 的重画；卡片尺寸变化时
  `resize-sheet`/`move-sheet`，必要时重新夹到父区域；不新建 pane、不动
  overlay 栈的 z-order。
- `chooser-card-height` / `draw-chooser-card` 增加可选的面包屑/层级参数，
  默认不改变旧单层结果；`chooser-pane-row-at-pane-y` 的命中偏移必须同步加
  面包屑行高。
- 样式仍只读现有 theme token 和 `chooser-card-style`，不新增颜色常量；不改变
  现有卡片圆角/阴影/行高。

## 5. 不变量与错误路径

- 任意时刻只有一个覆盖在父窗格上的 chooser-pane，只有一个 `:chooser` overlay
  项；进入/返回不改变焦点 modal 栈深度。
- 任意时刻只有一个 active chooser cursor；父层的 location 只能作为值保存，
  不成为第二个 active cursor。
- 当前层始终是唯一显示/输入对象；父层不接收键、鼠标或重画。
- 返回后父层的输入、高亮项、滚动和 marks 与进入前相同；子层的临时状态不泄漏
  到父层，也不注册残留 cursor。
- 叶子提交沿用 `chooser-pane-finish` 的关闭/回调时序：关闭 overlay、清焦点、
  摘 pane、再回调，`done` 在回调后置真；取消路径不动结果。
- 深度设置硬上限（建议 16）；超过上限拒绝进入并给消息/诊断，避免懒加载接口
  接上后循环数据无限增长。分支项在同一路径重复出现由实现按 item 身份拒绝
  或由上限兜底，不能递归爆栈。
- 子级获取失败（首版静态列表不涉及函数）走既有 error/noted-error 策略，
  不把异常丢给 frame 线程；失败时不改父层。
- 现有单层 items 的路径（无 `:children`、无层级）在像素/结果/按键上不变；
  这包括 chooser 的重开去重（`request-key`）和 timeout 取消。

## 6. 切片与验收（默认一次一个）

### MC1.1 层级栈与静态钻取（先做）

- 增加 `:children` 与分支/路径 helper；把 chooser state 改成 level 栈，保留
  现有外部函数和探针使用的访问器语义（读当前层）；实现 Enter/右、Left/
  空 Backspace、点击、叶子回调、父层状态恢复。
- 视觉先落到够用：分支行 chevron、子层路径行、会话/提示随层级变化；单层像素
  不变。
- 几何参数进入 state，进入/返回时重算卡片高度/视口并只重画当前 pane。
- 验收：
  - 纯层探针覆盖「根→分支→叶子」「根→分支→子分支→返回」「过滤/滚动/光标
    状态恢复」「禁用分支不进入」「深度上限」「叶子值回调」「取消整框」。
  - 离屏 frame 探针至少覆盖真实键序与点击：现有
    [check-chooser-pane.lisp](../../dev/probes/check-chooser-pane.lisp)、
    [check-chooser-card.lisp](../../dev/probes/check-chooser-card.lisp)、
    [check-chooser-mouse.lisp](../../dev/probes/check-chooser-mouse.lisp)、
    [check-chooser-migration.lisp](../../dev/probes/check-chooser-migration.lisp)、
    [check-chooser-reopen.lisp](../../dev/probes/check-chooser-reopen.lisp) 不回归；
    新探针用离屏 frame 验证 Enter/Right/Left/Backspace/点击/面包屑/尺寸变化。
  - `check-focus-protocol` 的导出面仍为 442（本任务不新增 focus 导出）；
    更新 `dev/focus-exports.txt` 之外的东西必须另行说明理由。
  - 单层 `choose-from-list` 的像素/行为差异为零；`make test`、`make smoke` 与
    chooser 相关探针通过。

### MC1.2 懒加载子级（条件后续，不在首版）

- 在 §4.1 预留的 `:children-function` 上做同步子级获取，再按需要接 prompt-source
  的 fetcher/异步状态；每层保存 loading/error 结果，失败不污染父层。
- 需要先确认：子级是返回 list 还是 prompt-source；异步结果回到 frame 线程的
  队列/取消语义；未加载时是否显示占位行。没有这些决定前不开工。

### MC1.3 多选树（不在本任务承诺）

- “父节点三态、跨层勾选、结果按树序”是另一套语义，需要单独拍板；不要把它
  混进 MC1.1 的单选钻取实现。若做，先写多选/tri-state 协议与结果排序，
  再谈视觉。

## 7. 已定与待确认

已按推荐固定：

- 钻取式单卡，不做同卡树形展开；
- 分支不可直接选，最终结果只来自叶子；
- Esc 取消整框；Left/空输入 Backspace 返回；
- 一张 overlay/一个焦点 binding；不新增 focus/CLIM 导出；
- 首版不支持层级 + `:multi-select`、层级 + `:prompt-session`。

待作者确认（不阻塞 MC1.1 的推荐默认）：

- 是否需要同一个分支在返回后再进入时恢复子层状态（本设计：丢弃）；
- 是否需要点击面包屑返回（本设计：首版只显示，键盘返回）；
- 懒加载子级是否值得做、是否允许返回 prompt-source（MC1.2 另议）；
- 是否真的需要多选树（若需要，按 MC1.3 另开设计，不并入钻取式）。

## 8. 记录

- 2026-12-22：立案为 `design`；只完成交互/数据模型/切片设计，未改生产代码。
- 2026-12-22：MC1.1 落地。`chooser-card.lisp` 增加 `:children` 分支判定、
  `+chooser-card-breadcrumb-height+`、面包屑绘制与层级提示；`chooser-pane.lisp`
  增加 `chooser-level` 栈与当前层转发（`items/session/picker/marks/viewport-height`
  仍指向当前层）、共享唯一 cursor、Enter/Right 进入、Left/空输入 Backspace 返回、
  点击分支进入、叶子回调、父层筛选/光标/滚动/marks 恢复、几何参数入 state 与
  进入/返回时的尺寸重算、面包屑行命中偏移、16 层硬上限，以及层级与
  `:multi-select`/`:prompt-session` 同时打开时的明确拒绝。`eikonal.focus` 未新增
  导出。新增纯层探针 `dev/probes/check-chooser-hierarchy-card.lisp`（6/6）与
  离屏 frame 探针 `dev/probes/check-chooser-hierarchy.lisp`（34/34），覆盖根→
  分支→叶子/子分支、筛选/滚动/光标恢复、禁用分支、深度上限、叶子回调、取消、
  鼠标点击、面包屑尺寸与错误路径。现有 `check-chooser-card` 17/17、
  `check-chooser-pane` 17/17、`check-chooser-mouse` 5/5、
  `check-chooser-migration` 18/18、`check-chooser-reopen` 6/6、
  `check-chooser-prompt` 12/12、`check-chooser-outside-focus` 7/7、
  `check-focus-protocol` 23/23（导出面未变）、`make test`（388 项，0 失败）与
  `make smoke`（25 项，0 失败）通过。MC1.2（懒加载）与 MC1.3（多选树）仍不在
  本任务承诺范围，未开工；等待作者对真实窗口效果确认后再按规则清理本页。
- 2026-12-23：按用户要求把鼠标点击改为只移动高亮（不再进入分支或提交叶子），
  `Enter`/右方向才确认；选择卡 / 提问选择框改为手指指针。相关探针已更新。
