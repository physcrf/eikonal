# 焦点模型：可导航指针 + 焦点上下文图 + 投影

> 状态：current（FM1.0 产出；2026-12-12 第三版：焦点上下文图 + 文档收敛；2026-12-14 并入原
> 焦点状态机文档 的写点审计）。
> 实现：FM1.1–FM1.6、FM1.7.0–7.6、FM2 S4b/S4c、FM3 已完成（带偏差）；
> **FM4（context graph）已完成（带偏差，2026-12-13，F4.0–F4.7）**：context 树/
> active path/modal layer/scope 代数/binding 叶子/path 事务落地；binding-stack 冻结为
> 外部只读投影（内部安装器写），port 写点 0。
> **UC2（binding 状态接入）已完成（2026-12-13）**：binding / binding-snapshot 带
> cursor 的 anchor/selection-active-p/goal/marks；主编辑 frame 的 `current-binding`
> 是 active path 叶子投影；A→B→A/OS 焦点/modal 不丢选区与 goal。导出面 **441**
> （`dev/focus-exports.txt`）；2026-12-15 已补活窗 L3（focus-binding /
> focus-transition / multi-frame-focus 的 X11 复跑，focus-child-restore 离屏）。
> 剩余项/偏差见 FM1/FM2/FM3/FM4、UC2、DF1 任务页。
> 最后核对：2026-12-15。
>
> **本文拥有**：L0–L4 焦点模型与 `eikonal.focus` 协议形态（类型、条件、事务、
> 投影接口）、焦点上下文图（scope 树 / active path / modal layer）、C1–C31、
> GUI 运行时合同（OS/frame 焦点、事件路由、damage 代数、IME、异步、布局突变、
> 覆盖层、picker、可观测/视觉 QA）。
>
> **本文不拥有**（只链接，不复制）：
> [caret.md](caret.md) 拥有 document caret cell（缝隙 + side）、移动总函数与
> `check-caret-*` 口径；[interaction-state.md](interaction-state.md) 拥有 Esc/owner/
> 临时窗口；本文 §15 保留输入/可见性写点审计（原 焦点状态机文档）
> 审计；[document-model.md](document-model.md) 拥有位置/缝隙规范；
> [clim-foundation.md](clim-foundation.md) 拥有 output record 与绘制所有权；
> FM4 任务页（batch11）
> 拥有上下文图收敛的切片、证据与遗留。FM1 任务页保留 FM1.0–FM1.7 的切片与遗留。

## 0. 一句话

**不考虑 GUI 显示，焦点就是“在 document（Lisp 对象序列）里可跳转的指针/迭代器”；
GUI 显示是它的投影。** 每个 CLIM frame 恰好一条 active focus path 和一个叶子
binding 收键盘、画活动光标；cursor 可以有很多，但都只经同一套 `cursor-*` 操作移动，
由同一套 view-services 投影。**嵌套 scope 由 context 图表达，不是两层栈。**

这不是把 `focus-target` 改个名字。现状里“指针”有至少五套并行实现：

| 现状 | 位置 | 指针/选择状态 |
| --- | --- | --- |
| 语义焦点 | `code/gui/clim-esa/focus-target.lisp` | KIND / PANE / COMMAND-TABLE / OWNER |
| 事件投递焦点 | CLIM `port-keyboard-input-focus` | 0 处直接写点（2026-12-14 复核；`python3 dev/probes/check-focus-port-writes.py --list`） |
| 文本光标 | session `view-state` caret + buffer `edit:point` | 每个 pane 一份 caret、document 一份 point |
| 问题选择框 | `questions-ask.lisp` 的 `question-overlay-state` | `index` + 自己的 Esc/确认/还原 |
| M-x / 补全 / isearch | `smex-session-selected`、`completion-session-index`、isearch 私有 `read-gesture` 循环 | 各写一套移动/确认/取消 |

FM1 的目标不是“再加一层抽象”，而是让**新增一个可交互列表/表单/选择器时，只写
navigable 适配 + projection**，不再新增一种焦点、一个 Esc 分支、一个“当前”函数、
一套重画/IME 逻辑。

## 1. 分层模型（L0–L4）

```text
L0 Navigable   可导航序列/树：文档、候选表、选项表、表单字段、匹配表、窗口表
L1 Cursor      指针：location + anchor + marks；view-hints 不在 cursor 里
L2 Context     焦点上下文图：active path、scope 树、modal layer；叶子 binding；
                owner / 命令表 / capability / IME 按路径合成
L3 Projection  投影：geometry + damage；layout → 光标格、选区矩形、行高亮、滚动、IME
L4 Records     屏幕真相：output record / history（CG3 已有，本文只引用）
```

### 1.1 L0：navigable

navigable 是**容器适配器**，不是新树。文档、候选表、选项表、表单字段、匹配表、
窗口表各自实现 `navigable-next/prev/enter/item-at/capabilities/revision/position=`；
私有表示（gap、index、field path、match offset）不统一，只统一操作语义。

| 容器 | 现有实现锚点 | 适配方式 |
| --- | --- | --- |
| 文本文档 | `document` + `position` + `document-gap-prev/next` | FM1.5 包一层，位置仍是 `(path . offset)` |
| 公式树 | math edit-state / formula 节点 | nested：父 cursor 保留，子 cursor 活动 |
| 表格 | `block` 网格 + cell 段落 | cell 是 `(row, col)` 位置，移动仍走 caret cell |
| 候选表（M-x/补全） | `smex-session` / `completion-session` | 派生序列：source + query + 映射回源位置 |
| 选项表（问题） | `question-overlay-state` rows | index + mark set |
| 表单字段 | ask-pane 的字段序列 | field index / text caret |
| isearch 匹配 | 匹配结果列表 | 派生序列 + base cursor |
| 分窗 | 窗口树叶子序列 | pane index |
| 帮助链接 | presentation 序列 | index |

### 1.2 L1：cursor

```lisp
location = (navigable, position, revision)   ; 值；不可变
cursor   = id + location + anchor + marks    ; 身份；可变
```

- **位置是值，不是活迭代器**。文档会改、多个视图共享；cursor 持有 `location`，
  编辑经文档映射函数生成新位置。真正的迭代器/裸 index 会在编辑后失效，这是现在
  point/caret 分叉的根因之一。
- cursor 只存模型位置、selection 与 `text-cursor` 的 `goal`；`side`/`preferred
  cell`/`prefix` 是 **projection state**，按 `(view, cursor-id)` 存在 view 上。
  `goal` 是纵向移动意图（模型级），由 cursor 操作写、投影只读；不是 view 的独立
  状态，也不是第二份位置。
- cursor 有身份（`defclass`），因为它有生命周期、被注册、被编辑映射、被 trace
  引用；location 是值（`defstruct :copier nil`），因为 jump/marker/trace 都要安全
  快照。

### 1.3 L2：焦点上下文图（不是两层栈）

binding 只回答“这一帧当前哪个叶子收输入”；**嵌套关系不能靠栈表达**。栈只能表示
一条 LIFO 路径，无法同时表示：分窗各自停在公式/表格后切回、模态浮层锚在任意
context、同一 document 的两个 view 各有一套 selection/goal、编辑后所有挂起
context 的位置映射，以及 command-table/capability/IME 的沿路径合成。FM1.0 的
“nested 栈 + modal 栈”是简化；FM4 改成 **context 树 + active path + modal layer**。

#### 1.3.1 四类 context

| 节点 | 作用 | 生命周期 | 例子 |
| --- | --- | --- | --- |
| `focus-context`（`:frame` / `:pane`） | 输入宿主与 view 根 | 持久 | frame、分窗、独立帮助窗 |
| `focus-context`（`:scope`） | 容器内的一层可导航范围 | 可挂起/可重建 | document → block → table → cell → formula → token |
| `focus-context`（`:modal`） | 浮层/临时输入层，锚在某个 context/位置 | 关闭即销毁 | M-x、问题框、isearch、help、ASK-PANE |

每个 context 至少带：`id`、`kind`、`parent`、`state`（不可变 `focus-state`
快照：cursor-id/location/anchor/selection/goal/capabilities/command-table/
event-target/ime-policy/revision）、`key`（scope-key 或 modal-key）、`generation`、
`lifetime`。活跃叶子 context 与 live cursor 同步；挂起 context 只存快照。

#### 1.3.2 active path 与 binding

- 每个 frame 恰好一条 `active-path` = 根 context → … → 叶子 context；每个 frame
  恰好一个 `binding`，它是**叶子投影**（context-id + cursor + 解算后的
  event-target/command-table + generation + cursor 的 anchor/selection-active-p/
  goal/marks），不是独立的状态栈。主编辑 frame 的 `CURRENT-BINDING` 由
  `FOCUS-MANAGER-BINDING` 从 active path 派生；modal 宿主仍有自己的兼容
  binding 栈，但 path 状态只有 manager 一份。
- `focus-target` 是 active path 的只读投影：`kind`/`owner` 取最近的 pane/modal
  context，command-table 取路径上最近的显式覆盖，capabilities 取路径交集（只读/
  选择/编辑按最严格），IME/pointer 策略取最近声明。
- 一个 view 一份 live cursor；进入子 scope 时先把父 context 的 `focus-state` 快照，
  再把同一个 cursor 移到子 scope 的默认位置；退出时快照子 context，恢复父 context
  的状态。**不是父子两个 cursor 的栈**。
- 分窗/多 view：每个 pane 有自己的 context 根和 cursor；`back/forward` 只改
  active-id，不 pop 全局栈。A→formula、B→table、再回 A 时，A 的 formula scope
  仍在自己的 context 树里，直接 resume。

#### 1.3.3 scope 代数

scope context 不靠 push/pop，而是一组显式操作：

| 操作 | 语义 | 失败/边界 |
| --- | --- | --- |
| `enter-scope(parent, key, position)` | 快照 parent；复用同 key 的挂起 child 或新建；把 live cursor 移到 child 默认位置；激活 child | key 非法 → `cursor-detached` |
| `exit-scope(child)` | 快照 child；恢复 parent 的 `focus-state`（含 location/selection/goal）；激活 parent | parent 失效 → 逐级 fallback |
| `suspend-scope(ctx)` | 只快照，不销毁；用于切 pane/历史/模态覆盖 | — |
| `resume-scope(ctx)` | 校验 revision/位置；恢复或 clamp；激活 | stale → 恢复默认位置并记账 |
| `reconcile(document, revision)` | 编辑/undo 后映射所有挂起 context 的位置；剪掉失效的 ephemeral scope | 不静默失效；报 `cursor-detached`/scope-stale |
| `reanchor(modal, anchor)` | 布局/滚动/DPI 变化后重算浮层锚点 | anchor 消失 → 关闭或上浮到最近祖先 |

`scope-key` 至少是 `(pane-id, navigable-key, path, kind)`；`navigable-key` 是
稳定对象身份（document id + 对象路径 + kind），不是对象引用。`revision` 参与
校验，不参与 key 的相等（编辑后同一 scope 仍应 resume）。

#### 1.3.4 modal layer

- `push-modal(context, base-path, anchor)`：快照当前 active path 作为 base；modal
  的 parent 是 push 时的叶子（保证 pop 回到原处），anchor 是几何锚点（可以是
  另一个 context/位置，例如问题框锚在 editor 但由 picker 打开）。active path =
  base-path + modal context（+ 它自己的 scope 子节点）。
- `pop-modal(context)`：按 base-path 恢复；关闭 sheet/IME/async session；不把
  modal 的 cursor/selection 写回 base。
- modal 之间是 LIFO；modal 与 scope 正交：modal 里可以再 enter scope（question
  的字段/列表），scope 里可以再 push modal（公式里开 M-x）。
- `modal-stack` 只是 active path 上 `kind=:modal` 的子序列，不再单独维护第二套
  状态；`Esc`/dismiss 只 pop 最近 modal，`exit-scope` 只退一层 scope。
- 多 frame：每个 frame 一条 active path；OS 焦点只决定哪个 frame 的 binding 收键；
  modal/scope 不跨 frame 共享 live 状态。

#### 1.3.5 manager 与 history

`eikonal.focus:focus-manager` 从“modal 栈 + pane history”升级为：

| 机制 | 语义 |
| --- | --- |
| context registry | id → context；scope/modal 以 key 索引；保存 state 快照 |
| active | 每 frame 一个 active-id；active-path 由 parent 链派生 |
| modal layers | active-path 上的 modal 子序列；只 push/pop 最近层 |
| history | 有界 context-id 环（默认 64）；失效 id 跳过；back/forward 激活整个 path，不 pop |
| 事务 | `with-focus-transition`（path/context state 版；旧 `with-focus-manager-transition` 作兼容包装） |
| 子环境 | 只调 `navigable-*`；scope 只返回 `focus-move`/`focus-state`，不写 manager |

GUI 接入：frame 持有 manager；pane activate 切换 active-id；表格/公式由
`document-navigable-at` 从位置派生 scope-key，找不到挂起 context 就新建；
question/I-search/M-x/ASK-PANE 走 `push-modal`/`pop-modal`；关闭 pane/frame 先
suspend/abort，再收 async/overlay。

`document` 在 `code/base/document-focus-navigable.lisp` 实现
`:character/:word/:line/:paragraph`，text-cursor 的 `cursor-move` 因此真的移动。
DC1（2026-12-12）起这些方法**不再自己扫描**：character/word/line/paragraph 全部
委托 `code/buffer/storage/document-motion.lisp` 的纯层位置引擎，edit
`document-cursor` 的 `edit:move`/区间方法也走同一个引擎；同一 fixture 的逐步
parity 由 `dev/probes/check-document-cursor-parity.lisp` 断言。

当前实现偏差（2026-12-14）：manager 仍是 per-frame，不是跨 frame 单例；modal
宿主的 `restore-target` 仍负责 port focus 恢复；表格/公式的纯层 navigable 已接
（FM2 CE2/CE3），表格 GUI 单元导航已接（Tab/Shift-Tab），公式 GUI 方向键走
`INLINE-OBJECT-MOVE` / `FORMULA-EDITOR-MOVE`（MC3，不再走 `:token` 兄弟遍历）；
`scope` 与 `modal` 仍是两套局部实现，没有统一的 context registry——这是 FM4 的主体。

#### 1.3.6 为什么不再用“栈”

- 栈无法表示**分支**：两个 pane 各自的 scope 路径不能靠一个全局 LIFO 栈同时保持。
- 栈无法表示**非包含锚点**：modal 锚在 editor 却从 picker 打开，pop 要回 picker；
  栈只能记“上一个 cursor”，记不了 base path + anchor 两个关系。
- 栈无法表示**挂起/恢复**：切 pane 不是 push，回来也不是 pop；需要 context registry。
- 栈无法承载**每 context 的 selection/goal/ime/command-table**；这些状态不属于
  “光标位置”一个槽。
- 栈无法在编辑后**同时映射所有挂起 context**；registry 可以按 revision 逐项 reconcile。

这不是把栈删掉：modal 层仍是 LIFO，scope 的 enter/exit 在单条路径上仍成对；但
**焦点模型的状态载体是 context 图，不是栈**。

#### 1.3.7 走查

- **A→公式→B→表格→A**：A/B 各有一条 context path；切 B 只把 frame 的 `active-id`
  指向 B 的叶子，A 的 formula context 仍在 A 的树里；切回 A 是 resume，不是 pop。
  一个全局 nested 栈无法在不丢弃 B 的情况下回到 A。
- **picker→问题框**：question modal 的 parent = push 时的叶子（picker），
  `base-path` 快照 picker，`anchor` = editor 的 caret。dismiss 回 picker；resize
  用 anchor 重定位，不用 parent 猜。
- **编辑时挂起**：formula context 挂起后文档被 worker 编辑；`reconcile` 按 revision
  映射所有挂起 context 的 location/selection；失效的 ephemeral scope 剪掉，下次
  resume fallback 到父 scope。
- **关闭 pane**：先 suspend/abort 该 pane 的 path；modal 的 `base-path` 如果包含该
  pane，`reanchor` 到最近祖先或关闭，不留“modal 还在、anchor 没了”。

### 1.4 L3：投影

每个 view 自己实现投影协议（§4）：`cursor → geometry`、`point → cursor`、
`rect → cursor`、`ensure-visible`/`scroll`、`preferred-cell`、`damage-between`。
**统一 cursor 语义，不统一投影实现**；文本 view 用
`layout-stop-geometry` / `layout-gap-at-pixel` / `caret-cell`，picker 用行几何，
form 用字段矩形，window 用 pane 矩形。不要造一个通用布局引擎。

### 1.5 L4：records

屏幕真相仍是 CLIM output record（CG3）。FM1 只新增 record `role`（`:caret-inactive`
/ `:preview-caret`）与“一个 active 视觉光标”的约束；`caret.md` 的 I10 扩口径在
§5.4 写死。

## 2. 类型、值 vs 身份、协议形态

原则：**值用 struct、身份/可变状态用 class；协议先定义类型/条件/generic；
副作用走两阶段事务；热路径不背状态机。**

### 2.1 值 vs 身份

| 类型 | 形态 | 理由 |
| --- | --- | --- |
| `location` | immutable struct，`:copier nil` | 位置快照；jump/marker/trace 都复用它 |
| `geometry-rect` | immutable struct | 当前几何；不是 damage |
| `damage-rect` | immutable struct | damage 条目；带 revision/role |
| `focus-state` | immutable struct | 一个 context 的快照（location/selection/goal/能力/命令表） |
| `focus-path` | immutable struct，`:copier nil` | root→leaf context-id 链；transition/plan/trace 用 |
| `focus-plan` | immutable struct | 纯值：from/to path + damage + effect 描述 |
| `marker` | immutable struct | location + 编辑映射 |
| `binding-snapshot` | immutable struct，`:copier nil` | 叶子投影快照；transition/plan/trace 存它，避免 alias |
| `focus-context` | `defclass`（registry 里的 live 对象） | 有身份/生命周期；挂起时存 state 快照 |
| `cursor` | `defclass` + `text-cursor` / `list-cursor` / `form-cursor` | 有身份/可变状态，需要按类型分派 |
| `binding` | `defclass`（叶子投影） | 字段由 active path 解算；不是独立状态栈 |
| `view` | `defclass` | 每个 view 自己的投影/滚动状态 |
| `focus-transition` | `defclass` | 有 `:pending/:committed/:aborted` 状态与 journal |

`deftype` 先落地：`revision`、`generation`、`space`、`role`、`unit`、`reason`（见
§2.3）。值类型 slot 一律 `:read-only t` 或构造后不暴露 setf；所有值类型有
`print-object`，调试时 `format` 一个 cursor/location/transition 能读懂。
`location=` / `damage=` / `cursor=` 的相等语义写死；`defstruct` 重定义/加槽按重启
处理（AGENTS「改宏/类/槽/加载顺序要重启」）。

### 2.2 协议草案

```lisp
(deftype revision () '(integer 0 *))
(deftype generation () '(integer 0 *))
(deftype space () '(member :device :pane :content :layout))
(deftype role () '(member :caret :caret-inactive :selection :mark :hover
                         :preview-caret :preedit))
(deftype unit () '(member :character :word :sentence :paragraph :line
                         :semi-line :buffer :semi-buffer :line-boundary
                         :buffer-boundary :item :cell :row :column :token
                         :script :subexpression :field :match :page))
(deftype context-kind () '(member :frame :pane :scope :modal))
(deftype ime-policy () '(member :commit :cancel :suspend :ignore))
(deftype reason () '(member :mouse :command :modal-push :modal-pop
                            :layout-fallback :window-switch :focus-loss
                            :reconcile :async))

(defstruct (location (:copier nil)) navigable position revision)
(defstruct (geometry-rect (:copier nil)) rect space clip role)
(defstruct (damage-rect (:copier nil)) geometry revision)
(defstruct (focus-state (:copier nil))
  cursor-id location anchor selection-active-p goal marks capabilities
  command-table event-target ime-policy revision)
(defstruct (focus-path (:copier nil)) context-ids active-id generation)
(defstruct (focus-plan (:copier nil)) from-path to-path reason generation
  path-operation cursor-change damage effects scroll ime overlays)
(defstruct (marker (:copier nil)) location)

(defclass focus-context ()
  ((id            :initarg :id            :reader context-id)
   (kind          :initarg :kind          :reader focus-context-kind)
   (parent        :initarg :parent        :initform nil :reader context-parent)
   (state         :initarg :state         :accessor context-state)
   (key           :initarg :key           :initform nil :reader context-key)
   (modal-anchor  :initarg :modal-anchor  :initform nil :accessor context-modal-anchor)
   (base-path     :initarg :base-path     :initform nil :reader context-base-path)
   (generation    :initarg :generation    :initform 0 :accessor context-generation)
   (lifetime      :initarg :lifetime      :initform :persistent :reader context-lifetime)))

(defclass cursor ()
  ((id       :initarg :id       :reader cursor-id)
   (location :initarg :location :accessor cursor-location)
   (anchor   :initarg :anchor   :initform nil :accessor cursor-anchor)
   (selection-active-p :initarg :selection-active-p :initform nil
                       :accessor cursor-selection-active-p)
   (marks    :initarg :marks    :initform '() :accessor cursor-marks)))
(defclass text-cursor (cursor)
  ((goal :initarg :goal :initform nil :accessor text-cursor-goal)))
(defclass list-cursor (cursor) ())
(defclass form-cursor (cursor) ())

(defclass binding ()
  ((kind :initarg :kind :reader binding-kind)
   (cursor :initarg :cursor :reader binding-cursor)
   (pane :initarg :pane :reader binding-pane)
   (context-id :initarg :context-id :reader binding-context-id)
   (event-target :initarg :event-target :reader binding-event-target)
   (command-table :initarg :command-table :reader binding-command-table)
   (generation :initarg :generation :initform 0 :reader binding-generation)
   ;; UC2：叶子同时带 cursor 状态；恢复时写回同一个 live cursor。
   (anchor :initarg :anchor :initform nil :reader binding-anchor)
   (selection-active-p :initarg :selection-active-p :initform nil
                       :reader binding-selection-active-p)
   (goal :initarg :goal :initform nil :reader binding-goal)
   (marks :initarg :marks :initform '() :reader binding-marks)))

(defstruct (binding-snapshot (:copier nil))
  (kind nil :read-only t)
  (cursor-id nil :read-only t)
  (context-id nil :read-only t)
  (location nil :read-only t)
  (pane nil :read-only t)
  (event-target nil :read-only t)
  (command-table nil :read-only t)
  (generation 0 :read-only t)
  (anchor nil :read-only t)
  (selection-active-p nil :read-only t)
  (goal nil :read-only t)
  (marks '() :read-only t))

;; L0
(defgeneric navigable-next (navigable position unit))
(defgeneric navigable-prev (navigable position unit))
(defgeneric navigable-item-at (navigable position))
(defgeneric navigable-enter (navigable position)) ; -> (values child-navigable child-position)
(defgeneric navigable-capabilities (navigable))
(defgeneric navigable-revision (navigable))
(defgeneric navigable-key (navigable))          ; stable identity, not object identity
(defgeneric navigable= (first second))          ; same key, not EQ
(defgeneric position= (navigable first second))

;; L1
(defgeneric cursor-move (cursor operation))   ; destructive，返回 cursor
(defgeneric cursor-moved (cursor operation))  ; pure，返回 location
(defgeneric cursor-select (cursor operation)) ; destructive；marks/anchor
(defgeneric cursor-selected (cursor operation)); pure，返回 (values anchor marks)
(defgeneric cursor-activate (cursor))         ; 返回 action/thunk，由外层提交后执行
(defgeneric cursor-cancel (cursor))
(defgeneric cursor-jump (cursor location))
(defgeneric cursor-begin-transaction (cursor))
(defgeneric cursor-preview (cursor location))
(defgeneric cursor-commit (cursor))
(defgeneric cursor-rollback (cursor))

;; L3
(defgeneric view-location-geometry (view location)) ; -> geometry-rect list（热路径）
(defgeneric view-cursor-geometry (view cursor)) ; -> geometry-rect list（含投影提示）
(defgeneric view-cursor-at-point (view x y space))
(defgeneric view-rect->cursor (view geometry-rect))
(defgeneric view-ensure-visible (view cursor))
(defgeneric view-scroll (view cursor delta space))
(defgeneric view-preferred-cell (view cursor hint))
(defgeneric damage-between (view old-geometry new-geometry &key revision extra))
```

`cursor-move` 的破坏性语义必须写死；需要值的地方用 `cursor-moved`。
`cursor-activate` 不直接产生 focus 变化，而是返回 action，由 transition 提交后
执行，避免在 cursor 操作栈上重入 transition。

### 2.3 类型语义细则

- `revision`：navigable 每次成功编辑/过滤 +1；cursor 的 `location.revision` 落后
  时按 §4.3 惰性校验，不静默当有效。派生列表（picker/M-x/isearch）必须有自己的
  `navigable-key`（源 id + query/过滤 id）与单调 revision；refilter 不是“新建一个
  revision 0 的对象”，而是同 key 下的 revision 变化，位置按稳定行 `:id` 映射，
  没有稳定 id 时 clamp/重置并记账。
- `generation`：context/path 每次转移 +1；异步回调带 `(frame, context-id,
  generation)`，不匹配直接丢弃（`stale-generation`），不得修改 cursor/focus。
- `space`：坐标空间。`geometry-rect.space` 必须显式；`device`/`pane`/`content`/
  `layout` 之间转换只经 view-services，禁止把 pane 坐标当 layout 坐标用（GB1 的
  12px 偏移就是这一类）。
- `role`：视觉角色，必须与 `geometry-rect` 一起走，禁止裸矩形。
- `unit`：移动单位的**词汇表**，不是能力承诺；具体支持哪些由
  `navigable-capabilities` 决定。文本单位包含 character/word/sentence/paragraph/
  line/semi-line/buffer/semi-buffer/line-boundary/buffer-boundary；`page` 显式
  unsupported；容器单位包含 item/cell/row/column/token/script/subexpression/
  field/match。focus 不再自己维护一套缩水单位表。
- `reason`：转移原因，进 trace；`with-focus-transition` 要求显式给；新增
  `:reconcile`（编辑后映射）与 `:async`（异步会话推进）。
- 标准 operation 值：`move-operation`（unit/direction/count）与
  `select-operation`（:anchor/:mark/:clear + position/marks）。适配器可以定义
  自己的 operation 类型，但默认 cursor 方法只认这两个。
- `focus-state`：一个 context 的**不可变快照**；活跃叶子与 live cursor 同步，
  挂起 context 只存快照。它不是第二份内容/位置真相，只是恢复点。
- `focus-path`：root→leaf 的 context-id 链 + active-id + generation；`binding`
  是它的叶子投影，不是独立状态。
- 相等：`location=` 用 `navigable=`（稳定 key，不是 wrapper `EQ`）+ `position=`
  + revision；`damage=` 比较 geometry（含 space/clip/role）+ revision；`cursor=`
  比较身份（`eq`）而不是 location；`context=` 比较 id；`path=` 比较 context-id 链。
- `owner` 不是 `binding` 的槽：`focus-target` 从 active path 上最近的
  `:pane`/`:modal` context 派生 owner；`binding` 只持解算后的 event-target/
  command-table。
- `print-object`：`#<LOCATION doc r12 @(3 . 0)>`、`#<CURSOR text#7 active @…>`、
  `#<TRANSITION :pending mouse damage=3>` 这类可读形状。

## 3. 事务、效果与条件

### 3.1 唯一入口

```lisp
(defclass focus-transition ()
  ((status :initform :pending :accessor transition-status) ; :pending/:committed/:aborted
   (projection-status :initform :complete :accessor transition-projection-status)
                                        ; :complete/:deferred
   (plan :initarg :plan :reader transition-plan)
   (journal :initform '() :accessor transition-journal)
   (generation :initarg :generation :reader transition-generation)))

(defmacro with-focus-transition ((frame to-path &key reason) &body body)
  ;; TO-PATH 是 focus-path 快照；begin -> body -> apply plan -> commit；
  ;; 任何非局部退出都 abort/undo
  ...)

(defun activate-context (frame context &key pane event-target command-table reason)
  (with-focus-transition (frame (make-focus-path :context-ids (context-path context) ...)
                                :reason reason)
    ...))

;; 兼容入口：叶子 cursor 的 activate-binding；owner 不在参数里，由 path 派生
(defun activate-binding (frame cursor &key context-id pane command-table
                                       event-target reason)
  ...)
```

- `to-path`/`from-path` 是 **focus-path 快照**，不是 live binding；registry 里的
  context 是 live 对象，挂起 context 存 `focus-state` 快照。快照避免提交后被后续
  修改（live alias 是当前“焦点恢复”类 bug 的常见来源）。
- 同一 frame 同时只有一条 transition 在飞；转移中再次请求焦点变化：**排队**（默认）
  或显式拒绝。队列存**请求**（context-id/scope-key/cursor/reason/generation），
  出队时按当前 path 重新解算；同目标合并，generation 不匹配或 path 已变则丢弃或
  重新计算，不允许把一个过期的 `to-path` 再 apply 一遍。
- `focus-plan` 只存值/effect 描述；`apply-focus-plan` 按固定顺序执行并写 journal；
  `abort` 逆序 undo，恢复 `from-path` 的全部 context 状态。
- `commit`/`abort` 只接受 `:pending`；第二次调用报 `invalid-focus-state`，
  **不是幂等 no-op**。journal 本身保证同一 transition 不会被 apply 两次。
- `projection-status :deferred` 是唯一的降级：path/context 状态原子提交，投影/
  chrome 可在下一帧补齐；damage 必须完整记录，repair 幂等，下一次 transition 前
  先完成 repair。**不是“binding 先走、视觉随便”**。
- 热路径（每键）只产生 `cursor-delta` + `damage-between`，**不构造
  `focus-transition`**；只有 path 变化（切 pane/scope/modal）才进事务。
- 禁止命令层直接 `begin`/`commit`/`abort`；`deactivate-binding` 仍作为内部
  convenience 存在（`(to-path nil)`），但不是公开入口。

### 3.2 条件与 restart

```lisp
(define-condition focus-error (error) ...)
(define-condition stale-generation (focus-error) ...)
(define-condition cursor-detached (focus-error) ...)
(define-condition navigable-boundary (focus-error) ...)
(define-condition projection-error (focus-error) ...)
(define-condition invalid-focus-state (focus-error) ...)
;; restarts: abort-transition / retry-projection / use-empty-damage /
;;           cancel-async-session / continue-with-old-binding
```

- `with-focus-transition` 内部用 `unwind-protect` + `handler-bind`；投影抛错不能污染
  binding，异步回调按 generation 丢弃并记 trace。
- 每种失败必须有 restart；不静默吞。`navigable-boundary` 是“到头”的条件包装，
  caret 移动总函数仍按现有约定返回 NIL（不抛），只有显式 `:errorp t` 才抛。
- 条件/restart 的验收在 FM1.1 的 `check-focus-protocol`，FM1.6 扩到矩阵。

### 3.3 事务顺序

`apply-focus-plan` 固定顺序（每一步写 journal）：

1. 关闭旧 leaf 的 IME preedit（按 context 的 `ime-policy` commit/cancel/suspend）；
2. 应用 path 变化（context 激活/挂起、modal push/pop、scope enter/exit）；
3. 写 `event-target` 的 `port-keyboard-input-focus`（唯一写点）；
4. 更新 active leaf cursor 与挂起 context 的 `focus-state`（旧 leaf 变 inactive，
   新 leaf 变 active）；
5. 计算并应用 damage（旧/新 geometry）；
6. `ensure-visible` / 滚动（返回滚动量，不直接改滚动状态）；
7. 更新 IME text-input position 与候选窗锚点；
8. overlay/sheet 的 raise/lower/adopt；
9. generation +1，写 trace。

非局部退出时按逆序 undo 1–8；`abort` 后 `from-path` 的全部 context 状态必须恢复
（含 pane、location、selection、goal）。

## 4. 投影与 view-services

### 4.1 契约

每个 view 实现 `view-cursor-geometry`、`view-cursor-at-point`、`view-rect->cursor`、
`view-ensure-visible`、`view-scroll`、`view-preferred-cell`、`damage-between`。
要求：

- `location → geometry`：`view-location-geometry` 是热路径入口（每键 cursor-delta
  用它，不构造临时 cursor）；
- `cursor → geometry`：返回 `geometry-rect` 列表（rect/space/clip/role），供画/
  命中/局部重画；`view-cursor-geometry` 默认退到 location 版本，子类再加 side/
  prefix 提示；
- `point → cursor`：点击/拖选/hit-test；
- `rect → cursor`：必须与 geometry 互逆（同一像素点同一 cursor/location）；
- `ensure-visible` / `scroll`：返回滚动量 + 锚点，不直接改滚动状态；
- `preferred-cell`：读 `text-cursor-goal` + 软换行 side 决定定侧；goal 是 cursor
  状态，view 只读，不把 goal 存成第二份。

现有锚点：`code/typesetting/content-lines.lisp` 的 `layout-stop-geometry`（364）、
`layout-gap-at-pixel`（503）、`caret-cell` 与 `code/gui/clim-esa/document-surface.lisp`
的 `document-surface-caret-pixels` / `-caret-cell` / `-caret-rect`；picker 用行几何，
form 用字段矩形，window 用 pane 矩形。

### 4.2 投影状态

投影缓存以 `(layout-revision, style-epoch, font-epoch)` 为 key。view 不写 cursor，
也不直接写 scroll；缓存失效必须能从 transition/delta 的 revision 推出来。
view-hints（`caret-presentation` 的 side、前缀停靠位）按 `(view, cursor-id)` 存；
`goal` 是 `text-cursor` 状态，投影只读，不另存一份。

### 4.3 编辑映射与惰性校验

- 文档编辑/undo 产生新的 navigable revision 与位置映射函数；
- **所有**注册 cursor 都要映射，不只活动那个；活动 cursor 即时映射，非活动 cursor
  按 revision 惰性校验（打开/投影前校验），失败报 `cursor-detached` 并按规则回退；
- 没有裸 index、没有过期缓存（C2）。

### 4.4 geometry 与 damage 分开

- `view-cursor-geometry` / `view-location-geometry` 返回**当前**几何；
  `damage-between (view old new &key revision extra)` 用旧/新几何 + 显式
  invalidate 算 damage（revision 由调用方给）；不要拿 geometry 当 damage，也不要
  把 damage 当投影结果。
- 每键只产生 `cursor-delta`（old/new location + damage）；只有 active path 变化
  （切 pane/scope/modal）才进 `with-focus-transition`（C29）。
- damage 是 `(geometry-rect, revision)` 的集合；`geometry-rect` 内含
  rect/space/clip/role；damage 本身带 revision。跨空间必须显式转换。

## 5. GUI 运行时合同

实现可以分片（FM1.1–FM1.6），但这些合同在 FM1.0 定死，否则后面会在真实窗口里
反复修残影、丢键和状态机半开。

### 5.0 OS 与 frame 焦点

- 两个正交状态：`frame-focus-state`（`:active` / `:inactive`，键盘焦点）与
  `frame-visibility`（`:visible` / `:obscured` / `:minimized` / `:hidden`）。
  “有效输入”= focus-active 且 visible；只有有效输入的 frame 的 binding 收键盘；
  其它 frame 保留 active path，但不收键、不闪、不更新 IME。
- 接入 CLIM 的 `window-manager-focus-event` / port 的 activate/deactivate；
  minimize/restore、被其它窗口遮挡、应用切后台都要有确定状态。遮挡不改
  `frame-focus-state`，只改 visibility；最小化才是 `:minimized`。
- 失焦时：按 context 的 `ime-policy` suspend/commit/cancel（§5.5）；暂停闪烁
  （如果启用）；模态不自动关闭，但输入暂停；超时/异步会话按 §5.7 继续或暂停。
- 重新获得焦点：恢复原 active path，不“跳”到别的窗格；IME 锚点重设；不重放整帧。
- 多 frame（帮助窗口、独立文档窗口）：同一时刻只有一个 OS-active frame；各 frame
  的 active path 独立；键盘路由按 OS 焦点，不按 `*application-frame*` 猜。
- 外部事件入口统一 `handle-frame-focus`，不允许各 pane 自己监听 WM 事件。
- **接口**：`frame-focus-state`、`frame-visibility`、`handle-frame-focus`、
  `with-focus-transition :reason :focus-loss`。**验收**：失焦/恢复不丢 active path、
  不吃后台键、IME 不残留；多 frame 只有 active+visible 收键
  （FM1.3 的 `check-frame-focus`）。

### 5.1 转移：串行、原子、不可重入

- 唯一入口 `with-focus-transition`（§3.1）；`begin/commit/abort` 是宏内部实现。
- 同一 frame 同时只有一条 transition；转移中再次请求焦点变化：队列**请求**
  （context-id/scope-key/cursor/reason/generation），出队时重新解算；同目标合并，
  过期 path/generation 丢弃。禁止嵌套、禁止“最后写入者赢”。
- `focus-transition` 状态机 `:pending/:committed/:aborted`，另有
  `projection-status :complete/:deferred`；持 `focus-plan` + journal。
  `commit`/`abort` 只接受 `:pending`，重复调用报 `invalid-focus-state`（不是幂等
  no-op）。
- `focus-plan` 至少带：from/to `focus-path` 快照（含每层 context 的 `focus-state`）、
  reason、generation、damage set、effect 描述（IME/overlay/scroll）。
- 所有 context path/port-focus/焦点切换写入都经这一个入口；命令、鼠标、布局回退、
  窗口切换不得各自 setf。
- 转移中途抛错：`abort` 逆序 undo journal，回到 `from-path`；清掉半开 modal/sheet；
  投影抛错不能污染 context path。
- 异步回调（问题答案、补全结果、M-x provider、isearch 延迟）带
  `(frame, context-id, generation)`；转移/关闭后不匹配的回调直接丢弃。
- `projection-status :deferred` 是唯一降级：path/state 原子提交，投影/chrome 下一帧
  补齐；damage 完整记录、repair 幂等，下一次 transition 前先完成 repair。
- **验收**：`check-focus-transition`（FM1.2/FM1.3 起）在中途 error/throw/
  return-from 后断言 `from-path` 的 context 状态完整恢复、只有一个活动视觉光标。

### 5.2 damage 代数与坐标空间

- damage 是 `(geometry-rect, revision)` 的集合；`geometry-rect` 内含
  rect/space/clip/role。`space` 至少分 `:device` / `:pane` / `:content` /
  `:layout`；跨空间必须显式转换。
- 遮挡与 z-order：覆盖层 raise/lower、模态卡片、聊天列收起都会让旧 damage 失效；
  damage 计算要保守（多算可以，少算就是残影），重画前按 clip 求交。
- dirty 合并：transition/cursor-delta 只产生 damage，不直接画；frame 线程按
  “内容 → 选区 → active cursor → inactive/preview → overlay → chrome”的顺序合并
  重画。
- replay 幂等：同一状态重放两次，记录数与像素一致；blink/动画相位独立于 replay。
- 坐标空间由 view-services 负责（§4）；damage 只带 space 标签，不自己猜。
- 光标闪烁：当前是**静态块**，合同明确“无闪烁”；若以后启用，相位不得被
  transition/replay 重置、失焦暂停。
- **验收**：`damage-between` 旧/新矩形完整、replay 幂等、遮挡/clip 正确；像素回归
  用现有 `caret-point` / `chat-caret-repaint` / `repaint-idempotence` 口径。

### 5.3 事件路由与指针优先级

一条事件路由，不允许第二套：

```text
keyboard → active binding（含 command table / prefix / type-ahead）
pointer  → modal sheet > grab/capture > hover > click-to-focus > pane default
timer    → frame 队列（不直接改 binding）
window   → frame-focus-state（§5.0）
```

- 禁止裸写 `port-keyboard-input-focus`；它由 active path 叶子的 event-target 派生。
  2026-12-14 复核：`python3 dev/probes/check-focus-port-writes.py --list` 报
  total 0；旧基线 13 处（binding 10 / legacy 1 / OS restore 2）和旧文列的 8 个
  行号只作历史。FM1.2–FM1.4 已把它们收进 `activate-context` /
  `with-focus-transition`。
- 模态循环（`read-gesture`/`accept`）可以保留，但必须：安装 binding → 通过同一
  路由读 → 关闭时 drain/cancel → 不把事件留给下一个 binding；resize/close/timer
  事件不能被循环吞掉；循环内不得重入 transition。
- 指针优先级：模态必须声明点外面行为（`:ignore` / `:dismiss` / `:focus-outside`）；
  hover/滚轮不改 keyboard binding；点击可聚焦 pane 的顺序是
  hit-test → activate context（含 pane）→ 落 cursor → damage。
- 拖拽锚点、inline object/sketch 的 pointer capture：binding 切换时保留还是取消
  必须显式；不能留下“焦点走了、鼠标还抓着”。
- type-ahead、`C-x` 前缀、M-x 参数读取都走 command table/prefix 状态；focus 只决定
  用哪张表，不直接解释原始键。模态输入自己的查询状态（M-x query、isearch query）
  属于 context 的 async session（§5.7），不是 cursor。

### 5.4 可见焦点语法与 record role

| 状态 | 画法 | record role | 收键 |
| --- | --- | --- | --- |
| active caret | 实心块 | `:caret` | 是 |
| inactive caret | 空心/暗色 | `:caret-inactive`（新） | 否 |
| selection / region | 选区高亮 | `:selection` | — |
| mark set（多选勾选） | check / pill | `:mark` 或内容 paper | — |
| hover | 轻微描边 | `:hover`（可 ephemeral） | 否 |
| preview（isearch/补全） | 预览光标/匹配色 | `:preview-caret` | 提交前否 |
| IME preedit | 下划线/组合文本 | `:preedit` | — |

每种 binding 的可见性策略：

| binding | 底层 caret | 非活动 pane caret | 说明 |
| --- | --- | --- | --- |
| editor | active | 空心/暗色（可选） | 分窗默认空心 |
| chat input | active | 编辑区不画 | 互斥 |
| chat transcript | active | 输入框不画 | 互斥 |
| question modal | **隐藏** | 不画 active | 选中行高亮是唯一光标 |
| M-x modal | **隐藏/冻结** | 不画 | 候选行高亮 |
| help/temporary | 底层隐藏 | 不画 | 链接焦点/标题高亮 |
| isearch preview | 底层冻结 | 按 view | `:preview-caret` 不等于 active |

`caret.md` 的 I10 要求 history 里恰好一条 `:caret` 记录；引入 inactive/preview 后
扩 `check-caret-records`：active `:caret` 恰好一条，`:caret-inactive` /
`:preview-caret` 按 view 计数，父级仍是 content wrapper。主题要有对应样式，保证
“哪根是活动焦点”视觉上无歧义。**验收**：FM1.2/FM1.3 的 record 探针 + golden
screenshot/record。

### 5.5 IME 生命周期

- 每个 context 显式声明 `ime-policy`；默认：

  | context | 正常 deactivate | OS focus loss | 关闭/取消 |
  | --- | --- | --- | --- |
  | editor / pane | commit | suspend | cancel |
  | question / M-x / isearch | cancel | suspend | cancel |
  | ask-pane | commit（已校验字段） | suspend | cancel |
  | 只读/picker 无文本输入 | ignore | ignore | ignore |

- deactivate leaf：按 `ime-policy` commit/cancel/suspend preedit，清旧 preedit 记录；
- activate leaf：把 text-input position 设到新 cursor 的投影位置，重置候选窗锚点；
- 同一 context 内 cursor 移动：只更新 position；
- frame deactivate / OS focus loss：按 `ime-policy` suspend/commit/cancel；恢复时
  重设锚点；
- IME 回调带 `(frame, context-id, generation)`；context 已关闭/已切换的
  preedit/commit 结果直接丢弃，不得写进新 context 的 buffer；
- **验收**：切分窗、开 M-x、进问题框、公式 enter/exit、失焦/恢复后，候选窗不留在
  旧位置、组合文字不进错 buffer（FM1.3/FM1.4 的 IME 组）。

### 5.6 线程、锁与性能预算

- cursor、context registry、active path、port focus、transition 只在 frame 线程写；
  worker 不直接改。
- worker/agent 的文档编辑：事务在 worker，context/cursor 映射请求排到 frame 线程；
  活动 context 即时映射，挂起 context 按 revision 惰性校验。
- 投影读取/缓存在 pane paint lock 内；不跨 pane 嵌套锁；path 切换不阻塞 worker；
  worker 不直接绘制（沿用 AGENTS 的 paint lock 规则）。
- 性能预算（记录，不新增门禁）：
  - key→caret 的 p95 不明显高于现有基线；
  - path 切换不整帧重放，单次 transition 的 damage 面积有上限；
  - 10MB 文档 + 4 分窗：reconcile 所有 context、切 pane、开/关 picker 的耗时基线；
  - picker 打开/关闭、1000 行候选的滚动/过滤延迟；
  - 每 cursor 的内存占用与 generation 泄漏检查。
- 超预算时优先惰性映射/延迟投影，不退回“整帧重放”或“每次全量重排”。
- **验收**：FM1.1 的微基准 + FM1.6 的延迟预算记录；每键不构造 transition/plan 用
  计数断言。

### 5.7 异步会话与布局突变

异步会话（问题框、M-x provider、补全、isearch、ask-pane）必须定义：

- pending / queue / timeout / cancel 状态；关闭、超时、Esc、点外面、frame 关闭
  五个来源同时发生时谁赢；
- context 关闭时：pending 请求是 cancel 还是 commit；回调带 `(context-id,
  generation)`，过期丢弃；
- transition 中途出错/取消：async session 一并收掉，不留半开卡片/浮层；
- 问题多问队列推进、M-x provider 异步返回、isearch 延迟匹配都按同一套生命周期。

布局突变必须定义焦点回退：

- resize / split / unsplit / close pane / 帮助整窗 / 聊天列收起 / theme / font /
  DPI 变化时，active pane 或 modal 的 anchor 可能消失；
- active pane 被关：按确定顺序回退（同 group 邻居 → 主编辑区 → 输入框/对话区），
  并重算 damage/IME；被关 pane 的 context 树 suspend 或销毁，按 lifetime 决定；
- modal anchor 被关：`reanchor` 到最近祖先或关闭 modal，按 kind 写死；不能留下
  “modal 还在、anchor 没了”；
- 转移中的 layout 变化：transition 可取消/重算，不能把旧坐标写进新布局；
- 窗口关闭/frame 关闭：先 abort transition，再收 async session，最后摘 sheet。
- **验收**：FM1.3 的布局突变组（close active pane、resize、split/unsplit、
  theme/font/DPI）+ 随机 fuzz 中不丢键。

#### 5.7.1 异步会话矩阵（DF1.3a，2026-12-15）

统一规则：每个表面只有一个终态；第一个到达的来源把 state 写死，后到的来源不覆盖。
纯层 `ASYNC-SESSION` 的 `generation` 由 `begin` 递增，`accept-result` 先查 generation，
再查 timeout，最后查 `:pending`；旧回调返回 `:stale` 且不写 result。

| 表面 | pending / queue | timeout | cancel / 提交 | 过期回调防护 |
| :--- | :--- | :--- | :--- | :--- |
| 问题框 | `frame-user-question` + `frame-user-question-queue`；一帧一个可见问题，其余排队。`pending-question` 记录 answer/cancelled-p/aborted-p/index/answers/pane-state | `answer-user-questions` 的 deadline（`user-question-timeout`，默认 1h）；到点置 aborted-p，轮询返回 NIL，watcher 每 0.2s 收浮层 | 选择提交写 answer；Esc/Cancel 写 cancelled-p；后端 abort-p 或 frame 关闭写 aborted-p；`%advance-question-queue` 推进下一问 | 没有 `async-session`；用 `pending-question-pane-state` 的 handle 身份和一次性终态标志；旧 watcher 发现 handle 不匹配就停 |
| M-x provider / SMEX | 同步 read-gesture 循环；无异步 pending | 无会话超时；`:timeout 0.05` 只是键盘空闲轮询 | Return 接受；Esc/C-g 取消；frame 关闭 unwinding 收尾 | 没有异步回调，generation N/A；provider 当前同步返回 |
| 补全 | `completion-session-pending` 派生自 `async-session`；每 frame 一个当前会话，新请求结束旧会话 | `async-session-begin` 默认 deadline 3600s，但补全路径没有轮询 timeout 的调用，等价无表面超时 | `completion-end-session` 取消 async-session；Esc/C-g；文本/光标变化、接受、新补全 | token = `async-session` generation；`completion-deliver` 同时校验 token、pending、当前 point，旧结果丢弃 |
| Isearch | 同步 read-gesture 循环；cursor preview 事务；无 pending | 无 | C-g/Esc rollback；Return commit；`abort-gesture`/unwind 关闭 modal binding | 没有异步回调，generation N/A |
| ASK-PANE | state 未 done = pending；一次表单一个 state，无队列（多问队列在问题框层） | 可选 `:timeout` 调度 `ask-pane-finish :cancel t`；问题框自己传 abort watcher、不传 ASK-PANE timeout | OK 提交；Cancel/Esc/快捷键取消；`ask-pane-submit :cancel t`；超时 | 无 generation；`done` one-shot + 问题框层的 pane-state handle；重复 finish/callback 被 done 挡住 |

关闭来源谁赢（“用户关闭”含接受/取消按钮；`点外面` 只有显式处理器才算）：

| 表面 | 用户完成/取消 | 超时 | Esc | 点外面 | frame 关闭 |
| :--- | :--- | :--- | :--- | :--- | :--- |
| 问题框 | 选择/Cancel 写终态；轮询按 answer → cancelled → aborted 读 | 置 aborted-p，轮询返回 NIL，watcher 收框 | 等价 Cancel | 没有 outside-close，模态卡片不因此关闭 | turn 轮询看到 frame 不再 enabled → aborted-p；frame 销毁收掉 UI |
| M-x provider | Return 接受；C-g/显式取消收尾 | 无 | 取消 | 只把键盘焦点交回迷你缓冲，不关闭 | read loop 的 unwind-protect 关闭 overlay/binding |
| 补全 | 接受、文本/光标变化或新补全结束会话 | 无有效表面超时 | 取消 | 没有 outside-close | frame 自带会话一并丢弃；异步结果因 token/会话失效被丢弃 |
| Isearch | Return 接受；C-g/Esc 取消 | 无 | 取消/rollback | 指针事件未绑关闭，循环响铃 | modal binding 在 unwind-protect 中关闭 |
| ASK-PANE | OK/Cancel 按钮 | 可选定时器调用 finish :cancel | Cancel | 没有 outside-close，模态表单不关闭 | pane 随 frame 销毁；callback 由 done/父层 handle 约束 |

矩阵结论：当前真正接 `async-session` 的生产表面是补全；问题框/ASK-PANE 用一次性终态与
handle 身份防止旧 watcher/回调重入，M-x provider 与 isearch 是同步实现、不存在过期异步
回调。M-x provider 的“异步返回”在当前代码里是 N/A，不是已实现能力；若将来接入异步
provider，必须复用 `async-session` 的 generation 与 `accept-result`/stale 语义。

探针：`dev/probes/check-focus-async-matrix.lisp` **17/0**（generation、cancel/timeout
先到、settle 只写一次、completion token）；表面生命周期回归：问题框 48/0、ASK-PANE
12/0、ASK-ASYNC 4/0、M-x 11/0、isearch 19/0、补全 16/0。

### 5.8 覆盖层 / sheet 生命周期

- modal context 拥有自己的 sheet：adopt/raise/lower/disown、resize、pointer
  transparency、关闭顺序；
- modal layer 与 sheet 栈必须一致：context 关了 sheet 没摘、或 sheet 关了 context
  还在，都是 bug；
- help / temporary / question / M-x / ask-pane 统一走这套生命周期；
- z-order：modal > transient > base；视觉叠放与焦点归属一致；
- resize/DPI 变化时覆盖层重新定位/翻转（上方放不下放下方），不能钉在旧坐标。

### 5.9 picker 作为一等 widget

M-x / 问题框 / 补全不是“带 index 的列表”：

- 候选可能上万，需要虚拟化：只排可见行、稳定滚动锚点、增量过滤；
- 行高可变、CJK/RTL、截断、推荐 chip、空结果/no-match、provider 错误；
- 弹层按 caret 位置 placement + flip，避开屏幕边缘/输入框；
- 内部滚动、键盘 repeat、type-ahead、查询框自己的 IME/composition；
- 问题多选要勾选状态、全选/反选、确认语义；
- M-x 和问题框共用 list cursor，但各自 projection/widget；不要逼它们共用布局。

### 5.10 可观测与视觉 QA

`editor {op:"state"}` 至少扩成：

```text
frame-focus:  :active/:inactive
visibility:   :visible/:obscured/:minimized/:hidden
focus-path:   [{id, kind, key, state, generation}]
active:       {...}
port-focus:   ...
cursors:      [{navigable, position, revision, active-p, rect, space}]
overlays:     [{kind, sheet, modal, z}]
last-transition: {from-path, to-path, cause, generation, projection, damage}
```

`input-trace` 的焦点转移带 cause、generation、old/new；`editor {op:"paint-trace"}`
能对上一次 transition 的 damage 追到线程/入口/脏区。

视觉 QA（至少抽样，不做全覆盖门禁）：

- golden screenshot / record snapshot：同一 focus transition 在亮/暗主题、不同 DPI、
  不同 pane 宽度下**归一化 geometry / record 结构一致**（不要求跨 DPI 像素相等）；
  active/inactive/preview 可区分；
- 随机事件序列 fuzz：open/close modal、split/unsplit、streaming、resize、click、
  失焦/恢复混合，断言 C1–C31；
- 压力：连续开关 M-x/问题框、isearch 中 resize、问题超时、1000+ 候选滚动；
- 延迟预算按 §5.6 记录；
- 可访问性：对比度、focus ring、HiDPI 下光标厚度/命中区域、RTL/CJK 行高；
  屏幕阅读器/焦点播报至少留 hook（个人工作室可降级，但不能没有位置）。
- **验收**：FM1.6 的 `check-focus-unification` / `check-focus-transition` /
  `check-focus-protocol` + 一组 golden/fuzz/压力记录；没有 golden 或活窗证据不算
  GUI 完成。

#### 5.10.1 C24 QA 结果（DF1.3b，2026-12-15）

只记录离屏/纯层预算与显式缺口，不设永久门禁。

| QA 项 | 结果 | 证据/预算 |
| :--- | :--- | :--- |
| 同状态 golden（默认/亮/暗） | 通过 | `check-focus-golden` 5/0；临时加载 `eikonal-light`/`eikonal-dark` 各 5/0；暗主题首帧颜色确实换成深底 |
| golden（窄 pane 宽度 720×910） | 通过（同状态） | 临时 layout 变体 5/0；跨宽度/跨主题归一化 geometry/record 未做，CANNOT_CHECK |
| golden（DPI 1.5） | CANNOT_CHECK | 没有跨 DPI 截图/record 归一化基线；`check-resize-caret` 11/0 覆盖 DPI 1.5 下 caret/IME 几何重算 |
| 随机事件 fuzz（纯状态机） | 通过 | `check-focus-fuzz` 6/0，200 步，seed 20261212；modal push/pop、replace、排队、抛错、cursor/damage |
| GUI 事件 fuzz（open/close、split/unsplit、streaming、resize、click、失焦恢复混合） | CANNOT_CHECK | 当前只有纯状态机 fuzz，没有混合 GUI 事件 harness |
| 压力：10MB + 4 view + 1000 候选 | 通过（纯层） | `check-focus-bench`：key→caret+delta p50 0.88µs/p95 0.96µs；编辑映射 4 cursor + 4 view p50 0.45µs/p95 0.53µs；1000 行 picker 打开/关闭 p50 248µs/p95 283µs；过滤 p50 173µs/p95 179µs；滚动 p50 1.19µs/p95 3.27µs；每键不构造 transition/plan。4 view 是纯层模拟，真实 4 分窗 GUI 压力 CANNOT_CHECK |
| 延迟预算（离屏 frame） | 通过 | `check-focus-latency` 8/0：分窗点击 p95 12.7ms、问题框打开 25.7ms/关闭 5.6ms/移动一行 6.5ms、M-x 打开 1.9ms/关闭 0.013ms，全部低于 200ms 预算 |
| 主题/字体切换 | 通过 | `check-theme-fonts` 26/0；运行中换族/metrics、CJK 粗斜体回退、只读 transcript profile 保留 |
| 对比度 | CANNOT_CHECK | 有 `eikonal-contrast` 主题，但没有对比度比率检查器/记录 |
| HiDPI 光标/IME | 通过（几何） | `check-resize-caret` 11/0 含 DPI 1.5 caret rect 与 IME 锚点重算；HiDPI 像素 golden 仍属上面的 CANNOT_CHECK |
| CJK/RTL 标签（纯层） | 通过 | `check-picker-i18n` 4/0：CJK/希伯来/阿拉伯标签不反转、不丢失、环绕保持身份 |
| RTL 实际排版 | CANNOT_CHECK | 没有活窗 RTL 视觉/行高记录 |

结论：C24 的可测项已记录；明确 CANNOT_CHECK 的是跨主题/DPI/宽度的归一化
golden、混合 GUI 事件 fuzz、真实 4 分窗压力、对比度比率和 RTL 实际排版。它们不
伪装成通过，也不新增门禁。

## 6. 覆盖矩阵

目标状态（不是现状）；“切片”列是首次落到哪一片。

| 交互面 | L0 容器 | L1 指针 | 备注 | 切片 |
| --- | --- | --- | --- | --- |
| 文本/块文档 | document 树 | gap + side；point+anchor | side 是视图消歧 | FM1.5 |
| 公式 | formula 树（嵌套） | cell path | scope context；enter/exit，父 context 快照 | FM2 S4c |
| 表格 | 单元格网格（嵌套） | cell + row/col | 同上 | FM2 S4b |
| M-x | 命令序列（按 query 过滤的派生序列） | index + query | activate=执行 | FM1.4 |
| 问题单选 | 选项序列 | index | activate=选中 | FM1.2 |
| 问题多选 | 选项序列 | primary + mark set | activate=勾选/确认 | FM1.2 |
| 自由文本/表单 | 字段序列 / 文本框 | field index / text caret | 字段间 Tab | FM1.2 |
| isearch | 匹配序列（派生） | match index + base cursor | preview 事务 | FM1.4 |
| 补全 | 候选序列（派生） | index + insertion point | preview 事务 | FM1.4 |
| dired | 条目序列 | index | activate=打开 | FM1.2（列表 cursor） |
| 帮助链接 | presentation 序列 | index | activate=打开 | FM1.6（矩阵） |
| 分窗 | 窗口树/叶子序列 | pane index | activate=切 active path | FM1.3 |
| 缓冲区/标签 | buffer 序列 | index | activate=切换 | FM1.6 |
| 聊天输入 | document（buffer 子类） | text caret + selection | pane scope；与 transcript 互斥 | FM1.3/FM3 |
| 聊天/帮助 transcript（只读） | document（`:BUILDER`） | caret/selection（只读） | 只读 scope；可选焦点 | FM1.6 |
| ASK-PANE 字段 | 字段序列 + 文本框 | field index / text caret | modal context + scope | FM3 |
| 跳转历史 | marker 栈 | 无独立 cursor | 挂在 cursor 上 | FM1.5 |

### 6.1 什么不是 cursor

- hover、IME composition、鼠标位置、滚动位置、窗口位置不是 cursor；
- IME 是 context 生命周期的一部分（§5.5）；hover/滚动是投影/输入细节；
- 侧（side）、前缀停靠位是 projection state，不是 cursor 位置；`goal` 是
  `text-cursor` 的模型状态（不是 view 的第二份）；
- 选区 anchor/mark 是 cursor 的一部分，但不是独立 cursor；
- `focus-target` 不是 cursor：它是 active path 的只读投影（派生 event-target/
  命令表/可见 caret/owner），从上下文图派生而不是反过来。

### 6.2 现状 → 目标对照

| 现状 | 目标归属 | 迁移片 |
| --- | --- | --- |
| `focus-target` / `frame-focus-owners` | active path 叶子投影 + context 树 | FM1.2（问题）、FM1.3（pane）、FM4 |
| session `view-state` caret | `text-cursor` 的 location | FM1.5 |
| buffer `edit:point` | 兼容投影/legacy adapter | FM1.5 |
| `port-keyboard-input-focus` 0 处直接写点（2026-12-14 复核） | `activate-context` 唯一写点 | FM1.2–FM1.4 |
| `question-overlay-state` index/previous-focus | `list-cursor` + focus-state 快照 | FM1.2 |
| `smex-session-selected` / overlay | `list-cursor` + 派生 navigable | FM1.4 |
| `completion-session-index` | 同上 | FM1.4 |
| isearch 私有循环 + `original-caret/original-selection` | context 安装 + preview 事务 | FM1.4 |
| ask-pane 字段值 | `form-cursor` | FM1.2 |

## 7. 不变量 C1–C31（归属与验收）

每条只有一个落点；“验收”列是 FM1.6 统一探针的组名，早期片先做局部探针。

| # | 不变量 | 落点 | 验收 |
| - | --- | --- | --- |
| C1 | 每个 cursor 绑定唯一 navigable + revision；位置始终合法或显式 detached | `eikonal.focus` types + cursor | protocol（detached 条件） |
| C2 | 编辑/undo 映射所有 cursor；没有裸 index，没有过期缓存 | 文档映射 + cursor registry | unification（编辑/undo 组） |
| C3 | 每个 frame 恰好一条 active path 和一个叶子 binding；活动 cursor 唯一；挂起 context 可画但不可输入 | context/path | singularity |
| C4 | modal layer 与 scope 分开：scope enter/exit 成对并经 context 快照恢复，modal 按 base-path push/pop；退出恢复 `from-path` 的全部 context 状态（含 pane/location/selection），不是 cursor 栈，也不是只恢复一个 binding 快照 | context/transition | transition（scope/modal） |
| C5 | 模型操作只经 cursor API；没有直接 setf position/index | cursor | protocol（静态审计） |
| C6 | view 不写 cursor；model 只通过显式 view-services 计算位置；side/prefix 是投影，goal 是 `text-cursor` 状态（由 cursor 操作写，投影只读） | projection | protocol |
| C7 | event-target、命令表、可见光标、owner 由 active path 派生，单写点；binding 是叶子投影 | context/path | singularity |
| C8 | 事务：preview 不提交，abort 回滚，commit 保留；与 undo 的边界明确 | transaction | transition（preview） |
| C9 | 跳转记 marker；return 跨编辑仍可用 | marker | unification（jump） |
| C10 | hover / IME / 鼠标 / 滚动不是 cursor（IME 是 context 生命周期的一部分） | model boundary | 静态审计 + protocol |
| C11 | 每个 CLIM frame 恰好一条 active path 和一个叶子 binding；多 frame 各一条；不存在进程级单例光标 | context/frame | singularity（多 frame） |
| C12 | 每次 path 转移产出完整 `focus-transition`：旧/新光标矩形、选区/高亮、chrome、IME、ensure-visible；path/state 原子提交，投影允许一次 `:deferred` 但 damage 完整、repair 幂等；一次转移只有一个 active 视觉光标 | transition | transition |
| C13 | 投影是双向的：cursor→rect、point→cursor、rect→cursor、ensure-visible/scroll；每个 view 自己实现 | projection | protocol（假 view 互逆） |
| C14 | 指针路由有固定优先级：modal sheet > grab/capture > hover > click-to-focus > pane default；模态必须声明点外面的行为 | routing | unification（pointer） |
| C15 | context 转移的 IME 生命周期固定：按 `ime-policy` 提交/取消/挂起 preedit、更新 text-input position、重置候选窗 | IME | transition（IME） |
| C16 | 线程归属固定：cursor/context registry/active path/port-focus 只在 frame 线程写；worker 编辑经队列映射；投影在 paint lock 内 | threads | protocol + 并发探针 |
| C17 | 可观测 schema 固定：focus-path、active cursor、port focus、cursor 投影矩形、last transition；`editor state` 与 input trace 能回答“为什么是这个焦点” | observability | 活窗/离屏 state 探针 |
| C18 | OS/frame 焦点：只有 focus-active 且 visible frame 的 binding 收键盘；deactivate 按 `ime-policy`/暂停 blink；activate 恢复原 active path，不跳焦点 | frame focus | singularity（frame） |
| C19 | transition 串行、path/state 原子、不可重入；队列存请求并出队 revalidate；错误回滚 `from-path`；异步回调按 generation 丢弃过期结果 | transaction | transition |
| C20 | damage 是带 `space/clip/revision` 的集合；遮挡/裁剪/dirty 合并；replay 幂等；blink 相位独立于重画 | damage | protocol + golden |
| C21 | 每种 context kind 有明确的光标可见性策略；active 唯一且视觉主导；模态隐藏底层 caret | visibility | records + golden |
| C22 | 异步会话有 pending/timeout/cancel/generation；关闭/超时/Esc/点外面有确定赢家 | async | transition（async） |
| C23 | 布局突变（resize/split/close/theme/font）有确定焦点回退/关闭规则；transition 可取消/重算 | layout | singularity（layout） |
| C24 | 视觉 QA 与预算：golden screenshot/record、随机事件 fuzz、压力测试、key→caret/transition 延迟预算、对比度/HiDPI/RTL | QA | FM1.6 |
| C25 | 类型与身份：`deftype` 覆盖 revision/generation/space/role/unit/reason；location/geometry/damage/plan/marker 是不可变值；cursor/binding/view/transition 有明确身份；print/相等/copy 语义写死 | types | protocol |
| C26 | 单一事务入口：`with-focus-transition`；`commit`/`abort` 只接受 `:pending`，重复调用报 `invalid-focus-state`（不是幂等 no-op）；不存在并行的 begin/deactivate 两套入口 | transaction | protocol |
| C27 | 两阶段副作用：`focus-plan` 只存值/effect 描述；apply 写 journal；abort 逆序 undo；commit 前不产生不可回滚副作用 | transaction | protocol |
| C28 | 条件/restart：`focus-error` 层级覆盖 stale-generation/cursor-detached/invalid-focus-state/projection-error/boundary；每种失败有 restart | conditions | protocol |
| C29 | geometry / damage / cursor-delta 分离：view 返回当前 geometry，damage 是旧/新差；每键只产生 cursor-delta，不构造 focus-transition | projection/damage | protocol（计数） |
| C30 | path/状态快照与激活：from/to 是 `focus-path` + 每层 context state 快照；binding 快照只是叶子投影；`cursor-activate` 返回 action 或先提交再执行，禁止在 cursor 操作栈上重入 transition | transaction | protocol |
| C31 | 协议布局：`eikonal.focus` 的 protocol/types/conditions 先于实现；导出面当前 441（FM1.1 时 192；F4.1–F4.6 新增 path/queue API，UC2 新增 binding 状态/叶子投影）；DF1.3c 冻结在 441，新增须同步基线并说明理由，internal 拆分留后续窗口；`eikonal.api` 只 re-export 稳定符号 | package | protocol（包/导出） |

### 7.1 当前状态（2026-12-15，快照不是门禁）

C 编号保持稳定；这里只给“今天到哪了”，证据以 FM1/FM2/FM3/FM4 任务页为准。
2026-12-15 人工复核：C1–C31 共 17 done / 14 probe / 0 deferred（C22 由 §5.7.1 与 `check-focus-async-matrix` 收口；C24 由 §5.10.1 记录，含显式 CANNOT_CHECK）。

| 状态 | 条目 | 说明 |
| --- | --- | --- |
| done | C3, C4, C7, C8, C10, C11, C19, C20, C21, C22, C24, C25, C26, C27, C28, C29, C30 | 已有实现 + 探针；C4 scope/modal 代数、C19 queue/deferred、C30 path 计划在 F4.2/F4.3/F4.6 落地；C3/C7/C11 的主编辑叶子投影与 cursor 状态由 UC2 的 `check-focus-binding` 覆盖；C22 由 §5.7.1 异步矩阵与 `check-focus-async-matrix` 覆盖；C24 由 §5.10.1 QA 记录覆盖 |
| done | DF1.2c binding 投影冻结 | `focus-frame` 的 binding 缓存对外只读（18 个引用，baseline 18；`python3 dev/probes/check-focus-binding-legacy.py --list`）；内部写只由 `%INSTALL-FRAME-BINDINGS` 做；不是第二条 active path；2026-12-15 活窗 L3 已补（focus-binding 22/0、focus-transition 16/0、multi-frame 10/0） |
| probe | C1, C2, C5, C6, C9, C12, C13, C14, C15, C16, C17, C18, C23, C31 | 已实现但证据/边界不全；C6 的 goal 归属本次改为 text-cursor |

### 7.2 正交分组（不重编号）

C 编号保留给旧文档/探针引用；实际验收按 10 组做，避免 31 条各说各话：

| 组 | 条目 | 关注点 |
| --- | --- | --- |
| G1 焦点图 | C3, C4, C11, C30 | active path、scope/modal、path 快照 |
| G2 指针身份 | C1, C2, C5, C9 | location/navigable、映射、cursor API、marker |
| G3 投影/damage | C12, C13, C20, C29 | geometry、命中、damage、cursor-delta |
| G4 输入/策略 | C6, C7, C14, C18, C21 | view 不写 cursor、owner/command-table、路由、frame、可见性 |
| G5 事务 | C8, C19, C26, C27, C28 | preview、串行、单入口、两阶段、条件 |
| G6 IME/异步/线程 | C15, C16, C22 | 生命周期、线程归属、async 赢家 |
| G7 布局/可见性 | C23 | resize/split/close/theme/font 回退 |
| G8 可观测/QA | C17, C24 | state schema、golden/fuzz/预算 |
| G9 类型/包 | C25, C31 | 值/身份、导出面、加载顺序 |
| G10 边界 | C10 | hover/IME/鼠标/滚动不是 cursor |

## 8. 包与加载顺序

- 当前只有 **一个系统** `eikonal.focus`（纯 CL，不依赖 CLIM/base），ASD 顺序：
  `packages → protocol → types → transaction → manager → projection → picker`。
  原计划的 `eikonal.focus.implementation` **没有落地**；GUI 适配在
  `eikonal.editor.surface` / `eikonal.base`。
- FM4 若要“窄导出”，再拆 `eikonal.focus.internal`（struct/class 访问器）与
  `eikonal.focus`（protocol/entry points）；不要先写一个不存在的系统。
- 导出面：FM1.1 是 192；UC2 之后当前基线是 **441**（`wc -l dev/focus-exports.txt`
  = 441；`check-focus-protocol` 只降不升）。441 个 public 符号不能叫“窄”；拆分前以
  baseline 为准，新增/删除导出必须显式更新并说明理由。DF1.3c（2026-12-15）决定
  **冻结在 441**：不再新增 public 导出；runtime 闭环后需要时再拆
  `eikonal.focus.internal`，冻结期的例外仍必须同步 baseline 并说明理由。
- `eikonal.api` 只 re-export 稳定符号；**不要**继续往 `eikonal.base` 加协议。
- 所有协议对象/值有 `print-object`、文档字符串；值类型 `:copier nil`。
- **验收**：`check-focus-protocol` 断言包存在、导出面与基线一致、protocol/types 先于
  manager/实现加载、无 `eikonal.base` 新导出；`check-focus-bench` 记录每键 p95
  （10MB + 4 分窗，假 view）。具体数字以实际输出为准。

## 9. 切片与硬规则

| 切片 | 内容 | 出口 |
| --- | --- | --- |
| FM1.0 | 本文 + 四篇文档职责/链接 + C1–C31 | 文档存在、交叉链接通、每条有归属；不写代码 |
| FM1.1 | 类型/条件/事务/投影 + 假 view/假 frame + 微基准 | 值语义/类型/事务/damage 站得住；每键不构造 transition |
| FM1.2 | 列表 cursor + 问题选择框 + picker widget | 单选/多选/自由文本焦点一致；1000+ 候选 |
| FM1.3 | 分窗 cursor + frame/OS 焦点 | 点分窗后键/画/行号同源；失焦/恢复 |
| FM1.4 | 派生 cursor：M-x / 补全 / isearch | preview 事务；关闭后 IME/port focus/cursor 复原 |
| FM1.5 | 文本文档适配（最高风险） | 现有 caret 探针全绿 + golden + 活窗 |
| FM1.6 | 统一性/转移/协议探针 + 棘轮 | C1–C31 矩阵；静态审计只降不升 |
| FM4 | 焦点上下文图 + 文档收敛（completed，带偏差，F4.0–F4.7） | context 树/active path/modal layer；scope 代数；C4/C7/C19/C30 重写；binding-stack 冻结为外部只读投影，2026-12-15 活窗 L3 已补；见 FM4 任务页（batch11） |
| UC2 | binding 状态接入（completed，2026-12-13） | binding/binding-snapshot 带 cursor 的 anchor/active/goal/marks；主编辑 `current-binding` 是叶子投影；A→B→A/OS 焦点不丢状态；`check-focus-binding` 22/0；见 UC2 任务页（batch12） |

FM1 的切片已完成（带偏差）；FM4 是后续收敛，不重做 FM1 的列表/事务基础。

**硬规则**：

- FM1.3 之后，新代码不得再直接写 `view-state-caret` / `edit:point`；静态审计
  （类似 `check-cursor-writes`）只降不升，旧路径标 `FM1-LEGACY`。
- 不新增门禁；探针按 [no-gates.md](no-gates.md) 口径按需跑。
- 每片独立可回滚；FM1.0 不改代码，FM1.2/FM1.3 才开始修用户可见 bug。
- 不改用户可见行为，除非该切片明确在修 bug（FM1.2/FM1.3）。

## 10. 与现有文档的职责边界

| 关注点 | 拥有者 | 本文的角色 |
| --- | --- | --- |
| document caret cell / 移动总函数 / I10 | [caret.md](caret.md) | 引用；扩 I10 的 active/inactive/preview 口径在 §5.4 |
| Esc / owner 栈 / 临时窗口 | [interaction-state.md](interaction-state.md) | 引用；modal context 取代 owner 栈，owner 由 active path 派生 |
| 焦点/可见性写点审计 | 本文 §15 | 引用；新增 OS focus / visibility 输入 |
| 统一词汇/不变量 | [model-and-interaction.md](model-and-interaction.md) | 增补 navigable/cursor/context/binding/projection/view-services/focus-transition/focus-plan/damage/generation；指针/选区/投影的状态所有权与 I10–I14 也在那里 |
| 位置/缝隙规范 | [document-model.md](document-model.md) | 引用 |
| output record / 绘制所有权 | [clim-foundation.md](clim-foundation.md) | 引用；新增 record role 在 §5.4 |
| 切片/证据/遗留 | git 历史 | FM1.0–FM1.7 的切片与遗留 |
| 上下文图收敛 | FM4 任务页（batch11） | 本页 L2 上下文图/scope 代数/owner/path 快照的落地切片 |

## 11. 决策记录（2026-12-12）

### 11.1 已定

- **location 是值**（§2.1/§4.3）：`(navigable, position, revision)`，编辑经映射
  生成新值；游标语义由 `navigable` 的 `position=` 决定。`navigable=` 用稳定
  `navigable-key`，不是 wrapper 的 `EQ`。
- **cursor 归属**：owner 是 view/session；frame 只持 context registry、active path
  与 weak index，用于 `editor state`/trace 和编辑映射。一个 view 一份 live cursor。
- **goal 归 `text-cursor`**（2026-12-12 修订，取代早期“goal 属 view”口径）：
  goal 是纵向移动意图，随 cursor 在 A→B→A 恢复；`side`/`prefix`/`preferred cell`
  才是 projection state。UC1 D4 与此一致。
- **context 图取代两层栈**（FM4）：scope 是 context 树 + active path，modal 是
  layer；`binding` 只是叶子投影。栈只能表示 LIFO 路径，无法表示分窗分支、
  modal-from-picker、挂起/恢复和每 context 的 selection/goal。
- **live/snapshot 边界**：registry 里 context 是 live；`focus-state`/`focus-path`
  是快照。transition 的 from/to 是 path + context state 快照；binding 快照只是
  叶子投影。abort 恢复 `from-path` 的全部 context 状态。
- **owner 不是 binding 槽**：`focus-target` 从 active path 上最近的
  `:pane`/`:modal` context 派生 owner；`binding` 只持解算后的 event-target/
  command-table。
- **队列与降级**：transition 队列存请求，出队 revalidate/合并/丢弃过期项；
  `projection-status :deferred` 只允许一次，damage 完整、repair 幂等，下一次
  transition 前完成 repair。
- **frame focus / visibility 分开**：`:active/:inactive` 与
  `:visible/:obscured/:minimized/:hidden` 正交；只有 focus-active + visible 收键。
- **unit 是词汇表**：包含 text/structural/container units；能力由
  `navigable-capabilities` 决定；`page` 显式 unsupported。
- **导出面**：当前 441（`wc -l dev/focus-exports.txt`）；拆
  `eikonal.focus.internal` 留作后续窗口（FM4 未做）；DF1.3c 冻结在 441，拆分前以
  `dev/focus-exports.txt` 为准，新增须同步基线并说明理由。
- **blink 不启用**：当前是静态块；合同写死“无闪烁”，以后启用另开条件。
- **失焦暂停输入，不关模态**：context path 保留，输入/IME/blink 暂停；async
  session 默认暂停（超时继续计时由 session 自己声明），恢复时按 generation 丢弃
  过期结果。
- **FM1.2 先做问题框**：单选 → 多选 → 自由文本，再抽 picker widget 给 M-x 复用。

### 11.2 推迟

- **同一 view 多光标**：当前单 active cursor/binding；DF1.5 决定暂不支持，
  见 [document-model.md](document-model.md) §7.1。
- **跨 frame 单例 manager / 全局 history**：当前 per-frame；DF1.5 已决定保持
  per-frame，不做跨 frame `back/forward` 承诺（见
  [document-model.md](document-model.md) §7.1）。
- **picker 虚拟化细节**：已有一版，1000+ 候选的压力/增量过滤在 FM4 之外另测。
- **可访问性播报 API**：先留 `focus-description` hook，不承诺屏幕阅读器集成。
- **文本单位之外的页单位**：`:page` 显式 unsupported，等排版层给分页模型。

## 12. 验收清单

FM1.0 本身：

- [x] 本文存在，进 README.md 索引；
- [x] `caret.md` / `interaction-state.md` / 本文 §15 /
      `model-and-interaction.md` 各有指向本文的链接与职责说明；
- [x] 覆盖矩阵覆盖主交互面；只读 transcript/help/ask-pane 单列（§6）；
- [x] C1–C31 都有落点与验收组，且有当前状态快照（§7/§7.1）；
- [x] 焦点上下文图、scope 代数、modal layer、active path 有独立设计（§1.3）；
- [x] §2/§3/§4/§5 每节都有接口与验收（小节末的“接口/验收”）；
- [x] 文档漂移已在 §14 记录并修正；
- [x] 本文不改代码、不动实现。

FM1.1+/FM4 在每个切片的 `dev/probes/check-focus-*.lisp` 与任务文件 §8 记录；本页
只留“合同”，不抄探针数字。

## 13. 相关

- 任务与切片：FM1（batch10）、
  FM4 上下文图（batch11）
- 光标：[caret.md](caret.md)、[typesetting.md](typesetting.md) §17、[tables.md](tables.md)、
  [math-mode.md](math-mode.md)
- 焦点/Esc/owner：[interaction-state.md](interaction-state.md)、
  本文 §15（原 焦点状态机文档）
- 统一词汇/不变量：[model-and-interaction.md](model-and-interaction.md)
- 位置/文档：[document-model.md](document-model.md)、
  [document-contract.md](document-contract.md)
- 显示/重画：[clim-foundation.md](clim-foundation.md)、[hidpi.md](hidpi.md)
- 不设门禁：[no-gates.md](no-gates.md)

## 14. 文档漂移记录（2026-12-12）

本表记录本轮“去腐化”修掉的旧说法；以后改口要在同一处留一行，避免文档再次
和实现分叉。

| 旧说法 | 当前事实 | 处理 |
| --- | --- | --- |
| nested 是栈，父 cursor 保留、子 cursor 活动 | FM2 用 scoped location；FM4 用 context 树 + active path | §1.3 重写 |
| 退出恢复 binding，“不是快照” | transition 用 `focus-path` + context state 快照；binding 是叶子投影 | C4/§3.1/§11 已改 |
| `commit`/`abort` 幂等，重复调用报错 | 只接受 `:pending`；重复调用报 `invalid-focus-state`，不是幂等 | §3.1/C26 已改 |
| `binding` 有 owner，`activate-binding` 收 `:owner` | 实际 binding 无 owner；owner 由 active path 派生 | §1.3/§2.2/§3.1 已改 |
| goal 是 projection state | goal 归 `text-cursor`；side/prefix 才是投影 | §1.2/§4/§11 已改；UC1 对齐 |
| 两个系统 `eikonal.focus` + `.implementation` | 只有一个系统；无 implementation | §8 已改 |
| 192 个导出 | 当前 441（FM1.1 时 192；F4.1–F4.6 新增 path/queue API，UC2 新增 binding 状态/叶子投影） | §8/C31 已改 |
| “FM4 代码未开工” | F4.1–F4.6 已完成（context/path/scope/modal/policy/queue）；F4.7 只剩迁移/审计/L3 | 本页与 FM4 任务页已改 |
| “没有两套 active 状态” | manager modal-stack 改为 active-path 派生，help/temporary owner 栈删除；`focus-frame` binding-stack 冻结为外部只读投影（18 个引用，baseline 18；内部安装器是唯一写口），不是 active path；context 写点基线 45（`dev/focus-context-writes.json`） | 已收口（保留只读投影，不删字段） |
| 6 处 port focus 写点（自己列了 8 个行号） | 当前 0 处直接写点（2026-12-14 复核；旧基线 13 已随 UC2 迁移归零） | §5.3 已改 |
| 表格/数学适配器未做 | table/formula navigable 已接（FM2 CE2/CE3）；表格 GUI 单元导航与公式方向键已接（MC3 走 `FORMULA-EDITOR-MOVE`） | §1.3.5 已改 |
| `deactivate-binding` 不再存在 | 仍作为内部 convenience 存在，只是非公开入口 | §3.1 已改 |
| unit 旧列表（无 semi/boundary/page） | 已补全 text/structural/container units | §2.2/§2.3 已改 |
| §5.0 的 IME/async 引用 §5.6/§5.8 | 应为 §5.5/§5.7 | 已改 |
| 不同 DPI 下像素一致 | 归一化 geometry/record 一致，不要求跨 DPI 像素相等 | §5.10 已改 |
| 覆盖矩阵无遗漏 | 补 read-only transcript/help/ask-pane 行 | §6/§12 已改 |

## 15. 附录：焦点与可见性写点审计（D5，原 焦点状态机文档，2026-12-14 并入）

> 状态：audit；最后核对：2026-12-12。焦点 target 只有 **一个** 写点
> （`FOCUS-FRAME-ON`），聊天/编辑/帮助可见性也只有三个 flag setter（同在
> `focus-target.lisp`）。数字用 `python3 dev/probes/check-focus-writes.py [--list]`
> 复核；当前 **4 处**（原 28）。窗口逐条验收仍归人工。
>
> **本文只管输入/可见性状态机与写点审计**；通用指针/绑定/投影模型、C1–C31、
> OS/frame 焦点合同归 [focus-model.md](focus-model.md)。FM1.0 只在这里加 OS 焦点
> 输入项，不改现有写点；FM1.2/FM1.3 起 `FOCUS-FRAME-ON` 与三个 setter 逐步由
> `activate-binding`/`with-focus-transition` 取代。**2026-12-13：FM4 已完成，
> focus target/owner 由 active path 与 UI flags 派生；§5 的“未开工”保留为当时
> 审计顺序，现行实现见 focus-model 与 FM4 任务页（batch11）。**

### 1. 现在的状态变量

| 状态 | 位置 | 值 | 谁读 |
| --- | --- | --- | --- |
| `focus-target` | eikonal frame | `:input` / `:transcript` / `:editor` | 命令表选择、光标绘制、`PRESENT-WINDOW` |
| `focus-target-overlays` | focus-target.lisp | 叠加层（帮助/临时页）栈 | 覆盖 `focus-target` 的判定 |
| `chat-input-active` | eikonal frame | 布尔 | 聊天输入框按键归属 |
| `frame-chat-visible-p` | eikonal frame | 布尔 | 布局/命令表 |
| `frame-editor-visible-p` | eikonal frame | 布尔 | 布局/命令表 |
| `frame-help-full-window-p` | eikonal frame | 布尔 | 帮助整窗（槽压 0，不拆树） |
| `frame-focus-state`（FM1.3） | frame / port | `:active` / `:inactive` / `:hidden` | 键盘路由、IME、blink、异步会话 |

#### 1.1 OS/frame 焦点输入（FM1.0 合同）

`frame-focus-state` 是**新的状态源**，只经 `handle-frame-focus` 写（FM1.3 落地）：

- 只有 OS-active frame 的 binding 收键盘；非 active frame 保留 binding，但不收键、
  不闪、不更新 IME（[focus-model.md](focus-model.md) §5.0）。
- 来源：CLIM 的 `window-manager-focus-event`、port activate/deactivate、
  minimize/restore、被其它窗口遮挡、应用切后台。
- 失焦/恢复是 `with-focus-transition` 之外的两条状态转换；它们**不**搬焦点，只改
  `frame-focus-state` 与 IME/blink/输入开关；恢复时不重放整帧、不跳 pane。
- 多 frame 时键盘路由按 OS 焦点，不按 `*application-frame*` 猜；每个 frame 的
  binding 栈独立。

FM1.0 不改现有 `FOCUS-FRAME-ON`/三个 setter 的写点；FM1.3 再把它们并进 binding
转移，并把 `check-focus-writes.py` 的基线按实际收敛情况更新（只降不升）。

### 2. 唯一意图入口

`chat-layout-intent`（`chat/chat-layout-state.lisp`）声明为「聊天面板状态的唯一
写入口」，七个意图：

`:type`、`:to-chat`、`:to-transcript`、`:to-editor`、`:toggle-editor`、
`:toggle-chat`、`:turn-end`。

它只覆盖**聊天/编辑两栏**的意图；帮助整窗、临时页、覆盖层不在它的 ecase 里。

### 3. 直接写点（28 处）

| 文件 | 数量 | 性质 | 是否应迁到意图入口 |
| --- | --- | --- | --- |
| `windows-tree.lisp` | 7 | `set-chat-visible` / `set-editor-visible` 的**实现**（含焦点交回） | 否：这是机器自身的写点 |
| `windows-layout.lisp` | 2 | 帮助整窗 push/pop | 否：帮助专用槽，保留 |
| `chat-layout-state.lisp` | 2 | 意图实现的内部写点 | 否：唯一入口内部 |
| `help-document.lisp` | 5 | 帮助页抢焦点/还原 | **是**：应走覆盖层 owner push/pop |
| `temporary-window.lisp` | 5 | 临时页抢焦点/还原 | **是**：同上 |
| `overlay-layer.lisp` | 1 | 覆盖层切换焦点 | 部分：它是 owner 栈实现 |
| `chat/chat-surface-support.lisp` | 1 | 聊天 surface 直接设 `:transcript` | **是**：走 `:to-transcript` |
| `chat/chat-live-refresh.lisp` | 1 | 同上 | **是** |
| `chat/chat-input.lisp` | 1 | 输入框直接设 `:editor` | **是**：走 `:to-editor` |
| `chat/chat-input-history.lisp` | 1 | 历史导航设 `:input` | **是**：走 `:type` |
| `gui-commands.lisp` | 1 | 打开文件时露编辑区 | **是**：应复用 `set-editor-visible` |
| `focus-target.lisp` | 1 | `focus-target-overlays` 槽本身 | 否：覆盖层机制 |

P2a 之后合计：**focus-target=1（只有 `FOCUS-FRAME-ON` 自己）、editor-visible=3、
chat-visible=3、help-full-window=2**；原 28 → 9。

### 4. 应成立的不变量（建议）

1. **至少一个编辑面可见**：`chat-visible = NIL` ⇒ `editor-visible = T`；
   两个都 NIL 是整窗空白（`SET-EDITOR-VISIBLE` 已防）。
2. **焦点必须落在可见面**：`focus-target` 指向的窗格不可见时，必须回落到
   可见的那一栏；帮助/临时页覆盖层例外（它们有 owner 栈）。
3. **覆盖层用同一套 owner 栈**：帮助、临时页、inspector 都走
   `push-focus-owner` / `pop-focus-owner`；pop 必须还原到 push 前的
   `focus-target`，而不是硬编码 `:editor`。
4. **意图单调**：一个用户动作只调一次 `chat-layout-intent`；实现内部的写点
   不向上暴露。

### 5. 收口顺序（历史；FM4 已完成）

1. **P1（done）**：审计 + `check-focus-writes.py`，数字可复核。
2. **P2a（done）**：新增 `FOCUS-FRAME-ON` 作为焦点 target 的唯一写点；19 处
   直接 `(setf (focus-target frame) …)` 全部改为调它。语义逐字不变。
3. **P2b（done，2026-12-04）**：新增三个 `SET-…-FLAG` 作为聊天/编辑/帮助可见性的
   唯一写点；`chat/*`、`gui-commands`、`windows-tree`、`windows-layout` 全部改走它们，
   布局刷新仍由 `relayout-frame` 负责。刷新时机未变（纯替换）。
4. **P3（done，2026-12-04）**：帮助/临时页的 owner push/pop 统一；帮助快速路径的
   几何恢复走 `relayout-frame :reflow-p nil`；`overlay-layer` 只留栈实现。
5. **P4（静态部分 done）**：`dev/focus-writes.json` 记录基线 **4**；
   `make focus-writes-check` 只降不升；改少了用 `--update` 重写。FM4 的 context
   写点另有 `dev/focus-context-writes.json`（基线 45），两个脚本不要共用一个
   基线文件。窗口验收仍待。

### 6. 验证

- 静态：`python3 dev/probes/check-focus-writes.py --list`（报告，不是门禁）。
- 窗口（D5 真正出口）：Esc 进出聊天、帮助整窗开关、临时页打开/关闭、
  `M-x` 命令表归属、编辑器/聊天切换后光标是否在字该在的地方。
- 没有窗口验证前，不把直接写点改到会让「命令表选错/光标不画」的位置。

### 7. 风险

- `focus-target` 同时影响命令表查找与光标绘制；改错的表现是「字被面板吞掉」，
  不是崩溃（见 `set-editor-visible` 的注释）。
- 帮助整窗靠「槽 0 宽」保持聊天树不重排；不要为了统一入口把它改成拆树。
- 临时页的 `old-focus` 还原是它自己的语义；owner 栈要能表达「压入时快照」。

### 8. P2a 结果（2026-12-04）

- `code/gui/clim-esa/focus-target.lisp` 新增 `FOCUS-FRAME-ON`；
- 9 个文件里的 19 处直接写 `(setf (focus-target frame) …)` 改为调它；
- 静态数字：**28 → 9**（focus-target 20 → 1）。

**验证**：`EIKONAL_RUN=0 ./run.sh` BUILD-OK（改动文件无新增 warning）；
`make test` TEST-OK；`make smoke` **5/5 通过**；`eikonal.eikon make test` 17/17。
**没有开窗逐条验收** P2b/P3 的行为变化；P2a 本身是纯替换。

### 9. P4 静态棘轮（2026-12-04；2026-12-13 基线拆分）

`python3 dev/probes/check-focus-writes.py --strict` 对比 `dev/focus-writes.json`
（当前 total **4**、按文件/类别）；增长则 exit 1。`make focus-writes-check` 是入口，
`make focus-writes` 仍只报告。

**2026-12-13**：FM4 的 `check-focus-context-writes.py` 原先也把基线写进
`dev/focus-writes.json`（用 `total`/`by_file`/`categories` schema），后跑的
`--update` 会让 `check-focus-writes.py --strict` 读不到 `files` 而 KeyError。
现在 context 写点用 `dev/focus-context-writes.json`（当前 total 45），D5 的
`dev/focus-writes.json` 恢复为 4；两个脚本各自 `--update`、各自 `--strict`。
窗口逐条验收（Esc/帮助/临时页/M-x）未做。

### 10. P2b/P3 结果（2026-12-04）

**改动**：

- `focus-target.lisp` 新增 `SET-CHAT-VISIBLE-FLAG` / `SET-EDITOR-VISIBLE-FLAG` /
  `SET-HELP-FULL-WINDOW-FLAG`，作为三个可见性槽的唯一写点（和 `FOCUS-FRAME-ON`
  并列）。它们只写标志，布局/重画仍由 `relayout-frame` 负责。
- `windows-tree.lisp`（显/隐聊天列、显/隐编辑区、回滚）、`windows-layout.lisp`
  （帮助整窗/恢复）、`gui-commands.lisp`（`EIKONAL_OPEN_FILE` 启动只显示编辑区）
  改走这三个 setter。
- 回滚路径原先把旧的 `focus-target` **对象**直接写回 setf（`(setf (focus-target
  frame) focus)`）；现在经 `focus-target-kind` 归一成 `:editor/:input/:transcript`
  再走 `FOCUS-FRAME-ON`，与唯一写点一致。
- `dev/focus-writes.json` 基线 9 → **4**。

**验证**：`make focus-writes` 4（全部在 `focus-target.lisp`）；
`EIKONAL_RUN=0 ./run.sh` BUILD-OK；`make test` / `make smoke` 见本轮提交；
`eikonal.eikon make test` 见本轮提交。

**未做**：窗口里逐条按 Esc/帮助整窗/临时页/M-x 的用眼验收；agent 只证明静态写点
收口与离屏冒烟，不等价于交互验收。
