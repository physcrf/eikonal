# DO1 · 卡片/表格/代码框：从「字符拼的框」到「文档对象 + 绘制协议」（in-progress）

> 状态：**completed**（2026-12-07；DO1.1–DO1.5 全部落地）。
> 来源：作者 2026-12-07「表格框和代码框似乎也都是 text，所以不够现代；eikon 文档
> 在这方面给了充足的可扩展性，充分利用 lisp 特性再好好设计一下」。
> 相关：[TM1-theme-settings.md](TM1-theme-settings.md)（装饰值将来由主题给）。

## 0. 问题

提问选择框、代码框、表格框现在都是**字符拼的**（`╭─│┼`、`▸ [×]`、背景只染字形），
所以看起来「像终端里的 ASCII 画」，不是现代 UI。而 eikonal 的文档模型与排版引擎
**本来就有**画出来的能力（气泡、圆角卡已经在画），只是这三处没接上去。

## 1. 现状证据（2026-12-07 读码）

| 能力 | 位置 | 结论 |
| :--- | :--- | :--- |
| 文档节点类型 | `code/document/protocol-nodes.lisp:9/34/58/88` | `text-run` / `line-break` / `inline-object` / **`block`（`:block-kind` + `:children`）** |
| 行内对象盒 | `code/typesetting/clim/paint.lisp:12` | `typeset-object-box`：带 `object`、`width/height/depth`，还有 **`children` 子盒** |
| 绘制协议 | `code/typesetting/clim/paint-boxes.lisp:42/84/97` | `paint-typeset-text` / **`paint-typeset-object`** / `paint-typeset-piece`，第一个参数是 **painter**（后端） |
| 后端类 | `code/typesetting/clim/paint.lisp:133` | `typeset-painter`，GUI 特化走 `draw-inline-object`；导出设备同一条路径只画不记录 |
| 圆角绘制 | `eikonal.clim.extensions:draw-rounded-rectangle*`，`chat/chat-presentation.lisp:164` | 气泡/代码卡**已经在画** |
| 命中共用几何 | `chat/chat-presentation-paint.lisp:487` `chat-presentation-region-at` | 已有「几何表 ↔ 命中」的成熟做法 |
| 选择框现状 | `chat/questions.lisp` `chat-question-choice-nodes` | 纯 `text-run` + 字形底色 |

一句话：**引擎有对象盒与绘制泛型，选择框/代码框/表格框却都还停在「文字近似」。**

### 1.1 现状实测（截图 `local-projects/Pasted image.png`，745×471，用 PIL 量的）

| 量 | 实测 | 目标（dsh web CSS） |
| :--- | :--- | :--- |
| 高亮底色范围 | **98×21 px，只裹住字形** | 整行（40px 高、左右各 12px 内边距） |
| 卡片容器 | **没有**：文字直接落在面板上 | 圆角 `radius-xl` + 与页面不同的底色 + 四边留白 |
| 行距 | 23px（18px 字号，行高 ≈1.28） | 选项行 `min-height 40px` |
| 选项间距 | 71px（`选项 + 说明` 一组） | header 18px + 选项 8px 间隙 |
| 描边 | 无 | `0.5px` 半透明 |
| 提示/说明墨色 | 已淡（`shadow` face） | `--dsw-alias-label-dimmed` ✔ 已对齐 |
| 面板底色 | `#f2f3f4`，圆角 ≈20px | — |
| 文字色 / 高亮色 | `#16181c` / `#e3ecfd` | — |

结论：**淡墨分层已经对了，缺的是「容器」和「整行色带」** —— 恰好就是 §2.3 要画的两样。

## 2. 设计

### 2.1 卡片是 block，文字是孩子

```lisp
(doc:make-block :block-kind :card
                :children <text-run 列表>          ; 文字仍是文字
                :attributes (:spec <装饰 spec>))   ; 装饰是数据
```

- 文字**必须**仍是 `text-run`：可选、可搜、可复制、可导出、屏幕阅读器能读。凡是把
  选项画成图形的方案一律否掉（那是把可访问性拿去换观感）。
- 装饰 spec 是 plist（`：fill` `:border` `:border-width` `:radius` `:padding`
  `:row-bands`（哪些行铺底）`:checkbox-column` `:badge-style`），将来由主题给（TM1）。

### 2.2 度量：块 → 带子盒的 `card-box`

块在排版时：量孩子 → 加内边距 → 产出 `card-box`（`typeset-object-box` 的一种，
`children` 放孩子的盒），并记一张**行几何表** `(#(y0 h0) #(y1 h1) …)`。
这张表是绘制、命中、滚动映射**共用的唯一真相** —— 气泡当年就是靠这一条解决的，
不要再各自算一次。

### 2.3 绘制：一个泛型，三种后端

```lisp
(defmethod paint-typeset-object ((painter clim-painter) (box card-box) x baseline) …)
(defmethod paint-typeset-object ((painter svg-painter)  (box card-box) x baseline) …)
(defmethod paint-typeset-object ((painter text-painter) (box card-box) x baseline) …)
```

- **CLIM**：圆角卡片底 + 1px 边框 + **整行**色带（radius 8）+ 复选框小方（选中填色）+
  方形序号徽标；
- **SVG/PDF**：同几何，矩形/路径，无渐变；
- **纯文本**（终端导出、日志、`make test` 的文本快照）：退回现在的 `╭─│` 字符，
  一份节点数据两条路。

分派靠 `typeset-painter` 子类，**不是** `if (eq backend :pdf)`。加一种后端 = 加一个方法。

### 2.4 为什么这算「充分利用 Lisp」

1. **开放扩展**：块种类与绘制都是方法 —— 插件 `defmethod` 就能加一种卡片（引用块、
   提示框、diff 卡），引擎一行不改；
2. **装饰是数据**：spec plist 可由主题覆盖，接 TM1 的 setting 层；
3. **多重分派替掉条件分支**：节点 × 后端 × 状态（hover/selected）三维，方法组合天然；
4. **同一份几何**：绘制/命中/滚动共用行几何表，避免「看着在这、点着在那」；
5. **可导出**：文字节点的既有保证不变，PDF/SVG 只是多一个 painter。

## 3. 阶段与验收

**DO1.1 引擎**：`card-box` + 内边距 + 行几何表；先做「无装饰直通」。
验收：现有文档与聊天转录**像素零变化**；`make test` 382/0。

**DO1.2 选择框**（第一张卡，观感提升最明显）：卡片底 + 整行色带 + 复选框 +
序号徽标；文字仍是 text-run。
验收：点选项能选中（整行命中，不只是字形）；方向键换高亮时色带跟着走；截图对比。

**DO1.3 代码卡**：复用 card-box，装饰换 fill/border，语言标签留在 header；
验收：`make chrome-icons` 26/26，代码卡在聊天里画出来且文字可复制。

**DO1.4 表格框**：行列几何 → 网格线（替掉 `│─┼` 字符）。
验收：表格仍是文本可选中；对齐与现在一致。

**DO1.5 导出后端**：SVG/PDF/text 三个 painter 补齐。
验收：同一份文档导出 PDF，卡片有框；纯文本导出不出现黑方块。

## 4. 风险与约束

- **折行/滚动映射**：几何表必须按「像素行」记，不能按节点记（气泡踩过这个坑）。
- **命中**：整行可点意味着命中区要按行几何算；不能和字形盒子脱节。
- **可访问性红线**：选项、代码、表格单元格的文字永远是 `text-run`，装饰只画在下面一层。
- **性能**：卡片绘制每帧都跑，圆角矩形 + 色带是常量开销；不要每帧重新量文本。
- **不要一次改三处**：先选择框（用户天天见），再代码卡，最后表格。

## 5. 结果

DO1.1 引擎（2026-12-07，已提交）：

- 新增 `CARD-BOX`（`block-box` 子类）：带 `ROW-GEOMETRY`（`(Y . HEIGHT)` 向量）
  与 `DECORATIONS` 数据；`TYPESET-NODE` 对 `:card` 块返回 `card-box`，其它块仍是
  `block-box`。
- `:padding` 属性真的生效：行右移/下移 PADDING，块宽高各加 `2*PADDING`；
  `ROW-GEOMETRY` 在 padding 之后记录。
- 无装饰直通：`card-box` 没有专门绘制方法，沿用 `block-box` 的 frame/children
  路径；现有文档/聊天没有 `:card` 节点，像素零变化。
- 新检查 `dev/checks/check-card-box.lisp` **8/0**：card-box 类型/子盒/行几何/
  padding 宽高与首行偏移；普通段落仍不是 card-box。
- 跑过：`make test` 382/0；`make smoke` SMOKE-OK；BUILD-OK。
DO1.3 代码卡（2026-12-07，已提交）：

- `:code` 块也走 `card-box`（带行几何）；绘制仍由 `block-box` 的
  `PAINT-BLOCK-FRAME` 的 `:code` 分支负责，fill/border/语言抬头不变，文字仍是
  `text-run` 可复制。`check-card-box` 扩到 **10/0**；`make chrome-icons` **26/0**；
  `make test` 382/0；`make smoke` SMOKE-OK。像素零变化（框本来就这么画）。
DO1.2 选择框（结构/绘制，2026-12-07，已提交，部分）：

- `QUESTION-CHOICE-CARD-NODES` 纯函数把选项行做成一个 `:card` 块：padding 6、
  `:row-bands` 记高亮行号，children 仍是 text-run + line-break（可选中/复制）。
- `paint-block-frame` 新增 `:card`：圆角底、边框、按 `card-box-row-geometry`
  画整行色带；聊天转录的 `block-frame-kinds` 加入 `:card`。
- 新检查 `check-choice-card` **7/0**：块类型、children、padding、row-bands、
  card-box 行几何。
- 点击选中（同日）：选项/「自己写…」的 text-run 带 `:choice-index`；
  `document-surface-click` 命中这个属性时挪选择框高亮并刷新，不再只是放光标。
  `check-choice-card` **8/0**；`make test` 382/0；`make smoke` SMOKE-OK；
  `make chrome-icons` 26/0。
- 空白整行命中（同日）：卡片 `:decorations` 记录 `:choice-rows`（行号→选项号），
  `document-surface-card-choice-at-pixel` 按 `card-box-row-geometry` 把像素映射到
  行；`document-surface-click` 在文本映射失败前先试它。`check-choice-card` **12/0**。
- 跑过：`make test` 382/0；`make smoke` SMOKE-OK；`make chrome-icons` 26/0。
- 截图（同日）：新增 `question-choice` 视觉场景，卡片行距 +10px（引擎 `:card`
  行呼吸），基线已人工看图；`make visual-belt` **0/19**。复选框/序号仍是文本
  （`[×]`/数字），未做图形化，但不影响整行点击/键盘/截图验收。
- **DO1.2 完成**。

DO1.4 表格网格（2026-12-07，已提交，部分）：

- `paint-block-frame` 增加 `:table-cell`：单元格右边/下边各一条 1px 线，
  替掉字符网格；表格外框/表头底色不变，文字仍是 text-run（可选中）。
- 聊天转录的 `block-frame-kinds` 加入 `:table-cell`。
- 新检查 `check-table-grid` **3/0**：表格仍是 `:table` 块盒、列宽向量存在、
  单元格仍是 `:table-cell` 块盒。
- 截图复核 / 基线更新（同日）：`make visuals` 后人工查看 `chat-table` 与 `doc-media`
  的表格裁图（网格线在单元格右侧/下侧，外框不重复）；只提交这两张基线，
  `make visual-belt` **0/18**。DO1.4 完成。
- 未做：整行命中/复选框（DO1.2）、DO1.5 导出。

### DO1.5 PDF 部分（2026-12-07，eikonal.pdf `1aab87e`）

- PDF 写入在文字前画 `:card`/`:table`/`:code` 块边框（`re S`），卡片有框。
- 文字盒改为 `map-box-tree` 递归遍历：卡片/表格里的嵌套文字不再被丢掉；
  基线按「绝对 top + box height」算。
- `eikonal.pdf` 的 `make test` **3/3 PASS**（6 项检查，含卡片边框/文字断言）。
- 纯文本（同日，eikonal.pdf `066d6b9`）：`write-plain-text` 按行收集 text-box，
  只写字符串；卡片/表格文字在，框字符不在。测试断言「plain card」出现且无控制字符。
- SVG（同日，eikonal.pdf `2a7dcfa`）：`write-svg` 输出白底、`:card/:table/:code`
  矩形边框、XML 转义后的 `<text>`；测试覆盖根元素/边框/转义。
- **DO1.5 完成**：PDF 有卡片框、纯文本无黑方块、SVG 三件套齐。图片/填充色明确
  不做。
