# AT1 · 数学阵列与表格（array / table）

> 状态：**design**（2026-12-01；规划完成，未开工）。
> 来源：把 `mnd.tm` 转成 `~/Nutstore/Notes/sf/mnd.eikon` 之后的三次追问——
> 换行公式为什么不是 `tabular`、`array` 现在是什么状况、`cases` 的括号为什么两边都有。
> 中途已落地的两处修复（可延长分隔符的零件轮廓、`cases` 只留左括号）是本文的前置，
> 不重复规划。
>
> 定位：把**数学阵列**补齐到 LaTeX `array` 的水平，再把**文档表格**里已有的两处真源
> 收口。不引入 LaTeX 的环境层，也不把文本表格塞进公式。
>
> 拥有文件（开工时）：本文；`../eikonal.math/` 的
> `nodes.lisp`、`node-typeset.lisp`、`structure.lisp`、`structure-path.lisp`、
> `latex-export.lisp`、`latex-import.lisp`、`mathml-export.lisp`、`typesetting/mlist.lisp`；
> `../eikonal/code/typesetting/engine.lisp`、
> `../eikonal/code/gui/clim-esa/document-table-actions.lisp`；
> `../eikonal.eikon/export-latex.lisp`；`../eikonal.markdown/tree.lisp`；
> 检查：`../eikonal.math/tests/check-{math-forms,formula-input,latex-export,latex-import,mathml-export}.lisp`、
> `../eikonal/dev/checks/check-document-model.lisp`；文档入口
> `../README.md`、[README.md](README.md)。
> 窗口规则见 [README.md](README.md)；能力事实以 [../status.md](../status.md) 为准。

## 0. 一句话

数学网格（`array`）与文档表格（`:table` 块）**保持两族节点**——公式是原子对象、
表格是块——但共用一套**格式词汇**（`:aligns` / `:rules` / `:colsep` / `:rowsep` /
`:cell-style`）和**一个排版内核**（`layout-grid`）；页面格式、路径语义、撤销语义都不变。

## 1. 现状与缺口

### 1.1 已经有的

- **数学网格**：`math-array` + `array-form`（`eikonal.math/nodes.lisp:500`）；`row`
  （`:487`）、`matrix`（`:491`）、`grid`（`:582`）、`aligned`（`:600`）、
  `cases`（`:593`，左花括号 + `(:left :left)`）。
- **排版**：`typeset-node ((node math-array))`（`node-typeset.lisp:534`）→
  `tex:make-matrix-noad … :align`；`make-matrix`（`typesetting/mlist.lisp:681`）
  做列宽（各行最大值）、列/行间距（固定 `quad/2`）、`\vcenter` + 上下 `quad/4` 留白。
- **编辑**：单元格路径是 `(1 r c)`（下标 0 是 alignments；实测 `(1 0)`/`(2 1)` 有效、
  `(3 0)` 无效）；Tab 按行优先走空槽（`tests/check-formula-input.lisp` §3c）；
  结构编辑统一走 `node-from-arguments`（`structure-path.lisp:54,60,122`）。
- **序列化/导出**：页面写回 `(array-form (quote (:l :c :r)) (row …) …)`
  （`mnd.eikon` 里 34 处）；LaTeX `\begin{array}{rcl}`（`latex-export.lisp:611`）、
  导入认 `l/c/r`（`latex-import.lisp:294-311`）；MathML `<mtable columnalign>`（`mathml-export.lisp:348`）。
- **文档表格**：`:table` / `:table-row` / `:table-cell` 块（`code/typesetting/engine.lisp:271`
  `%typeset-table-block`，折行 + 按窗宽压列 + `+table-cell-padding+`）；单元格 `:align`
  （`engine.lisp:194`）；插/删行、插/删列、排序命令
  （`code/gui/clim-esa/document-table-actions.lisp:198-258`）；LaTeX 导出成 `tabular`
  （`eikonal.eikon/export-latex.lisp:537`）。

### 1.2 缺口

| 缺口 | 证据 |
| :--- | :--- |
| 数学 array 没有列线/行线、没有间距参数 | `make-matrix` 里 `gap = quad/2`、`pad = quad/4` 都是硬编码 |
| 数学 array 不能控制单元格样式 | 单元格用**外层样式**：同一 `frac` 单独 `h+d = 1315244sp`，在 array 里 `1642924sp`（只多留白，没变小）；LaTeX 的 `array` 单元格是 `\textstyle` |
| 没有 `array`/`aligned` 键入模板 | `structure.lisp:1340-1347` 只有 `matrix`/`pmatrix`/`bmatrix`/`vmatrix`/`cases` 家族；`+formula-template-names+`（`:1425`）同样没有 |
| 没有行列增删命令 | 文档表格有整套命令，公式 array 一个都没有 |
| 没有跨度 | 无论学 TeX 的 `\multicolumn` 还是 TeXmacs 的单元格参数，现在都没有对应物 |
| 文档表格对齐有**两处真源** | 表级 `:aligns`（`document-table-actions.lisp:121,165` 维护、`eikonal.markdown/tree.lisp:89` 写入）与单元格 `:align`（`engine.lisp:194` 排版读） |
| 文档表格 LaTeX 导出的列规格恒为 `l` | `eikonal.eikon/export-latex.lisp:537` 用 `(make-string columns :initial-element #\l)`，`:aligns`/规则线都没进 `\begin{tabular}{…}` |
| 多行公式没有行号 | `label`/`number` 是**整块**公式的（`formula-numbering.lisp`）；用 `array` 模拟 `eqnarray` 时，每行不能单独编号 |

## 2. 非目标

- **不**把 `tabular` 搬进公式：文本表格留在 `:table` 块（单元格是段落，本来就能放行内
  公式）；数学网格留在 `array`。这与 LaTeX 的 `array`/`tabular` 二分、TeXmacs 的
  `<table>`/`<tabular>` 二分一致。
- **不**在公式里放块：公式是一个 `inline-object`，这条原子性不动。
- **不**引入 LaTeX 的环境层（`\begin{…}`）：eikonal 的"环境"就是公式对象的
  `:style :display/:inline` 加构造器种类。
- **不**给数学格做折行或 `p{}` 列宽；那是文档表格的职责。
- **不**为了让新构造器工作而放宽页面白名单（未登记算符 → 占位 → 整页只读，这是契约）。

## 3. 设计

### 3.1 三层：内容 / 格式 / 内核

```
内容（数学）  math-array  ─ arguments (alignments row…)，row = math-row，格 = 公式节点
内容（文档）  :table → :table-row → :table-cell（块），格 = 段落（可含行内公式）
格式（新）    容器上的 plist：:aligns :rules :colsep :rowsep :cell-style
内核（新）    layout-grid：列宽 / 对齐 / 规则线 / 跨度 / 间距（两边共用）
```

参照系取舍：**取 TeXmacs 的"格式与内容分离"**（`tformat` 的做法），
**取 LaTeX 的"列规格 + 行间规则线"**（`{r|cl}` 与 `\hline`）；
不取 TeXmacs 的"表格是文档树一等结构"（eikonal 的公式是原子对象），
也不取 LaTeX 的宏级实现（没有节点/路径/撤销语义）。

### 3.2 格式词汇（两边同一套）

| 键 | 取值 | 默认 | 说明 |
| :--- | :--- | :--- | :--- |
| `:aligns` | `(:left :center :right …)` | 必需（数学）；文档表可由 codec 推 | 列对齐；缺列默认 `:center` |
| `:rules` | `:none` / `:rows` / `:columns` / `:all` / `(:top :bottom :header :between-rows :between-columns)` | `:none` | 规则线；文档表格的 `:header` 同时给表头语义（加粗 + `\toprule/\midrule`） |
| `:colsep` | 实数（quad 倍数） | `0.5` | 列间空隙；`0.5` = 今天的 `quad/2` |
| `:rowsep` | 实数（quad 倍数） | `0.5` | 行距；相当于 `\arraystretch` 的旋钮 |
| `:cell-style` | `:display` / `:inline` | `:display` | `:inline` = LaTeX `array` 的 `\textstyle`（**保持现状为默认**，见 §6） |
| `:span`（单元格） | `(:col-span 2 :row-span 2)` | 1 | AT1.4 才做 |

### 3.3 数学：`math-array` 加属性槽

```lisp
(defclass math-array (math-node)
  ((%attributes :initarg :attributes :initform nil
                :reader math-array-attributes)))

(defun array* (alignments rows &key rules (colsep 0.5) (rowsep 0.5) cell-style)
  ...)
```

**为什么放槽、不放 argument 0**：单元格路径是 `(1 r c)`，下标 0 是 alignments；插一个
参数会让所有路径与 `check-formula-cell-invariant` 的 1896 条不变量一起失效。放槽只需
给 `math-array` 补一个 `node-from-arguments` 方法保留 `:attributes`，其余节点零改动；
`document-shape` 只比 kind，不受影响。

**页面格式**（只在有属性时写出；旧页面零改动）：

```lisp
;; 旧（不变，reader 仍认；无属性时 writer 也写这个）
(array-form (quote (:right :center :left)) (row …) (row …))

;; 新
(array* (quote (:right :center :left))
        (list (row (var "G") #\= (seq …))
              (row (empty) #\= (seq …)))
        :rules (:top :bottom :between-rows)
        :colsep 0.5 :rowsep 0.5 :cell-style :display)
```

`array*` 必须加进 `nodes.lisp:987` 的页面白名单 `dolist`，否则页面读入即占位。

### 3.4 排版内核 `layout-grid`

把 `make-matrix`（`mlist.lisp:681`）里三件硬编码的事抽成函数：

```lisp
(layout-grid rows cell-boxes aligns
             &key (colsep 0.5) (rowsep 0.5) rules (cell-style :display) axis)
```

- 规则线：引擎已有 `new-rule`（`:rule` 叶节点，`typesetting/node.lisp:181`）；竖线用
  "定宽 hbox 包一条 rule"；
- `:cell-style :inline`：给每格套 `(style :text …)`（`math-style` 节点已存在）；
- 文档表格复用列宽/对齐/规则部分，**但保留**它自己的"格内折行 + 按窗宽压列"
  （`%typeset-table-block`）：共用内核，不共用单元格排版。

### 3.5 编辑命令（仿文档表格）

在 `eikonal.math/structure.lisp` 增：
`formula-array-insert-row-after` / `-delete-row` / `-insert-column-after` /
`-delete-column`；全部走 `node-from-arguments` + `formula-editor-replace-content`
（一元事务），焦点按行优先跟随（插行后落到新行的同一列）。
先只做命令（M-x / 调色板），不绑新键；键盘留给输入层（MI1/MI2）单独定。

同时把 `array`（2×2，`(:left :left)`）与 `aligned`（两行，`(:right :left)`）加进
`+formula-template-names+` 与 `formula-typed-template` 的分支。

### 3.6 文档表格收口

1. `:aligns` 为唯一真源：排版读表级（`%cell-line-boxes` 先查表级列对齐），
   单元格 `:align` 只作显式覆盖；markdown codec 停止重复写两份；
2. `:rules` 与 `:header` 进 block attributes（页面格式本来就是 attributes，不需要新构造器）；
3. `tabular` 导出的列规格按 `:aligns` + `:rules` 生成 `{r|cl}`，表头行加 `\toprule`/`\midrule`。

### 3.7 显示级 `math-align`（AT1.6，可能拆成独立窗口）

`array` 能对齐，但换不来行号。要"等号对齐 + 每行编号"，只能在**公式对象层**引入
align 环境：`math-align`（仍是**一个** `inline-object`，不破原子性），行 = 独立公式 +
对齐点 + 可选行号。代价：公式编号从对象级变"对象 + 行级"（`formula-numbering.lisp`）。
这一项影响面最大，**先设计、后决定是否本窗口做**。

## 4. 阶段

| 阶段 | 内容 | 页面/模型变化 | 验收 |
| :--- | :--- | :--- | :--- |
| **AT1.0** | `array`/`aligned` 键入模板 | 无 | `check-formula-input` 新增两条（`typed "array "` → `(array-form (:left :left) …)`） |
| **AT1.1** | 公式内行/列增删命令 | 无 | 新增 4 条：插行后旧行路径 `(2 0)`、焦点落新格、删列后 `:aligns` 同步、`(3 0)` 变无效 |
| **AT1.2** | `:cell-style` + `math-array` 属性槽 + `array*` + 白名单 | 新构造器 | `check-math-forms`：同一 `frac` 在 `:inline` 格里的 `h+d` 等于 textstyle 值；`check-math-nodes` 往返 |
| **AT1.3** | `:rules`/`:colsep`/`:rowsep` + `layout-grid` 抽取 | `array*` 写回 | 新条目：竖线 x = 列边界、`colsep 1.0` 宽于 `0.5`、`\vcenter` 不变；SVG 像素对比 |
| **AT1.4** | 单元格跨度 `(:col-span/:row-span)` | 新包装节点 | 合并格宽 = 两列 + gap；空位补洞不错位 |
| **AT1.5** | 文档表格：`:aligns` 收口 + `:rules`/`:header` + `tabular` 列规格 | 仅 attributes | `check-document-model`、表格导航检查、`check-latex-export`（eikonal.eikon 的 `tabular` 投影） |
| **AT1.6** | `math-align`（行号、行级断页） | 新对象类型 | 公式编号审计 + 断页审计；`mnd.eikon` 的 34 个 `array-form` 可逐个迁移（可选） |

## 5. 验收与度量

- `cd ../eikonal.math && make test`：42 个检查文件 + typesetting 668 项保持全绿；
  新增条目只在对应阶段加。
- `cd ../eikonal && make test`：文档模型/表格导航/导出检查全绿。
- `cd ../eikonal && make docs`：文档链接、退役术语、系统图不漂移。
- 版面度量（可复现）：同一内容 `array-form` vs `array* :rules (:columns)` 的宽度差 =
  规则线宽 × 列数；`:cell-style :inline` 的 `frac` 高度应等于 `(style :text (frac 1 2))`。
- 旧页面兼容：`mnd.eikon` 重新载入后 `array-form` 计数不变（34），无占位、无缺字。

## 6. 风险与取舍

| 风险/取舍 | 处理 |
| :--- | :--- |
| 属性槽 vs 把 alignments 换成 plist | 选槽：路径不动、形状干净；代价是一个 `node-from-arguments` 方法和一个新页面构造器 |
| `:cell-style` 默认从 `:display` 改成 `:inline`（LaTeX 行为）会让现有 34 个数组的版式集体缩水 | **保持 `:display` 为默认**，`:inline` 显式开启，并在 `documentation/typesetting.md` 写明与 LaTeX 的差异 |
| 规则线做成属性还是内容（TeX 的 `\hline` 是行间对象） | 先做属性（序列化短、命令简单）；AT1.4 跨度落地后再评估是否内容化 |
| 跨度会牵动列宽/行高两套计算与路径补洞 | AT1.4 单独立项评估；不通过就把 `\multicolumn` 映射成"合并到相邻格"的降级 |
| 文档表格 `:aligns` 收口会改已存页面 | 先让排版读表级、保留单元格覆盖；markdown 写两份的清理放到最后一步，`check-markdown-tree` 同步 |
| `math-align` 动编号系统 | AT1.6 先出设计（编号是对象级还是行级、`.eikon` 怎么写、旧页面怎么迁移），确认后再动手 |

## 7. 开工顺序与依赖

1. AT1.0（模板）→ AT1.1（行列命令）：不动模型，`mnd.eikon` 立刻可用。
2. AT1.2（属性槽 + `array*`）是 AT1.3/AT1.4 的前置；AT1.3 抽出 `layout-grid` 之后
   AT1.5 才能复用。
3. AT1.5 只碰 `eikonal/` 与 `eikonal.markdown/`、`eikonal.eikon/`，可与 AT1.2–AT1.4 并行
   （文件不重叠）；前提是没有别的窗口在改 `document-table-actions.lisp`。
4. AT1.6 单独排期；开工前先写设计小节。

## 8. 结果

未开工。完成后在本节写：改了哪些文件、跑过哪些命令、数字（检查条数、宽度/高度度量、
`mnd.eikon` 迁移计数）、遗留与归档位置。
