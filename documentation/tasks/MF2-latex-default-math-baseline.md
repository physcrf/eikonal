# MF2 main_v1.tex 数学公式的 LaTeX 默认字体基准

> 状态：`completed`（待效果确认）（2026-12-19；作者决策已定：CM 默认、MF1 可选
> MnSymbol、数字标定保留、`\text` 跟随宿主、只做 10pt、inline 公式级、AMS/`\mathbb`
> 真轮廓；最终全量重导/重比与离屏 frame 样张已收口：display 142/142、inline
> 2678/2678，0 失败、0 clipping，display IoU median 0.578、inline IoU median
> 0.7707。已知近似与非数学 golden 遗留见 §5/§6）。
> 来源：作者 2026-12-17 要求用 `/home/crf/Projects/gtempo/paper13/draft/main_v1.tex`
> 中的数学公式作基准，调整 eikonal 渲染出的数学公式；并明确基准使用 LaTeX 的默认
> 字体，不使用 main_v1.tex 里的数学字体。
> 范围：公式的字形/符号映射、字体选择、度量与字号、上下标/数学轴、间距、断行与
> 多行/矩阵/对齐布局，以及 main_v1.tex 用到的公式宏。不含论文正文、图、表、引用、
> 颜色修订标记和 equation 编号；页面只作为锚定上下文，不作为调整对象。
> 外部参考：`/home/crf/Projects/gtempo/paper13/draft/main_v1.tex` 及其同目录的
> `main_v1.pdf`。相关：
> [formula-draw.lisp](../../code/math/formula-draw.lisp)、
> [render.lisp](../../code/math/typesetting/render.lisp)、
> [metrics.lisp](../../code/math/metrics.lisp)、
> [cm-metrics.lisp](../../code/math/cm-metrics.lisp)、
> [unicode.lisp](../../code/math/unicode.lisp)、
> [formula.lisp](../../code/math/formula.lisp)、
> [formula-nodes.lisp](../../code/math/formula-nodes.lisp)。

## 0. 一句话

把 main_v1.tex 的公式内容和 pdfLaTeX 默认 Computer Modern 字体的渲染结果作为基准，
建立可重复的公式对比语料，逐项把 eikonal 的公式从“接近 TeX”收敛到可对照的默认
LaTeX 行为；**不把 main_v1.tex 原本的 MnSymbol 数学字体当作目标**。

## 1. 基准口径

### 1.1 字体和构建

- **公式内容来源**：直接取 main_v1.tex 的数学环境/行内数学；不重新录入，也不改用
  改写过的公式。
- **字体目标**：pdfLaTeX 的默认数学字体，即 Computer Modern（CMR/CMMI/CMSY/CMEX，
  以及 amsmath/amssymb/amsfonts 所需的 AMS 字体）。本页不把 LuaLaTeX/XeLaTeX 默认
  得到的 Latin Modern 当作默认基准；两者的字形和度量差异另列。
- **参考字号与光学设计**：主基准固定为 main_v1.tex 正文的 10pt
  （`\DeclareMathSizes{10}{10}{7}{5}`）——这是论文公式的实际字号，也是 eikonal
  数学样式 10/7/5pt 设计的基准。eikonal 的 SVG exporter 目前仍按 26pt 应用样式
  渲染公式（公式内部仍是 10/7/5pt 设计再放大），比较时由 `ref-x` 的 TeX 盒宽
  归一化，因此
  比较的是设计比例/间距/字形，不是绝对字号。曾把 LaTeX 基准也设成 26pt；LaTeX 会
  切到 CMR17/CMMI12 等光学字体，而 eikonal 只有 10pt 设计，于是出现主任务之外的
  光学尺寸差异。26pt 结果保留为诊断，不作 MF2 的通过/失败依据。绝对字号与正文的
  1.2 倍关系、数字的 1.12 标定不在归一化验收内，另在 §5 单列。
- **必须排除的基准字体**：`\usepackage{MnSymbol}`。main_v1.tex 的 MnSymbol 是论文
  的字体选择，不是本任务的数学公式目标。
- 保留会改变公式语义或默认外观的宏包与定义（如 `amsmath`、`amssymb`、`bm`、
  `physics`、论文自己的 `\newcommand`），以便 `\dd`、`\bra`、`\ket`、`\mel`、
  `\mathbb`、`\mathcal`、`\bm`、`\text`、`\mathrm` 等写法按源文件语义进入基准。
  锚定层（尚未做）保留源文件的 `revtex4-2`；原子层用 `standalone` 承载公式，
  只加载默认字体所需的 `amsmath`/`amssymb`/`bm`/`physics` 和论文自己的宏，
  不加载 `tikz`/`changes` 等与公式无关的包；页面自动裁到公式，宽公式不会被
  裁到页边，也让 142 条基准的编译时间可控。standalone 里 display 用
  `$\displaystyle ...$` 表达，`split` 换成等价的 `aligned`（eikonal 导入也这样
  处理）。
- 每个对比单元去掉 `\label`、`\eqref`、`\ref`、`\cite` 等与公式内容无关的交叉引用；
  equation 编号不进入字形/布局数值对比。
- `main_v1.tex` 的字体是 Computer Modern 的 Type1 设计；eikonal 当前有 CM TFM
  度量，但部分字形由 Latin Modern 轮廓/字体替代。**度量相同不等于字形或光学设计
  相同**，两类差异要分别记录。

设计阶段已核实：把 main_v1.tex 复制后仅删除 `\usepackage{MnSymbol}`，在保持
`../figs` 相对路径的临时目录中，`pdflatex` 可以编译出默认字体的参考 PDF。正式
基准仍以本页的公式提取口径和固定构建脚本为准，不直接拿一次整篇编译产物代替。

### 1.2 语料

初始盘点（2026-12-17，去掉源码注释后的粗略计数；正式清单由提取脚本重算）：

- 142 个 `equation` 环境；全部公式语料中嵌套 `gathered` 53 个、`split` 15 个、
  `pmatrix` 6 个、`bmatrix` 3 个、`cases` 2 个、`smallmatrix` 2 个。
- 2678 个 `$...$` 正文行内数学片段（只取 `\begin{document}` 之后，排除导言和
  `tikzpicture` 里的 TikZ 标签；TikZ 的 `\foreach` 变量不是公式宏）。
- 正文代表性宏：`\hat` 65、`\mathcal` 60、`\mathbb` 19、`\mathrm` 202、
  `\bm` 16、`\text` 9、`\ket` 51、`\bra` 3、`\mel` 12、`\dd` 99、
  `\operatorname` 1、`\bigl` 75、`\Big` 34、`\Bigl` 18。

语料分两层：

1. **锚定层**：保留 main_v1.tex 原有导言和公式上下文、只把 MnSymbol 从基准构建中
   去掉，用来确认公式在原论文尺寸、行宽和上下文中没有被孤立提取改变。
2. **原子层**：把 display 公式分别放进只保留公式导言的最小文档中编译，供逐条
   raster/数值 diff；行内公式保留代表性句子上下文，避免把断行行为变成孤立的
   盒子比较。

第一轮以全部 142 个 display 公式为数值覆盖目标；行内公式先按每种环境/宏/符号
覆盖抽样，再扩展到全量。样本必须覆盖 text/script/scriptscript 三种数学样式。

### 1.3 与 MF1 的关系

[MF1](MF1-math-character-scaling.md) 对照的是 main_v1.pdf 的 **MnSymbol** 字符
比例（+ − ± ∓ 的非线性光学缩放等）。MF2 明确反过来取 **LaTeX 默认 CM** 为基准；
两者对 `+ − ± ∓`、运算符号和数字相对高度的结论会不同，不能同时作为同一次验收
的标准。开工前要确定 MF1 的定位：是改为可选的 MnSymbol 字体仿制，还是只保留
其度量方法；MF2 的验收以本页的默认字体基准为准。MF1 的探针和度量方法可以复用，
但不能整套照搬其字体比例常量。

## 2. 待对齐的面

先记录基准与 eikonal 的实际差异，再按影响面修改；不允许用一个全局 `scale` 盖住
字体、间距和布局问题。

1. **字体选择与字形**
   - 字母 CMMI、数字/普通符号 CMR、符号 CMSY、扩展/大运算符 CMEX 的选择是否与
     默认 LaTeX 一致。
   - 当前 eikonal 使用的 Latin Modern 替代字形（如希腊字母、关系符及部分
     fallback）与 CM 默认字形的差异；`\mathcal` 的 cmsy 轮廓、`\bm` 粗体数学、
     AMS 字体和 `\text` 内部字体也要列账。
   - text/script/scriptscript 是否分别使用 10/7/5pt 的真实光学设计，而不是把
     10pt 字体统一缩放。
2. **度量、坐标与字号**
   - 字符宽度/高度/深度、字体 box 与实际墨迹、数学轴、上下标位移、`\hat` 等 accent
     的基线、分数/根号/括号的包围盒。
   - 字母、数字、运算符的字体大小关系按默认 CM 重新核对；MF1 的 MnSymbol
     比例不作为本任务的常量。
3. **数学间距与结构**
   - 二元/关系/标点/普通 atom 的 TeX 间距，运算符与大运算符的 limits，
     `\left`/`\right` 定界符，矩阵列间距、`cases`、`split`/`gathered` 的对齐。
   - 公式宽度与可用行宽、display 居中、行内公式与正文基线的相对位置、长公式
     断行/溢出的处理。
4. **宏和符号覆盖面**
   - 论文使用的 `physics` 宏、自定义宏、`\mathrm`/`\operatorname`/`\text`、重音、
     `\mathcal`/`\mathbb`/`\bm` 等；缺失或映射错误的符号必须清单化。
   - 行内 `$...$` 中的同样构造不能只靠 display 用例通过。

## 3. 工作切片

MF2.1–MF2.5 的实现与验收记录已落地（MF2.5 最终一轮 2026-12-19，待作者效果确认）。
默认一次只推进一个切片，结果写回 §5。

| 切片 | 优先级 | 出口 |
| :--- | :--- | :--- |
| MF2.1 语料、基准与对比探针 | P0 | 固定 main_v1.tex 的路径/内容哈希与提取清单；可重复生成默认字体基准；一条 display 公式和一条行内公式端到端通过 |
| MF2.2 字体、字形与度量 | P1 | 字体清单和 text/script/scriptscript 对照齐；每个已覆盖公式的宽度、高度、深度、基线有报告 |
| MF2.3 间距、断行与布局 | P1 | 关系/二元/大运算符/定界符、矩阵、cases、split/gathered 的空间关系与基准一致 |
| MF2.4 宏、符号与行内覆盖 | P1 | main_v1.tex 用到的公式宏不再静默缺失；行内抽样集覆盖 display 外的构造/上下文 |
| MF2.5 全量验收与回归记录 | P2 | 142 个 display 公式逐条有结果；GUI 证据、SVG 口径与已知回退清单完整 |

## 4. 验收

- 基准构建脚本只需 main_v1.tex 及其同目录依赖（含导言宏和 figures 路径的隔离处理），
  产出的 PDF 经 `pdffonts` 核对不含 MnSymbol；相同输入重复运行得到同样语料清单。
- 提取清单记录 main_v1.tex 的绝对路径、SHA256、提取日期、公式序号/源码行和去标签
  后的公式文本；源文件变更不能悄悄改变基准。
- 全部 142 个 display 公式至少能解析、排版和绘制，不出现 missing-glyph 盒、
  `#`/ASCII 误码或 clipping；不得用跳过失败公式来换绿色。
- 对比报告同时给数值与视觉：宽度、高度、深度、基线/数学轴等按参考 DPI 比较，
  允许的抗锯齿取整误差要写明；重点公式与 `main_v1.pdf`（默认字体版本）并排看图。
  不接受的差异要逐条列为字体/宏支持/引擎限制，而不是整体缩放掩盖。
- 行内覆盖样本至少包含上下标、希腊字母、关系符、重音、`\mathcal`、`\mathbb`、
  `\bm`、`\dd`、`\ket`/`\bra`/`\mel`；不能因公式修复造成正文行高、断行或基线
  回归。
- GUI 变化要有真实窗口或离屏 frame 证据；纯层测量通过不等价于交互完成。SVG/导出
  若共用同一排版引擎，需报告与 GUI 的剩余差异；若不在本任务范围，明确记录
  未覆盖。

## 5. 结果

### 2026-12-17：MF2.1 基准探针跑通

已建工具（输出目录 `dev/tools/math-baseline/output/`，已忽略）：

- [extract.py](../../dev/tools/math-baseline/extract.py)：从 main_v1.tex 提取
  equation 与行内数学，写固定 hash 的 manifest、`formulas.sexp` 和原子层 `.tex`。
- [export-formulas.lisp](../../dev/tools/math-baseline/export-formulas.lisp)：把
  `formulas.sexp` 交给 eikonal 的 LaTeX 导入和 SVG 绘制路径。
- [compare.py](../../dev/tools/math-baseline/compare.py)：用 `pdflatex` 编译默认字体
  基准、600 dpi 光栅化、按 `ref-x` 宽度归一化并输出宽度/高度/IoU/并排图。

源固定为 `/home/crf/Projects/gtempo/paper13/draft/main_v1.tex`，
SHA256 `8197e0e709b3b02b20cd6868f95b3ca49dd69aca5badbf154276ed1d4f20c760`；
提取 142 个 display、2678 个 inline（MF2.1 初版误把导言/TikZ 里的 `$...$` 算成
2771，MF2.4 已修正）；`pdffonts` 检查基准 `ref-x.pdf` 不含 MnSymbol。

命令：

```sh
python3 dev/tools/math-baseline/extract.py
MF2_IDS=eq-0062,inl-0045 sbcl --non-interactive \
  --load dev/tools/math-baseline/export-formulas.lisp
sbcl --non-interactive \
  --load dev/tools/math-baseline/measure-formulas.lisp
python3 dev/tools/math-baseline/compare.py eq-0062 inl-0045
```

端到端结果：导出 3 条（`ref-x`、`eq-0062`、`inl-0045`）失败 0；对比 2 条失败 0。
`ref-x` 盒宽归一化系数（eikonal→基准）为 0.320513。初始差异（盒度量；尚未作为
最终验收阈值）：

| 公式 | 来源行 | 宽度比 | 高度比 | 深度比 | 归一化 IoU |
| :--- | ---: | ---: | ---: | ---: | ---: |
| `eq-0062` `\kappa_G=...` | 1145 | 0.993 | 1.000 | 1.000 | 0.390 |
| `inl-0045` `s_k^\zeta=\pm1` | 307 | 0.991 | 1.000 | 1.000 | 0.490 |

并排图在 `dev/tools/math-baseline/output/compare/`。这是 SVG 路径的探针，不是
GUI 窗口证据；IoU 同时受字形形状和累计间距影响，只作排查指标，后续切片再定
最终阈值。

MF2.1 当时 eikonal 的 LaTeX 导入对 142 个 display 仅有 11 个可解析，两条公式是
那时的可解析样本；宏/环境覆盖由 MF2.4 补齐。MF2.1 的“端到端”指基准/导出/对比
管线可重复运行，不表示公式已经视觉对齐。

### 2026-12-17：MF2.4 导入覆盖（142/142 display、2678/2678 inline）

- `extract.py` 只从 `\begin{document}` 后提取，并排除 `tikzpicture` 里的 TikZ
  标签；行内语料由错误的 2771 修正为 2678。TikZ 的 `\foreach` 变量（`\m`/`\n`/
  `\tx`/`\c`/`\j`）不是公式宏，不再混进语料。
- 新增 [preprocess.py](../../dev/tools/math-baseline/preprocess.py)：展开 main_v1.tex
  自己的 93 个 `\newcommand`，把 `{\rm ...}` 规范为 `{\mathrm{...}}`，给无括号的
  `\mathrm W`/`\mathsf T` 等补组；physics 的 `\dd`/`\ket`/`\bra`/`\mel`/`\Tr` 改为
  eikonal 导入器原生支持，不再由基准层展开。
- 补齐 LaTeX 导入/排版：`gathered`/`split`/`smallmatrix`、`\|`、`\frac12` 这类
  无括号参数按 TeX 单 token 读取、行尾 `0.` 读到 EOF 的 bug；`\bigl`/`\bigr`/
  `\big`/`\Big` 变为独立定界符 noad，`\big@size` 倍数在
  [mlist.lisp](../../code/math/typesetting/mlist.lisp) 里按当前数学样式换算，
  并校准到 TeX 的 12/18/24/30pt 变体。相关测试补在
  [check-latex-import.lisp](../../code/math/tests/check-latex-import.lisp)。
- 运行结果：LaTeX 导入 56 项、math objects 69 项、typesetting 668 项、LaTeX 导出
  96 项、MathML 导出 79 项、Markdown 公式 resolver 14 项、数学字体 12 项全部通过；
  [check-math-latex-main-v1.lisp](../../dev/probes/check-math-latex-main-v1.lisp)
  报告 display 142/142、inline 2678/2678、失败 0；
  [check-math-big-delimiters.lisp](../../dev/probes/check-math-big-delimiters.lisp)
  报告 `\big`/`\Big`/`\bigg`/`\Bigg` 相对普通定界符为 1.2/1.8/2.4/3.0，全部通过。
- 仍有一个显式近似（manifest 的 `approximations` 记录了 ID 和原因）：
  `eq-0063` 的 `\negmedspace` 近似为 `\!`。`\hphantom` 已由 phantom noad 原生
  支持，不再是近似。
- 全量 142 条 display 已逐条完成第一轮光栅对比（见下一小节）；MF2.2（字体/度量）、
  MF2.3（间距/断行）、MF2.5 的 GUI 与最终验收仍未完成。

### 2026-12-18：MF2.5 全量 display 盒度量对比（当前汇总）

142 个 display 全部已能导出 SVG 和编译默认字体基准，导出/对比均 0 失败。主基准
现在固定为 10pt（`\DeclareMathSizes{10}{10}{7}{5}`），eikonal 在 26pt 应用样式下
测量并用 `ref-x` 的 TeX 盒宽缩放。当前 box 结果（尚未定最终阈值；已核对无
ink 触碰页边）：

- 盒宽度比：min 0.942（`eq-0009`）、median 0.998、max 1.027（`eq-0074`）
- 盒高度比：min 0.968（`eq-0051`）、median 1.000、max 1.262（`eq-0013`）
- 盒深度比：min 0.982（`eq-0087`）、median 1.000、max 1.200（`eq-0127`）
- 总高度比（height+depth）：min 0.979、median 1.000、max 1.219（`eq-0013`）
- 归一化 IoU：min 0.082（`eq-0097`）、median 0.309、max 0.623（`eq-0022`）

`\hphantom` 已原生支持，`eq-0063`/`eq-0074`/`eq-0078` 的盒宽比现在分别为
1.001/1.027/0.997。`eq-0064` 的前导零、`\mapsto` 关系间距和
`\mapstochar+\rightarrow` 复合字形已经修正，盒宽比 0.795→0.949，余差来自
`\ket` 的定界符度量和数字 1.12 标定。新的宽度低位是 `eq-0129`（0.866，4×4
pmatrix 的数字元），与数字 1.12 标定和矩阵度量有关。`eq-0062` 的盒宽/高/深都约
1.0，IoU 0.390，说明剩余的视觉差异主要来自字形（Latin Modern vs CM），不是间距。
gathered/split 的高度、深度和总高度中位数现在都是 1.0；剩余 height 高位主要集中
在重音/上标组合、`\prod` 和矩阵/跨行用例，见下一小节。

此前把 LaTeX 基准也设为 26pt 的全量墨迹对比（宽度中位数 1.118、高度 1.095、
IoU 0.064）会把 CMR17/CMMI12 光学设计差异混入主度量，已归档到
`.scratch/mf2-26pt-report.json`，不再作为主验收。

对比前发现过两类取景错误并已修掉：A4 baseline 会裁宽公式，eikonal 的
1000×500 页面会裁高公式，早期 64/49 条结果因此无效。现在 baseline 用
`standalone` + 最小数学导言，eikonal 用 1000×842（上边距 200pt），比较脚本把
ink 碰到页边视为失败；本次 142 条的 `baseline_clipped`/`eikonal_clipped`
均为 false。之前 article/A4 的 benchmark 还会被 `\textwidth` 挤压公式间距
（`eq-0062` 在 article 下 395.4pt，standalone 的自然宽 408.96pt），所以最终
基线以 standalone 的自然排版宽度为准；MF2.1 小节里两条样例的数值已用这一版
基准重跑。

这说明当前主要问题不是单一全局字号，而是高度/基线、字形形状和累计间距的混合差异；
下一步应由 MF2.2/MF2.3 按字类和构造拆分，而不能继续整体缩放。完整数值见
`dev/tools/math-baseline/output/report.json`，并排图在
`dev/tools/math-baseline/output/compare/`。本轮仍只有 SVG 路径，不含 GUI 窗口与
2678 条行内公式的对比，因此不是 MF2.5 的最终验收。

### 2026-12-18：MF2.2/MF2.3 度量诊断（切片未完成）

在 10pt 设计和盒度量下，简单构造已经对齐：`x`、`x+x`、`x=x`、`\sum_k`、
`\sum_k x`、`\hat{x}`、`\mathrm{Re}`、`\alpha+\beta`、`\left(x\right)` 的盒
宽/高/深与基准在 1% 内一致；`x+1`、`\frac{1}{2}`、`x^{2}` 则系统性偏小约
1.5–6.7%，来源是数字 family 的 `*math-digit-scale* = 1.12` 相对
`*math-x-height-scale* = 1.2` 的预缩放（1.12/1.2 ≈ 0.933）。这既是 MF2.2 的
“字体/字号”问题，也是与旧“数字按正文数字等高”约定的直接冲突；在作者决定
是否保留正文数字标定之前，不能单方面改常量。

### 2026-12-18：MF2.3 `\tfrac`/`\dfrac` 修正与全量复测

- 导入器现在把 `\tfrac` 变成 `(style :text (frac ...))`，把 `\dfrac` 变成
  `(style :display (frac ...))`；此前三者都落到普通 `frac`，display 公式里的
  `\tfrac` 被错误放大成 display 分式。新增两条导入测试，计数 53。
- 10pt 盒度量验证：`\tfrac{a}{b}` 在 eikonal 除以 1.2 的 x-height 缩放后为
  6.738/6.951/3.448，与基准 6.738/6.951/3.448 完全一致；`\tfrac{1}{2}` 的
  宽度/高度 4% 差异仍来自数字 1.12 标定，depth 一致。`\dfrac` 的 display 行为
  也保留。
- 全量复测 142 条仍 0 失败、无 clipping。`eq-0088` 的盒高/深比从
  1.479/1.960 降到 0.984/1.000，IoU 从 0.121 升到 0.451；该轮最差高度是
  `eq-0053`（当时 1.299/1.417，gathered），随后阵列基线修正把它降到
  1.129/1.181（见下一小节）。盒宽度/高度中位数见上一小节。
- 简单 `\bigl(x\bigr)`/`\Bigl(x\Bigr)` 的盒高度在 10pt 已精确一致，所以这一层的
  剩余高度问题不在大定界符本身；阵列垂直间距在下一小节修正。

### 2026-12-18：MF2.3 阵列基线间距修正

- `array*` 新增可选属性 `:vertical :baseline` / `:jot`。baseline 模式：
  - 每行加 strut（0.85 quad 高、0.35 quad 深）；
  - 行间用 TeX 基线规则：`max(1.2 quad - depth - height, 0.1 quad) + jot`；
  - gathered/split/aligned 使用 `jot = 0.3 quad`（amsmath 的 `\jot`），并去掉
    历史 `:pad` 模式的外侧水平/垂直 padding。矩阵/`cases` 也已改为 baseline：
  textstyle cells、AMS 列间距/行距，见后面的矩阵小节。
- 10pt 验证：gathered `a\\b` 的盒为 16/11pt，与 LaTeX 的 16/11 完全一致；
  `\frac{a}{b}`/`\sum_k` 等单行/多行盒也与基准一致（数字项仍受 1.12 标定影响）。
  split 的 14 条与 gathered 的 50 条在 142 条全量对比中高度/深度/总高度中位数
  均为 1.000，盒宽中位数分别为 0.997/0.998。
- 历史剩余分组差异（已按后面的矩阵小节处理）：`pmatrix` 6 条的 H/D/W 中位数
  从 1.059/1.073/0.949 改为 1.011/1.014/0.981；`cases` 两条现在 H/D 约
  1.09/1.11，仍受 brace/arraystretch 影响。当前 142 条盒宽/高/深中位数
  为 0.998/1.000/1.000，IoU 中位数 0.309。

### 2026-12-18：MF2.2 重音/字形诊断

- 10pt 简单构造 `\hat{d}`、`\hat{d}^{\dagger}`、`\bar{a}`、`e^{\bar a}`、
  `\prod_k`、`\prod_{\zeta,j}`、`\Big[x\Big]` 的盒度量与基准一致（数字项仍
  受 1.12 标定影响）。普通非重音底数的双脚本 `x^{\mathrm{G}}_{\mathrm{B}}`
  也一致。
- 重音底数带双脚本的 source wrapper 问题已修（见下一小节）：mlist pass 把
  wrapper 上的脚本移到内层 accent noad，`\hat{H}^{\mathrm{G}}_{\mathrm{B}}`
  的盒高从 11.783 回到 9.472，源树和点击路径不变。
- `\langle`/`\rangle` 的普通符号现在映射到 CM cmsy 小号字形（family 2 code
  104/105），并带 `:open`/`:close` 类；简单盒度量已精确回到基准
  3.889/7.5/2.5。之前宽 5.0/高 6.944/深 0 是 Unicode fallback 的度量。
- 重音/脚本 source wrapper 修复后，`eq-0047`/`eq-0054`/`eq-0068`/`eq-0075`
  高度都回到 1.000，`eq-0121` 高度从 1.2385 回到 1.015。剩余高度 outliers
  主要是矩阵/`cases` 和组合内容（`eq-0013` 等）。`\bm` 的盒度量已经修复，
  简单 `\prod` limits 与 `\Big` 已对齐。

### 2026-12-18：MF2.4 `\hphantom` 原生支持

- 新增 `math-hphantom` 节点与 `:phantom` noad：保留内容的 **width**，把
  height/depth 置 0（与 LaTeX `\hphantom` 一致；`\phantom` 才保留完整三维盒），
  绘制层遇到 phantom ink 直接跳过。内容节点和 source 路径仍留在树里，因此不是
  把 `\hphantom` 从语义上删掉。
- 导入器把 `\hphantom` 当普通 wrapper；`preprocess.py` 不再丢弃它。LaTeX 导出
  仍写 `\hphantom{...}`，MathML 导出为 `<mphantom>`。manifest 的
  `approximations` 现在只剩 `eq-0063` 的 `\negmedspace`。
- 全新验证：`\hphantom{\frac{1}{2}}` 的 eikonal 盒为宽 8.480、高/深 0/0（除以
  1.2 后的宽度差来自数字 1.12 标定）；全量复测 142 条 0 失败、无 clipping，
  `eq-0074` 的盒宽比从 0.651 升到 1.027，盒高/深保持 1.0；`eq-0063`/`eq-0078`
  的盒宽为 1.001/0.997。整体盒宽中位数 0.999，高/深/总高中位数均为 1.000，
  IoU 中位数 0.258。剩余宽度问题见下一小节。

### 2026-12-18：MF2.2/MF2.3 前导零、关系类与数字格式

- LaTeX 导入把前导零整数串（`00`、`01` 等）读成逐位 digit 序列，而不是整数 0。
  这修复了 `|00>`/`\ket{01}`/`U_{00}` 等标签丢位的问题；`eq-0064` 盒宽比
  0.795→0.842，`eq-0094`/`eq-0095`/`eq-0127`/`eq-0128` 的宽度也随之回到 1.0
  附近。新增前导零导入测试，LaTeX import 计数 55。
- `\mapsto`、`\longmapsto`、`\Longleftrightarrow`、`\lesssim`、`\gtrsim` 补进
  `*fallback-classes*` 为 `:rel`，关系间距恢复。随后 `\mapsto` 改为
  `\mapstochar+\rightarrow` 的 CM 复合字形（整个 atom 仍为 `:rel`），
  `eq-0064` 盒宽比 0.842→0.949，IoU 0.103→0.161。
- 仍然存在的数字/字形差距：`\lesssim`/`\gtrsim` 等仍是 LM Math fallback，
  `\bm` 粗体度量另见后面的诊断。带尾随零小数的文本保留见下一小节。
  该轮结束时 142 条 display 盒宽/高/深中位数为 1.000/1.000/1.000，IoU 0.258。

### 2026-12-18：MF2.2 CM 角度括号字形

- 普通 `\langle`/`\rangle` 不再走 Unicode fallback，改为 `*extra-symbols*` 的
  CM cmsy 小号字形（family 2 code 104/105），class 分别为 `:open`/`:close`。
  简单盒度量精确回到基准 3.889/7.5/2.5。
- 全量复测 142 条 0 失败、无 clipping。当前盒宽中位数 0.998、盒高/深/总高中位数
  均为 1.000、IoU 中位数 0.262；`eq-0075` 宽度 1.0，`eq-0121` 宽度 0.9056。
  角度括号不再用更宽 fallback 抵消其他偏窄字形后，整体宽度中位数略低于 1.0；
  剩余宽度低位仍是 `eq-0129`（0.866，数字矩阵）。

### 2026-12-18：MF2.2 尾随零小数文本

- `%parse-number` 现在比较源文本与解析后数字的 `princ-to-string`；不同时
  （`4.30`、`1.00`、`0.070` 等），返回逐位 digit + `.` 的序列，而不是丢失
  尾随零的 Lisp 数值。前导零整数沿用同一原则。新增导入测试，计数 56。
- 行内抽样 `inl-1018`（含 `4.30`）的盒宽/高/深比为 0.887/0.978/1.000，
  IoU 0.375；剩余宽度主要是数字 1.12 标定（数字族预先缩小），不是尾随零丢失。
  当前 display 142 条结果不受影响。

### 2026-12-18：MF2.2 长箭头与 `\bm` 粗体诊断

- `\longmapsto`/`\longrightarrow`/`\Longleftrightarrow` 加入 composite 表：
  `longmapsto = mapstochar+relbar+joinrel+rightarrow`、
  `Longleftrightarrow = Leftarrow+joinrel+Rightarrow`；composite 组件支持
  `(:kern -109226)` 表示 `\joinrel`（-3mu），整个 atom class 为 `:rel`。
- 简单宽度验证精确：`a\longmapsto b` 31.244pt、`a\Longleftrightarrow b`
  33.466pt 与基准一致。全量 `eq-0051` 宽度 0.915→0.993、IoU 0.095→0.457；
  `eq-0101` 宽度 0.955→1.001、IoU 0.202→0.383。
- 随后 `\relbar` 的 `\smash-` 在下一小节补上；`a\longmapsto b` 的 depth
  从 1.0 回到 0。`eq-0051` 的 height 比 0.9675 仍来自组合里的其他内容。
- **`\bm` 粗体度量是明显更大的 MF2.2 缺口**（下一小节已修）：简单对比
  `\bm{\beta}` 的 eikonal 盒（除以 1.2）为 5.0/6.944/0，基准 6.937/6.944/1.944；
  `\bm{\Psi}` 为 5.0 对 8.944。`math-alphabet` 的 `b-*` 名走 FreeSerif/Unicode
  fallback，不是 CM bold math 字体；4 条 display 直接使用 `\bm`，另有
  `\bvec`/`\nambu` 等论文宏展开后也走这条路径。

### 2026-12-18：MF2.2 `\bm` 粗体度量改为 CMMIB/CMBX

- 生成器 `dev/tools/generate-cm-metrics.py` 现在额外从 CMMIB10/7/5 和
  CMBX10/7/5 的 TFM 生成 `*CMMIB-METRICS*`/`*CMBX-METRICS*`；它们只是度量
  来源，不新增字体 family。
- `INSTALL-UNICODE-GLYPHS` 对 `b-*` 名字使用这些度量：字母/小写希腊走 bold
  italic（CMMIB），大写希腊/直立粗体/数字走 bold upright（CMBX）；字形轮廓
  仍由 Latin Modern Math 的 Unicode fallback 绘制。
- 简单盒度量精确：`\bm{\beta}` 6.937/6.944/1.944、`\bm{\Psi}`
  8.944/6.861/0、`\hat{\bm{\Psi}}_a` 13.782/9.500/1.500，全部与基准一致。
- 全量复测 142 条 0 失败、无 clipping：`eq-0121` 宽度 0.906→1.008、
  IoU 0.128→0.413；`eq-0021`/`eq-0025` 宽度 0.982/0.986。当前盒宽/高/深/
  总高中位数均为 1.000，IoU 中位数 0.276。
- 仍未处理：`\bm` 的**字形轮廓**仍是 LM Math bold，不是 CMMIB/CMBX 的
  Type 1 轮廓；`*symbols*` 里缺名的部分大写希腊 `b-*` 名字仍走常量 fallback；
  `eq-0121` 的高度比 1.2385 是重音/脚本 wrapper，不是粗体度量。

### 2026-12-18：MF2.2 `\relbar` 的 `\smash-`

- 给 noad 增加 `n-smash` 标志，并在 math-list 的字符分支把该字符包进
  height/depth 为 0 的 char-box（保留 ink 和 width）；composite 表新增
  `(:smash class family code)` 组件。`longmapsto`/`longrightarrow` 的 relbar
  改用它。
- 简单 `a\longmapsto b` 的盒深从 1.0 回到 0，宽/高仍与基准一致；142 条
  display 仍 0 失败、无 clipping，盒宽/高/深/总高中位数均为 1.000，IoU
  中位数 0.276。`eq-0051` 的 depth 已对齐，height 0.9675 是组合内容。

### 2026-12-18：MF2.2 重音 source wrapper 的脚本下沉

- mlist pass 增加 `ABSORB-ACCENT-SCRIPTS`：识别以 ORD source wrapper 包住的
  accent noad 链，把 wrapper 上的 sup/sub 字段移到最内层 accent，再让
  `make-math-accent` 执行 TeX 的 script-swap。只改排版时的字段，公式树和
  `n-source` 不变，因此点击/源路径保留。
- 简单 `\hat{H}^{\mathrm{G}}_{\mathrm{B}}` 的盒高从 11.783 回到基准
  9.472；全量 `eq-0075`/`eq-0054`/`eq-0047`/`eq-0068` 的高度都回到 1.000，
  `eq-0121` 高度 1.2385→1.015、IoU 0.413→0.421，`eq-0075` IoU 0.393。
- 全量 142 条 0 失败、无 clipping：盒宽中位数 0.998、盒高/深/总高中位数
  均为 1.000、IoU 中位数 0.302（min 0.082，`eq-0097`）。重音高度 outlier
  已消掉，剩余高度高位是矩阵/组合内容（`eq-0013` 等）。
- `check-formula-source-boxes` 85 项、`check-math-latex-main-v1` 142/2678
  均通过；typesetting 668 项通过。

### 2026-12-18：MF2.3 矩阵/`cases` 改为 baseline 布局

- `math-matrix` 的 cells 改为 `:cell-style :inline`（AMS array 的 `\textstyle`）、
  `:colsep 1.0`（LaTeX array 两列之间约 2·`\arraycolsep`）、
  `:vertical :baseline :jot 0`；`cases` 用 `:cell-style :inline`、`\arraystretch`
  1.2 的 `:vertical :cases`（strut 1.02/0.42）、`:colsep 1.0`。
- 简单 pmatrix `a&b\\c&d` 的宽/高/深为 35.213/14.500/9.500，与基准
  35.213/14.500/9.500 一致；带分数的矩阵高度也从 23.5 回到 14.5。
- 分组中位数：`pmatrix` W/H/D 0.981/1.011/1.014（原 0.949/1.059/1.073），
  `bmatrix` 0.989/1.000/1.000，`cases` 0.997/1.088/1.109（原 1.09–1.19）。
  `eq-0129` 宽度 0.866→0.947、H/D 回到 1.000；`eq-0033` H/D 回到 1.000。
- 全量 142 条 0 失败、无 clipping：盒宽中位数 0.998、盒高/深/总高中位数均
  1.000、IoU 中位数 0.309；宽度低位已从 0.866 收窄到 `eq-0129` 的 0.947。
- `cases` 仍高约 8–11%，主要来自 brace/arraystretch 的定界符度量；`eq-0085`
  的 H/D 1.053/1.081 仍在。

### 2026-12-18：MF2.5 行内全量验证（首轮完成）

- 2678 条 inline 的 SVG 导出与基准/数值对比已完成：0 失败、0 clipping。首轮结果
  保存在 `.scratch/mf2-inline-report-before-limits.json`；display 的 `report.json`
  未被覆盖。
- 首轮统计：盒宽 min 0.833（`inl-2288`）、median 0.994、max 1.399
  （`inl-0725`）；盒高 min 0.652（`inl-2273`）、median 1.000、max 2.461
  （`inl-0278`）；盒深 min 0.000（`inl-0104`）、median 1.000、max 5.019
  （`inl-1646`）；IoU min 0.022（`inl-0278`）、median 0.514、max 0.966
  （`inl-0078`）。
- 首轮 worst 主要指向：上/下标里的 `\sum`/`\max` 使用了 display limits
  （`inl-0278`/`inl-1646`/`inl-2288`/`inl-2273`/`inl-0421`）、`\lesssim`
  fallback（`inl-0104`）、`\|...\|` 双竖线宽度（`inl-0725`/`inl-0727`）。
- 新增 `dev/tools/math-baseline/summarize.py`，按 report 输出 min/median/max、
  worst IoU、failure/clipping 列表；已在 display report 上自测：
  `142/0 失败/0 clipping, width 0.947–1.027 median 0.998, height 0.968–1.262
  median 1.000, IoU 0.082–0.623 median 0.309`。
- 顺带修复 `compare.py` 只能单进程逐条编译的问题：新增 `--jobs N`，用
  ProcessPoolExecutor 并行；已在 `inl-0000`/`inl-0001` 上验证。全量 inline
  compare 已用 32 workers 完成。

### 2026-12-18：MF2.3 上下标里的 `\sum`/`\max` 用 displaylimits

- `make-op` 现在只在 display style 构造 above/below limits；`:op` 分支在
  text/script 不直接跳 `check-dimensions`，而是落到 `check-scripts`，让
  `\sum`/`\max` 的上下标成为 side scripts（TeX 的 `\displaylimits`）。
- 针对性验证：`inl-1646` 深度比 5.019→1.000、宽度 0.947→1.016、IoU
  0.364→0.491；`inl-0278` 高度 2.461→1.272、宽度 0.889→1.015、IoU
  0.022→0.200；`inl-2288` 宽度 0.833→1.012、IoU 0.071→0.404；`inl-0421`
  深度 3.754→1.315、IoU 0.057→0.458。
- display 142 条复测仍 0 失败、0 clipping，宽/高/深/总高中位数仍
  0.998/1.000/1.000，IoU 中位数 0.309。修后 inline 全量重跑结果：
  2678 条 0 失败、0 clipping；宽度 min 0.871（`inl-1328`）、median 0.996、
  max 1.399；高度 min 0.652（`inl-2273`）、median 1.000、max 1.443
  （`inl-0294`）；深度 min 0.000（`inl-0104`）、median 1.000、max 2.600
  （`inl-0935`）；IoU min 0.069（`inl-0727`）、median 0.516、max 0.966。

### 2026-12-18：MF2.2 `\|`/`\Vert` 不再显示成字面 “vert”

- `\|` 导入器解析成符号名 `Vert`，但 *SYMBOLS* 里没有普通 `Vert`，于是落进
  `text-noads`，渲染成字面 “vert”。在 `*extra-symbols*` 补上 `Vert`（cmsy
  2/107）、`vert`（2/106）和 `|`（2/106），都按 mathord。
- 验证：`inl-0725` 宽度 1.399→0.928、IoU 0.098→0.263；`inl-0727` 宽度
  1.181→0.965、IoU 0.069→0.229。display 语料没有 `\|`，不受影响；inline 全量
  在补 `Vert` 后复测：2678 条 0 失败、0 clipping；宽度 min 0.871
  （`inl-1328`）、median 0.996、max 1.154（`inl-0800`）；高度 min 0.652
  （`inl-2273`）、median 1.000、max 1.443；深度 min 0.000、median 1.000、
  max 2.600（`inl-0935`）；IoU min 0.102（`inl-0935`）、median 0.516、
  max 0.966。

### 2026-12-18：MF2.2 physics `\mel` 与普通 `\{`/`\}` 的节点形状

- `\mel` 原先是一个 `delim` 包住 bra/operator/ket，角度括号会跟着中间的
  `\hat O` 长大；physics 的写法是把中间 operator smash、角度括号只跟 bra/ket。
  现在改成普通 langle/rangle + 两个 `\mid`，`inl-0935` 宽度 1.124→0.965、
  高度 1.214→1.000、深度 2.600→1.000、IoU 0.102→0.218。这是针对论文短
  bra/ket 的近似；长 bra/ket 的自动放大仍需通用 smash/vphantom。
- 普通 `\{`/`\}` 以前走 `ldelim` 字面字符；改为 lbrace/rbrace 普通符号。
  `*extra-symbols*` 同时补上 lbrace/rbrace（cmsy 2/102/103）。`inl-1761`
  目前 IoU 0.118 未变，主要剩 LM Math brace 轮廓与 CM 的差异。
- display 142 条复测：宽度 min 0.942（`eq-0009`）、median 0.998，高度/深度/
  总高中位数仍 1.000，IoU 中位数 0.309。`eq-0009` 等 `\mel` 公式的高度已对齐，
  宽度余差来自短 bra/ket 的普通角度括号近似。
- 补 `\mel`/brace 后的 inline 全量：2678 条 0 失败、0 clipping；宽度 min 0.871
  （`inl-1328`）、median 0.995、max 1.154（`inl-0800`）；高度 min 0.652
  （`inl-2273`）、median 1.000、max 1.443；深度 max 2.376（`inl-1666`）；
  IoU min 0.112（`inl-2273`）、median 0.516、max 0.966。

### 2026-12-18：MF2.3 `smallmatrix` 用 scriptstyle cells

- `smallmatrix` 以前复用 `matrix` 节点；matrix 改为 AMS textstyle cells 后，inline
  的 smallmatrix 也被放大。导入器改为 `style :script` 包一个
  `array* :cell-style :display :vertical :baseline :jot 0`，让 cells 继承 script
  style；对应导入测试同步改为 `array*` 节点。
- `inl-0800` 宽度 1.154→0.976、高度 1.178→1.063、深度 1.602→1.384、IoU
  0.142→0.195；`inl-1666` 宽度 1.106→0.959、高度 1.394→1.327、深度
  2.376→2.216、IoU 0.168→0.304。剩余 H/D 主要来自 smallmatrix 的
  `\baselineskip6\ex@` 与 `\bigl(` 定界符，尚未逐项校准。
- 修 smallmatrix 后的 inline 全量：2678 条 0 失败、0 clipping；宽度 min 0.871
  （`inl-1328`）、median 0.995、max 1.087（`inl-0599`）；高度 min 0.652
  （`inl-2273`）、median 1.000、max 1.443；深度 max 2.216（`inl-1666`）；
  IoU min 0.113（`inl-2273`）、median 0.516、max 0.966。

### 2026-12-18：MF2.2 `\neq` = `=` + 组合 `\not`

- TeX 的 `\neq` 是 `\not=`；eikonal 原先落进 U+2260 的 Unicode fallback。
  cmsy 54 的轮廓在 `*CMSY-GLYPH-UNICODE*`/`*CMSY-GLYPH-NAMES*` 里缺失，补为
  `uni0338`（combining long solidus）。
- LM Math 的 U+0338 是**组合前一字**的斜线，不能按 CM 的 `\not` 顺序放在 `=`
  前；composite 改为 `=` (cmr 61) + `\not` (cmsy 54)，零宽 `\not` 叠在前面的
  `=` 上，与基准的 `\not=` 形状一致。
- `inl-2287` 宽度 0.912→1.017、IoU 0.154→0.494；其余 3 条 inline `\neq`
  (`inl-0049`/`inl-0852`/`inl-0853`) 随 inline 全量复测。display 无语料含
  `\neq`。
- 修 `\neq` 后的 inline 全量：2678 条 0 失败、0 clipping；宽度 min 0.884
  （`inl-0534`）、median 0.996、max 1.087（`inl-0599`）；高度 min 0.652
  （`inl-2273`）、median 1.000、max 1.443；深度 max 2.216（`inl-1666`）；
  IoU min 0.113（`inl-2273`）、median 0.517、max 0.966。

### 2026-12-18：MF2.2 `\iint`/`\iiint` 多字形用负的字形间距

- 脚本挂载点实验（合成一个 op noad）没有改善，已回退；脚本挂最后一个 glyph
  与 TeX 的 side script 位置一致。
- 真正的差距是两个 `:op` glyph 之间走 Op-Op thin；amsmath 的
  `\iint = \int\!\!\!\int` 用负间距。`BIG-OPERATOR-NOADS` 现在对
  `multiplicity > 1` 在相邻 glyph 之间插入 `-327678` sp（三个 `\!` = -9mu）的
  kern。
- 验证：`inl-0961` 宽度 1.030→0.991、IoU 0.126→0.304；`inl-1000` 宽度
  1.030→0.988、IoU 0.129→0.395。display 无 `\iint`/`\iiint`，不受影响。
- 修 `\iint` 后的 inline 全量：2678 条 0 失败、0 clipping；宽度 min 0.884
  （`inl-0534`）、median 0.995、max 1.087（`inl-0599`）；高度 min 0.652
  （`inl-2273`）、median 1.000、max 1.443；深度 max 2.216（`inl-1666`）；
  IoU min 0.113（`inl-2273`）、median 0.517、max 0.966。`inl-0961`/`inl-1000`
  已退出 worst 前列。

### 2026-12-18：inline `\sum`/`\sqrt` 简单式与复合式诊断

- 简单式精确对齐：`\sum_{jk}s_j\Delta_{jk}s_k` 宽/高/深 56.332/7.500/4.361、
  `\sqrt{x}` 14.049/8.003/2.397，均与基准一致。
- 复合式暴露两类问题：
  - `\exp[\sum_{jk}s_j\Delta_{jk}s_k]` 的差异是 physics 的 `\exp` 自动定界符
    语义（下一小节已修）。
  - `\sqrt{\epsilon^2+|\Delta|^2}` 基准 9.35/3.05，eikonal 为 13.22/5.18；
    `\sqrt{x}`/`\sqrt{x^2}` 都已对齐；进一步定位为 tall-base superscript 高度
    （见下一小节）。

### 2026-12-18：physics `\exp` 的自动定界符

- physics 把 `\exp` 重定义成 `\opbraces{\exponential}`：`\exp[...]`/`\exp(...)`
  的普通括号会被自动放大成 `\left...\right`。eikonal 之前把 `\exp` 当普通
  operator，`[...]` 保持普通大小。
- 导入器对 `\exp` 现在会检查紧随其后的普通 `[...]`/`(...)`，把内容解析成
  `delim`；`\exp\Big[...]`、`\exp\left[...` 这类显式尺寸保持原样（下一个 token
  是命令而不是裸定界符）。
- 验证：`\exp[\sum_{jk}s_j\Delta_{jk}s_k]` 的 10pt 盒从高/深 7.5/5.23 变为
  11.5/6.5，宽度 77.17→81.05，与基准 11.5/6.5/81.05 一致；`\exp(\sum...)`
  也与基准 83.554 一致。`inl-2273` 宽/高/深比都变成 1.000，IoU
  0.112→0.558。
- 修 `\exp` 后的 inline 全量：2678 条 0 失败、0 clipping；宽度 min 0.884
  （`inl-0534`）、median 0.996、max 1.087（`inl-0599`）；高度 min 0.782
  （`inl-1029`）、median 1.000、max 1.443；深度 max 2.216（`inl-1666`）；
  IoU min 0.118（`inl-1761`）、median 0.517、max 0.966。

### 2026-12-18：`\sqrt{\epsilon^2+|\Delta|^2}` 的高度根因

- baseline `|\Delta|^2` 的 10pt 盒为 H/D 8.140/2.5，eikonal 为 9.238/2.5；
  `|\Delta|` 本身两边都是 7.5/2.5。即 eikonal 把 `^2` 挂在 7.5 高的竖线上时
  superscript 抬得比基准高约 1.1pt。
- 这个被抬高的 content 触发 radical 变体跳档：baseline 的
  `\sqrt{\epsilon^2+|\Delta|^2}` 为 9.35/3.05，eikonal 为 13.22/5.18；
  `\sqrt{x^2}` 两边接近（9.4 vs 9.55）。根因在 tall-base 的 superscript 定位，
  不是 radical 选择阈值本身。
- 进一步对照：baseline `x^2` 和 `|\Delta|^2` 的顶端都是 8.140；eikonal
  `x^2` 为 7.839（略低），`|\Delta|^2` 为 9.238（偏高）。推算 superscript
  digit 高度：`x^2` 的 `2` 约 4.21（script），`|\Delta|^2` 的 `2` 约 5.60
  （text size）。`|` 是 math-symbol/source-wrapper 的非 char base，脚本的字号和
  样式与普通 char base 不一致。下一步应让 wrapped math-symbol base 的
  superscript 保持 script size，而不是继续调 radical 阈值。

### 2026-12-18：char source-wrapper 的脚本换位

- `accent-script-target` 原来只把 source-wrapper 上的脚本移到 accent，现也识别
  普通 char base：`|`、`x` 等被 source-wrapper 包住时，脚本先移到内层 char
  noad 上再排版，点击路径不变。
- 结果：`|\Delta|^2` 的 superscript digit 从 text size 回到 script size，
  10pt 高度 9.238→7.839，与 `x^2` 一致。
- `\sqrt{\epsilon^2+|\Delta|^2}` 变为 9.35/3.05，与基准一致；`inl-2161` 的
  宽/高/深比 0.994/1.000/1.000，IoU 0.144→0.563。
- `x^2` 本身仍略低于基准（7.839 vs 8.140），来自数字 family 的 1.12/1.2
  预缩放，不是本次脚本 bug。
- 修 char wrapper 后的 inline 全量：2678 条 0 失败、0 clipping；宽度 min 0.884
  （`inl-0534`）、median 0.994、max 1.087（`inl-0599`）；高度 min 0.782
  （`inl-1029`）、median 1.000、max 1.443；深度 max 2.216（`inl-1666`）；
  IoU min 0.123（`inl-1761`）、median 0.528、max 0.966。

### 2026-12-18：`inl-1463` 的 `\langle...\rangle` 高度

- `\bar b_j` 简单式两边完全一致（8.317/2.861），问题不在 accent。
- `\langle s|S_j|s'\rangle` 基准 H/D 7.518/2.861，eikonal 9.185/2.861；
  `\sum_{ss'}\langle s|S_j|s'\rangle` 基准 7.518/3.0，eikonal 9.185/4.111。
- 即 eikonal 的 `\langle`/`\rangle`（或组内 prime/bar）多出约 1.7pt 高度，
  需要单独查 angle bracket 的 metrics/prime 位置。

### 2026-12-18：prime 的 script style

- TeX 把 `'` 放在 superscript style；eikonal 的 `PRIME-MARK-FIELD` 之前强制
  把 prime mark 包在 `STYLED ... :text` 上，导致 `s'` 高了约 1.7pt。
- 现在改成 `:script`。`s'` 的 10pt H/宽从 9.185/7.938 变为 7.518/7.493，
  与基准 7.518/7.493 一致；`\langle s|S_j|s'\rangle` 的高度也回到 7.518。
- `inl-1463` 的 H 比 1.443→1.266、IoU 0.162→0.206；剩余的 H 差在 `\sum`
  一侧，不在 `\langle...\rangle` 组。
- 修 prime 后的 inline 全量：2678 条 0 失败、0 clipping；宽度 min 0.884
  （`inl-0534`）、median 0.994、max 1.087（`inl-0599`）；高度 min 0.782
  （`inl-1029`）、median 1.000、max 1.327（`inl-1666`）；深度 max 2.216
  （`inl-1666`）；IoU min 0.123（`inl-1761`）、median 0.529、max 0.966。
  `inl-1463` 已退出 worst 前 12。

### 2026-12-18：`inl-1666` 的 `smallmatrix` 高度

- `inl-1666` 的实际源是
  `\Delta=\bigl(\begin{smallmatrix}0&d\\-d&0\end{smallmatrix}\bigr)`，不是
  pmatrix。简单 pmatrix 与基准完全一致（14.5/9.5），`\bigl(...\bigr)` 也一致。
- 单独 smallmatrix：基准 H/D 8.528/3.528，eikonal 11.317/7.817。外层的
  `\bigl(` 本身是 8.5/3.5，所以问题在 smallmatrix 的网格高度/垂直位置。
- 试过 `:vertical :pad`：变成 13.217/9.017（更差）且导入测试失败；已回退到
  `:baseline`。下一步应按 AMS smallmatrix 的 script baselineskip/垂直居中检查
  `layout-grid` 的 rowsep/strut，而不是改 cell 字体。
- 又试过 `:rowsep 0`：smallmatrix 的 H/D 完全不变（13.58/9.38 raw），且导入
  测试失败；已回退。说明 rowsep 不是高度来源。
- 目前更像是 `:baseline` 的垂直 strut/interline glue 取了外层 text style：cells
  的宽度比（0.897）符合 script，但高度 ratio 1.327 仍像 text 行距。下一步要在
  `LAYOUT-GRID` 里核对 smallmatrix 的行距 style，而不是继续调 rowsep/cell。
- 读 `LAYOUT-GRID`：`:baseline` 用 strut-height 0.85 quad、strut-depth 0.35
  quad、baseline-skip 1.2 quad、line-skip 0.1 quad，全部取当前 style 的 quad；
  `:rowsep` 在 baseline 模式不参与行间距（所以 `:rowsep 0` 无效）。smallmatrix
  的宽度符合 script 但高度不符合，下一步需要一个 smallmatrix 专用的
  row-skip/strut（AMS smallmatrix 的 baselineskip 比普通 matrix 小），或在
  `STYLE :script` 进入 `LAYOUT-GRID` 时确认 `cur-param quad` 已切到 script。
- 已确认 `MLIST-TO-HLIST` 的 `:style` 分支会在处理 matrix 之前设置
  `*cur-style*`，所以 `LAYOUT-GRID` 的 quad 确实是 script；剩余差异来自
  `:baseline` 的 strut（0.85/0.35 quad）和 baseline-skip（1.2 quad）本身，
  与 AMS smallmatrix 的 `\baselineskip6\ex@` 不同。下一步需给 `array*` 加
  smallmatrix 专用的 baseline-skip/strut，而不是再改 style 传播。
- 用 pdflatex 探针确认 AMS 的 `\ex@` 在 10pt 数学里是 **1.0pt**（不是 1ex
  的 4.3pt），所以 smallmatrix 的 `\baselineskip6\ex@` = **6pt**、
  `\lineskip1.5\ex@` = **1.5pt**；普通 matrix 是 12pt。eikonal 的
  `LAYOUT-GRID` 对所有 matrix 固定用 1.2 quad（script 下约 8.4pt），加上
  0.85/0.35 quad 的 strut，正是 smallmatrix 高/深偏大的来源。
- 已给 `array*`/`make-matrix-noad`/`LAYOUT-GRID` 加 `:baseline-skip`（quad
  单位，默认 NIL=1.2），导入器可在 smallmatrix 上覆盖。试了 `:baseline-skip
  0.7526`（按 script quad 换算 6pt）：smallmatrix 反而从 13.58/9.38 变成
  14.06/9.86（rows 因行距过小重叠后 bbox 变大），已从 smallmatrix 撤掉该值；
  新属性保留给后续用正确的 grid 字号/strut 组合时使用。
- 又加了 `:strut-height`/`:strut-depth` 覆盖（quad 单位），smallmatrix 设为
  `0/0`，同时保留 `:baseline-skip 0.7526`：smallmatrix 10pt 盒从
  11.317/7.817 降到 **7.597/4.097**（基准 8.528/3.528）；`inl-1666` 的
  H 比 1.327→0.997、D 比 2.216→1.161、IoU 0.304→0.343。剩余约 0.75pt
  的垂直偏移（eikonal 偏下、D 偏大），下一步看 matrix noad 的 vcenter shift，
  不是继续调 strut。
- 读 `MAKE-MATRIX`：它不改 H/D，只设 `n-shift = half(H-D) - cur-axis` 让绘制
  居中；baseline 的 `\vcenter` 是把 box 的 H/D 直接改成以数学轴为中心。eikonal
  的 smallmatrix 盒 H/D 为 7.597/4.097（total 11.694），baseline 8.528/3.528
  （total 12.056）；total 接近，H/D 的 0.75pt 差来自 eikonal 报告的是未居中
  box metrics，而视觉 shift_px 只有 1px。下一步要么让 smallmatrix 报告居中后的
  H/D，要么保留 shift 并把验收改为看视觉。
- 修 smallmatrix 后的 inline 全量：2678 条 0 失败、0 clipping；宽度 min 0.884
  （`inl-0534`）、median 0.994、max 1.087（`inl-0599`）；高度 min 0.782
  （`inl-1029`）、median 1.000、max 1.272（`inl-0278`）；深度 max 1.454
  （`inl-1529`）；总高 max 1.217（`inl-0278`）；IoU min 0.123（`inl-1761`）、
  median 0.529、max 0.966。`inl-1666` 已退出 max depth / max total，D 的
  max 从 2.216 降到 1.454。新的 max height 是 `inl-0278` 的 superscript 内
  `\sum` limits；新的 max depth 是 `inl-1529` 的 `(...)_{jl}` 下标。

### 2026-12-18：superscript 里的 `\sum` limits

- 对照：`x^{\sum_i}` 基准 H 8.879，eikonal 为 13.892/1.2=11.577；
  `x^{\sum_i^p}` 基准 9.165，eikonal 仍 11.577。
- `x^{\max_i}` 基准 6.643，eikonal 7.971/1.2=6.643，完全一致；单独的
  `\sum_{j=q+1}^{p}i_j` inline 也一致（8.042/4.361）。
- 同一 superscript 里 `\max` 走 side scripts、`\sum` 仍走 limits；
  `\sum\nolimits` 会降低但仍是 13.292/1.2=11.077。`x^{\frac{\sum_i}{2}}`
  也偏高（19.775/1.2=16.479 vs 11.389）。问题集中在 `\sum` 这个 big
  operator 的 `n-subtype :limits` 在嵌套 script 中的处理，不在 style 传播；
  下一步对比 `BIG-NOADS` 与 `CUSTOM-OPERATOR-NOADS` 的 limits 分支。

### 2026-12-18：MAKE-OP 探针（修正上一判断）
- 临时在 `MAKE-OP` 加打印后：`x^{\sum_i}` 的 `\sum` 以 style=4（script）、
  display=NIL 进入，`MAKE-OP-WITH-LIMITS` 完全没被调用；`x^{\max_i}` 同样
  style=4、display=NIL 且结果一致。因此“superscript 的 `\sum` 仍走 limits”
  的上一判断不对，limits 分支根本没触发。
- 源码里 `\sum` 的 `n-subtype :limits` 仍由 `BIG-NOADS` 设置，但 script 下走
  side scripts。剩余 H 差要查 `\sum` 的 glyph 选择（script 下是否用了 text/
  display 尺寸的字形）或 superscript 的 shift，而不是 limits。

### 2026-12-18：cmex family3 的 script/scriptscript 缩放
- 基准 `\sum` 在 text/script/scriptscript 的 H = 7.5/5.25/3.75（正好 1/0.7/0.5）；
  eikonal 的 family3 三个槽位都是 cmex10 原尺寸，`x^{\sum}` 高 11.077 而非 8.879。
- `MAKE-CMEX-FONT` 现在先建 cmex10（text 度量），再给 script/scriptscript 用
  `COPY-MATH-FONT :SCALE 0.7/0.5`，字符度量、字号一起缩；不是只改 font size。
- 验证：`x^{\sum}` 10.655/1.2=8.879，`x^{\sum_i}` 也是 8.879，
  `x^{\sum_i^p}` 9.165，全部与基准一致；所有测试套件通过。display/inline 全量
  刷新正在跑。

### 2026-12-18：通用 `\smash` / `\vphantom` 与精确的 physics `\mel`
- 新增 `math-vphantom`、`math-smash` 节点和构造器；`typeset-node`、`node->form`、
  LaTeX/MathML 导出、页面操作符 `vphantom`/`smash` 同步登记。
  `check-math-constructors` 188、`check-latex-import` 58（新增 `\vphantom`/`\smash`
  两例）通过。
- typesetting：`:vphantom` 保留高度/深度、宽度清零并隐形；`:smash` 保留宽度和
  ink、高度/深度清零；在 mlist 的 noad 转换中实现。
- `\mel` 按 physics 的 `\matrixelement` 正常形式精确实现：
  `\vphantom{operator}\left\langle bra \middle| \smash{operator} \middle| ket \right\rangle`；
  角度括号和中间竖线只由 bra/ket 决定高度，operator 的高度通过外层 vphantom 带回行盒。
- 5 条 display `\mel` 复测：`eq-0009` 宽 0.941→0.968、IoU 0.113→0.146；
  `eq-0073` IoU 0.147。4 条 inline：`inl-0935` IoU 0.218→0.226、W 0.952/H/D 1.000；
  `inl-0877` IoU 0.267；`inl-1466` IoU 0.369。
- display 142 条：0 失败；宽 min 0.947（`eq-0129`）、median 0.996、max 1.023；
  高 min 0.960、median 1.000、max 1.105；深 max 1.200；
  IoU min 0.082（`eq-0097`）、median 0.385、max 0.642。
- inline 2678 条：0 失败；宽 min 0.884、median 0.993、max 1.087；
  高 min 0.782、median 1.000、max 1.266；深 max 1.454；
  IoU min 0.123（`inl-1761`）、median 0.529、max 0.966。

### 2026-12-18：序列内单字符下标的深度；cmex7 记录
- 修复 `MAKE-SCRIPTS` 的单字符基座判断：`|00\rangle_c` 中的 `\rangle_c` 被 source
  路径包成 `:ord` + `:sub-mlist`，`char-node-p` 为假，下标移位多加了一次基座
  深度（D 3.0 vs 基准 2.5，均已 /1.2）。现在当 `:sub-mlist` 只有一个 `:math-char`
  noad 时按字符处理。
- `|00\rangle_c` 的 D 回到 2.5，与基准一致；display `eq-0127` D 1.200→1.000、
  IoU 0.127→0.135；display depth max 1.200→1.119（`eq-0005`）。
- inline 的 height max 1.266→1.165（`inl-2427`）、depth max 1.454→1.341
  （`inl-0852`）、total max 1.211→1.132（`inl-1836`）。
- display 142 条：0 失败；宽 min 0.947（`eq-0129`）、median 0.996、max 1.023；
  高 min 0.960、median 1.000、max 1.105；深 max 1.119；
  IoU min 0.082（`eq-0097`）、median 0.386、max 0.642。
- inline 2678 条：0 失败；宽 min 0.884、median 0.993、max 1.087；
  高 min 0.782、median 1.000、max 1.165；深 max 1.341；
  IoU min 0.123（`inl-1761`）、median 0.529、max 0.966。
- 下一步（cmex7）：基准 `\scriptstyle\sum` 的宽是 8.403pt（cmex7 code80），
  eikonal 现在用 cmex10*0.7，宽 7.392pt；`x^{\sum}` 宽 13.604 vs 基准 14.618。
  `generate-cm-metrics.py` 的 FONTS 中 slot 7/11 仍是 cmex10；需要改成
  cmex7@7pt / cmex7@5pt，并让 family3 的 script/scriptscript 用它们。当前
  高度已对齐（7.5/5.25/3.75），宽度未对齐。

### 2026-12-18：cmex7 的 script/scriptscript 度量
- `generate-cm-metrics.py` 的 FONTS 改为 `cmex7@7pt` / `cmex7@5pt`（slot 7/11），
  重新生成 `cm-metrics.lisp`；`install-cm-metrics` 对 slot 7/11 用生成的 cmex7
  度量覆盖引擎 cmex10 的同码度量（其他 family 仍保持引擎数据优先）。
- `x^{\sum}` 的 eikonal 宽 17.541706/1.2 = 14.618，与基准 14.618 一致；高仍
  8.879 与基准一致。`\scriptstyle\sum` 宽从 cmex10*0.7 的 7.392 变为 cmex7 的
  8.403。
- inline `inl-0278`（`(-1)^{\sum...}`）：W 0.979→0.991、H 1.071→0.976、
  IoU 0.184→0.391。display 142 条统计与之前相同（display 的 `\sum` 走 cmex10）。
- 全量：display 142 条 0 失败（宽 min 0.947、median 0.996、max 1.023；高 min
  0.960、median 1.000、max 1.105；深 max 1.119；IoU min 0.082、median 0.386、
  max 0.642）；inline 2678 条 0 失败（宽 min 0.884、median 0.993、max 1.087；
  高 min 0.782、median 1.000、max 1.165；深 max 1.341；IoU min 0.123、median
  0.529、max 0.966）。
- 测试：typesetting 668、LaTeX 导入 58、导出 96、MathML 79、math objects 69、
  math nodes 43、constructors 188、array-grid 29、fonts 12、source boxes 85 全过。

### 2026-12-18：嵌套 script 中的 prime 由外层 sup_style 选择
- `prime-mark-field` 不再用绝对 `STYLED-NOAD :SCRIPT` 包裹；字段直接作为 base
  的 superscript 附件，由 mlist 的 sup_style 按上下文选择：text base → script，
  script base → scriptscript。旧实现让 `\sum_{\zeta',k}` 里已经是 script 的
  lower limit 中的 prime 仍用 script 大小，抬高了下层限制。
- `s'` display H 8.018、inline H 7.518 都与基准一致；`\sum_{\zeta',k}` display
  D14.389 与基准一致。
- display `eq-0012` D 1.071→1.000、H 1.018→1.000、IoU 0.1158→0.1192；
  `eq-0006` D 1.071→1.000、IoU 0.1312→0.1381；display height max
  1.1048→1.0965（`eq-0005`）、IoU median 0.386→0.387。
- inline depth max 1.341→1.161（`inl-1666`）；`inl-1463` H 1.118→1.000；
  total max 1.132→1.124（`inl-2427`）。
- display 142 条：0 失败；宽 min 0.947、median 0.996、max 1.023；高 min 0.960、
  median 1.000、max 1.097；深 max 1.119；IoU min 0.082、median 0.387、max 0.642。
- inline 2678 条：0 失败；宽 min 0.884、median 0.993、max 1.087；高 min 0.782、
  median 1.000、max 1.165；深 max 1.161；IoU min 0.123、median 0.529、max 0.966。
- 顺带发现（论文里没有 `\Bigg`）：`\Bigg[`/`\Biggl[` 宽 eikonal 6.67 vs 基准
  5.833；engine 的 cmex bracket code 34/35 宽 437125，而 TFM 为 382295；`\Big`
  与 `\bigg` 正常。可下一步修 engine 的 code 34/35 宽度。

### 2026-12-18：无方向 `\big`/`\Big` 按 Ord 定界符排
- `%parse-big-command`（无方向 `\big`/`\Big`/`\bigg`/`\Bigg`）原来按定界符方向
  造 `left`/`right`（Open/Close）；TeX 的无方向 `\Big` 是 Ord。结果 `\exp\Big[`
  前少了 op-ord 的 thin（变成 op-open=0），`\Big[` 后的 `-` 又从 bin 变 unary
  （少一个 ord-bin 的 medium）。
- 现在无方向命令造 `(mid delimiter size)`：`mid` 构造器/视图/typeset/LaTeX 导出
  支持可选 SIZE；无 SIZE 的 `\middle` 仍由外层 fence 组定尺寸。`\bigl`/`\Bigl`、
  `\bigr`/`\Bigr` 仍是 Open/Close。
- 导入测试 `\Big[x\Big]` 的期望同步为 `mid`；非定向导出为 `\Big<d>`。
- 验证：`\exp\Big[` 宽 21.664 vs 基准 21.667；`\exp\Big[-\sum...]` 宽 86.427 vs
  86.431。
- display `eq-0012` 宽 0.974→1.000、IoU 0.119→0.418；`eq-0006` 宽 0.972→1.001、
  IoU 0.138→0.338；display IoU median 0.387→0.403、width median 0.996→0.997。
  inline 2678 条统计不变。
- 当前 display 最差：`eq-0097` 0.082（arrow 轮廓）、`eq-0010` 0.121、`eq-0095`
  0.124、`eq-0127` 0.135、`eq-0094` 0.141、`eq-0128` 0.143、`eq-0009` 0.146、
  `eq-0073` 0.147。inline 最差仍是 `inl-1761` 0.123 等字形轮廓。
- 测试：LaTeX 导入 58、导出 96、MathML 79、math nodes 43、math objects 69、
  constructors 188、source boxes 85、typesetting 668、main-v1 142/2678 全过。

### 2026-12-18：cmsy10 花括号宽度（`\{` / `\}`）
- 引擎 `*cmsy-chars*` 的 code 102/103（lbrace/rbrace）宽度是 254863（cmsy7 的
  3.889pt），而 cmsy10 TFM 是 327681（5.0pt）。`INSTALL-CM-METRICS` 因为 code 已
  存在而不会覆盖，导致 plain `\{`/`\}` 宽 3.889 vs 基准 5.000，所有含花括号的
  公式偏窄。
- 改为 327681 后：`\{`/`\}` 宽 5.000、H/D 7.5/2.5，与基准一致。
- inline `inl-1761` W 0.936→0.968、IoU 0.123→0.234；`inl-1675` W 0.960→0.984、
  IoU 0.164→0.233；两条退出 worst 12。inline IoU min 0.123→0.152（现
  `inl-2538`）、median 0.529→0.530。
- display 142 条不变：0 失败；宽 min 0.947、median 0.997、max 1.023；高 min
  0.960、max 1.097；深 max 1.119；IoU min 0.082（`eq-0097`）、median 0.403。
- inline 2678 条：0 失败；宽 min 0.884、median 0.994、max 1.087；高 min 0.782、
  max 1.165；深 max 1.161；IoU min 0.152、median 0.530、max 0.966。
- 当前 inline 最差转为 slash/数字标定类（`inl-2538`、`inl-2536`、`inl-2530`、
  `inl-2457`、`inl-1463` 等）；display 仍是 `eq-0097` 的 LM Math arrow 轮廓。
- 测试：fonts 12、math nodes 43、math objects 69、LaTeX 导入 58、typesetting 668
  全过。

### 2026-12-18：CM cmsy 箭头/花括号轮廓（部分生效）
- `gen-glyph-paths.py` 新增 cmsy10/7/5 的 `arrowup`/`arrowdown`/`arrowboth`/
  `arrowdblup`/`arrowdbldown`/`arrowdblboth`/`braceleft`/`braceright` 轮廓
  （名 `cm-*`，后缀 `""`/`7`/`5`）；`*cmsy-cm-outline-names*` 把 cmsy code
  34/35/42/43/102/103/108/109 映射到设计对应的 CM 轮廓；SVG 的 `cm-glyph-name`
  与 CLIM 的 `cmex-outline-name` 都走它。`glyph-paths.lisp` 重新生成（217→241）。
- inline 花括号改善：`inl-1761` IoU 0.234→0.248、`inl-1675` 0.233→0.242；
  inline IoU median 0.5297→0.5298。
- display IoU median 0.4028→0.4012（略降）；`eq-0097` IoU 0.0822→0.0838，
  **箭头仍呈 LM Math 的细长形**。探针确认 `cm-glyph-name`/`cmex-outline-name`
  对 cmsy7 code34 返回 `cm-arrowup7` 且路径表有该 entry，但导出图仍是 LM Math
  轮廓；待查 `formula-draw` 的 `fit`/实际导出是否对 script 箭头走了
  `draw-glyph-outline`。
- display 142 条：0 失败；宽 min 0.947、median 0.997、max 1.023；高 min 0.960、
  max 1.097；深 max 1.119；IoU min 0.0838（`eq-0097`）、median 0.4012、max 0.642。
- inline 2678 条：0 失败；宽 min 0.884、median 0.994、max 1.087；高 min 0.782、
  max 1.165；深 max 1.161；IoU min 0.152（`inl-2538`）、median 0.530、max 0.966。
- 测试：fonts 12、nodes 43、objects 69、LaTeX 导入 58、导出 96、source boxes 85、
  typesetting 668 全过。

### 2026-12-18：`eq-0097` 箭头仍走 LM Math（追查，未解决）
- `eikonal/eq-0097.svg` 用 `:text-as-paths t` 导出；里面没有 CM `cm-arrowup7` 的
  原样 path（`M317 548`），箭头是 LM Math 文本字形转出的路径。
- 但 `eikonal.math::cmex-outline-name` 对 cmsy7 code34 返回 `cm-arrowup7`，
  `cm-glyph-name` 同，`*math-glyph-paths*` 也有该 entry。说明导出时 cmsy7 的
  script 箭头没有走到 `draw-glyph-outline`，或走了却被文本 fallback 覆盖。
- cmsy10 的 `\{`/`\}`（inline）确实走到了 CM 轮廓（IoU 有升）；差别在 script
  cmsy7 字体/`draw-glyph-outline` 的 `fit` 或导出优先级。
- 下一步：在 `formula-draw`/`eikonal.export` 对 cmsy7 箭头加 trace，确认
  `draw-glyph-outline` 是否被跳过（字体 design-size、文本 fallback 优先级、`fit`）。
- 当前统计：display 142 条 0 失败，宽 min 0.947/median 0.997/max 1.023，高 min
  0.960/max 1.097，深 max 1.119，IoU min 0.0838（`eq-0097`）/median 0.4012；
  inline 2678 条 0 失败，IoU min 0.152（`inl-2538`）/median 0.530。

### 2026-12-18：`eq-0097` 箭头追查更正（CM 轮廓已生效）
- 用 `MF2_DRAW_TRACE=1` 重新导出 `eq-0097`：69 个 `@@@DRAW` 里 cmsy 只有
  code 0（减号）的文本 trace；cmsy code 34/35/42/43/102/103/108/109 没有文本
  trace，说明它们走了 `draw-glyph-outline`（CM 轮廓），CM 箭头/花括号已生效。
- 上一节“SVG 里没有 `M317 548`”的推断有误：`M317 548` 是 `render.lisp` 的原样
  dstr；MF2 导出走 CLIM 的 `formula-draw`，`draw-glyph-outline` 会按 box 变换
  路径，所以 SVG 里看不到原样数字。
- 因此 `eq-0097` 的低 IoU（0.084）不是箭头，而是其余仍走 LM Math 的字形
  （数学斜体字母、数字、`\bar`、display `\sum` 等）与 baseline CM 的差异。
- 下一步：CM 数学斜体/数字/符号轮廓，或默认字体 CM vs LM Math 的作者决定。
- 工具：`dev/tools/math-baseline/export-formulas.lisp` 支持 `MF2_DRAW_TRACE`
  环境变量打开 DRAW-CHAR trace（调试用）。

### 2026-12-18：CM cmmi 字母 / cmr 数字轮廓（测试待更新）
- `gen-glyph-paths.py` 新增 cmmi10/7/5 的 A–Z/a–z、cmr10/7/5 的
  zero..nine 的 CM 轮廓（`cm-cmmi-*`/`cm-cmr-*`，后缀 `""`/`7`/`5`）；
  新增 `cm-font-glyph-names.lisp`（TFM code → CM 名）与 `*cm-font-glyph-names*`。
  `cm-glyph-name`/`cmex-outline-name` 对 cmmi 字母、cmr 数字走 CM；
  cmr 的 `\mathcal` 仍走 `cal-*`（CM 花体）。
- 全量 142/2678 条 0 失败。结果：
  - display IoU min 0.0902（`eq-0097`）/median **0.4695**/max **0.7882**
    （上一轮 median 0.4012/max 0.6418）；`eq-0095` 0.1218→0.1301、
    `eq-0010` 0.1218→0.1268、`eq-0097` 0.0838→0.0902。
  - inline IoU min 0.1427（`inl-2538`）/median **0.6393**/max 0.9658
    （上一轮 median 0.5298）；`inl-1463` 0.185→0.278、`inl-0278`
    0.387→0.531、`inl-1761` 0.248→0.287、`inl-1675` 0.242→0.239、
    `inl-2538` 0.152→0.143。
  - box 宽/高/深不变（metrics 未动）。
- **typesetting-tests 27 个失败**：这些测试仍断言 LM Math 的 `<text>` 字形/
  `<text>` 数量（如 “variable s is math italic” 查 U+1D460；“14 glyph runs”
  数 `<text>`；“one radical outline” 数 `:path`）。CM 轮廓把字母/数字改成了
  `<path>`，是旧 LM Math 期望；需按 MF2.2 更新测试（或作者先决定默认字体
  CM vs LM Math，见 §6）。
- 其他测试：fonts 12、nodes 43、objects 69、导入 58、导出 96、source boxes 85
  全过。
- 下一步：更新 typesetting 测试的 glyph-run/语义断言（CM 路径 + data-glyph
  或辅助函数）；再扩展 cmmi Greek、cmr 运算符、cmsy/cmex。
- 注：`summarize.py` 的 inline `--top` 在某个 `box_depth_ratio=None` 的行上
  报 TypeError；compare 报告本身 2678 条 0 失败。

### 2026-12-18：typesetting 测试按 CM 轮廓更新（27→23 失败，剩余为具体设计/语义断言）
- `svg-draw-glyph-path` 的 `<path>` 增加 `data-glyph="<CM 名>"`；测试
  `fixtures.lisp` 的 `svg-element-counts` 增加：
  - `:glyph` = `<text>` 数 + 普通 CM 字形轮廓（cm-cmmi/cm-cmr/cm-arrow/cm-brace/cal-*、
    uni27E8/9/uni0338）；
  - `:design` = 其余 CM 轮廓（summation/radical/cmex 变体/可扩展部件）。
- 测试里的 `:text`→`:glyph`、`:path`→`:design`（9 个测试文件），以及拉丁
  CM 字母的 Unicode 断言改成 `data-glyph` 名（`cm-cmmi-s/i/A/x`）；Greek 仍是
  `<text>`（cmmi Greek 未进 CM 表）。
- 结果：27 失败 → **23**。剩余是具体语义/设计计数仍按旧模型：
  - `B6` 的 `x` 现在是 glyph 而 delimiters 是 design；
  - `\sqrt{k\over m}` 的 `:design` 是 radical + 分数线等 3 个，不再只有 radical；
  -  accents 的 `:glyph` 1 vs 2（accent 仍 LM Math `<text>`，x 是 CM）；
  - `\alpha^2` 的 `:glyph` 1 vs 2（alpha 是 `<text>`，2 是 CM）；
  - 3x3 matrix、嵌套 script、14 glyph runs 等仍按旧的 `<text>` 计数。
- 下一步：按 CM 轮廓细化这些断言（例如 radical 用 `data-glyph="radical*"` 的
  design 计数，delimiter 用 design；accent/Greek 属 `<text>`；或作者先决定默认
  字体 CM vs LM Math，见 §6）。
- 全量报告未重跑（本轮只改 SVG `data-glyph` 与测试），上一轮统计有效。

### 2026-12-18：typesetting 测试 radical 断言细化（23→21 失败）
- `fixtures.lisp` 新增 `svg-design-count`：按 `data-glyph` 前缀数 design 轮廓。
- `formula-golden-ratio` 与 `formula-quadratic` 的“one radical / the radical sign”
  改为 `(svg-design-count svg "radical")` = 1；不再把分数线等别的 design 算进
  radical。失败数 **23→21**。
- 剩余 21 条仍需按 CM 语义细化：`B6` 的 `\left( x \right)` 里 `x` 是 glyph、
  delimiters 是 design；accents（`\hat` 仍 `<text>`、x 是 CM）；`\alpha^2`
  （alpha 是 `<text>`、2 是 CM）；3x3 matrix、嵌套 script、14 glyph runs 等
  仍按旧 `<text>` 计数。
- 全量报告未重跑；上一轮统计有效。作者默认字体 CM vs LM Math 仍见 §6。

### 2026-12-18：B6 定界符测试改为 design 计数（仍 21 失败）
- `B6-LEFT-RIGHT-PRODUCES-TWO-DELIMITERS` 改为：`\left(`/`
ight)` 是 design
  轮廓（`:design >= 2`），`x` 是 CM glyph（`:glyph >= 1`）；不再要求 3 个 glyph。
- typesetting 仍 **21** 失败（radical 两项已修；B6 已在 21 中修正，但总数未变，
  说明另有测试在同轮变为失败——待下一轮核对失败名单）。
- 其余 suite（fonts/nodes/objects/import/export/source-boxes）仍过；全量报告未重跑。

### 2026-12-18：typesetting 测试通过（668/668）
- 根因：`fixtures.lisp` 的前缀判断 `string= prefix name :end1` 写错，比较了
  完整 name 而不是 name 的前缀，导致所有 CM glyph 都被算成 design；改成 `:end2`。
  修好后 21 失败大部分自动消失。
- 剩余 5 条按 CM 语义更新：
  - `B6` / `formula-delimiters-grow-with-content`：短 fence 仍是 cmr `<text>`，
    长 fence 是 cmex design；x 是 CM glyph；
  - `svg-element-counts-scale-with-content`：比较 `:glyph` 而不是 `:text`；
  - `svg-math-letters-are-italic`：拉丁字母查 `cm-cmmi-x`（CM 轮廓）；
  - `svg-script-math-letters-are-optically-stretched`：script 的 cmmi 是独立
    cmmi7 设计（`cm-cmmi-y7`），不再有 LM Math 的 `scale(1.18` 拉伸。
- **typesetting-tests：668 / 668 通过，0 失败**（之前 27→23→21→5→0）。
- 全量报告未重跑（本轮只改 SVG data-glyph/测试本身）；上一轮 142/2678 统计有效。

### 2026-12-18：CM cmr/cmmi 全字形轮廓（测试 51 失败）
- `gen-glyph-paths.py` 改为用 CM AFM (`cmr10.afm`/`cmmi10.afm`) 取全部
  code→名字：cmr/cmmi 从只含字母/数字扩展到**全部**字形（希腊字母、
  运算符、标点、accent、变体字母）。`glyph-paths.lisp` 1212 条；
  `cm-font-glyph-names.lisp` 也是全表。`cm-glyph-name`/`cmex-outline-name`
  对 cmr/cmmi 自动走 CM；cmr 的 `\mathcal` 仍走 `cal-*`。
- 全量 142/2678 条 0 失败：
  - display IoU min 0.0865（`eq-0097`）/median **0.4812**/max **0.8349**
    （上轮 0.4695/0.7882）；`eq-0095` 0.1301→0.1334、`eq-0010` 0.1301→0.1343。
  - inline IoU min 0.1472（`inl-2538`）/median **0.6723**/max 0.9658
    （上轮 0.6393/0.9658）。
- **typesetting 51 失败**：仍按 LM Math 期望的 Greek/运算符/accent 断言；
  `greek-letters` 的 `check-greek-letter` 已改查 `cm-<font>-<名字>`（大写
  Greek 的 `greek-cm-glyph` 保留大小写），`greek-formulas` 的 6 处 U+ 改
  `cm-cmmi-*`/`cm-cmr-*`，`svg-tilde` 的 U+02DC 改 `cm-cmr-tilde`；剩余失败
  主要集中在 `GREEK-LOWERCASE`（23）、`GREEK-MATH-ITALIC-CAPITALS`（11）、
  `GREEK-VARIANT`、`FORMULA-GREEK-OPERATORS`、`FORMULA-PI-SQUARED-SIXTH`、
  `FORMULA-WAVE`、`FORMULA-SIN-SQUARED` 等（需要按 CM 名字逐条更新）。
- 其余 suite 未重跑；全量报告已完成。

### 2026-12-18：CM Greek 测试继续更新（51→14 失败）
- `greek-cm-glyph` 改为按 `*greek-uppercase*`/`*greek-italic-uppercase*` 判断大小写：
  大写 Greek 用 `Gamma/Delta/...`，小写用 `alpha/...`，变体 `varepsilon->epsilon1`
  等；`greek-formulas` 的 theta/psi/pi 三处 U+ 改 `cm-cmmi-theta/psi/pi`。
- typesetting 失败 **51→14**。剩余：
  - `GREEK-LOWERCASE` 11 条（`gamma` 等仍期望大写 `cm-cmmi-Gamma` 而 helper 给
    小写 `cm-cmmi-gamma`，需核对 `greek-cm-glyph` 的 upper 判断/表名）；
  - `GREEK-VARIANT` 1 条；`FORMULA-GREEK-OPERATORS` 1 条；`FORMULA-SIN-SQUARED`
    1 条（sin/cos 的 cmr 字母已走 CM，断言需改）。
- 全量 142/2678 的 CM all 结果已记录（display median 0.4812、inline median
  0.6723）；本轮未重跑。

### 2026-12-18：CM cmr/cmmi 全字形后 typesetting 再次通过（668/668）
- 上轮 CM 全字形导致 51 条 Greek/运算符断言失败；本轮：
  - `greek-cm-glyph` 改为用 `code`（<=10 大写、11-33 小写）决定大小写，
    变体用 CM 本身的 `epsilon/theta/pi/rho/sigma/phi`（不是 `epsilon1` 等）；
  - `greek-formulas` 的 `sin`/`cos` 断言从 `>s<` 改成 `cm-cmr-s`；
  - 之前已改的 `greek-letters`/`greek-formulas` U+ 断言继续生效。
- **typesetting-tests：668/668 通过，0 失败**（51→14→3→0）。
- 全量 142/2678 的 CM all 结果仍有效（display median 0.4812、inline median
  0.6723）；本轮只改测试。
- 下一步：CM cmsy/cmex 轮廓（关系符/`\sum`/大定界符）或作者的默认字体决定（§6）。

### 2026-12-18：CM cmsy/cmex 全字形轮廓 + CM 度量按基线原点绘制
- `gen-glyph-paths.py` 现在同时读 `cmsy10/7/5`、`cmex10/7` 的 Type1 PFB
  Encoding（cmex7 没有 AFM，在 `cmextra`；两种 cmex 设计的 code→名字相同）：
  cmsy 164 个槽位、cmex 176 个槽位，全部生成 `cm-cmsy-*` / `cm-cmex-*`
  轮廓（连同 cmr/cmmi 共 **2051** 条）。`*cm-font-glyph-names*` 增加
  `cmsy`/`cmex` 两张全表。
- `cm-glyph-name`：cmex 每个槽位走 `cm-cmex-<名字><后缀>`；cmsy 仍先看
  `*cmsy-cm-outline-names*`（arrow/brace 的旧 `cm-arrow*`/`cm-brace*`），
  其余走 `cm-cmsy-<名字><后缀>`，最后才回退 LM Math 表。
  `formula-draw.lisp` 的 `cmex-outline-name` 对 cmex/cmsy 也先委托给它，
  保留 LM Math fallback。
- GFX 的 cmex 轮廓后缀：cmex 字体对象所有槽位的 `design-size` 都是 10pt
  （引擎从 cmex10 造），所以 cmex 按实际 `math-font-size` 选设计：
  script (458752) 与 scriptscript (327680) 都用 **cmex7** 轮廓（后缀
  `"7"`），没有 cmex5 设计。其他 family 仍按 design-size（数字 family 是
  缩放副本，design-size 保持 10/7/5）。
- **CM 度量轮廓的定位修正**：`cm-*`/`cal-*` 轮廓的盒度量就是其 CM TFM
  度量，TeX 在基线原点自然绘制，墨迹不必填满盒高。此前按“墨迹底边贴盒底、
  纵向拉伸到盒高”画，会把 cmsy 的减号（墨迹高 0.4pt，盒高 6.67pt）拉成
  方块；现在 `svg-draw-glyph-path` 与 `formula-draw.lisp` 对 CM 同度量轮廓
  不拉伸、origin 放在基线；LM Math fallback 轮廓仍按盒映射。
- **关键 bug：轮廓设计缓存大小写碰撞**。`*outline-design-cache*` 原用
  `:test #'equalp`，而 key 里含字形名字符串；`equalp` 对字符串大小写不敏感，
  于是 `cm-cmmi-m`/`cm-cmmi-M`、cmex 的 `parenleftbig`/`parenleftBig`/
  `parenleftBigg` 共用一个缓存项。全量导出时先缓存了小写或小尺寸设计，后面
  的大写/大尺寸字形就画成错的那个（trace 里的轮廓名仍是正确的，所以只看
  trace 发现不了）。改成 `:test #'equal` 后全量报告显著改善。
- 测试：`fixtures.lisp` 的 `svg-glyph-name-p` 增加 `cm-cmsy-`（普通符号是
  glyph，`cm-cmex-` 仍算 design）；radical 断言改成 `cm-cmsy-radical`、
  infinity 改成 `cm-cmsy-infinity`、quadratic glyph 数 13→14、SVG radical
  测试按 cmsy glyph 计数。**typesetting-tests 668/668 通过**。
- 其他 math 检查：fonts 12、nodes 43、objects 69、LaTeX import 58、export
  96、source boxes 85、constructors 188、array-grid 29 全通过。CM 探针
  `check-mathcal-cm-outline` **17/17**、`check-integral-outline-aspect` **6/6**
  （期望更新为 CM 轮廓名）。
- 全量重跑（先 measure，再 export，再 compare；display 142 / inline 2678，
  0 失败、0 clipping）：
  - **display**：宽 min 0.9468 / median 0.9966 / max 1.0227；高 0.9603 / 1.0 /
    1.0965；深 0.9436 / 1.0 / 1.1190；总高 0.9534 / 1.0 / 1.1065；
    IoU **min 0.0976（eq-0097）/ median 0.5602 / max 0.8428（eq-0090）**
    （上轮 0.0865 / 0.4812 / 0.8349）。
  - **inline**：宽 min 0.8836 / median 0.9936 / max 1.0868；高 0.7821 / 1.0 /
    1.1648；深 0.0 / 1.0 / 1.1614；总高 0.7240 / 1.0 / 1.1235；
    IoU **min 0.1536（inl-2273）/ median 0.7675 / max 0.9802
    （inl-0314、inl-0319、inl-0321）**（上轮 0.1472 / 0.6723 / 0.9658）。
  - display worst：eq-0097 0.0976、eq-0128 0.1446、eq-0009 0.1521、
    eq-0073 0.1547、eq-0127 0.1566、eq-0095 0.1603、eq-0064 0.1674、
    eq-0129 0.1784。
  - inline worst：inl-2273 0.1536、inl-2538 0.1540、inl-2536 0.1940、
    inl-2530 0.2062、inl-1740 0.2099、inl-2085 0.2120、inl-0800 0.2146、
    inl-0469 0.2308。
- 后续：MF2.2 还差 AMS/amssymb、bold/bm 等字体族与数字标定（§6 作者决定）；
  MF2.3 的结构布局、MF2.5 GUI 证据与最终验收未完成。

### 2026-12-18：CM cmex 悬挂定位细分 + CMMIB/CMBX 粗体轮廓（暂停时状态）
- 用户要求暂停；已确认没有残留的 sbcl/compare/export 进程。最后一次 inline
  全量导出在粗体轮廓接入后被中断：日志没有完成任何公式，`inl-*.svg` 的最后
  写入仍是 09:00（中断前），`.scratch/mf2-inline-report.json` 仍是 09:04 的
  完整报告；**粗体轮廓后的 inline 全量重跑待续**。
- **cmex 定位细分**：cmex 不是一整类“悬挂设计”。cmex 70–103（大运算符、
  wide accents）的 TFM h/d 本来就把墨迹放在基线相对的位置
  （例如 summationdisplay h=1pt/d=15pt，墨迹 -14pt..0，底部 1pt 是设计边距），
  必须按基线原点；其余 cmex（0–69、104–127：定界符、根号、可扩展部件）的盒
  是定界符盒，墨迹需要映射进盒。全部 cmex 都按基线画会得到
  `inl-2273` 悬在盒下的括号；全部按盒映射会把 display `\sum` 移 1pt。
  新 `cm-outline-natural-origin-p` 统一两处判定（`svg-draw-glyph-path` 与
  `formula-draw` 的 `OUTLINE-GEOMETRY`），`cm-metric-outline-name-p` 继续只
  表示 CM 文本设计。本轮三档对比：全部自然 0.5602 → 全部盒映射 0.5216 →
  细分 0.5692（display median）；inline median 均为 0.7675。
- **CMMIB/CMBX 轮廓**：`gen-glyph-paths.py` 增加 cmmib10/7/5（7/5 在
  cmextra）与 cmbx10/7/5，轮廓总数 **3032**；`cm-font-glyph-names.lisp`
  增 cmmib/cmbx 全表。`unicode.lisp` 新增 `*BOLD-UNICODE-TARGETS*`（由
  `*symbols-unicode*` 的 b-* 名字经 `%bold-fallback-target` 得到
  `(:cmmib/:cmbx . code)`）；`render.lisp` 新增 `bold-math-glyph-name`，
  cmr 分支在 `\mathcal`、cmr 轮廓之前检查它；`formula-draw` 的 cmr 分支同样
  调用。设计后缀取 cmr 字体设计（script 用 cmmib7/cmbx7）。
  - 新增 SVG 回归测试 `svg-bold-math-uses-cmmib-cmbx`（4 项）；typesetting
    **672/672 通过**。
  - CM 探针：`check-mathcal-cm-outline` **22/22**、
    `check-integral-outline-aspect` **6/6**。
- **当前权威数值**：
  - display（09:07 的最终 export/compare，含粗体轮廓）：宽 min 0.9468 /
    median 0.9966 / max 1.0227；高 0.9603 / 1.0 / 1.0965；深 0.9436 / 1.0 /
    1.1190；总高 0.9534 / 1.0 / 1.1065；IoU **min 0.0976（eq-0097）/
    median 0.5729 / max 0.8428（eq-0090）**。
  - inline（09:04 的完整报告，**粗体轮廓前**的状态）：2678 条、0 失败、
    0 clipping；宽 0.8836 / 0.9936 / 1.0868；高 0.7821 / 1.0 / 1.1648；
    深 0.0 / 1.0 / 1.1614；总高 0.7240 / 1.0 / 1.1235；IoU **min 0.1540
    （inl-2538）/ median 0.7675 / max 0.9802（inl-0314、inl-0319、
    inl-0321）**。粗体后需要重跑确认（预计只影响 b-* 公式）。
- 其余 math 检查（fonts 12、nodes 43、objects 69、import 58、export 96、
  source boxes 85、constructors 188、array-grid 29）在本轮早段（cmex 细分与
  粗体前）全通过；本轮最后两个改动后未再重跑，恢复时连同 inline 一起补。
- 剩余：MF2.2 的 AMS/amssymb（`\mathbb` 仍走 FreeSerif fallback）、数字标定
  作者决定；MF2.3 的组合布局（`inl-2273` 的括号问题已随 cmex 细分修好，
  `inl-2538` 等数字类仍主要受 1.12 标定影响）；MF2.5 GUI 与最终验收。

### 2026-12-18：作者决策落定；inline 粗体后只完成 export（compare 待续）
- 作者 2026-12-18 已对 10 项待决问题给出决定（完整记录见 §6）：默认 **CM**；
  MF1 选 **A**（CM 默认 + MnSymbol 可选模式）；数字标定**保留** 1.12/1.2；
  `\text` **跟随宿主**；只做 **10pt**；inline 仅**公式内容**级；
  AMS/amssymb/`\mathbb` 做**真实轮廓**；MF1 全部 MnSymbol 字形（尺寸比例、形状、
  advance）都做；RD2 按任务页验收口径、不另设 p95；SE1 继续不开工。
- 09:17 的粗体后 inline 导出完成：2678 条、0 失败，所有 `inl-*.svg` 已重写
  （晚于 09:15）。随后启动的 compare 被中断，**没有生成新的 inline 报告**；
  `.scratch/mf2-inline-report.json` 仍是 09:04 的**粗体前**完整报告。
- 下一步只需对已导出的 SVG 跑 compare（无需重导），再更新 inline 数值。
  当前 inline 数值仍是粗体前的 0.7675；display 仍是 09:07 的 0.5729（含粗体）。
- 已确认无残留 sbcl/compare/export/measure 进程；本轮按用户要求**不再动手**，
  只更新任务记录。

### 2026-12-18：AMS/`\mathbb` 真轮廓、SVG 导出修复与全量报告

- 新增生成器 [generate-ams-glyphs.py](../../dev/tools/generate-ams-glyphs.py)：
  从 `amsfonts.sty`/`amssymb.sty` 的 `DeclareMathSymbol` 取 (命令, AMSa/AMSb, 码)，
  从 TeXmacs 符号表取命令→Unicode，从 MSAM/MSBM 的 AFM/PFB/TFM 取字形名、轮廓和
  真实度量。产物：
  [ams-glyph-paths.lisp](../../code/math/typesetting/ams-glyph-paths.lisp)
  （10/7/5pt 共 618 条 MSAM/MSBM 轮廓）与
  [ams-unicode-targets.lisp](../../code/math/ams-unicode-targets.lisp)
  （206 个 Unicode 目标：msam 112 / msbm 94；度量按 TFM 生成）。
- [render.lisp](../../code/math/typesetting/render.lisp) 在 `CM-GLYPH-NAME` 里加 AMS
  目标与光学后缀，[formula-draw.lisp](../../code/math/formula-draw.lisp) 的 outline
  查找共用该映射（并把 AMS 轮廓加入解析缓存）；[unicode.lisp](../../code/math/unicode.lisp)
  在 cmr 的 10/7/5pt 槽里安装 MSAM/MSBM 的真实度量。`\mathbb`、`\lesssim`、
  `\gtrsim`、`\gtrless`、`\varnothing` 等不再走 FreeSerif fallback 字形。
- 修复 [svg.lisp](../../code/export/svg.lisp) 的导出回归：多轮廓公式字形在离屏录制流
  上被录成 `outline-contours-output-record`，`SVG-EMIT-RECORD` 以前只认 CLIM 原生
  record，于是整页只剩规则、公式字形全丢。现在动态识别该 record 并输出整字形的
  `<path fill-rule="nonzero">`；不增加 `eikonal.export` 对 `eikonal.math` 的系统依赖。
  新增探针 [check-math-svg-export.lisp](../../dev/probes/check-math-svg-export.lisp)
  检查 `<path>`、无 `inline object failed`、非空白；3/3 通过，并回栅格确认
  `\mathbb{R}\lesssim 1` 显示为 MSBM/MSAM 轮廓。
- 重导并重比：
  - display 142 条：0 失败、0 clipping；盒宽/高/深中位数 0.997/1.000/1.000，
    IoU 中位数 **0.578**（改前 0.5729），盒宽 min 0.947 / max 1.023。
  - inline 2678 条：0 失败；盒宽 min 0.917 / median 0.994 / max 1.087，
    盒高 min 0.782 / median 1.000 / max 1.165，盒深 min 0.714 / median 1.000 /
    max 1.161，IoU min 0.154 / median **0.7709** / max 0.980。
    AMS 目标带来的变化例如：`inl-0104` IoU 0.347→0.687、`inl-0534`
    0.256→0.663、`inl-2178` 0.355→0.910、`eq-0072` 0.241→0.257。
  - 最新报告：display 在 `dev/tools/math-baseline/output/report.json`；
    inline 在 `.scratch/mf2-inline-report-ams.json`；2820 条合并报告在
    `.scratch/mf2-all-report-ams.json`（均 0 失败；2026-12-19 全量重导后已刷新，
    inline IoU median 更新为 0.7707，见本节末尾验收条目）。
- 验证命令与结果：
  - `make test`：核心检查 388 项，失败 0（TEST-OK）。
  - `eikonal.math/typesetting-tests`：678/678；新增 AMS 正文/7pt 光学设计用例。
  - `check-math-latex-main-v1.lisp`：display 142/142、inline 2678/2678 可解析。
  - `check-math-fonts.lisp`：12 项，失败 0。
  - `check-math-svg-export.lisp`：3 项，失败 0。
  - `eikonal.export/tests`：76 项中 2 项纯文本 golden 像素差失败
    （mean=24.82、outliers=0.039；SVG/依赖检查通过）。失败项与数学/导出改动无关，
    留待单独核对 golden 文本基线。
- 遗留：MF2.5 的最终验收/GUI 全面证据仍未完成（本轮已补 `\text` 的离屏 frame
  截图探针）。AMS 的少量 TeXmacs 同码点别名（如 `\hbar`/`\hslash`、
  `\nmid`/`\nshortmid`、`\nparallel`/`\nshortparallel`）目前共用一个 AMS 目标，
  生成器按常用命令优先；需要保留逐个字形差异时应另设名字级目标表。

### 2026-12-18：MF2.3 `cases` 的 30pt 花括号度量修正

- 根因在 [mock-font.lisp](../../code/math/typesetting/mock-font.lisp)：
  `MAKE-CMEX-FONT` 把 cmex10 的 code 40/41 注册成可打印预览别名
  （`'('`/`')'` 的 `\big` 度量）。真实 cmex10 里 40/41 是
  `braceleftBigg`/`bracerightBigg`（30pt）；`INSTALL-CM-METRICS` 又不覆盖
  text 槽已有条目，所以 `\left\{` 在 `cases` 上永远拿不到 30pt 花括号，
  只能落到可扩展拼接（36pt），造成 `cases` H/D 高出约 8–11%。
- 删掉这两条别名（8721 的显示求和别名保留），让 40/41 由生成的 cmex10
  真实 TFM 度量填入。简单
  `\begin{cases}a&b\\c&d\end{cases}` 现在与基准完全一致：
  W/H/D = 29.74635/17.50014/12.50015。
- display 重导重比 142 条：0 失败；`eq-0005` H/D
  1.096/1.119→0.983/0.979，`eq-0069` H/D 1.080/1.098→0.966/0.958，
  `eq-0069` IoU 0.222→0.250。全量 display 的盒高/盒深 max 从
  1.096/1.119 收敛到 **1.000/1.000**，中位数仍为 1.000/1.000，盒宽
  中位 0.997，IoU 中位 0.578。
- inline 2678 条的盒度量与 `.scratch/mf2-inline-report-ams.json` 逐条比对
  无变化（说明该修正只命中需要 30pt 花括号的公式）；inline 报告继续有效。
- 验证：typesetting 678/678、`check-math-big-delimiters` 4/4、
  `check-array-grid` 29/29、`make test` 388 项失败 0。

### 2026-12-18：MF2.2 `\text{...}` 跟随宿主正文

- 实现：在 TeX 节点上加 `HOST-TEXT` 标记（[node.lisp](../../code/math/typesetting/node.lisp)）；
  `upright-mlist`/`text-noad` 现在可接受 `:host-text`，只有 `math-text`（页面
  `(text ...)` / LaTeX `\text`）处理时传入（[noads.lisp](../../code/math/noads.lisp)、
  [node-typeset.lisp](../../code/math/node-typeset.lisp)）。mlist 转 char node 时把标记
  带到最终 `:char` 节点（含 `\smash` 的 char box），
  [mlist.lisp](../../code/math/typesetting/mlist.lisp)。
- 绘制：`*text-host-font-p*` 默认 T（[formula-draw.lisp](../../code/math/formula-draw.lisp)）；
  `draw-host-text-char` 用 stream 的 host text style 的 family/face，字号由公式
  `scale` 和该数学字体的光学比例推导（script/scriptscript 用 0.7/0.5），并把宿主
  字形在原来的 CM 盒里居中。`\mathrm`、`\operatorname`、函数名、未知符号 fallback
  都没有这个标记，继续走 CM。
- CM 基准：`dev/tools/math-baseline/export-formulas.lisp` 在导出时绑定
  `EIKONAL.MATH::*TEXT-HOST-FONT-P*` 为 NIL；`eq-0070`（含 `\text{order 1:}` 等）
  重导的 SVG 与改前逐字节一致。普通导出（host 开启）也验证可用：`\text{Hi 2026!}`
  的 SVG 输出宿主字体轮廓路径。
- 结构/像素探针
  [check-math-text-host-font.lisp](../../dev/probes/check-math-text-host-font.lisp)：
  12/12。`\text{Hi 2026!}` 8/8 字符带 host 标记，`\mathrm` 0/8，混合式只标记
  `\text` 的 2/4；script 里的 `\text` 用 7pt 光学字号（458752），scriptscript 用
  5pt（327680）。渲染方面：`\text` 在 display/inline/script/scriptscript 四种情况下
  随 `:serif`/`:sans-serif` 宿主字体变化；
  `\mathrm` 在两种宿主字体下像素完全一致；关闭 host 字体后 `\text` 在两种宿主字体下
  也像素一致（CM 基准模式）。
- GUI 探针 [check-math-text-host-gui.lisp](../../dev/probes/check-math-text-host-gui.lisp)：
  4/4。真实离屏 editor frame 打开含 `x=\text{Hi 2026!}` 的临时 `.eikon`；切换
  `*text-host-font-p*` 并强制重绘后两张截图的像素差为 **621**（host 开/关），截图在
  `.scratch/mf2-text-host-gui-on.png` 和 `.scratch/mf2-text-host-gui-off.png`。肉眼可见
  host 开时 `\text` 用界面正文 sans 字体且空格正常，关时回到 CM 的 serif 字形。
- 回归：`eikonal.math/typesetting-tests` 678/678、`make test` 388/0；
  `check-math-objects` 69/0、`check-array-grid` 29/0、`check-formula-presentation`
  22/0、`check-delimiter-weight` 5/0、`check-math-big-delimiters` 4/4、
  `check-math-svg-export` 3/3。
- 近似：布局宽度/间距仍按 CM 的 TFM 度量，宿主字形只是在原盒内居中；个别字符的
  间隙不会与纯宿主排版逐字相同。显式 `:scale` 的公式按该 scale 推导 host 字号；
  正常界面公式（scale 来自 stream）与宿主正文字号一致。

### 2026-12-19：MF2.5 最终验收（全量重导/重比 + 离屏 frame 样张）

- 按作者“改 `\text` 宿主策略后需重开窗并重跑全量对比”的要求，重跑完整链路：
  - 重导全部 2821 个 SVG（2820 条公式 + `ref-x`）：
    `MATH-BASELINE-EXPORT ok=2821 failed=0`，日志无缺字警告。
  - `compare.py` 全量重比 2820 条：`MATH-BASELINE-COMPARE compared=2820 failed=0`；
    display 142/142、inline 2678/2678，均 0 clipping。
  - 重导后 2667 个 inline SVG 的字节发生变化（旧 inline SVG 集合并非全部与当前
    导出逐字节一致）；其中 1556 条 inline 的 IoU 有数值变化（最大差 0.278），
    盒度量不变。最新 display IoU median **0.578**，与上一版逐项一致；最新 inline
    IoU median **0.7707**（旧 0.7709）、min 0.1540、max 0.9802。最新报告已刷新：
    `dev/tools/math-baseline/output/report.json`、
    `.scratch/mf2-inline-report-ams.json`、`.scratch/mf2-all-report-ams.json`。
  - 5 个含 `\text` 的 display 公式（`eq-0069/0070/0071/0105/0123`）在 CM 基准导出下
    重导的 SVG 与改前逐字节一致，确认 host 开关没有改变基准渲染。
- GUI 证据：
  - 新增 [check-math-render-gui.lisp](../../dev/probes/check-math-render-gui.lisp)：
    4/4。离屏真实 editor frame 打开页方言样张，4 个公式依次为
    `\mathbb{R}\lesssim 1`、分式、粗体希腊 `\bm{\xi}=V\bm{\Psi}`、`\text{Hi 2026!}`；
    `missing=0`，截图 `.scratch/mf2-render-gui.ppm`（查看副本
    `.scratch/mf2-render-gui.png`）。人工看图确认 MSAM/MSBM 字形、分式、粗体希腊、
    宿主文本和公式编号均正常，无缺字框/裁切。
  - 上一小节的 [check-math-text-host-gui.lisp](../../dev/probes/check-math-text-host-gui.lisp)
    4/4（host on/off 像素差 621）继续作为 `\text` 宿主切换的局部证据。
- 回归：`eikonal.math/typesetting-tests` 678/678、`make test` 388/0；
  `code/math` 的 objects/array-grid/presentation/delimiter-weight 与
  `check-math-big-delimiters`/`check-math-svg-export` 全过；
  `eikonal.export/tests` 仍是原 76 项中的 2 项纯文本 golden 失败
  （mean=24.82、outliers=0.039，非数学），无新增。
- 已知限制/口径：`\text` 布局盒仍用 CM 度量，宿主字形在盒内居中；CM 基准导出显式
  绑定 `eikonal.math::*text-host-font-p*` 为 NIL；`eq-0063` 的 `\negmedspace`
  近似与 AMS 同码点别名留在 §6。
- 结论：MF2.1–MF2.5 的实现、数值/视觉对比、GUI 样张与回归记录已收口；任务状态置为
  `completed`（待作者效果确认）。

## 6. 未决 / 注意

### 2026-12-18 作者决策（已定）
- 默认字体：本页按 **pdfLaTeX 默认 Computer Modern (CM)** 收敛；不采用
  Latin Modern/XeLaTeX 作为本任务基准。
- MF1 与 MF2：选 **A**——CM 保持默认，MnSymbol 光学比例/字形作为**可选模式**；
  MF2 继续按 CM 验收。
- 正文数字标定：**保留** `1.12/1.2`，由它产生的 inline 数字类偏差记为 MF2 已知
  偏差，不再作为未决项。
- 光学尺寸：本任务只做 **10pt** 主验收（10/7/5pt 数学样式）；任意正文字号的
  光学设计另立任务。
- `\text{...}`：**跟随宿主正文字体**。MF2 的 CM 文本只用于基准对比，界面按宿主
  正文实现。
- inline 验收：只按**公式内容**验收，不把正文断行/页面上下文纳入本任务。
- AMS/amssymb：**要求实现真实 AMS 轮廓**（msam/msbm）；`\mathbb` 不能停留在
  FreeSerif fallback。
- MF1 范围：main_v1.tex 实际使用的全部 MnSymbol 字形（`+ − ± ∓`、`=`、关系符、
  括号等）都要做，光学尺寸比例与字形形状/advance 都做，作为可选模式。
- RD2：按任务页的验收口径推进，不另设数值 p95 目标。
- SE1：按作者要求继续不开工（design）。

### 仍注意事项
- 剩余的 spacing 近似：`eq-0063` 的 `\negmedspace` 仍近似为 `\!`。
  `\hphantom` 已经由 phantom noad 原生支持（保留宽度，丢掉 height/depth，不绘制）。
- 行内数字文本：前导零整数和带尾随零的小数（`4.30`、`1.00` 等）已按 digit
  序列保留；inline 数字的剩余偏差主要来自已决定保留的 1.12 标定。
- 公式编号与引用：equation 编号、`\label`/`\eqref` 和论文的编号样式不进入
  公式内容基线；若 eikonal 已支持编号，单独记现状，不与字形 diff 混在一起。
- main_v1.tex 漂移：外部论文会继续改；基准必须固定 SHA256，更新基准视为一次
  有记录的重新开工，不要直接覆盖旧对比结果。
- 如日后改默认字体、数字标定或 `\text` 宿主策略，需重新开窗并重跑全量对比。

后续实现继续在 §5 补记录；未决事项保留在本节。
