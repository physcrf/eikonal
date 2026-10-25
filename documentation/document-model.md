# eikonal 文档模型（Document Model）

> 2026-10-25。**Phase 0–5 已实现**（编辑区仍按 Cluffer 行画，是过渡；
> Phase 5 的聊天 document 投影与帮助/聊天默认 document view 已落地；聊天的显示行
> 复用上一版富文本排版，剩下的是 document 面板折叠/选择与编辑器
> Markdown 行级样式的打磨）。
> `eikonal.document`
> 已有 node/position/range/annotation/fragment 协议与 `simple-document`；`standard-buffer`
> 实现了节点与位置的投影，并且**可写**（插入/删除/替换都落到 Cluffer 编辑）；
> 注解同样可读可写（decorations 是注解协议的过渡实现）；
> kill ring 存 `document-fragment`；`.eik` 从 document 层（节点 + 注解）序列化，
> 富文本样式/链接、公式与图片都能往返。
>
> 与 [design.md](design.md) 的关系：design.md 描述当前架构与近期路线，本文是它下面
> 一层的**目标模型**。两者冲突时，以本文的目标模型为准，但迁移必须保持现有测试通过。
> 落地进度见 [local-progress.md](local-progress.md) §2；审计项数以
> `dev/audits/` 脚本现跑输出为准，本文不再硬编码。

## 0. 一句话

**document 是唯一的持久对象：一个连续的 Lisp 节点序列。GUI 只是按规则把它投影出来；
面板上的操作是按规则修改这些节点。**

kill-ring 因此天然应该存 `document-fragment`（连续节点 + 注解），而不是字符串。

## 1. 核心主张与不变量

### 1.1 三层

| 层 | 职责 | 不做什么 |
| --- | --- | --- |
| **Document** | 持久的节点序列、属性、顺序、事务 | 不存光标、滚动、折叠、焦点 |
| **View** | 把 document 按规则画出来：布局、renderer、面板 | 不拥有正文，不直接改 document |
| **Controller** | 命令/键绑定/事务：插入、删除、复制、粘贴、折叠 | 不自己画像素，不维护第二份正文 |

Derived/Cache 单独一层：语法分析、Markdown 渲染、布局测量、搜索索引。它们由 document
的变更通知失效，不能成为第二真相。

### 1.2 不变量

1. **Document 是唯一内容真相。** View、缓存、面板都不能持有正文的独立副本。
2. **View state 不进 document。** 光标、选区、滚动、折叠展开、焦点、窗口位置都是
   “谁在看”的状态，不是文档内容。
3. **所有编辑是事务。** 插入/删除/替换走 `with-document-transaction`；撤销、剪贴板、
   插件、变更通知都挂在这条路径上。
4. **内置对象类型固定，节点类型开放。** document 层内置五种 Lisp 对象：
   纯文本、富文本、数学公式、链接、图片；`document-object-kind` 是共同词汇，
   具体类可以由扩展提供（富文本/公式/图片），链接对象直接内置。
5. **序列化是 `.eik`。** 纯文本是只有 text-run / line-break 的退化 document；
   Markdown 是文本 + 注解/模式的投影，不是另一套文档模型。
6. **迁移期允许适配。** 现有 Cluffer 缓冲区与 decorations 先适配成 document 协议，
   不要求一次性删除。

## 2. 模型

### 2.1 Document 与 Buffer

- `document`：持久的节点序列，有 revision/change 通知。
- `buffer`：一个编辑会话/句柄，指向 document，并附带模式、撤销上下文等。
- 第一阶段可以让 `standard-buffer` 实现 document 协议，`buffer` 继续存在；
  等命令层稳定后再把“buffer = document + session”写死。

这样不会为了改名把编辑命令全部推翻。

### 2.2 节点

```lisp
(defgeneric node-kind (node))
(defgeneric node-children (node))       ; 块级节点用；文本 run 返回 NIL
(defgeneric node-text (node))           ; 可选：文本 run 的字符串
(defgeneric node-attributes (node))     ; plist：样式、链接、presentation……
```

建议的第一批节点：

| 节点 | 内容 | 说明 |
| --- | --- | --- |
| `text-run` | 一个字符串 | 序列粒度是 run，不是每个字符一个 node |
| `line-break` | 无 | 段落/换行边界 |
| `inline-object` | 任意实现行内对象协议的对象 | 公式、图片、富文本片段 |
| `block` | 子节点序列 + 块类型 | 列表、引用、表格等以后加 |

字符仍然是 Lisp 对象，但**不要 per-character node**：那会让布局、搜索、撤销都变慢。
需要精确到字符时，用 run 内偏移。

### 2.3 内置对象

| 对象 | 类 | kind |
| --- | --- | --- |
| 纯文本 | `text-run` | `:plain-text` |
| 富文本 | 带样式属性的 `text-run`，或 `eikonal.rich-text:rich-text`（继承 `rich-text-object`） | `:rich-text` |
| 数学公式 | `eikonal.math:formula`（继承 `math-formula-object`） | `:math-formula` |
| 链接 | `link-object` + `make-link` | `:link` |
| 图片 | `eikonal.image:image-object`（继承 `image-object`） | `:image` |

链接是 document 层直接提供的对象（label/url/title），`make-link-node` 把它包成
`inline-object`；`make-load-form` 让 `.eik` 能直接写回（审计含链接对象往返）。
Markdown 的简单链接在 document 投影里也落成 `link-object`。

数学公式的内置表示接受 **Lisp 数学表达式**（`$ (= x 1) $` 这种）；TeX/LaTeX
解析**不做进核心**，以后作为扩展提供（扩展可以注册 Markdown resolver，或把
TeX 解析成同样的数学表达式/公式对象）。其余三类由扩展提供具体
类，但都继承 document 层的内置 marker class，因此 `document-object-kind` 不依赖
扩展包就能回答；扩展只负责测量、绘制和编辑。

### 2.4 位置与区间

```lisp
(defstruct document-position
  (node-index 0)
  (offset 0))          ; run 内字符偏移

(defstruct document-range
  start end)
```

不要只存字符偏移：节点插入/删除后字符偏移会漂，节点索引 + 偏移更稳。选区、光标、
命中测试都走这一套。

### 2.5 Fragment

```lisp
(defstruct document-fragment
  nodes          ; 连续的节点序列（快照）
  annotations    ; 相对该片段的 span
  plain-text     ; 系统剪贴板/搜索用的投影
  origins)       ; 可选的来源记录（kill 时由编辑器填，document 层不解释）
```

fragment 是 kill-ring、复制粘贴、拖放、插件间交换内容的通用单位。`origins` 只给
「这段从哪来」用；切片/拼接/粘贴不改节点，拼接时来源按片段顺序合并。

### 2.6 Annotation

过渡期保留现有 decorations 的语义，但换成一个协议：

```lisp
(defstruct annotation
  start          ; document-position
  end            ; document-position
  attributes)    ; (:text-style ... :ink ... :presentation ...)
```

规则：

- 新的覆盖旧的（和现在一样）；
- 文本编辑时由 document 层统一平移；
- renderer 只读 annotation，不自己维护样式表；
- 长期可把稳定的属性并进节点，但 annotation 仍然适合“链接、拼写、诊断”这类覆盖层。

**现状（2026-10-25，Phase 2）**：`decorations` 就是注解协议的过渡实现。缓冲区回答
`DOCUMENT-ANNOTATIONS` / `DOCUMENT-ADD-ANNOTATION` / `DOCUMENT-CLEAR-ANNOTATIONS`：
读是把 decoration 换算成 document position，写是反方向换算回 `(行,列)` 再落成
decoration。节点那一半也已可写（`DOCUMENT-INSERT` / `-DELETE` / `-REPLACE` 落到
Cluffer 编辑）；只有带 `:PRESENTATION` 且扩展认领
（`DOCUMENT-DECORATION-PRESENTATION-P`）的注解属于文档内容，会进 `.eik`；
其余（语法高亮、诊断）是视图状态。

### 2.7 Transaction 与 Undo

```lisp
(with-document-transaction (document)
  ...)
```

事务记录：

- 插入/删除/替换的逆操作；
- 受影响的 annotation 变化；
- 变更范围（用于精确重绘/缓存失效）；
- 命令边界（一条命令一组）。

缓冲区上的编辑由命令级事务在 Cluffer 四个原始编辑上记录逆操作；document 撤销栈优先，
没有 document 历史时回落到 Cluffer。`SIMPLE-DOCUMENT` 的 undo 历史本身在 document 上。

**现状（2026-10-25）**：`SIMPLE-DOCUMENT` 的插入/删除/替换已经全部走
事务（`code/document/transaction.lisp` + `undo.lisp`）：

- 事务记录按**节点索引**的逆操作（插入的节点、删掉的节点），因此撤销/重做不用复制整篇
  文档；嵌套事务并进外层，一条命令仍是一个撤销步；
- 一次事务只前进一步 revision、只通知监听者一次；出错回滚正文、注解与 revision；
- 撤销/重做历史挂在 document 上，有 `+DOCUMENT-UNDO-LIMIT+`，新编辑清掉重做栈；
- **注解用事务开始时的快照恢复**：删除正文时跨过它的 span 已经被装饰算术剪掉，反向插入
  文本不会把它带回来；快照能恢复，但「事务之后新加的注解」会被一起回退。这是本阶段的
  已知取舍，注解级历史留给后续。

编辑区的缓冲区**删除命令与打字都已经走这条写路径**：`COM-DELETE` 按区间调
`DOCUMENT-DELETE`，`COM-INSERT-ITEM` / `COM-OPEN-LINE` 把字符/换行包成节点调
`DOCUMENT-INSERT`（装饰按 document 的字符串插入映射平移，与粘贴同一条规则）。
`INSERT-DOCUMENT`（`.eik`/对象插入，含公式/图片/富文本）、`INSERT-CHARACTERS`（帮助、
编辑工具）与补全替换也都改走 `INSERT-NODES-AT-CURSOR` → 节点/`DOCUMENT-REPLACE`；
帮助/重读文件用的整块清空改走 `ERASE-BUFFER-DOCUMENT`；`delete-indentation`、删尾随
空白、`fixup-whitespace` 与 `yank-pop` 的删除也走 document 层。还剩表达式结构变换/
transpose、`extract-as-function` 与编辑器工具的**多行**局部替换还直接驱动
text.editing（单行与对象缓冲区的替换已走 `DOCUMENT-REPLACE`）。命令事务在 Cluffer 的
四个原始编辑上记录逆操作，所以这些旧写路径也照样被撤销；Phase 4 的验收「所有编辑走
事务」由**命令级事务**兜住。

## 3. Kill ring

**已实现（2026-10-23；来源 2026-10-25）。** 环里直接存 `document-fragment`，没有再包一层
`kill-ring-entry`：片段自己的 `plain-text` 就是投影，拷问一次即可。

```lisp
(defvar *kill-ring* '())   ; 元素是 document-fragment，最新的在前
```

- `C-w`/`M-w`：**删除/复制之前**先用区间取 `buffer-fragment`，快照节点与 annotations。
  剪切命令按单位算出区间（`deletion-range`：区域用 point/mark，其余单位用 `move` 的
  词法范围；`semi-line` 在行首/行尾按「挪一个 item」处理换行）。
- `C-y`：`base:insert-fragment` 把片段插在点上 —— 文本逐字变成字符、换行变
  `#\Newline`、行内对象还是那个对象；注解按片段坐标换算成缓冲区 (行,列) 落成
  decorations。目标缓冲区原有的 decorations 走
  `adjust-decorations-for-string-insertion`（用一个「一个 item 一个字符」的形状串）。
- `M-y`：删上一次插入的片段范围，再插下一条。
- 连续 kill：`fragment-concatenate` 拼接节点，注解按节点数平移，来源按片段顺序追加，
  不是拼接字符串。
- **来源**：从缓冲区 kill 时 `KILL-FRAGMENT` 生成一个 `KILL-RING-ORIGIN`（源缓冲区、
  当时的模式名、行/列、文件路径与 document 位置），随片段存进 `origins`；它**不进**
  `.eik`，是会话内的查阅信息。`kill-ring-push` 也接受 `:origin`，程序直接放片段时可以
  补上。`C-c C-y` 打开 kill-ring 查看器（document 窗口），每条片段列出预览与来源；
  来源行是链接，点一下经 `OPEN-KILL-RING-ORIGIN` 跳回原缓冲区/模式/位置（缓冲区已关
  则按路径重开）。字符串调用（聊天面板的 `C-c C-w` 等）没有来源，查看器显示「无来源」。
- 系统剪贴板：发布环顶的 `plain-text`；外部粘进来是纯文本 fragment（粘贴命令仍缺）。
- 对象身份：公式/图片这类不可变对象共享；富文本的 `:PRESENTATION` 在粘贴时用
  `DOCUMENT-DECORATION-OBJECT` 以**片段正文**重造一个对象，不跟源共享（否则改一边、
  另一边对象的 TEXT 就旧了）。
- `kill-ring-push` 仍接受字符串（聊天面板的 `C-c C-w`、审计、临时调用方不必先认识
  document 类型），会包成只有文本与换行的片段。

这是整个迁移的**第一个闭环**：它同时验证了连续对象、注解、撤销、剪贴板与跨缓冲区。
验收见 `dev/audits/check-kill-ring.lisp`（含公式、纯对象片段、富文本重建、
多行对象与注解）。

## 4. GUI

### 4.1 Renderer

```lisp
(defgeneric render-node (node stream context))
(defgeneric node-metrics (node stream context))
```

- `render-node` 按节点类型分派；核心只提供 text-run/line-break/block 的默认实现。
- 公式、图片、富文本由插件注册 renderer。
- 布局、光标、命中测试读 renderer 的 metrics，而不是在 pane 里写死。

### 4.2 面板 = view

- 编辑区、聊天转录、帮助、插件列表都是 `(document, view-state)` 的 view。
- 面板操作是命令：`document-insert` / `document-delete` / `document-fragment`。
- 聊天输入框也操作一个 document；发送只是读取 fragment。
- kill-ring 查看器（`C-c C-y`）是一个 builder document view：每次重画从环现造
  `simple-document`，来源行用 `:LINK` 指向 `kill-ring-origin` 对象。
- 折叠、滚动、光标、选区放 view-state；不要写进 document。

### 4.3 变更通知

document 每次事务提交发出一个变更范围：

- 视图只重画受影响范围；
- 分析器/Markdown/布局缓存按范围失效；
- 聊天流式回答可以表现为“追加/替换一个节点”，而不是整段重放。

## 5. 目标代码结构

不要一次性拆碎现有系统。先加一层新核心，让旧代码适配：

```
code/document/                 eikonal.document
  packages.lisp
  protocol.lisp                node / document / position / range
  fragment.lisp                document-fragment
  annotation.lisp              区间注解
  transaction.lisp             with-document-transaction
  undo.lisp                    document 级撤销

code/base/                     eikonal.base
  standard-buffer.lisp         Cluffer 适配成 text-document
  kill-ring.lisp               改为 fragment 环
  decorations.lisp             过渡期实现 annotation 协议

code/editor/                   eikonal.editor（现为 code/gui/clim-esa/，迁移后再改名）
  render/                      node renderer 注册表（CLIM）
  commands/                    通用 document 命令
  chat/                       聊天面板作为 document view

code/chat/                     消息/会话，逐步变成 message nodes
code/api/                      eikonal.api v2：node/renderer/fragment/command
code/extensions/               math/rich-text/image/markdown 注册节点与 renderer
```

依赖方向：

```
eikonal.document
   ↑
eikonal.base（Cluffer 适配、模式、命令）
   ↑
eikonal.editor（renderer、面板、命令循环）
   ↑
eikonal.api / 插件
```

`eikonal.document` 不依赖 CLIM、不依赖 Cluffer。第一版把 Cluffer 适配器放在
`eikonal.base`；等 `standard-buffer` 稳定后，再考虑拆出 `eikonal.document.text`。

**现状（2026-10-25）**：`code/document/` 已建 `eikonal.document`（`packages` /
`protocol` / `annotation` / `fragment` / `transaction` / `simple-document` / `undo`）。
适配器在 `code/base/document-adapter.lisp`：节点/纯文本/区间/片段由 Cluffer 缓冲区
现算，不复制正文；**节点可写**——`DOCUMENT-INSERT` / `-DELETE` / `-REPLACE` 把节点
变成 Cluffer item，走与编辑命令相同的原语（分析器、undo 包装、装饰算术都照常看到一次
普通编辑），所以缓冲区现在是一个完整的 text document 后端。`DOCUMENT-REVISION` 在
普通编辑上也前进（四个 Cluffer 原语的 `:AROUND` 各自 +1），不再只有整块替换的
`CHANGE-GENERATION`。注解也可写（落成
decorations）。`code/base/fragment-buffer.lisp` 负责粘贴方向（fragment → 缓冲区）。

编辑命令**绝大多数**改用这条写路径：删除（`COM-DELETE`）调 `DOCUMENT-DELETE`；
打字（`COM-INSERT-ITEM` / `COM-OPEN-LINE`）调 `DOCUMENT-INSERT`；`.eik`/对象插入
（`INSERT-CHARACTERS`、`INSERT-DOCUMENT-OBJECT`）、帮助/编辑工具与补全替换都改走
`INSERT-NODES-AT-CURSOR`（共享节点 -> item 与装饰算术）；粘贴（`INSERT-FRAGMENT`）也改
走它，片段注解仍落成目标缓冲区上的 decoration；大小写变换（`COM-CHANGE-CASE`）
按区间取文本、`DOCUMENT-REPLACE` 回去（装饰原样放回），`ALIGN-CURSORS` 与聊天输入框
的整段替换也走节点插入。只剩表达式结构变换/transpose、`extract-as-function` 与编辑器工具的**多行**局部替换
还直接驱动 text.editing/Cluffer；它们由命令级事务记录原始编辑的逆操作，撤销同样覆盖。

## 6. 迁移路线

### Phase 0：定协议，不动用户可见行为

**已实现（2026-10-23）。**

- 新增 `eikonal.document` 系统：node/document/position/range/fragment/annotation。
- 协议测试：节点插入/删除/替换、区间平移、fragment 快照
  （`dev/audits/check-document-model.lisp`，项数以脚本输出为准）。
- `standard-buffer` 实现 document 协议；写半边后来也补上了（见 Phase 2、4）。
- 验收：`./dev/check-all.sh --full` 不变；新协议测试通过。

实现时定下的两条细则，后续阶段要沿用：

- **位置是缝隙**：`(节点索引, run 内偏移)` 表示「第 INDEX 个节点里第 OFFSET 个字符**之前**」
  的缝隙；`OFFSET` 对文本 run 满足 `0 <= OFFSET < 长度`，其余节点只能是 0。run 的末尾
  写成下一个节点的 `(索引+1, 0)`，于是同一个缝隙只有一种写法，切片和注解定位没有歧义。
- **节点级编辑**：`DOCUMENT-INSERT` / `-DELETE` / `-REPLACE` 只接受节点边界。要改
  run 的内容就切片（`SLICE-NODES` 复制节点），不引入「拆节点」的坐标算术。

### Phase 1：fragment + kill-ring（第一个闭环）

**已实现（2026-10-23）。**

- `kill-ring` 条目改为 fragment + plain-text 投影。
- `C-w/M-w/C-y/M-y` 支持混合文本、公式、图片、富文本。
- 系统剪贴板仍只走纯文本（从系统剪贴板**粘回来**还没有命令）。
- 验收：跨缓冲区复制/粘贴公式和富文本；`M-y`；撤销 —— 见
  `check-kill-ring` 与 `check-document-model`（项数以脚本输出为准）。

实现时补下的两条约束：

- **片段必须在删除之前取**：删除之后正文和 decorations 都已经动过，原区间不再存在。
- **粘贴 = 节点变 item，注解变 decoration**：`INSERT-FRAGMENT` 是唯一入口；富文本
  的 `:PRESENTATION` 必须重造（`DOCUMENT-DECORATION-OBJECT`），不能共享源对象。

### Phase 2：annotation 与 `.eik`

**已实现（2026-10-23）。**

- `decorations` 变成 annotation 协议的过渡实现：缓冲区可读、可加、可清注解，内部就是
  decorations。
- 富文本样式、`:presentation`、链接统一走 decoration/annotation 的 span。
- `.eik` 成为 document 的规范序列化：`DOCUMENT-OF-BUFFER` 先取整块
  `document-fragment`（节点 + 注解），再把带 `:PRESENTATION` 的注解合回对象；
  纯文本就是只有文本 run 与 `:LINE` 的退化 document。
- 验收：`.eik` 往返、富文本样式/链接、公式/图片位置不丢；`buffer-modified-p` 仍正确
  —— 见 `dev/audits/check-document-eik.lisp` 与 `check-document-model`
  （项数以脚本输出为准）。

实现时定下的边界：

- **序列化读注解当前覆盖的正文**，不读 `:PRESENTATION` 对象里那份旧 TEXT；在富文本
  中间打过字之后写出去的就是改过的正文。
- **只有扩展认领的 `:PRESENTATION` 注解是文档内容**；没有 presentation 的注解
  （语法颜色、诊断）不进 `.eik`，它们是视图状态。
- **`.eik` 的形式不变**（仍是 `(eikonal.base:document 元素…)`），所以已有文件照常
  可读；变的是它从哪一层投影出来。

### Phase 3：renderer 统一（插件/帮助/聊天默认 document）

**已完成（2026-10-25；编辑区布局仍按 Cluffer 行，是过渡）。**

已完成：

- `render-node` / `node-metrics` 注册表（`eikonal.editor.base` 的
  `code/gui/clim-esa/base/renderer.lisp`）：core 提供 text-run / line-break /
  inline-object / block，插件给新节点类加方法；
- 编辑区的文本 segment 与行内对象改走与 document 视图**同一组**原语
  （`RENDER-TEXT` / `RENDER-INLINE-OBJECT`），fundamental view 不再自己写一份
  “怎么画文本”；
- `DRAW-DOCUMENT`：直接把 document 的节点序列画到流上，注解按 span 解析成
  样式/颜色/底色/presentation，文本 run 在注解端点处切开；块级节点按自己的
  `NODE-METRICS` / `RENDER-NODE` 整块占位（行内横排、LINE-BREAK 换行）；给了
  `:WIDTH` 就软换行（按词断，词比整行宽再按字符断）。
- 只读 **document 窗口**（`code/gui/clim-esa/document-window.lisp`）：
  `M-x show-document-window` 把当前缓冲区或一个 document 开到一个独立窗口，窗格里
  就是 `DRAW-DOCUMENT`；源是缓冲区的**引用**，每次重画现读，没有副本。带逐像素滚动
  （`n`/`p`、上下键、翻页、`g` 重画）。源也可以是一个 **builder**（每次重画现造），
  插件列表用的就是它。
- **插件列表**已经默认是 document view：`M-x list-plugins` 打开一个 builder 窗口，
  每次 `g` 从注册表现建 `simple-document`（表头是加粗的 text-run），不再有
  `*Plugins*` 缓冲区、没有列表的副本。
- 验收这一半：`dev/audits/check-render-nodes.lisp` —— 度量、文本墨迹、
  两行排版、注解颜色/底色、行内对象、block（度量 + `DRAW-DOCUMENT` 块级排版）、同一个
  document 画两遍像素一致且 document 不变；软换行按词/按字符断，行宽不超过限制；`dev/audits/check-document-window.lisp` —— 窗口/窗格接线、
  源是引用、标题、内容高度、滚动与夹取、document 源、builder 源、退出；
  `check-plugins` 另有几项验插件列表是 document（项数以脚本输出为准）。

还没做：

- fundamental view 的布局仍以 Cluffer 行为单位（segment/row/line-layout），没有
  改成按节点布局；它目前共享的是绘制原语，不是布局引擎。
- document 窗口的光标、选区、搜索；静态缓冲区源不会自动跟随（按 `g`），builder 源
  会周期性重画（聊天 document 因此能跟上流式回答）。软换行已经按窗格宽做了。
- 聊天面板的折叠/选择仍有一部分建在旧视图坐标上；帮助与聊天默认 document view，
  聊天的显示行复用上一版富文本排版。

### Phase 4：transaction + undo

**已完成（2026-10-25）。**

- `SIMPLE-DOCUMENT` 的所有编辑走 `WITH-DOCUMENT-TRANSACTION`；事务记录逆操作，
  撤销/重做在 document 上（见 §2.7 的「现状」）。
- 验收这一半：`dev/audits/check-document-transaction.lisp` —— 单编辑 = 一个
  撤销步、多编辑合成、嵌套、回滚、行内对象身份、替换、注解恢复、重做栈、历史上限、
  跨 document 事务报错（项数以脚本输出为准）。
- 已迁移：缓冲区删除命令（`C-d`、`Backspace`、词/句/段、`C-k`、`C-w` 等）改走
  `DOCUMENT-DELETE`；打字（`COM-INSERT-ITEM`）与 `C-o` 改走 `DOCUMENT-INSERT`。
  装饰平移也统一由那一层做（多 item 单位不再留旧位置；打字与粘贴现在用同一条字符串
  插入映射）。
- 已扩展：`.eik`/对象插入（公式/图片/富文本）、帮助与编辑工具的 `INSERT-CHARACTERS`、
  补全替换都改走 `INSERT-NODES-AT-CURSOR` / `DOCUMENT-REPLACE`。
- 已扩展：大小写变换（按区间换文本、装饰原样放回）、`ALIGN-CURSORS`、聊天输入框的
  整段替换也走 document 写路径。
- **命令级事务**：界面层在每个命令外面开一个 document 命令事务
  （`CALL-WITH-DOCUMENT-COMMAND-TRANSACTION`）：命令里的编辑（不管是 document 写路径
  还是 `TRANSFORM-TABLE` 的旧写路径）都记成 Cluffer 四个原始编辑的逆操作，并进同一个
  事务；成功时提交（一次通知、一个 document 撤销条目），**出错也提交已经做的那部分**
  （`COMMIT-ON-ERROR`），不回滚，保证部分编辑仍可撤销。连续打字的命令
  （`UNDO-AMALGAMATING-COMMAND-P`）在 document 撤销栈里合并成一个条目；直接编辑会封口
  当前打字组。跨缓冲区的编辑不在当前事务里，仍各自走 Cluffer。
- **C-_/重做**：`COM-UNDO`/`COM-REDO` 先走 `DOCUMENT-UNDO`/`DOCUMENT-REDO`（命令事务
  的逆操作/正向操作），没有 document 历史时才回落到 Cluffer 的 `UNDO-ONCE`/`REDO-ONCE`
  （直接编辑、别的缓冲区的编辑）。撤销/重做命令本身不包事务，重放时不记新历史。
- 缓冲区也支持显式的 `WITH-DOCUMENT-TRANSACTION`：编辑按**缓冲区 (行,列)**记逆操作
  （行尾插入的 document position 会两端重合，位置不够用），嵌套事务并进外层，提交只
  通知一次，出错按逆操作回滚正文并恢复装饰快照；`DOCUMENT-ADD-CHANGE-LISTENER` 在
  缓冲区上也实现了（普通编辑直接通知，事务里一次）。提交还进缓冲区的 document 撤销栈，
  `DOCUMENT-UNDO`/`REDO` 对显式事务也有效；C-_/重做优先用 document 栈。
- 已经能做：命令事务记录原始编辑的逆操作，`C-_`/`C-?` 走 document 栈；连续打字合并、
  行尾插入、装饰恢复、公式/图片/富文本撤销都有测试。表达式变换的写路径仍是旧的，但
  撤销被命令事务覆盖。
- 只剩：直接编辑（不在命令里）与跨缓冲区编辑仍走 Cluffer 的回落路径。

### Phase 5：chat document + 插件 API v2（帮助/聊天默认 document）

Markdown 的**写入端与 mode codec** 已落地：`CHAT-MD-SERIALIZE-BLOCKS` 把解析出的块/run 写回
Markdown（属性→规范标记、连续代码行→一个围栏、表格对齐→分隔行），
`check-chat-markdown` 用 parse→serialize→parse 验语义 round-trip。这是后续
「document = 节点序列 + mode codec」的序列化半边；现在 `DOCUMENT-PARSE`/
`DOCUMENT-SERIALIZE` 的 `:MARKDOWN` 方法把 Markdown 文本直接接成
`MARKDOWN-DOCUMENT`（块 + 展平节点 + 源文本）；`:markdown-canonical` 可忽略
`:source` 规范化写回。已经通过 Markdown 插件的 `before-save-hook` 与
「Normalize Markdown buffer」命令接到保存路径。

- 聊天消息变成 message node；流式回答是 document 追加/替换。
  **已实现（2026-10-25）**：`eikonal.chat` 有 `message-node`（block，`:MESSAGE`）与
  `chat-session-document`；`M-x show-chat-document` 把当前会话开成 document 窗口；
  消息正文按 Markdown 块拆成 text-run（粗体/斜体/代码落成 `:BOLD` / `:ITALIC` /
  `:CODE` 节点属性，由渲染器翻成 CLIM 样式）；会话正在流式生成时，live-reasoning 与
  live-answer 各以一条 `:LIVE T` 的 message-node 追加在投影末尾（思考在前，不写进消息
  序列）；非正文种类的角色行带种类标签，消息行还带本地 `HH:MM`；删除线/链接属性保留到
text-run（链接蓝色、删除线画横线）；表格行用 `│` 分隔条拼起来。快捷键：`C-c v` 当前
  缓冲区、`C-c d` 聊天会话、`C-c h` 帮助。聊天面板默认走 document 视图，但显示行
  复用上一版富文本/折叠排版；`C-c C-d` 切到旧的分页视图。
- ~~`eikonal.api` 暴露 node/fragment/renderer/document 命令~~（已完成 2026-10-23：
  公共 API v2 导出节点/文档/位置/注解/片段/事务/撤销、缓冲区桥与 `NODE-METRICS` /
  `RENDER-NODE` / `DRAW-DOCUMENT`；v1 清单兼容）。
- 聊天消息的 Markdown 已 run 化；编辑器 Markdown 插件仍以行级 decoration 为主，
  还没有整体换成 text-run + annotation。
- 验收：Markdown/公式/图片在聊天和编辑区用同一套 renderer。

聊天面板已经消费 message-node；剩下的是把面板的折叠/选择完全建到节点坐标上，以及
把编辑器 Markdown 插件的行级样式整体换成 text-run + annotation。API、message-node、
聊天会话 document、帮助/聊天默认 document view 都已落地；聊天的显示行复用上一版富文本排版。

## 7. 与现有代码的映射

| 现有 | 目标 |
| --- | --- |
| `standard-buffer` / Cluffer 行与 item | document 的 text 后端；item 仍是字符/对象 |
| `decorations.lisp` | annotation 适配层（Phase 2 已接：注解读写都落在这里） |
| `kill-ring.lisp`（字符串） | fragment 环 |
| `undo.lisp`（Cluffer 原始编辑） | document 事务 + 过渡适配 |
| `view/fundamental` | text-run / line / block renderer（Phase 3 已共享绘制原语；布局仍按行） |
| `chat` 的消息与 Markdown 块 | message node + renderer（后期） |
| `.eik` / `insert-document` | document 序列化/插入的规范路径 |
| `inline-object` 协议 | 节点的一种；继续用 |

## 8. 风险与取舍

1. **性能**：不要 per-character node；默认 text-run，块级/行内对象才独立节点。
2. **Cluffer 的线模型**：跨行块结构需要 block node；不要把表格硬塞进行。
3. **两套真相**：annotations 与节点属性只能有一个权威；迁移期允许 decorations 适配，
   但不能长期并存。
4. **undo 语义**：document 事务与 Cluffer 原始编辑要选一个主路径，不能双重记录。
5. **GUI 状态膨胀**：折叠、光标、滚动、焦点明确排除在 document 外。
6. **大爆炸重写**：用 fragment/kill-ring 先证明模型，再逐层替换；每一步保持
   `check-all.sh --full` 通过。
7. **聊天流式**：把“实时思考/回答”建模成 document 追加要小心性能；可以先保留实时槽，
   只把已落定的消息变成节点。

## 9. 暂不做

- 完整富文本树 / 嵌套表格 / 任意 embed 的通用协议。
- 非 Cluffer 的 document 后端。
- 文档级协同编辑 / CRDT。
- 把 view state 持久化进 `.eik`。

---

相关文档：[design.md](design.md)、[rich-text.md](rich-text.md)、
[mode-system.md](mode-system.md)、[local-progress.md](local-progress.md)。
