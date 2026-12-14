# 数学编辑体验路线：从结构化公式到 TeXmacs 式输入

> 状态：**已清空（2026-11-26）**：historical design log；没有未完成的路线图项，
> P0–P7 已收口，L5 已实现（真实窗口验收不列入路线图）。写于 2026-10-27。
> 基线：`eikonal.math` commit `8dead58`，`eikonal` commit `29e7f8e`。
>
> **现状请以 `eikonal.math/README.md` 与 `eikonal/documentation/status.md` 为准。**
> 2026-11-26 对账：P0（基线/护栏）、P1（编辑状态归 view）、P2（字符级光标/选区，
> MI1）、P3（增量排版，K1c）、P4（math input mode，MI1/MI2/MI3）均已落地；P5
> （统一 undo）已由 document transaction/object-edit 承担并补上多窗口验收；
> P6（core 文本排版）已由 `eikonal.typesetting` 承担并验收（138/138）；
> P7 已收口（LaTeX/MathML 双向、外部复制/粘贴、显式编号/标签、引用节点、
> 顶层/块内自动编号解析）。§11 的
> MI3 已完成并归档（2026-11-25），§12 是当时的架构判断，不再代表待办。
> 范围：math 包与 eikonal core 的数学编辑层。排版引擎迁移不在本文范围。
> 格式扩展名：当前 `.eikon`；旧 `.eik` 已退役（2026-11-14），见 §10。
> math 不负责文件分派；迁移已完成（2026-11-14），本包仍不硬编码任何页面后缀。
>
> **2026-11-26 MC2（已落地并归档）**：命名算符（`∏`/`∑`/`sin`/`lim`）成了
> head path 0 上的可停原子格（scripts/body 仍是子格）；`formula-cell-index` 统一
> 真实盒与复合格合成盒，cell/ink 拆成显式 API。计划与结果见
> [MC2 归档文（batch5 包内）](../../eikonal/documentation/archive/2026-11-archive-batch5.tar.gz)；
> 本文件的历史路线图状态不变。
>
> **2026-11-22 校正**：TeXmacs 的分数入口是 `M-f`（Meta-f），不是 `a/`；本文 P4
> 里「`a/b` 得分数」的验收写法按此修正。eikonal 当前的 `a/b` 是解析器扩展，是否
> 保留由 [MI1](../../eikonal/documentation/archive/2026-11-MI1-math-input.md) 决定。
>
> **2026-11-23 决定**：`a/b` 保留为 eikonal 自己的分数扩展，`M-f` 是 TeXmacs 式入口；
> 二者并存，文档明确它**不是** TeXmacs 行为。连续字母按单个标识符解析
> （`xy` = 一个标识符，`(SUP XY 2)`），乘积要写 `x*y`；空格 `x y` 是分隔符，
> 不是乘法。这条是 eikonal 的语义选择，脚本/选区/导出都按标识符处理。

> **2026-11-25 关联（MC1 已落地）**：本文说的「Lisp 树作为数学语义 AST」仍然
> 成立，但表示层已是构造器创建的 `formula-tree`/`math-*` 类型节点，不是裸
> cons/list；页面算符进一步简化为字符原子（`(seq (var "a") #\= (var "b"))`），
> 不建 relation/infix 分组。§3.2 的「持久化/序列化简单」正是 MC1 的目标；
> `.eikon` 现在写平坦字符序列，旧 quoted-list 页面/迁移入口已删除。
> 任务见 eikonal `documentation/tasks/MC1-math-constructors.md`。
>
> **2026-11-29 关系节点删除**：MATH-RELATION 与 `relation` 构造器删除；编辑器键入
> `a = b` 直接产平坦 `(seq a #\= b)`，`<=`/`>=`/`!=`/`->` 升级成 `leq`/`geq`/
> `neq`/`rightarrow` 原子。infix 仍成组（写端展平）。

> **2026-11-25 后续计划（MI3）**：typed-run 输入层的收口（纯分类器、单一 commit、
> undo/光标边界、保留字逃逸与模糊测试）见本文 §11；这是 planned，不是已开窗任务。

> **2026-11-25 架构判断**：近期 bug 的分类、深层信号与 MC1/MI3 排序见本文 §12；
> 结论是底座稳定，风险集中在公式输入/结构编辑交界。

> **2026-11-24 校正（当前实现）**：`/` 和 `\` 已改为普通字面字符，分数入口只有
> `M-f`；重音模板暂时停用（`hat`/`bar` 等按普通标识符）；`Tab` 先展开单个拉丁
> 字母或乘号的 TeXmacs 变体，无变体时才跳空槽。下方 P4 清单里的 `a/b`、`\alpha`、
> 重音模板与“Tab 只跳空槽”都是当时的记录，不是当前行为；以
> `README.md` / `eikonal/documentation/status.md` 为准。

> **2026-11-23 设计理念（与 TeXmacs 分界）**：TeXmacs 的数学输入追求公式的精确语义，
> 会为了数学正确性补隐式乘法、维护可计算的公式树；eikonal 的公式首先是排版对象，
> 输入层只把用户**实际写出**的符号组织成可排版、可结构编辑的树，不替用户补不可见
> 运算符。于是：`ab` 是标识符；`a b` 是 `(list a b)`，空格只做分隔、不留宽度，
> 空格后按 Tab 才插入 `(spacing :space)`；需要乘法写 `a*b`；`a (b)` 也不补 `*`。
> 无空格 `2x`/`2(x+1)` 也只是
> `(list ...)` 并排排布，不生成乘法节点。这条是设计选择，不是 TeXmacs 兼容缺口。

## 0. 结论

- **作为“公式对象 + TeX 排版 + 文档嵌入”的底座：够用。**
  公式树、TeX 盒、`inline-object` 协议、`.eikon` 序列化、源码到盒的映射都能复用。
- **作为“TeXmacs 式输入体验”的底座：不够。**
  差的是编辑会话、光标/选区、增量排版、输入层，以及 core 的文本断行/分页。
- **不需要重写排版引擎。**
  需要一次编辑层重构，加一个输入层，再补 core 文本排版。

如果现在继续堆 `formula-structure-*` 命令，会把这些缺口留到后面，最终在多窗口、
选择、实时输入和性能上返工。

## 1. 目标

目标不是“让用户写 TeX”，而是：

1. 用户在版面里直接输入数学，不需要看 Lisp 表达式；
2. 光标能进入分数分子、根号内部、上下标、矩阵单元格；
3. 选择可以跨子式，复制/粘贴/删除按结构工作；
4. 编辑只重排受影响的子树，输入有即时反馈；
5. undo/redo 统一，按窗口独立；
6. 数学与文本在同一文档里连续排版，core 负责断行和分页。

非目标：

- 不支持 TeX 宏展开、catcode、token 流；
- 不把 TeX 程序搬进编辑器；
- 不在 math 包里做文本断行/分页；
- 不要求用户输入 LaTeX 才能编辑公式。

## 2. 现有底座盘点

| 层 | 现状 | 判断 |
| --- | --- | --- |
| 公式数据 | Lisp 表达式树；`.eikon` 存表达式，不存盒 | 够 |
| 排版内核 | TeX 盒、CM 度量、数学间距、定界符 | 够 |
| 文档嵌入 | `inline-object` 协议：metrics/draw/click/type/delete/undo | 够 |
| 源码映射 | `n-source` 把盒标回表达式路径 | 够，可扩展成增量索引 |
| 结构编辑 | path + replace/insert/delete/wrap/type | 基本够 |
| 编辑会话 | 状态在 formula 对象 + 全局变量 | **不够** |
| 光标/选区 | 文档位置只到节点；公式内部只有 path | **不够** |
| 增量排版 | 每次编辑重排整条公式 | **不够** |
| 输入层 | minibuffer Lisp 表达式 + 少量中缀 | **不够** |
| 文本排版 | 显式 `line-break` 节点 + CLIM 渲染 | **不够**（core 待建） |
| Undo | 公式局部栈 + document transaction | 部分够 |

### 2.1 可复用的部分

- `formula` 对象与 TeX 引擎解耦，见 [formula.lisp](../formula.lisp)。
- `inline-object` 协议已经覆盖公式作为行内对象所需的最小面，见
  `eikonal/code/gui/clim-esa/base/inline-object.lisp`。
- `n-source` 已经能把盒和表达式路径对应起来，点击能落到分数分子/分母；现在
  source 在排版时由 `MATH-NOADS` 和 `TEX:FIELD` 的 source 槽写入，复合格由
  `FORMULA-SOURCE-BOX` 的合成盒兜底，见
  [formula.lisp](../formula.lisp) 与 `node-typeset.lisp`。
- 文档层已有按窗格的 `document-view-state`（caret/selection/scroll/mark），见
  `eikonal/code/base/document-session.lisp`。
- 公式结构编辑已有 path、wrap、replace、insert、delete、type，
  见 [structure.lisp](../structure.lisp)。

这些不需要推翻。

### 2.2 关键缺口

#### A. 编辑状态放错层（P1 已修，2026-10-27）

**现状：已搬到 `formula-edit-state`，挂在 `document-view-state`；公式对象只剩数据
和排版盒。** 下面保留问题描述作为历史。

迁移前编辑状态在公式对象上：

- `%editor-active`
- `%editor-path`
- `%editor-typing`
- `%editor-undo`
- `%editor-redo`

见 [formula.lisp](../formula.lisp)。另外还有全局的
`*active-structure-formula*` / `*active-structure-buffer*`，见
[structure.lisp](../structure.lisp)。

后果：

- 同一缓冲区开两个窗格时，共享焦点、键入串和 undo 栈；
- 同一公式出现在预览/帮助/另一个 tab 时，要靠 buffer 判断避免画错光标；
- 同时只能有一个活动公式结构编辑器；
- 多窗口同时编辑同一文档时状态会互相覆盖。

`formula-editor-visible-p` 的 docstring 已经承认：
`FORMULA-EDITOR-ACTIVE-P` 是对象的属性，不是窗口的属性。

**结论：编辑状态必须搬到 `document-view-state` 或独立的 `formula-edit-session`，
按窗格/session 管理。公式对象只保留数据和排版盒。**

**落地（P1）**：`formula-edit-state` 挂在 `document-view-state` 的包私有槽
（键 `:formula-edit`）；`*active-structure-formula*` / `*active-structure-buffer*`
已删除；`formula-editor-visible-p` 只问“这个 view state 是否指向这个公式”。
结构光标不再用 buffer 兜底，预览/帮助/另一个窗格没有状态就不画。

#### B. 光标/选区只到“文档节点 + 偏移”

`document-position` 是 `(index, offset)`，见
`eikonal/code/document/protocol.lisp`。公式整体只是一个 inline object 节点，所以：

- 光标不能在公式内部字符之间定位；
- 选区不能是“分子里的 a 到分母里的 c”；
- 不能 shift-select 一个子式；
- 不能在文本叶子里按字符移动。

当前 path 只能选“整个参数”，不能选参数内部的字符区间。要做 TeXmacs 式体验，
需要更通用的地址：

```text
document position
  或
formula path + leaf offset
  或
formula range (anchor path/offset .. focus path/offset)
```

path 可以保留，作为结构部分；但必须增加字符偏移和范围。

#### C. 没有增量排版

`retypeset-formula` 每次重排整条公式，见 [formula.lisp](../formula.lisp)。

现在有 `n-source`，但没有：

- 子树脏标记；
- 盒缓存；
- 从 path 反向失效；
- 稳定节点 ID。

小公式没问题；大矩阵、长公式、实时输入会变慢。要做即时反馈，需要
“改哪个子树，只重排哪条路径”。`n-source` 是很好的起点，但还需要增量协议。

#### D. 输入层还是原型

- math 包里没有“插入新公式”的用户命令；
- `edit-formula-at-point` 只改已有公式，而且读 minibuffer 里的 Lisp 表达式，
  见 [math-objects.lisp](../math-objects.lisp)；
- 直接键入只支持一个叶子里的简单中缀；
- 没有符号补全、结构模板、占位符跳转、命令别名、错误恢复。

这些可以建在现有 Lisp 树上，但必须单独做一层“math input mode”，
不能靠继续加 `formula-structure-*` 命令解决。

#### E. 文本断行/分页不在 math，也不在完整 core

typesetting 明确不负责文本模式、断行、分页，见
[typesetting/README.md](../typesetting/README.md)。core 目前是显式
`line-break` 节点 + CLIM 渲染。

要做到 TeXmacs 式整页文档，必须另做 core 文本排版系统。这个和公式编辑可以解耦，
但不能缺。

#### F. Undo 还是两套

公式有自己的 undo/redo 栈，buffer/document 也有事务与 per-session undo。
结构编辑虽然通过 `note-document-object-edit` 记了对象编辑，但公式局部栈和文档栈
仍是两套。TeXmacs 式体验需要统一：结构编辑进 document transaction，
公式局部栈只用于未提交的键入。

#### G. 数据树没有稳定节点身份

公式是 Lisp cons 树，path 是地址。替换子树会产生新 cons；path 仍然可用，
但没有稳定 ID。单窗口、单用户够用；多窗口选区、增量缓存、协作编辑会需要
稳定节点 ID 或版本化 path。

这个可以后做，但设计增量布局时要预留。

## 3. Lisp 表达式树 vs TeXmacs 结构化树

两者不是同一层：

- eikonal 的 Lisp 树是**数学语义 AST**，嵌在文档的 inline object 里；
- TeXmacs 的树是**文档/编辑器树**，文本、数学、样式、宏、会话都在同一棵树里。

### 3.1 节点模型

| 维度 | eikonal Lisp 树 | TeXmacs 结构化树 |
| --- | --- | --- |
| 节点 | cons + atom：`(head arg...)`、符号、数字、字符串 | 带 label 的树节点 + 原子；label 可为 `frac`、`math`、`document`、`with`、宏 |
| 语义 | head 是运算符；参数按位置编号 | label/类型 + 子节点；可表达文本、数学、样式、宏、文档结构 |
| 元数据 | 基本没有；没有节点 ID、源码范围、属性表 | 有树路径、光标/选区、样式与宏信息 |
| 文档关系 | 公式是文档树中的一个 inline object，**两棵树** | 文本和数学在**同一棵树**里，光标可跨边界 |
| 序列化 | Lisp 形式，紧凑、可读、可生成 | TeXmacs 树格式，面向文档与转换器 |
| 扩展 | 固定 form + Lisp 函数；没有用户数学宏 | 用户宏、Scheme 扩展、样式系统 |
| 编辑 | path 指向参数；替换/插入返回新树 | 树光标 + 选区；可原地更新、增量排版 |
| 工具链 | Lisp REPL、测试、程序生成直接 | 文档转换、TeX 导出、宏系统成熟 |

### 3.2 Lisp 树的优势

1. **数学语义干净**：`(frac a b)`、`(sup x 2)`、`(matrix (row a b) ...)`
   直接对应结构，没有 TeX token/宏/catcode 噪音。
2. **可编程性极强**：公式就是 Lisp 数据，可生成、变换、测试、比较、走查。
3. **持久化/撤销友好**：`formula-path-replace` 返回新树，旧树不变，天然适合快照和 undo。
4. **序列化简单**：`.eikon` 直接写构造函数形式，读回重新排版，不依赖 TeX 源。
5. **包边界清楚**：核心不需要知道公式内部；公式是 inline object，数学引擎可独立。
6. **测试友好**：期望值就是 Lisp 数据，断言直观。

### 3.3 Lisp 树的劣势

1. **它只是 AST，不是编辑器树**：没有节点 ID、源码范围、父指针、属性表；
   path 是位置地址，不是稳定身份。
2. **光标/选区表达力不够**：path 只能指“整个参数”，不能指“参数里的第 3 个字符”，
   也不能表达 anchor/focus 范围。
3. **两棵树导致边界问题**：文档 position 和公式 path 是两套坐标；跨文本和公式的
   选择、复制、删除、undo 都要桥接。
4. **没有通用元数据层**：样式、标签、编号、引用、注释、源码定位要么塞进新 form，
   要么放 side table。
5. **固定 form，缺少用户宏**：新增结构要改 `form-noads`、构造函数、命令；
   用户不能像 TeXmacs 那样定义自己的数学宏。
6. **错误偏“数据错误”**：非法 form 往往到排版时才报错；没有 schema/arity/位置信息，
   错误定位不如编辑器树。
7. **接近代码，不是文档数据**：Lisp 形式可读，但对普通用户不友好；读写不可信
   `.eikon` 时还要注意 reader 限制。

### 3.4 TeXmacs 树的优势与代价

优势：

- 一棵树统一文本、数学、样式、宏，光标可以自然跨边界；
- 树光标 + 选区是原生能力，不是后加协议；
- 节点元数据/宏系统让样式、编号、引用、扩展更自然；
- 增量排版与树编辑结合得更紧；
- 面向作者，用户看不到源码。

代价：

- 树和编辑器强耦合，核心更重；
- 宏展开、样式系统、活动内容让语义复杂；
- 不是通用编程语言，程序化生成不如 Lisp 直接；
- 格式和生态绑定 TeXmacs。

### 3.5 最关键的差异：两棵树 vs 一棵树

eikonal：

```text
document tree
  └─ inline-object node
       └─ formula tree (Lisp)
```

TeXmacs：

```text
document tree
  └─ math subtree（和文本、样式在同一棵树里）
```

取舍：

- **eikonal 的两棵树**：包边界干净、math 可独立、core 不需要懂 TeX；
  但光标、选区、undo、增量排版都要跨边界桥接。
- **TeXmacs 的一棵树**：编辑体验自然；但 core 必须理解数学树，耦合更重。

当前 `inline-object` 协议只有 metrics/draw/click/type/delete/undo，没有
“内部光标/选区”协议。所以两棵树在“点进去编辑”这一层是通的，在
“跨边界选择/复制/增量更新”这一层还没通。

### 3.6 建议：混合模型，而不是二选一

```text
持久化 Lisp AST（语义真相，保持 .eikon 兼容）
  +
编辑器元数据层（node id、source range、parent、path 索引）
  +
统一 location/range（document position 或 formula path + offset）
  +
view/session 级编辑状态
```

具体：

1. 保留 Lisp 树作为数学语义和序列化格式，不破坏构造名和 `.eikon`。
2. 加一层编辑器节点视图：给树节点分配稳定 ID，或在 side table 里维护
   `path -> id/source-range`；不一定改 Lisp 表示。
3. 统一光标模型：文档位置 + 公式 path/offset 的组合，支持范围选择。
4. 把编辑状态从 formula 对象搬到 view state，解决多窗口和预览问题。
5. 增量排版用 `n-source` 做 path→box 索引，逐步替代整式重排。
6. 输入层编译到 Lisp AST：用户看到结构/补全，内部仍是 Lisp 树。
7. 用户宏后续可加“form 展开/重写”机制，不必现在改成 TeXmacs 宏系统。

**结论：Lisp 树是很好的数学 AST，但不是完整的编辑器树；TeXmacs 树是很好的编辑器树，
但不适合直接替代 eikonal 的语义层。eikonal 需要的是在 Lisp AST 之上补编辑元数据
和光标/选区模型，而不是换树。**

## 4. 目标架构

```text
document-view-state / formula-edit-session
  ├─ active formula
  ├─ cursor: formula path + leaf offset
  ├─ selection: anchor/focus
  ├─ typing run
  └─ per-window edit history view

formula object
  ├─ expression tree (data only)
  ├─ typeset box
  ├─ source path -> box index
  └─ no UI state

math input mode
  ├─ insert formula
  ├─ placeholders
  ├─ symbol completion / aliases
  ├─ templates
  └─ parser for typed runs

incremental typesetter
  ├─ dirty path
  ├─ box cache
  ├─ subtree retypeset
  └─ stable node identity

eikonal core text layout
  ├─ text metrics
  ├─ line breaking
  ├─ vertical list / pagination
  └─ page builder
```

### 3.1 状态归属

- **公式对象**：表达式、盒、源码路径索引。可序列化，可被多个视图共享。
- **`document-view-state` / `formula-edit-session`**：当前公式、path、字符偏移、
  选区锚点、键入串、当前窗口的 undo 视图。
- **document transaction**：结构编辑的持久 undo/redo。
- **全局变量**：只允许跨会话的注册表，不允许承载“当前编辑公式”。

### 3.2 光标位置

建议定义统一的位置类型，至少能表达：

```text
(document-index, text-offset, formula?)
(formula, path, leaf-offset)
```

光标、选区、命中测试、复制/粘贴、undo 都使用同一套位置比较与移动逻辑。
否则 math 的 path 和文档的 position 会各自演化，最后无法跨边界选择。

### 3.3 增量排版接口

建议接口方向：

```lisp
;; 返回新的盒，并只重排 PATH 所在的子树；CACHE 记录每段盒。
(retypeset-formula-subtree formula path &key cache)
```

需要：

- path -> box 的反向索引；
- 脏路径到父路径的冒泡；
- 盒缓存的失效规则；
- 尺寸变化时只重排受影响的祖先。

## 5. 路线图

### P0：基线与护栏

- 保持现有 374 项检查全绿。
- 加多窗口/多 tab 回归：同一 buffer 两个 view，各自焦点互不影响。
- 加“预览/帮助窗口不画结构光标”的回归。
- 加“core 不加载 math 引擎”的回归（已有）。

验收：新增回归先失败，再随 P1 修复。

### P1：把编辑状态搬到 view/session（已完成，2026-10-27）

- 新增 `formula-edit-state`（或等价结构），挂在 `document-view-state` 上。
- 公式对象移除 `%editor-active` / `%editor-path` / `%editor-typing` /
  `%editor-undo` / `%editor-redo`。
- 删除全局 `*active-structure-formula*` / `*active-structure-buffer*`。
- 命令从当前 session 取公式编辑状态，而不是从对象取。
- 结构光标绘制改为“这个 view 的 state 指向这个公式”，不再用 buffer 兜底。

验收：

- 同一 buffer 两个窗口，各自 path/键入/undo 独立；
- 预览/帮助窗口不显示结构光标；
- 关闭窗口不污染另一个窗口；
- 现有结构编辑命令全部保持。

这是性价比最高的一步，应优先做。

**落地**：`eikonal.math` 新增 `formula-edit-state`，`document-view-state` 新增
`view-state-package-state` 用法；核心导出 `view-document-session`、
`current-document-session`、`current-view-state`。math 的
`tests/check-formula-structure.lisp` 与 `tests/check-formula-click.lisp` 覆盖两窗
独立焦点/键入/undo、预览无光标、关窗不污染另一窗；全部结构编辑命令保持。

### P2：公式内光标与选区

- 定义 formula location：`path + leaf offset`。
- 定义 formula range：anchor/focus。
- 命中测试从“落到一个 path”扩展为“落到 path + 字符间隙”。
- 绘制字符级 caret 和 range 高亮。
- 键盘移动：左/右按字符，上/下按结构，Home/End 到 cell 边界。
- Shift 选择子式/字符区间。
- 复制/粘贴/删除按 range 工作。
- 与文档 selection 的边界行为写清楚：跨出公式时选择整个 inline object，
  还是进入相邻文本。

验收：

- 点击 `x^2` 的 `x` 和 `2` 落在不同字符位置；
- 选择分子里的 `a` 到分母里的 `c` 有明确行为；
- 复制子式得到可重新插入的公式片段；
- 不破坏现有点击聚焦子式的行为。

### P3：增量排版

- 用 `n-source` 建 path -> box 索引。
- 编辑后标记脏 path，向上冒泡。
- 只重排脏子树，复用未变盒。
- 增加盒缓存与失效测试。
- 评估是否需要稳定节点 ID；如果 path 在编辑后仍可重算，可以先不做 ID。

验收：

- 改大矩阵一个单元格，只重排该单元格及其祖先；
- 重排结果与整式重排逐值相等；
- 大公式输入延迟有可测改善。

### P4：math input mode

- 新增 `insert-formula` 用户命令（光标处插入空公式）。
- 空公式显示占位槽，Tab/Shift-Tab 在槽间跳转。
- 输入 `x^2`、`sqrt`、希腊字母名、关系符名时给出结构或补全；分数用 `M-f` 包
  当前选区/子式（不把 `a/` 当分数入口）。
- 符号补全从 `symbols.lisp` / `symbols-unicode.lisp` 取候选。
- 结构模板：分数、根号、上下标、定界符、矩阵、重音。
- 输入错误不破坏公式：保留键入串，给出消息。
- 不再要求普通用户从 minibuffer 读 Lisp 表达式。

验收：

- 不写 Lisp 也能插入并编辑一条公式；
- `M-f` 把选区/当前子式包成分数，`x^2` 得到上标；
- Tab 能跳过空槽；
- 非法输入可恢复。

**已落地第一步（2026-11-14，`eikonal.math`）**：

- `insert-formula-at-caret`：在 document session 的光标处插入 `(EMPTY)` 公式，
  一次 `:insert-object` 事务；文档光标放到公式节点上，view state 聚焦根。
  `.eikon` 的 `C-c C-m` 已改为调用它，不再从 minibuffer 读 Lisp。
- `formula-editor-next-empty-slot` / `-previous`：按表达式深度优先顺序在
  `(EMPTY)` 叶子间跳，到尾回头；`Tab` / `Shift-Tab`。
- `formula-exit`（`C-c C-]`）：退出结构编辑，光标放到公式后面。
- typed parser 认符号表名字（`alpha`、`Gamma`、`pi`、`infty`）和
  `<=` / `>=` / `!=` / `->`；`\alpha` 与 `alpha` 同效，`...` 成省略号。
- 模板：`sqrt`、`frac`、`binom`、`abs`、`matrix`、`pmatrix`/`bmatrix`/
  `vmatrix`/`cases`、重音名（`hat`/`vec`/`bar`/`tilde` 等）、`sum`/`prod`/`int`、
  `sin`/`cos`/`log` 等函数名、`lim`/`max` 等带上下限函数、`div`/`mod` 二元
  函数一完成就换成结构；名字有更长冲突时先等待（`sin`->`sinh`、`inf`->`infty`），
  无法更长时把剩余字符送进模板第一格（`sinx` -> `(sin x)`），并把焦点送进第一个空槽；矩阵单元由 Tab/Shift-Tab 按行优先走。
- `formula-complete-symbol`（`C-c C-\`）：按当前键入前缀从符号表补全，重复按
  循环候选；没有候选时不动公式。
- 普通方向键：`inline-object-move` 让公式在光标所在节点吃掉方向键，按子盒中心
  选最近的内容叶；左右换项，上下换分母/指数/矩阵行，到边退出公式。
- 直接 `√`/`∛`/`∜`：键入根号字符时插入 sqrt 模板（带次数），后续字符进被开方数。
- 阶乘：postfix `!` 成 `(factorial X)`，排版成 X!。
- Unicode 定界：`⟨ ⟩`、`⌊ ⌋`、`⌈ ⌉` 按对应 fence 解析。
- 双竖线范数：`||x||` 解析成 `(fence :double-bar x)`，优先于两层单竖线。
- 大运算符 limits：body 槽里 `_` 跳下限、`^` 跳上限；下限里 `^` 去上限，上限里
  `_` 回下限。
- 带次数根模板：`root` -> `(sqrt (empty) (empty))`，Tab 到次数槽。
- 角括号/范数模板：`angle`/`norm` -> :angle/:double-bar fence。
- 下/上取整模板：`floor`/`ceil` -> `(fence :floor ...)`/`(fence :ceil ...)`。
- 小数/科学计数：token 层读 `3.14`、`1e3`、`1.5e-3` 为单浮点；atom 接受 numberp。
- 一元负号：add 层识别 `-`，`-x^2` 取 `(- (sup x 2))`，`-a/b` 取 `(- (frac a b))`
  （`a/b` 是当前解析器扩展，不是 TeXmacs 的分数入口；去留见 MI1）。
- 花括号分组：`{...}` 只返回内部表达式，不生成 fence；可参与上标/相邻排布。
- 绝对值：`|x|` 解析成 `(fence :bar x)`，内部按完整表达式解析。
- `text`/`upright` 模板：空文本叶，后续字符（含空格）直接进入文本。
- Unicode 上/下标数字：`x²`/`x₁` 直接成 SUP/SUB。
- Unicode 下标字母：`ₙ`/`ᵢ` 等作为 script token，`xₙ`/`xᵢ` 成 SUB。
- 装饰模板：`cancel`/`boxed`/`overbrace`/`underbrace`。
- 3x3 矩阵：`matrix3`/`pmatrix3`/`bmatrix3`/`vmatrix3`/`cases3` 模板。
- 带符号下标：`₋₁`/`₊₂` 作为 `${sign}${digit}` subscript token。
- 带符号上标：`⁻¹`/`⁺²` 作为 `${sign}${digit}` script token，`x⁻¹` 成负指数。
- Unicode 上标字母：`ⁿ`/`ⁱ` 作为 script token，`xⁿ`/`xⁱ` 成 SUP。
- 度数：`°` 作为 postfix，`90°` -> `(sup 90 degree)`。
- 撇号：`'` 与 Unicode `′` 作为 postfix prime，`x'` -> `(sup x prime)`。
- 词二元运算：`mod`/`div` 在 term 层按 * / 同级解析（`a mod b`）。
- 相邻排布：`2x`、`2(x+1)` 在 term 层生成 `(list ...)`，不插入乘法；
  显式 `*`/`/` 仍按原优先级解析。
- 直接 Unicode 输入：`α`/`∞` 等符号按 TeXmacs 符号表映射；`≤`/`≥`/`≠`/`→`/`∈`/`≈`/`⊆`
  等直接成关系，`in`/`subset` 等词关系也认；`∑`/`∏`/`∫`/`∬`/`∭`/`∮` 直接成 BIG 模板；`×`/`·`/`÷`/`∗`/`−`/`∕`
  直接当乘除/减。
- 出错恢复：`with-formula-edit` 在提交失败时回滚 undo/redo 栈；`formula-editor-recover`
  清掉 draft/键入串/文本 run/选区，公式不变；
  行内键入、退格与结构命令的错误路径都调用它并显示消息。
- 点击文本叶按像素落点设置字符 offset（source box 宽度 -> 字符位置）。
- 模板调色板：`formula-choose-template`（`C-c C-}`）按 Fraction/Root/
  Matrix/Accent/Function 等类别列出模板，选中即插入。
- 键入前缀时自动在消息区列候选（`formula-completion-hint`）：先查符号名，查不到时
  列模板名（`sq` -> sqrt），补全菜单仍可打开。
- 符号选择菜单：`formula-insert-symbol`（`C-c C-'`）用 minibuffer 补全列表选符号名
  替换当前格；`formula-choose-symbol`（`C-c C-|`）按当前前缀弹 CLIM 菜单，候选
  直接可见。
- 多段选区：`C-c C-+` 把当前 anchor/focus 选区存进附加列表，之后可再选另一段；
  copy/cut/替换按合并后的路径列表处理。
- 选中父节点：`C-c C-A` 把锚点放到父节点第一个叶、焦点放到最后一个叶。
- 结构选区第一步：`C-c C-@` 在内容格设锚点，焦点移到另一个内容格即形成按内容叶
  顺序的范围；copy/cut 作用于范围（多格成 `(LIST ...)`），并按 source box 画选区
  框；底色取 `THEME-FACE-INK :region`，没有主题时用浅蓝回退。两个内容叶端点按叶序取范围，可以跨父节点；任一端是 compound 时取共同父
  下的兄弟切片，整棵子树保留。键入/退格/粘贴替换整个范围（第一格取值，
  其余清空）。
- 结构剪贴板：最近一次 copy/cut 存进全局 `*FORMULA-CLIPBOARD*`，可在另一个 view
  paste；view 本地槽仍保留。
- 结构剪贴板：`formula-editor-copy/cut/paste` 与 `C-c C-a/x/v`；cut 保持父形式
  的 arity（清成空槽），paste 替换当前格；剪贴板按 view 独立。还没有跨子式的
  选区复制/高亮。
- 文本叶字符光标第一步：`(TEXT "...")` 的焦点带 `offset`，左右在叶内按字符走，
  键入在 offset 处插入，退格删前一个字符，删空变回 `(EMPTY)`；光标画在 box
  宽度对应的位置。选区与符号/数字叶内的字符编辑当时未做；现状以 README/status 为准。
- `formula-insert-template`（`C-c C-;`）：用 minibuffer 的补全列表挑模板，插到
  当前焦点并进入第一个空槽。图形调色板当时未做，后续已补（`formula-template-palette`）。
- 修了 `(sqrt (empty))` 这类模板的排版：`NUCLEUS-FIELD` 不再假定 placeholder
  节点有 nucleus field。

写作时仍缺的项（历史记录，不代表现状；以 README/status 为准）：补全浮层当时没有
（现在只有消息与循环）、模板/符号菜单已有基本版、输入错误恢复已落地、
`C-c C-m` 在 `.eikon`/math 之间的归属仍由 eikon 包后加载覆盖。
**Tab 的实际绑定与 MI1 §7.2 的说法相反**：代码曾把 `Tab` 全局绑成空槽跳转。
2026-11-23 起公式键已收进 `formula-editor-table`（继承 document-editor，公式焦点时
才生效），`Tab` 不再全局。

### P5：统一 undo

- 结构编辑走 document transaction，记录对象编辑。
- 公式局部栈只保存未提交的键入；提交后进文档历史。
- per-window undo 视图与 document 全局栈协调。
- 公式内 C-_ / C-? 与 buffer undo 的优先级写清楚。

验收：

- 在一个窗口 undo 不影响另一个窗口的栈顶语义；
- 结构编辑、文本编辑、粘贴公式可统一撤销；
- 重做恢复相同对象状态。

**收口（✅ 2026-11-26）**：命令层在 session 上一律走 document 历史
（`com-undo` / `com-redo`），公式本地栈只在没有 document 的预览/测试回落路径里
有效，所以 `C-_` 不会把同一步撤两次。`check-formula-undo` 新增 15 项验收中的多窗口
用例：两个 session 各自的公式并行编辑，撤销 A 不影响 B、B 仍能独立撤销、redo 后
同一个 `FORMULA` 对象与表达式恢复。同文档的两个窗口共享该文档的历史，这是
document 级语义，不是 per-window 栈。

### P6：core 文本排版

- 新系统（建议 `eikonal.typesetting` 或 `eikonal.layout`）负责：
  - text-run 度量；
  - inline-object 度量接入；
  - 断行（先 greedy，必要时 Knuth-Plass）；
  - 垂直列表 / glue / penalty；
  - 分页 / 页面构建。
- math 只提供 `inline-object-metrics`，不参与断行。
- 不要照搬 TeX 的 batch page builder；core 需要可增量失效的接口。

验收：

- 长文本自动断行；
- 公式作为 inline object 参与行高与换行；
- 页面构建可增量更新；
- core 不加载 math 引擎。

**收口（✅ 2026-11-26）**：P6 的职责已经由 `eikonal.typesetting` 承担，不再需要
另起系统：`engine-text`/`engine-lines`（贪心 + Knuth-Plass 风格最优断行）、
`engine-document`（段落/块/行内对象的行盒、增量缓存）、`pages`（按页高分页）、
`query`/`query-paths`（路径位置）、`paint`。证据：
`make typesetting-test` **138/138**（含 `line-break` 贪心 vs 最优、`incremental`
缓存等价、`pages` 分页 5 项）；`make check` 的 structure 阶段断言 editor image
不加载 `eikonal.math`。公式作为 inline object 的整盒参与行高/断行；
**子式参与断行（L5）已实现**（断点单元、core 接缝、piece 点击、raster 裁剪/
跨片选区/滚动/多窗格），真实窗口事件循环验收不列入路线图；开关保持默认关闭。

### P7：导入导出与文档级数学语义

- LaTeX/MathML 导入导出（可复用 `eikonal.latex`，但不要反向依赖）。
- 公式编号、引用、多行对齐、标签。
- 复制/粘贴到外部应用的行为。

**第一片（✅ 2026-11-26）**：`NODE->LATEX` / `FORMULA->LATEX` 落地，纯字符串、
不依赖 `eikonal.latex`/CLIM；覆盖全部节点族（原子/希腊名/infix/关系/分式/根号/
上下标/撇号/大算符/命名算符/fence/delim/重音/宽重音/style/color/with/矩阵/数组/
一元包装/空格/空槽）。`tests/check-latex-export.lisp` 92 项，含“每个节点类都有
方法”的防线。

**第二片（✅ 2026-11-26）**：`LATEX-STRING->NODE` 落地，解析导出器覆盖的子集——
分组/上下标/撇号、`\frac`/`\sqrt`/`\binom`、重音与宽重音、文本命令、一元包装、
`\overset`/`\underset`、`\textcolor`、`\left...\right`（含 `\middle`）、
matrix/array/cases/aligned 环境、希腊/符号命令、大算符与限制算符、函数、空格。
不认识的命令报错。`tests/check-latex-import.lisp` 34 项，含“导出→导入→再导出”
规范化往返。

**第三片（✅ 2026-11-26）**：`NODE->MATHML` / `FORMULA->MATHML` 输出
Presentation MathML（原子/分式/根号/上下标/大算符 limit 区分/fence/delim/
重音/颜色/矩阵/数组/menclose/空格，XML 转义），`tests/check-mathml-export.lisp`
80 项，含每个节点类的方法防线。

**第四片（✅ 2026-11-26）**：外部复制/粘贴命令——`formula-copy-latex` /
`formula-copy-mathml` 把当前公式放上剪贴板，`formula-paste-latex` 解析剪贴板
LaTeX 并替换当前公式（一次 document 事务，undo 一步回退），
`tests/check-latex-commands.lisp` 11 项。

**第五片（✅ 2026-11-26）**：`MATHML-STRING->NODE` 用自带最小 XML reader 解析
Presentation MathML 子集（mrow/mi/mn/mo/mtext/mspace、mfrac/msqrt/mroot、
上下标、munder/mover/munderover、mtable/mtr/mtd、mstyle/menclose/
mmultiscripts/mfenced，实体/注释/自闭合），`tests/check-mathml-import.lisp`
38 项，含规范化往返与未知元素报错。

**第六片（✅ 2026-11-26）**：公式编号/标签——`make-math-formula` 收 `:label` /
`:number`，`formula-label` / `formula-number` 可读，页面 `make-load-form` 保留；
`formula->latex` 的 `:environment` 把公式包成 `equation`/`equation*`，带
`\tag{编号}` 与 `\label{标签}`。`tests/check-formula-label.lisp` 10 项。

**第七片（✅ 2026-11-26）**：引用节点——`(ref "eq:one")` 构造，LaTeX 导出
`\ref{...}`、导入识别 `\ref{...}`，MathML 用文本占位，版面画 `(ref label)`；
`tests/check-formula-reference.lisp` 10 项。

**第八片（✅ 2026-11-26）**：文档级自动编号——`number-formulas` 给公式列表的
display 项按序编号、建 label→number、把引用换成编号文本；`number-document-formulas`
/ M-x `formula-number-document` 写回当前文档顶层公式。`tests/check-formula-numbering.lisp`
15 项（含块内公式、块属性/注解保留、一次 undo 回退整个编号命令）。**限制**：
覆盖显式编号。所有替换在一个 document 命令事务里；块重建走
`document-swap-node`，属性与注解保留。

**P7 收口（✅ 2026-11-26）**：计划列出的四件事都有可运行实现——
LaTeX/MathML 导入导出（含未知命令/元素报错）、公式编号/引用/标签（显式
`:label`/`:number`、引用节点、顶层与块内自动编号）、多行对齐（`aligned`/
`array` 构造器与两种导出）、外部复制/粘贴（LaTeX/MathML）。已知边界：
编号命令覆盖显式编号；正文文本里的 `\ref` 不解析（只解析公式内的引用节点）；
MathML 引用用文本占位。多行对齐已有 `aligned`/`array` 构造器与两种导出。

## 6. 验收与度量

- 现有 374 项 math 检查保持全绿。
- 新增：
  - 多窗口/多 tab 独立编辑；
  - 字符级光标与选区；
  - 增量重排等价性；
  - 输入模式回归；
  - core 文本断行/分页；
  - core 不加载 math 引擎。
- 性能基线：
  - 大矩阵单格编辑的重排节点数；
  - 键入到重绘的延迟；
  - 多窗口切换不丢状态。

## 7. 风险与决策

### 6.1 path 还是稳定 ID

短期 path 够用；增量缓存、选区持久化、协作编辑会需要稳定 ID。
建议先做 path 索引，接口里预留 `node-id`，不要在 UI 层直接依赖 cons 地址。

### 6.2 编辑状态放 view 还是 session

`document-view-state` 已经是按 surface 的临时状态，适合放光标；
`document-session` 有 undo 栈，适合放编辑历史视图。
建议：

- 光标/选区/键入 -> view state；
- 结构编辑历史 -> session/document transaction；
- 公式对象 -> 纯数据。

### 6.3 增量排版的复杂度

先做“脏子树重排 + 盒缓存”，不要一开始做完整增量 TeX。
用整式重排做 oracle，逐值比较，保证优化不改变几何。

### 6.4 输入语法

不要暴露 Lisp 给普通用户。可以保留 Lisp 作为程序接口，
但 UI 层需要独立的输入语法和补全；两者最终都编译到同一棵表达式树。

### 6.5 core 文本排版的范围

先做断行和页面构建的最小闭环，不要一开始做完整 TeX 段落算法。
TeX 的 batch page builder 不适合直接照搬；core 需要可失效、可增量的接口。

## 8. 不要做

- 不要继续把编辑状态加在 formula 对象上。
- 不要用全局 `*active-structure-formula*` 支撑多窗口。
- 不要用 buffer 判断来弥补对象级状态。
- 不要让 UI 直接依赖 Lisp 表达式的打印形式。
- 不要把文本断行/分页塞进 math 包。
- 不要为了“像 TeXmacs”而把 TeX 宏/token 流搬进编辑器。
- 不要在增量排版完成前，用更多命令掩盖整式重排的性能问题。

## 9. 参考代码

- 公式对象与编辑状态：[formula.lisp](../formula.lisp)
- 结构编辑与全局状态：[structure.lisp](../structure.lisp)
- 表达式输入与命令：[math-objects.lisp](../math-objects.lisp)
- TeX 引擎边界：[typesetting/README.md](../typesetting/README.md)
- 文档 view state：`eikonal/code/base/document-session.lisp`
- 文档位置/范围：`eikonal/code/document/protocol.lisp`
- inline-object 协议：`eikonal/code/gui/clim-esa/base/inline-object.lisp`

## 10. 文件扩展名

- 新文档格式是 `.eikon`（P2.6，2026-10-27）；旧 `.eik` 已退役，按普通纯文本打开。
- 扩展名由 core/eikon 包的文件分派决定；math 不判断后缀、不写后缀字面量。
- 公式格式不变：`.eikon` 里仍用 `MAKE-LOAD-FORM` 保存表达式，读回重新排版。
- math 的 README/注释/测试说明只说“页面”，不暗示包负责文件分派。

验收：math 的测试全绿；公式形式不变；核心/eikon 文件分派按后缀工作。

## 11. MI3（completed，2026-11-25）：typed-run 输入层收口

> 状态：**completed / 已归档**（2026-11-25），结果见
> `eikonal/documentation/archive/2026-11-archive-batch5.tar.gz`（包内 `2026-11-MI3-typed-run-input.md`）。本节保留为当时的
> 设计与验收记录；不改变公式 AST、排版引擎或 `.eikon` 格式。
> 关联：MI1/MI2。MI1 建立了部分结构输入，MI2 改成逐键增量引擎；本节收口的是
> **“连续字母什么时候被识别成模板/符号/运算符”** 这一层。
> 动机：2026-11-24 的 `cos alpha` 退格、`alpha` 方向键空走、空格/Tab 语义等
> 回归，说明词法状态与结构编辑的边界需要变成显式协议，而不是继续加分支。

### 11.1 现状与问题

eikonal 的便利来自一条 typed-run：

```text
c -> co -> cos -> 边界 -> (cos □)
```

但当前这条链路上的状态分散在多个字段/分支里：

- `typing` / `typing-path` / `pending-text`；
- `space-pending`；
- `variant-key` / `variant-candidates` / `variant-index` / `variant-path`；
- `completion-*`；
- `delete-run` / `typing-record-pending`；
- `factor-active-p` / `factor-left-*`；
- `replace-adjacent-p`。

它们各自参与“是否替换当前格、是否追加因子、是否新建 LIST、是否记 undo”。真正的
风险不是 `cos` 被识别，而是**在边界之前就已经改了 AST**：临时符号被写成 `COS`，
之后才发现应该变成 `(cos □)`；这时光标路径、选区、undo、盒缓存都要跟着回溯。

已经出现过的具体类型：

1. **临时 AST 的回溯**：`cos alpha` 删掉 `alpha` 后留下 `(cos □)`，没有规则继续
   折回 `□`（2026-11-24 修）。
2. **词法与视觉不一致**：`alpha` 是一个字形，内部名字是 `ALPHA`；方向键按名字
   长度走，表现为同一位置按多次（2026-11-24 修）。
3. **边界语义漂移**：普通 Space 从“可见间距”改成“纯分隔”，Tab 才确认宽度；
   同一批边界散落在输入引擎多处，测试也分散。
4. **undo 粒度**：连续键入跨过多次 AST 替换，仍要合并成一条 undo；漏掉一个
   `typing-record-pending` 就会多一条或丢一条。
5. **光标/命中失效**：模板替换后 path 可能不再是原来的 cell，source box 与
   presentation 需要重新对齐。

结论：**保留 typed-run 的便利，但把它收成一个有明确输入/输出的小型 lexer +
commit 协议；不要继续在按键分支里各自解释 token。**

### 11.2 目标

1. **单一 token 状态机**：一个 token 的文本、起点 path、是否还在等待更长名字、
   是否已确认变体，只存一份。
2. **纯分类函数**：`classify-token` 只根据 token 文本和上下文返回动作，不修改
   formula/文档；动作至少包括：
   - `:replace`（普通符号/数字/文本）；
   - `:append-factor`（相邻因子）；
   - `:insert-template`（cos/sin/frac/int/sum…）；
   - `:operator`（中缀/关系/词运算符）；
   - `:pending`（还需要更多字符，例如 `sin` 等 `sinh`）。
3. **单一 commit 入口**：Space、Tab、运算符、方向键、点击、Enter、离开公式都走
   同一个 `commit-token`；不允许某条按键路径自己 finalize。
4. **原子应用**：一次 commit 是一个 document transaction；连续输入/连续退格仍按
   run 合并 undo；光标在 commit 后落在确定的语义位置。
5. **可解释的保留字/逃逸**：`cos` 默认仍是函数，但文档要写清 `c o s`、`c*o*s`
   和菜单/显式命令的优先级；提供关闭自动函数识别的设置或显式文本入口。
6. **可验证**：纯函数表驱动测试 + 真实 surface 回归 + 随机键序列性质测试。

非目标：

- 不照搬 TeXmacs 的全部 `S-F5`/`var` 键位；
- 不把 TeX 宏/token 流搬进编辑器；
- 不为了收口而取消 `cos`/`sin`/`I Tab`/`S Tab` 等现有便利；
- 不在本阶段重写 TeX 排版或 MC1 的公式节点表示。

参考 TeXmacs 的不是它的具体键位，而是「动作边界显式化」：TeXmacs 用 keymap/结构化
插入避免事后重解释；MI3 保留 eikonal 的自动识别便利，但把识别收成纯分类器，把
应用收成单一 commit。

### 11.3 分阶段

| 阶段 | 工作 | 出口判据 |
| --- | --- | --- |
| **MI3.0 盘点** | 列出所有 token/边界字段、状态转移和现有行为；加运行时断言/状态检查 | 文档中的状态表覆盖全部字段；`check-input-state` 能在测试中抓住残留 flag |
| **MI3.1 纯分类器** | 定义 `formula-input-token` 与 `classify-token`；把模板名、符号表、词运算符、保留字集中到一张表 | 分类器无副作用；表驱动测试覆盖普通标识符、`cos`/`cosh`、`sin`/`sinh`、`alpha`、数字、Unicode、IME 串 |
| **MI3.2 边界收口** | 所有边界改调 `commit-token`；删除/合并重复的 finalize、`space-pending` 分支 | 审计/搜索证明没有第二条 token 提交路径；Space/Tab/运算符/离开行为由同一组测试覆盖 |
| **MI3.3 原子应用** | commit 一次事务应用；统一 typing run/delete run 的 undo 合并；commit 后重算/映射光标 path | 连续键入、退格、模板替换各只有一条预期 undo；替换后光标不跳到旧 cell |
| **MI3.4 逃逸与保留字** | 明确 `cos` 等保留名的优先级；支持 `c o s`、`c*o*s`、菜单/显式文本入口；可配置自动识别 | 用户文档写清冲突规则；至少一条 surface 测试验证“想写字面 cos 三个变量”的路径 |
| **MI3.5 性质/模糊测试** | 随机键序列（字符、Space、Tab、退格、方向键、undo）；真实 surface 回归；性能基线 | 随机序列无未捕获错误/无残留状态；已知回归全过；按键 p95 不劣于 MI2 基线（允许小幅噪声） |

建议实现顺序：MI3.0 → MI3.1 → MI3.2 → MI3.3 → MI3.4 → MI3.5。
MI3.1/MI3.2 可以先用现有行为做 oracle，再逐项替换；不要在同一个提交里同时改分类
规则和 UI 键位。

### 11.4 关键决策

1. **临时 AST 还是 pending overlay？**
   最低风险方案是保留“临时 AST + 原子 commit”，先把状态和边界收口；进一步可把
   pending token 只画成 overlay，等边界才写入 AST。后者能减少回溯，但会改动排版/
   presentation，单独评估。

2. **自动识别默认开还是关？**
   默认保留 `cos` 等便利；但保留字必须有文档和逃逸路径。自动识别表应可配置，
   至少能在不改代码的情况下关闭。

3. **表变更的兼容性**
   新增函数名（如 `cosh`）不能让旧的 `cos` 输入路径突然改变。分类表变更需要
   regression case；测试应覆盖“前缀 + 更长名字”的最长匹配。

4. **多字符符号与光标**
   已知命名符号按一个视觉 atom 处理，普通标识符/数字仍逐字符；这条规则要进入
   `classify-token`/移动层测试，而不是散落在方向键分支。

### 11.5 验收清单

- [x] `formula-input-token` / `classify-token` 是纯函数，表驱动测试全绿
      （`check-token-classifier` 45 项）；
- [x] 所有边界只经 `commit-formula-token`，无重复 finalize 路径
      （`check-token-boundaries` 25 项 + 源码审计）；
- [x] 连续输入、连续退格、模板替换的 undo 各符合预期
      （`check-commit-atomicity` 15 项）；
- [x] commit 后光标/选区/path 有明确落点，不依赖旧 path 偶然有效
      （`check-commit-atomicity` 的 path 断言）；
- [x] `cos alpha` 退格、`alpha` 右移、Space/Tab、`I/S Tab` 都有回归
      （session/offscreen 级；真实 GUI 键盘事件回放仍由人工验收）；
- [x] 随机键序列性质测试通过，无残留 token/flag（`check-token-property` 80 段）；
- [x] 性能不明显劣于 MI2（`check-formula-typing-perf` p95 < 16ms/键）；
- [x] README/roadmap 的输入规则与实现一致（2026-11-26 对账）。

### 11.6 风险

- **IME/Unicode**：待提交串不能按 ASCII 字符长度假设；必须保留原始串。
- **undo 语义**：一次 commit 可能替换多个节点，transaction 边界要先定清。
- **presentation/盒缓存**：模板替换后 source box、路径、命中要一起失效。
- **测试成本**：状态组合多，优先做纯分类器表测试 + 少量真实 surface 端到端，
  不靠大量手工 UI 用例堆覆盖。
- **过度设计**：不要为了“统一”先造完整 parser generator；先把当前 token 规则
  收成一个纯函数和一条 commit 路径。

## 12. 2026-11-25 架构判断：近期 bug 的结构信号

> 状态：assessment；不是新窗口，也不改变 §11 的 MI3 范围。
> 结论：**底层 document / TeX 排版 / transaction 没有明显结构问题；风险集中在
> “公式输入层”和“公式结构编辑层”的交界。** 近期 bug 不是随机噪声，而是同一组
> 边界反复露头。

### 12.1 bug 分类

| 类别 | 近期例子 | 信号 |
| --- | --- | --- |
| 功能接线/产品默认值 | `M-1` 数字前缀、section 编号、`M-f` 焦点、`I/S Tab` | 命令表与默认值问题，不是结构问题 |
| 文档 ↔ inline-object 协议 | 公式右侧 Backspace 删整条、根/复合格退格、空一元应用折叠 | 协议缺少“侧别/上下文”，删除规则分散 |
| typed-run 词法状态 | `cos`/`cosh` 前缀、`alpha` 字形 vs 名字、Space/Tab、undo 分组 | 缺少显式 token 状态机与单一 commit |
| 验证方式 | 模型测试绿、真实 surface 才复现 | 缺按键序列/状态机/模糊测试 |

bug 数量本身不是信号；**同一类边界反复出问题**才是信号。

### 12.2 深层结构问题

1. **过渡期双表示**：quoted-list 旧视图与 MC1 的 `formula-tree`/`math-*` 节点并存；
   输入/结构编辑仍主要走旧视图，节点语义容易漏规则（空应用折叠是典型）。
2. **positional path + 可变 AST**：token 从 `COS` 替换成 `(cos □)` 后树形状改变，
   旧 path 可能失效。需要明确“commit 返回新焦点 path，旧 path 不得复用”的不变量；
   稳定 ID 是后续选项，不是第一步。
3. **删除/折叠没有统一代数**：空 FRAC、空 LIST 尾项、空一元应用、空 FENCE、根空槽
   各自手写 case。应集中成 structural normalizer / delete algebra，并用 property
   test 验证“type → 连续退格 → 规范空树”。
4. **inline-object 协议缺少侧别/上下文**：`inline-object-delete(object, direction)`
   不知道光标在对象左侧、右侧还是内部，文档层只能补 `object-before-caret`。协议应
   显式传 side/context，避免对象方法反查当前 view。
5. **输入状态字段分散**：`typing`、`space-pending`、`variant-*`、`completion-*`、
   `delete-run`、factor 状态共同决定“替换/追加/模板/等待”，缺少单一状态机；这是
   §11 MI3 的核心。
6. **验证结构滞后**：模型级断言多，真实按键序列/表面状态少；需要随机键序列 +
   surface 回归，而不是继续堆手工单点用例。

### 12.3 不属于深层问题

- TeX 盒/度量/绘制、document 节点/事务、block/selection 主模型：近期 bug 基本没有
  触到底层，说明底座可继续复用。
- section 编号、`M-1`、`M-f` 焦点、`I/S Tab`：功能接线或产品决策，改完即止。
- `alpha` 右移空走：是“内部名字 vs 显示 atom”的规则缺失，不需要重写光标系统；
  但这条规则应进入 MI3 的分类/移动测试。

### 12.4 排序与护栏

1. **先 MC1a/MC1b**（语义节点 + 构造器 + 页面 API），让输入/结构编辑有稳定的节点
   协议可依赖。
2. **MC1c 与 MI3.2 合并设计**：输入引擎迁移和 `commit-token` 收口不能各改一半，
   否则会出现第三套过渡状态。
3. **structural normalizer 先于继续加结构命令**：新增一种 form 时，删除/空参数/
   空右操作数规则必须进表，而不是再写一个 `cond` 分支。
4. **inline-object 协议补 context/side**：至少在 delete/enter 两个入口明确侧别。
5. **测试先行**：MI3 的纯分类器表测试、随机键序列、真实 surface 回归与性能基线。
6. **在 MC1c/MI3 收口前，暂停公式输入相关的新功能**；否则修完一个边界又会在另一个
   边界长出同类 bug。

### 12.5 债务还清的判据

- token 分类是纯函数，所有边界只经一个 commit；
- 新增 form 的删除/折叠只需加 normalizer 规则，不需要改多个按键分支；
- commit 后焦点 path 有明确来源，旧 path 不再被复用；
- inline-object delete/enter 有显式 context，不靠对象反查 view；
- 随机键序列 + surface 回归全绿；
- 达到这些之后，再把公式输入重新当作“可快速加功能”的区域。
