# FM1 焦点模型：可导航指针 + 投影（含 GUI 运行时合同与 CL 协议形态）

状态：**completed（带偏差，2026-12-12；DC1 后重新规划，见 §9 与 §8 的 FM1.7.8）**。FM1.0–FM1.6 主体完成
（问题框单/多选/自由文本 binding、分窗/OS focus/多 frame、M-x/补全/isearch 走
cursor、session caret 十七片、统一性/transition/延迟/fuzz 探针）；**剩余工作不再按
原编号续做，统一收进 §9 的 FM1.7.0–FM1.7.8（7.7 已移出 FM3）**：GUI 运动去重（DC1 后续）、caret 直写
迁移、对象命中/preview、问题/picker 的 record role+IME、读循环统一、OS DPI/WM 与
入库的 L3 harness（ASK-PANE 自绘表单已拆为 [FM3](2026-12-12-FM3-ask-pane-form.md)）。DC1（纯层运动引擎）与 FM2
（manager/pane/modal）均已完成，是本轮的前提，不再是 design。**后续的嵌套焦点收敛
（context 树 + active path + modal layer）另立 [FM4](2026-12-12-FM4-focus-context-graph.md)；
FM4 拥有 `documentation/focus-model.md` 的上下文图与 C 状态收敛，FM1 保留
FM1.0–FM1.7 的切片与遗留。** 拥有文件：
本文件、`documentation/tasks/README.md`、`documentation/README.md`（只登记）。
FM1.0 另拥有 `documentation/focus-model.md`（新建）与四篇现有文档的链接/职责调整；
FM1.1 拥有 `code/focus/`（新系统：packages/protocol/types/transaction/projection/
tests + ASD）、`dev/probes/check-focus-{protocol,bench}.lisp`、
`dev/focus-exports.txt`，以及测试接线 `code/test/all.lisp`、
`code/test/eikonal.test.asd`、`dev/test-fast.lisp`；另重生成
`documentation/systems.md` / `documentation/project-index.sexp`；FM1.2 纯层
另拥有 `code/focus/picker.lisp` 与 `dev/probes/check-focus-bench.lisp` 的 picker
组；FM1.2 GUI 片另拥有 `code/gui/clim-esa/question-focus.lisp`、
`dev/probes/check-question-focus.lisp`，以及 `questions-ask.lisp` /
`document-surface-hit-test.lisp` / `gui-layout.lisp` / `eikonal.editor.asd` /
`dev/probes/{run-all.sh,README.md}` 的接线。FM1.3 起的代码文件在开窗时于本文件补
「拥有文件」，不预先占用。

## 0. 为什么另立

焦点相关的问题已经收过几轮：`focus-target` 把 KIND / PANE / PRESENT-PANE /
SESSION / COMMAND-TABLE / CARET-PANE / BUFFER / OWNER 收成一次解析（见
[../focus-state-machine.md](../focus-state-machine.md) 与
[../interaction-state.md](../interaction-state.md)），Esc 也收进 `COM-FOCUS-ESCAPE`。
但把“焦点”重述成下面这句话之后，还能看出一个结构性缺口：

> **不考虑 GUI 显示，焦点就是“在 document（Lisp 对象序列）里可跳转的指针/迭代器”；
> GUI 显示是它的投影。**

按这个口径，现在的实现对“输入所有权”统一了一半，对“指针”本身没有统一：

- **语义焦点**：`focus-target`，决定命令表、`present-window`、画哪根光标。
- **事件投递焦点**：`port-keyboard-input-focus`（CLIM），命令循环、M-x、问题框、
  ask-pane 各自抢/还。
- **组件选择状态**：smex session 的 `selected`、`question-overlay-state` 的 `index`、
  isearch 的匹配/选区、completion session 的 `index`、ask-pane 的字段值——每个都是
  一套小光标，各写各的移动/确认/Esc。

症状（按发生频率）：

1. **分窗没有 pane 级焦点**：`editor-window` 永远取第一块，点额外分窗只改它自己的
   session caret、不换焦点；`caret-shown-p` 只认 `focus-target-caret-pane`，于是
   “点了不画光标、按键动另一边”。
2. **M-x / isearch 是私有输入循环**：它们直接 `read-gesture`，选中行/命中是另一套
   cursor，`focus-target` 不知道；Esc 也有两套。
3. **问题选择框是第三套**：大选择框把 `port-keyboard-input-focus` 抢到转录区，
   `focus-target` 不变、旧 caret 照画；多选/自由文本又走 ask-pane 的 accept-values；
   同一个“提问”有三条路径、三种焦点。
4. **N 个 caret、1 个 buffer point**：多窗格各有 session caret，但 `edit:point` 是
   document 级单例；只同步活动路径，休眠窗格的光标会漂，撤销/后台编辑更明显。
5. **投影反馈进模型**：`caret-presentation` 的 side/goal/prefix 参与“下一个位置”的
   计算；文本光标格既当模型又当显示单位。

“GUI 是投影”这句话只对**位置**成立；GUI 的交互是双向的：点击要命中回 cursor、
滚动/ensure-visible 要反过来改视图、IME 要跟着光标走、重画要有 damage。所以本任务
不只是补“指针”，还要把 **GUI 合同**写进设计，而不是留给每个切片临时补：

> 新加一个可交互的列表/表单/选择器时，只需提供“容器适配 + 投影”，
> 不需要新增一种焦点、一个新的 Esc 分支、一个新的“当前”函数、一套新的重画/IME 逻辑。

## 1. 目标与不变量

**目标**

1. 定义 L0–L3 四层焦点模型（L4 records 沿用 CG3）与协议；文本、列表、树、表单、
   搜索匹配都是 L0 的实现，不强迫它们共用一种 position 表示。
2. 每帧恰好一个活动 **binding**；cursor 可以有很多（每会话/视图/选择器一个），
   只有被 binding 选中的那个收输入、画活动光标。
3. 把问题选择框、M-x、补全、isearch 收成同一套 cursor 操作（move/select/
   activate/cancel/jump），只在容器和激活语义上不同。
4. 位置用值语义：`location` 是值 + 容器 revision + 编辑映射；cursor 有身份；
   编辑/undo 映射**所有**注册的 cursor，不只活动那个。
5. 投影与视图服务：view **不写** cursor；model 通过显式 view-services 查询几何、
   命中、ensure-visible、滚动；side/goal 只作受限提示。
6. 先修可复现的 bug（分窗焦点、问题框两套焦点），再谈统一；每一片都能独立回滚。
7. **GUI 静态合同进 FM1.0**：转移/damage、双向投影、可见焦点语法、指针优先级、
   IME 生命周期、线程归属、覆盖层生命周期、可观测 schema。
8. **GUI 运行时合同也进 FM1.0**：OS/frame 焦点、事件路由与转移串行/原子、damage
   代数与坐标空间、异步会话、布局突变、光标/视觉连续性、picker widget、视觉 QA。
9. 性能与线程边界写进验收：binding 切换不整帧重放；按键路径不因映射所有 cursor
   明显变慢；worker 编辑不直接碰 frame 状态。
10. CL 协议形态进 FM1.0：`deftype`、值 vs 身份、conditions/restarts、
    `with-focus-transition`/journal、`eikonal.focus` 包布局；不把约定留给实现。

**不变量（C1–C31，详见 FM1.0 产出文档）**

| # | 不变量 |
| - | --- |
| C1 | 每个 cursor 绑定唯一 navigable + revision；位置始终合法或显式 detached |
| C2 | 编辑/undo 映射所有 cursor；没有裸 index，没有过期缓存 |
| C3 | 每帧恰好一个活动 binding；活动 cursor 唯一；非活动 cursor 可画但不可输入 |
| C4 | modal push/pop 与 nested enter/exit 分开，各自成对；退出恢复 binding（含 pane），不是快照 |
| C5 | 模型操作只经 cursor API；没有直接 setf position/index |
| C6 | view 不写 cursor；model 只通过显式 view-services 计算位置；side/goal 是受限提示 |
| C7 | event-target、命令表、可见光标由 binding 派生，单写点 |
| C8 | 事务：preview 不提交，abort 回滚，commit 保留；与 undo 的边界明确 |
| C9 | 跳转记 marker；return 跨编辑仍可用 |
| C10 | hover / IME / 鼠标 / 滚动不是 cursor（IME 是绑定生命周期的一部分） |
| C11 | 每帧一个 binding；多 frame 各一个；不存在进程级单例光标 |
| C12 | 每次 binding 转移产出完整 `focus-transition`：旧/新光标矩形、选区/高亮、chrome、IME、ensure-visible；一次转移只有一个 active 视觉光标 |
| C13 | 投影是双向的：cursor→rect、point→cursor、rect→cursor、ensure-visible/scroll；每个 view 自己实现 |
| C14 | 指针路由有固定优先级：modal sheet > grab/capture > hover > click-to-focus > pane default；模态必须声明点外面的行为 |
| C15 | binding 转移的 IME 生命周期固定：提交/取消 preedit、更新 text-input position、重置候选窗 |
| C16 | 线程归属固定：cursor/binding/port-focus 只在 frame 线程写；worker 编辑经队列映射；投影在 paint lock 内 |
| C17 | 可观测 schema 固定：binding 栈、active cursor、port focus、cursor 投影矩形、last transition；`editor state` 与 input trace 能回答“为什么是这个焦点” |
| C18 | OS/frame 焦点：只有 OS-active frame 的 binding 收键盘；deactivate 关闭 IME/暂停 blink；activate 恢复原 binding，不跳焦点 |
| C19 | transition 串行、原子、不可重入；错误回滚旧 binding；异步回调按 generation 丢弃过期结果 |
| C20 | damage 是带 `space/clip/revision` 的集合；遮挡/裁剪/dirty 合并；replay 幂等；blink 相位独立于重画 |
| C21 | 每种 binding 有明确的光标可见性策略；active 唯一且视觉主导；模态隐藏底层 caret |
| C22 | 异步会话有 pending/timeout/cancel/generation；关闭/超时/Esc/点外面有确定赢家 |
| C23 | 布局突变（resize/split/close/theme/font）有确定焦点回退/关闭规则；transition 可取消/重算 |
| C24 | 视觉 QA 与预算：golden screenshot/record、随机事件 fuzz、压力测试、key→caret/transition 延迟预算、对比度/HiDPI/RTL |
| C25 | 类型与身份：`deftype` 覆盖 revision/generation/space/role/unit/reason；location/geometry/damage/plan/marker 是不可变值；cursor/binding/view/transition 有明确身份；print/相等/copy 语义写死 |
| C26 | 单一事务入口：`with-focus-transition`；`commit`/`abort` 幂等、状态显式；不存在并行的 begin/deactivate 两套入口 |
| C27 | 两阶段副作用：`focus-plan` 只存值/effect 描述；apply 写 journal；abort 逆序 undo；commit 前不产生不可回滚副作用 |
| C28 | 条件/restart：`focus-error` 层级覆盖 stale-generation/cursor-detached/invalid-focus-state/projection-error/boundary；每种失败有 restart |
| C29 | geometry / damage / cursor-delta 分离：view 返回当前 geometry，damage 是旧/新差；每键只产生 cursor-delta，不构造 focus-transition |
| C30 | binding 快照与激活：from/to 存快照不存 live 别名；`cursor-activate` 返回 action 或先提交再执行，禁止在 cursor 操作栈上重入 transition |
| C31 | 协议布局：`eikonal.focus` 的 protocol/types/conditions 先于实现；导出面窄；`eikonal.api` 只 re-export 稳定符号 |

## 2. 模型（概念，一页）

```text
L0 Navigable   可导航序列/树：文档、候选表、选项表、表单字段、匹配表、窗口表
L1 Cursor      指针：location + anchor + marks；view-hints 不在 cursor 里
L2 Binding     焦点绑定：当前哪个 cursor 收输入；modal 栈；owner / 命令表 / event target
L3 Projection  投影：geometry + damage；layout → 光标格、选区矩形、行高亮、滚动、IME
L4 Records     屏幕真相：output record / history（CG3 已有）
```

**两种栈要分开**：

- nested：文档 → 公式 → 单元格；父 cursor 保留，子 cursor 活动，enter/exit 成对。
- modal：M-x/问题/isearch；整个 binding 被替换，退出恢复原 binding（含 pane）。

**位置是值，不是活迭代器**：文档会改、多个视图共享；cursor 持有
`location = (navigable, position, revision)`，编辑经文档映射函数生成新位置。真正的
迭代器/裸 index 会在编辑后失效，这是现在 point/caret 分叉的根因之一。

**视图提示不属于 cursor**：side/goal/preferred cell 是 projection state，按
`(view, cursor-id)` 存；cursor 只存模型位置。否则“view 不写 cursor”在数据布局上
就破了。

**覆盖检查**（目标状态，不是现状）：

| 交互面 | L0 容器 | L1 指针 | 备注 |
| --- | --- | --- | --- |
| 文本/块文档 | document 树 | gap + side；point+anchor | side 是视图消歧 |
| 公式 | formula 树（嵌套） | cell path | enter/exit，父指针保留 |
| 表格 | 单元格网格（嵌套） | cell + row/col | 同上 |
| M-x | 命令序列（按 query 过滤的派生序列） | index + query | activate=执行 |
| 问题单选 | 选项序列 | index | activate=选中 |
| 问题多选 | 选项序列 | primary + mark set | activate=勾选/确认 |
| 自由文本/表单 | 字段序列 / 文本框 | field index / text caret | 字段间 Tab |
| isearch | 匹配序列（派生） | match index + base cursor | preview 事务 |
| 补全 | 候选序列（派生） | index + insertion point | preview 事务 |
| dired | 条目序列 | index | activate=打开 |
| 帮助链接 | presentation 序列 | index | activate=打开 |
| 分窗 | 窗口树/叶子序列 | pane index | activate=换 binding |
| 缓冲区/标签 | buffer 序列 | index | activate=切换 |
| 跳转历史 | marker 栈 | 无独立 cursor | 挂在 cursor 上 |

## 2.5 类型、条件与事务形态（CL 落地）

这一节回答 Lisp 层面的“怎么表达”，不是再改模型。原则：**值用 struct、身份/可变
状态用 class；协议先定义类型/条件/generic；副作用走两阶段事务；热路径不背状态机。**

### 2.5.1 值 vs 身份

| 类型 | 形态 | 理由 |
| --- | --- | --- |
| `location` | immutable struct，`:copier nil` | 位置快照；jump/marker/trace 都复用它 |
| `geometry-rect` | immutable struct | 当前几何；不是 damage |
| `damage-rect` | immutable struct | damage 条目；带 revision/role |
| `focus-plan` | immutable struct | 纯值：cursor 变化 + damage + effect 描述 |
| `marker` | immutable struct | location + 编辑映射 |
| `cursor` | `defclass` + `text-cursor` / `list-cursor` / `form-cursor` | 有身份/可变状态，需要按类型分派 |
| `binding` | `defclass`（live 上下文） | 持有 cursor 身份；栈里是 live 对象 |
| `binding-snapshot` | immutable struct，`:copier nil` | transition/plan/trace 存快照，避免 alias |
| `view` | `defclass` | 每个 view 自己的投影/滚动状态 |
| `focus-transition` | `defclass` | 有 `:pending/:committed/:aborted` 状态与 journal |

`deftype` 先落地：`revision`、`generation`、`space`、`role`、`unit`、`reason`。
`location=` / `damage=` / `cursor=` 的相等语义写清楚；所有值类型有 `print-object`，
调试时 `format` 一个 cursor/location/transition 能读懂。值类型的 slot 一律
`:read-only` 或构造后不暴露 setf；`defstruct` 重定义/加槽要按重启处理。

### 2.5.2 协议草案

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

;; 值：位置/几何/damage/计划/marker
(defstruct (location (:copier nil)) navigable position revision)
(defstruct (geometry-rect (:copier nil)) rect space clip role)
(defstruct (damage-rect (:copier nil)) geometry revision)
(defstruct (focus-plan (:copier nil)) from to cursor-change damage effects scroll
  ime overlays)
(defstruct (marker (:copier nil)) location)

;; 身份/可变状态
(defclass cursor ()
  ((id       :initarg :id       :reader cursor-id)
   (location :initarg :location :accessor cursor-location)
   (anchor   :initarg :anchor   :initform nil :accessor cursor-anchor)
   (marks    :initarg :marks    :initform '() :accessor cursor-marks)))
(defclass text-cursor (cursor) ())
(defclass list-cursor (cursor) ())
(defclass form-cursor (cursor) ())

;; live binding（有身份）；栈里是它
(defclass binding ()
  ((kind :initarg :kind :reader binding-kind)
   (cursor :initarg :cursor :reader binding-cursor)
   (pane :initarg :pane :reader binding-pane)
   (event-target :initarg :event-target :reader binding-event-target)
   (command-table :initarg :command-table :reader binding-command-table)
   (generation :initarg :generation :initform 0 :reader binding-generation)))

;; 快照（值）：transition/plan/trace 用；不存 live cursor
(defstruct (binding-snapshot (:copier nil))
  (kind nil :read-only t)
  (cursor-id nil :read-only t)
  (location nil :read-only t)
  (pane nil :read-only t)
  (event-target nil :read-only t)
  (command-table nil :read-only t)
  (generation 0 :read-only t))

;; L0：primitive 是位置移动；cursor-move 是组合
(defgeneric navigable-next (navigable position unit))
(defgeneric navigable-prev (navigable position unit))
(defgeneric navigable-item-at (navigable position))
(defgeneric navigable-enter (navigable position)) ; -> (values child-navigable child-position)
(defgeneric navigable-capabilities (navigable))
(defgeneric navigable-revision (navigable))
(defgeneric position= (navigable first second))

;; L1：破坏性/纯函数分开命名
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

;; L3：geometry 与 damage 分开
(defgeneric view-cursor-geometry (view cursor)) ; -> geometry-rect list
(defgeneric view-cursor-at-point (view x y space))
(defgeneric view-rect->cursor (view geometry-rect))
(defgeneric view-ensure-visible (view cursor))
(defgeneric view-scroll (view cursor delta space))
(defgeneric view-preferred-cell (view cursor hint))
(defgeneric damage-between (view old-geometry new-geometry &key extra))
```

`cursor-move` 的破坏性语义必须写死；需要值的地方用 `cursor-moved`。`cursor-activate`
不直接产生 focus 变化，而是返回 action，由 transition 提交后执行，避免在 cursor
操作栈上重入 transition。

### 2.5.3 事务、效果与条件

```lisp
;; L2：读/状态
(defgeneric current-binding (frame))   ; -> live binding
(defgeneric frame-focus-state (frame))

(defclass focus-transition ()
  ((status :initform :pending :accessor transition-status) ; :pending/:committed/:aborted
   (plan :initarg :plan :reader transition-plan)
   (journal :initform '() :accessor transition-journal)
   (generation :initarg :generation :reader transition-generation)))

(defmacro with-focus-transition ((frame to &key reason) &body body)
  ;; TO 是 binding 快照；begin -> body -> apply plan -> commit；
  ;; 任何非局部退出都 abort/undo
  ...)

;; activate-binding 是宏的 convenience wrapper；deactivate-binding 不再单独存在，
;; 内部化为 (to nil)。禁止命令层直接 begin/commit/abort。
(defun activate-binding (frame cursor &key owner command-table event-target reason)
  (with-focus-transition (frame (make-binding-snapshot :cursor-id (cursor-id cursor)
                                                       :location (cursor-location cursor)
                                                       ...)
                          :reason reason)
    ...))
```

- `to` 是 **binding 快照**（kind/cursor-id/location/pane/event-target/table/
  generation），不是 live binding；`from` 同理。
- `focus-plan` 只存值/effect 描述，不存已执行副作用；`apply-focus-plan` 按固定顺序
  执行并写 journal；`abort` 逆序 undo。
- `commit` / `abort` 必须幂等；重复调用报 `invalid-focus-state`，不静默成功。
- 热路径（每键）只产生 `cursor-delta` + `damage-between`，**不构造
  `focus-transition`**；只有 binding 变化才进事务。

条件层级与 restart：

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

`with-focus-transition` 内部用 `unwind-protect` + `handler-bind`；投影抛错不能污染
binding，异步回调按 generation 丢弃并记 trace。

### 2.5.4 包与加载顺序

- 新包 `eikonal.focus`（协议）与 `eikonal.focus.implementation`（实现）。
- `protocol.lisp` 先加载：`deftype`、条件、generic、`declaim ftype`；
  `types.lisp`、`transaction.lisp`、`projection.lisp` 在其后。
- 导出面窄；`eikonal.api` 只 re-export 稳定入口；不要继续往 `eikonal.base` 加。
- 所有协议对象/值有 `print-object`、文档字符串；值类型 `:copier nil`。
- 加载顺序与包导出写进 FM1.0，避免现有 `declaim ftype` 散落问题扩大。

## 3. GUI 运行时合同（FM1.0 必须写清）

上一版已经有静态合同：转移/damage、双向投影、可见焦点语法、指针优先级、IME、线程、
覆盖层、可观测。还缺的是**时间维度**：OS 焦点、事件重入、异步回调、布局突变、重画
时序、闪烁与视觉连续性。实现可以分片，但这些合同必须在 FM1.0 定下来，否则 FM1.2/
FM1.3 会在真实窗口里反复修残影、丢键和状态机半开。

### 3.0 OS 与 frame 焦点

- `frame-focus-state`：`:active` / `:inactive` / `:hidden`。只有 OS-active frame 的
  binding 收键盘；非 active frame 保留 binding，但不收键、不闪、不更新 IME。
- 接入 CLIM 的 `window-manager-focus-event` / port 的 activate/deactivate；
  minimize/restore、被其它窗口遮挡、应用切后台都要有确定状态。
- 失焦时：关闭/提交 IME 按 §3.6；暂停光标闪烁（如果启用）；模态不自动关闭，
  但输入暂停；超时/异步会话按 §3.8 继续或暂停，必须写死。
- 重新获得焦点：恢复原 binding，不“跳”到别的窗格；IME 锚点重设；不重放整帧。
- 多 frame（帮助窗口、独立文档窗口）：同一时刻只有一个 OS-active frame；
  各 frame 的 binding 栈独立，键盘路由按 OS 焦点，不按 `*application-frame*` 猜。
- 外部事件入口统一：`handle-frame-focus`，不允许各 pane 自己监听 WM 事件。

### 3.1 转移：串行、原子、不可重入

- 唯一入口是 `with-focus-transition`（见 §2.5.3）；`begin/commit/abort` 是宏内部
  实现，不暴露给命令层。同一 frame 同时只有一条 transition 在飞；转移中再次请求
  焦点变化：**排队**（默认）或显式拒绝，不允许嵌套、不允许“最后一个写入者赢”。
- `focus-transition` 是 `:pending/:committed/:aborted` 状态机，持有 `focus-plan`
  与 journal；`commit`/`abort` 幂等，重复/非法状态报 `invalid-focus-state`。
- `focus-plan` 至少带：from/to **binding 快照**（含 pane）、reason、generation、
  damage set、effect 描述（IME/overlay/scroll）。`reason` 进 trace
  （`:mouse` / `:command` / `:modal-push` / `:layout-fallback` /
  `:window-switch` / `:focus-loss`）。
- 所有 binding/port-focus/焦点切换写入都经这一个入口；命令、鼠标、布局回退、
  窗口切换不得各自 setf。
- 转移中途抛错：`abort` 逆序 undo journal，回到 from；清掉半开的 modal/sheet，
  不留下“焦点在 A、命令表在 B”的状态；投影抛错不能污染 binding。
- 异步回调（问题答案、补全结果、M-x provider、isearch 延迟）带 `generation`；
  转移/关闭后 generation 不匹配的回调直接丢弃，不修改 cursor/focus。
- transition 有预算（§3.7）；超预算时允许“先切 binding/光标，投影与 chrome 下一帧
  补齐”，但 damage 必须完整记录，不能丢。

### 3.2 damage 代数与坐标空间

- **geometry 与 damage 分开**：`view-cursor-geometry` 返回当前几何
  （`geometry-rect`：rect/space/clip/role）；`damage-between` 用旧/新几何 + 显式
  invalidate 算 damage（`damage-rect`：geometry + revision）。不要拿 geometry 当
  damage，也不要把 damage 当投影结果。
- **热路径不构造 transition**：每键移动只产生 `cursor-delta`（old/new location +
  damage）；只有 binding 变化才进 `with-focus-transition`。
- damage 是 `(geometry-rect, revision)` 的集合；`geometry-rect` 内含
  `rect/space/clip/role`。
  `space` 至少分 `:device` / `:pane` / `:content` / `:layout`；跨空间必须显式转换，
  禁止把 pane 坐标当 layout 坐标用（GB1 的 12px 偏移就是这一类）。
- 遮挡与 z-order：覆盖层 raise/lower、模态卡片、聊天列收起都会让旧 damage 失效；
  damage 计算要保守（多算可以，少算就是残影），重画前按 clip 求交。
- dirty 合并：transition/cursor-delta 只产生 damage，不直接画；frame 线程按“内容 →
  选区 → active cursor → inactive/preview → overlay → chrome”的顺序合并重画。
- replay 幂等：同一状态重放两次，记录数与像素一致；blink/动画相位独立于 replay，
  不能被一次重画重置。
- 坐标空间由 view-services 负责（§3.3），damage 只带 space 标签，不自己猜。
- 光标闪烁/视觉连续性（如果启用）：active/inactive 的相位策略、失焦暂停、模态
  打开时是否继续、transition 是否重置，全部写死；当前若是静态块，也要在合同里
  留“无闪烁”的明确选择。

### 3.3 双向投影与 view-services

每个 view 实现 §2.5.2 的 `view-*` 协议，至少覆盖：

- `cursor → geometry`：`view-cursor-geometry` 返回 `geometry-rect` 列表
  （rect/space/clip/role），供画/命中/局部重画；
- `point → cursor`：`view-cursor-at-point (view x y space)`，点击/拖选/hit-test；
- `rect → cursor`：`(view-rect->cursor view geometry-rect)`，必须和 geometry 互逆；
- `ensure-visible` / `scroll`：返回滚动量 + 锚点，不直接改滚动状态；
- `preferred-cell`：软换行 side、goal column 的定侧，存在 projection state
  （按 `(view, cursor-id)`），**不写 cursor**。

文本 view 用 `layout-stop-geometry` / `layout-gap-at-pixel` / `caret-cell`；
picker view 用自己的 row 几何、命中、内部滚动；form view 用字段矩形；window view 用
pane 矩形。**统一 cursor 语义，不统一投影实现**；不要造一个通用布局引擎。

投影缓存以 layout revision / style epoch / font epoch 为 key；view 不写 cursor，
也不直接写 scroll；缓存失效必须能从 transition/delta 的 revision 推出来。

### 3.4 可见焦点语法与 record role

状态至少包括：

| 状态 | 画法 | record role | 收键 |
| --- | --- | --- | --- |
| active caret | 实心块 | `:caret` | 是 |
| inactive caret | 空心/暗色 | `:caret-inactive`（新） | 否 |
| selection / region | 选区高亮 | `:selection` | — |
| mark set（多选勾选） | check / pill | `:mark` 或内容 paper | — |
| hover | 轻微描边 | `:hover`（可 ephemeral） | 否 |
| preview（isearch/补全） | 预览光标/匹配色 | `:preview-caret` | 提交前否 |
| IME preedit | 下划线/组合文本 | `:preedit` | — |

每种 binding 的可见性策略必须写死：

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
`:preview-caret` 按 view 计数，父级仍是 content wrapper。主题要有对应样式，
保证“哪根是活动焦点”视觉上无歧义。

### 3.5 事件路由、指针优先级与模态

一条事件路由，不允许第二套：

```text
keyboard → active binding（含 command table / prefix / type-ahead）
pointer  → modal sheet > grab/capture > hover > click-to-focus > pane default
timer    → frame 队列（不直接改 binding）
window   → frame-focus-state（§3.0）
```

- 禁止裸写 `port-keyboard-input-focus`；它由 binding 的 event-target 派生。
- 模态循环（`read-gesture`/`accept`）可以保留，但必须：安装 binding → 通过同一
  路由读 → 关闭时 drain/cancel → 不把事件留给下一个 binding；resize/close/timer
  事件不能被循环吞掉；循环内不得重入 transition。
- 指针优先级：模态必须声明点外面行为（`:ignore` / `:dismiss` /
  `:focus-outside`）；hover/滚轮不改 keyboard binding；点击可聚焦 pane 的顺序是
  hit-test → activate binding（含 pane）→ 落 cursor → damage。
- 拖拽锚点、inline object/sketch 的 pointer capture：binding 切换时保留还是取消
  必须显式；不能留下“焦点走了、鼠标还抓着”的捕获。
- type-ahead、C-x 前缀、M-x 参数读取都走 command table/prefix 状态；focus 只决定
  用哪张表，不直接解释原始键。模态输入自己的查询状态（M-x query、isearch query）
  属于 binding 的 async session（§3.8），不是 cursor。

### 3.6 IME 生命周期

- deactivate binding：按策略 commit 或 cancel preedit，清旧 preedit 记录；
- activate binding：把 text-input position 设到新 cursor 的投影位置，重置候选窗锚点；
- 同一 binding 内 cursor 移动：只更新 position；
- frame deactivate / OS focus loss：关闭或挂起 IME，恢复时重设锚点；
- IME 回调带 generation；binding 已关闭/已切换的 preedit/commit 结果直接丢弃，
  不得写进新 binding 的 buffer；
- 验收：切分窗、开 M-x、进问题框、公式 enter/exit、失焦/恢复后，候选窗不留在旧
  位置、组合文字不进错 buffer。

### 3.7 线程、锁与性能预算

- cursor、binding 栈、port focus、transition 只在 frame 线程写；worker 不直接改。
- worker/agent 的文档编辑：事务在 worker，cursor 映射请求排到 frame 线程；
  活动 cursor 即时映射，非活动 cursor 按 revision 惰性校验。
- 投影读取/缓存在 pane paint lock 内；不跨 pane 嵌套锁；binding 切换不阻塞 worker；
  worker 不直接绘制。
- 性能预算（记录，不新增门禁）：
  - key→caret 的 p95 不明显高于现有基线；
  - binding 切换不整帧重放，单次 transition 的 damage 面积有上限；
  - 10MB 文档 + 4 分窗：编辑映射所有 cursor、切 pane、开/关 picker 的耗时基线；
  - picker 打开/关闭、1000 行候选的滚动/过滤延迟；
  - 每 cursor 的内存占用与 generation 泄漏检查。
- 超预算时优先惰性映射/延迟投影，不退回“整帧重放”或“每次全量重排”。

### 3.8 异步会话与布局突变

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

### 3.9 覆盖层 / sheet 生命周期

- modal binding 拥有自己的 sheet：adopt/raise/lower/disown、resize、pointer
  transparency、关闭顺序；
- 覆盖层栈与 binding 栈必须一致：binding 关了 sheet 没摘、或 sheet 关了 binding
  还在，都是 bug；
- help / temporary / question / M-x / ask-pane 统一走这套生命周期；
- z-order：modal > transient > base；视觉叠放与焦点归属一致；
- resize/DPI 变化时覆盖层重新定位/翻转（上方放不下放下方），不能钉在旧坐标。

### 3.10 picker 作为一等 widget

M-x / 问题框 / 补全不是“带 index 的列表”：

- 候选可能上万，需要虚拟化：只排可见行、稳定滚动锚点、增量过滤；
- 行高可变、CJK/RTL、截断、推荐 chip、空结果/no-match、provider 错误；
- 弹层按 caret 位置 placement + flip，避开屏幕边缘/输入框；
- 内部滚动、键盘 repeat、type-ahead、查询框自己的 IME/composition；
- 问题多选要勾选状态、全选/反选、确认语义；
- M-x 和问题框共用 list cursor，但各自 projection/widget；不要逼它们共用布局。

### 3.11 可观测与视觉 QA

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
- 延迟预算按 §3.7 记录；
- 可访问性：对比度、focus ring、HiDPI 下光标厚度/命中区域、RTL/CJK 行高；
  屏幕阅读器/焦点播报至少留 hook（个人工作室可降级，但不能没有位置）。

## 4. 切片

> **2026-12-12 重新规划**：FM1.0–FM1.6 的原始切片保留作历史定义；每片的完成状态与
> 剩余项以 §9 为准。剩余工作重新编号为 FM1.7.x（§9.3），开新窗口前先读 §9.3/§9.5。

### FM1.0 设计文档（已完成，2026-12-12）

- 新建 `documentation/focus-model.md`：L0–L3 焦点模型 + L4 记录层（只标注沿用
  CG3）、协议、两种栈、事务/映射、C1–C31、覆盖矩阵、“什么不是 cursor”，以及
  §2.5 的类型/条件/事务形态（deftype、值 vs 身份、location/geometry/damage/
  focus-plan、conditions/restarts、with-focus-transition、包与加载顺序）和
  §3.0–§3.11 的 GUI 运行时合同（OS/frame 焦点、转移串行/原子、damage 代数/坐标、
  可见性策略、事件路由、IME、线程/预算、异步/布局、覆盖层、picker widget、视觉 QA）。
- 明确协议文件与加载顺序：`eikonal.focus/protocol.lisp`（deftype/条件/generic/
  ftype）先于 `types.lisp`、`transaction.lisp`、`projection.lisp`；导出面写进文档。
- 调整职责边界并加链接：
  - `caret.md` 继续拥有 document caret cell（缝隙 + side）与移动总函数；I10 扩
    active/inactive/preview record 口径；
  - `interaction-state.md` 继续拥有 Esc/owner/临时窗口，并补 frame focus/OS 失焦；
  - `focus-state-machine.md` 只保留输入/可见性状态机，新增 OS focus 输入；
  - `model-and-interaction.md` 词汇表补 `navigable / cursor / binding / projection /
    view-services / focus-transition / focus-plan / damage / generation`；
  - `documentation/README.md` 增加入口（文档存在后）。
- 明确待定决策：location/position 值语义、cursor 身份与归属（session vs registry）、side 属于 view
  state 还是 document position、blink 是否启用、frame 失焦时模态暂停/继续、
  `binding` 的 live/snapshot 边界。
- 验收：文档存在、交叉链接通、覆盖矩阵无遗漏、§2.5/§3 每条都有接口/验收、C1–C31
  都有归属；不写代码，不动实现。

### FM1.1 模型原语 + 事务形态 + damage 代数（已完成，2026-12-12）

- 类型落地：`deftype revision/generation/space/role/unit/reason`；
  `location/geometry-rect/damage-rect/focus-plan/marker` 是不可变 struct；
  `cursor`（含 `text-cursor`/`list-cursor`/`form-cursor`）、`view`、
  `binding`/`focus-transition` 是 class；`binding-snapshot` 是不可变快照。补 `print-object`、
  `location=`/`damage=`、`:copier nil`。
- 协议：`navigable-next/prev/enter`、`position=`、`cursor-move`（破坏性）与
  `cursor-moved`（纯）、operation 类型/`unit` 类型、`view-cursor-geometry`、
  `view-cursor-at-point`、`view-rect->cursor`、`damage-between`。
- 事务：`focus-plan`（纯值 + effect 描述）、`apply-focus-plan` + journal/undo、
  `with-focus-transition` 宏、`commit`/`abort` 幂等、状态机非法转移条件；
  非局部退出（error/throw/return-from）必须 abort/undo。
- 条件/restart：`focus-error` 层级、`stale-generation`/`cursor-detached`/
  `invalid-focus-state`/`projection-error`/`navigable-boundary`；restart 至少
  `abort-transition`/`retry-projection`/`use-empty-damage`/`cancel-async-session`。
- 几何/损伤：`view-cursor-geometry` 返回当前 geometry；`damage-between` 算旧/新差；
  每键只产生 `cursor-delta`，不构造 `focus-transition`；damage 带
  `(rect,space,clip,revision,role)` 与 dirty 合并。
- 假 view（列表 + 小树）＋离屏 layout snapshot 两个投影 fixture：验证 geometry/
  point/rect 互逆、旧/新 damage 完整、非局部退出回滚。
- 假 frame focus 状态（active/inactive/hidden）：失焦/恢复时 binding 保留、输入
  暂停、IME 占位、stale callback 丢弃。
- 微基准：10MB 文档 + 4 分窗、1000 行 picker 的“编辑映射所有 cursor / 切 pane /
  开合 picker / key→caret”成本；确认每键没有 transition/plan 分配；必要时改成
  revision 惰性校验，协议不动。
- 不接真 GUI；这一步决定“值语义 + 类型 + 事务 + damage”是否站得住。

### FM1.2 列表 cursor + 问题选择框 + picker widget（第一个纵向切片；纯层完成，GUI 进行中）

- 列表 navigable（行、label、activate 语义），cursor 提供 move/activate/cancel、
  循环/边界、digits 直选。
- picker widget 合同：虚拟化（只排可见行）、可变行高、placement/flip、内部滚动、
  scroll anchoring、CJK/RTL 截断、type-ahead、查询框 IME、空结果/provider 错误。
  问题框和 M-x 共用 cursor，但各自 projection/widget。
- 问题路径的大选择框与（提问用的）ask-pane 收成同一个 `:question` modal binding：
  `event-target` 由 binding 写 `port-keyboard-input-focus`；Esc/Enter/数字走 cursor
  操作；底层 caret 不画；点卡片 = 激活 binding，不再抢 minibuffer。
- async session：pending/queue/timeout/cancel/generation；关闭/超时/Esc/点外面/
  frame 关闭的赢家写死；过期回调丢弃；transition 出错时一并收掉卡片/浮层。
- 接入 §3.1/§3.2：打开/关闭走 `with-focus-transition`，移动走 `cursor-delta`；
  只重画旧/新行、卡片和底部 chrome；一次只有一个 active 行高亮；damage 带
  space/clip；IME 锚点跟随选中行/查询框。
- record role：选中行/勾选/焦点框与文档 caret 分开；扩展 `check-caret-records`。
- 删除/改写 `focus-choice-input` 的临时补丁。
- 验收：单选、多选、自由文本三条路径的焦点行为一致；`check-question-focus`
  （输入框/对话区/编辑区 × 单选/多选/自由文本 × 点击卡片 × 队列推进 × Esc/Enter
  × 超时/取消）＋ `check-focus-transition` 的 picker 组；1000+ 候选的滚动/过滤
  延迟与 golden screenshot/record；无 stale callback 写回。

### FM1.3 分窗 cursor + frame/OS 焦点（第一片完成，2026-12-12）

- 窗口叶子序列 navigable；binding 带 pane 身份。
- 点击分窗、`C-x o`/切窗命令都走 `activate-binding`；只有活动 pane 画 active caret；
  非活动 pane 画 `:caret-inactive`（按主题）或干脆不画；buffer point 从活动 cursor
  派生，不再由被点 pane 直接改。
- frame focus：接入 `window-manager-focus-event`/port activate/deactivate；失焦暂停
  输入/闪烁/IME，恢复不跳焦点；多 frame 只有 OS-active 那个收键。
- transition/damage：切 pane 只重画旧/新 caret、选区、模式行，不整帧；IME 跟新
  pane 更新；旧/新 damage 过 paint trace。
- 布局突变：关闭 active pane、split/unsplit、帮助整窗、聊天列收起、theme/font/DPI
  变化时的焦点回退/关闭规则；transition 取消/重算，不留半开。
- 休眠 pane 的 cursor 保留但不收输入；撤销/后台编辑映射所有 pane cursor，非活动
  按 revision 惰性校验。
- 验收：分窗点击后键/画/行号同源；失焦/恢复、关闭 active pane、resize 中切换；
  `check-focus-singularity` 分窗组 + `check-focus-transition`；分窗切换不整帧重放。

### FM1.4 派生 cursor：M-x / 补全 / isearch（第一、二片 + 补全 + isearch 完成，2026-12-12）

- 派生 navigable：source、query、映射回源位置、失效规则。
- M-x：候选序列 + 查询 + activate=执行；底层 binding 不变，modal 退出恢复。
- 补全：候选 + insertion point，preview 事务。
- isearch：匹配序列 + preview 事务；Esc 回滚、Enter 提交；不再手存
  `original-caret/original-selection`。
- 私有 `read-gesture` 循环保留也可以，但必须“安装 binding → 走同一事件路由 → 读 →
  drain/cancel → 恢复”，不得直接写 port focus；resize/close/timer 不被吞；
  type-ahead/前缀参数走 command table。
- 异步：M-x provider/补全/isearch 延迟结果带 generation；关闭后丢弃；查询框 IME
  生命周期同 §3.6。
- picker：placement/flip、虚拟化、滚动锚点、CJK/RTL；M-x 与问题框共享 cursor，
  不共享 widget。
- 验收：preview 光标用 `:preview-caret`；abort 后旧/新矩形都干净；M-x 关闭后
  IME/port focus/cursor 回到打开前；随机 fuzz 中不丢键、不重入。

### FM1.5 文本文档适配（最高风险，最后做）

- session cursor 成为唯一模型指针；`edit:point` 降为兼容投影/legacy adapter。
- 编辑/undo 映射所有注册 cursor；休眠分窗的 caret 也映射或按 revision 惰性校验。
- side/goal/prefix 归投影；`display-line`/页/像素这类依赖排版的移动明确走
  `view-services`，不假装是纯模型单位。
- damage/坐标：文本 view 的 damage 带 space/clip；旧/新文字矩形、软换行边界、
  块内路径都过 golden；replay 幂等。
- 视觉连续性：blink（若启用）与 transition/replay 的相位关系；active/inactive/
  preview 的可见性按 §3.4；失焦暂停。
- 布局突变：resize/theme/font/DPI 时 caret/selection/IME 的 damage 重算；不能把
  旧坐标写进新布局。
- **硬规则**：FM1.3 之后，新代码不得再直接写 `view-state-caret` / `edit:point`；
  静态审计（类似 `check-cursor-writes`）只降不升，旧路径标 `FM1-LEGACY`。
- 验收：现有 caret/移动/重画探针全绿；`check-caret-point`、
  `check-caret-cell-involution`、`check-caret-escape`、`check-caret-spelling`、
  `check-cursor-writes`、`check-caret-records`；golden screenshot/record；活窗检查
  按 AGENTS 的要求（冷启动 + 真实按键 + 截图）。

### FM1.6 统一性探针与棘轮

- `check-focus-unification`：容器 × 投影 × modal/nested × 分窗 × OS focus 矩阵，
  断言 C1–C31；“新增一个假 picker 不改焦点代码”作为验收用例。
- `check-focus-transition`：每次 binding 切换断言 damage 完整、一个 active 视觉
  光标、IME 位置更新、port focus == event target、旧/新矩形可重画、generation 丢弃
  过期回调。
- `check-focus-protocol`：deftype/check-type、`with-focus-transition` 非局部退出
  回滚、`commit`/`abort` 幂等、conditions/restarts、geometry/damage 分离、每键不
  构造 transition/plan、`print-object`/相等语义、包导出面。
- 视觉 QA：golden screenshot/record（亮/暗、DPI、宽度）、随机事件 fuzz、压力
  （连续开合、resize 中 isearch、问题超时、1000+ 候选）；延迟预算按 §3.7。
- 可访问性/HiDPI/RTL：对比度、focus ring、光标厚度/命中区域、CJK 行高；至少
  记录现状，不新增门禁。
- 静态检查：`port-keyboard-input-focus` 的直接写点只允许在 binding 实现；
  命令路径不得用 `current-window`/`present-window` 二次推导；不得绕过
  `focus-transition` 直接 `redisplay-frame-pane :force-p t`。
- 把 `dev/focus-writes.json` 的基线按实际收敛情况更新（只降不升）。

## 5. 约束与不做

- **不要**进程级单例 cursor/全局 `*cursor*` 位置变量；全局的是 binding。
- **不要**把 M-x、问题表、候选表硬塞进 `eikonal.document` 的节点树；用 navigable
  协议适配。文本 units（词/段/显示行）和排版单位属于容器/投影，不进通用 cursor。
- **不要**一次性重写 caret 模型；FM1.5 之前文本文档的现有不变量保持。
- **不要**新增门禁；探针按 [../no-gates.md](../no-gates.md) 的口径按需跑。
- **不要**把 hover/IME/鼠标/滚动并进 cursor；IME 属于 binding 生命周期，其余是
  投影/输入细节。
- **不要**用“整帧重放”换 binding 切换；不要绕过 `focus-transition` 直接重画。
- **不要**裸写 `port-keyboard-input-focus`，也不要第二套事件路由；模态循环必须
  走同一路由并 drain/cancel。
- **不要**在 transition 里重入 transition，或让异步回调绕过 generation 写 cursor。
- **不要**混用 device/pane/content/layout 坐标，或把裸矩形当 damage；damage 的
  geometry 必须带 space/clip，damage 本身带 revision。
- **不要**让 picker 只做“index 加减”就上线；虚拟化/placement/scroll anchoring/
  CJK/RTL/查询 IME 是 widget 合同的一部分。
- **不要**只做状态探针就宣称 GUI 完成；至少要有 golden screenshot/record 或真实
  活窗证据。
- **不要**造通用布局引擎；统一 cursor 语义和 projection 协议，不统一文本/picker
  的投影实现。
- **不要**把 live binding/cursor 别名放进 `focus-transition` 的 from/to；存快照。
- **不要**每键构造 `focus-transition`/`focus-plan`；热路径只产生 `cursor-delta`。
- **不要**绕过 `with-focus-transition` 直接 `begin`/`commit`/`abort`；两个状态转换
  必须幂等。
- **不要**值/身份混用：location/geometry/damage/focus-plan/marker 是不可变值；
  cursor/binding/view/transition 有身份；`print-object`/相等/`:copier nil` 写死。
- **不要**把 geometry 当 damage，或把 damage 当投影结果；`view-cursor-geometry` 与
  `damage-between` 分开。
- **不要**静默丢弃 stale-generation 或把非法 transition 状态当成功；用条件/restart。
- **不要**继续往 `eikonal.base` 加协议；新协议进 `eikonal.focus`，导出面窄。
- 不改用户可见行为，除非该切片明确在修 bug（FM1.2/FM1.3）。
- GUI 可见改动按 `AGENTS.md` 的「修复环路：先复现，再宣称」与「提交与验收」做
  冷启动活窗 + 真实按键 + 截图；离屏探针绿不等于用户可见完成。

## 6. 风险与已知边界

- **OS 焦点**：失焦/恢复、WM 切换、多 frame 是新的状态源；处理错会出现“窗口在
  后台还在吃键”或“回来光标没了”。
- **重入/嵌套循环**：`read-gesture`/`accept` 里再触发 focus change 最容易产生半开
  状态；C19 的串行/原子必须先落。
- **damage 算错**：残影、闪烁、擦不干净，是最容易出现的 GUI 回归；旧/新矩形、
  遮挡、clip、dirty 合并都要有探针。
- **坐标空间**：pane/layout/content/device 混用会重演 GB1 的 12px/inset 偏移；
  damage 的 space 标签不是装饰。
- **blink/视觉连续性**：如果启用闪烁，transition/replay/失焦都可能重置相位；
  如果静态，也要在合同里写“无闪烁”。
- **record role 冲突**：inactive/preview 光标会撞 `caret.md` 的 I10；FM1.0 必须先
  扩口径，否则 `check-caret-records` 会被绕过或误报。
- **投影缓存**：layout revision / style epoch / font epoch 任一不一致都会画旧几何；
  缓存 key 必须写进合同。
- **异步 generation**：问题答案、M-x provider、补全/isearch 结果在 binding 关闭后
  才到；不带 generation 就会写进新 binding。
- **布局突变**：resize/close/split/theme/font/DPI 时 active pane 或 modal anchor
  消失；没有回退规则会留下“焦点在空窗格”或“modal 悬空”。
- **IME 状态泄漏**：binding 切换不 flush preedit，会出现候选窗停在旧位置、组合
  文本进错 buffer；这条按 C15 单独验。
- **线程映射**：worker 编辑映射所有 cursor 时若直接碰 frame 状态，会引入竞争；
  C16 的队列边界必须先落。
- **picker 投影被低估**：虚拟化、可变行高、placement/flip、CJK/RTL、内部滚动、
  z-order 是实际工作量；不要以为“列表 cursor”只是 index 加减。
- **性能**：每次编辑映射所有 cursor 可能变贵（10MB 文档、多分窗）；FM1.1 先测，
  必要时改成 revision 惰性校验 + 活动 cursor 即时映射。
- **旧协议**：`edit:point`、`current-cursor`、`current-buffer` 有包/命令在用；
  FM1.5 用兼容投影过渡，不一次性删，但 FM1.3 后不得新增直写。
- **CLIM 输入循环**：`accept`/`read-gesture` 的模态语义不能简单去掉；第一版允许
  保留，但必须满足 §3.5 的路由/重入/drain 合同。
- **双系统期**：FM1.2/FM1.3 上线后文本仍用旧 caret/point，必须用硬规则 + 静态
  审计限制新代码走旧路，否则“临时”会永久化。
- **live alias**：`focus-transition` 的 from/to 若存 live binding/cursor，提交后
  会被后续修改；必须快照。
- **值/身份**：`defstruct` 与 `defclass` 混用、`defstruct` 热重定义/加槽、缺少
  `print-object`/相等语义，会让调试和热加载都变脆；值类型要稳定，演化中的类型用
  class。
- **效果回滚**：IME/overlay 是副作用，apply 到一半失败若没有 journal/undo，会留下
  半开状态；C27 必须先落。
- **包/加载顺序**：新协议塞进 `eikonal.base` 或 protocol 晚于实现加载，会扩大现有
  `declaim ftype` 散落问题；C31 必须先落。
- **热路径分配**：每键构造 transition/plan（以及不必要的 damage 集合分配）会拖慢
  key→caret；FM1.1 必须用计数/基准证明没有。
- **条件误用**：把 stale-generation 当普通错误、或 commit/abort 重复调用静默成功，
  会让状态机半开；条件/restart 要按 C28 验。
- **宏的非局部退出**：`with-focus-transition` 内 `error`/`throw`/`return-from` 必须
  abort/undo；没有 `unwind-protect` 就会漏。
- **现有文档**：`focus-state-machine.md` 只覆盖输入/可见性，不要把它扩成光标模型；
  `caret.md` 仍是 document caret 的 owner。

## 7. 验证

- 每片：`make test`（或 `make test-fast`）＋该片探针；GUI 改动加 `make smoke`。
- 统一性判据：新增 picker 只加 navigable 适配 + projection，不改 focus/Esc/
  current-*，也不新写重画/IME 路径。
- 运行时判据：
  - OS 焦点：失焦/恢复不丢 binding、不吃后台键、IME 不残留；多 frame 只有 active
    收键。
  - 转移：串行/原子/不可重入；中途出错回滚；过期异步回调不写 cursor。
  - damage：旧/新矩形完整，遮挡/clip 正确，replay 幂等；一次只有一个 active 视觉
    光标。
  - 坐标：device/pane/content/layout 转换过 golden；命中与绘制互逆。
  - 布局突变：close active pane、resize、split/unsplit、theme/font/DPI 下焦点有
    确定回退；modal anchor 消失时按规则关闭/reparent。
  - blink/视觉连续性：如果启用，相位不被 transition/replay 重置；失焦暂停。
- 视觉 QA：golden screenshot/record（亮/暗、DPI、宽度）、随机事件 fuzz、压力
  （连续开合、resize 中 isearch、问题超时、1000+ 候选）；延迟预算按 §3.7。
- 性能：按键路径不明显回退；10MB + 4 分窗的映射/切换基线在 FM1.1 记录，后续片
  不得明显恶化；picker 打开/过滤/滚动有基线。
- Lisp 判据：
  - 协议类型/相等/print：`deftype` + `check-type` 覆盖 revision/generation/space/
    role/unit；location/damage/plan 不可变；cursor/binding/view 身份明确。
  - 事务：`with-focus-transition` 在 `error`/`throw`/`return-from` 下都 abort/undo；
    `commit`/`abort` 幂等；非法状态报 `invalid-focus-state`。
  - 条件/restart：stale-generation、cursor-detached、projection-error、boundary
    都有条件和 restart；不静默吞。
  - 热路径：每键不构造 transition/plan；用计数断言或微基准。
  - 性质测试：随机 navigable/编辑序列，固定 seed，验证 forward/backward 互逆、
    location 映射、damage 幂等、事务回滚。
  - 包/API：`eikonal.focus` 导出面窄；protocol 先于实现加载；`eikonal.api` 只
    re-export 稳定符号。
- 回归：分窗点击、问题框三条路径、M-x、isearch、补全、公式进入/退出、撤销/重做
  后的光标位置。
- 记录：每片在本文 §8 写改了哪些文件、跑过哪些命令、数字、遗留；不把探针数字
  抄进 status/README 当门禁。

## 8. 结果

### FM1.0（2026-12-12，完成）

**产出**：新建 [../focus-model.md](../focus-model.md)（约 600 行），包含：

- L0–L4 分层（navigable/cursor/binding/projection/records）、nested vs modal 两种
  栈、值 vs 身份表、`eikonal.focus` 协议草案（`deftype`、`location`/`geometry-rect`/
  `damage-rect`/`focus-plan`/`marker`/`binding-snapshot`、`cursor`/`binding`/`view`/
  `focus-transition` class、L0/L1/L3 generic）；
- `with-focus-transition` + `focus-plan`/journal/两阶段副作用、`commit`/`abort`
  幂等、`focus-error` 层级与 restart、非局部退出回滚；
- C1–C31 表（每条有落点切片 + 验收组）；
- GUI 运行时合同 §5.0–§5.10：OS/frame 焦点、串行/原子/不可重入转移、damage 代数
  与坐标空间、可见焦点语法/record role、事件路由与指针优先级、IME 生命周期、
  线程/性能预算、异步会话与布局突变、覆盖层/sheet、picker widget、可观测 schema
  与视觉 QA；
- 覆盖矩阵（13 个交互面 × 容器/指针/切片）+ “什么不是 cursor” + 现状→目标对照；
- 包与加载顺序（`eikonal.focus` protocol → types → transaction → projection）、
  窄导出面草案；
- 待定决策与 §11.1 已定结论（location 是值、cursor 归属、side 属 view、
  blink 不启用、失焦暂停输入、binding 快照边界、FM1.2 先做问题框）；
- FM1.0–FM1.6 切片表与 FM1-LEGACY 硬规则。

**职责调整（链接，不复制内容）**：

- `documentation/caret.md`：状态头改为 2026-12-12；说明本文仍拥有 document caret
  cell/移动总函数，通用模型归 focus-model；I10 扩成“active `:caret` 恰好一条 +
  `:caret-inactive`/`:preview-caret` 按 view 计数 + 模态隐藏底层 caret”；§8 加链接。
- `documentation/interaction-state.md`：状态头改为 2026-12-12；明确本文拥有
  Esc/owner/临时窗口，通用指针/事务/OS 焦点归 focus-model；新增 §2.2
  「frame 焦点与 OS 失焦」入口（`frame-focus-state`、`handle-frame-focus`），
  FM1.3 落地。
- `documentation/focus-state-machine.md`：状态头改为 audit/2026-12-12；表里新增
  `frame-focus-state` 状态源；新增 §1.1 OS/frame 焦点输入（只改状态源，不改现有
  `FOCUS-FRAME-ON`/三个 setter 的写点）。
- `documentation/model-and-interaction.md`：词汇表补 navigable / cursor / binding /
  projection / view-services / focus-transition / focus-plan / damage / generation；
  “要改”表加一行；文档头加 focus-model 链接。
- `documentation/README.md`：工作台地基表加 focus-model 行；“我该读哪篇”加
  “焦点模型/指针/投影”一行；当前任务段改成 FM1.0 完成、FM1.1 未开工。

**验证**：

- `make test`：`核心检查合计 = 383，失败 = 0` / `TEST-OK`（改动前基线，文档改动
  不触及代码）。
- 链接人工核对：新文档与四篇现有文档的相对路径互相可达，`documentation/README.md`
  与 `tasks/README.md` 均有入口。
- 未跑 `make smoke`：FM1.0 不改 UI/代码，没有窗口可见变化。

**遗留**：FM1.1 已完成；FM1.2 起（列表 cursor + 问题框 + picker）未开工。§11 的
待定项已在 §11.1 收口；FM1.1 实测没有推翻 location 值语义、side 归 view、
blink 不启用这几条。

### FM1.1（2026-12-12，完成）

**产出**：新系统 `eikonal.focus`（`code/focus/eikonal.focus.asd`，纯 CL，不依赖
CLIM/base），加载顺序 `packages -> protocol -> types -> transaction -> projection`。

- `protocol.lisp`：`deftype revision/generation/space/role/unit/reason`、
  `focus-error` 层级（stale-generation / cursor-detached / navigable-boundary /
  projection-error / invalid-focus-state）、L0/L1/L3/L2 generic、`check-*` 包装。
- `types.lisp`：值类型 `location`/`rect`/`geometry-rect`/`damage-rect`/
  `focus-plan`/`marker`/`cursor-delta`/`binding-snapshot`（全部 `:copier nil`）、
  有身份的 `cursor`/`text-cursor`/`list-cursor`/`form-cursor`/`binding`/`view`/
  `focus-transition`；`print-object`、`location=`/`geometry=`/`damage=`；
  `move-operation`/`select-operation`；cursor 默认方法（破坏性 `cursor-move` 与
  纯 `cursor-moved` 分开，边界 NIL，preview 事务）。
- `transaction.lisp`：离屏 `focus-frame`（binding 栈、generation、队列、
  port/damage/IME/overlay/scroll 日志、cursor registry）；`focus-plan` + journal；
  `apply-focus-plan` 固定 7 步顺序；`commit`/`abort` 幂等（第二次报
  `invalid-focus-state`）；`with-focus-transition` 用 `unwind-protect` 对
  error/throw/return-from 全部 abort/undo；`activate-binding` 存快照不存 live
  alias；modal `:push`/`:pop`/`:replace`/`:clear`；转移中再次请求默认排队；
  `generation-current-p`/`ensure-current-generation` + stale restarts；
  `handle-frame-focus`（active/inactive/hidden）只改状态不搬 binding。
- `projection.lisp`：`damage-between`（旧/新几何对称差 + extra，geometry 不变
  不重复产生）、`damage-union`/`damage-contains-p`/`damage-cover`、
  `make-cursor-delta-between`（每键 old/new location + damage，不构造
  transition/plan）、view 协议默认（未实现就报 `projection-error` + restart）。
- `tests.lisp`：假 list/tree navigable + 假 list/tree view + 会失败的 frame；
  19 个 test 覆盖类型、值语义/打印、破坏/纯移动、几何↔命中↔矩形互逆、
  damage/并集/包围盒、cursor-delta 热路径、transition apply/commit、
  非局部退出回滚、apply 中途出错返滚、commit/abort 非法状态、modal 栈、
  frame 焦点/stale generation、条件/restart、队列、身份/打印。

**集成/探针**：

- `eikonal.focus/tests` 加进 `eikonal.test`（`make test`）与 `dev/test-fast.lisp`；
  `make test` 输出 `Running test suite FOCUS`，`make test-fast` 2222 ms。
- `dev/probes/check-focus-protocol.lisp`：23 项 0 失败；含组件顺序、导出面
  基线（`dev/focus-exports.txt`，192 个，只降不升）、1000 次每键移动不构造
  transition/plan。
- `dev/probes/check-focus-bench.lisp`（本机实测，记录不是门禁）：
  - 10MB 文档 + 4 分窗，每键 key→caret+delta：p50 **0.86µs**、p95 **0.93µs**；
  - 编辑映射 4 个 cursor + 投影 4 个 view：p50 **0.47µs**、p95 **0.53µs**；
  - 1000 行 picker 打开/关闭：p50 **1.56µs**、p95 **4.31µs**；
    过滤：p50 **160.65µs**、p95 **169.68µs**；内滚动一步：p50 **0.78µs**、
    p95 **3.05µs**；
  - 每键不构造 `focus-transition`/`focus-plan`：通过（计数不变）；
  - 单次 max 4201µs 的一次性离群是 GC/首次分配，不是每键路径。
- `make test`：`核心检查合计 = 383，失败 = 0` / `TEST-OK`（focus 套件
  199/0 另行打印）；`make test-fast`：`TEST-FAST-OK`；
  `make systems` / `make index` 重生成（`systems.md` 新增 `eikonal.focus` 行）。

### FM1.2 纯层（2026-12-12，完成）

**产出**：`code/focus/picker.lisp`（仍纯 CL，不依赖 CLIM）：

- `list-row` / `list-navigable`：行（label/kind/id/source-index/disabled）、
  revision、`wrap-p`；`navigable-next/prev` 到头 NIL 或环绕；`list-row-at`。
- `list-cursor`：`cursor-activate` 返回 action（kind/label/id/source-index）；
  `list-cursor-activate-at` 做数字直选，禁用/越界给 NIL。
- `picker-model`（view 子类）：query 过滤成**派生** navigable、按 `:ID` 保住
  cursor 行、空结果显式 detached（position NIL）；前缀高度缓存（行高常数或函数）、
  二分找可见行、`picker-visible-row-indices` 只排视口行；`picker-row-rect` /
  `picker-row-at-y` 互逆；`picker-ensure-visible` / `picker-scroll-by`（夹紧）/
  `picker-ensure-cursor-visible`；`picker-placement` 下方/上方 flip + x 夹紧 +
  空间不足缩高；`picker-type-ahead` / backspace / reset。
- `char-display-width` / `string-display-width` / `truncate-row-label`：CJK/全角
  算 2、组合字符/零宽算 0、超宽补省略号；bidi 留给绘制后端。
- `async-session`：`:idle/:pending/:done/:cancelled/:timed-out` + generation +
  deadline；`async-session-accept-result` 对过期 generation/超时/取消返回
  `:stale` / `:timed-out`，不写结果；settle 后不再改写。

**验证**：

- `eikonal.focus/tests` 292/0（新增 9 个 test：list 边界/环绕/激活/数字、picker
  过滤/虚拟化/空结果、可变行高、placement/flip、滚动锚点、type-ahead、
  CJK 截断、async 生命周期）。
- `check-focus-protocol` 23/0（导出面基线更新为 259 个）。
- `check-focus-bench`：1000 行 picker 打开/关闭 p50 **245.68µs**、p95
  **252.27µs**；过滤 p50 **174.76µs**、p95 **180.83µs**；内滚动一步 p50
  **1.19µs**、p95 **3.15µs**；10MB+4 分窗每键 p95 **0.98µs**。
- `make test` / `make test-fast` 全绿（focus 套件 292/0）。

### FM1.2 GUI：单选 + 多选问题框（2026-12-12，完成；整片未完成）

**改动**：

- 新增 `code/gui/clim-esa/question-focus.lisp`：`question-focus-frame`
  （`eikonal.focus:focus-frame` 子类，持 port/cursor/event-target/restore-target）；
  唯一 port-focus 写点是 `%frame-port-focus-apply` 的 override；打开用
  `activate-binding :reason :modal-push`，关闭用 `(to nil)` 的 `deactivate-binding`，
  `question-focus-activate` 重复确认不 push 第二层。
- `eikonal` frame 加 `question-focus` 槽；`eikonal.editor.asd` 依赖
  `eikonal.focus` 并在 `questions-ask` 前加载 `question-focus`。
- `questions-ask.lisp` 的 `question-overlay-state` 去掉 `index`/`previous-focus`，
  改成 `cursor` + `picker` + `multi-select-p`：行来自 `list-row`/`list-navigable`
  （wrap），↑/↓ 走 `cursor-move`、单选数字走 `list-cursor-activate-at`、
  Enter/Esc 按 cursor 当前行分派；多选推荐项预勾（cursor marks），Space/数字
  切勾选，Enter 按行序确认；绘制用 `picker-row-offset`，
  多选行带 `☑/☐`，标签用 `truncate-row-label`；关闭走 binding 事务，port focus
  由事务恢复。
- `%open-question-pane`：有选项（单选/多选）都走 overlay；只有无选项的自由文本
  仍走 ask-pane。
- `document-surface-hit-test.lisp` 的 `focus-choice-input`：有打开的提问时先
  `question-focus-activate`（确认 binding），没有才回退迷你缓冲；不再默认抢
  minibuffer。

**验证**：

- `dev/probes/check-question-focus.lisp` **44/0**：打开后 binding 是 `:question`、
  cursor 身份、port focus == 转录像格、只一层 binding、picker 3 行、cursor 移动、
  重复激活不 push、关闭后 body 槽 NIL、port focus 恢复；整条单选 overlay 路径
  （open → move → cancel）；多选（5 行 = 3 选项+确认+取消、推荐项预勾、勾选 A、
  Enter 确认答案按行序、binding 关闭）；移动走 `document-surface-repaint-rect`，
  paint-trace 里是 `:partial/:repaint-rect`；点卡片第二行直接选中 B
  （`%question-overlay-click`，点卡片外吞掉，不漏给正文）。
- 既有探针无回归：`check-question-choice` 3/0、`check-question-ask` 2/0、
  `check-ask-pane` 11/0；`make smoke` 22/0；`make test` 全绿（focus 292/0）。
- 冷启动活窗/真实按键/截图**未做**（离屏 frame + 直接调用）；按 AGENTS，这不等于
  L3 GUI 验收。

### FM1.3 第一片：分窗点击换焦点（2026-12-12，完成）

**改动**：

- `document-surface-hit-test.lisp` 新增 `focus-editor-pane`：点击编辑器分窗时把该
  pane 提升为 `frame-main-surface-pane`，同步 `frame-main-surface-session`，旧主
  窗格退回 `frame-main-surface-extra-panes`；`editor-window` /
  `main-surface-current-pane` / `document-surface-focus-pane` 因此同源。只重画旧/新
  两块；`%focus-target-sync-editor-point` 让 buffer point 跟活动窗格 cursor。
- `focus-editor-pane` 里写 `port-keyboard-input-focus` 是**过渡写点**：编辑区尚未成为
  `eikonal.focus` 的 binding（FM1.3 后续），这里是“点哪块编辑器，键去哪块”的唯一入口。
- `windows-ops.lisp` 新增 `other-window-in-frame`；`windows-commands.lisp` 新增
  `com-other-window`/`other-window` 并绑定 `C-x o`。切窗与点击走同一个 helper。
- 关闭 active pane：`delete-window-in-frame` / `delete-other-surface-windows`
  提升剩下的窗格后调用 `focus-editor-pane`，焦点/port focus/point 不留在关掉的
  pane 上。
- `caret-shown-p` 因此只点亮活动窗格；非活动窗格暂时**不画**光标（不是空心）。

**验证**：

- 新探针 `dev/probes/check-split-pane-focus.lisp` **23/0**（离屏 frame）：
  分窗 → 点额外窗格 → `editor-window`/`main-surface-current-pane`/
  `document-surface-focus-pane` 都换过去、只有它 `caret-shown-p`、旧主窗格不画、
  port focus 跟着走；再点旧窗格全翻回；`C-x o` 在两块间来回切；关闭 active
  pane 后剩下的那块被提升并接管焦点/port focus/活动光标。
- `make test` 全绿（focus 292/0），`make smoke` 22/0。
- 冷启动活窗 + 真实鼠标点击 + 截图**未做**；离屏直接调 `document-surface-click`
  不等于 L3 验收。

**未做**：

- OS/frame 焦点（`window-manager-focus-event`/activate/deactivate、多 frame 只有
  OS-active 收键）、失焦暂停 IME/blink。
- 非活动窗格画 `:caret-inactive`（当前干脆不画，FM1.3 允许）；resize / theme /
  font / DPI 的焦点回退；休眠窗格 cursor 的编辑映射（revision 惰性校验）。
- 分窗切换的局部 damage 预算（当前只 redisplay 旧/新两 pane，整 pane 重画）与
  `check-focus-transition` 分窗组。

### FM1.6 前置：port-focus 写点清单/棘轮（2026-12-12）

- 新探针 `dev/probes/check-focus-port-writes.py`：扫全仓
  `(setf (port-keyboard-input-focus ...))`，按 file/category 归类；基线
  `dev/focus-port-writes.json`（total **14**）：
  - binding 8（`question-focus.lisp` 3 + `smex.lisp` 3 + `gui-layout.lisp` 2，
    即 ASK-PANE binding）；
  - os-focus-restore 2（`gui-events.lisp`：focus-gained 还原 + lost 端点）；
  - legacy-ask-pane 0（ASK-PANE 已并入 binding）；
  - legacy-mx 0（原 smex 两处已并进 binding）；
  - legacy-or-transitional 2（`document-surface-hit-test.lisp`：一个迷你缓冲旧路径，
    一个编辑区换 pane 的过渡写点）。
- `make focus-port-writes` 列清单，`make focus-port-writes-check` 只降不升。
- 另加 `check-focus-rederive.py`：扫 `current-window`/`present-window` 二次推导，
  total **16**（esa-command 8、fallback 2、completion 4、framework 1、
  legacy-command 1；isearch 已改为只从焦点派生）；`make focus-rederive-check` 只降不升。
- `editor {op:"state"}` 的 `:focus` 已多报 `:frame-focus`、`:binding`、`:binding-stack`
  与 `:last-transition`（status/generation/reason），顶层 `:cursors` 报每个窗格
  的 position/revision/active-p/rect/space，`:overlays :stack` 报覆盖层 kind/pane/modal，
  C17 的可观测 schema 有了第一块；
  `check-question-focus` 验问题框打开时 stack 恰好一层，`check-os-focus` 验
  `:frame-focus :active`。
- 这不是 FM1.6 的全部（还没有 `check-focus-unification` / 真实 GUI 矩阵），但
  先把“port focus 只能由 binding 写”的静态事实钉住，后续切片只允许减少。

### FM1.3 第二片：OS/frame 焦点（focus-gained/lost，2026-12-12）

**改动**：

- `eikonal` frame 加 `os-focus-state` 槽（`:active/:inactive/:hidden`）；
  `gui-events.lisp` 实现 `eikonal.focus:frame-focus-state` 与
  `handle-frame-focus` 方法，`frame-accepts-key-p` 因此对真 frame 生效。
- `top-level-sheet-pane` 的 `window-manager-focus-event` `:after` 方法：OS 焦点
  回来时标 `:active`，把 port focus 从 top-level sheet 还给 `FOCUS-TARGET` 的
  caret pane（否则 alt-tab 回来键没人接）。
- 跨仓：`eikonal.clim` 新增 `window-manager-focus-lost-event`，SDL2 的
  `:focus-lost` 不再只是记日志，而是发出该事件（CLIM 提交 `6942deb`）；
  eikonal 的 `:after` 处理器标 `:inactive`。CLIM 侧仍负责在失焦时丢掉 IME
  preedit。pin 已更新（eikonal.clim `6942deb`，`dev/deps.sexp` 9fbb40e7）。
- port-focus 棘轮新增 `os-focus-restore` 类别（baseline 10 → **11**）。

**验证**：

- 新探针 `dev/probes/check-os-focus.lisp` **16/0**（离屏 frame）：top-level sheet
  类型、inactive 时 `frame-focus-state`/`frame-accepts-key-p`、focus-gained 后
  `:active` 且 port focus == activity pane、focus-lost 后 `:inactive` 且不收键、
  再获得后恢复、`:hidden` 状态可读且不收键；最小化事件标 `:hidden`。
- `make test` 全绿，`make smoke` 22/0。

**未做**：

- minimize 已接：`window-manager-iconify-event` 标 `:hidden`；**restore 未稳定接**
  （deiconify 事件的 `:after` 实测没有把状态写成 :inactive，暂依赖 WM 的
  focus-gained 恢复），blink 当前不启用，失焦暂停只是状态。
- 多 frame 键盘路由仍按 `*application-frame*`；真正的“只有 OS-active frame 收键”
  还需要按 port/frame 映射。
- CLIM 侧 focus-lost 只做了 SDL2 后端；别的后端/headless 没有。

### FM1.4 第一片：M-x 选中项走 list cursor（2026-12-12）

**改动**：

- `smex-session` 去掉裸 `selected` 槽，改成 `cursor`（`eikonal.focus:list-cursor`）
  + `navigable`（派生 `list-navigable`，行 label = 候选名）；`smex-session-selected`
  与 `(setf ...)` 变成派生访问器，14 个调用点语义不变。
- `smex-session-rebuild` 在候选变化时重建 navigable/cursor，并按候选名保住旧选中项；
  `(setf smex-session-candidates)` 也同步重建，探针/旧代码直接写候选不会留下长度
  不匹配的 cursor。
- `eikonal.smex` 依赖 `eikonal.focus`（纯层，无环）；`make systems`/`make index`
  已重生成。

**验证**：

- 新探针 `dev/probes/check-smex-focus.lisp` **11/0**：reset 后 -1、写候选后默认 0、
  cursor/navigable 同步、setf selected、`cursor-move` 上下 wrap、重建按名字保
  beta/gamma、reset 回空。
- 既有 M-x 探针无回归：`check-smex-core` 33/0、`check-smex-provider` 26/0、
  `check-smex-latency` 12/0（16 字符仍只重画 1 次）。
- `make test` 全绿，`make smoke` 22/0。

**未做**：

- M-x 仍是私有 `read-gesture` 循环 + 迷你缓冲 port focus（legacy-mx 2 处），没有
  `:mx` modal binding、没有 drain/cancel 合同；查询字符串仍是独立 `chars` 数组，
  不是 binding 的 async session。
- 补全、isearch 仍是各自状态/循环。

### FM1.6 第一片：纯层统一性矩阵（2026-12-12）

- 新探针 `dev/probes/check-completion-pane-focus.lisp` **10/0**：真实补全浮层
  （picker）里 `list-cursor` 驱动 index，overlay 栈 `:completion`、非模态
  port focus 不抢、C-n/C-p wrap 与关闭。
- 新探针 `dev/probes/check-focus-golden.lisp` **5/0**：同一问题框打开两次，正文/
  浮层区逐像素一致（diff 0）；取消后回到打开前（diff 0）；移动选中行 diff
  19473；打开 diff 15511。比较排除底部 16px 状态条（时钟/位置）。
- 新探针 `dev/probes/check-focus-latency.lisp` **8/0**：真实离屏 frame 上记录
  分窗点击 p95 **14.7ms**、问题框打开 **23.5ms**、关闭 **6.2ms**、移行（局部重画）
  **6.1ms**、M-x binding 打开 **1.8ms**、关闭 **0.006ms**（预算 200ms）。
- 新探针 `dev/probes/check-picker-i18n.lisp` **4/0**：CJK/RTL 行标签在
  list-navigable/list-cursor 里保留、移动/环绕后标签身份不变（不验字体/RTL 排版）。
- 新探针 `dev/probes/check-focus-fuzz.lisp` **6/0**：固定 seed 20261212，200 步随机
  modal push/pop/replace/排队/abort/cursor move；每步断言 C3/C4/C19/C20/C26/C27
  的基本不变量（栈只含注册 cursor、in-flight 清空、generation 单调、transition
  终态、damage 合法），收尾栈空。
- 新探针 `dev/probes/check-focus-transition.lisp` **16/0**：真实离屏 frame 上串起
  分窗点击/关闭 active pane/问题框/M-x，断言 binding、overlay 栈、唯一 active caret、
  port focus 与关闭恢复。
- 新探针 `dev/probes/check-focus-unification.lisp` **33/0**：只声明
  `list-row` → `list-navigable` → `list-cursor` → `picker-model`，全部走
  `eikonal.focus` 通用 API；断言 C1/C2/C3/C4/C6/C7/C8/C11/C12/C13/C15/C18/
  C19/C20/C21/C22/C26/C27/C28/C29/C30 的抽样。
- 顺带修了一个真实语义 bug：`(to nil)` 的 `:modal-pop` 在栈深 >1 时原来是
  `:clear`（把整个 binding 栈清空）；现在只 POP 一层。问题框叠在编辑器上时，
  关问题框回到编辑器，不再回到无焦点。FM1.1 单测仍 292/0。
- 还未做的：真实文本/picker/窗口容器矩阵、多 frame OS 路由、golden/fuzz；
  探针只覆盖纯层。

### FM1.4 第二片：M-x 的 :mx modal binding（2026-12-12）

**改动**：

- `smex.lisp` 新增 `smex-focus-frame`（`eikonal.focus:focus-frame` 子类）与
  `smex-focus-open/close/activate`：M-x 读键循环前 `activate-binding :kind :mx`
  （cursor = session 的 list cursor，event-target = 迷你缓冲），循环退出时
  `(to nil)` 关闭并恢复打开前 port focus。
- `smex-session-rebuild` 复用同一个 cursor 身份（只更新 location），binding 不会
  指向被过滤重建掉的旧 cursor。
- 点浮层/循环内 pointer press 改走 `smex-focus-activate`，删掉两处手写
  `port-keyboard-input-focus`（smex 的 port 写点从 legacy-mx 变成 binding）。
- port-focus 棘轮：total 10 → **12** → **14**（补上 isearch binding 2）、分类 binding 3 → **8**、
  legacy-mx 2 → 0；`dev/probes` 的模拟 setf 不再计入产品写点。

**验证**：

- 新探针 `dev/probes/check-mx-focus.lisp` **11/0**：binding kind `:mx`、cursor 身份、
  port focus == 迷你缓冲、单层、cursor 移动改 smex 选中、重复点不 push、关闭恢复。
- 既有 M-x：`check-smex-core` 33/0、`check-smex-provider` 26/0、`check-smex-focus`
  11/0、`check-smex-latency` 12/0；`make test` 全绿、`make smoke` 22/0。

**未做**：

- 查询字符串/候选仍是 smex 自己的数组与重建，没有收进 binding 的 async session；
  `read-gesture` 循环仍是私有的（虽然现在 port focus 由 binding 管）。
- 补全、isearch 仍是各自状态/循环。

### FM1.3 第三片：多 frame 焦点路由（2026-12-12）

- `gui-events.lisp` 维护 `*eikonal-frames*`（adopt-frame 时登记）；top-level sheet
  收到 focus-gained 时，把 registry 里其它仍 enabled 的 eikonal frame 标 `:inactive`。
- 新探针 `dev/probes/check-multi-frame-focus.lisp` **8/0**：两个离屏 editor frame
  都进 registry；A 获得焦点 → A `:active`、B `:inactive`；B 获得焦点 → 反过来。
  frame manager 不一定共享，所以用 registry 而不是 `frame-manager-frames`。
- registry 在 `make-editor-frame` 创建点也登记（实测第二个 frame 不保证触发
  adopt-frame），`frame-exit :after` 摘除；探针加了 frame-exit 清理断言。
- deiconify 已接：top-level sheet 收到 `window-manager-deiconify-event` 时若状态是
  `:hidden` 则回 `:inactive`（`enable-frame :after` 同语义）；真实 WM 多窗口验收
  仍未做。

### FM1.4 第三片：补全会话选中项走 list cursor（2026-12-12）

- `eikonal.base` 依赖 `eikonal.focus`；`completion-session` 去掉裸 `index`，改用
  `cursor`（`list-cursor`）+ 派生 `list-navigable`（行 label = item），
  `completion-session-index` / `(setf ...)` 是派生访问器，11 个调用点语义不变。
- `completion-session-rebuild` 在 items 变化时重建 navigable/cursor（空表 -1），
  `:wrap-p t` 与补全的 C-n/C-p 环绕一致；`make-completion-session` 保留
  `:items/:index` 旧 initargs。
- 新探针 `dev/probes/check-completion-focus.lisp` **16/0**：构造/setf/空表 -1/
  重建/上下 wrap。
- 既有补全相关探针无回归：`check-minibuffer-pane-accept`、`check-command-accept`、
  `check-dired-paths`、`check-dired-confirm`；`make test`/`make smoke` 全绿。
- 未做：isearch 仍私有匹配状态/循环；补全的 async token 仍是自己的字段，没有
  收进 binding 的 async session。

### FM1.4 第四片：I-search 走 :isearch binding + preview cursor（2026-12-12）

- `isearch.lisp` / `isearch-document.lisp` 新增 `isearch-focus-frame` 与
  `isearch-focus-open/close`；搜索期间 `:isearch` modal binding 拥有 port focus。
- 文档 surface 路径用 `text-cursor` 的 `begin/preview/commit/rollback` 表示
  “预览命中 → 接受/取消”；buffer 路径同样接入。RET commit，ESC rollback。
- 顺带修了真实 bug：`document-line-column-position` 在 base 包是未绑定的内部符号，
  isearch/query-replace 调用它会在运行时未定义；现在显式走
  `eikonal.buffer:document-line-column-position`。
- 新探针 `dev/probes/check-isearch-focus.lisp` **15/0**：合成 C-s "bet" RET（caret
  到 beta、binding 关闭、port 恢复）、C-s "zzz" ESC（caret 回 origin）。
- 未做：查询串仍是 local 变量，没有收进 binding 的 async session；read-gesture
  循环仍是私有的。

### FM1.5 第一片 / FM1.6 文本容器：caret 规范化（2026-12-12）

- `%session-note-caret` 现在先把内部调用点给的 `(line, column)` 折成 document 协议
  的规范位置再写 view-state；self-insert/undo 之前会把 `0:3` 这种“最后一个文字节点
  末尾”直接写进去，下一次 `DOCUMENT-POSITION-LINE-COLUMN` 报 “not a node boundary”。
- `document-position-line-column` 的 text-document 方法先
  `document-position-canonical` 再查行/列，显示层折过的末尾 caret 也能安全转换。
- 新探针 `dev/probes/check-text-pane-focus.lisp` **24/0**：真实文本窗格输入
  `"abc"`（caret 第 3 列）、`←←`（第 1 列）、`→`（第 2 列）；唯一 active cursor、
  无 binding、frame `:active`。
- 这不是 FM1.5 的完成：session 的 caret 仍然是 view-state 的 document position，
  不是 `eikonal.focus:text-cursor`；display/hit-test 还没改成光标派生。

### FM1.5 第二片：session 的 text-cursor 镜像（2026-12-12）

- `document-view-state` 加 `%focus-cursor`；`session-focus-cursor` 懒建一个
  `eikonal.focus:text-cursor`，location 的 navigable 是 session document。
- 读时同步：每次 `session-focus-cursor` 都把 location 对到当前 view-state caret
  的规范位置（GUI 仍有 `(setf (base:view-state-caret ...))` 直写路径）；
  `%session-note-caret` 也在写 caret 时主动同步。cursor 身份第一次问开始稳定。
- `check-text-pane-focus` 10/0 增两条：输入后/方向键后 cursor 位置与 caret 一致且
  身份不变。
- 仍未做：display/hit-test 仍读 view-state caret，不是 cursor 派生；cursor 还不
  拥有 preview/commit 事务（caret 仍是真相）。

### FM1.5 第三片：display caret 从 cursor 镜像读（2026-12-12）

- `document-surface-caret` 不再直接读 `view-state-caret`，而是读
  `session-focus-cursor` 的 location（cursor 读时与 view-state 对齐），再折末尾/
  规范位置。显示路径现在经过统一 cursor。
- 验证：`check-caret-point` 18/0、`check-text-pane-focus` 10/0、isearch/
  question/completion/split/os 探针、`make test`/`make smoke` 全绿。
- 仍未做：写入仍是 view-state caret（cursor 是镜像），cursor 还没有 preview/
  commit 事务；hit-test/命令层的 caret 写入还没全部改走 session cursor。

### FM1.5 第四片：cursor 成为 view-state caret 的真相（2026-12-12）

- `document-view-state` 的 `%caret` 改名 `%caret-cache`；`view-state-caret` 变成
  函数：cursor 存在时返回 cursor location，只有 cursor 创建前才读 cache。
- `(setf view-state-caret)` 同时更新 cache 与 cursor location（规范位置），
  于是 GUI 里所有 `(setf (base:view-state-caret ...))` 直写路径也不再绕过 cursor。
- `document-surface-caret` 读 cursor；`check-caret-point` 18/0、
  `check-text-pane-focus` 10/0、isearch/question/completion/split/os/transition
  探针与 `make test`/`make smoke` 全绿。
- 仍未做：cursor 还没有 preview/commit 事务（cancel/预览仍由调用方各自恢复），
  也还没有统一 cursor 的 hit-test API；FM1.5 的 display/hit-test 派生只完成前半。

### FM1.5 第五片：isearch 的预览事务落在 session cursor 上（2026-12-12）

- `isearch-document-surface` / `isearch-buffer` 不再另造 `text-cursor`，直接用
  `base:session-focus-cursor`；begin/preview/commit/rollback 都作用在同一个 cursor 上。
- 于是 isearch binding 的 cursor 身份 == 编辑器 session cursor 身份；
  `check-isearch-focus` 13/0 增断言（CURSOR-id 相同），接受/取消路径仍通过。
- 仍未做：cursor 的 preview/commit 事务还没有通用的 `session-preview-caret`
  入口；其它临时交互仍各自恢复。

### FM1.5 第六片：通用的 session caret preview 入口（2026-12-12）

- `eikonal.focus:cursor-transaction-active-p` 公开（导出面 259 → 260）。
- base 新增 `session-preview-caret` / `session-commit-caret` /
  `session-rollback-caret`：第一次 preview 在 session cursor 上开事务，后续
  preview 只挪位置；commit/rollback 幂等，rollback 把 caret 带回预览前。
- `check-text-pane-focus` 16/0 增 6 条：preview 到第 0 列、事务 active、
  rollback 回第 2 列、事务不 active、commit 留在第 0 列、commit 后不 active。
- 仍未做：其它临时交互（问题框、补全）还没有改用这个 API；hit-test 仍没有
  统一 cursor 入口。

### FM1.4 第五片：补全异步请求收进 async-session（2026-12-12）

- `completion-session` 去掉 `pending`/`token` 裸槽，改为
  `eikonal.focus:async-session`；`completion-session-pending` / `-token` 是派生
  访问器（pending = async pending，token = generation）。
- `completion-request` 用 `async-session-begin` 拿 generation；投递结果仍按 token
  对比，`completion-deliver` 用 `async-session-settle` 落定；出错/收会话 cancel。
- `check-completion-focus` 16/0 增 5 条：pending 有 async、派生 pending、token ==
  generation、settle 后 pending NIL、generation 不变。
- 仍未做：isearch 查询串仍是 local 变量。

### FM1.5 第七片：hit-test 的 cursor 入口（2026-12-12）

- `document-surface-cursor-at-pixel`：把像素 hit-test 的结果直接返回为
  `text-cursor`（navigable = session document、revision 当前），调用方不必自己拼
  document position。
- `check-caret-point` 18/0 增 2 条：hit-test 返回 text-cursor、navigable 是
  session document。
- 仍未做：`document-surface-click`/拖选还没改用这个入口；命令层仍各自
  `document-surface-set-caret`。

### FM1.5 第八片：点击路径走 hit-test cursor（2026-12-12）

- `document-surface-click` 的文本分支不再直接 `layout-gap-at-pixel`，改用
  `document-surface-cursor-at-pixel` 返回的 cursor/prefix，再把 cursor 的
  location.position 交给 `document-surface-apply-caret`。
- `document-surface-cursor-at-pixel` 同时返回 prefix（软换行停靠点那半）。
- `check-split-pane-focus` 24/0、`check-caret-point` 18/0、question/completion/
  transition/text 探针、`make test`/`make smoke` 全绿。
- 仍未做：拖选路径仍直接拿 gap；对象命中仍走 box 路径。

### FM1.4 第六片：isearch 查询串归 binding（2026-12-12）

- `isearch-focus-frame` 加 `query` 槽（`isearch-focus-query`）；打开时清空，
  document 路径每次字符/Backspace 更新都同步。
- `check-isearch-focus` 14/0 增“binding 里 query 是 "bet"”断言（输入后、RET 前）。
- 仍未做：搜索循环仍用局部 `query`/`last-match` 变量；query 只是 binding 的投影，
  没有 async session，也没有把 read-gesture 循环搬进 binding。

### FM1.5 第九片：拖选路径走 hit-test cursor（2026-12-12）

- 新增 `document-surface-position-and-prefix-at-pixel`：内部先构 text-cursor，再取
  location.position/prefix；`document-surface-drag-to` 的两处 gap 命中改用它。
- `check-text-pane-focus` 18/0 增两条：拖选后 caret 与 cursor location 一致、
  mark 存在。
- 仍未做：对象命中仍走 box 路径；问题框等临时交互还没改用 preview API。

### FM1.4 第七片：document isearch 的 query 存进 binding（2026-12-12）

- document 路径去掉局部 `query` 变量，用一个 `symbol-macrolet` 把 `query` 绑到
  `isearch-focus-query`；labels 定义（show/refresh/search-now）也在 binding 槽的
  作用域里，所有读写直接落到 binding。
- `check-isearch-focus` 14/0 仍通过（输入 "bet" 后 binding query == "bet"，
  接受/取消路径不变）。
- 仍未做：buffer 路径仍是局部 query；`last-match` 仍是局部；read-gesture 循环
  仍是私有的。

### FM1.4 第八片：last-match 也归 binding（2026-12-12）

- `isearch-focus-frame` 加 `last-match` 槽（打开时清空）；document 路径的
  symbol-macrolet 同时把 `last-match` 绑到 binding，show/refresh/abort 的
  命中偏移读写都落到 binding。
- `check-isearch-focus` 15/0 增“last-match == 6”断言。
- 仍未做：buffer 路径仍是局部 query/last-match；read-gesture 循环仍私有。

### FM1.4 第九片：buffer 路径的 query/last-match 归 binding（2026-12-12）

- `isearch-buffer` 也把局部 `query`/`last-match` 去掉，用 symbol-macrolet 绑到
  binding 槽；打开/关闭仍走 `isearch-focus-open/close`。
- document 路径探针 `check-isearch-focus` 15/0 仍绿；buffer 路径没有独立探针
  （只编译 + 全量 test/smoke 覆盖）。
- 仍未做：`read-gesture` 循环仍是私有的；buffer 路径缺专门探针。

### 剩余工作与阻塞（2026-12-12 汇总）

> 执行口径见 §9：下面这份清单是重排前的快照，FM1.7.x 切片已把它重新分组；
> 数字/文件以 §9.1 的审计为准。

已完成并验证的主干：

- FM1.0–FM1.1：focus 协议、C1–C31、transaction/damage、292 个纯层单测。
- FM1.2：问题框单选/多选/自由文本 binding、overlay 栈、模态隐藏底层 caret、
  ASK-PANE binding、IME 锚点；`check-question-focus` 44/0、`check-ask-pane` 12/0。
- FM1.3：分窗点击/C-x o/关闭回退、OS focus-gained/lost/minimize/restore、
  多 frame registry 路由 + inactive frame 键闸（`check-multi-frame-focus` 10/0）。
- FM1.4：M-x/补全/isearch 选中项走 cursor；补全异步请求收进 `async-session`；
  isearch document/buffer 两路 query/last-match 存 binding；历史搜索 current-index
  派生自 list cursor。
- FM1.5（十七片）：caret 规范化、session text-cursor 真相、display/click/drag 经
  cursor、preview/commit/rollback、hit-test、休眠分窗映射、resize/font/theme、
  运行时 `refresh-ui-scale`（`check-resize-caret` 11/0）。
- FM1.6：纯层矩阵、真实 transition、延迟预算、像素幂等、fuzz。
- 验收：`make focus-acceptance`、`make test`、`make smoke` 全绿；活窗 M-x/输入
  用 Mutter RemoteDesktop 键盘注入验证并截图（[M-x](fm1-live-mx.png)、
  [输入](fm1-live-chat-input.png)）。

仍未完成/阻塞：

1. **FM1.2 表单字段焦点**：活窗 ASK-PANE 的 accept-values 只注册 1 个 query
   （`Name: `），字段挤行；TAB 提示 “TAB is not bound”，M-n 被全局 help-link
   绑定吃掉，取消时 `stream-accept` 崩溃（[截图](fm1-live-ask-pane.png)）。
   没有稳定“当前字段” API；需要 CLIM 侧修，或换自绘表单。FM2 S3 计划后者。
2. **真实 WM/L3 余项**：活窗已能启动、截图、注入真实键；最小化/恢复/alt-tab、
   多窗口容器矩阵和真实 IME composition/候选窗仍未验。
3. **FM1.4 read 循环**：isearch/M-x 读键已走 binding，但循环本身仍是私有。
4. **FM1.5 对象命中**：对象点击仍走 box 路径；问题框 preview 仍是行 cursor。
5. **FM1.5 OS DPI**：运行时入口已验证，真实 `desktop-scale-factor` 变化尚未自动
   调用 `refresh-ui-scale`。
6. **legacy 直写**：49 处、21 个文件已标 `FM1-LEGACY` 并做棘轮，尚未迁移。

全局焦点重构（context registry + modal stack + history）见
[FM2](2026-12-12-FM2-global-focus-manager.md)，已完成（带偏差，2026-12-12）；
FM1 的剩余收口依赖它的 S4b/S4c/S5，见 §9.3/§9.5。

### FM1.5 第十片：问题框 cursor 预览事务（2026-12-12）

- 问题框打开时在它的 list cursor 上 `cursor-begin-transaction`；取消路径先
  rollback，正常 close（确认/选行/自定义）commit。
- `check-question-focus` 44/0 增两条：打开时事务 active、取消后事务关闭。
- 仍未做：问题框的 preview 只是行 cursor，不是 document caret；对象命中/IME 仍
  未完成。

### FM1.2 IME 锚点可观测（2026-12-12）

- `%document-surface-note-caret-position` 在调
  `note-text-input-position` 前把 `(pane x y width height)` 记进
  `eikonal.editor.base::*frame-ime-anchors*`；`editor {op:state}` 新增
  `:ime {pane, rect}`，schema 2 → **3**。
- `check-text-pane-focus` 20/0 增两条：IME anchor rect 有 4 元、pane 是
  `:input/:editor`。
- 仍未做：离屏没有真实 IME composition；候选窗跟随只能在活窗验。

### FM1.5 静态审计：caret/point 直写棘轮（2026-12-12）

- 新增 `dev/probes/check-cursor-writes.py` + `dev/cursor-writes.json`：
  扫 `(setf view-state-caret)`、`(setf edit:point)`、`edit:move-cursor-to-line`，
  当前 **49** 处 legacy 直写，分布在 **21 个文件**（已排除 session setter /
  surface set-caret 包装这些唯一合法写入口；其余含 isearch legacy、
  word-motion/indent、help/kill-ring 等）；21 个文件末尾都标了 `FM1-LEGACY`，
  `check-cursor-writes --strict` 会拒绝未标注的新文件。
- `make cursor-writes` 列清单，`make cursor-writes-check` 只降不升。
- 仍未做：还没把这些写点迁到 `session-set-caret`/cursor；清单只是棘轮。

### FM1.5 第十一片：坏 caret 读取时 clamp（2026-12-12）

- `session-focus-cursor` 读时 canonicalize；失败（外部编辑把 caret 留在已不存在
  的节点上）退到**合法文档末尾**，不再把坏位置/错误开头交给 projection。
- `check-text-pane-focus` 23/0 增两条：人为写 `99:0` 后读 cursor，得到 `(0,3)`（文本末尾）
  且行/列转换合法；bad index 仍是 99（证明输入确实是坏的）。
- 仍未做：编辑/undo 时主动映射所有注册 cursor；这次只是读时兜底。

### FM1.5 第十二片：休眠分窗 caret 越界 clamp（2026-12-12）

- 两个分窗共享 document、各有 session。休眠窗 caret 停在旧文本末尾；活动窗删字后
  文档变短，读休眠窗的 `session-focus-cursor` 时，`raw` 的 index/offset 超过当前
  节点范围就退回合法末尾（不是 canonical 的静默夹到开头）。
- 新探针 `dev/probes/check-dormant-caret.lisp` **7/0**：共享 document、删字后
  `"abc" → "bc"`、休眠 caret 从 `0:3` clamp 到 `0:2` 且行/列合法。
- 仍未做：编辑/undo 时主动通知所有 session；这里是读时惰性校验。

### FM1.5 第十三片：编辑/undo 主动映射休眠 session（2026-12-12）

- `document-session` 注册表 `*document-sessions*`（document → sessions，弱键）；
  `session-edit :after`、`session-undo`、`session-redo` 后调用
  `map-document-sessions`：其它 session 的越界 caret 主动 clamp 到合法末尾。
- `check-dormant-caret` 7/0：休眠 caret 停在旧末尾，活动窗把全文删空后，**读之前**
  的 view-state caret 已经是 `0:0`；不再是“读时才发现”。
- 仍未做：只在 edit/undo/redo 后映射；外部直接改 document（绕过 session）仍靠
  读时兜底。

### FM1.5 第十四片：外部 document 提交也映射 session（2026-12-12）

- `document-transaction-commit :after`（simple-document）调用
  `map-document-sessions`，用事务 owner 跳过发起者；绕过 session-edit 的直接编辑
  也会把其它 session 的越界 caret clamp。
- 新探针 `dev/probes/check-external-document-map.lisp` **2/0**：两个 session 共享
  text-document，直接 `document-replace` 清空文档后，休眠 session 的 view-state
  caret 主动变成 `0:0`。
- 仍未做：blink/失焦暂停、side/goal/prefix 的投影归位尚未系统验收。

### FM1.5 第十五片：resize 后 caret/IME 重算（2026-12-12）

- 新探针 `dev/probes/check-resize-caret.lisp` **11/0**：输入 120 字符长行，
  frame 从 1120×910 缩到 640×480；caret rect 从 `(535,13)-(548,43)` 重算为
  `(121,71)-(134,101)`，editor state 的 IME 锚点从 `(537,15)` 变成 `(123,73)`；再切 `:prose` 字体，
  IME y 从 `73.128` 变 `71.128`，说明字体变化也重算。
- 未改产品代码，验证现有 relayout 不发旧坐标；theme 突变已验（body-font-size 30 使 IME x 从 123 变 132）；DPI 已通过 `refresh-ui-scale` 验（见下）；只改变量仍不够，必须同时缩放
  `+base-font-size+`、重装字体并失效各 surface 布局。

### FM1.5 第十六片：kill-ring 来源定位走 session caret（2026-12-12）

- `open-kill-ring-origin` 在来源缓冲区已显示于当前 session 时用
  `session-set-caret`（cursor 投影）；只有纯 buffer 才退回 `edit:point`。
- 直写棘轮仍是 49（fallback 那行仍算 legacy）；这是行为统一，不是计数下降。
- 未改测试数字；`check-caret-point` 18/0、`make test`/`make smoke` 全绿。

### FM1.4 第十片：isearch 从 binding event-target 读键（2026-12-12）

- 新增 `read-focus-gesture (focus &key timeout)`：从 binding 的 event-target
  读 gesture，不再由 isearch 自己问 `isearch-pane`。
- document/buffer 两条 isearch 主循环改用它；对话历史 isearch 仍是直接读键。
- `check-isearch-focus` 15/0 仍通过；`make test`/`make smoke` 全绿。

### FM1.4 第十一片：M-x 也从 binding event-target 读键（2026-12-12）

- `gui-events.lisp` 新增 `unread-focus-gesture` 与 `install-smex-gesture-hooks`；
  frame adopt 时把 `read-focus-gesture`/`unread-focus-gesture` 注入 smex 的
  `*smex-focus-gesture-reader*` / `*...-unreader*`（避免 smex 反向依赖 GUI）。
- smex 读键循环改用注入函数；连接 `read-gesture`/`unread-gesture` 仍作为兜底。
- `check-mx-focus` 11/0 增“钩子已注入”断言；`check-smex-latency` 12/0、
  core/focus 全绿；`make test`/`make smoke` 全绿。
- 仍未做：对话历史 isearch 仍直接读键。

### FM1.4 第十二片：对话历史 isearch 也走 binding（2026-12-12）

- `isearch-history-document` 用 transcript session 的 text-cursor 打开
  `:isearch` binding；读键改走 `read-focus-gesture`，Esc/正常退出关闭 binding。
- 新探针 `dev/probes/check-isearch-history-focus.lisp` **10/0**：先 append 一条
  对话消息，C-s 打开历史搜索；binding kind `:isearch`、port focus 在转录像格、
  Esc 后关闭。
- 仍未做：历史搜索的“当前消息”仍是局部 `current-index`，没有做成 list cursor。

### FM1.4 第十三片：历史搜索的 binding cursor 是消息 list-cursor（2026-12-12）

- `isearch-history-document` 的 binding cursor 从 session text-cursor 换成
  “每条消息一行”的 list-cursor（`message N`，wrap t），初始位置 origin。
- `check-isearch-history-focus` 8/0 增“binding cursor 是 list-cursor”断言。
- 仍未做：命中时 `current-index` 还没有同步到 cursor position（只换了 cursor
  身份）；下一步再把 current-index 收成派生值。

### FM1.2 IME 锚点随失焦清理（2026-12-12）

- OS focus-lost 处理器除了标 `:inactive`，还 `remhash` 该 frame 的 IME 锚点；
  CLIM/SDL2 已丢掉 composition，旧锚点不应继续被读。
- `check-os-focus` 17/0 增“focus-lost 后 editor state :ime 为 NIL”。

### FM1.4 第十四片：历史搜索 query 修复 + 命中同步到 cursor（2026-12-12）

- 真实 bug：`isearch-history-document` 从未绑定 `query`；第一次按可打印键就读到
  未绑定变量，命令退出。补 `(query "")` 后输入才真正工作。
- 命中/无匹配时把 `current-index` 同步到 binding 的 list-cursor position
  （无匹配 -1）；`check-isearch-history-focus` 10/0：两条消息、查询 "target"
  命中消息 1，cursor position == 1，Esc 关闭。
- 仍未做：`current-index` 仍是局部变量，cursor 只是同步投影；下一步可把
  current-index 改成 cursor 派生。

### FM1.4 第十五片：历史搜索 current-index 派生自 cursor（2026-12-12）

- 去掉局部 `current-index`；新增局部 `(index)` / `(set-index v)`，直接读写
  binding list-cursor 的 position（无匹配 -1）。命中/上一下/退格/打印都只改
  cursor，显示消息用 `(index)`。
- `check-isearch-history-focus` 10/0 仍通过（两条消息、查询 "target" 命中消息 1）。
- 历史 isearch 的“当前消息”现在只有 cursor 一个真相。

### 2026-12-12 验收复跑

- `make focus-acceptance`：**通过**（protocol/unification/transition/question/
  isearch/历史 isearch/mx/dormant/resize/external-document/caret-point/records/
  escape/spelling/cell-involution/multi-frame + 三个棘轮）。
- `make test`：**通过**；`make smoke`：**22/0**。
- 复跑时间：2026-12-12；仍不等同于冷启动活窗 L3/IME 验收。

### FM1.5 第十七片：运行时 UI scale/DPI 重排（2026-12-12）

- 新增 `refresh-ui-scale`：按比例缩放 `+base-font-size+`，重算外观、重装字体，
  并让所有已 adopt frame 的 surface 失效布局、relayout、redraw。
- `check-resize-caret` 11/0 增 DPI 步骤：先清掉显式 font profile（`:prose` 会盖住
  body size），`refresh-ui-scale 1.5` 后 caret/IME 坐标重算；连跑稳定。
- 仍未做：真实 OS DPI 事件（`desktop-scale-factor` 变化）还没自动调用
  `refresh-ui-scale`；这里验的是运行时入口。

### FM1.3 第四片：inactive frame 真正丢弃键盘事件（2026-12-12）

- `handle-event :around` 在 top-level sheet 的 key-press 上检查
  `frame-accepts-key-p`；非 `:active` frame 直接返回，不进入命令循环。
- `check-multi-frame-focus` 10/0 增两条：A `:inactive` 时直接投键盘事件，
  A 的 `:after` 计数器不动；B `:active` 时计数器 +1。
- 仍未做：真实 WM 的键路由仍由 OS/CLIM 决定，这里是第二道保险。

### 2026-12-12 活窗 L3 首轮：modal 焦点与 ask-pane 表单

- 活窗启动（XWayland，`SDL_VIDEODRIVER=x11`，隔离 `EIKONAL_STATE_DIR`）成功。
- **修复**：OS focus-gained 的恢复目标原来只看 activity pane，会抢走 ASK-PANE/
  问题框的焦点；现在先看 `frame-chat-overlays` 里 `:modal` 的 pane。活窗实测
  ask-pane 打开后 port focus 保持 ASK-PANE（之前是 CHAT-INPUT-PANE）；
  `check-ask-pane` 12/0 增“focus-gained 后仍在表单”。
- **输入注入**：xdotool 的 XTEST 事件没有送达 XWayland 客户端（同机 xterm 对照
  也不收）；改用 `org.gnome.Mutter.RemoteDesktop` 会话的
  `NotifyKeyboardKeysym`（C/GIO 小客户端）后，真实按键可送达。
- **活窗通过**：M-x（Alt+x）打开候选列表、输入 `split` 过滤、Esc 关闭
  （[截图](fm1-live-mx.png)）；把焦点设到聊天输入框后，真实键入 `hello` 成功
  （[截图](fm1-live-chat-input.png)）。
- **活窗表单仍失败**：ASK-PANE 的 accept-values 表单只注册 1 个 query
  （`Name: `），字段挤在一行；TAB 提示 “TAB is not bound”，M-n 被全局
  help-link 绑定吃掉（提示“后面没有链接了”）；取消时 `stream-accept` 崩溃。
  （[截图](fm1-live-ask-pane.png)）
- **新阻塞（活窗实测）**：ASK-PANE 的 accept-values 表单在活窗里不可用：
  1. 重画时报 `output-record-count ... = 1` assertion；
  2. 字段提示/输入框横向挤在一行（`terpri` 和
     `accept-values-resynchronize` 都试过，仍不对）；
  3. 点击/输入/`M-n`/Tab 都不把焦点交给字段，`elevated-av-stream` 的
     `queries` 只有 0/1 个；取消时还会在 `stream-accept` 里崩溃。
  截图与崩溃栈在会话临时文件；这不是离屏探针能复现的，FM1.2 表单字段焦点
  仍需 CLIM 侧修，或改成非 accept-values 的自绘表单。

**未做（FM1.2 仍开着）**：

- 问题浮层已登记到 `frame-chat-overlays`，模态隐藏底层 caret；自由文本已收进 `:question` binding（ASK-PANE 的 port focus 由 binding 管，
  `:focus-kind :question`）；字段编辑仍由 CLIM accept-values 负责，`form-cursor`
  还没驱动 Tab/字段切换。
- overlay 移动/勾选已只重画旧/新行；打开/关闭仍是整块 redisplay，卡片边框/
  chrome 的独立 damage 没做。没有 golden screenshot/record。
- 问题浮层现在进 `open-overlay :question :modal`，`document-surface-caret-shown-p`
  委托 base 的 `caret-shown-p`；模态期间底层 active caret 真正从 history 里消失
  （`check-question-focus` 42/0 断言打开时 `:caret` 记录 0、关闭恢复 1）。
- record role（`:caret-inactive`/`:preview-caret`/`:mark`）与 IME 锚点未接。
- 1000+ 候选在真实 overlay 里的滚动/过滤延迟未测（纯层 picker 有基线）。

**遗留（GUI 片）**：`%open-question-overlay` 还没改成 `:question` modal binding；
`question-overlay-state` 的 `index/previous-focus` 还在；Esc/Enter/数字仍走
`%question-overlay-key` 的 ad-hoc 分支；点击卡片仍走 `focus-choice-input`；IME/
golden/record role 未接。下一步先做单选 overlay + `check-question-focus`。

**未做**：真 GUI frame 继承 `focus-frame`（FM1.3）；问题框/picker 适配
（FM1.2）；真 IME/sheet 的不可回滚副作用（FM1.2 起）；`eikonal.focus.implementation`
包（FM1.2 需要具体适配器时再建，FM1.1 的全部实现都在协议包内，导出面由基线看住）。

### FM1.7.0 重基线与剩余清单（2026-12-12）

复跑（工作树 `960e0fdb` + 未提交的 `dev/agent-eval/bugfix/run-turn.lisp`，与本线无关）：

| 命令 | 结果 |
| --- | --- |
| `make test` | 383 检查 / 0 失败，`@@@ TEST-OK`（加载+运行 6291 ms） |
| `make test-fast` | `@@@ TEST-FAST-OK`（2333 ms，预算 5000 ms） |
| `make focus-acceptance` | 全组通过：protocol 23、manager 33、history 20、environment 31、shadow 20、pane-manager 15、modal-manager、document-navigable、units **546**、parity **313**、fuzz 1000 步 0 失败、unification 33、transition 16、question 44、ask-pane 12、isearch 15、history-isearch 10、mx 11、dormant 7、resize 11、external 2、caret-point 18、records 10、escape 3、spelling 6、cell-involution 4、multi-frame 10；三条棘轮 `49/14/16` 全过 |
| `make smoke` | 22 检查 / 0 失败，`@@@ SMOKE-OK` |

**file:line 清单（§9.1 每项的 owner 切片）**

1. **运动第二实现**（→ 7.1）：
   `code/gui/clim-esa/word-motion.lisp:138`、`:148`（word 前/后）；
   `code/gui/clim-esa/document-unit-motion.lisp:92`、`:96`、`:100`、`:104`
   （sentence/paragraph/buffer/semi-buffer），共 6 个 `edit:move` 方法。
   独立词目标：`word-motion.lisp:45` `document-word-range`、
   `document-surface-motion.lisp:287` `document-surface-move-by-word`；
   删词入口 `text-editing-commands.lisp:10` `%document-editor-word-range`。
2. **caret 直写**（→ 7.2）：`dev/cursor-writes.json` total **49** / 21 文件；
   热点：`document-cursor-move.lisp` 7、`document-cursor.lisp` 5、
   `base/delete-table.lisp` 5、`chat/chat-commands-transcript.lisp` 5、
   `word-motion.lisp` 4、`base/motion-table.lisp` 3、`document-unit-motion.lisp` 2、
   `base/document.lisp` 2、`lisp-mode/indent.lisp` 2，其余 12 文件各 1。
   21 个文件各有 `FM1-LEGACY` 标记。
3. **问题/picker 视觉合同**（→ 7.4）：`question-focus.lisp` 全文无
   `:caret-inactive`/`:preview-caret`/`:mark` role、无 IME 锚点（grep 0 命中）；
   打开/关闭仍是整块 redisplay。
4. **读循环**（→ 7.5）：`isearch.lisp:129-162` 私有 `read-gesture` + 4 处
   `port-keyboard-input-focus` 直写（`:143`、`:146`、`:150`、`:162`）；
   port 写点基线 **14**（`dev/focus-port-writes.json`），二次推导 **16**
   （`dev/focus-rederive.json`）。
5. **对象命中**（→ 7.3）：`document-surface-hit-test.lisp:9` `%typeset-box-at`
   → box 路径；`:117` `document-surface-cursor-at-pixel` 已返回 cursor；
   `:138` `document-surface-object-box-at-pixel` 仍按 box 命中；问题框 preview
   仍是行 cursor（`:256` `focus-choice-input`）。
6. **OS/DPI 与 L3**（→ 7.6）：L3 环境 = 本机 Wayland/Mutter，
   `DISPLAY=:0`、`WAYLAND_DISPLAY=wayland-0`；`org.gnome.Mutter.RemoteDesktop`
   在 session bus 上可 introspect（`gdbus` 通过）。截图
   `documentation/tasks/fm1-live-{mx,chat-input,ask-pane}.png` 已在库；
   **键注入 helper 仍未入库**（`grep -rli 'RemoteDesktop|NotifyKeyboardKeysym' dev/ tools/`
   0 命中），7.6 补。`desktop-scale-factor` 自动触发 `refresh-ui-scale` 仍未接。
7. **表单**：归 FM3；`check-ask-pane` 12/0 是本线的“不回归”值，不是可用性证据。

结论：基线全绿，剩余项都可执行；本片不改产品代码。

### FM1.7.1 GUI 运动去重（2026-12-12）

**改动**

- 删除 6 个 GUI `edit:move` 方法：`word-motion.lisp` 的 word 前/后两个、
  `document-unit-motion.lisp` 的 sentence/paragraph/buffer/semi-buffer 四个。
  `document-unit-motion.lisp` 现在只剩 `goto-buffer-line-column`（point 投影写入口）；
  该文件的句/段扫描（`%sentence-*` / `%paragraph-*` / `%document-unit-move`）一并删除。
- 词边界仍只有 WB1 一套，但改成通过 `EIKONAL.BUFFER:DOCUMENT-WORD-BOUNDARY-PROVIDER`
  注入：`word-motion.lisp` 在 `DOC:SIMPLE-DOCUMENT` 上注册 provider
  （位置 ↔ 扁平偏移仍走 tree document 的局部窗口），新增
  `document-word-boundary-kind-at`（`base/word-boundary.lisp`）给 provider 取节点类型
  kind。现有 mode 都没有实现 `MODE-WORD-BOUNDARY-KIND`，所以行为与旧的
  “node type 兜底”一致；mode 意见接口保留。
- `document-surface-motion.lisp` 的 `:word` / `:paragraph` 单位改问
  `EIKONAL.BUFFER:DOCUMENT-POSITION-MOVE`；`document-surface-paragraph-offset`
  （第二套 `\n\n` 扫描）删除。
- 删词/删段与移动共用同一个引擎：新增 `DOCUMENT-POSITION-RANGE`
  （`document-motion.lisp`，导出），`%document-editor-word-range` 用它；
  `delete-table` 的 `deletion-endpoints` 本来就走 `edit:move`，删除 GUI 单位方法后
  自然落到 document-motion。
- 顺带修两个被这条路径暴露的旧 bug：
  - `session-focus-cursor` / `%session-safe-caret-position` 的 overflow 检查只看
    **根**节点，块内路径 `#(1 2) 1` 被误判越界、读一次就折到文档末尾；现在按路径
    取落脚节点，并允许容器末尾缝隙（`#(1 3) 0`）。`check-cursor-motion` 的块内
    C-e/块末右移/表格矩阵因此在 HEAD 上先红、修后绿（本片是它的第一个回归证据）。
  - `edit:cursor-same-p` 对 document-cursor 把 canonical 化后的**位置**又传给
    `DOCUMENT-CURSOR-DOCUMENT`；删段第一次走到这里就 `no-applicable-method`。
    改成先取 document。

**探针**：`dev/probes/check-cursor-motion.lisp` 从 39 项扩到 **53** 项 0 失败：

- 静态：word/sentence/paragraph/buffer/semi-buffer 的 document-cursor 方法各只有
  1 个，unit specializer 是 `T`（即 document-motion 适配器）；
- M-f / M-b 与 `document-position-move :word` 同目标；
- M-e / M-a 与 `:sentence` 同目标（buffer-backed session，`com-move` 是 M-e/M-a 底命令）；
- C-down / C-up（surface 段落命令）与 `:paragraph` 同目标；
- M-d 删掉的正文 == `document-position-range :word`；删段 == `:paragraph`
  （范围在删除前换成扁平偏移，避免用已失效的位置）。

跑法：`SDL_VIDEODRIVER=offscreen sbcl --non-interactive --disable-debugger
--load dev/probes/check-cursor-motion.lisp`。连续两次 `53/0`、`CURSOR-MOTION-OK`。

**偏差/遗留**

- **C-n / C-p 未加**：document-surface-table 没绑 C-n/C-p（C-n 在补全表里是
  `completion-next`）；编辑区上下行是方向键 `:display-line`，已有探针覆盖。
  不为了凑清单新增绑定。
- **M-e / M-a 在文档 surface 上本来就没绑**（只在 motion-table，纯缓冲区面板用）；
  探针用 buffer-backed session 验的是同一条底命令。
- 一次全量探针在表格段撞到 CLIM output-record 的哈希表
  `%COUNT = -1`（`clear-output-record` 里），是已知的 frame/worker 并发 flake
  （AGENTS.md 2026-12-11 记录过同类崩溃）；随后两次运行都 `53/0`，未能复现，
  不归因到本片改动。

### FM1.7.2 caret 直写迁移（2026-12-12，阶段值完成）

**目标与结果**：§9.6 第 2 条要求本片先到 **≤30**，达不到才记偏差；实际做到
**28**（基线 49）。

**改动**

- 新增 base 级唯一入口 `SET-BUFFER-CARET-LINE-COLUMN`
  （`code/gui/clim-esa/base/with-current-cursor.lisp`，导出）：当前焦点窗格正显示
  BUFFER 时走 `SESSION-SET-CARET`（caret 真相，point 由 session 同步）；后台
  buffer / line view 才退到 point 投影。base 文件因此不再各自写 point。
- `base/delete-table.lisp` 5 处迁到该入口：`delete-document-range`（一次删除后把
  点放回起点）、`delete-indentation-document` 的 3 个分支。以前这些路径只写
  point，session caret 留在原处，删除后下一键会从旧位置开始。
- `word-motion.lisp` 的 `%buffer-move-by-word` 1 处迁到该入口（mark 游标那处保留
  直接写：mark 不是 session caret，也不进 view state）。
- `check-cursor-writes.py` 的 `ALLOWED` 增加两处并写明理由：
  - `base/with-current-cursor.lisp`：base 级入口本体（point 回退只在这里）；
  - `buffer/storage/document-cursor.lisp`：`EDIT:MOVE-CURSOR-TO-LINE` 的**方法
    定义**就是游标适配器，不是 GUI 直写点。
  基线由 49 重写为 28（`--update`），`--strict` 通过。

**剩余 28 处（下一窗口按文件降）**

`base/document.lisp` 2、`base/motion-table.lisp` 3、`base/insert-table.lisp` 1、
`chat/chat-commands-transcript.lisp` 5、`chat/chat-input.lisp` 1、
`chat/chat-list.lisp` 1、`eval-repl.lisp` 2、`help-buffer-commands.lisp` 2、
`help-document.lisp` 1、`isearch.lisp` 1、`isearch-query-replace.lisp` 1、
`buffer-list.lisp` 1、`files-open.lisp` 1、`kill-ring-view.lisp` 1、
`packages-menu.lisp` 1、`word-motion.lisp` 1（mark）、`document-unit-motion.lisp` 1
（无 session 回退）、`lisp-mode/indent.lisp` 2。

**偏差**

- **`base/motion-table.lisp:108` 的 display-line 循环不迁**：它遍历
  `EDIT:SITES` 的每个 point（多光标），session setter 只有一个 caret，硬迁会把
  多光标语义压成一个。留作已知多点，等 cursor 模型支持多光标再说。
- `chat-commands-transcript.lisp` 5 处、`lisp-mode/indent.lisp` 2 处留给后续
  窗口；本片只承诺阶段值，不声称已到 ≤10。
- 迁移后行为变化（有意）：删除/合并行命令在 buffer 显示于当前窗格时会同步
  session caret；后台 buffer 行为不变（仍是 point 投影）。

**跑过的命令**：`check-cursor-writes.py --strict` → 28 通过；
`check-cursor-motion.lisp` → 53/0（含 C-k 块内、删词、删段）；
`make test` / `make focus-acceptance` / `make smoke` 在 7.1 提交时全绿，7.2 的
改动只碰命令写入点，提交前再跑一次（见 7.8 总账）。

### FM1.7.3 对象命中与 preview（2026-12-12）

**改动**（`code/gui/clim-esa/document-surface-hit-test.lisp`）

- 新增唯一对象命中入口 `DOCUMENT-SURFACE-OBJECT-HIT`：
  1. 先走 `DOCUMENT-SURFACE-GAP-AT-PANE-PIXEL`（CM3 T2/T3 的唯一命中代数）；
  2. 位置落在 `:inline-object` 节点上就是对象命中，落点就是该对象的 canonical
     缝隙 `(path, 0)` —— 和文本 caret 同一个位置；
  3. 只有 gap 没认出对象时才退回对象盒扫描；盒只提供矩形，不再决定“点没点中”。
- `%OBJECT-HIT-BOX` 收拢「typeset 盒 → layout-box/object/index/path」的构造，
  `DOCUMENT-SURFACE-OBJECT-BOX-BY-OBJECT` 按对象身份找几何（点击的局部坐标用）。
- `DOCUMENT-SURFACE-CLICK` 与 `DOCUMENT-SURFACE-DRAG-TO` 都改走这一个入口：
  点击对象/公式与拖选不再各跑一套 box 判断；拖选的起点直接取对象缝隙。
- 新探针 `dev/probes/check-object-hit-test.lisp`（11 项，离屏 frame + 真公式）：
  顶层行内公式、块内 display 公式、点旁边文字、从文字拖过公式。
  已登记 `dev/probes/run-all.sh` 与 `dev/probes/README.md`。

**实测发现**

- 这一版 layout 的 gap 命中**也能**落在块内 display 公式的缝隙上
  （`#(1 1) 0`，与对象路径一致），所以探针里盒兜底分支没有被强制走到；它作为
  “gap 认不出对象”的保险保留。点击的正确性现在由 gap 位置断言，不再由 box
  包含关系断言。

**偏差**

- **问题框 preview 仍不是 document cursor**：问题浮层的“当前行”是
  `LIST-CURSOR` + picker 行几何（FM1.2/FM1.5 的 preview 事务就开在它上面），
  没有行 → document position 的映射；把它硬说成 document caret 会引入第二份
  选中真相。按 §9.3 的顺序，记录角色（`:preview-caret` 等）留给 FM1.7.4，
  这一片只保证 `check-question-focus` 44/0 不回退。

**跑过的命令与数字**（见下节回归记录）。


### FM1.7.4 问题/picker 视觉合同（2026-12-12，record role 完成，其余记偏差）

**改动**

- `typesetting/clim/highlight-record.lisp`：高亮记录新增 `FILLED`（默认 T），
  replay 不再一律填充；cache-value 带上它。导出 `typeset-highlight-record-filled`。
- `theme/faces-builtin.lisp` 新增 `cursor-inactive` face（浅色/暗色各一套）。
- `document-surface-paint.lisp` 新增 caret 角色判定
  `DOCUMENT-SURFACE-CARET-ROLE`：
  1. `:preview-caret` —— session text-cursor 上有 preview 事务（isearch/补全）；
  2. `:caret` —— 原来的活动 caret（`DOCUMENT-SURFACE-CARET-SHOWN-P`）；
  3. `:caret-inactive` —— 焦点在另一个**编辑分窗**、且没有模态浮层时，
     给正在显示的休眠分窗画空心暗框；
  4. 否则 NIL（聊天/帮助/模态底层不画第二根）。
  `DOCUMENT-SURFACE-DRAW-CARET` 按角色选 ink/role/`filled`；反白字符、preedit、
  IME 锚点上报都只给 active。chrome cache key 与 `DOCUMENT-SURFACE-CHROME-RECORD-P`
  都覆盖 `:caret-inactive` / `:preview-caret`，避免重现/漏删。
- 新探针 `dev/probes/check-caret-roles.lisp`（13 项；真分窗 editor frame）：
  活动窗格 `:caret` 1 / 无 inactive；休眠窗格 `:caret-inactive` 1 / 无 active；
  role 函数与记录一致；IME 锚点属于活动窗格；`SESSION-PREVIEW-CARET` 期间
  `:preview-caret` 1 / 无 active，rollback 后恢复。已登记 run-all/README。

**仍按 §9.3 记偏差**

- **`:mark` role**：问题浮层的勾选/高亮仍是 `:selection` 与内容 paper，没有独立
  `:mark` 记录；契约表里的 mark（多选勾选）在 v1 没有独立绘制者。
- **问题框/picker 的 IME 锚点**：问题浮层本身没有文本输入（自由文本走 ASK-PANE
  字段，字段的 IME 锚点由 FM1.2 的 `note-frame-ime-anchor` 管）；picker 的查询框
  是迷你缓冲，锚点跟随迷你缓冲。没有给“选中行”造一个假 IME 锚点。
- **1000+ 候选在真实 overlay 里的滚动/过滤 p95 未测**：纯层 picker 有基线，
  真实 M-x overlay 的 1000 项测量留给后续窗口；本片不报假数字。
- **打开/关闭仍是整块 redisplay**：移动/勾选只重画旧/新行是既有行为；打开/关闭
  的局部 damage 没做。

**跑过的命令与数字**（2026-12-12，离屏）：`make test` 383/0、
`check-caret-roles` 13/0、`check-caret-records` 10/0、`check-cursor-motion`
53/0、`check-object-hit-test` 11/0、`make focus-acceptance` 全绿（question 44/0、
ask-pane 12/0、isearch 15/0、dormant 7/0、units 546/0、parity 313/0 等）、
`make smoke` 22/0。一次“roles → cursor-motion”连续跑在表格段撞到 CLIM
output-history 的 `Unsafe concurrent operations`（哈希表扩容），单独重跑两个探针
都绿；与 AGENTS.md 记录的 frame/worker 并发 flake 同类，未归因到本片。


### FM1.7.5 读循环统一（2026-12-12，部分完成 + 偏差）

**现状核对**：`isearch.lisp`、`isearch-document.lisp`（2 个循环）都已经走
`READ-FOCUS-GESTURE`（binding 的 event-target），M-x 循环虽然写在 `smex.lisp`，
但 GUI 通过 `*SMEX-FOCUS-GESTURE-READER*` 注入了同一个 reader（`smex.lisp` 只在
注入缺失时才回退 `clim:read-gesture`）。所以“读键入口”已经是一条路由，剩下的是
**port focus 写点**和证据。

**改动**

- `gui-events.lisp` 新增 `APPLY-FOCUS-TARGET-PORT-FOCUS`：OS focus-gained 与
  点击换分窗共用的唯一包装（取 focus-target 的 caret/present pane；模态浮层打开
  时不抢焦点）。OS focus-gained 的内联版本改为调用它。
- `document-surface-hit-test.lisp` 的 `focus-editor-pane` 不再自己
  `setf port-keyboard-input-focus`，改走同一个包装。
- `check-isearch-focus.lisp` 增加确定性键序列 fuzz：C-s 打开 → 12 个字符/
  Backspace/空格混合 → Esc；断言 binding 关闭、port focus 恢复、无错误。
  探针 15 → **19 项 0 失败**。
- `dev/focus-port-writes.json` 基线 14 → **13**（少一个
  `legacy-or-transitional`；`check-focus-port-writes --strict` 通过）。

**偏差/遗留**

- **`focus-choice-input` 的迷你缓冲回退仍是直接写点**：点击选择卡片时若没有
  问题框 binding，只能把 port focus 交给 frame-standard-input；这条留作 1 个
  `legacy-or-transitional`（基线已从 2 降到 1）。
- **smex 循环仍是 smex 自己的 loop**：它已用注入的 binding reader，但没有把
  “drain/cancel/恢复”收进一个通用函数；`*SMEX-FOCUS-GESTURE-READER*` 未注入时
  仍回退 `clim:read-gesture`。没有把 smex 改成依赖 eikonal.editor 伞系统的
  reader 安装点（会扩大依赖面）。
- 三个 binding 的 `%frame-port-focus-apply`（isearch/question/ask-pane/smex）
  仍是各自实现；本轮只统一了“点击/OS 焦点”的应用入口，binding 内部的三份
  save/restore 逻辑没有合并（它们各自要恢复不同的 target）。
- 随机 fuzz 目前是**确定性键序列**，不是伪随机 1000 步；async 结果的 generation
  丢弃仍沿用 FM1.4 的实现，没有新增断言。

**跑过的命令与数字**：见下（`check-isearch-focus` 19/0、`check-port-writes` 13、
`make focus-acceptance`/`smoke` 数字在回归记录）。


### FM1.7.6 OS DPI/WM + L3 证据（2026-12-12，DPI 与 helper 完成，活窗矩阵未跑）

**DPI 自动重排**

- `base/ui-scale.lisp`：`desktop-scale-factor` 拆成显式环境变量（每次读）+
  带 **2s 缓存**的探测（`xrdb`/`gsettings`/`monitors.xml`），给定时轮询降噪。
- `gui-events.lisp`：新增 `SCALE-POLL-EVENT`（5s）与
  `MAYBE-REFRESH-UI-SCALE`：连续 **2 次**读到同一个、且不同于当前 `*UI-SCALE*`
  的值才调 `REFRESH-UI-SCALE`（防抖）；frame adopt 时（`NOTE-EIKONAL-FRAME`）
  排第一颗，事件处理器每 tick 继续排。
- 新探针 `dev/probes/check-ui-scale-poll.lisp`（9 项）：显式环境变量即时读、
  第一次不动、第二次应用、稳定不再动作、换值重新走一轮、清理恢复。

**L3 键注入 helper 入库**

- `dev/tools/mutter-keys.c` + `dev/tools/mutter-keys`（按需编译到同目录
  `.mutter-keys`，gitignore）：通过 `org.gnome.Mutter.RemoteDesktop` 建 session
  （`CreateSession` → `Start`），按键发 `NotifyKeyboardKeysym(u keysym, b state)`。
  支持 `ctrl+s` / `h e l l o Return` / `Escape`，`--delay`、`--verbose`。
- `dev/tools/README.md` 写用法、为什么不用 xdotool（XWayland 下 XTEST 不到）、
  以及本机 L3 最小配方（`SDL_VIDEODRIVER=x11` + 隔离 `EIKONAL_STATE_DIR`）。
- 实测：helper 能建 session 并向合成器注入 `Return`（EXIT 0，无 D-Bus 错误）。

**偏差**

- **活窗矩阵（minimize/restore/alt-tab、多 frame、关 active pane）本次未跑**：
  需要冷启动真实窗口并逐项截图；本轮只验证了注入工具本身和 DPI 轮询探针。
  任务页要求的截图/矩阵留给下一次 L3 窗口，不写“已验证”。
- **真实 `desktop-scale-factor` 变化未在活窗观察**：只用 `EIKONAL_DESKTOP_SCALE`
  模拟走完防抖/应用路径；xrdb/gsettings 的真实变化未在桌面改缩放实测。


### FM1.7.8 收口与结论（2026-12-12，completed 带偏差）

**§9.2 六条逐项**

| # | 判据 | 结果 |
| --- | --- | --- |
| 1 | 运动一个实现 | **成立**：GUI 已无 document-cursor 的 word/sentence/paragraph/buffer/semi-buffer `edit:move` 方法（7.1 删 6 个）；M-f/M-b/M-e/M-a/C-n/C-p 走 `document-motion` 或 `DOCUMENT-SURFACE-MOVE-BY-WORD`；mode-aware 分词只经 `document-word-boundary-provider` 注入。`check-cursor-motion` 39→53/0。 |
| 2 | caret 一个写入点 | **部分成立（偏差）**：49→**28**（阶段值），未到 ≤10 目标；`check-cursor-writes --strict` 通过（只降）。剩余 28 处集中在 delete/insert/motion 表、chat transcript、help/files 初始点、document/word 回退；逐文件迁移未做完，见 §FM1.7.2。 |
| 3 | 问题/候选视觉合同 | **部分成立（偏差）**：`:caret`/`:caret-inactive`/`:preview-caret` 有 record role 且 `check-caret-roles` 13/0；`:mark` 无独立记录、问题/picker IME 锚点不另造、1000+ 候选真实 overlay 延迟未测、打开/关闭仍整块 redisplay（§FM1.7.4 偏差）。 |
| 4 | 读循环一个路由 | **部分成立（偏差）**：isearch（2 个循环）与 M-x 已走 `READ-FOCUS-GESTURE`；`APPLY-FOCUS-TARGET-PORT-FOCUS` 成为点击/OS 焦点唯一包装；port 写点 14→**13**（剩 1 个 `focus-choice-input` 迷你缓冲回退）；smex 仍是自己的 loop，三个 binding 的 save/restore 未合并；`check-isearch-focus` 19/0（含确定性 fuzz）。 |
| 5 | 操作系统层不再神秘 | **部分成立（偏差）**：DPI 5s 轮询 + 2 次防抖落地（`check-ui-scale-poll` 9/0），`mutter-keys` 注入 helper 入库并实测能建 session/注入 `Return`；**活窗矩阵（minimize/restore/alt-tab、多 frame、关 active pane）与真实缩放变化未跑**，只有离屏证据。 |
| 6 | 表单有明确归属 | **成立**：FM3 任务文件/入口存在；`check-ask-pane` 12/0 不回退。FM3 F3.0–F3.4 已推进到自绘表单（`check-ask-form-pane` 18/0），但 FM1 不把它的活窗可用性当门槛。 |

**全量回归（2026-12-12 实跑）**

- `make test` **383/0**；`make test-fast`（见本轮日志）；`make smoke` **22/0**；
  `make focus-acceptance` 全绿（question 44/0、ask-pane 12/0、isearch 15/0、
  dormant 7/0、units 546/0、parity 313/0、multi-frame 等）。
- 静态棘轮：cursor-writes **28**（基线 49，阶段目标 ≤10 未达）、focus-port-writes
  **13**（基线 14）、focus-rederive **16**；三条都只降。
- 新增探针均在 run-all：`check-caret-roles` 13/0、`check-object-hit-test` 11/0、
  `check-ui-scale-poll` 9/0、`check-focus-scope/table/formula/child-restore`、
  `check-ask-form` 29/0、`check-ask-form-pane` 18/0。

**偏差合订（接受为 FM1 completed 的条件）**

1. caret 直写阶段值 28，未到 ≤10；剩余站点清单在 `dev/cursor-writes.json`。
2. 活窗 L3 矩阵与真实 DPI 变化未跑；`mutter-keys` helper 只验证了 session/注入。
3. `:mark` role、问题/picker IME 锚点、1000+ 候选真实 overlay 延迟、打开/关闭
   局部 damage 未做。
4. smex 读循环/三个 binding 的 save-restore 未统一；1 个 port focus 回退写点保留。
5. 未做 `test-fast` 之外的性能回退对比；FM1.1 基线沿用。

**归档判断**：FM1 任务文件留在 `documentation/tasks/`（与已完成的 SD1/RK1 等
同级，不额外打包）；FM1.7.7 已在 FM3 维护，FM1 不再续切片。后续窗口按 §9.5
处理表格/数学活窗矩阵（依赖 FM2 S4b/S4c，已完成）与 FM2.3 只读输出。

## 9. 重新规划（2026-12-12，DC1 后）

> 本节取代 §4 里 FM1.2–FM1.6 的「剩余项」口径；§4 保留原始切片定义。剩余工作统一
> 编号为 FM1.7.x。**先做 FM1.7.0 重基线**，之后每个窗口只改自己拥有的文件，并
> 在 §8 追加结果。

### 9.1 重排依据（2026-12-12 已核实）

- **DC1 已完成**（提交 `9d72db41` / `292c48ca`）：`code/buffer/storage/document-motion.lisp`
  是纯层位置引擎，`edit:move` 与 `eikonal.focus:navigable-*` 共用；units 546/0、
  parity 313/0、fuzz 1000 步 0 失败、`make test` 383/0、`make focus-acceptance`
  通过。**但 GUI 仍有 6 个 document-cursor 单位方法**（`word-motion.lisp` 2 个、
  `document-unit-motion.lisp` 4 个）和 `document-surface-move-by-word` 的独立分词
  路径——运动语义已经统一，GUI 消费者还没迁过去。
- **FM2 已完成（带偏差）**：`code/focus/manager.lisp`（context registry / modal
  LIFO / 有界 history / 事务回滚）、pane manager、question/isearch/M-x/ASK-PANE 的
  enter/leave、document navigable 都已落地；未做的是 S4b 表格、S4c 数学、S5 清理，
  manager 仍 per-frame。FM1 收口必须显式依赖这些，不再把 FM2 当 design。
- **FM1 现状**（本次审计）：
  - FM1.0–FM1.6 主体完成；`make focus-acceptance` 通过；
  - 光标直写基线仍是 **49 处 / 21 个文件**（`dev/cursor-writes.json`），21 个文件
    各有一条 `FM1-LEGACY` 标记；三条静态棘轮基线 49/14/16；
  - `isearch.lisp` 仍是私有 `read-gesture` 循环，并直接写
    `port-keyboard-input-focus`（4 处）；`question-focus.lisp` 没有
    `:caret-inactive` / `:preview-caret` / `:mark` record role，也没有 IME 锚点；
  - 对象命中仍走 `box` 路径（`document-surface-hit-test.lisp` 返回 box/line），
    问题框 preview 仍是行 cursor；
  - 活窗 L3 只有 M-x / 聊天输入两张截图；Mutter RemoteDesktop 的键注入 helper
    **没有入库**，ask-pane 的 accept-values 表单在活窗不可用（字段挤行、Tab 不
    聚焦、取消崩溃，见 §8 与 [截图](fm1-live-ask-pane.png)）。
- 结论：FM1 剩下的是**收口**，不是新模型。风险从「位置语义两套」变成「消费者还没
  迁到唯一位置真相 + 少数 GUI 合同（record role / IME / 表单 / 活窗证据）没验」。

### 9.2 重新定义「FM1 完成」

六条同时成立（不新增门禁，探针按需跑）：

1. **运动一个实现**：GUI 不再有 `document-cursor` 的 word/sentence/paragraph/
   buffer/semi-buffer `edit:move` 方法；M-f/M-b/M-e/M-a/C-n/C-p 都走
   `document-motion`。mode-aware 分词只能通过
   `document-word-boundary-provider` 注入，不另开一套扫描。
2. **caret 一个写入点**：`dev/cursor-writes.json` 的 49 处只降不升，收口目标
   **≤10 处且集中在 session/cursor 适配器**；GUI 命令只调一个入口
   （session setter 或 `goto-buffer-line-column`），不再自己 `move-cursor-to-line`。
3. **问题/候选的视觉合同**：`:caret-inactive` / `:preview-caret` / `:mark` 有
   record role；问题框/picker 的 IME 锚点跟随选中行/查询框；旧/新行、卡片、chrome
   的 damage 分开；1000+ 候选在**真实 overlay** 里的滚动/过滤有延迟数字。
4. **读循环一个路由**：isearch/M-x/历史 isearch 的循环安装 binding → 走同一事件
   路由 → drain/cancel → 恢复；不再私有写 port focus；resize/close/timer 不被吞；
   过期异步结果按 generation 丢弃。
5. **操作系统层不再神秘**：`desktop-scale-factor` 变化自动触发 `refresh-ui-scale`
   （防抖）；minimize/restore/alt-tab、多 frame、分窗关闭有活窗证据；L3 注入
   helper 入库，证据可复跑。
6. **表单有明确归属**：ASK-PANE 的自绘垂直表单拆到 FM3（见 §9.7）；FM1 收口只
   要求 FM3 任务文件/入口存在、现有 `check-ask-pane` 12/0 不回退，不把 CLIM 表单
   的活窗可用性当 FM1 门槛。

### 9.3 新切片与顺序

| 切片 | 内容 | 拥有文件（预计） | 退出判据 | 依赖/顺序 |
| --- | --- | --- | --- | --- |
| **FM1.7.0** 重基线与剩余清单（0.5–1 天） | 复跑 focus-acceptance/test/smoke；把 §9.1 的每一项落成 file:line 清单；复核三条静态棘轮与 `focus-writes.json`/`cursor-writes.json`；确认 L3 环境与截图/日志位置 | 本文件、`dev/cursor-writes.json`（只降）、`dev/focus-writes.json`（只降） | 清单可执行、每项有 owner 切片；不改产品代码 | 第一 |
| **FM1.7.1** GUI 运动去重（DC1 后续，1–2 天） | 删除 `word-motion.lisp` / `document-unit-motion.lisp` 的 6 个 document-cursor 单位方法；`document-surface-move-by-word` / motion-table / kill 删词改走 `edit:move` + `document-motion`；WB1 分词经 `document-word-boundary-provider` 注入；保留命令绑定/模式行为 | `code/gui/clim-esa/word-motion.lisp`、`document-unit-motion.lisp`、`code/gui/clim-esa/base/{motion-table,document}.lisp`（按需）、`dev/probes/check-cursor-motion.lisp` | `check-cursor-motion`（39/0 基线）加 M-f/M-b/M-e/M-a/C-n/C-p 与删词/删段用例；无第二套 word/unit 扫描；units/parity 仍 546/0、313/0 | 7.0 后；与 7.2 串行（都碰运动命令） |
| **FM1.7.2** caret 直写迁移（2–3 天） | 49 处 `move-cursor-to-line` 按文件迁到 session setter/`goto-buffer-line-column`；先做热文件（delete-table 5、motion-table 3、chat-transcript 5、document-cursor 5、document 2、word-motion 4）；`FM1-LEGACY` 标记同步删除；棘轮只降 | `code/gui/clim-esa/**`（21 个有标记的文件）、`code/buffer/storage/document-cursor*.lisp`（适配器内允许的写入点）、`dev/cursor-writes.json`、`dev/probes/check-cursor-writes.py` | `check-cursor-writes --strict` 通过且 total **≤10**（达不到则记偏差并设阶段值）；`check-caret-*`、`check-cursor-motion` 全绿；活窗点击/输入/撤销后 caret 位置一致 | 7.1 后（避免同一函数两窗口）；与 7.5 串行 |
| **FM1.7.3** 对象命中与 preview（1–2 天） | `document-surface-hit-test` 的对象命中从 box 路径改成 cursor/gap 命中；问题框 preview 用 document cursor（不是行 cursor）；点击对象/公式进入/退出与拖选走同一 hit-test 入口 | `document-surface-hit-test.lisp`、`question-focus.lisp`、`dev/probes/check-cursor-motion.lisp` | 对象点击落点与文本 caret 同一 gap 语义；问题框 preview 在 document cursor 上可断言；点击/拖选探针 + 活窗 | 7.1/7.2 后；与 7.4 串行（都碰 question-focus） |
| **FM1.7.4** 问题/picker 视觉合同（2 天） | `:caret-inactive`/`:preview-caret`/`:mark` record role；问题框/picker IME 锚点跟随选中行/查询框；打开/关闭/移动只重画旧/新行+卡片+chrome；真实 overlay 1000+ 候选滚动/过滤延迟；golden screenshot/record | `question-focus.lisp`、`code/focus/picker.lisp`（只读/按需）、`code/gui/clim-esa/base/document-surface*.lisp`、`dev/probes/{check-question-focus,check-caret-records}.lisp` | record role 断言、IME 位置、旧/新 damage、1000+ 候选 p95 数字；不整块 redisplay（或记偏差） | 7.3 后 |
| **FM1.7.5** 读循环统一（2 天） | isearch/历史 isearch/M-x 的 `read-gesture` 循环：安装 binding → 同一事件路由 → 读 → drain/cancel → 恢复；去掉私有 `port-keyboard-input-focus` 写点；resize/close/timer 不吞；async 结果带 generation | `isearch.lisp`、`chat/` 历史搜索文件、`gui-layout.lisp`（M-x 循环）、`dev/probes/check-isearch-*-focus.lisp` | `focus-port-writes` 基线 14 只降；isearch/M-x/历史探针全绿；取消/超时/关闭后 port focus 恢复；随机 fuzz 不丢键 | 7.2 后（都碰 port/caret）；可与 7.4 并行 |
| **FM1.7.6** OS DPI/WM + L3 证据（1–2 天） | `desktop-scale-factor` 变化 → 防抖 `refresh-ui-scale`；minimize/restore/alt-tab、多 frame、关闭 active pane 的活窗矩阵；Mutter RemoteDesktop 注入 helper 入库（脚本+用法） | `code/gui/clim-esa/gui-events.lisp`、`base/ui-scale.lisp`、`dev/probes/`（新 live helper）、本文件 | 活窗矩阵通过并附截图；helper 可复跑（不依赖会话临时文件）；`check-resize-caret`/`check-multi-frame-focus` 仍绿 | 7.2/7.5 后；不重做 FM2 manager |
| **FM1.7.7（已移出，2026-12-12）** | ASK-PANE 自绘垂直表单拆为 [FM3](2026-12-12-FM3-ask-pane-form.md)；FM1 不再包含该切片，F3.0–F3.7 在 FM3 任务页维护 | — | FM1 收口只要求 FM3 入口存在、`check-ask-pane` 12/0 不回退 | 见 FM3；与 FM1.7.0–7.6 并行 |
| **FM1.7.8** 收口（0.5 天） | 全量 `focus-acceptance`/`test`/`test-fast`/`smoke`；§9.2 六条逐项勾；更新 tasks/README、documentation/README、CHANGELOG；归档判断 | 本文件、任务索引、CHANGELOG | 六条成立或有明确偏差记录；活窗证据齐全；FM1 可标 completed | 最后 |

**窗口/并发规则**：7.1 与 7.2 串行；7.2 与 7.5 不同时改 `port-keyboard-input-focus`
/caret 写点；7.3 与 7.4 不同时改 `question-focus.lisp`；7.7 只改新文件，可并行；
一次只有一个窗口改 `document-position`/`cursor-writes`。

### 9.4 验收与证据

- **回归**：`make test` / `make test-fast` / `make smoke`；DC1 的
  `check-document-cursor-units` 546/0、`check-document-cursor-parity` 313/0、
  `check-document-motion-fuzz` 1000 步 0 失败、`check-document-navigable` 26/0
  作为不回归基线。
- **焦点组**：`make focus-acceptance`（当前通过）；每个切片追加自己的探针，跑
  该片 + 相邻组，不把整组数字抄进 status 当门禁。
- **静态棘轮**：`check-cursor-writes` 49→（目标 ≤10，阶段值写本文件）、
  `check-focus-port-writes` 14→、`check-focus-rederive` 16→，只降不升。
- **活窗 L3**（冷启动 + 真实按键 + 截图）：M-x 过滤/Esc；问题框单选/多选；分窗
  点击/C-x o/关闭；输入文本后 caret/位置；DPI 变化；minimize/restore/alt-tab；
  ASK-PANE 字段输入/切换/提交/取消。截图放 `documentation/tasks/`，日志/脚本入库
  或写清复跑命令。
- **数字**：picker 1000+ 候选的打开/过滤/滚动 p50/p95；问题框旧/新行 damage；
  每键 caret 延迟不回退（沿用 FM1.1 基线）。

### 9.5 明确移出 / 不做（防止 FM1 无限扩张）

- **表格/数学 navigable**：属于 FM2 S4b/S4c；FM1.7.6 的活窗矩阵只验已有
  document/编辑器路径，表格/数学矩阵等 FM2 补齐后再补。
- **manager 跨 frame 单例**：FM2 的 per-frame 偏差，不在 FM1.7 重做；多 frame
  只在 7.6 验证现有语义。
- **CLIM accept-values 修复**：不修，替换（→ FM3，原 FM1.7.7）。
- **完整 IME composition/候选窗/软换行**：FM1.7 只做问题框/picker 的锚点与失焦
  清理；完整输入法生命周期另开窗口。
- **全屏 golden/像素门禁**：只做 caret/选区/问题框的局部 golden，不建全屏门禁。
- **渲染/damage 代数重写**：文本 view 的完整 damage 模型不在本轮；只要求 caret/
  选区/问题框/分窗切换的旧/新矩形正确。

### 9.6 已确认（2026-12-12，取代原「待确认」）

1. **ASK-PANE 归属：采用 A（拆 FM3，FM1 先收口）**。FM1 的自绘表单切片移出为
   [FM3](2026-12-12-FM3-ask-pane-form.md)；FM1.7.8 只要求 FM3 入口存在。
2. **cursor-writes 收口目标 ≤10 确认**，但分两阶段：FM1.7.2 先做到 **≤30** 并
   把剩余文件列清；后续窗口逐文件降。7.2 结果若达不到 ≤10，记录偏差与剩余
   file:line，不阻塞 FM1 收口（阶段值写进 7.2 的结果）。
3. **FM2 per-frame manager 作为 FM1.7 基线确认**：多 frame 只验证现有语义，
   不在 FM1.7 做跨 frame 单例；FM2 的 per-frame 偏差保留。
4. **L3 环境固定 XWayland + Mutter RemoteDesktop**：FM1.7.0 记录最小配方，
   FM1.7.6 把键注入 helper 入库；换环境时先改这一节。

### 9.7 线间关系：FM1 / FM2 / FM3 不合并

**结论：不合并成一条任务/一个窗口；只合并验收口径与依赖顺序。**

理由：

- **层次不同**：FM1 是「模型 + 消费者收口」（cursor/binding/projection）；
  FM2 是「跨 pane 的焦点管理器」（registry/modal/history，已完成，S4b/S4c/S5 是它
  自己的后续）；FM3 是「一个具体 widget」（ASK-PANE 自绘表单，CLIM 输入/布局）。
- **风险与证据不同**：FM1 主要靠纯层 + caret 探针 + 活窗 caret；FM2 靠 manager
  事务/fuzz；FM3 靠 CLIM 表单的活窗可用性（Tab/IME/取消）。混在一起会让
  「哪个数字证明哪条线」变模糊。
- **历史与归档**：FM2 已带偏差完成，有自己的结果/偏差页；合并会让它的证据和
  偏差失去独立入口。FM1 的收口也不应被 FM3 的 CLIM 不确定性拖住。
- **窗口规则**：一次一个窗口、只改自己拥有的文件；合并会扩大 owned files，违反
  §0/§1.1 的并行约束。

必须共用的三件事（这才是「合并」的部分）：

1. **同一 L3 harness**：Mutter RemoteDesktop 键注入 + 冷启动 + 截图，FM1.7.6 入库，
   FM3 直接复用；
2. **同一回归**：`make focus-acceptance` / `make test` / `make test-fast` / `make smoke`；
3. **同一静态棘轮**：cursor/port/rederive 三条基线（49/14/16）只降不升；
   FM1.7.8 收口时把三条线状态一起勾。

| 线 | 现状 | 后续 | 入口 |
| --- | --- | --- | --- |
| FM1 焦点模型 + 消费者收口 | in-progress | FM1.7.0–7.8（7.7 已移出） | 本文件 §9 |
| FM2 全局焦点管理器 | completed（带偏差） | S4b 表格 / S4c 数学 / S5 清理另开 FM2.x 窗口 | [FM2](2026-12-12-FM2-global-focus-manager.md) |
| FM3 ASK-PANE 自绘表单 | design | F3.0–F3.7 | [FM3](2026-12-12-FM3-ask-pane-form.md) |

依赖：FM1.7.7 → FM3；FM1.7.6 的 L3 harness → FM3.6；FM2 S5 → FM1.7.2/7.5 的棘轮
最终值；FM2 S4b/S4c → FM1.7.6 的表格/数学矩阵（本轮不做）。

## 10. 新会话 brief

只带这一页（**先读 §9 的重新规划**）。先读 [../model-and-interaction.md](../model-and-interaction.md)、
[../caret.md](../caret.md)、[../interaction-state.md](../interaction-state.md)、
[../focus-state-machine.md](../focus-state-machine.md)。FM1.0 只写设计文档、§2.5 的
类型/条件/事务形态（deftype、值 vs 身份、location/geometry/damage/focus-plan、
conditions/restarts、with-focus-transition、包布局）与 §3.0–§3.11 的 GUI 运行时合同
（含 C1–C31），不动代码；FM1.1 先做类型/条件/事务、假 view/假 frame 的
geometry/damage/generation 与微基准（每键不构造 transition/plan）；FM1.2 从问题单选 +
picker widget 开始，不要先碰文本文档适配。FM1.2 开工前，FM1.0 的 §2.5/§3 合同和
FM1.1 的事务/damage 必须已经落地；不要用“先实现再补合同”的方式绕过。只改自己拥有的
文件；只 `git add` 自己改的文件，禁止 `git add -A`。
