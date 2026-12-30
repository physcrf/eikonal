# 表格（Tables）

> 状态：current；最后核对：2026-12-30。本文是表格的可写真相：节点形态、单元格规则、列宽/折行、路径与
> 光标导航。跨主题词汇见 [model-and-interaction.md](model-and-interaction.md)；
> 位置语义见 [document-model.md](document-model.md)。

## 1. 节点形态

| 层 | kind | 说明 |
| --- | --- | --- |
| 表 | `:table` | children 是 `:table-row`；attributes 有 `:aligns`、`:caption` 等 |
| 行 | `:table-row` | children 是 `:table-cell`；行高取本行最高单元格 |
| 格 | `:table-cell` | children 是**一个段落**（文字 + 行内对象） |

- 三层都是普通 `block` 节点（kind/children/attrs），走 document 事务与路径
  （[document-model.md](document-model.md) §2）。
- 单元格只能是一个段落：`:line-break` / `:block` 在 document 写入边界
  （`make-block` / `normalize-document-nodes` / 嵌套 replace shape 校验）即被拒绝；
  多行只来自软换行。
- 对齐：表的 `:aligns` 按列，是表级真源；单元格 `:align` 是显式覆盖。
  `:table-header` 只影响显示（粗体/底色），不进内容语义。
- **扁平兼容形态**：`:table` children 直接是文字 + `:line-break`，排版层按 `|`
  （优先）或 Tab 切列（`%split-table-row` / `%table-column-widths`）。只用于投影/
  兼容，没有单元格概念，编辑与光标按文字位置走；新建不用它。

## 2. 排版

- 列宽 = 该列最宽单元格的自然宽 + 每侧水平 padding 10px、上下 padding 8px；自然宽按**实际排版内容**量
  （公式、交叉引用等 inline-object 也算，不按会被投影成空串的纯文本量）；超可用宽
  时按比例压缩列盒并折行；压到最小列宽（padding + 一个宽字符）后保留最小宽、由
  外层裁切。
- 单元格盒宽统一为列盒宽；短格撑到本行最高格，框/命中区补齐。内边距与左右/居中
  对齐只移内容盒一次（行自己的 X 由父块加，不能重复）。
- 空单元格也有一条内容行（字体行高），光标有几何。
- 每个盒带 `PATH`（表 + 行下标 + 列下标 [+ 单元格内文字路径]），命中/光标按路径
  回到 document。`:caption` 是生成文本、按可用宽折成多行并计入块高；外框/强调条
  只围表格网格，题注在框外。网格在表块内水平居中（题注/可用宽比网格宽时），
  文档视图里表格块也与图片一样按段落居中对齐。
- 显示（`PAINT-BLOCK-FRAME`）：圆角卡片外框；不再逐格画竖/横
  网格线，只有表头底色、交替行淡底纹（`surface-1`，奇数数据行）、行间
  `border-subtle` 细分隔线；表头第 0 行文字经 `:table-header` 加粗。
- 含块盒的行按相交绘制，视口比表格矮时不会整块消失
  （[typesetting.md](typesetting.md)）。

## 3. 位置与光标

- 表格占文档一个缝隙；光标**不**停在 table/row/cell 块路径上，块路径在判几何前
  折到块内第一叶（[caret.md](caret.md) §1.1）。
- 单元格位置形如 `#(表 行 列 [内层…])` + offset；左右键按字符走，到格边界按文档
  缝隙继续。
- 上下键：同一行不同单元格的缝隙算同一 y，纵向必须真的换 y（容差 0.5），所以从
  一行到下一行走下一行同一列。goal column 超宽时落在格右缘（offset = 文字末尾）。
- **列间零宽边界**：相邻格缝隙同 x 时命中归前一格。
- 插入/切格命令在 `.eikon` 模式：`C-c C-t`
  （[eikon-mode.md](eikon-mode.md) §4）。

## 4. 事务与限制

- 插入/删除/改属性走 document 事务，undo 由 document 历史负责；单元格内公式编辑走
  object-edit（[math-mode.md](math-mode.md)）。只读转录里的表格是投影，命中/选择
  用 presentation。
- 已知限制：合并单元格/跨行未实现（无 row-span/col-span）；单元格不能放块或换行；
  零宽边界命中归前一格；扁平表格无行列导航；没有等宽列或手工列宽属性。
- 探针：`check-table-cell-up-down`、`check-caret-escape`、`check-cursor-motion`、
  `check-caret-cell-involution`；列宽/折行由 typesetting 测试覆盖。
