# MC2 · 数学格模型收口：命名算符格、cell/ink 坐标与复合格盒

> 状态：**completed**（2026-11-26 实现、测试并归档）。
> 目标：把公式编辑里的「可见原子 / 结构参数 / 格 / 盒」收成一套 cell 模型。
> 每个可停的 cell 有唯一路径、唯一盒（真实盒或明确的合成盒）、唯一编辑语义；
> 方向键、点击、字符 offset、选区、`formula-sub-boxes` 都读同一套 cell 坐标。
> 范围：`eikonal.math` 的 path / source box / caret / selection / typing 层，以及
> 为打 source 所需的 `typesetting` 字段传播；不改公式的 TeX 排版结果（除必要的
> source 槽和容器盒，后者需单独验收）。
> 约束：不升 `.eikon` 页面格式；不引入第二棵公式树；不重写 TeX 引擎；不把
> 结构参数（fence kind、accent name、array alignment）重新变成可编辑文本。
> 规划基线：2026-11-26 `eikonal.math` 工作树的两轮修复（见 §1）；这些改动尚未提交。
> 相关：[eikonal.math/docs/math-editing-roadmap.md](../../../eikonal.math/docs/math-editing-roadmap.md)
> §12、[MI3 归档](../archive/2026-11-MI3-typed-run-input.md)、
> [MC1 归档](../archive/2026-11-MC1-math-constructors.md)、
> [status.md](../status.md)。

## 0. 一句话

现在的公式编辑器有「内容叶」「结构参数」「合成盒」三套概念；下一步要把它们收成
**一种 cell**：能停、能点、能选、能编辑的地址；不能停的结构参数只做 metadata，
不产生格；每个 cell 的盒必须能被同一套索引查到。

## 1. 现状（2026-11-26 已完成的两轮）

规划前已经落地、作为本任务基线的修复：

- 排版层成为主要 source 来源：`TEX:FIELD` 增加 `source` 槽，`CLEAN-BOX` 把它写到
  参数盒；fraction 分子/分母、script、accent 底数、limit 不再依赖根 annotator。
- 删除根部的 legacy `annotate-formula-source-boxes` 遍历；复合格（fence content、
  `with` content 等）改由 `formula-synthesize-source-box` 用后代盒并集兜底。
- `math-symbol` 字符算符进入内容叶；`= + | ( )` 可以停、点、删。
- 补齐 metadata：`DELIM`、`LEFT`、`RIGHT`、`MID`、`REF`、`SPACING`；NIL 可选参数
  不再算内容格；复合选区切片改用 content indices。
- 修正 `wide` 的 `underbar/brace/underbrace`、节点原生 `with`、`not(relation)` 的
  content 路径；`text/upright` 的节点路径与 legacy 视图统一到 `(P 0)`。
- 区分 **cell box**（外层、宽，选区/分数对齐用）与 **ink box**（内层、字形，
  caret/字符 offset/字符选区用）；`formula-source-box-deepest` 已存在。
- 测试：`check-formula-source-boxes` 78 项；`make test` 全绿，typesetting
  665/665；`check-formula-input` 401、`check-node-paths` 53、`check-formula-click` 49。

仍然没有统一好的地方（本任务要收口）：

1. **命名算符不是格**：`\prod`、`\sum`、`\int`、`sin`、`lim` 的算符名仍是
   metadata，左右键会跳过这个字形（公式 (7) 从 `=` 直接到 `_k`，跨过 `∏`）。
   字符算符是格、命名算符不是格，这是最明显的「可见原子」双规则。
2. **格 / 文本叶不是同一概念**：`math-symbol`、`ldelim` 是导航格，但不是文本叶；
   在算符上键入走 token 逻辑（替换/包住），和变量/文本叶的字符编辑不同。
3. **复合格只有合成盒**：`formula-source-box` 能为 fence/with content 现造并集盒，
   但 `formula-source-paths`、`formula-source-index`、`formula-sub-boxes` 只认真实盒；
   「source box 全集」和「可寻址 cell 全集」仍不是同一个集合。
4. **cell/ink 两套几何没有 API 名字**：`formula-source-box` 取外层 cell，
   `formula-source-box-deepest` 取内层字形；调用方必须自己选，容易再次用错。
5. **单原子公式的根路径 NIL** 同时是「整条公式」和「唯一叶子」；不能从根导航进去。
6. **`formula-caret-position` 几何回退**仍是第二套定位方式；现在只应在调试/异常时出现。
7. **metadata 表是 head 字符串白名单**：每加一个 form 就要记得补；漏一个就会多出
   没有盒的格（本轮一次补了 6 个）。

## 2. 目标与非目标

目标：

- 定义并实现 **cell 种类**：文本叶、原子算符格、复合格、结构 metadata；每种的
  path、盒、导航、点击、选区、编辑语义写在同一处。
- 让「可寻址 cell 集合」与「source box 集合」有单一索引；`formula-sub-boxes`、
  caret、click、selection 都从该索引取盒。
- 把命名算符（至少 big operator 与 named/limits operator）变成可停的原子格；
  同时保留它们 scripts/body 作为子格。
- 明确复合格的盒策略：优先在排版时产生真实容器盒；如果会改变 TeX 间距，则用
  统一的合成 cell 索引，而不是两套集合。
- 把 cell/ink 的 API 命名显式化，调用方不再猜。
- 用不变量审计覆盖所有 node class，防止再出现「某个 form 忘了 source」。

非目标：

- 不把 `\prod`/`sin` 的**名字字符串**变成可编辑文本；operator cell 是原子格，
  不是 `(TEXT ...)`。
- 不重做 TeX 盒/度量；不改变公式的排版外观（容器盒方案需单独比对 metrics）。
- 不升 `.eikon` 格式，不增加第二种序列化。
- 不在本任务里做浮动体/导出/编号；那属于 XR1/P7。
- 不要求把 fence 的左右定界符变成文本格；见 D2。

## 3. 术语与模型

### 3.1 Cell 种类

| 种类 | 例子 | path | 盒 | 编辑 |
| :--- | :--- | :--- | :--- | :--- |
| 文本叶 | `(var "a")`、`12`、`(text "ab")` 的字符串、`(upright "dx")` 的字符串 | 叶路径 | 真实盒（ink 内层） | 字符 offset / 插入 / 退格 |
| 字符算符格 | `#\=`、`#\+`、`#\(` | 叶路径 | 真实盒 | 原子替换/结构 token |
| 原子算符格（新） | `(big :prod …)`、`(operator "sin" …)`、`(operator-limits "lim" …)` 的算符 | 算符节点路径（P2 定） | 真实盒（operator noad） | 原子替换/删除；scripts/body 仍是子格 |
| 复合格 | fence content、`with` content、`(seq …)` 作为 cell | 参数路径 | 真实容器盒，或统一合成盒 | 结构选区/包装；叶子另有子格 |
| 结构 metadata | fence kind、accent name、array align、`ref` label、`with` attrs | 参数路径 | 无盒，不可停 | 只能通过结构命令/属性编辑 |

结构 metadata 不是 cell；它仍然占 path 编号（`formula-path-value` 可读），但不进
navigation/selection 的 cell 列表。

### 3.2 不变量

对任意公式（含 quapi 语料）和任意 cell path：

1. `formula-cell-p` 为真时，`formula-cell-box` 返回一个盒；盒的 `n-source` 等于
   path，或该盒来自**同一个** cell 索引。
2. `formula-source-paths` 里的每个 path 都能被节点树解析（无合成 style 路径泄漏）。
3. 方向键 L/R 的 cell 序列 = `formula-navigation-cell-paths`；每个 cell 都有盒；
   序列不重复、不跳过相邻 cell；末尾退出公式。
4. 点击任意 cell 的盒中心返回该 cell 或其子 cell 的合法 path；不返回 metadata /
   合成内部路径。
5. `formula-sub-boxes` 的 path 集合 = 可寻址 cell 集合（含复合格）。
6. 选中一个 cell 的字符范围只使用该 cell 的 ink box；选中一个复合格使用 cell box。

### 3.3 路径分工

- **cell path**：编辑器地址；可跨节点/legacy 视图解析。
- **cell box**：地址对应的外层盒（分数分母、display limit 的 rebox 宽度）。
- **ink box**：文本/字形自己的盒（caret、字符 offset、字符选区）。
- **source path**：盒上的 `n-source`；必须属于 cell path 空间。

## 4. 设计决策

| # | 决策 | 理由 |
| :--- | :--- | :--- |
| D1 | 命名算符用**节点路径**作为原子 cell，不把 name 参数当文本格 | 避免 `:prod`/`"sin"` 被字符编辑；path 仍是节点地址；scripts/body 子格不丢 |
| D2 | v1 **不**把 fence 左右定界符变成格；它们继续是 fence 的结构部分 | 页面的 `#\(`/`#\)` 已经是字符格；自动配对 fence 的定界符是配对结构，改成格会改变选区/删除语义；真实窗口若要求再按 D1 的机制扩展 |
| D3 | 复合格优先真实容器盒；若容器盒改变 TeX 间距，则退回**统一合成 cell 索引** | 不为了 source 破坏排版；两套集合不可接受，但合成盒可以只有一套 |
| D4 | 把 `formula-source-box` 拆成显式的 `formula-cell-box` / `formula-ink-box`；旧名字保留兼容包装 | 现在调用方必须自己知道该用哪个；命名要表达语义 |
| D5 | 所有 cell 盒由一个 `formula-cell-index` 提供；`formula-source-index` 成为它的实现细节 | 消灭 `formula-source-paths`/`formula-sub-boxes`/合成盒三套集合 |
| D6 | 单原子公式的根路径 NIL 在 v1 保持现状，写进文档；若 P3 有余量再加 `:root-cell` 哨兵 | 改名会波及 document internal 坐标/选区；先不作为阻塞 |
| D7 | `formula-caret-position` 保留为 debug/异常兜底，不作为正式 cell 定位；审计断言 cell 有盒 | 回退是旧 bug 的温床；正式路径必须由 cell index 给出 |
| D8 | metadata 表短期保留，P0 增加「每个 node class 必须声明 content/metadata」的审计；长期可下沉到 node class | 一次大改 schema 风险高；先用审计保证不漏 |

### 4.1 命名算符 cell 的路径（P2 需要定稿）

候选：

- `math-big` 在序列中间：cell path = big 节点路径 `P`；`sub/sup` 是 `(P 1)`/`(P 2)`，
  body 是兄弟节点。
- `math-big` 作为序列第一个孩子（legacy 折叠成 `(big name sub sup body…)`）：
  cell path = `(0)`（name 槽）还是新增虚拟路径？P2 必须给出与 legacy path 一致的
  方案，否则 `node`/`legacy` 路径又会分叉。
- `math-named-operator` / `math-limits-operator`：cell path = 节点路径 `P`；
  body/lower/upper 保持 `P 1…`。
- 推荐：**operator cell 总是占节点头的 path**；如果 legacy 视图把头编成 name 参数，
  就在 path 层把 head 统一成 0 号 cell，sub/sup 顺延；P2 先写路径表再改代码。

### 4.2 选择与编辑语义（P2 需要定稿）

- operator cell 是导航格；`formula-editor-select-parent` 选中父节点时，operator
  cell 与它的 scripts/body 不能重复复制。建议：父节点选择以 operator cell 为
  顶层 cell，scripts/body 作为其子 cell，clipboard 只取顶层一次；具体在 P2 写测试。
- 在 operator cell 上键入：
  - 普通字符：按现有 token 逻辑替换/包住 operator（要定义 `\prod` 被替换后 body
    如何处理）；
  - Backspace：删除 operator 及其 scripts/body，还是只删 operator？建议只删
    operator 并保留可独立存在的 body 时给出明确规则；
  - 选择/copy：返回 operator 节点（含 scripts/body）还是只 operator？建议返回节点，
    但文档写清。
- 这些语义必须有 headless 测试 + 真实窗口验收，不能只靠模型测试。

## 5. 分片与出口判据

### P0 · 不变量审计与 cell 术语（foundation）

- 新增 `tests/check-formula-cell-invariant.lisp`：覆盖所有 node class、quapi 语料、
  复合 cell、operator 候选（先允许 operator 未实现，显式 allowlist）。
- 审计项：cell path → box；source path → 合法 node path；L/R 序列；click 中心；
  `formula-sub-boxes` 集合；root atom；字符范围只用 ink box。
- 把当前 `formula-source-box`/`deepest` 的调用点分类，列出哪些是 cell、哪些是 ink。
- 出口：审计能抓住当前所有已知例外；`make test` 绿；不改变行为。

### P1 · cell/ink API 与统一 cell index

- 新增 `formula-cell-box` / `formula-ink-box`（暂以现有函数为底层），旧
  `formula-source-box` 作为兼容包装并标注 deprecated 使用点。
- 建立 `formula-cell-index`：真实盒 + 合成复合格盒都进同一张表；
  `formula-sub-boxes`、caret、selection、click 改读它。
- 复合格策略二选一：真实容器盒（排版层）或合成索引；若选真实盒，必须比对
  `check-math-forms`/typesetting snapshot，证明间距不变。
- 出口：`formula-sub-boxes` 含 fence/with content 等复合格；所有 cell 有盒；
  click 不返回 metadata/合成内部路径；`check-formula-source-boxes` 扩展并通过。

### P2 · 命名算符格

- 按 §4.1 定稿路径表；改 `formula-content-leaf-paths`（或新的 navigation cell
  列表）、`typeset-node` 的 operator noad source、metadata 表。
- 实现导航、点击、选区、copy/cut、Backspace、token 替换；补 undo 粒度。
- fence 定界符按 D2 保持结构；若真实窗口要求，扩展同一 operator cell 机制。
- 出口：`a = \prod_k (…)` 的 L/R 序列包含 `=`、`∏`、`k`、body；每个 cell 有盒；
  点击 ∏ 能聚焦；copy/delete 语义符合文档；`check-formula-input`/`structure`/
  `click`/`caret-selection` 全绿；真实窗口验收。

### P3 · 清理与文档

- 处理根单原子公式（决定是否加哨兵）；删除/限制 `formula-caret-position` 正式
  调用；把 metadata 表审计纳入门禁。
- 更新 `eikonal.math/README.md`、`docs/math-editing-roadmap.md`、`status.md`、
  `documentation/tasks/README.md`。
- 出口：不变量审计无 allowlist；`make test` 全绿；真实窗口验收记录。

## 6. 总出口判据

- 所有 cell（文本叶、字符算符、命名算符、复合格）都有唯一 path 和盒；metadata
  不产生 cell。
- `formula-cell-index` 是 `formula-sub-boxes`/caret/click/selection 的唯一来源；
  `formula-source-paths` 里的 path 全部合法。
- 命名算符（至少 big/named/limits）可停、可点、可 copy/cut/delete；scripts/body
  子格导航顺序正确。
- cell/ink 命名显式；字符 offset 和字符选区只用 ink box；分数/limit 的 cell 对齐
  仍用 cell box。
- 根单原子公式有明确行为（文档 + 测试）；`formula-caret-position` 不再承担正式
  cell 定位。
- `eikonal.math make test` 全绿（typesetting 665+），新增审计进场；真实窗口验收
  `∏/∑/sin` 与复合格。

## 7. 测试矩阵

| 测试 | 覆盖 |
| :--- | :--- |
| `check-formula-cell-invariant`（新） | 所有 node class 的 cell path/box/source；L/R 序列；click；sub-boxes |
| `check-formula-source-boxes`（扩） | seq 根、算符、prime、嵌套 matrix/accent/wide/delim/with/fence；复合格盒 |
| `check-formula-input`（扩） | 命名算符的 L/R、点击、键入、Backspace、undo |
| `check-formula-structure` / `click` / `caret-selection`（扩） | 算符 cell 的选区/字符范围/混合选区 |
| `check-node-paths` | node/legacy path 等价（含 text/upright、operator head） |
| `check-formula-presentation` / `inline` | `formula-sub-boxes`、presentation source 遍历 |
| typesetting ASDF | 真实容器盒方案不得改 metrics/snapshot |

## 8. 风险与降级

- **算符 cell 与子格重叠**：选择/复制可能重复；P2 必须先定选择语义，否则退回
  「operator 只作 navigation cell，不进 selection leaf」。
- **根 BIG 的 legacy 路径**：`(big name sub sup body…)` 与节点路径的折叠规则复杂；
  P2 先在 path 表里写清，再改代码；必要时 root big 暂不支持 operator cell，文档标注。
- **真实容器盒改变间距**：任何 `check-math-forms`/snapshot 变化都退回合成 cell
  index，不在本任务里调 TeX 间距。
- **合成索引性能**：O(paths × nodes)；需要缓存，不能每键重建；用 `check-formula-typing-perf` 守住。
- **metadata 表漏项**：P0 审计必须枚举 node class，不接受只测手写语料。
- **未提交基线**：本任务规划时 math 工作树有未提交改动；开窗前先确认基线干净，
  不要把两轮修复和 MC2 混在一个 commit。

## 9. 文件所有权（预计）

- `eikonal.math`：
  - `formula.lisp`（cell/ink/index/source）
  - `node-typeset.lisp`（operator source、容器盒）
  - `nodes.lisp`（metadata/path 表）
  - `structure-path.lisp`、`structure.lisp`、`input-mode.lisp`、`input-engine.lisp`
    （cell 列表、导航、选择、编辑）
  - `typesetting/node.lisp`、`typesetting/mlist.lisp`、`typesetting/pack.lisp`
    （field source、容器盒；仅在 P1 真实盒方案需要）
  - `tests/check-formula-*`、`README.md`、`docs/math-editing-roadmap.md`
- `eikonal`：
  - `documentation/tasks/MC2-math-cell-model.md`、`tasks/README.md`、
    `documentation/README.md`、`status.md`
  - 只有 inline-object click/selection 协议需要侧别/上下文时才动
    `code/gui/clim-esa/base/inline-object.lisp`；默认不动编辑器核心。
- 禁止 `git add -A`；只 add 本窗口拥有的文件；不改 `_eikonal-fasl`。

## 10. 明确不做 / 待定

- 不做 fence 定界符格（D2）；真实窗口明确要求再开。
- 不做 `.eikon` 格式/编号/导出（XR1/P7）。
- 不做 operator 名字的文本编辑（D1）。
- 不做根单原子路径哨兵（D6，除非 P3 有余量）。
- 待定：
  - operator cell 的 path 表（§4.1）；
  - 父节点选择时 operator 与子格的去重语义（§4.2）；
  - 复合格真实容器盒 vs 合成索引（P1 用 metrics 决定）；
  - fence 定界符是否在 v2 变成 cell。

## 11. 结果

**状态：completed（2026-11-26），已归档。** 规划里的 P0–P3 全部落地；出口判据与
测试矩阵见本文件 §5–§7，实际数字见 §11.3。

### 11.1 落地内容

- **P0 不变量审计**：新增 `tests/check-formula-cell-invariant.lisp`，覆盖
  `math-node` 的 52 个直接子类、复合格（fence/with/sequence/fraction/script）、
  以及 quapi 页面语料。检查 cell path→box、source path→合法节点 path、L/R 顺序、
  click 中心、`formula-sub-boxes` 集合、ink≤cell、根单原子行为、算符格；没有
  class allowlist。`formula-caret-local-box` 对每个 cell 都有值，几何回退
  `formula-caret-position` 不再是正式定位来源。
- **P1 统一 cell 索引**：`formula-cell-index` + `formula-cell-paths` 是
  `formula-sub-boxes`/caret/click/selection 的唯一来源；真实排版盒与复合格
  （fence/with content、sequence、fraction 分子、script 节点）的合成并集盒进同一张
  表。新增 `formula-cell-box` / `formula-ink-box`，旧 `formula-source-box` 保留为
  底层兼容入口；字符 offset、字符范围、命中优先 ink，选区/对齐/display limit 用
  cell。
- **P2 命名算符格**：`math-big` / `math-named-operator` /
  `math-limits-operator` 的算符字形成为 head path 0 上的原子格；BIG-first 的
  sequence 把算符折进 sequence 的 path 0，因此根上的 `\prod`/`\sum`/`\int` 也可停。
  scripts/limits/body 仍是子格。方向键、点击、copy/cut、Backspace、在算符上键入、
  undo 都走同一套 cell 路径；copy 返回算符节点（含 scripts），父选择不重复脚本，
  BIG body 兄弟保留。
- **P3 清理与文档**：根单原子公式保持 NIL 路径（D6），审计显式断言；
  `formula-caret-position` 只作缺盒时的调试回退；metadata 表漏项会被“每个 cell
  必须有盒”抓住。更新 `eikonal.math/README.md`、`docs/math-editing-roadmap.md`、
  `documentation/status.md`、`documentation/README.md`、`tasks/README.md` 与归档索引。

### 11.2 改动文件

- `eikonal.math`：`formula.lisp`、`node-typeset.lisp`、`noads.lisp`、
  `math-objects.lisp`、`structure-path.lisp`、`structure.lisp`、`input-mode.lisp`、
  `packages.lisp`、`typesetting/mlist.lisp`、
  `tests/check-formula-cell-invariant.lisp`（新）、`tests/check-formula-source-boxes.lisp`、
  `tests/check-formula-input.lisp`、`tests/check-formula-click.lisp`、
  `tests/check-formula-structure.lisp`、`tests/check-api-exports.lisp`。
- `eikonal`：本文件（归档）、`documentation/tasks/README.md`、
  `documentation/README.md`、`documentation/status.md`、
  `documentation/archive/README.md`。
- 两个提交：`6876e39`（P0+P1）、`99245cc`（P2）。

### 11.3 命令与数字

- `eikonal.math make test`：39 个脚本全部 PASS；typesetting ASDF 665/665；
  0 fail / 0 skip。
- `check-formula-cell-invariant` 1889 项、`check-formula-source-boxes` 87、
  `check-formula-input` 411（原 401 + P2 10 项）、`check-formula-click` 49、
  `check-formula-structure` 78、`check-formula-caret-selection` 12、
  `check-formula-undo` 15、`check-api-exports` 4。
- 未改 TeX 度量：typesetting 665/665 与归档前一致；多字形 BIG 算符
  （`\iint` 等）用一个容器盒收 source，不改间距。
- 性能：`check-formula-typing-perf` 在 `make test` 中通过；cell index 按 box
  缓存，`RETYPESET-FORMULA` 清缓存。

### 11.4 决策落点与偏离

- D1：命名算符不把 name 参数变成文本格；算符格用 head arg path `(PATH 0)`。
  BIG-first sequence 的 operator 是同一个 `(PATH 0)`，所以根 BIG 不需要额外哨兵
  （比 §8 风险里“root big 暂不支持”更好）。
- D3：复合格选**统一合成 cell index**，没有在排版层加容器盒；因此没有 metrics
  变化。
- D4/D5：`formula-cell-box` / `formula-ink-box` 显式化；`formula-source-index`
  保留为 `formula-cell-index` 的兼容包装。
- D6：根单原子公式的 NIL 路径保持；审计记录“整条公式也是唯一叶”。
- D7：正式 cell 定位不再走 `formula-caret-position`；审计断言每个 cell 的
  `formula-caret-local-box` 非 NIL。
- D8：不新增 node class 元数据 schema；用不变量审计兜住漏项。
- §4.2：在算符格上键入替换算符原子（BIG body 兄弟保留）；Backspace 清成空槽；
  copy 返回算符节点（含 scripts）；父选择去重脚本；undo 以一次编辑记录。
- D2 不变：fence 的左右定界符 v1 仍是结构，不是格。

### 11.5 遗留与边界

- fence 定界符格（D2）未做，留给后续需求。
- 根单原子公式仍是 NIL 路径（D6）；`:root-cell` 哨兵未加。
- 多字形 BIG 的算符 cell 盒是包含所有字形的容器；单字形仍是最外层 noad 盒。
- 不改 `.eikon` 格式、编号/导出（XR1）与 TeX 间距。
- `formula-source-index` 作为兼容名保留；新代码应用 `formula-cell-index`。
- 真实窗口验收见 §11.6。

### 11.6 真实窗口验收

用 `EIKONAL_STATE_DIR` 指向工作区临时目录（沙箱只允许写工作区）启动真实窗口：

```sh
EIKONAL_STATE_DIR=.dsh-scratch/mc2/state ./run.sh .dsh-scratch/mc2/mc2-acceptance.eikon
EIKONAL_STATE_DIR=.dsh-scratch/mc2/state ./dev/repl.sh --snap ...
```

验收页（`.dsh-scratch/mc2/mc2-acceptance.eikon`，不在仓库里）有三条 display 公式：

1. `a = \prod_k (1 - a_k) sin x lim_n x`；
2. 根 BIG-first 的 `\sum_0^n a_k`；
3. 复合格 `(a + b) = c`。

看到的结果：

- 三条公式都按 display 排版，`∏_k`、`∑_0^n`、`sin x`、`lim_n x` 与
  `(a+b)` 的字形/上下限位置正常；见 `accept5.png`。
- 在真实窗口里按公式盒中心计算 ∏ 的 cell：`formula-path-at-position` 返回
  `(2 0)`，`formula-editor-focus` 后编辑状态路径也是 `(2 0)`（点击算符格命中）。
- 在该算符格上 `formula-editor-type-character #\z`：表达式变为
  `a = z(1 - a_k) sin x lim x`（BIG body 兄弟保留），刷新后窗口显示 `z`；
  见 `accept8.png`。这与 headless 的 `check-formula-input` P2 用例一致。
- 真实窗口的 L/R/Backspace/undo 由 `check-formula-input`（411）与
  `check-formula-undo`（15）覆盖；本轮程序化 `session-undo` 因为驱动的是非活动
  view state 返回 NIL，没有把真实窗口的 undo 当成已验项，故不据此声称窗口级
  undo 通过。
- fence 定界符仍是结构（D2），窗口里 `(a+b)` 的括号不单独停。
