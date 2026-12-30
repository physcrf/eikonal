# 聊天

> 状态：current；最后核对：2026-12-30。会话文件后缀 `.sexp`，按工作区分层落盘；`C-x l` 列出本工作区全部
> 对话与其他工作区正在跑的会话；上下文占用 ≥20% 标黄、≥80% 标红；身份 persona
> 可按会话选；`run.sh` 默认 `runtime-dev`（`--lite` 回 `runtime-dev-lite`）；自开发
> 档顶栏显示「自开发模式」，`standard` 档可点击切换；聊天走 document 视图与块节点。

## 0. 一句话

**每个目录/文件对象挂一条 AI 会话；对话区是唯一的聊天面板，按 document 视图显示，
排版沿用富文本/折叠外观。** 模型与后端协议在 `eikonal.chat`，界面在
`code/gui/clim-esa/chat/`。

## 1. 分层

| 系统/目录 | 职责 |
| :--- | :--- |
| `eikonal.chat`（`code/chat/`） | 会话、消息、锚点、后端协议、Markdown、折叠策略、落盘、看门狗 |
| `eikonal.fold`（`code/fold/`） | 折叠机制：`fold-state` 展开状态与 `fold-group-adjacent` 相邻分组；纯 CL |
| `eikonal.chat.harness`（`code/chat/harness/`） | 把隔壁 harness 同进程接成后端（可选） |
| `eikonal.editor` 的 `chat/` | 窗格、输入框、状态行、命令表、渲染 |
| `eikonal.chat` 的公开面 | 导出 `message-node` / `chat-session-document` / Markdown codec（`chat-session-markdown` 等）；`eikonal.api` 不含 chat |

`eikonal.chat` 不认识 CLIM，也不认识 harness；后端在加载时自己登记。

## 2. 对象与锚点

- 每个目录/文件是一个对象；聊天以对象的锚点目录为工作目录。同一锚点共享一条
  **当前**会话；文件对象优先取最靠根的已有会话祖先目录。
- 开新对话不删旧会话：一个锚点目录（工作区）可以攒一整串对话，`C-x l` 列出并切回
  任意一条。
- 会话落盘在状态目录（`EIKONAL_STATE_DIR`），按工作区分层（§2.1）。
- 随回合带给模型的只有**当前页面正文**，且只在它跟盘上那份不一样时带；其它标签页
  不传。当前页面可以是缓冲区，也可以是 `.md` / `.eikon` 的 tree document：
  `CURRENT-PAGE-CONTEXT` 从编辑区 session 取文档，树文档走 mode codec
  （`SESSION-SERIALIZE`）。

### 2.1 一个工作区挂一串对话

工作区就是锚点目录。`C-x n` 在该目录下开新对话，旧会话不删、仍落盘。当前页面是
`.md` / `.eikon` tree document 时锚点按它自己的路径算（`FRAME-CHAT-ANCHOR`）。

**对话清单 `*Chats*`**（`M-x list-chats` / `C-x l`）是临时窗口：打开时收起聊天列、
清单铺满整页，焦点交给清单（方向键 / `PageUp` / `PageDown` / `Home` / `End` 移
光标，`RET` 选中），`q` / `Esc` 关闭时销毁缓冲区并还原打开前布局。一次只留一块
临时窗口。

- 一行一条对话，按最后活动从新到旧：标题、工作区、最后活动、条数各占固定
  显示列宽，列用独立的等宽网格字体（不跟正文的比例字体走），列与列对齐，超长用
  `…` 截断；状态 chip 只在当前/运行中/归档/废纸篓时出现。清单不套阅读面的
  60em 版心，除正文左右留白外整页铺满。
  行首不画折叠箭头/状态点：光标选择的行用 `choice-selected` 整行蓝底，面板正在
  显示的那条用「当前」chip 标出。
  `TAB` 展开/收起（展开铺最近 8 条消息摘要），`S-TAB` 全收/全展；
  `↑`/`↓` 只在对话之间走（`COM-CHATS-NEXT` / `COM-CHATS-PREVIOUS`）。
- 清单底部是一条共享的详情宿主（[detail-pane.md](detail-pane.md)）：显示选中会话的
  标题、工作区、归档/运行状态、消息条数、最后活动/创建时间与最近消息预览。方向键/
  翻页/鼠标移动、重命名、归档/删除、范围切换和运行状态变化都会刷新它；表头/空行给
  空态。`TAB` 的行内展开保留，底部只做概览；关闭清单时详情一起摘掉。
- `RET` 直接进入该对话（清单随即销毁）；`n` 新对话；`r` 改标题（留空恢复自动
  标题）；`a` 归档；`d` 软删除（进废纸篓，先问，`u` 恢复）；`s` 换范围（本工作区 →
  全部工作区 → 已归档/废纸篓）；`g` 刷新；`q`/`Esc` 关闭销毁。
- 标题栏是大标题「对话」+ 当前范围 chip + 条数 chip + 键位提示，不再画旧式列名；
  行底色是铺满可用宽、相邻行之间不留缝的整行 `surface-1` band
  （`:row-background-face`），光标选择的行换 `choice-selected` 蓝底，状态用
  `list-chip` / `list-chip-muted`（条数是弱化文字）。`TAB`/`S-TAB` 展开状态只记在缓冲区
  （`:CHATS-EXPANDED`，按会话 `:ID`），不进磁盘；重画/换范围后光标与展开状态保留
  （`CHATS-REPAINT-PANE`）。标题默认是第一条用户消息第一行（最多 48 字），空对话
  显示「（空对话）」。
- 归档/软删除只改会话里的 `:FOLDER`，不动磁盘文件；离开正常文件夹时释放后端，恢复
  后第一次发送按需重开。切换只换显示的会话，不重写正文；正在跑的回合在后台继续，
  切回一条正在跑的对话会重新接上状态行时钟与实时内容。多条对话可各跑一个回合；
  **只有同一条对话**一次只能跑一个回合。
- 迷你缓冲版清单 `M-x chat-switch-minibuffer` 仍在。
- 清单本身是临时窗口，不是标签；显示期间标签条收起，关闭后恢复原标签视图。面板跟着
  清单钉住的锚点走；用缓冲区本地变量 `:CHAT-ANCHOR` 记住盯哪个工作区
  （`BUFFER-ANCHOR`）。本工作区范围也固定列出其他工作区正在跑的会话（`⟳`）；RET 按
  `SWITCH-CHAT-SESSION` 切过去。
- **dired 临时页也以目录为工作区**：`open-dired-page` 把目录作为 `:ANCHOR` 传给
  `OPEN-TEMPORARY-DOCUMENT`，打开时面板会话切到该目录；`q`/`Esc` 关闭后恢复。
  普通文件/目录标签页由 `SHOW-BUFFER` 触发 `REFRESH-CHAT-PANEL`，按 `BUFFER-ANCHOR`
  切换。
- 「当前会话」跨进程留着：选过哪条记在工作区的 `workspace.sexp` 的 `:CURRENT`；
  缺失时退回最新那条。
- 流式刷新与按键共用一个 frame 线程：刷新间隔按上次重排耗时自适应（至少 2×耗时，
  上限 2s），焦点在编辑区时保底 1s 一刷；刚有人编辑/移动光标/滚轮/翻页/拖选时降到 250ms，且队列里
  还有按键等着时整帧让路（`CHAT-LIVE-REFRESH-YIELD-P`）。转录区的整段重画同理：
  刚编辑/移动光标/滚轮/翻页/拖选的让路窗口内不自动重排，停手后由补拍时钟补画。
  同一个让路窗口内，20fps 的鲸鱼动画和状态行的计时刷新也不再往 frame 线程排命令
  （`START-CHAT-CLOCK` 看 `CHAT-CARET-BUSY-P`）；实时分片回调此时也不再逐片排
  `COM-CHAT-REFRESH-LIVE`，由 50ms 那口钟发现长度变化后照常补画。

### 2.2 落盘布局

```
<状态目录>/
  chats/
    <工作区>/                    一个锚点目录一层
      <会话 id>.sexp             一条对话一个文件（版本 2）
      workspace.sexp             挂载记录：:ANCHOR + :CURRENT
```

`<工作区>` = 可读 slug + 路径哈希（锚点规范路径的 FNV-1a 32 位），例如
`eikonal-7c3a91e2`；同名不同路径也分得开。没有锚点的会话落在 `chats/scratch/`。
旧的扁平/单文件布局与旧 `.lisp` 会话不再读取；`workspace.sexp` 是挂载记录，扫描
`*.sexp` 时排除 `workspace` 这个会话 id。挂载记录不抄对话清单
（`chats/<工作区>/*.sexp` 自己就是清单）。

## 3. 对话区

- 主聊天面板只有 `CHAT-TRANSCRIPT-SURFACE-PANE`（只读 document surface），没有
  「关掉 surface 退回旧窗格」的开关；空对话（无消息或还没有会话）时显示竖排品牌
  组合（波形在上，下面是 logo + `resolved into view` + `COMMON LISP · CLIM ·
  HARNESS`）作为占位，不显示光标；默认浅色主题用浅色版，深色主题用深色版。
  运行时用 SVG 源按当前窗格的实际显示宽度栅格化（`eikonal.image`），避免缩放
  位图产生锯齿。有消息后正常显示 document。
- 显示模型只有一个：消息是 `message-node`，会话投影成 `simple-document`
  （`CHAT-SESSION-DOCUMENT`）；`show-chat-document` 打开的独立窗口读同一份 document。
  只读 session 把同一份文档画成只读视图，`:MESSAGE` 属性反查消息归属。
- **流式正文在独立小窗格里长**：模型正在生成的思考/回答仍记在会话实时槽
  （`CHAT-SESSION-LIVE-REASONING` / `CHAT-SESSION-LIVE-ANSWER`，不写进会话、不
  落盘），但不再进转录 document（`:LIVE NIL`）。聊天列底部有四行高的
  `CHAT-LIVE-PANE`，滚动显示最新几行**当前步骤内容**（思考时是思考正文，运行工具
  时是「工具名 · 参数预览」——bash 的命令、文件路径、lisp-eval 的 form 等，
  否则回答优先、其次思考）。思考进行中时转录末尾另有
  一条带实时计时的“思考”占位行，但正文不写进转录。进入工具调用时会先清掉该步的实时正文，免得
  框里停在上一步的思考上。**整个回合期间实时窗格固定占四行**：正文清空的步骤间隙里它是
  空窗格，不会收起再展开；只在回合开始（发消息）和结束时改变聊天列高度。这样思考期间
  转录 scroller 的高度不变，不会每步重录整段（100 条消息实测一次 resize 约 100–180ms /
  89–128MB）。用户正在打字/移光标/滚动时，这两个显示/收起切换也会等手停后再做（0.25s
  补拍，忙时继续让路）。实时槽按**分片引用**存投影，
  长度 O(1)，小窗格只取末尾一段，不每片拼整串；每 50ms 核对实时槽长度，变了只重画小窗格；限流
  沿用 60ms 基础间隔、250ms 让路与编辑区 1s 保底。思考/回答连续 90 秒没有新的可见分片时，
  小窗格让出一行显示「模型已 N 秒无新输出」（到分钟写成「N 分 SS 秒」；只提示，不中断请求，
  工具等待/等用户回答时不显示）。回合结束后等用户空闲再收起、正式消息（带
  时间行）进转录区，正文不重复；跑着时同一工具的调用与结果并成一条。
- **回合收尾整段重放**：正式消息进会话后收尾排一次 `COM-CHAT-REFRESH-ALL`，先丢掉
  `FRAME-CHAT-TRANSCRIPT-DOCUMENT` 缓存再按最终 Markdown 重建。用户入口
  `M-x Refresh the chat panel (full)`。
- **面板宽度**：`C-x e` 开/关编辑区或缩放窗口时，`SYNC-PANE-WIDTHS` 把转录窗格（连同
  scroller）的宽高要求对齐到当前 chat 列。打开文件/编辑区时编辑区先显出来
  （`OPEN-PATH`），底部 info 条按 tree document 的路径/模式刷新。
- **跟底**：`CHAT-TRANSCRIPT-SURFACE-FOLLOW-P`。发消息、追加新内容、状态行那个 `↓`
  会重新置上；滚轮往上翻、光标往上移离开底部才停。往下移不自动恢复，要跟底按
  `C-c C-f` 或滚到底。滚动量在 session 的 view-state 里。
- **底边只画整行**：转录区和输入框都打开 `WHOLE-LINES-P`（绘制侧
  `PAINT-TYPESET-LAYOUT` 的 `WHOLE-LINES`），跨过下边距的行不画，整段内容再裁在
  页区里；编辑区不开。
- 代码卡/表格是 document 的 block 节点，不再摊平后按属性反推，也不再给表格补白
  节点。聊天只读，折叠/选择用 `(消息下标 . 偏移)`。
- 显示层复用富文本/折叠排版：正式回答铺开；思考/工具调用/工具结果折成「图标 +
  标题 · 摘要」一行（正在运行的过程行末尾再挂一个实时计时）；Markdown 标题/加粗/
  斜体/行内代码/链接/列表/引用/分隔线/代码
  卡/表格；用户消息右侧淡蓝气泡 + `HH:MM`；报错红、折叠灰。
- 缓冲区 `*chat-transcript*`（`C-c C-f` 的手动快照）只是纯文本镜像；光标/选区/
  折叠在 surface 的 session/view-state 里。

### 3.1 光标 / 选区 / 折叠

- `↑`/`↓` 逐行、`←`/`→` 逐字；`Shift+方向键` 扩展选区，鼠标左键落光标、拖动选字。
- 清单里 `↑`/`↓` 是 `:heading` 单位（跳过展开子行），目标行由
  `DOCUMENT-POSITION-LINE-COLUMN` 算，不拿 buffer 源行号索引显示行。
- `C-c C-w` 复制选区（无选区复制整条消息），`C-x h` 全选，`Tab` 翻光标下折叠，
  `Escape` 先取消选区、没有选区时回输入框；`C-s`/`C-r` 字面量增量搜索（输入框有字
  搜输入框，空着搜对话历史，document 模式下选中命中消息并高亮子串）；`C-x t` 全部
  展开/收起；`C-c C-u/n/e` 翻页；`C-c C-c` 请求打断回合。
- 折叠用核心 `eikonal.fold`：`FOLD-STATE` 按消息对象记开合（SBCL 默认弱键，其它实现
  退化强表），`FOLD-GROUP-ADJACENT` 把相邻可折项并组；聊天层只提供「哪些折、摘要
  写什么」的策略，界面适配在 `chat/chat-fold-state.lisp`，画框/命中/快捷键在
  `chat.lisp`。
- 默认折叠：思考、工具调用、工具结果；助手正文、用户消息、模型提问、报错/打断/
  系统消息不折。回合跑着时每条过程消息各成自己的折叠行，收尾才并成一条总账；
  实时思考在单独思考框里。思考进行中时，转录末尾临时挂一条带实时计时的“思考”
  占位行（正文仍在思考框里滚动），回答正文一开始流或思考落成正式消息就撤掉；
  bash、read_image、写文件、lisp-eval 等工具运行中也在各自折叠行末尾挂实时计时。计时都是行内
  动画对象（秒到一位小数，到分钟/小时后换单位），只重画那一小块，不重建转录
  文档；某一步完成（思考落盘、回答开始流或工具返回）后该行的计时就撤掉，回合收尾后
  不留任何行级计时。工具调用开始前先强制刷一次转录，运行中的行不必等下一次合并拍才出现。
  注意 `lisp-eval` 的 `thread=frame` 在 UI 线程求值（工具自身最多 10 秒），期间整个
  窗口的计时动画也会停；默认的 `thread=worker` 不受影响。

### 3.2 模型提问的选择框

模型通过 `ask_user_question` 提问时会话里有一条 `:QUESTION` 消息写题干与细节（不列
选项；选项由选择框画，描述紧跟当前高亮项），高亮项下面跟 `description`。**选一下
就是用户说了一句**：答完 `QUESTION-ANSWER-TEXT` 把选中项写成一条用户消息（多选
「、」连，自定义接后面，多问按 `1)` `2)` 分行）。

- 有选项的提问由 `questions-ask.lisp` 的选择框覆层呈现（`%open-question-overlay` →
  `%question-overlay-draw-card`）：卡片画在聊天转录 surface 视口底部，是
  `document-surface-overlay-painter` 的一部分，与正文同一次绘制，不是独立 pane；
  也不往 `CHAT-SESSION-DOCUMENT` 拼节点，行/cursor/picker/勾选只活在
  `question-overlay-state` 与 `eikonal.focus` 的 list cursor/picker 里。
- 按键不靠 port focus：`document-surface-pane`（含输入框）的 `key-press-event` 先转发
  给 `%question-overlay-key`：`↑`/`↓` 移动、空格多选打勾、回车确认、`Esc` 取消；`1..n`
  在单选直接作答、多选挪到该项并切换勾选。没有选项的提问和单选里的「自己写…」走迷你
  缓冲 `ASK-PANE`（`%open-question-pane` / `%open-custom-question-pane`），不画这张卡。
  `READ-QUESTION-CHOICE` 只剩离屏探针 `dev/probes/check-question-choice.lisp` 在用；
  `QUESTION-INTERRUPT-GESTURE-P` 也没有生产调用点，界面生产路径不要调。
- 鼠标：指针在卡片上显示手指，滑过行时**不改变高亮**（`%question-overlay-hover` 只给
  可点反馈）；左键点击选项行才移动高亮（多选的选项行顺带切换勾选，
  `%question-overlay-click`），不直接作答。卡片页脚有「提交」「取消」两颗按钮
  （`%question-overlay-footer-buttons`），点「提交」等同回车（多选按勾选、单选按当前
  高亮项作答），点「取消」等同 `Esc`；列表里不再放确认、取消行。
- **工具调用审批走同一块面板**：harness 的 approval 服务在工具被判 `:ask` 时派发
  `approval/request`；eikonal 把请求折成同一份问答（「允许执行 X 吗？」+「允许一次 /
  本会话内允许 / 拒绝」）。`本会话内允许` 对 live 写工具覆盖整族，对其他工具按
  `(agent, 工具名)` 记在当前对话上（例如 `web_fetch` / `web_search`）；下一次同名
  工具不再问，换工具或换对话仍会问。默认 `trusted` 下 `lisp-eval` / `lisp-load` /
  `lisp-source` 的 live 写
  整族由 `*AUTO-ALLOW-LIVE-EVAL-P*` 自动放行并自动授予本会话 grant，不弹面板
  （[HARNESS-LIVE-GRANT](../code/chat/harness/harness-live-grant.lisp)）；编辑器
  工具族（`editor` / `editor-act` / `editor-present` / `editor-*`，含 `call-command`
  与 `revert-buffer`）也免逐次审批。合并后的工具按**原工具名**审批
  （`%MERGED-LIVE-TOOL-POLICY`）；其它按 harness safety/approval 判 `:ask` 的工具
  （如 `web_fetch` / `web_search`）仍走这块面板。顶栏不再画 `live` 标签，授权状态由
  后端 `:live-write` 报告，`M-x live-write-revoke` 撤销所有会话级审批授权（live 写
  族与按工具授权）。等待/超时/中止与模型提问
  一致；无人可问时交回 `:unavailable`（fail closed），取消交 `:cancelled`；等待上限
  `EIKONAL_ANSWER_TIMEOUT`（秒；`0` = 立刻拒绝，缺省 3600）。

### 3.3 surface 上的光标粒度

对话走摊平投影（每条消息的显示行是顶层节点，带 `:MESSAGE`）：`←`/`→` 逐字符、
`↑`/`↓` 逐行、`C-a`/`C-e` 行首行尾、`C-左`/`C-右` 逐词、`C-上`/`C-下` 逐段（段 =
空行隔开，即一条消息）；`Shift+方向键` 扩展选区（没有锚点时先在光标处补锚点）、
`C-x h` 全选；`C-空格` 在全局表绑成 `toggle-input-method`（输入法切换），不设 mark；
`C-c C-w` 复制光标所在
消息；`Tab` 折叠/展开；`C-c C-f` 跟到底。移动走 `DOCUMENT-SURFACE-MOVE` 的单位，
帮助/document 窗口也可用；块内 C-a/C-e 用 `LAYOUT-LINE-EDGE-PATH-AT`。软换行断点
上 `←`/`→` 各停一站（同一 offset 先上一行行尾、再下一行行首），`↑`/`↓` 按目标行
定侧。

### 3.4 主题化外观

气泡/代码卡/表格框/过程行图标/时间由主题数据驱动
（`EIKONAL.CHAT:*CHAT-PRESENTATION*`；不设为纯文本）。内置 `eikonal-chat-dsh` 只设
这一个变量，启动时自动叠在配色主题上；`(load-theme 'eikonal-chat-dsh)` /
`disable-theme` 可手动开关，`EIKONAL_CHAT_PRESENTATION=plain` 保持纯文本。用户消息
按主题最大宽度右对齐，由 `typeset-document` 的 `:paragraph-style` 排版；气泡下沿
留白（时间画在那里）记成 `:after`。引用/水平线是 document block（连续 `>` 合并成
`:QUOTE`、`---` 是 `:RULE`）；代码卡/表格由聊天自己的绘制钩子画，表头行由通用
`:TABLE-ROW` 块框铺底色、文字在 style context 加粗。过程串收成总账（`已完成 · N 次
工具调用 · …`）后紧跟正文第一行带 `:AFTER-SUMMARY`，只用过程间距；展开时总账行
留着当抬头，成员行缩进。代码卡右上角有“复制”按钮（推进 kill ring）。完整形状与
加载见 [theme.md](theme.md) §4。

## 4. 输入框与状态行

- **没有 DeepSeek 凭据时（`CHAT-DEEPSEEK-CONFIGURED-P` 为 NIL）不显示输入框**：
  输入窗格停用，输入卡片原位换成三行「尚未配置 DeepSeek API key」的配置提示
  （设置 `DEEPSEEK_API_KEY` 后重启；也可写在 `~/.eikonal.d/config.lisp` 或环境/
  `.env` 里）。此时焦点不落到停用的输入框，`CHAT-INPUT-START-TYPING` 也被拒绝，
  状态行不再显示「Enter 发送」提示。检测优先级与 harness 一致：进程环境、
  `~/.dsh/.credentials.json`、项目 `.env`、`~/.dsh/.env`。
- 输入框是一块真文本窗格（不是迷你缓冲）：点它或 `C-M-R` 进入，光标/退格/移动/
  多行使编辑器命令，`Return` 发送；上下方向键移动多行光标，输入历史用 `C-上`/
  `C-下`。
- 输入框也是 document surface，可直接做数学输入：`C-m` 行内公式、`C-S-m` display
  公式、`C-c C-m` 插入公式；进入 math 上下文后 `Tab`/`Shift-Tab` 跳空槽、`M-f`
  分数、`C-c C-/` 分数、`C-c C-]` 退出，与编辑区同一套公式键；再按 `C-m` 退出。
  消息仍是纯文本，公式 content 投影为空串，LaTeX 在 display 投影里；发送与占位判断
  走 `DOCUMENT-RENDERED-TEXT`（`CHAT-INPUT-TEXT`）。输入框只开放
  `:inline.object` 这一档能力。
- 退格：`Backspace` 删前字符，`C-Backspace`/`M-Backspace` 删前词，
  `Shift-C-Backspace`/`Shift-M-Backspace` 删光标所在整条源码行（含行尾换行，进
  kill ring）；输入框与编辑区共用。
- 高度三档（`CHAT-COMPOSER-EXPANDED-P`）：展开三行 + 18px（每行按
  `UI-BOTTOM-BAR-HEIGHT`，保证三个完整行盒都装下）；收起有任务时一行 + 18px 的
  任务条；收起什么都没时高度 0，整块消失。发出消息后自动收起；回合结束自动展回
  三行（`COM-CHAT-COMPOSER-RESTORE`），光标原在对话区时交回输入框；人已把字交给
  编辑区时不抢焦点。
  点输入框/展开卡片留白/`C-M-R` 也展开；点任务条本身不展开。有未发送草稿时收起留一行。`Escape` 开/收编辑区；
  回合在跑、输入收着时对话区和编辑区的 `Escape` 都是开/收编辑区；其它时候编辑区里
  `Escape` 开/收聊天面板（打开时先按当前页面锚点重选会话，放回时光标进聊天，收起
  焦点回编辑区，都不展开输入卡片）；line view 里 `Escape` 回到编辑 surface（任何
  一级都不退出 eikonal）。`M-方向键` 在输入框/对话区/编辑区搬焦点，只导航不展开
  卡片；四个量、七个意图见 [interaction-state.md](interaction-state.md) §2.1。
  `PageUp`/`PageDown` 和滚轮一样停跟底且带光标。
- 顶部是 **AI 状态栏**（身份/模式/动作空间/live 写授权/子代理/后台任务）；底部 info
  行写目录 + 当前对话标题 + 模型名（放不下先截标题，再把目录从前面丢）。
- 对话区底部状态行：计时/token 用量/回到底部；上下文占用 20% 时单独画黄、80% 时画
  红，其余统计正文色；颜色只由显示阈值决定，不跟压缩阈值绑定（自开发/修复档阈值
  0.2，其他沿用上游 0.8）；跑着时鲸鱼动画（复用 `eikonal.image` 的 APNG，28×28 /
  60 帧 / 50ms，按状态行墨色染色；缺 image 系统或资源时退回
  `chat-whale-frames.lisp`）。
- 上下文可手动压缩：`M-x chat-compact` 立即压缩当前会话一次，后台线程跑，结果记成
  系统消息；压缩期间挡住新回合与重复压缩。

### 4.1 目标 / 计划 / 待办

三样协作状态不占输入框上方空间：顶栏用 minor-mode 短标签显示「计划」「目标」
「目标·暂停」「待办 1/3」；输入框收起时占任务条那一行。输入框只发模型消息，没有
`/goal` 这类斜杠命令。

| 命令 | 键 | 作用 |
| :--- | :--- | :--- |
| `M-x goal` | `C-c a g` | 新建或编辑目标（焦点留在聊天输入框；回车提交、Esc 取消） |
| `M-x goal-status` | `C-c a s` | 显示当前目标 |
| `M-x goal-pause` | `C-c a p` | 暂停目标并停掉自动续跑 |
| `M-x goal-resume` | `C-c a r` | 恢复目标并重新挂上自动续跑 |
| `M-x goal-clear` | `C-c a c` | 清除目标（留墓碑，不丢历史） |
| `M-x plan-mode` | `C-c a m` | 进入/退出计划模式 |
| `M-x todos` | `C-c a t` | 显示当前待办表 |

数据来自 `CHAT-BACKEND-STATUS` 的 `:GOAL` / `:PLAN` / `:TODOS` 字段（标准档从 harness
的 goal 服务、plan-mode 控制器和 todos 投影读）。目标/计划挂在模型会话日志上，会话
还没开时顶栏无这些标签；命令结果记成系统消息；回合跑着时命令拒绝。

### 4.2 任务条

发出消息后输入卡片收成一行（`CHAT-COMPOSER-COLLAPSE`），内容由会话状态决定：

- 有目标/计划/待办：任务条（`CHAT-TASK-BAR.LISP`），照 dsh web 的 composer dock 合成
  一行（`GoalBar` + `TodoPanel`），阶段标签为进行中的目标 / 待继续的目标（disarmed）/
  已暂停的目标 / 受阻的目标，完成的目标不显示；目标正文单行省略
  （`CHAT-TASK-BAR-FIT-TEXT`），右侧动作图标：暂停（进行中且 armed）或恢复、编辑、
  清除；只有待办/计划时没有动作（走 `C-c a` / M-x）。
- 没有任务：卡片高度 0，焦点交给对话区末尾；回合结束 `COM-CHAT-COMPOSER-RESTORE`
  展回三行，焦点原在对话区就交回输入框。
- 有草稿时任务条不占位、卡片留一行（`CHAT-COMPOSER-INPUT-EMPTY-P`）。
- 任务条是只读显示：点条上非动作位置**不展开输入框**（用户 2026-12-25）；
  `C-M-R` 仍展开并聚焦输入框（`CHAT-INPUT-START-TYPING`）。动作图标走
  `CHAT-GOAL-ACTION` / `CHAT-GOAL-EDIT`，结果记系统消息。
- 任务条占位时输入窗格高度 0（`CHAT-COMPOSER-INPUT-LINES`），焦点交给对话区
  （`CHAT-TRANSCRIPT-BUFFER-FOCUS`）。高度：展开 `*CHAT-INPUT-HEIGHT*`（三行，每行
  按 `UI-BOTTOM-BAR-HEIGHT`，+18）；
  收起有任务条或草稿 `+CHAT-COMPOSER-COLLAPSED-HEIGHT+`（一行 + 18）；都没有 0
  （`CHAT-COMPOSER-COLLAPSED-ROWS`）。改高度只重排聊天这一列
  （`CHAT-COMPOSER-RELAYOUT`）。
- 回恢复走排队命令 `COM-CHAT-COMPOSER-RESTORE`（回合线程只排队，frame 线程执行）：
  展回三行，焦点原来在对话区才交回输入框。数据与顶栏共用
  `CHAT-BACKEND-STATUS-CACHED`（一秒最多一次），布局只读缓存（`:PEEK T`），内容变
  了才重画（`REFRESH-CHAT-TASK-BAR`）。

### 4.3 引用编辑区光标位置

编辑面板里按 `C-.`（`M-x chat-reference-point`；`C-,` 同义）把当前光标（有选区用
选区）引用到聊天输入框：追加一行 `@路径 (buffer/document) 行:列 [index, offset]`，
下一行用 `>` 贴当前位置原文（tree 页面/公式对象贴所在节点或块的可读文本）。已有
草稿时空一行隔开，光标停在引用之后，不发送。`[index, offset]` 是
`editor-act {op:"edit"}` 认的 document 位置；文本缓冲另有 `行:列`；路径来自
`EDITOR-PAGE-DESCRIPTION`（`.md`/`.eikon` 也可引用）；选区引用写
`selection [start]-[end]` 并贴原文（最多 600 字符）。

## 5. 后端

| 后端 | 说明 |
| :--- | :--- |
| 假后端（echo） | 不发请求；harness 没加载时的回落，用于界面开发与审计 |
| `eikonal.chat.harness` | 默认；同进程调 harness `boot/turn`；加载时自己登记 |

- `EIKONAL_CHAT=1`（默认）加载 harness；`EIKONAL_CHAT=0` 不加载。
  `EIKONAL_CHAT_PROFILE=minimal` 是单工具问答树、不自动续；`standard`（默认）含文件/
  shell/搜索/技能/plan/goal/goal-round-driver，回合结束可自动续。
- **动作空间**：默认 `editor-act` 下所有 `lisp-*` / `eval` / 审计工具不可见（按名
  调用得 `UNKNOWN_TOOL`）。`run.sh` 默认 `runtime-dev`，`--lite` 切
  `runtime-dev-lite`（各档平台工具数量与清单见
  [generated/tool-surface.md](generated/tool-surface.md)，由 `make tool-surface`
  生成）；`--no-dev` 回 `editor-act`；直接跑后端不设
  `EIKONAL_CHAT_MODE` 时仍是 `editor-act`。诊断用 `runtime-read`（只读），执行
  `lisp-eval`/`lisp-load` 用 `runtime-dev`。顶栏在自开发档（`runtime-dev` /
  `runtime-dev-lite`）显示「自开发模式」，非自开发档显示「标准模式 / 极简模式」+
  动作空间短标签 `read` / `act` / `rread`（旧 `rdev`/`rdev-l` 与 `live` 不再显示）。
  模式段可鼠标点击切换「标准模式 / 自开发模式 / 自开发模式（精简）」；弹出的
  模式选择卡的当前项随鼠标悬停移动，点条目即确认。
  `CHAT-BACKEND-SET-ACTION-SPACE` 改后端默认档、已装树的监听与现有 agent 的
  工具限制/模式 prompt，下一回合生效；顶栏缓存立即清掉并重画。
- `EIKONAL_CHAT_MODE` 档位：`editor-read`（2 个工具：合并的 `editor` op 面 +
  `editor-present`）、`editor-act`（3 个，加 `editor-act`）、`runtime-read`（13 个；
  `lisp-inspect` 覆盖 22 个镜像查询，无 `editor-act` / `lisp-load`）、`standard`
  （7 个：`editor` + `editor-present` + `editor-act` + `lisp-inspect` + `lisp-eval` /
  `lisp-load` / `lisp-source`，prompt 偏日常任务）、`runtime-dev`（24 个，含完整
  `lisp-inspect` op 面、委派管理与 workflow-plan）、`runtime-dev-lite`（7 个，同
  standard；`lisp-eval` / `lisp-load` 整族（含 compile、compile-file、load-file、
  load-system）与 `lisp-source` 写 op 免审批，自动授予会话 grant；部署闸仍要
  `EIKONAL_AGENT_RUNTIME_WRITE`）、`repair`（11 个，加 run-test /
  run-probe / repair-verify / bug；不挂 lisp-build / run-audit / eval）、`document`
  （3 个，并把 `bash`/`write`/`edit`/`apply_patch`/`pty` 从 harness 工具面藏掉，
  `read`/`grep`/`glob` 仍留，prompt 换成文档事务、revision、undo、save 的完成定义）。
  `repair` 的三道预算：`EIKONAL_REPAIR_MAX_STEPS`（默认 40 一段，复杂任务自动续段约
  120 步）、`EIKONAL_REPAIR_MAX_WALL_MS`（默认 300000 = 5 分钟）、
  `EIKONAL_REPAIR_MAX_TOKENS`（默认 0 = 关闭；token cap 记累计 prompt+completion
  含 cache read）；到顶以 `:budget` 收尾，续跑由 harness `RUN-TURN` 管理，eikonal 读
  `EIKONAL_BUDGET_CONTINUE`（默认最多 2 次，0 = 关）。预算耗尽与模型请求失败在
  harness 侧是可恢复 signal；eikonal 用 `compute-restarts` 把真实 restart（重试模型
  请求、继续本回合）经既有提问面板交给用户选择，决定写入 harness session 的
  `:turn/recovery` 事件。自动续跑额度内仍先走续段，额度用完（或 `=0` 关闭）才问；
  没有聊天界面时按 harness 默认的 fail-fast 收尾。
- **身份（persona）**：默认注册 `eikonal-engineer` / `lisp-master` /
  `eikon-document-expert` / `general`（状态栏标签 assistant）；`M-x chat-persona` 还可选 `auto`，显式选择
  落盘并优先于 `auto`，`auto` 当前统一用 `eikonal-engineer`。身份是**已注册项的闭集**，
  只换 `deployment:persona-prefix` 一段（agent 作用域遮蔽，不改工具面/动作空间）；
  用户输入不直接改写 persona（防提示注入）。eikonal-engineer 是默认的 Eikonal
  本体工程身份（三仓 `eikonal` / `eikonal.clim` / `eikonal.harness`；核心 / GUI /
  版式 / 自开发；按模式取证据，开发模式下 UI 改动用真实或离屏 frame 验证并补探针，
  探针是证据不是门禁）；lisp-master 是 Common Lisp 专精身份（reader/package、
  宏展开与编译期、CLOS dispatch、条件/restart、活镜像与冷镜像边界），同样守
  document 事务、包边界与自修改边界，行动优先；eikon-document-expert 以当前 `.eikon`
  文档为对象（v1 白名单页面、导言/definitions/pagedata/annotations、节点与生成块、
  页面方言、引用与导出）；general 是编辑器内的通用助手。共同要求简洁输出：先给结果/改动，
  再给必要步骤与验证；不贴源码/整页 form/diff/长命令输出，除非用户要求。状态栏显示
  短标签（点顶栏身份标签弹出选择卡，当前项随鼠标悬停移动，点条目即确认，与
  `M-x chat-persona` 同一条落盘路径）。
  writing / math / mathematician / theoretical-physicist / gtempo-expert /
  research-plot / research 这些个人身份不再随核心分发，留给
  `~/.eikonal.d/config.lisp` 用
  `(eikonal.chat:register-chat-persona ...)` 注册；注册后同样进入选择卡、命令补全
  和状态栏标签反查。本机可以把它们放在 `~/.eikonal.d/personas.lisp`，再由
  `config.lisp` 加载。核心重载 `persona.lisp` 时会重放已登记的运行时个人身份，
  所以活镜像重载内置身份定义不会把个人卡丢掉；修改 `personas.lisp` 内容后仍要重新
  加载它（或重启）。
- 凭据优先级：进程环境 > `~/.dsh/.credentials.json` > `<cwd>/.env` >
  `~/.dsh/.env`；`~/.eikonal.d/config.lisp` 可 `(setf (uiop:getenv
  "DEEPSEEK_API_KEY") "…")`。
- **模式 prompt**：`harness-mode-prompt.lisp` 在每个 agent 作用域注册 `harness:identity`
  （遮蔽 native system prompt 的全局 `DeepSeek Harness` 身份）、`eikonal:routing`、
  `eikonal:evidence`、`eikonal:self-hosting` 四段；`:repair` 另加「只修一个已报告
  bug、两次不中停手」前置句。persona 只留身份与输出形状。routing 按动作空间选取，
  页面内容路由共用 `editor {op:"document"}` + `editor-act call-command
  page-set-node`。探针：`dev/probes/check-mode-prompt.lisp`、`check-mode-switch.lisp`、
  `check-status-mode.lisp`。
- **每回合运行时快照** `eikonal:runtime-snapshot`：image mode/hot/drift/loads、当前
  动作空间与允许工具名、最近 `run-probe` PASS/FAIL 与 `@@@`、最近 `run-test` 计数、
  frame/window/focus/overflow；按 (agent, turn) 缓存，取不到省略，上限 1200 字符。
  **文档上下文** `eikonal:document-context` 只在当前页是 `.md`/`.eikon`/tree
  document 时给 `[source|document]`、revision、未保存、选区、光标所在块，上限 600
  字符。**一键验收** `repair-verify` 跑 HEAD 探针、父提交探针（detached worktree，
  冷建上限 10 分钟）、`eikonal.test` image 回归与可选 regressions，只回
  `VERIFY: PASS|FAIL` + `@@@` 行；父提交必须红、HEAD 必须绿，`parent_rev=none` 跳过
  父检查，`skip_tests=true` 跳过回归；父 worktree 按 commit 缓存，
  `run-probe {prune:true}` 清理，TTL/容量用 `EIKONAL_PROBE_WORKTREE_TTL_SECONDS` /
  `EIKONAL_PROBE_WORKTREE_MAX`。
- **场景与证据**：`editor {op:"scene"}` 给 image mode/id/hot/drift/loads、window/
  focus/pane rects、composer ring/region；`editor {op:"finish"}` 过证据字段（L1/L2/
  L3；ui/startup/repaint 要 L3 + restart + 截图），通过后写
  `<git-common-dir>/eikonal-evidence/<turn-id>.json`（0600，含 claim + scene 摘要 +
  截图 path/sha256/mtime；截图须在本回合内、hash 与文件一致、image id 与 scene
  一致，`editor-act {op:"snapshot"}` 落 `.scene.sexp`）。`dev/finish-check.sh
  --evidence` 从证据生成 commit trailer，`--audit <rev>` 核对。`editor {op:"verify"}`
  生成 fresh-context verifier prompt，`editor-act {op:"verify-run"}` spawn verifier
  子代理返回 VERDICT。
- **source index / eval session / image**：`lisp-inspect {op:"source-outline"}` /
  `{op:"source-form"}` 只读；`lisp-source {op:"replace-form"}` 按 name/index 整块
  替换，必须带 outline 的 revision，一个事务一个 undo；`save`/`load` 中 `load` 只装回
  该 form（整文件重跑走 `write-file`），结构改动返回 `:restart-required`；
  **Lisp 编辑/求值先过括号策略**：buffer/source 事务由 `paredit-mode` 在提交前扫描，
  `lisp-eval`、`eval-batch`、`lisp-load {op:"compile"}` 和 `lisp-source` 的新 form 文本
  在 reader/求值前也走同一个 `lisp-delimiter-scan`，不平衡直接 `PAREDIT_UNBALANCED`
  （带行列、未闭合数量和修复提示），不会半求值/半写盘；AI 写 Lisp 时优先小范围的
  `replace-form`/`patch-form`，大定义先写平衡骨架再 patch，出错只修报错位置。不自动补
  括号——平衡不等于语义正确；
  `editor {op:"read-file"}` 在文件已打开时读 buffer（带 `:disk-stale`），只允许仓库或
  会话工作区内路径、单次 8 MiB；快照输出路径只允许临时目录（默认
  `/tmp/eikonal/screenshots/`）或工作区。`lisp-eval` 有 `thread`（`worker` / `frame`
  探针，frame 墙钟硬上限 10s）与 `timeout`（默认 15s）；eval/batch 按对话隔离 eval
  session（`chat:<id>` / `agent:<id>` / `default`），`(in-package ...)` 保留到同一
  对话下次调用；`lisp-session` / `lisp-transcript` / `lisp-session-reset`；reset 不是
  image 回滚。session 持久化到 `agent-eval-sessions/`（0600，原子 rename；坏文件
  改 `.corrupt`）；`lisp-session-replay` 按每条 entry 的 package 重放（默认最近 20
  条、可 dry-run），不自动重放定义。`lisp-inspect {op:"stale"}` 按内容哈希列已装载
  但字节变/消失的文件；`image-status` 区分 `:core-stale-p` / `:image-drift` /
  `:files-stale`。`lisp-checkpoint` 返回代数、最近 64 次装载与从冷 image 重建的有序
  配方；`eval :replay-session` 让 child 先重放本对话成功条目。`IMAGE-IDENTITY` 带
  `:boot-mode` / `:image-id` / `:root` / `:profile` / `:load-generation` /
  `:mutation-generation` / `:drift` / `:suspect`；`revert-last-turn` 只回滚源码/缓冲
  区并说明镜像是否要 reload/restart；`:reload t` 先按顶层白名单预检，结构改动整体
  拒绝。
- **安全与测试**：动作空间 fail-closed：`tools/pre-execute` 按真实工具名查 per-agent
  允许集，创建后 visible⊆allowed 断言；默认 `EIKONAL_AGENT_TRUST=trusted`，`guarded`
  把 `lisp-eval` 路由到 child（结果 `:guarded t`），`lisp-eval {op:"batch"}` 拒绝，
  live 写每次审批、会话 grant 不生效。默认档缓冲区写工具是
  `editor-act {op:"edit"}` 与 `editor-act {op:"call-command"}`（编辑器工具族免逐次
  审批；call-command 按命令元数据 `:agent-callable` 放行，未声明即拒绝）；`lisp-eval` /
  `lisp-load`（含 compile、compile-file、compile-load）/ `lisp-source` 写 op 免审批
  （自动授予会话 grant）；`run-test` / `run-audit` / `run-probe` / `lisp-build` /
  `repair-verify` / `bug` 也免逐次审批（run-test 的 image 模式仍受
  `EIKONAL_AGENT_RUNTIME_WRITE` 约束，run-audit/lisp-build 只在 child 跑；guarded
  仍逐次问）。`run-test {mode:"image"}` 先
  通过记录过的 `load-system` 装 `eikonal.test` 再跑 `run-all`，返回计数/失败名/有界
  输出。`make agent-eval` 跑手动 tool-level suite（36 项），不进 `make test`；
  `make headless-image-tools` 另跑无桥探针（10 项检查）。**模式是部署级**：一个工作
  目录一棵树，改环境变量对已装好的树不生效——要关掉 agent、等树回收或显式拆树后
  重新装树。模式不是沙箱：harness 自带 `bash` / `read` / `write` 仍在，写边界仍是
  沙箱与审批。
- 会话按 harness session id 续聊；空闲树可回收；关会话时拆 agent；回合在后台线程
  跑，0.3 秒轮询落盘行；看门狗检测停滞。

## 6. 按键

| 按键 | 作用 |
| :--- | :--- |
| `C-x e` | 开关编辑区（收着时字进输入框） |
| `C-x ←` / `C-x →` | 焦点在聊天时切上一条/下一条对话；在编辑区时切上一个/下一个标签页 |
| `C-M-R` | 聚焦输入框 |
| `↑` / `↓` | 输入框里逐行移动光标 |
| `C-上` / `C-下` | 翻输入历史（仅输入框） |
| `C-Backspace` / `M-Backspace` | 删前一个词 |
| `Shift-C-Backspace` / `Shift-M-Backspace` | 删当前整行 |
| `C-c C-p` | 聚焦对话区 |
| `C-c C-w` | 复制选区/整条消息 |
| `C-x h` | 全选对话 |
| `Tab` | 翻当前折叠 |
| `C-x t` | 全部展开/收起 |
| `C-x l` | 整页窗口列出本工作区全部对话（以及其他工作区正在跑的）；`RET` 切换，`q`/`Esc` 关闭销毁 |
| `C-c C-u` / `C-c C-n` / `C-c C-e` | 上翻 / 下翻 / 回到底部 |
| `C-c C-c` | 打断回合 |
| `C-.` | 把编辑区光标（或选区）引用到输入框 |
| `M-x chat-copy-markdown` | 把会话按 Markdown 复制到 kill ring（未绑键；`C-c C-m` 现绑 `lisp-compile-defun`） |
| `C-s` / `C-r` | 增量搜索 |
| `Escape` | 取消选区 / 回输入框 |

## 7. 已知边界与相关

- 长会话**首帧**仍是线性的（800 条 / 96 万字约 0.8–0.9 秒，1600 条约 1.5 秒）；
  收尾追加已增量：同一视图第二次重画约 10–55ms，追加一条约 25–70ms；滚动仍是整块
  重画。基准 `dev/tools/bench-chat-layout.lisp`。
- 折叠/选择已统一到节点坐标 `(消息下标 . 偏移)`；关会话时真拆 agent、空闲回收有
  手动入口；输入框整段替换走 document 写路径。
- IME 的**真实候选窗**仍只做手工验证（原 `check-ime-composition` 已退役）：`fcitx5 -d`
  后 `./run.sh`，`C-M-R` 聚焦输入框，切拼音输入 `nihao` 检查候选窗贴光标、组合串
  下划线、空格上屏「你好」、`Esc` 取消不留字符；编辑区再验一次，`C-M-y` 可粘系统
  剪贴板纯文本。锚点矩形由 `dev/probes/check-ime-anchor.lisp` 自动检查：组合串变长
  时锚点不变宽，且 frame/port 用同一个矩形。
- 相关：[architecture.md](architecture.md)、README.md、`dev/checks/`（聊天 UI 不在
  核心数据完整性检查内）。
