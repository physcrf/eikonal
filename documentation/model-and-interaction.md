# 模型与交互：统一口径

> 状态：current；最后核对：2026-12-30。**每个主题仍只有一篇可写真相**；本文只定义共享词汇、所有权和
> 跨主题不变量。细节各自回主题文档：[document-model](document-model.md)、
> [document-contract](document-contract.md)、[tables](tables.md)、
> [math-mode](math-mode.md)、[caret](caret.md)、[focus-model](focus-model.md)、
> [typesetting](typesetting.md)、[clim-foundation](clim-foundation.md)。

## 0. 一句话

**document 是唯一内容树；位置是 `(path . offset)` 的缝隙；块是结构；行边界在排版层；
光标是 `(缝隙, side)` 的格；屏幕是 output record。**

## 1. 层与可写真相

| 层 | 可写真相 | 谁拥有细节 |
| --- | --- | --- |
| 内容 | document 节点树（`text-run` / `line-break` / `inline-object` / `block`） | [document-model](document-model.md) |
| 位置 | `(path . offset)` 的缝隙；规范拼法唯一 | [document-model](document-model.md)、`DOCUMENT-POSITION-CANONICAL` |
| 块结构 | `block` 节点 + kind（heading/list/quote/code/**table**/…） | [document-model](document-model.md)、[tables](tables.md) |
| 行内对象 | `inline-object`（公式/图片/链接…） | [rich-text](rich-text.md)、[math-mode](math-mode.md) |
| 指针 | cursor 的 `location = (navigable, position, revision)` + `anchor`/`active`/`marks`/`goal` | [focus-model](focus-model.md) §1.2 |
| 投影 | document/cursor → geometry/damage/record/IME/scroll | 每个 view；[focus-model](focus-model.md) §1.4 |
| 版面 | 内容行、断行、行边界、列宽 | [typesetting](typesetting.md) |
| 交互 | 光标格、焦点、选区、goal、前缀 | [caret](caret.md)、[interaction-state](interaction-state.md) |
| 显示 | output record 树 + CLIM decoration 层 | [clim-foundation](clim-foundation.md) |

**view 不存内容**：光标、滚动、折叠、焦点、窗口位置都是「谁在看」，不进 document
（[document-contract](document-contract.md)）。

### 1.1 状态所有权（每个状态只有一个写者）

| 状态 | 唯一归属 |
| --- | --- |
| 节点/children/顺序、属性、annotations、revision | document（内容真相；编辑事务与撤销也在这层） |
| 内容来源（源 / `:BUILDER` 投影） | document（`DOCUMENT-PROJECTION`）；投影文档的真相是 builder/message list |
| cursor `id` / `location` / `anchor` / `selection-active-p` / `marks` / `goal` | cursor（指针与选区） |
| binding（kind/cursor/pane/event-target/command-table/generation） | binding（每帧恰好一个活动 binding） |
| insertion stack / operation history | edit context（site） |
| `side` / `affinity`、`scroll` / `visible-range` / `preferred-cell` | projection（每 view 自己存） |
| IME preedit / candidate anchor、drag anchor / hover | projection/input；transient interaction |
| geometry / damage / output record / history | projection / display（派生，不存内容/指针） |
| decoration 层（caret/selection/preedit） | `eikonal.clim`（transient；不进内容 history；selection under、caret over） |
| damage 队列 / repaint / paint lock | `eikonal.clim`（唯一队列 `queue-repaint`；worker 只入队，frame 线程 `flush-damage` 画） |
| interaction target | projection（位置/范围命中瞬态 target；presentation 管对象级） |
| OS/port focus | platform（输入路由；调用点只经 CLIM 运行时 API） |

**内容权威源按 backend 分权**（同一 backend 内不得有第二份）：`:BUFFER`/`:TREE`
的源是节点树；`:BUILDER`/chat 的源是 builder/message list，document 是投影。
buffer 文本、markdown blocks、聊天摊平属性、text index、layout cache、record 都是
投影/派生，不能写回。`DOCUMENT-PROJECTION` 是分类标记，不是第二份存储。

## 2. 词汇（跨文档只用这一套）

| 词 | 含义 |
| --- | --- |
| node / block / inline-object | 节点；有 kind 和 children 的节点（表格/列表/代码卡/引用，**不是** caret 停点）；行内对象节点（公式/图片/链接，内部结构归对象） |
| path / offset / gap | 位置的路径与节点内偏移；位置 = 一个**缝隙**（插入点）；gap 包括字符位、对象/换行两侧、容器尾隙、根尾隙 |
| canonical gap | `(run, len)` 折成下一个缝隙后的唯一拼法；GUI 只存这种 |
| content-line / line boundary | 排版后的一行（有绝对 x/y 与盒）；同一缝隙既是逐行行尾又是下一行行首，由排版层给 |
| side / caret cell | 行边界上的呈现侧：`NIL`（行尾）/ `:NEXT`（下一行行首）；非边界恒 `NIL`；caret cell = `(缝隙, side)`，移动/绘制/重画单位 |
| record | CLIM output record，屏幕的显示真相，history 由它组成 |
| navigable / navigable= | 可导航容器的适配器（只统一操作）；scope 的结构身份比较（document EQ + kind + 路径），table/formula wrapper 每次新建也相等 |
| cursor | 指针：`location`（navigable + position + revision）+ anchor + marks；有身份，可变 |
| binding | 当前收键盘的绑定：cursor + pane + event-target + command-table + generation；每帧恰好一个 |
| projection / view-services | L3 投影：cursor → geometry/damage，view 实现，不写 cursor；每个 view 必须实现 geometry/命中/ensure-visible/scroll |
| damage | 旧/新 geometry 的差：`(geometry-rect, revision)` 集合，不是 geometry；CLIM 侧入队单位是 pane 局部 region |
| decoration | pane 内按 role（`:selection`/`:caret`/`:preedit`/`:hover`）分层的瞬态绘制记录；不是 presentation，不进内容 history |

## 3. 跨主题不变量

每条只有一个**拥有者**；其它文档链接，不复制成第二套规则。

| # | 不变量 | 拥有者 / 验收 |
| - | --- | --- |
| I1 | 内容只有一棵 document 树；buffer 文本、投影、页面 codec 都不是第二份内容 | document-model；`make test` |
| I2 | 位置是缝隙；`(run, len)` 与下一个缝隙是同一个缝隙，GUI 只存 canonical；`POSITION=` 是拼法比较，语义比较用 `POSITION-SAME-GAP-P` | document-model；`check-caret-spelling`、`position-same-gap-p-folds-spelling` |
| I3 | block 节点不是 caret 停点；块路径在判断几何**之前**折到块内第一叶 | caret；`check-caret-escape` |
| I4 | 表格是 block 结构（table/row/cell）；单元格是**一个段落**（文字 + 行内对象，不含换行/块；document 写入时校验），多行只来自软换行，空单元格也有一条空内容行 | tables；`check-table-cell-up-down`、`check-caret-escape` |
| I5 | 公式是一个 `inline-object`；document 光标只停在公式左右；公式内部结构光标是 math 的 edit-state，不是 document 位置 | math-mode；formula/object-edit 探针 |
| I6 | 断行只在排版层；document 只有源码行（`line-break` 节点），软换行不写回文档 | typesetting |
| I7 | 光标移动只交换 caret cell；左右/上下是总函数（到头 NIL），纵向落点必须真的换 y | caret；`check-caret-cell-involution`、`check-caret-escape` |
| I8 | 画和擦用同一份 caret metrics；光标块进 output record | caret、clim-foundation；`caret-point`、`chat-caret-repaint` |
| I9 | 光标/滚动/折叠/焦点/窗口位置不进 document | document-contract |
| I10 | 内容唯一（按 backend）：每个 backend 恰有一个权威源；投影/缓存按自己的键失效 | 本文 §1.1；`check-document-content-truth` |
| I11 | 指针唯一：cursor 的 `location` 是唯一指针状态；位置只有 `(navigable, position, revision)` 一种；`navigable=` 比较结构身份，`location.revision` 用 `navigable-revision` | focus-model §1.2/§2；`check-cursor-single-truth`、`check-pointer-coverage` |
| I12 | 投影完整：每个可定位 location 有 geometry/命中/ensure-visible；每次移动产生覆盖旧/新几何的 damage；没有命令自己算光标矩形 | focus-model §1.4；`check-projection-total`、`check-cursor-damage` |
| I13 | 跨层禁写：document 不存 cursor；cursor 不存内容副本；projection 不写 cursor/location；binding 不写 document | 本文 §1.1；静态审计 |
| I14 | 不新增第二写点：新功能只扩展现有 cursor/projection 入口；静态审计只降不升 | `check-cursor-writes/reads`、`check-focus-port-writes/rederive` |

`caret.md` 的 I10/I11 是 caret 本地编号（caret 记录/空 run），与本文 I10–I14
不在一层；跨文档引用写全名。

## 4. 已知接缝

- **表格**：单元格只能放段落文字（`:LINE-BREAK`/`:BLOCK` 会被拒绝）；合并单元格/
  跨行未实现；列间零宽边界命中归前一格。见 [tables](tables.md) §4。
- **数学**：子式参与断行默认关闭；公式内部 undo 走 document object-edit。见
  [math-mode](math-mode.md) §4。
- **位置**：`POSITION=` 是拼法比较；直接 `(setf view-state-caret)` 仍是裸写，不经过
  规范拼法门。见 [caret](caret.md) §1.1。
- **显示**：帧几何/重画的单一 owner 与 `paint-trace` 见
  [clim-foundation](clim-foundation.md)；damage/repaint 与 caret/selection 的 CLIM
  decoration 层已接（内容 history 里 0 条 caret/selection）。I10 的 `.md` 部分仍有
  跨仓第二份文本（`:raw`/`:plain`/整文件 `source`）。

## 5. 相关

- [architecture.md](architecture.md)：分层与关键决策；[README.md](README.md)：能力
  与缺口。
