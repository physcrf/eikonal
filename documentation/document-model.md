# 文档模型（Document Model）

> **规范出处**：位置/路径/节点语义的可执行定义在
> `code/document/protocol*.lisp`（本文件 §1 是叙述性规范）；
> 跨主题的统一词汇/所有权/不变量见 model-and-interaction.md
> （状态所有权 §1.1；内容唯一/跨层禁写 I10–I14），
> 表格/公式/光标的主题文档见 tables.md、math-mode.md、
> [caret.md](caret.md)——本文只写 document 节点与位置语义，不复制它们；
> [document-contract.md](document-contract.md) 与
> [architecture.md](architecture.md) 解释分层并链接这里，不另立一份定义。
> 状态：current；最后核对：2026-12-06（GUI 移动/行首尾改按 path 查询；LR10 caret setter、LR11 注解投影、LR12 行索引 freshness、BF1 空块/swap-node 后复核；
> DS1 P4 后的编辑面收口：run 内编辑下沉到 document 层、注解随编辑平移、粘贴与注解同事务；
> 节点树仍是唯一存储）。

> 2026-11-02：目标 A（document 是唯一编辑契约，Cluffer 是私有存储）的写路径、
> 属性权威与迁移阶段见 [document-contract.md](document-contract.md)；本文继续描述
> 节点模型与当前落地。
> 
> 2026-11-05：统一模型的口径收紧——`.md` / `.eikon` / 聊天 / 编辑区是同一套 document
> 模型的实例与投影；格式是 codec，mode 只决定能力/命令/视图。块是一等节点、位置目标是路径、
> Markdown 的源码保真在 UD1 时由 codec 的 raw span 承担；G6（2026-11-25）起改为
> source/document 双模式（非规范默认 source，document 规范写回）。UD1 Stage 0–5 已收口（2026-11-05），见
> UD1。
> 
> 2026-10-25。**Phase 0–5 已实现**；编辑区布局按 document 节点，软换行仍是行粒度
> （永久边界）。
> 本文是目标模型 + 当前落地的说明；能力状态见 README.md，
> 架构分层见 [architecture.md](architecture.md)。审计结论以
> `dev/checks/check-document-*.lisp` 的输出为准。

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

派生/缓存层（语法分析、Markdown 渲染、布局测量、搜索索引）由 document 的变更通知失效，
不能成为第二真相。

1. **Document 是唯一内容真相。** View、缓存、面板都不能持有正文的独立副本。
2. **View state 不进 document。** 光标、选区、滚动、折叠、焦点、窗口位置都是「谁在看」
   的状态。
3. **所有编辑是事务。** 插入/删除/替换走 `with-document-transaction`；撤销、剪贴板、
   包、变更通知都挂在这条路径上。
4. **节点类型开放，对象 kind 由插件注册。** core 内置 kind 只有 `:plain-text` /
   `:rich-text` / `:foreign`；公式、链接、图片等 kind 由对应包加载时调用
   `register-document-object-kind` 登记。`document-object-kind` 是共同词汇，
   具体类由扩展提供。块 kind 同理，但共同块词汇（heading/list/quote/code/table/…）
   由 core 侧共享系统定义，语言包只扩展、不另起节点类族（UD1）。
5. **格式是同一套 document 模型的序列化**（已落地，见 §6）。`.eikon` 页面（v1，EF1）、
   Markdown、纯文本都是 codec；纯文本是只有 text-run / line-break 的退化 document，
   Markdown 不是另一套文档模型。G6（2026-11-25）起 `.md` 的字节保真由 source
   模式承担（文本即真相）；document 模式以节点为真相、规范写回，raw span 只作
   无法重建块的 fallback，不是第二份真相。
6. **迁移期允许适配（历史，已结束）。** Cluffer 缓冲区与 decorations 在迁移期先
   适配成 document 协议；DS1 P4（2026-11-10）已删除 Cluffer 与适配层，写路径与属性
   权威见 [document-contract.md](document-contract.md)。

### 1.1 统一模型（已落地，2026-11-05）

`.md` / `.eikon` / 聊天 / 编辑区不是四套文档模型，而是同一套 document 节点模型的
不同实例与投影（「同一棵树」指模型与结构相同；每个文件/面板各自有一棵）：

- **模型**：`text-run` / `line-break` / `inline-object` / `block`；块是一等节点
  （标题/列表/引用/代码/表格/表格行/单元格），有 kind、children、attrs。
- **mode**：`markdown-mode` / `eikon-mode` 只决定 capabilities / commands，不决定
  document 类、codec 或视图；显示一律走 document surface。
- **格式**：`.md` / `.eikon` 是同一套模型的两种序列化。G6（2026-11-25）起
  `.md` 有两种显式模式：**source**（文本即真相，字节无损，无结构命令）与
  **document**（模型即真相，canonical 写回，不承诺字节保真）；非规范文件默认
  source，canonical 文件直接 document。G6 之前的“`.md` 源保真 codec”只作为
  source 模式的实现保留。Markdown 的源码保真是 codec 的
  raw span 机制，不是第二份内容真相。
- **位置**：路径位置（`path + offset`），块内可寻址；扁平 `(index . offset)`
  只作构造兼容。
- **视图**：框/单元格/padding 是几何；视图不生成补白文本节点。

块级/格式间/视图间已由 UD1 收口（2026-11-05），
能力状态以 README.md 为准。

## 2. 模型

### 2.1 Document 与 Buffer

- `document`：持久的节点序列，有 `revision`（事务提交时前进）与变更通知；
  另有 `document-edit-epoch`（每记录一次编辑就前进，供事务内的版面/命中缓存使用）、
  `document-object-edit-epoch`（原地对象编辑时前进）与按节点的
  `document-object-node-revision`（段落缓存只失效被改对象的段）。
- `buffer`：一个编辑会话/句柄，指向 document，并附带模式、撤销上下文等。
- `text-buffer` 自己就是 `text-document`（正文存在节点向量里，行索引增量维护）：
  插入/删除/替换直接落到 document 事务，没有第二层适配。tree document（`.md` /
  `.eikon`）同样是节点即存储。

#### 2.1.1 两种存储，一种形状（UD2，2026-11-22）

| 问题 | 唯一答案 |
| :--- | :--- |
| 「这一页有没有块」 | `DOCUMENT-BLOCK-CAPABLE-P`：`text-document` / `text-buffer` 不能放块；`tree-document` / `simple-document` 能 |
| 页面装不下时怎么办 | 页面 codec 报 `DOCUMENT-PAGE-INCOMPATIBLE`，在插入之前拒绝，缓冲区一个节点都不动 |
| 页面元素 ↔ 节点 | `DOCUMENT-NODE-FROM-PAGE-ELEMENT` / `DOCUMENT-NODE-PAGE-ELEMENTS`（`code/page/page-codec.lisp`，节点函数在 `code/page/page-nodes.lisp`）；eikon 包不再有自己的桥 |
| 形状怎么比 | `EIKONAL.DOCUMENT:DOCUMENT-SHAPE`：合并相邻 text-run、富文本并进文本段、块递归、未知 kind 如实报出 |
| 改没改 / 只读 / 存盘 / 格式名 | `DOCUMENT-MODIFIED-P` / `DOCUMENT-READ-ONLY` / `DOCUMENT-SAVEABLE-P` / `DOCUMENT-SAVE` / `DOCUMENT-FORMAT-LABEL`；命令层不问具体类 |

**「行」只有一个定义**：`line-break` 是唯一换行节点。`text-buffer` 的行索引是
**视图/定位用的缓存**（一个缓存行 = 相邻文本 run 之间最多一个 `line-break`），
不是第二个内容真相；`.eikon` 页面里的 `:LINE` 就是 `line-break` 的序列化。
行内对象、块（在支持块的存储里）都不改变这条定义。

**同形状的边界**：形状只比内容（节点种类、顺序、文本；对象只比 kind），
不比属性（富文本的 `:BOLD`、公式的 `:STYLE` 不参与）。块页面只有 tree 合法；
把块页面插进 text-buffer 是**明确拒绝**，不是「悄悄摊平」。

#### 2.1.2 backend capability matrix（DF1.4c，2026-12-15）

| 能力 | `text-buffer` / `text-document` | `tree-document` / `simple-document` | 证据/合同 |
| :--- | :--- | :--- | :--- |
| 块节点 / 页面块 | **不支持**；页面 codec 在写入前报 `DOCUMENT-PAGE-INCOMPATIBLE` | 支持；块是一等节点 | §2.1.1、`DOCUMENT-BLOCK-CAPABLE-P` |
| 根级 text-run 内位置 | 支持（`0 ≤ offset ≤ 长度`） | 支持（同一拆分规则） | §2.4；`eikonal.document/tests` protocol/gap |
| 嵌套容器路径（块内位置） | **不支持**；没有块，嵌套路径按边界错误拒绝 | 支持同一容器内的嵌套路径；跨容器由结构命令重建 | §2.4；`code/document/test/nested-edit.lisp` |
| 嵌套 annotation | **不支持**；text-buffer 显式拒绝（decorations 只投影根级行/列） | 支持；注解随编辑映射并重定基 | §2.6；`annotation-spans.lisp`、`nested-edit.lisp` |
| 跨容器文本编辑 | **不适用**（没有块容器）；根级文本编辑支持 | 直接原语**拒绝**跨容器；结构命令按块重建 | §2.4；`nested-edit.lisp` |
| fragment | 根级 fragment 支持；无块内嵌套 fragment | 根级与单块内嵌套 fragment 支持；根级整块 fragment 丢弃块内注解（显式策略） | §2.4/§2.5；`root-block-fragment-drops-inner-annotations` |
| 事务 / undo / redo | 支持 | 支持 | §2.7；`eikonal.document/tests` protocol |
| annotation revision 语义 | 视图状态：不前进 revision；`add-decoration` 推进 `decoration-change-serial` | 内容：注解写入/undo/redo 前进 revision | §2.8；`dev/probes/in1-annotation-revision.lisp` |

表中的“不支持”都是明确拒绝或协议边界，不允许调用方按另一后端行为静默降级。

### 2.2 节点

节点类型：

| 类型 | 内容 |
| :--- | :--- |
| `text-run` | 一段字符；属性（`:bold` / `:italic` / `:code` / `:strikethrough` / `:script` / `:text-style` / `:ink` / `:background-ink`）挂在节点 attrs 上。`:script` 取 `:super` / `:sub`：正文上下标，排版时缩到 0.7 倍并按 0.35 / 0.15 em 抬升/下沉 |
| `line-break` | 换行 |
| `inline-object` | 一个行内对象（公式、图片、链接等），内部由 `node-object` 持有 |
| `block` | 块级内容（标题、列表、引用、代码块、表格/行/单元格……），有 `block-kind`、children、attrs；块是一等节点（聊天/Markdown 已迁到块节点，见 UD1） |

节点协议：`node-kind` / `node-children` / `node-text` / `node-object` /
`node-attributes` / `node-with-attributes` / `node-equal` / `node-plain-text`。
`slice-nodes` 复制节点。编辑位置是 `(节点索引, run 内偏移)` 的缝隙；run 内
插入/删除由 **document 层**拆分 run（`simple-document-edit.lisp`），调用方只给
位置，不自己算「拆成 prefix/suffix」——那是 11-19 收口前的做法。

### 2.3 对象 kind

| kind | 类/来源 | 说明 |
| :--- | :--- | :--- |
| `:plain-text` | `text-run` 无视觉属性 | core |
| `:rich-text` | `rich-text-object` 或带属性的 `text-run` | core |
| `:placeholder` | `placeholder-object` | core 占位：缺 provider / 未登记操作符 / 运行时失败 |
| `:foreign` | `foreign-object`（`placeholder-object` 的兼容子类） | EF1 前的缺包占位名 |
| `:math-formula` | `formula`（core math 子系统） | 子系统注册 |
| `:link` | `hyperlink-object`（core 的 `eikonal.hyperlink`） | core 注册 |
| `:image` | `image-object`（core eikonal.image 子系统） | 子系统注册 |

core 只定义 `rich-text-object` 这个 marker；math/image 的类由各自子系统定义，并在加载时
调用 `register-document-object-kind` 登记自己的 kind。`document-object-kind` 给代码
一个不依赖扩展包的共同词汇。额外的内省字段走 `document-object-details`
（默认 NIL）：对象自己返回 plist，platform 的节点摘要把它并进去，core 不按包名探测。

Markdown 等语法包也不直接依赖对象插件：它把 `$...$` / 图片 / 链接的 payload 交给
`call-inline-resolver`，插件在加载时用 `register-inline-resolver` 注册；
`inline-resolver-context` 携带相对路径的 `:base-directory`。

### 2.4 位置与区间

- 位置是**缝隙**：`(节点索引, run 内偏移)` 表示「第 INDEX 个节点里第 OFFSET 个字符
  **之前**」。文本 run 的 OFFSET 满足 `0 <= OFFSET <= 长度`（等于长度 = run 末尾
  之后，注解的末端会这样写；编辑原语仍把它折到下一个节点的 `0`）；其余节点只能是 0。
- run 的末尾写成下一个节点的 `(索引+1, 0)`，于是同一个缝隙只有一种写法，切片和注解
  定位没有歧义。
- 区间是半开 `[start, end)`；`document-range` + `make-document-range`。
- **对象内部坐标（2026-11-23）**：位置还可带可选的 `internal`（非负整数向量）。
  core 只把它纳入相等/排序，不解释每段含义；公式用它表达子式内部位置。带 `internal`
  的 inline-object 位置是合法的，不再一律报 boundary error。
- 编辑后位置/区间的平移由 `map-position-after-insertion` 等函数处理。
- **已实现（UD1 Stage 1）**：位置是**路径 + offset**，路径从根到容器逐层取 child
  index。扁平 `(index . offset)` 只作构造兼容；长度 1 的路径保持兼容。
- **GUI 查询按路径**：`layout-line-edge-path-at`、
  `layout-line-next-row-start-path` 回答 path+offset；光标/命中/移动走
  `layout-content-lines` + `layout-stop-geometry` / `layout-gap-at-pixel`，
  不再有扁平/路径两套 caret 几何（CM3，2026-12-10）。
- **document 原语的边界（D3 + DP1.1，2026-12-08 复核）**：
  - `DOCUMENT-INSERT` / `DOCUMENT-DELETE` / `DOCUMENT-REPLACE` 接受**根级**边界，
    或**同一容器内**的嵌套范围（CM3 T4）：端点可在 run 内（拆 prefix/suffix），
    容器重建、祖先链克隆后用一次 `DOCUMENT-SWAP-NODE` 落盘，撤销仍是一条顶层
    `:replace`。跨容器仍是结构命令，文本编辑原语报 `DOCUMENT-BOUNDARY-ERROR`；
    `TEXT-BUFFER` / `TEXT-DOCUMENT` 的嵌套路径照旧拒绝。会话层对整节点同容器
    区间直接交给 document，run 内部的 tree codec 仍保留
    （`code/base/document-session-tree.lisp`）；版面用 box 自己的 `PATH`。
  - `DOCUMENT-FRAGMENT` 与 `DOCUMENT-ADD-ANNOTATION` **接受嵌套路径**：端点必须
    是文档里的 gap（`TEXT-RUN` 允许 `0 <= offset <= 长度`，其余节点 offset 0），
    越界仍是 `DOCUMENT-BOUNDARY-ERROR`。块内范围取 fragment 时，切的是**该块的
    孩子序列**，注解随之重定基到 fragment 自己的坐标；fragment 若把某个块当成一个
    节点（根级取整块），块内注解无法表示，取片段时会被**丢掉**，不会写出非法的
    块内偏移。
    测试：`code/document/test/protocol.lisp` 的
    `root-block-fragment-drops-inner-annotations` 锁定“整块丢弃、嵌套保留”。
  - `TEXT-BUFFER` 的 `DOCUMENT-ADD-ANNOTATION` 仍只接受根级（它投影到行/列），
    嵌套路径显式报 `DOCUMENT-BOUNDARY-ERROR`。

#### 2.4.1 缝隙代数（CM3 T1，2026-12-10）

位置合法性只有**一个**判定：`DOCUMENT-POSITION-VALID-P`（任意深度）。所有别的
检查都委托它，不再各写一套：

| 入口 | 规则 |
| :--- | :--- |
| `DOCUMENT-POSITION-FROM-PATH` | 构造后问同一个判定，非法报 `DOCUMENT-BOUNDARY-ERROR` |
| `DOCUMENT-ADD-ANNOTATION` / `CHECK-ANNOTATION-SPAN` | 两个端点都问它 |
| `FRAGMENT` 的 `CHECK-SLICE-POSITION` | 问 `DOCUMENT-POSITION-VALID-IN-NODES-P`（同一个判定，根级平铺版） |
| 编辑原语 `%EDIT-POSITION` | 先问它，再要求两个端点同容器（根级或同一父容器内的嵌套，CM3 T4） |

唯一的**规范写法**是 `DOCUMENT-POSITION-CANONICAL`：把 run 末尾 `(path, len)` 折成
`(path last+1, 0)`；幂等，非法输入显式报错。`DOCUMENT-POSITION-GAP-P` 是「合法且已
规范」的别名。

移动与内容查询各只有一个入口：

- `POSITION=` 比较**拼法**（热路径，不折）；判断两个拼法是否是同一个缝隙用
  `POSITION-SAME-GAP-P`（两边都过 `DOCUMENT-POSITION-CANONICAL`）。写入入口只存
  规范拼法。
- `DOCUMENT-GAP-PREV` 返回严格不同的前一个缝隙（run-end 折成当前缝隙时再退一格）；
  空文本 run 在 document 构造/插入时递归删除。
- `DOCUMENT-GAP-PREV` / `DOCUMENT-GAP-NEXT`：按文档顺序在**caret 缝隙**之间走。
  caret 缝隙 = 文字 run 的每个字符位、对象/换行节点、**容器尾隙**、根尾隙；
  块节点自己的位置是合法的选区/命令端点，但**不是** caret 缝隙（光标规范写法会把它
  折进第一个叶子缝隙，见 CM3 §1.1）。从块位置向右进入它的第一个叶子缝隙/空块的
  内侧尾隙；从容器尾隙向右才走出容器（父层「块之后」的缝隙是另一个结构点）。
- `DOCUMENT-GAP-ATOMS`：缝隙左右最近的**内容原子**（`:text` 带 path/offset/character、
  `:object`、`:line-break`），结构性点跳过。删除/复制/诊断共用。
- `DOCUMENT-GAP-CONTAINER`：缝隙停在哪个容器（`:inside-run` / `:between`）与本地槽位。

不变量（`code/document/test/gap.lisp` 对纯文本/对象/换行/嵌套块/空块/空文档枚举
全部缝隙）：合法性与规范写法、`position<` 全序、相邻缝隙 prev/next 互逆、run 末尾
两种写法邻居一致、左右原子与 prev/next 一致、容器 kind/槽位正确。

#### 2.4.2 同容器嵌套编辑（CM3 T4，2026-12-10）

`DOCUMENT-INSERT` / `-DELETE` / `-REPLACE` 的嵌套范围要求两个端点在同一容器
（`DOCUMENT-POSITION-SAME-CONTAINER-P`）。实现分三步：

1. 在容器内做「先删后插」：文字段拆成 prefix/suffix，跨 run 时把受影响的 run
   拼成一个局部节点序列；
2. 逐层克隆容器到顶层，保持属性与未受影响的兄弟节点身份；
3. 用一次 `DOCUMENT-SWAP-NODE` 换掉顶层节点，所以 undo/redo 看到的是一个
   `:replace`，不是「删一次 + 插一次」。

注解按同一局部规则重映射：前缀/后缀平移，被删段折到插入点，容器外注解不动。
跨容器（块首/块尾、两个块之间）不是文本编辑，显式报 `DOCUMENT-BOUNDARY-ERROR`；
块合并留给结构命令。纯层测试见 `code/document/test/nested-edit.lisp`。

#### 2.4.3 内容文本与渲染文本（CM3 T5，2026-12-10）

两个投影不能混用：

- **内容文本**（`DOCUMENT-PLAIN-TEXT` / `DOCUMENT-CHARACTER-COUNT` /
  `NODE-PLAIN-TEXT`）：文档「是什么」。文字 + 换行，行内对象不占字符；公式和
  图片的 `DOCUMENT-OBJECT-PLAIN-TEXT` 是空串。编辑命令、字符计数、位置换算用它。
- **渲染文本**（`DOCUMENT-RENDERED-TEXT` / `NODE-RENDERED-TEXT`）：读者「看到
  什么」。每个行内对象用 `DOCUMENT-OBJECT-DISPLAY-TEXT`（默认等于 plain；公式是
  `$…$` / `\[…\]`，图片是 alt/文件名，链接是 label，占位是源码形式）。
  TOC/锚点/导出标题和 Markdown 纯文本指纹用它。

isearch 在较小的 tree document（≤256 KiB）上匹配渲染文本：每个渲染字符带一个
起止文档位置，对象内部的字符映射到对象起点和对象之后的缝隙，所以命中公式/图片
会选中整个对象；更大的文档仍走分块 plain 扫描。

### 2.5 Fragment

`document-fragment` 是不可变的「连续节点 + 相对注解」快照：

- `document-fragment-nodes` / `-annotations` / `-plain-text` / `-origins`；
- `fragment-concatenate` 拼片段；
- kill-ring 存 fragment；粘贴 = 节点变 item，注解变 decoration。
- 片段必须在删除之前取：删除之后正文和 decorations 都已动过，原区间不再存在。
- 富文本的 `:PRESENTATION` 必须重造（`DOCUMENT-DECORATION-OBJECT`），不能共享源对象。

### 2.6 Annotation

annotation 是「文档范围内的属性」，与 Emacs text properties 类似：

- `annotation-start` / `-end` / `-attributes` / `make-annotation`；
- `annotation-covers-p` / `annotation-attributes-at` / `annotation-empty-p`；
- annotation 是半开 `start, end)`；`document-add-annotation` 拒绝零长度 span
  （`start >= end`），两个后端一致；
- `document-add-annotation` / `document-clear-annotations` 本身就是一个事务：
  调用方不包事务也会前进 revision（buffer 的 annotation 不改内容 revision，只通知
  一次）、通知 listener、进 undo/redo；清空本来为空的 annotation 是空操作；
- `document-annotations` 是唯一的 span 存储；text-buffer 的 decorations 是它的
  (行, 列) 投影。`add-decoration` 等写入口直接改 annotation 存储（不写撤销、不前进
  revision），内容编辑后由 `text-document-edit` 的映射规则重建 annotation 列表；
- 只有扩展认领的 `:PRESENTATION` 注解是文档内容；语法颜色、诊断等是视图状态，
  不写进页面。

### 2.7 Transaction 与 Undo

- `with-document-transaction` / `with-document-command-transaction`：一次编辑或一条命令
  一个事务，记录逆操作、变更通知与回滚。
- `SIMPLE-DOCUMENT` 的所有编辑走事务；缓冲区也支持显式事务。
- 空编辑是空操作：空 insert（含只有空 text-run 的节点表）、空区间 delete、空区间+
  空节点的 replace 都不开事务、不前进 revision、不通知、不进 undo，也不清 redo。
- 命令级事务把 document 的原始编辑（insert/delete/replace、注解）的逆操作记进同一个
  事务；成功提交，**出错也提交已完成部分**（`COMMIT-ON-ERROR`），保证部分编辑仍可撤销。
- 与节点编辑并列的另一种 edit 是**原地对象编辑**（`document-object-edit`）：它记
  revert/redo 闭包而不是节点下标。`NOTE-DOCUMENT-OBJECT-EDIT` 的 `:key` 把连续键入
  合并成一条撤销，`NODE-INDEX` 让段落缓存只失效该节点；NIL revert/redo 是“只失效
  缓存、不记编辑”的 cache-only 形态。对象本身 EQ 不变，节点表看不出盒已变，所以
  不能只靠 revision 判断。
- **命令写路径**（含 `:INSERT-NODES` 的粘贴）先过 `SESSION-EDIT` 的只读 / mode 可编辑
  门；`:INSERT-NODES` 只跳过逐节点能力，不跳过只读。粘贴的正文与注解在同一事务里，
  `C-_` 一次撤掉两者。撤销在只读页仍允许（回退不是新写），重做与 tree 存盘拒绝；
  `document-editor-*` 兼容原语已走 `session-edit` / `session-undo` /
  `session-redo`，结构命令的直接节点交换也先过 `ensure-document-editable`
  （DF1.4d）。
- 连续打字的命令在 document 撤销栈里合并；两个打字命令（`COM-INSERT-ITEM` /
  `COM-DOCUMENT-EDITOR-INSERT`）都算，换行不算。`C-_` / `C-?` 只走
  `DOCUMENT-UNDO` / `REDO`（没有第二套历史）。
- 事务同时记下产生它的 session 的光标（`DOCUMENT-TRANSACTION-CARET-BEFORE` /
  `-AFTER`，取第一条编辑前与最后一条编辑后）；`session-undo` / `session-redo`
  完成后把光标放回对应位置。文本编辑的 edit 只记节点下标，恢复不出字符级位置，
  所以光标必须随事务存。
- 撤销归属记在 **document 事务**上（`DOCUMENT-TRANSACTION-OWNER`），不是每 session
  一个本地栈：`session-undo` 只在全局撤销栈顶那条事务属于本 session 时撤销，否则返回
  NIL、正文不变。别的窗格之后编辑过时，本窗格不能越过它回退。连续打字合并时保留最早
  那条事务，归属不变；一条命令里多次 `SESSION-EDIT` 仍然只产生一个条目。
  （旧实现是每 session 压一个本地栈；一条命令里多次编辑会把同一事务压多次，之后
  撤销会被永远对不上的旧条目卡住。）
- **监听者契约**：变更监听者抛错**不会**让编辑失败（事务已提交、撤销条目已落下，
  再往外抛只会让调用方以为「没改成」）；错误报到 `*ERROR-OUTPUT*`，其余监听者照常
  收到通知。监听者里重入撤销/开事务会 signal `document-transaction-error`，同样被
  忽略并报告。审计：`check-document-transaction` 的「监听者契约」一节。
- 命令外的直接编辑由 document 自己开事务并记一条撤销；跨缓冲区编辑仍被拒绝
  （单文档事务是永久边界）。
- **事务上下文是一个值（TX1）**：`*DOCUMENT-CONTEXT*` 持有事务、事务栈、内容快照、
  命令合并开关、`strict-p`、`undo-recording-p`、owner 与创建线程；严格/undo 配置在
  事务创建时复制进去，事务里不再随全局变动。挂起
  （`CALL-WITH-DOCUMENT-TRANSACTION-SUSPENDED`）就是换成空 context：里面
  `DOCUMENT-TRANSACTION-DEPTH` 是 0，外层恢复后深度不变。
- **线程归属**：context 记创建线程；strict 模式下把同一个 context 带到别的线程编辑
  报 `THREAD-OWNERSHIP-ERROR`，非 strict 只在第一次 `warn`。document 编辑应留在
  创建它的线程。GUI 入口另记 `*EDITOR-THREAD*`：`SESSION-EDIT` / `EXECUTE-COMMAND`
  先过 `CHECK-EDITOR-THREAD`（没有记录时第一次调用认领当前线程；strict 跨线程报
  同一个 `THREAD-OWNERSHIP-ERROR`，平时首次 warn）。
- **提交失败不掩盖原始错误（TX1.4）**：`COMMIT-ON-ERROR` 路径上提交自己 signal 时，
  `DOCUMENT-COMMIT-ERROR` 同时带 `:ORIGINAL` 与 `:COMMIT-ERROR` 两个条件。

### 2.8 缓存键：revision、edit-epoch 与对象指纹

两组计数器都在 document 上，语义不同（定义见 §2.1）：

| 计数 | 何时前进 | 用途 |
| :--- | :--- | :--- |
| `document-revision` | 事务**提交**时 | 对外的内容版本：CAS（`editor-edit` 的 `expect-revision`）、落盘/自动保存、自省快照 |
| `document-edit-epoch` | 每记录一次编辑就前进（事务内也动） | 绘制与派生视图的缓存键：版面、排版、窗口自动重画 |
| `document-object-edit-epoch` | 原地对象编辑时（`NOTE-DOCUMENT-OBJECT-EDIT`） | 含行内对象的段落缓存：对象 EQ 不变，节点表看不出盒已变 |
| `document-object-node-revision` | 按节点（EQ）递增 | 知道是哪个节点时只失效该段；不知道节点才退回文档级 object epoch |

**规则**：画图/派生视图看 edit-epoch；含行内对象的段落额外看对象指纹；其余看
revision。事务里的编辑在提交前 revision 不动，用 revision 当绘制缓存键就会画旧版面
（`1731600e` 的输入框 bug）。

`document-window` 的自动重画 tick 用 epoch（2026-11-10，Q2-A2）：命令体里的事务内
编辑也要跟随。原 `check-document-window` 的回归检查已随 2026-11-23 门禁收缩退役。

**执行**：`dev/probes/revision-keys.sexp` 是 `code/` 里 `document-revision` 使用点的
分类表（`:rev` / `:epoch` / `:test`）。`check-revision-keys` 已于 2026-11-23 随门禁收缩
退役，不再强制新增使用点登记。
**它不覆盖后两个对象计数**：对象编辑的失效由排版/公式审计
（`code/typesetting/test/incremental.lisp` 与 MI1 相关测试）覆盖。

**边界**：改 `text-buffer` 的 decorations 只通知、不动内容 revision
（`document-annotation-change-bumps-revision-p` 返回 NIL），所以这类注解不进 revision；
`simple-document` / tree document 的注解写入在提交时会走 `note-document-change` 并前进
revision。版面缓存另加注解指纹（`annotation-key`），不靠这些计数。
测试：`dev/probes/in1-annotation-revision.lisp` 覆盖 simple/text-buffer 的
revision/undo/redo 差异，以及 text-buffer `add-decoration` 推进
`decoration-change-serial`。

## 3. Kill ring

- 条目是 `document-fragment` + 纯文本投影 + 来源（源缓冲区、模式、位置、文件路径）。
- `C-w` / `M-w` / `C-y` / `M-y`；连续 `C-k` / `M-d` 接成同一条。
- `C-c C-y` 打开查看器，点来源跳回原缓冲区/模式/位置。
- 系统剪贴板仍只走纯文本；`C-M-y` 把系统剪贴板的纯文本粘到**当前编辑面**（tree / buffer 都走
  session，只读面拒绝），`C-y` 在环里没有「别处刚复制」的文本时也优先用系统剪贴板（2026-11-17）。
- `C-y` 的片段粘贴保留节点与注解：tree backend 按 `session-edit` 返回的插入路径/偏移
  平移注解，run 内与行尾插入都不再贴到行首；插入与注解同一事务，`C-_` 一次撤。

## 4. GUI / Renderer

- `node-metrics` / `render-node` 注册表：`text-run`、`line-break`、`inline-object`、
  `block` 由 core 提供方法，包给新节点类加方法。
- `render-text` / `render-inline-object` 是编辑区与 document 视图共用的绘制原语。
- `paint-typeset-layout` 把 `eikonal.typesetting` 的 layout 画到流上；盒已带几何，
  绘制不再回头度量，样式按 annotation span 生效。
- 只读 **document 窗口**（`M-x show-document-window`）：源是缓冲区引用或 builder，
  不复制正文；带逐像素滚动。
- 帮助、聊天都走 document 视图；包列表默认是只读 document session（`package-document-table`；
  行级标记仍作用于同一个 `*Packages*` 缓冲区，`PACKAGE-MENU-SHOW-LINE` 是行视图 fallback），
  聊天显示层复用上一版富文本/折叠外观，旧的分页视图已经删除。

## 5. 目标代码结构

```
code/document/        eikonal.document：协议 + simple-document + transaction/undo
code/base/
  text-document.lisp      行级正文 + 行索引（text-buffer 的存储）
  text-buffer.lisp        buffer 元数据 + mode + document cursor 的 site
  decorations.lisp        annotations 的 (行, 列) 投影与变更通知（不是存储）
  kill-ring.lisp          fragment 环 + 来源
code/gui/clim-esa/base/
  renderer.lisp           node-metrics / render-node / 绘制原语
code/typesetting/       eikonal.typesetting：盒、断行、布局、查询
  document.lisp           只读 document 窗格
code/rich-text/                                     富文本核心
code/eikon/ + code/math/                            eikon/math/image/sketch（core 内置）
../eikonal.markdown/                                Markdown 可选包
```

原则：document 层不认识 CLIM；base 只做适配（Cluffer 已删）；GUI 只投影；扩展用
公共 API 或 document 协议。

## 6. 迁移状态

| Phase | 内容 | 状态 |
| :--- | :--- | :--- |
| 0 | 协议（node/document/position/range/fragment/annotation） | ✅ 2026-10-23 |
| 1 | fragment + kill-ring | ✅ 2026-10-23 |
| 2 | annotation 与页面序列化 | ✅ 2026-10-23 |
| 3 | renderer / typeset layout / document 窗口 | ✅ 2026-10-25（T8 起 surface 只走 typeset） |
| 4 | transaction + document undo | ✅ 2026-10-25 |
| 5 | 聊天 message-node + API v2 + 帮助/聊天 document view | ✅ 2026-10-25 |

收口情况（目标 A 的阶段与出口见 [document-contract.md](document-contract.md) §5）：

- 块内位置已收成 document 路径（`path + offset`），见 UD1 Stage 1；
- 聊天面板的折叠/选择已统一成 `(消息下标 . 偏移)`，不再用半整数屏幕行；
- Markdown 的 `blocks` / `source` 权威已删（UD1 Stage 2）：`markdown-document` 只剩
  渲染投影，序列化走树 + canonical writer（source 模式则直接以文本为真相）；
- Markdown 的行级 decoration 仍是派生 view cache，不是第二份真相；软换行仍是行粒度
  （永久边界；DS1 之后不再绑定 Cluffer）。

## 7. 风险与不做

1. **性能**：不要 per-character node；默认 text-run，块级/行内对象才独立节点。
2. **行模型**：跨行块结构需要 block node；不要把表格硬塞进行。
3. **两套真相**：annotation 与节点属性只能有一个权威；decorations 是 annotations 的
   投影，不是第二份存储或第二份内容属性（见 document-contract.md §3）。
4. **undo 语义**：document 事务是唯一主路径（Cluffer 旧 undo 已删），不能双重记录。
5. **GUI 状态膨胀**：折叠、光标、滚动、焦点明确排除在 document 外。
6. **不做**：per-character 节点、沙箱；存储换节点（目标 D）已由 DS1 P4 实施完成
   （[document-contract.md](document-contract.md) §6.1）；结构块仍是一等节点（UD1），
   两者不冲突。

### 7.1 能力边界决定（DF1.5，2026-12-15）

以下四项是明确的当前边界，不是待办；需要时另开 design 任务，不靠局部补丁
把旧模型改成第二套状态。

1. **同一 view 多光标同时编辑：不支持。** 当前每个 view/session 只有一份 active
   focus cursor 和一条 active binding；需要多光标时先设计每 cursor 的
   binding、selection、goal、undo 归属，再另开任务。
2. **跨 buffer 事务：保持永久边界。** document 事务与撤销以单个 document 为界；
   不承诺一条事务或一条 undo 同时回滚多个 buffer。跨 buffer 操作由上层拆成各
   document 的事务/撤销项。
3. **协同/多线程写：不支持。** 当前是单线程 frame/editor 归属；没有 CRDT，也不
   允许多个线程直接写同一 document/session。后台线程的命令必须 marshal 到
   frame 线程（`execute-frame-command` 或队列）。
4. **跨 frame manager / 全局 history：保持 per-frame。** back/forward 与命令
   history 不做跨 frame 单例；生命周期、焦点和撤销边界先各自闭合，需要时再设计。

## 8. 相关文档

- model-and-interaction.md：统一词汇/所有权/跨主题不变量
- tables.md：表格节点、单元格规则与导航
- math-mode.md：公式对象/公式树/结构光标
- [caret.md](caret.md)：光标格与移动
- [architecture.md](architecture.md)：分层与关键决策
- [caret.md](caret.md)：光标的 cell/移动/绘制设计（位置的语义以本文为准，不复制）
- README.md：当前能力与缺口
- rich-text.md：decorations / segment / 行内对象
- ../dev/checks/：document 相关检查
