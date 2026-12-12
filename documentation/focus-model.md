# 焦点模型：可导航指针 + 投影

> 状态：design 文档（FM1.0 产出，2026-12-12）；实现已按 FM1.1–FM1.6、
> FM1.7.0–7.6 与 FM2 S4b/S4c 落地并收口（带偏差，2026-12-12）；FM3 的
> ASK-PANE 自绘表单已完成。剩余项/偏差见 FM1/FM2/FM3 任务页。
> 最后核对：2026-12-12。
>
> **本文拥有**：L0–L3 焦点模型与 `eikonal.focus` 协议形态（类型、条件、事务、
> 投影接口）、C1–C31、GUI 运行时合同（OS/frame 焦点、事件路由、damage 代数、
> IME、异步、布局突变、覆盖层、picker、可观测/视觉 QA）。
>
> **本文不拥有**（只链接，不复制）：
> [caret.md](caret.md) 拥有 document caret cell（缝隙 + side）、移动总函数与
> `check-caret-*` 口径；[interaction-state.md](interaction-state.md) 拥有 Esc/owner/
> 临时窗口；[focus-state-machine.md](focus-state-machine.md) 保留输入/可见性写点
> 审计；[document-model.md](document-model.md) 拥有位置/缝隙规范；
> [clim-foundation.md](clim-foundation.md) 拥有 output record 与绘制所有权；
> [tasks/2026-12-12-FM1-focus-pointer-model.md](tasks/2026-12-12-FM1-focus-pointer-model.md)
> 拥有切片、证据与遗留。

## 0. 一句话

**不考虑 GUI 显示，焦点就是“在 document（Lisp 对象序列）里可跳转的指针/迭代器”；
GUI 显示是它的投影。** 每帧恰好一个 binding 收键盘、画活动光标；cursor 可以有很多，
但它们都只经同一套 `cursor-*` 操作移动，由同一套 view-services 投影。

这不是把 `focus-target` 改个名字。现状里“指针”有至少五套并行实现：

| 现状 | 位置 | 指针/选择状态 |
| --- | --- | --- |
| 语义焦点 | `code/gui/clim-esa/focus-target.lisp` | KIND / PANE / COMMAND-TABLE / OWNER |
| 事件投递焦点 | CLIM `port-keyboard-input-focus` | 6 个文件各自 `setf` |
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
L2 Binding     焦点绑定：当前哪个 cursor 收输入；modal 栈；owner / 命令表 / event target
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
- cursor 只存模型位置；`side`/`goal`/`preferred cell`/`prefix` 是 **projection
  state**，按 `(view, cursor-id)` 存在 view 上。否则“view 不写 cursor”在数据布局上
  就破了。
- cursor 有身份（`defclass`），因为它有生命周期、被注册、被编辑映射、被 trace
  引用；location 是值（`defstruct :copier nil`），因为 jump/marker/trace 都要安全
  快照。

### 1.3 L2：binding

binding 是“当前输入归谁”的 live 上下文：`kind / cursor / pane / event-target /
command-table / owner / generation`。每帧恰好一个活动 binding；多 frame 各自一个；
不存在进程级单例光标。

**两种栈必须分开**：

| 栈 | 语义 | 例子 | 退出 |
| --- | --- | --- | --- |
| nested | 父 cursor 保留，子 cursor 活动，enter/exit 成对 | 文档 → 公式 → 单元格；块内路径 | 退出回父 cursor |
| modal | 整个 binding 被替换，退出恢复原 binding（含 pane） | M-x / 问题框 / isearch / 帮助 / 临时页 | 恢复 push 前的 binding 快照 |

现状只有 modal 的一半：`frame-focus-owners` 是 temporary/help 的 owner 栈，数量
正确但“恢复”是按旧标志/旧对象猜，不是快照。nested 完全没有栈——公式靠
`session-command-table-override` 临时声明，退出靠命令自己恢复。

### 1.3b L2.5：全局焦点管理器（FM2）

`focus-frame`/binding 管“这一帧当前归谁”；跨 pane 的保存位置、窗口 history 与
modal 层级由 `eikonal.focus:focus-manager` 管（`code/focus/manager.lisp`）：

| 机制 | 语义 |
| --- | --- |
| context registry | 每个 frame/pane/modal level 一条 `focus-context`，按 id 存；保存不可变 location/selection 快照 |
| active | 任意时刻恰好一个 `active-id`；`active-path` 是 root→active 的 id 链 |
| modal-stack | 当前路径上的 modal/command 层，LIFO；只给 `enter`/`leave` |
| history | `activate` 过的 pane/frame 的有界环（默认 64）；只给 `back`/`forward`；modal 不进 |
| 事务 | `with-focus-manager-transition`：generation 单调、失败回滚 manager 槽 + live cursor、队列重放、重复操作幂等 |
| 子环境 | manager 只调 `navigable-focus-mode/-default-position/-focus-move/-hit-test/-exit/-focus-state/-restore/-clamp`；不 typecase 内容类型 |

GUI 接入：`eikonal` frame 的 `focus-manager` 槽 + `focus-pane-manager.lisp`（pane
activate/sync）；`focus-editor-pane`、分窗、关窗走 activate/sync-tree；
question/I-search/M-x/ASK-PANE 打开/关闭走 `frame-focus-modal-enter/leave`。
`document` 在 `code/base/document-focus-navigable.lisp` 实现
`:character/:word/:line/:paragraph`，text-cursor 的 `cursor-move` 因此真的移动。
DC1（2026-12-12）起这些方法**不再自己扫描**：character/word/line/paragraph 全部
委托 `code/buffer/storage/document-motion.lisp` 的纯层位置引擎，edit
`document-cursor` 的 `edit:move`/区间方法也走同一个引擎；同一 fixture 的逐步
parity 由 `dev/probes/check-document-cursor-parity.lisp` 断言。

偏差（2026-12-12）：manager 仍是 per-frame，不是跨 frame 单例；modal 宿主的
`restore-target` 仍负责 port focus 恢复；真实表格/数学适配器与 S5 清理未做。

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
| `focus-plan` | immutable struct | 纯值：cursor 变化 + damage + effect 描述 |
| `marker` | immutable struct | location + 编辑映射 |
| `binding-snapshot` | immutable struct，`:copier nil` | transition/plan/trace 存快照，避免 alias |
| `cursor` | `defclass` + `text-cursor` / `list-cursor` / `form-cursor` | 有身份/可变状态，需要按类型分派 |
| `binding` | `defclass`（live 上下文） | 持有 cursor 身份；栈里是 live 对象 |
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
                         :item :cell :field :match))
(deftype reason () '(member :mouse :command :modal-push :modal-pop
                            :layout-fallback :window-switch :focus-loss))

(defstruct (location (:copier nil)) navigable position revision)
(defstruct (geometry-rect (:copier nil)) rect space clip role)
(defstruct (damage-rect (:copier nil)) geometry revision)
(defstruct (focus-plan (:copier nil)) from to reason generation stack-operation
  cursor-change damage effects scroll ime overlays)
(defstruct (marker (:copier nil)) location)

(defclass cursor ()
  ((id       :initarg :id       :reader cursor-id)
   (location :initarg :location :accessor cursor-location)
   (anchor   :initarg :anchor   :initform nil :accessor cursor-anchor)
   (marks    :initarg :marks    :initform '() :accessor cursor-marks)))
(defclass text-cursor (cursor) ())
(defclass list-cursor (cursor) ())
(defclass form-cursor (cursor) ())

(defclass binding ()
  ((kind :initarg :kind :reader binding-kind)
   (cursor :initarg :cursor :reader binding-cursor)
   (pane :initarg :pane :reader binding-pane)
   (event-target :initarg :event-target :reader binding-event-target)
   (command-table :initarg :command-table :reader binding-command-table)
   (generation :initarg :generation :initform 0 :reader binding-generation)))

(defstruct (binding-snapshot (:copier nil))
  (kind nil :read-only t)
  (cursor-id nil :read-only t)
  (location nil :read-only t)
  (pane nil :read-only t)
  (event-target nil :read-only t)
  (command-table nil :read-only t)
  (generation 0 :read-only t))

;; L0
(defgeneric navigable-next (navigable position unit))
(defgeneric navigable-prev (navigable position unit))
(defgeneric navigable-item-at (navigable position))
(defgeneric navigable-enter (navigable position)) ; -> (values child-navigable child-position)
(defgeneric navigable-capabilities (navigable))
(defgeneric navigable-revision (navigable))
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

- `revision`：navigable 每次成功编辑 +1；cursor 的 `location.revision` 落后时按
  §4.3 惰性校验，不静默当有效。
- `generation`：binding 每次转移 +1；异步回调带它，不匹配直接丢弃
  （`stale-generation`），不得修改 cursor/focus。
- `space`：坐标空间。`geometry-rect.space` 必须显式；`device`/`pane`/`content`/
  `layout` 之间转换只经 view-services，禁止把 pane 坐标当 layout 坐标用（GB1 的
  12px 偏移就是这一类）。
- `role`：视觉角色，必须与 `geometry-rect` 一起走，禁止裸矩形。
- `unit`：移动单位。文本 units（词/段/显示行）属于容器/投影，不进通用 cursor
  操作以外的语义；picker 的 `:item`、表格的 `:cell`、表单的 `:field`、搜索的
  `:match` 都是 unit。
- `reason`：转移原因，进 trace；`with-focus-transition` 要求显式给。
- 标准 operation 值：`move-operation`（unit/direction/count）与
  `select-operation`（:anchor/:mark/:clear + position/marks）。适配器可以定义
  自己的 operation 类型，但默认 cursor 方法只认这两个。
- 相等：`location=` 比较 `(navigable eq, position, revision)`；`damage=` 比较
  geometry（含 space/clip/role）+ revision；`cursor=` 比较身份（`eq`）而不是
  location。
- `print-object`：`#<LOCATION doc r12 @(3 . 0)>`、`#<CURSOR text#7 active @…>`、
  `#<TRANSITION :pending mouse damage=3>` 这类可读形状。

## 3. 事务、效果与条件

### 3.1 唯一入口

```lisp
(defclass focus-transition ()
  ((status :initform :pending :accessor transition-status) ; :pending/:committed/:aborted
   (plan :initarg :plan :reader transition-plan)
   (journal :initform '() :accessor transition-journal)
   (generation :initarg :generation :reader transition-generation)))

(defmacro with-focus-transition ((frame to &key reason) &body body)
  ;; TO 是 binding 快照；begin -> body -> apply plan -> commit；
  ;; 任何非局部退出都 abort/undo
  ...)

(defun activate-binding (frame cursor &key owner command-table event-target reason)
  (with-focus-transition (frame (make-binding-snapshot :cursor-id (cursor-id cursor)
                                                       :location (cursor-location cursor)
                                                       ...)
                          :reason reason)
    ...))
```

- `to` 是 **binding 快照**，不是 live binding；`from` 同理。快照避免提交后被后续
  修改（live alias 是当前“焦点恢复”类 bug 的常见来源）。
- 同一 frame 同时只有一条 transition 在飞；转移中再次请求焦点变化：**排队**（默认）
  或显式拒绝，不允许嵌套、不允许“最后一个写入者赢”。
- `focus-plan` 只存值/effect 描述；`apply-focus-plan` 按固定顺序执行并写 journal；
  `abort` 逆序 undo。
- `commit`/`abort` 幂等；重复调用报 `invalid-focus-state`，不静默成功。
- 热路径（每键）只产生 `cursor-delta` + `damage-between`，**不构造
  `focus-transition`**；只有 binding 变化才进事务。
- 禁止命令层直接 `begin`/`commit`/`abort`；`deactivate-binding` 不再单独存在，
  内部化为 `(to nil)` 的 transition。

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

1. 关闭旧 binding 的 IME preedit（按策略 commit/cancel）；
2. 恢复/安装 binding 栈（modal pop/push、nested enter/exit）；
3. 写 `event-target` 的 `port-keyboard-input-focus`（唯一写点）；
4. 更新 cursor 的活动标志（旧 cursor 变 inactive，新 cursor 变 active）；
5. 计算并应用 damage（旧/新 geometry）；
6. `ensure-visible` / 滚动（返回滚动量，不直接改滚动状态）；
7. 更新 IME text-input position 与候选窗锚点；
8. overlay/sheet 的 raise/lower/adopt；
9. generation +1，写 trace。

非局部退出时按逆序 undo 1–8；`abort` 后 `from` 的 binding 必须完全恢复（含 pane）。

## 4. 投影与 view-services

### 4.1 契约

每个 view 实现 `view-cursor-geometry`、`view-cursor-at-point`、`view-rect->cursor`、
`view-ensure-visible`、`view-scroll`、`view-preferred-cell`、`damage-between`。
要求：

- `location → geometry`：`view-location-geometry` 是热路径入口（每键 cursor-delta
  用它，不构造临时 cursor）；
- `cursor → geometry`：返回 `geometry-rect` 列表（rect/space/clip/role），供画/
  命中/局部重画；`view-cursor-geometry` 默认退到 location 版本，子类再加 side/
  goal 提示；
- `point → cursor`：点击/拖选/hit-test；
- `rect → cursor`：必须与 geometry 互逆（同一像素点同一 cursor/location）；
- `ensure-visible` / `scroll`：返回滚动量 + 锚点，不直接改滚动状态；
- `preferred-cell`：软换行 side、goal column 的定侧，存在 projection state
  （按 `(view, cursor-id)`），**不写 cursor**。

现有锚点：`code/typesetting/content-lines.lisp` 的 `layout-stop-geometry`（364）、
`layout-gap-at-pixel`（503）、`caret-cell` 与 `code/gui/clim-esa/document-surface.lisp`
的 `document-surface-caret-pixels` / `-caret-cell` / `-caret-rect`；picker 用行几何，
form 用字段矩形，window 用 pane 矩形。

### 4.2 投影状态

投影缓存以 `(layout-revision, style-epoch, font-epoch)` 为 key。view 不写 cursor，
也不直接写 scroll；缓存失效必须能从 transition/delta 的 revision 推出来。
view-hints（`caret-presentation` 的 side/goal、前缀停靠位）按 `(view, cursor-id)`
存，cursor 只存模型位置。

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
- 每键只产生 `cursor-delta`（old/new location + damage）；只有 binding 变化进
  `with-focus-transition`（C29）。
- damage 是 `(geometry-rect, revision)` 的集合；`geometry-rect` 内含
  rect/space/clip/role；damage 本身带 revision。跨空间必须显式转换。

## 5. GUI 运行时合同

实现可以分片（FM1.1–FM1.6），但这些合同在 FM1.0 定死，否则后面会在真实窗口里
反复修残影、丢键和状态机半开。

### 5.0 OS 与 frame 焦点

- `frame-focus-state`：`:active` / `:inactive` / `:hidden`。只有 OS-active frame 的
  binding 收键盘；非 active frame 保留 binding，但不收键、不闪、不更新 IME。
- 接入 CLIM 的 `window-manager-focus-event` / port 的 activate/deactivate；
  minimize/restore、被其它窗口遮挡、应用切后台都要有确定状态。
- 失焦时：关闭/提交 IME（§5.6）；暂停闪烁（如果启用）；模态不自动关闭，但输入
  暂停；超时/异步会话按 §5.8 继续或暂停，必须写死。
- 重新获得焦点：恢复原 binding，不“跳”到别的窗格；IME 锚点重设；不重放整帧。
- 多 frame（帮助窗口、独立文档窗口）：同一时刻只有一个 OS-active frame；各 frame
  的 binding 栈独立；键盘路由按 OS 焦点，不按 `*application-frame*` 猜。
- 外部事件入口统一 `handle-frame-focus`，不允许各 pane 自己监听 WM 事件。
- **接口**：`frame-focus-state`、`handle-frame-focus`、`with-focus-transition
  :reason :focus-loss`。**验收**：失焦/恢复不丢 binding、不吃后台键、IME 不残留；
  多 frame 只有 active 收键（FM1.3 的 `check-frame-focus`）。

### 5.1 转移：串行、原子、不可重入

- 唯一入口 `with-focus-transition`（§3.1）；`begin/commit/abort` 是宏内部实现。
- 同一 frame 同时只有一条 transition；转移中再次请求焦点变化：排队（默认）或
  显式拒绝；禁止嵌套、禁止“最后写入者赢”。
- `focus-transition` 状态机 `:pending/:committed/:aborted`，持 `focus-plan` +
  journal；`commit`/`abort` 幂等，非法状态报 `invalid-focus-state`。
- `focus-plan` 至少带：from/to binding 快照（含 pane）、reason、generation、damage
  set、effect 描述（IME/overlay/scroll）。
- 所有 binding/port-focus/焦点切换写入都经这一个入口；命令、鼠标、布局回退、
  窗口切换不得各自 setf。
- 转移中途抛错：`abort` 逆序 undo journal，回到 from；清掉半开 modal/sheet；投影
  抛错不能污染 binding。
- 异步回调（问题答案、补全结果、M-x provider、isearch 延迟）带 generation；
  转移/关闭后 generation 不匹配的回调直接丢弃。
- transition 有预算（§5.7）；超预算时允许“先切 binding/光标，投影与 chrome 下一帧
  补齐”，但 damage 必须完整记录。
- **验收**：`check-focus-transition`（FM1.2/FM1.3 起）在中途 error/throw/
  return-from 后断言 from 完整恢复、只有一个活动视觉光标。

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

- 禁止裸写 `port-keyboard-input-focus`；它由 binding 的 event-target 派生。现状的
  6 处写点（`gui-layout.lisp` 830/916/955、`document-surface-hit-test.lisp` 237、
  `questions-ask.lisp` 268/362、`smex.lisp` 587/1232）在 FM1.2–FM1.4 收进
  `activate-binding` / `with-focus-transition`。
- 模态循环（`read-gesture`/`accept`）可以保留，但必须：安装 binding → 通过同一
  路由读 → 关闭时 drain/cancel → 不把事件留给下一个 binding；resize/close/timer
  事件不能被循环吞掉；循环内不得重入 transition。
- 指针优先级：模态必须声明点外面行为（`:ignore` / `:dismiss` / `:focus-outside`）；
  hover/滚轮不改 keyboard binding；点击可聚焦 pane 的顺序是
  hit-test → activate binding（含 pane）→ 落 cursor → damage。
- 拖拽锚点、inline object/sketch 的 pointer capture：binding 切换时保留还是取消
  必须显式；不能留下“焦点走了、鼠标还抓着”。
- type-ahead、`C-x` 前缀、M-x 参数读取都走 command table/prefix 状态；focus 只决定
  用哪张表，不直接解释原始键。模态输入自己的查询状态（M-x query、isearch query）
  属于 binding 的 async session（§5.8），不是 cursor。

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

- deactivate binding：按策略 commit 或 cancel preedit，清旧 preedit 记录；
- activate binding：把 text-input position 设到新 cursor 的投影位置，重置候选窗
  锚点；
- 同一 binding 内 cursor 移动：只更新 position；
- frame deactivate / OS focus loss：关闭或挂起 IME，恢复时重设锚点；
- IME 回调带 generation；binding 已关闭/已切换的 preedit/commit 结果直接丢弃，
  不得写进新 binding 的 buffer；
- **验收**：切分窗、开 M-x、进问题框、公式 enter/exit、失焦/恢复后，候选窗不留在
  旧位置、组合文字不进错 buffer（FM1.3/FM1.4 的 IME 组）。

### 5.6 线程、锁与性能预算

- cursor、binding 栈、port focus、transition 只在 frame 线程写；worker 不直接改。
- worker/agent 的文档编辑：事务在 worker，cursor 映射请求排到 frame 线程；活动
  cursor 即时映射，非活动 cursor 按 revision 惰性校验。
- 投影读取/缓存在 pane paint lock 内；不跨 pane 嵌套锁；binding 切换不阻塞
  worker；worker 不直接绘制（沿用 AGENTS 的 paint lock 规则）。
- 性能预算（记录，不新增门禁）：
  - key→caret 的 p95 不明显高于现有基线；
  - binding 切换不整帧重放，单次 transition 的 damage 面积有上限；
  - 10MB 文档 + 4 分窗：编辑映射所有 cursor、切 pane、开/关 picker 的耗时基线；
  - picker 打开/关闭、1000 行候选的滚动/过滤延迟；
  - 每 cursor 的内存占用与 generation 泄漏检查。
- 超预算时优先惰性映射/延迟投影，不退回“整帧重放”或“每次全量重排”。
- **验收**：FM1.1 的微基准 + FM1.6 的延迟预算记录；每键不构造 transition/plan 用
  计数断言。

### 5.7 异步会话与布局突变

异步会话（问题框、M-x provider、补全、isearch、ask-pane）必须定义：

- pending / queue / timeout / cancel 状态；关闭、超时、Esc、点外面、frame 关闭
  五个来源同时发生时谁赢；
- binding 关闭时：pending 请求是 cancel 还是 commit；回调带 generation，过期丢弃；
- transition 中途出错/取消：async session 一并收掉，不留半开卡片/浮层；
- 问题多问队列推进、M-x provider 异步返回、isearch 延迟匹配都按同一套生命周期。

布局突变必须定义焦点回退：

- resize / split / unsplit / close pane / 帮助整窗 / 聊天列收起 / theme / font /
  DPI 变化时，active pane 或 modal 的 anchor 可能消失；
- active pane 被关：按确定顺序回退（同 group 邻居 → 主编辑区 → 输入框/对话区），
  并重算 damage/IME；
- modal anchor 被关：关闭 modal 还是 reparent，按 kind 写死；不能留下“modal 还在、
  anchor 没了”；
- 转移中的 layout 变化：transition 可取消/重算，不能把旧坐标写进新布局；
- 窗口关闭/frame 关闭：先 abort transition，再收 async session，最后摘 sheet。
- **验收**：FM1.3 的布局突变组（close active pane、resize、split/unsplit、
  theme/font/DPI）+ 随机 fuzz 中不丢键。

### 5.8 覆盖层 / sheet 生命周期

- modal binding 拥有自己的 sheet：adopt/raise/lower/disown、resize、pointer
  transparency、关闭顺序；
- 覆盖层栈与 binding 栈必须一致：binding 关了 sheet 没摘、或 sheet 关了 binding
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
frame-focus:  :active/:inactive/:hidden
binding-stack:[{kind, cursor, pane, event-target, reason, generation}]
active:       {...}
port-focus:   ...
cursors:      [{navigable, position, revision, active-p, rect, space}]
overlays:     [{kind, sheet, modal, z}]
last-transition: {from, to, cause, generation, damage}
```

`input-trace` 的焦点转移带 cause、generation、old/new；`editor {op:"paint-trace"}`
能对上一次 transition 的 damage 追到线程/入口/脏区。

视觉 QA（至少抽样，不做全覆盖门禁）：

- golden screenshot / record snapshot：同一 focus transition 在亮/暗主题、不同 DPI、
  不同 pane 宽度下像素/记录一致；active/inactive/preview 可区分；
- 随机事件序列 fuzz：open/close modal、split/unsplit、streaming、resize、click、
  失焦/恢复混合，断言 C1–C31；
- 压力：连续开关 M-x/问题框、isearch 中 resize、问题超时、1000+ 候选滚动；
- 延迟预算按 §5.6 记录；
- 可访问性：对比度、focus ring、HiDPI 下光标厚度/命中区域、RTL/CJK 行高；
  屏幕阅读器/焦点播报至少留 hook（个人工作室可降级，但不能没有位置）。
- **验收**：FM1.6 的 `check-focus-unification` / `check-focus-transition` /
  `check-focus-protocol` + 一组 golden/fuzz/压力记录；没有 golden 或活窗证据不算
  GUI 完成。

## 6. 覆盖矩阵

目标状态（不是现状）；“切片”列是首次落到哪一片。

| 交互面 | L0 容器 | L1 指针 | 备注 | 切片 |
| --- | --- | --- | --- | --- |
| 文本/块文档 | document 树 | gap + side；point+anchor | side 是视图消歧 | FM1.5 |
| 公式 | formula 树（嵌套） | cell path | enter/exit，父指针保留 | FM2 S4c |
| 表格 | 单元格网格（嵌套） | cell + row/col | 同上 | FM2 S4b |
| M-x | 命令序列（按 query 过滤的派生序列） | index + query | activate=执行 | FM1.4 |
| 问题单选 | 选项序列 | index | activate=选中 | FM1.2 |
| 问题多选 | 选项序列 | primary + mark set | activate=勾选/确认 | FM1.2 |
| 自由文本/表单 | 字段序列 / 文本框 | field index / text caret | 字段间 Tab | FM1.2 |
| isearch | 匹配序列（派生） | match index + base cursor | preview 事务 | FM1.4 |
| 补全 | 候选序列（派生） | index + insertion point | preview 事务 | FM1.4 |
| dired | 条目序列 | index | activate=打开 | FM1.2（列表 cursor） |
| 帮助链接 | presentation 序列 | index | activate=打开 | FM1.6（矩阵） |
| 分窗 | 窗口树/叶子序列 | pane index | activate=换 binding | FM1.3 |
| 缓冲区/标签 | buffer 序列 | index | activate=切换 | FM1.6 |
| 跳转历史 | marker 栈 | 无独立 cursor | 挂在 cursor 上 | FM1.5 |

### 6.1 什么不是 cursor

- hover、IME composition、鼠标位置、滚动位置、窗口位置不是 cursor；
- IME 是 binding 生命周期的一部分（§5.5）；hover/滚动是投影/输入细节；
- 侧（side）、goal column、前缀停靠位是 projection state，不是 cursor 位置；
- 选区 anchor/mark 是 cursor 的一部分，但不是独立 cursor；
- `focus-target` 不是 cursor：它是 binding 的只读投影（派生 event-target/命令表/
  可见 caret），FM1.2 起 `focus-target` 从 binding 派生而不是反过来。

### 6.2 现状 → 目标对照

| 现状 | 目标归属 | 迁移片 |
| --- | --- | --- |
| `focus-target` / `frame-focus-owners` | binding + modal 栈 | FM1.2（问题）、FM1.3（pane） |
| session `view-state` caret | `text-cursor` 的 location | FM1.5 |
| buffer `edit:point` | 兼容投影/legacy adapter | FM1.5 |
| `port-keyboard-input-focus` 6 处写点 | `activate-binding` 唯一写点 | FM1.2–FM1.4 |
| `question-overlay-state` index/previous-focus | `list-cursor` + binding 快照 | FM1.2 |
| `smex-session-selected` / overlay | `list-cursor` + 派生 navigable | FM1.4 |
| `completion-session-index` | 同上 | FM1.4 |
| isearch 私有循环 + `original-caret/original-selection` | binding 安装 + preview 事务 | FM1.4 |
| ask-pane 字段值 | `form-cursor` | FM1.2 |

## 7. 不变量 C1–C31（归属与验收）

每条只有一个落点；“验收”列是 FM1.6 统一探针的组名，早期片先做局部探针。

| # | 不变量 | 落点 | 验收 |
| - | --- | --- | --- |
| C1 | 每个 cursor 绑定唯一 navigable + revision；位置始终合法或显式 detached | `eikonal.focus` types + cursor | protocol（detached 条件） |
| C2 | 编辑/undo 映射所有 cursor；没有裸 index，没有过期缓存 | 文档映射 + cursor registry | unification（编辑/undo 组） |
| C3 | 每帧恰好一个活动 binding；活动 cursor 唯一；非活动 cursor 可画但不可输入 | binding | singularity |
| C4 | modal push/pop 与 nested enter/exit 分开，各自成对；退出恢复 binding（含 pane），不是快照。子环境（表格/公式）的 nested enter/exit 由**位置派生 scope** 表达（FM2 D1）：位置跨过 scope 边界即成对进出，不新增 manager 栈 | transition | transition（modal/nested） |
| C5 | 模型操作只经 cursor API；没有直接 setf position/index | cursor | protocol（静态审计） |
| C6 | view 不写 cursor；model 只通过显式 view-services 计算位置；side/goal 是受限提示 | projection | protocol |
| C7 | event-target、命令表、可见光标由 binding 派生，单写点 | binding | singularity |
| C8 | 事务：preview 不提交，abort 回滚，commit 保留；与 undo 的边界明确 | transaction | transition（preview） |
| C9 | 跳转记 marker；return 跨编辑仍可用 | marker | unification（jump） |
| C10 | hover / IME / 鼠标 / 滚动不是 cursor（IME 是绑定生命周期的一部分） | model boundary | 静态审计 + protocol |
| C11 | 每帧一个 binding；多 frame 各一个；不存在进程级单例光标 | binding/frame | singularity（多 frame） |
| C12 | 每次 binding 转移产出完整 `focus-transition`：旧/新光标矩形、选区/高亮、chrome、IME、ensure-visible；一次转移只有一个 active 视觉光标 | transition | transition |
| C13 | 投影是双向的：cursor→rect、point→cursor、rect→cursor、ensure-visible/scroll；每个 view 自己实现 | projection | protocol（假 view 互逆） |
| C14 | 指针路由有固定优先级：modal sheet > grab/capture > hover > click-to-focus > pane default；模态必须声明点外面的行为 | routing | unification（pointer） |
| C15 | binding 转移的 IME 生命周期固定：提交/取消 preedit、更新 text-input position、重置候选窗 | IME | transition（IME） |
| C16 | 线程归属固定：cursor/binding/port-focus 只在 frame 线程写；worker 编辑经队列映射；投影在 paint lock 内 | threads | protocol + 并发探针 |
| C17 | 可观测 schema 固定：binding 栈、active cursor、port focus、cursor 投影矩形、last transition；`editor state` 与 input trace 能回答“为什么是这个焦点” | observability | 活窗/离屏 state 探针 |
| C18 | OS/frame 焦点：只有 OS-active frame 的 binding 收键盘；deactivate 关闭 IME/暂停 blink；activate 恢复原 binding，不跳焦点 | frame focus | singularity（frame） |
| C19 | transition 串行、原子、不可重入；错误回滚旧 binding；异步回调按 generation 丢弃过期结果 | transaction | transition |
| C20 | damage 是带 `space/clip/revision` 的集合；遮挡/裁剪/dirty 合并；replay 幂等；blink 相位独立于重画 | damage | protocol + golden |
| C21 | 每种 binding 有明确的光标可见性策略；active 唯一且视觉主导；模态隐藏底层 caret | visibility | records + golden |
| C22 | 异步会话有 pending/timeout/cancel/generation；关闭/超时/Esc/点外面有确定赢家 | async | transition（async） |
| C23 | 布局突变（resize/split/close/theme/font）有确定焦点回退/关闭规则；transition 可取消/重算 | layout | singularity（layout） |
| C24 | 视觉 QA 与预算：golden screenshot/record、随机事件 fuzz、压力测试、key→caret/transition 延迟预算、对比度/HiDPI/RTL | QA | FM1.6 |
| C25 | 类型与身份：`deftype` 覆盖 revision/generation/space/role/unit/reason；location/geometry/damage/plan/marker 是不可变值；cursor/binding/view/transition 有明确身份；print/相等/copy 语义写死 | types | protocol |
| C26 | 单一事务入口：`with-focus-transition`；`commit`/`abort` 幂等、状态显式；不存在并行的 begin/deactivate 两套入口 | transaction | protocol |
| C27 | 两阶段副作用：`focus-plan` 只存值/effect 描述；apply 写 journal；abort 逆序 undo；commit 前不产生不可回滚副作用 | transaction | protocol |
| C28 | 条件/restart：`focus-error` 层级覆盖 stale-generation/cursor-detached/invalid-focus-state/projection-error/boundary；每种失败有 restart | conditions | protocol |
| C29 | geometry / damage / cursor-delta 分离：view 返回当前 geometry，damage 是旧/新差；每键只产生 cursor-delta，不构造 focus-transition | projection/damage | protocol（计数） |
| C30 | binding 快照与激活：from/to 存快照不存 live 别名；`cursor-activate` 返回 action 或先提交再执行，禁止在 cursor 操作栈上重入 transition | transaction | protocol |
| C31 | 协议布局：`eikonal.focus` 的 protocol/types/conditions 先于实现；导出面窄；`eikonal.api` 只 re-export 稳定符号 | package | protocol（包/导出） |

## 8. 包与加载顺序

- 新包 `eikonal.focus`（协议）与 `eikonal.focus.implementation`（实现）。
- 文件顺序（ASD 里写死）：
  1. `protocol.lisp`：`deftype`、条件、generic、`declaim ftype`；
  2. `types.lisp`：值类型/class 定义、`print-object`、相等；
  3. `transaction.lisp`：`focus-plan`、`apply-focus-plan`、journal、
     `with-focus-transition`、`activate-binding`；
  4. `projection.lisp`：view 协议默认与 damage 合并函数；
  5. `picker.lisp`：list navigable / list cursor / picker 投影（虚拟化、可变行高、
     placement/flip、滚动锚点、type-ahead、CJK 截断）与 async session；
  6. `implementation/*`（FM1.2 起按需）：具体容器的 GUI 适配。
- 导出面窄：协议/类型/条件/generic + 少量入口；内部函数用 `::`。计划导出（FM1.1
  落地时以 `check-focus-protocol` 的导出表为准）：
  `revision generation space role unit reason`、`location location-p
  location-navigable location-position location-revision`、`geometry-rect
  damage-rect damage-between`、`focus-plan`、`marker`、`cursor cursor-id
  cursor-location cursor-anchor cursor-marks`、`text-cursor list-cursor
  form-cursor`、`binding binding-snapshot`、`view`、`focus-transition`、
  `navigable-next navigable-prev navigable-enter navigable-item-at
  navigable-capabilities navigable-revision position=`、`cursor-move cursor-moved
  cursor-select cursor-selected cursor-activate cursor-cancel cursor-jump
  cursor-begin-transaction cursor-preview cursor-commit cursor-rollback`、
  `view-cursor-geometry view-cursor-at-point view-rect->cursor view-ensure-visible
  view-scroll view-preferred-cell`、`current-binding frame-focus-state`、
  `with-focus-transition activate-binding`、`focus-error stale-generation
  cursor-detached navigable-boundary projection-error invalid-focus-state`。
- **实际导出面以 `dev/focus-exports.txt` 为基线**（`check-focus-protocol` 只降不升；
  新增/删除导出要显式更新基线并说明理由）。FM1.1 落地 192 个导出，绝大多数是
  struct/class 的构造器与访问器；内部实现符号（`%frame-*`、`%cursor-*`）不导出。
- `eikonal.api` 只 re-export 稳定符号；**不要**继续往 `eikonal.base` 加协议。
- 所有协议对象/值有 `print-object`、文档字符串；值类型 `:copier nil`。
- **验收**：`check-focus-protocol` 断言包存在、导出面与基线一致、protocol 先于
  implementation 加载、无 `eikonal.base` 新导出。FM1.1 已落地：
  `eikonal.focus` 系统 + `eikonal.focus/tests` 199/0，`check-focus-protocol`
  23 项 0 失败，`check-focus-bench` 记录每键 p95 < 1µs（10MB + 4 分窗，假 view）。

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
| Esc / owner 栈 / 临时窗口 | [interaction-state.md](interaction-state.md) | 引用；modal binding 取代 owner 栈的时机在 FM1.2 |
| 焦点/可见性写点审计 | [focus-state-machine.md](focus-state-machine.md) | 引用；新增 OS focus 输入 |
| 统一词汇/不变量 | [model-and-interaction.md](model-and-interaction.md) | 增补 navigable/cursor/binding/projection/view-services/focus-transition/focus-plan/damage/generation |
| 位置/缝隙规范 | [document-model.md](document-model.md) | 引用 |
| output record / 绘制所有权 | [clim-foundation.md](clim-foundation.md) | 引用；新增 record role 在 §5.4 |
| 切片/证据/遗留 | [tasks/2026-12-12-FM1-focus-pointer-model.md](tasks/2026-12-12-FM1-focus-pointer-model.md) | 本任务是 FM1.0 产出，不复制切片细节 |

## 11. 待定决策

FM1.1 开工前必须在这页给出答案（写进 §11.1，或标“推迟到 FM1.x 并说明理由”）：

1. `location` 的 `position` 是值语义还是活迭代器包装？（当前结论：值；
   `navigable` 负责把值映射到内部表示。）
2. cursor 的归属：session 持有、frame registry、还是两者（session 是所有者，
   registry 是弱索引）？
3. `side` 属于 view state 还是 document position？（当前结论：view state；理由见
   §1.2。）
4. blink 是否启用？（当前结论：不启用，合同写“无闪烁”。）
5. frame 失焦时模态暂停还是继续？（当前结论：输入暂停，模态保留；超时/异步
   按 §5.7 定赢家。）
6. `binding` 的 live/snapshot 边界：栈里存 live binding，transition/plan/trace
   存快照（§2.1）。
7. FM1.2 的 picker 是先替换问题框还是先替换 M-x？（当前结论：问题框，因为它是
   用户报的“两套焦点”最痛的一条。）
8. `focus-target` 的退役节奏：FM1.2 起从 binding 派生，FM1.5 后只留兼容函数。

### 11.1 已定

- **location 是值**（§2.1/§4.3）：`(navigable, position, revision)`，编辑经映射
  生成新值；游标语义由 `navigable` 的 `position=` 决定。
- **cursor 归属**：owner 是 view/session；frame 只持 binding 与 weak registry，
  用于 `editor state`/trace 和编辑映射。
- **side 属 view**：side/goal/preferred cell/prefix 都是 projection state，
  cursor 只存模型位置。
- **blink 不启用**：当前是静态块；合同写死“无闪烁”，以后启用另开条件。
- **失焦暂停输入，不关模态**：binding 保留，输入/IME/blink 暂停；async session
  默认暂停（超时继续计时由 session 自己声明），恢复时按 generation 丢弃过期结果。
- **binding 栈存 live，transition 存快照**：live 用于运行，快照用于计划/日志/恢复。
- **FM1.2 先做问题框**：单选 → 多选 → 自由文本，再抽 picker widget 给 M-x 复用。

## 12. 验收清单

FM1.0 本身：

- [x] 本文存在，进 [documentation/README.md](README.md) 索引；
- [x] `caret.md` / `interaction-state.md` / `focus-state-machine.md` /
      `model-and-interaction.md` 各有指向本文的链接与职责说明；
- [x] 覆盖矩阵无遗漏（§6）；
- [x] C1–C31 都有落点与验收组（§7）；
- [x] §2/§3/§4/§5 每节都有接口与验收（小节末的“接口/验收”）；
- [x] 本文不改代码、不动实现。

FM1.1+ 在每个切片的 `dev/probes/check-focus-*.lisp` 与任务文件 §8 记录；本页只留
“合同”，不抄探针数字。

## 13. 相关

- 任务与切片：[tasks/2026-12-12-FM1-focus-pointer-model.md](tasks/2026-12-12-FM1-focus-pointer-model.md)
- 光标：[caret.md](caret.md)、[soft-wrap.md](soft-wrap.md)、[tables.md](tables.md)、
  [math-mode.md](math-mode.md)
- 焦点/Esc/owner：[interaction-state.md](interaction-state.md)、
  [focus-state-machine.md](focus-state-machine.md)
- 统一词汇/不变量：[model-and-interaction.md](model-and-interaction.md)
- 位置/文档：[document-model.md](document-model.md)、
  [document-contract.md](document-contract.md)
- 显示/重画：[clim-foundation.md](clim-foundation.md)、[hidpi.md](hidpi.md)
- 不设门禁：[no-gates.md](no-gates.md)
