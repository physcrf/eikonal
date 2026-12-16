# 表格（Tables）

> 状态：current；最后核对：2026-12-11（S4 之后；3x3 fixture 与 261 停点验证）。
>
> 本文是表格的**可写真相**：节点形态、单元格内容规则、列宽/折行、路径位置与
> 光标导航。跨主题词汇与所有权见 [model-and-interaction.md](model-and-interaction.md)；
> 位置语义仍以 [document-model.md](document-model.md) 为准。

## 0. 一句话

**表格是 block 结构（table → row → cell）；单元格是一个段落；列宽/折行由排版层算；
光标在单元格文字的路径位置上走。**

## 1. 节点形态

| 层 | kind | 说明 |
| --- | --- | --- |
| 表 | `:table` | children 是 `:table-row`；attributes 里有 `:aligns`、`:caption` 等 |
| 行 | `:table-row` | children 是 `:table-cell`；行高由本行最高单元格决定 |
| 格 | `:table-cell` | children 是**一个段落**（文字 + 行内对象） |

- 表/行/格都是普通 `block` 节点：有 kind、children、attrs，走 document 事务与路径
  （[document-model.md](document-model.md) §2）。
- 单元格内容**只能是一个段落**：文字 run、行内对象可以；`:line-break` 和 `:block`
  在 **document 写入边界**就被拒绝（`make-block` / `normalize-document-nodes` /
  嵌套 replace 的 shape 校验），不会等到排版才报「段落里出现 :LINE-BREAK 节点」。
  多行单元格只来自长文字的**软换行**。
- 对齐：`table` 的 `:aligns`（按列）是表级真源；`table-cell` 的 `:align` 是显式覆盖。
- 表头：`:table-header` 只影响显示（粗体/底色），**不写进内容语义**。

### 1.1 扁平兼容形态

排版层也认识「扁平 `:table`」：children 直接是文字 + `:line-break`，没有
`:table-row`/`:table-cell`。列宽按每行文字里的 `|`（优先）或 Tab 切分、取各列最宽
（`%split-table-row` / `%table-column-widths`）。这种形态只用于投影/兼容路径；
**编辑与光标仍按文字位置走**，没有单元格概念。新建表格用行/格树。

## 2. 排版

- 列宽 = 该列所有单元格内容的最大宽度 + 两侧 padding（每侧 6px）；表格总宽超过可用
  宽时按比例压缩列盒，单元格在窄列里折行；压不到最小列宽（padding + 一个宽字符）时
  保留最小宽、由外层裁切。
- 单元格盒宽统一为列盒宽；每行单元格撑到本行最高格，短格的框/命中区也补齐。
- 空单元格也有一条内容行（字体行高，位置是单元格尾隙），所以它的光标有几何；
  不会出现「空表格格里光标不可见」。
- 每个盒带 `PATH`：表路径 + 行下标 + 列下标（+ 单元格内文字路径），所以命中/光标能
  按路径回到 document。
- `:caption` 生成一行 caption，行/表高度把它算进去。
- 表格/代码卡这类「含块盒的行」按相交绘制，视口比表格矮时不会整块消失
  （[typesetting.md](typesetting.md) §绘制）。

## 3. 位置与光标

- 表格在文档里占一个缝隙；光标**不**停在 `table`/`table-row`/`table-cell` 这些块
  路径上——块路径在判断几何前折到块内第一叶（[caret.md](caret.md) §1.1）。
- 单元格文字的位置形如 `#(表 行 列 [内层…])` + offset；左右键在单元格内按字符走，
  到格边界按文档缝隙继续。
- 上下键：同一行里**不同单元格**的缝隙算同一 y，纵向上/下必须真的换 y（0.5 容差），
  所以从一行到下一行走的是「下一行的同一列」而不是在本行里换格。
- goal column：上下移动带目标 x；短单元格里 x 超宽时落在格的右缘（offset = 文字末尾）。
- **列间零宽边界**：列与列之间没有间隙时，前一列的右缘和后一列的左缘是同一个 x；
  命中归前一格。`check-cursor-motion` 的「保持列号」按这个行为记录（见 §6）。
- 表格的插入/切格命令在 `.eikon` 模式：`C-c C-t`（插入/切换单元格）；模式与键位
  细节见 [eikon-mode.md](eikon-mode.md) §4。

## 4. 事务与撤销

- 表格/行/格都是 document 节点：插入/删除/改属性走 document 事务，undo 由 document
  历史负责；对象编辑（单元格里的公式）走 object-edit epoch（[math-mode.md](math-mode.md)）。
- 只读对话转录里的表格是投影，不可编辑；命中/选择用 presentation。

## 5. 验收

| 探针 | 覆盖 |
| --- | --- |
| `check-table-cell-up-down` | 单元格 ↑/↓ 不原地转圈（14/0） |
| `check-caret-escape` | 3x3 表格 + 两个软换行单元格；261 停点，纵向/横向 3/0 |
| `check-cursor-motion` | 表格第一行、下一行同列、零宽边界归前一格（39/0 中的表格式） |
| `check-caret-cell-involution` | 表格缝隙上的左右互逆/歧义（4/0） |

## 6. 已知限制

- **合并单元格/跨行未实现**：没有 `row-span`/`col-span`；探针 fixture 是三行三列。
- **单元格不能放块或换行**：document 构造/插入时会报错（不再是排版期错误）；多行
  只能靠软换行；需要多段内容时，当前模型不支持。
- **零宽列边界**：相邻单元格缝隙同 x 时命中有歧义，现行归前一格（见 §3）。
- **扁平表格没有单元格**：只有文字位置，没有行列导航；新内容不要再用这种形态。
- 表格比可用宽还窄时列宽按内容；没有「等宽列」或手工列宽属性（`:aligns` 只管对齐）。

## 7. 相关

- [model-and-interaction.md](model-and-interaction.md)：统一词汇/不变量
- [document-model.md](document-model.md)：block 节点与位置语义
- [document-contract.md](document-contract.md) §6：块内路径位置
- [typesetting.md](typesetting.md)：列宽/折行/盒与绘制
- [caret.md](caret.md)：光标格、纵向移动、零宽边界
- [eikon-mode.md](eikon-mode.md)：表格命令与键位
- [rich-text.md](rich-text.md)：单元格里的行内对象
