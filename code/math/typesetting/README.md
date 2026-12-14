# eikonal.math.typesetting — TeX-faithful 数学排版引擎

> 2026-10-29：从 `eikonal/typesetting/` 并入 `eikonal.math`；包名改为
> `EIKONAL.MATH.TYPESETTING`，测试在 `../tests/typesetting/`。

`typesetting` 是一个用 Common Lisp 编写的数学排版引擎。它不以「模仿 TeX 的
外观」为目标，而是**逐过程对照 `tex.web`（Knuth 的 TeX 源码）** 移植其数据
结构与算法：节点模型（memory word）、盒打包（hpack / vpackage）、可伸缩定界
符（var_delimiter）、`mlist_to_hlist` 及其全部数学构造过程。排版结果是一棵
TeX 盒（hlist / vlist），最后交给渲染器输出 SVG。

所有几何量与字体度量都与 TeX 一致地使用 **sp 定点整数**（1pt = 65536 sp），
因此引擎内部的宽度、高度、深度、间距（mu）、位移都与真实 TeX 在数值上可比、
可核对。

> 本 README 是项目的整体概览。逐符号 API 以 `package.lisp` 的导出清单与
> docstring 为准；模块与 tex.web 的对照见下表。

## 设计原则

- **排版核心照 `tex.web` 移植。** 节点模型、盒打包、数学间距表、上下标定位、
  分数/根号/重音/算子的构造，全部按 Knuth 的过程与常量实现，而非重新发明。
- **不沿用 TeXmacs 概念。** 没有 `box_rep` / `x0..x4` 墨迹框、没有 concater、
  没有 top/mid/bot 定界符拼接。定界符增长走 TeX 的 next-larger 链与 extensible
  拼装。
- **渲染器只做翻译。** SVG 渲染只把 TeX 盒（width / height / depth / shift +
  glue 设定）画出来，不参与任何排版决策；`render.lisp` 里的 CM/LM 字形名/预览
  映射与光学缩放是绘制阶段的兼容补偿，不改盒。
- **零 CLIM 依赖。** 引擎模块只依赖 Common Lisp；它作为 `eikonal.math` 的一个
  `:module` 随外层系统编译，外层系统才依赖 `eikonal.api` / `eikonal.presentation`
  / `eikonal.clim`。测试子系统另外依赖 `fiveam` 与 `cl-quickcheck`。

## 快速开始

前提：SBCL + Quicklisp（项目放在 `local-projects/` 下）。加载系统并排版一个公式：

```lisp
(require :asdf)
(asdf:load-system :eikonal.math)

(in-package :eikonal.math.typesetting)

;; 声明式入口：把 math-tree 编译成 mlist 再排版成盒。
(let* ((env  (make-env :style display-style))
       (tree (make-superscript-tree
              (make-math-char-tree (make-mchar :family 1 :code 120))  ; 斜体 x
              (make-math-char-tree (make-mchar :family 0 :code 50)))) ; 2
       (box  (typeset-math-tree tree env)))
  (render-to-svg box))      ; => SVG 字符串
```

渲染与调试接口：

- `(render-to-svg box &key scale fonts)` → SVG 字符串
- `(render-to-string box &key fonts)` → 可读的盒树文本转储（测试/调试用）

## 两条等价入口

| 入口 | 风格 | 用法 |
|------|------|------|
| `typeset-math-tree` | 函数式（声明式树） | `(typeset-math-tree tree env)` |
| `with-math-builder` | 命令式（累加器） | `(with-math-builder (b :style ...) ...)` 后 `(typeset-math mlist env)` |

声明式入口用带标签的 S 表达式（`math-tree`）描述公式，编译成 TeX 的 mlist：

```lisp
(make-fraction-tree num den)          ; \frac
(make-radical-tree radicand &optional index)  ; \sqrt / \sqrt[n]
(make-superscript-tree base sup)
(make-subscript-tree base sub)
(make-delimited-tree left content right)      ; \left ... \right
(make-accent-tree accent base)        ; \hat \tilde ...
(make-over-tree base) (make-under-tree base)
(make-operator-tree op &optional limits)
(make-matrix-tree rows) (make-binomial-tree num den)
```

命令式入口（`math-builder`）把 noad 逐个压入累加器，适合拼接多原子公式
（积分、连分数、带上下限的算子等）：

```lisp
(with-math-builder (b :style display-style)
  (builder-add-char b 1 120)          ; x
  (builder-add-superscript b mlist))  ; 给上一个 noad 挂上标
```

## 流水线

```
math-tree（声明式 S 表达式）
   └─ math-tree-to-mlist                     〔math-tree.lisp〕
mlist（noad / 节点链，TeX 的 link 链）
   └─ mlist-to-hlist（照 tex.web §726 的两遍）〔mlist.lisp〕
hlist 盒（width / height / depth / shift + glue 设定）
   └─ render-to-svg                          〔render.lisp〕
SVG 字符串
```

## 模块结构（与 tex.web 对照）

| 模块 | tex.web 对应 | 说明 |
|------|-------------|------|
| `scaled.lisp` | scaled arithmetic | 1pt = 65536 sp 定点运算 |
| `params.lisp` | fontdimen 参数键 | 具名替代 TeX 的位置数组 |
| `math-style.lisp` | display/text/script/scriptscript | 数学样式派生（cramped 等） |
| `node.lisp` | §133-§165, §681-§706 | node / glue_spec / noad / math field / delimiter |
| `pack.lisp` | §649 hpack, §668 vpackage | 盒打包 + glue 设定（rebox、char_box、overbar、fraction_rule） |
| `delim.lisp` | var_delimiter L13905 | 可伸缩定界符（stack_into_box、height_plus_depth） |
| `math-spacing.lisp` | 8×8 math_spacing 表 L15064 | 原子间 mu 间距 |
| `mlist.lisp` | §726 mlist_to_hlist | 数学排版核心（clean_box / fetch / make_over / make_fraction / make_scripts / make_left_right …） |
| `math-font.lisp` | TFM char_info + font_info | 真实 Computer Modern 度量接口 |
| `mock-font.lisp` | store_scaled L11126 | 12 个字体的真实 TFM 数据（10/7/5pt × cmr/cmmi/cmsy/cmex） |
| `skew-kerns.lisp` | TFM lig/kern 表 | 生成的重音 skew kern（cmmi 到 skewchar） |
| `glyph-paths.lisp` | — | 生成的无 Unicode 轮廓（MATH 变体、可拼装部件） |
| `render.lisp` | — | TeX 盒 → SVG / 调试文本 |
| `math-tree.lisp` | scan 后的 mlist 构造 | 声明式前端 |
| `math-mode.lisp` | — | math-builder 累加器 |
| `env.lisp` | — | 函数式排版环境（样式 + 字体向量） |
| `package.lisp` | — | 单一 `:eikonal.math.typesetting` 包的导出清单 |

## 数据模型（照 tex.web）

- **node**（`mem` 的一个 word）：type / subtype / link / width / height / depth /
  shift / list / glue / glue-sign / glue-order / glue-set / font / character /
  penalty / nucleus / supscr / subscr / thickness / numerator / denominator /
  left-delimiter / right-delimiter / accent-chr / new-hlist。
- 列表是节点链：一个列表就是它的头节点，串联走 `n-link`（TeX 的 link）。辅助
  函数 `nl` `nl-append` `nl-reverse` `last-node`。
- **glue-spec**：width / stretch / shrink / stretch-order / shrink-order。
- **math field** 类型：`:empty` `:math-char` `:sub-box` `:sub-mlist` `:math-text-char`。
- **noad** 类型：`:ord :op :bin :rel :open :close :punct :inner`，外加
  `:radical :fraction :under :over :accent :vcenter :left :right`
  （顺序与 TeX 的 `ord_noad..inner_noad` 一致，直接用作间距表下标）。
- `mlist.lisp` 用 special 变量镜像 tex.web 的全局量 `cur_style` / `cur_size` /
  `cur_mu` / `cur_f` / `cur_c` / `cur_i`，使 `clean_box` 的递归读起来与原源码一致。

## 坐标与渲染

- 盒坐标以 sp 表示、**y 向上**；SVG 以 pt 表示、**y 向下**，转换比例 `1/65536`。
- hlist 子节点基线对齐、水平累加宽度；vlist 自顶向下按 height/depth 堆叠。
- shift（TeX 的 shift_amount）在 hlist 中是垂直偏移（正=下），在 vlist 中是
  水平偏移（正=右）。
- rule 的 running 维度（`+null-flag+`）在输出时取外层盒对应维度。
- 字形预览走「CM 编码 → 可见 Unicode」映射（`.lisp` 中的 `*cm*-glyph-unicode*`），
  没有 Unicode 编码的 MATH 变体（大算符、根号、增长定界符）改画轮廓路径。

## 字体与度量

- **度量**来自真实 Computer Modern TFM，按 tex.web 的 `store_scaled` 以各字体
  自己的 design size 精确换算为 sp。共 12 个字体 = 3 尺寸（10/7/5pt）× 4 族
  （cmr / cmmi / cmsy / cmex）。plain TeX 的映射：`\scriptfont0=cmr7`、
  `\scriptscriptfont0=cmr5`，`fam3`（cmex）恒用 10pt。
- 各字体的 fontdimen 也逐字体真实——script/scriptscript 尺寸的 `sup1`/`sub2`/
  `axis` 等不是 10pt 值的等比缩放，而是 cmr7/5、cmmi7/5 等的自有值。
- **渲染**使用自携的 Latin Modern 字体（`tools/fonts/`），配合项目内
  `tools/fonts.conf` 强制 fontconfig 解析，使 SVG→PDF/PNG 的结果不依赖系统
  已装字体，并正确取到 7pt/5pt 的光学尺寸。

## 扩展（非 tex.web）

- `:matrix`（`make-matrix-noad` / `make-matrix`）：用列宽 + 行堆叠实现网格。
  TeX 中对应 `\halign`，此处为简化实现。
- `\sqrt[n]{x}`（`make-radical-tree` 的可选第二参数）：把根指数挂成上标。plain
  TeX 的 `\sqrt` 不接受可选参数，故无 TeX 对照几何。

## 示例画廊

```sh
sbcl --non-interactive --load examples/render-svgs.lisp
```

把代表性公式（字符、上下标、多层上下标、分数、连分数、根号、重音、上/下划线、
定界符增长、矩阵、二项式、积分、算子上下限、希腊字母全表等）渲染到
`examples/output/*.svg`，并生成 `examples/output/index.html` 画廊页。

## 测试

```sh
sbcl --non-interactive --eval '(asdf:test-system :eikonal.math)'
```

七套件全部通过：

| 套件 | 内容 |
|------|------|
| `invariants` | hpack/vpack 不变式、节点/字段谓词、样式派生 |
| `tex-correctness` | 钉死 tex.web 的点值：上/下标位移、分数位移、间距表、var_delimiter |
| `snapshots` | **37 条公式**的精确 (width height depth)，逐条与真实 TeX 核对 |
| `svg` | SVG 良构 + 元素计数回归 |
| `formulas` | 复杂公式端到端：积分/连分数/定界符增长/样式派生/脚本降级 |
| `greek` | 希腊字母全表（大写 cmr 正体 / 小写与变体 cmmi 斜体）与含希腊字母的公式 |
| `bug-regressions` | 命名回归（前导 bin→ord、间距插入、italic correction、定界符、脚本尺寸不外泄） |

## 工具

| 工具 | 作用 |
|------|------|
| `tools/render-pdf.sh [SVG_DIR] [PDF_DIR]` | 用 `rsvg-convert` 把示例 SVG 转 PDF（走项目 fontconfig） |
| `tools/render-png.sh [SVG_DIR] [PNG_DIR] [WIDTH]` | 把示例 SVG 栅格化为 PNG（同样走项目 fontconfig） |
| `tools/compare-with-tex.py` | 用真实 plain TeX（pdftex）+ rsvg + pdftoppm 光栅化同一公式，裁到墨迹框后报告尺寸比与 IoU |
| `tools/gen-glyph-paths.py` | 从 `latinmodern-math.otf` 提取无 Unicode 的 MATH 变体轮廓，生成 `glyph-paths.lisp` |
| `tools/gen-skew-kerns.py` | 从 cmmi 的 TFM lig/kern 表提取 skew kern，生成 `skew-kerns.lisp` |
| `tools/fonts.conf` + `tools/fonts/` | 项目本地 fontconfig 与自携 Latin Modern（含 `latinmodern-math.otf` 及 7pt/5pt LM Roman） |

`compare-with-tex.py` 需要 `pdftex`、`rsvg-convert`、`pdftoppm`（poppler）与
Pillow。两个 `gen-*.py` 需要 fontTools（及 tftopl）。

## 目录结构

```
.               引擎源码（见上方模块表）
../tests/typesetting/  七套测试与共享 fixtures
tools/          渲染、对照与代码生成脚本；自携字体
examples/       render-svgs.lisp + 生成的 output/ 画廊
../eikonal.math.asd 系统与测试子系统的 ASDF 定义
tex.web         参考材料（Knuth TeX 源码，未纳入版本控制）
```

## 环境与依赖

- 运行引擎：SBCL（开发于 2.6.0）+ Quicklisp，无第三方运行时依赖。
- 运行测试：`fiveam`、`cl-quickcheck`。
- 可选工具：`pdftex`、`rsvg-convert`、`pdftoppm`、Pillow、fontTools。

## 状态

数学排版核心（样式、盒打包、定界符、间距、上下标/分数/根号/重音/算子、
`\left...\right`、矩阵、二项式）已实现；37 条快照与真实 TeX 逐值对齐，示例可导出
SVG 并进一步转 PDF/PNG。测试项数以 `asdf:test-system :eikonal.math` 的输出为准。
文本模式排版、断行与页面构建不在当前范围内。

## 许可

`typesetting/` 代码是 MIT（见 [LICENSE](LICENSE) 与 [../NOTICE](../NOTICE)）；
外层 `eikonal.math` 包是 BSD（见 [../LICENSE](../LICENSE) 与
[../eikonal.math.asd](../eikonal.math.asd)）。
