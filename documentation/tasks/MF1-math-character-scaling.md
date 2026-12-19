# MF1 数学公式字符的分类缩放规则（对照 main_v1.pdf）

> 状态：`completed`（待作者效果确认；2026-12-19；作者决策：CM 保持默认，MnSymbol 作为可选模式；
> §2.2 的 special 绑定根因已修；§7 清点、§8 接入设计、§9 数据层、§10 第一片
> simple/fallback、§11 第二片 big-op、§12 alphabet、§13 composite、§14 fence/radical、
> §15 mode 公式属性/页面往返、§16 离屏 GUI 验收已实现：全部 110 个已用字形均有模式
> 映射，`.eikon` 页面可持久化 mode 公式，离屏 editor frame 样张 6/6；mode probe
> 280/280、page probe 21/21、eikon format 61/0、make test 388/0、typesetting
> 6424/0、math 678/0。9/8/6 光学设计已按 effective stream text size 实现并重排
> （optical probe 11/11）；§18 的 PDF 清单/源命令 corpus 数据层校验通过；§19 的
> 文档级 preamble `:mnsymbol-p` 与插入默认、§20 的 UI 切换命令已实现；剩余
> main_v1.pdf 页面并排视觉验收与作者确认）。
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

- 2026-12-19：main_v1.pdf 实际使用 5–10 六种 MnSymbol 光学尺寸，并用到
  MnSymbolS 的 `\mathcal` A–Z；完整清点见 §7。下面“只做 + − ± ∓ / 10/7/5”
  的早期范围已被 2026-12-18 作者决定和 §7 取代。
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


## 7. MnSymbol 使用清点（2026-12-19）

来源是 `main_v1.pdf`（50 页）。`pikepdf` 逐页/逐 form 读 content stream，按每个
font object 的 `/Encoding /Differences` 取实际字符码，因此不会像 Unicode 文本
dump 那样把 `summation`/`summation.disp` 合并。命令标签来自 `MnSymbol.sty` 与
`MnSymbol*.enc`；布局度量取自 split `MnSymbolA..S` TFM（`tftopl`），轮廓/ink box
取自 merged `MnSymbol5..10` OTF（fontTools）。`mutool draw -F stext` 只用来核对
非空格 MnSymbol 字符数。工具：[mnsymbol-inventory.py](../../dev/tools/mnsymbol-inventory.py)，
命令 `python3 dev/tools/mnsymbol-inventory.py --out documentation/tasks/MF1-mnsymbol-usage.json`。
完整机器可读数据：[MF1-mnsymbol-usage.json](MF1-mnsymbol-usage.json)。

核对结果：content stream 与 stext 的非空格字符数逐尺寸一致：
5pt 133、6pt 49、7pt 978、8pt 9、9pt 398、10pt 5044
（合计 6611 次字形绘制，110 个唯一 `(family, slot, glyph)`）。

| 名义尺寸 | PDF 实际字号 | 绘制 | 唯一字形 | 使用到的族 |
| --- | --- | --- | --- | --- |
| 5 | 4.9813pt | 133 | 10 | A/C/D/S |
| 6 | 5.9776pt | 49 | 7 | C/D/E |
| 7 | 6.9738pt | 978 | 39 | A/C/D/E/F/S |
| 8 | 7.9701pt | 9 | 5 | D/E/S |
| 9 | 8.9664pt | 398 | 29 | A/C/D/E/F/S |
| 10 | 9.9626pt | 5044 | 106 | A/C/D/E/F/S |

实际使用 **5–10 六种光学尺寸**，不只是 10/7/5；9/8/6 出现在正文里较小字号的
上下文（例如页 1、7、12、42–47 等），不是另一个独立样式。可用字体有 regular
`MnSymbol5,6,7,8,9,10,12` 与 bold 5–10/12；main_v1.pdf 不用 MnSymbol12，也不用
bold。可用字体/TFM 的族为 A–F、S。

| 族 | 字形 | 绘制 | 主要数学类（glyph 计数） |
| --- | --- | --- | --- |
| MnSymbolA | 8 | 183 | `\mathrel` |
| MnSymbolC | 19 | 1628 | `\mathbin`、`\mathord`、`\mathrel` 等 |
| MnSymbolD | 13 | 1200 | `\mathrel` |
| MnSymbolE | 51 | 3001 | `\mathopen`/`\mathclose`、`\mathord`、`\mathrel` |
| MnSymbolF | 7 | 228 | `\mathop` |
| MnSymbolS | 12 | 371 | `mathcal` |
| MnSymbolB | 0 | 0 | 未使用 |

关键发现（实现前必须吸收）：

1. **36 个大变体/伸缩拼片没有直接声明。** 它们全部在 MnSymbolE：如
   `parenleft.alt1..4`（基 `(`，slot 136）、`parenleft` 的 `uni239B..uni239C`
   伸缩片、`bracketleft/right` 的括号片、`braceleft.alt2`/`uni23A8`、`radical.alt1`、
   `divides.alt1`（基 `|`/`\vert`，slot 83）。它们由 TFM 的
   `NEXTLARGER` 链和 `VARCHAR` 的 TOP/MID/BOT/REP 片到达；JSON 通过 `via` 字段
   把它们标到基础命令。**可选模式必须复刻这些 TFM 链**，否则 `\left( ... \right)`、
   高 `|`、大括号和 `\sqrt` 在高公式里不完整。110 个已用字形现在全部有命令标签
   （74 个有直接命令标签，含 12 个 `\mathcal` 字母表条目；36 个链上继承；0 未映射）。
2. **大运算符有 display/text 两个字形。** PDF 实际用
   `summation`/`summation.disp`、`integral`/`integral.disp` 等，命令表分别为
   `\tsum`/`\dsum`、`\tint`/`\dint`（`\sum`/`\int` 为用户入口）。可选模式必须按
   math style 选 next-larger/display 字形，不能只看 Unicode 字符。
3. **布局用 TFM，形状用 OTF，二者数值不同。** 以 `+` 为例：
   - MnSymbol10：TFM advance 0.6008835em、height 0.486697、depth **-0.024289**；
     OTF ink bbox y=15..496（ink 高 481/1000）。
   - MnSymbol7：TFM advance 0.655448、height 0.526893、depth -0.001424；
     OTF ink 高 525/1000。
   - MnSymbol5：TFM advance 0.7384615、height 0.542109、depth 0.029898；
     OTF ink 高 595/1000。
   这三个 ink 高正好对应 §1 的 0.481/0.525/0.595。TFM 的 advance/height/depth
   才是 TeX 盒的布局依据（并且 depth 可以为负）；OTF 的 hmtx/bbox 只作为轮廓与
   ink 参考。不要用 §3.1 的 CM 14/15 或 481/666 比值去缩放 MnSymbol 字形，
   也不要把 OTF hmtx 当 advance。
4. **`\mathcal` 来自 MnSymbolS。** MnSymbol 的默认 `mnsy` 选项把 `\mathcal` 映射到
   MnSymbolS；main_v1.pdf 实际用了 12 个字母（A/B/C/D/I/J/K/L/M/Q/T/Z），共 371 次
   绘制（I 95、K 78、A 47、C 36……），尺寸 5/7/8/9/10。它不是
   `\DeclareMathSymbol`，而是数学字母表。任务原话的示例（+ − ± ∓、=、关系符、
   括号等）没有点名它。**需要确认是否纳入可选模式**：纳入就要在 MnSymbol 模式下
   把 `\mathcal` 字母表也换到 MnSymbolS；不纳入则 main_v1.pdf 的 calligraphic 字母
   不会与 PDF 一致。这是本轮清点新暴露的唯一“全量”范围边界问题。
5. **模式入口仍需定。** 清点只解决“用什么字形/尺寸/度量”；可选模式的开关形式
   （全局 special/配置、文档 preamble，还是公式属性）任务页还没有规定。实现前
   需要确认，避免一个只对某个调用点生效的半成品。CM 默认路径保持不变。
6. **Bold 不在范围。** main_v1.pdf 没有 MnSymbol-Bold；可用的 bold 文件暂时不需要
   进可选模式。

下一步（留给后续切片）：先做“全局可选模式 + MnSymbol 字体向量（TFM 度量）+
OTF 轮廓绘制”，按数学类分批接入：基础运算符/关系符/箭头 → 大运算符/积分 → 括号/
竖线/根号与 TFM 链 → TFM 定稿后再处理 `\mathcal`（待第 4 条确认）；最后补 GUI/PDF
并排探针与回归。CM 默认与既有 MF2 基线不能回退。


## 8. 可选模式接入设计（草案，2026-12-19）

### 8.1 源命令交叉核对

把 main_v1.tex 的控制序列计数与 §7 的 PDF 字形计数对照（raw source 计数包含宏定义
和未用宏；PDF 是准绳）。匹配的项说明清点可信，差异项主要来自宏展开：

| 源 | 源计数 | PDF MnSymbol 字形计数 |
| --- | --- | --- |
| `\sum` | 118 | summation 42 + summation.disp 76 = 118 |
| `\prod` | 28 | product 9 + product.disp 19 = 28 |
| `\sqrt` | 21 | radical 12 + alt1 6 + alt2 3 = 21 |
| `\int` / `\iint` | 82 / 2 | integral 80 + uni222C 2；差 2 按 PDF 为准（可能来自未用宏定义） |
| `\times` | 183 | multiply 185（PDF 多 2） |
| `\pm` / `\mp` | 24 / 3 | plusminus 24 / minusplus 3 |
| `\mapsto` | 8 | uni21A6 8 |
| `\neq` + `\ne` | 4 + 5 | notequal 9 |
| `\cdots` | 33 | uni22EF 33 |
| `\emptyset` + `\varnothing` | 7 + 3 | uni2205 10 |
| `\lesssim` / `\gtrsim` / `\gtrless` | 1 / 2 / 1 | uni2272 / uni2273 / uni2277 |
| `\uparrow` / `\downarrow` | 75 / 65 | arrowup 75 / arrowdown 65 |
| `\|` | 4 | parallel.alt1 4 |
| `\triangle` | 2 | whiteuppointingtriangle 2 |
| `\mathcal` | 85（另有宏展开） | MnSymbolS 12 字母 371 次 |
| `\langle` / `\rangle` | 50 / 172 | 59 / 229（`\bigl`/宏展开也产生） |

源里用的是标准 LaTeX 命令（ASCII 的 `+ - = < > |`、`\pm`、`\leq`、`\sum`、
`\prod`、`\int`、`\sqrt`、`\mathcal` 等），没有使用 MnSymbol 内部别名
（`\minus`、`\plus`、`\less`、`\gtr`、`\dsum` 等）。因此映射以**标准命令在
eikonal 里的表示**为准，不把内部别名当用户入口。`\bar`/`\hat`/`\tilde` 等
accents 在源里很多，但 §7 的已用 MnSymbol 字形里没有 accent；它们保持 CM。

源里 `\left`/`\right` 仅各 2 次，主要的大号围栏来自 `\bigl`/`\bigr`（各 75）、
`\Bigl`/`\Bigr`（各 18）、`\big`（10）、`\Big`（34）；围栏的尺寸链必须覆盖这些
入口，不能只测 `\left`/`\right`。

### 8.2 eikonal 表示（`latex-string->node` + 真实 box 的 char node 核实）

用 LaTeX 解析器把命令变成公式 box，再读 char node 的 (font, family, code)：

- 简单槽：`\triangle`/`\bigtriangleup` → cmsy 52；`\varnothing`/`\emptyset` →
  cmsy 59；`\le`/`\ge` → cmsy 20/21；`\to` → cmsy 33；`\langle`/`\rangle` →
  cmsy 104/105；`\uparrow`/`\downarrow` → cmsy 34/35；`\sqrt` 的小号 radical →
  cmsy 112；`\mathcal{A}` → cmr family 0 的 Unicode script 码 119964。
- 大运算符：`\sum` display/inline = cmex 88/80；`\prod` = 89/81；`\int` = 90/82；
  `\iint` = 两次 integral（90+90 / 82+82）。
- 围栏：短内容 `\left(...\right)` = cmr 40/41；`\bigl`/`\Bigl` = cmex 0/16；
  brackets/braces/angles/bars 同理（small family/code + large family/code）。
- fallback：`\lesssim`/`\gtrsim`/`\gtrless` → cmr family 0 的 code
  8818/8819/8823（Unicode 码位）。
- 复合（与“不改符号映射”有张力，需要模式内专门处理）：`\neq`/`\ne` =
  cmr61+cmsy54；`\cdots` = cmsy1×3；`\mapsto` = cmsy55+33；
  `\longmapsto` = cmsy55+cmsy0+33；`\iint` = 两次 integral。要匹配 PDF，模式
  需要把这些 eikonal 表示替换为 MnSymbol 的单字形/相应组合（见 8.3）。

### 8.3 字体向量与接入方案（建议第一批实现）

- 不改默认 CM 数学树/符号映射/节点类型。模式使用**独立的 CM 字体向量副本**：
  按 CM (family, code) 替换 `math-font-chars` 的 TFM 度量，并在字体对象上记录
  该 code 的 MnSymbol 轮廓名；公式中的 char node 仍引用原 CM family/code。
- 轮廓绘制：CLIM `draw-char` 与 SVG 渲染器在 CM/Unicode 路径之前查模式映射；
  MnSymbol 轮廓按自身基线和字号绘制；布局用 TFM advance/height/depth（保留
  负 depth），不要用 OTF hmtx 或 §3.1 的 CM 14/15 比值。
- 大运算符：保留 cmex 的 text/display code 选择与 next-larger 链，只把对应的
  char 度量/轮廓换到 MnSymbolF 的 text/display 字形（summation/summation.disp、
  product/product.disp、integral/integral.disp）。
- 围栏/radical：把 CM small/large code 和 TFM 的 NEXTLARGER/VARCHAR 链换到
  MnSymbolE；§7 的 36 个大变体/拼片必须一起接，不能只画小号。`\bigl`/`\Bigl`/
  `\big`/`\Big` 和 `\left`/`\right` 的尺寸选择必须走这条链。
- fallback：cmr family 0 的 8818/8819/8823 映射到 MnSymbolD 的 uni2272/2273/2277。
  `\triangle`/`\varnothing` 在 eikonal 里已经是 cmsy 52/59，走简单槽，不需要
  fallback。
- `\mathcal`：eikonal 的 script 字母是 cmr family 0 的 Unicode script 码；模式
  可用同一槽替换到 MnSymbolS A–Z，默认 CM 仍用原 cmsy 轮廓。按作者“全部
  MnSymbol 字形”的字面范围，**建议纳入**；若作者只要符号子集，需要明确排除。
- 复合：`\neq`、`\cdots`、`\mapsto`、`\longmapsto`、`\iint` 需要模式专用的
  noad/大运算符表切换（把复合字符序列替换成 MnSymbol 单字形或对应组合），
  不能只靠 (family, code) 的字体槽替换。建议放在简单符号/大运算符/围栏之后的
  独立切片；若“不改符号映射”严格到可选模式也不能改复合，则这些字形与 PDF 的
  差异只能作为已知限制记录。
- 模式入口：建议 `*math-mnsymbol-p*`（默认 NIL）作为全局 special/配置，公式
  创建时捕获到 formula；默认 CM 不读它。是否要文档 preamble 或公式属性入口，
  待作者确认；不要做只对某一个调用点生效的半成品。
- 尺寸：公式引擎当前 size code 只有 10/7/5；PDF 的 9/8/6 来自较小 stream 文本
  字号。第一批覆盖 10/7/5；9/8/6 需要按 effective text size 选光学设计（或后续
  扩展），不能简单用 10pt 缩放冒充。若第一批验收发现 9/8/6 是硬要求，需单独
  追加这一片。

### 8.4 建议切片

1. 模式变量 + 公式捕获 + MnSymbol 字体向量 + 简单槽（simple/fallback 的 CM 槽）
   的 TFM 度量 + 简单 MnSymbol 轮廓 + CLIM/SVG 探针；不含 fences/composites。
2. 大运算符（cmex text/display 槽 + next-larger 链）。
3. 围栏/radical（CM small/large 槽 + TFM NEXTLARGER/VARCHAR 链，36 个大变体/
   拼片）。
4. 复合（\neq/\cdots/\mapsto/\longmapsto/\iint）与 `\mathcal`（按 8.3 建议纳入）。
5. 9/8/6 光学尺寸、main_v1.pdf 并排/源命令 corpus 回归、GUI 证据。

默认 CM 路径、既有 MF2 基线以及 §2.2 的流公式运算符缩放不能回退。


## 9. 数据层落地（2026-12-19）

- 生成 [mnsymbol-data.lisp](../../code/math/typesetting/mnsymbol-data.lisp)：
  对 110 个已用字形在 5/6/7/8/9/10 六种光学设计下生成 **660 条 outline path** 和
  **660 行 TFM 度量**（scaled points，保留负 depth）。
  - `*mnsymbol-glyph-paths*` / `*mnsymbol-glyph-path-table*`：path name 为
    `mn<SIZE>-<FAMILY-LETTER>-<SLOT>-<GLYPH>`，SVG path 数据用 fontTools 从
    TeX Live 的 merged MnSymbol OTF 提取；advance/bbox 仅作轮廓参考，布局用 TFM。
  - `*mnsymbol-metrics*` / `*mnsymbol-metrics-table*`：按 `(family-letter . size)`
    分组的 `(slot width height depth italic)`，来自 split MnSymbolA..S TFM。
  - 与 MF1-mnsymbol-usage.json 中每个已用状态的 TFM/OTF 记录逐项核对：
    **0 不一致**。已加入 `eikonal.math.asd` 的 typesetting 模块（在
    ams-glyph-paths 之后、render 之前）；加载后 paths=660、metrics 组=36。
  - 生成工具：[generate-mnsymbol-glyphs.py](../../dev/tools/generate-mnsymbol-glyphs.py)。

- 生成 [mnsymbol-slot-map.lisp](../../code/math/mnsymbol-slot-map.lisp) 与
  [MF1-mnsymbol-cm-map.json](MF1-mnsymbol-cm-map.json)：用 main_v1.tex 的源命令，
  经 eikonal LaTeX parser 得到真实 box char node（不是仅按符号名猜），再按
  MnSymbol family 和 eikonal CM slot 分类。工具：
  [mnsymbol-command-list.py](../../dev/tools/mnsymbol-command-list.py)、
  [mnsymbol-parse-commands.lisp](../../dev/tools/mnsymbol-parse-commands.lisp)、
  [mnsymbol-cm-map.py](../../dev/tools/mnsymbol-cm-map.py)（共同使用
  [mnsymbol_manual.py](../../dev/tools/mnsymbol_manual.py) 里的 manual source
  spellings）。
  - 分类计数：**simple 36、big-op 6、fence-base 11、radical-base 1、alphabet 12、
    composite 4、no-source-command 40**；合计 **110**，正好覆盖 §7 的全部已用字形。
    **0 parse errors、0 misaligned、0 slot conflicts**。
  - simple 36 覆盖 MnSymbolA/C/D 的单槽运算符/关系符/箭头/普通符号，包括 ASCII
    `+ - = < > * :`、`\pm \mp \times \cdot`、`\approx \simeq \sim \asymp`、
    `\equiv`、`\le \ge`、`\in`、`\propto`、`\infty`、`\triangle`、
    `\emptyset`/`\varnothing`、`\otimes`/`\circ`/`\cup`、`\to`/`\uparrow`/
    `\downarrow`/`\leftrightarrow`/`\Leftarrow`/`\Rightarrow`、fallback
    `\lesssim`/`\gtrsim`/`\gtrless`；还包括 prime（源用 apostrophe，eikonal 槽
    cmsy 48）和 arrowdblleft/right（`\Longleftrightarrow` 的两个组件）。
  - big-op 6 = sum/product/integral 的 text/display 两套（cmex 80/88、81/89、82/90）。
  - fence-base 11 = paren/bracket/brace/angle/single-bar/double-bar/slash 的 CM 小槽；
    radical-base 1 = cmsy 112 → MnSymbolE radical；alphabet 12 = 本页实际用到的
    script 字母（cmr Unicode script 槽）。
  - composite 4 = `\neq`、`\cdots`、`\mapsto`、`\iint`。`\cdots` 通过 manual 的
    `\cdots` 加入；`\neq`/`\ne` 都解析为 cmr61+cmsy54；`\mapsto` 为 cmsy55+33；
    `\iint` 为两次 integral。这些仍需要模式内专门的 noad/big-op 替换。
  - no-source-command 40 = 36 个 TFM 链上的大变形/拼片 + `leftfootline` +
    `uni23A7`/`uni23A9`/`uni23AA`（后三个虽各有 lgroup/rmoustache/bracevert
    直命令，但 main_v1.tex 不用这些命令，PDF 里它们作为 brace/bracevert 链上的
    拼片出现）。`\Longleftrightarrow` 已由 simple 的 cmsy40/41 覆盖；
    `\longmapsto` 的 cmsy55+0+33 复合仍未覆盖，归入 composite slice。
  - 说明：`\mathcal` 的 12 个字母在本页用的是 cmr family 0 的 script Unicode 码
    （如 A=119964、K=119974），不是简单的 cmsy 槽；alphabet map 单独记录。
  - 加载验证：`eikonal.math` 系统加载后 simple=36、bigop=6、fence=11、radical=1、
    alphabet=12、paths=660；未改变任何默认 CM 行为。

- 下一步：§10–§14 已实现 simple/fallback、big-op、alphabet、composite 与
  fence/radical；剩余 9/8/6 光学设计与最终 PDF/源码/GUI 验收。


## 10. 第一片实现：simple/fallback 模式（2026-12-19）

- 模式入口：`eikonal.math::*math-mnsymbol-p*`（默认 NIL）。按 §8 建议先做成**内部**
  special：创建公式时捕获，存入 `formula` 的 `%mnsymbol-p` 槽；默认 CM 不变。公共
  入口（导出 / 页面属性 / 文档 preamble）仍按 §8 待作者确认；当前探针用 `let` 绑定
  内部 special 启用。
- 模式字体向量：[mnsymbol-mode.lisp](../../code/math/mnsymbol-mode.lisp) 按需复制当前
  CM 向量，只把 family 0/1/2（cmr/cmmi/cmsy）的 10/7/5 三个槽换成模式副本；cmex、
  数字 family 4 与 CM 共用。CM 字体对象/度量/轮廓不会被修改。对
  `*mnsymbol-simple-slot-map*` 的 36 项在三种光学设计上安装 MnSymbol TFM 度量和
  `code -> mn<size>-<family>-<slot>-<glyph>` 轮廓映射。显式 SCALE 与流缩放分别镜像
  两只 CM 数字向量。
- 绘制：`math-font` 新增 `MNSYMBOL-OUTLINES`（`copy-math-font` 复制）；
  `outline-geometry`（CLIM）和 `svg-draw-glyph-path` 在 CM/AMS 前查该表；
  `math-glyph-path` 加入 MnSymbol 表；`cm-outline-natural-origin-p` 识别 `mn...`
  轮廓，按自然原点/大小绘制，不套 CM/LM 的 fit。多 contour 路径由现有 outline 设计
  解析。
- 公式保留：`formula` 新增 `%mnsymbol-p`；`make-formula-from-box` 接受 `:mnsymbol-p`；
  `retypeset-formula` 按公式模式选字体；`formula-from-sibling`、剪贴板/结构选择复制
  （`formula-push-clipboard-object`、`formula-selection-copy-object`）、
  `presentation.lisp` 的编辑提交、`formula-with-number`/`formula-resolve-references`
  都绑定源公式的模式；`make-load-form` 用 `(let ((*math-mnsymbol-p* ...)) (math ...))`
  读回模式。
- 探针 [check-math-mnsymbol-mode.lisp](../../dev/probes/check-math-mnsymbol-mode.lisp)
  **59/59**：默认 CM 不变；模式 `+`/`=`/`\times`/`<`/`\lesssim`/`x'`/
  `\Longleftrightarrow` 的字体、TFM 度量与轮廓；CM 向量/字体对象未被改写；模式
  10/7/5 映射；数字/cmex 共用；ten-point；CLIM outline 选择与自然原点；单字与完整
  公式 SVG（MnSymbol 字形 + 未映射字母/数字仍 CM）；多 contour 轮廓解析；显式 SCALE；
  公式复制/retypeset/numbering/load-form 保留模式。
- 回归：`make test` 388/0；`make typesetting-test` 6412/0；
  `asdf:test-system "eikonal.math"` 678/0。
- 本片边界：big-op 6、fence-base 11、radical-base 1、alphabet 12 和 composite 4
  还没有接入模式字体向量，对应字形仍走 CM。`\Longleftrightarrow` 已由 simple 的
  cmsy40/41 组件覆盖；`\longmapsto` 仍需 composite slice。`\neq`/`\cdots`/`\mapsto`/
  `\iint` 的单个 MnSymbol 字形需要模式内替换；当前这些公式只替换到共享 CM 槽的组件
  （例如 `\cdots` 会变成三个 MnSymbol dotmath，而不是单个 uni22EF）。


## 11. 第二片实现：big-op（2026-12-19）

- 模式向量现在把 family 3（cmex）的 10/7/5 三个槽也换成副本；数字 family 4 仍与 CM
  共用。复制 cmex 后保留 CM 的 NEXTLARGER 链、扩展部件和其它度量，只对
  `*mnsymbol-bigop-slot-map*` 的 6 项安装 MnSymbolF 度量与轮廓：
  - text：cmex 80 sum → MnSymbolF 80 summation，81 prod → 76 product，
    82 int → 82 integral；
  - display：cmex 88 sum → 81 summation.disp，89 prod → 77 product.disp，
    90 int → 83 integral.disp。
  - 三个光学设计 10/7/5 都装；引擎的 display/text 选择、NEXTLARGER 链和
    script/scriptscript 的 7/5pt 选择都直接落在模式副本的 MnSymbolF 字形上。
- CM cmex 字体对象本身不改写；模式副本的未映射 cmex 槽（fence、radical、大变形、
  拼片）继续使用 CM 度量/轮廓。
- 探针 [check-math-mnsymbol-mode.lisp](../../dev/probes/check-math-mnsymbol-mode.lisp)
  **85/85**，新增：
  - 模式向量 cmex 是副本、CM cmex 未被改写；
  - 6 个大算子的 10/7/5 映射和 10/7/5 TFM 度量；
  - display/inline `\sum`/`\int`/`\prod` 分别落到 text/display code，
    度量/轮廓/CLIM/SVG；
  - `x^{\sum a}` / `x^{y^{\sum a}}` 的 scriptstyle/scriptscriptstyle 使用 7pt/5pt
    模式字体；
  - CM `\sum` 仍为 CM。
- 回归：`make test` 388/0；`make typesetting-test` 6412/0；
  `asdf:test-system "eikonal.math"` 678/0。
- 本片边界：`\iint` 仍是 composite（当前会画成两个 MnSymbolF integral，而不是单个
  uni222C）；fence/radical/composite/alphabet 仍未接入。


## 12. alphabet 子片：`\mathcal`（2026-12-19）

- 按 §8 建议把本页实际用到的 12 个 script 字母从 CM 的 script Unicode 槽接入
  MnSymbolS A–Z：`(family 0, code) -> MnSymbolS glyph`，三种光学设计 10/7/5。
  映射来自 `*mnsymbol-alphabet-slot-map*`（A=119964、B=8492、C=119966、
  D=119967、I=8464、J=119973、K=119974、L=8466、M=8499、Q=119980、T=119983、
  Z=119989）。
- 模式 cmr 副本在三个槽位都安装 MnSymbolS 的 TFM 度量与轮廓；公式里的
  `\mathcal{A}` 读取该 script Unicode 槽，CLIM/SVG 走模式 outline。默认 CM 的
  `cal-A` 路径、度量和映射都不受影响。
- 探针 [check-math-mnsymbol-mode.lisp](../../dev/probes/check-math-mnsymbol-mode.lisp)
  **95/95**，新增：`\mathcal{A}` 的 CM slot 节点、映射、度量、CLIM 轮廓、模式向量
  10/7/5 映射、完整 SVG；CM `\mathcal{A}` 映射为空且仍画 `cal-A`；
  scriptstyle `\mathcal{K}` 使用 7pt 模式字体与 MnSymbolS 度量。
- 回归：`make test` 388/0；`make typesetting-test` 6412/0；
  `asdf:test-system "eikonal.math"` 678/0。
- 边界：§8.4 slice 4 的 composite 部分（`\neq`/`\cdots`/`\mapsto`/`\longmapsto`/
  `\iint`）仍待；fence/radical 链及 9/8/6 也待。`\mathcal` 是按 §8 建议先接入的，
  作者对“是否纳入”的公共决策仍待确认；若最终不纳入，可移除 alphabet 循环。


## 13. composite 子片（2026-12-19）

- 按 §8 建议，在模式内为 TeX 的多字形复合使用 MnSymbol 单字形或组合：
  - `\neq`/`\ne`：cmsy 54 单字形 → MnSymbolD notequal 120；CM 仍是 cmr61+cmsy54。
  - `\cdots`：私有 cmsy 127 单字形 → MnSymbolC uni22EF 5；CM 仍是三个 cmsy1。
    `\cdot` 仍走 cmsy1 → MnSymbolC dotmath。
  - `\mapsto`：私有 cmsy 126 → MnSymbolA uni21A6 40；CM 仍是 cmsy55+33。`\to`
    仍走 cmsy33 → MnSymbolA arrowright。
  - `\longmapsto`：私有 cmsy 125 leftfootline + joinrel kern（-109226）+ cmsy33
    arrowright；不再有 cmsy0 relbar；CM 仍是 cmsy55+0+33。
  - `\iint`：私有 cmex 84 → MnSymbolF uni222C 84；同时移除模式 cmex 84→92 的
    larger-variant 链，让 display/inline 都用这一个字形；CM 仍是两个积分。
  - 私有槽表 `*mnsymbol-mode-slot-map*`、模式复合表
    `*mnsymbol-composite-symbols*`、big-op 覆盖表 `*mnsymbol-bigop-overrides*`。
  - `symbol-noads` / `big-operator-noads` 在 `*math-mnsymbol-p*` 为真时使用模式表；
    `make-math-formula` / `retypeset-formula` / `make-formula` 在排版时把捕获的模式
    重新绑回 special，保证复制/重排/load-form 后的复合替换仍生效。
- 私有 CM 槽的选择：cmsy 54 是 `\neq` 已有组件；cmsy 125–127 是 main_v1.tex 未使用
  的 CM 花色符号槽，cmex 84 是 main_v1.tex 未使用的大算子槽；CM 默认映射不变。
- 探针 [check-math-mnsymbol-mode.lisp](../../dev/probes/check-math-mnsymbol-mode.lisp)
  **137/137**，新增：`\neq`/`\ne`、`\cdots`、`\mapsto`、`\longmapsto`、`\iint`
  的 box 组件数量、映射、度量、CLIM/SVG、CM 复合仍保留、`\cdot`/`\to` 不误伤、
  模式 cmex84 的 larger variant 清除、复合公式 cell index 可构建，以及
  formula-from-sibling / retypeset-formula / make-load-form 后的复合替换仍生效。
- 回归：`make test` 388/0；`make typesetting-test` 6412/0；
  `asdf:test-system "eikonal.math"` 678/0。
- 边界：fence/radical 链仍待；9/8/6 光学设计仍待。`\Longleftrightarrow` 已由 simple
  的 cmsy40/41 组件覆盖；`\longrightarrow` 在源码中未使用，未做模式替换。
  `\longmapsto` 的 joining 是 leftfootline+joinrel+arrowright 的近似，最终视觉/间距
  验收留给 GUI/PDF 对比。


## 14. fence/radical 子片（2026-12-19）

- 安装生成的 `*mnsymbol-fence-base-slot-map*`（11 项）和
  `*mnsymbol-radical-base-slot-map*`（1 项）：模式和公式中的 `( ) [ ] \{ \}`
  `\langle \rangle | \| /` 基础字形，以及 `\sqrt` 的小根号，都改走 MnSymbolE。
- 新增 `*mnsymbol-fence-chain-slot-map*`，把 CM 定界符/根号链和伸缩拼片映射到
  MnSymbolE：
  - 圆括号：0→16→18→32 → parenleft.alt1..alt4；48/64/66 → uni239B/uni239D/
    uni239C；右侧 1→17→19→33 → parenright.alt1..alt4；49/65/67 → uni239E/
    uni23A0/uni239F。
  - 方括号：2→104→20→34 → alt1/alt2/alt3/alt3；50/52/54 → uni23A1/A3/A2；
    右侧 3→105→21→35 → alt/alt2/alt3/alt3；51/53/55 → uni23A4/A6/A5。
  - 花括号：8→110→26→40 → braceleft.alt2；56/60/58/62 → uni23A7/A8/A9/AA；
    右侧 9→111→27→41 → braceright.alt2；右侧高拼片 57/61/59 保留 CM（main_v1
    的 used glyph 只有左侧高拼片，源里高花括号是左花括号场景；任意对称高右花括号
    是已知限制）。共享的 repeat 62 映射为 uni23AA。
  - 角括号：10→68→28→42 → angle.alt/alt2/alt2/alt2；右侧 11→69→29→43 →
    angle.alt1/alt2/alt2/alt2。
  - 单/双竖线：cmex 12 → divides.alt1 84，cmex 13 → parallel.alt1 89（都是
    CM 的 extensible repeat 代码）。
  - 根号：cmex 112/113/114/115 → radical.alt1/alt2/alt2/alt2；116 映射为
    radical.alt2 并移除 CM 的 116 extensible recipe，使已用的 186/187/188 被选中而
    不再落入 CM 根号拼片。MnSymbol 根号的未用伸缩拼片没有生成；极高根号在模式下封顶
    为 alt2，属于已知近似。
  - 额外把 CM `/` fence 的 family 0 code 47 映射到 slash.left（内联 `/` 在生成表里
    是 family 1 code 61）。
- 固定尺寸选择已核对：`\big` 选 alt1、`\Big` 选 alt2（例如 `\Big` 的 v=1062279 sp
  ≈16.21pt，MnSymbol alt2 的 h+d≈16.50pt）；方括号/花括号/角括号/竖线按同一链序。
- 探针 [check-math-mnsymbol-mode.lisp](../../dev/probes/check-math-mnsymbol-mode.lisp)
  **280/280**，新增：内联基础括号/方括号/花括号/角括号/单双竖线/斜杠/根号；
  `\big`/`\Big` 的括号、方括号、角括号、花括号、竖线；高 `\left` 圆括号 alt4、
  方括号拼片、左花括号拼片；`\sqrt{x}` 基础、`\sqrt{\frac{a}{b}}` / 更高根号的
  alt2 且无 CM 根号拼片；scriptstyle 7pt 的基础定界符/根号/`\Bigl` 大链；模式向量
  10/7/5 的基础和大链/拼片映射；cmex116 extensible recipe 已清除；CM 默认的
  `\Bigl(`、高方括号、根号仍走 CM。
- 回归：`make test` 388/0；`make typesetting-test` 6412/0；
  `asdf:test-system "eikonal.math"` 678/0。
- 状态：至此 **110 个已用 MnSymbol 字形全部有模式映射**：simple 36、bigop 6、
  fence-base 11、radical-base 1、alphabet 12、composite 4，以及 no-source 40
  （36 个链变体/拼片 + leftfootline + uni23A7/uni23A9/uni23AA）。剩余 MF1 工作：
  9/8/6 光学设计、最终 PDF/源码/GUI 验收；§8 的公共入口/`\mathcal`/复合决策仍需
  作者确认。


## 15. 模式公式属性与页面往返（2026-12-19）

- `eikonal.math:math`、`make-math-formula`、`make-formula` 现在都接受
  `:mnsymbol-p`；默认值是调用时的 `*math-mnsymbol-p*`。因此：
  - 程序化创建仍可绑定内部 special（默认 NIL）；
  - `.eikon` 页面可以显式写 `(math ... :mnsymbol-p t)`，这是 per-formula 的公共
    入口，也是在页面里使用可选模式的方式。
- `make-load-form` 不再用 `(let ((*math-mnsymbol-p* ...)) (math ...))` 包装：
  - 页面白名单只允许登记操作符，`let`/special 绑定会被当成未登记操作符，整条公式
    会变成占位；页面往返测试发现并修复了这个回归。
  - mode 公式在 `math` 形式里写 `:mnsymbol-p t`；CM 公式的页面形式保持原样（不写
    该关键字），所以默认 CM 页面仍与旧读法、旧写法和既有页面形式兼容。
- 页面往返验证：[check-math-mnsymbol-page.lisp](../../dev/probes/check-math-mnsymbol-page.lisp)
  **7/7**：mode 公式写出 `:mnsymbol-p t`、页面只有 mode 公式写该关键字、CM 公式读回
  仍 CM、mode 公式读回仍 MnSymbol 且 `+` 仍映射、页面形式往返一致。
- 既有页面格式回归：`code/eikon/tests/check-eikon-format.lisp` **58/0**（原有 58 项
  全部通过）。同时重跑 `make test` 388/0、`make typesetting-test` 6412/0、
  `asdf:test-system "eikonal.math"` 678/0、mode probe 280/280。
- 兼容性说明：mode 公式页面形式带 `:mnsymbol-p t`；不认识这个关键字的旧 reader 会把
  该公式调用变成占位（保留原 form），不会静默按错模式排版。文档级 preamble 开关或
  GUI 模式切换仍可作为后续公共入口设计；作者对整体模式和入口的确认仍待。


## 16. 离屏 GUI 验收（2026-12-19）

- 新增 [check-math-mnsymbol-gui.lisp](../../dev/probes/check-math-mnsymbol-gui.lisp)：
  用 per-formula `:mnsymbol-p t` 构造 1 个 CM 公式和 3 个 mode 公式，保存成页面，
  在离屏 editor frame 中打开、排版、截图并检查。
- 覆盖的 mode 公式：
  - `a+b=c, \sum_{i=1}^n a_i, \int_0^1 f(x)dx`（simple / big-op，与 CM 同公式对照）；
  - `\left(\frac{a}{b}\right), \bigl[x\bigr], \sqrt{\frac{a}{b}},`
    `\mathcal{A}+\mathcal{K}, x'`（定界符/根号/alphabet/prime）；
  - `a \neq b, a\cdots b, a\mapsto b, a\longmapsto b, \iint f, a \lesssim b`
    （composite 与 fallback）。
- 结果：4 个公式、3 个 mode + 1 个 CM、缺字 0、截图写入；**6/6**。截图：
  `.scratch/mf1-mnsymbol-gui.ppm`（1120×910；PNG 另存
  `.scratch/mf1-mnsymbol-gui.png`）。样张中显示公式被 editor 编号为 (1)–(4)，
  mode 公式的定界符、根号、alphabet、素数和复合字形均正常绘制，没有缺字占位。
- 这一项提供 README 要求的真实窗口/离屏 frame 证据；之前的 mode/page 探针是纯层
  证据。页面本身写的是 `:mnsymbol-p t`，所以同时验证了页面读入、公式创建、离屏排版
  和绘制链。
- 仍待：9/8/6 光学设计与最终 PDF/源码语料对照；文档级 preamble/UI 切换和作者效果
  确认。

## 17. 实施记录（2026-12-19）：9/8/6 光学设计按 effective stream text size 重排

### 实现

- `mnsymbol-optical-sizes-for-base`：把 stream 的有效字号四舍五入并钳到
  5–10pt 作为 base 设计；script/scriptscript 按 0.7/0.5 比例同样钳制到
  可用范围；默认 10pt 得到既有 (10 7 5)，9pt 得 (9 6 5)，8pt 得 (8 6 5)，
  6pt 得 (6 5 5)。
- `install-mnsymbol-font-glyph` / `build-mnsymbol-fonts` 接受 size code 0/1/2
  的光学设计列表；`mnsymbol-fonts` 增加非默认设计的变体缓存（key 为
  (unscaled-p optical-sizes)）；`formula-fonts` 接受设计列表。
- formula 增加 `%mnsymbol-design-size`（默认 10）；stream-following 的
  MnSymbol 公式在 `formula-effective-scale`（由 `formula-size`、`formula-sub-boxes`、
  `draw-inline-object` 及版面路径调用）按 stream 的 effective text size 惰性重排
  到对应设计（`retypeset-formula` 保留对象身份并清 cell cache）。CM 公式、显式
  SCALE 公式和对象身份不变。
- `formula-effective-scale` 对非 10 设计乘 10/design 的补偿，保持物理尺寸仍按
  stream 字号，只改光学字形与度量。
- 对非 Lisp 公式源（不能 Retypeset）的公式，惰性重排失败时保留原盒，不使页面
  打不开。

### 验证

- 新增 [check-math-mnsymbol-optical.lisp](../../dev/probes/check-math-mnsymbol-optical.lisp)
  **11/11**：设计映射、变体字体缓存、9pt/8pt/6pt 流触发重排、同一公式切回
  10pt、CM 公式保持默认设计、9/8/6 设计下含上下标/分数/围栏/根号/alphabet/复合的
  公式可绘制。
- 既有 MF1 证据：mode probe **280/280**、page probe **7/7**、离屏 GUI样张
  **6/6**；math `asdf:test-system` **678/0**；eikon `make test` **388/0**、
  `make typesetting-test` **6424/0**、format 58/0、book 77/0、display-slots 78/0；
  footnote/body-edit/display-command/citation-caret/display-visual 离屏探针通过。
- 仍待：main_v1.pdf 并排视觉验收（PDF 清单与源命令 corpus 的数据层回归已由 §18
  的校验器覆盖）；文档级 preamble/UI 切换与作者效果确认（本文 §8.3 的入口决策仍待
  作者）；`\mathcal` 等公共模式决策仍待确认。

## 18. PDF 清单/源命令 corpus 数据层校验（2026-12-19）

- 新增 `dev/tools/check-mnsymbol-inventory.py`：读取
  `documentation/tasks/MF1-mnsymbol-usage.json` 的 main_v1.pdf MnSymbol 清单、
  `code/math/typesetting/mnsymbol-data.lisp` 的 TFM/轮廓数据与
  `code/math/mnsymbol-slot-map.lisp`、`code/math/mnsymbol-mode.lisp` 的源命令映射。
- PDF 清单核对：110 个 glyph、196 个 glyph/光学设计条目，TFM 度量
  **196/196**、OTF advance/bbox 轮廓 **196/196** 与生成数据一致；PDF inventory
  自带 verification ok、unmapped used glyphs 0。
- 源命令 corpus：`simple 36/36`、`fallback 6/6`、`big-op 6/6`、
  `fence-base 11/11`、`radical-base 1/1`、`alphabet 12/12`、`composite 4/4`
  均在 eikonal 的 MnSymbol 槽表中存在。
- 输出：
  `@@@ MNSYMBOL-INVENTORY-DATA-OK`；命令：
  `python3 dev/tools/check-mnsymbol-inventory.py`。
- 这覆盖 main_v1.pdf 清单与 main_v1.tex 源命令语料的**数据层**回归；实际 PDF
  页面并排视觉（作者最终效果确认）仍待。

## 19. 实施记录（2026-12-19）：文档级 preamble 模式与公式插入默认

- `eikonal.page:*page-fields*` 在 `%page-from-sections` 读正文时绑定当前 preamble
  字段；`eikonal.math::math` page operator 的默认 `:mnsymbol-p` 读取字段
  `:mnsymbol-p`（布尔值）。因此页面写
  `(preamble … :mnsymbol-p t)` 时，没有显式 `:mnsymbol-p` 的公式在载入时进入模式；
  `:mnsymbol-p nil` 仍可显式覆盖。
- formula 增加 `:mnsymbol-p` 的显式提供标记：页面/插入/构造时显式传入 nil 会保留；
  `make-load-form` 对显式 nil 写出 `:mnsymbol-p nil`，避免文档字段 true 时保存重开
  把它误变回 mode。编辑/克隆公式路径保留该标记。
- `insert-formula-at-caret` 的默认模式读取当前文档的 `:mnsymbol-p` 字段，再退回
  `*math-mnsymbol-p*`；显式 `:mnsymbol-p` 参数覆盖字段。新增 probe 检查文档字段
  驱动插入默认与显式 nil 覆盖。
- 验证：`check-math-mnsymbol-page.lisp` 增至 **15/15**（页面字段默认、显式 nil
  覆盖、保存重开保留两种模式、插入默认/覆盖）；math 678/0、make test 388/0、
  typesetting 6424/0、eikon 各检查、export/latex tests 15/0、三个 provider 样例与
  GUI 探针通过（既有 `check-eikon-mode` 96/1）。
- 仍待：显式 UI 切换命令（当前用 preamble 字段/文档字段）、最终 main_v1.pdf 页面
  并排视觉、作者对入口与默认策略的确认。

## 20. 实施记录（2026-12-19）：UI 切换命令

- 新增命令 `eikon-toggle-document-mnsymbol-mode`（`eikonal.math`）与内部函数
  `toggle-document-mnsymbol-mode`：切换当前 `.eikon` 文档的 `:mnsymbol-p`
  字段，只影响后续新公式的默认模式，已有公式保持原模式。
- 开启字段时，先把文档内（含注文正文）所有现有 CM 公式标成“显式 CM”
  （`:mnsymbol-p nil` 的页面写回标记），避免保存/重开后它们因文档字段 true
  被误变回 mode；字段切换会标脏文档并显示提示。
- 验证：`check-math-mnsymbol-page.lisp` 增至 **21/21**：切换前插入默认 CM、
  命令把字段设为 t、开启时已有 CM 公式带显式标记、开启后新公式 mode、再次切换
  关闭字段、关闭后新公式 CM。math 678/0、make test 388/0、typesetting 6424/0、
  eikon 各检查、export/latex tests 15/0、三个 provider 样例与 GUI 探针通过
  （既有 `check-eikon-mode` 96/1）。
- 仍待：最终 main_v1.pdf 页面并排视觉与作者对入口/默认策略的确认。
