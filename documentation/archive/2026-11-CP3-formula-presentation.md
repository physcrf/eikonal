# CP3 · 公式 presentation：source box → 子式 handle + accept

> 状态：**completed**，2026-11-24 归档。P0/P1/P2/CP3c 都已完成。接续
> [CP1](../archive/2026-11-CP1-clim-presentation.md) 的 P3；CP2/CP2b 已完成。
> 
> 依据：CP1 的 handle/kind/record 与 accept 已落地；`eikonal.math` 的公式已经有
> `math-formula` CLIM 类型、`formula-sub-boxes`（每个子式带 `BOX-SOURCE` 路径）与
> `formula-path-value` / `formula-path-replace` / `retypeset-formula`。本任务把
> 公式内部的 source box 投影成 presentation，并让 accept 能指认子式。

## 1. 目标（本窗口出口判据）

### P0 core 协议（CLIM-free / editor.base）

1. `eikonal.presentation:presentation-handle-kind-valid-p (handle node)` 泛型：
   默认比较 `node-presentation-kind`，包（math）可特化，让
   `math-formula` / `formula-subexpression` / `formula-operator` handle 仍按
   document path + revision 校验。
2. `inline-object-presentation-kind`：行内对象 → 节点 kind（默认
   `:inline-object`/`:link`；math 特化 `:math-formula`）。
3. `inline-object-sub-box-presentation-type` / `-kind`：对象自己决定某个
   `BOX-SOURCE` 子盒的 CLIM 类型与 kind（默认 NIL，math 特化
   `formula-subexpression`/`formula-operator`）。
4. `present-node-segment` 支持显式 `:presentation-type`；对象盒绘制后遍历
   `typeset-object-box-children`，按子盒几何逐条记 `:single-box` presentation，
   object = handle（document path + `:internal-path` 参数），granularity 是子式/算子，
   不按字符。
5. 公式整体仍记 `math-formula`；子式/算子记录只在公式可见时产生。

### P1 math 类型与只读命令

1. `eikonal.math` 新文件（尽量只加新文件，避免碰工作树里未提交的现有文件）：
   `formula-subexpression` / `formula-operator` CLIM 类型，注册 kind 表；
   `inline-object-presentation-kind` 特化为 `:math-formula`；子盒类型/kind 特化。
2. `formula-describe`：M-x/右键子式，报路径、纯文本/表达式、运算符。
3. `formula-copy`：把子式表达式/文本放进 kill ring。
4. `formula-operator` 的 source path：先给可识别的 form 头/算子标注；做不到时
   本窗口只出 `formula-subexpression`，`formula-operator` 留给 CP3b（在结果里写清）。

### P2 编辑命令

1. `formula-wrap`：对接受/指认的子式做 `:frac` / `:sup` / `:sub` / `:sqrt`，走
   `formula-path-replace` + `retypeset-formula`，在 document 事务里记录对象编辑
   （复用 `formula-note-object-edit` 或等价的 undo 闭包）。
2. `formula-replace`：用输入的表达式替换子式。
3. accept 子式：`read-command-arguments` 的 `formula-subexpression` 类型走 accept；
   M-x 与右键 translator 调同一条命令；Esc/类型不匹配/stale 的行为与 CP1 一致。
4. 验收：公式外光标/选区不变；进入公式编辑仍用原来的结构编辑器；undo 能退回
   wrap/replace；`formula-copy` 不修改文档。

### P3 验证

- `check-formula-presentation`：类型映射、子盒记录数、source path 与表达式对应、
  stale handle、accept 点击模拟、wrap/replace 的 document/undo 断言。
- 真实窗口：公式内点一个子式/算子，M-x `formula-describe`/`formula-wrap`；截图。
- 门禁 quick/full；新审计按现行 8 条判据决定是否进场（先手动）。

## 2. 不做

- 不改公式排版/TeX 盒模型；source box 只读。
- 不做完整 Lisp 对象 IDE、backtrace/inspector 的 presentation（CP4 候选）。
- 不把 record 写进 document。

## 3. 风险 / 协调

- `eikonal.math` 工作树当前有大量未提交改动（2026-11-23）；本任务尽量新建
  `presentation.lisp`，必要时只改 `packages.lisp` / ASD 的登记，避免覆盖别的窗口。
  开始实现前先确认 math 工作树状态；需要时先和用户确认是否可动现有公式文件。
- `formula-operator` 需要数学层知道“哪个 source path 是算子”；如果现有
  `annotate-formula-source-boxes` 只标参数，先把子式做完，算子标注单列 CP3b。

## 4. 文件所有权（预估）

- 新建：`eikonal.math/presentation.lisp`；`dev/audits/check-formula-presentation.lisp`。
- 修改：`code/presentation/handle.lisp`、`code/gui/clim-esa/base/presentation.lisp`、
  `base/typeset-paint.lisp`（子盒遍历）、`eikonal.editor.asd`、math 的 ASD/packages；
  文档：本文件、`tasks/README.md`、`documentation/README.md`。

## 5. 结果

（2026-11-23，P0/P1 完成，P2 未做。）

### 5.1 P0 core（已完成）

- `eikonal.presentation` 新增 `presentation-handle-kind-valid-p` 泛型（默认 exact），
  `presentation-handle-resolve` 改走它；`inline-object-presentation-kind` /
  `inline-object-sub-box-presentation-kind` 泛型；kind 表增加 `:object-internal`。
- `present-node-segment` 支持显式 `:presentation-type`；`present-typeset-paint` 在对象盒
  记录之后遍历 `typeset-object-box-children`，逐条记子式 presentation（handle 的
  `:INTERNAL-PATH` 是公式 source path）。
- 对象内部 accept：`presentation-accept-click` 先查上一帧段缓存（pane 坐标），
  命中后直接用 handle；段缓存没有时退回对象盒 + `inline-object-sub-box-source-at`。
  修了 pane-y / content-y 混用导致点击总是不命中的问题。

### 5.2 P1 math（已完成）

- 新文件 `eikonal.math/presentation.lisp`：`formula-subexpression` /
  `formula-operator` CLIM 类型、kind 登记（`:object-internal t`）、公式对象 kind、
  子盒 kind、handle kind 校验、`formula-describe` 与
  `formula-copy-subexpression-at`，以及右键 translator。
- `eikonal.math.asd` 依赖 `eikonal.presentation` 并加载新文件。
- `formula-operator` 的 source path 还没有标注，当前只出
  `:formula-subexpression`；按设计留给 CP3b，不假装有算子记录。

### 5.3 P2（已完成）

- `formula-wrap`（frac/sup/sub/sqrt）与 `formula-replace`：用 \`with-formula-edit
  :in-place\` 提交表达式，命令自己开 document 事务，并把事务 owner 设为当前 session；
  直接调用也能被 `session-undo` 撤回。
- 键盘 accept：对象内部 kind 支持 `文档路径:子式路径`（如 `1:0.0`）；公式整体仍可
  只输 `1`。`%accept-resolve-typed` 对 object-internal kind 走新解析。

### 5.4 验证

- `check-formula-presentation` 25/25，`@@@ FORMULA-PRESENTATION-OK`：
  公式整体 1 条 `:math-formula`；4 条子式 `(0) (0 0) (0 1) (1)`；
  handle 全部解析；kind/type/object-internal 正确；子盒几何在公式盒内；
  路径 `(0)` 的值是 `(+ x 1)`；`formula-copy` 进 kill ring。
- 真实窗口：公式 `before (frac (+ x 1) y)` 画成公式；点分子段
  `presentation-accept-click` 返回 `:formula-subexpression` handle，internal path `(0)`；
  `formula-describe` 显示「子式 0: (+ EIKONAL.MATH::X 1)」；`formula-wrap sqrt`
  后分子变成 `(SQRT (+ x 1))`，`session-undo` 恢复；`formula-replace "(* 2 x)"`
  后分子变成 `(* 2 x)`，再 undo 恢复。
- 算子：`(sin (+ x 1))` 的 `sin` 段点击返回 `:formula-operator` handle，
  `:internal-path (:operator)`、`:operator "sin"`；`formula-describe` 显示
  「算子: sin」；截图确认。
- `make check` / `./dev/check-all.sh --full` 均 `CHECK-ALL-OK`；
  `check-presentation` 48、`check-structured-presentation` 31、`check-block-fold` 12 仍绿；
  math 侧 `check-formula-inline` 9/9、`check-math-objects` 70/70。

### 5.5 CP3c 算子（已完成）

- 新增 `inline-object-extra-presentation-boxes` 协议：对象可以给出没有
  `BOX-SOURCE` 的额外盒。公式在 `presentation.lisp` 里按 form 头在 TeX 盒树中找
  算子字形（`sin` 这类 hlist、`+` 这类 CHAR），不修改 `formula.lisp`。
- 算子记录的 `:internal-path` 是 `(路径 :operator)`，`:operator` 参数保存名字；
  `formula-operator` handle 能解析到 inline-object，describe/copy 走算子分支；
  wrap/replace 对算子明确拒绝。
- 结构算子（frac/sqrt/上下标/矩阵）不投影，因为它们没有独立的字形盒。

### 5.6 遗留

- 无（`check-formula-presentation` 按现行政策手动跑，未进 8 条核心名单）。
