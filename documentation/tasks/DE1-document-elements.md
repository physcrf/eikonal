# DE1 generic 文档元素集

> 状态：completed（待作者效果确认）；最后设计：2026-12-18；最后实施：2026-12-19。
> 进度：DE1.1（表头语义 + 题注统一/迁移）与 DE1.2（subtitle / keywords / 标题页与标题带）已实现；DE1.3 核心（脚注对象/页面/编号/标记/LaTeX 导出、文末只读注文区、正文 object-edit、注文内引用源与带 label 的行内/块级目标索引）已实现（待作者效果确认；DE2.6 已提供 `:footnote-marker` 槽，reference/text 两面默认与页面覆盖可生效，两面 inline 样式已进入绘制/注文区，LaTeX 自定义标记使用局部 thefootnote；未带 label 的正文块目标与块 label 改名/物化暂不开放），DE1.4 EX1 前六片、EX2 定理、EX3 主题索引与 EX4 术语表 provider 样例已实现（引用/编号、LaTeX 导出器、生成块、默认 crossref 规格、block/inline 页面形式与导出 writer；定理 7/0、索引 7/0、术语表 6/0、provider 实框样张 7/0、provider 前缀 4/0；2026-12-19，待作者确认其余协议与 provider 实现）。
> 范围：只考虑 `generic` style。`book` / `thesis` / `numeric` 以后从这份元素集
> 继承，不在这里定义章、节称呼或学术专属编号。
> 本文是要素设计，不是当前能力清单；已有行为以源码与
> [eikon-mode.md](../eikon-mode.md) 为准。

## 0. 结论

`.eikon` 已经能表示大多数文档要素，缺的不是节点类型，而是一份**封闭的语义元素表**：
哪些东西是文档元素、各自用什么表示、由谁生成、怎样编辑和导出。附录暴露的正是这个
问题——它曾经没有语义位置，现在落到 heading 的 `:appendix` 属性，不需要新的 kind。

建议把 generic 的核心补齐到这一组：

| 区域 | 元素 | 表示 | 状态 |
| :--- | :--- | :--- | :--- |
| 文前 | 标题页 | 生成块 `:title-page` + 导言字段 | 已有 |
| 文前 | 副标题 | 导言字段 `:subtitle` | 新增 |
| 文前 | 摘要 | 内容块 `:abstract` | 已有 |
| 文前 | 关键词 | 内容块 `:keywords` | 新增 |
| 文前 | 目录 | 生成块 `:toc` | 已有 |
| 文前 | 图目录 / 表目录 | 生成块 `:list-of-figures` / `:list-of-tables` | 已有 |
| 正文 | 标题与层级 | `:heading` + `:heading-level` / `:label` / `:appendix` | 已有 |
| 正文 | 附录开头 | heading 属性 `:appendix t` | 已有 |
| 正文 | 段落 | 连续文本节点；不建 `:paragraph` 块 | 已有约定 |
| 正文 | 列表 / 列表项 | `:list` / `:list-item` | 已有 |
| 正文 | 引用 | `:quote` | 已有 |
| 正文 | 代码块 | `:code` | 已有 |
| 正文 | 分隔线 | `:rule` | 已有 |
| 正文 | 表格 / 行 / 格 | `:table` / `:table-row` / `:table-cell` | 已有 |
| 正文 | 表头 | 表上的 `:header-rows`；不再只靠「第一行」猜测 | 补语义 |
| 正文 | 图 | `:figure` + 图片对象 + 题注 | 已有 |
| 正文 | 题注 | 可编辑内容块 `:caption` | 补统一 |
| 正文 | 公式 | 行内对象 `:math-formula`，可 display | 已有 |
| 正文 | 链接 / 图片 / 交叉引用 / 文献引用 | 行内对象 | 已有 |
| 正文 | 脚注 | 行内对象 `:footnote`，自带正文子树 | 新增 |
| 文后 | 参考文献表 | 生成块 `:bibliography` | 已有 |
| 文后 | 标签索引 | 生成块 `:label-index` | 已有 |
| 文后 | 主题索引 / 术语表 | 生成块，配行内索引项 | 扩展，不进本次核心 |
| 文后 | 定理、证明等环境 | 由扩展系统登记 block kind | 扩展，不进 generic 核心 |

`appendix` 是泛对象，不是特殊内容：它只是标题的编号模式。generic 仍然只有 heading
level 1–6，没有 `:part` / `:chapter` / `:section` 容器。front matter / back matter
也不建容器；作者用标题、生成块和排列顺序表达它们。

## 1. 元素判据

1. **文档树保持扁平。** 层级由 heading level 表示，不把章节做成嵌套容器。这样
   include、跨块编辑、撤销和结构命令都只有「块序列」一种形态。正文里可以嵌套的
   只有元素自己的合法孩子（列表项、表格行、题注等）。
2. **元素 = block kind + attributes，除非它有自己的内部内容。** 附录是属性而不是
   kind；标题层级、表头行数也都是属性。只有需要携带独立子树、独立编辑状态或独立
   几何的元素才成为新的 node/object 类型，例如公式、脚注、题注。
3. **作者内容与生成内容分开。** 标题、摘要、题注、脚注正文是作者内容，必须可编辑。
   TOC、图/表目录、参考文献表是生成块，只写声明，children 不落盘；编号、前缀和
   页码由排版派生。
4. **语义进文档，版式进 style/view。** 不增加「居中」「第几页」「分栏」块。分页、
   页眉页脚、字号和列宽是视图或导出器的职责；脚注的位置也是一项排版策略，而不是
   文件里再存一份注文。
5. **题注和注文是带格式的内容。** 不能退化成只能放一个字符串的属性；它们应能包含
   文字属性、公式、链接、交叉引用和文献引用。属性字符串只作旧页面读入兼容。
6. **编号、标签前缀都不是内容。** 文档只存标题文字、可选 `:label`、块 kind 和属性。
   标题号、图/表/公式号、脚注号由文档顺序派生。删除前面的元素会自动重排。
7. **generic 不引入学术专属语义。** 定理、证明、术语表、主题索引等可以以后按需扩展；
   它们不能因为没有就阻挡普通文档。

## 2. 现有覆盖与真正的缺口

现有覆盖已经包括：导言和标题页字段、标题 1–6 级自动编号、附录字母编号、摘要、
列表、引用、代码、表格、图、公式、链接、文献引用、交叉引用、目录、图/表目录、
标签索引、参考文献表、include/embed，以及标题、公式、图、表、代码的 `:label`
与自动引用。

需要补的只有下面几类：

1. **脚注没有元素。** 它是普通文档最常用、且当前完全缺失的语义。
2. **题注不统一。** 图的题注已经是可编辑块；表和代码仍把题注保存在 `:caption`
   字符串属性里，无法自然放富文本和行内对象。三者应该共用一种表示。
3. **文前元数据过少。** 标题页只有 title/author/date/edition；副标题没有位置，
   关键词也没有可排版的元素。摘要已经正确地是内容块，不应再退回导言。
4. **表头是显示推断。** 目前排版把第 0 行当表头，文档没有「哪些行是表头」的语义；
   无表头表、多行表头都没有正规写法。
5. **索引、术语表、定理环境不属于 generic 核心。** 它们是扩展元素，先在设计上留出
   空间，不急于塞进核心词汇。

## 3. 补齐设计

### 3.1 Appendix

保留现有语义：第一个带 `:appendix t` 的顶层 heading 打开附录模式，从它起同层标题
编号改为 A、B、…，更深层是 A.1、A.2；后续再带该属性的标题不会重新开始。文档末尾
没有额外的「附录结束」标记；附录之后的生成块（参考文献、图目录等）不参与标题编号。
图表公式的编号也不因附录而重置，这一点与 LaTeX 默认一致。

不新增 `:appendix` 容器，也不新增 `:back-matter` 容器。若以后确实需要「附录之后
回到正文编号」，那应另设计显式的编号模式切换，不与 appendix 混在一起。

### 3.2 题注

统一后的题注：

- 题注是所属块的子块 `:caption`，不是字符串属性。它的文本是作者内容；图片、表格、
  代码都可以有题注。没有题注就不创建空块。
- 块自己保存 `:label`，题注块不保存标签或编号。kind 前缀（图 1、表 2、代码 3）由
  所属块 kind 与文档顺序生成，不写进题注。引用指向所属块。
- 题注内允许文字属性、数学、链接、交叉引用和文献引用；它和正文一样走文档事务和
  撤销。题注的旧读法（`:caption` 属性，以及旧 `:figure-caption`）在读入时迁移成
  题注块，写回时只写规范形式。
- 题注的位置由元素种类决定：图的题注在图下，表/代码的题注按 style 决定；排版器
  读取同一个 `:caption` 块，不复制一份字符串。

### 3.3 脚注

- 新增行内对象 `:footnote`。它携带自己的正文子树，正文按普通文档块/段落编辑，
  可以有多个段落、列表和行内对象；不是一段只能改的属性字符串。
- 注文随引用点一起保存和移动，不在文末另存一份。引用标记是生成的，不存编号；文档
  顺序决定编号。脚注内不允许再嵌脚注。
- 编辑时像公式对象一样进入 object-edit，退出后回到正文；复制、删除、撤销都以整个
  对象为单位。注文内的内容仍然可以参与搜索、引用索引和导出。
- 放置是渲染策略：`generic` 的连续视图先按文末注展示（在文末派生一块只读的临时
  注文区，不是作者写的生成块）；PDF/LaTeX 导出按页放在页脚。以后有分页引擎时，
  style 可以改为页脚注，而文档元素不变。

### 3.4 文前

- `:title-page` 继续只声明「这里放标题页」，显示内容从导言字段派生。新增已登记的
  导言字段 `:subtitle`，标题页和文首标题带都可以显示；不把副标题写进标题文字。
- 关键词作为内容块 `:keywords`，与摘要同级，放在摘要后。它允许文字属性，排版时由
  generic 生成关键词前缀；不把它塞成导言字符串，避免以后无法携带行内内容。
- 摘要继续是 `:abstract` 内容块。标题页字段仍只负责文档级元数据，不承载正文内容。
- 仍不新增 front matter 容器。标题页、摘要、关键词、目录的先后由作者排列，style
  可以检查推荐顺序；include 仍按普通块序列展开。

### 3.5 表头

表块增加 `:header-rows`（非负整数），表示前多少行是语义表头；默认值 1 保持现有
「第一行是表头」的显示行为。无表头的表写 0，多行表头写实际行数。显示层原来的
「第 0 行加粗/底色」和导出的表头横线都从这一属性派生，不再各自按位置猜。旧页面
没有该属性时按 1 解释。

实现补记（2026-12-19）：`:header-rows` 优先；缺省时兼容旧表级 `:header`
（T→1、NIL→0），再缺省为 1；非法值按 1。文档表格操作、排版样式/CLIM/SVG 和
LaTeX 导出都使用该语义，详见 §7。

### 3.6 扩展元素

以下元素设计上独立，但不进 generic 核心：

| 元素 | 需要的东西 | 归属 |
| :--- | :--- | :--- |
| 主题索引 | 行内索引项 + 生成 `:index` 块 | 扩展系统 |
| 术语表 | 术语/释义的语义块或定义列表 | 扩展系统 |
| 定理、引理、证明、定义 | block kind + 可配置编号与标题 | 扩展系统 |
| 子图、边注、分栏、强制分页 | 各自的几何和导出规则 | 以后分别设计 |

原则不变：扩展元素登记自己的 block/object kind，不修改 generic 的元素含义；未加载的
扩展按现有占位规则只读显示，核心页面仍可打开。

设计草案（扩展点、切片与待作者决定）：[DE1.4 扩展元素设计](DE1.4-extension-elements.md)。

## 4. 序列化与兼容

- heading、caption、keywords、table 等继续用现有 `(block :kind … :attributes …)`
  页面形式；只有脚注需要新的行内页面操作符，因为它是行内对象。
- 这些是增量元素，不改变页面版本和 `:requires` 规则：核心元素不需要 provider；
  扩展元素仍由 provider 登记。旧实现读到不认识的元素时按现有占位/只读规则处理，
  不能悄悄丢内容。
- 只读入旧表示、只写新规范形式：表/代码的 `:caption` 属性与图的
  `:figure-caption` 在读入时合成 `:caption` 块，保存时不再写回属性字符串。
- 生成块仍只写声明；脚注正文是作者内容，必须落盘。编号、目录、参考文献条目和
  文末注文区都不落盘。

## 5. 完成标准

一个元素只有同时具备以下能力才算落地，不能只做读入或只做绘制：

1. 构造、序列化、读回、保存后形状稳定，生成内容不被写成作者内容；
2. 在文档事务内可插入、删除、移动，撤销/重做一条命令只产生应有的历史；
3. 光标、选区、复制粘贴能回到合法位置，不产生幽灵前缀或重复编号；
4. generic 视图可读可编辑；未加载扩展时只读占位不崩；
5. LaTeX/PDF 导出与视图共享同一份语义，不各自维护第二份题注/编号/元数据；
6. 有构造—编辑—保存—重开形式的检查，覆盖编号重排、交叉引用和旧形式迁移。

## 6. 切片规划

状态见下表；已完成切片的实施记录在 §7–§9。默认一次推进一个切片。跨 DE2 的共享协议先约定
再并行，结果分别写回各自任务页。

| 切片 | 优先级 | 状态 | 出口 | 依赖 |
| :--- | :--- | :--- | :--- | :--- |
| DE1.1 题注统一与表头语义 | P0 | 已实现（待作者效果确认） | 图/表/代码共用可编辑 `:caption` 块；表有 `:header-rows`；旧属性/`figure-caption` 读出迁移；视图、TOC、引用、导出同源 | — |
| DE1.2 文前补齐 | P0 | 已实现（待作者效果确认） | `:subtitle` 字段、`:keywords` 内容块、标题页与标题带显示；不把词写成导言字符串 | — |
| DE1.3 脚注 | P1 | 已实现（待作者效果确认；`:footnote-marker` 槽已由 DE2.6 提供，reference/text 两面样式已进入绘制/注文区，LaTeX 自定义标记使用局部 thefootnote；未带 label 正文块目标与块 label 改名/物化暂不开放） | 行内 `:footnote` 对象带可编辑正文子树；派生编号/注文区；连续视图与导出；禁止嵌套 | DE2.1 的展示槽运行（marker 可先用默认）；其余内容侧可先做 |
| DE1.4 扩展元素 | P2 | in-progress（EX1 前六片 + EX2 定理 + EX3 主题索引 + EX4 术语表 provider 样例：自定义 block/inline kind 的引用/编号与共享计数器、导出/生成块/页面形式 hook、theorem 7/0、thematic-index 7/0、glossary 6/0、provider 实框样张 7/0、provider 前缀 4/0；其余 provider 与作者确认待做） | 主题索引 / 术语表 / 定理环境按扩展 provider 单独立项，不并入 generic | DE1.1–DE1.3；DE2.1 的槽与构造器基础 |

接缝：

- DE1.1 的题注块/表头表示是 DE2.4 的 `caption-prefix` 槽输入；两边开工前先冻结
  块 kind、属性和 label 归属，不各自定义第二套。
- DE1.2 的字段/标签与 DE2.5 的 `metadata-label` / `front-matter-label` 共享口径。
- DE1.3 的脚注 marker 由 DE2.6 的槽提供；内容编辑、注文区和导出不等 marker 槽。
- 先做 DE1.1；它与 DE2.1/DE2.2 的文件面基本不重叠，可先开其中一边再串接。

**明确不做：** generic 的 chapter/part 容器、front/back matter 容器、把页眉页脚/
分栏/分页做成文档块、把摘要或关键词写成导言字符串、在文档里保存自动编号。


## 7. 实施记录（2026-12-19）：DE1.1 表头语义与题注统一

DE1.1 先拆出可独立验证的表头语义 DE1.1a；题注统一/迁移记为 DE1.1b。两部分现已
实现，DE1.1 待作者效果确认；DE1.2–DE1.4 尚未开工。DE1.1 的出口以 §6 为准。

### 实现

- 文档语义：`eikonal.document::table-header-rows` 读表块属性。`:HEADER-ROWS`
  优先；缺省时兼容旧表级 `:HEADER`（T→1、NIL→0）；再缺省为 1；非法值按 1。
  旧页面没有该属性仍按第一行表头解释。表格行盒/导出不再各自猜下标。
- 文档表格操作（`code/document/block-operations.lisp`）：
  - 在表头块内部插入行（插在最后一个表头行之前）时 `:header-rows` 加一；
    插在最后表头行之后不增加；
  - 删除行时所有语义表头行都拒绝删除；`:header-rows 0` 时第 0 行可删，但拒绝删掉
    最后一行；
  - 排序只排数据行，前 `:header-rows` 行保留在顶部；
  - `table-rebuild-with-rows` 增加可选的 `:header-rows` 更新，重建时继续保留表格
    其他属性。
- 排版/样式（`code/typesetting/engine.lisp`、`box.lisp`、`engine-text.lisp`）：
  - 排版表格时按 `:header-rows` 绑定表头行数，所有语义表头行的文字都带
    `:table-header`；
  - 行块盒新增内部 `table-header-p` 标记，由表格 `:header-rows` 计算。
- 绘制/导出：
  - CLIM 表格框用行盒标记画表头底色；表头下横线画在表头块与第一数据行之间，
    表头行之间仍是普通分隔线；
  - SVG 表头底色用同一行盒标记；
  - LaTeX 导出在语义表头块后写表头 `\hline`；`:rules :rows/:all` 仍按原有边界
    写横线。缺省 `:header-rows=1` 时，没有显式属性的表格也会写表头横线；旧显式
    `:header nil` 仍可抑制（映射为 0）。
- API：没有新增公开导出符号；`block-box` 只加了内部槽位，API surface 检查保持
  通过（80 个导出，digest 不变）。

### 验证

- 新增/扩展测试：
  - `code/document/test/table.lisp`：默认/旧 `:header`/非法值、插入、删除、排序；
  - `code/typesetting/test/table.lisp`：`:header-rows` 0/2 的文字 `:table-header`
    与行盒标记；
  - `code/eikon/tests/check-eikon-book.lisp`：LaTeX 导出的表头横线（2/1/0/缺省）。
- 结果：
  - `make test`：document 套件 507/0、typesetting 套件 6418/0、核心检查 388/0、
    API surface 32/0；
  - `make typesetting-test`：6418/0；
  - `check-eikon-book.lisp`：74/0；
  - `check-eikon-format.lisp`：58/0。

### DE1.1b 题注统一（2026-12-19）

- 统一表示：题注块规范 kind 为 `:CAPTION`；旧 `:FIGURE-CAPTION` 块、旧
  `(figure ... :caption)` 的 figure-object、表/代码旧 `:caption` 字符串属性都在
  读入时迁移成 `:CAPTION` 子块并去掉旧属性。图/表/代码 owner 保留 `:label`，
  题注块没有 label/编号/属性；规范孩子顺序为图题注末尾、表/代码题注开头（当前
  题注位置约定）。
- 保存：图块不再折回旧 `(figure … :caption "…")`；写盘前在临时副本上迁移旧
  figure/caption 表示（包括程序化构造、未经页面读入的内存表示），因此只写规范
  块形式；页面形式往返一致。requires 从规范元素推导（例如纯图块页面不再因旧
  figure operator 需要 `eikonal.eikon`）。
- 排版：题注块是普通可编辑 block child。figure 和 code block 走通用块布局，
  table block 显式把题注块排在网格上方；表格行/单元格路径改用真实孩子下标，题注
  占位不会让路径错一格；题注前缀由所属块的编号/样式生成，图/表/代码共用。
  当前显示位置：图在下方、表在网格上方、代码在代码卡片内（语言条下方）；尚无独立
  style 位置属性。
- 索引/引用/TOC：`cross-reference-node-caption` 与表/代码编号识别题注子块；
  list-of-figures/tables、label-index、xref、figure-resolved-caption 使用同一题注。
  表/代码只有带题注块时才占编号；图仍始终占图号。
- 导出：LaTeX figure/table 共用题注块 helper；表题注带表号；代码 verbatim 排除
  题注块，题注仍写为 `%%` 注释（沿用既有代码导出方式）。代码视图显示完整题注；
  LaTeX 导出端目前不生成可见的代码 caption 环境。
- 富内容/编辑：题注块可含行内公式；`document-replace` 修改题注文字后索引题注
  更新，`document-undo` 恢复；表/代码题注文本路径可寻址。
- 验证：
  - `check-eikon-figure.lisp` 45/0：旧表示迁移、规范写回、编号/引用、富内容、
    编辑/撤销、程序化旧块保存规范化；
  - `check-eikon-book.lisp` 77/0：表/代码题注导出，代码 verbatim 不含题注；
  - `check-eikon-format.lisp` 58/0、`check-eikon-cross-reference.lisp` 23/0；
  - `make test` 388/0（API surface 32/0）；`make typesetting-test` 6424/0；
  - `dev/probes/check-eikon-captions-gui.lisp` 6/6，离屏 frame 截图
    `.scratch/de1-captions-gui.ppm`（PNG 另存 `.scratch/de1-captions-gui.png`）：
    图题注、表题注 + 两行表头（表头灰色带）、代码题注（Lisp 语言条下的代码卡片）
    都正常绘制，无缺字。

### 仍待（DE1.1）

- 作者效果确认：当前题注位置（图下、表上、代码卡内）与代码题注的 LaTeX 注释
  导出方式需确认；若要求 style 可配置题注位置或 PDF 中可见的代码 caption
  环境，再补相应设计/实现。


## 8. 实施记录（2026-12-19）：DE1.2 文前补齐

### 实现

- 副标题字段：核心登记 `eikonal-subtitle`（页面 preamble `:subtitle`），book style 的
  `:title-page :fields` 也加入 `:subtitle`。标题页生成器固定按
  title → subtitle → author → date → edition 派生，缺字段不编造；标题/副标题生成
  文本分别带 `:heading-level 1/2` 并去掉 `title:`/`subtitle:` 标记；标题页块仍只保存
  声明，字段仍以页头为唯一来源。
- 标题带投影：文档协议新增 `document-display-subtitle`，eikonal 文档从
  `eikonal-subtitle` 派生；标题带在 `document-display-title` 可见时把副标题按版心宽
  折行追加到标题行后（标题带缓存键包含副标题）。当前标题带副标题与标题共用同一
  heading 样式；标题页副标题用 heading-level 2。
- 关键词内容块：`:keywords` 是普通作者内容块，与 `:abstract` 同级；作者文本不包含
  生成前缀。`typeset-block-prefix` 对 `:keywords` 生成 `关键词  ` 前缀，导出和视图
  共用 `eikon-front-matter-label` 的默认标签（当前值是 DE2.5
  metadata-label/front-matter-label 展示槽落地前的占位）。
- 构造/编辑：新增 `eikon-insert-keywords` 用户命令并从 eikonal 包导出；关键词块
  走普通块事务，可编辑/撤销，提供文本可寻址路径。
- 导出：LaTeX 导出把 `:keywords` 写成带同一标签的段首粗体前缀和作者内容；
  副标题目前只在标题页/标题带视图显示，LaTeX `\title` 尚未写入副标题，需要作者
  确认是否要改导出标题块。
- 保存：subtitle 页头字段、关键词块和生成块声明往返；标题页生成 children、关键词
  前缀都不落盘。

### 验证

- 新增 `code/eikon/tests/check-eikon-front-matter.lisp`：字段登记、副标题读入、
  标题页字段顺序/标题层级、关键词块与前缀、保存/读回、标题带投影、关键词编辑
  撤销、LaTeX 关键词导出；**19/0**。
- 既有回归：`check-eikon-book.lisp` 77/0、`check-eikon-format.lisp` 58/0、
  `check-eikon-figure.lisp` 45/0；`make test` 388/0（API surface 32/0）；
  `make typesetting-test` 6424/0。
- 标题带既有探针：`check-title-band.lisp` 13/0、
  `check-title-caption-wrap.lisp` 8/0。
- 新增离屏 GUI 探针 `dev/probes/check-de1-front-matter-gui.lisp` **5/5**：标题带
  显示 title + subtitle 两行，关键词块显示作者内容，截图无缺字；截图：
  `.scratch/de1-front-matter-gui.ppm`（PNG 另存
  `.scratch/de1-front-matter-gui.png`）。

### 仍待（DE1.2）

- 作者效果确认：标题带副标题是否要独立字号/样式、关键词默认标签是否用中文
  “关键词”（DE2.5 展示槽落地前）、LaTeX `\title` 是否要带副标题、标题页
  `:title-page :fields` 是否要真正驱动生成字段。当前按上面的固定行为实现。
- DE1.4 未开工；DE1.3 的实施记录见 §9。

## 9. 实施记录（2026-12-19）：DE1.3 第一片（脚注对象、页面与导出）

> 本切片未完成：文末派生注文区与正文子树编辑尚未实现，DE1.3 仍为进行中。

### 实现（已完成部分）

- 行内 `footnote-object`：携带独立正文 `document`；`make-footnote` 接受文档/节点表；
  `footnote-body`、`footnote-number`、`footnote-object-p`、`footnote-marker-text`
  导出。
- 页面形式：新增核心页面操作符 `footnote`，形式 `(footnote (document ...))`。它是
  核心操作符，页面的 `:requires` 不因脚注自身增加 `eikonal.eikon`；注文里的公式/
  图片 provider 仍由写端推导（脚注正文含公式时保存为 `:requires ("eikonal.math")`）。
  `make-load-form` 把正文文档转回嵌套 `document`；保存/重读的页面形式相等。注文内
  旧 figure/caption 表示在页面读入时走 `eikon-figure-objects-as-blocks` 规范迁移。
  构造器与页面读入都检查正文内不得再嵌脚注；嵌套页面保留占位、不得到脚注对象。
- 编号：编号不落盘。核心协议新增 `eikonal.document:document-prepare-display`
  （默认 no-op），在 `typeset-document`、LaTeX 导出、生成块刷新和交叉引用索引
  构建前调用；eikonal 方法用 `document-objects` 按文档顺序派生脚注号并写入运行时
  槽。读入/生成块刷新/排版时派生为 1、2……，编辑后的下一次派生重算。默认标记
  显示文本为 `[n]`、绘制为上标数字；
  `inline-object-metrics`、`inline-object-typeset-box`、`inline-object-caret-cover-p`、
  `inline-object-caret-extent`、`draw-inline-object` 已接入。
- 视图：当前连续视图只显示上标标记（见 GUI 探针截图）；注文自身尚未在文末派生
  只读注文区显示。
- 导出：LaTeX 内联导出为 `\footnote{...}`，正文复用块导出。手工用 XeLaTeX 编译了
  含“段落正文 + display 公式”的脚注样张成功（单页）；这是手工样张验证，不是自动
  测试。导出使用 LaTeX 的自动编号（正常文档顺序与派生序号一致），尚未切换到
  DE2.6 marker 槽的显式编号；注文内引用/公式的交叉引用索引尚未接入主文档。
- 搜索/索引：脚注对象的 plain-text 返回注文文本，主文档的 `document-plain-text`
  会包含注文文字；但注文内引用/公式还没有进入主文档交叉引用索引。标题骨架/TOC
  改用 `node-rendered-text`，标题里的脚注显示 `[1]` 而不是注文正文；这是 DE2.5
  的 TOC 展示槽落地前的中间显示投影。
- API：`eikonal.document:document-prepare-display` 是文档协议新增通用函数（默认
  no-op）；`eikonal.eikon` 新导出 `footnote`、`footnote-object`、
  `footnote-object-p`、`make-footnote`、`footnote-body`、`footnote-number`、
  `footnote-marker-text`、`eikon-update-footnotes`。`make test` 的 API surface
  检查保持 32/0。

### 验证

- 新增 `code/eikon/tests/check-eikon-footnote.lisp` **17/0**：页面读入两个脚注、
  正文 text/block/公式、编号派生、保存时的 provider 推导、保存/重读形式相等、
  页面形式不带编号、嵌套构造器拒绝与页面占位、标题/TOC 用脚注标记、LaTeX
  `\footnote` 与公式前置。**尚未覆盖**文末注文区、编辑、注文内交叉索引。
- 新增离屏 GUI 探针 `dev/probes/check-de1-footnote-gui.lisp` **5/5**：标记编号
  派生 1、显示 `[1]`、无缺字；截图 `.scratch/de1-footnote-gui.ppm`（PNG 另存
  `.scratch/de1-footnote-gui.png`）。截图只显示上标标记，文末注文区尚未实现。
- 回归：`make test` 388/0（API surface 32/0）；`make typesetting-test` 6424/0；
  `check-eikon-book.lisp` 77/0、`check-eikon-format.lisp` 58/0、
  `check-eikon-figure.lisp` 45/0、`check-eikon-front-matter.lisp` 19/0、
  `check-eikon-cross-reference.lisp` 23/0。

### 仍待（DE1.3）

- 正文子树编辑：object-edit 入口、在文档事务内编辑注文（含撤销/重做/复制/删除与
  对象身份的整合），以及注文内容的搜索、引用索引和剪贴板路径。
- 连续视图的文末派生只读注文区；当前只有标记，注文内容不可见。
- 完整 `:footnote-marker` 槽（DE2.6）与样式覆盖；注文内引用/公式在主文档索引与
  导出中的编号一致；book/include 场景的编号范围；注文内段落/列表/公式的 PDF
  实际编译与排版校验（当前只手工编译一个样张）。
- 作者效果确认（注文区样式、标记样式、导出编号策略）。

## 10. 实施记录（2026-12-19）：DE1.3 补记——文末只读注文区

> §9 的视图与仍待中“文末注文区未实现”由本节取代；正文编辑、注文内搜索/引用索引、
> DE2.6 marker 槽仍待。

### 实现

- 文档协议新增 `eikonal.document:document-display-endnotes`（默认 NIL）：返回一个新
  派生文档，供连续视图作为只读投影使用；它不是作者内容，不保存、不插入
  DOCUMENT、不进入 DOCUMENT 的编号/位置/撤销。
- eikonal 方法：按 `eikon-update-footnotes` 的顺序把脚注构造成派生文档——一个
  `:rule` 分隔块，然后每个脚注一个 `:footnote-entry` 块，内容为 `[n] ` 文本 +
  注文正文节点。注文节点与作者子树共享（只读投影）；无脚注给 NIL。
- GUI：`document-surface-layout` 在主版面重排时同时类型化派生注文文档，缓存进
  pane 的 endnotes 槽；`document-surface-content-height-for` 把间距与注文区高度
  计入滚动高度；`document-surface-paint` 在主版面之后、行号/presentation 之前以
  同一 x 原点/裁剪绘制。注文区不在主 layout 的行/位置中，因此没有行号、
  caret/selection、presentation，不参与主文档节点与编号。retained history 重绘后
  注文区仍在（探针第二次截图）。
- 显示样式：当前按“水平线 + `[n]` 条目”显示；`:footnote-entry` 在 typesetting
  的块间距为上下 4px；正文与主文档同字体/同宽度、无首行缩进；暂不加“Notes/注”
  等标签（留给作者效果确认/DE2.5 展示槽）。注文内可有段落/块与行内对象（GUI
  样张含 inline formula 与第二段）。
- 导出仍走 LaTeX `\footnote{...}`（页脚），不使用这棵派生注文文档；视图与导出的
  编号都来自同一文档顺序：视图用派生脚注号，LaTeX 用 `\footnote` 的自动计数器。
  尚未接入 DE2.6 的自定义 marker 槽；book/include 的编号范围未专门处理。
- 注文区是只读投影：不能被光标/选区寻址。主文档的 `document-plain-text` 中脚注
  对象的 plain-text 包含注文文本，但注文内引用/公式尚未进入主文档引用索引，脚注
  区本身不注册 presentation。正文编辑、注文内搜索/引用索引、剪贴板路径仍待。

### 验证

- `check-eikon-footnote.lisp` **19/0**：新增“文末注文区是独立派生文档”（主文档
  节点数不变、rule + 两个 footnote-entry）与“注文区条目用标记+正文且不递归”。
- GUI 探针 `check-de1-footnote-gui.lisp` **8/8**：文末注文区显示 `[1]` + 注文正文
  与第二段，注文区不在主文档节点/主 layout 文字中，无缺字；截图
  `.scratch/de1-footnote-gui.ppm`（PNG `.png`），重绘后截图
  `.scratch/de1-footnote-gui-repaint.ppm`（PNG）证明 retained replay 后仍在。
- 回归：`make test` 388/0（API surface 32/0）；`make typesetting-test` 6424/0；
  eikon `book` 77/0、`format` 58/0、`figure` 45/0、`front-matter` 19/0、
  `cross-reference` 23/0、`include` 49/0。

### 仍待（DE1.3）

- 正文子树编辑：object-edit 入口、在文档事务内编辑注文（撤销/重做/复制/删除与
  对象身份的整合）；当前只能从页面/对象 API 构造。
- 注文内搜索、引用索引和剪贴板路径；注文区只读投影不提供这些位置。
- 完整 `:footnote-marker` 槽（DE2.6）与样式覆盖；注文内引用/公式在主文档索引与
  导出中的编号一致；book/include 编号范围；注文内段落/列表/公式的 PDF 实际编译
  与排版校验（当前只手工编译一个样张）。
- 作者效果确认（注文区是否要标签/不同字号/缩进、标记样式、导出编号策略）。

## 11. 实施记录（2026-12-19）：DE1.3 补记——正文 object-edit

> §10 的仍待中“正文编辑”已在源码里落地；注文内搜索/引用索引、DE2.6 marker 槽与
> 作者确认仍待。

### 实现

- 脚注正文统一为可编辑的 `EIKON-DOCUMENT`（页面读入的 simple document / 节点表在
  `make-footnote` 里转换，保留 annotations）；`eikon-update-footnotes` 每次派生时把
  主文档的 style/style-name/style-missing 抄给正文文档。主文档只读时，打开的正文
  session 也是只读。
- object-edit：`edit-document-object` 对 `footnote-object` 打开一个临时 `:tree`
  session（正文文档、主 session 的 mode、`<tree document>` 主表面）；主 session 存
  在状态表里，主 surface 换到正文 session，frame 标题改为“脚注正文编辑”，底部提示
  “正文随主文档保存；C-c C-] 退出”。退出命令 `eikon-exit-footnote-edit` 恢复主
  session；在正文里光标不在对象上时 `eikon-edit-object`（C-c C-e）也可退出。
- 正文 session 使用普通文档命令；它自己的 undo/redo 逐命令工作，且事务 ownership
  停在进入点之前的正文历史。正文里可以插入文本、块与行内对象（探针插入了行内公式）。
- 命令入口：`eikon-current-object` 在 `session-object-at` 之外，增加
  `eikon-inline-object-at-position`（按完整 position path 找行内对象）；这样块内
  的脚注/公式等也能被 C-c C-e 命中。探针验证了主文档脚注标记路径上的
  C-c C-e 入口对象解析。
- 退出时按正文 document 的 undo depth 净增数，把整段正文编辑记成主文档**一条**
  `document-object-edit`（owner 为主 session，主光标作为 transaction caret）；
  该 object-edit 的 revert/redo 闭包逐条调用正文 document 的 undo/redo。主文档
  节点树不变；主文档 revision/object epoch 前进，标记为 modified，注文区/保存随
  新正文更新。正文没有净事务变更时不写主历史。主文档 undo/redo 会撤销/重做整段
  正文编辑（含正文里的公式对象节点）。
- 限制：主文档历史语义是“一次退出正文编辑 = 一条 object-edit”，不是把正文 session
  内的每个命令分别记进主文档；正文 session 内仍是逐命令 undo/redo。这一点需要作者
  确认是否符合“object-edit”预期。复制/删除整条脚注对象沿用既有 inline-object 路径，
  未新增专门探针。

### 验证

- 新增 `dev/probes/check-de1-footnote-edit.lisp` **10/10**：
  - 进入独立正文 session，正文继承主文档 style；
  - 主文档脚注标记路径能找到脚注对象（C-c C-e 入口）；
  - 正文 session 内文本编辑可 undo/redo；
  - 退出后回到主 session，主文档节点数不变；
  - 主文档新增一条 object-edit 并标脏；
  - 主文档 undo/redo 撤销/重做整段正文编辑（含插入的公式对象）；
  - 正文 session 内可插入行内公式；
  - 保存主文档并重开：正文文本、公式对象与注文区投影都保留编辑；
  - 正文编辑截图 `.scratch/de1-footnote-edit.ppm`（PNG `.png`）。
- `check-eikon-footnote.lisp` **21/0**：新增退出命令可被 M-x 找到、C-c C-] 绑定。
- 回归：`make test` 388/0（API surface 32/0）；`make typesetting-test` 6424/0；
  eikon `book` 77/0、`format` 58/0、`figure` 45/0、`front-matter` 19/0、
  `cross-reference` 23/0、`include` 49/0；标记/注文区 GUI 探针 8/8。
- 已知既有失败：`check-eikon-mode.lisp` 96 项、1 项失败（“另一个 view 指向同一公式
  时画它自己的光标”）；在本次改动前的 `c94280e6` 上同样失败，与本切片无关。

### 仍待（DE1.3）

- 注文内搜索、引用索引和剪贴板路径；正文内公式/链接的结构编辑 undo 依赖正文 document
  自己的事务记录，尚未专门验证。
- 主文档“整段正文 object-edit”历史语义的作者确认（见上）；完整 `:footnote-marker`
  槽（DE2.6）与样式覆盖；book/include 编号范围；注文内段落/列表/公式的 PDF 实际编译
  与排版校验；注文区标签/字号/缩进等效果确认。

## 12. 实施记录（2026-12-19）：DE1.3 补记——注文内引用/文献索引

> §11 的仍待中“注文内搜索/引用索引”中的**源**部分已落地；注文内目标（脚注正文里
> 的 label/heading/formula 作为被引用目标）仍未进主索引。完整 marker 槽与作者确认仍
> 待。

### 实现

- 新增 `eikon-footnote-body-objects` / `eikon-all-document-objects` 辅助，把脚注正文
  文档里的对象并入主文档的引用/文献对象遍历。`relink-cross-references`、
  `ensure-cross-reference-labels`、文献显示体重置、标签改名/使用量/引用报告都使用
  这组遍历；正文里的交叉引用因此能被 relink 到主文档目标。
- 主引用索引的树遍历在遇到 `footnote-object` 时，递归扫描正文中的**交叉引用源**
  与**文献引用对象**；站点路径使用主文档里脚注引用点的路径（正文没有独立的主树
  位置）。`citation-order` 因而按脚注出现位置纳入正文引用。
- 修复既有 `%register-citation` 只返回 `counter/unresolved/citation-order`、没有把
  更新后的 `citation-sites` 返回给调用方的问题；现在主文档和正文的 citation-sites
  都能得到。
- 文档协议层：eikon 文档新增运行时 `display-host`；脚注正文文档和派生注文区文档
  都指向主文档，`eikon-cross-reference-index` 遇到带 host 的文档时委托主文档索引。
  正文/注文区的交叉引用显示、文献显示和导出因此与主文档共用同一份索引；该 host
  不序列化、不参与文档节点/编号。
- 限制：正文中的**目标**（带 label 的 heading/公式/图/表）尚未建立主索引条目；
  主文档或正文对这类目标的引用只能解析主文档已索引的目标。正文内目标与主索引路径
  的映射留给后续切片/作者确认。

### 验证

- `check-eikon-footnote.lisp` **25/0**：新增一段程序化文档检查：
  - 主文档 heading（label `target`）为被引用目标，脚注正文内有交叉引用和
    测试用 citation 对象；
  - 正文交叉引用进入主索引并被 relink（identity 非空、显示非“未定义”）；
  - 正文文献引用进入 `citation-order` 和 `citation-sites`；
  - 正文文档与文末注文区文档的 `eikon-cross-reference-index` 委托主索引；
  - 正文引用站点路径仍指向主文档脚注位置。
  citation 测试对象用测试内的小 stub 包 `EIKONAL.EBIB.PAGE`，不依赖可选 ebib 插件。
- 回归：`make test` 388/0（API surface 32/0）；`make typesetting-test` 6424/0；
  eikon `book` 77/0、`format` 58/0、`figure` 45/0、`front-matter` 19/0、
  `cross-reference` 23/0、`include` 49/0；脚注标记/注文区 GUI 8/8、正文编辑 GUI
  10/10。
- 既有失败：`check-eikon-mode.lisp` 96/1（公式光标测试，改动前 `c94280e6` 已存在）。

### 仍待（DE1.3）

- 注文正文里的目标（label/heading/formula/figure）进主索引及路径/跳转语义。
- 完整的 `:footnote-marker` 槽（DE2.6）与样式覆盖；book/include 编号范围；PDF
  实际编译验收。
- 主文档“整段正文 object-edit”历史语义、注文区标签/字号/缩进等效果确认。

## 13. 实施记录（2026-12-19）：DE1.3 补记——注文内带 label 行内目标索引

> §12 的仍待中“注文内目标”里的**带 label 行内公式/图**已进入主索引；块级目标
> （heading/table/code）与完整 marker 槽仍待。未带 label 的正文公式仍不索引，保持
> 任务页已有导出样张的 `equation*` 行为。

### 实现

- 主索引的正文遍历 `walk-body` 除了登记交叉引用源/文献引用，还会对正文中的
  行内对象尝试 `%cross-reference-entry-for-node`；只有带 label 的正文行内目标才登记，
  避免改变未带 label 公式的编号/导出（DE1.3 任务页的 LaTeX 样张仍是
  `\begin{equation*}x\end{equation*}`）。
- 目标条目使用正文文档自己的编号表（文档编号/公式号从正文派生；图/表共享遍历
  计数器），但站点路径仍取主文档里脚注引用点的主树路径。正文目标因此能被主文档
  的交叉引用解析、显示和 relink；条目对象/节点仍是正文里的行内对象。
- 范围限制：正文里的块级目标（heading/table/code 等）暂不索引。块目标若没有 label，
  现有“插入引用时物化 label”和“重命名 label”会用主文档路径替换节点，对正文路径
  不安全；需要正文路径/正文树编辑支持后再开放。正文内带 label 的行内目标可被引用，
  跳到时落在脚注参考点（与 §12 的站点路径策略一致）。

### 验证

- `check-eikon-footnote.lisp` **27/0**：新增正文里的带 label 公式 `body-eq` 与主文档
  中指向它的交叉引用；验证主索引按 label 找到 :equation 条目、对象为正文公式、
  条目路径为主文档脚注点；主文档引用 relink 到该公式 identity 且显示非“未定义”。
  原有 LaTeX 导出样张仍为两个 `\footnote{` 且保留 `equation*`。
- 回归：`make test` 388/0（API 32/0）；`make typesetting-test` 6424/0；
  eikon `book` 77/0、`format` 58/0、`figure` 45/0、`front-matter` 19/0、
  `cross-reference` 23/0、`include` 49/0。
- 既有失败：`check-eikon-mode.lisp` 96/1（公式光标测试，改动前已存在）。

### 仍待（DE1.3）

- 注文正文里的块级目标（label/heading/formula block/table/code）进主索引及其
  路径/物化/跳转语义；正文内行内目标目前跳到脚注参考点而非正文内部位置。
- 完整的 `:footnote-marker` 槽（DE2.6）与样式覆盖；book/include 编号范围；PDF
  实际编译验收。
- 主文档“整段正文 object-edit”历史语义、注文区标签/字号/缩进等效果确认；整条脚注
  对象复制/删除的专门探针。

## 14. 实施记录（2026-12-19）：DE1.3 补记——注文内带 label 块级目标

> §13 的仍待中“正文块级目标进主索引”已对**带 label** 的块级目标开放；未带 label
> 的正文块目标与正文块 label 的物化/改名暂不开放。DE1.3 内容侧核心至此完成，
> 完整 `:footnote-marker` 槽按切片依赖留待 DE2.6；DE1.3 状态改为“已实现（待作者
> 效果确认）”。

### 实现

- `walk-body` 对正文块节点也尝试建目标条目（仅当块已有 label）；使用正文文档的
  编号表（heading/equation 从正文派生；图/表共享主遍历计数器），条目路径仍指向
  主文档脚注引用点。主文档/正文对正文块目标的交叉引用可以按 label/identity 解析、
  显示和 relink。
- 新增 `cross-reference-entry-body-target-p`：比较条目节点和主文档该路径上的节点；
  节点不在主路径上即为正文目标。块目标 label 物化与改名命令遇到正文块目标时显式
  报错，不再用主文档路径替换错误节点；正文行内目标（公式/图）的 label 修改仍走
  对象原地接口。
- 正文块目标条目目前只用于解析/显示/索引；跳到时落在主文档脚注引用点。正文块目标
  的 label 物化/改名需要正文路径编辑与对应事务，留给后续切片/作者确认。

### 验证

- `check-eikon-footnote.lisp` **28/0**：正文内带 label 的 heading 块进入主索引，
  主文档引用 relink 到其 identity 并显示解析；`cross-reference-entry-body-target-p`
  对正文块目标为真、对主文档目标为假。原有 LaTeX 导出样张保持 `equation*`。
- 回归：`make test` 388/0（API 32/0）；`make typesetting-test` 6424/0；
  eikon `book` 77/0、`format` 58/0、`figure` 45/0、`front-matter` 19/0、
  `cross-reference` 23/0、`include` 49/0。
- 既有失败：`check-eikon-mode.lisp` 96/1（公式光标测试，改动前已存在）。

### 仍待

- DE1.3：完整 `:footnote-marker` 槽（DE2.6）；正文未带 label 块目标索引入口与
  正文块 label 的物化/改名；正文目标跳转落到正文内部位置；注文区效果与“整段正文
  object-edit”主历史语义的作者确认；整条脚注对象复制/删除专门探针；PDF 实际编译。
- DE1.4 未开工；DE2 尚未开工（下一轮可进入 DE2.1 纯函数运行时与槽框架）。

## 15. 实施记录（2026-12-19）：DE2.6 交付脚注 marker 槽

> §14 的仍待中“完整 `:footnote-marker` 槽”已由 DE2.6 交付；DE1.3 状态仍为
> “已实现（待作者效果确认）”。

- `:footnote-marker` 上下文为 `:number`、`:style`、`:mode`（`:reference`/`:text`）、
  `:default-marker`；generic 默认 reference 为数字、text 为 `[n]`，page 函数可覆盖。
- `eikon-update-footnotes` 派生两侧 marker；改函数/style 会重算；输出类型经校验。
- LaTeX 导出仍用 `\footnote` 自动编号；有效 reference marker 偏离默认数字时显式
  报错，不静默导出。
- 验证：`check-eikon-display-slots` 26/0、`check-eikon-footnote` 29/0；其余回归
  388/0、typesetting 6424/0、footnote GUI 8/8、正文编辑 GUI 10/10；既有 mode
  96/1 不变。

### 仍待（DE1.3）

- 带样式 inline marker 的绘制与 LaTeX 自定义 marker 排版支持；book/include 编号
  范围与 PDF 实际编译验收。
- 未带 label 正文块目标入口与块 label 物化/改名；正文目标跳转落到正文内部位置；
  正文/注文区效果与“整段正文 object-edit”主历史语义的作者确认；整条脚注对象复制/
  删除专门探针。

## 16. 实施记录（2026-12-19）：DE2.6 补记——脚注 marker 样式与 LaTeX 自定义标记

- reference marker 的 inline 值进入 cached runs，按 bold/italic/code/script/
  strikethrough 绘制；text marker 的 inline 节点进入 endnote-area 的
  `:footnote-entry` children，注文区保留样式。
- 有效 reference marker 偏离默认数字时，LaTeX 导出在局部组内
  `\renewcommand{\thefootnote}{<marker>}` 再写 `\footnote{body}`；group 后计数器
  已递增。默认数字 marker 仍直接写 `\footnote`。
- 验证：`check-eikon-display-slots` 72/0、`check-eikon-footnote` 29/0；回归
  `make test` 388/0、typesetting 6424/0、footnote GUI 8/8、正文编辑 10/10。
- 仍待：脚注 marker 视觉作者确认；book/include 编号范围与 PDF 实际编译验收。
