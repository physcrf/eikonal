# main_v1.tex math baseline

MF2 的默认字体基线探针。它从
`/home/crf/Projects/gtempo/paper13/draft/main_v1.tex` 提取公式，用 pdfLaTeX 的
默认 Computer Modern 数学字体作基准（不加载 MnSymbol）；原子层 fixture 是
`standalone` 文档，只加载 `amsmath`/`amssymb`/`bm`/`physics` 和论文的有效
`\newcommand`。eikonal 侧走 `LATEX-STRING->NODE` → 公式对象 → SVG（与面板
相同的 `DRAW-TEX-BOX` 路径）。

提取只从 `\begin{document}` 之后开始，并跳过 `tikzpicture` 的 TikZ 标签。
[preprocess.py](preprocess.py) 展开 main_v1.tex 自己的 `\newcommand`，把
`{\rm ...}` 和无括号的 `\mathrm W`/`\mathsf T` 规范成导入器已支持的写法；
physics 的 `\dd`/`\ket`/`\bra`/`\mel`/`\Tr` 由 eikonal 导入器原生支持。

## 运行

依赖：`pdflatex`、`pdftoppm`、`pdffonts`、`rsvg-convert`、Pillow、numpy；
scipy 可选（用于加速 IoU 的二维互相关，缺失时回退到直接枚举 shift）。

```sh
python3 dev/tools/math-baseline/extract.py
MF2_IDS=eq-0062,inl-0045 sbcl --non-interactive \
  --load dev/tools/math-baseline/export-formulas.lisp
sbcl --non-interactive \
  --load dev/tools/math-baseline/measure-formulas.lisp
python3 dev/tools/math-baseline/compare.py eq-0062 inl-0045

# Full inline run: compile/compare many formulas in parallel.
python3 dev/tools/math-baseline/compare.py $(ids) --jobs 32 \
  --report .scratch/mf2-inline-report.json

python3 dev/tools/math-baseline/summarize.py \
  dev/tools/math-baseline/output/report.json --kind display
```

不设 `MF2_IDS` 时导出全部公式。全量 142 个 display 和 2678 个 inline 现在都能
被导入解析；display 已全量走通 SVG 导出和数值对比，inline 目前是抽样绘制。
`\negmedspace` 的 1 条在 manifest 中记为显式近似，不是静默跳过；`\hphantom`
由 eikonal 的 phantom noad 原生支持。

`compare.py` 默认复用比 `.tex` 新的基准 PDF/PNG；需要强制全部重编译时给它
`--rebuild`。基准 fixture 是 `standalone`，在 `$...$` 里用 `\displaystyle` 选出
显示样式；`split` 在 standalone 里不能独立使用，fixture 把它换成等价的
`aligned`（eikonal 导入也这样做）。eikonal 的单公式页面固定为 1000×842pt
（上边距 200pt、其余 20pt，给 display line box 的 ascent 留空间），避免页面
裁掉宽/高公式；比较脚本把 ink 碰到页边的结果标成
`CLIPPED` 并作为失败。

基准 fixture 在 `\sbox` 里排版并用 `\typeout` 写出 MF2-WIDTH/HEIGHT/DEPTH；
`measure-formulas.lisp` 用 26pt 应用样式量 eikonal 的 `formula-size` 到
`eikonal-metrics.tsv`。比较脚本以 ref-x 的 **TeX 盒宽**缩放（`ref_x_scale`），
报告同时给 `box_width_ratio`/`box_height_ratio`/`box_depth_ratio`/
`box_total_height_ratio` 和保留的 ink bbox 比值。主基准是 10pt（论文正文和
eikonal 10/7/5pt 数学设计的基准）；26pt 的 LaTeX 基准会触发
CMR17/CMMI12 光学字体，只作诊断。

`report.json` 默认写本次命令所选 ids 的结果；`--report FILE` 可另指输出，避免
子集重跑覆盖主报告。

公式 id 为 0 基：`eq-0000` 是第一个 `equation`，`inl-0000` 是第一个 `$...$`。
`extract.py` 同时生成合成的 `ref-x`；`compare.py` 用它的 TeX 盒宽做全局缩放归一化。

## 输出

`output/` 被 git 忽略：

- `manifest.json`：源路径、SHA256、原文/展开后的公式文本、源码行、环境清单、
  `macro_expansions` 与 `approximations`。
- `tex/<id>.tex`：原子层默认字体 fixture；共享 `tex/preamble.tex`。
- `baseline/`：基准 PDF 光栅图。
- `eikonal/<id>.svg`：eikonal 渲染结果。
- `compare/<id>.png`：基准与归一化 eikonal 的并排图。
- `report.json`：box 宽/高/深比、ink 比值、IoU、字体列表和失败项。

数值报告故意同时保留原始尺寸和归一化比值；`ref-x` 的缩放不能掩盖字号本身的问题。
