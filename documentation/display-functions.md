# 展示纯函数运行时（DE2.1）

> 状态：current（DE2.1/DE2.2 运行时与构造器；DE2.3 标题槽接入首片）；最后核对：2026-12-19。设计与后续切片见
> [DE2 任务页](tasks/DE2-preamble-display-functions.md)。

`eikonal.display` 提供一个封闭、确定性的解释器，用于将来的导言 `:functions` / 展示槽。
它不执行 Common Lisp：没有 `eval`、`read`、文件/网络、流、编辑器状态或动态变量；文档
代码只能调用本系统白名单里的内建操作、注册的系统纯 helper、文档局部 helper lambda 和
用户自己的 lambda。

## 1. 入口

```lisp
(ql:quickload "eikonal.display")

(display-eval form &key environment budget)
(display-call function arguments &key environment budget)
(display-format control &rest arguments)
```

- `display-eval` 在全新执行预算下求值一个源码形式。
- `display-call` 调用一个纯函数值（或可解析的 helper 名字），参数是已求值的正规列表。
- `display-call-form` 在文档 helper 环境中求值一个源码形式（lambda、`(function NAME)` 或
  已登记 helper 名）成可调用值，再以给定参数调用；页头 `:functions` 的存储源码通过
  它求值。
- `make-display-environment :helpers '((name (lambda ...)) ...)` 创建文档局部环境；helper
  名字按符号名/字符串名大小写不敏感比较，不能覆盖内建、特殊形式、`t`/`nil`/`otherwise`
  或已登记的系统 helper。helper 之间可以相互调用和递归，环境之外不可见。
- `register-display-helper` / `find-display-helper` / `unregister-display-helper` 管理宿主
  提供的系统纯 helper。系统 helper 是受信 Lisp 函数，必须保持纯；文档代码不能通过它们
  获得未登记的 Lisp 函数或可变状态。
- `display-budget` 与 `make-display-budget` 设置单次求值的步数、递归深度、字符串长度和
  节点预算上限（节点预算的构造器消费在 DE2.2 接入）。

## 2. 值

数字、字符串、字符、符号/关键字、布尔（`t`/`nil`）、正规且无环的列表，以及函数值
（内建、系统 helper、局部 helper lambda、用户 lambda）。`display-pure-value-p` 判断的是
纯数据值，不把函数值算进去；函数值只能作为可调用值使用，不能传给 `format`。

## 3. 语法

特殊形式：`lambda`、`let`、`let*`、`if`、`cond`、`case`、`and`、`or`、`progn`、
`quote`、`function`。`lambda` 参数表支持必选、`&optional`（可带默认式）与 `&rest`；
不支持 `&key`/`&aux` 或解构。函数位置只能是符号（变量、内建或已登记 helper）、
`lambda` 形式或 `function` 形式；用户 lambda 可以闭包捕获词法变量。

内建操作：

- 控制/类型：`null`、`stringp`、`numberp`、`integerp`、`listp`、`equal`、`eql`、
  `not`、`funcall`、`apply`；
- 算术/比较：`+`、`-`、`*`、`/`、`floor`、`mod`、`=`、`<`、`>`、`<=`、`>=`；
- 字符串：`concatenate`（仅 `'string`）、`subseq`、`string-length`、`string-upcase`、
  `string-downcase`、`string-trim`；
- 列表：`list`、`cons`（cdr 必须是正规列表）、`first`、`rest`、`nth`、`length`、
  `append`、`reverse`、`mapcar`、`remove-if`、`find-if`、`every`、`some`、`reduce`；
- 上下文与格式：`getf`（正规 plist）、`format`。

`mapcar`/`remove-if`/`find-if`/`every`/`some`/`reduce` 只通过解释器调用传入的函数值，
因此递归深度和步数仍受预算约束。`eval`、`setf`、`car`、`random` 等未登记名字都是明确的
未知函数错误，不会按 Common Lisp 名字解析。

## 4. 受限 `format` 白名单

控制串在**每次调用**（包括运行期拼出的控制串）都重新校验；参数必须是纯数据值。允许的
指令只有：

- `~A`、`~D`、`~B`、`~O`、`~X`、`~F`；
- `~@R`（罗马数字，必须带 `@`）；
- `~%`（换行）、`~~`（字面 `~`）。

允许的参数：`A/D/B/O/X/F` 最多一个非负整数宽度参数（如 `~10a`、`~4d`）。不允许逗号/
字符参数、`v`/`#` 参数、`/.../`、`?`、`{`、`:` 修饰、`@` 修饰（`~@r` 除外）或
destination/stream。宿主在通过白名单校验且所有参数为纯数据后，用受限指令输出字符串；
非法指令或参数报告 `display-format-error`。

## 5. 文档值构造器与输出校验（DE2.2）

纯函数可以构造派生的文档节点，但不能构造带目标/结构身份的内容：

- `(make-text-run TEXT &key ATTRIBUTES)`：文字 run。允许的文字属性为
  `:bold`、`:italic`、`:code`、`:strikethrough`（布尔）和 `:script`
  (`:super`/`:sub`)；其它属性拒绝。
- `(make-line-break &key ATTRIBUTES)`：换行节点，使用同一组文字属性。
- `(make-block KIND CHILDREN &key ATTRIBUTES)`：`CHILDREN` 必须是展示节点（字符串
  要用 `make-text-run` 或 `seq`）；`KIND` 必须已登记为可展示块 kind。核心登记：
  `:paragraph`、`:heading`、`:caption`、`:quote`、`:code`、`:list`、`:list-item`、
  `:table`、`:table-row`、`:table-cell`。块属性只允许 `:heading-level`/`:level`
  （正整数）；`:label`、`:id`、`:appendix` 等目标/结构身份属性拒绝。表格单元格、
  表格行和列表项按各自形状校验（例如表格单元格只接受文字或行内对象）。
- `(make-inline-object OBJECT &key ATTRIBUTES)`：OBJECT 必须来自已登记的纯对象构造器；
  原值、函数值和活文档/节点不能作为 OBJECT。文字属性同上。
- `(seq VALUES...)`：把字符串转成文字 run，把节点保留，把正规列表递归拼接成一个
  节点列表，便于组合片段。
- `register-display-block-kind` / `find-display-block-kind` /
  `unregister-display-block-kind` 管理可展示块 kind。
- `register-display-object-constructor NAME FUNCTION &key TEST` 登记纯对象构造器；
  构造器同时登记为同名系统 helper，`TEST` 判断哪些对象可被 `make-inline-object`
  包装。`make-inline-object` 不接受节点、文档、纯数据原值、函数值或未通过任何已登记
  `TEST` 的对象。

`display-output-valid-p VALUE TYPE` 校验 `:string` / `:inline` / `:blocks` /
`:boolean` / `:number`：

- `:string` 只接受字符串；
- `:inline` 接受字符串、文字 run/换行/允许的行内对象，或它们的正规列表；
- `:blocks` 接受展示块节点的正规列表；
- 输出中的节点还会递归校验块 kind、属性、形状和行内对象的纯构造器来源。

生成节点不属于任何 document，没有标签/路径/正文身份，不进入撤销、编号或保存；它们
只是派生展示值。节点预算由上列构造器和 `seq` 消费。

## 6. 槽描述注册

`register-display-slot` 的槽描述包含：

- 稳定符号名与 owner；
- 契约版本；
- 上下文 schema：`display-slot-field` 列表（字段名、类型、输入修订）；
- 输出类型：`:string`、`:inline`、`:blocks`、`:boolean`、`:number`；
- 默认实现（保存源码形式，不在此求值）；
- `input-revisions` 与 `cache-dependencies` 列表。

同名槽不能覆盖；字段/输出/版本非法会在登记时报错。`find-display-slot`、
`list-display-slots`、`unregister-display-slot` 用于查找和测试清理。DE2.1 只提供注册
与描述协议；style 默认槽、页面 `:functions`/`:helpers` 读取保存、上下文快照与缓存接入
在 DE2.3/DE2.5 完成。

## 7. DE2.3 标题槽与页面函数接入

`eikonal.eikon` 已把本运行时接到真实文档：

- 页头 `:functions`（`((slot function-source) ...)`）和 `:helpers` 可从 `.eikon`
  读取、校验、保存；未知槽、非法 helper、错误输出类型显式报错。
- `eikonal-style` 的 `:display-slots` 提供默认实现并随 style 继承；generic/book
  已提供 `:heading-number` / `:heading-name` / `:heading-label` 默认值。
- 标题槽上下文包含原始 `:counters`、`:appendix`、`:appendix-level`、`:level`、
  `:style`、`:default-number/:default-name/:default-label`；`:heading-label`
  另收到最终 `:number`/`:name`。
- TOC、交叉引用显示和排版标题前缀共用已解析的标题标签；布局通过
  `eikonal.typesetting:typeset-document-heading-label-map` 的 eikon 方法取值。
- `:heading-label` 返回带样式 text-run 时，布局为各 run 生成独立 decoration box
  并保留其样式；TOC 条目也会保留标签文字 run 的属性（同时附加 TOC 链接）。交叉
  引用目前仍取展平文本。
- `eikon-document-set-display-functions` / `-helpers` 修改页头函数并校验，成功后
  标记文档修改并清 display slot 缓存、layout 缓存、引用索引缓存和生成块。
- 保存页面时 `eikon-display-required-providers` 扫描 :functions/:helpers 中调用
  的已登记系统 display helper/对象构造器，按 owner 把 provider 并入 `:requires`。
- 用户命令 `eikon-set-display-function` / `eikon-set-display-helper` 提示槽/helper
  名与 Lisp 形式（空形式移除），经同一 setter 校验/标脏/失效；表单读取禁用
  `*read-eval*` 并拒绝尾随内容。命令注册、保存/重开与离屏 editor frame 中的命令
  调用已测（`dev/probes/check-de2-display-command.lisp` 5/0），真实键位/交互体验
  待作者确认。
- 标题槽结果缓存存放在 eikon-document 的非序列化 cache；缓存键含槽名、节点、
  槽描述声明的上下文字段值、style、页面函数/helper 内容和有效函数源。重复解析
  命中缓存；改函数或 style 切换会清缓存。

## 7.1 DE2.6 脚注 marker 槽

- `:footnote-marker` 上下文：`:number`、`:style`、`:mode`（`:reference` / `:text`）、
  `:default-marker`；输出 `:inline`。
- generic 默认实现：reference 面为数字，text 面为 `[n]`；book 继承；页面
  `:functions` 可覆盖并可按 `:mode` 分面。`eikon-update-footnotes` 派生两侧 marker；
  改函数/style 会重算，非法输出类型报错。
- `footnote-marker-text` 仍返回 text 面的平面文字；reference 面把 inline marker
  规范成 cached runs，按 run 的 bold/italic/code/script/strikethrough 样式绘制，
  保留原有 superscript 缩放/抬升。`eikon-endnote-area-document` 的注文区已保留
  text 面 inline 节点及其属性。
- LaTeX 导出默认写 `\footnote`；有效 reference marker 偏离默认数字时在局部组内
  `\renewcommand{\thefootnote}{<marker>}` 再写 `\footnote`，marker 转义并去首尾
  空白，后续编号仍正确。没有派生编号的脚注仍报错。
- 页面 `:functions` 或 style 自带的 `:heading-number`/`:heading-name`/
  `:heading-label` 来源不同于内置 generic/book 时，LaTeX 导出显式报“标题显示不
  支持”；仅继承默认来源时保持自动编号路径。

## 7.2 DE2.4 列表 marker 槽

- `:list-marker` 上下文：`:kind`、`:marker`、`:checked`、`:style`、
  `:default-marker`；输出 `:inline`。
- generic 默认返回 `:default-marker`（圆点/任务框/源码 marker 规则）；页面可覆盖。
- 排版层 `typeset-document-list-marker` 用 eikon 方法取有效 inline marker；
  marker 宽度用 `%generated-prefix-text` 预留，行首用 `%prefix-block-line-label`
  绘制，因此 marker 的 text-run 属性进入样式上下文。
- LaTeX 导出使用 itemize/`\item` 近似；有效 marker 偏离默认时改用
  `description` 与 `\item[marker]`，并转义 marker 文本。

## 7.3 DE2.4 公式编号与 label 槽

- `:equation-number`（string）与 `:equation-label`（inline）上下文含 `:number`、
  `:counter`、`:label`、`:style`、`:default-number`、`:default-label`；
  `:equation-label` 收到已解析的 `:equation-number` 作为 `:number`。
- generic 默认 number 为原始数字、label 为 `(n)`；页面可覆盖，输出校验与缓存沿用
  现有槽基础。
- 排版层 `typeset-document-equation-label-map` 由 eikon 方法提供原始 inline
  `:equation-label`；引擎把 inline label 画成 `:equation-number` hbox 的多个样式
  文本框，仍贴正文右边缘，字符串 label 保持原有单盒路径。
- LaTeX 导出仍用 `equation*` + `\tag{number}`；有效 label 偏离默认时改用
  `\tag*{<转义后的有效 label>}`，保留 eikon 算出的括号/标点文本。

## 7.4 DE2.4 交叉引用 reference-label 槽

- `:reference-label`（inline）上下文含 `:kind`、`:number`、`:label`、`:caption`、
  `:style`、`:default-label`（既有 `cross-reference-display-label` 结果）。
- generic 默认返回 `:default-label`；页面可覆盖；输出校验与缓存沿用现有基础。
- `cross-reference-display-text` 对已解析 entry 优先取该槽并展平；悬空/未加载分支
  不变。LaTeX 内联引用通过同一函数自动获得覆盖。
- 排版时把 inline 节点规范成 cached runs；绘制按 run 支持 `:bold`/`:italic`/
  `:code`、`:script :super/:sub`（缩放/基线并按比例预留宽度）与
  `:strikethrough`（近似删除线）。有 stream 时 run 宽度按对应文本样式用
  `measure-run` 量取，无 stream/固定度量回退 nil-style；无 runs/悬空引用退回
  单字符串绘制。
- 交叉引用的题注/LOF 标签仍走 `cross-reference-caption-label`，待 object/
  caption-prefix 槽。

## 7.5 DE2.4 图表/代码 object 与 caption-prefix 槽

- `:object-name`（string）、`:object-number`（string）、`:caption-prefix`（inline）
  上下文含 `:kind`、`:number`、`:name`、`:label`、`:caption`、`:style`、
  `:default-name`、`:default-number`、`:default-prefix`。
- 默认 name/number 从 style `:cross-references` 的 `:format`/`:caption-format`
  推导；`:caption-prefix` 先解析 object-name/number，再按 caption-format 或
  `name number` 组合。页面可覆盖三个槽，输出校验与缓存沿用现有基础。
- 新版 caption 子块与旧 `:caption` 属性兼容路径的版面前缀都取原始 inline
  caption-prefix 并保留样式；旧 figure 题注、图片题注与 LaTeX caption 文本/
  题注块仍用展平字符串。
- LOF/LOT 条目仍用 reference label，新条目槽留待 DE2.5。

## 7.6 DE2.5 front-matter 与 metadata label 槽

- `:front-matter-label`（inline）上下文 `:kind`、`:style`、`:default-label`；
  默认沿用 keywords 的“关键词”等既有标签，页面可覆盖；keywords/abstract 的块
  前缀与 LaTeX keywords 标签读该槽。
- `:metadata-label`（inline）上下文 `:field`（title/subtitle/author/date/
  edition）、`:style`、`:default-label`（默认空）；标题页生成行在对应字段前插入
  有效标签，默认不改显示。
- 两个槽都做输出校验并进入 display slot 缓存；front-matter 的版面前缀与标题页
  metadata 行已保留 inline 样式，LaTeX 导出消费者仍展平。

## 7.7 DE2.5 toc-entry 槽

- `:toc-entry`（inline）上下文 `:level`、`:number`、`:name`、`:label`、`:title`、
  `:id`、`:style`、`:default-entry`；默认 entry 为标签节点 + 空格 + 标题文字。
- `eikon-toc-lines` 先取该槽，再由系统追加缩进、链接和换行；页面 override 的
  inline 节点保留样式并合并 `:link`；`:text` 摘要从最终节点展平。
- 输出校验与 display slot 缓存沿用现有基础。

## 7.8 DE2.5 list-of-entry 槽

- `:list-of-entry`（inline）上下文 `:kind`、`:number`、`:label`、`:caption`、
  `:reference-label`、`:style`、`:default-entry`；默认 entry 沿用
  `reference-label  caption  [label]` 生成格式。
- LOF/LOT/label-index 的生成行改由该槽输出节点；系统继续负责条目顺序/生成块，
  `:text` 摘要从最终节点得到。页面可覆盖该槽，inline 节点保留样式。
- 输出校验与 display slot 缓存沿用现有基础；带 label 的 LOF/LOT/label-index 条目
  生成 `#xref-<label>` 链接，由标题/交叉引用目标的 anchor 表解析。

## 7.9 DE2.7 citation-label 槽（numeric 首片）

- `:citation-label`（inline）上下文 `:keys`、`:numbers`、`:labels`、`:missing`、
  `:style`、`:default-label`；numeric style 默认 label 保持 `[1, 3]`/`[key?]`。
- `eikon-citation-display-body` 在 numeric style 下先解析该槽并展平；空结果回退
  原 numeric body；非 numeric style 仍返回 NIL，交给 ebib 的 author-year 路径。
- 页面可覆盖；输出校验与 display slot 缓存沿用现有基础。author-year style 下，
  页面或非 generic 默认 style 的 `:citation-label` 覆盖会返回非数字正文（第二值
  NIL），由 ebib 以 author-year 前缀/括号显示；未覆盖时继续用 ebib 自身标签。
  provider 还可返回第三值 STYLED-RUNS（`(text attributes)`），citation 绘制按
  run 样式量宽/绘制，纯文本与光标映射仍用字符串正文。该接入依赖
  eikonal.ebib 支持 provider 可选第二/第三返回值。

## 7.10 DE2.7 bibliography-entry 槽

- `:bibliography-entry`（`:blocks`）上下文 `:key`、`:number`、`:label`、`:title`、
  `:style`、`:default-entry`；默认把一个 `:paragraph` 块包住 `:default-entry`，
  页面可返回一个或多个展示块。
- `:bibliography` 生成块的 children 改由该槽生成；旧的
  `eikon-bibliography-lines` 保留为字符串回退，记录/排序共享
  `eikon-bibliography-records`。输出校验与 display slot 缓存沿用现有基础。
- LaTeX 文献导出在有效条目偏离默认时渲染该槽的展示块；默认/无覆盖保持原
  `ibitem` 标题输出。author-year citation-label、生成块/标题页整体生成槽仍待做。

## 7.11 DE2.7 title-page-content 槽（整体标题页生成）

- `:title-page-content`（`:inline`）上下文 `:title`、`:subtitle`、`:author`、
  `:date`、`:edition`、对应的 `:title-label`/`:subtitle-label`/`:author-label`/
  `:date-label`/`:edition-label`（inline）、`:style`、`:default-nodes`；generic
  默认返回 `:default-nodes`。
- 页面或 style 覆盖时以 title-page 块为缓存节点解析；没有来源时回退旧生成行。
  输出节点可通过文字属性 `:heading-level`（正整数）表达标题/副标题行。
- TOC/图表目录/索引等其余生成块的整体生成槽仍未定义。

## 7.12 DE2.7 generated-block-content 槽（TOC/图表目录/索引整体生成）

- 输出类型 `:generated-inline`：与 `:inline` 相同，但允许生成内容携带内部
  `:link` 文本属性（普通 `:inline` 与页面 `make-text-run` 仍拒绝 `:link`）。
- `:generated-block-content` 上下文 `:kind`（`toc`/`list-of-figures`/
  `list-of-tables`/`label-index`）、`:style`、`:default-nodes`；generic 默认返回
  `:default-nodes`。
- TOC/图表目录/索引生成块按块节点缓存解析；无来源时回退旧生成行。title-page
  使用专用 `:title-page-content`；bibliography 仍按条目槽生成。

## 7.13 DE2.7 bibliography-content 槽（整体文献块生成）

- `:bibliography-content`（`:blocks`）上下文 `:style`、`:default-blocks`；generic
  默认返回默认文献块（来自 `:bibliography-entry` 的块，没有条目槽时把生成行
  包成段落块）。
- bibliography 生成块按块节点缓存解析；页面或 style 覆盖可整体替换文献块内容；
  无来源时回退默认文献块。`bibliography-entry` 仍负责逐条目生成。

## 8. 当前边界

- 缓存键使用显式 `eikon-display-context-revision-token`：按上下文 schema 字段
  计算，节点值按类型/文本/属性规范化，列表与 block 子节点递归规范化，因此重新
  构造的相同 inline/block 节点可复用缓存。展示函数调用前会收到 opaque
  `display-snapshot`（`getf` 可读）；文档分量的独立修订 id 仍由 schema 字段值承载。
- `:heading-label` 返回带样式 text-run 时，布局和 TOC 已保留样式；交叉引用已通过
  运行缓存保留 bold/italic/code/script/strikethrough 绘制，视觉仍待作者确认。
- 页面函数/helper 中引用已登记系统 helper/构造器时，写端已按其 owner 推导
  provider 并加入 `:requires`；导言字段含缺失 provider 占位符时页面只读打开并
  诊断，加载时跳过生成块求值。页面操作符直接调用的推导仍待做；函数/helper 编辑
  命令的离屏 editor frame 验收已做，真实键位/体验待作者确认。
- 页面与 style 的标题显示覆盖、style `:levels` 覆盖的 LaTeX 导出均已显式报错；
  交叉引用 inline 样式已进入版面，仅余删除线/交叉引用视觉的作者确认。
- 脚注 reference/text 两面 marker（含注文区）、列表 marker、caption-prefix（含
  旧 `:caption` 兼容路径）与公式 label 的 inline 样式已进入版面；LaTeX 自定义
  列表（description）、脚注（局部 thefootnote）与公式（`\tag*`）标记已支持；
  LOF/LOT/label-index 条目带 `#xref-<label>` 锚点链接。
- DE2.4 已落地列表 marker、公式编号/label、交叉引用 reference-label 与图表/代码
  object-name/number/caption-prefix；列表 marker、caption-prefix（含旧 `:caption`
  兼容路径）与公式 label 的 inline 样式已进入版面，LaTeX 自定义列表/公式标记已
  支持；LOF/LOT/label-index 条目带锚点链接。
- DE2.5 已落地 front-matter/metadata label、`toc-entry` 与 `list-of-entry`，
  front-matter/metadata label 的 inline 样式已进入版面/标题页；独立只读快照/
  revision token 仍待做。
- DE2.7 已落地 numeric/author-year `citation-label`（含 inline 样式 runs）、
  `bibliography-entry`、`bibliography-content`、LaTeX 文献条目导出、
  `title-page-content` 整体标题页生成与 TOC/图表目录/索引的
  `generated-block-content` 整体生成；生成槽 schema 与作者效果仍待确认。
- 公式 label 与 marker 的带样式 inline 绘制、LaTeX 自定义公式/列表/脚注标记支持
  仍待做（当前自定义导出显式报错）。
- 尚未登记任何实际内容子系统的纯对象构造器；目前只提供注册 API 与测试构造器。
- 节点预算已由构造器/`seq` 消费，但尚未接入 doc 级派生内容总预算。
- 检查见 `code/display/tests/check-display.lisp`；当前实现记录与验证数见
  [DE2 任务页](tasks/DE2-preamble-display-functions.md)。
