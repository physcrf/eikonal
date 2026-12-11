# typesetting：文本排版内核

> 状态：current；最后核对：2026-12-06（path-aware 行首/尾查询与块内移动后的复核；
> 空行、列表 marker、水平线、块横向缩进、引用合并、宽表压缩、CJK 避头点与代码抬头已落地）。
> 系统：`eikonal.typesetting`；盒协议从 v6 起，v13 补了 surface/typeset 协议原语。
> 设计来源：[迁移期规划（归档）](archive/2026-10-document-migration.md) §3；实现：
> [`code/typesetting/`](../code/typesetting/)。

内核只认识 `eikonal.document` 的节点协议，不依赖 CLIM 或 buffer。GUI 通过
`clim-metrics` 提供度量，通过 `paint-box` 提供绘制。

## 1. 数据结构

（下面只列主要槽；完整定义见 `code/typesetting/box.lisp`。）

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
- 盒携带节点区间，命中/绘制不再回头问 document。

## 2. metrics 契约

```lisp
(measure-run metrics style string)
;; -> width ascent descent advances
(style-ascent metrics style)
(style-descent metrics style)
(style-height metrics style)
```

`advances` 是每个字符的步进；NIL 表示后端不提供，引擎退化为逐字符测量。
GUI 的 `clim-metrics` 按 `(text-style, char)` 缓存字符宽，按 stream 复用 metrics
实例。引擎不实现 CLIM 后端。

## 3. 引擎

- \`typeset-document document metrics &key width style-context line-break justify
  cjk-spacing paragraph-style`：返回 `layout\`；缓存键含 document/revision/
  edit-epoch/宽度/metrics/style-context、断行策略与注解指纹（edit-epoch 让事务内的
  编辑也能立刻触发新 layout，见 `document-edit-epoch`）。段落缓存按「段内容 + 段首
  下标 + 宽度/样式」分键，未受影响的段会继续命中；没有收下却忽略的 `from-node`
  参数（D8）。
- `typeset-paragraph nodes metrics width`：返回 `line-box` 列表。
- `typeset-node node context`：行内对象/自定义块的扩展点；不要在里面递归回
  `typeset-document` / `typeset-paragraph`（会形成第二条排版真值）。
- `layout-invalidate` / `layout-cache-clear`。

文本按词/CJK 断行；CJK 遵守避头/避尾禁则（收尾标点不起行、起始标点不收行，
`%breakpoint-at`）。行内对象原子；块默认 vbox；行高取该行盒 ascent/descent 最大值。
源码文档的空行占一行（聊天摊平投影按 `:MESSAGE` 保持消息间距，不画额外空行）。
块缩进是横向的：引用/代码文字从强调条或卡片内缘起排；列表项有 marker 前缀
（`• `/`1. `/`☑ `/`☐ `，嵌套把源码 `:INDENT` 列数按空格宽换算成像素）；
`:RULE` 有可用宽度并画 1px 线。连续 `>` 行在 Markdown codec 里合并成一个
`:QUOTE` 块（块内 `LINE-BREAK`），不再每行各吃一套段距。
代码块例外：style context 可给 `:line-height`（`DOCUMENT-SURFACE-STYLE-CONTEXT` 对
`:code-block` 按字体的 0.78 算），因为等宽字体的 ascent 常把整行撑满，同字号下比
正文松一截（2026-11-11 修）。

## 3b. 垂直节奏（行距与块间距）

排版只做「行高 + 段前/段后留白」，比例按 LaTeX article 10pt 与 TeXmacs 的默认值
（2026-11-26 起；以前每块都紧贴上一块，正文/公式/标题挤成一片）：

| 项 | 值 | 出处 |
| --- | --- | --- |
| 段内行距 | 0.32 × 行高（`*LINE-LEADING-RATIO*`） | 2026-11-29 从 0.2 提高到 0.32（1.32× 基线）；TeXmacs `par-line-sep = 0.2fn`，LaTeX article 10pt 为 1.2× |
| 正文段间距 | 0.5 × 字号（`+DOCUMENT-PARAGRAPH-GAP-RATIO+`） | LaTeX 无段间距（用 `\parindent` 首行缩进），本编辑器不缩进 |
| display 公式上下 | 1.0 × 字号（`+DOCUMENT-DISPLAY-SKIP-RATIO+`） | `\abovedisplayskip = \belowdisplayskip = 10pt @ 10pt` |
| 标题 | 见 `+DOCUMENT-HEADING-SPACE-RATIOS+` | `\section` 3.5ex/2.3ex、`\subsection` 3.25ex/1.5ex、`\subsubsection` 2.5ex/1ex |

规矩：

- 行距按**行高**的比例算，段前/段后按**字号**的比例算（LaTeX 的 ex/em 以字号为
  基准）；整段取首行的高度，行内公式把某行撑高不会改这一段的行距。
- 段前与上一段的段后**合并取大者**（`\addvspace` / CSS margin 塌缩），不叠加，
  所以 display 公式上下的空气就是一个字号。
- 代码块自己给 `:line-height`，这种行不再加行距（那条行高是给等宽字 ascent 太大
  的调校）。
- 两行之间的行距在命中测试里算**下面**那一行（`layout-line-at-y`），点在行间不会
  没反应；最后一行下方的空白仍返回 NIL。
- 量不出字号（headless、没有绑定 `*DOCUMENT-SURFACE-STYLE-STREAM*`）时只做居中，
  不编造间距。

## 4. 查询

CM3（2026-12-10）之后，光标、命中、滚动和选区共用**内容行索引**与 stop 几何；
旧 `layout-caret` / `layout-path-caret` / `layout-position-at` / `layout-path-at`
已删除。

```lisp
layout-content-lines   ; 所有带位置的行（含块/表格/嵌套），按文档顺序、绝对 x/y
layout-line-index      ; 缝隙（+ affinity）→ 内容行
layout-stop-geometry   ; 停靠点 → (values x y ascent descent boundary-p)
                       ; 停靠点 = DOCUMENT-POSITION 或 (:prefix POSITION K)
layout-gap-at-pixel    ; 像素 → 缝隙或 (:prefix POSITION K)
layout-line-prefix-stops ; 行首生成前缀（节号/圆点）的字符停靠位
layout-line-at-y       ; 页级行索引定位（滚动用）
layout-boxes-in        ; 页级行索引范围，只取视口
layout-line-edge-path-at        ; 视觉行首/尾 → (values path offset)；块内也按这一折
layout-line-next-row-start-path ; 下一折行首 → (values path offset)；块内不跨块
layout-path-text-box-at ; 路径 + 偏移 → 文本盒/行（CR1.3）
layout-innermost-block-at-path ; 路径 → 最内层块盒（CR1.3）
layout-selection-rects ; 选区矩形（支持 :y-min/:y-max，CR1.4）
layout-line-range-for-node ; 节点占的页级行区间（测试/诊断）
```

`layout-line-edge-at` / `layout-line-next-row-start` 是同一语义的根级便捷入口。
查询不得调用度量接口；`paint-box` 也不得度量，只使用盒上已有几何。

## 5. 增量

- 段落缓存键：`(宽度, style-context, 节点列表)`；
- 段落**记录**放置键（RK1）：`line-box-paragraph-placement-key` 给「行自身 x + 每个
  box 的 x」快照；GUI 的记录复用键是 `(内容键 放置键)`。组对齐（右/居中）、缩进、
  悬挂缩进、公式编号都会改 box-x 而不改节点列表，所以内容键不变、放置键变时必须
  重录。不要用「第一个盒子的 x」当代理，也不要再让缓存只看内容键。
- 未改段落复用**行/段**；但盒对象在克隆行时复制（`%CLONE-LINE` 用 `COPY-BOX`，不再把
  同一批盒挂到新行），所以旧版面不会被重排改写——这也是 `INLINE-OBJECT-EDIT-
  INVALIDATES-ONLY-ITS-PARAGRAPH` 里旧的 `EQ` 断言不再成立的原因（见 §5 缓存键）；
- 内容行索引（CM3 T2）：`layout-content-lines` 从文档顺序收集带位置的行，按
  `layout + %LAZY-TICK` 缓存；`layout-line-index` 在它上面二分。包装行（只有块盒、
  没有位置）不进索引。
- 页级行索引（EL1 P1）：`layout-page-line-index` 在第一次查询时从 `layout-lines`
  建 ys/heights 向量并缓存在 layout 上；`layout-line-at-y` / `layout-boxes-in` 已走它。
  仍是整份 layout 的索引（O(行数)），不是 Fenwick。
- 路径索引（CR1.3）：`layout-path-box-index` / `layout-block-box-index` 按 layout
  缓存失效；`layout-path-text-box-at` / `layout-innermost-block-at-path` 先查索引，
  查不到再退回全树扫描。光标几何不再查它（走内容行索引）。
- 选区剪枝（CR1.4）：`layout-selection-rects` 的 `:y-min/:y-max` 走
  `map-box-tree-in-y`，按「块顶 + 行内 y」跳过不相交的块/行。
- 惰性盒（EL1 P1）：文本超过 `*LAZY-BOXES-THRESHOLD*`（1.5Mi 字符）时，段落先排版、
  克隆（缩进/两端对齐/公式编号）后只留行几何，盒从存储行上剥掉；查询/绘制调用
  `ensure-line-boxes` 按段落重建，`*LAZY-BOXES-CACHE-CAPACITY*`（默认 128）按最久
  未用逐出盒。20k 段 / 20MiB / 20 万视觉行：排版 1.9s、RSS +74MB、首屏盒 3ms。
  40MiB 中文多段页（1,400 段 × 10k 字，280k 视觉行）：载入 0.46–0.51s、首排
  5.21–5.34s、RSS 约 282–291MB；单段 40MiB 中文在 1GB 堆下会耗尽，由 CJK 单段守卫
  转只读。保存 69–70ms、重开 403–425ms、autosave 快照 42MB（62–76ms）；惰性盒
  ensure p95 23–31ms，首次造盒 max 0.28s。
  复现：`sbcl --dynamic-space-size 1024 --non-interactive --load
  dev/bench/eikon-large-cjk.lisp`（打印 `@@@ EIKON-LARGE-CJK`）与
  `dev/bench/eikon-large-cjk-lifecycle.lisp`（保存/autosave/滚动，打印
  `@@@ EIKON-LARGE-CJK-LIFECYCLE`）；都不进 quick/full。
  恢复时用 metrics 协议的 `WITH-METRICS-ENVIRONMENT` 重新绑定 CLIM 样式流；小文档
  与更小的页面走原来的整份排版路径。
- 段落内普通文字键入（O1，2026-12-04）：`SIMPLE-DOCUMENT` 把无属性纯文字的
  run 内插入**原地合并**成一个 run（带属性/行内对象仍拆），顶层节点数不增，后续
  段落的 base 不再平移；40MiB flat 页第 0/中/末段重排 p50 99/114/109ms（修前
  5.04/2.54s），末尾 78ms，p95 175–242ms 是整页 28 万行盒克隆 + GC 尖峰。顶层
  结构插入（新增节点）仍走绝对 base，实测 2.95s。复现：`make large-edit-latency`
  （打印 `@@@ EIKON-LARGE-EDIT`，不进 make test）。
- `layout-invalidate` 清段落缓存；节点变化靠 revision / edit-epoch 触发新 layout。

## 6. math 互操作

`../eikonal.math` 的 `formula` 已实现 `inline-object-metrics` / `draw-inline-object`。
GUI 的 `typeset-node` 方法把任意 `inline-object` 转成 `typeset-object-box`，公式与图片
因此参与行内基线；`inline-object-metrics` 保持原接口。TeX 盒直接转成
`hbox`/`vbox`/`rule` 的细粒度适配已经落地（math 的 `inline-object-typeset-box` 直接
回 hbox，核心有 `hbox-from-boxes`；`vbox-from-boxes` 已于 2026-11-29 删除），子式盒与断行见
[formula-nodes.md](formula-nodes.md) §3.9–3.11。

## 7. 不变量

- 绘制不得重新排版或度量；
- 裁剪只影响绘制、不改变可见性判定：`whole-lines` 只跳过放不下的**纯文本**行；
  含块盒的行（表格/代码卡）按相交绘制，否则比视口高的表格会整块消失；
- 盒坐标只增不改；段落复用不修改旧 line-box 的 y（clone 后再定位）；
- 盒协议一旦导出就是 API；缓存键、内部槽不在公共面。

## 8. 扩展点

- 自定义行内对象：实现 `inline-object-metrics` / `draw-inline-object`，或特化
  `typeset-node`；
- 自定义块：特化 `typeset-node` 返回 `vbox`/`hbox`；
- GUI 后端：实现 `measure-run`/`style-*` 和 `paint-box`，不要改引擎。

## 9. 分页（T9b）

```lisp
(paginate layout page-height) ; -> page 列表
page  index start-line end-line y0 y1
layout-page-at-line pages line
layout-page-at-y pages y
```

按已排行高切页；行不拆，超高行独占一页；空文档返回一页空页。分页只是额外查询，
不改变编辑器滚动语义。

## 10. 块盒（T9b）

```lisp
block-box   ; include vbox
  block-kind ; :quote / :code / :table / ...
  padding indent spacing-before spacing-after background columns
```

quote/code/list 已有默认缩进/间距；code 用 `background :code` 标记，实际绘制由调用方决定。
表格的节点模型/单元格规则/光标导航见 [tables.md](tables.md)；这里只写排版。
table 的 `columns` 由 `%table-column-widths` 按每列最宽内容填（`engine.lisp`）；
超宽时 `%typeset-table-block` 按可用宽压缩列盒，单元格在窄列里折行（块宽不超过
可用宽）。表头单元格的 `:TABLE-HEADER` 只在显示层映射成粗体，不写进节点属性。
尚无手动的列宽调整/合并。

块节点默认排成 `block-box`，子行仍是 `line-box`。只读渲染由 `paint-block-frame` 画
代码卡/引用/表格；[UD1](archive/2026-11-UD1-unified-document.md) Stage 1/3 已落地：`block-box` 带
document 路径，表格排 cell box，框/单元格可命中；可编辑块走 document surface。

## 16. 文档编号与题注（XR1，2026-11-27）

- `document-numbering` 是一次文档遍历的派生结果：节号（`1`、`1.1`）与 display
  公式号（`1`）的原始数字，layout 只加 `"1 "`/`"(1)"` 装饰；TOC 与引用索引共用
  同一份结果。编号不写进节点属性。已加载的 `:include` 块**穿过**继续遍历它的
  子页顶层（include 是结构不是普通块），所以多章书的章号连续；普通块仍不递归，
  块内公式不消耗公式号。
- 公式号只认 `typeset-numbered-equation-p`（formula 的 `:display` 样式），
  与 `typeset-display-object-p` 分开：figure 也独占一行，但不进公式表。
- `typeset-context` 带 `document`/`numbering`，供行内对象在排版期解析引用文字。
- `typeset-block-caption` 是块的题注扩展点：默认 NIL；返回字符串时核心在块上方
  画一行题注并计入块高（表/代码共用 `%block-caption-line`）。
- `inline-object-typeset-box` 的可选 `:document`/`:numbering`/`:metrics` 键让引用、
  图、citation 在排版期拿到文档图与文字度量；不关心这些键的对象忽略它们。
- `typeset-document-prepare` 是 layout 前的可选钩子：eikon 用它按索引重算
  bibliography/图目录等生成块，且只在派生文本变化时替换节点，避免无谓 revision。
