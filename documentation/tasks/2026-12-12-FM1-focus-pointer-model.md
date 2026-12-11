# FM1 焦点模型：可导航指针 + 投影

状态：**design（未开工，2026-12-12）**；拥有文件：本文件、
`documentation/tasks/README.md`、`documentation/README.md`（只登记）。FM1.0 另拥有
`documentation/focus-model.md`（新建）与四篇现有文档的链接/职责调整；FM1.1 起的代码
文件在开窗时于本文件补「拥有文件」，不预先占用。

## 0. 为什么另立

焦点相关的问题已经收过几轮：`focus-target` 把 KIND / PANE / PRESENT-PANE /
SESSION / COMMAND-TABLE / CARET-PANE / BUFFER / OWNER 收成一次解析（见
[../focus-state-machine.md](../focus-state-machine.md) 与
[../interaction-state.md](../interaction-state.md)），Esc 也收进 `COM-FOCUS-ESCAPE`。
但把“焦点”重述成下面这句话之后，还能看出一个结构性缺口：

> **不考虑 GUI 显示，焦点就是“在 document（Lisp 对象序列）里可跳转的指针/迭代器”；
> GUI 显示是它的投影。**

按这个口径，现在的实现对“输入所有权”统一了一半，对“指针”本身没有统一：

- **语义焦点**：`focus-target`，决定命令表、`present-window`、画哪根光标。
- **事件投递焦点**：`port-keyboard-input-focus`（CLIM），命令循环、M-x、问题框、
  ask-pane 各自抢/还。
- **组件选择状态**：smex session 的 `selected`、`question-overlay-state` 的 `index`、
  isearch 的匹配/选区、completion session 的 `index`、ask-pane 的字段值——每个都是
  一套小光标，各写各的移动/确认/Esc。

症状（按发生频率）：

1. **分窗没有 pane 级焦点**：`editor-window` 永远取第一块，点额外分窗只改它自己的
   session caret、不换焦点；`caret-shown-p` 只认 `focus-target-caret-pane`，于是
   “点了不画光标、按键动另一边”。
2. **M-x / isearch 是私有输入循环**：它们直接 `read-gesture`，选中行/命中是另一套
   cursor，`focus-target` 不知道；Esc 也有两套。
3. **问题选择框是第三套**：大选择框把 `port-keyboard-input-focus` 抢到转录区，
   `focus-target` 不变、旧 caret 照画；多选/自由文本又走 ask-pane 的 accept-values；
   同一个“提问”有三条路径、三种焦点。
4. **N 个 caret、1 个 buffer point**：多窗格各有 session caret，但 `edit:point` 是
   document 级单例；只同步活动路径，休眠窗格的光标会漂，撤销/后台编辑更明显。
5. **投影反馈进模型**：`caret-presentation` 的 side/goal/prefix 参与“下一个位置”的
   计算；文本光标格既当模型又当显示单位。

本任务不是再修一次 Esc 或再补一个 `current-*`，而是补上缺失的模型层：
**navigable（容器）+ cursor（指针）+ binding（谁收键）+ projection（投影）**。
验收标准是可证伪的：

> 新加一个可交互的列表/表单/选择器时，只需提供“容器适配 + 投影”，
> 不需要新增一种焦点、一个新的 Esc 分支、一个新的“当前”函数。

## 1. 目标与不变量

**目标**

1. 定义 L0–L3 四层焦点模型（L4 records 沿用 CG3）与最小协议；文本、列表、树、
   表单、搜索匹配都是 L0 的实现，不强迫它们共用一种 position 表示。
2. 每帧恰好一个活动 **binding**；cursor 可以有很多（每会话/视图/选择器一个），
   只有被 binding 选中的那个收输入、画活动光标。
3. 把问题选择框、M-x、补全、isearch 收成同一套 cursor 操作（move/select/
   activate/cancel/jump），只在容器和激活语义上不同。
4. 给 cursor 定值语义：位置是值 + 容器 revision + 编辑映射；编辑/undo 映射**所有**
   注册的 cursor，不只活动那个。
5. 投影只读：几何、side、goal、滚动、IME 都是投影；只有明确标注的视图提示可以
   回传给移动操作。
6. 先修可复现的 bug（分窗焦点、问题框两套焦点），再谈统一；每一片都能独立回滚。

**不变量（C1–C11，详见 FM1.0 产出文档）**

| # | 不变量 |
| - | --- |
| C1 | 每个 cursor 绑定唯一 navigable + revision；位置始终合法或显式 detached |
| C2 | 编辑/undo 映射所有 cursor；没有裸 index，没有过期缓存 |
| C3 | 每帧恰好一个活动 binding；活动 cursor 唯一；非活动 cursor 可画但不可输入 |
| C4 | modal push/pop 与 nested enter/exit 分开，各自成对；退出恢复 binding（含 pane），不是快照 |
| C5 | 模型操作只经 cursor API；没有直接 setf position/index |
| C6 | 投影只读；只有 goal/side 这类显式视图提示可回传，且限定用途 |
| C7 | event-target、命令表、可见光标由 binding 派生，单写点 |
| C8 | 事务：preview 不提交，abort 回滚，commit 保留；与 undo 的边界明确 |
| C9 | 跳转记 marker；return 跨编辑仍可用 |
| C10 | hover / IME / 鼠标 / 滚动不是 cursor |
| C11 | 每帧一个 binding；多 frame 各一个；不存在进程级单例光标 |

## 2. 模型（一页，完整版在 FM1.0）

```text
L0 Navigable   可导航序列/树：文档、候选表、选项表、表单字段、匹配表、窗口表
L1 Cursor      指针：navigable + position + anchor + marks + revision + 视图提示
L2 Binding     焦点绑定：当前哪个 cursor 收输入；modal 栈；owner / 命令表 / event target
L3 Projection  投影：layout → 光标格、选区矩形、行高亮、滚动、IME 位置
L4 Records     屏幕真相：output record / history（CG3 已有）
```

最小协议（名字是草案，FM1.0 定稿）：

```lisp
;; L0
(navigable-forward  navigable position &key unit)
(navigable-backward navigable position &key unit)
(navigable-item-at  navigable position)
(navigable-enter    navigable position)
(navigable-capabilities navigable)   ; :editable :selectable :activate :wrap
(navigable-revision navigable)

;; L1
(defstruct cursor navigable position anchor marks revision view-hints)
(cursor-move cursor operation)       ; :next :prev :up :down :enter :exit
(cursor-select cursor operation)     ; 扩选/勾选
(cursor-activate cursor)             ; Enter：容器定义
(cursor-cancel cursor)               ; Esc：容器定义
(cursor-jump cursor location)        ; 跨容器跳转，记 return marker
(cursor-location cursor)
;; 事务：isearch/补全预览/query-replace
(cursor-begin-transaction cursor)
(cursor-preview-transaction cursor position)
(cursor-commit-transaction cursor)
(cursor-rollback-transaction cursor)

;; L2
(activate-binding frame cursor &key owner command-table event-target)
(deactivate-binding frame)
(current-binding frame)
```

**两种栈要分开**：

- nested：文档 → 公式 → 单元格；父 cursor 保留，子 cursor 活动，enter/exit 成对。
- modal：M-x/问题/isearch；整个 binding 被替换，退出恢复原 binding（含 pane）。

**位置是值，不是活迭代器**：文档会改、多个视图共享；cursor 用
`(navigable, position, revision)`，编辑经文档映射函数生成新位置。真正的迭代器/裸
index 会在编辑后失效，这是现在 point/caret 分叉的根因之一。

**覆盖检查**（目标状态，不是现状）：

| 交互面 | L0 容器 | L1 指针 | 备注 |
| --- | --- | --- | --- |
| 文本/块文档 | document 树 | gap + side；point+anchor | side 是视图消歧 |
| 公式 | formula 树（嵌套） | cell path | enter/exit，父指针保留 |
| 表格 | 单元格网格（嵌套） | cell + row/col | 同上 |
| M-x | 命令序列（按 query 过滤的派生序列） | index + query | activate=执行 |
| 问题单选 | 选项序列 | index | activate=选中 |
| 问题多选 | 选项序列 | primary + mark set | activate=勾选/确认 |
| 自由文本/表单 | 字段序列 / 文本框 | field index / text caret | 字段间 Tab |
| isearch | 匹配序列（派生） | match index + base cursor | preview 事务 |
| 补全 | 候选序列（派生） | index + insertion point | preview 事务 |
| dired | 条目序列 | index | activate=打开 |
| 帮助链接 | presentation 序列 | index | activate=打开 |
| 分窗 | 窗口树/叶子序列 | pane index | activate=换 binding |
| 缓冲区/标签 | buffer 序列 | index | activate=切换 |
| 跳转历史 | marker 栈 | 无独立 cursor | 挂在 cursor 上 |

## 3. 切片

### FM1.0 设计文档（先做）

- 新建 `documentation/focus-model.md`：L0–L3 焦点模型 + L4 记录层（只标注沿用
  CG3）、最小协议、两种栈、事务/映射、C1–C11、覆盖矩阵、“什么不是 cursor”。
- 调整职责边界并加链接：
  - `caret.md` 继续拥有 document caret cell（缝隙 + side）与移动总函数；
  - `interaction-state.md` 继续拥有 Esc/owner/临时窗口；
  - `focus-state-machine.md` 只保留输入/可见性状态机；
  - `model-and-interaction.md` 词汇表补 `navigable / cursor / binding / projection`；
  - `documentation/README.md` 增加入口（文档存在后）。
- 明确三个待定决策：cursor 值语义、cursor 归属（session vs registry）、
  side 属于 view cursor 还是 document position。
- 验收：文档存在、交叉链接通、覆盖矩阵无遗漏；不写代码，不动实现。

### FM1.1 模型原语

- `location`、`cursor` 结构、revision、编辑映射、事务；headless 测试。
- 不接 GUI；先用假容器（列表 + 小树）验证 forward/backward 互逆、编辑映射、
  事务回滚。
- 这一步决定“值语义 + 映射”是否站得住；如果性能/语义不可行，后面的切片要缩。

### FM1.2 列表 cursor + 问题选择框（第一个纵向切片）

- 列表 navigable（行、label、activate 语义），cursor 提供 move/activate/cancel、
  循环/边界、digits 直选。
- 问题大选择框与 ask-pane 收成同一个 `:question` modal binding：
  `event-target` 由 binding 写 `port-keyboard-input-focus`；Esc/Enter/数字走 cursor
  操作；底层 caret 不画；点卡片 = 激活 binding，不再抢 minibuffer。
- 删除/改写 `focus-choice-input` 的临时补丁。
- 验收：单选、多选、自由文本三条路径的焦点行为一致；探针
  `check-question-focus`（至少覆盖 输入框/对话区/编辑区 × 单选/多选/自由文本 ×
  点击卡片 × 队列推进 × Esc/Enter）。

### FM1.3 分窗 cursor（修当前 bug）

- 窗口叶子序列 navigable；binding 带 pane 身份。
- 点击分窗、`C-x o`/切窗命令都走 `activate-binding`；只有活动 pane 画 caret；
  buffer point 从活动 cursor 派生，不再由被点 pane 直接改。
- 休眠 pane 的 cursor 保留但不收输入、不投影；撤销/后台编辑映射所有 pane cursor。
- 验收：分窗点击后键/画/行号同源；`check-focus-singularity` 的分窗组。

### FM1.4 派生 cursor：M-x / 补全 / isearch

- 派生 navigable：source、query、映射回源位置、失效规则。
- M-x：候选序列 + 查询 + activate=执行；底层 binding 不变，modal 退出恢复。
- 补全：候选 + insertion point，preview 事务。
- isearch：匹配序列 + preview 事务；Esc 回滚、Enter 提交；不再手存
  `original-caret/original-selection`。
- 私有 `read-gesture` 循环保留也可以，但必须“安装 binding → 读 → 恢复”，
  不得直接写 port focus。

### FM1.5 文本文档适配（最高风险，最后做）

- session cursor 成为唯一模型指针；`edit:point` 降为兼容投影/legacy adapter。
- 编辑/undo 映射所有注册 cursor；休眠分窗的 caret 也映射或按 revision 惰性校验收。
- side/goal/prefix 归投影；`display-line`/页/像素这类依赖排版的移动明确走投影，
  不假装是纯模型单位。
- 验收：现有 caret/移动/重画探针全绿；`check-caret-point`、`check-caret-cell-involution`、
  `check-caret-escape`、`check-caret-spelling`、`check-cursor-writes`；
  活窗检查按 AGENTS 的要求（冷启动 + 真实按键 + 截图）。

### FM1.6 统一性探针与棘轮

- `check-focus-unification`：容器 × 投影 × modal/nested × 分窗矩阵，断言 C1–C11；
  其中“新增一个假 picker 不改焦点代码”作为验收用例。
- 静态检查：`port-keyboard-input-focus` 的直接写点只允许在 binding 实现；
  命令路径不得用 `current-window`/`present-window` 二次推导。
- 把 `dev/focus-writes.json` 的基线按实际收敛情况更新（只降不升）。

## 4. 约束与不做

- **不要**进程级单例 cursor/全局 `*cursor*` 位置变量；全局的是 binding。
- **不要**把 M-x、问题表、候选表硬塞进 `eikonal.document` 的节点树；用最小
  navigable 协议适配。文本 units（词/段/显示行）和排版单位属于容器/投影，不进
  通用 cursor。
- **不要**一次性重写 caret 模型；FM1.5 之前文本文档的现有不变量保持。
- **不要**新增门禁；探针按 [../no-gates.md](../no-gates.md) 的口径按需跑。
- **不要**把 hover/IME/鼠标/滚动并进 cursor；它们只是投影或输入细节。
- 不改用户可见行为，除非该切片明确在修 bug（FM1.2/FM1.3）。
- GUI 可见改动按 `AGENTS.md` 的「修复环路：先复现，再宣称」与「提交与验收」做
  冷启动活窗 + 真实按键 + 截图；离屏探针绿不等于用户可见完成。

## 5. 风险与已知边界

- **过度统一**：把文本编辑的 unit/纵向移动当成通用 cursor 操作，会把排版依赖
  带进模型。保持导航单位分层。
- **性能**：每次编辑映射所有 cursor 可能变贵（10MB 文档、多分窗）；FM1.1 先测，
  必要时改成 revision 惰性校验 + 活动 cursor 即时映射。
- **旧协议**：`edit:point`、`current-cursor`、`current-buffer` 有包/命令在用；
  FM1.5 用兼容投影过渡，不一次性删。
- **CLIM 输入循环**：`accept`/`read-gesture` 的模态语义不能简单去掉；第一版允许
  保留，但要求绑定成对。
- **现有文档**：`focus-state-machine.md` 只覆盖输入/可见性，不要把它扩成光标模型；
  `caret.md` 仍是 document caret 的 owner。

## 6. 验证

- 每片：`make test`（或 `make test-fast`）＋该片探针；GUI 改动加 `make smoke`。
- 统一性判据：新增 picker 只加 navigable 适配 + 投影，不改 focus/Esc/current-*。
- 回归：分窗点击、问题框三条路径、M-x、isearch、补全、公式进入/退出、撤销/重做
  后的光标位置。
- 记录：每片在本文 §7 写改了哪些文件、跑过哪些命令、数字、遗留；不把探针数字
  抄进 status/README 当门禁。

## 7. 结果

（未开工。FM1.0 完成后在这里补文档路径与核对结果；FM1.1+ 每片补一节。）

## 8. 新会话 brief

只带这一页。先读 [../model-and-interaction.md](../model-and-interaction.md)、
[../caret.md](../caret.md)、[../interaction-state.md](../interaction-state.md)、
[../focus-state-machine.md](../focus-state-machine.md)。FM1.0 只写设计文档与链接，
不动代码；FM1.2 从问题单选开始，不要先碰文本文档适配。只改自己拥有的文件；
只 `git add` 自己改的文件，禁止 `git add -A`。
