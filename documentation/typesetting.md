# typesetting：文本排版内核

> 状态：current；最后核对：2026-12-28。系统：`eikonal.typesetting`；实现：[`code/typesetting/`](../code/typesetting/)。
> 内核只认识 `eikonal.document` 的节点协议，不依赖 CLIM 或 buffer；GUI 通过
> `clim-metrics` 提供度量、通过 `paint-box` 提供绘制。

## 1. 数据结构

（只列主要槽；完整定义见 `code/typesetting/box.lisp`。）

```lisp
box        width height depth
text-box   string style ink offsets node-index start end
hbox       children
vbox       children
glue       width stretch shrink
kern       width
rule       width height depth
line-box   boxes ascent descent y node-first node-last
layout     lines flows index width height version paragraph-cache cache-key
```

- `text-box-offsets` 是每个 item 的 x（相对盒左缘，长度 = 字符数 + 1）。
- `line-box` 的 `y` 是内容坐标；surface 绘制时再加滚动/留白。
- 盒携带节点区间，命中/绘制不回头问 document。

## 2. metrics 契约

```lisp
(measure-run metrics style string)
;; -> width ascent descent advances
(style-ascent metrics style)
(style-descent metrics style)
(style-height metrics style)
```

`advances` 是每个字符的步进；NIL 表示后端不提供，引擎退化为逐字符测量。GUI 的
`clim-metrics` 按 `(text-style, char)` 缓存字符宽，按 stream 复用 metrics 实例。

## 3. 引擎

- `typeset-document document metrics &key width style-context line-break justify
  cjk-spacing paragraph-style`：返回 `layout`；缓存键含 document/revision/
  edit-epoch/宽度/metrics/style-context、断行策略与注解指纹（edit-epoch 让事务内
  编辑立即触发新 layout）。段落缓存按「段内容 + 段首下标 + 宽度/样式/首行缩进」
  分键。`paragraph-style` 是 `(lambda (nodes width base) ...)`（`base` 是这段首
  节点在文档里的下标），键有 `:width :align :align-width :group :before :after
  :indent :first-indent`。
- `typeset-paragraph nodes metrics width &key … first-indent`：返回 `line-box`
  列表。`:first-indent` 是**段首缩进**（像素，`\parindent`）：只有第一行按
  `width - first-indent` 断行并右移，续行照旧占满宽度（`%wrap-boxes` /
  `%optimal-break-lines` 都接这个参数）。贪心与最优断行都只认「从 0 开始的
  第一行」，续行（`start > 0`）仍是整幅宽。
- `typeset-node node context`：行内对象/自定义块扩展点；不要递归回
  `typeset-document` / `typeset-paragraph`（会形成第二条排版真值）。
- `layout-invalidate` / `layout-cache-clear`。

文本按词/CJK 断行；CJK 遵守避头/避尾禁则（`%breakpoint-at`）。行内对象原子；块默认
vbox；行高取该行盒 ascent/descent 最大值。源码文档空行占一行（聊天摊平投影按
`:MESSAGE` 保持消息间距，不画额外空行）。块缩进是横向的：引用/代码文字从强调条或
卡片内缘起排；列表项有 marker 前缀（`• `/`1. `/`☑ `/`☐ `，嵌套把源码 `:INDENT`
列数按空格宽换算成像素）；`:RULE` 有可用宽度并画 1px 线。连续 `>` 行在 Markdown
codec 里合并成一个 `:QUOTE` 块。代码块例外：style context 可给 `:line-height`
（`DOCUMENT-SURFACE-STYLE-CONTEXT` 对 `:code-block` 按字体的 0.78 算）。

### 3b. 垂直节奏

排版只做「行高 + 段前/段后留白」，比例按 LaTeX article 10pt 与 TeXmacs 默认值：

| 项 | 值 | 出处 |
| --- | --- | --- |
| 段内行距 | 0.32 × 行高（`*LINE-LEADING-RATIO*`） | TeXmacs `par-line-sep = 0.2fn`，LaTeX article 10pt 为 1.2× |
| 正文段间距 | 0.5 × 字号（`+DOCUMENT-PARAGRAPH-GAP-RATIO+`） | TeXmacs 的段间距 |
| display 公式上下 | 1.0 × 字号（`+DOCUMENT-DISPLAY-SKIP-RATIO+`） | `\abovedisplayskip = \belowdisplayskip = 10pt @ 10pt` |
| 标题 | 见 `+DOCUMENT-HEADING-SPACE-RATIOS+` | 按 `\section` / `\subsection` / `\subsubsection` 默认 ex 值 |

- 行距按**行高**的比例算，段前/段后按**字号**算；整段取首行高度，行内公式撑高某行
  不改本段行距。
- 段首缩进由页面 style 的 `:page :paragraph-first-indent` 决定（单位是**英文字符
  数**，`\parindent` 的语义：N = 实测 N 个 `n` 的宽度；默认 0，`numeric` style 为 2，
  即两个小写英文字符宽，不是 2 × 字号）。只缩正文文字段落的第一行。块
  （列表/代码/表格/引用）、居中行（`:align`、Abstract 标题）和版头不缩——版头是
  第一个标题块之前的段落（题名/作者/单位/摘要），由
  `*DOCUMENT-FIRST-LINE-INDENT-START*` 判定。
- 段内 display 公式后面的那半段是**同一段**的续文，不是新段落：引擎在 `\[…\]`
  这类行内 display 对象之后拆出的段落若前一段是 prose 段、再前一段是 display
  段，就不给首行缩进（`%continuation-paragraph-p`）。LaTeX 里 `\[eq\]` 本身从不
  结束段落，所以公式前后共用一次 `\parindent`。
- 段前与上一段的段后**合并取大者**（不叠加）。display 公式上下合起来是一个字号。
- 代码块自己给 `:line-height`，这种行不再加行距。
- 两行之间的行距在命中测试里算**下面**那一行（`layout-line-at-y`）；最后一行下方
  空白返回 NIL。
- 量不出字号（headless、没有 `*DOCUMENT-SURFACE-STYLE-STREAM*`）时只做居中，不编造
  间距。

## 4. 查询

光标、命中、滚动和选区共用**内容行索引**与 stop 几何：

```lisp
layout-content-lines   ; 所有带位置的行（含块/表格/嵌套），按文档顺序、绝对 x/y
layout-line-index      ; 缝隙（+ affinity）→ 内容行
layout-stop-geometry   ; 停靠点 → (values x y ascent descent boundary-p)
                       ; 停靠点 = DOCUMENT-POSITION 或 (:prefix POSITION K)
                       ; 文字/前缀取文字盒度量（不含行内对象），对象停靠点取对象盒度量
layout-gap-at-pixel    ; 像素 → 缝隙或 (:prefix POSITION K)
layout-line-prefix-stops ; 行首生成前缀（节号/圆点）的字符停靠位
layout-line-at-y       ; 页级行索引定位（滚动用）
layout-boxes-in        ; 页级行索引范围，只取视口
layout-line-edge-path-at        ; 视觉行首/尾 → (values path offset)；块内也按这一折
layout-line-next-row-start-path ; 下一折行首 → (values path offset)；块内不跨块
layout-fold-block-gap           ; 块前缝隙 → 块内第一叶；同一显示行/显式换行/文档起点才折
layout-path-text-box-at ; 路径 + 偏移 → 文本盒/行
layout-innermost-block-at-path ; 路径 → 最内层块盒
layout-selection-rects ; 选区矩形（支持 :y-min/:y-max）
```

`layout-line-edge-at` / `layout-line-next-row-start` 是根级便捷入口。查询不得调用
度量接口；`paint-box` 也不得度量，只使用盒上已有几何。

## 5. 增量

- 段落缓存键：`(宽度, style-context, 节点列表)`；段落**记录**放置键是
  `line-box-paragraph-placement-key`（行自身 x + 每个 box 的 x 快照），GUI 记录复用键
  是 `(内容键 放置键)`。组对齐、缩进、悬挂缩进、公式编号改 box-x 而不改节点列表，
  所以内容键不变、放置键变时必须重录。
- 未改段落复用行/段；克隆行时盒对象复制（`%CLONE-LINE` 用 `COPY-BOX`），旧版面
  不会被重排改写。
- 内容行索引：`layout-content-lines` 从文档顺序收集带位置的行，按
  `layout + %LAZY-TICK` 缓存；`layout-line-index` 在其上二分。包装行（只有块盒、没有
  位置）不进索引。
- 页级行索引：`layout-page-line-index` 首次查询时从 `layout-lines` 建索引并缓存；
  `layout-line-at-y` / `layout-boxes-in` 走它。整份索引是 O(行数)，不是 Fenwick。
- 路径索引：`layout-path-box-index` / `layout-block-box-index` 按 layout 缓存失效；
  查不到退回全树扫描。光标几何不再查它。
- 选区剪枝：`layout-selection-rects` 的 `:y-min/:y-max` 走 `map-box-tree-in-y`。
- 惰性盒：文本超过 `*LAZY-BOXES-THRESHOLD*`（1.5Mi 字符）时段落只留行几何，盒从
  存储行剥掉，查询/绘制调用 `ensure-line-boxes` 按段落重建，
  `*LAZY-BOXES-CACHE-CAPACITY*`（默认 128）LRU 逐出。单段 40MiB 中文在 1GB 堆下由
  CJK 单段守卫转只读。基准：`dev/bench/eikon-large-cjk.lisp` 与
  `eikon-large-cjk-lifecycle.lisp`（手工基准，不随 `make test`/`test-fast` 跑）。
- 段落内普通文字键入：`SIMPLE-DOCUMENT` 把无属性纯文本 run 内插入原地合并成一个
  run（带属性/行内对象仍拆），后续段落的 base 不再平移。基准
  `make large-edit-latency`。
- `layout-invalidate` 清段落缓存；节点变化靠 revision / edit-epoch 触发新 layout。

## 6. math 互操作

`code/math/` 的 `formula` 已实现 `inline-object-metrics` / `draw-inline-object`。GUI
的 `typeset-node` 把任意 `inline-object` 转成 `typeset-object-box`，公式与图片因此
参与行内基线；TeX 盒转 `hbox`/`vbox`/`rule` 的适配已落地（math 的
`inline-object-typeset-box` 回 hbox，核心有 `hbox-from-boxes`）。子式盒与断行见
[math-mode.md](math-mode.md) 附录 A。

## 7. 不变量

- 绘制不得重新排版或度量。
- 裁剪只影响绘制、不改变可见性判定：`whole-lines` 只跳过放不下的**纯文本**行；
  含块盒的行（表格/代码卡）按相交绘制，否则比视口高的表格会整块消失。
- 盒坐标只增不改；段落复用不修改旧 line-box 的 y（clone 后再定位）。
- 盒协议一旦导出就是 API；缓存键、内部槽不在公共面。

## 8. 扩展点

- 自定义行内对象：实现 `inline-object-metrics` / `draw-inline-object`，或特化
  `typeset-node`；自定义块：特化 `typeset-node` 返回 `vbox`/`hbox`。
- GUI 后端：实现 `measure-run`/`style-*` 和 `paint-box`，不要改引擎。

## 9. 分页与块盒

```lisp
(paginate layout page-height) ; -> page 列表
page  index start-line end-line y0 y1
layout-page-at-line pages line
layout-page-at-y pages y
```

按已排行高切页；行不拆，超高行独占一页；空文档返回一页空页。分页只是额外查询，不
改变编辑器滚动语义。

块节点默认排成 `block-box`（含 vbox；`block-kind`、`padding`、`indent`、
`spacing-before`、`spacing-after`、`background`、`columns`），子行仍是 `line-box`。
quote/code/list 已有默认缩进/间距；code 用 `background :code` 标记。只读渲染由
`paint-block-frame` 画代码卡/引用/表格；`block-box` 带 document 路径，表格排 cell
box。表格节点/单元格/光标见 [tables.md](tables.md)；这里只写排版：`columns` 由
`%table-columns` 按每列最宽单元格的自然宽填（含公式等行内对象），超宽时
`%typeset-table-block` 按可用宽压缩列盒、单元格折行；表头 `:TABLE-HEADER` 只在
显示层映射成粗体。块题注（`:caption`）按可用宽折行；表格外框只围网格、不围题注。
表格框按行画表头底色、交替行淡底纹和行间细分隔线，不画单元格网格线；表格块
在文档里与 display 公式/图片一样居中，网格在块内再按题注宽度水平居中。
尚无手动列宽调整/合并。

## 10. 文档编号与题注

- `document-numbering` 是一次文档遍历的派生结果：节号（`1`、`1.1`）与 display 公式号
  的原始数字，layout 只加 `"1 "`/`"(1)"` 装饰；TOC 与引用索引共用。编号不写进节点
  属性。已加载的 `:include` 块穿过继续遍历它的子页顶层（include 是结构不是普通块），
  普通块不递归，块内公式不消耗公式号。
- 公式号只认 `typeset-numbered-equation-p`（formula 的 `:display` 样式），与
  `typeset-display-object-p` 分开：figure 也独占一行，但不进公式表。
- `typeset-context` 带 `document`/`numbering`，供行内对象在排版期解析引用文字。
- `typeset-block-caption` 是块题注扩展点（默认 NIL）：返回字符串时核心在块上方画一行
  题注并计入块高（表/代码共用 `%block-caption-line`）。
- `typeset-block-prefix` 是块首行生成前缀扩展点（默认 NIL）：返回字符串时核心在断行前
  预留它的宽度，再把前缀作为非文档盒插到首行（eikon 的 figure caption 用它画
  `FIG. 1.`）。嵌套块排版时 `*typeset-parent-block*` 绑成父块，题注块借此从 figure
  块取派生图号。
- `typeset-block-paragraph-style` 是块内单段的样式扩展点（默认 NIL）：返回
  `(:align :center/:right :after 像素)` 时核心只对内容盒做对齐并计入段后距；figure
  块靠它让图片居中。块内段落不走文档级 `paragraph-style` 回调，这就是块内的补充口。
- `inline-object-typeset-box` 的可选 `:document`/`:numbering`/`:metrics` 键让引用、
  图、citation 在排版期拿到文档图与文字度量。
- `typeset-document-prepare` 是 layout 前的可选钩子：eikon 用它按索引重算
  bibliography/图目录等生成块，只在派生文本变化时替换节点。

## 11. 软换行

**document 里一个源码行就是一个节点**（不塞 soft-break 节点、不做 per-character
node）；「这一行在窗口里折成几行」由排版层算，view 只存宽度。软换行改动不碰
document 存储、位置与事务。

- document：每个源码行投影成一个 `line-break` 节点收尾；长行仍是一个 TEXT-RUN。
- 排版：`typeset-document` 按节点切段，段内按宽度断行（`:greedy` / `:optimal`），
  几何落在 `line-box`。
- 超宽词按字符拆成多个 `text-box` 时，切片保留原盒的 `START/END` 绝对字符区间；
  否则题注/窄列续行的文档位置会从 0 重新开始，鼠标、C-a 和编辑落点都会错。
- view：每窗 `*document-surface-line-break*`（默认 `:greedy`）与滚动/光标；
  `layout-line-break` 槽只是版面缓存指纹。视觉行映射（上下移动、行首行尾、C-k）
  在 surface 里按 layout 行算。
- 断点规则单点在 `%breakpoint-at`（`%break-opportunities` 是批量版）：显式
  `line-break`（硬换行，必断，不产生软断点记录）→ 空格/制表符之后（西文，空格留前
  一行行尾）→ CJK 之间按禁则（收尾标点不起行、起始标点不收行，无条件生效）→
  连字符后（默认 NIL，留接口）。贪心不预计算断点表，溢出时按需 O(1) 查询。**不做**
  词内断行、UAX \#14 全表、双向文本重排。
- view 只存 width、滚动、光标（document position）；需要视觉行时问 layout
  （`layout-line-index` 缝隙 → 内容行 / `layout-line-edge-at` 视觉行边界）；不存断点表。layout 缓存
  按 `(revision, edit-epoch, width, metrics, style, line-break, justify, cjk)` 失效。
- 开关：`eikonal.typesetting:*soft-wrap-p*`（T；NIL = 每源码行只排一个视觉行，超宽
  裁切）、`*document-surface-line-break*`（`:greedy` / `:optimal`）。回退顺序：
  `*soft-wrap-p* nil` → `C-x C-v` line view；两者都在，不用改 document。
- 视觉行命令：`LAYOUT-LINE-EDGE-PATH-AT` 回答当前位置所在视觉行的行首/行尾
  path+offset（块内也按这一折）；`C-a`/`C-e` 先问它，行首还把
  `DOCUMENT-SURFACE-CARET-AFFINITY` 记成 `:NEXT`（CJK 断行两侧共用一个位置时画在
  这一折行首）。`C-k` 杀到这一折行尾：行尾时删软换行空白接上下一折，CJK 无空白可删
  则什么都不做，最后一折才回源码行语义。位置语义不变（仍一行一个节点，撤销/注解/
  选区拿原位置）。块内段落同样折行；`LAYOUT-PATH-CARET` 与 `LAYOUT-CARET` 都报
  `BOUNDARY-P`、接受 `:PREFER-NEXT-LINE`。光标在 `line-break` 节点上仍走源码行
  语义。
- 验收：`asdf:test-system "eikonal.typesetting"`、`:none` 与 `*soft-wrap-p* nil`
  两条回退、关掉软换行后视觉行数与 line view 逐行一致、性能回归 ≤ 10%
  （手工基准，见 `dev/bench/`）；不改 `document-*` 协议、不改位置语义、不动
  `code/document/`。不做 per-character node / CRDT / 存储层改动；不把软断点写进撤销
  历史或注解范围。
