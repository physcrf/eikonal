# 聊天记录 buffer 化：迁移设计（归档）

> **归档**：2026-10-25。当前聊天架构见 [../chat.md](../chat.md)。
> 以下保留当时的推导与设计稿；实装已偏离部分见文中「与下面设计稿的偏差」。
>
> 状态：**唯一聊天窗格（2026-10-21）**。旧的有样式消息面板与其 C-c C-v / C-c C-b 入口已经
> 删除；`CHAT-TRANSCRIPT-BUFFER-PANE` 现在就是开窗默认、也是唯一的对话区，把会话画成
> **带样式的富文本**（2026-10-25 起聊天默认 document 视图，但 document 的显示行复用
> 这套富文本排版；`C-c C-d` 切到旧分页视图）：正式回答整段铺开（Markdown 标题 / 加粗 / 斜体 / 行内代码 / 链接 /
> 列表 / 引用 / 分隔线 / 代码卡 / 表格都照 dsh web 的口径排），过程内容收成一行
> 「图标 + 标题 · 摘要」，你自己的消息靠右垫一层淡蓝气泡并带 `HH:MM`，报错红、折叠灰，
> 模型正在生成的实时思考行与提问选择框也画在这块窗格里。**只画最后一页**
> （`C-c C-u/n/e` 翻页；外面包一层 scroller 只做裁剪，页滚动只改页偏移；高度固定
> `*chat-scroll-height*`，页行区间按最终 region 记），不把整段文本交给 eikonal view 去逐行测量。
> 样式层在 `code/gui/clim-esa/chat/chat-transcript-view.lisp`：消息 → 行 + run + 行元数据，
> 折行按 run 自己的字宽量，光标/选区仍只认 `(行, 列)`。
>
> **2026-10-25 补记：聊天默认 document 视图，但外观复用富文本。**
> `CHAT-TRANSCRIPT-BUFFER-PANE` 的 `DOCUMENT-MODE` 初值是 T（见 `chat.lisp`）：每条
> 消息是 `message-node`，整个会话投影成 document，按像素滚动并默认跟随底部。document
> 的**显示层**把本文描述的富文本/折叠屏幕行铺开，所以开窗看到的仍是上一版 dsh web 的
> 右侧用户气泡、折叠摘要、表格/代码卡；`C-c C-d` 切到旧的分页视图，
> `M-x show-chat-document` 把当前会话开成独立的 document 窗口。两套视图共享同一份会话
> 与选择状态。
>
> 窗格有自己的**文本光标、选区和折叠**：
> `↑`/`↓` 逐行、`←`/`→` 逐字，`C-SPC` 放选区锚点（再按一次取消），`Shift+方向键`
> 从当前光标拉选区，鼠标左键落光标、拖动选字，`C-c C-w` 复制选区（没有选区时复制当前行），
> `C-x h` 全选；`Tab` 翻光标下的折叠摘要（点摘要行也一样），`Escape` 先取消选区、没有
> 选区时才把焦点交回输入框。这些状态活在这份**视图文本**的 `(行, 列)` 里，不是 cluffer
> 光标，也不进 `*chat-transcript-pane*` 缓冲区 —— 缓冲区只是文本来源。
>
> **速度**：视图按会话指纹缓存，方向键不再重拼整段文本；每条消息排好的行按消息对象缓存、
> 每行的折行结果按行对象缓存（同一宽度下追加一条消息只折新来的那几行）；光标移动重画
> 当前页（曾试过只擦/画两个字符格的快路径，但逐字重画与整段 run 的字形 hinting 不一致，
> 会把加粗 / 行内代码的字画变，已退回整页重画）；`esclados` 的
> `COMMAND-INHIBITS-FRAME-REDISPLAY-P` 让这些光标命令不再触发整帧 redisplay（每键省掉编辑区/
> 输入框的 `UPDATE-VIEW`）。离屏实测 3000 条消息（约 40 万字符）：方向键约 20–30ms，
> 翻页/滚动约 60ms；第一次把整段排成富文本并折行约 0.25 秒，之后追加一条只重折新来的几行
> （约 5ms），视图本身约 0.2 秒。
> 方块的格宽按**实际排版步进**（两个前缀宽度之差）算，不用 `STREAM-CHARACTER-WIDTH`：
> 中文等宽字体对拉丁字会报整个 em 宽，方块会擦到右边的字（2026-10-21 修的「过字不见了」）。
>
> **实时行与提问框也在窗格里**：模型正在生成的思考/回答是视图末尾的一行（按窗格宽度
> 折到最后一行，灰字 + 图标）；模型向人提问时，选项框接在正文下面，翻页时给框预留高度。
>
> `C-c C-t` 仍把快照导出到普通缓冲区 `*chat-transcript*`（可搜索/复制/另存），`C-c C-f`
> 跟随它。消息 decoration 用 `CHAT-MESSAGE-PRESENTATION`；普通左键只落光标，
> `Shift+左键` 仍走 presentation 的 describe（`C-c C-t` / `C-c C-f` 的普通缓冲区用 lazy
> 布局：长会话打开时停在顶部，不追求一眼看到最新；要看最新一页用聊天窗格的
> `C-c C-u/n/e`）。`*chat-scroll-height*` 预留输入卡片的 18 像素，否则聊天 rack
> 会把底部 minibuffer 顶出窗口。
>
> **与下面设计稿的偏差**：原计划用 `make-eikonal-pane` + fundamental view 显示整个缓冲区；
> 实测 740k 字符 / 2 万行的 transcript，`update-view` 要 16 秒，滚动到底也会把前面所有行
> 量一遍。最终改成“缓冲区只做文本来源，窗格自己按页画”，光标/选区也由窗格自己的视图
> 坐标实现（`CHAT-TRANSCRIPT-BUFFER-VIEW`），没有复用 fundamental view。设计稿保留，
> 作为当时的推导记录。

## 1. 设计时的状态

> 下面是动手前的样子，留作推导记录；实装结果见开头状态段。

- `chat.lisp` 用 `redisplay-frame-pane` 整段重放：消息 → 行记录 → 输出记录。
- 光标、命中、折叠、滚动位置都是面板自己的状态：
  `frame-chat-transcript-cursor-*`、`chat-transcript-scroll-state`、
  `chat-item-record` / `presentation`。
- `chat-commands.lisp` 有 `chat-transcript-table` 的上下左右移动命令，但它们移动的是
  面板光标，不是缓冲区光标。
- `*chat-transcript*` 是纯文本快照，只用于复制/搜索；它和面板是两套数据。

## 2. 目标

缓冲区成为**唯一文本来源**，面板只负责画：

1. 消息文本、工具抬头、折叠提示都写进缓冲区；
2. 光标、选区、滚动由 `eikonal-pane` 的既有实现提供；
3. presentation（点工具输出、点折叠框）用 decoration 的 `:presentation` 挂到文本上；
4. 面板不再保存 `frame-chat-transcript-cursor-*`，只保留「显示哪个缓冲区」。

## 3. 分步

### 第 1 步：消息 → 缓冲区渲染器

- 新增 `CHAT-TRANSCRIPT-RENDER`：接收 `chat-session`，写一个只读缓冲区；
- 每条消息一个 `(line,column)` 区间，记录在 side table：
  `(message . (start-line start-column end-line end-column))`；
- 工具/错误/折叠用 decoration 标出，先不做 presentation；
- 这一步可以复用 `chat-message-transcript-text` 的抬头格式。

### 第 2 步：面板改为画缓冲区（并排原型）

- 用 `make-eikonal-pane` + `fundamental` view 显示该缓冲区；
- 删除 `chat.lisp` 里按消息重放的循环，改为 `redisplay-frame-pane` 普通 pane；
- 折叠框、工具输出先退化为纯文本/decoration；presentation 下一步补。

### 第 3 步：presentation 与交互

- 渲染时给每个可点区间加 `:presentation`（消息对象、tool-call、fold）；
- `com-describe-chat-message` / 折叠命令改为对缓冲区当前位置/decoration 操作；
- 光标移动命令直接复用 `fundamental-table`，删掉 `chat-transcript-table` 的重复实现。

### 第 4 步：清理

- 删除 `frame-chat-transcript-cursor-*`、`chat-transcript-scroll-state`、
  `chat-item-record*` 的专用路径；
- `*chat-transcript*` 镜像命令可以保留为「导出」，但不再是第二套文本。

## 4. 约束

- 消息是流式追加的，渲染器必须支持「只重画最后一条」；
- 工具输出可能很长，折叠必须在缓冲区里有一行可点的摘要；
- presentation 的 `:presentation` 会随 decoration 走，保存 `.eik` 时要跳过它；
- 只读模式（`read-only-mode`）已经可用，面板缓冲区直接开它；
- 聊天镜像的 `append-buffer-text` / `replace-buffer-tail` 已经证明增量更新可行。

## 5. 风险

- 面板的命中测试、滚动锚定、折叠状态与 buffer 坐标的映射是主要复杂度；
- 现有 `chat.lisp` 约 2300 行，迁移期间要保留旧 pane 作为回退开关；
- presentation 的 `accept`/命令参数与鼠标位置要和 buffer 光标对齐。

## 6. 验证

- `dev/audits/check-chat-transcript-pane.lisp`（75 项，无窗口；项数以脚本输出为准）：视图文本、末尾空行、光标
  移动、选区/全选、折叠开关，以及富文本行（Markdown 标题 / 粗体 / 行内代码 / 代码卡 /
  表格 / 用户气泡 / 折叠图标 / 报错红）；不依赖端口。
- `dev/repl/probe-chat-transcript-pane.lisp`（26 项，真窗口/离屏均可）：
  焦点、方向键、`C-SPC`、Shift+方向键、Tab、`C-x h`、Escape、鼠标点击与拖动、翻页，
  以及 `C-x e` 之后窄面板里正文不溢出。
