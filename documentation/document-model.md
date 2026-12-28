# 文档模型（Document Model）

> **规范出处**：位置/路径/节点语义的可执行定义在 `code/document/protocol*.lisp`
> （§1 是叙述性规范）。跨主题词汇/所有权/不变量见
> [model-and-interaction.md](model-and-interaction.md)；表格/公式/光标见
> [tables.md](tables.md)、[math-mode.md](math-mode.md)、[caret.md](caret.md)。
> 状态：current；最后核对：2026-12-28。节点树仍是唯一存储；`.md` / `.eikon` / 聊天 / 编辑区是同一套
> document 模型的实例与投影。

## 0. 一句话

**document 是唯一的持久对象：一个连续的 Lisp 节点序列。GUI 只是按规则把它投影出来；
面板上的操作是按规则修改这些节点。** kill-ring 因此存 `document-fragment`
（连续节点 + 注解），而不是字符串。

## 1. 三层与不变量

| 层 | 职责 | 不做什么 |
| :--- | :--- | :--- |
| **Document** | 持久的节点序列、属性、顺序、事务 | 不存光标、滚动、折叠、焦点 |
| **View** | 把 document 按规则画出来：布局、renderer、面板 | 不拥有正文，不直接改 document |
| **Controller** | 命令/键绑定/事务：插入、删除、复制、粘贴、折叠 | 不自己画像素，不维护第二份正文 |

派生/缓存层（语法分析、Markdown 渲染、布局测量、搜索索引）由 document 的变更通知
失效，不能成为第二真相。

1. **Document 是唯一内容真相。** View、缓存、面板不能持有正文的独立副本。
2. **View state 不进 document。** 光标、选区、滚动、折叠、焦点、窗口位置都是「谁在
   看」的状态。
3. **所有编辑是事务。** 插入/删除/替换走 `with-document-transaction`；撤销、剪贴板、
   包、变更通知都挂在这条路径上。
4. **节点类型开放，对象 kind 由插件注册。** core 内置 kind 只有 `:plain-text` /
   `:rich-text` / `:foreign`；公式、链接、图片等由对应包加载时调用
   `register-document-object-kind` 登记。`document-object-kind` 是共同词汇。块 kind
   同理，共同块词汇（heading/list/quote/code/table/…）由 core 共享系统定义。
5. **格式是同一套 document 模型的序列化**（§1.1）。`.eikon` 页面（v1）、Markdown、
   纯文本都是 codec；纯文本是只有 text-run / line-break 的退化 document。`.md` 有
   source/document 双模式：source 文本即真相、字节保真；document 以节点为真相、
   canonical 写回，raw span 只作无法重建块的 fallback，不是第二份真相。

### 1.1 统一模型

`.md` / `.eikon` / 聊天 / 编辑区不是四套文档模型，而是同一套 document 节点模型的
不同实例与投影（每个文件/面板各自有一棵树）：

- **模型**：`text-run` / `line-break` / `inline-object` / `block`；块是一等节点
  （标题/列表/引用/代码/表格/表格行/单元格），有 kind、children、attrs。
- **mode**：`markdown-mode` / `eikon-mode` 只决定 capabilities / commands，不决定
  document 类、codec 或视图；显示一律走 document surface。
- **格式**：`.md` / `.eikon` 是同一模型的两种序列化。`.md` 的 source 模式无结构
  命令，document 模式不承诺字节保真；非规范文件默认 source，canonical 文件直接
  document。
- **位置**：路径位置（`path + offset`），块内可寻址；扁平 `(index . offset)` 只作
  构造兼容。
- **视图**：框/单元格/padding 是几何；视图不生成补白文本节点。

## 2. 模型

### 2.1 Document 与 Buffer

- `document`：持久的节点序列，有 `revision`（事务提交时前进）与变更通知；另有
  `document-edit-epoch`（每记录一次编辑就前进，供事务内缓存使用）、
  `document-object-edit-epoch`（原地对象编辑时前进）与按节点的
  `document-object-node-revision`。
- `buffer`：一个编辑会话/句柄，指向 document，附带模式、撤销上下文等。
- `text-buffer` 自己就是 `text-document`（正文在节点向量里，行索引增量维护）；
  tree document（`.md` / `.eikon`）同样是节点即存储。

**「行」只有一个定义**：`line-break` 是唯一换行节点。`text-buffer` 的行索引是视图/
定位用的缓存（一个缓存行 = 相邻文本 run 之间最多一个 `line-break`），不是第二份
内容真相；`.eikon` 页面里的 `:LINE` 就是 `line-break` 的序列化。

### 2.1.1 两种存储的边界

`DOCUMENT-BLOCK-CAPABLE-P`：`text-document` / `text-buffer`
不能放块；`tree-document` / `simple-document` 能。块页面插进 text-buffer 报
`DOCUMENT-PAGE-INCOMPATIBLE`，在插入前拒绝，缓冲区不动。tree 支持同一容器内的嵌套
路径与嵌套 annotation；text-buffer 没有块，嵌套路径与嵌套 annotation 显式拒
（`DOCUMENT-BOUNDARY-ERROR`）。document 层的跨容器插入/替换原语仍拒绝，由结构
命令按块重建。`:DELETE-TEXT` 在 tree 会话层多了一条范围删除计划（见 §2.4 与
`code/base/document-session-range.lisp`）：跨块选区会删除整块与首尾残余，首尾
是同类可合并文字块时合并，否则保留边界；它不扩展 document 插入/替换原语的边界。
fragment：text-buffer 只有根级；tree 支持根级与单块内嵌套，根级整块 fragment 丢弃
块内注解。页面元素 ↔ 节点用 `DOCUMENT-NODE-FROM-PAGE-ELEMENT` /
`DOCUMENT-NODE-PAGE-ELEMENTS`；形状比较用 `DOCUMENT-SHAPE`（合并相邻 text-run、
富文本并入文本段、块递归、未知 kind 如实报出）；命令层只问
`DOCUMENT-MODIFIED-P` / `-READ-ONLY` / `-SAVEABLE-P` / `DOCUMENT-SAVE` /
`-FORMAT-LABEL`，不问具体类。

### 2.2 节点

| 类型 | 内容 |
| :--- | :--- |
| `text-run` | 一段字符；属性（`:bold` / `:italic` / `:code` / `:strikethrough` / `:script` / `:text-style` / `:ink` / `:background-ink`）挂在节点 attrs。`:script` 取 `:super` / `:sub`：排版缩到 0.7 倍并按 0.35 / 0.15 em 抬升/下沉 |
| `line-break` | 换行 |
| `inline-object` | 一个行内对象（公式、图片、链接等），内部由 `node-object` 持有 |
| `block` | 块级内容（标题、列表、引用、代码块、表格/行/单元格……），有 `block-kind`、children、attrs |

节点协议：`node-kind` / `node-children` / `node-text` / `node-object` /
`node-attributes` / `node-with-attributes` / `node-equal` / `node-plain-text`；
`slice-nodes` 复制节点。编辑位置是 `(节点索引, run 内偏移)` 的缝隙；run 内插入/删除
由 **document 层**拆分 run（`simple-document-edit.lisp`），调用方只给位置。

### 2.3 对象 kind

| kind | 类/来源 | 说明 |
| :--- | :--- | :--- |
| `:plain-text` | `text-run` 无视觉属性 | core |
| `:rich-text` | `rich-text-object` 或带属性的 `text-run` | core |
| `:placeholder` | `placeholder-object` | core 占位：缺 provider / 未登记操作符 / 运行时失败 |
| `:foreign` | `foreign-object`（`placeholder-object` 的兼容子类） | EF1 前的缺包占位名 |
| `:math-formula` | `formula`（core math 子系统） | 子系统注册 |
| `:link` | `hyperlink-object`（core `eikonal.hyperlink`） | core 注册 |
| `:image` | `image-object`（core eikonal.image 子系统） | 子系统注册 |
| `:sketch` | `sketch-object`（eikonal.eikon 的 sketch 子系统） | 子系统注册 |
| `:figure` | `figure-object`（`eikonal.eikon`） | 子系统注册 |
| `:embedded-document` | `embedded-document-object`（`eikonal.eikon`） | 子系统注册 |
| `:footnote` | `footnote-object`（`eikonal.eikon`） | 子系统注册 |
| `:index-entry` | `index-entry`（`eikonal.thematic-index`） | 子系统注册 |
| `:pdf-image` | `pdf-image`（`eikonal.pdf` 包） | 外部包注册 |
| `:citation` | `citation-object`（`eikonal.ebib` 页面插件） | 外部包注册 |

core 只定义 `rich-text-object` marker；math/image/eikon/ebib/pdf 的类由各自子系统或
包定义并在加载时注册 kind。`document-object-kind` 给代码不依赖扩展包的共同词汇。额外内省字段走
`document-object-details`（默认 NIL）：对象返回 plist，platform 的节点摘要并入，
core 不按包名探测。语法包把 `$...$` / 图片 / 链接的 payload 交给
`call-inline-resolver`，插件用 `register-inline-resolver` 注册；
`inline-resolver-context` 携带相对路径的 `:base-directory`。

### 2.4 位置与区间

- 位置是**缝隙**：`(节点索引, run 内偏移)` 表示「第 INDEX 个节点里第 OFFSET 个字符
  **之前**」。文本 run 的 OFFSET 满足 `0 <= OFFSET <= 长度`（等于长度 = run 末尾
  之后；编辑原语折到下一个节点的 0）；其余节点只能是 0。run 的末尾写成下一个节点
  的 `(索引+1, 0)`，所以同一缝隙只有一种写法，切片和注解定位无歧义。
- 区间是半开 `[start, end)`；`document-range` + `make-document-range`。
- **对象内部坐标**：位置可带可选的 `internal`（非负整数向量）。core 只把它纳入
  相等/排序，不解释每段含义；公式用它表达子式内部位置。带 `internal` 的
  inline-object 位置合法，不再一律报 boundary error。
- **显式 internal 端点裁剪（IO1）**：对象侧实现 `INLINE-OBJECT-SLICE`。半开区间
  `[start, end)` 的 `NIL` 端点表示对象首/尾；返回 `(values OBJECTS TEXT)`，前者是
  保留/切出的结构化值，后者只供 copy。`document-delete` / `-replace` 和 tree 跨容器
  入口在任何写入前先调用 `document-resolve-internal-range` 预检两端，把起点前缀、
  终点后缀写回同一事务，再走原同容器/跨容器范围计划。未支持坐标 signal
  `INLINE-OBJECT-SLICE-UNSUPPORTED`；同一 inline object 内部起止的闭合范围仍
  fail-closed，等 `INLINE-OBJECT-SPLICE`。保留 wrapper 复制原 node attributes；
  公式 slice 保留 label/编号但使用新的逻辑 identity，纯字符 copy 仍返回字符串。
- 编辑后位置/区间的平移由 `map-position-after-insertion` 等处理。
- **路径 + offset**：路径从根到容器逐层取 child index；扁平 `(index . offset)` 只作
  构造兼容，长度 1 的路径保持兼容。GUI 查询按路径（`layout-line-edge-path-at`、
  `layout-line-next-row-start-path`）；光标/命中/移动走 `layout-content-lines` +
  `layout-stop-geometry` / `layout-gap-at-pixel`，没有扁平/路径两套 caret 几何。
- **编辑原语边界**：`DOCUMENT-INSERT` / `-DELETE` / `-REPLACE` 接受根级边界，或
  同一容器内的嵌套范围（端点可在 run 内，拆 prefix/suffix；容器重建、祖先链克隆后
  用一次 `DOCUMENT-SWAP-NODE` 落盘，撤销仍是一条顶层 `:replace`）。跨容器仍是结构
  命令，文本编辑原语报 `DOCUMENT-BOUNDARY-ERROR`；`TEXT-BUFFER` / `TEXT-DOCUMENT`
  的嵌套路径照旧拒绝。`DOCUMENT-FRAGMENT` 与 `DOCUMENT-ADD-ANNOTATION` 接受嵌套
  路径：端点必须是文档里的 gap，越界报 `DOCUMENT-BOUNDARY-ERROR`；块内范围取
  fragment 切该块的孩子序列，注解重定基；根级整块 fragment 丢弃块内注解（测试
  `root-block-fragment-drops-inner-annotations`）。`TEXT-BUFFER` 的
  `DOCUMENT-ADD-ANNOTATION` 只接受根级（投影到行/列）。
  **tree 会话的删除计划**（2026-12-28）：`SESSION-EDIT :DELETE-TEXT` 遇到跨容器
  范围时不直接进 `%TREE-BLOCK-EDIT`，而是用 `document-session-range.lisp` 拆成
  「首块残余 + 中间整块 + 尾块残余」；首尾同为 `:PARAGRAPH` / `:LIST-ITEM` 且子
  节点都是行内内容时合并。首尾残余按「每层只删同容器孩子」递归收口，所以表格
  跨格、嵌套列表项也不会被扁平块端点规则拒绝；同一顶层块内跨子容器则按最深
  公共块容器删中间孩子。它仍受 mode 能力门约束，仍是同一个会话事务/撤销。
  `:REPLACE-TEXT` 遇到跨容器范围也复用这套删除计划，再在删除结果位置插入替换
  节点。

**缝隙代数**：位置合法性只有一个判定 `DOCUMENT-POSITION-VALID-P`（任意深度），
其它检查（`DOCUMENT-POSITION-FROM-PATH`、`CHECK-ANNOTATION-SPAN`、fragment 的
`CHECK-SLICE-POSITION`、编辑原语）都委托它。唯一规范写法是
`DOCUMENT-POSITION-CANONICAL`：把 run 末尾 `(path, len)` 折成 `(path last+1, 0)`；
幂等，非法输入显式报错。`DOCUMENT-POSITION-GAP-P` 是「合法且已规范」的别名。

- `POSITION=` 比较拼法（热路径，不折）；判断是否同一缝隙用
  `POSITION-SAME-GAP-P`（两边都 canonical）。写入入口只存规范拼法。
- `DOCUMENT-GAP-PREV` / `-NEXT` 按文档顺序在 **caret 缝隙**之间走：文字 run 的每个
  字符位、对象/换行节点、容器尾隙、根尾隙；块节点自己的位置是合法选区/命令端点，
  字符移动不把它当普通停点（折进第一个叶子缝隙）。但版面行尾可以以块前缝隙的
  规范拼法保存 GUI 光标（见 caret.md 的块前缝隙规则）。`DOCUMENT-GAP-PREV`
  返回严格不同的前一缝隙（run-end 折成当前缝隙时再退一格）。空文本 run 在
  document 构造/插入时递归删除。
- `DOCUMENT-GAP-ATOMS`：缝隙左右最近的内容原子（`:text` 带 path/offset/character、
  `:object`、`:line-break`），结构性点跳过。`DOCUMENT-GAP-CONTAINER`：缝隙停在哪个
  容器（`:inside-run` / `:between`）与本地槽位。

**同容器嵌套编辑**（`DOCUMENT-POSITION-SAME-CONTAINER-P`）：容器内先删后插（文字段
拆 prefix/suffix，跨 run 拼成局部节点序列），逐层克隆容器到顶层，最后用一次
`DOCUMENT-SWAP-NODE` 换取 undo 只见一条 `:replace`。注解按同一局部规则重映射：前缀/
后缀平移，被删段折到插入点，容器外不动。跨容器报 `DOCUMENT-BOUNDARY-ERROR`，块
合并留给结构命令。

**内容文本与渲染文本**（不能混用）：

- **内容文本**（`DOCUMENT-PLAIN-TEXT` / `DOCUMENT-CHARACTER-COUNT` /
  `NODE-PLAIN-TEXT`）：文档「是什么」。文字 + 换行，行内对象不占字符；公式和图片的
  `DOCUMENT-OBJECT-PLAIN-TEXT` 是空串。编辑命令、字符计数、位置换算用它。
- **渲染文本**（`DOCUMENT-RENDERED-TEXT` / `NODE-RENDERED-TEXT`）：读者「看到
  什么」。行内对象用 `DOCUMENT-OBJECT-DISPLAY-TEXT`（默认等于 plain；公式是
  `$…$` / `\[…\]`，图片是 alt/文件名，链接是 label，占位是源码形式）。TOC/锚点/
  导出标题和 Markdown 纯文本指纹用它。isearch 在较小 tree document（≤256 KiB）上
  匹配渲染文本（每个渲染字符带起止文档位置，对象内部映射到对象起点与之后缝隙），
  更大的文档走分块 plain 扫描。

### 2.5 Fragment

`document-fragment` 是不可变的「连续节点 + 相对注解」快照：
`document-fragment-nodes` / `-annotations` / `-plain-text` / `-origins`；
`fragment-concatenate` 拼片段。kill-ring 存 fragment；粘贴 = 节点变 item，注解变
decoration。片段必须在删除之前取；富文本的 `:PRESENTATION` 必须重造
（`DOCUMENT-DECORATION-OBJECT`），不能共享源对象。

### 2.6 Annotation

- API：`annotation-start` / `-end` / `-attributes` / `make-annotation` /
  `annotation-covers-p` / `annotation-attributes-at` / `annotation-empty-p`。
- annotation 是半开 `[start, end)`；`document-add-annotation` 拒绝零长度 span
  （`start >= end`），两个后端一致。
- `document-add-annotation` / `document-clear-annotations` 本身就是一个事务：调用方
  不包事务也会前进 revision（buffer 的 annotation 不改内容 revision，只通知一次）、
  通知 listener、进 undo/redo；清空本来为空的 annotation 是空操作。
- `document-annotations` 是唯一 span 存储；text-buffer 的 decorations 是它的
  (行, 列) 投影。`add-decoration` 等写入口直接改 annotation 存储（不写撤销、不前进
  revision），内容编辑后由 `text-document-edit` 的映射规则重建 annotation 列表。
- 只有扩展认领的 `:PRESENTATION` 注解是文档内容；语法颜色、诊断等是视图状态，不写
  页面。

### 2.7 Transaction 与 Undo

- `with-document-transaction` / `with-document-command-transaction`：一次编辑或一条
  命令一个事务，记录逆操作、变更通知与回滚。`SIMPLE-DOCUMENT` 的所有编辑走事务。
- 空编辑是空操作（空 insert、空区间 delete、空区间+空节点的 replace 都不开事务、
  不前进 revision、不通知、不进 undo、不清 redo）。
- 命令级事务把 document 原始编辑（insert/delete/replace、注解）的逆操作记进同一
  事务；成功提交，**出错也提交已完成部分**（`COMMIT-ON-ERROR`），保证部分编辑仍可
  撤销。
- **原地对象编辑**（`document-object-edit`）：记 revert/redo 闭包而不是节点下标。
  `NOTE-DOCUMENT-OBJECT-EDIT` 的 `:key` 把连续键入合并成一条撤销，`NODE-INDEX` 让
  段落缓存只失效该节点；NIL revert/redo 是 cache-only 形态。对象本身 EQ 不变，节点
  表看不出盒已变。
- **命令写路径**先过 `SESSION-EDIT` 的只读 / mode 可编辑门；撤销在只读页仍允许，
  重做与 tree 存盘拒绝。连续打字在 document 撤销栈里合并（`COM-INSERT-ITEM` /
  `COM-DOCUMENT-EDITOR-INSERT`，换行不算）；`C-_` / `C-?` 只走 `DOCUMENT-UNDO` /
  `REDO`。
- 事务记下产生它的 session 光标（`DOCUMENT-TRANSACTION-CARET-BEFORE` / `-AFTER`），
  `session-undo` / `session-redo` 完成后把光标放回对应位置。撤销归属记在 document
  事务上（`DOCUMENT-TRANSACTION-OWNER`）：`session-undo` 只在全局撤销栈顶属于本
  session 时撤销，否则返回 NIL、正文不变；连续打字合并保留最早事务与归属。
- **监听者契约**：监听者抛错不会让编辑失败（事务已提交、撤销条目已落下），错误报
  `*ERROR-OUTPUT*`，其余监听者照常通知；监听者里重入撤销/开事务会 signal
  `document-transaction-error`，同样被忽略并报告。
- 命令外的直接编辑由 document 自己开事务并记一条撤销；跨缓冲区编辑被拒绝。
- **事务上下文是一个值**：`*DOCUMENT-CONTEXT*` 持有事务、事务栈、内容快照、命令
  合并开关、`strict-p`、`undo-recording-p`、owner 与创建线程；严格/undo 配置在事务
  创建时复制进去。挂起（`CALL-WITH-DOCUMENT-TRANSACTION-SUSPENDED`）就是换成空
  context：里面深度是 0，外层恢复后深度不变。
- **线程归属**：context 记创建线程；strict 模式下跨线程编辑报
  `THREAD-OWNERSHIP-ERROR`，非 strict 只在第一次 `warn`。GUI 入口另记
  `*EDITOR-THREAD*`，`SESSION-EDIT` / `EXECUTE-COMMAND` 先过
  `CHECK-EDITOR-THREAD`。**提交失败不掩盖原始错误**：`COMMIT-ON-ERROR` 路径上提交
  自己 signal 时，`DOCUMENT-COMMIT-ERROR` 同时带 `:ORIGINAL` 与 `:COMMIT-ERROR`。

### 2.8 缓存键：revision、edit-epoch 与对象指纹

| 计数 | 何时前进 | 用途 |
| :--- | :--- | :--- |
| `document-revision` | 事务**提交**时 | 对外内容版本：CAS、落盘/自动保存、自省快照 |
| `document-edit-epoch` | 每记录一次编辑（事务内也动） | 绘制与派生视图缓存键：版面、排版、自动重画 |
| `document-object-edit-epoch` | 原地对象编辑时 | 含行内对象的段落缓存：对象 EQ 不变 |
| `document-object-node-revision` | 按节点（EQ）递增 | 知道节点时只失效该段；不知道才退回文档级 object epoch |

**规则**：画图/派生视图看 edit-epoch；含行内对象的段落额外看对象指纹；其余看
revision。事务里的编辑在提交前 revision 不动，用 revision 当绘制缓存键会画旧版面。

**边界**：改 `text-buffer` 的 decorations 只通知、不动内容 revision
（`document-annotation-change-bumps-revision-p` 返回 NIL）；`simple-document` /
tree 的注解写入提交时前进 revision。版面缓存另加注解指纹（`annotation-key`）。

## 3. Kill ring

- 条目是 `document-fragment` + 纯文本投影 + 来源（源缓冲区、模式、位置、文件路径）。
- `C-w` / `M-w` / `C-y` / `M-y`；连续 `C-k` / `M-d` 接成同一条。`C-c C-y` 打开
  查看器，点来源跳回原缓冲区/模式/位置。
- 系统剪贴板只走纯文本；`C-M-y` 把系统剪贴板纯文本粘到**当前编辑面**（tree / buffer
  都走 session，只读面拒绝）；`C-y` 在环里没有「别处刚复制」的文本时也优先用系统
  剪贴板。
- `C-y` 的片段粘贴保留节点与注解：tree backend 按 `session-edit` 返回的插入路径/
  偏移平移注解，run 内与行尾插入不贴到行首；插入与注解同一事务，`C-_` 一次撤。

## 4. GUI / Renderer

- `node-metrics` / `render-node` 注册表：`text-run`、`line-break`、`inline-object`、
  `block` 由 core 提供方法，包给新节点类加方法。`render-text` /
  `render-inline-object` 是编辑区与 document 视图共用绘制原语。
- `paint-typeset-layout` 把 `eikonal.typesetting` 的 layout 画到流上；盒已带几何，
  绘制不再回头度量，样式按 annotation span 生效。
- 只读 **document 窗口**（`M-x show-document-window`）：源是缓冲区引用或 builder，
  不复制正文；带逐像素滚动。帮助、聊天都走 document 视图；包列表默认是只读
  document session（`package-document-table`；`PACKAGE-MENU-SHOW-LINE` 是 fallback）。

## 5. 代码结构

```
code/document/        eikonal.document：协议 + simple-document + transaction/undo
code/buffer/storage/
  text-document.lisp      行级正文 + 行索引（text-buffer 的存储）
  text-buffer.lisp        buffer 元数据 + mode + document cursor 的 site
code/buffer/decorations.lisp   annotations 的 (行, 列) 投影与变更通知
code/base/kill-ring.lisp       fragment 环 + 来源
code/gui/clim-esa/base/renderer.lisp   node-metrics / render-node / 绘制原语
code/gui/clim-esa/document-window.lisp 只读 document 窗格
code/typesetting/       eikonal.typesetting：盒、断行、布局、查询
code/rich-text/；code/eikon/ + code/markdown/ + code/math/
```

原则：document 层不认识 CLIM；base 只做适配；GUI 只投影；扩展用公共 API 或
document 协议。

## 6. 非目标与边界

- **性能**：不要 per-character node；默认 text-run，块级/行内对象才独立节点。
- **行模型**：跨行块结构需要 block node；不要把表格硬塞进行。
- **两套真相**：annotation 与节点属性只能有一个权威；decorations 是 annotations 的
  投影（见 document-contract.md §3）。
- **undo 语义**：document 事务是唯一主路径，不能双重记录。
- **GUI 状态膨胀**：折叠、光标、滚动、焦点排除在 document 外；不做沙箱。
- **明确不做**：同一 view 多光标同时编辑（每 view 只有一份 active focus cursor 与
  active binding）；跨 buffer 事务（document 事务/撤销以单个 document 为界，上层
  拆成各自事务）；协同/多线程写（单线程 frame/editor 归属，后台线程的命令必须
  marshal 到 frame 线程）；跨 frame manager / 全局 history（保持 per-frame）。

## 7. 相关文档

- [model-and-interaction.md](model-and-interaction.md)：统一词汇/所有权/不变量
- [document-contract.md](document-contract.md)：写路径/属性权威/存储契约
- [tables.md](tables.md)、[math-mode.md](math-mode.md)、[caret.md](caret.md)、
  [rich-text.md](rich-text.md)、[architecture.md](architecture.md)
- README.md：当前能力与缺口
