# 公式绘制与 LaTeX 的逐式对比（2026-11-28）

目标：把面板/SVG 里同一份 `DRAW-TEX-BOX` 公式绘制，与 `pdflatex` 排出的同一条
公式逐式比较，先修「字体根本不是 LaTeX 那套」的大偏差，再把明显的布局缺口收掉。

## 0. 怎么复现

```sh
cd eikonal
sbcl --non-interactive --load dev/tools/formula-parity/export-formulas.lisp
python3 dev/tools/formula-parity/compare.py
```

- 导出：每条公式一个 display 对象、26pt，走 GUI/导出共用的
  `DRAW-TEX-BOX`（不是 `eikonal.math.typesetting` 那份独立渲染器）。
- 参考：`pdflatex`，`\displaystyle`，`\DeclareMathSizes{26}{26}{18}{12}`，
  600 dpi 光栅化。
- 比较：用裸 `x` 的宽度把 eikonal 缩放到 LaTeX 的尺度（消除 CM10 放大 vs
  lmroman17 光学尺寸的差异），再比宽/高比与对齐后的墨迹 IoU。
- 结果写 `eikonal/dev/tools/formula-parity/output/report.json`。

## 1. 已修

1. **字体族**：`DRAW-CHAR` 原来对所有 cmr/cmmi 字形用 CLIM 的 `:SERIF`/`:ITALIC`
   （DejaVu Serif），既不是 CM 的形状也不是 CM 的宽度。现在 cmr 用 LM Roman、
   cmmi 用 LM Roman Italic；两条 `:MATH-SERIF`/`:MATH-ITALIC` 字体在
   `eikonal.clim` 的 fontconfig 表里注册，不改变应用正文的字体。
2. **希腊字母**：LM Roman Italic 的 Greek 是文本设计，`α` 画出来像拉丁 `a`。
   `α..ω/Α..Ω` 映射到 LM Math 的 Mathematical Italic 码位（U+1D6E2..），
   用 `:MATH-GREEK` 字体绘制。
3. **`\int` 的上下限**：`big-operator-noads` 对 `:nolimits` 仍用 `op-noad`
   的默认 `:normal`，display 风格下被 `MLIST-TO-HLIST` 提升成 `:limits`，
   于是 `\int_0^1` 的上下限跑到积分号上下，整体比 LaTeX 高 45%。现在显式设
   `:nolimits`。
4. **大算符轮廓**：cmex 的 80..97（sum/prod/int/cup/cap/…）没有进
   `*cmex-outline-glyph-names*`，`\int` 退回文本字体并按 ink-box 拉伸。补全后
   走 LM Math 轮廓，宽高与 LaTeX 的差回到 1.04/1.01。
5. **cmsy 轮廓**：`cmsy` 的 112（根号）与（经 `*cmsy-glyph-names*` 可用的）
   符号走轮廓，根号不再「横线悬空、钩子短一截」。
6. **轮廓纵向贴合**：`draw-glyph-outline` 只对齐 ink 的上下位置，不按盒高缩放；
   radical/大括号/矩阵括号因此比 CM 盒短。现在把 ink 的 bottom 对到盒 depth、
   top 对到盒 height，横向仍按 advance 贴合。
7. **撇号**：`*prime-size-factor*` 1.30 在 text 字号下画成一块大斜块；改成
   0.55，撇号宽/高与 LaTeX 的 1.50/2.24（x-height 比）接近（1.03/0.94），
   撇号本身改用 LM Math 的 prime 字形。
8. **关系号居中**：借来度量的字形按**字符码位**（≥ #x80）居中，不再按字体槽位；
   `≤`/`∈` 等用 LM Math；`≠` 单独保留文本字形（LM Math 的 ≠ 在 CM 盒里偏左）。
9. **矩阵高度**：`make-matrix` 只按行盒加半 quad 行距，2×2 pmatrix 比 LaTeX
   矮 22%，括号也包不住。现在在轴对齐后给矩阵盒**上下各加 1/4 quad 的留白**
   （不改行距、不改列距），括号按这个盒选变体；高度比从 0.763 回到 0.994。

## 2. 数字（对齐后 IoU，越接近 1 越好）

| 公式 | 修前 | 修后 |
| :--- | ---: | ---: |
| `x^2` | 0.148 | 0.534 |
| `x_2` | 0.172 | 0.542 |
| `\frac12` | 0.194 | 0.518 |
| `\sqrt{x}` | 0.172 | 0.515 |
| `\frac{\sqrt{x}}2` | 0.093 | 0.462 |
| `x^{y^2}` | 0.090 | 0.327 |
| `\int_0^1` | 0.115 | 0.129 |
| `\sum_k^n` | 0.085 | 0.344 |
| `\left(\frac ab\right)` | 0.136 | 0.205 |
| `\hat{x}` | 0.241 | 0.713 |
| `f'` | 0.298 | 0.545 |
| `\alpha+\beta=\gamma` | 0.130 | 0.196 |
| `a\le b` | 0.117 | 0.388 |
| `\sin x` | 0.161 | 0.249 |
| `pmatrix` | 0.209 | 0.192 |
| `\int \frac x2 dx` | 0.066 | 0.128 |
| **平均** | **0.152** | **0.374** |

宽/高比（对齐后，1.000 为同尺寸）：多数在 0.94–1.14；`int` 1.044/1.011，
`sum` 0.994/1.007，`x^2` 1.055/1.034。

## 3. 仍然不同（已知）

- **积分号形状**：LM Math 的 `integral.v1` 比 CM cmex 的积分号细；宽高已对，
  但墨迹 IoU 仍低（0.129）。要完全一致得用 CM 的 Type1 cmex 轮廓。
- **矩阵/大括号**：高度已对（0.994），但宽度仍比 LaTeX 宽 8%，行在括号内的
  上下分布也与 LaTeX 不完全一样（LaTeX 的 pmatrix 还有自己的 strut 规则）。
- **分式**：分数条的宽度/厚度比 LaTeX 略大（宽比 1.22），数字与条间距也略大。
- **希腊字母**：形状已经接近，但 LM Math italic 与 CM 的轮廓仍有细微差别；
  `\gamma` 的尾巴尤其在右端更长。
- **普通字距/关系间距**：`+`/`=` 两侧比 LaTeX 宽约 5–7%，是 mlist 的
  `\medmuskip`/`\thickmuskip` 与 LM 字宽的合成差；没有为追一个公式去改全局
  TeX 间距。
- 本对比是**视觉/几何**的，不把 hinting、抗锯齿与字体版本当判据；换机器时
  看宽高比与 IoU 的趋势即可，阈值不应钉死。

## 4. 测试

- `eikonal.math make test` 全绿（204 项形式/盒/墨迹断言 + 42 个脚本 +
  typesetting 668/668）。
- `check-math-forms` 新增 `\int` 的 `:nolimits` 断言（上下限在右侧）。
- `eikonal make check` 绿。
