# 交互状态：焦点、光标、临时窗口

> 状态：current（2026-11-16 开；Esc 已收口到 `COM-FOCUS-ESCAPE`；FM4 F4.7（2026-12-13）
> 已删除独立 owner 栈：overlay owner 从 UI flags 派生、modal stack 从 active path 派生，
> §2 的 owner 栈保留为历史设计；光标移动已收口到 `DOCUMENT-SURFACE-APPLY-CARET` /
> `SESSION-SET-CARET`）。最后核对：2026-12-13（FM1.0 把通用焦点/指针/投影模型切到
> focus-model.md；本文保留 Esc/临时窗口/覆盖层与 frame 焦点入口）。
> 相关：[caret.md](caret.md)（光标的模型/不变量/验收）、
> [focus-model.md](focus-model.md)（L0–L3 焦点模型、binding、事务、GUI 运行时合同）、
> [model-and-interaction.md](model-and-interaction.md)（统一词汇/不变量）、
> [tables.md](tables.md)、[math-mode.md](math-mode.md)、
> [architecture.md](architecture.md) §2、[mode-system.md](mode-system.md)、
> [chat.md](chat.md) §3、[document-contract.md](document-contract.md) §6。
>
> **职责边界**：本文拥有 Esc 的优先级、owner 栈、临时窗口/帮助/覆盖层的开关与
> 还原；`FOCUS-TARGET` 的语义焦点解析仍在这里描述。**通用指针模型**
> （navigable/cursor/binding/projection、`eikonal.focus` 协议、C1–C31、OS/frame
> 焦点、事件路由、IME、damage 代数）归 [focus-model.md](focus-model.md)。FM1.2
> 起 owner 栈逐步由 modal binding 取代；FM1.3 起 frame/OS 焦点由 binding 派生。

## 0. 一句话

**焦点、光标、临时窗口各只能有一个真相；Esc 只处理栈顶那一层。**

2026-11-16 的真实迭代里，Esc 连按退出、list-chats 关闭不销毁、思考时 Esc 调回输入框、
光标显示与实际位置不一致，都是这三套状态各写一遍推导造成的。修单个键位会按下葫芦
浮起瓢，所以这里把目标模型和迁移顺序写死。

## 1. 当前实现（迁移起点）

- `focus-target.lisp`：`FOCUS-TARGET` 一次算出 KIND / PANE / PRESENT-PANE / COMMAND-TABLE /
  CARET-PANE / BUFFER / OWNER，其它访问器从它派生。**已经收掉了四处各自 `cond` 的旧写法。**
  OWNER 是 `:EDITOR` / `:CHAT-INPUT` / `:CHAT-TRANSCRIPT` / `:TEMPORARY` / `:HELP` /
  `:COMPLETION`，`COM-FOCUS-ESCAPE` 只按它分派；包级 handler 可在内置分派前拦截
  （见 §4）。临时窗口/帮助已经走
  `PUSH-FOCUS-OWNER` / `POP-FOCUS-OWNER` 的显式栈；聊天焦点/补全仍由
  `FRAME-CHAT-FOCUS` 与浮层标志推导，尚未全部栈化。
- `overlay-layer.lisp`：补全/帮助等逻辑浮层的 z-order 与 modal 焦点回退。
- `temporary-window.lisp`：list-chats 这种整页一次性视图的登记、布局还原、销毁。
- `escape-command.lisp`：`COM-FOCUS-ESCAPE` 按「补全/帮助/临时窗口 → 聊天转录/输入框 →
  line view/编辑面板」分派；各命令表只把 Esc 指过来，不再各绑一个动作。

仍未收干净：

- `%FOCUS-TARGET-KIND` 仍从 `FRAME-CHAT-VISIBLE-P`、`FRAME-CHAT-TRANSCRIPT-ACTIVE`、
  `FRAME-CHAT-INPUT-ACTIVE`、`FRAME-EDITOR-VISIBLE-P`、`EDITOR-AREA-VISIBLE-P` 这些
  布尔量 `cond`；新增交互面时要同时改它和命令表/`present-pane`。
- 光标仍是「view-state caret」与「buffer document point」两份存储，但 session 层
  已收出 `%SESSION-NOTE-CARET`：undo/redo、编辑后夹取、session 切换、GUI 的
  选区/恢复/编辑/行移动，以及焦点切回编辑区时对齐当前 surface caret 都走它；GUI 的
  `%DOCUMENT-SURFACE-SYNC-BUFFER-POINT` 只转发到 base 的同一实现。pane 侧的
  「软换行侧 + goal column」已合成一个 `CARET-PRESENTATION` 结构：位置仍是 session
  真相，呈现状态是 pane 真相，`SET-CARET` 一处清两者。
  **2026-12-11 起位置只有一个拼法**：`CANONICAL-DOCUMENT-POSITION` 委托
  `DOCUMENT-POSITION-CANONICAL`（`(run, len)` 折成下一个缝隙），layout 的
  行首/行尾也存规范缝隙；以前同一个缝隙可以存成 `(0,3)` / `(1,0)` 两种，画在
  两个屏幕格，方向键到同一格后的行为取决于到达路径（用户报的「同一位置表现不
  一样」）。side 仍负责软换行/行边界的光标格选择。见
  `documentation/archive/2026-12-archive-batch16.tar.gz` 包内
  `2026-12-11-caret-cell-asymmetry.md`。
  **2026-12-11 起移动走「光标格」**：`EIKONAL.TYPESETTING:CARET-CELL`（position + side）
  是左右/上下唯一交换的对象，`CARET-CELL-NEXT/PREV/VERTICAL` 是总函数；GUI 的移动
  单位只交换光标格，不再自己搜索候选行/判断 boundary。见
  `documentation/archive/2026-12-archive-batch16.tar.gz` 包内
  `2026-12-11-caret-trap-in-blocks.md`。
  **光标的完整设计（cell、移动总函数、绘制度量、不变量清单）见 [caret.md](caret.md)**；
  本文只保留焦点/owner/Esc 与移动命令的接线。GUI 的**移动命令**
  已再收一层到 `DOCUMENT-SURFACE-APPLY-CARET`（位置/侧/goal/选区/滚动/局部重画），
  方向键、C-a/C-e、词/段、表格、dired/chats 都只提供 unit handler。仍直接写
  view-state 的只剩分窗 clone、只读 tree session、点击/翻页/跳转和聊天转录区这些
  自带整块刷新语义的路径；`dev/probes/check-cursor-writes.py` 检查导航文件为 0。
- 滚动/重绘仍是「按键 → 重排/重画」的整段路径；`CHAT-LIVE-THROTTLE` 让流式刷新
  给输入让路，`DOCUMENT-SURFACE-INPUT-PENDING-P` 让方向键队列非空时跳过中间重画
  （2026-11-16 已落地；队列里还有**后续键盘事件**时连 `ENSURE-CARET-VISIBLE` 也跳过，
  最后一步一次 ensure+重画；只剩当前键/鼠标事件时照常落帧）；滚轮也按
  `POINTER-SCROLL-EVENT` 做同样的合并。光标/选区/公式移动已按变化矩形局部重画
  （CR1，2026-11-30：`DOCUMENT-SURFACE-REPAINT-CARET-MOVE` / `-INLINE-OBJECT`）；
  滚动仍是整块刷新（CR1.1 接受现状，后续转 RD1）。

## 2. 目标 owner 栈（历史设计；FM4 F4.7 已取代）

```lisp
focus-owner
  owner-kind          ; :editor / :line-view / :chat-input / :chat-transcript
                      ; / :temporary / :help / :completion / :minibuffer
  owner-command-table
  owner-present-pane   ; 字打到哪里
  owner-caret-pane     ; 光标画在哪
  owner-handle-escape  ; Esc 的语义由 owner 自己回答
  owner-close          ; 临时/覆盖层关闭并销毁
```

实现分成两层：**基础焦点**（编辑器 / 聊天输入框 / 聊天转录区，互斥，一个槽）+
**模态 owner 栈**（临时窗口 / 帮助 / 补全，最上层在前）。`FOCUS-TARGET` 把两层合成
一个 `OWNER`；Esc 只调用它的分派，不再从命令表继承链上碰运气。模态层打开 push，
关闭 pop + `owner-close`。

> **2026-12-13 现状**：FM4 F4.7 已删除独立 owner 栈；`focus-target` 的 owner 从
> 覆盖层 UI flags 派生，modal stack 从 active path 派生。本节的“目标”只作历史
> 设计保留，当前行为以 `focus-target.lisp` / `focus-manager` 与 FM4 任务页
> （batch11 包内）为准。

| owner | 命令表 | Esc | 关闭时 |
| :--- | :--- | :--- | :--- |
| editor surface | 模式表 / main-document-surface-table | 开/收聊天列（放回时光标进聊天） | 不销毁 |
| line view | main-line-view-table | 回可编辑 surface | 不销毁 |
| chat input | chat-input-table | 目标编辑取消，否则开/收编辑区 | 不销毁 |
| chat transcript | chat-surface-table | 回输入框（回合在跑、输入框收着时 → 开/收编辑区） | 不销毁 |
| temporary（list-chats / dired 页） | chats-table / dired-table（模式表） | 关闭并销毁 | 还原布局与焦点，丢弃页面 |
| help | help-table | 关帮助 | 还原布局 |
| completion | completion-table | 取消补全 | 收会话 |
| question | 问答专用表 | 取消/回退 | 清卡片 |
| minibuffer | 标准输入 | 取消读行 | 不关 frame |

### 2.1 聊天面板的布局状态机（2026-11-21 收口）

面板由 **4 个量**描述：聊天列可见、编辑区可见、输入卡片展开/收起、焦点归谁。它们只有
一个写入口 `CHAT-LAYOUT-INTENT`（`code/gui/clim-esa/chat/chat-layout-state.lisp`），
用户动作先翻成一个意图：

| 意图 | 谁按 | 聊天列 | 编辑区 | 卡片 | 焦点 |
| :--- | :--- | :--- | :--- | :--- | :--- |
| `:TYPE` | 点卡片/输入框、`C-M-R`、目标编辑、`M-x` | 放回 | 不动 | 展开 | 输入框 |
| `:TO-CHAT` | `M-左`、`M-上`（编辑区） | 放回 | 不动 | 不动 | 能收字的那个（收着就给对话区） |
| `:TO-TRANSCRIPT` | `C-c C-p`、`Shift-Tab`、`M-上`（输入框） | 放回 | 不动 | 不动 | 对话区 |
| `:TO-EDITOR` | `M-右`、`M-下`（输入框）、Esc（对话区·输入收着） | 不动 | 放回 | 不动 | 编辑区 |
| `:TOGGLE-EDITOR` | Esc（输入框） | 放回 | 开/收 | 不动 | 开：编辑区；收：留原处 |
| `:TOGGLE-CHAT` | Esc（编辑区） | 开/收 | 保证开 | 不动 | 放回：进聊天（收着就给对话区）；收起：编辑区 |
| `:TURN-END` | 回合结束 | 不动 | 不动 | 展开 | 在对话区才给输入框 |

三条不变量（原 `check-chat-surface` 按「意图 × 起始状态」逐条验；该审计已退役）：

1. 两列不能都不可见；
2. 焦点永不落在不可见 / 0 行的窗格上；
3. **卡片只因 `:TYPE` 展开** —— 导航永不展开（用户 2026-11-21：思考中按 `M-左` 得到
   「面板回来、光标在对话区」，不是「输入框又冒出来」）。

`C-x e` 只改布局、不搬焦点，是有意的例外（开着编辑器继续在聊天里打字）；`Esc`（输入框）
才是「开编辑区、字交过去」。临时页/帮助占满窗口时各自保存、还原这两个可见量，仍是它们的
责任，不经过意图表。

### 2.2 frame 焦点与 OS 失焦（FM1.0 定入口，FM1.3 落地）

**现在**：焦点只有“聊天输入框/对话区/编辑区/覆盖层”这一层；frame 是否被 WM
激活、窗口是否被最小化/遮挡没有进入状态。CLIM port 的
`window-manager-focus-event` / activate/deactivate 没有统一入口。

**目标**（合同在 [focus-model.md](focus-model.md) §5.0，入口在本文件）：

- `frame-focus-state` = `:active` / `:inactive`；可见性由独立的
  `frame-visibility`（`:visible` / `:obscured` / `:minimized` / `:hidden`）表达。
  只有 **focus-active + visible** frame 的 binding 收键盘；非 active/不可见 frame
  保留 binding 但不收键、不闪、不更新 IME。
- 外部事件统一走 `handle-frame-focus`；各 pane 不得自己监听 WM 事件。
- 失焦：按 [focus-model.md](focus-model.md) §5.5 关闭/提交 IME，暂停闪烁；模态
  不自动关闭，输入暂停；超时/异步会话按 §5.7 定赢家。
- 恢复：恢复原 binding（含 pane），不“跳”到别的窗格；IME 锚点重设；不重放整帧。
- 多 frame：同一时刻只有一个 OS-active frame；各 frame 的 binding 栈独立，键盘
  路由按 OS 焦点，不按 `*application-frame*` 猜。

**验收（FM1.3）**：失焦/恢复不丢 binding、不吃后台键、IME 不残留；多 frame 只有
active 收键；`check-frame-focus`（离屏假 frame）+ 真实窗口失焦/恢复各一次。


## 3. 光标：一个 position

- session 的 view-state caret 是**每个窗格**的真相；buffer backend 的 document point
  是活动窗格的投影。多窗格各自需要独立 caret，所以物理上不把 point 合并掉；
  公开写入口是 `SESSION-SET-CARET`（LR10：写 caret 并同步 buffer point），内部
  undo/恢复走 `%SESSION-NOTE-CARET`。
- tree/read-only：只有 session caret，没有 point。
- **移动命令的唯一写入口是 `DOCUMENT-SURFACE-APPLY-CARET`**：它调
  `DOCUMENT-SURFACE-SET-CARET` 做规范化/折叠/选区/point 同步，再统一处理
  soft-wrap 侧、goal column、ensure-visible 与重画。`APPLY-CARET` 的 `:REFRESH`
  选 `:INCREMENTAL`（方向键）、`:FULL`（点击/翻页/跳转）或 `:NONE`（调用方自己
  重画，例如拖选）；翻页/跳转/普通点击不再自己拼 `SET-CARET + ENSURE + REFRESH`。
  拖选和对象点击也走 `APPLY-CARET :REFRESH :NONE`（位置/侧/选区/point 同一写入），
  只把「擦哪些矩形」留给自己的局部重画；对象选中路径也不再直接
  `%SESSION-NOTE-CARET`。`SESSION-SET-CARET` 是 session 层入口，undo/恢复/编辑提交
  这类非导航路径才直接 `%SESSION-NOTE-CARET`。
- 移动按 **unit + direction** 走同一个 kernel（`DOCUMENT-SURFACE-MOVE`）：
  `:character` / `:display-line` / `:line-edge` / `:word` / `:paragraph`；dired 与
  chats 只注册 `:entry` / `:heading`，不再自己写 caret。unit handler 只回答目标
  document 位置（path+offset），不碰 view state。
- **软换行「侧」不是扁平文档的特例**：`LAYOUT-CARET`（扁平）与
  `LAYOUT-PATH-CARET`（块内路径）都报 `BOUNDARY-P`、都接受
  `:PREFER-NEXT-LINE`；方向键、点击、拖选共用一个定侧函数
  `%DOCUMENT-SURFACE-SOFT-WRAP-SIDE-AT-Y`。2026-12-08 复查前 path 索引是倒序、
  path 版忽略 `:PREFER-NEXT-LINE`、块内点击把侧清成 `NIL`，于是块里折行的边界
  「按下不动」、点下一折行首又跳回上一折行尾。块内按列落位与点击列也改成和扁平
  路径一样的边界算法（左沿第 0 列、行尾列 = 字符数）。
- **表格的 ↑/↓ 也在同一内核里**：单元格内先按块自己的行走；走到首/末行后落到
  相邻行的同一列（列号夹到末列），只有表格首/末行才离开表格。`Tab/Shift-Tab`
  仍是格间移动（`:table-cell` 单位）。
- **公式（math inline object）**：方向键由 `INLINE-OBJECT-MOVE` / `-ENTER` 接管；
  C-a/C-e/Home/End 走 `INLINE-OBJECT-LINE-EDGE`，公式落到整条公式的首/末内容格，
  对象没吃才走文本的 `:LINE-EDGE` 单位 —— 与方向键同一套「对象先吃键」规则，命令层
  不再为公式单独分支。公式表还把 M-left 覆盖成窗口焦点命令；命令查找按
  `EIKONAL.EDITOR.CHAT` → `SURFACE` → `BASE` 依次找，避免 GP1.1 包迁移后把绑定装丢。
- **公式里的 C-k / 段落（CM2.2）**：C-k 清当前格内容、保留槽与结构焦点，`C-c C-k`
  仍是删格；C-↑/C-↓ 先退出公式，再走文档段落单位。两者都先问对象
  （`INLINE-OBJECT-KILL` / `INLINE-OBJECT-PARAGRAPH`），不会出现“文档光标走了、
  公式焦点还藏着”。语义决定与测试见
  [batch4 里的 CM2](archive/2026-12-archive-batch4.tar.gz)（包内
  `2026-12-CM2-caret-model-continuation.md`）§2.2.1。
- 开发构建断言：同一 pane 的 caret 行 == point 行；不等时打印调用点。
- 静态探针：`python3 dev/probes/check-cursor-writes.py` 检查导航文件不再直接写
  `VIEW-STATE-CARET` / `%SESSION-NOTE-CARET`。
- **投影审计（CM2.0）**：位置真相是 `VIEW-STATE-CARET`，buffer 的 `EDIT:POINT` 只是
  投影；`dev/probes/check-caret-point.lisp` 做两件事：
  1. 扫 GUI 树里直接写 point 的站点（`EDIT:MOVE-CURSOR-TO-LINE`、`(setf (edit:mark`、
     `(setf (edit:point`），把 line view/help/列表 pane 等已知例外列进 allowlist；
  2. 在真实 buffer surface 上跑方向键/C-a/C-e/词/段/跳转，每步断言
     `caret 行 == point 行`，并用“直接挪 point”做负控制确认探针抓得到。
  2026-12-08 基线：运行时 16/16 通过；静态 45 处里 **11 处仍是 surface 直写**
  （isearch 5、eval 4、editor-tools 1、xref 1）。CM2.1 第一片已把 isearch /
  query-replace 的 5 处改成 `SESSION-SET-CARET`；CM2.1 第二片再把 eval / xref /
  editor-tools 的 6 处收进 `GOTO-BUFFER-LINE-COLUMN`，现在 **0 处** surface 直写
  （surface 上写 session caret，后台 buffer/line view 回退才写 point）。命中的回退若确实不在 surface 上，行内标
  `CM2-ALLOW` 并在上一行写理由。命令：`sbcl --non-interactive --load dev/probes/check-caret-point.lisp`
  （`CHECK_CARET_POINT_STRICT=1` 时 11 处非零退出）。

## 4. Esc 的优先级（已落地）

`COM-FOCUS-ESCAPE` 按这个顺序，前一层存在就不落到下一层。
**先跑包级 handler**：`*FOCUS-ESCAPE-HANDLERS*`（`REGISTER-FOCUS-ESCAPE-HANDLER`）
在 `:EDITOR` 兜底分支里先于下面的内置顺序执行；返回非 NIL 就结束。公式焦点下
math 注册的 handler 会先“离开公式”，所以第 8 层“编辑区 → 开/收聊天列”在公式里
会被顶掉。

1. 补全会话 → 取消补全；
2. 帮助占满窗口 → 关帮助；
3. 临时窗口（list-chats）→ 关闭并销毁；
4. 聊天转录区 → 输入框（`CHAT-INPUT-FOCUS` 只管聚焦、不展开卡片，收着时拒绝并返回
   NIL）；输入框收着（回合在跑）时这一层没了，那一支改成**开/收编辑区**（`TOGGLE-EDITOR`：
   收着就开、开着就收 —— 用户 2026-11-22 报「在聊天面板里按 Esc 关不掉编辑区」）；
   想打字的入口走 `CHAT-INPUT-START-TYPING`）；
5. 聊天输入框 → 目标编辑取消，否则开/收编辑区；
6. line view → 可编辑 surface；
7. 独立 document 窗口 → 关窗；
8. 主编辑区 surface → 开/收聊天列（放回时光标进聊天：输入框收得了字就给它，否则给
   对话区；收起时回编辑区。都不展开输入卡片）；
9. 其余 → 只提示，不 `frame-exit`。

**任何编辑区/聊天表都不再直接绑 `COM-DOCUMENT-SURFACE-QUIT`。**

## 5. 迁移顺序

1. **已做**：Esc 统一分派 + keybinding/main-surface/chat-surface/chat-list 回归。
2. **已做**：base 焦点槽 + modal owner 栈；temporary/help/completion 的 owner 已进栈。
3. **已做**：caret 由 session 统一写、point 同步；undo/redo/焦点切换/编辑/行移动都
   走同一入口，并有 caret/point 行不变量。
4. 流式 + 3k 消息的按键基线已测（\~1.6ms/键，不含流式整帧）；真实窗口长按与流式
   叠加仍需人工验收；滚动已按队列合并。
5. list-chats/提问卡片的交互表按 dsh web 固定，写进本文并加真实按键 trace。

## 5.1 当前测得的基线（2026-11-16）

- 3000 条消息的聊天 transcript、离屏 frame，`document-surface-move-caret`（现在是
  `DOCUMENT-SURFACE-MOVE` 的 `:display-line`）连走 100 步 `↑/↓`：**159ms（约 1.6ms/键）**；同一版面 100 次
  `document-surface-ensure-caret-visible`：**0ms（命中缓存）**。
- 这组数字只测“模型 + 版面查询 + 局部重画”的按键路径，不含流式刷新；流式期间
  靠 `COM-FOCUS-ESCAPE` 之外的两层合并（`CHAT-LIVE-THROTTLE` 让路 +
  `DOCUMENT-SURFACE-INPUT-PENDING-P` 跳过中间帧）避免队列堆积。

## 6. 验收

- 任意 owner 组合下，Esc 只有一个确定答案，任何序列都不 `frame-exit`；
- 任意导航命令后 caret 行 == point 行；顶部/底部不环绕；`check-caret-point` 严格模式
  surface 直写 0；
- 公式里 C-k 清当前格（C-c C-k 删格）、C-↑/C-↓ 先退出再段落；模型与真实 surface
  测试都不允许“文档光标走了、公式焦点还藏着”；
- 临时窗口关闭后对象不在栈、不在 buffer 表、不可再显示；
- 3000 条消息 + 流式时按住方向键不卡，停键不滑行（p95 < 50ms，目标 < 16ms）；
- 今天用户报过的 22 条交互反馈都能在 `check-*` 里找到对应 trace。

## 7. 不做

- 不再给单张表补 Esc fallback；不在 `%FOCUS-TARGET-KIND` 里加新的布尔分支；
- 不用全量探针替代真实窗口 trace；迭代期按 `AGENTS.md` §0 只跑单审计/秒级检查。
