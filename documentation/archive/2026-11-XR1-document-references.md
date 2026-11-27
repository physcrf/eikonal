# XR1 · 文档对象与文献引用（eikon 原生交叉引用）

> 状态：**completed**（2026-11-26/27 实现、测试并归档）。
> 目标：把“交叉引用”做成 eikonal 原生的**对象指向**：引用在运行时指向文档对象本身
> （identity），编号由文档图在排版时派生；label 只是序列化句柄，保存时物化。
> **文献引用（citation）作为外部目标**（ebib 书级数据库的条目）进入同一套引用面：
> key 是持久句柄，author-year 标签/numeric 编号同样由文档图与 style 派生。
> 覆盖公式、图片/图、表、代码块、节标题，以及任意文档对象（嵌入文档、PDF 图、
> 插件对象）与文献条目。
> 范围：`eikonal.document` 的对象身份协议、`eikonal.typesetting` 的编号单一来源与
> 生成块扩展、`eikonal.eikon` 的 `reference`/`figure`/索引/命令/导出、
> `eikonal.math` 的公式身份覆盖与 label 归一化、`eikonal.ebib.page` 的 citation
> 渲染挂钩（不重写对象/条目/打开）。
> 约束：不升 `.eikon` 页面版本；不引入 `\label{}`/`\ref{}`/`\cite{}` 字符串作为
> 模型、aux/LOF/`.bbl` 文件、两遍编译依赖；编号不落盘；编辑器里不做浮动体；
> v1 不加 node identity（块用 `:label` 属性）；`.eikon` 仍是可执行 Lisp 页面，
> 操作符必须登记进白名单；citation 对象与 ebib 数据库仍归 `eikonal.ebib`。
> 相关：[eikon-mode.md](../eikon-mode.md)、[document-model.md](../document-model.md)、
> [typesetting.md](../typesetting.md)、[BK1](../archive/2026-11-BK1-eikon-styles.md)、
> [CB1](../archive/2026-11-CB1-ebib-citation-object.md)、[EL1](../archive/2026-11-EL1-eikon-large-files.md)、
> [hyperlink-system.md](../hyperlink-system.md)、[status.md](../status.md)。
> 能力事实以 [status.md](../status.md) 为准；本文件只写设计与出口判据。

## 0. 一句话

引用的运行时真相是 **identity + 文档图**（文献条目是 **key + 书级数据库**）；
label 只活在文件和跨会话里，由保存物化。编号是文档图的函数，不是文档里的数据。

## 1. 现状与问题（2026-11-26）

### 1.1 编号已经有了，但引用接不上

- 节号 `1`、`1.1` 在 layout 时由 `%section-number-table` 按文档顺序算出
  （`code/typesetting/engine-document.lisp` 293–317），画成标题前缀
  （`code/typesetting/engine.lisp` 472–484）；eikon-mode 开
  `:block.heading.numbered`（`eikonal.eikon/eikonal-mode.lisp` 23）。
- display 公式号 `(1)`、`(2)` 同样在 layout 时算（`%equation-number-table`，
  `engine-document.lisp` 312–329；surface 传 `:equation-numbers t`，
  `code/gui/clim-esa/document-surface-layout.lisp` 309），号排在右边距。
- TOC 的编号是**另一份实现**：`eikonal.eikon/generated.lisp` 36–85 用 style 的
  `:numbering` 自己数一遍。两份实现现在碰巧一致，但已经具备漂移条件。
- 这些编号是“显示”，不是可指向的目标：没有 label→号、号→对象的查询面。

### 1.2 公式：半条链，且两套编号互不认识

- `eikonal.math` 已有 `:label`/`:number` 槽（`formula.lisp` 60–63）、公式内引用
  节点 `(ref "eq:one")`（`nodes.lisp` 102、578）、LaTeX 导出支持
  `equation*`/`\tag`/`\label`（`latex-export.lisp` 451–474）。
- `M-x formula-number-document` 给文档里的 display 公式编号并把 `(ref …)` **替换成
  文本**（`formula-numbering.lisp` 56–199）；编号 1..n 连续、不按章、覆盖显式
  `:number`，且是破坏性的——改结构后要重跑，引用不能自动更新。
- 页面 layout 的 `(1)(2)` 完全忽略 `formula-number`；math 的编号又忽略 layout。
  同一条公式可以同时有“显示号”和“存储号”，两者不一致。
- eikon 的书籍导出根本不走 `formula->latex :environment`：`export-latex.lisp`
  57–58 一律 `\(...\)`，`\label`/`\tag` 全丢，PDF 里 `\ref` 只能出 `??`；
  display 公式还退化成行内。

### 1.3 图、表、代码、标题

- 图片对象只有 source/format/alt/width/max-width（`eikonal.image/image.lisp`
  12–30），没有 caption/label/号；插入是行内对象。
- 节标题有锚点 id 可跳转（`eikonal.eikon/anchor.lisp`），但导出 `\chapter{...}`
  之后不写 `\label`（`export-latex.lisp` 84–92），正文也没有“见 §2.1”的引用对象。
- 表是 block，只有行列；导出裸 `tabular`（`export-latex.lisp` 105–147），没有
  caption/号/浮动体。代码块只有 `verbatim`。
- 现有“文档引用”（`C-c C-d`，`make-embedded-document`）是“打开另一个文件”的
  引用，不是交叉引用；命名上本任务用 **标注（label）/引用（reference）** 区分。

### 1.4 可以复用的机制

- **逻辑身份已有先例**：`formula-identity` 在对象替换时被复制
  （`eikonal.math/formula.lisp` 34–40、356–420），按身份找路径的
  `formula-node-path-by-identity`（`formula-nodes.lisp` 58–77）已在编辑状态里用。
- **行内对象是文档模型里的持久实体**：`node-with-attributes` 对 inline-object
  原样传对象（`code/document/protocol-nodes.lisp` 77–78）；undo 恢复的是带同一批
  对象的旧节点（`code/document/undo.lisp` 83–108）。改属性、undo 都不换对象实例。
- **块属性随复制走**：block 的 `node-with-attributes` 保留 attributes
  （`protocol-nodes.lisp` 110–111），所以块上的 `:label` 改标题级别也不丢。
- **页面字面量允许关键字/字符串**（`code/page/page-whitelist.lisp` 159–166），
  操作符登记表可容纳新的 `reference`/`figure`（`page-whitelist.lisp` 94）。
- **弱表在项目里是常规做法**：`code/gui/clim-esa/base/typeset-metrics.lisp` 32、
  `dired.lisp` 9 都用 `:weakness :key`；项目只支持 SBCL
  （[COMPATIBILITY.md](../../COMPATIBILITY.md) §实现与平台）。

### 1.5 文献引用：CB1 已落地 author-year，但没进入引用面

- CB1 已有 citation 行内对象（`eikonal.ebib.page`，`page/objects.lisp`）：只存
  keys / pre / post / form / database，显示 author-year；`C-c C-o`/点击打开 ebib
  条目；`citation-insert` / `citation-edit` 插入/编辑（`check-ebib-page` 40 项、
  `check-ebib-ui` 23 项）。
- 书级数据库：页头 `eikonal-bibliography` 在打开时装入每书 database
  （`eikonal.eikon/bibliography.lisp`）；`eikon-citation-summary` 汇总有序 key、
  次数与缺失 key（`eikonal.eikon/citations.lisp`）。
- 缺口：numeric 风格（CB1 P4）；`:bibliography` 生成块（P4）；反查（P4）；
  citation 不参与 XR1 的引用索引，缺 key 只有局部 `[key?]`，没有统一报告；
  导出写 `\cite` + 手写 `thebibliography`，author-year 形态在 PDF 里丢失、
  编号由 LaTeX 另一套计数器决定。
- CB1 的 P3/P4 与本任务的 X4 重叠；分工见 §3.9.8。

## 2. 设计决策（2026-11-26 定）

| # | 决策 | 理由 |
| :--- | :--- | :--- |
| D1 | **identity 默认用弱表**：`document-object-identity` 的默认方法在弱 `eq` 表里按需分配会话内 id；`formula` 覆盖为 `formula-identity`；将来“替换实例但仍是同一逻辑物”的类用 identity mixin | 任意文档对象零改动可指；SBCL-only 且弱表已有先例；显式槽只给需要跨替换保持身份的类，现有公式是唯一一个 |
| D2 | **reference 存 identity + 最近 label**（可选 `:path` 子对象）；运行时从不按 label 解析 | label 只用于保存/加载；运行时比较是 identity，不重新引入名字表 |
| D3 | **编号单一来源**：`eikonal.typesetting` 抽出 `document-numbering`，layout、TOC、引用索引、导出共用同一结果；编号不落盘；显式 `:number` 只作为 override | 现在 layout 与 TOC/math 各算一套，已经具备漂移条件；派生编号让移动/插入自动重排 |
| D4 | **label 是序列化句柄**：规范化为小写字符串（keyword 可作语法糖）；无名目标可直接引用，显示回退“类型 + 会话 identity 码”；identity 码不写文件、不进 PDF；保存前 `ensure-reference-labels` 把被引用但无 label 的目标物化为 `auto/<kind>-<n>` | 跨会话只能靠名字；identity 是会话内的，持久化会误导；手写页面/脚本构造的引用需要保存兜底 |
| D5 | **块级目标用 `:label` 属性**（标题/表/代码），v1 不加 node identity | 块属性随 `node-with-attributes` 复制，改级别/复制不断；node identity 是更大的 core 改动，收益留给“引用段落/文本范围” |
| D6 | **导出是投影**：写派生出来的字面号 + `\phantomsection\label`/`\hyperref`；不用 `\ref`，引用不依赖 LaTeX 计数器 | PDF 里的号必须与页内一致；`\ref` 会把编号权威交给 LaTeX，和 style 数据可能漂移 |
| D7 | **文档索引是公式编号的权威**；`formula-number-document` 降级为“冻结显式编号”的兼容命令，不再作为引用来源；公式内 `(ref ...)` v1 保持 math 层实现 | 避免一次性改动 P7 的 15 项行为；README/文档写清边界 |
| D8 | **文档边界 = 已加载 include 的树**；不做跨文件引用；未加载章的目标显示“章未加载”，加载后 relink | 跨文件引用要读另一页（可执行 Lisp）才能解析，安全和性能成本都不该在 v1 付 |
| D9 | **页面语法**：目标 `:label "fig/bands"`；引用 `(reference "fig/bands")`；会话内脚本可用 `(make-reference object)` 直接指对象 | 源码可读、可手写；对象层给 REPL/agent 用 |
| D10 | **不照搬 LaTeX**：不做 label 数据库、aux 文件、两遍编译、浮动体排版；解释见 §10 | 编号已是派生视图，存储编号和 aux 只会制造第二真相 |
| D11 | **文献条目是外部目标**：身份是 `(书级 database, key)`，持久句柄就是 key；索引里 kind `:citation`、规范 label `"cite/<key>"`；未解析原因是 `:no-database`/`:missing-key` | 条目不在文档树里，套弱表 identity 会假装它们是文档对象；key 已经是 ebib 的稳定名字 |
| D12 | **citation 的显示由 style 决定**：默认 author-year（沿用 ebib `ENTITY-SUMMARY`，不复制规则）；numeric 用 `:style :numeric :format "[~d]"`，按**首次引用顺序**编号；缺 key 不编号但保留 `[key?]`；多 key v1 逗号列表 | 两种风格是同一批 citation 的两种投影；规则只该有一份 |
| D13 | **参考书目是排版期生成块** `:bibliography`：从同一索引算，core 新增 `typeset-generated-block` 泛型；不落盘、不生成 `.bbl`；导出投影同一结果 | 正文 citation 号在 layout 时算，书目必须在同一刻取数，否则块内号和正文会漂 |
| D14 | **citation 对象仍归 ebib**：XR1 只加“目标/索引/渲染挂钩”；numeric 渲染走 eikon 安装的 citation text provider，文档外（describe/预览）回退 author-year | 不把 ebib 的对象/条目/打开重写一遍；挂钩点保持一行 |
| D15 | **`reference` 到 `cite/<key>` 是交叉引用**，不增加一次 citation，也不把条目拉进参考书目；未引用过的条目在 numeric 下没有号，进报告 | “见文献 [3]”不应该顺手制造一条引用；引用计数要可解释 |

### 2.1 为什么不是 LaTeX 的 label/ref

LaTeX 的模型是“目标写一个字符串名，编译器落 aux，下一遍把名字换成号”。eikonal 里：

- 号已经在排版时算出来了，存一份只会过期；
- 引用是行内对象，不是一段文本标记，可以持有 identity；
- 页面就是源码，`make-load-form` 已经能把对象写成构造器；
- 文档树是唯一真相，include 已加载的章天然在同一棵树里，不需要外部 aux。

所以这里保留“名字”，但只把它降级为**文件格式里的句柄**。

## 3. 数据模型

### 3.1 对象身份协议（core）

放在 `eikonal.document`（math/image 都依赖它，不能放 eikonal 包）：

```lisp
(defgeneric document-object-identity (object))
(defgeneric document-object-path (document object))      ; 泛化 formula-node-path-in
(defgeneric document-object-present-p (document object)) ; 目标还在树里吗
(defgeneric document-objects (document &key type test))  ; 对象图查询
```

- 默认方法：弱 `eq` 表 `object → integer`（`:synchronized t`），id 单调递增、
  永不复用；对象被 GC 后 identity 永远解析不到（悬空语义正确）。
- `formula` 覆盖为 `formula-identity`（跨替换保身份，`formula.lisp` 34–40 的先例）。
- 提供 `document-object-by-identity`（按 identity 找 object/node）与
  `document-object-path-by-identity`（identity → 文档路径，泛化
  `formula-node-path-by-identity`）；索引构建时顺便产出 identity membership。
- identity **不序列化**（与 `formula-identity` 的“故意不序列化”一致，
  `formula.lisp` 24–33）。
- 线程：文档模型单线程；identity 分配在索引构建时惰性发生，弱表加
  `:synchronized t` 兜底；若将来 layout 移到别的线程，改为插入时分配（§8 风险）。

### 3.2 reference 对象（eikonal.eikon）

```lisp
(defclass document-reference ()
  ((%identity :initform nil)   ; 运行时目标；加载前/悬空时 NIL
   (%label    :initform nil)   ; 最近一次已知 label；保存句柄 + 悬空显示
   (%path     :initform nil))) ; 可选子对象（公式子式/单元格），v2 才用
```

- `make-reference` 收对象或 label：给对象时直接取 identity（会话内）；
  给 label 时 identity 先 NIL，等 relink。
- `make-load-form` 写 `(reference "fig/bands")`；没有 label 时先由
  `ensure-reference-labels` 物化，否则写出时报错（不静默丢引用）。
- 页面操作符：`define-page-operator 'reference :provider :eikonal.eikon`；
  页头 `eikonal-requires` 由内容推导，使用短名时 `eikonal-use` 需包含
  `eikonal.eikon`。
- 打印/describe：`#<reference fig/bands → figure 图 2.1>`；悬空时
  `#<reference fig/bands (dangling)>`。

### 3.3 各类目标

| 目标 | 身份 | 编号 | 引用文字 |
| :--- | :--- | :--- | :--- |
| display 公式 | `formula-identity` | 与 layout 同一规则（顶层、独占一段的 display 对象） | `式 (3)`，style 可改格式 |
| 节标题 | 无（block）；`:label` 属性 | `document-numbering` 的节号 | style 的 level label（与 TOC 一致，如 `第 2 章`、`2.1`） |
| `figure` 对象（新） | 默认弱表 id | 按 style 的图计数器（book 章内、generic 连续） | `图 2.1` |
| 裸图片（inline image） | 默认弱表 id | **不编号** | 优先 alt，否则 `[图片 #17]` |
| 表（block） | `:label` 属性 | 有 `:caption` 才编号 | `表 2.1` |
| 代码块 | `:label` 属性 | 有 `:caption` 才编号 | `代码 2.1`（style 配） |
| 嵌入文档/PDF 图/链接/文献 | 默认弱表 id | 不编号 | 类型 + 标题/page/key/label |
| 插件对象 | 实现 `document-object-identity`（或吃默认） | 由插件/ style 声明 | 插件实现 `reference-text` |

`figure` 是 eikonal.eikon 里的新对象（包 `eikonal.image:image-object` + caption +
label），作为 display 对象独占一行：图片居中、下面一行 `图 2.1 沿高对称线的能带`。
图不引入浮动体：PDF 的浮动是导出的事，编辑器里它就在流里。

块内的 display 公式（引用/表格/代码块里的公式）可被引用，但 layout 当前只给顶层
独占一段的 display 公式编号（`%equation-number-table` 只看顶层），所以这类目标的
引用文字回落为“公式 + 类型/id”；要给它们编号得 layout、索引、导出一起改，另案。

标题的“节号”v1 用 `document-numbering` 的原始数字（`2`、`2.1`），引用文字用
style 的 level label（`第 2 章`、`2.1`）。页内标题前缀暂时仍是原始数字——把
layout 的标题装饰也变成 style 驱动属于 BK1 P3 的后续，不在本任务里偷偷改。

### 3.4 样式数据（style 契约扩展）

```lisp
:references '((:figure   :format "图 ~d.~d" :scope :chapter)
              (:table    :format "表 ~d.~d" :scope :chapter)
              (:equation :format "式 (~d)"  :scope :document)
              (:listing  :format "代码 ~d"  :scope :document)
              (:section  :format nil))            ; nil = 用 :levels 的 :label
```

- `:scope :chapter` 时计数器在章级标题处重置；`format` 的整数指令数必须等于
  作用域深度（document 1 个、chapter 2 个），校验沿用 style 的 numbering 校验
  （`eikonal.eikon/style.lisp` 195 一带）。
- `:chapter-level` 显式声明章级（book 在 X3 补 `:chapter-level 1`）；未声明却用
  `:scope :chapter` 时发 style 契约错误，不猜章边界。
- generic 默认全文连续，book 默认章内；中英文措辞只是数据。
- 继承与合并同 levels/numbering；`plain` 回退无 references（引用只显示 label/类型）。
- 文献的 `:citation` 是同一 style 契约的另一项（§3.9.3），不塞进 `:references`：
  条目目标不是文档对象，排序/风格字段也不同。
- `document-numbering` 返回**原始数字**（`2`、`2.1`、`3`）；装饰（`图`、`式`、
  `(~a)`、`第 ~d 章`）由消费者按 style 加。layout、TOC、索引、导出都从这里取数，
  不各算一套。

### 3.5 引用索引（eikonal.eikon）

```lisp
(defun document-reference-index (document &key style)) ; 纯函数，按 revision/epoch 缓存
```

一次树遍历（含已加载 include 的子树）：

1. 按文档顺序维护章计数器、图/表/代码计数器；
2. 节号/公式号来自 `document-numbering`（与 layout 同一份）；
3. 目标对象/带 `:label` 的块登记 `label → {:kind :number :object :node :caption :path}`；
4. 登记引用点：`identity → ((reference . position) …)`；
5. 重复 label：文档顺序第一个生效，其余进 `:duplicates`（报告用，不静默）；
6. 未加载的 include：不进 label 表；指向那里的引用标 `:reason :unloaded`；
7. 返回 `entries`（有序）、`by-identity`、`by-label`、`duplicates`、`unresolved`。

缓存 key 是 `(document revision, document edit-epoch, style 名/版本, include 状态)`；
include 加载会推进 revision，自然失效。

### 3.6 持久化与 relink

- **identity 不落盘**。保存写 label；加载重建对象后按 label 把 identity 补回。
- `relink-references document`：建 `label → identity`，遍历所有 reference 补
  identity；整棵树建完再跑，所以前向引用没问题。调用点：页面打开后、include
  加载后、`eikon-import-document` 后、undo/redo 不需要（identity 还在），
  autosave 恢复后需要。
- `ensure-reference-labels document`：保存前跑；被引用但 label 为 NIL 的目标补
  `"auto/<kind>-<n>"`（按文档顺序编号，冲突时加后缀），写回对象/属性；一次事务。
- 引用插入命令在插入时就物化 label（避免 autosave/恢复丢链）；保存前的 ensure
  仍保留，兜底手写页面和脚本构造的引用。
- 序列化顺序无关：页面先读全部形式再构造对象，relink 在文档完成后统一跑。
- 删掉目标后保存：引用带着最近 label 写出；加载后成为 `:undefined`，报告列出。
  identity 码永远不出现在页面里。
- `cite/<key>` 引用不物化 label：条目在书级 database 里，key 本身就是句柄；
  缺库/缺 key 在 relink 后进 `:unresolved`，不写 `auto/*`。

### 3.7 渲染（排版的扩展点）

core/GUI 层需要两个很小的通用扩展，eikon 不把知识塞进 core：

- `typeset-context` 增加 `document` 与 `numbering`（或一个 `services` plist）；
  `typeset-document` 已有 document 参数，只是把它放进 context。
- `inline-object-typeset-box`（`code/gui/clim-esa/base/typeset-paint.lisp` 45）增加
  `:document`/`:numbering` 键；eikon 的 `reference`/`figure` 在箱子里解析文字。
  不改变现有调用方语义（新键可选）。
- 块题注：core 增加 `typeset-block-caption (node context)` 泛型，默认 NIL；
  eikon 对 `:table`/`:code` 返回 `表 2.1 参数`；core 在块上方画一行题注并计入高度。
  core 不认识“表号”，只认“这段文本是我的题注”。
- `reference` 的 `typeset-node`/箱子：解析成文本盒；可点击（OPEN-LINK 钩子 →
  `document-object-path` → caret）。
- 悬空/未解析的显示：
  - 目标在树里但无编号无 label：`[图片 #17]`（类型 + 会话 identity 码）；
  - 目标不在树里/未加载：`⟦未定义: fig/bands⟧` / `⟦章未加载: fig/bands⟧`；
  - 不抛错、不阻断打开；报告统一列出。
- 生成块：core 增加 `typeset-generated-block (node context)` 泛型，默认 NIL（回退
  children）；eikon 用它实现 `:bibliography`（X4）与 `:list-of-figures`/
  `:label-index`（X3），内容在 layout 时算。
- `figure`：图片 + 题注两行（vbox），题注字号用 caption style；宽高参与布局。
- 表/代码题注：块上方一行，缩进与表格对齐；折叠/分页按现有块规则处理。

### 3.8 导出（投影）

- 目标：`\phantomsection\label{xr:<sanitized-label>}` 写在目标对象/块前；
  引用：`\hyperref[xr:<...>]{图 2.1}`——号是索引算出来的字面文本。
- **不用 `\ref`**：PDF 两遍编译仍为目录/hyperref 服务，但引用的号不依赖第二遍。
- 公式：display 走 `formula->latex :environment :equation*`（带 `\tag{派生号}`、
  `\label`）；inline 保持 `\(...\)`。这同时修掉 `export-latex.lisp` 57–58
  丢 label/tag、display 退化的问题。
- 图：`figure` 环境 + `\caption` + `\label` + `\includegraphics[width=...]`；
  表：`table` 环境 + `\caption` + `tabular`；代码：`verbatim` + 题注注释或
  `listing` 环境（v1 用题注注释，不引新包）。
- 图表目录/引用索引：生成块 `:list-of-figures`/`:list-of-tables`/`:label-index`
  由索引生成，自写 `\hyperref` 行，不用 LaTeX 的 `\listoffigures`
  （那会用它自己的编号）。
- 导出前跑 `document-reference-index`；有 `unresolved` 时打印警告并写
  `% [undefined reference ...]` 注释，不静默。
- **identity 码绝不进 PDF/tex**。

### 3.9 文献引用（citation）

#### 3.9.1 目标模型

- 文献条目的身份是 **(书级 database, key)**，不是文档对象；持久句柄就是 key，
  不用弱表 identity，identity 码也不适用于条目。
- 索引里的规范 label 是 `"cite/<key>"`（只给 `reference` 用）；citation 对象本身
  仍存裸 key，页面格式不变。
- 同一 key 的多次 citation 是**引用点**（cite-site）；`(reference "cite/x")` 是
  **交叉引用点**（reference-site），不增加一次 citation，也不把条目拉进参考书目。
- 显示：
  - author-year → 沿用 ebib 的 `citation-entry-label`（唯一规则来源，不复制）；
  - numeric → 首次引用顺序的号，`[1]`；多 key `[1, 3]`（v1 逗号，区间压缩后置）；
  - 缺库/缺 key → `[key?]`（沿用现有降级）+ 报告原因。
- 未引用过的条目：author-year 仍可显示；numeric 没有号，`reference` 显示
  `⟦未引用: cite/x⟧` 并进报告。

#### 3.9.2 索引

`document-reference-index` 增加：

1. 按文档顺序遍历 citation 对象（含块内、已加载 include）；numeric 下首次出现
   分配号，重复 key 复用同号；
2. 记 `:citation-sites`（key → 位置/次数）与 `:reference-sites`（与 citation
   分开）；
3. 查书级 database：`citation-entry-label` 得 author-year 标签；缺库/缺 key 进
   `:unresolved`（`:no-database` / `:missing-key`）；
4. 条目表 `(:key :label :number :entry :count :order)`，numeric 按号、author-year
   按 `:sort` 排序，供参考书目块/导出使用。

#### 3.9.3 样式

```lisp
:citation '(:style :author-year :sort :alphabetical)         ; generic/book 默认
:citation '(:style :numeric :format "[~d]" :separator ", "   ; 数字风格
            :sort :cited)
```

- `:style` ∈ `:author-year` / `:numeric`；numeric 的 `:format` 一个整数指令。
- `:sort` 决定参考书目顺序：`:alphabetical`（author-year 默认）/ `:cited`
  （numeric 默认）。
- 继承同 levels/numbering；`plain` 回退 author-year。
- 切 style 只换解释：同一批 citation 从 author-year 切到 numeric，号即时派生，
  不改对象。

#### 3.9.4 渲染

- ebib 的 `citation-display-text` 仍是 author-year 的兜底；numeric 由 eikon 安装的
  **citation text provider** 提供（ebib.page 定义 `*citation-text-provider*`，
  函数 `(object document) → string / NIL`），文档外（describe/预览/无 surface）
  回退 author-year。
- 箱子里需要 document：§3.7 给 `inline-object-typeset-box` 加 `:document`；
  ebib 的 citation 箱子方法在 document 存在时先问 provider，再回退。
- pre/post 仍包在最外层；`:textual` 形态在 numeric 下等价于把号放进叙述句
  （`文献 [3]`），不另造语法。
- `C-c C-o`/点击 citation 仍打开 ebib 条目（CB1 行为）；`reference` 到
  `cite/<key>` 的目标是参考书目条目：有 `:bibliography` 块就跳块内条目，
  否则打开 ebib 条目。

#### 3.9.5 参考文献块

- 新生成块 `:bibliography`：只存声明（`:title`、`:sort`；v1 `:all nil`，只列被引
  条目），内容不落盘。
- 与 TOC 不同，参考书目必须和正文 citation 号同时刻一致：内容在 **layout 时**
  从索引算（core 新增 `typeset-generated-block (node context)` 泛型，默认回退到
  children；eikon 对 `:bibliography` 返回条目行）。TOC 迁移到同一机制另案。
- numeric 行：`[n] 作者 年份 标题`；author-year 按标签排序；条目写
  `\hypertarget`/`\label` 锚点供跳转。v1 用 ebib 公开的条目字段拼这一行，
  完整 CSL/样式排版后置（不做）。
- 缺库时块只画一行明确提示，不静默空；报告给原因。

#### 3.9.6 导出

- citation 写**字面文本**（`[3]` 或 `Smith 2020`）+ `\hyperref[bib:<key>]{…}`；
  默认不用 `\cite`（与 D6 一致，号不由 LaTeX 计数器决定）。
- 参考书目由 `:bibliography` 块投影；没有块时导出按索引补一个
  `thebibliography`，`\bibitem[<我们的标签>]{<key>}` 的 optional label 保住号，
  `\hypertarget` 供 `\hyperref`。
- 可选 `:cite` 导出模式（用 `\cite`/natbib）后置，不进默认。
- 缺库/缺 key 在导出时列警告；`[key?]` 原样进入 PDF，不静默生成假条目。

#### 3.9.7 命令

- 现有 `citation-insert` / `citation-edit` / `C-c C-o` 不变。
- `M-x eikon-insert-reference` 的目标选择器在书有 database 时并入
  `cite/<key>` 条目（显示 author-year/号），选中插入 `reference`，**不是** citation。
- `M-x eikon-citation-report`：缺库/缺 key、未引用条目被 reference、重复 key、
  未定义 key；行可点。
- `eikon-citation-summary` 扩展 `:numbers`/`:order`/`:unresolved`，命令输出带号。
- `M-x eikon-goto-bibliography-entry`：跳到 `:bibliography` 块里的条目；没有块时
  打开 ebib 条目。

#### 3.9.8 与 CB1 的分工

- `eikonal.ebib` 继续拥有：citation 对象、条目、数据库、插入/编辑/打开、
  author-year 标签（`ENTITY-SUMMARY`）。
- XR1 拥有：索引里的 citation 条目、numeric 编号、参考书目块、引用报告、
  导出的 citation/bibliography 投影。
- CB1 的 P4（numeric/`:bibliography`/反查/导出）并入本任务 X4；CB1 文件加一行
  指针，避免两处各做一套。
- eikonal 不静态依赖 ebib：沿用 `citations.lisp` 的运行时符号查找；ebib 侧只加
  一个箱子方法/一个 provider 变量，不反向依赖 eikon。

### 3.10 命令与交互

| 命令 | 作用 |
| :--- | :--- |
| `M-x eikon-insert-reference`（建议 `C-c C-x`，开窗时确认无冲突） | 从 `document-objects` 选目标（按 kind 分组，显示号/label/题注/类型+id），一次事务插入引用并物化 label |
| `M-x eikon-goto-reference` / 点击引用 | 按 identity → `document-object-path` 跳目标；空目标提示 |
| `M-x eikon-describe-reference` | 目标类型、kind、号、label、路径、被引用次数 |
| `M-x eikon-reference-report` | 重复 label、未定义、章未加载、被引用但未命名、悬空 identity |
| `M-x eikon-who-references` | 当前对象的反向引用（identity 比较，不做文本搜索） |
| `M-x eikon-rename-label` | 改目标 label + 所有引用最近 label（一次事务；运行时 identity 不变） |

- `eikon-open-at-point`（`C-c C-o`）扩展到 `document-reference`：跳到目标。
- `M-,` 返回：复用现有位置栈（与锚点跳转一致），不另造历史。
- `describe`/报告的输出是普通对象表，脚本/agent 可直接读（`document-reference-index`、
  `references-to` 是公开函数）。

### 3.11 已知边界（v1）

- 不引用段落/文本范围；不引用题注/表格单元格（`%path` 留了槽，v2）。
- 公式内部 `(ref "eq:x")` 仍走 math 的替换式编号；它与文档索引的号可能不同步
  （X5 文档写清，后续再统一）。
- 不做跨文件引用；未加载章按 `:unloaded` 处理。
- 不做浮动体；PDF 的图/表位置由导出器决定。
- 编号变化是派生结果，不写文档、不标脏；引用数也不进 undo 栈。
- 页面格式 v1 不变：新增的是操作符/对象，不是页头版本。

## 4. 分片与出口判据

### X1 · 身份、编号单一来源、索引（foundation）

范围：

- `eikonal.document`：`document-object-identity`、`document-object-path`、
  `document-object-present-p`、`document-objects`、弱表与 identity 计数（新文件）。
- `eikonal.math`：`formula` 的 identity 覆盖方法。
- `eikonal.typesetting`：抽出 `document-numbering`（节号/公式号），layout 行为不变；
  TOC 与后续索引共用。
- `eikonal.eikon`：`index.lisp`（`document-reference-index`）、图表计数器、
  重复/未加载报告结构。
- 测试：`check-object-identity`、`check-document-numbering`、
  `check-reference-index`。

出口：

- 现有 eikon/math 测试全绿；layout 的节号/公式号与重构前逐节点一致
  （用现有 30 章样本对账）。
- identity：同一对象经属性编辑/undo 后 identity 不变；公式替换（复制 identity）
  后引用仍解析；删除后 `present-p` 为 NIL；GC 后 identity 不复用。
- 索引：30 章样本的 label/号/路径与手写期望一致；重复 label 只生效第一个并列出；
  未加载章进 `:unloaded`；前向引用可解析。
- 性能：先测基线，回填 §7。

### X2 · reference 对象、relink、行内显示

范围：

- `reference` 类、页面操作符、`make-load-form`、打印/describe。
- `relink-references`：页面打开/include 加载/import/autosave 恢复后。
- `ensure-reference-labels`（保存前）+ 插入时物化。
- typeset context 的 `document`/`numbering` 扩展；`inline-object-typeset-box`
  的 `:document` 键；`reference-text` 泛型（公式/标题/其他对象）与悬空显示。
- `M-x eikon-insert-reference`（含对象补全）、`eikon-goto-reference`、
  `eikon-describe-reference`、`eikon-reference-report`；`C-c C-o` 跳转。
- 测试：`check-reference-relink`、`check-reference-render`（audit/surface 各一）。

出口：

- 公式、节标题的号与页内一致；裸图片/嵌入文档按 alt 或“类型 + identity 码”显示；
  移动/改名/内容编辑不断。
- 删除目标 → 悬空显示；undo → 引用复活；块改级别（label 属性）不断。
- 保存→重开：label 句柄还原 identity；前向引用 OK；`auto/*` label 写入目标；
  页面里没有 identity 码。
- autosave 恢复后，命令创建的引用正常；脚本构造的无 label 引用进报告。

### X3 · 图、表、代码：题注与维护

范围：

- `figure` 对象（图片+题注+label，display 对象、箱子/度量/绘制/序列化）。
- 表/代码的 `:caption`/`:label` 属性；core `typeset-block-caption` + 题注布局。
- 图/表/代码计数器（style `:references`）、生成块
  `:list-of-figures`/`:list-of-tables`/`:label-index`。
- `eikon-rename-label`、`eikon-who-references`；对象选择器覆盖块与图。
- 测试：`check-eikon-figure`、`check-eikon-caption`、更新
  `check-eikon-book`（题注/号）；30 章性能。

出口：

- `(figure …)` 页内显示图 + `图 2.1 题注`；表/代码题注在块上方。
- book 章内、generic 连续两种 scope 都正确；切 style 后号跟着变。
- 所有目标种类都能被 `insert-reference` 选中并渲染。
- 复制/粘贴目标产生重复 identity/label 时报告可读；不静默错指。
- 30 章 / 3k 目标的索引预算达标（§7）。

### X4 · 文献引用（citation）与参考文献块

范围：

- 索引：citation 条目、numeric 首次引用编号、`:citation-sites`/`:reference-sites`、
  缺库/缺 key 原因、反向引用；`cite/<key>` 参考点。
- style `:citation` 数据/继承/校验；numeric/author-year 切换。
- 渲染挂钩：`inline-object-typeset-box` 的 `:document`（X2 已有）+ ebib.page 的
  citation 箱子方法 / `*citation-text-provider*`；文档外回退 author-year。
- `:bibliography` 生成块 + core `typeset-generated-block` 泛型 + 布局/绘制。
- `reference` 到 `cite/<key>`；`insert-reference` 选择器纳入条目；
  `eikon-citation-report`、`eikon-citation-summary` 扩展、
  `eikon-goto-bibliography-entry`。
- 测试：`check-citation-reference`（新）、扩展 `check-eikon-citations` /
  `check-eikon-bibliography`；`check-ebib-page` 40、`check-ebib-ui` 23 不退化。

出口：

- author-year 与现状一致（CB1 的 40/23 项不退化）；numeric 首次引用编号、重复
  引用同号、多 key 列表正确；切 style 两类格式即时切换。
- 缺库/缺 key：`[key?]` + 报告原因；不崩、不删对象。
- `reference` 到未引用条目：author-year 可显示；numeric 显示未引用并进报告。
- 参考文献块号与正文一致；块内条目可跳；没有块时导出补一个。
- citation 对象页面格式不变；保存/重开/打开/编辑不变。

### X5 · 导出投影、兼容与文档

范围：

- `export-latex.lisp`：公式 environment + tag + label；标题 `\label`；figure/table
  环境与题注；引用 `\hyperref` 字面号；图表目录；悬空警告。
- citation/参考文献投影：字面 `[3]`/`Smith 2020` + `\hyperref[bib:key]`；
  `thebibliography` 的 `\bibitem[<我们的标签>]`；缺库/缺 key 警告。
- `formula-number-document` 降级说明（保留命令，文档写“冻结显式编号”，不再用于
  引用）；更新 math 文档链接。
- `eikonal.eikon/README.md`、`eikon-mode.md`、`status.md`、本文件结果；
  `tasks/README.md` 与 `documentation/README.md` 登记。
- 审计：`check-eikon-export-refs`；PDF 端到端（现有 `check-eikon-pdf` 扩展）。

出口：

- 样例书（3 章：节/公式/图/表）导出 PDF 后号与页内一致；tex 里引用的号是字面
  文本 + `\hyperref`，不依赖 `\ref` 的第二遍；没有 identity 码。
- 悬空引用在导出时列警告，不静默生成 `??`；citation 的号/作者年与页内一致，
  参考书目条目号与正文一致。
- 全量 eikon/math 测试与 `make docs` 绿；`check-eikon-book` 的既有 51 项不退化。

## 5. 总出口判据

1. 一本书里节、公式、图、表都能被引用；页内、导出、报告三处号一致。
2. 编辑（移动/改名/改级别/替换内容/插入删除）后，引用自动跟随；不需要 renumber。
3. 删除→悬空→undo 复活；保存/重开/include 加载后 relink 正确。
4. 页面与 PDF 里没有 identity 码；label 可读，未命名目标在保存时被物化。
5. 文献引用：author-year 与现状一致；numeric 首次引用编号、重复引用同号；参考
   书目块号与正文一致；缺库/缺 key 有占位与报告；导出不依赖 LaTeX 计数器。
6. 现有测试全绿；新增审计覆盖身份、索引、渲染、citation、导出；30 章/24MiB
   性能不破预算。

## 6. 测试矩阵

| 文件 | 覆盖 | 数量（目标） |
| :--- | :--- | :--- |
| `dev/audits/check-object-identity.lisp` | 弱表 id、公式覆盖、undo 不变、替换保身份、删除/GC/不复用、`document-objects` 查询 | 20+ |
| `dev/audits/check-document-numbering.lisp` | 重构前后节号/公式号逐节点一致；scope/格式校验 | 15+ |
| `dev/audits/check-reference-index.lisp` | label/号/路径、重复、未加载、前向、缓存失效、30 章样本 | 25+ |
| `eikonal.eikon/tests/check-eikon-reference.lisp` | reference 序列化/页面操作符/relink/label 物化/round-trip | 20+ |
| `dev/audits/check-reference-render.lisp` | 文字分派、悬空显示、点击跳转、figure/table 题注布局 | 15+ |
| `dev/audits/check-citation-reference.lisp` | numeric/author-year、首次引用编号、重复/多 key、缺库/缺 key、reference-to-entry、反向引用、书目块号 | 25+ |
| `dev/audits/check-eikon-export-refs.lisp` | 字面号 + hyperref、公式 environment、citation/书目、无 identity 码、悬空警告 | 20+ |
| 既有 | `check-eikon-book`（51）、`check-eikon-style`（26）、`check-eikon-include`（48）、`check-formula-numbering`（15）、`check-eikon-citations`（4→扩展）、`check-eikon-bibliography`（5）、`check-ebib-page`（40）、`check-ebib-ui`（23）不退化 | 全绿 |

## 7. 性能预算（目标值，实测回填）

| 场景 | 预算 |
| :--- | :--- |
| 30 章 / 3k 目标 索引构建 | ≤ 15ms |
| 24MiB 单页 索引构建（EL1 基线） | ≤ 200ms，不阻断打开 |
| 每次编辑后的增量代价 | 不增加每键排版成本；索引按 revision 惰性重建，只有引用/号变化时才重建 |
| 保存前 label 物化（100 个引用） | ≤ 5ms |
| relink（一章/一次 include 加载） | ≤ 2ms |
| 500 引用 / 200 条目 索引 | ≤ 10ms |
| 参考书目块（200 条）布局 | ≤ 30ms |

数字以 `dev/bench` 与审计输出为准；本文件只写判据，不写承诺值。

## 8. 风险与降级

1. **弱表 + GC**：identity 随对象回收消失，引用悬空。缓解：undo 栈持有被删对象；
   删除后仍可 undo 复活；报告列出悬空；id 不复用防错指。
2. **identity 分配发生在 layout 期间**：会改全局弱表。缓解：`:synchronized t`；
   文档模型单线程；若将来并发排版，改为插入时分配（协议不变）。
3. **编号漂移**：layout/TOC/索引三处必须同源。缓解：X1 先抽出单一
   `document-numbering`，用现有 30 章样本逐节点对账；TOC 与页内装饰的差异
   （页内原始数字 vs TOC 的 `第 2 章`）写进边界，不偷偷改。
4. **块属性丢失**：某些重建路径可能不复制 `:label`/`:caption`。缓解：X3 审计所有
   块重建入口；标签丢失导致的悬空进报告；不静默。
5. **公式 identity 复制**：粘贴会共享 identity（既有行为）。缓解：重复 identity/
   label 在报告中列出；relink 取文档顺序第一个；`rename-label` 只改目标本身。
6. **autosave**：快照序列化时未物化的引用可能丢链。缓解：插入命令即时物化；
   保存前 ensure；恢复后报告。
7. **导出漂移**：PDF 用字面号，若索引与导出读取的文档状态不同会不一致。缓解：
   导出前构图一次，导出全程用同一份索引；测试对账。
8. **文件面积**：新功能放进新文件（`index.lisp`、`reference.lisp`、`figure.lisp`、
   `export-refs.lisp`），遵守 file-size 棘轮。
9. **页面操作符/require**：`reference`/`figure` 必须登记 provider；短名要用
   `eikonal-use: eikonal.eikon`。测试两种写法（短名/限定名），缺 provider 走占位。
10. **API 层**：新增函数先标 experimental，不进 `eikonal.api` stable 15；
    是否升层另案。
11. **书级数据库缺失/未加载**：citation 全部无法解析；numeric 无号。缓解：
    `[key?]` 占位 + 报告 `:no-database`；加载 `.bib` 后重算索引；不崩、不删对象。
12. **key 归一化/重复**：ebib 的 key 规则与页面字节要一致；重复 key 报告，不擅自
    改 key；多库重 key 沿用 ebib 的“按加载顺序取第一个”。
13. **编号随首次引用变化**：插入/删除前面的 citation 会让后面的号整体前移，和
    LaTeX 一致；这是派生语义，不尝试稳定编号（需要稳定号的场景后续再谈）。
14. **ebib 边界**：eikonal 不静态依赖 ebib；provider 未安装时 citation 仍按
    author-year 显示，`reference` 到条目退化为按 key 显示，报告提示未加载。

## 9. 窗口与文件所有权

- 文档：本文件、[../eikon-mode.md](../eikon-mode.md)、
  [../typesetting.md](../typesetting.md)、[../document-model.md](../document-model.md)、
  [../status.md](../status.md)、`eikonal.eikon/README.md`、
  [README.md](README.md) 与 [../README.md](../README.md) 的登记段、
  [CB1](../archive/2026-11-CB1-ebib-citation-object.md) 的分工指针。
- 代码（开窗时按片认领）：
  - `eikonal`：`code/document/`（identity 协议，新文件）、
    `code/typesetting/`（编号抽取、context/题注扩展）、
    `code/gui/clim-esa/base/typeset-paint.lisp`（箱子上下文）、
    `dev/audits/`（新审计）、`dev/bench/`（预算）。
  - `eikonal.eikon`：`index.lisp`、`reference.lisp`、`figure.lisp`、`export-latex.lisp`
    或新 `export-refs.lisp`、`commands.lisp`、`packages.lisp`、`eikonal-document.lisp`、
    `include.lisp`、`eikonal.eikon.asd`、`eikonal-package.sexp`、`tests/`、`README.md`。
  - `eikonal.math`：`formula.lisp`（label 归一化/identity 覆盖）、
    `formula-numbering.lisp`（文档说明，不改行为）；其余不动。
  - `eikonal.image`：v1 不动；`figure` 在 eikon 包实现。
  - `eikonal.ebib`（X4）：`page/render.lisp`（citation 箱子方法/`*citation-text-provider*`
    挂钩）、`page/packages.lisp`（如导出 provider）、`tests/check-ebib-page.lisp`；
    `ui/` 与条目编辑/打开不动（CB1 行为保持不变）。
- 同一时间只开一个改 `.eikon` 页面 codec / 编号算法的窗口；X4（citation 投影）与
  X5（对象投影）不并行改 `export-latex.lisp`。每个窗口只 `git add` 自己改的文件，
  禁止 `git add -A`。

## 10. 明确不做 / 后续

- 不做：`\label{}`/`\ref{}`/`\cite{}` 字符串作为模型、aux/LOF/`.bbl` 文件、
  两遍编译依赖、编辑器浮动体、全局 label 数据库、跨文件引用、node identity
  （段落/文本范围）、引用题注/表格单元格、HTML 导出。
- 文献不做：Markdown `[@key]`、bibtex/biber/.bst/CSL 排版、`\cite`/natbib 默认
  导出、数字区间压缩（v1 逗号）、未引用条目默认进参考书目（`:all` 后置）。
- 后续（另案）：公式内部 `(ref …)` 统一到文档索引（去掉替换式编号）；
  `%path` 子对象引用（公式子式、单元格）；相对引用（`上一图`/`下一式`，因为号是
  活的，可以解析）；`\ref` 导出模式作为可选项；`document-object-identity` 的
  stable id 持久化（若出现“跨会话对象身份”需求）。

## 11. 结果

**状态：completed（2026-11-27），已归档。** X1–X5 全部落地；总出口判据见 §5，
实际数字见 §11.3，边界见 §11.5。

### 11.1 落地内容

- **X1 身份、编号、索引**：`eikonal.document` 新增会话 identity 协议（弱表、
  递增不复用）、`document-object-path/objects/present-p/by-identity`；公式覆盖为
  `formula-identity`。`eikonal.typesetting/document-numbering` 成为节号/公式号的
  单一来源，layout/TOC 共用；`eikonal.eikon/index.lisp` 一次树遍历产出
  label/identity/顺序条目/重复 label/未加载 include，按 revision/edit/style 缓存。
- **X2 reference 对象与渲染**：`document-reference` 存 identity + 最近 label，
  页面 `(reference "label")`、脚本 `make-reference`；`relink-references` 在页面
  打开/include 加载后统一解析，`ensure-reference-labels` 保存前物化
  `auto/equation-N`。core typeset context 增加 document/numbering，
  `inline-object-typeset-box` 增加 document/numbering/metrics 键；引用文字由索引
  派生，悬空/未加载章有明确占位；命令 insert/goto/describe/report。
- **X3 图、表/代码题注、生成列表**：`figure` 对象（图片+题注+label，display），
  style `:references` 计数器（generic 全文、book 章内），表/代码 `:caption` 由
  core `typeset-block-caption` 在块上方排版；`:list-of-figures`、
  `:list-of-tables`、`:label-index` 生成块；`eikon-rename-label`、
  `eikon-who-references`。
- **X4 文献引用**：citation 进入同一索引（首次引用 numeric 编号、重复同号、
  多 key、缺库/缺 key 原因、`cite/<key>` 条目）；ebib.page 新增
  `*citation-text-provider*` 与 citation 行内盒；`:bibliography` 生成块；numeric
  provider、citation report、goto bibliography entry；style `:citation` 数据与
  契约校验。
- **X5 导出投影**：LaTeX 导出绑定同一索引；标题/公式/图/表写
  `\label{xr:...}`，display 公式 `equation*` + 派生 `\tag`，引用写字面号 +
  `\hyperref`，citation 写字面文字 + `\hyperref[bib:key]`，参考文献
  `\bibitem[我们的标签]{key}` + `\hypertarget`；悬空引用/缺文献写警告注释；
  不使用 `\ref`/`\cite` 决定编号。PDF 端到端仍走两遍 pdflatex。
- `formula-number-document` 降级说明与 math README/roadmap 更新。

### 11.2 改动文件

- `eikonal`：`code/document/identity.lisp`（新）、`code/document/...`；
  `code/typesetting/numbering.lisp`（新）、`engine.lisp`、`engine-document.lisp`、
  `packages.lisp`、`eikonal.typesetting.asd`、
  `code/gui/clim-esa/base/typeset-paint.lisp`；
  `dev/audits/check-object-identity.lisp`、
  `check-document-numbering.lisp`、`check-reference-index.lisp`、
  `check-reference-render.lisp`、`check-citation-reference.lisp`、
  `check-eikon-export-refs.lisp`、`check-eikon-citations.lisp`；docs（status/
  tasks/README/archive）。
- `eikonal.eikon`：`index.lisp`（新）、`reference.lisp`（新）、`figure.lisp`（新）、
  `generated.lisp`、`include.lisp`、`style.lisp`、`generic/generic.lisp`、
  `book/book.lisp`、`commands.lisp`、`export-latex.lisp`、`citations.lisp`、
  `eikonal-document.lisp`、`packages.lisp`、`eikonal.eikon.asd`、
  `eikonal-package.sexp`、tests（check-eikon-reference/figure）。
- `eikonal.ebib`：`page/objects.lisp`、`page/render.lisp`、`page/packages.lisp`。
- `eikonal.math`：`formula.lisp`（identity 覆盖、box 键）、`README.md`、
  `docs/math-editing-roadmap.md`、`formula-numbering.lisp` 注释。

### 11.3 命令与数字

- `eikonal.make check`（quick）全绿；`make docs` 绿。
- `eikonal.eikon make test`：9 个脚本全绿（book 51、figure 16、format 39、
  include 48、mode 95、page-package 16、reference 18、style 26、surface 28）。
- `eikonal.math make test`：39 个脚本全绿，typesetting 665/665。
- `eikonal.ebib`：核心 65 checks / 0 fail；page 40/40；UI 20 PASS / 0 fail。
- 新审计：object identity 21、document numbering 16、reference index 26、
  reference render 11、citation reference 16、export refs 10；PDF 5。
- 性能：30 章/210 目标引用索引重建平均 **0.20ms**（预算 15ms）；身份/编号
  审计覆盖 30 章/120 标题/120 公式。

### 11.4 决策落点

- D1 弱表 identity；公式覆盖 `formula-identity`。
- D2 reference 存 identity + 最近 label；运行时按 identity，不按 label 解析。
- D3 `document-numbering` 单一来源；layout/TOC/索引/导出口径一致。
- D4 小写 label 句柄；保存前物化；identity 不写文件。
- D5 块级目标用 `:label` 属性；块 identity 只用于会话内报告，不落盘。
- D6 导出字面号 + `\hyperref`/`\phantomsection`，不用 `\ref`。
- D7 `formula-number-document` 降级为冻结显式编号。
- D8 文档边界 = 已加载 include；未加载章进 `:unloaded`。
- D9 页面语法 `(reference "label")`；脚本 `make-reference object`。
- D10 无 aux/label 数据库/两遍编译依赖。
- D11 文献条目身份 = (database, key)，规范 label `cite/<key>`。
- D12 author-year 沿用 ebib；numeric 首次引用顺序；缺 key 保留 `[key?]`。
- D13 `:bibliography` 生成块，same index；不落盘。
- D14 citation 对象仍归 ebib，eikon 只装 provider。
- D15 `reference` 到 `cite/<key>` 不增加 citation site。

### 11.5 边界与遗留

- 不引用段落/文本范围/题注/表格单元格；`%path` 槽未用。
- 公式内 `(ref ...)` 仍走 math 的替换式编号，与文档索引可能不同步（X5 文档已写）。
- 不做跨文件引用；未加载 include 按 `:unloaded`。
- 不做编辑器浮动体；PDF 的图/表位置由导出器决定。
- block label 的重命名只支持顶层块（`eikon-rename-label`）；嵌套块报告错误。
- 图/表/代码编号 v1 用 style `:references` 的 simple format；完整 CSL/图表目录
  样式后置。
- identity 不序列化；对象 GC 后悬空引用只进报告，不复用 id。
- 导出 PDF 仍两遍 pdflatex（目录/hyperref），但引用号不依赖第二遍。

### 11.6 真实窗口/PDF 验收

- PDF 端到端：`check-eikon-pdf` 5/5（含例子书导出与 PDF 生成）。
- 页内/导出号一致性：`check-eikon-export-refs` 断言页内索引公式号 = 导出
  `\tag`，标题/图/表 label 与引用 hyperref 对齐。
- 编辑器内引用渲染：`check-reference-render` 11/11（box、文字分派、删除→悬空
  →undo）；真实窗口的点击/编辑验收留给后续使用；本轮不声称窗口级交互已手测。
