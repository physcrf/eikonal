# ME1 数学编辑 cell 模型统一

> 状态：`completed`（待效果确认；2026-12-25 立案、审查、作者确认契约并完成 ME1.0–1.6 实现与验证）。
> 基线：ME1 编辑原型 `5564bb8b`（审查时基线 `4c6da5c6`）；主实现 `cda9c134`、探针校准 `4c3b8537`、单格塌缩/gap 探针收口 `f0ef714f`，收口记录见 §5。契约与删除意图见 §1.5、§3.1、§3.1.1。
> 来源：作者 2026-12-25 反馈：最近一批数学环境 bug 暗示编辑设计有深层不统一（删除、空槽、光标、公式与文档的边界），要求仔细检查并把规划写进 tasks。
> 范围：公式编辑的“可编辑格（cell）”模型：字符叶的路径与替换、空槽/必需槽语义、光标左右侧、删除/清空/剪切/选区入口；以及它与 document position（gap、块内路径）、缓存失效、source-box/cell 索引的边界。
> 不做：不改 TeX 排版/公式语义；不重开 [RD8](RD8-formula-edit-refresh.md) 的性能优化；不重做整棵 document 模型；不并入聊天选择框/输入框等本轮无关的 UI 问题。
> 相关：[math-mode.md](../math-mode.md)、[model-and-interaction.md](../model-and-interaction.md)、[RD8](RD8-formula-edit-refresh.md)、[空槽留白账本](bugs/2026-12-25-empty.md)、[左缘退格/撤销账本](bugs/2026-12-25-undo.md)、[直立文字叶退格账本](bugs/2026-12-25-empty-vector.md)、[行内公式重排账本](bugs/2026-12-25-bug-2.md)。

## 0. 一句话

把数学编辑的“格”从散落在 Backspace/Delete/clear/cut/光标几何里的启发式，收成一份显式模型：**可停 cell 与 cell 内字符坐标、owner、必需槽 vs 删除残渣、caret offset/affinity、document gap/块内路径、缓存与盒索引各有唯一入口**。cell 本体以现有 `FORMULA-CELL-PATHS` / `FORMULA-CELL-INDEX` 为唯一来源；caret 字符叶、cell 和替换 owner 是不同角色，不再另立第二套 cell 本体，也不把字符叶导航路径当 cell path。

## 1. 检查结论（2026-12-25）

### 1.1 最近 bug 的共同点

这批修复都不是排版算法错误，而是同一个“cell”在四个地方用了不同口径：

- [空槽留白](bugs/2026-12-25-empty.md)：序列里删空一个格子后留下 `(EMPTY)`，只占宽不画画；随后只给 Backspace 的文本叶分支加了 splice。
- [直立文字叶退格](bugs/2026-12-25-empty-vector.md)：`(UPRIGHT "d")` 的字符串参数是导航 leaf `(node 0)`，替换时却把 `(EMPTY)` 写进字符串槽，节点构造报错；修法仍是该入口的局部 `butlast`。
- [序列左缘退格](bugs/2026-12-25-undo.md)：光标在相邻格左缘时退格删错格；同时 `.eikon` 文档页命令循环没有给 document 开事务，公式键入的 undo 为空。
- [行内公式与正文重叠](bugs/2026-12-25-bug-2.md)：原地对象编辑的 epoch、段落缓存递归、block 内对象 key 三处缓存口径不一致；修完一处后才发现是另一处。
- [块内公式删除](bugs/2026-12-25-c-bs-m-bs.md)：块内 `:delete-text` 的能力检查与顶层不是同一规则，公式/列表项内的对象要再修一次。
- [块尾 M-backspace / 跨块删除](bugs/2026-12-25-m-backspace.md)：document position 的 path 可以是“缝”（末段等于子节点数），很多消费者把它当节点 path；同一个缝还有两种写法。
- [行内公式光标](../../dev/probes/check-inline-formula-caret.lisp) 与 [标题公式光标](../../dev/probes/check-heading-formula-caret.lisp)：一个要求 2px 细条，一个要求默认半角宽；旧探针没有随后来的 caret 规则一起更新。

### 1.2 已确认的五类不统一

#### A. 字符叶有两种路径语义

- `math-number` / `math-variable` / `math-symbol` 的 cell path 指向节点本身；
- `math-text` / `math-upright` 把字符串参数暴露成 `(node 0)`，但真正可替换的是外层节点（见 `NODE-TYPESET` 的 TEXT/UPRIGHT 方法）。

Backspace 的文本叶分支已经有一个 `empty-path = butlast path` 的局部处理，但 `formula-editor-clear-cell`、`formula-editor-splice-character-range`、`formula-editor-cut`、`formula-editor-forward-delete` 仍按原始 path 替换；对 `(upright "d")` 按 Delete、选中 d 再删、或 cut 都会在字符串槽里写入 `(EMPTY)`/`MATH-EMPTY` 并报 `... is not of type VECTOR`。

检查时已加过一个局部止血：`FORMULA-TEXT-WRAPPER-P` / `FORMULA-TEXT-CELL-PATH`，并让 clear/cut/字符范围删除/forward-delete 使用它。它只覆盖这类崩溃，不构成 cell 模型统一，后续以 §3 的正式接口重新验收。

#### B. `EMPTY` 同时表示“插入/结构槽”和“删除残渣”

- 固定元数结构（FRAC/SUP/模板）需要保留 `(EMPTY)`；
- 变元序列 `LIST` 的内容格删空后，作者 2026-12-25 的 bug 口径要求立即摘格；
- `C-k` 明确要求保留槽；`cut` 的文档也写明保留结构；`forward-delete` 走 clear 留空槽；Backspace 又走 splice。

同一个 `(EMPTY)` 节点既可能是“可输入的空位”，也可能是“刚被删掉的字符残渣”。代码只能靠父节点 head、位置和当前操作猜，导致新 probe 与旧测试对 `(LIST F (LDELIM "(") (EMPTY))`、`(LIST F (EMPTY))` 等形状给出相反期望。详见 [空槽账本](bugs/2026-12-25-empty.md) 和 [左缘退格账本](bugs/2026-12-25-undo.md)。

#### C. 光标在 cell 左/右缘靠 offset=0 猜

`formula-edit-state-atom-caret-start-p` 本来就在区分单字符原子左右缘，但 `FORMULA-EDITOR-BACKSPACE-BODY` 的 2b 分支只用“offset = 0”判断“在左缘”。复现：键入 `a;` 后按 Backspace 得到 `|;|`（删掉了前一个 `A`，`;` 还在）；根焦点对 `f ( x` 按 Backspace 会落到错误格。后来加 `(formula-edit-state-offset state)` 回退也不能覆盖“刚键入新原子、offset=0 但光标在右缘”的情况。需要把左右缘做成显式 caret 状态，不能从 offset 反推；它不是 cell 的属性（见 §1.5、§3.1）。

#### D. document position 的“缝”被当成节点 path

`DOCUMENT-POSITION-FROM-PATH` 允许路径末段等于子节点数（gap）；`DOCUMENT-NODE-AT-PATH` 对 gap 返回 NIL。但：

- `%ENSURE-TEXT-RANGE` 的块内分支只检查起点节点，顶层分支检查整个范围；
- `%EDITOR-DOCUMENT-FLAT-OFFSET` 只按顶层节点累加；
- `TREE-DOCUMENT-FLAT-OFFSET` 专门补了“最深祖先末尾”的兜底；
- 公式/对象检测、光标附近对象、（M-backspace 的）词范围各自再做一套 gap 判断。

这是块尾退格、公式边界光标、块内对象识别等问题的共同来源之一。需要一份统一的 gap-aware position API，而不是在每个消费者里写 `butlast` / 相邻兄弟判断。

#### E. 块内/顶层逻辑与缓存失效各写一份

- `%ENSURE-TEXT-RANGE` 顶层与块内两套循环；
- `%PARAGRAPH-OBJECT-KEY` 原来只扫顶层，后来才补 block 递归；
- 公式节点查找有顶向下标与完整路径两套；
- 缓存键分别使用 `revision`、`document-edit-epoch`、`document-object-edit-epoch`、`document-structure-epoch` 和按节点 revision 的不同组合。

注意一个口径矛盾：`DOCUMENT-SURFACE-LAYOUT` 的注释说“公式原地编辑只推进 object-edit-epoch，edit-epoch 不动”，但 `NOTE-DOCUMENT-OBJECT-EDIT` 当前无条件推进 `edit-epoch`（见 `code/document/transaction.lisp`）。这说明缓存失效模型本身没有被写成一份可验证的契约；后续修缓存前要先统一这个模型。

### 1.3 检查时跑到的红灯

数学输入测试不在默认 `make test` 门禁里（`make test` 只跑纯层套件和 `eikonal.checks`；`eikonal.math` 的 ASDF test-op 也只包含 typesetting 测试）。2026-12-25 手动跑了 11 个相关文件，其中 4 个失败：

- `code/math/tests/check-formula-typing-engine.lisp`：2 项；含上面的 `a;` 回归和根焦点退格。
- `code/math/tests/check-formula-cell-invariant.lisp`：13 项；例如 `overbrace` 放在 matrix 格内时 `(1 1 1)` / `(1 1 1 0)` 找不到 source box，说明“每个 cell 都有盒”没有被 typesetter 全面保证。
- `code/math/tests/check-formula-input.lisp`：2 项导航失败；部分来自 2026-12-17 新增的“组格格位”与旧预期冲突。
- `code/math/tests/check-formula-inline.lisp`：1 项；测试 helper 仍按 `(third key)` 找段落节点，而 `%PARAGRAPH-KEY` 的结构已变，属测试过期。

审查复跑（当前未提交工作树）：`check-formula-typing-engine.lisp` **53 项/2 失败**、`check-formula-cell-invariant.lisp` **1904 项/13 失败**、`check-formula-input.lisp` **455 项/3 失败**、`check-formula-inline.lisp` **9 项/1 失败**。前两个与上面的红灯口径一致；input 比原记录多一项 `Backspace 把 ∏ 清成空槽并保留 body`（结果是 `(LIST A K)`，未提交原型把算符格当成序列格摘掉）；inline 失败仍是旧段落 key helper 的那一项。红灯数本身会随未提交原型漂移，这正说明 §1.4 的基线问题必须先解决。

人工探针也出现口径漂移：`check-math-bs-undo.lisp` 仍期待旧的中间态 `(EMPTY)`，而 2026-12-25 的 `062819f6` 已改成立即摘格；`check-inline-formula-backspace-splice.lisp`、`check-inline-formula-backspace-caret.lisp` 与 `check-formula-typing-engine.lisp` 对“剩余格/焦点/空槽”的期望互相冲突；`check-inline-formula-caret.lisp` 与 `check-heading-formula-caret.lisp` 对对象旁 caret 宽度也互相冲突。

**结论：当前不只是代码不统一，连“正确行为是什么”都没有一份统一契约；先把规则写下来，再改实现和测试。**

### 1.4 检查现场（工作树）

检查期间和审查期间工作树里有一组未提交的 `code/math/input-engine.lisp`、`structure.lisp`、`typed-input.lisp` / probe 改动（新增 `FORMULA-TEXT-CELL-PATH`、`FORMULA-EDITOR-SPLICE-CELL`、`FORMULA-EDITOR-FOCUS-AFTER-CELL-REMOVAL` 等），已经超出简单止血，覆盖了 ME1.1/ME1.2 的一部分行为。作者 2026-12-25 决定保留这些原型并作为基线提交（`5564bb8b`）。原型新增的 BIG 算符格回归已在该提交修复；这些原型后来在 ME1.1–1.6 里继续实现，最终结果见 §5。

### 1.5 审查发现（2026-12-25；作者已确认）

审查结论：方向成立，但审查时条款不能直接开工；下面几项是必须消掉的差异。本次只读代码/文档并复跑测试，未改生产代码。

- **已有 cell 本体，ME1 不得再立一套。** `code/math/formula.lisp` 的 `FORMULA-CELL-PATHS` / `FORMULA-CELL-INDEX` / `FORMULA-CELL-VALUE-P` 已定义“可停 cell”、复合格、合成源盒；TEXT/UPRIGHT 的 cell 是包装节点，其字符串参数 `(node 0)` 只是 caret 的字符坐标，不是 cell path。若 §3.1 的 `Cell` 把“导航 path”当 cell path，再另立 owner path，就会和这份本体并列成两套。必须选定现有 cell 本体，把字符叶导航路径在入口折成 canonical cell path；owner 可以不同于 cell：BIG/命名算符头格 `(node 0)` 的清除替换的是包含它的算符节点，TEXT/UPRIGHT 的 owner 是包装节点。owner 规则必须由节点类协议给出，不能只覆盖 TEXT/UPRIGHT，也不能假定 owner 等于 cell；现有 `FORMULA-OPERATOR-HEAD-CELL` / `FORMULA-REPLACEMENT-FOCUS-PATH` 已编码算符头规则，新模型必须继承，不能像工作树原型那样绕过。
- **`:side` 是 caret 状态，不是 cell 状态。** 同一个 cell 的左右两端都可能停光标，side 不能挂在一个 cell 上；`a;` / `f ( x` 的问题是把“哪个字符叶、什么 offset、边界属于左格还是右格”混在 offset=0 里。当前 edit-state 已经有 `path`、`offset`、`atom-caret-start-p`、`text-entry`/`text-run`/typing path 等字段，§3.1 再加一个 `:side` 会变成新的第五套判定。应先定义唯一的 caret anchor（字符叶/格 + 字符 offset + 边界 affinity），所有键入、移动、绘制、退格、删除只读写它，并列出旧字段的替换/删除；多字符 number/text 的中间 offset 必须保留。此 affinity 属于 math edit-state，不要与 document caret 的 `side` 混名。
- **canonical gap 已有规则，缺唯一实现。** `documentation/model-and-interaction.md` §2 已把 canonical gap 定义为 `(run, len)` 折到下一个缝隙后的唯一拼法，并写明“GUI 只存这种”。ME1 不应另起概念，而应把该规则落成一个 document 层转换/解析入口，再让消费者改调；ME1.3 必须写死具体表示（容器尾缝还是下一节点 offset 0）、正反转换、比较/排序、范围端点和块内/顶层递归行为。
- **fingerprint 要按粒度定义，不能都读一个全局 key。** 当前 layout 键是全局 `(edit-epoch object-edit-epoch)`，段落键是全局 `object-edit-epoch` 加每个对象的 node revision；`NOTE-DOCUMENT-OBJECT-EDIT` 还会无条件推进 `edit-epoch`，与 `DOCUMENT-SURFACE-LAYOUT` 注释“edit-epoch 不动”矛盾。若“所有缓存只读这一处”被实现成一个全局标量，会把 RD8 的按节点失效重新放大成整篇失效。契约应是“一个真相源 + 按消费者投影”：文档级 epoch 只做兜底，命名节点的对象编辑只推进该节点 revision，逐项写出哪些缓存必须降级到全局。
- **工作树已有 ME1.1/ME1.2 原型，基线仍未固定。** 未提交的 `formula-text-cell-path`、`formula-editor-splice-cell`、`formula-editor-focus-after-cell-removal` 与已提交的 `062819f6`“序列格删空即摘”已经构成行为原型；继续把它们当“仅局部止血”会让设计、审查和验收都落在脏工作树上。上面 `check-formula-input` 新增的 `∏` 算符格失败也来自这套原型：BIG 算符头格 `(node 0)` 的 owner 是 BIG 节点，不是序列里的可变元格，不能直接套“序列格删空即摘”。开工前需定归属、提交并记录 SHA。
- **审查时缺一张作者可拍板的删除意图表。** 当时 §3.1 只有选项，没有逐命令的候选结果；ME1.0 的出口却是“契约评审通过”。当时必须确认：变元序列内容格在 Backspace/Delete/C-k/cut/选区删除后摘除还是留槽；定元数槽/模板占位保留；唯一子格/整条序列删空、空公式根删除的归一形状；字符范围删空后的 caret 去向；各命令的 undo 步长。现已落到 §3.1.1。
- **ME1.0 的清单漏了 cell 的既有消费者。** 除删除/空槽入口外，还要枚举 `FORMULA-CELL-PATHS` / `FORMULA-CELL-INDEX` / `FORMULA-SUB-BOXES` / `FORMULA-INK-BOX` / 命中 / 呈现 / 选区 / 源盒的消费者，以及粘贴、模板、变体和 presentation 命令；否则 ME1.5 的 source-box 修复会和 cell path 迁移互相打脸。

**作者确认（2026-12-25）**：删除语义选 A，边界按 §3.1.1 的建议；不新增数学测试门禁（与以前一样，不建 `make test-math`）；§3.1 的技术口径全部确认。未提交原型保留并修复 BIG 回归后提交为基线 `5564bb8b`。因此上面“必须确认 / 阻塞”的条目已关闭，保留作落地与验收依据。

## 2. 目标与非目标

### 2.1 目标

- 写出一份 math cell 契约：以现有 cell 本体为准，定义 cell 身份/canonical path、caret 字符坐标、owner 规则、必需槽与内容格；不再另立第二套 cell 本体；所有编辑命令只使用这一份模型。
- 删除/清空/剪切/选区/粘贴/模板命令的意图显式化；按作者 2026-12-25 确认的 A 口径，Backspace/Delete/整格选区删除是“删内容”，C-k/cut 是“留槽”；同一意图下只有一个结果，不同意图可以不同。
- 光标的字符 offset 和边界 affinity（左右侧）成为显式 caret anchor；`a;` 和 `f ( x` 这类根焦点/新键入原子不再删错格。
- document position 的 gap 与块内路径有统一解析入口；块内/顶层不再各写一条能力检查、flat offset、对象查找。
- 缓存失效使用一处可验证、按消费者分粒度的 change fingerprint；`cell` 的 source-box 覆盖有统一保证。
- 数学编辑测试维持现状：不新增门禁，也不建 `make test-math`；旧 probe/新语义对齐，测试仍按文件头命令独立复跑。

### 2.2 非目标 / 不做

- 不重写 TeX 排版算法、数学语义或公式节点类；只补 cell 所需的 source-box / 元数据。
- 不重开 RD8 的性能工作；改动不得让公式键入/删除的 band/full 指标退化。
- 不把整个 document 位置协议推倒重来；即使要规范 gap，也保留现有 API 的兼容路径，先做 gap-aware helper。
- 不把聊天选择框、输入框、AI 状态栏等本轮无关 UI 并入本任务。
- 不新增数学编辑测试门禁；测试仍按文件头命令手动复跑。
- 不通过降低校验/忽略错误来让探针变绿。

## 3. 设计与实现口径

### 3.1 已确认的契约（2026-12-25）

1. **Cell**
   - 可停 cell 就是现有 `FORMULA-CELL-VALUE-P` / `FORMULA-CELL-PATHS` 定义的集合（text/character leaf、EMPTY、literal delimiter、有内容的形式）；TEXT/UPRIGHT 的 cell 是包装节点，其字符串参数 `(node 0)` 是 cell 内字符坐标，不是 cell path。
   - cell 的 canonical path 就是 `FORMULA-CELL-PATHS` 的 path；owner 默认等于 cell，但有例外：BIG/命名算符头格 `(node 0)` 的清除替换包含它的算符节点，TEXT/UPRIGHT 的 owner 是包装节点。如果编辑接口仍接收字符叶路径，必须在入口处折成 canonical cell path 后再求 owner，不能把“导航 path”直接当 cell path。
   - `:kind` / `:required-p` / `:slot-p` 由节点类型和父节点/arity 计算，必须覆盖所有 `math-node` 类、裸字符串、literal delimiter、BIG/算符头格和复合格，并列出根 `NIL` 的独立处理；`FORMULA-CELL-PATHS`、`FORMULA-CELL-INDEX`、source box、命中、呈现、选区、编辑共用这份分类。owner 解析走节点类声明/协议，不能只硬编码 TEXT/UPRIGHT，并继承现有 `FORMULA-OPERATOR-HEAD-CELL` / `FORMULA-REPLACEMENT-FOCUS-PATH` 的算符头规则。
   - 三类地址分开命名：formula cell path、公式内字符叶/offset（不是 cell）、document node/gap path。
2. **空槽**
   - 作者 2026-12-25 选 A（按命令意图）：把“残渣”限定为事务内的中间态；命令结束后树里只保留结构必需槽、模板占位和显式留槽，变元序列的内容格在“删内容”时摘除、在 C-k/cut 时清成 EMPTY。逐项结果见 §3.1.1。
   - 删除命令统一入口：`formula-editor-delete-cell` / `-clear-cell` / `-cut` 各自显式表达意图；序列 `LIST` 内内容格删空后的去留、唯一子格和整条序列删空后的归一形状由同一处决定。
   - C-k/cut 的“保留槽”与 Backspace/Delete 的“删除内容”不共用隐式判断。
   - 算符头格（BIG/命名算符的 `(node 0)`）单独写 owner/删除规则：清成 EMPTY、保留 body，不从序列摘格；原型曾因此把 `∏` 连同 body 摘掉，回归已在基线 `5564bb8b` 修复。
3. **Caret anchor / affinity**
   - caret 是 edit-state 的状态，不是 cell 的属性：唯一的 anchor 由字符叶/格 path、字符 offset 和边界 affinity 组成；affinity 只在格边界有意义，多字符 number/text 的中间位置由 offset 表达。
   - `offset = 0` 时“左缘还是右端”只能由 affinity 回答；2b、移动、光标绘制、命中、Backspace/Delete 都读写这一个 anchor。
   - 与现有 `path` / `offset` / `atom-caret-start-p` / `text-entry` / `text-run` / typing path 对齐，明确保留、替换和删除哪些；不再新增一个 cell 级 `:side`。math 的 affinity 与 document caret 的 `side` 分开命名。
4. **Document position**
   - 以 `model-and-interaction.md` §2 的 canonical gap 规则为准，提供一个 document 层转换/解析入口（例如 `document-position-node` / `document-position-owner`）；ME1.3 先写死具体表示、正反转换、比较/排序和范围端点，所有取节点/偏移/范围的代码经过它；
   - 块内与顶层使用同一个递归遍历，不再写两条循环。
5. **Change fingerprint**
   - 一处描述 document 的 revision/edit/object/structure 变化（含按节点 revision），但按消费者投影出粒度：文档级 epoch 做兜底，命名节点的对象编辑只推进该节点 revision；逐项写出 layout/paragraph/numbering/text-index/presentation 的失效键、哪些情况降级到全局。
   - 先写契约与测试，再把 layout/paragraph/numbering/text-index/presentation 逐步接上，避免大爆炸式改缓存。
6. **Cell box**
   - 只有 canonical cell 必须有 source box（或用现有 `FORMULA-CELL-INDEX` 给出合成盒）；字符叶内部坐标只要求 ink box。每个 cell path 恰好有一个真实/合成盒对应的入口，不另建第二个索引；typesetter 对每个 node 类型的 path tagging 与 cell 本体统一。
   - HPHANTOM / VPHANTOM / SMASH 的后代是**显式 no-box synthetic cell**：TeX 语义本来就丢掉宽度、高度/深度或墨迹，不能要求正尺寸盒。除此以外的 canonical cell 仍须真实/合成盒；`check-formula-cell-invariant` 对这三类显式豁免并保留其余检查。

### 3.1.1 删除意图表（作者确认 2026-12-25）

总原则 A：**按命令意图**。Backspace/Delete/整格选区删除 = 删内容；C-k/cut = 留槽；FRAC/SUP/模板 = 永远留 EMPTY。

| 场景 | 已确认结果 |
| :--- | :--- |
| 变元序列内容格，Backspace/Delete/整格选区删除 | 摘格（含 literal delimiter、TEXT/UPRIGHT 整叶） |
| 变元序列内容格，C-k/cut | 清成 EMPTY，保留结构 |
| 定元数槽 / 模板 | 保留 EMPTY；空槽上 Backspace 仍按现有规则折叠父结构 |
| literal delimiter `(LDELIM "(")` | `f(` + Backspace → `f`；不再留 `(LIST F (EMPTY))` |
| BIG/命名算符头格 `(node 0)` | 清掉算符为 EMPTY，保留 body；不从序列摘格 |
| TEXT/UPRIGHT 整格被字符范围/Delete 删空 | 按删除意图处理：变元序列摘格，定元数槽留 EMPTY；绝不往字符串槽写 EMPTY |
| 序列归一 | 删掉一格后只剩一格时塌成该格；不生成空 LIST；本身只有一格且清空时保留一个 EMPTY |
| 删除后 caret | 中间格 → 下一格左缘；末尾 → 新末尾；塌缩 → 结果格末尾；不回公式头 |
| 空公式根 / 空自动配对 fence 上 Backspace | 维持现有：删整个公式对象 / 整个环境 |
| undo | 一次结构删除/C-k/cut = 一步；连续键入/删除按现有合并 |
| 空槽表示 | 不新增 `math-slot` 等节点；EMPTY 只表示结构必需槽或显式留槽；删除残渣不进入持久树 |

### 3.2 切片

| 切片 | 内容 | 依赖 | 出口 |
| :--- | :--- | :--- | :--- |
| ME1.0 契约/清单 | 按 §3.1 契约与 §3.1.1 删除意图表做清单；枚举所有 `formula-empty-slot` / `clear-cell` / `splice` / `cut` / 字符范围/粘贴/模板/变体入口、现有 cell path/index/source-box/命中/呈现消费者、edit-state 光标字段和所有 gap/block 消费点；在固定基线 `5564bb8b` 上复跑并分类当前红灯。 | — | 契约与删除意图表已确认；红灯逐条分类（真 bug / 旧语义）；记录基线 SHA、命令、总数/失败数和旧字段去留；不改生产语义。 |
| ME1.1 canonical cell + caret anchor | 以现有 cell 本体为准，把字符叶导航折成 canonical cell path，owner 由节点类协议给出；引入 caret anchor/affinity；改 clear/cut/字符范围/forward-delete/Backspace 2b；删除/替换旧 state 字段；测试 `(upright "d")`、多字符 number/text、`a;`、`f ( x`、序列边界、BIG 算符头。 | ME1.0 | 上述入口只操作 canonical cell/其 owner，不再构造非法节点或让 owner 规则散落；`check-formula-typing-engine`、字符范围/退格探针按新契约绿；旧字段清单执行完毕。 |
| ME1.2 删除/清空意图统一 | 按 §3.1.1 落 slot vs 残渣；实现统一 delete/clear/cut 入口；覆盖 Backspace/Delete/C-k/选区删除/模板/粘贴/变体；明确序列归一和 undo 步长；更新旧测试与 probe。 | ME1.1 | 同一格在不同删除意图下有明确、写下的结果；序列/定元数/模板/BIG 算符四类测试和 undo 全绿。 |
| ME1.3 Document gap/块内路径统一 | 按 `model-and-interaction.md` 的 canonical gap 规则落唯一实现；递归 node/path 遍历；修 `%ENSURE-TEXT-RANGE`、flat-offset、公式/对象检测、块内公式节点查找；补块尾/M-backspace/公式边界探针。 | ME1.0 | 具体 gap 表示、正反转换和范围端点写死；块内/顶层同一规则；相关探针绿；不改变既有合法位置语义。 |
| ME1.4 缓存 fingerprint 统一 | 写出一处真相源到各消费者的粒度矩阵；明确 object-edit vs edit-epoch vs structure-epoch；统一 layout/paragraph/block/numbering/text-index/presentation 的失效键与递归 key；修正注释和误导账本。 | ME1.3 | 每类变更只失效契约规定的范围；对象编辑、块内对象、结构增删的缓存测试全绿；RD8 的 band/full 指标不退化（以任务页 §5 记录为基线）。 |
| ME1.5 source-box/cell 覆盖 | 以现有 cell path/index 为唯一索引；补 overbrace-in-matrix 等缺失 path tagging；只给 canonical cell 建真实/合成盒；不改变视觉输出。 | ME1.0（设计可并行，但与 ME1.1 合并验收） | `check-formula-cell-invariant` 全绿；每个 cell path 恰好有一个盒入口；点击/光标走 cell index，不落回几何兜底。 |
| ME1.6 回归整理（不设门禁） | 不新增数学测试门禁、不建 `make test-math`；整理旧 probe、补真实窗口/离屏 frame 证据；保证每个检查仍能按文件头命令独立复跑；在任务页 §5 记录命令与数字。 | ME1.1–ME1.5 | 旧语义测试清理完成；§5 有完整命令/数字记录；不再声称默认流程会拦截数学回归。 |

### 3.3 开工边界（已执行）

- 基线和契约已冻结（§1.4/§1.5、§3.1/§3.1.1）；ME1.0–1.6 已按该口径完成（§5）。后续如再开切片，ME1.0 与 ME1.1 不要同时改 `%ENSURE-TEXT-RANGE`/缓存/box；后三块会互相干扰，按切片顺序。
- `code/math` 与 `code/gui/clim-esa` 的公开边界不动；cell 抽象先放在 math 内部，需 GUI 的只有“把 document position 解析成对象/位置”这一层，不放 math→GUI 私有调用。
- 所有切片都要保留现有 undo 合并、模式能力门、对象重排和 presentation；不靠绕过这些路径换速度。
- 改动前后分别跑 [字符叶/退格探针](../../dev/probes/check-inline-formula-backspace-splice.lisp)、[退格焦点探针](../../dev/probes/check-inline-formula-backspace-caret.lisp)、[数学输入测试](../../code/math/tests/check-formula-input.lisp)、[cell 不变量](../../code/math/tests/check-formula-cell-invariant.lisp)、`make test`、`make test-fast`；GUI 光标/点击改动加离屏 frame 探针。数学编辑测试不设新门禁，按文件头命令手动复跑。

## 4. 风险 / 未决问题

- **TEXT/UPRIGHT 是否最终扁平化**：如果让它们像 number/variable 一样以节点为叶，会改 typesetter source path、光标/命中与不少 probe/测试。ME1 以现有 cell 本体（包装节点是 cell、`(node 0)` 只是字符坐标）为准，不以 TEXT/UPRIGHT 专用 helper 过渡，BIG 算符头等 owner 规则一起由节点类协议给出；长期是否扁平化另作决定，不能阻塞本次 canonical cell 收敛。
- **跨容器范围**：同一容器（顶层或块内）的范围走 `DOCUMENT-FRAGMENT` 的节点序列；端点分属不同 parent/层级时仍保留历史兼容分支（owner/顶层块检查），不是完整的递归列举。`check-cross-block-edit-repaint.lisp` 仍因“另有一个 document 事务”失败——该探针在 86914d8f（ME1 代码前）也失败，不是本次引入；作为独立事务问题留在风险中。
- **缓存与性能**：统一 fingerprint 让 layout/paint/paragraph/numbering/presentation 都经同一 helper 投影；RD1 公式键入/删除仍走行带（display/inline p95 16–18ms，band 全命中，full/fallback 0）。完整论文规模基准 `check-rd8-paper` 也跑了两遍，均 6/0、节点/公式计数与 RD8 基线一致、no full/fallback；顶部大公式 band p95 两次为 160/57ms、普通公式 36/63ms（RD8 记录 37/68ms），p95 受每键 GC 方差影响，不新增门禁。规模 p95 的根因仍是 RD8/RD9 已记录的版面重建/GC，不是本次缓存键投影。
- **source-box / 视觉**：为让 overbrace 在 text style 下有可寻址的盒，修正了 `:stack` 在非 display 样式不产出盒的隐藏缺陷（原先宽 0）；accent+subscript 的 source 包装保留内层路径。typesetting 套件 678 项通过；HPHANTOM/VPHANTOM/SMASH 后代显式列为 no-box。
- **无新门禁的回归风险**：作者明确不新增数学测试门禁；ME1.6 只能保证文件可独立复跑、§5 有记录，不能承诺默认流程会拦截同类回归。

## 5. 实现记录

2026-12-25 ME1.0–1.6 完成，状态改为 completed（待效果确认）。无新增数学测试门禁。

- **ME1.0 清单/红灯分类**：复跑数学检查与相关探针，初始红灯逐条归因并关闭：
  - typing-engine 2/53：`a;` 把新算符的 offset=0 当左缘、根焦点把最后叶当左缘 → 真 bug，已修；
  - input 2/459：组格格位后 Right 先到父/根格 → 旧断言，已按新格位更新；
  - inline 1/9：段落缓存 helper 仍读 `(third key)`，实际节点表在第四项 → 测试 helper 更新；
  - cell-invariant 13（3 个 node-class 样例缺失、3 个 accent/subscript 点击、7 个 overbrace 源盒）→ 样例补全、source 层级保留、text-style stack 修复，详见 ME1.5；
  - literal delimiter 旧期望（`f(` 退格后留 EMPTY）→ 按 §3.1.1 改。
  入口清单覆盖 clear/cut/char-range/forward-delete/Backspace/整格选区、粘贴/模板/变体相关分支；cell 消费者覆盖 `formula-cell-paths`/index/sub-boxes/ink-box、命中、呈现、选区；gap 消费者覆盖 `%ensure-text-range`、flat-offset、`session-object-at`。
- **ME1.1 canonical cell + caret**：新增 `FORMULA-CARET-AT-CELL-LEFT-EDGE-P` 作为删除/2b 的唯一左右缘判断，显式 focus 对单字形算符写入 `atom-caret-start-p`，根焦点把最后叶定在末尾；TEXT/UPRIGHT 仍经既有 `formula-text-cell-path`，算符头 owner 仍由 `formula-operator-head-cell`/`formula-replacement-focus-path` 给出，没有另立 Cell 结构。`check-formula-typing-engine` 现在 53/0。
- **ME1.2 删除意图**：`formula-editor-splice-cell` 对可见 LIST 内容格删空即摘、只剩一格时塌成该格（纠正了 `cda9c134` 一度保留单格 SEQ 的改动），`formula-editor-splice-character-range`、forward-delete、Backspace 原子分支都走同一意图；`formula-selection-delete-plan` + marker cleanup 处理整格选区删除（BIG 算符头只清、不摘），`formula-rewrite-selection`/cut 的 owner 路径映射补齐；C-k/cut 保持 EMPTY。新增 `code/math/tests/check-formula-cell-delete.lisp`（12 项：Delete/C-k/cut/选区/定元数/跨 TEXT/多格 cut/BIG/undo）。
- **ME1.3 document gap**：新增 `document-position-node` 与 `document-position-owner`（容器尾隙 owner=容器，根尾隙无 owner）；`tree-document-flat-offset` 改用这两个入口；GUI `%editor-document-flat-offset`/`%editor-document-position-at-flat` 统一委托 surface 位置适配器；`%ensure-text-range` 同容器走 `document-fragment` 节点序列并共用 `%ensure-editable-node`，`session-object-at` 用 owner 找块内对象。新增 `dev/probes/check-document-position-gap.lisp`（10 项）。
- **ME1.4 缓存指纹**：新增 `document-change-fingerprint`（:edit/:object/:structure）和 `document-object-edit-fingerprint`；layout/paint/typeset/numbering/paragraph/presentation 的键统一经这两个 helper 投影。`documentation/tasks/bugs/2026-12-25-bug-2.md` 中“只推进 object-edit-epoch”的旧观察已加更正说明。
- **ME1.5 cell box/source-box**：`code/math/typesetting/mlist.lisp` 让 :stack noad 在非 display 样式也产出盒（修复 text-style overbrace 宽 0、源盒缺失），`absorb-accent-scripts` 不再跨不同 source 层级吃脚本（accent/subscript 点击回到语义格）；HPHANTOM/VPHANTOM/SMASH 后代显式列为 no-box。`check-formula-cell-invariant` 为 1926/0，typesetting 套件 678/0。
- **ME1.6 回归整理**：更新 `check-math-bs-undo`、`check-inline-formula-backspace-caret`、`check-inline-formula-caret`、`check-heading-formula-caret` 的旧语义/旧宽度断言；新增 document-gap 探针和 cell-delete 检查。不新增门禁、不建 `make test-math`。

### 5.1 验证（2026-12-25）

- 数学检查：typing-engine 53/0、input 459/0、cell-invariant 1926/0、inline 9/0、cell-delete 12/0、source-boxes 85/0、char-range-edit 8/0、caret-selection 24/0、literal-delimiters 19/0、nodes 全过、undo 15/0、click 49/0、structure 78/0、input-state 53/0。
- 探针：backspace-splice 5/0、backspace-caret 10/0、math-bs-undo 10/0、document-gap 10/0、inline-formula-caret 13/0、heading-formula-caret 7/0、math-env-delete 7/0、word-kill-block-end 3/0、cross-run-block-span 2/0、inline-formula-relayout 8/0。
- `make test`：核心 388/0，文档/排版/API 纯套件全过；typesetting 套件 678/0。
- `check-rd1-formula`：21/0；display 键入 repaint p95 18ms、删除 16ms；inline 键入 16ms、删除 17ms；band 30/15 全命中，full/fallback 0。
- `check-rd8-paper`（完整论文，`../main_v2.eikon`）：两个独立离屏复跑均 6/0；打开约 3.7–3.8s（full 7、band 0、fallback 0），总节点 7398、公式 2552（display 142 / inline 2410），与 RD8 记录一致；顶部大 display 公式 band p50 25–28ms / p95 57–160ms、普通公式 p50 17–24ms / p95 36–63ms；两遍都没有新增 full/fallback。p95 的差异来自每键 GC 方差，保留为 RD8/RD9 规模风险，不是 ME1 门禁。
- 已知独立红灯：`check-cross-block-edit-repaint.lisp` 在 86914d8f 和当前都因“另有一个 document 事务”失败，与 ME1 diff 无关，保留为后续事务问题。
- 主要改动：`code/math/{input-engine,structure,typed-input}.lisp`、`code/math/typesetting/mlist.lisp`、相关 math tests/probes；`code/document/{protocol-document,objects,packages}.lisp`、`code/base/document-session-positions.lisp`、`code/file-io/tree-document-text.lisp`、`code/gui/clim-esa/{document-surface-layout,document-surface-paint,editor-edit-apply}.lisp`、`code/typesetting/{engine-document,numbering}.lisp`、`code/presentation/handle.lisp`、`documentation/{math-mode.md,tasks/ME1-math-edit-cell-model.md,tasks/bugs/2026-12-25-bug-2.md}`。

## 6. 证据 / 入口

- 检查时跑过的数学测试：`code/math/tests/check-formula-{input,typing-engine,caret-selection,cell-invariant,cell-delete,source-boxes,char-range-edit,nodes,undo,click,inline,structure}.lisp`、`code/math/tests/check-input-state.lisp`。
- 相关探针：`dev/probes/check-inline-formula-backspace-splice.lisp`、`check-inline-formula-backspace-caret.lisp`、`check-math-bs-undo.lisp`、`check-document-position-gap.lisp`、`check-cross-run-block-span.lisp`、`check-cross-block-edit-repaint.lisp`（已知独立事务红灯）、`check-math-env-delete.lisp`、`check-rd1-formula.lisp`、`check-inline-formula-caret.lisp`、`check-heading-formula-caret.lisp`。
- 代码入口：`code/math/{structure-path,structure,nodes,formula,node-typeset,input-engine,input-mode,typed-input}.lisp`、`code/math/tests/`、`code/typesetting/{engine-document,content-lines}.lisp`、`code/gui/clim-esa/{document-surface-*,document-editor-commands,base/document-session-positions}.lisp`、`code/file-io/tree-document-text.lisp`。
- 现有 cell 本体/源盒入口：`code/math/formula.lisp` 的 `formula-cell-paths`、`formula-cell-index`、`formula-cell-value-p`、`formula-sub-boxes`、`formula-ink-box`；算符头 owner 规则见 `code/math/structure-path.lisp` 的 `formula-operator-head-cell` 与 `code/math/structure.lisp` 的 `formula-replacement-focus-path`；canonical gap 规则见 `documentation/model-and-interaction.md` §2。
- 各检查文件头仍保留独立的 `sbcl --non-interactive --load ...` 复跑命令；上述红灯已分类关闭，未关闭的 `check-cross-block-edit-repaint` 作为独立事务红灯记录在 §5.1。
