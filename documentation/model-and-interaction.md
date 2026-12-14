# 模型与交互：统一口径

> 状态：current；最后核对：2026-12-12。
>
> 这不是把几篇文档合并：**每个主题仍只有一篇可写真相**，本文只定义它们共享的
> 词汇、所有权和跨主题不变量。细节各自回主题文档：
> [document-model](document-model.md)、[document-contract](document-contract.md)、
> [tables](tables.md)、[math-mode](math-mode.md)、[caret](caret.md)、
> [focus-model](focus-model.md)、[soft-wrap](soft-wrap.md)、
> [typesetting](typesetting.md)、[clim-foundation](clim-foundation.md)。

## 0. 一句话

**document 是唯一内容树；位置是 `(path . offset)` 的缝隙；块是结构；行边界在排版层；
光标是 `(缝隙, side)` 的格；屏幕是 output record。**

## 1. 层与可写真相

| 层 | 可写真相 | 谁拥有细节 |
| --- | --- | --- |
| 内容 | document 节点树（`text-run` / `line-break` / `inline-object` / `block`） | [document-model](document-model.md)、`code/document/protocol*.lisp` |
| 位置 | `(path . offset)` 的缝隙；规范拼法唯一 | [document-model](document-model.md) §位置、`DOCUMENT-POSITION-CANONICAL` |
| 块结构 | `block` 节点 + kind（heading/list/quote/code/**table**/…） | [document-model](document-model.md)、[tables](tables.md) |
| 行内对象 | `inline-object` 节点（公式/图片/链接…） | [rich-text](rich-text.md)、[math-mode](math-mode.md)、[formula-nodes](formula-nodes.md) |
| 指针 | cursor 的 `location = (navigable, position, revision)` + `anchor`/`active`/`marks`/`goal` | [focus-model](focus-model.md) §1.2；document/table/formula 适配器；UC1 §0.3 |
| 投影 | document/cursor → geometry/damage/record/IME/scroll | 每个 view；[focus-model](focus-model.md) §1.4、[clim-foundation](clim-foundation.md) |
| 版面 | 内容行、断行、行边界、列宽 | [typesetting](typesetting.md)、[soft-wrap](soft-wrap.md) |
| 交互 | 光标格、焦点、选区、goal、前缀 | [caret](caret.md)、[interaction-state](interaction-state.md) |
| 显示 | output record 树（history/replay）+ CLIM decoration 层 | [clim-foundation](clim-foundation.md) |

**view 不存内容**：光标、滚动、折叠、焦点、窗口位置都是「谁在看」，不进 document
（[document-contract](document-contract.md) §2）。

### 1.1 状态所有权（每个状态只有一个写者）

UC1 的落地合同（任务页 §0.3/§0.4，2026-12-12）。实现迁移中时以任务页 §1.5 的
状态表为准，但**方向**不变：每行只有一个写者，其余都是投影或只读派生。

| 状态 | 唯一归属 | 说明 |
| --- | --- | --- |
| 节点/children/顺序、属性、annotations、revision | document | 内容真相；编辑事务与撤销也在这层 |
| 内容来源（源 / `:BUILDER` 投影） | document（`DOCUMENT-PROJECTION`） | 投影文档的真相是 builder/message list；document 只是投影 |
| cursor `id` / `location` / `anchor` / `selection-active-p` / `marks` / `goal` | cursor | 指针与选区；位置是值（navigable + position + revision） |
| binding（kind/cursor/pane/event-target/command-table/generation） | binding | 谁收输入；每帧恰好一个活动 binding |
| insertion stack / operation history | edit context（site） | 编辑上下文；不是 cursor/selection 真相 |
| `side` / `affinity` | projection | 软换行边界的显示侧；依赖 layout |
| `scroll` / `visible-range` / `preferred-cell` | projection | 每 view 自己存 |
| IME preedit / candidate anchor | projection/input | 依赖投影位置 |
| drag anchor / hover | transient interaction | 手势状态；拖选结束写 cursor，不成为选区真相 |
| geometry / damage | projection | 派生；不存内容/指针 |
| output record / history | display | 派生；content record 是重放真相，不是内容真相 |
| decoration 层（caret/selection/preedit） | display（CLIM，CG6.3） | transient role 层；不进 content history；selection under、caret over |
| damage 队列 / repaint / paint lock | `eikonal.clim`（CG6.1） | 唯一队列 `queue-repaint`；worker 只入队，frame 线程 `flush-damage` 画 |
| decoration 层（caret/selection/preedit） | `eikonal.clim`（CG6.3） | transient 层；不进内容 history；层序/IME 锚点由 CLIM 管 |
| interaction target | projection（CG6.4） | 位置/范围命中是瞬态 target；presentation 仍管对象级 |
| OS/port focus | platform | 输入路由；不是 cursor；eikonal 调用点只经 CG6.5 API（迁移归 FM4） |

**内容权威源按 backend 分权**（同一 backend 内不得有第二份）：`:BUFFER`/`:TREE`
的源是节点树；`:BUILDER`/chat 的源是 builder/message list，document 是投影。
buffer 文本、markdown blocks、聊天摊平属性、text index、layout cache、record 都是
投影/派生，不能写回。`DOCUMENT-PROJECTION` 是分类标记，不是第二份存储。

## 2. 词汇（跨文档只用这一套）

| 词 | 含义 |
| --- | --- |
| node | document 树里的一个节点；`text-run` / `line-break` / `inline-object` / `block` |
| block | 有 kind 和 children 的节点；表格/列表/代码卡/引用都是 block，**不是** caret 停点 |
| inline-object | 行内对象节点；公式/图片/链接；**公式内部**的结构由对象自己拥有 |
| path / offset | 位置的路径与节点内偏移；位置 = 一个**缝隙**（插入点） |
| gap（缝隙） | 文字 run 的每个字符位、对象/换行节点两侧、容器尾隙、根尾隙；`DOCUMENT-GAP-PREV/NEXT` |
| canonical gap | `(run, len)` 折成「下一个缝隙」后的唯一拼法；GUI 只存这种 |
| content-line | 排版后的一行（含块/表格/嵌套），有绝对 x/y 与盒 |
| line boundary | 同一缝隙既是上一行行尾又是下一行行首；由排版层给 |
| side | 行边界上的呈现侧：`NIL`（行尾）/ `:NEXT`（下一行行首）；非边界恒 `NIL` |
| caret cell | `(缝隙, side)`；光标移动/绘制/重画的单位 |
| record | CLIM output record；屏幕的显示真相，history 由它组成 |
| navigable | 可导航容器（文档/候选表/选项表/字段/匹配/窗口表）的适配器；只统一操作，不统一表示（[focus-model](focus-model.md) §1.1） |
| navigable= | scope 的结构身份比较：`navigable-document` EQ + kind + 结构路径（`navigable-identity`）；table/formula wrapper 每次新建也相等，不能用 `EQ` |
| cursor | 指针：`location`（navigable + position + revision）+ anchor + marks；有身份，可变（[focus-model](focus-model.md) §1.2） |
| binding | 当前收键盘的绑定：cursor + pane + event-target + command-table + generation；每帧恰好一个（[focus-model](focus-model.md) §1.3） |
| projection | L3 投影：cursor → geometry/damage；view 自己实现，不写 cursor（[focus-model](focus-model.md) §1.4） |
| view-services | 每个 view 必须实现的投影协议（geometry/命中/ensure-visible/scroll） |
| focus-transition | 一次 binding 转移的事务对象：`:pending/:committed/:aborted` + journal（[focus-model](focus-model.md) §3） |
| focus-plan | 转移计划：纯值 + damage/effect 描述；apply 才产生副作用 |
| damage | 旧/新 geometry 的差：`(geometry-rect, revision)` 集合；不是 geometry（[focus-model](focus-model.md) §4.4）；CLIM 侧入队单位是 pane 局部 region |
| decoration | pane 内按 role（`:selection`/`:caret`/`:preedit`/`:hover`）分层的瞬态绘制记录；不是 presentation，不进内容 history |
| interaction-target | 瞬态位置命中：`type`/`value`/pane 局部 `region`/`capabilities`/`revision`/可选 `presentation`；presentation 优先 |
| generation | binding 转移计数；异步回调按它丢弃过期结果 |

## 3. 跨主题不变量

每条只有一个**拥有者**；其它文档链接，不复制成第二套规则。

| # | 不变量 | 拥有者 / 验收 |
| - | --- | --- |
| I1 | 内容只有一棵 document 树；buffer 文本、投影、页面 codec 都不是第二份内容 | document-model；`make test` |
| I2 | 位置是缝隙；`(run, len)` 与「下一个缝隙」是同一个缝隙，GUI 只存 canonical；`POSITION=` 是拼法比较，语义比较用 `POSITION-SAME-GAP-P` | document-model；`check-caret-spelling`、`position-same-gap-p-folds-spelling` |
| I3 | block 节点不是 caret 停点；块路径在判断几何**之前**折到块内第一叶 | caret；`check-caret-escape` |
| I4 | 表格是 block 结构（table/row/cell）；单元格是**一个段落**（文字 + 行内对象，不含换行/块；document 写入时校验），多行只来自软换行，空单元格也有一条空内容行（有几何） | tables；`check-table-cell-up-down`、`check-caret-escape` |
| I5 | 公式是一个 `inline-object`；document 光标只停在公式左右；公式内部结构光标是 math 的 edit-state，不是 document 位置 | math-mode；formula/object-edit 探针 |
| I6 | 断行只在排版层；document 只有源码行（`line-break` 节点），软换行不写回文档 | soft-wrap、typesetting |
| I7 | 光标移动只交换 caret cell；左右/上下是总函数（到头 NIL），纵向落点必须真的换 y | caret；`check-caret-cell-involution`、`check-caret-escape` |
| I8 | 画和擦用同一份 caret metrics；光标块进 output record | caret、clim-foundation；`caret-point`、`chat-caret-repaint` |
| I9 | 光标/滚动/折叠/焦点/窗口位置不进 document | document-contract §2 |
| I10 | 内容唯一（按 backend）：每个 backend 恰有一个权威源；`DOCUMENT-PROJECTION` 标出投影文档；投影/缓存按自己的键失效 | 本文 §1.1；`check-document-content-truth`、`make test` |
| I11 | 指针唯一：cursor 的 `location` 是唯一指针状态；位置只有 `(navigable, position, revision)` 一种；`navigable=` 比较结构身份（document EQ + kind + path），`location.revision` 用 `navigable-revision` | focus-model §1.2/§2；UC1 `check-cursor-single-truth`、`check-pointer-coverage` |
| I12 | 投影完整：每个可定位 location 有 geometry/命中/ensure-visible；每次移动产生覆盖旧/新几何的 damage；没有命令自己算光标矩形 | focus-model §1.4；UC1 `check-projection-total`、`check-cursor-damage` |
| I13 | 跨层禁写：document 不存 cursor；cursor 不存内容副本；projection 不写 cursor/location；binding 不写 document | 本文 §1.1；UC1 静态审计 |
| I14 | 不新增第二写点：新功能只扩展现有 cursor/projection 入口；静态审计只降不升（writes/reads/port/rederive） | UC1 §D9；`check-cursor-writes/reads`、`check-focus-port-writes/rederive` |

> 编号说明：`caret.md` 的 I10/I11 是 **caret 本地编号**（caret 记录/空 run），
> 与本文跨主题的 I10–I14 不在一层；跨文档引用时写全名（`caret.md I10` / `本文 I10`），
> 不要只写“I10”。

## 4. 改哪块前读哪篇

| 要改 | 先读 | 再读 | 验收 |
| --- | --- | --- | --- |
| 内容/位置/事务 | [document-model](document-model.md)、[document-contract](document-contract.md) | protocol 源码 | `make test` |
| 表格 | [tables](tables.md) | [document-model](document-model.md) §块、[typesetting](typesetting.md) §表格 | `check-table-cell-up-down`、`check-caret-escape` |
| 公式/数学模式 | [math-mode](math-mode.md) | [formula-nodes](formula-nodes.md)、[eikon-mode](eikon-mode.md) §4 | formula/object-edit 探针 |
| 光标/移动/重画 | [caret](caret.md) | [soft-wrap](soft-wrap.md)、[clim-foundation](clim-foundation.md) | 探针表见 caret §6 |
| 焦点/Esc | [interaction-state](interaction-state.md) | [caret](caret.md) | 对应探针 |
| 焦点模型/指针/投影/事务 | [focus-model](focus-model.md) | [caret](caret.md)、[interaction-state](interaction-state.md) | FM1.1+ 的 `check-focus-*` |

## 5. 已知接缝

- **表格**：单元格只能放段落文字（`:LINE-BREAK`/`:BLOCK` 会被排版拒绝）；合并单元格/
  跨行未实现；列间零宽边界上命中归前一格。见 [tables](tables.md) §6。
- **数学**：子式参与断行已实现但默认关闭；公式内部 undo 走 document object-edit。
  见 [math-mode](math-mode.md) §6。
- **位置**：`POSITION=` 是拼法比较（文档内部热路径）；语义比较用
  `POSITION-SAME-GAP-P`。写入入口（`GOTO-POSITION`/`SET-CARET`/`SESSION-SET-CARET`）
  折规范拼法；直接 `(setf view-state-caret)` 仍是裸写，不经过这道门。
  见 [caret](caret.md) §7。
- **显示**：帧几何/重画的单一 owner 与 `paint-trace` 见
  [clim-foundation](clim-foundation.md) 与 2026-12-11 的
  [frame-geometry ledger（归档 batch16）](archive/2026-12-archive-batch16.tar.gz)。
- **CG6 投影运行时已落 CLIM，eikonal geometry adapter 已接**（2026-12-12）：
  damage/repaint（CG6.1）由 eikonal 使用；`document-focus-view`（UC1.6）是
  document 几何/命中的唯一实现者，`document-surface-pane` 继承
  `projection-pane-mixin` 并转发；caret 移动的 dirty 走
  `cursor-delta`/`damage-between` + CG6 `damage-sheet`（UC1.7）。**caret/selection
  已在 CLIM decoration 层**（CG6.3，2026-12-12）：selection 是 under 层、caret/preedit
  是 over 层，内容 history 里应当是 0 条 caret/selection；display truth 是
  「content history + decoration layer」。
- **UC1 迁移完成（带偏差）**（2026-12-12）：`document-cursor` 是
  `focus:text-cursor` 的兼容子类；选区/goal 只在 cursor（anchor/active/goal），
  site/pane/view-state 都是投影；focus 投影协议已接进 GUI 几何/命中/damage。
  I10 的 `.md` 部分仍有跨仓第二份文本（`:raw`/`:plain`/整文件 `source`），
  单独开 `eikonal.markdown` 窗口；M1 结论按“audited + 合同落盘”写。FM4 已完成
  L2 binding 叶子；UC1.8 拆出的 **UC2 已完成（2026-12-13）**：binding/
  binding-snapshot 带 anchor/selection-active-p/goal/marks，主编辑 `current-binding`
  是 active path 叶子投影，A→B→A/OS 焦点/modal 不丢选区与 goal；见
  [UC2 任务页（batch12）](archive/2026-12-archive-batch12.tar.gz)。
  状态见 [UC1 任务页（batch11）](archive/2026-12-archive-batch11.tar.gz) §1.5/§8。

## 6. 相关

- [documentation/README.md](README.md)：索引与阅读顺序
- [architecture.md](architecture.md)：分层与关键决策
- [status.md](status.md)：能力与缺口
