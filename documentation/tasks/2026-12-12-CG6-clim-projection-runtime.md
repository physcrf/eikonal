# CG6 CLIM 投影运行时：damage / overlay / interaction target（设计）

> 状态：**design（2026-12-12）**，未开工。拥有文件：本文件、
> [tasks/README.md](README.md)（只登记）、[../README.md](../README.md)（当前任务段）。
> 实现文件在开窗时按切片补进 §9。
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

- **四个通用机制收进 CLIM**：damage/局部重绘、projection-pane 生命周期、overlay
  role record、interaction target + focus routing。
- **presentation 不泛化**：它继续服务对象级交互（链接/块/公式/表格/菜单/`accept`）。
  caret/selection/position 走 **transient interaction target**，不进 output history。
- **`eikonal.focus` 保持纯层**：`location`/`cursor`/`damage-between`/`navigable` 不搬进
  CLIM；CLIM 只接收 opaque position 和 pane 坐标的 region。
- **一个机制一个写者**：damage 队列、repaint、overlay 层序、port focus 路由各有唯一
  入口；eikonal 不再保留第二套。
- **先做 damage，再做 projection/overlay，最后做 target/focus**；每片先红后绿，
  旧/新像素、record 数、p95 等价后再切。
- **不新增门禁**：探针按需跑；跨仓改完 `make pin` 并跑 CLIM 自己的 test + eikonal
  `make smoke`。

## 1. 现状：不是缺功能，是所有权错了

### 1.1 CLIM 侧

CLIM 已有 sheet/pane/frame、medium/clip/transform、output record/history/replay、
presentation/accept、input context、IME 扩展。缺的是“通用投影运行时”的粘合层：

- `repaint-sheet`/`dispatch-repaint` 是 expose/整块重绘语义，走 mirrored ancestor
  → `handle-repaint` → replay（[repaint.lisp:143](../../../eikonal.clim/silex/windowing/repaint.lisp#L143)）；
  没有 pane 级、cursor-delta 的小区域入口。
- 没有通用的 damage 队列/合并；`SURFACE-REFRESH-EVENT` 这类东西只能由应用自己写。
- 没有 overlay role 概念；caret/selection/preedit 只能各 pane 自己造 record、自己管
  层序和重画。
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
| [document-surface-paint.lisp:241](../../code/gui/clim-esa/document-surface-paint.lisp#L241) | 自己调 `note-text-input-position` | IME 锚点应由 caret overlay 自动触发 |
| `focus-pane-manager`/`question-focus`/`isearch`/`smex` | 直接写 `port-keyboard-input-focus` | 应经 CLIM 的公共 focus 激活 API |
| `document-focus-view` | 尚不存在；focus 投影协议零生产调用 | UC1.6 要建的 adapter 现在没有宿主 |

### 1.3 数字与边界（以探针输出为准）

- `eikonal.focus` 仍是 `:depends-on ()` 纯层（[eikonal.focus.asd:15](../../code/focus/eikonal.focus.asd#L15)）。
- `eikonal.clim` 当前零 `eikonal.document|focus|typesetting` 引用；方向是干净的，
  问题只在 **GUI 机制被应用层实现**。
- UC1 的静态基线：cursor 写点 28、port focus 写点 13、rederive 16、
  `check-cursor-reads` 72（GUI `gui-caret` 19）、`check-projection-total` 4/3 红；
  这些数字会随 UC1 切片变动，以任务页 §1.5 的探针为准。
- `note-text-input-position` 当前 2 个调用点：document surface 与 ask-form 字段；
  前者应改为 overlay 自动锚点，后者是 form 字段特例。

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
3. **overlay**：caret/selection/preedit 是 role overlay；CLIM 管层序、damage、IME
   锚点；overlay 不进内容 history。
4. **interaction target**：CLIM 提供 opaque target + gesture 分派；位置/范围/对象
   都能成为 target；presentation 仍服务对象命令。
5. **focus routing**：CLIM 提供公共、线程安全的 sheet/input focus 激活；eikonal 的
   `binding`/context graph 仍是模型真相。
6. **一个机制一个写者**：damage 队列、repaint、overlay、port focus 各只有一个入口。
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
        │  damage / overlay / interaction-target / focus routing
medium / output record / SDL2
```

### 3.1 状态所有权

| 状态 | 唯一归属 | 说明 |
| --- | --- | --- |
| document 节点/属性/revision | `eikonal.document` | 内容真相 |
| cursor/location/selection/goal/binding | `eikonal.focus` | 指针/焦点真相 |
| layout/box/gap 几何 | `eikonal.typesetting` | 投影几何来源 |
| geometry/damage 的**计算** | eikonal projection | 由 document/focus + layout 决定 |
| damage 队列/合并/repaint | `eikonal.clim` | 通用 GUI 机制 |
| overlay record/层序/IME 锚点 | `eikonal.clim` | 通用 GUI 机制；role 由应用给 |
| port/frame/sheet focus 路由 | `eikonal.clim` | 输入路由 |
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

### 4.1 damage：pane 级局部重绘

**新增** `silex/windowing/damage.lisp`（ASDF 放在 `repaint.lisp` 之后）。

```lisp
(defstruct damage
  region space revision role source)

(damage-sheet sheet region &key role revision erase)
(repaint-sheet-region sheet region &key erase)
(defgeneric repaint-region (sheet region))   ; 默认 replay history
(sheet-damage-region sheet)
(flush-damage frame)
```

行为要求：

- `damage-sheet` 可跨线程调用；只合并/排队，不直接画。
- 绘制仍只在 frame 线程；`flush-damage` 在 frame 线程消费。
- `repaint-sheet-region` 做：`with-sheet-medium` → clip → 擦底 → `with-output-buffered`
  → `:record nil` → `repaint-region`。**clip 必须在 `:record nil` 之后设**（现有
  `%CALL-WITH-PANE-CLIP` 的坑）。
- 保留现有 1px margin、右/下多一像素、背景取 `medium-background` 的行为。
- `repaint-region` 默认 replay history；document surface 可覆盖为 clipped draw。
- 不要在 `damage-sheet` 里调用 `medium-draw-*`；worker 只能排队。

**替换**：eikonal 的 `repaint-pane-rects`、`SURFACE-REFRESH-EVENT`、pending 标记。

**探针**：`check-clim-damage`（新）；`check-repaint-idempotence`、`check-caret-records`、
`check-paint-concurrency`；旧/新像素、record 数、p95 等价。

### 4.2 projection-pane：视图生命周期

**新增** `toolkits/clim/panes/projection.lisp`（放在 `stream-panes.lisp` 之后）。

```lisp
(defclass projection-pane-mixin () ())

(defgeneric projection-revision (pane))          ; opaque，CLIM 只比较
(defgeneric projection-layout (pane width height))
(defgeneric projection-content-region (pane))
(defgeneric projection-draw (pane region))
(defgeneric projection-hit-test (pane x y))
(defgeneric projection-position-region (pane position))
(defgeneric projection-ensure-visible (pane position))
```

集成规则：

- `redisplay`/`handle-repaint` 先比较 `projection-revision`：
  - 相同：复用 record，不重排。
  - 不同：`projection-layout` → 计算 damage → `damage-sheet`/`repaint-region`。
- `projection-layout` 由 width/height 触发；layout 自己的失效键仍归 eikonal。
- `projection-ensure-visible` 返回滚动量/锚点，不直接写 scroll。
- `projection-draw` 只在 `:record nil` 下被 `repaint-region` 调用；record 策略由
  pane 决定，默认 replay。
- 不要强制所有 pane 用 projection；普通 pane 继续走现有 `handle-repaint`。

**eikonal 对接**：`document-surface-pane` 继承 `projection-pane-mixin`；
`document-focus-view` 实现上述方法；`document-surface-repaint` 缩成薄 adapter。

**探针**：`check-clim-projection`（新，fake list view）；`check-projection-total`。

### 4.3 overlay：caret / selection / preedit

**新增** `toolkits/clim/extended-output/overlay.lisp`（放在 `redisplay.lisp` 之后）。

```lisp
(defclass display-role-mixin () ())   ; :content :selection :caret :preedit :hover :overlay
(defclass overlay-record (display-role-mixin ...) ...)

(note-overlay pane overlay)
(clear-overlay pane overlay)
(invalidate-overlay pane overlay)
(pane-overlays pane)
```

规则：

- overlay 不进内容 history；按 role 层序 replay。
- overlay 的 damage 只覆盖旧/新矩形；`damage-sheet` 不重画整页。
- caret overlay 移动时，CLIM 自动调 `note-text-input-position`（如果 pane 有
  `projection-caret-region`）；eikonal 不再自己调 document surface 的那一处。
- selection 多矩形由 overlay 自己管；`view-cursor-geometry` 的 `:selection` role
  映射到 overlay。
- overlay 不参与 `accept`；它不是 presentation。

**eikonal 对接**：caret/selection/preedit 改成 overlay；`document-surface-caret-*`
只保留几何计算；删 pane 私有 caret/mark 绘制。

**探针**：`check-clim-overlay`（新）；`check-caret-records`、`check-chat-caret-repaint`。

### 4.4 interaction target：位置/范围的交互入口

**新增** `toolkits/clim/extended-input/interaction.lisp`（放在 `stream-input.lisp` 之后）。

```lisp
(defstruct interaction-target
  type value region capabilities revision presentation)

(defgeneric projection-hit-test (pane x y))          ; -> target or nil
(defgeneric dispatch-target-gesture (pane target gesture))
```

规则：

- target 是瞬态的，不进 output history；按当前 layout 现算。
- target 可以携带一个可选 presentation；CLIM 路由优先级：
  1. target 有 presentation → presentation translator（链接/块/公式）；
  2. 否则 → `dispatch-target-gesture`（caret/cell/token/field）。
- `projection-hit-test` 由 pane 实现；CLIM 不猜位置类型。
- 没有 target 时回落到现有 presentation/pointer 路径，保持旧行为。

**eikonal 对接**：`document-surface-hit-test` 改成 `projection-hit-test`；
表格/公式命中返回 target；链接/块仍用 presentation。

**探针**：`check-clim-interaction`（新）；`check-pointer-coverage`、
`check-table-cell-up-down`、`check-formula-navigable`；特别测试“文本里的链接”优先级。

### 4.5 focus routing：只做 sheet/input 路由

**扩展** `toolkits/clim/frames/public-api.lisp`（或新增 `focus-public.lisp`）。

```lisp
(activate-sheet-input-focus sheet)
(deactivate-sheet-input-focus sheet)
(current-input-focus frame)
```

- 基于现有 `stream-set-input-focus` / `with-input-focus`；线程安全。
- **不要**改 `*input-context*` 的 presentation 语义；focus graph 仍在 eikonal。
- OS focus restore 保留 2 个显式写点，集中在 CLIM。

**eikonal 对接**：`activate-binding` 是唯一调用点；`focus-target` 只做 binding 的
只读投影；删 GUI 里直接写 `port-keyboard-input-focus` 的点。

**探针**：`check-focus-pane`、`check-focus-modal`、`check-multi-frame-focus`、
`check-focus-binding`；`check-focus-port-writes` 目标 ≤3。

### 4.6 presentation 有效性（可选，后置）

对象级 presentation 在 document 编辑后可能持有 stale 对象引用。优先级：

1. **默认**：layout revision 变化时重录对象 presentation；简单、可预测。
2. 如果重录成本太高，再给 `presentation` 加 `revision`/`valid-p` 槽。

**不要**给每个 gap 建 presentation；position 走 interaction target。

### 4.7 ASDF 与测试布局

- `silex/eikonal.silex.asd`：`windowing` 模块加 `damage`（在 `repaint` 之后）。
- `toolkits/clim/eikonal.clim.core.asd`：
  - `extended-output` 加 `overlay`（在 `redisplay` 之后）；
  - `panes` 加 `projection`（在 `stream-panes` 之后）；
  - `extended-input` 加 `interaction`（在 `stream-input` 之后）；
  - `frames` 的 `public-api` 加 focus 入口，或新增 `focus-public`。
- `eikonal.clim/test` 加 `damage`/`overlay`/`projection`/`interaction` 测试模块；
  先用 fake list view，不依赖 eikonal。
- 新文件先加进现有 module，不新开系统；依赖变复杂再拆 `eikonal.clim.projection`。

## 5. eikonal 对接

| 现有入口 | 新入口 | 切片 |
| --- | --- | --- |
| `repaint-pane-rects` / `SURFACE-REFRESH-EVENT` | `damage-sheet` / `repaint-sheet-region` | CG6.1 |
| `document-surface-repaint` 的 clip/erase/record | CLIM damage | CG6.1 |
| `document-focus-view`（新） | `projection-pane-mixin` 方法 | CG6.2 |
| `document-surface-caret-*` 私有绘制 | overlay role record | CG6.3 |
| `note-text-input-position`（document） | caret overlay 自动锚点 | CG6.3 |
| `document-surface-hit-test` | `projection-hit-test` | CG6.4 |
| `port-keyboard-input-focus` 直写 | `activate-sheet-input-focus` | CG6.5 |
| `document-record` 通用 translate/replay | CLIM history helper | CG6.6（可选） |

**record 策略**：`document-paragraph-record` 等 document 特定 record 类留在 eikonal；
CLIM 只提供通用 translate/replay/clip。不要为了“统一”把 document record 类搬进 CLIM。

**projection 方法**：`document-focus-view` 实现 `projection-revision` / `layout` /
`draw` / `hit-test` / `position-region` / `ensure-visible`；`eikonal.focus` 的
`view-location-geometry` 等纯层协议仍是真相，adapter 只做转换。

## 6. 切片（每片一个窗口/提交，先红后绿）

### CG6.0 边界、基线与 fake view（1–2 天）

**做**：

- 把 §3 的状态所有权表写进 [clim-foundation.md](../clim-foundation.md)（CLIM 侧）
  和 [model-and-interaction.md](../model-and-interaction.md)（跨层口径），不复制两份。
- 新增 `dev/probes/check-clim-boundary.py`：扫 eikonal GUI 的
  `medium-clipping-region` / `with-sheet-medium` / `setf port-keyboard-input-focus`；
  扫 CLIM 的 `eikonal.document|focus|typesetting` 引用。
- 新增 fake list view 夹具（10 行、可选行、一个 overlay）：只用 CLIM 的
  projection/damage/overlay 跑起来，证明 CLIM 仍然通用。
- 记录基线：重画入口、record 数、p95、port 写点。

**退出**：基线落盘；无产品代码改动；fake view 红/绿基线明确。

### CG6.1 damage（2–3 天）

**做**：

- 新增 `silex/windowing/damage.lisp`；逐行搬 `repaint-pane-rects` 的行为。
- `document-surface-repaint` 改用 CLIM API；删 `SURFACE-REFRESH-EVENT`/pending。
- 保留旧函数为 wrapper，直到像素/记录数/p95 等价。

**退出**：一条 damage 路径；`check-clim-damage` 绿；`check-repaint-idempotence`、
`check-caret-records`、`check-paint-concurrency` 不回归；旧/新像素等价。

### CG6.2 projection-pane（3–4 天）

**做**：

- 新增 `toolkits/clim/panes/projection.lisp`；`document-surface-pane` 继承。
- `document-focus-view` 实现 projection 方法；`document-surface-repaint` 缩薄。
- 处理 revision 相同/不同、layout 失效、ensure-visible、scroll 返回量。

**退出**：`check-clim-projection`（fake view）绿；`check-projection-total` 绿；
GUI caret/hit/scroll 走 projection 方法；无第二几何入口。

### CG6.3 overlay（2–3 天）

**做**：

- 新增 `toolkits/clim/extended-output/overlay.lisp`。
- caret/selection/preedit 改 overlay；document IME 改自动锚点。
- 删 pane 私有 caret/mark 绘制；`document-surface-caret-*` 只留几何。

**退出**：`check-clim-overlay` 绿；caret/selection 不进内容 history；
`check-caret-records`、`check-chat-caret-repaint` 不回归。

### CG6.4 interaction target（2–3 天）

**做**：

- 新增 `toolkits/clim/extended-input/interaction.lisp`。
- `projection-hit-test` + target gesture；presentation 优先级规则。
- document/table/formula 的命中改为 target；链接/块继续 presentation。

**退出**：`check-clim-interaction` 绿；`check-pointer-coverage`、
`check-table-cell-up-down`、`check-formula-navigable` 不回归；一条命中路径。

### CG6.5 focus routing（2 天）

**做**：

- CLIM 公共 `activate-sheet-input-focus`/`deactivate`/`current-input-focus`。
- eikonal `activate-binding` 改成唯一调用点；删 GUI 直写 port focus。

**退出**：`check-focus-port-writes` ≤3；`check-focus-pane`/`check-focus-modal`/
`check-multi-frame-focus`/`check-focus-binding` 绿；OS restore 保留 2 个显式点。

### CG6.6 清理、文档与 presentation 有效性（2 天）

**做**：

- 删旧 wrapper；更新 `clim-capabilities.md`/`clim-foundation.md`/`focus-model.md`/
  `model-and-interaction.md`/`caret.md` 的 CLIM 分工段。
- presentation 有效性按 §4.6 选择“重录”或加 revision；只做一种。
- 消费者扫描；`make pin`；CLIM test + eikonal `make smoke`。

**退出**：一条 damage/repaint/overlay/target/focus 路径；CLIM 零 eikonal domain 引用；
eikonal GUI 零 medium/clip 内部调用；探针全绿或已记账。

### 里程碑与依赖

- **M1（CG6.1–6.3）**：投影运行时可用；UC1.6/1.7 可以接。
- **M2（CG6.4–6.5）**：位置交互与焦点路由可用；UC1.5/1.8 可以接。
- **M3（CG6.6）**：清理与文档。

依赖：

- CG6.0 可立即开；CG6.1/6.2 可与 UC1.3/1.4 并行（文件不重叠）。
- CG6.3 依赖 CG6.1/6.2。
- CG6.4 依赖 CG6.2 + UC1.5 的 pointer coverage。
- CG6.5 依赖 CG6.2 + FM4 的 binding 形态；API 可先做。
- UC1.6/1.7 等 CG6.1–6.3；UC1.8 等 CG6.5。

## 7. 验收判据（硬）

1. **CLIM 通用**：`eikonal.clim` 零 `eikonal.document|focus|typesetting` 引用；
   fake list view 只用 CLIM 的 projection/damage/overlay 能跑。
2. **eikonal 变薄**：GUI 层零 `medium-clipping-region` / `with-sheet-medium` /
   `SURFACE-REFRESH-EVENT`（adapter 的公开宏除外）。
3. **一个机制一个写者**：damage 队列、repaint、overlay 层序、port focus 各一条。
4. **纯层不变**：`eikonal.focus` 仍 `:depends-on ()`；`location`/`cursor` 类型没搬进 CLIM。
5. **视觉**：caret 移动、选区拖选、滚动、IME preedit、overlay 叠加 5 个场景
   old/new 像素等价；无残影/闪烁。
6. **性能**：p95 不劣于当前 2×；damage 面积不升；record 数不升。
7. **回归**：`check-caret-point`、`check-caret-records`、`check-repaint-idempotence`、
   `check-paint-concurrency`、`check-cursor-damage`、`check-projection-total`、
   `check-pointer-coverage`、`check-focus-port-writes` 不回归。
8. **跨仓**：CLIM test + eikonal `make test`/`make smoke`；`make pin` 记录新的
   `eikonal.clim` HEAD。

## 8. 风险与待决

1. **重绘回归**：现有 repaint 路径是踩坑踩出来的；搬进 CLIM 要逐行保行为，
   先做等价探针。不要按规范“重写得更干净”。
2. **presentation 优先级**：文本里的链接可能被 target 抢走；用“target 携带
   presentation 时优先 translator”的规则，并加链接测试。
3. **线程**：damage 队列可跨线程写，绘制仍只在 frame 线程；overlay 变更也排队。
4. **record 策略**：`projection-pane` 默认 replay，document surface 可覆盖为 direct
   draw；不要强制统一，否则 CG5 的段落复用会退化。
5. **focus 两套**：CLIM input context 与 eikonal focus graph 不能合并；只通过
   `activate-binding` 桥接。`*input-context*` 不改造成 focus graph。
6. **presentation stale**：对象 presentation 在编辑后可能悬空；先用“layout revision
   重录”，必要时再加 revision 槽。
7. **ASDF 加载顺序**：damage 在 silex/windowing；projection 在 panes；overlay 在
   extended-output；interaction 在 extended-input；先加文件、跑 CLIM test，再改 eikonal。
8. **scroll 所有权**：短期 eikonal 的 `view-state-scroll` 仍是期望值，CLIM 只提供
   `ensure-visible`/滚动机制；长期是否把 scroll 位置归 pane，另开窗口。
9. **overlay 实现**：record-backed 用于 replay/damage；热路径可 direct draw，但只有
   一个 owner；不要两套。
10. **不做通用布局引擎**：CLIM 只接 opaque position；layout 仍是 typesetting 的。
11. **无门禁**：探针红是信息，不阻断提交；但每片必须能红前绿后。

## 9. 拥有文件

> 开窗时按切片只改需要的文件；下面是预计范围，不是一次全改。

**CLIM（`eikonal.clim`）**

- `silex/windowing/damage.lisp`（新）、`silex/windowing/repaint.lisp`、
  `silex/windowing/sheets.lisp`、`silex/windowing/record-stream.lisp`、
  `silex/eikonal.silex.asd`
- `toolkits/clim/panes/projection.lisp`（新）、`stream-panes.lisp`、
  `construction.lisp`、`toolkits/clim/eikonal.clim.core.asd`
- `toolkits/clim/extended-output/overlay.lisp`（新）、`redisplay.lisp`、
  `record-stream.lisp`、`protocol.lisp`
- `toolkits/clim/extended-input/interaction.lisp`（新）、`stream-input.lisp`、
  `protocol.lisp`
- `toolkits/clim/frames/public-api.lisp`（或新 `focus-public.lisp`）、
  `toolkits/clim/system/packages.lisp`
- `tests/damage/*`、`tests/overlay/*`、`tests/projection/*`、`tests/interaction/*`
  （新模块；或并入现有 `tests/` 子目录）

**eikonal（本仓）**

- `code/gui/clim-esa/document-surface-repaint.lisp`、`document-surface-paint.lisp`、
  `document-surface.lisp`、`document-surface-hit-test.lisp`、
  `document-surface-caret.lisp`、`document-focus-view.lisp`（新）、
  `focus-pane-manager.lisp`、`focus-target.lisp`、`gui-events.lisp`、
  `question-focus.lisp`、`isearch.lisp`、`code/smex/smex.lisp`
- `code/focus/*`（只读/少量适配，不搬类型进 CLIM）
- `dev/probes/check-clim-damage.lisp`、`check-clim-projection.lisp`、
  `check-clim-overlay.lisp`、`check-clim-interaction.lisp`、
  `check-clim-boundary.py`（新）
- 本文件、[tasks/README.md](README.md)、[../README.md](../README.md)、
  [../clim-foundation.md](../clim-foundation.md)、[clim-capabilities.md](../../../eikonal.clim/documentation/clim-capabilities.md)、
  [../focus-model.md](../focus-model.md)、[../model-and-interaction.md](../model-and-interaction.md)、
  [../caret.md](../caret.md)、[../../CHANGELOG.md](../../CHANGELOG.md)

**跨仓**

- `eikonal.clim` 改完：跑其 test + eikonal `make smoke`；`make pin` 更新
  `dev/deps.sexp`；不要只改 eikonal 的 pin 而不改 CLIM。

## 10. 结果（待填）

> 每片完成后填：改了哪些文件、跑过哪些命令、数字、偏差、遗留。
> 未开工前保持空。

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
