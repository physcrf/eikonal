# UC1 光标/选区单一真相：统一 cursor、selection 与投影（设计）

> 状态：**design（2026-12-12）**，未开工。拥有文件：本文件、
> [tasks/README.md](README.md)（只登记）、[../README.md](../README.md)（当前任务段）。
> 实现文件在开窗时按切片补进 §7。
>
> 本文拥有：UC1 的目标、切片、验收判据与拥有文件。**不拥有**：
> [focus-model.md](../focus-model.md) 拥有 L0–L3 合同；
> [caret.md](../caret.md) 拥有 caret cell 与移动总函数；
> [document-model.md](../document-model.md) 拥有位置/缝隙规范；
> [interaction-state.md](../interaction-state.md) 拥有 Esc/owner；
> [clim-foundation.md](../clim-foundation.md) 拥有 output record/绘制所有权。
> 本文只引用，不复制。
>
> 这是 DC1（纯层运动基底）之后的**真统一**任务，不是再抽一层适配器。
> DC1 解决的是“怎么动”；UC1 解决的是“谁是 cursor、选区归谁、投影/命中/重画
> 走哪条路、焦点绑定归谁”。

## 0. 为什么现在做

DC1 之后，运动语义已经统一：`document-motion` 一个引擎，`edit:move` 与
`eikonal.focus:navigable-*` 都只是适配器；GUI 的 word/paragraph 也走它。
但 2026-12-12 的代码事实是：**同一个文档指针仍有多个对象、多个状态、多个入口**。

| 状态/入口 | 位置 | 现状 | 为什么是分叉 |
| --- | --- | --- | --- |
| `edit:document-cursor` | [document-cursor.lisp:42](../../code/buffer/storage/document-cursor.lisp#L42) | 只有 `document` + `position`；不是 `focus:cursor` | 与 view cursor 两个类，靠 line/column 同步 |
| `focus:text-cursor` | [types.lisp:119](../../code/focus/types.lisp#L119) | `location` + `anchor` + `marks`；session 的 view cursor | 文档选区不用它的 anchor/marks |
| `view-state` caret cache | [document-session.lisp:76](../../code/base/document-session.lisp#L76) | `%caret-cache`；cursor 创建前回落 | 与 cursor 两份状态 |
| session selection | [document-session.lisp:80](../../code/base/document-session.lisp#L80) | `%selection`（document range） | 与 cursor anchor 两份选区 |
| session mark | [document-session.lisp:87](../../code/base/document-session.lisp#L87) | `%mark`（锚点） | 第三个选区写点 |
| pane mark | [document-surface.lisp:202](../../code/gui/clim-esa/document-surface.lisp#L202) | surface 自己的 mark | 与 session/site 不共享 |
| site mark / active / stack | [site.lisp:70](../../text-editing/code/site.lisp#L70) | buffer/line view 的 mark | 第四个选区写点 |
| focus projection | [projection.lisp](../../code/focus/projection.lisp) | `view-location-geometry`/`damage-between` 只在 tests/probes | GUI 仍用 typesetting 几何 + CLIM record |
| focus hit-test | [types.lisp:341](../../code/focus/types.lisp#L341) | 默认 NIL；GUI 另有 `document-surface-cursor-at-pixel` | 两种命中入口 |
| math 方向键 | [document-surface-command-table.lisp:88](../../code/gui/clim-esa/document-surface-command-table.lisp#L88) | `inline-object-move` | 表格 Tab 走 focus，公式不走 |
| port focus | `gui-events`/`gui-layout`/`question-focus`/`isearch`/`smex` | 13 个写点 | 不是 `activate-binding` 单入口 |
| line/column 定位 | 18 个文件、28 个调用点 | `edit:move-cursor-to-line` | 第二条定位 API |

直接后果：

- 同一个文本 buffer 在 GUI 里同时有 `edit:point`（buffer cursor）与
  `session-focus-cursor`（view cursor）；`%session-sync-buffer-point` 用
  line/column 把 session 位置投影到 point。两个窗格各有一份 session cursor，
  但 buffer point 只有一份，谁是真光标取决于调用点。
- 选区至少有五个写点：site mark、pane mark、`view-state-mark`、
  `view-state-selection`、cursor anchor/marks。文档选区走 pane mark +
  `view-state-selection`；focus 的 anchor/marks 只在 question/picker 用。
- L3 投影/damage 是纯层合同，GUI 仍走 typesetting 几何 + CLIM record；
  `navigable-hit-test` 没有生产实现（只有默认 NIL 与 fake probe）。
- 单位集不一致：edit 10 个可用单位（page 显式 unsupported），focus 只暴露
  4 个；`:line` 在 edit 保留列、在 focus 到行首；parity 只覆盖 4 个单位且跑在
  纯层（GUI 的 WB1 provider 不在内）。
- 子环境输入路由不统一：表格 Tab 走 `navigable-focus-move`，数学方向键仍走
  `inline-object-move`；点击有 GUI 的 cursor 入口，但不是 `navigable-hit-test`。
- 主编辑焦点仍由 `focus-target` 解析（pane/owner/command-table 每次重算），
  `eikonal.focus:binding` 主要覆盖 modal；port focus 还有 13 个写点。

这不是“再补几个方法”的问题，而是**对象/状态所有权**没定。UC1 先把所有权
定死，再逐片迁移；不先定 owner 就动 mark/projection，只会把分叉挪个位置。

## 1. 目标与非目标

### 目标（硬）

1. **一个 cursor 类**：文档光标是 `eikonal.focus:text-cursor`；
   `edit:document-cursor` 只做兼容子类/别名，不再是第二套类。GUI 同一 session
   上 `session-focus-cursor` 与 `current-cursor` 返回同一个对象；`edit:point`
   只作为 headless/后台 fallback。
2. **一个 selection 真相**：cursor 的 `anchor` + `selection-active-p` 是唯一
   选区状态；`edit:site` 的 mark/active/stack、pane mark、`view-state-mark`、
   `view-state-selection` 全部是它的投影/兼容访问器，不能再独立写。
3. **一个投影/命中合同**：文档 view 实现 `view-location-geometry` /
   `view-cursor-geometry` / `view-cursor-at-point` / `navigable-hit-test` /
   `damage-between`；GUI 的光标几何、点击命中、IME 锚点、caret/selection
   damage 都走这条入口，重复入口删除或降为内部实现。
4. **单位 parity**：focus 的 `navigable-*` 覆盖 edit 的全部可用单位（page
   显式 unsupported）；`:line` 只有一种语义；parity 探针覆盖全部单位，
   纯层 + GUI provider 两种上下文都跑。
5. **子环境单入口**：表格/公式/只读输出的移动、Tab、点击都走
   `navigable-focus-move` / `navigable-hit-test`；`inline-object-move` 只作为
   公式内部实现，不再是并行的焦点路由。
6. **一个焦点绑定**：主编辑焦点是 `eikonal.focus:binding`；`focus-target`
   变成它的只读投影；port focus 写点收敛到 `activate-binding` + OS restore
   两类。
7. **静态棘轮只降不升**：`check-cursor-writes` GUI 0 直接调用（仅 1 个 goto-line 适配器；总 ≤5）、
   `check-focus-port-writes` ≤3、`check-focus-rederive` ≤5（framework 1 + fallback 2 + 2 显式入口）。

### 非目标

- 不重写 `document-motion` 的单位语义（DC1 已定；只改适配器和 `:line` 的
  适配器语义）。
- 不改 document 节点树/位置代数（`path+offset` 缝隙、canonical）。
- 不改表格单元格/公式内部编辑引擎（单元格仍是一个段落；公式内部仍归
  math edit-state）；只统一外层 navigable/focus 路由。
- 不把 CLIM output record 换成自绘；record 仍是显示真相，UC1 只统一 damage
  的**输入**。
- 不做远程/MCP、完整 REPL、in-image 回滚、多用户/协作。
- 不在本任务里做聊天/工具输出的全部只读 focus（只留接口，单独开窗口）。
- 不新增门禁；验收仍按需探针 + 活窗 L3。

### 不变量

- 一个 view/session 恰好一个 live cursor；多窗格各自一个，不共享。
- 光标/选区/滚动/焦点不进 document。
- 位置是值；cursor 有身份；location 是快照；编辑后经 document 映射生成新位置。
- 子环境不写 port focus；只返回 `focus-move`/`focus-state`。
- 旧 API 至少保留一个发布周期；兼容层只能变薄，不能新增第二写点。

## 2. 设计决定

> 下面是规划决定（2026-12-12）。开窗前如无异议按此执行；§6 列了仍可改的
> 命名/顺序，不改方向。

### D1 一个 cursor 类，`document-cursor` 做兼容子类

- `eikonal.buffer:document-cursor` 改为 `eikonal.focus:text-cursor` 的子类；
  删掉 `%position`/`document` 槽，`document-cursor-document` 从
  `(location-navigable (cursor-location cursor))` 派生，
  `document-cursor-position` 读写 `cursor-location`（detached = location nil）。
- `eikonal.buffer-storage` 的 ASD 增加 `eikonal.focus` 依赖。方向是
  buffer-storage → focus，focus 仍纯层无依赖，不形成环。
- `edit:` 方法继续 specialize 在 `document-cursor` 上（兼容）；`focus:` 方法
  天然可用；新代码用 `focus:text-cursor`。
- `make-document-cursor` 保留；`session-focus-cursor` 改为造
  `document-cursor`（或 `text-cursor` + document navigable），不再造裸
  `text-cursor`。
- 理由：不必改 vendored 的 text-editing 协议，也不必让 focus 依赖 document；
  一个类、两套方法名，迁移期最短。

### D2 cursor 实例归 view/session；buffer point 是 headless fallback

- 每个 session 一个 live cursor（`view-state-focus-cursor`），由
  `session-focus-cursor` 创建/返回；GUI 的 `current-cursor` 对 surface 文档
  返回 session cursor，不再返回 `edit:point`。
- `text-buffer` 的 `edit:point` 保留为 buffer 的默认 cursor（headless/后台
  用），**不再由 session caret 同步**；删除 `%session-sync-buffer-point`。
  所有 view（surface/line view）的命令用 session cursor；只有没有 session 的
  headless/buffer 操作才用 buffer point。
- 同一 buffer 的两个窗格各有一个 cursor；A→B→A 恢复 cursor 身份和位置，
  不共享。
- 需要 `edit:point` 的旧代码（completion/indent/fragment-buffer）在 GUI 命令
  里改用 `current-cursor`；非 GUI 继续用 buffer point。静态审计防止新代码把
  `edit:point` 当 GUI caret。
- 明确：这不是“进程级单例光标”；多实例是合法的，**一个类 + 一个 view 一个
  实例**才是目标。

### D3 选区真相在 cursor：`anchor` + `selection-active-p`

- `eikonal.focus:cursor` 增加 `selection-active-p`（或 `anchor-active-p`）槽；
  `anchor` 是位置值，`marks` 保留给多选/问题框。
- `edit:site` 的 `mark`/`mark-active-p`：新增
  `eikonal.buffer:document-site`（`edit:site` 子类），`text-buffer-site` 造它；
  `edit:mark` 返回只读 mark cursor 视图（location = anchor），
  `(setf edit:mark)` 写 anchor；`mark-active-p` 读写 cursor 的 active 标志；
  `mark-stack` 留在 site（Emacs mark ring，不是选区真相）。
- `view-state-selection` 改成函数：由 cursor anchor+point 派生有序 range；
  `(setf view-state-selection)` 作为兼容 setter，写 anchor/point/active；
  删 `%selection` 槽。
- `view-state-mark` 改为 `cursor-anchor` 的兼容访问器；删 `%mark` 槽。
- pane `document-surface-mark` 改为 session cursor anchor 的兼容访问器；
  删 pane 槽。`drag-anchor` 只作为鼠标手势起点，不成为选区真相；拖选结束写
  cursor。
- `editor-edit-apply` 的 undo 快照改存 `(anchor active)`，恢复时写 cursor；
  不再存 range。
- 理由：选区是 cursor 的状态（Emacs mark + point），不是 view 的独立 range；
  range 是投影。

### D4 投影/命中合同：focus 协议是唯一入口

- 新增 `eikonal.editor.surface:document-focus-view`（GUI 层，每个
  pane/session 一个，缓存；**不放 base**，base 不依赖 typesetting/布局）
  实现：
  - `view-location-geometry`：位置 → `geometry-rect`（复用
    `document-surface-caret-rect` / typesetting metrics）；
  - `view-cursor-geometry`：cursor → 几何（含 selection rects）；
  - `view-cursor-at-point`：像素 → `text-cursor`（复用
    `document-surface-cursor-at-pixel` / `layout-gap-at-pixel`）；
  - `view-ensure-visible` / `view-scroll` / `view-preferred-cell`：薄适配
    现有滚动/目标列；
  - `navigable-hit-test`：document/table/formula 的像素命中 → `focus-move`；
    这些方法由 GUI 在 `eikonal.editor.surface` 里加到对应的 navigable 类上，
    base/纯层只保留无布局的默认 NIL。
- GUI 的 `document-surface-caret-rect` / `document-surface-cursor-at-pixel` /
  click 路径改为调用 `document-focus-view` 的协议方法；旧函数保留为内部实现
  或删除，不能成为第二入口。
- `damage-between` 产出 `(geometry-rect, revision)`；repaint 层把它映射成
  CLIM region/record 的 dirty 区，record replay 不变。先做等价探针，再切
  repaint。
- 理由：L3 不能只是 tests 里的合同；要么接进运行路径，要么删掉。UC1 选择
  接进去。

### D5 单位 parity：`:line` 用 edit 语义，`line-start` 另立

- `:line` 在 focus 和 edit 都表示“下一行同列（列夹到行宽）”，与
  `edit:line`/Emacs C-n 一致；focus 旧的“到行首”改成 `:line-start` 单位。
- `document` 的 `navigable-next/prev` 改成默认方法：把 keyword 映射到 edit
  单位，调 `document-position-move`；删除逐单位手写方法。
- `navigable-capabilities` 返回引擎支持的全部单位：
  `:character :word :line :line-start :semi-line :sentence :paragraph
  :buffer :semi-buffer :line-boundary :buffer-boundary`（page 不支持）。
- parity 探针覆盖全部可用单位 × 方向 × fixture；GUI 上下文额外跑 WB1
  provider 的词边界。
- 理由：同一个 `:line` 两个语义是当前 parity 探针里唯一显式钉住的差异；
  既然要真统一，就把它消掉。

### D6 子环境单入口

- `document-surface-focus-move` 扩展为表格/公式/只读输出的唯一移动入口；
  数学方向键不再先走 `inline-object-move`，而是 `navigable-focus-move
  :token/:subexpression`；`inline-object-move` 降为公式 navigable 的内部实现。
- 点击/拖选走 `navigable-hit-test`；表格 cell、公式 token、只读输出都返回
  `focus-move` + child navigable。
- 只读 session 在 `editor state :scope`/`navigable-capabilities` 里显式反映
  `:read-only`，移动/选择可用、编辑拒绝。
- 理由：DC1/FM2 已经证明子环境可以只做 scope 视图；剩下的是入口不唯一。

### D7 L2：主编辑焦点进 binding（最后一片，可拆 UC2）

- `focus-target` 改为 `eikonal.focus:binding` 的只读投影：pane/owner/
  command-table 从 active binding 派生；主编辑区的 pane 激活/切换创建/切换
  binding，而不是每次 `focus-target` 重算一套。
- `port-keyboard-input-focus` 写点收敛：`activate-binding`/`deactivate-binding`
  是唯一常规入口；OS focus restore 保留 2 个显式写点并标注。
- modal（isearch/question/smex/help）继续用同一个 binding 栈；`focus-target`
  不再有自己的 owner 栈。
- 理由：L2 是“焦点模型”的最后一块；不并进来，UC1 只能叫“cursor/selection
  统一”，不能叫“焦点模型统一”。如果进度紧张，这一片可拆成 UC2，但最终
  结论必须注明“L2 未统一”。

### D8 迁移与棘轮

- 旧 API 保留一个发布周期；兼容层只读或转发，不新增写点。
- 静态审计只降不升：cursor writes 28 → GUI 0 直接调用（仅 1 个 goto-line 适配器）/ 总 ≤5；port focus 13 → ≤3；
  rederive 16 → ≤5（framework 1 + fallback 2 + 2 显式入口）。
- 每片先红后绿；新探针进 `dev/probes/`，按依赖进 `make test` 或
  `make focus-acceptance`；不新增门禁。

## 3. 现状事实（2026-12-12 核对）

### 3.1 对象/状态表

| 对象/状态 | 类/槽 | 谁写 | 谁读 |
| --- | --- | --- | --- |
| buffer point | `document-cursor` 的 `%position` | `edit:move`、`move-cursor-to-line`、`%session-sync-buffer-point` | 模式行、补全、indent、line view |
| view cursor | `focus:text-cursor` 的 `location` | `session-set-caret`、`session-preview-caret`、isearch preview | display、hit-test、manager |
| caret cache | `%caret-cache` | `(setf view-state-caret)` | cursor 创建前的 getter |
| selection range | `%selection` | `document-surface-set-caret`、undo/redo | 绘制、kill/yank、region |
| session mark | `%mark` | `editor-edit-apply` 快照/恢复 | 同上 |
| pane mark | `document-surface-mark` | `document-surface-set-caret`/`set-mark`/click | 绘制、选区命令 |
| site mark | `edit:site` 的 `%mark` | marking/copying/delete-table | buffer/line view 命令 |
| focus anchor/marks | `focus:cursor` | `cursor-select`、question/picker | question/picker、pane restore |
| geometry/damage | `view-location-geometry`/`damage-between` | 无生产写点 | 仅 tests/probes |
| hit-test | `navigable-hit-test` | 无生产实现 | 仅 tests/probes |

### 3.2 数字（当前基线，以探针输出为准）

- `check-cursor-writes.py`：28 个 `move-cursor-to-line` 调用点（基线 28；
  GUI 目标 0 直接调用（仅 1 个 goto-line 适配器），总 ≤5）。
- `check-focus-port-writes.py`：13（binding 10 / legacy 1 / OS restore 2）。
- `check-focus-rederive.py`：16（esa-command 8 / completion 4 / fallback 2 /
  framework 1 / legacy 1）。
- `check-document-cursor-parity`：313/0，只覆盖 character/word/line/paragraph。
- `check-document-navigable`：26/0。
- `make test` 383/0、`test-fast` 414/0、`focus-acceptance` 23 probes、
  `smoke` 22/0（跑前重跑，以输出为准）。

### 3.3 现有探针覆盖

| 探针 | 覆盖 | UC1 需要补的 |
| --- | --- | --- |
| `check-cursor-motion` | edit 单位移动 | 与 focus 全单位 parity |
| `check-caret-point` | 像素/caret 一致 | 投影协议入口 |
| `check-caret-cell-involution` | caret cell 左右互逆 | 选区 anchor 单一真相 |
| `check-caret-records` | caret record 一条 | damage 来自 focus 协议 |
| `check-document-cursor-units` | 纯层 10 单位 | 类身份、GUI 上下文 |
| `check-document-cursor-parity` | 4 单位纯层 | 全单位 + provider |
| `check-document-navigable` | 4 单位 focus | 全单位 capabilities |
| `check-focus-pane`/`-modal`/`-environment` | manager/modal/scope | 主编辑 binding |
| `check-table-cell-up-down`/`check-formula-navigable` | 子环境 | 单入口路由 |
| `check-cursor-writes`/`-focus-port-writes`/`-focus-rederive` | 静态棘轮 | 新基线 |

## 4. 切片（每片一个窗口/提交，先红后绿）

**里程碑**（每片仍独立可回滚）：

- **M1（UC0–UC1.3）**：一个 cursor 类 + 一个 live cursor + 一个 selection
  真相；到此可以诚实地说“cursor/selection 单一真相”。
- **M2（UC1.4–UC1.7）**：投影/命中/damage + 全单位 parity + 子环境单入口；
  到此可以诚实地说“L1/L3 统一”。
- **M3（UC1.8–UC1.9）**：L2 binding + 清理；到此才能说“焦点模型统一”。
  M3 可拆 UC2，但最终结论必须注明 L2 是否统一。

### UC0 审计与红基线（0.5–1 天）

**做**：

- 新建 `dev/probes/check-cursor-single-truth.lisp`（红）：断言
  `document-cursor` 是 `focus:text-cursor`、GUI `current-cursor` 与
  `session-focus-cursor` 同一对象、`edit:point` 与 session cursor 同类、
  选区只有一个 anchor、投影/命中走协议。当前预期红，作为“统一前”证据。
- 新建 `dev/probes/check-selection-single-truth.lisp`、
  `dev/probes/check-cursor-projection.lisp` 的骨架（固定 seed/场景）。
- 静态清单：所有 cursor/selection/projection 写点、所有
  `move-cursor-to-line`/`setf view-state-caret`/`setf edit:point`/`setf mark`
  点；把结果写进本页 §3。
- 消费者扫描：`grep -rn 'document-cursor\|edit:point\|view-state-selection' ../eikonal.*`
  与 `grep -rn 'view-state-mark\|document-surface-mark' ../eikonal.*`，命中分
  「语料 / 生成器 / 测试 / 文档」处理；语料迁移按 AGENTS.md §0.2。
- 确认依赖方向：`eikonal.buffer-storage` → `eikonal.focus` 无环；
  text-editing 不改。
- 退出：红基线稳定；不修改产品代码。

### UC1.1 一个 cursor 类（2–3 天）

**做**：

- `document-cursor` 继承 `focus:text-cursor`；位置/文档访问器派生；
  `eikonal.buffer-storage` ASD 加 focus；`session-focus-cursor` 造
  `document-cursor`；`edit:make-buffer-point` 兼容。
- 处理 detached/clone/print/`cursor-buffer`/`cursor-line-number` 等方法在新
  类上的语义；`document-cursor-position` 的 setter 折 canonical。
- 改 ASD 后跑 `make systems` 重生成 [systems.md](../systems.md)（必要时
  `make index` 重生成 [project-index.sexp](../project-index.sexp)）。
- 探针：类身份、`edit:` 单位/编辑方法在新类上仍绿、`focus:navigable-*` 方法
  可用、`check-document-cursor-units`/parity/navigable 不回归。
- 退出：`(typep (edit:point buffer) 'eikonal.focus:text-cursor)`；
  `session-focus-cursor` 与 `edit:point` 同类；无 `NO-APPLICABLE-METHOD`。

### UC1.2 一个 live cursor（2 天）

**做**：

- GUI `current-cursor` 返回 session cursor；删除
  `%session-sync-buffer-point` 的 GUI 路径；把 GUI 命令里读 `edit:point` 的
  地方迁到 `current-cursor`；buffer point 只留 headless/后台。
- 处理 completion/indent/fragment-buffer/模式行：显式取 session cursor 或
  buffer fallback；不允许隐式混用。
- 探针：同 session 上 `session-focus-cursor`/`current-cursor` 同一对象；
  两个窗格同一 buffer 各自独立；A→B→A 恢复；后台 buffer 仍可编辑。
- 退出：GUI 0 个 `edit:point` caret 读点（静态审计）；pane/multi-frame
  探针绿。

### UC1.3 一个 selection 真相（3–4 天）

**做**：

- cursor 加 `selection-active-p`；`document-site` 投影 mark/active；
  `view-state-selection`/`view-state-mark`/pane mark 改成派生访问器；
  undo 快照改 anchor/active；`editor-edit-apply`/`copying`/`marking` 接线。
- 处理 `mark-stack`（保留为 site 的 ring）、`mark-active-p`（映射 active）、
  shift-click、region delete、kill/yank、isearch preview/commit。
- 探针：`check-selection-single-truth`（set-mark、region、shift-click、
  mark ring、delete region、kill/yank、undo/redo restore、isearch
  preview/commit）；`check-caret-point`/`check-caret-records` 不回归。
- 退出：所有 mark/selection 写点只剩 cursor 一处；选区行为与旧版逐项一致。

### UC1.4 投影几何（2–3 天）

**做**：

- `eikonal.editor.surface:document-focus-view` +
  `view-location-geometry`/`view-cursor-geometry`/`view-cursor-at-point`；
  document/table/formula 的 `navigable-hit-test`（GUI 方法）；
  GUI caret rect/IME/click 改走协议；旧入口降为内部或删除。
- 处理多 pane/只读/折叠/软换行/表格 cell/公式 token 的几何；缓存随 layout
  revision 失效。
- 探针：`check-cursor-projection`（caret rect == 旧 rect；hit-test == 旧
  position；IME 锚点 == caret rect；table/formula hit-test 命中具体
  cell/token）。
- 退出：GUI 0 个第二几何入口；像素/caret 探针全绿。

### UC1.5 damage/cursor-delta（2 天）

**做**：

- caret/selection repaint 用 `cursor-delta`/`damage-between` 产 dirty；
  CLIM region 映射；保留 record replay。
- 处理旧/新 metrics、selection 多矩形、滚动/clip、IME preedit、覆盖层。
- 探针：`check-repaint-idempotence` 6/0、`check-caret-records` 10/0、
  `check-chat-caret-repaint` 14/0、`check-paint-concurrency` 6/0；新
  `check-cursor-damage`（old/new rect 覆盖、selection 矩形、滚动/IME 不残留）。
- 退出：无残影/闪烁；damage 面积不升；p95 不劣于当前 2×。

### UC1.6 单位 parity（2 天）

**做**：

- 通用 document navigable；全单位 capabilities；`:line` 改列保留、
  `:line-start` 另立；parity 全单位 × 纯层/GUI provider。
- 处理 `:buffer`/`:semi-buffer`/`:buffer-boundary` 的端点语义、
  `:semi-line` 的行首/尾退化、`:page` 显式 unsupported。
- 探针：`check-document-cursor-parity` 扩到全部可用单位；
  `check-document-navigable` 更新；`:line-start` 回归。
- 退出：parity 全绿；无 `:line` 双语义；capabilities 与引擎一致。

### UC1.7 子环境单入口（2 天）

**做**：

- `document-surface-focus-move` 接管 math/table/read-only；
  `inline-object-move` 降为内部；点击走 `navigable-hit-test`；只读状态反映。
- 处理 Tab/Shift-Tab、公式方向键、表格最后一格退出、只读选择、点击落
  cell/token。
- 探针：`check-focus-environment`/`check-table-cell-up-down`/
  `check-formula-navigable`/`check-caret-escape`/`check-ask-form` 全绿；
  新 `check-child-focus-routing`。
- 退出：一个入口；数学方向键/表格 Tab/点击逐项一致；只读 session 可移动/
  选择不可编辑。

### UC1.8 L2 binding（3–4 天）

**做**：

- 主编辑 pane 激活创建/切换 binding；`focus-target` 变派生；port focus
  收敛；modal 栈复用。
- 处理 OS focus/minimize/restore、多 frame、分窗、临时窗口、help/overlay。
- 探针：`check-focus-pane`/`check-focus-modal`/`check-multi-frame-focus`/
  `check-focus-protocol`；新 `check-focus-binding`；OS focus restore。
- 退出：主编辑焦点是 binding；port writes ≤3；A→B→A、失焦/恢复、多 frame
  全绿。

### UC1.9 清理/文档/棘轮（1 天）

**做**：

- 删兼容壳/旧入口；更新 `focus-model.md`/`caret.md`/
  `interaction-state.md`/`model-and-interaction.md`；更新 queue/README/
  `CHANGELOG.md`；静态棘轮落新基线；本页 §8 写结果。
- 退出：`make test`/`test-fast`/`focus-acceptance`/`smoke` 全绿；活窗 L3
  矩阵跑完；无新增 style warning。

## 5. 验收判据（硬）

1. **类/身份**：`(typep (edit:point buffer) 'eikonal.focus:text-cursor)`；
   GUI 同 session 的 `session-focus-cursor` 与 `current-cursor` 是同一对象；
   两窗格同一 buffer 的 cursor 不是同一对象；无第二个**独立**文档 cursor 类
   （`document-cursor` 只是兼容子类，不新增状态/语义）。
2. **选区**：所有 mark/selection 写点只剩 cursor 的 anchor/active；site、
   pane、view-state 的访问器都是投影；set-mark、shift-click、region delete、
   kill/yank、undo/redo restore、isearch preview/commit 逐项一致。
3. **投影**：`view-location-geometry`/`view-cursor-geometry`/
   `view-cursor-at-point`/`navigable-hit-test`/`damage-between` 在 document
   view 有生产实现；GUI 0 个第二几何/命中入口；caret/IME/click/damage 走协议。
4. **单位**：edit 的 10 个可用单位在 focus 全部可用（page 显式
   unsupported）；`:line` 只有列保留语义，`:line-start` 是 focus 的派生单位、
   不计入 edit parity；parity 覆盖 10 个 edit 单位，纯层 + GUI provider 都绿。
5. **子环境**：表格/公式/只读输出的移动、Tab、点击走同一入口；数学方向键
   不再走 `inline-object-move` 的并行路由；只读 session 可移动/选择、拒绝编辑。
6. **L2**：主编辑焦点是 `binding`；`focus-target` 是只读投影；port focus
   写点 ≤3（1 常规 + 2 OS restore）。
7. **静态**：`check-cursor-writes` GUI 0 直接调用（仅 1 个 goto-line
   适配器）/ 总 ≤5；`check-focus-port-writes` ≤3；`check-focus-rederive`
   ≤5；直接 `setf view-state-caret` 只剩 session setter；GUI 不再读
   `edit:point` 当 caret。
8. **回归**：`make test` 383/0、`make test-fast` 414/0、`make focus-acceptance`
   23 probes、`make smoke` 22/0；`check-caret-point` 18/0、
   `check-caret-records` 10/0、`check-caret-cell-involution` 4/0、
   `check-document-navigable` 26/0、`check-document-cursor-parity` 全绿。
9. **活窗 L3**：XWayland + Mutter 冷启动，逐项跑左/右/上/下/词/段/Tab/
   公式/表格/点击/选区/IME/失焦恢复；截图与 `editor state` 证据按
   [no-gates.md](../no-gates.md) 口径入库。
10. **性能**：1MB 文档 10k 次移动，p95 不劣于 DC1 基线 2×；cursor 读不产生
    可观测分配热点；repaint p95 不升。

## 6. 风险与待决

1. **CLIM record damage**：把 `damage-between` 接进 repaint 是最大风险；可能
   出现残影/闪烁/IME 错位。缓解：UC1.4 先做几何等价，UC1.5 再切 damage；
   保留旧路径开关到活窗 L3 通过。
2. **text-editing 兼容**：不改 vendored `site` 核心，用 `document-site` 子类
   投影 mark；若必须改 text-editing，单独开窗口并跑其全部测试。
3. **多视图 cursor**：一个类多实例，容易把 buffer point 当 session cursor；
   用两窗格同 buffer 探针与静态审计卡住。
4. **选区/undo**：把 mark 搬到 cursor 后，undo/redo 的选区恢复、mark ring、
   shift-click 容易回归；UC1.3 必须有逐项对照。
5. **性能**：`session-focus-cursor` 每次读都造 location；统一后调用更多，
   可能增加分配。UC1.1 记录 p50/p95，必要时缓存 location 值。
6. **跨仓 math**：公式 navigable 在 `eikonal.math`；UC1.7 需要 pin 与跨仓
   探针，不能只改 eikonal。
7. **L2 binding**：OS focus/minimize/restore、多 frame、临时窗口回归风险高；
   可拆 UC2，但最终结论要注明 L2 是否统一。
8. **待决命名/顺序**：
   - `selection-active-p` vs `anchor-active-p`；
   - `:line-start` vs `:line-beginning`（`line-boundary` 已用于行首/尾）；
   - `edit:point` 的后台 fallback 是否允许保留一个 buffer cursor 实例；
   - UC1.8 是否拆 UC2（建议：先做 UC0–UC1.7，再决定）。

## 7. 拥有文件

> 开窗时按切片只改需要的文件；下面是预计范围，不是一次全改。

**纯层/协议**

- `code/focus/types.lisp`、`protocol.lisp`、`transaction.lisp`、
  `projection.lisp`、`manager.lisp`、`picker.lisp`、`packages.lisp`、
  `eikonal.focus.asd`、`tests.lisp`
- `code/buffer/storage/document-cursor.lisp`、`document-cursor-move.lisp`、
  `document-cursor-edit.lisp`、`document-motion.lisp`、`text-buffer.lisp`、
  `eikonal.buffer-storage.asd`、`code/buffer/packages.lisp`

**base/session**

- `code/base/document-session.lisp`、`document-session-edit.lisp`、
  `document-session-undo.lisp`、`document-focus-navigable.lisp`、
  `document-focus-scope.lisp`、`document-focus-table.lisp`、`packages.lisp`、
  `eikonal.base.asd`

**GUI**

- `code/gui/clim-esa/document-surface*.lisp`（caret/caret-paint/hit-test/
  repaint/selection/motion/command-table/table-navigation/inline-object）、
  `document-focus-view.lisp`（新）、`focus-target.lisp`、`gui-layout.lisp`、
  `gui-events.lisp`、`focus-pane-manager.lisp`、`focus-modal-manager.lisp`、
  `surface-packages.lisp`、`ask-form.lisp`、`isearch*.lisp`、
  `question-focus.lisp`
- `code/smex/smex.lisp`（port focus 收敛）
- 跨仓：`eikonal.math` 的 formula navigable（按 pin 协调）

**探针/文档**

- `dev/probes/check-cursor-single-truth.lisp`、
  `check-selection-single-truth.lisp`、`check-cursor-projection.lisp`、
  `check-cursor-damage.lisp`、`check-child-focus-routing.lisp`、
  `check-focus-binding.lisp`；扩展 `check-document-cursor-parity`/
  `check-document-navigable`/`check-caret-*`/`check-focus-*`
- 本文件、[tasks/README.md](README.md)、[../README.md](../README.md)、
  [../focus-model.md](../focus-model.md)、[../caret.md](../caret.md)、
  [../interaction-state.md](../interaction-state.md)、
  [../model-and-interaction.md](../model-and-interaction.md)、
  [../../CHANGELOG.md](../../CHANGELOG.md)

## 8. 结果（待填）

> 每片完成后填：改了哪些文件、跑过哪些命令、数字、偏差、遗留。
> 未开工前保持空。

## 9. 相关

- 前序：[DC1 document cursor 纯层运动](2026-12-12-DC1-document-cursor-pure-motion.md)
- 焦点合同：[focus-model.md](../focus-model.md)
- 光标/caret：[caret.md](../caret.md)
- 统一词汇/不变量：[model-and-interaction.md](../model-and-interaction.md)
- 位置/缝隙：[document-model.md](../document-model.md)
- 焦点/Esc/owner：[interaction-state.md](../interaction-state.md)
- 显示/记录：[clim-foundation.md](../clim-foundation.md)
- 任务规则：[tasks/README.md](README.md)
- 不设门禁：[no-gates.md](../no-gates.md)
