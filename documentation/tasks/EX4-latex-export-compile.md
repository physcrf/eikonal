# EX4 · LaTeX 导出可编译回归（标题层级 / 前导引擎 / Unicode 数学 / 引用通道）

> 状态：**in-progress**（2026-11-27 立项；EX4.0 已提交 `a8e0e37`，其余未开工）。
> 目标：让 `eikon-export-latex` 的产物**开箱可编译**——标题层级正确、前导按引擎
> 分叉、数学字母在 pdflatex 下也能编、引用有 `\cite` 通道，并用一条
> export→pdflatex 的审计把这条链固定住。
> 非目标：不做 LaTeX→eikon 反向导入（归 `eikonal.latex`）；不追求排版保真
> （EX1 已定边界：结构导出，不重排表格/图）；不改 XR1 的引用编号语义
> （`\hyperlink` 仍是默认，`\cite` 是并列通道）。

## 0. 一句话

EX1 交给 `eikonal.eikon` 的 LaTeX 导出只验证过「结构对、XeLaTeX 能编」。
2026-11-27 在 quapi 上第一次走 pdflatex，暴露的不是一处笔误，而是三层缺件：
标题层级读错键、前导只面向 XeLaTeX、数学字母是 Unicode 而没有 ASCII 通道。
EX4 把这三层补上，并把「导出→两遍 pdflatex→0 error」变成可复跑的数字。

## 1. 背景（2026-11-27 实测，`paper13/draft/quapi/quapi.eikon`）

1. `eikon-export-latex` 对该文档产出单文件 `quapi.tex`（源 451 行、31 块、
   161 个行内对象；导出 47 KB），引用走自带 `thebibliography` + `\hyperlink`，
   不需要 bibtex。
2. **标题层级读错键（已修，EX4.0）**：`eikon-latex-block` 只读
   `:heading-level`，而标题块实际写 `:level`（`eikon-insert-heading-at-level`
   与 `make-block-page` 都是），于是 6 个一级 + 24 个二级标题全导成 `\section`。
   已在工作树加 `eikon-heading-level`（先 `:level` 后 `:heading-level`，与
   `document-numbering` 的 `%heading-level` 同序），live image 重编译后导出为
   6 个 `\section` + 24 个 `\subsection`。
3. **前导只面向 XeLaTeX**：`\documentclass{article}` + `iftex`（XeTeX 下 `ctex`）
   + `amsmath`/`caption`/`hyperref`/`graphicx`，没有 `fontenc`/`inputenc`；
   而 `eikonal.math:formula->latex` 把希腊字母写成 Unicode（本文件 15 种：Δ Φ α β
   γ δ ε μ ξ π τ ω ≳ ⟨ ⟩），pdflatex 直接报 `Unicode character … not set up`。
4. **临时通道**：`paper13/draft/quapi/export-pdflatex.py` 扫出文件里实际出现的
   非 ASCII 字符，按表补 `\newunicodechar{…}{\ensuremath{…}}` 并加
   `fontenc/inputenc/lmodern/amssymb/geometry`；之后两遍 `pdflatex` 12 页、
   0 error、无 Overfull。这个脚本是绕行，不是出口。
5. **引用形态**：`\hyperlink{bib:key}{(Author Year)}`。对 XR1 的设计是对的
   （不依赖 `\cite`/bibtex，键序与首次引用一致），但投稿模板通常要 `\cite`，
   且 `\hyperlink` 目标要求同一文件里有 `\hypertarget`，拆章 `\include` 时会断。

## 2. 工作包

| # | 工作包 | 内容 | 验收 |
| :-- | :--- | :--- | :--- |
| EX4.0 | 标题层级（已做） | `eikon-heading-level`（`:level` → `:heading-level` → 1，1–6 夹紧），`eikon-latex-block` 与 book 章检测都改用它 | 6/24 的 `\section`/`\subsection` 计数；一层、二层各一例的断言进 EX4.5 审计 |
| EX4.1 | 前导与引擎 | 抽 `eikon-latex-preamble (engine)`：`:xelatex` 保持现状（含 `ctex`）；`:pdflatex` 加 `fontenc/inputenc/lmodern/amsmath/amssymb/geometry/microtype`，不加载 `ctex`。`eikon-export-latex` 加 `:engine` 关键字，缺省与 `*eikon-latex-engine*` 一致；`eikon-export-pdf` 复用同一个函数，保证「导出的 .tex」与「直接出 PDF」同源 | 同一份 quapi 在 `:pdflatex` 下两遍 0 error；在 `:xelatex` 下产物与今天字节级一致（除前导）；中文 caption/标题存在时自动拒绝 `:pdflatex` 并给出明确消息 |
| EX4.2 | Unicode 数学 | 首选在 `eikonal.math` 的 latex 导出加符号通道：`*latex-symbol-style*`（`:unicode` 默认 / `:ascii`），ASCII 时按希腊/关系符表输出 `\alpha`、`\langle`、`\gtrsim` 等；`eikonal.eikon` 在 `:pdflatex` 引擎下绑定 `:ascii`。次选（仅当符号表不可行）才是导出层生成 `\newunicodechar` 表 | 导出文件里非 ASCII 只剩正文合法字符（`— – ’ “ ” …`）；`pdflatex` 无 `Unicode character` 错误；`:unicode` 产物字节不变（XeLaTeX 路径零回归） |
| EX4.3 | 引用通道 | `:citations :hyperlink|:cite`（缺省 `:hyperlink`，XR1 语义不变）。`:cite` 写 `\cite{a,b}`（键序=首次引用序），文献表二选一：先做 `thebibliography`（改动小），`.bib` + bibtex 留作后续；拆章 `\include` 时文献表回归主文件 | `:cite` 的键集合与 ebib 记录一致、顺序等于首次引用；`:hyperlink` 产物与今天字节级一致；`\include` 场景下 `\cite` 能解析到主文件文献表 |
| EX4.4 | 版式碎片 | `equation*`+`\tag`+`\label` 与 hyperref 的 anchor；`thebibliography` 条目之间因源码 `:line` 带进的多余空行；行内公式紧贴标点造成的「`,…` 单独起行」字距（`segment,⟨公式⟩` 一类，已在 quapi 手工绕开，需在导出层规范化空白） | quapi 重导后无「标点单独起行」；文献表无多余空行；公式编号/引用在 hyperref 下不重复锚点 |
| EX4.5 | 回归审计 | 新建 `dev/audits/check-eikon-latex-compile.lisp`：仓库内 fixture（quapi 或最小两级标题样例）→ 导出 → 有 `pdflatex` 就两遍编译，断言 0 error、页数 > 0、`\section`/`\subsection` 计数、无非 ASCII 数学、`thebibliography` 与 `\cite` 一致；无 `pdflatex` 时显式 `@@@ 跳过`，不假绿 | 单条审计全绿/显式跳过；`--only 'eikon-latex-compile'` 可跑；不新增日常 8 条核心门禁（按 dev/audits/README 边界） |
| EX4.6 | 收口 | 文档：`eikonal.eikon/README`（导出前置条件与两个引擎）、EX1 归档补「LaTeX 前导/引擎」边界；EX4.2 落地后删掉 `paper13/draft/quapi/export-pdflatex.py`（临时脚本） | 文档与实现一致；quick 绿；quapi 复现命令写进 README（export → 编译 → 12 页） |

## 3. 设计要点

### 3.1 前导

前导现在写在 `eikon-export-latex` 里（`\documentclass` + 固定宏包串）。把它抽成
`eikon-latex-preamble (document engine)`，按引擎分叉，其余（title/author/date、
`\begin{document}`）不动。判据不是「哪个引擎更好」，而是：**同一份文档，导出
的 .tex 与 `eikon-export-pdf` 出的 PDF 必须来自同一份前导**，否则两边会再次漂移。

中文是硬边界：style 的图/表 caption 与交叉引用文字是中文（XR1 已把 `\label`
ASCII 化），`ctex` 一旦需要就只能 XeLaTeX。所以 `:pdflatex` 要么在检测到中文
caption 时拒绝并说明，要么只用于全英文文档（quapi 属于后者）。

### 3.2 Unicode 数学

`node->latex` 的 `math-variable` 走 `latex-symbol-command`，现在对 `β` 这类名字
原样输出字符。加一个动态变量比改调用链便宜：

```lisp
(defvar *latex-symbol-style* :unicode)   ; :unicode | :ascii
```

ASCII 表要覆盖 `+greek+`、关系符（`≤ ≥ ≠ ≈ ≳`）、定界符（`⟨ ⟩`）、`→ ∂ ∞ ± ×`
与 `† ‡`；查不到的字符保留 Unicode 并**记一条 warning**（不静默），这样 EX4.5
的审计能把新符号捡出来。难点是 `\mathrm`/`\hat` 里的多字母名与正文破折号——
后者不归它管，留给 `inputenc`。

### 3.3 引用

XR1 的选择（字面号 + `\hyperlink`）对「单文件、不跑 bibtex」是对的，代价是
拆章与投稿模板。`:cite` 通道不推翻它：键序仍由引用索引给，`thebibliography`
仍由文档的 bibliography 块生成，只把 `\hyperlink{bib:key}{text}` 换成
`\cite{key}`（并把 `\hypertarget` 留在文献条目上，供 `\hyperlink` 混用）。

## 4. 出口判据

1. **层级**：fixture 的 6 个一级 + 24 个二级标题导出为 `\section`/`\subsection`；
   审计断言计数，不再只看「有没有标题」。
2. **pdflatex**：导出的 `.tex` **不借任何外部脚本**，两遍 `pdflatex` 0 error，
   页数 > 0；quapi 复现 12 页。
3. **Unicode**：`:pdflatex` 产物非 ASCII 仅剩正文（`— – ’ “ ” …`）；`:xelatex`
   产物与今天字节级一致。
4. **引用**：`:cite` 键集合/顺序正确，`:hyperlink` 默认路径零变化。
5. **审计**：`check-eikon-latex-compile` 全绿或显式跳过；quick 门禁不受影响。
6. **文档**：`eikonal.eikon/README` 写明两个引擎与前置条件；临时脚本删除。

## 5. 文件所有权

| 文件 | 动作 |
| :--- | :--- |
| `eikonal.eikon/export-latex.lisp` | 前导分叉、`:engine`/`:citations` 关键字、`eikon-heading-level`（已改） |
| `eikonal.math/latex-export.lisp` | `*latex-symbol-style*` 与 ASCII 符号表、未知字符 warning |
| `eikonal.eikon/tests/` | 导出快照（层级/前导/引用）回归 |
| `eikonal.math/tests/`（latex 导出） | ASCII 通道单测 |
| `dev/audits/check-eikon-latex-compile.lisp` | 新建审计（pdflatex 缺失时显式跳过） |
| `documentation/tasks/EX4-latex-export-compile.md` | 本文件 |
| `paper13/draft/quapi/export-pdflatex.py` | 临时脚本，EX4.2 落地后删除 |

只 `git add` 自己改的文件；跨仓改动分开提交。

## 6. 风险

- **中文边界**：`ctex` 只在 XeTeX 下加载。一旦文档里有中文 caption/标题，
  `:pdflatex` 必须拒绝而不是产出半坏的 PDF；判定要基于文档实际文本，不要基于
  style 名字。
- **`\tag` 与 hyperref**：`equation*` + `\tag{n}` + `\label` 在 hyperref 下每条
  公式都会建锚点，重导两次可能报重复 destination；EX4.4 要一并核对。
- **符号表覆盖**：`formula->latex` 的符号集合随输入增长（`ψ`、`Ω`、`∓`…）。
  未知字符必须 warning + 审计可见，不能静默降级成 Unicode 让 pdflatex 在编译期
  才炸。
- **字节级回归**：`:xelatex` 默认路径必须零变化，否则 EX1 的导出快照全红；
  改动集中在新分支上，默认分支只多一次 `engine` 参数透传。
- **audit 依赖外部二进制**：`pdflatex` 不保证存在。审计要能区分「跑过且绿」、
  「跑过且红」、「没装所以跳过」三种结果，不能把跳过算成绿。

## 7. 结果

### EX4.0（已提交 `a8e0e37`）

- `eikonal.eikon/export-latex.lisp`：新增 `eikon-heading-level`，先 `:level`
  后 `:heading-level`，1–6 夹紧；`eikon-latex-block` 与 book 章检测共用。
- 验证：`check-eikon-book`、`check-eikon-format` 通过；quapi live 导出
  6 `\section` + 24 `\subsection`（之前全是 `\section`）。
- 其余（`:engine` 前导分叉、ASCII 数学、`:cite`、版式、`check-eikon-latex-compile`
  审计）未开工。

## 8. 进度

- 2026-11-27：立项。EX4.0（标题层级）随 quapi 首次 pdflatex 导出一起落地：
  `eikon-heading-level` 加入 `export-latex.lisp`，live image 重编译后
  quapi 导出为 6 `\section` + 24 `\subsection`；临时用 `export-pdflatex.py`
  补 Unicode 映射，两遍 pdflatex 得 12 页 0 error。
