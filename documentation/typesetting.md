# typesetting：文本排版内核

> 状态：design；最后核对：2026-10-31。
> 系统：`eikonal.typesetting`；公共 API 版本：6（T9a）。
> 设计来源：[迁移期规划（归档）](archive/2026-10-document-migration.md) §3；实现：
> [`code/typesetting/`](../code/typesetting/)。

内核只认识 `eikonal.document` 的节点协议，不依赖 CLIM、buffer、analyzer。GUI 通过
`clim-metrics` 提供度量，通过 `paint-box` 提供绘制。

## 1. 数据结构

```lisp
box        width height depth
text-box   string style ink offsets node-index start end
hbox       children
vbox       children
glue       width stretch shrink
kern       width
rule       width height depth
line-box   boxes ascent descent y node-first node-last
layout     lines flows index width height version paragraph-cache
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

- `typeset-document document metrics &key width style-context`：返回 `layout`；
  同 document/revision/宽度/metrics/style-context 命中缓存。
- `typeset-paragraph nodes metrics width`：返回 `line-box` 列表。
- `typeset-node node context`：行内对象/自定义块的扩展点；不要在里面递归回
  `layout-document`（会形成第二条排版真值）。
- `layout-invalidate` / `layout-cache-clear`。

文本按词/CJK 断行；行内对象原子；块默认 vbox；行高取该行盒 ascent/descent 最大值。

## 4. 查询

```lisp
layout-line-at-y       ; 二分
layout-boxes-in        ; 二分到第一行，只取视口
layout-caret           ; (values x y ascent descent)
layout-position-at     ; (values node-index offset)
layout-selection-rects ; 选区矩形
```

查询不得调用度量接口；`paint-box` 也不得度量，只使用盒上已有几何。

## 5. 增量

- 段落缓存键：`(宽度, style-context, 节点列表)`；
- 未改段落复用盒对象；
- 行索引目前每次 layout 重建前缀和（O(行数)），不是 Fenwick；
- `layout-invalidate` 清段落缓存；节点变化靠 document revision 触发新 layout。

## 6. math 互操作

`../eikonal.math` 的 `formula` 已实现 `inline-object-metrics` / `draw-inline-object`。
GUI 的 `typeset-node` 方法把任意 `inline-object` 转成 `typeset-object-box`，公式与图片
因此参与行内基线；`inline-object-metrics` 保持原接口。把 TeX 盒直接转成
`hbox`/`vbox`/`rule` 的细粒度适配留给 T9b（分页/块盒）。

## 7. 不变量

- 绘制不得重新排版或度量；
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
table 的 `columns` 目前为空向量，列宽策略留给后续。

块节点默认排成 `block-box`，子行仍是 `line-box`。目前只读渲染，表格/引用/代码的
具体间距和边线由后续任务特化；不接结构编辑。
