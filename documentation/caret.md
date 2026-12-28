# 光标设计（Carets）

> 状态：current；最后核对：2026-12-28。本文是光标的入口页：光标是什么、不变量、所有权、验收。位置规范
> 在 `code/document/protocol*.lisp`，叙述版见 [document-model.md](document-model.md)；
> 行边界见 [typesetting.md](typesetting.md)（§11 软换行）；焦点与 Esc 见
> interaction-state.md。**本文拥有 document caret cell（缝隙 + side）、移动总函数和
> `check-caret-*` 口径；通用焦点/指针/投影/事务模型归 focus-model.md**。文本 caret
> 适配成 `text-cursor` 时，I1–I8、I2b、I10–I11 仍是验收基线。

## 0. 一句话

**光标 = 文档缝隙 + 呈现侧（cell）；移动只交换 cell，一个屏幕格只对应一个 cell。**

## 1. 三层定义

### 1.1 位置（document 层，规范在 protocol）

- 光标位置是 `(path . offset)` 的**缝隙**：文字 run 的每个字符位、对象/换行节点、
  容器尾隙、根尾隙。块节点自己的位置是合法选区端点。作为 GUI 光标停点，它只在
  **块前缝隙就是上一行行尾**时保存（块前没有显式换行，前一个顶层节点是文字/
  行内对象）；块自己的行首（文档起点、显式 `:LINE-BREAK` 后）仍折到块内第一叶。
- 规范拼法：`(run, len)` 折成下一个缝隙；GUI 写入前必须折
  （`CANONICAL-DOCUMENT-POSITION` → `DOCUMENT-POSITION-CANONICAL`）。`POSITION=`
  按拼法比较（文档内部热路径），语义比较用 `POSITION-SAME-GAP-P`；所有写入路径
  （`GOTO-POSITION`/`SET-CARET`/`SESSION-SET-CARET`）都折规范拼法。
- 左/右是 `DOCUMENT-GAP-PREV` / `DOCUMENT-GAP-NEXT`；块路径默认折到块内第一叶
  （`FOLD-BLOCK-GAP`）。GUI 写入前用 `DOCUMENT-SURFACE-FOLD-BLOCK-GAP`：有版面时
  走 `LAYOUT-FOLD-BLOCK-GAP`，只有折叠后的叶子与块前缝隙同一显示行，或块前是
  显式 `:LINE-BREAK` / 文档起点时才折；前一个顶层节点是文字、行内对象或块时，
  块前缝隙保留为上一行行尾 / 块间边界。`DOCUMENT-GAP-PREV` 返回**严格不同**的
  前一缝隙：run-end 若折成当前缝隙会再退一格。
  程序化“跳到这个块”的目标先经 `DOCUMENT-BLOCK-START-POSITION` 折到块内第一叶；
  只有版面行尾目标才保留块前缝隙。
- 空文本 run 在 document 构造/插入时**递归**删除；空单元格会得到一条空内容行，
  所以单元格尾隙有几何。
- **internal 端点选区**（IO1）：删除/替换范围端点可落在行内对象内部，由对象的
  `INLINE-OBJECT-SLICE` 解释前缀/后缀；编辑后删除光标停在存活前缀之后（首尾块
  合并时是前后缀拼接处），替换光标在替换节点之后、后缀之前。同对象内部闭合范围
  仍 fail-closed；见 [document-model.md](document-model.md) §2.4。

### 1.2 光标格（typesetting 层）

```lisp
(caret-cell position side)   ; side ∈ {NIL, :NEXT}
```

- `SIDE :NEXT` 只在**共享行边界**（同一缝隙既是上一行行尾又是下一行行首）保留，
  普通缝隙 side 恒 NIL。硬换行两侧在规范拼法下是不同缝隙，不靠 side 区分。
- 三个总函数（到头给 NIL，不抛错）：
  - `CARET-CELL-NEXT` / `CARET-CELL-PREV`：屏幕顺序左右邻居，共享边界的翻侧在
    函数内部完成。
  - `CARET-CELL-VERTICAL`：纵向邻居。落点必须**真的在方向上**（y 严格变小/变大，
    0.5 容差），同一 y 跳过；到头 NIL。
- `TYPESET-DOCUMENT` 造的版面带 `DOCUMENT`，光标格函数自己折叠块路径/规范拼法；
  没有 document 的手工版面只做位置搬运。

### 1.3 度量（surface 层）

```lisp
(document-surface-caret-metrics pane) →
  (values X Y ASCENT DESCENT WIDTH CHARACTER STYLE RISE)
```

- 状态解析入口 `DOCUMENT-SURFACE-RESOLVE-CARET` → `(POSITION SIDE X Y ASCENT DESCENT
  WIDTH CHARACTER STYLE PREFIX RISE)`；绘制、`CARET-RECT`、滚动/翻页/行号都从它取。
- X/Y 来自 `DOCUMENT-SURFACE-CARET-PIXELS`（唯一 stop geometry 入口），字符格来自
  `CARET-CELL`。**WIDTH 规则只在这里**：行内对象旁 2px / 字符格宽 / 空处
  `BLANK-CARET-WIDTH`。**高度规则**：文字/行首前缀取该视觉行文字盒的
  ascent/descent（排除行内对象），按行共用基线；对象停靠点取对象盒自身高度/深度。
- `DRAW-CARET` 与 `CARET-RECT` 都从它取，共用同一 X 与宽度；`CARET-RECT` 按整块
  行高加 2px 余量，是绘制块的超集。

## 2. 不变量

| # | 不变量 | 探针 |
| - | --- | --- |
| I1 | 同一屏幕格只有一个 state（位置 + side + 前缀）；表格列间零宽边界是已知例外 | `check-caret-cell-involution` |
| I2 | 左右互逆：右键 N 步再左键 N 步逐状态相同 | `check-caret-cell-involution` |
| I3 | 纵向单调：连按 ↑ y 严格变小、↓ 严格变大；到头不动；不循环 | `check-caret-escape` |
| I4 | 判断的位置 = `SET-CARET` 写入的位置（块折叠、规范拼法） | `check-caret-escape`、`check-caret-spelling` |
| I5 | 画的和擦的是同一个矩形（同一 metrics + 固定余量） | `caret-point` / `chat-caret-repaint` / `repaint-idempotence` |
| I6 | 行首前缀是**呈现停靠位**，不是文档位置；进入/离开不改变位置 | `check-line-prefix`、`caret-line-start` |
| I7 | 同一缝隙的两种拼法存进 view state 后是同一个值、同一个屏幕格 | `check-caret-spelling` |
| I8 | 文档尾/空文档也有几何（按字体 ascent/descent 造行高） | `caret-point` |
| I2b | `POSITION-SAME-GAP-P` 对两种拼法为真；`POSITION=` 只对同一拼法为真 | `position-same-gap-p-folds-spelling` |
| I10 | content history 里 0 条 caret/selection；decoration 层每个活动 view 恰好一条 `:caret` | `check-caret-records`、`check-caret-roles` |
| I11 | 空文本 run 递归删除；空单元格/空块有内容行与几何 | `caret-cell-properties-on-random-documents`、`table-cell-up-down` |

**I10 扩口径**（focus-model.md §5.4）：每个有活动 caret 的 view 在 CLIM decoration
层恰好一条 `:caret`，content history 里 0 条 caret/selection；`:caret-inactive`
（非焦点文档窗格，含编辑区分窗与对话区/输入框）与 `:preview-caret`（isearch/补全预览）按 view 计数，不算 active
caret、不得盖在 active 光标上；模态隐藏底层 active caret；选中行高亮用
`:selection`/`:mark`，不是第二根 `:caret`。主题必须有对应样式。

探针是**契约**，不是门禁：红是信息。改动光标时先跑这组。

## 3. 所有权

| 关注点 | 可写真相 | 不允许 |
| --- | --- | --- |
| 光标位置 | session view-state 的 caret（规范拼法） | pane 自己存位置；第二份 point |
| 软换行侧 / goal / 前缀 | pane 的 `CARET-PRESENTATION`（side）、cursor 的 `goal`、`DOCUMENT-SURFACE-CARET-PREFIX` | document 存 side/前缀；全局标志 |
| 行边界 | 排版层的 line-box start/end（规范缝隙） | GUI 自己按拼法选行 |
| 移动目标 | `CARET-CELL-NEXT/PREV/VERTICAL` | 每个命令自己搜索候选行 |
| 光标宽度 | `CARET-METRICS` | 绘制/矩形各写一套 |
| 写入 | `DOCUMENT-SURFACE-APPLY-CARET` → `SET-CARET` | 导航代码直接写 view-state |
| 绘制线程 | frame 线程画；worker 只排队 CLIM damage 队列 | worker 在锁外直接画 |

`SET-CARET` 一处清 side / goal / prefix（任何按位置移动都经过它）。编辑、撤销/
重做和结构命令也会移动光标但不是经 `SET-CARET` 写入，收尾处必须调
`DOCUMENT-SURFACE-CLEAR-CARET-PRESENTATION` 清同一组呈现状态；命令再把新的
side/prefix 写回。`SESSION-SET-CARET` 写入后会发出 `SESSION-CARET-CHANGED`，
GUI 显示侧据此对显示该 session 的窗格清同一组状态。

Math 结构编辑的公式内坐标写入（focus / insert / exit / delete / focus 导航）也走
同一入口：有 live session 时经 `%WRITE-VIEW-CARET` 调 `SESSION-SET-CARET`；没有
session 或 view-state 不属于当前 session 时回退直接写，供 headless 公式审计。

## 4. 移动语义

- **左右**：`CARET-CELL-PREV/NEXT`；共享边界先翻侧再走缝隙；文档头/尾 NIL。
- **上下**：`CARET-CELL-VERTICAL` + goal column。goal 以 `(位置 . x)` 存在 session
  cursor 上，只在光标仍停在该位置时有效；左/右/打字/点击使其失效。
- **行首前缀**：`document-surface-prefix-target` 只在左右键时接管；前缀停靠位是
  `(:prefix POSITION K)`，不产生文档位置；编辑命令在前缀上让步
  （`DOCUMENT-SURFACE-EDIT-AT-CARET-P`）。
- **点击/拖动**：`LAYOUT-GAP-AT-PIXEL` → 规范拼法 → 块折叠 → `SET-CARET`；side
  由点击落在共享边界哪一侧决定。命令入口统一调
  `DOCUMENT-SURFACE-APPLY-CARET`（位置/侧/goal/选区/滚动/重画）。

## 5. 绘制与重画

- `DOCUMENT-SURFACE-CARET-DECORATION`：可用状态画实心方块 + 反白字；行内对象自画
  光标时让步；输入法组合中画 preedit。decoration 不进 content history，由 CLIM
  `repaint-decoration-layer` 在正文之后（caret）/之前（selection）画。
- **块内字符基线**：`DOCUMENT-SURFACE-CARET-CELL` 返回光标格的 `RISE`（上/下标
  text-box 的抬升/下沉）；`DOCUMENT-SURFACE-PAINT-CARET` 画反白字时和正常排版一样
  用 `baseline - RISE`。漏掉它，光标滑过上标时字符会掉回行基线（用户 2026-12-23）。
  回归：`check-caret-script-rise`。
- **段落记录原点**：`%DOCUMENT-SURFACE-PLACE-PARAGRAPH-RECORD` 把记录的内容原点
  （painter 的 y=0）对齐行顶，而不是把包围盒顶对齐。CLIM 会取整文字包围盒的高度/
  下伸，包围盒顶可能高于行顶；直接 `(setf output-record-position)` 摆到行顶会把
  普通字形整体压低零点几像素。HarmonyOS Sans SC 18pt 是 0.758px，光标反白字仍按
  行顶基线画，所以看起来还会向上跳 1px（用户 2026-12-23）。回归：
  `check-paragraph-record-content-y`（纵向）；水平定位另见
  `check-paragraph-record-origin`。
- **滚动余量**：`DOCUMENT-SURFACE-CONTENT-HEIGHT-FOR`、
  `DOCUMENT-SURFACE-ENSURE-CARET-VISIBLE` 和 focus-view 的 `VIEW-ENSURE-VISIBLE` 都
  使用 `DOCUMENT-SURFACE-BODY-PADDING`，与内容原点一致。自定义内边距的窗格（聊天
  输入框）如果滚动仍按全局 `UI-BODY-PADDING` 算，三行明明装得下也会被判越界，光标
  移过折行时输入区会向上滚（用户 2026-12-23）。回归：`check-chat-input-three-lines`。
- `DOCUMENT-SURFACE-CARET-RECT` 是局域重画矩形（metrics 方块 + 2px）；旧/新光标
  各用各自状态 metrics。
- **层结构**：光标块是 decoration 层恰好一条 `:caret`，selection 是若干
  `:selection`（under 层）；移动/滚动/重画后仍成立。
- **IME**：`DOCUMENT-SURFACE-INSTALL-DECORATIONS` / `SET-PANE-DECORATIONS` 每次
  安装 caret decoration 时调用 `NOTE-TEXT-INPUT-POSITION`；`:TEXTEDITING` 到达时
  才有归属。局域重画后 decoration 要同步
  （`DOCUMENT-SURFACE-SYNC-CHROME-RECORDS`）。
- **对象边界**：公式/图片是 `inline-object`，document 光标只停在左右缝隙；公式
  内部结构光标归 math（[math-mode.md](math-mode.md)），surface 不画方块光标盖它。
  声明 `inline-object-text-like-p` 的对象（文献引用）例外：光标按显示文字逐字走，
  进入/退出无额外边界停靠位；字符位置存在文档位置的 `INTERNAL` 里，对象自己画
  该格块光标并上报文献信息。

## 6. 验收与边界

- 探针：`check-caret-*`（I1–I8、I10–I11）；I5 像素回归
  `caret-point` / `chat-caret-repaint` / `repaint-idempotence`；表格
  `check-table-cell-up-down`；并发 `check-paint-concurrency`；`make smoke`。
- **冷启动活窗目视**仍是 L3 的最后一步。表格边界见 tables.md §4。
  `POSITION=` 仍是拼法比较；直接 `(setf view-state-caret)` 仍是裸写，新代码不要
  走它。
