# 光标设计（Carets）

> 状态：current；最后核对：2026-12-12（FM1.0 职责划分之后）。
>
> 本文是**光标的入口页**：只写「光标是什么、不变量、所有权、验收」，不复制
> 位置/路径的规范定义。位置的规范出处是 `code/document/protocol*.lisp`，
> 叙述版在 [document-model.md](document-model.md)；行边界在
> [soft-wrap.md](soft-wrap.md) 与排版层；焦点与 Esc 在
> [interaction-state.md](interaction-state.md)。
>
> 2026-12-12 起职责再切一刀：**本文继续拥有 document caret cell（缝隙 + side）、
> 移动总函数和 `check-caret-*` 口径；通用焦点/指针/投影/事务模型（L0–L3、
> `eikonal.focus` 协议、C1–C31、GUI 运行时合同）归
> [focus-model.md](focus-model.md)**。FM1.5 把文本 caret 适配成 `text-cursor`
> 时，本文的 I1–I11 仍是验收基线。
>
> 2026-12-11 的四次收口（[S1/S2](tasks/bugs/2026-12-11-caret-cell-asymmetry.md)、
> [S3/S4](tasks/bugs/2026-12-11-caret-trap-in-blocks.md)）把光标从一个「位置 +
> 一串标志」收成一个**光标格**；本文把它们写成一条可验收的线。

## 0. 一句话

**光标 = 文档缝隙 + 呈现侧（cell）；移动只交换 cell，一个屏幕格只对应一个 cell。**

## 1. 三层定义

### 1.1 位置（document 层，规范在 protocol）

- 光标位置是 `(path . offset)` 的**缝隙**：文字 run 的每个字符位、对象/换行节点、
  容器尾隙、根尾隙。块节点自己的位置是合法选区端点，但**不是** caret 停点。
- 规范拼法：`(run, len)` 折成「下一个缝隙」；GUI 写入前必须折
  （`CANONICAL-DOCUMENT-POSITION` → `DOCUMENT-POSITION-CANONICAL`）。
  `POSITION=` 仍按拼法比较（文档内部热路径），语义比较用
  `POSITION-SAME-GAP-P`；所有写入路径（GUI 的 `GOTO-POSITION`/`SET-CARET`、BASE 的
  `SESSION-SET-CARET`）都折成规范拼法。
- 左侧/右侧是 `DOCUMENT-GAP-PREV` / `DOCUMENT-GAP-NEXT`；块路径折到块内第一叶
  （`FOLD-BLOCK-GAP`，在判断几何之前调用）。`DOCUMENT-GAP-PREV` 返回**严格不同**的
  前一个缝隙：run-end 若折成当前缝隙，会再退一格（否则左键在 run/子节点边界原地不动）。
- 空文本 run 在 document 构造/插入时**递归**删除（不只顶层）；空表格单元格会得到一条
  空内容行，所以单元格尾隙有几何、光标能进空单元格。

### 1.2 光标格（typesetting 层）

```lisp
(caret-cell position side)   ; side ∈ {NIL, :NEXT}
```

- `SIDE :NEXT` 只在**共享行边界**（同一缝隙既是上一行行尾、又是下一行行首）保留；
  普通缝隙 side 恒 NIL。硬换行两侧在规范拼法下是**不同缝隙**（行尾 / 下一行行首），
  不靠 side 区分。
- 三个总函数（到头给 NIL，不抛错）：
  - `CARET-CELL-NEXT` / `CARET-CELL-PREV`：屏幕顺序的左右邻居；共享边界上的
    「翻侧」在函数内部完成。
  - `CARET-CELL-VERTICAL`：纵向上/下邻居。落点光标格必须**真的在方向上**（y 严格
    变小/变大，0.5 容差）；同一 y 的落点跳过；到头 NIL。
- 由 `TYPESET-DOCUMENT` 造的版面带 `DOCUMENT`，光标格函数能自己折叠块路径/规范拼法——
  调用方不再需要「先折一次再判断」；没有 document 的手工版面只做位置搬运。

### 1.3 度量（surface 层）

```lisp
(document-surface-caret-metrics pane) →
  (values X Y ASCENT DESCENT WIDTH CHARACTER STYLE)
```

- **状态解析入口**：`DOCUMENT-SURFACE-RESOLVE-CARET` → `(values POSITION SIDE X Y
  ASCENT DESCENT WIDTH CHARACTER STYLE PREFIX)`；绘制、`CARET-RECT`、滚动/翻页/
  行号都从它取，不再各自组合 `CARET-PIXELS` + `CARET-CELL`。
- X/Y 来自 `DOCUMENT-SURFACE-CARET-PIXELS`（唯一的 stop geometry 入口，同一 side /
  prefix）；字符格来自 `DOCUMENT-SURFACE-CARET-CELL`。
- **WIDTH 的规则只在这里**：行内对象旁 2px / 字符格宽 / 空处 `BLANK-CARET-WIDTH`。
- `DRAW-CARET` 与 `CARET-RECT` 都从它取，所以两者用的是同一个 X 和宽度，
  「画出来的方块」与「要擦的矩形」不会再各写一套宽度规则；`CARET-RECT` 按整块行高
  加 2px 余量（绘制块还会按 block insets 内缩），矩形是绘制块的超集。

## 2. 不变量（每条都有探针）

| # | 不变量 | 探针 |
| - | --- | --- |
| I1 | 同一屏幕格只有一个 state（位置 + side + 前缀）；表格列间零宽边界是已知例外（[tables.md](tables.md) §6） | `check-caret-cell-involution` 的歧义检查（y 按 scroll 归一） |
| I2 | 左右互逆：右键 N 步再左键 N 步逐状态相同 | `check-caret-cell-involution` |
| I3 | 纵向单调：连按 ↑ y 严格变小、↓ 严格变大；到头不动；不循环 | `check-caret-escape`（引用/卡片/嵌套/表格，261 停点） |
| I4 | 判断的位置 = `SET-CARET` 写入的位置（块折叠、规范拼法） | `check-caret-escape`；`check-caret-spelling` |
| I5 | 画的和擦的是同一个矩形（同一 metrics、加固定余量） | `caret-point` / `chat-caret-repaint` / `repaint-idempotence`（像素回归） |
| I6 | 行首生成前缀是**呈现停靠位**，不是文档位置；进入/离开不改变位置 | `check-line-prefix`、`caret-line-start` |
| I7 | 同一缝隙的两种拼法存进 view state 后是同一个值、同一个屏幕格 | `check-caret-spelling` |
| I8 | 文档尾/空文档也有几何（按字体 ascent/descent 造行高） | `caret-point` 等 |
| I2b | `POSITION-SAME-GAP-P` 对两种拼法为真；`POSITION=` 只对同一拼法为真 | `position-same-gap-p-folds-spelling`（document 套件） |
| I10 | content history 里 0 条 caret/selection 记录；decoration 层每个活动 view 恰好一条 `:caret`；扩口径见下 | `check-caret-records`、`check-caret-roles` |
| I11 | 空文本 run 递归删除；空单元格/空块有内容行与几何（caret 可进） | `caret-cell-properties-on-random-documents`、`table-cell-up-down` |

**I10 的 FM1 扩口径**（[focus-model.md](focus-model.md) §5.4 定死，FM1.2 起生效）：

- 每个**有活动 caret 的 view** 在 CLIM decoration 层恰好一条 `:caret`；content
  history 里 0 条 caret/selection（CG6.3，2026-12-12）；
- `:caret-inactive`（非活动分窗）与 `:preview-caret`（isearch/补全预览）按 view
  计数，仍在 decoration 层；它们**不**算 active caret，也不得盖在 active 光标上；
- 模态（问题框/M-x/帮助）隐藏底层 active caret；选中行高亮用 `:selection` /
  `:mark`，不是第二根 `:caret`；
- `check-caret-records` 相应扩成「active `:caret` 恰好一条 + inactive/preview 按
  view 计数」，不是放宽成“随便几条”。主题必须有对应样式，保证活动焦点视觉上
  无歧义。

探针是**契约**，不是门禁：红是信息。改动光标时先跑这组。

## 3. 所有权（一个关注点一个可写真相）

| 关注点 | 可写真相 | 不允许 |
| --- | --- | --- |
| 光标位置 | session view-state 的 caret（规范拼法） | pane 自己存位置；第二份 point |
| 软换行侧 / goal / 前缀 | pane 的 `CARET-PRESENTATION`（side）、cursor 的 `goal`（UC1.4 起）与 `DOCUMENT-SURFACE-CARET-PREFIX` | document 存 side/前缀；全局标志 |
| 行边界 | 排版层的 line-box start/end（规范缝隙） | GUI 自己按拼法选行 |
| 移动目标 | `CARET-CELL-NEXT/PREV/VERTICAL` | 每个命令自己搜索候选行 |
| 光标宽度 | `CARET-METRICS` | 绘制/矩形各写一套宽度 |
| 写入 | `DOCUMENT-SURFACE-APPLY-CARET` → `SET-CARET` | 导航代码直接写 view-state |
| 绘制线程 | frame 线程画；worker 只排队 CLIM damage 队列（`damage-sheet`） | worker 在锁外直接画 |

`SET-CARET` 一处清 side / goal / prefix（任何按位置移动都经过它），命令再把新的
side/prefix 写回——这是「移动后旧状态不残留」的保证。

## 4. 移动语义

- **左右**：`CARET-CELL-PREV/NEXT`。共享边界上先翻侧（同一个缝隙、屏幕换行），
  再走缝隙；文档头/尾 NIL。
- **上下**：`CARET-CELL-VERTICAL` + goal column。goal 以 `(位置 . x)` 存在 session cursor 上（UC1.4 起），
  只在光标仍停在该位置时有效；左/右/打字/点击自然使其失效。
- **行首前缀**：`document-surface-prefix-target` 只在左右键时接管——前缀里的停靠位
  是 `(:prefix POSITION K)`，不产生文档位置；编辑命令在前缀上直接让步
  （`DOCUMENT-SURFACE-EDIT-AT-CARET-P`）。
- **点击/拖动**：`LAYOUT-GAP-AT-PIXEL` → 规范拼法 → 块折叠 → `SET-CARET`；
  side 由点击落在共享边界的哪一侧决定（`CARET-CELL` 归一）。
- **命令入口**：方向键/行首行尾/词/段/表格等导航都调
  `DOCUMENT-SURFACE-APPLY-CARET`（位置/侧/goal/选区/滚动/重画），不再各写一套
  「读 caret + 算目标 + 写回」。分窗 clone、只读树、点击/翻页/跳转和聊天转录有
  各自的整块刷新语义（列表见 [interaction-state.md](interaction-state.md) §1）。

## 5. 绘制与重画

- `DOCUMENT-SURFACE-CARET-DECORATION`：可用状态画实心方块 + 反白字；行内对象
  自己画光标时让步；输入法组合中画 preedit。decoration 不进 content history，
  由 CLIM 的 `repaint-decoration-layer` 在正文之后（caret）/之前（selection）画。
- `DOCUMENT-SURFACE-CARET-RECT`：**局域重画的矩形**，= metrics 的方块 + 2px 余量；
  旧/新光标各用各自状态的 metrics，所以不会「擦的是另一个矩形」。
- **层结构**：光标块是 decoration 层**恰好一条** `:caret`（`check-caret-records`），
  selection 是若干 `:selection`（under 层）；移动/滚动/重画后仍成立。
- **IME 位置**：`DOCUMENT-SURFACE-INSTALL-DECORATIONS` / `SET-PANE-DECORATIONS`
  每次安装 caret decoration 时调用 `NOTE-TEXT-INPUT-POSITION`；
  `:TEXTEDITING` 事件到达时才有归属（候选窗跟随光标）。
- 局域重画后 decoration 要同步（`DOCUMENT-SURFACE-SYNC-CHROME-RECORDS`），
  否则下一次 replay 会按旧 decoration 把光标画回旧位置。
- **对象边界**：公式/图片是 `inline-object`；document 光标只停在对象的左右缝隙，
  不进入对象内部。公式内部的结构光标归 math（见 [math-mode.md](math-mode.md)），
  document surface 不画方块光标去盖它。

## 6. 验收（2026-12-11 实测）

| 探针 | 契约 | 结果 |
| --- | --- | --- |
| `check-caret-escape` | I3 + I4（261 停点；3x3 表格） | 3/0 |
| `check-caret-cell-involution` | I1 + I2 | 4/0 |
| `check-caret-spelling` | I7 | 5/0 |
| `check-caret-line-start` | 行首/行中/行尾的字符格 | 13/0 |
| `check-caret-point` | 点击/直写的 point 行一致 | 16/0 |
| `check-chat-caret-repaint` | I5（对话区像素往返） | 14/0 |
| `check-repaint-idempotence` | I5（滚动/重放像素） | 6/0 |
| `check-table-cell-up-down` | 表格 ↑/↓ 不原地转圈 | 14/0 |
| `check-caret-records` | 恰好一条 caret 记录 / 无 NIL 子记录 / 父级 wrapper | 10/0 |
| `caret-cell-properties-on-random-documents` | 随机文档：左右互逆、纵向严格换 y、几何可算 | 6069/0（typesetting 套件） |
| `check-paint-concurrency` | 4 worker 并发刷新 + 主线程移动：无异常、队列清空、记录仍一条 | 6/0 |
| `make smoke` | 窗口栈冒烟 | 22/0 |

## 7. 未完成与已知边界

- **冷启动活窗目视**仍是最后一步：S1–S4 的离屏/像素探针都过了，但绘制/布局类改动
  按 AGENTS 要冷启动活窗 + 真实按键 + 截图才算 L3。
- **表格的边界**（零宽列边界、单元格只能放段落文字、合并单元格未实现）统一记在
  [tables.md](tables.md) §6；光标移动本身仍按本文的 I3/I7 走。
- **`POSITION=` 仍是拼法比较**：文档内部的范围/比较热路径依赖它；语义比较用
  `POSITION-SAME-GAP-P`。GUI/BASE 的写入入口已统一折规范拼法（`SESSION-SET-CARET`
  2026-12-11 起也会折），但直接 `(setf view-state-caret)` 仍是裸写——新代码不要走它。
- **探针腐坏已修（2026-12-11）**：`check-cursor-motion` 改用 `LAYOUT-STOP-GEOMETRY` /
  `LAYOUT-GAP-AT-PIXEL`、放置统一走 `DOCUMENT-SURFACE-GOTO-POSITION`，现在 39/0；
  `check-rd1-formula` 的两个函数改用 `EIKONAL.EDITOR.SURFACE:`，现在能跑；它的
  refresh p95 红是因为整页复用开关 `*DOCUMENT-SURFACE-REUSE-RECORDED-PAGE*` 自
  2026-12-11 起临时为 NIL（诊断残影），不是布局回归。

## 8. 相关

- 统一词汇/不变量：[model-and-interaction.md](model-and-interaction.md)
- 通用焦点/指针/投影/事务：[focus-model.md](focus-model.md)
- 位置/缝隙规范：[document-model.md](document-model.md)、`code/document/protocol-position.lisp`
- 表格：[tables.md](tables.md)
- 公式/数学模式：[math-mode.md](math-mode.md)、[formula-nodes.md](formula-nodes.md)
- 行边界：[soft-wrap.md](soft-wrap.md)、`code/typesetting/content-lines.lisp`
- 焦点/Esc/owner：[interaction-state.md](interaction-state.md)
- 显示/记录/重画所有权：[clim-foundation.md](clim-foundation.md)
- 决策与证据：[2026-12-11-caret-cell-asymmetry](tasks/bugs/2026-12-11-caret-cell-asymmetry.md)、
  [2026-12-11-caret-trap-in-blocks](tasks/bugs/2026-12-11-caret-trap-in-blocks.md)
- 探针入口：[../dev/probes/README.md](../dev/probes/README.md)
