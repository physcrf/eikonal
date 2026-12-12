# CG6 CLIM 投影运行时：damage / decoration / interaction target（设计）

> 状态：**完成（带偏差，2026-12-12）**：CLIM 侧 CG6.0–CG6.6 已落并验证；
> projection adapter 已由 UC1.6 接上；CG6.3/6.4 的 eikonal decoration/target
> 切换也已完成。剩余偏差只有 presentation 有效性、port 调用点（FM4）和活窗 L3。
> 拥有文件：本文件、
> [tasks/README.md](README.md)（只登记）、[../README.md](../README.md)（当前任务段）。
> 实现文件在开窗时按切片补进 §9。
>
> **第二版（2026-12-12 评审修订）**：与 UC1/FM4 的 ownership 对齐（CG6 只拥有
> CLIM 机制，eikonal 几何/焦点模型分别归 UC1/FM4）；补 repaint 契约（`queue-repaint`
> 是唯一队列）、paint lock 与图层合成顺序；pane 内 caret/selection 记录改称
> **decoration**，避免与既有 floating `overlay-pane` 撞名；探针分 existing/new/owner
> 三类；验收加冷启动 L3。切片顺序改为 **CG6.0 + CG6.1 先行，CG6.2 泛型与 UC1.6
> 并行，CG6.3 后置**。
>
> **前提（用户 2026-12-12）**：`eikonal.clim` 是 eikonal 自己的 GUI 库，**不跟上游**
> （[clim-fork.md](../clim-fork.md) §4）；CLIM 只专注 GUI 机制，document/focus 留在
> eikonal。本任务把“投影运行时”的通用机制收进 CLIM，使 UC1 的
> `document-focus-view` 只保留 layout/geometry/hit-test，不再自己管重画、clip、
> record 选项和 port focus。
>
> **一句话**：CLIM 不是“懂 document 的 GUI 库”，而是“懂 projection 生命周期的 GUI
> 库”。它只认 opaque position / region / revision / role；document/cursor 的语义
> 仍在 `eikonal.document` / `eikonal.focus`。

## 0. 结论先行

- **四个通用机制收进 CLIM**：damage/局部重绘、projection-pane 生命周期、decoration
  role record、interaction target + focus routing。
- **presentation 不泛化**：它继续服务对象级交互（链接/块/公式/表格/菜单/`accept`）。
  caret/selection/position 走 **transient interaction target**，不进 output history。
- **`eikonal.focus` 保持纯层**：`location`/`cursor`/`damage-between`/`navigable` 不搬进
  CLIM；CLIM 只接收 opaque position 和 pane 坐标的 region。
- **一个机制一个写者**：damage 队列（`queue-repaint`）、repaint、decoration 层序、
  port focus API 各有唯一入口；eikonal 不再保留第二套。
- **先做 damage，再做 projection/decoration，最后做 target/focus**；每片先红后绿，
  旧/新像素、record 数、p95 等价后再切。
- **不新增门禁**：探针按需跑；跨仓改完 `make pin` 并跑 CLIM 自己的 test + eikonal
  `make smoke`。

### 0.1 与 UC1 / FM4 的 ownership（2026-12-12 评审钉死）

对应任务页：[UC1](2026-12-12-UC1-document-cursor-projection.md)、
[FM4](2026-12-12-FM4-focus-context-graph.md)。三份文档的 ownership 表必须一致。

| 机制 | 唯一 owner | 说明 |
| --- | --- | --- |
| document 节点/内容、cursor/selection/goal | **UC1** | 模型语义不动；CG6 不引入 document 类型 |
| document 的 layout/geometry/hit-test **实现** | **UC1.6** | 实现 CG6.2 的 projection 方法；不建第二套几何 |
| damage 队列/repaint、projection 生命周期、decoration 层、interaction target | **CG6** | CLIM 侧通用机制；eikonal 只产 region/target |
| CLIM 公共 focus 路由 API | **CG6.5** | `activate-sheet-input-focus` 等；不改 `*input-context*` |
| focus-context 树、binding、active-path、事务 | **FM4** | 模型与事务归 FM4；CG6 只提供底层路由 |
| eikonal 的 port 写点迁移 | **FM4**（F4.4/F4.6） | 调用 CG6.5 API；`check-focus-port-writes ≤3` 由 FM4 收口 |
| binding 里的 cursor/selection/goal 接入 | **UC1.8** | 只接状态，不重建 binding 机制，不写 port |

**因此**：CG6 不拥有 UC1 的 `document-focus-view` 几何实现，也不拥有 FM4 的
focus 模型；UC1.6/1.7 是 CG6.2/6.1 的 **adapter**，UC1.8 是 FM4 binding 叶子的
**状态接入**。同一文件同一时间只开一个窗口；CG6.3 在 UC1.6 之后开，避免
`document-surface-caret-*` 两写。

## 1. 现状：不是缺功能，是所有权错了

### 1.1 CLIM 侧

CLIM 已有 sheet/pane/frame、medium/clip/transform、output record/history/replay、
presentation/accept、input context、IME 扩展。缺的是“通用投影运行时”的粘合层：

- `repaint-sheet`/`dispatch-repaint` 是 expose/整块重绘语义，走 mirrored ancestor
  → `handle-repaint` → replay（[repaint.lisp:143](../../../eikonal.clim/silex/windowing/repaint.lisp#L143)）；
  没有 pane 级、cursor-delta 的小区域入口。
- 没有通用的 damage 队列/合并；`SURFACE-REFRESH-EVENT` 这类东西只能由应用自己写。
- 没有 pane 内 decoration/role 概念；caret/selection/preedit 只能各 pane 自己造
  record、自己管层序和重画。
- presentation 是 **output record + object identity**（[presentation-types.tex:56](../../../eikonal.clim/documentation/specification/presentation-types.tex#L56)），
  不适合 gap 级 caret；CLIM 也没有“位置命中 → 命令”的通用入口。
- input context 是 presentation 的栈（`*input-context*`），只做 accept/translator 的
  动态上下文；它不是模型级 focus graph，也不该被改造成 focus graph。

### 1.2 eikonal 侧（当前 workaround）

| 入口 | 现状 | 问题 |
| --- | --- | --- |
| [document-surface-repaint.lisp:83](../../code/gui/clim-esa/document-surface-repaint.lisp#L83) | 手写 clip、擦底、`:record nil`、buffered output、pending 标记 | 这是 CLIM 的 GUI 机制，eikonal 在补洞 |
| [document-surface-paint.lisp](../../code/gui/clim-esa/document-surface-paint.lisp) | 直接设 `medium-clipping-region`、`with-sheet-medium`、`with-output-recording-options` | 绘制层知道太多 medium/record 细节 |
| [document-record.lisp:51](../../code/gui/clim-esa/document-record.lisp#L51) | 自己平移/replay output history | record 通用操作应收进 CLIM |
| [document-surface-hit-test.lisp:117](../../code/gui/clim-esa/document-surface-hit-test.lisp#L117) | 自己走 layout gap 命中 | 需要 CLIM 的“位置命中”入口，避免所有 view 各写一套 |
| [document-surface-paint.lisp:241](../../code/gui/clim-esa/document-surface-paint.lisp#L241) | 自己调 `note-text-input-position` | IME 锚点应由 caret decoration 自动触发 |
| `focus-pane-manager`/`question-focus`/`isearch`/`smex` | 直接写 `port-keyboard-input-focus` | 应经 CLIM 的公共 focus 激活 API；调用点迁移归 FM4 |
| `document-focus-view` | 尚不存在；focus 投影协议零生产调用 | UC1.6 要建的 adapter 现在没有宿主 |

### 1.3 数字与边界（以探针输出为准）

- `eikonal.focus` 仍是 `:depends-on ()` 纯层（[eikonal.focus.asd:15](../../code/focus/eikonal.focus.asd#L15)）。
- `eikonal.clim` 当前零 `eikonal.document|focus|typesetting` 引用；方向是干净的，
  问题只在 **GUI 机制被应用层实现**。
- UC1 的静态基线：cursor 写点 28、port focus 写点 13、rederive 16、
  `check-cursor-reads` 72（GUI `gui-caret` 19）、`check-projection-total` 4/3 红；
  这些数字会随 UC1 切片变动，以任务页 §1.5 的探针为准。
- `note-text-input-position` 当前 2 个调用点：document surface 与 ask-form 字段；
  前者应改为 decoration 自动锚点，后者是 form 字段特例。

### 1.4 结论

缺的不是“再加一个 CLIM 特性”，而是把 eikonal 已经验证过的 GUI 机制**上收**到
CLIM，并给 eikonal 留一个薄 adapter。这样 document/focus 的模型不用动，CLIM 也
不会认识 document。

## 2. 目标与非目标

### 目标（硬）

1. **damage**：CLIM 提供 pane 级 damage 队列、合并、clip/擦底/`:record nil`/buffered
   output、frame 线程重画；eikonal 只产 region。
2. **projection-pane**：CLIM 提供 revision → layout → draw → hit-test →
   ensure-visible 的生命周期；eikonal 实现 document 特定的 layout/geometry。
3. **decoration**：caret/selection/preedit 是 pane 内 role 记录；CLIM 管层序、damage、
   IME 锚点；decoration 不进内容 history。
4. **interaction target**：CLIM 提供 opaque target + gesture 分派；位置/范围/对象
   都能成为 target；presentation 仍服务对象命令。
5. **focus routing**：CLIM 提供公共、线程安全的 sheet/input focus 激活；eikonal 的
   `binding`/context graph 仍是模型真相。
6. **一个机制一个写者**：damage 队列、repaint、decoration、focus API 各只有一个入口。
7. **eikonal.focus 不变纯**：不依赖 CLIM；不把 `location`/`cursor` 类型搬进 CLIM。
8. **可逆/可见**：每片独立提交；旧路径保留 wrapper 到下一片；探针先红后绿；
   不新增门禁。

### 非目标

- 不把 document/cursor/typesetting 搬进 CLIM。
- 不把 caret/selection/position 做成 presentation record；不泛化 `presentation`。
- 不重写 CLIM 的 `accept`/translator/`*input-context*`。
- 不改 `repaint-sheet` 的全局语义；新增 API，旧路径做兼容 wrapper。
- 不做通用布局引擎；layout 仍是 typesetting 的。
- 不做远程/MCP、协作、完整 REPL、in-image 回滚。
- 不在本任务里改 document/focus 的模型语义；UC1/FM4 拥有那些决定。

## 3. 目标架构

```text
eikonal.document / eikonal.focus              ← 内容真相 + 焦点模型（纯层）
        │  opaque position / pane region / revision
eikonal.editor.surface                        ← adapter：document-focus-view
        │  projection-pane methods
eikonal.clim                                  ← GUI 运行时
        │  damage / decoration / interaction-target / focus routing
medium / output record / SDL2
```

### 3.1 状态所有权

| 状态 | 唯一归属 | 说明 |
| --- | --- | --- |
| document 节点/属性/revision | `eikonal.document` | 内容真相 |
| cursor/location/selection/goal/binding | `eikonal.focus` | 指针/焦点真相 |
| layout/box/gap 几何 | `eikonal.typesetting` | 投影几何来源 |
| geometry/damage 的**计算** | eikonal projection（UC1.6/1.7） | 由 document/focus + layout 决定；CG6 只接收 region |
| damage 队列/合并/repaint | `eikonal.clim` | 通用 GUI 机制；唯一队列是 `queue-repaint` |
| decoration record/层序/IME 锚点 | `eikonal.clim` | 通用 GUI 机制；role 由应用给 |
| port/frame/sheet focus 路由 API | `eikonal.clim` | 输入路由；eikonal 调用点归 FM4 |
| binding/context graph | `eikonal.focus` | 模型级焦点 |
| output record/history | `eikonal.clim` | 显示缓存，不是内容真相 |

### 3.2 position 对 CLIM 是 opaque

CLIM 不知道 position 是 document gap、list index 还是 table cell。它只调用：

```lisp
(projection-hit-test pane x y)          ; -> interaction-target or nil
(projection-position-region pane pos)   ; -> pane region
(dispatch-target-gesture pane target g) ; -> 交回 pane/命令层
```

document/table/formula 的语义在 eikonal；CLIM 只负责“这里有个 target、这块要重画”。

## 4. CLIM 修改

### 4.1 damage：pane 级局部重绘与 repaint 契约

**先接既有契约，再谈新 API。** CLIM 现在的重画入口不是一个，而是四个：

- `queue-repaint`：对 `standard-repainting-mixin` 仍是 `(error "Not implemented yet!")`
  （[repaint.lisp:117](../../../eikonal.clim/silex/windowing/repaint.lisp#L117)）；
- `dispatch-repaint`：立即/直投，`immediate-repainting-mixin` 走它；
- `repaint-sheet`：expose/整块重算，要求 sheet 自己有 mirror；
- eikonal 的 `repaint-pane-rects` + `SURFACE-REFRESH-EVENT` + pending 标记：应用层自建。

CG6.1 **不新增第五个入口**，而是按下面的收敛顺序做：

1. 实现 `queue-repaint`（`standard-repainting-mixin`）：per-sheet pending region +
   frame event；任意线程只入队，不碰 medium。
2. `damage-sheet` 做成 `queue-repaint` 的 **thin coalescing API**：合并/去重/记
   revision/role，内部仍入同一队列；它不是独立的绘制路径。
3. `dispatch-repaint` 保留“立即/直投”语义，不抢队列；`repaint-sheet` 保留
   expose/整块重算语义。旧调用点用 wrapper 委托到新队列，等价后再删。
4. `flush-damage` 在 frame 线程消费 pending：合并 region → 与
   `sheet-visible-region` 求交 → 调 `repaint-sheet-region`。
5. `SURFACE-REFRESH-EVENT`/pending 标记最后删；删除前 worker 路径和 frame 路径
   都必须已经走 `queue-repaint`，不能先删事件再补队列。

```lisp
(defstruct damage
  region space revision role source)

(damage-sheet pane region &key role revision erase) ; region 是 pane 局部坐标
(queue-repaint sheet region)                        ; 既有契约，唯一队列
(repaint-sheet-region sheet region &key erase)      ; region 是 sheet 坐标
(defgeneric repaint-region (sheet region))          ; 默认 replay history
(sheet-damage-region sheet)
(flush-damage frame)
```

**坐标空间写死**：`damage-sheet` 收 **pane 局部** region；入队前用
`sheet-delta-transformation` 转到 mirrored ancestor；`repaint-sheet-region` 收
**sheet 局部** region，和 `repaint-sheet` 一致。不要把 pane 坐标直接传给
`repaint-sheet`。`damage` 结构的 `space` 只用于调试/断言，不是公共参数。

行为要求：

- `damage-sheet`/`queue-repaint` 可跨线程调用；只合并/排队，不直接画。
- 绘制只在 frame 线程；`flush-damage` 在 frame 线程消费。
- 一个区域的重画顺序固定为：`with-sheet-medium` → `:record nil`/buffered →
  **设 clip → 擦底 → 裁剪重放内容 history → 按 role 重放 decoration → flush**。
  decoration 的 damage 也必须重放旧/新矩形下的内容；**不能只擦底**，否则 caret
  走过的地方会留下空洞。
- `repaint-sheet-region` 做：`with-sheet-medium` → `with-output-buffered` →
  `:record nil` → 设 clip → 擦底 → `repaint-region`。**clip 必须在 `:record nil`
  之后设**（现有 `%CALL-WITH-PANE-CLIP` 的坑）。
- 保留现有 1px margin、右/下多一像素、背景取 `medium-background` 的行为。
- `repaint-region` 默认 replay history；document surface 可覆盖为 clipped draw。
- 不要在 `damage-sheet`/`queue-repaint` 里调用 `medium-draw-*`；worker 只能排队。

**线程与 paint lock（必须写进实现）**：

- 默认规则不变：worker 不直接画；流式聊天是唯一例外，且整段必须持
  `document-surface-with-paint-lock`（[document-surface-paint.lisp:1261](../../code/gui/clim-esa/document-surface-paint.lisp#L1261)），
  或 CG6 提供的等价 `with-pane-paint-lock`。
- `flush-damage` 在 frame 线程绘制；如果同一 surface 还有 worker 直接画（聊天
  流式），flush 也必须拿同一把锁，不能假设“frame 线程就不用锁”。
- 锁是 per-surface 递归锁，**不要跨 pane 嵌套**；frame 的 10 秒硬上限不变，
  长扫描走离屏 frame。
- 2026-12-11 的并发崩溃和空白/残影就是 worker 直接画 + 事件重画撞进
  `WINDOW-CLEAR` 的窗口；CG6.1 的等价探针必须覆盖这个场景。

**替换**：eikonal 的 `repaint-pane-rects`、`SURFACE-REFRESH-EVENT`、pending 标记。
先并存（wrapper），像素/记录数/p95 等价后再删；删除与 `check-caret` 记录不变量
的改写同步（见 §4.3）。

**探针**：

- 新：`check-clim-repaint-contract`（只有一个队列；wrapper 都委托；worker 0 次
  `medium-draw-*`；pane→sheet 坐标变换）、`check-clim-damage`。
- existing：`check-repaint-idempotence`、`check-paint-concurrency`、
  `check-chat-caret-repaint`；旧/新像素、record 数、p95 等价。
- **不是** existing 回归：`check-caret-records`、`check-caret-roles` 断言 caret
  在内容 history 里；CG6.3 会改写它们（见 §4.3），CG6.1 不要把它们写成“不回归”。

### 4.2 projection-pane：视图生命周期

**新增** `toolkits/clim/panes/projection.lisp`（放在 `stream-panes.lisp` 之后）。

```lisp
(defclass projection-pane-mixin () ())

(defgeneric projection-revision (pane))          ; opaque，CLIM 只比较
(defgeneric projection-layout (pane width height))
(defgeneric projection-content-region (pane))    ; content 矩形；NIL = 整 pane
(defgeneric projection-caret-region (pane))      ; caret/IME 锚点；NIL = 无
(defgeneric projection-draw (pane region))
(defgeneric projection-hit-test (pane x y))
(defgeneric projection-position-region (pane position))
(defgeneric projection-ensure-visible (pane position))
```

集成规则：

- `projection-pane-mixin` 只加 `handle-repaint` 的 `:around`，**不改**
  `redisplay` 的公共语义：普通 pane 仍走现有 incremental redisplay/
  `updating-output`，不会因为装了 mixin 就多一条 redisplay 路径。
- `handle-repaint` 先比较 `projection-revision`：
  - 相同：复用 record，不重排。
  - 不同：`projection-layout` → `projection-draw`；damage 由 §4.1 的队列统一消费。
- `projection-layout` 由 width/height 触发；layout 自己的失效键仍归 eikonal。
- `projection-ensure-visible` 返回滚动量/锚点，不直接写 scroll。
- `projection-draw` 只在 `:record nil` 下被 `repaint-region` 调用；record 策略由
  pane 决定，默认 replay。
- `projection-content-region` 用于裁剪/ensure-visible；`projection-caret-region`
  用于 IME 锚点和 decoration 定位。两者都返回 pane 局部坐标。
- 不要强制所有 pane 用 projection；普通 pane 继续走现有 `handle-repaint`。

**eikonal 对接（owner = UC1.6）**：`document-surface-pane` 继承
`projection-pane-mixin`，但**方法体只转发**到 `document-focus-view`；
`document-focus-view` 是唯一的 layout/geometry/hit-test 实现者。`document-surface-*`
不得再存第二套几何缓存或第二套 hit-test。CG6.2 只提供泛型、生命周期和 fake list
view 测试，不实现 document 几何。

**探针**：`check-clim-projection`（新，fake list view）；`check-projection-total`
（UC1.0 骨架，UC1.6 转绿）。

### 4.3 decoration：caret / selection / preedit

> **术语**：本文的 **decoration** 指 pane 内按 role 分层绘制的
> caret/selection/preedit 记录。CLIM 已有的 `overlay-pane`
> （[composition.lisp:220](../../../eikonal.clim/toolkits/clim/panes/composition.lisp#L220)）
> 是浮在 sheet 之上的独立 pane（completion/chat composer），两者不是一回事，
> 不合并。CG4.3 的 floating overlay adapter 也继续归 floating overlay，不改成
> decoration。

**新增** `toolkits/clim/extended-output/decoration.lisp`（放在 `redisplay.lisp` 之后）。

```lisp
(defclass display-role-mixin () ())   ; :selection :caret :preedit :hover
(defclass decoration-record (display-role-mixin ...) ...)

(note-decoration pane decoration)
(clear-decoration pane decoration)
(invalidate-decoration pane decoration)
(pane-decorations pane)
```

规则：

- decoration 不进内容 history；pane 维护独立的有序层，按 role 层序 replay。
- decoration 的 damage 只覆盖旧/新矩形；`damage-sheet` 不重画整页。**但旧/新矩形
  必须先重放内容再重放 decoration**（§4.1 的顺序），不能只擦底。
- caret decoration 移动时，CLIM 自动调 `note-text-input-position`（pane 实现
  `projection-caret-region` 时）；eikonal 不再自己调 document surface 的那一处。
- selection 多矩形由 decoration 层自己管；`view-cursor-geometry` 的 `:selection`
  role 映射到 decoration。
- decoration 不参与 `accept`；它不是 presentation。

**display truth 变成两层**：content output history + decoration layer。仓库现在把
“记录层是显示真相”写成单棵 history（[AGENTS.md](../../AGENTS.md) 调试段、
`caret.md`）；CG6.3 必须同步这两处口径，不能只改代码。

**现有不变量冲突（必须改写，不是“不回归”）**：
[check-caret-records.lisp](../../dev/probes/check-caret-records.lisp) 要求 history
里恰好一条 `:caret`、父级是内容 wrapper；
[check-caret-roles.lisp](../../dev/probes/check-caret-roles.lisp) 也以 history 里的
`:caret`/`:caret-inactive` 为不变量。caret 改 decoration 后这两条必然红。CG6.3
把它们改成“content history 里 0 条 caret，decoration 层恰好一条 :caret/role”
的新断言，并在任务结果里写明。

**eikonal 对接（owner = CG6.3，UC1.6 之后）**：caret/selection/preedit 改成
decoration；`document-surface-caret-*` 只保留几何计算；删 pane 私有 caret/mark
绘制。与 UC1.6 共用 `document-surface-caret-*`，同一时间只开一个窗口。

**探针**：`check-clim-decoration`（新）；`check-chat-caret-repaint`；
`check-caret-records`/`check-caret-roles` **改写**（见上）；`check-caret-point`
仍是不变量。


### 4.4 interaction target：位置/范围的交互入口

**新增** `toolkits/clim/extended-input/interaction.lisp`（放在 `stream-input.lisp` 之后）。

```lisp
(defstruct interaction-target
  type value region capabilities revision presentation)

(defgeneric projection-hit-test (pane x y))          ; -> target or nil
(defgeneric dispatch-target-gesture (pane target gesture)) ; -> :handled / :passthrough
```

规则：

- target 是瞬态的，不进 output history；按当前 layout 现算。
- `region` 是 **pane 局部坐标**；需要 sheet 坐标时由调用方用
  `sheet-delta-transformation` 转换，target 自己不存两套坐标。
- target 可以携带一个可选 presentation；CLIM 路由优先级：
  1. target 有 presentation → presentation translator（链接/块/公式）；
  2. 否则 → `dispatch-target-gesture`（caret/cell/token/field）；
  3. `:passthrough` → 继续走旧 presentation/pointer 路径。
- `projection-hit-test` 由 pane 实现；CLIM 不猜位置类型。
- 没有 target 时回落到现有 presentation/pointer 路径，保持旧行为。

**eikonal 对接（owner = UC1.6 实现 hit-test，CG6.4 切分派）**：
`document-surface-hit-test` 的几何实现归 UC1.6，返回 `projection-hit-test`
需要的 target；CG6.4 只改“命中后怎么分派”，不重写几何。表格/公式命中返回
target；链接/块仍用 presentation。

**探针**：`check-clim-interaction`（新）；`check-pointer-coverage`、
`check-table-cell-up-down` 是 existing；`check-formula-navigable` 由 UC1.5/math
新建，CG6.4 只引用“待 UC1.5 建”，不要写成现有绿。特别测试“文本里的链接”优先级。

### 4.5 focus routing：只做 sheet/input 路由

**扩展** `toolkits/clim/frames/public-api.lisp`（或新增 `focus-public.lisp`）。

```lisp
(activate-sheet-input-focus sheet)
(deactivate-sheet-input-focus sheet)
(current-input-focus frame)
```

- 基于现有 `stream-set-input-focus` / `with-input-focus`；线程安全。
- **不要**改 `*input-context*` 的 presentation 语义；focus graph 仍在 eikonal。
- OS focus restore 的 2 个显式写点仍在 eikonal（gui-layout/事件层），但必须经
  这三个 API；CLIM 不直接处理 OS focus 事件。
- **eikonal 调用点归 FM4**：F4.4/F4.6 把 `activate-binding`/pane activate/事务
  apply 改成调 `activate-sheet-input-focus`，并收口 13 → ≤3 个 port 写点。
  CG6.5 只交付 CLIM API、测试和消费说明，不直接改 FM4 拥有的 focus 文件。
- UC1.8 只接 binding 里的 cursor/selection/goal 状态，不重复做 port 迁移。

**探针**：`check-focus-port-writes`（existing，目标 ≤3，归 FM4 收口）、
`check-multi-frame-focus`（existing，FM4 复跑）；`check-focus-pane`/
`check-focus-modal` 这两个名字不存在，实际用 `check-focus-pane-manager`
（existing）和 FM4 新 `check-focus-modal-layer`；`check-focus-binding` 由 UC1.8
新建，CG6.5 不认领。


### 4.6 presentation 有效性（可选，后置）

对象级 presentation 在 document 编辑后可能持有 stale 对象引用。优先级：

1. **默认**：layout revision 变化时重录对象 presentation；简单、可预测。
2. 如果重录成本太高，再给 `presentation` 加 `revision`/`valid-p` 槽。

**不要**给每个 gap 建 presentation；position 走 interaction target。

### 4.7 ASDF 与测试布局

- `silex/eikonal.silex.asd`：`windowing` 模块加 `damage`（在 `repaint` 之后）。
- `toolkits/clim/eikonal.clim.core.asd`：
  - `extended-output` 加 `decoration`（在 `redisplay` 之后）；
  - `panes` 加 `projection`（在 `stream-panes` 之后）；
  - `extended-input` 加 `interaction`（在 `stream-input` 之后）；
  - `frames` 的 `public-api` 加 focus 入口，或新增 `focus-public`。
- `eikonal.clim/test` 加 `damage`/`decoration`/`projection`/`interaction` 测试模块；
  先用 fake list view，不依赖 eikonal。
- 新文件先加进现有 module，不新开系统；依赖变复杂再拆 `eikonal.clim.projection`。

### 4.8 API 契约小表（开窗前补完）

| API | 输入坐标 | 输出/语义 | 备注 |
| --- | --- | --- | --- |
| `damage-sheet` | pane 局部 region | 入队，不画 | 内部转 `queue-repaint` |
| `queue-repaint` | sheet/pane region | 唯一队列；跨线程 | standard mixin 先实现 |
| `repaint-sheet-region` | sheet 局部 region | 同步重画，仅 frame 线程 | clip/擦底/`:record nil` |
| `repaint-region` | sheet 局部 region | 默认 replay history | document 可覆盖 |
| `projection-layout` | width/height | layout 对象；由 eikonal 缓存 | 不建通用布局引擎 |
| `projection-content-region` | — | pane 局部矩形/NIL | NIL = 整 pane |
| `projection-caret-region` | — | pane 局部矩形/NIL | IME/decoration 锚点 |
| `projection-hit-test` | pane 局部 x/y | target/NIL | 几何归 UC1.6 |
| `dispatch-target-gesture` | target/gesture | `:handled`/`:passthrough` | 不抢 presentation |
| `activate-sheet-input-focus` | sheet | 线程安全激活 | 调用点归 FM4 |

原则：**公共 API 只收一种坐标**；调试用的 `space`/`source` 槽不暴露给调用方。
`projection-*` 方法不得互相调用成环；`projection-draw` 不得再入队 damage。


## 5. eikonal 对接

> 本表只列“机制从哪来”；实现 owner 以 §0.1 为准。同一文件同一时间只开一个窗口。

| 现有入口 | 新入口 | 切片 | owner |
| --- | --- | --- | --- |
| `repaint-pane-rects` / `SURFACE-REFRESH-EVENT` | `queue-repaint` / `damage-sheet` / `repaint-sheet-region` | CG6.1 | CG6 |
| `document-surface-repaint` 的 clip/erase/record | CLIM damage | CG6.1 | CG6 |
| `document-focus-view`（新） | `projection-pane-mixin` 方法 | CG6.2 | 泛型 CG6；实现 UC1.6 |
| `document-surface-caret-*` 私有绘制 | decoration role record | CG6.3 | CG6（UC1.6 之后） |
| `note-text-input-position`（document） | caret decoration 自动锚点 | CG6.3 | CG6 |
| `document-surface-hit-test` 几何 | `projection-hit-test` | CG6.4 | 几何 UC1.6；分派 CG6.4 |
| `port-keyboard-input-focus` 直写 | `activate-sheet-input-focus` | CG6.5 | API CG6；调用点 FM4 |
| `document-record` 通用 translate/replay | CLIM history helper | CG6.6（可选） | CG6 |

**record 策略**：`document-paragraph-record` 等 document 特定 record 类留在 eikonal；
CLIM 只提供通用 translate/replay/clip。不要为了“统一”把 document record 类搬进 CLIM。

**projection 方法**：`document-focus-view` 是 **唯一几何实现者**，实现这些
projection 方法背后的 `document-view-*` 几何函数（revision/layout/content-region/
caret-region/draw/hit-test/position-region/ensure-visible）；`document-surface-pane`
上的泛型方法只调用它们，不存第二套缓存。`eikonal.focus` 的
`view-location-geometry` 等纯层协议仍是真相，adapter 只做转换。CG6.2 不实现
document 几何，只提供泛型和 fake list view。


## 6. 切片（每片一个窗口/提交，先红后绿）

### CG6.0 边界、基线、探针台账与 fake view（1–2 天）

**做**：

- 把 §0.1 的 ownership 与 §3 的状态所有权表写进
  [clim-foundation.md](../clim-foundation.md)（CLIM 侧）和
  [model-and-interaction.md](../model-and-interaction.md)（跨层口径），不复制两份。
- 新增 `dev/probes/check-clim-boundary.py`：扫 eikonal GUI 的
  `medium-clipping-region` / `with-sheet-medium` / `setf port-keyboard-input-focus`；
  扫 CLIM 的 `eikonal.document|focus|typesetting` 引用。
- 新增 fake list view 夹具（10 行、可选行、一个 decoration）：只用 CLIM 的
  projection/damage/decoration 跑起来，证明 CLIM 仍然通用。
- 建 §6 末尾的探针台账：existing / new-CG6 / 其他任务新建 / 不存在的名字，四类分开。
- 记录基线：重画入口、`queue-repaint` 现状、record 数、p95、port 写点。
- 并发基线：开窗前 `git status` + `./dev/agent-lock.sh acquire`，确认工作树没有
  其他窗口（UC1/FM4）的未提交改动；记录 eikonal/clim HEAD，跨仓改动前先确认 pin。

**退出**：基线落盘；无产品代码改动；fake view 红/绿基线明确；探针台账可执行；
工作树/锁状态有记录。

### CG6.1 damage（2–3 天）

**做**：

- 先实现 `queue-repaint`（`standard-repainting-mixin`）：per-sheet pending +
  frame event；跨线程只入队。这是唯一队列，不新开平行队列。
- 新增 `silex/windowing/damage.lisp`；`damage-sheet` 做 thin coalescing API，
  内部转 `queue-repaint`；逐行搬 `repaint-pane-rects` 的 clip/erase/`:record nil`
  行为，坐标按 §4.1 写死（pane → sheet）。
- `document-surface-repaint` 改用 CLIM API；`SURFACE-REFRESH-EVENT`/pending **先
  并存**，等 worker/frame 两条路都走队列、像素/记录数/p95 等价后再删。
- 补 paint lock 场景：frame flush 与 worker 流式直接画同一 surface 时持同一把锁；
  不跨 pane 嵌套。
- **不碰 caret 记录结构**；`check-caret-records`/`check-caret-roles` 在这一片仍是
  existing 不变量，CG6.3 才改写。

**退出**：`check-clim-repaint-contract` + `check-clim-damage` 绿；
`check-repaint-idempotence`、`check-paint-concurrency`、`check-chat-caret-repaint`
不回归；旧/新像素、record 数、p95 等价；worker 0 次直接 `medium-draw-*`。

### CG6.2 projection-pane（2–3 天；泛型 1 天先落）

**做**：

- **先落泛型**：`toolkits/clim/panes/projection.lisp` 的 `defgeneric` +
  `projection-pane-mixin` + fake list view；不实现 document 几何。
- `document-surface-pane` 继承 mixin，方法体只转发到 `document-focus-view`；
  `document-focus-view` 的几何实现由 UC1.6 在同一窗口之后补（或并行，
  但文件分开）。
- 处理 revision 相同/不同、layout 失效、ensure-visible、scroll 返回量。
- 不改 `redisplay` 公共语义；普通 pane 继续走现有 incremental redisplay。

**退出**：`check-clim-projection`（fake view）绿；CLIM 侧无 document 类型；
`check-projection-total` **不要求本片绿**，它随 UC1.6 转绿；`document-focus-view`
是唯一几何实现者，`document-surface-pane` 无第二套缓存/hit-test。

### CG6.3 decoration（2–3 天；UC1.6 之后）

**做**：

- 新增 `toolkits/clim/extended-output/decoration.lisp`。
- caret/selection/preedit 改 decoration；document IME 改自动锚点。
- 删 pane 私有 caret/mark 绘制；`document-surface-caret-*` 只留几何。
- **改写** `check-caret-records`/`check-caret-roles`：从“history 里一条 caret”
  改成“content history 0 条 caret，decoration 层恰好一条 role”。
- 更新 `AGENTS.md` 调试段、`caret.md` 的 display-truth 口径：content history +
  decoration layer，不是单棵 history。
- CG4.3 的 floating overlay adapter 不动；`overlay-pane` 仍是独立 pane。

**退出**：`check-clim-decoration` 绿；改写后的 caret 探针绿；
`check-chat-caret-repaint`、`check-caret-point` 不回归；caret/selection 不进内容
history；无残影/空洞。

### CG6.4 interaction target（2–3 天；UC1.5/1.6 之后）

**做**：

- 新增 `toolkits/clim/extended-input/interaction.lisp`。
- `projection-hit-test` + target gesture；presentation 优先级规则；`:passthrough`。
- document/table/formula 的命中改为 target；链接/块继续 presentation。几何仍由
  UC1.6 的 `document-focus-view` 提供，本片只改分派。

**退出**：`check-clim-interaction` 绿；`check-pointer-coverage`、
`check-table-cell-up-down` 不回归；`check-formula-navigable` 待 UC1.5 建后复跑；
一条命中/分派路径；文本里的链接优先级有专项测试。

### CG6.5 focus routing（2 天；CLIM API only）

**做**：

- CLIM 公共 `activate-sheet-input-focus`/`deactivate`/`current-input-focus`；
  基于现有 `stream-set-input-focus`/`with-input-focus`；线程安全。
- 测试 API 契约；写消费说明（谁在什么时机调）。
- **不直接改 eikonal focus 文件**：`activate-binding`/pane activate/事务 apply
  的调用点归 FM4 F4.4/F4.6；FM4 调本 API 并把 port 写点收到 ≤3。

**退出**：CLIM API 测试绿；CLIM 侧无 eikonal focus 类型；消费说明落进
`clim-foundation.md`；`check-focus-port-writes ≤3` 是 **FM4 的退出判据**，
CG6.5 只提供 API，不认领该数字。

### CG6.6 清理、文档与 presentation 有效性（2 天）

**做**：

- 删旧 wrapper/`SURFACE-REFRESH-EVENT`/pending；确认只有一条 damage 队列。
- 更新 `clim-capabilities.md`/`clim-foundation.md`/`focus-model.md`/
  `model-and-interaction.md`/`caret.md` 的 CLIM 分工段。
- presentation 有效性按 §4.6 选择“重录”或加 revision；只做一种。
- 消费者扫描；`make pin`；CLIM test + eikonal `make smoke`。

**退出**：一条 damage/repaint/decoration/target/focus API 路径；CLIM 零 eikonal
domain 引用；eikonal GUI 零 medium/clip 内部调用；探针全绿或已记账；活窗 L3 完成。

### 里程碑与依赖

- **M0（CG6.0 + CG6.1，3–5 天）**：边界/基线/唯一 damage 队列可用；
  **UC1.7 可以在 CG6.1 之后接**，不必等 6.2/6.3。
- **M1（CG6.2 泛型，1 天 + 生命周期 1–2 天）**：projection 泛型先落；
  **UC1.6 可在泛型落地后并行写几何 adapter**。
- **M2（CG6.3）**：decoration；在 UC1.6 之后，避免 caret 文件两写。
- **M3（CG6.4/6.5）**：位置交互与焦点路由 API；分别等 UC1.5/1.6 与 FM4 binding。
- **M4（CG6.6）**：清理与文档。

依赖（不是一条硬串行链）：

- CG6.0 可立即开；CG6.1 与 UC1.3/1.4 文件不重叠，可并行。
- CG6.2 泛型先落；UC1.6 依赖泛型，不依赖 6.2 的完整生命周期。
- CG6.3 依赖 CG6.1/6.2 + UC1.6；CG6.4 依赖 CG6.2 + UC1.5 的命中几何
  （UC1.6 交付）。
- CG6.5 只依赖 CG6.2；API 可先落，FM4 再接调用点。
- UC1.7 等 CG6.1；UC1.8 等 FM4 F4.1/F4.5 + CG6.5 API。

### 探针台账（四类，不要混写）

| 类别 | 探针 | 说明 |
| --- | --- | --- |
| existing（CG6 前就有） | `check-repaint-idempotence`、`check-caret-records`、`check-caret-roles`、`check-chat-caret-repaint`、`check-paint-concurrency`、`check-projection-total`、`check-pointer-coverage`、`check-table-cell-up-down`、`check-focus-port-writes`、`check-multi-frame-focus`、`check-focus-pane-manager` | `check-caret-records`/`check-caret-roles` 在 CG6.3 被**改写**，不是永久回归 |
| new（CG6 建） | `check-clim-boundary.py`、`check-clim-repaint-contract`、`check-clim-damage`、`check-clim-projection`、`check-clim-decoration`、`check-clim-interaction` | 前三个在 CG6.0/6.1，后三个随对应切片 |
| 其他任务建 | `check-cursor-damage`（UC1.7）、`check-formula-navigable`（UC1.5）、`check-focus-binding`（UC1.8）、`check-focus-modal-layer`（FM4） | CG6 只引用，不写成“现有绿” |
| 不存在的名字 | `check-focus-pane`、`check-focus-modal` | 实际用 `check-focus-pane-manager` / FM4 新 `check-focus-modal-layer` |

## 7. 验收判据（硬）

1. **CLIM 通用**：`eikonal.clim` 零 `eikonal.document|focus|typesetting` 引用；
   fake list view 只用 CLIM 的 projection/damage/decoration 能跑。
2. **eikonal 变薄**：GUI 层零 `medium-clipping-region` / `with-sheet-medium` /
   `SURFACE-REFRESH-EVENT`（adapter 的公开宏除外）。
3. **一个机制一个写者**：`queue-repaint` 是唯一队列；repaint、decoration 层序、
   focus 路由 API 各一条。没有第五个重画入口，也没有第二套 port 写点。
4. **纯层不变**：`eikonal.focus` 仍 `:depends-on ()`；`location`/`cursor` 类型没搬进
   CLIM；CLIM 不新增 document/focus 类型。
5. **视觉**：caret 移动、选区拖选、滚动、IME preedit、decoration 叠加 5 个场景
   old/new 像素等价；无残影/空洞/闪烁。
6. **性能**：p95 **不劣于当前 + 噪声**（同场景三次取中位，不用 2× 兜底）；
   damage 面积不升；record 数不升；CG5 的段落复用不退化。
7. **回归**：`check-caret-point`、`check-repaint-idempotence`、
   `check-paint-concurrency`、`check-chat-caret-repaint`、
   `check-projection-total`（随 UC1.6）、`check-pointer-coverage` 不回归。
   `check-caret-records`/`check-caret-roles` 是**改写**项，不是不回归项；
   `check-cursor-damage`/`check-formula-navigable`/`check-focus-binding`/
   `check-focus-modal-layer` 由 UC1/FM4 建，CG6 只引用。
8. **跨仓**：CLIM test + eikonal `make test`/`make smoke`；`make pin` 记录新的
   `eikonal.clim` HEAD；CLIM 的 pin 与 eikonal 的 pin 同一次提交更新。
9. **活窗 L3**：冷启动 + 真实按键/点击，跑 caret 移动、拖选、滚动、IME preedit、
   decoration 叠加五场景；截图/像素 + `editor {op:"records"}` 记录数双证据。
   只有离屏探针不算 GUI 完成。
10. **文档**：display truth 改成 content history + decoration layer；
    `AGENTS.md` 调试段、`caret.md`、`clim-foundation.md` 同步；§0.1 ownership
    表与 UC1/FM4 三份任务页一致。

## 8. 风险与待决

1. **重绘回归**：现有 repaint 路径是踩坑踩出来的；搬进 CLIM 要逐行保行为，
   先做等价探针。不要按规范“重写得更干净”。
2. **`queue-repaint` 是既有契约**：它现在对 standard mixin 直接报错；实现它会
   影响其他 CLIM 应用。先跑 CLIM 自己的 test，再用 fake view/文档窗口验证。
3. **presentation 优先级**：文本里的链接可能被 target 抢走；用“target 携带
   presentation 时优先 translator”的规则，并加链接测试。
4. **线程/paint lock**：damage 队列可跨线程写，绘制仍只在 frame 线程；decoration
   变更也排队。frame flush 与聊天流式 worker 画同一 surface 时必须持同一把
   per-surface 锁；不要跨 pane 嵌套。2026-12-11 的崩溃/残影是这条的现场。
5. **record 策略**：`projection-pane` 默认 replay，document surface 可覆盖为 direct
   draw；不要强制统一，否则 CG5 的段落复用会退化。
6. **focus 两套**：CLIM input context 与 eikonal focus graph 不能合并；CG6.5 只提供
   CLIM 公共 API，FM4 改调用点。`*input-context*` 不改造成 focus graph。
7. **presentation stale**：对象 presentation 在编辑后可能悬空；先用“layout revision
   重录”，必要时再加 revision 槽。
8. **ASDF 加载顺序**：damage 在 silex/windowing；projection 在 panes；decoration 在
   extended-output；interaction 在 extended-input；先加文件、跑 CLIM test，再改 eikonal。
9. **scroll 所有权**：短期 eikonal 的 `view-state-scroll` 仍是期望值，CLIM 只提供
   `ensure-visible`/滚动机制；长期是否把 scroll 位置归 pane，另开窗口。
10. **decoration 实现**：record-backed 用于 replay/damage；热路径可 direct draw，
    但只有一个 owner；不要两套。floating `overlay-pane` 与 decoration 不合并。
11. **display truth 改写**：`check-caret-records`/`check-caret-roles` 从 history
    不变量改成 decoration 不变量；这是行为合同变化，必须在 CG6.3 结果里写明，
    不能悄悄放宽断言。
12. **ownership 漂移**：CG6/UC1/FM4 三份任务页共享 `document-surface-*`/
    `focus-*` 文件；任何一方改边界，必须同步另两份和 tasks/README，否则又会回到
    “两份文档各自定义同一机制”。
13. **不做通用布局引擎**：CLIM 只接 opaque position；layout 仍是 typesetting 的。
14. **无门禁**：探针红是信息，不阻断提交；但每片必须能红前绿后。

## 9. 拥有文件

> 开窗时按切片只改需要的文件；下面是预计范围，不是一次全改。
> 标 **read-only** 的文件属于 UC1/FM4，CG6 只通过 API/泛型消费，不直接改。

**CLIM（`eikonal.clim`）**

- `silex/windowing/damage.lisp`（新）、`silex/windowing/repaint.lisp`、
  `silex/windowing/sheets.lisp`、`silex/eikonal.silex.asd`
- `toolkits/clim/panes/projection.lisp`（新）、`stream-panes.lisp`、
  `construction.lisp`、`toolkits/clim/eikonal.clim.core.asd`
- `toolkits/clim/extended-output/decoration.lisp`（新）、`redisplay.lisp`、
  `toolkits/clim/extended-output/record-stream.lisp`、`protocol.lisp`
- `toolkits/clim/extended-input/interaction.lisp`（新）、`stream-input.lisp`、
  `protocol.lisp`
- `toolkits/clim/frames/public-api.lisp`（或新 `focus-public.lisp`）、
  `toolkits/clim/system/packages.lisp`
- `tests/damage/*`、`tests/decoration/*`、`tests/projection/*`、`tests/interaction/*`
  （新模块；或并入现有 `tests/` 子目录）

**eikonal（本仓，CG6 拥有）**

- `code/gui/clim-esa/document-surface-repaint.lisp`、`document-surface-paint.lisp`、
  `document-surface.lisp`（mixin/decoration hook 段）；`SURFACE-REFRESH-EVENT`
  定义在 `document-surface-paint.lisp`，不需要改 `gui-events.lisp`。
- `document-surface-caret.lisp`：**UC1.6 期间 read-only**；UC1.6 收口后由 CG6.3
  接管绘制段（几何段仍归 UC1）。交接写进两边结果，不并行改。
- `code/focus/*` **read-only**：不搬类型进 CLIM、不改 focus 模型
- `code/gui/clim-esa/document-focus-view.lisp` **read-only（UC1.6 拥有几何）**
- `code/gui/clim-esa/focus-pane-manager.lisp`、`focus-target.lisp`、
  `question-focus.lisp`、`isearch.lisp`、`code/smex/smex.lisp` **read-only（FM4 拥有
  调用点与 port 迁移）**；CG6.5 只交付 CLIM API，不改这些文件
- `dev/probes/check-clim-repaint-contract.lisp`、`check-clim-damage.lisp`、
  `check-clim-projection.lisp`、`check-clim-decoration.lisp`、
  `check-clim-interaction.lisp`、`check-clim-boundary.py`（新）
- 本文件、[tasks/README.md](README.md)、[../README.md](../README.md)、
  [../clim-foundation.md](../clim-foundation.md)、[clim-capabilities.md](../../../eikonal.clim/documentation/clim-capabilities.md)、
  [../focus-model.md](../focus-model.md)、[../model-and-interaction.md](../model-and-interaction.md)、
  [../caret.md](../caret.md)、[../../AGENTS.md](../../AGENTS.md)（只改 display-truth
  调试段）、[../../CHANGELOG.md](../../CHANGELOG.md)

**跨仓**

- `eikonal.clim` 改完：跑其 test + eikonal `make smoke`；`make pin` 更新
  `dev/deps.sexp`；不要只改 eikonal 的 pin 而不改 CLIM。
- 与 UC1/FM4 共用的文件（`document-surface-*`、`focus-*`）按切片顺序开窗，
  同一时间只让一个窗口改；不并行改同一文件。

## 10. 结果（2026-12-12）

### 10.1 结论

**CG6 的 CLIM 运行时完成，eikonal 的 damage 路径已接入；三个 adapter 分片按
§0.1 ownership 留给 UC1.5/UC1.6，port 调用点留给 FM4。** 具体：

- **CG6.0**：ownership 表落进 [clim-foundation](../clim-foundation.md) §2.1 与
  [model-and-interaction](../model-and-interaction.md) §1.1；新增
  `dev/probes/check-clim-boundary.py`；fake list view 由
  `check-clim-projection.lisp` 承担；探针台账进 `dev/probes/README.md`。
- **CG6.1**：实现 `queue-repaint`（standard mixin）、`damage-sheet`、
  `repaint-sheet-region`、`repaint-region`、`flush-damage`、per-sheet paint lock；
  eikonal 的 `document-surface-repaint`/`document-window` 局域重画改为入 CLIM
  队列；旧的 `%call-with-pane-clip`/`%repaint-erase-region`/`%rect-with-margin` 删除。
- **CG6.2**：`projection-pane-mixin` + 8 个 projection 泛型 + 生命周期（revision
  缓存、resize 失效、ensure-visible 返回滚动量）；fake list view 18/0。
  eikonal adapter 已由 UC1.6 接上：`document-surface-pane` 继承 mixin，
  `document-focus-view` 是唯一几何实现者，`check-projection-total` 7/0。
- **CG6.3**：`decoration.lisp`：role 层序、旧/新 damage、content 先于 decoration、
  caret 自动 IME 锚点、`pane-decorations`/`note-decoration`/`clear-decoration`/
  `invalidate-decoration`/`set-pane-decorations`；与 floating `overlay-pane` 不合并。
  eikonal 已切换：caret/selection 进 decoration 层（selection under、caret over），
  content history 0 条 caret/selection；`check-caret-records` 16/0、
  `check-caret-roles` 13/0、`check-chat-caret-repaint` 14/0。
- **CG6.4**：`interaction.lisp`：opaque target、presentation 优先、`:passthrough`
  回落、pane 局部 region 的单坐标契约。eikonal 的 `projection-hit-test` 已返回
  target（value 是 focus cursor），指针按下走 `dispatch-interaction-target`；
  presentation 命中的 target 不会抢 translator。`check-interaction-target` 9/0。
- **CG6.5**：`activate-sheet-input-focus`/`deactivate-sheet-input-focus`/
  `current-input-focus`，port lock 内 read/modify/write，不改 `*input-context*`。
- **CG6.6（部分）**：删除 eikonal 的 `SURFACE-REFRESH-EVENT`/pending 表，worker
  整块刷新改走 damage `:ROLE :REFRESH`；eikonal GUI 的 `medium-clipping-region`
  与 `with-sheet-medium` 清零（改走 CLIM `with-drawing-clip`）；保留
  `make pin` 记录新 CLIM HEAD。

### 10.2 改动文件

CLIM（`eikonal.clim`）：

- 新增 `silex/windowing/damage.lisp`、`toolkits/clim/panes/projection.lisp`、
  `toolkits/clim/extended-output/decoration.lisp`、
  `toolkits/clim/extended-input/interaction.lisp`、
  `tests/clim-projection-runtime.lisp`。
- `silex/windowing/repaint.lisp`（删“Not implemented yet”的 standard mixin 方法）、
  `silex/eikonal.silex.asd`、`toolkits/clim/eikonal.clim.core.asd`、
  `eikonal.clim.asd`、`toolkits/clim/extended-output/record-stream.lisp`
  （recording stream 的 `repaint-region`/`repaint-sheet-region`）、
  `toolkits/clim/frames/public-api.lisp`、`silex/system/packages.lisp`。

eikonal（本仓）：

- `code/gui/clim-esa/document-surface-repaint.lisp`、`document-surface-paint.lisp`
  （paint lock → CLIM、composition clip → `with-drawing-clip`、删
  SURFACE-REFRESH-EVENT）、`chat/chat-composer.lisp`（decoration clip）、
  `document-window.lisp`（`repaint-region`）、`surface-packages.lisp`（删旧导出）。
- 新探针：`dev/probes/check-clim-boundary.py`、`check-clim-damage.lisp`、
  `check-clim-repaint-contract.lisp`、`check-clim-projection.lisp`、
  `check-clim-decoration.lisp`、`check-clim-interaction.lisp`、
  `check-clim-focus-api.lisp`；`dev/probes/README.md`、`run-all.sh`。
- UC1.6/1.7（adapter，不在本窗口）：`code/gui/clim-esa/document-focus-view.lisp`、
  `document-surface.lisp`（继承 projection mixin）、`eikonal.editor.asd`；
  本任务只消费它们。
- 文档：[../clim-foundation.md](../clim-foundation.md)、
  [../model-and-interaction.md](../model-and-interaction.md)、
  [../../AGENTS.md](../../AGENTS.md)（显示真相改成 content history + decoration
  layer）、`documentation/README.md`、[README.md](README.md)、本文件。
- `dev/deps.sexp`：`make pin` 更新 `eikonal.clim` HEAD。

### 10.3 跑过的命令与数字

- CLIM 自己的套件：`asdf:test-system "eikonal.clim/test"` → **2216/2216 通过**
  （新增 CG6 五个 fiveam 用例 23 项）；`eikonal.silex`/`eikonal.clim` 冷编译通过。
- eikonal：`make test` → 核心 **383/0**；document/typesetting/CLIM 套件
  475/0、6069/0、34/0、414/0；`make smoke` → **22/0**。
- 新探针：damage 12/0、repaint-contract 11/0、projection 18/0、decoration 10/0、
  interaction 11/0、focus-api 8/0、boundary 9/0、eikonal interaction-target 9/0。
- 回归探针：`check-caret-point` 17/0、`check-caret-records` 16/0、
  `check-caret-roles` 13/0、`check-chat-caret-repaint` 14/0、
  `check-paint-concurrency` 7/0、`check-repaint-idempotence` 6/0、
  `check-view-pointer` 8/0、`check-caret-cell-involution` 4/0、
  `check-caret-escape` 3/0、`check-multi-frame-focus` 10/0、
  `check-pointer-coverage` 73/0；`check-focus-port-writes.py --strict` 13 不增长。
- UC1.6/1.7 adapter：`check-projection-total` **7/0**、`check-cursor-single-truth`
  20/0、`check-selection-single-truth` 40/0、`check-cursor-damage` 11/0。
- 已知非 CG6 红（在 HEAD 基线也红，未算入本任务）：`check-block-click-translator`
  4/1、`check-typeset-highlight-record` 6/1。
- 边界计数：eikonal GUI `medium-clipping-region` **0**、`with-sheet-medium` **0**、
  `SURFACE-REFRESH-EVENT` **0**；port focus 直写 **10**（FM4 收口 ≤3）。
- `EIKONAL_RUN=0 ./run.sh` 构建通过（见提交记录）。
- **未跑**：活窗口 L3（本轮只有离屏 frame/探针；没有真实按键/截图）。

### 10.4 偏差与遗留

1. **CG6.6 未清项**：presentation 有效性（§4.6）未做（默认“layout revision 变化时
   重录”仍成立，但未加 revision 槽）；port 直写 10 仍归 FM4；`document-surface-refresh`
   的 worker 全量刷新现在走 damage `:ROLE :REFRESH`，与局部 damage 共用队列，但
   `document-surface-refresh-pending-p`/RD1 合并逻辑保留。
2. **L3 未做**：本会话只跑离屏探针；按 AGENTS「热装载 ≠ 冷启动」，不宣称活窗视觉
   验收。CG6.3 的像素等价目前由 `check-chat-caret-repaint`（14/0）与
   `check-repaint-idempotence`（6/0）覆盖，没有真实按键/截图。
3. **绘制入口仍是两处**：damage 走 eikonal 的 `repaint-region`，expose 走
   `projection-pane-mixin` 的 `handle-repaint`；两边最后都调
   `document-surface-display`，行为一致，但还不是“一个生命周期一个入口”。
4. **文档口径**：`AGENTS.md`、`caret.md`、`clim-foundation.md`、
   `model-and-interaction.md`、`clim-capabilities.md`、`CHANGELOG.md` 已改成
   content history + decoration layer；`editor {op:"records"}` 的
   `platform-ui-records-summary` 同时列 history 与 decoration。

### 10.5 给下一窗口

- **FM4 F4.4/F4.6**：把 port 直写改成 CG6.5 的三个 API，收口 ≤3。
- **CG6.6 收尾**：presentation 有效性选一种；活窗 L3 五场景。
- 可选：把 `projection-draw` 与 eikonal 的 `repaint-region` 再收成一条绘制入口；
  当前 damage 走 eikonal `repaint-region`、expose 走 projection mixin，两边都调
  `document-surface-display`，行为一致但仍是两处。

## 11. 相关

- CLIM 分工/所有权：[clim-foundation.md](../clim-foundation.md)
- CLIM fork 锁点与不跟上游：[clim-fork.md](../clim-fork.md)
- 焦点模型：[focus-model.md](../focus-model.md)、FM4 任务页
- document 模型：[document-model.md](../document-model.md)
- 光标/caret：[caret.md](../caret.md)
- 跨主题所有权：[model-and-interaction.md](../model-and-interaction.md)
- UC1 根基统一：[2026-12-12-UC1-document-cursor-projection.md](2026-12-12-UC1-document-cursor-projection.md)
- FM4 焦点上下文图：[2026-12-12-FM4-focus-context-graph.md](2026-12-12-FM4-focus-context-graph.md)
- 任务规则：[tasks/README.md](README.md)
- 不设门禁：[../no-gates.md](../no-gates.md)
