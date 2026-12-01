# AT1 · 数学阵列与表格（array / table）

> 状态：**完成**（2026-12-01；AT1.0–AT1.5 施工，AT1.6 设计后拆到独立窗口）。
> 来源：把 `mnd.tm` 转成 `~/Nutstore/Notes/sf/mnd.eikon` 之后的三次追问——
> 换行公式为什么不是 `tabular`、`array` 现在是什么状况、`cases` 的括号为什么两边都有。
> 中途已落地的两处修复（可延长分隔符的零件轮廓、`cases` 只留左括号）是本文的前置，
> 不重复规划。
>
> 定位：把**数学阵列**补齐到 LaTeX `array` 的水平，再把**文档表格**里已有的两处真源
> 收口。不引入 LaTeX 的环境层，也不把文本表格塞进公式。
>
> 拥有文件（当时）：本文；`../eikonal.math/` 的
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

### 3.7 显示级 `math-align`（AT1.6：设计在此，施工拆到独立窗口）

`array` 能对齐，但换不来行号。要“等号对齐 + 每行编号”，只能在**公式对象层**引入
align 环境：`math-align`（仍是**一个** `inline-object`，不破原子性），行 = 独立公式 +
对齐点 + 可选行号。

**节点与页面格式**（拟）：

```lisp
(defclass math-align (math-node)        ; arguments = math-align-row …
  ((%aligns :initarg :aligns)))         ; 列对齐（:right :left …）

(defclass math-align-row (math-node)
  ((%label :initarg :label)             ; 行级标签（"eq:first"），可空
   (%number :initarg :number)           ; 行级编号；NIL = 不编号
   (%align-offset :initarg :align-offset))) ; 对齐点在 content 里的字符/格偏移

;; 页面：仍是普通构造器调用，不引入 LaTeX 环境层
(align* ((row (list (seq … #\= …)) :label "eq:first" :number 1)
         (row (list (seq … #\= …)) :label "eq:second" :number 2))
        :aligns (:right :left))
```

**排版**：每行先按 `:align-offset`（或第一个关系符）切成左/右两段，左段右对齐到公共
轴、右段左对齐，整行平移到同一 x；行间用 `rowsep` 的倍数，行号贴在公式对象右边缘
（和今天的整块编号同一条右边界）。对齐轴由所有行左段的最大宽度决定，轴 x 落在公式
盒内部。

**编号与引用**：这是最大代价。今天 `formula-numbering.lisp` 把 `:label`/`:number`
放在**整个 formula 对象**上，`number-document-formulas` 依次写回对象；行号要求
`math-align` 持有 `:row-numbers` 列表，文档编号器按行递增、把 `(ref "eq:x")` 解析
到行标签。影响面：

- `number-formulas` / `number-document-formulas` 返回与写回的粒度；
- LaTeX 导出：`\begin{align}` 的每行 `\label`/`\tag`（或 `align*` + 手工 `\tag`）；
- LaTeX/MathML 导入：`align` 环境与 `<mtable>` 每行标签；
- 页面格式：行级属性进 `align*` 的 row 参数（不新增顶层构造器）；
- 公式编辑器：行 = 公式对象内的可停 cell；插/删行、Tab 跨行、行内对齐点编辑。

**断页**：行是天然断点；要让分页器在行之间切，`math-align` 必须像 L5 的长公式一样
暴露 piece（每行一个 piece），且行号随 piece 走。当前 `formula-break-pieces` 的
piece 是“断点单元”，行级 piece 可以直接复用，但页面构建要接受“一个 inline-object
跨页”——这会动 `document-position`/选区在公式对象内的坐标模型。

**决定（2026-12-01）**：AT1.6 不在本窗口施工，按 §7.4 单独排期。理由是编号/引用/
断页三项都要改公式对象之外的系统（document 编号、两种导出、分页），与本窗口
“格式词汇 + 排版内核 + 表格收口”的范围不同；强行合并会让 AT1.0–AT1.5 的验收面
失控。上面的节点/页面/编号/断页设计作为下一窗口的起点，`array`/`aligned` 已经
给出“等号对齐”的可用形态，行号是独立的增量。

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

**状态：完成（2026-12-01，AT1.0–AT1.5 施工，AT1.6 设计后按 §3.7 拆出独立窗口）。**

### 8.1 各阶段

| 阶段 | 落地 | 证据 |
| :--- | :--- | :--- |
| AT1.0 | `array`/`aligned` 键入模板 + 调色板说明 | `check-formula-input` 414 条（+3） |
| AT1.1 | 阵列插/删行、插/删列模型函数 + 4 条 M-x 命令 | `check-formula-input` 425 条（+11：行/列、路径、焦点、`:aligns` 同步、命令可找到） |
| AT1.2 | `math-array` `%attributes` 槽、`array*`、白名单/导出、`:cell-style` | `check-math-nodes` 38 条、`check-math-forms` 210 条、导出基线 238→239 |
| AT1.3 | `layout-grid`（规则线/colsep/rowsep）+ `array*` 属性 | `check-math-forms` 217 条（+7）、typesetting 668 项 |
| AT1.4 | 列跨度 `grid-cell`；行跨度明确降级 | `check-math-forms` 223 条（+6）、cell 不变量 1909 条、导出基线 239→240 |
| AT1.5 | 文档表格 `:aligns` 单真源 + `:rules`/`:header` + `tabular` 列规格 | 核心检查 380 条（document 协议 238）、markdown 5 文件全 PASS（tree 67）、eikonal.eikon 10 文件 9 PASS（book 67） |
| AT1.6 | 设计（§3.7）+ 拆窗口决定 | 设计中的节点/页面/编号/断页四项；未施工 |

### 8.2 改了哪些文件

- **eikonal.math**（提交 `e982c69` / `376e2da` / `32ac6c7` / `c4502c0` / `d99030f` /
  `8883b41` / `d98ce2d`）：
  `nodes.lisp`、`node-typeset.lisp`、`structure.lisp`、`input-mode.lisp`、
  `typesetting/mlist.lisp`、`typesetting/node.lisp`、`packages.lisp`、`README.md`、
  `eikonal-package.sexp`；测试 `tests/check-{formula-input,math-nodes,math-forms,
  math-constructors,formula-cell-invariant,api-exports}.lisp`、`tests/quoted-forms.lisp`。
- **eikonal**（提交 `629e6bb7` / `31c621c3` / `cea76d4d`）：`code/typesetting/engine.lisp`（表格排版读表级
  `:aligns`）、`dev/checks/check-document-model.lisp`（+3 条表格属性契约）、本文。
- **eikonal.markdown**（提交 `d153c46`）：`tree.lisp`（单元格不再写 `:align`）、
  `tests/check-markdown-tree.lisp`。
- **eikonal.eikon**（提交 `3b3e714`）：`export-latex.lisp`（`:aligns`/`:rules` 列
  规格、`\hline`）、`tests/check-eikon-book.lisp`（+2 条）。

### 8.3 跑过的命令与数字

- `cd eikonal.math && make test`：42 个检查文件全 PASS；typesetting 668 项 0 失败。
- `cd eikonal && make test`（快照 + 本改动）：核心检查 380 条 0 失败
  （document 协议 238、API 35、model/transaction/paths/run 全绿）。
- `cd eikonal.markdown`：5 个检查文件全 PASS（61 / 14 / 11 / 42 / 67 项，各 0 失败）。
- `cd eikonal.eikon`：10 个检查文件 9 PASS（book 67 项含新增 2 条）；唯一红的
  `check-eikon-include` 在 `document-insert` 的 `document-position 0.0:0` 上报
  `DOCUMENT-BOUNDARY-ERROR`。该测试不导出表格、不碰本窗口任何文件；在清洁的
  后-SM1 树上复现，判定为当前树既有的 document/include 问题，不是 AT1 回归
  （需要单独排期；本窗口没有改 document-insert/position）。
- 版面证据（固定度量的探针）：同一表格 `:aligns (:right :center :left)` 的首格文字
  x = 30.0 / `(:center …)` = 18.0 / `(:left …)` = 6.0；`array*` 默认尺寸与
  `array-form` 逐项相等（含两行）；`:inline` 格的 frac 高度等于
  `(style :text (frac 1 2))` 且低于 `:display`。

### 8.4 遗留

- **行跨度**（`:row-span > 1`）：基于行的网格无法把一个盒放在多行旁边；当前
  `grid-cell` 明确报错（不静默画错）。真要支持需要二维排布（列 vlist 或负 kern
  补偿），单独立项。
- **AT1.6 `math-align`**：设计和拆分理由见 §3.7；编号/引用/断页三项跨出本窗口。
- **真实窗口验收**：`:rules`/`:cell-style`/跨度目前的证据是盒树/度量/导出/探针；
  鼠标与真实窗口的视觉验收仍按 AGENTS.md 由人做。
- **`check-eikon-include` 红**：当前树在 include 测试的 document-insert 上报
  boundary error，与 AT1 无关，需要单独排期（本窗口没碰 document-insert）。
- **`mnd.eikon` 的 34 个 `array-form`**：未迁移（可选），旧页面写回仍是
  `array-form`，逐字节不变。
- **booktabs**：`tabular` 的表头/行线用 `\hline` 而不是设计草稿里的
  `\toprule/\midrule`——booktabs 的规则线与 `|` 竖线共存会断线，而 AT1.5 同时
  要支持 `:rules` 列线；这是一处有意的取舍。

### 8.5 归档

本文完成后移入 `documentation/archive/2026-12-AT1-array-and-table.md`，并在
`documentation/archive/README.md` 与本目录 `README.md` 更新索引。
