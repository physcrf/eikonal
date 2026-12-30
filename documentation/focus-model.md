# 焦点模型：可导航指针 + 焦点上下文图 + 投影

> 状态：current；最后核对：2026-12-30。**本文拥有** L0–L4 焦点模型与 `eikonal.focus` 协议形态（类型、
> 条件、事务、投影接口）、焦点上下文图（scope 树 / active path / modal layer）、
> GUI 运行时合同（OS/frame 焦点、事件路由、damage 代数、IME、异步、布局突变、
> 覆盖层、picker、可观测/视觉 QA）。**不拥有**：[caret.md](caret.md) 的 document
> caret cell 与移动总函数、[interaction-state.md](interaction-state.md) 的
> Esc/owner/临时窗口、[document-model.md](document-model.md) 的位置/缝隙规范、
> [clim-foundation.md](clim-foundation.md) 的 output record 与绘制所有权。

## 0. 一句话

**不考虑 GUI 显示，焦点就是“在 document（Lisp 对象序列）里可跳转的指针/迭代器”；
GUI 显示是它的投影。** 每个 CLIM frame 恰好一条 active focus path 和一个叶子
binding 收键盘、画活动光标；cursor 可以有很多，但都只经同一套 `cursor-*` 操作移动，
由同一套 view-services 投影。**嵌套 scope 由 context 图表达，不是两层栈。**

## 1. 分层模型（L0–L4）

```text
L0 Navigable   可导航序列/树：文档、候选表、选项表、表单字段、匹配表、窗口表
L1 Cursor      指针：location + anchor + marks；view-hints 不在 cursor 里
L2 Context     焦点上下文图：active path、scope 树、modal layer；叶子 binding；
                owner / 命令表 / capability / IME 按路径合成
L3 Projection  投影：geometry + damage；layout → 光标格、选区矩形、行高亮、滚动、IME
L4 Records     屏幕真相：output record / history
```

### 1.1 L0：navigable

navigable 是**容器适配器**，不是新树。各自实现 `navigable-next/prev/enter/item-at/
capabilities/revision/position=`；私有表示（gap、index、field path、match offset）
不统一，只统一操作语义。现有容器：文本文档（`(path . offset)`）、公式树
（math edit-state，nested）、表格（cell `(row, col)`，移动走 caret cell）、候选表
（M-x/补全，派生序列）、选项表（问题）、表单字段、isearch 匹配、分窗、帮助链接。

### 1.2 L1：cursor

```lisp
location = (navigable, position, revision)   ; 值；不可变
cursor   = id + location + anchor + marks    ; 身份；可变
```

- **位置是值，不是活迭代器**。cursor 持有 `location`，编辑经文档映射函数生成新
  位置。
- cursor 只存模型位置、selection 与 `text-cursor` 的 `goal`；`side`/`preferred cell`/
  `prefix` 是 **projection state**，按 `(view, cursor-id)` 存在 view 上。`goal` 是
  纵向移动意图（模型级），由 cursor 操作写、投影只读。
- cursor 有身份（`defclass`），因为会被注册、编辑映射、trace 引用；location 是值
  （`defstruct :copier nil`），因为 jump/marker/trace 要安全快照。

### 1.3 L2：焦点上下文图（不是两层栈）

binding 只回答“这一帧当前哪个叶子收输入”；嵌套关系靠 **context 树 + active path +
modal layer**，因为栈只能表示一条 LIFO 路径，无法同时表示分窗各停一处、模态浮层锚在
任意 context、同 document 两个 view 各有一套 selection/goal、编辑后所有挂起 context
的位置映射，以及 command-table/capability/IME 的沿路径合成。

**四类 context**：

| 节点 | 作用 | 生命周期 | 例子 |
| --- | --- | --- | --- |
| `focus-context`（`:frame` / `:pane`） | 输入宿主与 view 根 | 持久 | frame、分窗、独立帮助窗 |
| `focus-context`（`:scope`） | 容器内的一层可导航范围 | 可挂起/可重建 | document → block → table → cell → formula → token |
| `focus-context`（`:modal`） | 浮层/临时输入层，锚在某个 context/位置 | 关闭即销毁 | M-x、问题框、isearch、help、ASK-PANE |

每个 context 至少带 `id`、`kind`、`parent`、`state`（不可变 `focus-state` 快照）、
`key`（scope-key 或 modal-key）、`generation`、`lifetime`。活跃叶子 context 与 live
cursor 同步；挂起 context 只存快照。

- 每个 frame 恰好一条 `active-path` = 根 context → 叶子 context；恰好一个
  `binding`，它是**叶子投影**（context-id + cursor + 解算后的 event-target/
  command-table + generation + cursor 的 anchor/selection-active-p/goal/marks），
  不是独立的状态栈。主编辑 frame 的 `CURRENT-BINDING` 由
  `FOCUS-MANAGER-BINDING` 从 active path 派生；modal 宿主仍有自己的兼容 binding
  栈，但 path 状态只有 manager 一份。
- `focus-target` 是 active path 的只读投影：`kind`/`owner` 取最近的 pane/modal
  context，command-table 取路径上最近的显式覆盖，capabilities 取路径交集（按最严格），
  IME/pointer 策略取最近声明。
- 一个 view 一份 live cursor；进入子 scope 时先快照父 context 的 `focus-state`，再
  把同一个 cursor 移到子 scope 默认位置；退出时快照子 context，恢复父 context。
  **不是父子两个 cursor 的栈**。分窗/多 view 每个 pane 有自己的 context 根和
  cursor；`back/forward` 只改 active-id，不 pop 全局栈。

**scope 代数**（不靠 push/pop）：

| 操作 | 语义 | 失败/边界 |
| --- | --- | --- |
| `enter-scope(parent, key, position)` | 快照 parent；复用同 key 的挂起 child 或新建；把 live cursor 移到 child 默认位置；激活 child | key 非法 → `cursor-detached` |
| `exit-scope(child)` | 快照 child；恢复 parent 的 `focus-state`（含 location/selection/goal）；激活 parent | parent 失效 → 逐级 fallback |
| `suspend-scope(ctx)` | 只快照，不销毁；用于切 pane/历史/模态覆盖 | — |
| `resume-scope(ctx)` | 校验 revision/位置；恢复或 clamp；激活 | stale → 恢复默认位置并记账 |
| `reconcile(document, revision)` | 编辑/undo 后映射所有挂起 context 的位置；剪掉失效 ephemeral scope | 报 `cursor-detached`/scope-stale |
| `reanchor(modal, anchor)` | 布局/滚动/DPI 变化后重算浮层锚点 | anchor 消失 → 关闭或上浮最近祖先 |

`scope-key` 至少是 `(pane-id, navigable-key, path, kind)`；`navigable-key` 是稳定
对象身份（document id + 对象路径 + kind），不是对象引用。`revision` 参与校验，
不参与 key 的相等。

**modal layer**：`push-modal(context, base-path, anchor)` 快照当前 active path 作为
base；modal 的 parent 是 push 时的叶子，`anchor` 是几何锚点。active path = base-path
+ modal context（+ 它自己的 scope 子节点）。`pop-modal` 按 base-path 恢复；关闭
sheet/IME/async session；不把 modal 的 cursor/selection 写回 base。modal 之间是
LIFO；modal 与 scope 正交。`modal-stack` 只是 active path 上 `kind=:modal` 的子序列，
不再单独维护；`Esc`/dismiss 只 pop 最近 modal。多 frame 各有一条 active path；OS
焦点只决定哪个 frame 的 binding 收键。

**manager 与 history**：`eikonal.focus:focus-manager` 持有 context registry
（id → context；scope/modal 以 key 索引，保存 state 快照）、每 frame 一个 active-id、
active-path 由 parent 链派生、modal 子序列、有界 context-id history（默认 64；失效
id 跳过；back/forward 激活整个 path，不 pop）与 `with-focus-transition`（旧
`with-focus-manager-transition` 作兼容包装）。GUI：frame 持有 manager；pane activate
切换 active-id；表格/公式由 `document-navigable-at` 从位置派生 scope-key；question/
isearch/M-x/ASK-PANE 走 `push-modal`/`pop-modal`；关闭 pane/frame 先 suspend/abort
再收 async/overlay。manager 是 per-frame；表格/公式的纯层 navigable 已接，表格 GUI
单元导航（Tab/Shift-Tab）与公式 GUI 方向键（`INLINE-OBJECT-MOVE` /
`FORMULA-EDITOR-MOVE`）已接。`document` 在
`code/base/document-focus-navigable.lisp` 实现 `:character/:word/:line/:paragraph`，
text-cursor 的 `cursor-move` 因此真的移动，委托 `document-motion.lisp` 的纯层位置
引擎；`dev/probes/check-document-cursor-parity.lisp` 断言逐步 parity。

### 1.4 L3：投影

每个 view 自己实现投影协议（§4）：`cursor → geometry`、`point → cursor`、
`rect → cursor`、`ensure-visible`/`scroll`、`preferred-cell`、`damage-between`。
**统一 cursor 语义，不统一投影实现**；文本 view 用 `layout-stop-geometry` /
`layout-gap-at-pixel` / `caret-cell`，picker 用行几何，form 用字段矩形，window 用
pane 矩形。不要造一个通用布局引擎。

### 1.5 L4：records

屏幕真相仍是 CLIM output record。record 有 `role`（`:caret-inactive` /
`:preview-caret`）与“一个 active 视觉光标”的约束；caret 的 active/inactive/preview
口径见 §5.4。

## 2. 类型、值 vs 身份、协议形态

原则：**值用 struct、身份/可变状态用 class；协议先定义类型/条件/generic；副作用走
两阶段事务；热路径不背状态机。**

### 2.1 值 vs 身份

| 类型 | 形态 | 理由 |
| --- | --- | --- |
| `location` | immutable struct，`:copier nil` | 位置快照；jump/marker/trace 复用 |
| `geometry-rect` | immutable struct | 当前几何；不是 damage |
| `damage-rect` | immutable struct | damage 条目；带 revision/role |
| `focus-state` | immutable struct | 一个 context 的快照（location/selection/goal/能力/命令表） |
| `focus-path` | immutable struct，`:copier nil` | root→leaf context-id 链 |
| `focus-plan` | immutable struct | 纯值：from/to path + damage + effect 描述 |
| `marker` | immutable struct | location + 编辑映射 |
| `binding-snapshot` | immutable struct，`:copier nil` | 叶子投影快照，避免 alias |
| `focus-context` | `defstruct`（registry 按 id 持有） | 有身份/生命周期（身份由 id 与 registry 绑定决定）；槽是保存快照，`focus-context-state` 投影成 `focus-state` |
| `cursor` | `defclass` + `text-cursor` / `list-cursor` / `form-cursor` | 有身份/可变状态，按类型分派 |
| `binding` | `defclass`（叶子投影） | 字段由 active path 解算；不是独立状态栈 |
| `view` | `defclass` | 每个 view 自己的投影/滚动状态 |
| `focus-transition` | `defclass` | `:pending/:committed/:aborted` 状态与 journal |

`deftype` 覆盖 `revision`、`generation`、`space`、`role`、`unit`、`reason`。值类型
slot 只读或构造后不暴露 setf；所有值类型有 `print-object`。`location=` / `damage=` 的
相等语义写死；`cursor` 没有 `cursor=` 函数，按对象身份或 `cursor-id` 区分；`defstruct`
重定义/加槽按重启处理。

### 2.2 协议形态

类型词表：`revision` / `generation`（非负整数）；`space` = `:device` / `:pane` /
`:content` / `:layout`；`role` = `:caret` / `:caret-inactive` / `:selection` /
`:mark` / `:hover` / `:preview-caret` / `:preedit`；`context-kind` = `:frame` /
`:pane` / `:scope` / `:modal`；`ime-policy` = `:commit` / `:cancel` / `:suspend` /
`:ignore`；`reason` = `:mouse` / `:command` / `:modal-push` / `:modal-pop` /
`:layout-fallback` / `:window-switch` / `:focus-loss`。
`unit` 是移动单位词汇表（文本 character/word/sentence/paragraph/line/line-start/
semi-line/buffer/semi-buffer/line-boundary/buffer-boundary；容器 item/cell/field/
match/row/column/token/script/subexpression），具体支持哪些由
`navigable-capabilities` 决定。

结构体：`location`（navigable/position/revision）、`geometry-rect`（rect/space/clip/
role）、`damage-rect`（geometry/revision）、`focus-state`（cursor-id/location/anchor/
selection-active-p/goal/marks/capabilities/command-table/event-target/ime-policy/
revision/projection-state）、`focus-path`（context-ids/active-id/generation/states）、
`focus-plan`（from-path/to-path/reason/generation/projection-status/stack-operation/
cursor-change/damage/effects/scroll/ime/overlays）、`marker`（location）、
`binding-snapshot`（叶子投影快照）、`focus-context`（id/kind/parent-id/children/key/
modal-anchor/base-path/lifetime/generation，以及旧快照槽
cursor-id/location/selection/selection-active-p/focus-state/event-target/command-table/
binding-kind/owner/goal/capabilities/ime-policy/pointer-policy；`focus-context-state`
把旧快照投影成 `focus-state`）。
类：`cursor`（id/location/anchor/selection-active-p/marks；`text-cursor` 加
`goal`）、`binding`（kind/cursor/pane/context-id/event-target/command-table/
generation/anchor/selection-active-p/goal/marks）、`view`、`focus-transition`
（status/plan/journal/generation）。

协议 generic：

```lisp
;; L0
navigable-next / -prev / -item-at / -enter / -capabilities / -revision / -key / -=
position=
;; L1
cursor-move / cursor-moved / cursor-select / cursor-selected
cursor-activate / -cancel / -jump / -begin-transaction / -preview / -commit / -rollback
;; L3
view-location-geometry / view-cursor-geometry / view-cursor-at-point / view-rect->cursor
view-ensure-visible / view-scroll / view-preferred-cell / damage-between
```

`cursor-move` 的破坏性语义必须写死；需要值的地方用 `cursor-moved`。
`cursor-activate` 不直接产生 focus 变化，而是返回 action，由 transition 提交后执行，
避免在 cursor 操作栈上重入 transition。

### 2.3 类型语义细则

- `revision`：navigable 每次成功编辑/过滤 +1；cursor 的 `location.revision` 落后时
  按 §4.3 惰性校验。派生列表（picker/M-x/isearch）必须有自己的 `navigable-key`
  （源 id + query/过滤 id）与单调 revision；refilter 是同 key 下的 revision 变化，
  位置按稳定行 `:id` 映射，没有稳定 id 时 clamp/重置并记账。
- `generation`：context/path 每次转移 +1；异步回调带 `(frame, context-id,
  generation)`，不匹配直接丢弃（`stale-generation`），不得修改 cursor/focus。
- `space`：`geometry-rect.space` 必须显式；`device`/`pane`/`content`/`layout` 之间
  转换只经 view-services，禁止把 pane 坐标当 layout 坐标。
- `role`：视觉角色，必须与 `geometry-rect` 一起走，禁止裸矩形。
- `reason`：转移原因，进 trace；`with-focus-transition` 要求显式给。
- 标准 operation 值：`move-operation`（unit/direction/count）与 `select-operation`
  （`:anchor`/`:mark`/`:clear` + position/marks）。适配器可定义自己的 operation
  类型，但默认 cursor 方法只认这两个。
- `focus-state` 是 context 的**不可变快照**：活跃叶子与 live cursor 同步，挂起
  context 只存快照；不是第二份内容/位置真相。`focus-path` 是 root→leaf 的
  context-id 链 + active-id + generation；`binding` 是它的叶子投影。
- 相等：`location=` 用 `navigable=`（稳定 key，不是 wrapper `EQ`）+ `position=` +
  revision；`damage=` 比较 geometry（含 space/clip/role）+ revision；`focus-state=`
  比较 cursor-id/location/anchor/selection-active-p/goal/marks/capabilities/
  command-table/event-target/ime-policy/revision/projection-state；`focus-context=`
  比较 id/kind/key 且 `focus-state=` 快照相等（不是对象 `EQ`）；`focus-path=` 比较
  context-ids/active-id/generation。`cursor` 没有 `cursor=` 函数，按对象身份或
  `cursor-id` 区分。
- `owner` 不是 `binding` 的槽：`focus-target` 从 active path 上最近的
  `:pane`/`:modal` context 派生 owner；`binding` 只持解算后的 event-target/
  command-table。

## 3. 事务、效果与条件

### 3.1 唯一入口

```lisp
(with-focus-transition (frame to-path :reason reason) body...)
;; to-path 是 focus-path 快照；begin -> body -> apply plan -> commit；
;; 任何非局部退出都 abort/undo
```

`focus-transition` 持 `status`（`:pending/:committed/:aborted`）、`plan`、`journal`、
`generation`；`projection-status`（`:complete/:deferred`）在 `focus-plan` 上。
兼容入口：`focus-activate`（按 context-id 激活 manager 路径）；`activate-binding`
（叶子 cursor，owner 由 path 派生）。

- `to-path`/`from-path` 是 **focus-path 快照**，不是 live binding。
- 同一 frame 同时只有一条 transition 在飞；转移中再次请求焦点变化：**排队**（默认）
  或显式拒绝。队列存**请求**（context-id/scope-key/cursor/reason/generation），出队
  时按当前 path 重新解算；同目标合并，过期丢弃或重算，不允许把过期的 `to-path` 再
  apply 一遍。
- `focus-plan` 只存值/effect 描述；`apply-focus-plan` 按固定顺序执行并写 journal；
  `abort` 逆序 undo，恢复 `from-path` 的全部 context 状态。
- `commit`/`abort` 只接受 `:pending`；第二次调用报 `invalid-focus-state`，**不是
  幂等 no-op**。
- `projection-status :deferred` 是唯一降级：path/context 状态原子提交，投影/chrome
  可在下一帧补齐；damage 必须完整记录，repair 幂等，下一次 transition 前先完成
  repair。
- 热路径（每键）只产生 `cursor-delta` + `damage-between`，**不构造
  `focus-transition`**；只有 path 变化进事务。
- 禁止命令层直接 `begin`/`commit`/`abort`；`deactivate-binding` 是内部 convenience
  （`(to-path nil)`），不是公开入口。

### 3.2 条件与 restart

条件：`focus-error` 及其子类 `stale-generation`、`cursor-detached`、
`navigable-boundary`、`projection-error`、`invalid-focus-state`。restart：
`abort-transition` / `retry-projection` / `use-empty-damage` / `cancel-async-session` /
`continue-with-old-binding`。

- `with-focus-transition` 内部用 `unwind-protect` + `handler-bind`；投影抛错不能污染
  binding，异步回调按 generation 丢弃并记 trace。
- 每种失败必须有 restart；不静默吞。`navigable-boundary` 是“到头”的条件包装，
  caret 移动总函数仍返回 NIL（不抛），只有显式 `:errorp t` 才抛。
- 验收入口：`check-focus-protocol`。

### 3.3 事务顺序

`apply-focus-plan` 固定顺序（每步写 journal）：关闭旧 leaf 的 IME preedit（按
`ime-policy`）；应用 path 变化（context 激活/挂起、modal push/pop、scope enter/
exit）；写 `event-target` 的 `port-keyboard-input-focus`（唯一写点）；更新 active
leaf cursor 与挂起 context 的 `focus-state`；计算并应用 damage；`ensure-visible`/
滚动（返回滚动量，不直接改滚动状态）；更新 IME text-input position 与候选窗锚点；
overlay/sheet 的 raise/lower/adopt；generation +1，写 trace。非局部退出按逆序 undo
1–8；`abort` 后 `from-path` 的全部 context 状态必须恢复（含 pane、location、
selection、goal）。

## 4. 投影与 view-services

### 4.1 契约

每个 view 实现 `view-cursor-geometry`、`view-cursor-at-point`、`view-rect->cursor`、
`view-location-geometry`、`view-ensure-visible`、`view-scroll`、
`view-preferred-cell`、`damage-between`。要求：

- `location → geometry`：`view-location-geometry` 是热路径入口（每键 cursor-delta
  用它，不构造临时 cursor）；
- `cursor → geometry`：返回 `geometry-rect` 列表（rect/space/clip/role），供画/命中/
  局部重画；默认退到 location 版本，子类再加 side/prefix 提示；
- `point → cursor`（点击/拖选/hit-test）与 `rect → cursor` 必须与 geometry 互逆
  （同一像素点同一 cursor/location）；
- `ensure-visible` / `scroll` 返回滚动量 + 锚点，不直接改滚动状态；
- `preferred-cell` 读 `text-cursor-goal` + 软换行 side 决定定侧；goal 是 cursor
  状态，view 只读。

现有锚点：`layout-stop-geometry`、`layout-gap-at-pixel`、`caret-cell`；
`document-surface-caret-pixels` / `-caret-cell` / `-caret-rect`；picker 用行几何，
form 用字段矩形，window 用 pane 矩形。

### 4.2–4.4 状态、编辑映射、geometry 与 damage

- 投影缓存以 `(layout-revision, style-epoch, font-epoch)` 为 key；view 不写
  cursor，也不直接写 scroll；缓存失效必须能从 transition/delta 的 revision 推出来。
  view-hints（`caret-presentation` 的 side、前缀停靠位）按 `(view, cursor-id)` 存；
  `goal` 是 `text-cursor` 状态，投影只读。
- 文档编辑/undo 产生新的 navigable revision 与位置映射函数；**所有**注册 cursor 都
  要映射：活动 cursor 即时映射，非活动 cursor 按 revision 惰性校验（打开/投影前），
  失败报 `cursor-detached` 并按规则回退；没有裸 index、没有过期缓存。
- `view-cursor-geometry` / `view-location-geometry` 返回**当前**几何；
  `damage-between (view old new &key revision extra)` 用旧/新几何 + 显式 invalidate
  算 damage（revision 由调用方给）；不要拿 geometry 当 damage 或反之。
- 每键只产生 `cursor-delta`（old/new location + damage）；只有 active path 变化才进
  `with-focus-transition`。damage 是 `(geometry-rect, revision)` 集合；跨空间必须
  显式转换。

## 5. GUI 运行时合同

### 5.0 OS 与 frame 焦点

- 两个正交状态：`frame-focus-state`（`:active` / `:inactive`，键盘焦点）与
  `frame-visibility`（`:visible` / `:obscured` / `:minimized` / `:hidden`）。有效
  输入 = focus-active 且 visible；只有有效输入的 frame 的 binding 收键盘，其它 frame
  保留 active path，但不收键、不闪、不更新 IME。
- 接入 CLIM 的 `window-manager-focus-event` / port 的 activate/deactivate；
  minimize/restore、被其它窗口遮挡、应用切后台都要有确定状态。遮挡不改
  `frame-focus-state`，只改 visibility；最小化才是 `:minimized`。
- 失焦：按 context 的 `ime-policy` suspend/commit/cancel；暂停闪烁；模态不自动关闭，
  但输入暂停；超时/异步会话按 §5.7。恢复：恢复原 active path，不跳别窗格；IME 锚点
  重设；不重放整帧。
- 多 frame（帮助窗口、独立文档窗口）：同一时刻只有一个 OS-active frame；各 frame
  active path 独立；键盘路由按 OS 焦点，不按 `*application-frame*` 猜。外部事件入口
  统一 `handle-frame-focus`，各 pane 不得自己监听 WM 事件。
- 最小化/恢复由 WM 事件驱动：`window-manager-iconify-event` 只记录 CLIM frame 的
  `:shrunk` 状态，**不隐藏 sheet、不再次调用 `shrink-frame`**。WM 已经完成最小化，
  再次 hide/shrink 会让 SDL3 窗口在下次 show 时重新报告 `:minimized`，形成
  最小化/恢复循环（用户 2026-12-23 报「不停的最小化」）。
- 失焦视觉：文档光标仍是实心块，切成 `:caret-inactive`（主题 `cursor-inactive` 的
  灰底/灰字）；选区/选择框当前项用 `selection-inactive` 灰底；只刷新文档 surface 的
  chrome 和已登记浮层，不整帧重放、不重排正文。
- 接口：`frame-focus-state`、`frame-visibility`、`handle-frame-focus`、
  `with-focus-transition :reason :focus-loss`。验收 `check-os-focus` /
  `check-multi-frame-focus`。

### 5.1 转移：串行、原子、不可重入

唯一入口 `with-focus-transition`（`begin/commit/abort` 是宏内部实现）。同一 frame
同时只有一条 transition；转移中再次请求焦点变化：队列**请求**
（context-id/scope-key/cursor/reason/generation），出队时重新解算；同目标合并，过期
path/generation 丢弃。禁止嵌套、禁止“最后写入者赢”。

`focus-plan` 至少带 from/to `focus-path` 快照（含每层 context 的 `focus-state`）、
reason、generation、damage set、effect 描述（IME/overlay/scroll）。所有 context
path/port-focus/焦点切换写入都经这一个入口；命令、鼠标、布局回退、窗口切换不得各自
setf。转移中途抛错：`abort` 逆序 undo journal，回到 `from-path`；清掉半开
modal/sheet；投影抛错不能污染 context path。异步回调带 `(frame, context-id,
generation)`；转移/关闭后不匹配的回调直接丢弃。验收 `check-focus-transition`。

### 5.2 damage 代数与坐标空间

- damage 是 `(geometry-rect, revision)` 集合；`geometry-rect` 内含 rect/space/clip/
  role。`space` 至少分 `:device` / `:pane` / `:content` / `:layout`，跨空间显式
  转换。
- 遮挡与 z-order：覆盖层 raise/lower、模态卡片、聊天列收起都会让旧 damage 失效；
  damage 计算要保守（多算可以，少算就是残影），重画前按 clip 求交。
- dirty 合并：transition/cursor-delta 只产生 damage，不直接画；frame 线程按
  “内容 → 选区 → active cursor → inactive/preview → overlay → chrome”顺序合并重画。
- replay 幂等：同一状态重放两次，记录数与像素一致；blink/动画相位独立于 replay。
- 光标闪烁：当前是**静态块**，合同明确“无闪烁”；若以后启用，相位不得被 transition/
  replay 重置、失焦暂停。
- 验收：`damage-between` 旧/新矩形完整、replay 幂等、遮挡/clip 正确；像素回归用
  `caret-point` / `chat-caret-repaint` / `repaint-idempotence` 口径。

### 5.3 事件路由与指针优先级

一条事件路由，不允许第二套：

```text
keyboard → active binding（含 command table / prefix / type-ahead）
pointer  → modal sheet > grab/capture > hover > click-to-focus > pane default
timer    → frame 队列（不直接改 binding）
window   → frame-focus-state（§5.0）
```

- 禁止裸写 `port-keyboard-input-focus`；它由 active path 叶子的 event-target 派生。
  `dev/probes/check-focus-port-writes.py --list` 当前为 0。
- 模态循环（`read-gesture`/`accept`）可以保留，但必须：安装 binding → 通过同一路由
  读 → 关闭时 drain/cancel → 不把事件留给下一个 binding；resize/close/timer 不能被
  循环吞掉；循环内不得重入 transition。
- 指针优先级：模态必须声明点外面行为（`:ignore` / `:dismiss` / `:focus-outside`）；
  hover/滚轮不改 keyboard binding；点击可聚焦 pane 的顺序是 hit-test → activate
  context（含 pane）→ 落 cursor → damage。
- 拖拽锚点、inline object/sketch 的 pointer capture：binding 切换时保留或取消必须
  显式。
- type-ahead、`C-x` 前缀、M-x 参数读取都走 command table/prefix 状态；focus 只决定
  用哪张表。模态输入自己的查询状态属于 context 的 async session（§5.7），不是
  cursor。
- 写点：`FOCUS-FRAME-ON` 与三个 `SET-…-FLAG` 是唯一输入/可见性写点；
  `dev/probes/check-focus-writes.py --list` 报 4 处（基线 `dev/focus-writes.json`）。
  context 写点另有 `dev/focus-context-writes.json`（total 45），两个脚本不共用基线。
  `focus-frame` 的 binding 缓存对外只读（`check-focus-binding-legacy.py --list` 报
  18 个引用），内部写只由 `%INSTALL-FRAME-BINDINGS` 做。

### 5.4 可见焦点语法与 record role

| 状态 | 画法 | record role | 收键 |
| --- | --- | --- | --- |
| active caret | 实心块 | `:caret` | 是 |
| inactive caret | 实心灰块（含块内文字） | `:caret-inactive` | 否 |
| selection / region | 选区高亮 | `:selection` | — |
| mark set（多选勾选） | check / pill | `:mark` 或内容 paper | — |
| hover | 轻微描边 | `:hover`（可 ephemeral） | 否 |
| preview（isearch/补全） | 预览光标/匹配色 | `:preview-caret` | 提交前否 |
| IME preedit | 下划线/组合文本 | `:preedit` | — |

可见性策略：editor 的 active caret 可用，非活动 pane caret 实心灰块（可选）；chat
input 与 transcript 互斥（各自 active 时另一个不画）；question modal、M-x modal、
help/temporary 隐藏底层 caret（选中行/候选行/链接焦点高亮）；isearch 底层冻结，按
view 计 `:preview-caret`。`check-caret-records` 要求 active `:caret` 恰好一条，
inactive/preview 按 view 计数，父级仍是 content wrapper；主题要有对应样式，保证
“哪根是活动焦点”视觉上无歧义。

### 5.5 IME 生命周期

每个 context 显式声明 `ime-policy`。默认：editor/pane 正常 deactivate 为 commit、OS
focus loss 为 suspend、关闭/取消为 cancel；question/M-x/isearch 为 cancel/suspend/
cancel；ask-pane 为 commit（已校验字段）/suspend/cancel；只读/picker 无文本输入为
ignore。

deactivate leaf：按 `ime-policy` commit/cancel/suspend preedit，清旧 preedit 记录；
activate leaf：把 text-input position 设到新 cursor 投影位置，重置候选窗锚点；同一
context 内 cursor 移动只更新 position；frame deactivate / OS focus loss 按
`ime-policy`；恢复时重设锚点。IME 回调带 `(frame, context-id, generation)`，过期
结果直接丢弃，不得写进新 context 的 buffer。验收：切分窗、开 M-x、进问题框、公式
enter/exit、失焦/恢复后候选窗不留在旧位置、组合文字不进错 buffer。

IME 锚点几何只有一个来源：document surface 的 `projection-caret-region`（光标格 +
2px 余量），CLIM 的 decoration 层据此调用 `note-text-input-position`。应用侧的
`frame-ime-anchor` 只是同一矩形的诊断快照，**不得**再用含组合串宽度的 decoration
region 单独上报一次：同一帧两个不同矩形会让输入法候选窗在两个位置之间抖（用户
2026-12-23 报「输入框打字时候选框会颤抖」）。验收：组合串从短变长时锚点矩形不变；
`check-ime-anchor`。

### 5.6 线程、锁与性能预算

- cursor、context registry、active path、port focus、transition 只在 frame 线程写；
  worker 不直接改。
- worker/agent 的文档编辑：事务在 worker，context/cursor 映射请求排到 frame 线程；
  活动 context 即时映射，挂起 context 按 revision 惰性校验。
- 投影读取/缓存在 pane paint lock 内；不跨 pane 嵌套锁；path 切换不阻塞 worker；
  worker 不直接绘制。
- 性能预算（记录，不新增门禁）：key→caret 的 p95 不高明显于基线；path 切换不整帧
  重放，单次 transition 的 damage 面积有上限；10MB 文档 + 4 分窗的 reconcile/切
  pane/picker 基线；picker 打开/关闭、1000 行候选的滚动/过滤延迟；每 cursor 内存与
  generation 泄漏检查。超预算时优先惰性映射/延迟投影，不退回整帧重放。
- 验收：微基准 + 延迟预算记录；每键不构造 transition/plan 用计数断言。

### 5.7 异步会话与布局突变

异步会话（问题框、M-x provider、补全、isearch、ask-pane）必须定义 pending / queue /
timeout / cancel 状态，以及关闭、超时、Esc、点外面、frame 关闭五个来源同时发生时谁
赢。统一规则：每个表面只有一个终态；第一个到达的来源把 state 写死，后到的来源不
覆盖。当前真正接 `async-session` 的生产表面是补全（`completion-deliver` 校验 token、
pending、当前 point）。问题框用一次性终态（answer/cancelled-p/aborted-p）+
`pending-question-pane-state` handle 身份防旧 watcher；`answer-user-questions` 有
deadline（`user-question-timeout`，默认 1h），watcher 每 0.2s 收浮层，多问由
`%advance-question-queue` 排队推进。M-x provider 与 isearch 是同步 read-gesture
实现，generation N/A；ASK-PANE 用 `done` one-shot + 父层 handle，可选 timeout 调
`ask-pane-finish :cancel t`。若将来接入异步 provider，必须复用 `async-session` 的
generation 与 `accept-result`/stale 语义。探针：
`dev/probes/check-focus-async-matrix.lisp`。

布局突变必须定义焦点回退：resize / split / unsplit / close pane / 帮助整窗 / 聊天列
收起 / theme / font / DPI 变化时，active pane 或 modal 的 anchor 可能消失；active
pane 被关按确定顺序回退（同 group 邻居 → 主编辑区 → 输入框/对话区），并重算 damage/
IME，被关 pane 的 context 树按 lifetime suspend 或销毁；modal anchor 被关则
`reanchor` 到最近祖先或关闭 modal，不能留下“modal 还在、anchor 没了”；转移中的
layout 变化可取消/重算，不能把旧坐标写进新布局；窗口/frame 关闭先 abort transition，
再收 async session，最后摘 sheet。验收：布局突变组 + 随机 fuzz 中不丢键。

### 5.8 覆盖层 / sheet 生命周期

- modal context 拥有自己的 sheet：adopt/raise/lower/disown、resize、pointer
  transparency、关闭顺序；
- modal layer 与 sheet 栈必须一致：context 关了 sheet 没摘、或 sheet 关了 context
  还在，都是 bug；help / temporary / question / M-x / ask-pane 统一走这套生命周期；
- z-order：modal > transient > base；视觉叠放与焦点归属一致；
- resize/DPI 变化时覆盖层重新定位/翻转（上方放不下放下方），不能钉在旧坐标。

### 5.9 picker 作为一等 widget

M-x / 问题框 / 补全不是“带 index 的列表”：候选可能上万，需要虚拟化（只排可见行、
稳定滚动锚点、增量过滤）；行高可变、CJK/RTL、截断、推荐 chip、空结果/no-match、
provider 错误；弹层按 caret 位置 placement + flip，避开屏幕边缘/输入框；内部滚动、
键盘 repeat、type-ahead、查询框自己的 IME/composition；问题多选要勾选状态、全选/
反选、确认语义；M-x 和问题框共用 list cursor，但各自 projection/widget。

### 5.10 可观测与视觉 QA

`editor {op:"state"}` 至少包含：`frame-focus`、`visibility`、`focus-path`
（`{id, kind, key, state, generation}`）、`active`、`port-focus`、`cursors`
（`{navigable, position, revision, active-p, rect, space}`）、`overlays`
（`{kind, sheet, modal, z}`）、`last-transition`（`from-path`/`to-path`/cause/
generation/projection/damage）。`input-trace` 的焦点转移带 cause、generation、
old/new；`editor {op:"paint-trace"}` 能对上次 transition 的 damage 追到线程/入口/
脏区。

视觉 QA（至少抽样，不做全覆盖门禁）：golden screenshot/record snapshot（同一
transition 在亮/暗主题、不同 DPI、不同 pane 宽度下归一化 geometry/record 结构一致；
active/inactive/preview 可区分）；随机事件序列 fuzz（open/close modal、split/
unsplit、streaming、resize、click、失焦/恢复混合）；压力（连续开关 M-x/问题框、
isearch 中 resize、问题超时、1000+ 候选滚动）；延迟预算按 §5.6 记录；可访问性
（对比度、focus ring、HiDPI 光标厚度/命中区域、RTL/CJK 行高；屏幕阅读器/焦点播报
至少留 hook）。验收：`check-focus-unification` / `check-focus-transition` /
`check-focus-protocol` + 一组 golden/fuzz/压力记录；没有 golden 或活窗证据不算 GUI
完成。已覆盖：同状态 golden（默认/亮/暗、窄 pane）、纯状态机 fuzz、1000 行 picker
基准、离屏 frame 延迟预算、主题/字体切换、HiDPI caret/IME 几何
（`check-resize-caret`）、picker i18n。明确未覆盖（不伪装通过）：跨主题/DPI/宽度的
归一化 golden、混合 GUI 事件 fuzz、真实 4 分窗 GUI 压力、对比度检查器、RTL 实际
排版。

## 6. 覆盖矩阵

| 交互面 | L0 容器 | L1 指针 |
| --- | --- | --- |
| 文本文档 | document 树 | gap + side；point+anchor |
| 公式 / 表格 | formula 树 / 单元格网格（嵌套） | cell path / cell + row/col（scope context，父快照） |
| M-x / 问题单选 / 多选 | 命令/选项序列 | index + query / primary + mark set |
| 自由文本/表单 | 字段序列 / 文本框 | field index / text caret（Tab 切换） |
| isearch / 补全 | 匹配/候选派生序列 | match index / index + insertion point（preview 事务） |
| dired / 帮助链接 | 条目 / presentation 序列 | index（activate=打开） |
| 分窗 / 缓冲区 | 窗口树 / buffer 序列 | pane index / index |
| 聊天输入 / transcript | document（`text-buffer` / `:BUILDER`） | text caret + selection（只读） |
| ASK-PANE 字段 | 字段序列 + 文本框 | field index / text caret |
| 跳转历史 | marker 栈 | 无独立 cursor，挂在 cursor 上 |

**什么不是 cursor**：hover、IME composition、鼠标位置、滚动位置、窗口位置；side/
前缀停靠位是 projection state；`goal` 是 `text-cursor` 的模型状态；选区 anchor/mark
是 cursor 的一部分但不是独立 cursor；`focus-target` 是 active path 的只读投影。

## 7. 不变量（按关注点分组）

不变量按 10 组组织（旧 C 编号仅作历史引用，不再逐条维护）：

- **焦点图**：每 frame 恰好一条 active path 和一个叶子 binding（多 frame 各一条，
  无进程级单例光标）；modal 与 scope 分开，scope enter/exit 成对并经 context 快照
  恢复，modal 按 base-path push/pop；退出恢复 `from-path` 的全部 context 状态；
  from/to 是 `focus-path` + 每层 state 快照，`cursor-activate` 返回 action 或先提交
  再执行，禁止重入。
- **指针身份**：每个 cursor 绑定唯一 navigable + revision，位置合法或显式 detached；
  编辑/undo 映射所有 cursor，无裸 index/过期缓存；模型操作只经 cursor API；跳转记
  marker，return 跨编辑可用。
- **投影/damage**：每次 path 转移产出完整 `focus-transition`（旧/新光标矩形、选区/
  高亮、chrome、IME、ensure-visible）；path/state 原子提交，投影允许一次 `:deferred`
  但 damage 完整、repair 幂等；一次转移只有一个 active 视觉光标；投影双向
  （cursor→rect、point→cursor、rect→cursor、ensure-visible/scroll）；每键只产生
  cursor-delta，不构造 focus-transition；damage 带 space/clip/revision，遮挡/裁剪/
  dirty 合并，replay 幂等。
- **输入/策略**：view 不写 cursor；owner/command-table/可见光标由 active path 派生
  且单写点；指针路由优先级固定（modal sheet > grab/capture > hover > click-to-focus
  > pane default），模态声明点外面行为；只有 focus-active 且 visible frame 的
  binding 收键盘，activate 恢复原 active path；每种 context kind 有明确可见性策略，
  模态隐藏底层 caret。
- **事务**：preview 不提交、abort 回滚、commit 保留；transition 串行、path/state
  原子、不可重入，队列存请求并 revalidate，错误回滚 `from-path`；唯一入口
  `with-focus-transition`，`commit`/`abort` 只接受 `:pending`（重复调用报
  `invalid-focus-state`）；`focus-plan` 只存值/effect，apply 写 journal，abort 逆序
  undo；条件/restart 覆盖各类失败。
- **IME/异步/线程**：context 转移按 `ime-policy` 提交/取消/挂起 preedit、更新
  text-input position、重置候选窗；cursor/context registry/active path/port-focus
  只在 frame 线程写，worker 经队列映射，投影在 paint lock 内；异步会话有
  pending/timeout/cancel/generation，关闭/超时/Esc/点外面有确定赢家。
- **布局/可见性**：resize/split/close/theme/font 有确定焦点回退/关闭规则，transition
  可取消/重算。
- **可观测/QA**：`editor state` 与 input trace 能回答“为什么是这个焦点”；golden/
  fuzz/压力/预算记录。
- **类型/包**：`deftype` 覆盖 revision/generation/space/role/unit/reason；location/
  geometry/damage/plan/marker 是不可变值；cursor/binding/view/transition 有明确身份；
  print/相等/copy 语义写死；`eikonal.focus` 导出面冻结在 442。
- **边界**：hover / IME / 鼠标 / 滚动不是 cursor（IME 是 context 生命周期的一部分）。

## 8. 包与加载顺序

- 当前只有**一个系统** `eikonal.focus`（纯 CL，不依赖 CLIM/base），ASD 顺序：
  `packages → protocol → types → transaction → manager → manager-path → projection →
  picker`。
  GUI 适配在 `eikonal.editor.surface` / `eikonal.base`。
- 若以后要“窄导出”，再拆 `eikonal.focus.internal`（struct/class 访问器）与
  `eikonal.focus`（protocol/entry points）；不要先写一个不存在的系统。
- 导出面基线 **442**（`dev/focus-exports.txt`；`check-focus-protocol` 只降不升；
  含 chooser-pane 需要的 `picker-set-source`），导出面**冻结在 442**：不再新增
  public 导出；例外仍必须同步 baseline 并说明理由。
  `eikonal.api` 只 re-export 稳定符号；不要继续往 `eikonal.base` 加协议。
- 所有协议对象/值有 `print-object`、文档字符串；值类型 `:copier nil`。
- 验收：`check-focus-protocol` 断言包存在、导出面与基线一致、protocol/types 先于
  manager/实现加载、无 `eikonal.base` 新导出；`check-focus-bench` 记录每键 p95。

## 9. 硬规则与相关文档

- 新代码不得再直接写 `view-state-caret` / `edit:point`；静态审计只降不升，旧路径
  标 `FM1-LEGACY`。不新增门禁，探针按 [no-gates.md](no-gates.md) 口径按需跑。不改
  用户可见行为，除非明确修 bug。
- 相关：[caret.md](caret.md)（document caret cell）、
  [interaction-state.md](interaction-state.md)（Esc/owner/临时窗口）、
  [model-and-interaction.md](model-and-interaction.md)（统一词汇/不变量）、
  [document-model.md](document-model.md)、[clim-foundation.md](clim-foundation.md)
  （output record）、[hidpi.md](hidpi.md)、[tables.md](tables.md)、
  [math-mode.md](math-mode.md)。
