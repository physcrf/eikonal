# CP1 · CLIM presentation 脊柱：节点 → presentation + accept

> 状态：**completed**（2026-11-23）。P0 脊柱与 P1 accept 已落地并验证；P2 结构化文本
> / P3 公式 / P4 全量收口拆到后续 CP2/CP3 任务。归档于 2026-11-23。
>
> 依据：2026-11-23 关于「document 是 Lisp 对象序列，节点可以有 presentation」的讨论，
> 以及对 `document-surface` / `extended-command` / `eval-results` / `eikonal.clim`
> 的代码走查。相关：[architecture.md](../architecture.md) §2–§3、
> [document-model.md](../document-model.md)、[command-layer.md](../command-layer.md)、
> [eikonal.clim/README.md](../../../eikonal.clim/README.md)。

## 1. 问题

CLIM 的 presentation/accept 是这套纯 Lisp 编辑器最该用、但目前只用了一角的特性：

- **presentation 是「点状补丁」**：只有 inline object、block、chat message、help link
  有 presentation；节点级没有通用投影。块的对象是路径 vector，不是节点；命令里再解析。
- **画/记录分离**：`inline-object.lisp` 先画、再记一个不可见框；注释说明 record 不重放到
  图像。presentation 因此只是热区，不是显示模型。
- **accept 断了**：`extended-command.lisp` 明确绕开 `clim:accept`（迷你缓冲不是
  interactor，报 `The function COMMON-LISP:STREAM is undefined`），命令参数只能手读字符串。
- **结构化文本只有 block-path**：heading/list/table-cell/code/quote 没有类型化；
  右键/命令无法「指认一个单元格/标题」。
- **公式只有整对象**：subexpression/operator 没有 presentation；公式的结构操作只能靠
  键盘结构选区，不能「点一个子式当参数」。
- **Lisp 对象仍是文本**：`eval-results.lisp` 把结果格式化成字符串；backtrace/inspector
  也没有 presentation。纯 Lisp 项目最该做的 symbol/package/condition 对象界面没做。
- **output record / accepting-values / format-table / format-graph / drag-drop 全没用**。

结论：不是 document 模型不适合 presentation，而是缺一层「节点 → presentation」的通用
投影，以及 accept 这条输入路径。**document 仍是模型；presentation 是视图索引；record
不存进 document。**

### 1.1 边界：节点可以有 presentation，document 不是 presentation 序列

- 节点是 Lisp 对象，视图可以在绘制时为它创建 presentation；这是本任务要做的。
- presentation record 是 output history 里的视图快照：随窗口生灭、不可序列化、没有事务；
  document 要跨窗口、跨会话、可存盘、可 undo。把 record 当 document 的存储，等于把视图
  当模型，会在每次击键时重建/失效整条显示序列。
- 所以本任务的投影是**每次重画从 document/layout 重新生成 record**，不是把 record
  写回节点。

## 2. 目标（第一窗口的出口判据）

### P0 presentation 脊柱

1. `presentation-handle`：`(document path revision kind)`；`valid-p` / `resolve`；
   编辑/undo 后旧 handle 必须拒绝，不能改错对象。
2. `node-presentation-type` / `node-presentation-parameters` 协议：document 层只给
   kind/参数（CLIM-free），`eikonal.presentation` 映射到 CLIM 类型。
3. `present-node-segment`：paint 每个可见盒段时按节点 kind 记录 `:single-box`
   presentation；object = handle；粒度是块/单元格/链接，**不记录字符**。
4. 初始类型：`document-node` / `text-run` / `block` / `heading` / `table-cell` /
   `inline-object`；包可扩展。公式类型在 P3 加。
5. 性能：500 节公式/宽表的 record 数、帧开销、内存有数字；不破坏 3–6ms/键的编辑预算。
6. 测试：`check-presentation`（或并入现有审计）覆盖 type 映射、handle 失效、record 数。

### P1 accept（关键）

1. 一条 `accept-presentation`：pending type + 下一次点击返回 handle；键盘回落输入
   path/名字；Esc 取消；类型不匹配拒绝；候选高亮（不照搬 CLIM 默认高亮）。
2. `read-command-arguments` 遇到 presentation 类型走 accept；M-x 与 translator 调同一条命令。
3. 两个真实用例：`M-x describe-block` 点一个块（现有命令，验证 accept 路径）；
   `M-x table-insert-row` 点一个单元格（P1 新建，验证 typed arg）。公式子式的
   accept 留给 P3。
4. 验收：鼠标/键盘两条路同语义；undo 正常；stale handle 拒绝；不改变现有光标/选区行为。

## 3. 不做（本任务边界）

- 不把 document 做成 presentation 序列；record 不写进 document。
- 不 present 单个字符；caret 仍由 box + offset 算。
- 不替换 typesetting/undo/input editor；不为了 presentation 改排版模型。
- 不做 PDF/SVG 后端、不做完整 Lisp 对象 IDE、不做 accepting-values/table/graph——
  这些是后续任务（CP2/CP3）的候选，不在本窗口。
- 不改门禁策略；新增审计按现行 8 条核心门禁的判据决定是否进场。

## 4. 分阶段

- **P0 脊柱（第一窗口）**：新系统 `eikonal.presentation`（core，CLIM-free）+
  `eikonal.editor.base` 的 CLIM glue；handle/type/投影；`check-presentation`；
  性能数字。
- **P1 accept（第一窗口）**：`accept-presentation` 或 prompt pane；接入命令参数；
  两个用例；验收。
- **P2 结构化文本（另开窗口，CP2）**：heading/list-item/table-cell/code-block/quote/link
  类型与 translator；promote/demote/move/fold、indent/outdent、插删行/列/排序、
  language、open/edit；每个 translator 调 M-x 同一条命令。
- **P3 公式（另开窗口，CP3）**：`math-formula` / `formula-subexpression` /
  `formula-operator`；source box 记录；wrap/replace/copy/describe；accept 子式；
  caret 不变。
- **P4 收口**：status/README/CHANGELOG、full、真实窗口冒烟、归档。

## 5. 设计要点

### 5.1 分层

```
document（纯 Lisp 节点树，CLIM-free）
  → eikonal.presentation（handle/type/index，core 无 CLIM）
    → layout（盒树：path/start/end）
      → paint（CLIM output + presentation record）
        → accept/translator（typed command args）
```

- `eikonal.document` 不依赖 CLIM；presentation 类型在 `eikonal.presentation` 定义/映射。
- 盒已经有 `path` / `start` / `end`：`text-box`、`block-box`、`line-box`；投影是薄层，
  不是重写。
- record 存 output history；document 只存节点。handle 是两者的桥。

### 5.2 handle

- `(document path revision kind)`；`revision` 用 document revision / 对象 identity；
- `resolve-handle` 按 path 找节点并校验 kind/revision；
- 文本节点可能被替换，禁止用 `EQ` 当身份；公式用 formula identity + path。

### 5.3 accept

- 方案 A：专用 prompt pane/interactor，让 `clim:accept` 有真输入流；
- 方案 B：frame 级 pending type，document surface 的 `handle-event` 在下一击返回 handle；
  键盘回落迷你缓冲。先 B 后 A；`accepting-values` 等 A。
- 必须支持：点击、键盘 path/名字、Esc、类型不匹配、stale handle、候选高亮。

### 5.4 性能

- 只记录可见盒；`:single-box`；record 数预算（例如 <1000/帧，待测）；
- 每次重画重建/重放；旧 record 失效；不把 record 缓存进 document；
- 与 `repaint-pane-rects` 的 band 裁剪共存，不引入整帧重画。

## 6. 文件所有权（预估）

- 新建：`code/presentation/` + `eikonal.presentation.asd`；
  `code/gui/clim-esa/base/presentation*.lisp`；
  `code/test/presentation*` 或 `dev/audits/check-presentation.lisp`。
- 修改：`document-surface-paint.lisp`、`document-surface-hit-test.lisp`、
  `extended-command.lisp`、`extended-command-read.lisp`、`gui-events` /
  `document-surface.lisp`、`eikonal.editor.asd` / `eikonal.editor.base.asd`。
- P3 另开窗口时拥有 `eikonal.math/formula.lisp` / `structure.lisp` 的 source box 呈现。
- 文档：本文件、`tasks/README.md`、`documentation/README.md`；收口时 `status.md`。

## 7. 风险 / 开放问题

1. accept A/B：prompt pane 与现有迷你缓冲/焦点/命令表怎么整合？先 B 的代价是自研 accept。
2. record vs index：translator 需要 record；如果只做索引，translator 不触发。
3. 失效：handle 的 revision 粒度；undo/redo 后旧 record 怎么清。
4. 粒度：text-run 跨行多条 record；表格 cell 的框/文字分几次画；公式 source box 多条。
5. 性能：record 创建/高亮/查询的开销；宽表/500 节公式。
6. fork：record 重放到图像、translator 单手势、高亮偏移；修 fork 还是绕过。
7. 键盘优先：presentation 是鼠标语义；必须有键盘等价，不能退化。
8. 包扩展：`eikonal.math` / `markdown` 怎么注册类型而不依赖 editor.base 内部。

## 8. 验收证据

- `check-presentation`：type 映射、handle 失效、record 数、accept 点击模拟、stale 拒绝。
- 真实窗口：`table-insert-row`（新建）点单元格；`describe-block` 点块；Esc；
  键盘 path；undo。P3 再加 `formula-wrap`（新建）点子式。
- 数字：record 数、paint 开销、accept 延迟；500 节公式/宽表。
- 门禁：现行 quick/full；新增审计按核心 8 条判据。
- 文档：本文件 §9 结果、status/README 对齐。

## 9. 结果

（2026-11-23，P0+P1 第一窗口。）

### 9.1 落地

- **新系统 `eikonal.presentation`（CLIM-free）**：`code/presentation/`。
  - `presentation-handle` 是 `(document path revision kind)`；`revision` 用
    `document-edit-epoch`（编辑/undo 立即前进，不等事务提交），`valid-p` / `resolve`
    会校验路径、kind 与 revision。旧 handle 在任何编辑/undo 后失效，路径被新节点占用
    也不会解析到新节点。
  - `node-presentation-kind` / `node-presentation-parameters`：文本、行内对象、标题、
    表格单元格、其他块分别给 `:text-run` / `:inline-object` / `:heading` /
    `:table-cell` / `:block`；kind 表可扩展，包可登记新 kind 与 CLIM 类型。
  - 六个默认 kind 映射到 `eikonal.presentation.types` 的符号；CLIM 类型在
    `eikonal.editor.base` 的 glue 里定义。
- **CLIM glue（`code/gui/clim-esa/base/presentation.lisp`）**：
  - 绘制每个可见盒段时记一条 `:single-box` presentation，object 是 handle；
    粒度为文本盒/对象盒/块盒/单元格，**不按字符记**。同一节点的多个盒段共用 handle
    （每次绘制一个 handle 缓存）。
  - accept 状态协议、候选段缓存、`paint-presentation-candidates`（蓝色候选框，不是
    CLIM 默认黑框）与 `presentation-accept-click` 的通用入口。
- **P1 accept（`code/gui/clim-esa/presentation-accept.lisp`）**：
  - `accept-presentation`：pending kind + 下一次左键点击；点击走版面路径，从最深路径
    往外找第一个 kind 匹配的祖先（所以 `block` 能接受标题/单元格，`table-cell` 只
    接受单元格）；类型不匹配 beep 并保持 pending。
  - 键盘回落：在迷你缓冲输入路径（`1.0` / `1/0`）或类型名；`Esc` / `C-g` 取消；
    Tab 在只有一个候选时直接接受。点击与键盘两条路返回同一种 handle。
  - `read-command-arguments` 遇到节点 presentation 类型（`block` / `table-cell` /
    `document-node` / `text-run` / `inline-object`）走 accept；没有编辑区窗格或不是
    节点类型时仍回落到原来的文本读法。
  - 两个真实用例：`describe-block`（M-x + 右键 translator 同一条命令）与新建的
    `table-insert-row`（`code/gui/clim-esa/document-table-actions.lisp`，M-x 点
    单元格 / 右键 translator 同一条命令）。
- **记录位置**：`typeset-paint` 的 text/object/block 三个绘制方法；块记录不依赖
  `*paint-block-frames*` 开关。`document-window` 也传入 source document；聊天转录有
  自己的背景绘制器，不参与节点 presentation，避免把聊天整段重画变成 record 生成器。
- **审计**：`dev/audits/check-presentation.lisp`（手动，未进 8 条核心门禁，理由见
  `dev/audits/README.md`）。

### 9.2 验证

- `make check`（quick）：结构 22 项 + 3 条核心审计，`=== CHECK-ALL-OK ===`。
- `./dev/check-all.sh --full`：8/8 核心审计（document-model、document-transaction、
  document-paths、document-bypass、document-shape、tree-editing、file-io、api-surface），
  `=== CHECK-ALL-OK ===`。
- `check-presentation`：48 项，0 失败，`@@@ PRESENTATION-OK`。
  数字（本机，记录流为 offscreen raster，可见区 900x700）：
  - 500 节（每节标题 + 正文 + 一个行内对象盒，共 2001 节点）：节点记录 320 条 /
    段 320 个 / distinct handle 64 个；整帧绘制 56ms；局部重绘（50px 带、不记录）
    中位数 6ms；一次记录绘制 consed 约 25.5MB。
  - 40x12 宽表：节点记录 961 条，整帧 41ms，consed 约 16.1MB。
  - 记录数与段数一致；标题/文本/行内对象/表格单元格都有记录；没有按字符记录。
- 真实窗口（`run.sh`，writable `EIKONAL_STATE_DIR`）：
  - 点标题文字（pane (13,13)）→ heading handle；点单元格（pane (13,65)）→ cell
    handle；`table-insert-row` 行数 2→3，undo 后 3→2（截图确认空行/消息）。
  - pending accept 时候选单元格有蓝色候选框；`Esc` 取消（`cancelled=T`）；键盘输入
    `0` + Return 解析到 heading；M-x `describe-block` + 键盘路径执行成功。
  - 注：frame 的 Eval socket 需要把 `EIKONAL_STATE_DIR` 指到 workspace 内，否则
    sandbox 下 socket bind 会报 read-only file system。

### 9.3 遗留

- **P2 结构化文本（CP2）**：heading/list-item/table-cell/code-block/quote/link 的
  translator 与 promote/demote/move/fold 等命令；本任务只落下 `table-cell` 的
  `table-insert-row` 一个 typed-arg 用例。
- **P3 公式（CP3）**：`math-formula` / `formula-subexpression` / `formula-operator`
  kind、source box 记录、子式 accept；本任务只验证了通用 inline-object 记录路径。
- **P4 文档收口**：`status.md` / `CHANGELOG.md` 的 CP1 条目尚未提交——工作树里已有
  另一窗口的 API/CHANGELOG 未提交改动；P2/P3 收口时一起补。`check-presentation` 按
  现行门禁政策先手动跑，未进 8 条核心名单。
