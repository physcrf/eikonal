# DE2 导言纯函数：展示槽、基础操作与文档构造

> 状态：completed（待作者效果确认与生成槽 schema 确认）；最后设计：2026-12-18；最后实施：2026-12-19。DE2.1 运行时与 DE2.2 文档构造/输出校验已实现（待作者效果确认）；DE2.3 标题三槽/原始计数器/页面函数/布局、TOC、引用接入/缓存/带样式 inline 标题标签的版面与 TOC 及交叉引用运行样式（含 script/strikethrough、stream 字体宽度）、函数/helper 编辑命令（含离屏 frame 验收）、展示 helper provider 的 `:requires` 推导、缺 provider 字段页面只读打开及页面/style 标题显示/`:levels` 覆盖导出显式报错已实现（待作者效果确认；删除线/交叉引用视觉待确认）；DE2.6 脚注 marker 槽默认/覆盖、内部显示与 LaTeX 自定义标记导出已实现（待作者效果确认；reference/text 两面 marker 的 inline 样式均已进入绘制/注文区，LaTeX 自定义 marker 使用局部 thefootnote）；DE2.4 列表 marker、公式编号/label、交叉引用 reference-label 与图表/代码 object-name/number/caption-prefix 已实现（待作者效果确认；列表 marker、caption-prefix 与公式 label 的 inline 样式已进入版面，LaTeX 自定义列表/公式标记已支持；旧 :caption 字符串兼容路径的题注前缀也已保留 inline 样式；LOF/LOT/label-index 条目已带跨目标锚点链接）；DE2.5 front-matter-label/metadata-label/toc-entry/list-of-entry 已实现（待作者效果确认；front-matter/metadata label 的 inline 样式已进入版面/标题页；只读快照对象与显式 revision token 已实现，token 按 schema 字段的规范化节点值计算）；DE2.7 citation-label numeric/author-year（含 inline 样式 runs）、bibliography-entry、bibliography-content、LaTeX 文献条目导出、title-page-content 整体标题页生成及 TOC/图表目录/索引的 generated-block-content 整体生成已实现（待作者效果确认与生成槽 schema 确认；citation provider 需要 eikonal.ebib 的可选第二/第三返回值支持）。
> 范围：`generic` 是第一个完整样例和首批实现；槽、函数和构造器协议不绑定某个
> style，其他 style 从同一契约继承。上一版只展开了标题；本版把同一机制扩展到文档
> 的各个展示面，标题仍作为第一个完整实例。文档元素范围见
> [DE1](DE1-document-elements.md)。
>
> 本文把「章节名」解释为**类型称谓**（Chapter / Section / 章 / 节），不是作者在
> 标题里写的文字。作者写的标题是文档内容，不经过展示函数。

## 0. 结论

可以，而且这是比「执行任意 Common Lisp lambda」更合适的边界：

1. 导言提供**受限 lambda**，在独立的纯函数解释器里运行。
2. 解释器提供一组基本操作、一个受限的 `format`、以及**有明确边界的 eikon 文档对象
   构造函数**。
3. 这些函数填入命名的**展示槽**（display slot）：标题、公式、图表题注、交叉引用、
   列表标记、目录条目、标题页等各有槽；style 提供默认，文档在导言里按槽覆盖。
4. 函数构造的文档对象只是**派生展示值**，不是当前文档里的活节点：不插入、不保存、
   没有位置/目标身份、不进撤销、不进编号和索引。
5. 不执行文档提供的任意 Lisp：没有 `eval`、`read`、文件/网络 I/O、宏、动态变量、
   可变状态，也不能调用未登记的函数。

标题的 `:heading-number` / `:heading-name` / `:heading-label` 仍是最先落地的完整
家族；其他展示面使用同一机制，而不是各自的特殊扩展。

槽不是封闭清单：core、style 和扩展可以注册新的槽并声明上下文；文档可以用局部
`:helpers` 组织本文件的纯函数，但不能注册全局函数名。槽的注册、上下文快照和输入
修订见 §2.3–§2.4；这些是框架的一部分，不是某个展示面的特例。

## 1. 哪些东西应由函数决定

| 层 | 内容 | 是否由导言展示函数控制 |
| :--- | :--- | :--- |
| 文档内容 | 节点、文字、标题文字、标签身份、事务、撤销 | 否 |
| 派生计数 | 标题/公式/图表/脚注的原始计数器、层级、附录状态 | 否，由文档顺序和样式算法产生 |
| 结构策略 | 标题层级、计数器重置范围、目录深度/收录级别、文献排序、include 允许层级 | 否，仍是 style 数据/算法 |
| 展示槽 | 编号/称谓文字、前缀组合、列表标记、目录条目的文字、题注前缀等 | 是，纯函数 |
| 生成展示内容 | 标题页、目录、图表目录等生成块的**显示孩子** | 是，可按槽返回块片段 |
| 版式/主题 | 缩进、间距、字号、字体、颜色、页面尺寸/分栏/分页 | 否，归 style/view/theme |
| 作者内容命令 | `.eikon` 的 `:commands` 页面模板、插入正文节点 | 单独机制，本设计不把它变成代码 |

两条边界最重要：

- 函数只能**消费**展示槽上下文里的数据、**产出**展示值，不能读当前打开的文档、其他
  缓冲区或编辑器状态，也不能改计数器、层级、标签身份和 TOC 收录规则。
- 函数输出的文档对象是**生成的显示**，不是作者内容。函数不能借此写入、替换或删除正文
  节点；生成内容也不会在保存时落盘。

结构策略以后若确实需要更强的可编程性，应另增**谓词/数值槽**（例如是否进目录），有
独立契约和缓存规则；不能混进展示一个字符串的槽里。

## 2. 展示槽

### 2.1 槽的契约

每个展示槽有：

- 一个稳定名字（如 `:heading-number`）；
- 固定的输入上下文（只含派生的、不可变的数据）；
- 固定的输出类型（字符串、内联展示值、块展示值，或以后增加的布尔/数值）；
- style 提供的默认实现；
- 可选的其他槽已经解析好的组件和 `:default-*` 值，用来让函数包装默认结果。

文档的 `:functions` 只能覆盖**已登记**的槽，未知槽名是错误，不能静默忽略。槽函数
之间不互相调用、不形成环；需要其它槽结果时，由解析器先算好放进上下文（例如
`heading-label` 收到最终的 `:number` 和 `:name`）。style 的默认槽可以继承，文档覆盖
只覆盖对应槽。

### 2.2 可调展示面

以下是建议的槽家族；标题槽先按 DE2 首批实现，其余槽需要各自的上下文契约，按 §9
的顺序逐个开放。槽名是实现前必须冻结的接口，不在页面里接受任意名字。

| 展示面 | 建议槽 | 输出 | 说明 |
| :--- | :--- | :--- | :--- |
| 标题 | `:heading-number`、`:heading-name`、`:heading-label` | 字符串、字符串、内联 | 第一家族，见 §5 |
| 公式 | `:equation-number`、`:equation-label` | 字符串、内联 | 计数器 → 数字；再包装成显示式样 |
| 图表/代码 | `:object-name`、`:object-number`、`:caption-prefix` | 字符串、字符串、内联 | 类型词、数字、题注前缀 |
| 列表项 | `:list-marker` | 内联 | 圆点/编号/任务框 |
| 脚注 | `:footnote-marker` | 内联 | 随 DE1 的脚注元素 |
| 交叉引用 | `:reference-label` | 内联 | 上下文含目标 kind、编号、称谓、标签等 |
| 目录/图表目录 | `:toc-entry`、`:list-of-entry` | 内联 | 条目文字；链接、缩进、深度仍由系统控制 |
| 元数据/文前 | `:metadata-label`、`:front-matter-label` | 内联 | 如 Author/Date、Abstract/Keywords 的标签；不改变字段本身 |
| 生成块内容 | 后期另定（例如 `:generated-block-content`） | 块 | 标题页/目录等整块显示；先让条目/字段槽成形，再定整体生成器 |
| 文献引用 | `:citation-label` | 内联 | 只负责解析后的引用显示；排序/编号语义不在槽里 |
| 参考文献 | `:bibliography-entry` | 块 | 条目排版显示；文献库解析和排序仍是系统逻辑 |

其中：

- **编号/称谓是组件**，`caption-prefix`、`reference-label`、`toc-entry` 等各自负责
  组合。不同展示面允许不同标点/空格/是否带类型词；它们共享编号和称谓，而不是共享
  同一个字符串。
- 标题的 `heading-label` 只负责标题前的前缀；目录条目、交叉引用有各自组合槽。这样
  标题前缀末尾的空格不会污染引用，引用也可以显示得比标题更短。
- 槽的数据上下文必须逐一登记。标题槽不传标题文字；目录条目需要一个可以展示标题的
  上下文，缓存键也要包含它。函数不能自己去读其他标题。
- 结构策略（例如目录深度、哪些级别进目录、哪一级重置计数器）不在这个表里，仍由
  style 的算法/数据决定。

### 2.3 槽注册与契约版本

槽是**可注册扩展点**，不是只存在于核心代码里的 `case`：

- core 注册内置槽；style 可以提供/继承槽的默认实现，也可以登记自己的槽；已安装的
  provider/扩展可以登记新槽，供自己的展示面消费。
- 内置槽用稳定的短关键字名；扩展槽用所属系统的限定/登记名，不能靠抢占别人的短名
  来覆盖。注册冲突报错，不自动覆盖。
- 一个槽描述至少声明：稳定名字与所属系统、上下文 schema（字段、类型和输入修订）、
  输出类型、默认实现、缓存依赖。文档的 `:functions` 只能覆盖**当前可用**的已登记
  槽；未知槽、不可用槽、版本不兼容都是错误，不能静默忽略。
- 同名但契约不同或 owner 不同的注册是冲突，不能后登记覆盖先登记；不兼容的契约
  变化要用新槽名或新契约版本，并与页面格式版本的升级规则协调。
- 展示面的消费者从槽注册表取结果，不在排版、目录、引用、导出里各自硬编码；新增
  展示面时复用同一套注册、覆盖、缓存和错误处理。
- style 继承父 style 的默认槽。`generic` 只是第一个把默认值放齐的 style，不拥有
  函数语言、槽协议、构造器或缓存协议。

### 2.4 结构性上下文与只读快照

标题、公式、题注等槽只需要自身组件；目录、图表目录、索引、引用表和文献表需要
结构数据。后一类的上下文由引擎在调用前计算成**只读快照**：

- 例如标题树/目录条目、引用索引条目、文献记录、文档元数据；只暴露这个槽声明的
  字段，不把整个活 document 交出去。
- 快照是不可变值，不提供编辑、查询未声明区域或回调活文档的接口；它不能替代
  document 的事务/路径身份。
- 每份快照/上下文分量带自己的修订标识（如 heading-tree revision、citation-index
  revision）；引擎把它们纳入命令结果缓存键。函数不能读取未声明在上下文里的数据。

这样 TOC/文献这类复杂展示函数仍是纯函数、可缓存、可单测，不需要为了通用性暴露
live document。若以后要可编程的**结构策略**（是否进目录、计数器怎么重置等），
应增加独立的谓词/数值槽家族；它们可以复用同一函数运行时和注册协议，但不属于
展示槽。

## 3. 纯函数语言

### 3.1 值

函数可处理：

- 数字、字符串、字符、布尔、关键字、NIL；
- 由这些组成的不可变列表/序列；
- lambda 值（局部函数）；
- 文档值：文本 run、换行、块、注册过的纯文档对象，见 §4。

函数拿到的上下文是不可变数据，可以包含 §2.4 的只读快照；函数不能拿到活的
document、buffer、文件句柄、窗口对象或数据库句柄。

### 3.2 基本操作

它是 Lisp 风格的小语言，使用独立解释器，不是把源形式交给 Common Lisp `eval`。
首批可以包含：

- 局部绑定与控制：`lambda`、`let`/`let*`、`if`、`cond`、`case`、`and`/`or`/`not`；
  允许局部递归，但整次求值受总步数和递归深度预算约束。
- 算术与比较：`+`、`-`、`*`、`/`、`floor`、`mod`、`=`、`<`、`>`、`<=`、`>=`。
- 类型/相等：`null`、`stringp`、`numberp`、`integerp`、`listp`、`equal`、`eql`。
- 字符串：`concatenate`、`subseq`、`string-length`、`string-upcase`、`string-downcase`、
  `string-trim`，以及一个纯字符串拼接 helper。
- 列表：`list`、`cons`、`first`、`rest`、`nth`、`length`、`append`、`reverse`、
  `mapcar`、`remove-if`、`find-if`、`every`、`some`、`reduce`。
- 上下文访问：`getf`（上下文是只读 plist）。
- 文档值读取：`plain-text` 等只读 helper，用来取展示值中的文字，不提供节点修改。
- 函数调用：只允许调用内置函数、已登记的命名纯函数、文档局部 `:helpers`、用户
  lambda；`funcall`/`apply` 只能作用于这些可调用值，不能按符号查任意 Lisp 函数。

禁止：`setf`/`setq`/`incf` 等写操作、动态变量、宏、`eval`、`read`、`compile`、`load`、
包操作、流、文件/网络/界面操作、线程、时间、随机数。也不暴露哈希表，避免迭代顺序
成为非确定因素。未知符号/函数是错误，不做 Common Lisp 式的运行时解析。

文档里不能注册新的全局函数名。文档可以在 `:helpers` 中定义本文件局部纯函数，供
同页的槽函数复用（§6）；这些名字不出本页，也不能覆盖内置函数或系统登记函数。
跨页面/跨文档可复用的仍是已安装系统登记的纯函数。

### 3.3 `format`

允许 `format`，但不交给任意 Common Lisp 调用，也不允许输出到流。建议形式是：

```lisp
(format CONTROL ARG...)
```

它总是返回字符串。控制串按一个**纯白名单子集**解释：

- 允许的：`~a`、`~d`、`~b`、`~o`、`~x`、`~@r`（罗马数字）、`~f`、`~%`、`~~`，以及
  只做宽度/填充的数字参数；具体清单在实现文档中固定并测试。
- 不允许的：`~/.../`（调用任意 Lisp 函数）、`~?`（间接 format）、输出到
  destination/stream、`~s` 等依赖动态打印机状态的控制、`~T`/`~<...~>` 等依赖列宽/
  排版状态的控制，以及条件/迭代类控制。需要循环/条件时用语言自身的控制结构。
- 格式串中的值必须是纯值；文档值不自动 `format`，需要文字时用 `plain-text` 之类的
  纯 helper。
- 运行期生成的控制串也要在应用前经过同一个校验器，不能靠静态检查绕过。

中文数字用显式 helper（如 `counter-string ... :style :chinese`），不依赖
Common Lisp 没有内建的中文数字控制。罗马数字可以用 `~@r` 或 helper；两者都要在
文档里写清楚。

### 3.4 执行预算

每次槽调用限制求值步数、递归深度、返回字符串长度、构造节点数；总文档也有派生
内容预算。这样纯函数仍是受控资源，不能把打开/排版一页文档变成无限循环或无限分配。
函数必须是确定性的：相同上下文、相同函数版本得到相同结果，结果才可按槽和上下文
缓存。

## 4. 文档对象构造函数

### 4.1 允许的构造器

纯函数语言可以用 `eikonal.document` 的节点构造器构造**派生显示节点**：

```lisp
(make-text-run TEXT &key ATTRIBUTES)
(make-line-break &key ATTRIBUTES)
(make-block KIND CHILDREN &key ATTRIBUTES)
(make-inline-object OBJECT &key ATTRIBUTES)
```

另提供一个便于拼接的纯 helper，例如 `(seq VALUES...)`：字符串变成文本 run，已有的
节点/片段按顺序拼成片段。

- `make-text-run` 可带文字样式属性（粗体、斜体、代码、上/下标等），所以函数返回的
  是带格式文档对象，不只是字符串。
- `make-block` 可以构造块（引用、列表、表格等），但只能使用**登记为可展示**的块
  kind，并且仍要过 document 的形状校验（例如表格单元格只能是一个段落）。
- `make-inline-object` 只接受由**已登记的纯对象构造器**造出的对象；不是任意 Lisp
  对象都能包进去。
- 文档块/行内对象类型由子系统登记构造器，文档通过 `:requires` 声明对应 provider。
  构造器必须声明为纯展示构造器：不读写文件、不做界面操作、不访问当前 document。

第一批不应暴露带外部资源/文档状态的对象构造器：

- 不构造图片、sketch、include、embed、交叉引用、文献引用这类需要文件、数据库或
  文档索引的对象；
- 不构造 annotation、路径、位置、事务、buffer、窗口、document；
- 不构造带 `:label` / `:id` / `:appendix` 等目标或结构身份的属性。

以后某个子系统确实要开放构造器，必须单独登记、声明纯度、定义输出可接受的槽，并
验证所有消费者和导出都能处理；不能因为 `make-*` 在 Lisp 里存在就自动暴露。

### 4.2 结果的类型

每个槽声明输出类型，结果会递归校验：

- `:string`：只接受字符串（例如 number/name/标记组件）；
- `:inline`：字符串，或文本 run / 换行 / 允许的行内对象组成的片段；
- `:blocks`：块节点的序列（生成块内容槽）；
- 以后可能有 `:boolean` / `:number` 等策略槽输出。

字符串用于 `:inline` 时等价于纯文本 run。`:heading-number`、`:heading-name` 这类
组件槽只返回字符串，方便被 `format` 和多个组合槽复用；带样式的名称/编号由对应
label 槽包装。

### 4.3 生成值不是活文档

函数构造出的节点/对象：

- 不属于任何 document，不保存，不进入撤销/剪贴板/修改标记；
- 没有文档位置、路径、标签 identity、交叉引用目标；
- 不参与标题/公式/图表/脚注编号，不进入目录、索引、引用表；
- 不产生可编辑位置；光标不能进入生成的标题前缀、题注前缀或目录文字；
- 由消费者把它当作只读派生内容渲染；必要时复制后再使用，不能和文档正文共享可写
  身份。

`make-block` 在函数里成功，不代表它成了正文块。要写作者内容必须走页面操作符、
document 事务或内容命令；本设计的构造函数只服务展示值。

## 5. 标题槽的完整例子

### 5.1 三个槽

| 槽 | 上下文（除公共项） | 输出 | 默认（generic） |
| :--- | :--- | :--- | :--- |
| `:heading-number` | 原始计数器、层级、附录状态、附录起始层级 | 字符串 | 现有阿拉伯数字；附录顶层使用字母 |
| `:heading-name` | 层级、附录状态 | 字符串 | 现有 `Heading N` |
| `:heading-label` | 已解析的 `:number`、`:name`，及其默认值 | 内联 | 编号 + 尾随分隔空白 |

`heading-label` 是标题文字前实际出现的前缀，**包含它自己的间距/标点**；渲染器不再
额外塞一个隐藏空格。标题、目录条目、交叉引用各有组合槽：它们共享
`:heading-number` / `:heading-name` 组件，但不强制同一字符串。上一版让三处都直接用
同一个 label；现在为了支持“标题用 `第1章 `、引用只用 `1`”这类不同形式，拆成共享
组件 + 各自组合。

### 5.2 上下文与优先级

标题槽的上下文包含：

```lisp
(:level 2
 :counters (2 1)          ; 原始整数，长度 = 当前层级
 :appendix nil
 :appendix-level nil
 :style "generic"
 :default-number "2.1"
 :default-name "Heading 2"
 :default-label "2.1 ")
```

`:heading-label` 额外收到已经算好的 `:number` 和 `:name`（字符串）。函数不能拿标题
文字、document 节点、编辑器状态；因此标题改字不需要重算编号，结果可缓存，缓存键
至少包含函数配置、层级、计数器、附录状态和 style。

计算顺序固定：

1. 默认编号/称谓 → 组件槽覆盖；
2. 用最终 `:number`、`:name` 调组合槽（或 style 默认组合）；
3. 各展示面拿自己的最终值。

`heading-label` 可以只算一个完整前缀并忽略 `:number`/`:name`，也可以只返回文本 run、
带样式的 run 或允许的行内对象。标题文字永远在它之后，绝不经过函数。

### 5.3 附录和「只改称谓」

- 函数从 `:appendix` / `:appendix-level` 知道附录模式；是否把附录顶层换成字母、汉字
  或罗马数字由编号槽决定，核心不再把字母格式烘焙进编号数据。
- 只覆盖 `:heading-name` 不会自动把称谓塞进标题前缀；generic 的默认 label 只显示
  编号。要显示就覆盖 `:heading-label`（或改 style 的默认组合）。这是有意避免隐式
  拼接，目录/引用才不会意外改样。
- 标题编号由文档顺序重算；函数不能改计数器、层级、TOC 深度或附录起始点。

## 6. 导言写法与继承

页面用 `:functions` 字段放文档级覆盖：

```lisp
(preamble :version 1
          :requires ("eikonal.eikon")
          :style generic
          :functions
          ((:heading-number
            (lambda (ctx)
              (counter-string (getf ctx :counters) :style :chinese)))
           (:heading-name
            (lambda (ctx)
              (case (getf ctx :level)
                (1 "章")
                (2 "节")
                (t "目"))))
           (:heading-label
            (lambda (ctx)
              (if (= (getf ctx :level) 1)
                  (list (make-text-run
                         (format "第~a~a " (getf ctx :number)
                                 (getf ctx :name))
                         :attributes (list :bold t)))
                  (list (make-text-run
                         (format "~a " (getf ctx :number)))))))))
```

（`counter-string` 是实现提供的纯编号 helper；这里只展示写法。省略 `:heading-label`
时继承 style 默认；省略 `:heading-name` 时仍是 `Heading N`。函数名在示意中未加包
前缀，实际登记名必须可解析。）

文档内需要复用纯逻辑时，用同一导言的 `:helpers` 定义**局部命名函数**：

```lisp
(preamble :version 1
          :style generic
          :helpers
          ((roman-number
             (lambda (n)
               (format "~@r" n))))
          :functions
          ((:heading-number
             (lambda (ctx)
               (roman-number (first (getf ctx :counters)))))))
```

helper 只属于这份文档：槽函数和别的 helper 可以按名字调用它，它可以递归，但受 §3.4
的预算约束；它不能调用槽、不能成为引擎直接调用的槽、也不能注册到全局函数表。定义
冲突（与内置名/系统登记名同名）和未知 helper 都是错误。helper 的源码随导言保存，
参与函数配置版本，变化后清派生缓存。

一个函数同时给名和号时，只写 `:heading-label`，它可以调用 `format`、`counter-string`
或直接用 `:number`/`:name`。函数槽的值可以是：

1. **已登记的命名函数**（由 style/provider 系统提供）——该名字必须在注册表中，且
   提供者已在 `:requires` 声明；
2. **受限 lambda**——上面的 `lambda` 只由展示函数解释器解释，不是 Common Lisp
   编译出来的函数。

导言写端保存**源码形式**（不是闭包），重读后必须解析到同一函数；函数引用要规范化，
函数体中的 provider 构造器/helper 也要进入写端的 `:requires` 推导。注释仍按导言
托管区不保留。

style 提供同名槽的默认实现（继承父 style），导言按槽覆盖；未覆盖的槽继续继承，不会
因为文档覆盖一个槽就清空其他槽。作者内容命令 `:commands` 与这里的 `:functions` 是
两个概念：前者生成正文内容，后者只配制派生的展示。

## 7. 一致性、缓存与错误

- **原始计数器和显示文字分开。** 现在 `document-numbering` 返回带附录字母的字符串，
  TOC 又把它解析回计数器；新模型必须让数据层提供整数计数器和附录状态，默认槽再把
  它格式化成文字。TOC、引用、导出都不能从显示字符串反解析编号。
- **一个展示面一个解析器。** 标题显示、目录条目、交叉引用、图表题注、导出各自取
  自己的槽结果，但所有编号/称谓来自同一组组件；不会出现布局、TOC、引用各算一套。
- **计算纯且输入显式。** 槽结果只依赖其上下文和函数配置。上下文不进活节点、不带
  可变对象；需要标题的槽在上下文和缓存键里明确包含标题，不需要标题的标题槽继续与
  标题文字无关。
- **每个槽声明输入修订。** 槽描述列出决定结果的上下文分量和修订（如标题计数、
  标题树修订、引用索引修订、文献库修订、函数配置/构造器版本）；引擎按这些修订
  缓存结果。函数不能读取未声明的文档状态，所以标题文字或书目变化只失效声明依赖
  它的槽，不强迫所有展示槽重算。
- **修改函数是修改文档。** 通用命令/API 改导言函数时，要推进配置版本、清派生编号/
  目录/引用/布局缓存、走保存与冲突检测；不能改了函数仍用旧缓存。系统/包重新加载
  导致命名函数或构造器实现变化时，也要清相关缓存。
- **include 以根文档为准。** 根文档的槽配置作用于它加载的 include 标题；子页保持
  自己的内容和导言字段，但展示函数与编号不能每章各来一套。
- **错误必须显式。** 未知槽、未登记函数、禁用操作、错误 `format` 控制串、错误输出
  类型、构造器拒绝、超预算都不能静默退回默认编号。按现有缺 style/缺 provider 的
  规则给出明确诊断并只读打开，保留源文件；用户修正后重开。
- **生成内容不参与结构。** 生成块内容、标题前缀等即使含看起来像标题/公式的节点，
  也不参与编号、目录、引用索引和保存。

## 8. 兼容与导出

- 展示函数不改文档计数器、层级、标签身份和正文内容。`generic` 的默认输出必须与
  今天一致；文档里没有覆盖槽时不产生行为变化。
- `:functions` 是新增导言字段。未实现此功能的 reader 应保留未知字段但忽略它，页面
  退回 style 默认展示，不能丢内容。函数语言和槽契约是页面格式的一部分：以后不兼容
  的语法/上下文/返回契约改变必须随页面版本升级，不能沿用同名槽悄悄改变含义。
- 由展示函数/构造器生成的节点不保存；导出器消费与视图相同的槽结果。任意
  `:functions` 覆盖出的编号、题注或块内容不能让视图与导出出现两套版式。
- LaTeX 导出不能一边让 LaTeX 自动编号一边叠加自定义 label。自定义编号要么用不自动
  编号的标题命令 + 手写 TOC/锚点，要么明确报暂不支持；不支持生成的节点类型时也要
  报错，不能静默丢掉函数产出的内容。

## 9. 切片与验收（DE2.1 已开窗）

DE2.1 运行时已实现并验证；其余切片仍待开工。默认一次推进一个切片，完成后把改动/验证/遗留写回本页。
跨 DE1/DE2 的共享协议先约定，再并行。

| 切片 | 优先级 | 状态 | 出口 | 依赖 |
| :--- | :--- | :--- | :--- | :--- |
| DE2.1 纯函数运行时与槽框架 | P0 | 已实现（待作者效果确认；页面 `:functions`/`:helpers` 读取与 style 接入归 DE2.3） | 值、基本操作、受限 `format`、预算；系统纯 helper 注册与文档局部 `:helpers`；可注册槽描述（上下文 schema、输出类型、输入修订、契约版本）；不执行任意 Lisp | — |
| DE2.2 文档值、构造器与输出校验 | P0 | 已实现（待作者效果确认） | 文本/换行/块构造与注册的纯对象构造器；`:string`/`:inline`/`:blocks` 校验；生成值无正文身份 | DE2.1（共用解释器与值协议；合并做也按此边界） |
| DE2.3 标题三槽与编号数据 | P0 | 已实现（待作者效果确认；删除线/交叉引用视觉待确认） | 标题三槽在注册槽框架上默认与导言覆盖；原始计数器不再烘焙成显示字符串；布局/TOC/引用共享组件；输入修订进缓存；改函数清缓存并标记修改 | DE2.1、DE2.2 |
| DE2.4 公式/图表/引用/列表槽 | P1 | 已实现（待作者效果确认；列表 marker、caption-prefix 与公式 label 的 inline 样式已进入版面，LaTeX 自定义列表/公式标记已支持；旧 :caption 字符串兼容路径的题注前缀也保留 inline 样式；LOF/LOT/label-index 条目带锚点链接） | 公式编号与 label、图表/代码的题注前缀和 `reference-label`、列表标记；共享 DE1.1 的题注表示 | DE2.3；DE1.1 |
| DE2.5 目录条目与文前标签槽 | P1 | 已实现（待作者效果确认；只读快照对象与显式 revision token 已实现，token 按 schema 字段的规范化节点值计算；带样式 inline 标签绘制已进入版面/标题页） | `toc-entry`、`list-of-entry`、`metadata-label`/`front-matter-label`；标题/目录只读快照与修订、缓存键明确 | DE2.3；DE1.2 |
| DE2.6 脚注 marker 槽 | P1 | 已实现（待作者效果确认；reference/text 两面 marker 的 inline 样式均已进入绘制/注文区，LaTeX 自定义 marker 使用局部 thefootnote） | `:footnote-marker` 的默认和覆盖，接 DE1.3 的脚注对象 | DE2.1；DE1.3 |
| DE2.7 生成块、标题页、引用/文献显示 | P2 | 已实现（待作者效果确认与生成槽 schema 确认；citation-label numeric/author-year（含 inline 样式 runs）、bibliography-entry、bibliography-content、LaTeX 文献条目导出、title-page-content 与 TOC/图表目录/索引 generated-block-content 整体生成已实现） | 块级生成槽、标题页内容、`citation-label`/`bibliography-entry` 的只读快照上下文与输出；具体 schema 单独立项 | DE2.2、DE2.5；各自子系统 |

首批只做 DE2.1–DE2.3；它们完成后，标题的显示才从“固定字符串拼装”切到“原始计数 →
展示槽 → 各展示面”。DE2.4 起按 §2.2 逐面增加。脚注 marker 追随 DE1.3；文献/标题页
等后做。结构策略不在这轮。

槽注册、文档 `:helpers`、只读快照和输入修订不是以后某个展示面的附属项：DE2.1 先
给出注册/helper 协议，DE2.3 用标题验证上下文修订与缓存；后续每个槽只填自己的
上下文 schema 和默认实现。

接缝：

- DE2.3 只改标题；DE2.4 不能重新定义标题编号，只用其公开的组件/槽。
- DE2.4 与 DE1.1 共享题注块和表头表示；DE2.5 与 DE1.2 共享字段/标签口径。
- DE2.6 与 DE1.3 共享脚注 marker 槽；DE2.1/DE2.2 不做脚注内容语义。
- 纯函数运行时不得依赖某个具体槽；槽和构造器的具体 schema 由对应切片冻结。
- style 的默认槽继承、文档覆盖和扩展注册都必须走同一张注册表；消费者不能绕到
  style 对象或某个核心 `case` 上直接读。

验收至少覆盖（跨切片；首批实现 DE2.1–DE2.3 的对应项）：

1. generic 默认标题、目录、引用与现在一致；附录、增减标题、include 后重排正确。
2. 编号槽换成阿拉伯/罗马/汉字/附录字母，标题、目录、引用共享组件但可各自组合。
3. 名称槽、label 槽分别覆盖；label 返回带样式文本 run 时渲染正确、不可编辑。
4. 函数返回 block 只出现在 :blocks 槽；inline 槽拒绝块，块槽拒绝非法形状。
5. `format` 白名单内可用，`~/`、stream、`eval` 等被拒绝；动态控制串也被校验。
6. 构造器造出的节点没有 label/id/路径，不进入编号、TOC、引用索引，也不落盘。
7. 函数、命名 helper、依赖或构造器缺失/错误时明确失败，不静默使用默认编号。
8. 保存—重开保留函数源码形式；函数变更后所有派生缓存失效。
9. 扩展可注册新槽并声明上下文/输出/契约版本；同名冲突、未知槽、当前不可用槽和
   版本错误都能被发现。文档 `:helpers` 只在本文件可见，不能覆盖内置或系统登记名。
10. 目录/引用等结构槽从只读快照读取带修订的上下文；标题或文献库变化只失效声明
    依赖它的槽，其他槽命中缓存；函数拿不到未声明的 document 状态。
11. style 切换时默认槽按继承生效，文档覆盖按槽名保留；`generic` 不是实现里的
    硬编码分支。 

## 10. 实施记录（2026-12-19）：DE2.1 纯函数运行时与槽框架

> 新增独立系统 `eikonal.display`（`code/display/`）；不依赖 eikonal 文档系统，也不改
> 现有 style/排版消费者。设计见 §3–§5；使用者文档见
> [display-functions.md](../../documentation/display-functions.md)。

### 实现

- `eikonal.display` 导出 `display-eval`、`display-call`、`display-format`、
  `make-display-environment`、系统 helper 注册表与槽描述注册表。
- 值：数字、字符串、字符、符号/关键字、`t`/`nil`、正规无环列表和纯函数值。函数值
  不能作为 `format` 参数；`display-pure-value-p` 定义纯数据值边界。
- 特殊形式：`lambda`、`let`/`let*`、`if`、`cond`、`case`、`and`/`or`、`progn`、
  `quote`、`function`。lambda 支持必选、`&optional`（含默认式/ supplied-p）和 `&rest`；
  `&key`/`&aux`/解构按不支持错误处理。
- 内建：控制/类型/比较/算术、字符串（含仅 `'string` 的 `concatenate`）、列表和高阶
  操作（`mapcar`/`remove-if`/`find-if`/`every`/`some`/`reduce`）、`getf`、`funcall`、
  `apply`、`format`。未知 Lisp 函数（`eval`/`setf`/`car`/`random` 等）明确报未知函数。
- 文档局部 helper：`make-display-environment :helpers` 接受 `(name lambda-form)` 定义；
  helper 可互调/递归且只在环境内可见，不能覆盖内建、特殊形式、`t`/`nil`/`otherwise` 或
  系统 helper。系统 helper 由 `register-display-helper` 登记受信 Lisp 函数。
- 预算：`display-budget` 有步数、递归深度、字符串长度、节点上限字段；每次
  `display-eval`/`display-call` 使用全新执行状态。步数/深度/字符串超限报
  `display-budget-exceeded`；节点预算待 DE2.2 构造器出现后消费。
- 受限 `format`：白名单 `~A ~D ~B ~O ~X ~F ~@R ~% ~~`；`A/D/B/O/X/F` 只允许至多一个
  非负整数宽度参数，`~@R` 才允许 `@`；逗号/字符参数、`v`/`#`、`/.../`、`?`、`{`、
  `:`、destination 均拒绝。每次调用（含动态控制串）重新校验；参数必须是纯数据。
- 槽描述注册表：`descriptor` 字段 name/owner/contract-version/context-schema
  （`display-slot-field` 列表）/output-type/default/input-revisions/cache-dependencies；
  同名、非法输出类型、非法版本/字段/schema 列表均在登记时报错；`find`/`list`/
  `unregister` 可用。DE2.1 只保存默认实现，不求值，也不接入 style/消费者。

### 验证

- 新增 `code/display/tests/check-display.lisp`，**47/0**：算术/控制/闭包/可选与
  rest 参数、列表与字符串操作、高阶操作、局部 helper 递归与作用域、系统 helper
  注册/调用/冲突/注销、format 白名单与拒绝、步数/深度/字符串预算与每次重置、未知
  Lisp 函数拒绝、纯值谓词、槽注册/字段 schema/冲突/非法类型/版本/注销。
- 现有系统未改动；`make test` 388/0、`make typesetting-test` 6424/0（新系统不进入
  运行链路）。证据见提交与测试日志。

### 仍待

- DE2.1 的页面入口：`preamble :functions` / `:helpers` 的读取、源码保存、requires
  推导与函数变更版本（计划与 DE2.3 一起接入；运行时/环境 API 已就绪）。
- style 默认槽继承、槽 consumer 调用、上下文 schema 校验/只读快照、缓存键与修订
  刷新；这些属于 DE2.3/DE2.5。
- DE2.2 文档值、构造器、`:string`/`:inline`/`:blocks` 输出校验与节点预算消费。
- 作者效果确认。

## 11. 实施记录（2026-12-19）：DE2.2 文档值、构造器与输出校验

> 在 DE2.1 运行时上增加 `eikonal.display` 对 `eikonal.document` 的纯展示构造器依赖；
> 不接入 style/页面消费（DE2.3 起）。使用文档见
> [display-functions.md](../../documentation/display-functions.md) §5。

### 实现

- 内建构造器：`make-text-run`、`make-line-break`、`make-block`、`make-inline-object`
  和 `seq`。`seq` 把字符串转文字 run、保留节点并递归拼接正规列表。
- 文字属性白名单：`:bold`/`:italic`/`:code`/`:strikethrough`（布尔）与
  `:script`（`:super`/`:sub`）；块属性只允许 `:heading-level`/`:level`（正整数）。
  `:label`、`:id`、`:appendix`、`:link` 等目标/结构身份或外部属性明确拒绝。
- 可展示块 kind 注册表（`register/find/unregister-display-block-kind`），核心登记
  `:paragraph`/`:heading`/`:caption`/`:quote`/`:code`/`:list`/`:list-item`/
  `:table`/`:table-row`/`:table-cell`；构造时校验形状（表格单元格只接受文字或行内
  对象；表格行只含 table-cell；表格只含 table-row/caption；列表只含 list-item）。
- 纯对象构造器注册表（`register/find/unregister-display-object-constructor`）：登记
  同时把构造器加入系统纯 helper；`TEST` 谓词决定对象是否可由 `make-inline-object`
  包装。原值、函数值、节点和文档对象明确拒绝。
- `display-output-valid-p` 校验 `:string`/`:inline`/`:blocks`/`:boolean`/`:number`；
  行内列表允许字符串或行内节点，块槽要求展示块列表；节点递归校验属性、kind、形状
  与行内对象来源。
- 构造器和 `seq` 消费节点预算（`display-budget-max-nodes`），超限报
  `display-budget-exceeded`；生成节点不进入任何 document、没有 label/路径/身份。

### 验证

- `code/display/tests/check-display.lisp` 扩展到 **64/0**：新增文档值构造、`seq`、
  `:string`/`:inline`/`:blocks` 输出校验、非法形状/属性/未知 kind、表格单元格换行
  拒绝、纯对象构造器注册/包装/拒绝原值与函数值、块 kind 注册/注销、节点预算。
- `make test` 388/0、`make typesetting-test` 6424/0（现有系统未改）。
- 既有系统/DE1 检查未受影响。

### 仍待

- 页面 `:functions`/`:helpers` 读取保存、requires 推导、槽函数配置版本和 style
  默认槽接入（DE2.3）。
- 标题三槽与原始计数器（DE2.3）、公式/图表/引用/列表槽（DE2.4）、目录/文前槽
  （DE2.5）、脚注 marker（DE2.6）、生成块/标题页/文献显示（DE2.7）。
- 真实内容子系统（公式/图等）的纯对象构造器、节点/文档总预算、作者效果确认。

## 12. 实施记录（2026-12-19）：DE2.3 首片——标题三槽、原始计数器与页面函数

> 本切片尚未完成：每槽输入修订的细粒度缓存、带样式 inline label 在布局中的
> 原生渲染、provider/requires 推导与加载期诊断、导出面标题显示等仍待做。DE2.3
> 保持 in-progress，不标记 implemented。

### 实现

- 排版编号数据增加 `document-numbering-heading-counters`（原始整数列表）与
  `document-numbering-heading-appendix-levels`；原 `headings` 编号串保留给旧消费者。
- `eikon-style` 新增 `display-slots` 字段（`define-eikon-style` 的 `:display-slots`），
  子 style 与父 style 合并且子项优先；generic/book 提供 `:heading-number`、
  `:heading-name`、`:heading-label` 默认 lambda。
- 新增 `code/eikon/display.lisp`：登记 `:heading-number`/`:heading-name`/
  `:heading-label` 槽描述（owner、契约版本、context schema 字段及输入修订）；
  解析页头 `:functions`（只接受已登记槽，未知槽报错）和 `:helpers`；槽函数按
  “页面覆盖 → style 默认 → legacy fallback”求值并校验输出类型。
- 标题上下文由原始计数器、附录层级、style、default-number/default-name/
  default-label 组成；default-number 与 default-label 从 raw counters + style
  numbering/level label 计算，不再依赖旧编号串。
- 页面 `:functions`/`:helpers` 字段沿用现有页头字段保存；写出时对函数/helper
  源码做页面局部符号迁移，并修复 `%resymbolize-page-local` 把字符串当向量拆分
  的缺陷（保存/重开后控制串恢复为字符串）。
- 接入消费者：
  - TOC 条目用 `:heading-label` 结果；
  - 交叉引用（`cross-reference-display-text`、列表、命令、LaTeX 导出调用点）
    传入 document 并用去尾空白的标题引用标签；
  - 排版新增 `typeset-document-heading-label-map` 泛型，eikon-document 方法把
    `:heading-label` 映射为每标题的行首前缀；简单文档仍走排版层默认表。
- 修改函数 API：`eikon-document-set-display-functions` /
  `eikon-document-set-display-helpers` 校验新配置，失败回滚；成功后标记文档
  修改、清 display slot 缓存、清 layout 缓存、清引用索引缓存并刷新生成块。
- 标题槽结果缓存：eikon-document 携带非序列化 cache；缓存键含槽名、节点、
  槽描述声明的上下文字段值（字段各自带输入修订）、style、页面函数/helper 内容、
  有效函数源。document 修改函数和 style 切换会清缓存；控制串/页面 helper 等
  影响函数求值的配置都显式参与失效。

### 验证

- 新增 `code/eikon/tests/check-eikon-display-slots.lisp` **21/0**：generic/book
  默认槽与继承、原始计数器/附录状态、页面 `:functions`/`:helpers` 读取、
  TOC/xref/版面标题前缀覆盖、保存重开保留源码并保持效果、设置函数后标脏与版面
  缓存失效、重复解析命中槽缓存/改函数失效、style 切换默认槽且页面覆盖保留、
  非法槽/helper/输出类型错误。
- 回归：`make test` 388/0；`make typesetting-test` 6424/0；
  eikon `book` 77/0、`format` 58/0、`front-matter` 19/0、`footnote` 28/0、
  `cross-reference` 23/0、`include` 49/0；`check-eikon-mode` 仍为既有 96/1。
  `eikonal.display` 检查 64/0。

### 仍待（DE2.3）

- 槽缓存把上下文 schema 字段作为输入修订值，尚未把 `input-revisions` 列表单独
  计算成可比较的 revision token，也未接 TOC/引用的只读快照缓存。
- `:heading-label` 返回带样式 text-run 时，布局已按 run 渲染样式（§13）；TOC
  和交叉引用目前仍展平为文本。
- 页面 `:functions`/`:helpers` 中 provider helper/构造器到 `:requires` 的推导、
  缺失 provider 的只读打开/诊断，以及编辑函数的用户命令（当前 API 可改，尚无
  命令面）。
- LaTeX 导出中标题编号本身仍走旧路径；style 切换已补默认槽/页面覆盖测试和
  layout 失效。
- DE2.4–DE2.7 尚未开工；作者效果确认。

## 13. 实施记录（2026-12-19）：DE2.3 补记——带样式 inline 标题标签的版面渲染

> 布局侧已保留 `:heading-label` 返回的 text-run 样式；TOC 条目和交叉引用显示
> 仍使用展平文本，留待各自组合槽（DE2.4/DE2.5）或后续补记。

### 实现

- `eikon-heading-label-for-node` 的原始 inline 结果现在由 eikonal 的
  `typeset-document-heading-label-map` 方法直接交给排版层，不再在取表前展平。
- 排版层新增 `%prefix-block-line-label`：字符串标签仍走旧单 box 路径；节点/节点
  列表标签为每个文字 run/字符串生成一个 decoration box，文字 run 经 `%context-for`
  叠加当前标题级样式，保留 :bold/:italic/:script 等属性。前缀 box 仍是
  `:line-prefix` 无文档位置的生成盒。
- 页面函数的 `:heading-label` 输出类型校验、缓存和改函数/style 失效沿用原路径。

### 验证

- `check-eikon-display-slots.lisp` 增至 **22/0**：新增“带样式 inline 标题标签在
  版面保留样式”，页面函数返回粗体文字 run，排版后检查独立前缀 box、粗体/常规
  style 哨兵和拼接文本。
- 回归：`make test` 388/0；`make typesetting-test` 6424/0；eikon `book` 77/0、
  `format` 58/0、`front-matter` 19/0、`footnote` 28/0、`cross-reference` 23/0、
  `include` 49/0；`eikonal.display` 64/0；脚注 GUI 探针 8/8、正文编辑 10/10；
  `check-eikon-mode` 既有 96/1。

### 仍待（DE2.3）

- TOC 条目已保留 inline label 样式（§14）；交叉引用显示仍被展平，需要引用组合槽
  和带样式文本 run 的引用渲染。
- provider/`:requires` 诊断、函数编辑命令、导出侧标题显示。

## 14. 实施记录（2026-12-19）：DE2.3 补记——TOC 的 inline 标题标签样式

> 版面之后，TOC 条目也保留 `:heading-label` 返回的文字 run 样式；交叉引用显示
> 仍使用展平的引用标签。

### 实现

- TOC 行现在同时提供 `:nodes`（indent 文字 run、标题标签节点、分隔空格、标题文字
  与链接属性）和旧 `:text` 摘要；`%generated-lines->children` 支持带节点的行，
  保留输入行节点顺序并追加换行。
- 标签节点中的文字 run 在附加 TOC `:link` 属性时保留自身 `:bold`/`:italic` 等
  属性；非文字节点保持原样。标题文字/缩进/空格仍带链接，TOC 链接交互不变。
- 交叉引用仍走 `eikon-heading-reference-label` 的展平字符串，留待引用展示槽。

### 验证

- `check-eikon-display-slots.lisp` 增至 **23/0**：TOC 条目内 bold 文字 run
  保留 `:bold` 与 `:link`，标题文字节点带链接，纯文本与旧 TOC 一致。
- 回归：`make test` 388/0；`make typesetting-test` 6424/0；eikon `book` 77/0、
  `format` 58/0、`front-matter` 19/0、`footnote` 28/0、`cross-reference` 23/0、
  `include` 49/0；`eikonal.display` 64/0；脚注 GUI 8/8、正文编辑 10/10；
  `check-eikon-mode` 既有 96/1。

### 仍待（DE2.3）

- 交叉引用中的 inline label 样式/组合槽、provider/`:requires` 诊断、函数编辑
  命令、导出侧标题显示。

## 15. 实施记录（2026-12-19）：DE2.6 脚注 marker 槽

> 本轮由 DE2.6 交付 `:footnote-marker` 的默认与页面覆盖，接上 DE1.3 的脚注对象；
> 同时更新 DE2.3 状态为“已实现（待作者效果确认）”，其余跨切片项保留在后续切片。

### 实现

- 新槽 `:footnote-marker`：owner `eikonal.eikon`，输出 `:inline`，上下文
  `:number`、`:style`、`:mode`、`:default-marker`。`:mode` 为 `:reference`
  （正文上标）或 `:text`（注文区/TOC/可访问文本）。
- generic style 默认实现：reference 面返回数字（保持正文上标数字），text 面返回
  `[n]`（保持原可访问标记与 TOC/注文区显示）；book 继承。页面 `:functions` 可覆盖
  两个面并可读取 `:mode`；输出类型经运行时校验。
- `eikon-update-footnotes` 在编号/注文正文刷新时解析两个面的 marker，存入脚注对象
  的非序列化槽；`eikonal-document-set-display-functions/-helpers` 与 style 切换会
  重算 marker。槽缓存、节点身份与函数配置失效沿用标题槽缓存基础。
- `footnote-marker-text` 使用 text 面；排版/绘制使用的 reference 面由
  `%footnote-marker-render-text` 取；两者仍经过 superscript 缩放/抬升绘制。
- LaTeX 导出默认仍用 `\footnote` 自动编号；当有效 reference marker 不再是默认数字
  时显式报错“不支持自定义脚注标记”，不静默导出错误编号。

### 验证

- `check-eikon-display-slots.lisp` 增至 **26/0**：默认 reference/text 标记、
  页面 marker 覆盖及改函数即时刷新、非法输出类型报错。
- `check-eikon-footnote.lisp` 增至 **29/0**：新增自定义 marker 的 LaTeX 导出显式
  报错；默认脚注/编号/注文区/导出用例保持通过。
- 回归：`make test` 388/0；`make typesetting-test` 6424/0；eikon `book` 77/0、
  `format` 58/0、`front-matter` 19/0、`footnote` 29/0、`cross-reference` 23/0、
  `include` 49/0；`eikonal.display` 64/0；脚注 GUI 8/8、正文编辑 10/10；
  `check-eikon-mode` 既有 96/1。

### 仍待（DE2.6）

- marker 输出为 inline text-run 时目前展平后绘制，样式/行内对象渲染尚未保留。
- LaTeX 导出的自定义 marker 仅是显式报错；若要支持，需要单独设计
  `\footnotemark`/`\footnotetext` 或编号宏策略。
- provider/`:requires` 诊断、函数编辑命令与 DE2.4/DE2.5/DE2.7 仍待。

## 16. 实施记录（2026-12-19）：DE2.4 首片——列表 marker 槽

> 从列表项开始落地 DE2.4；公式/图表/代码/引用槽仍待做。

### 实现

- 新槽 `:list-marker`：owner `eikonal.eikon`，输出 `:inline`，上下文
  `:kind`（`:unordered`/`:ordered`/`:task`）、`:marker`、`:checked`、`:style`、
  `:default-marker`。
- generic 默认返回 `:default-marker`，即原来的圆点/任务框/源码 marker 规则；
  页面 `:functions` 可覆盖。输出类型经运行时校验，槽结果进入 display slot 缓存。
- 排版层新增 `typeset-document-list-marker` 通用方法；eikon 方法把有效 marker
  展开为字符串交给列表项排版，宽度预留与行首 box 插入保持原路径。inline marker
  目前展平，样式未保留。
- LaTeX 导出仍用 itemize/`\item` 近似列表；有效 marker 偏离默认 marker 时显式报
  “自定义列表标记不支持”，不静默丢自定义标记。

### 验证

- `check-eikon-display-slots.lisp` 增至 **30/0**：默认 bullet/ordered/task marker
  与上下文 kind、页面列表 marker 覆盖进入版面、非法输出类型、LaTeX 自定义列表
  marker 显式报错。
- 回归：`make test` 388/0；`make typesetting-test` 6424/0；eikon `book` 77/0、
  `format` 58/0、`front-matter` 19/0、`footnote` 29/0、`cross-reference` 23/0、
  `include` 49/0；`eikonal.display` 64/0；脚注 GUI 8/8、正文编辑 10/10；
  `check-eikon-mode` 既有 96/1。

### 仍待（DE2.4）

- 公式 `:equation-number` / `:equation-label`，图表/代码的
  `:object-name` / `:object-number` / `:caption-prefix`，交叉引用
  `:reference-label` 与共享 DE1.1 题注表示。
- 列表 marker 的带样式 inline 绘制；LaTeX 自定义列表标记支持（当前显式报错）。

## 17. 实施记录（2026-12-19）：DE2.4 第二片——公式编号与 label 槽

### 实现

- 新槽 `:equation-number`（`:string`）与 `:equation-label`（`:inline`）。上下文含
  `:number`、`:counter`、`:label`（公式的 label）、`:style`、
  `:default-number`、`:default-label`；`:equation-label` 解析前先把已解析的
  `:equation-number` 结果放进 `:number`，因此页面改号会连带进入默认包裹。
- generic 默认：number 返回原始数字，label 返回 `(n)`；页面 `:functions` 可覆盖。
  输出类型校验与 display slot 缓存沿用现有基础。
- 排版层新增 `typeset-document-equation-label-map` 通用方法；eikon 方法为所有编号
  公式返回 `:equation-label` 的展平字符串，布局用它替代原本的 `(n)` 表。inline
  label 目前展平，样式未保留。
- LaTeX 导出仍用 `equation*` + `\tag{number}`；有效 `:equation-label` 偏离默认
  `(n)` 时显式报“自定义公式标号不支持”。

### 验证

- `check-eikon-display-slots.lisp` 增至 **34/0**：默认公式 number/label 与上下文、
  页面公式编号/label 覆盖进入版面、非法输出类型、LaTeX 自定义公式标号显式报错。
- 回归：`make test` 388/0；`make typesetting-test` 6424/0；eikon `book` 77/0、
  `format` 58/0、`front-matter` 19/0、`footnote` 29/0、`cross-reference` 23/0、
  `include` 49/0；`eikonal.display` 64/0；`check-eikon-mode` 既有 96/1。

### 仍待（DE2.4）

- 图表/代码 `:object-name` / `:object-number` / `:caption-prefix` 与交叉引用
  `:reference-label`；共享 DE1.1 题注表示。
- 公式 label 的带样式 inline 绘制；LaTeX 自定义公式标号支持；交叉引用中的公式
  标签目前仍走既有 style 路径。

## 18. 实施记录（2026-12-19）：DE2.4 第三片——交叉引用 reference-label 槽

### 实现

- 新槽 `:reference-label`（`:inline`），上下文含 `:kind`、`:number`、`:label`、
  `:caption`、`:style`、`:default-label`；`:default-label` 是既有
  `cross-reference-display-label` 的结果。
- generic 默认返回 `:default-label`；页面 `:functions` 可覆盖。输出类型校验与
  display slot 缓存沿用现有基础。
- `cross-reference-display-text` 对已解析 entry 优先解析 `:reference-label`，
  再展平为字符串显示；悬空/未加载分支保持原样。LaTeX 内联引用也走该函数，因此
  自动获得同一覆盖（仍是展平文本）。
- 交叉引用的题注/LOF 标签仍走 `cross-reference-caption-label`，留给
  object/caption-prefix 槽。

### 验证

- `check-eikon-display-slots.lisp` 增至 **36/0**：页面 reference-label 覆盖并随改
  函数刷新、非法输出类型校验。
- 回归：`make test` 388/0；`make typesetting-test` 6424/0；eikon `book` 77/0、
  `format` 58/0、`front-matter` 19/0、`footnote` 29/0、`cross-reference` 23/0、
  `include` 49/0；`eikonal.display` 64/0；脚注 GUI 8/8、正文编辑 10/10；
  `check-eikon-mode` 既有 96/1。

### 仍待（DE2.4）

- 图表/代码 `:object-name` / `:object-number` / `:caption-prefix` 与共享 DE1.1
  题注表示；交叉引用/题注的带样式 inline 绘制。
- LaTeX 自定义公式/列表/脚注标记支持仍为显式报错；交叉引用题注标签尚未走新槽。

## 19. 实施记录（2026-12-19）：DE2.4 第四片——图表/代码 object 与 caption-prefix 槽

### 实现

- 新槽 `:object-name`（string）、`:object-number`（string）、`:caption-prefix`
  （inline），上下文含 `:kind`、`:number`、`:name`、`:label`、`:caption`、`:style`、
  `:default-name`、`:default-number`、`:default-prefix`。
- 默认 name/number 从 style 的 `:cross-references` 记录推导：name 取
  `:caption-format`（无则 `:format`）的字面前缀；number 从 `:format` 的字面
  前缀/后缀中剥出；caption-prefix 在 style 有 `:caption-format` 时用它包裹
  number，否则用 `name number`。`:caption-prefix` 解析前先算好 `:object-name`/
  `:object-number`，所以页面改组件会进入默认组合。
- generic 默认槽分别返回 `:default-name`/`:default-number`/`:default-prefix`；
  页面 `:functions` 可覆盖；输出校验与缓存沿用现有基础。
- `typeset-block-prefix`（caption 子块）、`typeset-block-caption`（table/code 的
  `:caption` 属性）、`figure-resolved-caption` 与 LaTeX 的 caption 文本/题注块都
  改走有效 `:caption-prefix`；失败时才回退旧 `cross-reference-caption-label`。
  因此页面覆盖进入版面与导出。inline caption-prefix 目前展平，样式未保留。
- LOF/LOT 条目仍用 reference label；新的 `:list-of-entry` 槽留待 DE2.5。

### 验证

- `check-eikon-display-slots.lisp` 增至 **40/0**：generic code 的默认
  name/number/caption-prefix、numeric 表的 `TABLE`/`I`/`TABLE I.`、页面
  object-number/caption-prefix 覆盖进入版面与 LaTeX 导出、非法输出类型。
- 回归：`make test` 388/0；`make typesetting-test` 6424/0；eikon `book` 77/0、
  `format` 58/0、`front-matter` 19/0、`footnote` 29/0、`cross-reference` 23/0、
  `include` 49/0、`figure` 45/0；`eikonal.display` 64/0；脚注 GUI 8/8、正文编辑
  10/10；`check-eikon-mode` 既有 96/1。

### 仍待（DE2.4）

- 带样式 inline caption-prefix 的绘制；LOF/LOT 条目槽（DE2.5）；LaTeX 自定义
  marker 支持；按作者确认调整 name/number 推导。

## 20. 实施记录（2026-12-19）：DE2.5 首片——front-matter/metadata label 槽

### 实现

- 新槽 `:front-matter-label`（inline），上下文 `:kind`（`:keywords`/`:abstract` 等）、
  `:style`、`:default-label`。默认值沿用 `eikon-front-matter-label`（keywords 为
  “关键词”，其他为空）；页面 `:functions` 可覆盖。
- 新槽 `:metadata-label`（inline），上下文 `:field`（`:title`/`:subtitle`/
  `:author`/`:date`/`:edition`）、`:style`、`:default-label`（默认空）。页面可覆盖。
- keywords/abstract 的 `typeset-block-prefix` 现在读 `:front-matter-label`；
  LaTeX keywords 标签也读取该槽。标题页生成行在 title/subtitle 标记之后、以及
  author/date/edition 值之前插入有效 metadata label；默认空值保持原显示不变。
- 输出类型校验与 display slot 缓存沿用现有基础；label 为 inline 时展平。

### 验证

- `check-eikon-display-slots.lisp` 增至 **42/0**：front-matter label 覆盖进入
  keywords/abstract 版面、metadata label 进入标题页（author/title 覆盖、date 无
  伪标签）。
- 回归：`make test` 388/0；`make typesetting-test` 6424/0；eikon `book` 77/0、
  `format` 58/0、`front-matter` 19/0、`footnote` 29/0、`cross-reference` 23/0、
  `include` 49/0、`figure` 45/0；`eikonal.display` 64/0；脚注 GUI 8/8、正文编辑
  10/10；`check-eikon-mode` 既有 96/1。

### 仍待（DE2.5）

- `:toc-entry` / `:list-of-entry` 槽，标题/目录只读快照与修订、缓存键明确；
  带样式 inline 标签绘制；LOF/LOT 新槽。

## 21. 实施记录（2026-12-19）：DE2.5 第二片——toc-entry 槽

### 实现

- 新槽 `:toc-entry`（inline），上下文含 `:level`、`:number`、`:name`、`:label`
  （inline）、`:title`、`:id`、`:style`、`:default-entry`（inline）。
- default-entry 由已解析的 `:heading-label` 节点 + 一个空格 + 标题文字构建，
  保留标签的 inline 样式；generic 默认返回 `:default-entry`；页面可覆盖。
- `eikon-toc-lines` 先解析 `:toc-entry`，再由系统追加缩进、链接与深度/换行；
  页面 override 的 inline 节点同样保留样式并合并 `:link`。`:text` 摘要从最终
  节点展平。
- 输出类型校验与 display slot 缓存沿用现有基础。

### 验证

- `check-eikon-display-slots.lisp` 增至 **44/0**：页面 `:toc-entry` 覆盖进入 TOC、
  文字节点保留 `#one` 链接、非法输出类型在加载/生成时报错；既有默认 TOC 样式
  与链接测试保持通过。
- 回归：`make test` 388/0；`make typesetting-test` 6424/0；eikon `book` 77/0、
  `format` 58/0、`front-matter` 19/0、`footnote` 29/0、`cross-reference` 23/0、
  `include` 49/0、`figure` 45/0；`eikonal.display` 64/0；脚注 GUI 8/8、正文编辑
  10/10；`check-eikon-mode` 既有 96/1。

### 仍待（DE2.5）

- `:list-of-entry`、标题/目录只读快照与独立修订/缓存键；LOF/LOT 新槽；
  带样式 inline 的 metadata/front-matter label 绘制。

## 22. 实施记录（2026-12-19）：DE2.5 第三片——list-of-entry 槽与 DE2.5 完成

### 实现

- 新槽 `:list-of-entry`（inline），上下文 `:kind`、`:number`、`:label`、
  `:caption`、`:reference-label`、`:style`、`:default-entry`；默认 entry 沿用
  `reference-label  caption  [label]` 生成格式。
- generic 默认返回 `:default-entry`；页面 `:functions` 可覆盖。LOF/LOT/label-index
  的生成行改由该槽输出节点，系统继续负责行/块与条目顺序；样式与 `:text` 摘要从
  最终节点得到。
- 输出类型校验与 display slot 缓存沿用现有基础。DE2.5 的四个槽均已落地；只读
  快照/revision token 目前由上下文 schema 的派生值承担，尚未冻结独立 API。

### 验证

- `check-eikon-display-slots.lisp` 增至 **46/0**：页面 `:list-of-entry` 覆盖进入
  LOF/LOT、非法输出类型在生成时报错；既有 LOF/LOT/label-index 文本测试保持通过。
- 回归：`make test` 388/0；`make typesetting-test` 6424/0；eikon `book` 77/0、
  `format` 58/0、`front-matter` 19/0、`footnote` 29/0、`cross-reference` 23/0、
  `include` 49/0、`figure` 45/0；`eikonal.display` 64/0；脚注 GUI 8/8、正文编辑
  10/10；`check-eikon-mode` 既有 96/1。

### 仍待（DE2.5）

- 独立只读快照对象与可比较 revision token；metadata/front-matter label 的带样式
  inline 绘制；LOF/LOT 条目链接策略（当前维持无链接）与作者确认。

## 23. 实施记录（2026-12-19）：DE2.7 首片——citation-label 槽（numeric）

### 实现

- 新槽 `:citation-label`（inline），上下文 `:keys`、`:numbers`、`:labels`、
  `:missing`、`:style`、`:default-label`。numeric style 的 `:default-label` 保持
  现有 `[1, 3]`/`[key?]` 生成；页面 `:functions` 可覆盖。
- generic 默认返回 `:default-label`；`eikon-citation-display-body` 在 numeric
  style 下先解析该槽并展平；空结果回退原 numeric body。非 numeric style 仍返回
  NIL，让 ebib 的 author-year 显示路径继续工作。
- 输出类型校验与 display slot 缓存沿用现有基础。作者年引用显示仍由 ebib 的
  provider（其显示 struct 把非 NIL body 视为 numeric）负责，尚未能通过该槽控制。

### 验证

- `check-eikon-display-slots.lisp` 增至 **49/0**：numeric citation 默认 `[1]`、
  页面 `:citation-label` 覆盖为 `C1`、非法输出类型报错（用测试 citation stub 与
  ebib page contract stub）。
- 回归：`make test` 388/0；`make typesetting-test` 6424/0；eikon `book` 77/0、
  `format` 58/0、`front-matter` 19/0、`footnote` 29/0、`cross-reference` 23/0、
  `include` 49/0、`figure` 45/0、`bibliography` 4/0；`eikonal.display` 64/0；
  脚注 GUI 8/8、正文编辑 10/10；`check-eikon-mode` 既有 96/1。

### 仍待（DE2.7）

- `:bibliography-entry` 块级槽；生成块内容/标题页整体生成槽；author-year
  citation-label 与 ebib provider 的共同接入；带样式 inline citation label 绘制。

## 24. 实施记录（2026-12-19）：DE2.7 第二片——bibliography-entry 槽

### 实现

- 新槽 `:bibliography-entry`（`:blocks`），上下文 `:key`、`:number`、`:label`、
  `:title`、`:style`、`:default-entry`；默认实现把 `:default-entry` 包成一个
  `:paragraph` 块，页面 `:functions` 可返回一个或多个展示块。
- 参考文献生成块改为从该槽取 children（仍是生成块，不写盘）；`:bibliography`
  布局/后续导出可继续用块树。旧的 `eikon-bibliography-lines` 保留为字符串回退，
  文字生成与记录排序共享同一 `eikon-bibliography-records` 辅助。
- 输出类型校验与 display slot 缓存沿用现有基础；作者年 citation-label、LaTeX
  参考文献导出接入与全局生成块内容槽仍待做。

### 验证

- `check-eikon-display-slots.lisp` 增至 **52/0**：默认 bibliography-entry 生成
  段落块且保留 `[1]  probe-key` 文本、页面块覆盖 `BIB<probe-key>`、非法输出类型
  在生成时报错。
- 回归：`make test` 388/0；`make typesetting-test` 6424/0；eikon `book` 77/0、
  `format` 58/0、`front-matter` 19/0、`footnote` 29/0、`cross-reference` 23/0、
  `include` 49/0、`figure` 45/0、`bibliography` 4/0；`eikonal.display` 64/0；
  脚注 GUI 8/8、正文编辑 10/10；`check-eikon-mode` 既有 96/1。

### 仍待（DE2.7）

- author-year citation-label 与 ebib provider 共同接入；LaTeX 参考文献导出使用
  `:bibliography-entry`；生成块内容/标题页整体生成槽与样式化块渲染。

## 25. 实施记录（2026-12-19）：DE2.7 第三片——LaTeX 文献条目使用 bibliography-entry

### 实现

- `eikon-latex-bibliography` 在写出 `\bibitem` 时解析 `:bibliography-entry`：
  - 有效条目的纯文本与旧 `%eikon-bibliography-line` 相同（默认/无覆盖）时，继续
    只写标题，保持既有 LaTeX 输出。
  - 有效条目偏离默认时，把槽输出的展示块用现有 LaTeX 块导出器渲染为条目内容；
    `\bibitem` 的可选编号/标签仍由引用索引决定。
  - 无槽结果/无导出文档时回退旧路径。
- 默认条目仍由 generic 的 `:paragraph` 块表示；新增测试覆盖默认导出保持不变与
  自定义块进入 LaTeX。

### 验证

- `check-eikon-display-slots.lisp` 增至 **53/0**：自定义 `:bibliography-entry`
  进入 LaTeX 导出的 `\bibitem` 内容。
- 回归：`make test` 388/0；`make typesetting-test` 6424/0；eikon `book` 77/0、
  `format` 58/0、`front-matter` 19/0、`footnote` 29/0、`cross-reference` 23/0、
  `include` 49/0、`figure` 45/0、`bibliography` 4/0；`eikonal.display` 64/0；
  脚注 GUI 8/8、正文编辑 10/10；`check-eikon-mode` 既有 96/1。

### 仍待（DE2.7）

- author-year citation-label 与 ebib provider 接入；生成块内容/标题页整体生成槽；
  自定义 bibliography-entry 块与 `\bibitem` 标签重复时的进一步策略与作者确认。

## 26. 实施记录（2026-12-19）：DE2.3 补记——展示函数/helper 编辑命令

### 实现

- 新增命令 `eikon-set-display-function` / `eikon-set-display-helper`：提示槽名或
  helper 名，再提示 Lisp 形式；空形式移除对应项，非空形式替换/追加。读取使用
  `*read-eval* nil` 并拒绝尾随内容；写入经现有
  `eikon-document-set-display-functions`/`-helpers` 校验、标脏与缓存失效。
- 新增 `eikon-display-functions-updated` / `eikon-display-helpers-updated` 纯辅助：
  按名字大小写不敏感替换，保留其余项与已有名字符号；页面保存/重开仍走既有
  resymbolize 路径。
- 命令通过 `api:define-user-command` 注册（M-x 可见），未新增默认键位；测试覆盖
  命令注册、函数表单读取和 helper 更新后的保存/重开效果（真实 frame 的交互体验
  仍待作者确认）。

### 验证

- `check-eikon-display-slots.lisp` 增至 **55/0**：函数/helper 编辑辅助更新后
  label 生效并保存重开、两个命令注册、表单读取拒绝尾随内容。
- 回归：`make test` 388/0；`make typesetting-test` 6424/0；eikon `book` 77/0、
  `format` 58/0、`front-matter` 19/0、`footnote` 29/0、`cross-reference` 23/0、
  `include` 49/0、`figure` 45/0、`bibliography` 4/0；`eikonal.display` 64/0；
  脚注 GUI 8/8、正文编辑 10/10；`check-eikon-mode` 既有 96/1。

### 仍待（DE2.3）

- provider/`:requires` 诊断、交叉引用 inline 样式、导出标题显示；编辑命令的真实
  交互 frame 验收与作者效果确认。

## 27. 实施记录（2026-12-19）：DE2.3 补记——展示 helper 的 provider requires 推导

### 实现

- 新增 `eikon-display-required-providers`：扫描当前页 `:functions`/`:helpers`
  的源码形式，对函数调用位置（含 `#'`/`function` 形式）查已登记的系统 display
  helper/对象构造器，按 helper 的 `:owner` 转成 provider 名（`:core`、
  `:eikonal.display` 排除；其他 owner 写成小写字符串）。
- 写端 `%writer-requires` 将展示函数/helper 的 provider 并入 `:requires`，与正文
  元素/定义/导言命令的推导排序去重；未知/不在 requires 的 provider 只读诊断仍未
  实现。
- 该扫描只把已登记系统 helper/构造器当 provider 来源，不直接执行函数体；页面
  操作符若被函数直接调用，未纳入本次推导。
- 与现有 setter 的行为兼容：编辑函数/helper 后保存会保留其 provider 需求。

### 验证

- `check-eikon-display-slots.lisp` 增至 **56/0**：临时注册 owner 为
  `:test-provider` 的展示 helper，页面函数引用后 `eikon-display-required-providers`
  返回 `test-provider`，保存文件写入该 provider。
- 回归：`make test` 388/0；`make typesetting-test` 6424/0；eikon `book` 77/0、
  `format` 58/0、`front-matter` 19/0、`footnote` 29/0、`cross-reference` 23/0、
  `include` 49/0、`figure` 45/0、`bibliography` 4/0；`eikonal.display` 64/0；
  脚注 GUI 8/8、正文编辑 10/10；`check-eikon-mode` 既有 96/1。

### 仍待（DE2.3）

- 缺失 provider 的只读打开/诊断、页面操作符在展示函数中的 provider 推导、引用
  inline 样式、导出标题显示；编辑命令真实 frame 验收与作者效果确认。

## 28. 实施记录（2026-12-19）：DE2.3 补记——LaTeX 标题显示覆盖的显式报错

### 实现

- 新增 `eikon-heading-display-overridden-p`：检测页面 `:functions` 是否覆盖
  `:heading-number`/`:heading-name`/`:heading-label`。
- `eikon-export-latex` 在存在标题且页面覆盖了这些槽时显式报错，不一边使用 LaTeX
  自动编号一边叠加自定义 label；未覆盖时保持原自动编号路径。
- 该检查只看页面函数，不检查 style 自带的展示槽；style 默认标签仍依赖 LaTeX/ctex
  的自动编号行为，作者若要自定义 style 标题显示仍需另行设计。

### 验证

- `check-eikon-display-slots.lisp` 增至 **57/0**：页面覆盖 `:heading-label` 时
  LaTeX 导出报“标题显示”不支持。
- 回归：`make test` 388/0；`make typesetting-test` 6424/0；eikon `book` 77/0、
  `format` 58/0、`front-matter` 19/0、`footnote` 29/0、`cross-reference` 23/0、
  `include` 49/0、`figure` 45/0、`bibliography` 4/0；`eikonal.display` 64/0；
  脚注 GUI 8/8、正文编辑 10/10；`check-eikon-mode` 既有 96/1。

### 仍待（DE2.3）

- 交叉引用 inline 样式；缺失 provider 只读诊断；编辑命令真实 frame 验收与作者
  确认；style 级自定义标题显示的导出策略。

## 29. 实施记录（2026-12-19）：DE2.3 补记——交叉引用 inline 样式运行

### 实现

- 新增交叉引用对象运行时槽 `%display-runs` 与
  `cross-reference-cached-display-runs`：排版时把 `:reference-label` 的 inline
  节点规范成 `(text attributes width)` runs，保留文字 run 的属性；旧缓存文字仍
  供可访问文本/命令/呈现使用。
- `api:draw-inline-object` 在 runs 存在时按 run 绘制：支持 `:bold`/`:italic` 与
  `:code`（family 切换），其余属性保留但不参与当前绘制；对象级 superscript
  缩放/抬升仍适用。宽度按 run 宽度预留，宽度度量仍未把粗体/斜体字体的真实 advance
  单独计入。
- 没有 runs 或悬空引用时退回原单字符串绘制；`cross-reference-display-text` 行为
  不变。

### 验证

- `check-eikon-display-slots.lisp` 增至 **58/0**：页面 `:reference-label` 返回粗体
  `B` + 常规 `1` 的 inline 节点，排版后对象缓存 runs 的文本为 `B1`、粗体属性保留。
- 回归：`make test` 388/0；`make typesetting-test` 6424/0；eikon `book` 77/0、
  `format` 58/0、`front-matter` 19/0、`footnote` 29/0、`cross-reference` 23/0、
  `include` 49/0、`figure` 45/0、`bibliography` 4/0；`eikonal.display` 64/0；
  脚注 GUI 8/8、正文编辑 10/10；`check-eikon-mode` 既有 96/1。

### 仍待（DE2.3）

- 缺失 provider 只读诊断；编辑命令真实 frame 验收与作者确认；style 级标题显示的
  导出策略；交叉引用 run 的 :script/:strikethrough 绘制与真实字体宽度度量。

## 30. 实施记录（2026-12-19）：DE2.3 补记——缺 provider 的前言字段页面只读打开

### 实现

- 页面对象新增 `document-field-placeholders-p`；`file-io` 在读完导言、空壳包
  清理前扫描导言字段值，若含 placeholder-package 符号则标为只读，并保留该状态。
- 页面字段引用了未加载 provider 时，`eikonal-document-from-page` 仍构造只读
  文档并给出诊断消息；`eikonal-document-load` 对这类页面跳过生成块求值，避免
  排版前把缺失 helper 跑崩（生成块在 provider 加载并重开后恢复）。
- 该检测覆盖 `:functions`/`:helpers`/`:commands` 等所有导言字段，不执行字段内容；
  页面元素中的缺 provider 原来就由 placeholder 机制只读打开。

### 验证

- `check-eikon-display-slots.lisp` 增至 **59/0**：要求缺失 provider 且 `:functions`
  引用其 helper 的页面加载成功并只读，空壳包读完后删除。
- 回归：`make test` 388/0；`make typesetting-test` 6424/0；eikon `book` 77/0、
  `format` 58/0、`front-matter` 19/0、`footnote` 29/0、`cross-reference` 23/0、
  `include` 49/0、`figure` 45/0、`bibliography` 4/0；`eikonal.display` 64/0；
  脚注 GUI 8/8、正文编辑 GUI 10/10（首次探针一次抖动，重跑通过）；
  `check-eikon-mode` 既有 96/1。

### 仍待（DE2.3）

- 编辑命令真实 frame 验收与作者确认；style 级标题显示导出策略；交叉引用
  run 的 :script/:strikethrough 绘制与真实字体宽度；目录/引用只读快照的细化。

## 31. 实施记录（2026-12-19）：DE2.3 补记——交叉引用 runs 的 script/strikethrough

### 实现

- 交叉引用 run 的绘制支持 `:script :super/:sub`：使用
  `+script-size-ratio+` 与 super/sub rise 调整字号和基线，并把预留宽度按脚本
  比例缩放；`:strikethrough t` 在 run 基线附近画一条删除线。
- 文字 run 的 `:bold`/`:italic`/`:code` 逻辑保持；对象级 superscript 仍作用于
  整个标记。
- 真实粗体/斜体字体 advance 仍未参与宽度度量；删除线位置为近似值，需作者视觉
  确认。

### 验证

- `check-eikon-display-slots.lisp` 保持 **59/0**：页面 reference-label 返回
  `:bold` 的 `B`、常规 `1`、带 `:script :super` + `:strikethrough t` 的 `2`，
  排版后 runs 文本为 `B12` 且属性保留（绘制路径用现有 GUI 探针回归）。
- 回归：`make test` 388/0；`make typesetting-test` 6424/0；eikon `book` 77/0、
  `format` 58/0、`front-matter` 19/0、`footnote` 29/0、`cross-reference` 23/0、
  `include` 49/0、`figure` 45/0、`bibliography` 4/0；`eikonal.display` 64/0；
  脚注 GUI 8/8、正文编辑 10/10；`check-eikon-mode` 既有 96/1。

### 仍待（DE2.3）

- 真实字体 advance 宽度、删除线视觉与作者确认；编辑命令真实 frame 验收；
  style 级标题显示导出策略。

## 32. 实施记录（2026-12-19）：DE2.3 补记——交叉引用 runs 使用 stream 字体宽度

### 实现

- `inline-object-typeset-box` 在有 `stream` 时取 medium text style 作为基准，
  按 run 的 `:bold`/`:italic`/`:code` 构造实际文本样式并用 `measure-run` 量宽；
  无 stream/固定度量时回退原 nil-style 量宽。
- 对象级 superscript 缩放与 run 的 `:script` 比例仍作为后续比例因子叠加到宽度；
  高度/深度仍按整段 render 计算。
- GUI 下的粗体/斜体/code run 宽度开始反映真实字体 advance；固定度量测试保持兼容。

### 验证

- `check-eikon-display-slots.lisp` 增至 **60/0**：在离屏 CLIM raster stream +
  metrics 下排版，粗体 `B` 与常规 `1` 的 run 宽度分别等于对应字体样式的
  `measure-run` 结果。
- 回归：`make test` 388/0；`make typesetting-test` 6424/0；eikon `book` 77/0、
  `format` 58/0、`front-matter` 19/0、`footnote` 29/0、`cross-reference` 23/0、
  `include` 49/0、`figure` 45/0、`bibliography` 4/0；`eikonal.display` 64/0；
  脚注 GUI 8/8、正文编辑 10/10；`check-eikon-mode` 既有 96/1。

### 仍待（DE2.3）

- 编辑命令真实 frame 验收与作者确认；style 级标题显示导出策略；删除线视觉与
  交叉引用 run 的视觉验收。

## 33. 实施记录（2026-12-19）：DE2.3 补记——style 级标题显示的导出显式报错

### 实现

- 新增 `eikon-style-heading-display-overridden-p`：比较 style 的
  `:heading-number`/`:heading-name`/`:heading-label` 来源与内置 generic/book 的
  来源；出现不同来源即视为自定义 style 标题显示。
- `eikon-export-latex` 在文档有标题且页面函数或 style 覆盖标题显示时显式报错；
  generic/book 默认来源及仅继承它们的 style 仍走原 LaTeX 自动编号路径。
- 该策略覆盖页面与 style 两层自定义；单纯改 style `:levels` 文字但仍未改显示
  槽的情况不在本次检测内（仍依赖 LaTeX/ctex 自动编号）。

### 验证

- `check-eikon-display-slots.lisp` 增至 **61/0**：临时登记 extends generic 且覆盖
  `:heading-label` 的 style，带标题页面 LaTeX 导出报“标题显示”不支持。
- 回归：`make test` 388/0；`make typesetting-test` 6424/0；eikon `book` 77/0、
  `format` 58/0、`front-matter` 19/0、`footnote` 29/0、`cross-reference` 23/0、
  `include` 49/0、`figure` 45/0、`bibliography` 4/0；`eikonal.display` 64/0；
  脚注 GUI 8/8、正文编辑 10/10；`check-eikon-mode` 既有 96/1。

### 仍待（DE2.3）

- 编辑命令真实 frame 验收与作者确认；删除线视觉/交叉引用视觉与作者确认；
  `:levels` 文字与 LaTeX 自动编号的进一步对齐策略。

## 34. 实施记录（2026-12-19）：DE2.3 补记——编辑命令的离屏 frame 验收

### 实现

- 新增 `dev/probes/check-de2-display-command.lisp`：在离屏 editor frame 中打开
  `.eikon` 页面，stub 命令行读取器后调用
  `eikon-set-display-function` 与 `eikon-set-display-helper`，验证命令在当前
  frame/session 上改函数、改 helper、标题标签生效、保存重开仍生效，并写截图。
- 命令代码未改动；本次验证命令 wrapper 与真实 frame 的当前文档/session 交互。

### 验证

- 探针 **5/0**：frame 起来、函数命令、helper 命令、保存重开、截图。
- 回归：`make test` 388/0；`make typesetting-test` 6424/0；eikon `book` 77/0、
  `format` 58/0、`front-matter` 19/0、`footnote` 29/0、`cross-reference` 23/0、
  `include` 49/0、`figure` 45/0、`bibliography` 4/0；`eikonal.display` 64/0；
  脚注 GUI 8/8、正文编辑 10/10；`check-eikon-mode` 既有 96/1。

### 仍待（DE2.3）

- 删除线/交叉引用 run 的视觉作者确认；`:levels` 文字与 LaTeX 自动编号对齐策略；
  编辑命令真实键位/交互体验的作者确认。

## 35. 实施记录（2026-12-19）：DE2.5 补记——front-matter label 的 inline 样式进入版面

### 实现

- `typeset-block-prefix` 的 keywords/abstract 分支不再先把
  `:front-matter-label` 展平成字符串；inline 节点连同 `"  "` 分隔符返回给排版。
- 排版引擎的通用生成前缀路径改用 `%prefix-block-line-label`（字符串前缀行为
  不变），并新增 `%generated-prefix-text` 为前缀预留宽度；因此 front-matter
  label 的 `:bold`/`:italic`/`:code`/`:script` 属性可进入样式上下文和文本框样式。
- 标题页/元数据 label 仍走 `eikon-title-page-lines` 的字符串拼装，尚未保留
  inline 样式；标题页整体生成槽也未定。

### 验证

- `check-eikon-display-slots.lisp` 增至 **62/0**：front-matter label 返回粗体
  text-run，版面中前缀文本框样式为 bold-sentinel，展开文字仍含 `KW  alpha`。
- 回归：`make test` 388/0；`make typesetting-test` 6424/0；eikon `book` 77/0、
  `format` 58/0、`front-matter` 19/0、`footnote` 29/0、`cross-reference` 23/0、
  `include` 49/0、`figure` 45/0、`bibliography` 4/0；`eikonal.display` 64/0；
  脚注 GUI 8/8、正文编辑 10/10、展示命令 GUI 5/0；`check-eikon-mode` 既有 96/1。

### 仍待（DE2.5）

- metadata label 的 inline 样式进入标题页；独立只读快照/revision token；标题页/
  生成块整体生成；front-matter label 的进一步视觉作者确认。

## 36. 实施记录（2026-12-19）：DE2.5 补记——metadata label 的 inline 样式进入标题页

### 实现

- `eikon-title-page-lines` 改为返回 `(:nodes ...)` 行：`%eikon-title-page-line`
  把 `:metadata-label` 的 inline 节点保留在标题页字段行中；title/subtitle 行按
  旧字符串路径给文字 run 加 `:heading-level 1/2`。
- 删除字符串展平助手 `%eikon-metadata-label-string`；标题页现有调用者继续通过
  `%generated-lines->children` 接收同一组文字 run。
- LaTeX 导出仍读 metadata label 并展平（未改）。

### 验证

- `check-eikon-display-slots.lisp` 增至 **63/0**：metadata label 返回 bold `T: `
  text-run，标题页中该 run 保留 `:bold` 与 `:heading-level 1`，展开文字仍含
  `T: Book Title`。
- 回归：`make test` 388/0；`make typesetting-test` 6424/0；eikon `book` 77/0、
  `format` 58/0、`front-matter` 19/0、`footnote` 29/0、`cross-reference` 23/0、
  `include` 49/0、`figure` 45/0、`bibliography` 4/0；`eikonal.display` 64/0；
  脚注 GUI 8/8、正文编辑 10/10、展示命令 GUI 5/0；`check-eikon-mode` 既有 96/1。

### 仍待（DE2.5）

- 独立只读快照/revision token；标题页/生成块整体生成槽；LaTeX metadata label
  样式（仍展平）；作者视觉确认。

## 37. 实施记录（2026-12-19）：DE2.7 第四片——title-page-content 整体标题页生成槽

### 实现

- 新增展示槽 `:title-page-content`（输出 `:inline`），上下文含
  `:title`/`:subtitle`/`:author`/`:date`/`:edition`、对应 `*-label`（inline）、
  `:style` 与 `:default-nodes`。generic 默认返回 `:default-nodes`。
- `eikon-title-page-content-value` 用 title-page 块作缓存节点；页面覆盖或 style
  来源存在时走槽解析，否则回退旧的生成行。`eikon-generated-block-children` 的
  `:title-page` 分支接入该槽。
- 允许文字 run 属性 `:heading-level`（正整数）通过 display 输出校验，以便默认
  title-page 行（标题/副标题带 `:heading-level 1/2`）作为 slot 值；页面自定义
  标题页也可使用该属性。

### 验证

- `check-eikon-display-slots.lisp` 增至 **64/0**：页面 `:title-page-content` 返回
  `CUSTOM <title>\\nby <author>` 替代默认标题页；既有 metadata label 标题页测试
  继续通过。
- 回归：`make test` 388/0；`make typesetting-test` 6424/0；eikon `book` 77/0、
  `format` 58/0、`front-matter` 19/0、`footnote` 29/0、`cross-reference` 23/0、
  `include` 49/0、`figure` 45/0、`bibliography` 4/0；`eikonal.display` 64/0；
  脚注 GUI 8/8、正文编辑 10/10、展示命令 GUI 5/0；`check-eikon-mode` 既有 96/1。

### 仍待（DE2.7）

- author-year citation-label/provider 全量接入；TOC/图表目录/索引等其余生成块
  整体生成槽；标题页整体生成中的具体 schema 作者确认。

## 38. 实施记录（2026-12-19）：DE2.5 补记——节点上下文值规范化进缓存键

### 实现

- 新增 `%eikon-display-value-key`：缓存键中的上下文值不再直接放刚构造的 inline 节点，
  而是按节点类型/文本/属性（text-run、line-break、inline-object）或列表递归规范化；
  相同内容的默认节点重建后可复用旧缓存条目。
- `%eikon-slot-cache-key` 对每个 schema 字段使用该规范化键。标题页/生成块的
  `:default-nodes` 这类每次重新构造的节点列表不再让缓存无限增长。
- 独立的只读快照对象/显式修订令牌仍待做；当前只是把节点上下文值规范进缓存键。

### 验证

- `check-eikon-display-slots.lisp` 增至 **65/0**：title-page-content 解析两次，第二次
  使用新构造的同内容默认节点时缓存条目数不增长。
- 回归：`make test` 388/0；`make typesetting-test` 6424/0；eikon `book` 77/0、
  `format` 58/0、`front-matter` 19/0、`footnote` 29/0、`cross-reference` 23/0、
  `include` 49/0、`figure` 45/0、`bibliography` 4/0；`eikonal.display` 64/0；
  脚注 GUI 8/8（首次探针抖动，重跑通过）、正文编辑 10/10、展示命令 GUI 5/0；
  `check-eikon-mode` 既有 96/1。

### 仍待（DE2.5）

- 独立只读快照/显式 revision token；标题页/生成块整体生成中的具体 schema 作者
  确认；LaTeX metadata label 样式（仍展平）。

## 39. 实施记录（2026-12-19）：DE2.7 第五片——generated-block-content 整体生成槽

### 实现

- display 运行时新增输出类型 `:generated-inline`：允许生成内容携带内部
  `:link` 文本属性；普通 `:inline` 仍拒绝 `:link`，页面 `make-text-run` 仍不能
  自行构造链接。
- 新增展示槽 `:generated-block-content`（`:generated-inline`），上下文
  `:kind`、`:style`、`:default-nodes`；generic 默认返回 `:default-nodes`。
- `eikon-generated-block-content-value` 对 TOC、`list-of-figures`、
  `list-of-tables`、`label-index` 使用该槽；没有来源时回退旧生成行。默认的
  TOC/图表目录行连同 `:link` 属性通过新输出类型校验并保留。
- title-page 仍走专用 `:title-page-content`；bibliography 仍按条目槽生成。

### 验证

- `check-eikon-display-slots.lisp` 增至 **66/0**：页面 `:generated-block-content`
  覆盖 TOC 为自定义文本；既有 TOC/LOF/LOT 入口的默认生成仍通过。
- `check-display.lisp` 增至 **65/0**：`display-output-valid-p` 对
  `:generated-inline` 接受带 `:link` 的 text-run，对 `:inline` 仍拒绝。
- 回归：`make test` 388/0；`make typesetting-test` 6424/0；eikon `book` 77/0、
  `format` 58/0、`front-matter` 19/0、`footnote` 29/0、`cross-reference` 23/0、
  `include` 49/0、`figure` 45/0、`bibliography` 4/0；脚注 GUI 8/8、正文编辑
  10/10、展示命令 GUI 5/0；`check-eikon-mode` 既有 96/1。

### 仍待（DE2.7）

- author-year citation-label/provider 全量接入；bibliography 生成块的整体内容
  槽；其余生成槽的具体 schema 作者确认。

## 40. 实施记录（2026-12-19）：DE2.7 第六片——bibliography-content 整体文献块槽

### 实现

- 新增展示槽 `:bibliography-content`（`:blocks`），上下文 `:style`、
  `:default-blocks`；generic 默认返回默认文献块。默认块来自
  `eikon-bibliography-entry-blocks`（无条目槽时把生成行包成段落块）。
- `eikon-bibliography-content-value` 以 bibliography 块节点缓存；页面或 style
  来源存在时解析该槽，否则回退默认文献块。`eikon-generated-block-children` 的
  `:bibliography` 分支改接该槽。
- 缓存值规范化扩展到 block 节点（kind/attributes/children 递归），使重新构造的
  默认文献块也能复用缓存键。

### 验证

- `check-eikon-display-slots.lisp` 增至 **67/0**：页面 `:bibliography-content`
  返回一个自定义段落块，整块文献内容被替换；既有 bibliography-entry 与
  bibliography 默认/导出测试继续通过。
- `check-display.lisp` 保持 **65/0**。
- 回归：`make test` 388/0；`make typesetting-test` 6424/0；eikon `book` 77/0、
  `format` 58/0、`front-matter` 19/0、`footnote` 29/0、`cross-reference` 23/0、
  `include` 49/0、`figure` 45/0、`bibliography` 4/0；脚注 GUI 8/8、正文编辑
  10/10、展示命令 GUI 5/0；`check-eikon-mode` 既有 96/1。

### 仍待（DE2.7）

- author-year citation-label/provider 全量接入；生成槽具体 schema 的作者确认。

## 41. 实施记录（2026-12-19）：DE2.3 补记——style `:levels` 覆盖的导出显式报错

### 实现

- 新增 `eikon-style-heading-levels-overridden-p`：比较 style 的 `:levels` 与内置
  generic/book 的 levels；不同即视为自定义层级标签。
- `eikon-export-latex` 在文档有标题且页面/style 标题显示或 style `:levels` 覆盖时
  显式报错，错误信息包含 `:levels`；仅继承 generic/book levels 的 style 仍走自动
  编号路径。
- 这样自定义层级标签不再静默与 LaTeX/ctex 自动编号不一致。

### 验证

- `check-eikon-display-slots.lisp` 增至 **68/0**：临时 style extends generic 且改
  层级 1 标签，带标题页面 LaTeX 导出报“标题显示”不支持。
- 回归：`make test` 388/0；`make typesetting-test` 6424/0；eikon `book` 77/0、
  `format` 58/0、`front-matter` 19/0、`footnote` 29/0、`cross-reference` 23/0、
  `include` 49/0、`figure` 45/0、`bibliography` 4/0；`eikonal.display` 65/0；
  脚注 GUI 8/8、正文编辑 10/10、展示命令 GUI 5/0；`check-eikon-mode` 既有 96/1。

### 仍待（DE2.3）

- 删除线/交叉引用 run 的视觉作者确认；编辑命令真实键位/交互体验的作者确认。

## 42. 实施记录（2026-12-19）：DE2.7 第七片——author-year citation-label/provider 接入

### 实现

- `eikonal.ebib` 的 `*citation-text-provider*` 现在可返回可选的第二个值
  `NUMERIC-P`：缺省仍按“正文非 NIL 即 numeric”处理；显式返回
  `(values body nil)` 时使用 author-year 前缀/括号/条目路径。实现抽成
  `citation-apply-provider`，`inline-object-typeset-box` 改用它。
- 新增 `eikon-citation-label-customized-p`：检测页面 `:functions` 或非 generic
  默认来源的 style `:citation-label`。
- `eikon-citation-display-body` 在非 numeric style 下：
  - 没有自定义来源时返回 NIL，ebib 继续用自身 author-year 标签；
  - 有自定义来源且槽结果非空时返回 `(values text nil)`，由 ebib 以 author-year
    形式显示自定义正文；空结果回退 ebib。
- numeric style 行为不变（单值正文，向后兼容旧 provider 调用方）。

### 验证

- `check-eikon-display-slots.lisp` 增至 **69/0**：author-year 页面覆盖
  `:citation-label` 返回 `CUSTOM AY` 与第二值 NIL。
- `eikonal.ebib`：`make test` 通过；`make test-ui` 通过（page provider 单值/
  第二值测试与 eikonal 集成测试，43 checks / 0 failures）。
- eikonal 回归：`make test` 388/0；`make typesetting-test` 6424/0；eikon
  `book` 77/0、`format` 58/0、`front-matter` 19/0、`footnote` 29/0、
  `cross-reference` 23/0、`include` 49/0、`figure` 45/0、`bibliography` 4/0；
  `eikonal.display` 65/0；脚注 GUI 8/8、正文编辑 10/10、展示命令 GUI 5/0；
  引用光标探针 12/0；`check-eikon-mode` 既有 96/1。

### 仍待（DE2.7）

- 生成槽具体 schema 的作者确认；带样式 inline citation label 的独立绘制（当前
  numeric 仍展平，author-year 经 ebib 的字符串正文）。

## 43. 实施记录（2026-12-19）：DE2.4 补记——列表 marker 的 inline 样式进入版面

### 实现

- `typeset-document-list-marker` 的 eikon 方法不再把 `:list-marker` 展平为字符串，
  直接返回 inline 值；排版引擎的 marker 宽度用 `%generated-prefix-text` 预留，
  行首绘制改用 `%prefix-block-line-label`，因此 marker 的 text-run 属性可进入
  样式上下文。
- 默认字符串 marker 行为不变；任务框/圆点等仍由 generic 默认槽生成。
- LaTeX 自定义列表标记导出仍显式报错。

### 验证

- `check-eikon-display-slots.lisp` 增至 **70/0**：页面 `:list-marker` 返回粗体
  `M` + 空格，版面 marker 文本框为 bold-sentinel，文字仍含 `M Item`。
- 回归：`make test` 388/0；`make typesetting-test` 6424/0；eikon `book` 77/0、
  `format` 58/0、`front-matter` 19/0、`footnote` 29/0、`cross-reference` 23/0、
  `include` 49/0、`figure` 45/0、`bibliography` 4/0；`eikonal.display` 65/0；
  脚注 GUI 8/8、正文编辑 10/10、展示命令 GUI 5/0、引用光标探针 12/0；
  `check-eikon-mode` 既有 96/1。

### 仍待（DE2.4）

- 公式 label、脚注 marker、图表/代码 object 前缀等的带样式 inline 绘制；
  LaTeX 自定义 marker；LOF/LOT 新槽与作者视觉确认。

## 44. 实施记录（2026-12-19）：DE2.6 补记——脚注 reference marker 的 inline 样式进入绘制

### 实现

- footnote 对象新增 reference marker 的 cached runs；排版时把
  `footnote-reference-marker` 的 inline 值规范成 `(text attributes width)`，保留
  bold/italic/script/strikethrough 等属性。
- `inline-object-typeset-box` 在有 stream 时按 run 解析字体样式并量宽；对象级的
  上标缩放/抬升仍适用于整个 marker。
- `draw-inline-object` 在 runs 存在时按 run 绘制（支持 script/strikethrough）；
  text 面/注文区仍走 `%footnote-inline-string` 展平路径，未改。
- 编号刷新会清空 cached runs。

### 验证

- `check-eikon-display-slots.lisp` 增至 **71/0**：页面 `:footnote-marker` 的
  reference 面返回粗体 text-run，排版后 footnote cached runs 文本为 `M` 且保留
  `:bold`。
- 回归：`make test` 388/0；`make typesetting-test` 6424/0；eikon `book` 77/0、
  `format` 58/0、`front-matter` 19/0、`footnote` 29/0、`cross-reference` 23/0、
  `include` 49/0、`figure` 45/0、`bibliography` 4/0；`eikonal.display` 65/0；
  脚注 GUI 8/8、正文编辑 10/10、展示命令 GUI 5/0、引用光标探针 12/0；
  `check-eikon-mode` 既有 96/1。

### 仍待（DE2.6）

- text 面/注文区 marker 的 inline 样式；LaTeX 自定义脚注标记；公式 label 等其他
  带样式 inline marker；作者视觉确认。

## 45. 实施记录（2026-12-19）：DE2.6 补记——脚注 text marker 样式进入注文区

### 实现

- `eikon-endnote-area-document` 不再把 `footnote-marker-text` 展平成单个
  text-run 拼正文；它把 text 面的 inline marker 节点保留下来，追加一个空格节点，
  再接脚注正文节点。注文区于是能显示 marker 的 `:bold`/`:italic` 等样式。
- `footnote-marker-text` 仍返回平面文字，供可访问语义/复制/命令使用。
- LaTeX 脚注导出未改，自定义 marker 仍显式报错。

### 验证

- `check-eikon-display-slots.lisp` 增至 **72/0**：页面 `:footnote-marker` 的
  text 面返回粗体 `[M]`，endnote-area 的 `:footnote-entry` 子节点包含该粗体
  text-run。
- 回归：`make test` 388/0；`make typesetting-test` 6424/0；eikon `book` 77/0、
  `format` 58/0、`front-matter` 19/0、`footnote` 29/0、`cross-reference` 23/0、
  `include` 49/0、`figure` 45/0、`bibliography` 4/0；`eikonal.display` 65/0；
  脚注 GUI 8/8、正文编辑 10/10、展示命令 GUI 5/0、引用光标探针 12/0；
  `check-eikon-mode` 既有 96/1。

### 仍待（DE2.6）

- LaTeX 自定义脚注标记；其他带样式 inline marker/公式 label；作者视觉确认。

## 46. 实施记录（2026-12-19）：DE2.4 补记——caption-prefix 的 inline 样式进入版面

### 实现

- `typeset-block-prefix` 的题注前缀分支改用 `eikon-object-slot-value` 的原始
  inline `:caption-prefix` 值（不再经 `eikon-caption-prefix-for-entry` 展平），
  非空题注时在 inline 前缀后追加 `"  "` 分隔节点。
- 排版引擎已有的 `%prefix-block-line-label` / `%generated-prefix-text` 路径因此
  能让 caption-prefix 的 text-run 属性进入样式上下文；字符串前缀行为不变。
- `eikon-caption-prefix-for-entry` 仍返回展平字符串，供图片题注、LaTeX 导出等
  字符串消费者使用；题注的旧 `:caption` 字符串兼容路径仍走 `typeset-block-caption`。

### 验证

- `check-eikon-display-slots.lisp` 增至 **73/0**：页面 `:caption-prefix` 返回粗体
  `P`，版面中前缀文本框样式为 bold-sentinel，文字仍含 `P  Cap`。
- 回归：`make test` 388/0；`make typesetting-test` 6424/0；eikon `book` 77/0、
  `format` 58/0、`front-matter` 19/0、`footnote` 29/0、`cross-reference` 23/0、
  `include` 49/0、`figure` 45/0、`bibliography` 4/0；`eikonal.display` 65/0；
  脚注 GUI 8/8、正文编辑 10/10、展示命令 GUI 5/0、引用光标探针 12/0；
  `check-eikon-mode` 既有 96/1。

### 仍待（DE2.4）

- 公式 label/图表题注前缀聚合等其余带样式 inline 绘制；LOF/LOT 新槽；LaTeX
  自定义 marker；作者视觉确认。

## 47. 实施记录（2026-12-19）：DE2.4 补记——LaTeX 自定义列表标记

### 实现

- 导出 `:list-item` 时比较有效 marker 与默认 marker：默认仍用
  `itemize`；自定义 marker 改用 `description` 环境并写 `\item[marker]`，
  marker 由 `eikon-heading-label-string` 展平并做 LaTeX 转义（尾部空白去掉）。
- 不再对自定义列表 marker 报错；脚注/公式自定义 marker 的显式报错保持不变。

### 验证

- `check-eikon-display-slots.lisp` 保持 **73/0**：原“自定义列表标记显式报错”
  检查改为导出成功，确认 `\begin{description}` 与 `\item[X]`。
- 回归：`make test` 388/0；`make typesetting-test` 6424/0；eikon `book` 77/0、
  `format` 58/0、`front-matter` 19/0、`footnote` 29/0、`cross-reference` 23/0、
  `include` 49/0、`figure` 45/0、`bibliography` 4/0；`eikonal.display` 65/0；
  脚注 GUI 8/8、正文编辑 10/10、展示命令 GUI 5/0、引用光标探针 12/0；
  `check-eikon-mode` 既有 96/1。

### 仍待（DE2.4）

- 公式 label/题注前缀聚合等其他带样式 inline 绘制；LOF/LOT 新槽；脚注/公式
  自定义 marker 的 LaTeX 支持；作者视觉确认。

## 48. 实施记录（2026-12-19）：DE2.6 补记——LaTeX 自定义脚注标记

### 实现

- LaTeX 导出不再对自定义 reference marker 报错：编号仍由 eikonal 派生，marker
  与编号不同时在局部组内 `\renewcommand{\thefootnote}{<marker>}`，再写
  `\footnote{<body>}`。组结束后 footnote 计数器已经递增，后续脚注编号保持正确。
- marker 经 LaTeX 转义并去掉首尾空白；默认数字 marker 仍直接写 `\footnote`。
- 没有派生编号的脚注仍报错（导出需要编号）。

### 验证

- `check-eikon-footnote.lisp` 保持 **29/0**：原“自定义标记显式报错”改为导出成功，
  确认 LaTeX 含局部 `{\renewcommand{\thefootnote}{M}` 与 `\footnote{`。
- 手工 LaTeX 小样验证同组 `\renewcommand{\thefootnote}` + `\footnote` 后，后续脚注
  仍编号为 2。
- 回归：`make test` 388/0；`make typesetting-test` 6424/0；eikon `book` 77/0、
  `format` 58/0、`front-matter` 19/0、`footnote` 29/0、`cross-reference` 23/0、
  `include` 49/0、`figure` 45/0、`bibliography` 4/0；`eikonal.display` 65/0；
  脚注 GUI 8/8、正文编辑 10/10（一次探针抖动重跑通过）、引用光标探针 12/0；
  `check-eikon-mode` 既有 96/1。

### 仍待（DE2.6）

- 脚注 marker 的视觉作者确认；其他带样式 inline marker/公式 label。

## 49. 实施记录（2026-12-19）：DE2.4 补记——LaTeX 自定义公式标号

### 实现

- display 公式导出不再对自定义 `:equation-label` 报错：默认标签仍写
  `\tag{<number>}`；自定义标签写 `\tag*{<escaped effective>}`，保留 eikon 算出的
  括号/标点文本。`\label` 位置不变。
- inline 公式不带编号/标签的路径未变；没有 entry/number 时不生成 tag。
- 手工 `pdflatex` 小样确认 `\tag*{custom}` 可编译并显示 custom。

### 验证

- `check-eikon-display-slots.lisp` 保持 **73/0**：原“自定义公式标号显式报错”
  检查改为导出成功，确认 LaTeX 含 `\tag*{custom}`。
- 回归：`make test` 388/0；`make typesetting-test` 6424/0；eikon `book` 77/0、
  `format` 58/0、`front-matter` 19/0、`footnote` 29/0、`cross-reference` 23/0、
  `include` 49/0、`figure` 45/0、`bibliography` 4/0；`eikonal.display` 65/0；
  `check-eikon-mode` 既有 96/1。

### 仍待（DE2.4）

- 公式 label 的版面 inline 样式；题注前缀聚合等其他带样式 inline 绘制；LOF/LOT
  新槽；作者视觉确认。

## 50. 实施记录（2026-12-19）：DE2.4 补记——公式 label inline 样式进入版面

### 实现

- `typeset-document-equation-label-map` 的 eikon 方法不再展平 `:equation-label`，
  返回原始 inline 值；默认字符串 label 行为不变。
- 引擎排版公式号时，字符串 label 仍生成单个 decoration box；inline label 生成
  一个 source `:equation-number` 的 hbox，子文本盒按 run 的样式上下文绘制并保持
  右边距贴齐。`%paragraph-line-clones` 和 lazy restore 都接收 `style-context`，
  恢复路径与首次排版一致。
- 公式号仍无文档位置，`%shift-line-x` 仍跳过公式号盒。

### 验证

- `check-eikon-display-slots.lisp` 增至 **74/0**：页面 `:equation-label` 返回粗体
  `E`，排版中公式号文本框样式为 bold-sentinel。
- 回归：`make test` 388/0；`make typesetting-test` 6424/0；eikon `book` 77/0、
  `format` 58/0、`front-matter` 19/0、`footnote` 29/0、`cross-reference` 23/0、
  `include` 49/0、`figure` 45/0、`bibliography` 4/0；`eikonal.display` 65/0；
  脚注 GUI 8/8、正文编辑 10/10、展示命令 GUI 5/0、引用光标探针 12/0；
  `check-eikon-mode` 既有 96/1。

### 仍待（DE2.4）

- 题注前缀聚合等其他带样式 inline 绘制；LOF/LOT 新槽；公式/图表/题注视觉作者
  确认。

## 51. 实施记录（2026-12-19）：DE2.5 补记——上下文快照与显式 revision token

### 实现

- 新增 `eikon-display-context-snapshot`：每次调用展示函数前传一份
  `copy-tree` 快照，避免 Lisp helper 改写引擎缓存的 plist 结构；纯函数语言本身
  没有写操作。
- 新增 `eikon-display-context-revision-token`：按槽的 context schema 字段计算
  规范化 token（text-run/line-break/inline-object/block/list 递归）；缓存键改用
  该显式 token，节点内容等价的新快照可命中同一缓存。
- 这是上下文级 token；文档分量的独立修订编号仍来自 schema 字段值，未引入新的
  不可变容器类型。

### 验证

- `check-eikon-display-slots.lisp` 增至 **75/0**：等价节点值的上下文 token 相同，
  文本变化后 token 不同；snapshot 与源 context 不共享结构。
- 回归：`make test` 388/0；`make typesetting-test` 6424/0；eikon `book` 77/0、
  `format` 58/0、`front-matter` 19/0、`footnote` 29/0、`cross-reference` 23/0、
  `include` 49/0、`figure` 45/0、`bibliography` 4/0；`eikonal.display` 65/0；
  脚注 GUI 8/8、正文编辑 10/10、展示命令 GUI 5/0、引用光标探针 12/0；
  `check-eikon-mode` 既有 96/1。

### 仍待（DE2.5）

- LaTeX metadata label 样式（仍展平）；独立不可变容器/文档分量修订 id 的进一步
  设计；作者效果确认。

## 52. 实施记录（2026-12-19）：DE2.7 补记——citation-label 的 inline 样式 runs

### 实现

- eikonal `eikon-citation-display-body` 在 numeric 自定义 label 或 author-year 自定义
  label 时，除正文与 numeric 标志外返回第三值 runs（`(text attributes)`），由
  `:citation-label` 的 inline 值规范化而来；文本仍等于 provider 正文。
- `eikonal.ebib` provider 接受可选第三值 STYLED-RUNS，citation 对象缓存 provider
  runs 与完整显示 runs（含 author-year 括号/pre/post）。排版量宽与绘制按 run 的
  bold/italic/code/script/strikethrough 样式进行；纯文本/光标条目映射仍用字符串
  正文。
- 默认 numeric body（自动生成方括号）和未自定义的 author-year 不返回 runs，仍走
  ebib 原字符串路径。

### 验证

- `check-eikon-display-slots.lisp` 增至 **76/0**：numeric 页面 `:citation-label`
  返回粗体 `C` + `1` 时 provider 第三值 runs 文本为 `C1` 且保留 `:bold`。
- `eikonal.ebib`：`make test` 通过；`make test-ui` 通过（provider runs 缓存、
  eikonal numeric 集成，43 checks / 0 failures）。
- eikonal 回归：`make test` 388/0；`make typesetting-test` 6424/0；eikon `book`
  77/0、`format` 58/0、`front-matter` 19/0、`footnote` 29/0、
  `cross-reference` 23/0、`include` 49/0、`figure` 45/0、`bibliography` 4/0；
  `eikonal.display` 65/0；脚注 GUI 8/8、正文编辑 10/10、展示命令 GUI 5/0、
  引用光标探针 12/0；`check-eikon-mode` 既有 96/1。

### 仍待（DE2.7）

- 生成槽具体 schema 的作者确认；带样式 citation 的视觉作者确认。

## 53. 实施记录（2026-12-19）：DE2.4 补记——旧 `:caption` 字符串路径的题注前缀样式

### 实现

- `typeset-block-caption` 的 eikonal 方法不再强制展平
  `eikon-caption-prefix-for-entry`；有 entry 时按 `eikon-object-slot-value`
  取原始 inline caption-prefix，字符串 label 保持原返回，inline label 返回
  label 节点 + 分隔节点 + caption text-run。
- 排版引擎 `%block-caption-lines` 支持非字符串 caption：新增
  `%inline-caption-text-boxes` 按 `%context-for` 解析文字 run 样式、切盒后交给
  原有 `%wrap-boxes` 折行；字符串 caption 路径不变。这样旧 `:caption` 属性与
  `:caption` 兼容渲染也能保留题注前缀的 inline 样式。

### 验证

- `check-eikon-display-slots.lisp` 增至 **77/0**：程序化旧式 code 块
  `:caption "Cap"` + 粗体 `:caption-prefix "P"`，版面中 `P` 文本框为
  bold-sentinel，文字含 `P  Cap`。
- 回归：`make test` 388/0；`make typesetting-test` 6424/0；eikon `book` 77/0、
  `format` 58/0、`front-matter` 19/0、`footnote` 29/0、`cross-reference` 23/0、
  `include` 49/0、`figure` 45/0、`bibliography` 4/0；`eikonal.display` 65/0；
  脚注 GUI 8/8、正文编辑 10/10、展示命令 GUI 5/0、引用光标探针 12/0；
  `check-eikon-mode` 既有 96/1。

### 仍待（DE2.4）

- LOF/LOT 条目链接策略；公式/图表/题注视觉作者确认。

## 54. 实施记录（2026-12-19）：DE2.4 补记——LOF/LOT/label-index 条目的锚点链接

### 实现

- `eikon-anchor-entries` 除标题骨架条目外，加入带 label 的非标题交叉引用目标；
  anchor id 为 `xref-<label>`，entry 的 `:path` 来自交叉引用 entry 的 path。
  `eikon-anchor-entry` / `eikon-anchor-position` 因此可定位图/表/代码/公式等目标。
- `eikon-generated-list-lines` 为 LOF/LOT/label-index 条目的 inline 节点加
  `:link "#xref-<label>"`（复用 TOC 的链接装饰器），条目文字不变；无 label 的条目
  不加链接。LaTeX 导出按原交叉引用 entry 生成，不受 GUI `:link` 影响。
- 链接跳转仍走核心 OPEN-LINK 的 `#anchor` 钩子。

### 验证

- `check-eikon-figure.lisp` 增至 **46/0**：list-of-figures 的第一条条目 text-run
  带 `#xref-...` 链接，`eikon-anchor-entry` 能找到，且
  `eikon-anchor-target-p` 为真。
- 回归：`make test` 388/0；`make typesetting-test` 6424/0；eikon `book` 77/0、
  `format` 58/0、`front-matter` 19/0、`footnote` 29/0、`cross-reference` 23/0、
  `include` 49/0、`figure` 46/0、`bibliography` 4/0；`eikonal.display` 65/0；
  脚注 GUI 8/8、正文编辑 10/10、展示命令 GUI 5/0、引用光标探针 12/0；
  `check-eikon-mode` 既有 96/1。

### 仍待（DE2.4）

- 题注/公式/列表 marker 的视觉作者确认；LOF/LOT 链接的视觉与作者确认。

## 55. 实施记录（2026-12-19）：DE2.5 补记——只读 snapshot 对象

### 实现

- display 运行时新增 `display-snapshot`（opaque struct，plist 槽
  `:read-only t`）与 `make-display-snapshot`/`display-snapshot-p`/`display-snapshot-plist`；
  内置 `getf` 接受 snapshot 对象并读取其快照 plist，page 函数仍按 `(getf ctx :x)`
  访问上下文。
- `eikon-display-context-snapshot` 现在返回 snapshot 对象（内部复制 context plist），
  展示函数调用不再直接拿到引擎缓存的列表结构。
- context revision token 仍按上下文 schema 字段的规范化节点值计算；文档分量独立
  revision id 仍由这些字段承载。

### 验证

- `check-eikon-display-slots.lisp` 保持 **77/0**：snapshot 为 snapshot 对象、其
  plist 内容可读且与源 context 不共享结构。
- 回归：`make test` 388/0；`make typesetting-test` 6424/0；eikon `book` 77/0、
  `format` 58/0、`front-matter` 19/0、`footnote` 29/0、`cross-reference` 23/0、
  `include` 49/0、`figure` 46/0、`bibliography` 4/0；`eikonal.display` 65/0；
  脚注 GUI 8/8、正文编辑 10/10、展示命令 GUI 5/0、引用光标探针 12/0；
  `check-eikon-mode` 既有 96/1。

### 仍待（DE2.5）

- 文档分量独立 revision id 的进一步设计；作者效果确认。

## 56. 实施记录（2026-12-19）：DE2.3/DE2.6 补记——带样式 inline 对象 CLIM 绘制测试

### 实现

- 新增测试：页面同时覆盖 `:reference-label` 与 `:footnote-marker`，在
  CLIM raster stream 上排版后直接调用 `draw-inline-object`，覆盖带样式
  cross-reference 与脚注 reference marker 的真实绘制路径（此前单测只检查
  cached runs）。测试在 stream 上显式设置文字样式，避免裸 raster stream 的
  medium style 不是文本样式。
- 不改变产品代码。

### 验证

- `check-eikon-display-slots.lisp` 增至 **78/0**：带粗体样式 runs 的 crossref 与
  footnote marker 在 CLIM stream 上绘制不报错。
- 全量代码回归沿用上一条记录：`make test` 388/0、`make typesetting-test`
  6424/0、eikon 各检查通过、`eikonal.display` 65/0；既有
  `check-eikon-mode` 96/1 不变。

## 57. 实施记录（2026-12-19）：DE2.3/DE2.4/DE2.6 补记——带样式展示元素离屏 frame 样张

### 实现

- 新增 `dev/probes/check-de2-display-visual.lisp`：离屏 editor frame 打开包含
  带样式 heading-label、list-marker、equation-label、caption-prefix、
  reference-label 与 footnote-marker 的页面，强制重绘并保存截图
  `.scratch/de2-display-visual.ppm`。

### 验证

- 探针 **4/0**：frame 起来、页面 5 个顶层节点、无缺字、截图写入；字体表无缺失
  glyph。该样张覆盖真实 frame 中这些样式的加载与绘制路径，供作者视觉确认。
- 产品代码未改。上一次全量代码回归仍为：`make test` 388/0、
  `make typesetting-test` 6424/0、eikon `book` 77/0、`format` 58/0、
  `front-matter` 19/0、`footnote` 29/0、`cross-reference` 23/0、`include` 49/0、
  `figure` 46/0、`bibliography` 4/0、`eikonal.display` 65/0、`check-eikon-mode`
  既有 96/1。

## 58. 实施记录（2026-12-19）：DE2.3/DE2.6 补记——非数值 text-style size 的绘制回退

### 实现

- 新增 `%cross-reference-style-size` / `%footnote-style-size`：当
  `medium-text-style` 是裸 raster stream 的 `:normal` 等非文本样式对象、或
  `text-style-size` 不返回数字时，回退到给定字号（通常 10，光标块回退到行高），
  避免绘制/光标范围计算把关键字当数字相乘。
- 应用在 cross-reference 与 footnote 的 run style、inline-object metrics、
  caret extent 与 draw-inline-object 各路径。
- 前述 CLIM 绘制测试不再需要显式设置 stream 文字样式；它在裸 raster stream 上
  直接验证了带样式 crossref/脚注 marker 的绘制回退路径。

### 验证

- `check-eikon-display-slots.lisp` 保持 **78/0**（裸 raster stream 绘制通过）。
- 回归：`make test` 388/0；`make typesetting-test` 6424/0；eikon `book` 77/0、
  `format` 58/0、`front-matter` 19/0、`footnote` 29/0、`cross-reference` 23/0、
  `include` 49/0、`figure` 46/0、`bibliography` 4/0；`eikonal.display` 65/0；
  脚注 GUI 8/8、正文编辑 10/10、展示命令 GUI 5/0、引用光标探针 12/0、展示样式
  frame 样张 4/0；`check-eikon-mode` 既有 96/1。

## 59. 实施记录（2026-12-19）：DE2 实现完成与状态收口

- 全部 DE2.1–DE2.7 的实现切片已完成；剩余项均为作者效果确认/生成槽具体 schema
  确认。任务状态按 README 约定转为 `completed`（待作者效果确认）。
- DE2.5 的文档分量修订：保留内容寻址的上下文 revision token（按 schema 字段的
  规范化节点值计算）作为选定设计；不引入另一套可变的文档分量 revision id。文档
  分量身份仍由这些字段值承载，任何字段内容变化都会改变 token。
- `check-eikon-figure.lisp` 增至 **48/0**：新增 list-of-tables 与 label-index
  条目的锚点链接检查，和 list-of-figures 一样验证 `#xref-...`、anchor entry 与
  anchor-target 解析。
- 验证：figure 48/0；此前记录的 `make test` 388/0、`make typesetting-test`
  6424/0、book 77/0、format 58/0、front-matter 19/0、footnote 29/0、
  cross-reference 23/0、include 49/0、bibliography 4/0、display-slots 78/0、
  `eikonal.display` 65/0 及 GUI 探针保持不变；`check-eikon-mode` 既有 96/1。
- 仍待（作者侧）：DE2.3/2.4/2.6 的视觉确认、生成槽具体 schema 确认；不再有待实现
  的 DE2 代码切片。
