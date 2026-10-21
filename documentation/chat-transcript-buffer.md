# 聊天记录 buffer 化：迁移设计

> 状态：**核心交互已完工（2026-10-21）**。**开窗默认显示**只读的缓冲区窗格；
> `C-c C-v` 仍可切到旧的有样式消息面板（回退用）。新窗格 `CHAT-TRANSCRIPT-BUFFER-PANE` 把同一段对话画成
> **纯文本视图**：正式回答整段铺开，过程内容收成 `【过程】…` 一行。**只画最后一页**
> （滚轮、`C-c C-u/n/e` 翻页；外面包一层 scroller 只做裁剪，页滚动只改页偏移；第一次
> 显示时把 viewport 归零，点击坐标不会漂；高度固定 `*chat-scroll-height*`，第一次切换后
> 整帧再重画一次，页行区间按最终 region 记），不把整段文本交给 eikonal view 去逐行测量。
>
> 新窗格有自己的**文本光标、选区和折叠**：
> `↑`/`↓` 逐行、`←`/`→` 逐字，`C-SPC` 放选区锚点（再按一次取消），`Shift+方向键`
> 从当前光标拉选区，鼠标左键落光标、拖动选字，`C-c C-w` 复制选区（没有选区时复制当前行），
> `C-x h` 全选；`Tab` 翻光标下的折叠摘要（点摘要行也一样），`Escape` 先取消选区、没有
> 选区时才把焦点交回输入框。这些状态活在这份**视图文本**的 `(行, 列)` 里，不是 cluffer
> 光标，也不进 `*chat-transcript-pane*` 缓冲区 —— 缓冲区只是文本来源。
>
> **速度**：视图按会话指纹缓存，方向键不再重拼整段文本；光标移动走「只擦/画两个字符格」
> 的快路径，不重放整页；`esclados` 的 `COMMAND-INHIBITS-FRAME-REDISPLAY-P` 让这些光标
> 命令不再触发整帧 redisplay（每键省掉编辑区/输入框的 `UPDATE-VIEW`）。离屏实测
> 3000 条消息（约 40 万字符）：方向键约 15–20ms，翻页/滚动约 60ms。
> 方块的格宽按**实际排版步进**（两个前缀宽度之差）算，不用 `STREAM-CHARACTER-WIDTH`：
> 中文等宽字体对拉丁字会报整个 em 宽，方块会擦到右边的字（2026-10-21 修的「过字不见了」）。
>
> **仍由旧面板承载的两处**：模型正在生成时的实时思考行、以及模型向人提问时的选择框。
> 新窗格显示**已经落成**的消息；要边生成边看实时行、或点选项回答时，`C-c C-v` 切回旧面板。
>
> `C-c C-t` 仍把快照导出到普通缓冲区 `*chat-transcript*`（可搜索/复制/另存），`C-c C-f`
> 跟随它；`C-c C-b` 是旧面板里的纯文本原型。`CHAT-TRANSCRIPT-RENDER` + 消息区间表已实现，
> `C-c C-t` / `C-c C-v` 都用它。消息 decoration 用 `CHAT-MESSAGE-PRESENTATION`；新窗格里
> 普通左键只落光标，`Shift+左键` 仍走 presentation 的 describe（`C-c C-t` / `C-c C-f` 的
> 普通缓冲区用 lazy 布局：长会话打开时停在顶部，不追求一眼看到最新；要看最新一页用
> `C-c C-v` 的缓冲区窗格）。`*chat-scroll-height*` 预留输入卡片的 18 像素，否则聊天 rack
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

- `dev/audits/check-chat-transcript-pane.lisp`（12 项，无窗口）：视图文本、末尾空行、光标
  移动、选区/全选、折叠开关；不依赖端口。
- `dev/repl/probe-chat-transcript-pane.lisp`（30 项，真窗口/离屏均可）：`C-c C-v` 切换、
  焦点、方向键、`C-SPC`、Shift+方向键、Tab、`C-x h`、Escape、鼠标点击与拖动、翻页，
  以及 `C-x e` 之后窄面板里正文不溢出。
