# MF1 数学公式字符的分类缩放规则（对照 main_v1.pdf）

> 状态：`in-progress`（2026-12-18；作者决策：CM 保持默认，MnSymbol 作为可选模式；
> 范围扩展到 main_v1.tex 实际使用的全部 MnSymbol 字形（尺寸比例、字形形状与
> advance 都做）；§2.2 的 special 绑定根因已修，比例/字形尚未实现）。
> 来源：作者 2026-12-17 对照 `main_v1.pdf` 与 TeX 源，指出 LaTeX 数学环境里
> 字母、减号、加号、数字的缩放规则不同，要求逐项核对 PDF。本页只记录核实结果
> 与拟改法；实现与验收留给后续切片。
>
> **2026-12-18 作者决策**：MF1 不改变 CM 默认字体；把 main_v1.pdf 的 MnSymbol 字形
> 复刻为**可选模式**。范围从 `+ − ± ∓` 的光学比例扩展到 main_v1.tex 实际使用的
> 全部 MnSymbol 字形（`+ − ± ∓`、`=`、关系符、括号等），光学尺寸比例、字形形状与
> advance 都在范围内。实现前先清点 main_v1.tex 的 MnSymbol 使用与可用字体
> （MnSymbol10/7/5）。
> 范围：eikonal 公式的字符字号与 script/scriptscript 缩放；不改公式结构、
> 符号映射、数学间距与换行。涉及 `code/math/formula-draw.lisp`（CLIM 绘制）、
> `code/math/typesetting/render.lisp`（SVG）、`code/math/metrics.lisp`、
> `code/math/formula.lisp` 与 `dev/probes/check-math-x-height.lisp`。
> 外部参考：`/home/crf/Projects/gtempo/paper13/draft/main_v1.tex`（revtex4-2 +
> `\usepackage{MnSymbol}`）与同目录的 `main_v1.pdf`。

## 0. 一句话

main_v1.pdf 里数学字母和数字随名义字号线性缩放（1 → 0.7 → 0.5），但 + − ± ∓
来自 MnSymbol 的 10/7/5pt 光学设计，相对文本是 0.764/0.618，且文本样式下只有
数字高度的 481/666。eikonal 当前既不产生这个基准比例，也不产生光学缩放；另外
`*operator-glyph-size-factor*` 的流公式绑定因加载顺序没有生效。

## 1. main_v1.pdf 的实测规则

导言：`\documentclass[aps,prb,twocolumn,amsmath,amssymb,nofootinbib,...]{revtex4-2}`，
`\usepackage{MnSymbol}`。PDF 内嵌字体（`pdffonts`）：

- 数字：CMR10 / CMR7 / CMR5（正文 9.96pt，script 6.97，scriptscript 4.98）
- 字母：CMMI10 / CMMI7 / CMMI5
- +、−、±、∓、=、括号等：MnSymbol10 / MnSymbol7 / MnSymbol5

三档的名义字号都是 10/7/5pt（缩放 1 / 0.7 / 0.5），但各类字形的 em 相对墨高不同：

| 字符类 | 字体 | text | script | scriptscript | 相对 text 的绝对高度 |
| --- | --- | --- | --- | --- | --- |
| 字母 | CMMI10/7/5 | x 高约 451–453/1000 em | 同左 | 同左 | 0.700 / 0.500（线性） |
| 数字 | CMR10/7/5 | 666/1000 em（`1`） | 664/1000 em | 666/1000 em | ≈0.700 / 0.500（线性） |
| + − ± ∓ | MnSymbol10/7/5 | 481/1000 em | 525/1000 em | 595/1000 em | **0.764 / 0.618（光学设计，非线性）** |

关键比值（MnSymbol `+` 墨高 / CMR 数字墨高）：

- text：481/666 = 0.7222
- script：525/664 = 0.7907
- scriptscript：595/666 = 0.8934

所以 **+ − ± ∓ 在所有样式里都比数字矮，且相对数字的比例随字号变小而增大**；
字母/数字则随名义字号严格线性缩放。

`main_v1.pdf` 与同导言对照 PDF（相同字体配置）的高分辨率光栅实测（单位 pt，
名义 9.9626 / 6.9738 / 4.9813；取墨迹 bbox）：

- `+`：4.80 / 3.675 / 2.975 → 与 text 比 0.766 / 0.620
- `1`：6.65 / 4.65 / 3.325 → 与 text 比 0.699 / 0.500
- `x`（字母）：4.525 / 3.15 / 2.25 → 与 text 比 0.696 / 0.497

0.766/0.620 与 0.7×525/481 = 0.764、0.5×595/481 = 0.618 的微差来自光栅取整；
规则取字体 BBox。

`=` 也来自 MnSymbol（BBox 墨高 225/232/243 每 1000 em），其缩放也不是 0.7/0.5。
本任务先只修正用户点名的 + − ± ∓；`=` 与其他 MnSymbol 关系符列在 §5 待查。

## 2. eikonal 现状与偏差

1. 流公式全局 scale 乘 `*MATH-X-HEIGHT-SCALE*`（1.2），让数学字母 x 高与正文
   一致；数字 family 在 `CM-FONTS` 里按 `*MATH-DIGIT-SCALE*/*MATH-X-HEIGHT-SCALE*`
   预缩放，最终正文数字高度的 1.12 倍。这两条已按 2026-12-17 用户反馈实现。
2. `*operator-glyph-size-factor*` 在 `FORMULA-DRAW.LISP`（serial 系统里排在
   `FORMULA.LISP` 之后）定义；`FORMULA.LISP` 的 `draw-inline-object` 在它之前
   已经 `(let ((*operator-glyph-size-factor* ...)) ...)`。因此该 LET 绑定是词法
   绑定，`DRAW-CHAR` 读不到（编译单元里未做 special 声明）。实测（100px 流正文，
   冷启动离屏光栅）：流公式的 `+` 字号是 120，数字是 112，`+` 的“缩小到数字”完全没生效。
   这是必须一起修的根因（变量移到 `metrics.lisp` 或提前 `declaim special`）。
   **2026-12-18 已修：**defparameter 移到 `metrics.lisp`（在 `formula.lisp` 之前），
   见 §6；100px 流公式的 `+` 现在是 112（数字 112），不再是 120。
3. 即使绑定生效，当前 `*MATH-OPERATOR-SCALE* = 1.12/1.2 = 14/15` 只把 `+` 缩到
   与数字同高；main_v1.pdf 的 `+` 只有数字的 481/666（text）。基准比例应为
   0.722，不是 1.0。
4. CLIM 绘制路径不选 LM Roman 7/5 光学字体：`draw-char` 对无 ink-box 的字形
   用设计字号 `extent=max(design,h+d)`，`+` 在 script 画成 text 设计按 7pt
   缩放（`:math-serif` 仍是单一 LM Roman 10 设计），所以样式缩放是 0.7/0.5，
   不是 0.764/0.618。SVG 路径的 `svg-font-name` 对 cmr 已按 design-size 选
   "LM Roman Seven/Five"，因此 **不要把光学系数重复乘到 SVG 的 cmr 字形上**；
   但 SVG 的 cmsy 路径仍是 LM Math 单一设计，需要另核对。

## 3. 修正规则（待实现）

### 3.1 常量（`metrics.lisp`，必须在 `formula.lisp` 之前加载）

```lisp
(defparameter *math-operator-digit-ratio* 481/666
  "main_v1.pdf: MnSymbol + 墨高 / CMR 数字墨高（text）。")

(defparameter *math-operator-scale*
  (* *math-operator-digit-ratio* (/ *math-digit-scale* *math-x-height-scale*))
  "流公式运算符基准字号倍数（text 样式）；结果约 0.674。")

(defparameter *math-operator-optical-factors*
  '((655360 . 1)        ; MnSymbol10 481/1000 em
    (458752 . 525/481)  ; MnSymbol7  525/1000 em
    (327680 . 595/481)) ; MnSymbol5  595/1000 em
  "按 math-font 的 design-size 取的光学放大系数。")
```

- 只用于 + − ± ∓；字母/数字的现有 1.2 / 1.12 与 0.7 / 0.5 不动。
- `*operator-glyph-size-factor*` 的 defparameter 一并移到 `metrics.lisp`（或先
  `declaim special`），保证 formula.lisp 的 LET 是动态绑定。

### 3.2 `draw-char`（`formula-draw.lisp`）

- 识别 operator：`operator-glyph-p`（`cmr` 43、`cmsy` 0/6/7）。
- `size = base-size × (or *operator-glyph-size-factor* 1) × optical`，
  `optical` 按 `math-font-design-size` 从 `*math-operator-optical-factors*` 取。
- **垂直**：字号不同于 TeX 盒设计时，运算符墨迹中心应保持在数学轴上，不能
  以 baseline 为锚。这四个字形的墨迹中心在自身 baseline 上方 250/1000 em
  （LM Roman `+`、LM Math `−`/`±`/`∓` 实测）；用
  `y = baseline - scale*(height-depth)/2 + 250*size/1000`。
  否则乘系数后 `+` 会随字号整体上/下移。
- **水平**：当前只对 `ink` 或 Unicode fallback 字形做盒内居中；运算符也应在
  盒内水平居中（`stream-string-width` 与 `scale*char-width` 取差一半），否则
  缩小的 `+` 贴左、右侧多出空白。box 宽度/间距仍是 cmr/cmsy 的，先不动；
  与 MnSymbol 的 advance 差异见 §5。
- 显式 SCALE 的公式：当前 `*operator-glyph-size-factor*` 绑 NIL（保持原样数字
  字体）；建议基准比例仍不套，但光学系数照常按 design-size 生效。若要保持
  “显式公式完全不变”的旧契约，完成后在 §6 明确记录取舍。

### 3.3 探针

- 扩展现有 `dev/probes/check-math-x-height.lisp`，或新加探针：
  - raster 离屏，设置数值型 medium text style（如 100px），画单独的
    `+`、`−`、`±`、`∓`、`1`、`x` 在 text/script/scriptscript（`style` 节点）。
  - 断言 + 与数字墨高比：text ≈ 481/666，script ≈ 525/664，scriptscript ≈ 595/666
    （允许光栅取整误差 ±0.03）。
  - 断言 + 的样式比：script/text ≈ 0.764，scriptscript/text ≈ 0.618；
    数字/字母仍 ≈ 0.70 / 0.50。
  - 断言流绑定确实生效（text 样式 + 墨高应约 0.72× 数字，而不是旧代码的
    ~1.07×）。
  - 若同时核对 SVG：确认已选 LM Roman 7/5 的 cmr 字形不被再次放大，
    cmsy 路径另补光学系数。
- 记录命令与结果在 §6。

## 4. 验收

- GUI 流公式 `x+1`、`x^{y+2}`、`x^{y^{z+3}}` 的 + − ± ∓ 与数字高度比符合 §1；
  字母/数字保持不变。
- 上下标中的 + − ± ∓ 不再与数字按同一比例缩小（script 的 + 应比 script 数字
  相对更大），与 main_v1.pdf 并排对比通过。
- 探针输出/截图留档；相关 audit 若存在则通过。

## 5. 未决 / 注意

- eikonal 用 CM/LM 字形，main_v1.pdf 的 +/− 是 MnSymbol 字形。**2026-12-18 作者
  决策后，MnSymbol 作为可选模式，字形形状与 advance 也纳入范围**；默认 CM 不变。
- +/− 的 TeX box 宽度（cmr 0.777em）与 MnSymbol 的 advance（约 0.657em）不同；
  本任务只改绘制字号，不改 box 宽和间距。若视觉上 `+` 两侧空白过大，再评估是否
  调整 binary operator 的宽度/间距。
- `=`、关系符、括号等同属 MnSymbol。作者 2026-12-18 已决定全部纳入可选模式
  （光学尺寸比例、形状、advance）。
- SVG 路径对 cmr 已按设计字号选 LM Roman 7/5，对 cmsy 仍是 LM Math 单一设计；
  如果 SVG 也要与 PDF 完全一致，需要单独核对（避免把 §3.1 的光学系数重复乘到
  已经选中光学字体的 cmr 上）。

## 6. 记录

- 2026-12-18：把 `*operator-glyph-size-factor*` 的 `defparameter` 从
  `formula-draw.lisp` 移到 `metrics.lisp`（ASDF 顺序在 `formula.lisp` 之前），
  `formula.lisp` 的 `LET` 现在是动态绑定，`draw-char` 能读到
  `*math-operator-scale*`。
- 新探针 `dev/probes/check-math-operator-scale.lisp`：
  - 100px 流正文：`+` 的 DRAW-CHAR `size=112`，数字 `1` 的 `size=112`
    （修复前 `+` 是 120、数字 112）；
  - `*operator-glyph-size-factor*` 是 special。
  - 2/2 通过。
- 现有 `check-math-x-height.lisp` 5/5、`check-formula-source-boxes` 85/85 通过。
- 下一片（留给后续切片）：§3.1 的 `*math-operator-digit-ratio*` = 481/666 与
  `*math-operator-optical-factors*`（0.722 / 0.764 / 0.618）还没实现；当前
  `*math-operator-scale*` 仍是 14/15（与数字同高）。该 MnSymbol 比例与 MF2 的
  CM 默认字体基准冲突，需作者决定。

- 实现后在此补：改了哪些文件、探针输出、实际命令、是否通过。
- 2026-12-18（作者决策）：CM 保持默认；MnSymbol 作为可选模式；范围扩展到
  main_v1.tex 实际使用的全部 MnSymbol 字形（+ − ± ∓、=、关系符、括号等），
  光学尺寸比例与形状/advance 都做；此前“只改字号比例、形状另立任务”的口径
  作废。
