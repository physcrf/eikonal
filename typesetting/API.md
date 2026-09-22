# typesetting — TeX-faithful 数学排版引擎

`typesetting` 是一个 Common Lisp 数学排版引擎，直接按 `tex.web`（Knuth 的 TeX
源码）的数据结构与过程移植，最终输出 SVG。单位与 TeX 一致：所有几何量与字体
度量都是 sp 定点整数（1pt = 65536 sp）。

设计原则：排版核心（节点模型、盒打包、数学过程）逐过程对照 tex.web；不再沿用
任何 TeXmacs 概念（无 box_rep / x0..x4 墨迹框、无 concater、无 top/mid/bot 定界符
拼接）。渲染器只负责把 TeX 盒输出成 SVG。

## 流水线

```
math-tree（声明式）
   -> math-tree-to-mlist                      〔src/math-tree.lisp〕
mlist（noad / 节点链）
   -> mlist-to-hlist（照 tex.web §726 的两遍）  〔src/mlist.lisp〕
hlist 盒（width / height / depth / shift + glue 设定）
   -> render-to-svg                            〔src/render.lisp〕
SVG 字符串
```

两条等价入口：

- 函数式（tree）：`(typeset-math-tree tree env)`
- 命令式（builder）：`(with-math-builder (b) ...)` 后 `(typeset-math mlist env)`

## 模块 / tex.web 对照

| 本引擎模块 | tex.web 对应 | 说明 |
|-----------|-------------|------|
| `scaled.lisp` | scaled arithmetic | 1pt = 65536 sp 定点运算 |
| `params.lisp` | fontdimen 参数键 | 具名替代位置数组 |
| `node.lisp` | §133-§165, §681-§706 | node / glue_spec / noad / math field / delimiter |
| `pack.lisp` | §649 hpack, §668 vpackage, rebox, char_box, overbar, fraction_rule | 盒打包 + glue 设定 |
| `delim.lisp` | var_delimiter L13905 + stack_into_box + height_plus_depth | 可伸缩定界符 |
| `mlist.lisp` | §726 mlist_to_hlist, clean_box, fetch, make_over/under/vcenter/radical/math_accent/fraction/op/ord/scripts/left_right | 数学排版核心 |
| `math-spacing.lisp` | 8x8 math_spacing 表 L15064 | 原子间 mu 间距 |
| `render.lisp` | — | TeX 盒 -> SVG / 调试文本 |
| `math-tree.lisp` | scan 后的 mlist 构造 | 声明式前端 |
| `math-mode.lisp` | — | math-builder 累加器 |
| `env.lisp` | — | 函数式排版环境（样式 + 字体向量） |
| `math-font.lisp` / `mock-font.lisp` | TFM char_info + font_info | 真实 Computer Modern 度量 |

## 数据模型（照 tex.web）

- node（`mem` 的一个 word）：type / subtype / link / width / height / depth /
  shift / list / glue / glue-sign / glue-order / glue-set / font / character /
  penalty / nucleus / supscr / subscr / thickness / numerator / denominator /
  left-delimiter / right-delimiter / accent-chr / new-hlist。
- 列表是节点链：一个列表就是它的头节点，串联走 `n-link`（对应 TeX 的 link）。
  辅助函数：`nl` `nl-append` `nl-reverse` `last-node`。
- glue-spec：width / stretch / shrink / stretch-order / shrink-order。
- math field 类型：`:empty` `:math-char` `:sub-box` `:sub-mlist` `:math-text-char`。
- noad 类型：`:ord :op :bin :rel :open :close :punct :inner`，外加
  `:radical :fraction :under :over :accent :vcenter :left :right`。

noad 类型到间距类的下标（`noad-type-index`）与 TeX 的 ord_noad..inner_noad 顺序
一致；bin_noad 在非二元语境下按 tex.web 第一遍规则降级为 ord_noad。

## 坐标与渲染

- 盒坐标以 sp 表示，y 向上；SVG 以 pt 表示，y 向下。
- hlist 子节点基线对齐、水平累加宽度；vlist 自顶向下按 height/depth 堆叠。
- shift（TeX shift_amount）在 hlist 中是垂直偏移（正=下），在 vlist 中是水平偏移
  （正=右）。
- rule 的 running 维度（+null-flag+）在输出时取外层盒对应维度。
- cmex 字形按 `*lm-glyph-ink*` 做预览校正。

## 扩展（非 tex.web）

- `:matrix`（make-matrix-noad / make-matrix）用列宽 + 行堆叠实现网格；TeX 中对应
  \halign，此处为简化实现，代码已标注为扩展。
- `\sqrt[n]{x}`（make-radical-tree 的第二参数）把根指数挂成上标；plain TeX 的
  `\sqrt` 不接受可选参数，故无 TeX 对照几何。

## 测试

七套件（`asdf:test-system :eikonal.typesetting`）：

| 套件 | 内容 |
|------|------|
| invariants | hpack/vpack 不变式、节点/字段谓词、样式派生 |
| tex-correctness | 钉死 tex.web 点值：上/下标位移、分数位移、间距表、var_delimiter |
| snapshots | 37 条公式的精确 (width height depth)，逐条与真实 TeX 核对 |
| svg | SVG 良构 + 元素计数 |
| formulas | 复杂公式端到端：积分/连分数/定界符增长/样式派生/脚本降级 |
| greek | 希腊字母全表：大写（cmr 0-10 正体）/ 小写与变体（cmmi 11-39）/ 斜体大写，TeX 对照几何 + Unicode 映射；另有 10 条含希腊字母的公式（三角恒等式、判别式、黄金比、二项式求和、标准差、Γ 积分、波函数、Basel 问题） |
| bug-regressions | 命名回归（前导 bin -> ord、间距插入、italic correction、定界符） |

渲染示例：`sbcl --non-interactive --load examples/render-svgs.lisp`，产物在
`examples/output/`（含 index.html 预览）。
