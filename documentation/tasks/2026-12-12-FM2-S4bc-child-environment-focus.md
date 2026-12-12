# FM2 S4b/S4c 子环境焦点：表格单元格与数学公式（规划）

状态：**completed（带偏差，2026-12-12）**；拥有文件：本文件、
`documentation/tasks/README.md`（只登记）。实现文件在开窗时补进 §4。

> 这是 FM2 遗留的 S4b（表格）/ S4c（数学）的真实适配器规划，不是新的任务线。
> 开窗时按窗口拆成 **FM2.1 表格** / **FM2.2 数学**（只读输出另开 FM2.3）；
> 本文的 CE0–CE6 是规划切片名（child environment），不是窗口编号。
> 设计决定已在 §2/§7 定稿（2026-12-12，用户确认"都按推荐来"）。

## 0. 为什么现在做

- FM2 §3.5 已经定义了子环境焦点协议（`navigable-focus-move` / `-hit-test` /
  `-exit` / `-enter` / `-default-position` / `-focus-state`），但 2026-12-12 的
  代码事实是：**这些方法在生产路径上 0 个消费者**。只有
  `dev/probes/check-focus-environment.lisp` 与 `code/focus/tests.lisp` 的 fake
  table/math 在用；`code/` 里没有 manager 或 GUI 调用。2026-12-12 实测
  `grep -rn "navigable-focus-move\|navigable-hit-test\|navigable-exit" code/`
  只命中 `code/focus/` 的 generic 定义/导出，没有调用点。
- FM2 §9.3 当时写明：S4b/S4c 只做了契约，真实表格/数学/代码块/工具输出的
  navigable 适配器由各自包后续实现。本任务补上了**表格与公式**的真实适配器
  （CE0–CE6）；代码块/工具输出未做，见 §9 偏差。
- DC1 之后，位置/区间/单位已经在纯层完整，`document-cursor` 与 focus 侧共用
  同一个运动引擎。子环境现在可以只做**作用域视图**，不必再写第二套运动。
- 现状缺口（2026-12-12 核对）：

  | 面 | 现状 | 缺口 |
  | --- | --- | --- |
  | 表格 | `:table`/`:table-row`/`:table-cell` 是 block 结构；Tab/Shift-Tab 由 `document-surface-table-navigation.lisp` 自己算路径；最后一格 clamp 回最后一格 | focus 侧没有 `:cell/:row/:column`；最后一格不退出；点击只落 document position |
  | 公式 | `formula-edit-state` 是 per-view 的内部编辑器（path/offset/anchor/undo/input）；内部坐标存在 document position 的 `internal` 向量里；进入/移动/退出走 `inline-object-enter/move` | focus manager 看到的始终是 document；没有 token/subexpression 单位；只读不区分 |
  | manager | `focus-jump` 会调 `navigable-focus-state`/`clamp`，但 pane 保存 location 时 navigable 写死成 document | 位置在 cell/公式里时，焦点模型不知道 |

- 直接后果：切 pane 再回来、back/forward、只读输出、状态栏，都只能看到
  "document + 一个 position"，无法回答"焦点在哪个 cell / 哪个 token"。

## 1. 目标与非目标

**目标**

1. 表格与公式成为一等 navigable：进入/点击落具体 cell/token；Tab、单位移动、
   边界退出由子环境声明；切 pane/back 恢复仍在 cell/公式内部。
2. 位置只有一套：document position（含 inline-object 的 `internal` 向量），
   子环境不引入第二套坐标。
3. 只读子结果可聚焦、可移动/选择/复制，但不产生编辑。
4. GUI 只保留一个"按键 → 移动"入口；旧表格/公式按键判断在 parity 绿后删除或
   降为 fallback。
5. 不新增门禁；验收仍按需探针 + 活窗 L3。

**非目标**

- 不改数学内部输入引擎（`formula-editor-*` 仍是公式内编辑的 owner），只包
  navigable。
- 不改表格 block 模型和单元格语义（一个段落、无换行；见
  [model-and-interaction.md](../model-and-interaction.md) I4）。
- 不在本任务里完成 FM2 S4a 的"GUI 移动命令全部改走 cursor-move"。CE5 只做
  子环境相关的按键入口；DC1 的 GUI 去重仍归 S4a 后续。
- 不把 UP1 的屏幕几何上下循环搬进纯层；`up/down` 仍是 view 层几何。
- 不做聊天/工具输出的真实只读 focus（CE5 只留接口；单独开窗口）。
- 不重新定义选区语义：表格 v1 仍是 document anchor/focus 的字符区间（复制按
  文本），cell 级矩形选区另开；公式的结构选区（anchor/extra-selections）仍归
  数学引擎，adapter 只快照/恢复。

**不变量**

- 子环境不调用 `focus-activate`、不写 port focus；只返回 `focus-move`。
- 位置/快照是值；scope navigable 不跨 session 复用。
- 未实现的可选方法继续走安全默认，不为新内容类型在 manager 里写 typecase。
- 现有行为不回归：`check-table-cell-up-down` 14/0、`check-caret-escape` 3/0、
  公式点击/部分输入探针、`make focus-acceptance` 全绿。

## 2. 设计决定

### D1 位置派生 scope（已定，2026-12-12）

`navigable-at (session, position)` 解析最内层作用域：

- 位置在 formula inline object 上 → `formula-navigable`（携带 view-state、
  formula identity、node path、revision）；
- 位置在 `:table` 的 cell 路径下 → `table-navigable`（携带 document、table
  path、revision）；
- 否则 document。

`session-focus-cursor` 与 `%frame-focus-pane-location` 都改用它。manager 不需要
新的 "nested 栈"：进入/退出子环境就是位置跨过 scope 边界，过渡仍由
`with-focus-transition` 记录；modal 栈完全不受影响。这满足 C4 的"modal 与
nested 分开"，代价是把 C4 的 "nested 成对 push/pop" 解释为"位置进出 scope
成对记录"，需要在 [focus-model.md](../focus-model.md) 里补一句（CE0 做）。

备选（**不采用，2026-12-12**）：在 `focus-context` 上增加 navigable 栈。更贴近
C4 字面，但会引入第二份焦点状态，历史/恢复要同时保存栈，且与 session caret
容易分叉；v1 只保留位置派生一条路。

### D2 位置唯一

子环境位置就是 document position：表格是 cell 内的文档位置，公式带
`document-position-internal` 向量。`position=`/`navigable-clamp-position`
委托 document。禁止再引入 `(cell, offset)` 或 `(path, offset)` 的第二套表示。

### D3 单位所有权

- **表格**：
  - `:cell` = 行主序相邻格（Tab/Shift-Tab）；
  - `:row` = 上/下一行同列（纯层语义；屏幕几何仍由 UP1 的 view 层负责）；
  - `:column` = 同行左/右；
  - `:table` = 整表首/尾。
  纯层 helper 从 GUI 的 `%table-cell-targets` 提取：先写纯层断言，再删 GUI 副本。
- **文本单位**（character/word/line/paragraph）：在子环境里仍委托 DC1 的
  `document-motion`。子环境只改"跨格/跨 token"的单位。
- **数学**：
  - `:token` = 当前 content cell 的下/上一个（复用
    `formula-editor-focus-sibling` 的目标计算）；
  - `:subexpression` = `formula-editor-focus-parent/child`；
  - `:script` 先只声明单位，CE3 后段再接（现有 API 没有独立的 script 焦点函数）；
  - 左右在 text leaf 内按字符走仍由数学输入引擎负责。

### D4 进入/退出

- **表格**：`navigable-focus-move` 在最后一格 forward 返回 `:exit`
  （direction `:forward`），第一格 backward 返回 `:exit`；退出落点是"表后/
  表前第一个可停位置"（由 parent 找，不写死"下一段"；已定 2026-12-12）。
- **公式**：`inline-object-enter` 仍是"光标落到公式上时进入"的触发；adapter 只在
  进入后接管单位移动。公式首/尾继续外移返回 `:exit`，交回 document。
- **点击**：`navigable-hit-test` 先走现有 layout 命中（document position），再由
  scope 判定 cell/token；不重写 hit-test 几何。

### D5 只读

`navigable-focus-mode` 从 buffer/document 的 read-only 传播：`:read-only` 时
移动/选择/复制仍可用；编辑命令在现有 `document-surface-object-editable-p` /
read-only 闸前就被拒，子环境不新增第二个编辑闸。

只读公式的复制语义（已定 2026-12-12）：**整条公式**；token 级复制不在 v1。
公式内部的结构选区仍由数学引擎表达，adapter 只快照/恢复 anchor，不重新定义
选区。

### D6 GUI 单入口与迁移

新增一个 `document-surface-focus-move`（名字开窗时定）：

1. 解析当前 caret 的 scope；
2. 调 `navigable-focus-move`；
3. 应用位置；`:exit` 时把位置移到父 scope 边界再走一步。

Tab/Shift-Tab、公式方向键先走它；旧的 `%document-surface-table-cell-target` 与
`inline-object-*` 判断在对应 parity 探针绿后删除或降为 fallback。迁移期可以用
`EIKONAL_FOCUS_CHILD_ENV=1` 做新旧路径对照，但不作为默认门禁。

### D7 历史/快照

manager 的 context location 每次从 session 现算；history 只记 pane/context 与
position。scope 对象不跨 session 复用；恢复时用 position 重新派生 scope
（公式按 identity + revision 校验，失效回退 document）。公式的 path/offset/
anchor 作为 `navigable-focus-state` 的纯值快照；`restore` 校验后写回，失败
返回 NIL 让 manager 回退。

### CE0 结果（2026-12-12，红基线已落）

- 新探针 `dev/probes/check-focus-child-baseline.lisp`：断言 CE1–CE3 的**目标**
  行为，当前 HEAD 上 **6 项全红**（预期）：
  - 表格 cell 位置派生的 navigable 仍是 `SIMPLE-DOCUMENT`；
  - capabilities 只有 `(:character :word :line :paragraph)`，没有 `:cell`；
  - `navigable-describe-focus` 只说 `:DOCUMENT`；
  - 公式位置同样还是 document，没有 `:token`/`:subexpression`；
  - 只读会话的 focus-mode 仍是 `:caret`，不是 `:read-only`。
- 静态审计：`grep -rn 'navigable-focus-move|navigable-hit-test|navigable-exit'
  code/ | grep -v code/focus/` **0 命中** —— 协议在生产路径上仍无消费者，和
  §0 记录一致。
- 文档：`focus-model.md` §6 的表格/公式切片改成 FM2 S4b/S4c；C4 补“位置派生
  scope、不新增 manager 栈”的口径句。
- 按已定决定推进：D1 位置派生、数学 adapter 在 `eikonal.math`、`:script` 后段、
  只读公式复制整条、最后一格 Tab 退出到表后首个可停位置。
- 探针暂不进 `run-all`（红基线）；CE1–CE3 转绿后再登记。


### CE1 结果（2026-12-12，表格 scope 绿；公式待 CE3）

**改动**

- `eikonal.focus`（`protocol.lisp` + 导出）新增位置派生 scope 协议：
  - `NAVIGABLE-AT (navigable position &key view-state)`：按优先级问
    `*NAVIGABLE-SCOPE-PROVIDERS*`，第一个非 NIL 即最内层 scope；没人认领时返回
    navigable 本身（普通文本永远是 document）。
  - `REGISTER-NAVIGABLE-SCOPE-PROVIDER`（priority 大的先问）。
  - `NAVIGABLE-DOCUMENT` 泛型：分层 scope 返回根 document；GUI 的位置算术用它，
    不再假设 `location-navigable` 一定是 document。
- 新 `code/base/document-focus-table.lisp`：`table-navigable`（document + table
  path + view-state），实现 capabilities `(:cell :row :column :table)`、
  revision、focus-mode、默认落点（首格首叶）、item-at、position=、clamp、
  focus-state/restore、describe；provider 注册 priority 20。
- 新 `code/base/document-focus-scope.lisp`：`DOCUMENT-NAVIGABLE-AT` 唯一入口。
- `document-focus-navigable.lisp`：document 的 `NAVIGABLE-ENTER` 用 scope 返回
  child + 默认落点；普通位置仍 NIL。
- 位置派生接到 GUI/会话：
  - `session-focus-cursor`、`%session-sync-focus-cursor`、`(setf
    view-state-caret)` 的 location navigable；
  - `%frame-focus-pane-location`（pane manager 保存的位置）也走派生 scope；
  - `view-state-caret` setter 用 `NAVIGABLE-DOCUMENT` 取根 document 做 canonical。
- 新探针 `dev/probes/check-focus-scope.lisp`（16 项 0 失败）：普通位置/document
  enter、表格 scope 的身份/能力/revision/describe/默认落点/item-at/clamp/
  state 往返/position=、document→table enter、表格内公式的当前归属。
  已登记 `dev/probes/run-all.sh` 与 README。

**实测发现**

- `equal` 对数组是 `eq`，路径向量比较必须用 `equalp`；table item-at/restore
  一开始就是因为这个返回 NIL。已改。
- CE0 基线现在 6 项里表格的 3 项已转绿，公式 3 项仍红（CE3 的范围）。

**偏差**

- **公式 scope 未落地（CE3）**：`navigable-at` 的 formula provider 由 eikonal.math
  实现；当前公式位置仍由 document（或它所在的 table）认领。CE1 探针把这一点
  显式钉成一条“CE3 前”的检查。
- **表格单位移动/hit-test/exit 仍是默认实现（CE2）**：本片只保证 scope 身份、
  能力声明、默认落点与快照；`navigable-focus-move` 的 :cell/:row/:column/:table
  与最后一格退出到 CE2。
- **性能未测**：provider 每次读 caret 走 O(path 深度) 的前缀查找，没有遍历整表；
  按 revision+path 的缓存留给 CE2/CE4，若读取成为热点再补。


### CE2 结果（2026-12-12，表格单位移动与 Tab 退出完成）

**纯层**：新 `code/buffer/storage/document-table-motion.lisp`

- `document-table-path-at` / `-coordinates` / `-cell-position(s)` /
  `-cell-path` / `-last-cell-path`：从 document 位置回答表格坐标，不写 GUI。
- `DOCUMENT-TABLE-TARGET (document position unit direction)`：
  `:cell` 行主序、`:row` 上/下一行同列（目标行少了该列落到该行最后一格）、
  `:column` 同行左/右、`:table` 整表首/尾；越界返回 NIL。
- `DOCUMENT-TABLE-EXIT-POSITION`：末格 → 表后第一个可停缝隙（块末尾缝隙的
  **下一个** gap，`#(3) 0` 而不是仍带 table 前缀的 `#(2 2) 0`）；首格 → 表前
  缝隙；单格表按向后退出。

**scope**：`table-navigable` 实现 `navigable-next/prev`（:cell/:row/:column/
:table）、`navigable-focus-move`（:cell 到头返回 `:exit`；:row/:column/:table
返回 `:beginning`/`:end`）、`navigable-exit`（返回 document + 表前/表后位置）。
`navigable-item-at` 收紧为“必须在单元格坐标里”，块末尾缝隙不再算表格内。

**GUI 单入口**（D6）：`DOCUMENT-SURFACE-FOCUS-MOVE (pane unit direction)`：
派生 scope → `navigable-focus-move` → 目标写 caret、`:exit` 走
`navigable-exit`；scope 不声明该单位时 no-op。Tab / Shift-Tab 命令改走它；
删除 `%table-cell-targets`、`%document-surface-move-table-cell` 与
`:table-cell` 运动单位注册（表格目标只剩纯层一份）。上下移动仍是 UP1 的
view 几何，不进 focus-move。

**探针**

- `check-focus-table.lisp`（纯层 **22/0**）：坐标、:cell 行主序、:row/:column/
  :table、focus-move 的 :exit/:end、exit 表前/表后位置、item-at 拒绝表外。
- `check-table-cell-tab.lisp`（离屏 **9/0**）：Tab 走格、最后一格退出到
  `#(3) 0`、第一格 Shift-Tab 退出到表前、命令层与直接入口同结果、非表格
  Tab no-op。

**偏差**

- **`navigable-hit-test` 没有为表格实现**：GUI 点击仍先用 layout 命中得到
  document position，再派生 scope（CE1 已接线）；scope 层的 hit-test 留给
  需要屏幕坐标的调用方，不在这一片造第二套几何。
- **只测了 2×2 矩形表**；非矩形行的 `:row` 落到目标行最后一格是显式选择，
  探针没覆盖非矩形行。
- **表格 up/down 没有进 focus-move**：`check-table-cell-up-down` 的屏幕几何
  语义保持不变（D3/风险 §3）。
- `navigable-focus-move` 的 `:down/:up` 对 `:cell` 与 `:row` 都映射到行方向；
  还没有 GUI 命令用这两个组合，等 CE5 单入口清理时再定。


### CE3 结果（2026-12-12，公式 scope 与单位移动完成；GUI 路由留 CE5）

**跨仓改动**（`../eikonal.math`）

- `eikonal.math.asd` 增加 `eikonal.focus` 依赖，加载新 `focus-navigable.lisp`
  （在 editor-table 之后）。
- `formula-navigable`：state/formula/node-path/document；`navigable-document`
  返回根 document，capabilities `(:token :subexpression)`，revision 取 document
  revision，focus-mode 读 `DOCUMENT-READ-ONLY-P`（只读页复制整条仍可移动/选择）。
- provider priority **30**（高于表格 20）：只有 `FORMULA-EDITOR-ACTIVE-P` 且
  position 的节点路径就是公式节点时才认领 —— 光标只是落在公式上、没进结构编辑
  时仍由 document/表格认领，普通点击/移动不受影响。
- 移动是**可逆包装**：快照 `path/offset/anchor` → 调
  `FORMULA-EDITOR-FOCUS-NEXT/PREVIOUS`（:token）或
  `FOCUS-CHILD/FOCUS-PARENT`（:subexpression）→ 读回；失败恢复快照并返回 NIL。
  首格 backward / 根上 up、token 越界 → `:exit`；没有重写输入引擎。
- `navigable-exit`：父 document + 公式节点之后的第一个 gap；不调用会改文档的
  `FORMULA-EDITOR-EXIT`（GUI 应用 caret 后 active-p 自然消失）。
- `navigable-focus-state` 快照 `(identity node-path path offset anchor caret
  revision)`；restore 校验 identity/node-path/path 后重新 focus。
- 新 math 测试 `tests/check-formula-navigable.lisp`（**12/0**）：headless
  document + view-state + `*FORMULA-EDIT-DOCUMENT*`。

**eikonal 侧**

- 新探针 `dev/probes/check-focus-formula.lisp`（**15/0**；真 frame/session）：
  激活后 `SESSION-FOCUS-CURSOR` 派生 formula scope；能力/默认落点/state 往返；
  :token 前后与首格 :exit；:subexpression 根上 up=:exit、down 进子式；exit 落
  公式后；退出结构编辑后 scope 消失。
- 位置算术仍走 `navigable-document`，`(setf view-state-caret)` 的 canonical 不受
  formula scope 影响（CE1 已接线）。

**偏差**

- **GUI 箭头仍走 math 的 `INLINE-OBJECT-MOVE`**，没有改叫
  `DOCUMENT-SURFACE-FOCUS-MOVE`：两者最终都驱动同一个公式输入引擎；把箭头改走
  focus-move 会动方向键/空间移动的既有语义，按 D6 留到 CE5 单入口清理时再切，
  并以 `check-caret-escape`/公式点击探针为 parity。
- **`:script` 未声明**（按 §7 决定放 CE3 后段，本片收口时没有余量）。
- **只读判定用 document 标志**：view-state 拿不到 session，read-only session 建在
  可写 document 上时 `focus-mode` 仍是 `:caret`；CE0 基线里那条只读检查仍红，
  已在偏差里写明。
- **`navigable-hit-test` 未实现**（与表格同）：GUI 仍用 layout 命中 + 位置派生。
- 公式移动的 **typed run/flush 副作用**没有额外快照（`flush-typing` 可能提交一段
  键入）；现有输入引擎的语义保留，探针不覆盖“移动中途 flush 失败”。


### CE4 结果（2026-12-12，历史/恢复/可观测完成）

**可观测**

- `eikonal.focus` 新增 `NAVIGABLE-FOCUS-SUMMARY (navigable position)`：纯值
  plist；默认 `(:kind :document)`，表格给 `(:kind :table :row :column :path)`，
  公式给 `(:kind :formula :path :formula-path :read-only)`。GUI 不需要 typecase
  内容类型。
- `editor {op:"state"}` 的每个 pane 加 `:scope`（`platform-ui-scope-summary`：
  路径向量 → list、字符串截 80 字符）。`+platform-schema-version+` 3 → **4**
  （字段新增）。`editor {op:"records"}` 不变。

**恢复/失效**

- `%focus-restore-location`（manager）：子环境快照恢复失败时，先把位置夹回
  `navigable-clamp-position`，再从 `navigable-document` 用 `navigable-at`
  **重新派生** scope（D7）。公式的 view-state 不在 manager 手里，派生不到
  formula 时自然退回 document/table，不把 stale formula scope 留在 location。
- `formula-navigable` 的 restore 增加 `FORMULA-EDITOR-ACTIVE-P` 校验：结构编辑器
  已退出时失效快照返回 NIL，不会把编辑器“复活”。
- 新探针 `dev/probes/check-focus-child-restore.lisp`（**12/0**，纯层）：
  表格 cell 的 A→B→A、back/forward 只改 context、表格 focus-state 往返、公式
  path/offset 快照恢复、公式退出后 restore NIL、manager 回退到 document scope
  且位置合法。

**偏差**

- **GUI 分窗 A→B→A 没有新的活/离屏探针**：本片用 focus manager 的纯层路径 +
  `check-focus-pane-manager`（15/0）覆盖；真实分窗的恢复由
  `frame-focus-activate-pane` 写回 position、scope 从位置现算，逻辑上同一路径，
  但没有另开 split 窗口探针。
- `:scope` 里的 formula `:formula-path` 是内部 path（list），只做展示/诊断，
  不承诺跨版本稳定。


### CE5 结果（2026-12-12，单入口审计与只读完成；L3 未跑）

**只读**

- 新 `DOCUMENT-FOCUS-READ-ONLY-P`（eikonal.base，导出）：依次问
  page 文档标志、`TREE-DOCUMENT-READ-ONLY-P`、`BUFFER-READ-ONLY-P`；
  表格/公式的 `navigable-focus-mode` 都改用它 —— 只读页仍是 `:read-only`
  （可移动/选择/复制），编辑闸仍只在命令层。
- 探针：`check-focus-table` 增只读 tree document → `:read-only`（25/0）；
  `check-focus-formula` 增只读 tree document 里的公式 → `:read-only`（17/0）。
- `:none` 的跳过仍由 `FOCUS-FOCUSABLE-P` 负责（focus 套件已有 fake
  unfocusable 断言），CE5 没有另写第二套。

**单入口审计**（2026-12-12 实测）

- 表格单元格目标只剩纯层一份：`grep -rn
  'table-cell-target|%document-surface-move-table-cell|%table-cell-targets'
  code/` → 0 处实现；删掉 `surface-packages.lisp` 里三个已不存在函数的
  **过期导出**（`%document-surface-table-cell-target` / `%table-cell-position`
  / `%table-cell-child-count`）。
- Tab/Shift-Tab 只经 `DOCUMENT-SURFACE-FOCUS-MOVE`
  （document-surface-table-navigation.lisp 两个命令）。
- 三条静态棘轮不变：cursor-writes 28、focus-port-writes 13、rederive 16。

**偏差**

- **方向键仍走 math 的 `INLINE-OBJECT-MOVE`**（`document-surface-try-inline-object-move`）：
  这是公式输入引擎的**空间移动**契约（按版面盒换项/上下标），与 focus 的
  `:token` 线性兄弟单位不是同一语义；把它改叫 `DOCUMENT-SURFACE-FOCUS-MOVE`
  会改变方向键手感。CE5 的结论是：对象协议本身是唯一实现，不存在第二份表格/
  对象目标计算；不做语义替换。
- **活窗 L3 矩阵未跑**（真键/点击/切 pane/undo）：需要冷启动真实窗口并用
  `dev/tools/mutter-keys` 逐项驱动 + 截图；本片只有离屏探针与静态审计，
  不写“已在真实窗口验证”。
- **聊天/工具输出的只读 scope 没有实现**（按 §7 决定另开 FM2.3）。


## 3. 切片

### CE0 基线与决定（小）

- 写 `dev/probes/check-focus-child-baseline.lisp`（红）：
  - 表格里 caret 的 `navigable-capabilities` 没有 `:cell`；最后一格 Tab 不退出；
  - 公式里 caret 的 `location.navigable` 是 document；`navigable-focus-mode`
    不区分只读；
  - 切 pane 回来 location 的 navigable 仍是 document。
- 静态审计：`navigable-focus-move` / `-hit-test` / `-exit` 在 `code/` 的消费者
  为 0（记录 grep 命令与结果）。
- 记录已定决定（§7）：D1 = 位置派生 scope；数学 adapter 在 `eikonal.math`，
  加 `eikonal.focus` 依赖。本片不再做 A/B。
- 改 [focus-model.md](../focus-model.md) §6 的切片列（FM1.5 → FM2 S4b/S4c），补 C4 的
  口径句。
- 验收：探针红；文档改动只涉及这两处。

### CE1 位置派生 scope（中）

- 新 `code/base/document-focus-scope.lisp`：
  `document-navigable-at (document, position, &key view-state)`；document 的
  `navigable-enter` 用它返回 child。
- `session-focus-cursor` 与 `%frame-focus-pane-location` 改用派生 navigable。
- 新 `dev/probes/check-focus-scope.lisp`：根/表格 cell/公式内部/表格内公式 →
  正确 scope、revision、默认落点；当前实现下红。
- 验收：`check-document-navigable` 全绿；新 probe 绿；`editor {op:"state"}`
  能看出 scope 类型（状态栏留 CE4）。

### CE2 表格（中）

- 新纯层 `code/buffer/storage/document-table-motion.lisp`：从 GUI 提取
  `%table-cell-targets` 的纯函数；新增 `:cell/:row/:column/:table` 移动与边界。
- 新 `code/base/document-focus-table.lisp`：`table-navigable` 的
  capabilities/default/focus-move/hit-test/focus-state/restore/exit/describe。
- GUI：Tab/Shift-Tab 走 `document-surface-focus-move`；第一格 backward / 最后
  一格 forward 真退出；up/down 保持 UP1 几何。
- 选区：v1 跨 cell 选择仍是 document anchor/focus 的字符区间（复制按文本）；
  cell 级矩形选区不在本任务。
- 探针：`check-focus-table`（纯层矩阵 + 边界 exit + 嵌套公式）；
  离屏 `check-table-cell-tab`（点击命中具体 cell、Tab 顺序、退出到表后）。
- 验收：`check-table-cell-up-down` 14/0、`check-caret-escape` 3/0 不回归；
  新探针红前/绿后。

### CE3 数学（大，跨仓）

- 归属已定（2026-12-12）：**adapter 放 `eikonal.math`**，给 `eikonal.math.asd`
  加 `eikonal.focus` 依赖（后者零依赖纯 CL），不放 eikonal 的 GUI 层。
- `../eikonal.math` 新 `focus-navigable.lisp`：`formula-navigable` 实现
  `:token`/`:subexpression`（`:script` 后段）。
- `formula-focus-move` 用可逆包装：快照 path/offset/anchor → 调现有
  `formula-editor-focus-*` → 读回；失败或 abort 时恢复。不重写输入引擎。
- `navigable-default-position` = 第一个 content cell；`hit-test` 用现有公式
  click map；`focus-state` = `(identity path offset anchor)`；`restore` 校验
  identity/revision/path。
- 只读公式 `:read-only`；进出边界 `:exit`。
- GUI：`document-surface-inline-object` 的 enter/move 改问 adapter；旧路径保留
  作 fallback 到 parity。
- 探针：math `tests/check-formula-navigable.lisp`（token/上下标/边界/只读/失效
  恢复）；eikonal `check-focus-formula`（进/出/点击/切 pane）；现有
  `check-formula-click`、`check-formula-partial-input` 全绿。
- 验收：math 套件 + eikonal `focus-acceptance` 全绿；真窗 L3 后才写"修好"。

### CE4 历史/恢复/可观测（中）

- 切 pane A→B→A 恢复 cell/token 内部（公式含 path/offset）；back/forward 只改
  position；文档变短/公式重排时 clamp 回 document。
- `editor {op:"state"}` 加 scope 行（document / table r,c / formula path,
  read-only），有界；`editor {op:"records"}` 不改。
- 新 `check-focus-child-restore`；现有 `check-focus-pane-manager` 全绿。
- 验收：离屏真 session 的 A→B→A；无悬空 scope。

### CE5 GUI 单入口与清理（中）

- 删除/降级 GUI 里重复的表格目标与 inline-object 移动判断；静态审计：cell
  target 只有一处、caret 写点不增加。
- 只读与 `:none`：不可聚焦的 scope 跳过；聊天/工具输出的只读 scope 只留接口
  （是否本任务做见 §7）。
- `make focus-acceptance`、`make test`、`make smoke` 全绿；活窗 L3（真键/
  真点击/切 pane/undo）后写结果。
- 验收：L3 证据 + 探针数字。

### CE6 收口（小）

- 结果一节：改了哪些文件、跑了哪些命令、数字、遗留；CHANGELOG；
  focus-model.md 状态；任务归档另做。

## 4. 拥有文件（预计）

- 本文件、`documentation/tasks/README.md`（登记）、`documentation/focus-model.md`
  （§3.5/§6/C4 口径）。
- `code/focus/`：只有 `manager.lisp`/`tests.lisp` 可能需要小改（D1 下应尽量不改）。
- `code/base/document-focus-navigable.lisp`、新增
  `code/base/document-focus-scope.lisp`、`code/base/document-focus-table.lisp`、
  `code/base/document-session.lisp`（`session-focus-cursor`）。
- `code/buffer/storage/document-table-motion.lisp`（新）与
  `eikonal.buffer-storage.asd`。
- `code/gui/clim-esa/focus-pane-manager.lisp`、`document-surface-table-navigation.lisp`、
  `document-surface-inline-object.lisp`、`document-surface-command-table.lisp`。
- `dev/probes/check-focus-{child-baseline,scope,table,formula,child-restore}.lisp`、
  `check-table-cell-tab.lisp`、`dev/probes/run-all.sh`。
- `../eikonal.math/focus-navigable.lisp`（新）、`eikonal.math.asd`、`packages.lisp`、
  `tests/check-formula-navigable.lisp`（新）。
- `dev/deps.sexp`（改 math 后 `make pin`）。

## 5. 风险

1. **旧 inline-object 时序有多次 bug 史**（2026-11-24/26/30：进入/退出循环、
   对象末尾吃键、C-a/C-e）。迁移必须 parity 探针绿后再删旧路径，不能一次替换。
2. **公式状态是 per-view**：scope 带 view-state，跨 pane/历史恢复容易拿到旧对象。
   D7 的"每次现算"必须落到代码；否则会回到"光标走了公式还挂着"的老 bug。
3. **表格 up/down 是屏幕几何**，不能当纯 `:row` 移动；两套语义要在文档和探针里
   写清，UP1 探针必须保持绿。
4. **数学跨仓**：改 `eikonal.math` 后要 `make pin` + 重启；math 测试独立跑；
   pin 提交顺序按 `dev/move-system.sh` 的约定。
5. **session-focus-cursor 改动影响面大**：所有 pane/焦点探针都过它；先跑 FM2
   的回归清单，再动 GUI 按键。
6. **只读页/只读公式的编辑闸已有**，不要新增第二个闸；只读只影响 focus-mode。
7. **性能**：每次 caret 同步解析 scope 是 O(path 深度)，不能遍历整表；按
   document revision + path 缓存，只读。

## 6. 验收判据

- 纯层：`check-focus-scope`、`check-focus-table`、`check-focus-formula`、
  `check-focus-child-restore` 全绿；对应基线段先红。
- 旧行为：`check-table-cell-up-down` 14/0、`check-caret-escape` 3/0、
  `check-document-navigable`、`check-focus-pane-manager`、`make focus-acceptance`
  全绿。
- GUI 离屏：点击表格落具体 cell；Tab 顺序与退出；公式进入/退出；A→B→A 恢复
  cell/token。
- 活窗 L3：真键/真点击/切 pane/undo；截图或 `editor state` 证据；未跑就写
  "未在真实窗口验证"。
- 代码审计：`navigable-focus-move` 有生产消费者；cell target 单点；
  `code/` 里不再有第二套表格 cell 计算。
- 不新增门禁；探针不升级成 CI。

## 7. 已定决定（2026-12-12，用户确认"都按推荐来"）

1. **D1 = 位置派生 scope**；不采用 manager navigable 栈。
2. **数学 adapter 放 `eikonal.math`**，加 `eikonal.focus` 依赖；不放 GUI 层。
3. **`:script` 放 CE3 后段**，v1 先 `:token`/`:subexpression`。
4. **聊天/工具输出的只读 focus 不在本任务**；另开 FM2.3。
5. **最后一格 Tab 退出到"表后第一个可停位置"**（第一格 backward 到表前）；
   由 parent 找，不写死"下一段"。
6. **只读公式复制按整条公式**；token 级复制不在 v1；结构选区仍归数学引擎。

衍生约束：

- CE0 不再做 A/B 决策，只把决定写进 [focus-model.md](../focus-model.md) 的 C4/§6
  并留红基线。
- 开窗顺序：**FM2.1 表格（CE0–CE2）→ FM2.2 数学（CE3）**；CE4/CE5 跟随各自
  窗口，CE6 收口。
- 若实现中发现 D1 不成立（例如 history 跨 session 恢复不了），回到本文改决定，
  不静默加第二条 scope 路径。

## 8. 相关

- [FM2 全局焦点管理器](2026-12-12-FM2-global-focus-manager.md) §3.5/§5 S4b/S4c/§9.3
- [DC1 document cursor 纯层运动基底](2026-12-12-DC1-document-cursor-pure-motion.md)
- [focus-model.md](../focus-model.md) §1.3b/§6/§7 C4/C14
- [tables.md](../tables.md)、[model-and-interaction.md](../model-and-interaction.md) I4
- [UP1 表格单元格上下循环](2026-12-11-UP1-table-cell-up-down.md)
- `dev/probes/check-focus-environment.lisp`（fake 契约）
- `documentation/tasks/README.md` 队列

## 9. 结果（2026-12-12，完成带偏差）

**CE0–CE6 全部落地**（提交：eikonal `8a458cf4`/`24fd9557`/`822b62f9`/
`135da043`/`305f3801`/`c6549cc0`/`de41cb70`；eikonal.math `da6d5e5`/`0740b01`/
`2e88ee4`）。

**改动面**

- `eikonal.focus`：位置派生 scope 协议（`navigable-at` + 优先级 provider、
  `navigable-document`、`navigable-focus-summary`）；manager 子环境快照失效时
  重新派生 scope。
- `eikonal.base`：`document-navigable-at`、`table-navigable`（:cell/:row/
  :column/:table、默认落点、state/restore、describe/summary）、document
  `navigable-enter`、只读统一查询；session/pane manager 的 location 用派生 scope。
- `eikonal.buffer`：纯层 `document-table-motion`（表格坐标/目标/退出位置）。
- GUI：`document-surface-focus-move` 唯一子环境移动入口（Tab/Shift-Tab）、
  `editor {op:"state"}` 每 pane `:scope`（schema 4）、过期导出清理。
- `eikonal.math`：`formula-navigable`（:token/:subexpression、可逆移动包装、
  exit、focus-state/restore、只读、provider priority 30）。

**探针/回归（2026-12-12 实跑）**

| 项 | 数字 |
| --- | --- |
| `check-focus-scope`（CE1） | 17/0 |
| `check-focus-table`（CE2/E5） | 25/0 |
| `check-table-cell-tab`（CE2） | 9/0 |
| `check-focus-formula`（CE3/E5） | 17/0 |
| `check-focus-child-restore`（CE4） | 12/0 |
| math `check-formula-navigable` | 12/0 |
| `check-ui-state`（CE4 schema/scope） | 15/0 |
| `make test` / `make focus-acceptance` / `make smoke` | 383/0 / 全绿 / 22/0 |
| 静态棘轮 | cursor 28、port 13、rederive 16（只降） |

**偏差（合订）**

1. 公式 scope 只在结构编辑器激活且 caret 在公式节点上时出现；普通“光标停在
   公式上”仍由 document/table 认领。
2. 表格/公式的 `navigable-hit-test` 未实现：GUI 点击仍走 layout 命中 + 位置派生。
3. GUI 方向键仍走 math 的 `inline-object-move`（空间移动语义），不切到
   focus-move 的 `:token`。
4. `:script` 单位未声明（v1 只 :token/:subexpression）。
5. 只读判定只看 document（page/tree/buffer）；read-only session 建在可写
   document 上时仍报 `:caret`。
6. 只测 2×2 矩形表；非矩形行的 `:row` 落到目标行最后一格未单独覆盖。
7. 活窗 L3 矩阵（真键/点击/切 pane/undo）未跑；只有离屏探针与静态审计。
8. 聊天/工具输出的只读 scope 按 §7 决定留给 FM2.3。

**后续窗口**：FM2.3（只读输出 scope）、FM1.7.6 的表格/数学活窗矩阵（现在
scope 已就绪）互不阻塞；FM3（ASK-PANE 表单）已完成（带偏差）。
