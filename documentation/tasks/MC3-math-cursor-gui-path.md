# MC3 math 光标：GUI 方向键与退出路径

> 状态：**completed（待效果确认，2026-12-15；MC3.0–MC3.4 已落，活窗 L3 已补）**。
> 来源：2026-12-14 数学环境光标审查；关联
> [DF1.2a](DF1-document-focus-consolidation.md) 的公式部分。
> 本任务只修光标行为，不改 focus 上下文图或公式树；按 [README](README.md)
> 默认一次只推进一个切片，按 §4 验收，结果写回 §5。

## 1. 为什么

2026-12-14 审查发现，UC1.5 把公式方向键接到
`DOCUMENT-SURFACE-FOCUS-MOVE :token` 后，GUI 路径绕过了
`FORMULA-EDITOR-MOVE` 这个数学移动总函数，而 `:token` 适配器实现的是
`FORMULA-EDITOR-FOCUS-SIBLING`（内容格兄弟遍历）。结果是左右不再按字符走、
上下不再按版面走，到边退出也不经过 `deactivate-structure-formula`。

复现证据（临时脚本 `.scratch/check-math-cursor-review.lisp`，不入库）：

| 场景 | 旧入口 `FORMULA-EDITOR-MOVE` | 当前 GUI 焦点路径 |
| :--- | :--- | :--- |
| `(seq (text "abc") (var "x"))`，`abc` offset 1 按右 | 同格 offset 2 | 跳到第二个子式 `x`，offset 0 |
| 同一条单行 seq 按上/下 | 向下返回 NIL 并退出结构编辑 | 移到下一个/上一个兄弟，仍处于编辑态 |
| 首格按左到边界 | 退出后由文档光标向左接管 | `navigable-exit` 固定返回公式**之后** |
| 焦点路径退出公式后 | 旧入口会 deactivate | `formula-editor-active-p` 仍为 T |
| block 内公式 path `#(0 0)`，后面有文本节点，执行 `formula-editor-exit` | 应到公式后缝隙 `#(0 1)` | 光标仍在 `#(0 0)` |

现有检查全部通过，但没有覆盖 GUI 路径：
`check-formula-input` 454/0、`check-formula-caret-selection` 24/0、
`check-formula-navigable` 12/0、`check-formula-structure` 78/0、
`check-child-focus-routing` 16/0。前四个直接调用旧的 `formula-editor-move`；
最后一个只断言 `x=1` 的 `:token` down/up 能换格，实际把兄弟遍历当成了方向键语义。

## 2. 目标与非目标

目标：

1. 真实 GUI 的左/右/上/下键与 `formula-editor-move` 的语义一致（字符内移动、
   算符左右落点、分式两段退出、矩阵上下）；
2. 到边界退出时方向正确，且退出后公式结构编辑状态真正 deactivate；
3. 顶层与 block 内公式的退出、选区、range 使用同一条文档路径；
4. 用 GUI 路径的探针锁住行为，不再只测旧入口。

非目标：

- 不重做 `formula-navigable`/focus 模型，不改变 `:token` 作为结构格单位的定义；
- 不改变公式的 `internal` 坐标编码与排版；
- 不把 `binding-stack` 或 CM4 的光标性能工作并入本任务；
- 不新增永久门禁。

## 3. 切片

| 切片 | 状态 | 目标 | 落点/证据 |
| :--- | :--- | :--- | :--- |
| MC3.0 复现与口径 | completed（未提交） | 把本次审查的三类回归落成可复跑探针；明确旧入口是语义基线 | 新 GUI 路径探针；旧/新对拍 |
| MC3.1 方向键路由 | completed（未提交） | 箭头不再由 `:token` 兄弟遍历冒充：要么 GUI 箭头回到 `inline-object-move`，要么新增明确的箭头单位并委托 `formula-editor-move` | [document-surface-inline-object.lisp](../../code/gui/clim-esa/document-surface-inline-object.lisp)、[focus-navigable.lisp](../../code/math/focus-navigable.lisp)、[input-mode.lisp](../../code/math/input-mode.lisp) |
| MC3.2 退出方向与状态 | completed（未提交） | 到边退出按方向决定前后/交给文档移动；退出必须 deactivate；Esc handler 不能靠 stale 状态吞键 | [input-mode.lisp](../../code/math/input-mode.lisp)、[typed-input.lisp](../../code/math/typed-input.lisp)、[focus-navigable.lisp](../../code/math/focus-navigable.lisp) |
| MC3.3 嵌套公式路径 | completed（未提交） | `formula-editor-exit`、`formula-document-range`、range helper 不再只用顶层 `node-index`；不支持的嵌套操作显式报错 | [formula-nodes.lisp](../../code/math/formula-nodes.lisp)、[input-mode.lisp](../../code/math/input-mode.lisp) |
| MC3.4 文档与探针收尾 | completed（未提交） | 更新 math-mode/focus-model 的口径；探针覆盖字符/算符/分式/矩阵/边界/嵌套/Esc | 现有 `check-formula-*` + 新 GUI 路径探针 |

依赖：MC3.0 先落；MC3.1 与 MC3.2 可并行，但先约定退出协议与
`input-mode.lisp`/`focus-navigable.lisp` 的文件边界，结果分别记账；MC3.3 独立；
MC3.4 等前三片后收口。

### MC3.1 方向键路由

[document-surface-inline-object.lisp](../../code/gui/clim-esa/document-surface-inline-object.lisp)
把 `owned` 公式的四个方向键全部送进 `:token`。收口采用第一种：GUI 箭头回到
`INLINE-OBJECT-MOVE` / `FORMULA-EDITOR-MOVE`；`:token` 继续只服务结构格移动/
选择。
无论选哪种实现，验收矩阵必须覆盖：

- 多字符文本叶内左右逐字符；
- 命名符号（`alpha`/`pi`）按一个格；
- 算符格的左右两个落点；
- 分式末尾先停在分式本身再退出；
- 矩阵上下按行移动；
- 同一条探针同时走旧入口和 GUI 路径并断言结果一致。

### MC3.2 退出方向与状态

当前 `navigable-exit` 的契约没有方向参数，公式实现又固定返回“公式之后”。需要
决定是扩协议还是让公式/调用方保留方向；至少保证：

- 首格按左退出到公式前；右侧退出到公式后；上/下按文档纵向运动接管；
- 焦点路径退出时调用 deactivate，或由 GUI 的统一退出入口调用；
- Esc handler 使用带 caret 守卫的判断（现有 `structure-state` 口径），退出后不被
  公式吞掉；
- 回归断言：退出后 `formula-editor-active-p` 为 NIL；重新进入从正确的边缘落点开始。

### MC3.3 嵌套公式路径

`formula-editor-exit` 使用 `formula-edit-state-node-index`；而
`formula-node-index-in` 只扫描顶层节点，block 内公式只有 `node-path`。
`formula-editor-exit` 应基于 `node-path`/`document-gap-next` 定位到公式后的缝隙。
同时检查：

- `formula-document-range` 对块内公式返回 NIL，导致结构选区不能转 document selection；
- `formula-node-range-in`/`formula-edit-state-node-range` 用于显式换节点，块内公式的
  语义要明确：支持完整路径或显式拒绝，不能静默退回。

### MC3.4 文档与探针

- [math-mode.md](../math-mode.md) 写的是空间/字符移动语义；
  [focus-model.md](../focus-model.md) 的公式覆盖行仍写“GUI hit-test/方向键未接”，
  与 UC1.5 后的代码不符；修完行为后同步两处。
- 探针必须走真实的 `document-surface-try-inline-object-move` /
  `document-surface-focus-move` 路径，而不是只调用 `formula-editor-move`。
- 复现脚本只作本次证据，永久探针落在 `dev/probes/`，名称和数字以实际输出为准。

## 4. 验收

- MC3.1/MC3.2/MC3.3 每片都有旧/新对拍或明确的路径断言；
- GUI 路径测试真实调用 surface 入口（至少离屏 frame）；涉及键盘/焦点变化的项
  按项目规则补活窗 L3 证据，纯层探针通过不等价于交互完成；
- 相关数学探针与 `make test` 通过；不新增永久门禁；
- 结果在 §5 记录改动文件、命令、数字和遗留；完成后更新任务索引。

## 5. 结果

### MC3.0–MC3.4 收口（2026-12-14，未提交）

决定与改动：

- GUI 箭头方向键改回 `INLINE-OBJECT-MOVE` / `FORMULA-EDITOR-MOVE`；
  `:token` 只保留为 focus 的结构格单位，不再冒充方向键。
- 到边退出由 `FORMULA-EDITOR-MOVE` deactivate；左右由 document 光标接管，上下走
  document 纵向移动。Esc handler 改用 `STRUCTURE-STATE` 的 caret 守卫。
- `formula-editor-exit` 用 `node-path` + `document-gap-next` 定位公式后缝隙；
  `formula-document-range`、`formula-node-range-in`、`formula-edit-state-node-range`
  都支持 block 内公式的完整路径。
- [document-surface-inline-object.lisp](../../code/gui/clim-esa/document-surface-inline-object.lisp)、
  [input-mode.lisp](../../code/math/input-mode.lisp)、
  [formula-nodes.lisp](../../code/math/formula-nodes.lisp)、
  [typed-input.lisp](../../code/math/typed-input.lisp) 已改。
- 新探针 [check-formula-surface-move.lisp](../../dev/probes/check-formula-surface-move.lisp)；
  [check-child-focus-routing.lisp](../../dev/probes/check-child-focus-routing.lisp)
  的公式方向键断言同步改为 `formula-editor-move` 口径。
- [math-mode.md](../math-mode.md)、[focus-model.md](../focus-model.md) 已同步。

验证：

- `check-formula-surface-move` 19/0（字符/算符/分式/矩阵/边界/嵌套/Esc）；
- `check-child-focus-routing` 16/0；`check-focus-formula` 17/0；
  `check-focus-child-restore` 12/0；
- `check-formula-input` 454/0、`check-formula-caret-selection` 24/0、
  `check-formula-navigable` 12/0、`check-formula-structure` 78/0、
  `check-formula-identifiers` 29/0、`check-formula-undo` 15/0、
  `check-token-property` 3/0；
- `make test` 核心检查 388/0，TEST-OK；`make doc-refs` 通过。

### 活窗 L3：实际 SDL 方向键（2026-12-15）

新增永久探针 [check-formula-key-path.lisp](../../dev/probes/check-formula-key-path.lisp)，
走 eikonal frame 的 main editor 命令循环，不用直接 `document-surface-try-*` 调用：

- 在 main editor 放入公式，`document-surface-set-session` + 显示编辑区 +
  `focus-frame-on :editor`；断言 `focus-target-kind = :editor`、公式 active。
- 实际 SDL Right：文本叶 offset 1→2，active 保持。
- 实际 SDL Left（第一格）：退出并 deactivate，document caret 落到公式前。
- 实际 SDL Down（单行 seq）：退出并 deactivate。
- 离屏 5/0；真实 X11（`DISPLAY=:0 SDL_VIDEODRIVER=x11`）5/0，窗口真实显示。

`check-formula-surface-move` 仍为 19/0；`check-child-focus-routing` 16/0；
`make test` 核心检查 388/0。MC3 收口，没有改 eikonal.clim，也没有改 focus
上下文图。

## 6. 风险

- **语义选择先于修补**：MC3.1 若只把 `:token` 改成另一套兄弟遍历，会掩盖而不是
  修复字符/几何移动；先明确旧入口是基线。
- **退出协议牵动 generality**：`navigable-exit` 的方向语义可能影响表格与其它
  scope；改动时先跑表格/焦点探针，不要让公式特例污染公共协议。
- **两套坐标**：公式状态 path/offset 与 document caret 的 `internal` 目前靠同步维持；
  修退出与移动时保留现有同步和 refresh 测试，避免引入第三个位置。
- **现有探针会误报绿色**：`check-child-focus-routing` 当前把兄弟遍历作为 down/up
  通过条件；修 MC3.1 时必须同步改这组断言，否则修复会被旧探针判红。
