# 聊天输入框的框架性检查（2026-11-03）

> 结论先说：**不是单个 bug，是输入框没有成为一等 UI 部件**。它同时活在
> 「缓冲区 / document surface / 焦点开关 / 命令表 / 像素级 composer」五套模型里，
> 每套各有一条「当前是谁」的规则。今天反复出现的症状，基本都是这五套规则对不上。
> 执行计划拆在 [CH1-chat-ui-foundation.md](CH1-chat-ui-foundation.md)（已完成归档）。

## 证据

- 这次会话里 67 条用户消息，输入框/光标/聊天区相关占了大半；今天一天内
  `CHANGELOG.md` 里输入框、气泡、M-x、滚轮、选区相关的条目就有二十多条。
- `frame-chat-input-active` / `frame-chat-transcript-active` 两个焦点布尔在
  `code/` 里被引用 **40 次**，直接 `setf` **10 处**；另有 `PRESENT-WINDOW`、
  `EDITOR-VISIBLE-P`、`EDITOR-AREA-VISIBLE-P` 参与推导。
- `chat-input-table` 只有 **17 处 `bind-key`**（其中一处还是 32–126 的循环），
  而编辑区的 `fundamental-table` 是 motion/insert/delete 等多张表叠出来的。
- 输入框缓冲区在 `frame:buffers` / `frame:windows` / 缓冲区历史 / 关缓冲区 /
  存盘 / 帮助布局里被**十几处**按身份特殊排除；漏一处它就会变成标签页或存盘目标。
- `chat-input.lisp` 已经顶到 1004 行的 file-size ratchet；`chat-composer.lisp`
  392 行里很大一部分是设备像素、圆角、抗锯齿与重绘顺序的补丁。

## 结构性问题

### F1. 焦点不是一个状态，是四个状态

现在同时存在：

1. `frame-chat-input-active` / `frame-chat-transcript-active` 两个布尔；
2. `frame:present-window`（输入框/编辑区，还受编辑区是否可见、是否 0 宽影响）；
3. `document-surface-focus-pane`（对话区 > PRESENT-WINDOW）；
4. `frame:find-applicable-command-table` 里一条 7 分支的 `cond`，把帮助、补全、
   对话区、输入框、主 surface 又各判一遍。

`chat-input-focused-p` 是为了弥补 1 与 2 不一致才出现的；`editor-window` 是为了
把「字打给谁」和「当前标签页」分开才出现的；`current-document-session` 之前只看
`PRESENT-WINDOW`，焦点在对话区时会拿到输入框的 session（本次已改成先问焦点）。

**今天的例子**：状态行「↑」直接执行 `COM-CHAT-SEND`，焦点可能还在对话区；
`chat-input-send` 只写 `INPUT-ACTIVE = T`，留下两个布尔同时为 T。命令表和光标都
先看 `TRANSCRIPT-ACTIVE`，于是发完字仍打进对话区。

### F2. 输入框是「第二套编辑器」

输入框是真正的 `document-surface-pane`，但它的命令表继承的是
`document-surface-table`，不是注释里写的 `fundamental-table`（两处注释都写错了）。
结果是一套平行的 `com-chat-input-*` 命令，只覆盖了输入框的一部分编辑动作。
用同一套手势查两张表，实测：

| 手势 | 聊天输入框 | 编辑区 |
| --- | --- | --- |
| `C-d` | 无 | `COM-DELETE-ITEM` |
| `C-w` | 无 | `COM-KILL-REGION` |
| `M-d` | 无 | `COM-DELETE-WORD` |
| `M-Backspace` | 无 | `COM-ERASE-WORD` |
| `Home` / `End` | 整个 surface 滚到顶/底 | —（用 C-a/C-e） |
| `Delete` | 无 | 无（这一条编辑区也缺） |

输入框里 `Up`/`Down` 又被历史翻页占用，多行文本没有上下移动；`Enter` 只能发送，
没有「插入换行」的修饰键。这不是某一键没绑，而是**输入框没有共享编辑区的编辑命令
层**：`com-chat-input-insert/backspace/left/...` 与 document surface 的命令各写一套，
每加一个编辑动作就要记得两边都补。

### F3. 重绘契约是「画完再补」

输入框的显示层混了四种重绘方式：

- 焦点切换走 `REDISPLAY-FRAME-PANES :FORCE-P T`（整帧重放）；
- 打字走 `REDISPLAY-FRAME-PANE input :FORCE-P T`；
- 发送清空走 `WINDOW-CLEAR` + 整块重画（`CHAT-INPUT-REFRESH-FULL`），因为增量重画
  会留下旧光标；
- composer 的边框/四角在 `HANDLE-REPAINT :AROUND/:AFTER` 里按设备像素补画，还要
  和子窗格的行级清除抢顺序。

`chat-composer.lisp` 里那些「上沿消失 / 四角消失 / 两像素灰边 / 抗锯齿洗淡」的
注释，都是同一件事：**没有「输入框部件」自己的无效区域与绘制顺序**。每修一个像素
问题就要在某个 repaint 钩子里再加一层补丁。

### F4. 会话/文档身份每帧都在换

`CHAT-TRANSCRIPT-SURFACE-REFRESH` 每次刷新都 `MAKE-READ-ONLY-SESSION` 新建一个
session，再把 caret/scroll/selection 手工拷过去；文档本身又是**原地**增长的。
两件事叠在一起，任何「位置」都可能在新旧文档之间对不上：

- 选区顶到末尾：要比较「同步前的末尾」，但旧实现比较的是已经长过的文档（昨天修）；
- 光标跳回末尾、滚动被重置、旧 caret 残留，都是同一类；
- 输入框更夸张：同一个光标有三份表示 —— 缓冲区 `point`、session 的
  `view-state-caret`、document position。插入/退格前手动同步，其他编辑靠下一次
  `CHAT-INPUT-SYNC-BUFFER-POINT` 补救。

### F5. 输入框缓冲区身份是「例外」

`*chat*` 缓冲区是编辑器缓冲区表里的一员，但：

- `frame:buffers` / `frame:windows` 要滤掉它；
- `frame:present-buffer` 在它被聚焦时会返回它；
- 关缓冲区、存盘、切缓冲区、缓冲区历史、帮助布局都要显式认它；
- 标签页/窗口命令也要记得不把它当普通窗口。

这是一个 UI 私有缓冲区借用了编辑器的 buffer/window 协议。任何新命令只要忘了判断，
输入框就会出现在标签页、被 `C-x C-s` 存盘、或被 `C-x b` 切走。

### F6. 浮层与线程：没有层，也没有统一的 UI 状态锁

- 聊天 rack 是扁平 `vrack`；M-x 候选、补全、提问框都是「额外孩子 + raise」。smex
  浮层这次要新增 `SHEET-OVERLAY-MIXIN` 才不被 rack 压成 1px；之前还出现「候选框
  跑到输入框后面」。
- 回合线程会写 `FRAME-CHAT-REFRESH-QUEUED`、排命令；frame 线程清标记、重画。
  这些 UI 状态没有一把统一的锁，靠 `IGNORE-ERRORS` 和「合并一次」兜底。
  M-x 被 `EXECUTE-COMMAND-EVENT` 打断就是这条路上的一次爆发。

## 本次已经动的

- 焦点收敛为**一个槽** `FRAME-CHAT-FOCUS`（`:INPUT` / `:TRANSCRIPT` / `NIL`），
  两个旧访问器由它派生、写入自动互斥；所有调用点不用改。
- `CURRENT-DOCUMENT-SESSION` 改成先问焦点，再退回 `PRESENT-WINDOW`；焦点在对话区时
  不会再把 `C-_` / query-replace 作用到输入框。
- `CHAT-INPUT-SEND` 同时清掉 `TRANSCRIPT-ACTIVE`，修掉「状态行 ↑ 发送后两个焦点
  都为 T」。
- 审计加了三条：对话区/输入框焦点下 `CURRENT-DOCUMENT-SESSION` 跟着谁、发送后
  输入框独占焦点。`check-chat-surface` 54 项全绿，`check-all.sh` = `CHECK-ALL-OK`。

## 建议的收敛顺序

1. **焦点对象（小，先做）**
   在 `FRAME-CHAT-FOCUS` 之上加一个 `focus-target`（pane + session + command-table
   + caret-policy），让 `PRESENT-WINDOW` / `CARET-SHOWN-P` / `FIND-APPLICABLE-
   COMMAND-TABLE` / `CURRENT-DOCUMENT-SESSION` 都从它派生，删掉 `cond` 里的重复
   分支。验收：四种焦点 × 四个消费者交叉一致；帮助页和补全各加一条。
2. **统一编辑命令（中）**
   让 document-surface 的编辑命令作用于「焦点 session」，输入框的按键表直接继承
   编辑区那张表，只覆盖 `Return` / `Escape` / 历史。补上 `C-d` / `C-w` / `M-d` /
   `M-BS` / `Delete`，并决定 `Home/End` 与 `Up/Down` 在输入框里的语义。
   验收：同一张手势表在编辑区和输入框里解析到同一族命令（除明确覆盖项）。
3. **重绘契约（中）**
   把 composer 边框/圆角从 `HANDLE-REPAINT` 补丁改成独立的 decoration overlay
   （或用 theme 的边框绘制），输入框只负责正文/光标/选区；焦点切换不再整帧重放。
   验收：打字、发送、切焦点、滚动四种路径下，输入框逐像素快照一致。
4. **稳定 session（大）**
   surface 持有一个 session，刷新只更新 document；view state 归 pane 所有，不再
   每帧拷贝 caret/selection。这样昨天的 `PREVIOUS-END` 这类补丁可以删掉。
5. **浮层层与 UI 状态锁（大）**
   给 rack 增加正式的 overlay 层（z-order、modal、命中穿透规则）；回合线程写 UI
   状态统一走一把 frame UI 锁或命令队列，不再直接写 slot。

前两步能把「输入框像另一个编辑器」和「焦点对不上」这两大类症状收掉；后三步是防止
同样的问题换一种形式再长出来。
