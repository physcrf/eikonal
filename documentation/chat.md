# 聊天

> 状态：current；最后核对：2026-12-16（会话文件后缀改 `.sexp`，旧 `.lisp` 不再读；旧版 `chats.lisp` 与扁平布局的读取路径已删，只认工作区分层布局；C-x l 固定列出其他工作区正在跑的会话；上下文占用 ≥20% 标黄、≥80% 标红；九个写作/研究身份带分条行为约定与
> 输出形状（lisp-master 走模式 prompt）；身份 persona 可按会话选、按页面推，顶栏标签可点选；Esc 开/收聊天列闭环；`run.sh` 默认
> `runtime-dev`（2026-12-05 起默认；`--lite` 回 `runtime-dev-lite`）的动作空间口径；自开发档顶栏显示「自开发模式」，不再画 `rdev` / `live`（2026-12-13）；2026-12-16 新增含 Lisp 工具的 `standard` 日常工作档，顶栏模式标签可点击切换；对话按工作区落盘、`C-x l`；UD1 聊天块节点对齐；
> GUI 显示审查：surface 宽度跟随 chat 列、引用/水平线/表头块化）。

> 2026-10-25。聊天模型、窗格、后端与按键。迁移设计稿归档在
> 聊天视图迁移设计（归档）；状态见
> README.md。

## 0. 一句话

**每个目录/文件对象挂一条 AI 会话；对话区是唯一的聊天面板，按 document 视图显示，
排版沿用富文本/折叠外观。** 模型与后端协议在 `eikonal.chat`，界面在
`code/gui/clim-esa/chat/`。

## 1. 分层

| 系统/目录 | 职责 |
| :--- | :--- |
| `eikonal.chat`（`code/chat/`） | 会话、消息、锚点、后端协议、Markdown、折叠策略、落盘、看门狗 |
| `eikonal.fold`（`code/fold/`） | 折叠机制：`fold-state` 展开状态与 `fold-group-adjacent` 相邻分组；纯 CL，核心系统 |
| `eikonal.chat.harness`（`code/chat/harness/`） | 把隔壁 harness 同进程接成后端（可选） |
| `eikonal.editor` 的 `chat/` | 窗格、输入框、状态行、命令表、渲染 |
| `eikonal.chat` 的公开面 | 导出 `message-node` / `chat-session-document` / Markdown codec（`chat-session-markdown` 等）；`eikonal.api` 自 PB1 起不再包含 chat |

`eikonal.chat` 不认识 CLIM，也不认识 harness；后端在加载时自己登记。

## 2. 对象与锚点

- 每个目录/文件是一个对象；聊天以对象的锚点目录为工作目录。
- 同一锚点共享一条**当前**会话；文件对象优先取最靠根的已有会话祖先目录。
- 开新对话不删旧会话：一个锚点目录（一个「工作区」）下可以攒一整串对话，
  `C-x l` 列出并切回任意一条（见 §2.1）。
- 会话落盘在状态目录（`EIKONAL_STATE_DIR`），**按工作区分层**（见 §2.2）。
- 随回合带给模型的只有**当前页面正文**，且只在它跟盘上那份不一样时带；别的标签页不传。
  当前页面可以是缓冲区，也可以是 `.md` / `.eikon` 的 tree document：`CURRENT-PAGE-CONTEXT`
  从编辑区的 session 取文档，树文档走 mode codec（`SESSION-SERIALIZE`）序列化，不再只问
  `EDITOR-PAGE-BUFFER`。

### 2.1 一个工作区挂一串对话

工作区就是锚点目录。`C-x n` 在这个目录下开新对话时，旧的那条不删，仍留在登记表里、
照常落盘。当前页面是 `.md` / `.eikon` 的树文档时，锚点按它自己的路径算
（`FRAME-CHAT-ANCHOR`）—— 树文档不是缓冲区，`C-x n` 不能因为问不到缓冲区就什么都不做。
锚点这条 11-19 已修；2026-11-21 起 tree 页面上的新对话也有回归断言（原
`check-chat-composer-bar` 等到命令真正落地再读 `frame-chat-session`；该审计已随
2026-11-23 门禁收缩退役，断言本身按本页场景手工验）。

**对话清单 `*Chats*`**（`M-x list-chats` / `C-x l`）是一块**临时窗口**（`TEMPORARY-WINDOW.LISP`
的通用概念，清单是第一个用户）：打开时把聊天列收起、清单铺满整页，焦点交给清单（方向键 /
`PageUp` / `PageDown` / `Home` / `End` 移光标，`RET` 选光标那条），`q` / `Esc` 关掉就**销毁**
这份缓冲区并把打开前的布局还原（聊天列回来、编辑区回到原来那一页）。一次只留一块临时窗口：
再开一块，前一块连同它的缓冲区一起销毁。一行一条对话：

```
  工作区                 最后活动      标题                               条数 状态    [本工作区]
▸ * alpha                11-15 14:13   第二条：任务条                       4  ●
▸   alpha                11-15 14:12   第一条：登录页按钮                   3
▾   beta                 11-14 22:03   别的工作区                           1
      you  把登录页的按钮改成圆角
      me   改好了，见 type-set 那一节
```

**`TAB` 展开 / 收起一条**（org 那样，`▸` 收着 / `▾` 展开），展开后铺出它最近说过的
几句（最后 8 条，`you` / `me` / `sys` 加一行首句）；`S-TAB` 全收 / 全展开。清单打开时光标
落在第一条上。流式刷新与按键共用**一个 frame 线程**：一次整段重排通常 10\~30ms，
长会话可到 300ms；刷新间隔按上次重排耗时自适应（至少 2×耗时，上限 2s），焦点在
编辑区时再保底 1s 一刷。「刚有人编辑/移过光标」时降到 250ms，而且**队列里还有按键
等着时整帧让路**（`CHAT-LIVE-REFRESH-YIELD-P`，补拍照排）—— 否则连按方向键会一路
排队，手停下光标还在滑。

**`↑` / `↓` 只在对话之间走**（`COM-CHATS-NEXT` / `COM-CHATS-PREVIOUS`）——
展开出来的子行只是预览，不落光标；否则一条对话展开八条消息，`↓` 就在那一条里打转
（用户 2026-11-16 报「一直按下光标就在那个对话里面循环」）。表头右边那一小段是**当前范围**（`s` 切换：本工作区 → 全部工作区 →
已归档/废纸篓）。折叠状态只记在缓冲区里（`:CHATS-EXPANDED`，按会话 `:ID`），不进磁盘；
重画 / 换范围之后光标与展开状态都留着。整块重画一次（`CHATS-REPAINT-PANE`），因为折叠会
改行数，增量重画会在旧行之间插新行。

表头右边写着**当前范围**：`TAB` 换范围时那一小段跟着变，列表整个换一批也看得出来是
「换了范围」而不是「清单坏了」（用户 2026-11-16 按了几下 `TAB` 看见内容直接变了）。

- `*` / `●`：这一行就是左侧面板**正在显示**的那条；`⟳` 回合在跑；`A` 归档；`D` 废纸篓。
- 按「最后活动」从新到旧排（发消息、开回合、改标题都算活动）。
- `RET` **直接进这一条**：面板换过去，清单窗口随即关闭并销毁（不留在清单里）；
  `n` 在这个工作区开新对话；`r` 改标题（留空恢复自动标题）；
  `a` 归档；`d` **软删除**（进废纸篓，先问一句，之后 `u` 能恢复）；`u` 恢复；
  `TAB` 展开/收起一条、`S-TAB` 全收/全开（org 那样）；`s` 换范围：本工作区 →
  全部工作区 → 已归档/废纸篓；`g` 刷新；`q` / `Esc` 关闭并销毁。
- 标题没改过时是**第一条用户消息的第一行**（最多 48 字）；空对话显示「（空对话）」。
- 归档 / 软删除**只改会话里的 `:FOLDER`，不动磁盘文件**：恢复就是改回来，不用 rename、
  也不会读漏。离开正常文件夹时顺便释放后端（dsh 的 agent 不再占着），恢复后第一次发送
  再按需重开。
- 切换**只换显示的那条**，不重写会话正文，也不动消息。当前会话正在跑回合时也能切走，
  旧回合继续在后台跑；切回一条正在跑的对话会重新接上它的状态行时钟与实时内容。
- 多条对话可以同时各跑一个回合；同一锚点的对话切换、开新对话都不要求旧对话空闲。
  **只有同一条对话**仍然一次只能跑一个回合。
- 迷你缓冲版清单还在（`M-x chat-switch-minibuffer`），只是不再占 `C-x l`。

清单自己是一个「标签页」，面板跟着当前标签页的锚点走；清单用缓冲区本地变量
`:CHAT-ANCHOR` 记住它盯着哪个工作区（见 `BUFFER-ANCHOR`），所以停在清单上时面板仍显示
那个工作区的当前会话，而不是进程当前目录。
**本工作区范围也会固定列出其他工作区正在跑的会话**（状态列显示 `⟳`）：切标签/工作区
不会把还在后台跑的对话从清单里藏掉；RET 仍按 `SWITCH-CHAT-SESSION` 的规则切过去。

**dired 临时页也以目录为工作区**：`open-dired-page` 把目录作为 `:ANCHOR` 传给
`OPEN-TEMPORARY-DOCUMENT`，打开时面板会话切到该目录（即使聊天列暂时收起）；
`q` / `Esc` 关闭后恢复打开前那条会话。普通文件/目录标签页仍由 `SHOW-BUFFER`
触发 `REFRESH-CHAT-PANEL`，按 `BUFFER-ANCHOR` 切换。

「当前会话」跨进程留得住：选过哪条记在工作区的挂载记录里（`workspace.sexp` 的
`:CURRENT`），下次启动读回来还是它；记录缺了才退回「最新那条是当前」。

### 2.2 落盘布局

```
<状态目录>/
  chats/
    <工作区>/                    一个锚点目录一层
      <会话 id>.sexp             一条对话一个文件（版本 2）
      workspace.sexp             挂载记录：:ANCHOR + :CURRENT
```

`<工作区>` = 可读 slug + 路径哈希，例如 `eikonal-7c3a91e2`：目录名一眼能认，哈希让
同名但不同路径的目录分得开（哈希是锚点规范路径的 FNV-1a 32 位值，跨进程稳定）。
没有锚点的会话（审计、临时会话）落在 `chats/scratch/`。

旧的两代布局（扁平的 `chats/<id>.lisp`、单文件 `chats.lisp`）已不再读取：本项目当前
不考虑历史兼容。2026-12-08 起工作区里的会话文件也从 `.lisp` 改成 `.sexp`，旧 `.lisp`
文件不再扫描（要保留就手动改名）；`workspace.sexp` 仍是挂载记录，扫描 `*.sexp` 时按
文件名排除，`workspace` 这个会话 id 保留给记录。挂载记录不抄对话清单 ——
`chats/<工作区>/*.sexp` 自己就是清单，抄一份只会多出一份会过期的第二真相。

## 3. 对话区

- **主聊天面板只有 `CHAT-TRANSCRIPT-SURFACE-PANE`**（只读 document surface）。旧的自绘
  转录窗格 `CHAT-TRANSCRIPT-BUFFER-PANE` 在 T8c-3③ 已删除，没有「关掉 surface 退回旧
  窗格」的开关；没有会话时这里是空白占位。
- surface 把同一份聊天 document 画成只读视图：消息按 `message-node` 摊平投影，
  `:MESSAGE` 属性反查消息归属；`MAYBE-ENABLE-CHAT-TRANSCRIPT-SURFACE` 在有会话时接上
  只读 session。
- **显示模型只有一个**：消息是 `message-node`，会话投影成 `simple-document`
  （`CHAT-SESSION-DOCUMENT`）；`show-chat-document` 打开的独立窗口也读同一份 document。
- **流式正文在独立小窗格里长**：模型正在生成的思考/回答仍然记在会话的实时槽
  （`CHAT-SESSION-LIVE-REASONING` / `CHAT-SESSION-LIVE-ANSWER`，不写进会话、不落盘），
  但**不再进转录 document** —— 转录区投影传 `:LIVE NIL`（见
  `CHAT-TRANSCRIPT-SURFACE-DOCUMENT`）。聊天列底部有一块四行高的 `CHAT-LIVE-PANE`
  （`CHAT-LIVE-PANE.LISP`），只显示最新几行实时正文（回答优先，其次思考）；没内容时
  `COMPOSE-SPACE` 报 0，整块收起。那口钟**每 50ms** 核对一次实时槽长度，变了就只重画
  这块小窗格；限流仍沿用 60ms 基础间隔、250ms 让路和编辑区 1s 保底
  （`+CHAT-LIVE-REFRESH-INTERVAL+` / `+CHAT-LIVE-REFRESH-CARET-BUSY-INTERVAL+`，见
  `REFRESH-LIVE-REASONING`），先让光标与打字走。一步落盘后小窗格收起、正式消息
  （带时间行）进转录区，正文不重复。

  以前 live 节点接在转录 document 末尾：每来一片分片就改 document revision，整篇重排
  一次（402 条消息实测 62~84ms：会话投影 19~27ms + 重排/重放 37~45ms），而 60ms 就排
  一次 —— frame 线程被占满，流式期间打字/移光标全在排队（2026-11-26 改掉）。小窗格
  每次只折几行字，代价与历史长度无关。

  跑着时同一工具的调用与结果并成一条（一个 bash，不再是「bash」+「bash 结果」两行）。
- **回合收尾整段重放**：正式消息进会话后，收尾排一次 `COM-CHAT-REFRESH-ALL`，**先丢掉
  `FRAME-CHAT-TRANSCRIPT-DOCUMENT` 缓存**再按最终 Markdown 重建（流式期间转录区不再
  逐块长，收尾这一次仍按最终文本分块）。用户入口是 M-x
  `Refresh the chat panel (full)`。

- **面板宽度**：`C-x e` 开/关编辑区或缩放窗口时，`SYNC-PANE-WIDTHS` 把
  `CHAT-TRANSCRIPT-SURFACE-PANE`（连同 scroller）的宽高要求对齐到当前 chat 列；
  surface 不会继续按全窗宽排版被外层裁剪。打开文件/编辑区时编辑区会先显出来
  （`OPEN-PATH`），底部 info 条也按 tree document 的路径/模式刷新。
- **跟底**：`CHAT-TRANSCRIPT-SURFACE-FOLLOW-P`。发消息、追加新内容、状态行那个 `↓`
  都会把它重新置上；滚轮往上翻、光标往上移（离开底部）才停。往上移光标会立刻停跟，
  否则下一次流式刷新把滚动条拉回底部、光标留在上面看不见（2026-11-11 修）。往下移
  不会自动恢复跟底，要跟底按 `C-c C-f` 或滚到底。滚动量在 session 的 view-state 里。
- **底边只画整行**：可见行按「页区下沿」筛，跨过下边距的行不画，整段内容再裁在页区
  里。所以下边距永远是白的，不会出现半行文字或卡片边框的「顶上一点」（用户
  2026-10-26 报的「末行下面一条很细的残线」；2026-11-04 又在转录区下沿见到一次）。
  转录区和输入框都打开 `WHOLE-LINES-P`，绘制侧是 `PAINT-TYPESET-LAYOUT` 的
  `WHOLE-LINES`；编辑区不开。输入框只有三行高，视口高度不是行高的整数倍，滚动时
  下沿会露出下一行顶上的一像素（用户 2026-11-11 报「统计行上面一条残线」），
  光标行由 `DOCUMENT-SURFACE-ENSURE-CARET-VISIBLE` 把 descent 一起滚进视口，
  不会被整行裁掉。
> 2026-11-05（2026-11-06 对齐）：代码卡/表格的块结构来自 document 的 block 节点；
> UD1 Stage 3 已把聊天代码与表格迁成 block 节点，
> 不再摊平后按属性反推，也不再给表格补白节点。聊天仍只读，折叠/选择用
> `(消息下标 . 偏移)`。

- 显示层复用上一版富文本/折叠排版：正式回答铺开；思考/工具调用/工具结果折成
  「图标 + 标题 · 摘要」一行；Markdown 标题/加粗/斜体/行内代码/链接/列表/引用/
  分隔线/代码卡/表格；用户消息右侧淡蓝气泡 + `HH:MM`；报错红、折叠灰。
- `M-x show-chat-document` 把当前会话开成独立的 document 窗口；它和主面板共享会话
  与选择状态。
- 缓冲区 `*chat-transcript*`（`C-c C-f` 的手动快照）只是纯文本镜像；光标/选区/折叠在
  surface 的 session/view-state 里，不是 buffer 光标。

### 3.1 光标 / 选区 / 折叠

- `↑`/`↓` 逐行、`←`/`→` 逐字；`Shift+方向键` 扩展选区，
  鼠标左键落光标、拖动选字。
- 清单（`*Chats*`）里 `↑`/`↓` 是 `:heading` 单位：按 document 行走下一条对话标题，
  跳过展开的子行；目标行由 `DOCUMENT-POSITION-LINE-COLUMN` 算，不拿 buffer 源行号
  去索引显示行（软换行时源行号与显示行会错位）。
- `C-c C-w` 复制选区（无选区复制整条消息），`C-x h` 全选，`Tab` 翻光标下的折叠，
  `Escape` 先取消选区、没有选区时回输入框。
- `C-s` / `C-r` 字面量增量搜索：输入框有字搜输入框，空着搜对话历史；document 模式下
  选中命中的消息并高亮子串。
- `C-x t` 全部展开/收起；`C-c C-u/n/e` 翻页；`C-c C-c` 请求打断回合。
- 折叠机制直接用核心系统 `eikonal.fold`：展开状态是 `fold-state`，相邻分组是
  `fold-group-adjacent`；聊天层只提供「哪些消息要折、摘要写什么」的策略。
- 过程消息按 `CHAT-MESSAGE-DEFAULT-FOLD-P` 默认折叠：思考、工具调用、工具结果折；
  助手正文、用户消息、模型提问、报错/打断/系统消息不折。
- **回合跑着时最后一段过程内容不并串**：每条过程消息各成自己的折叠行（用户
  2026-10-13 的口径）；回合收尾才并成一条总账。实时思考在下面单独的思考框里，两者
  并存。UD3.5（526df1de / 64b93425）曾把跑着时也并成一个过程组，思考时就只剩总账 +
  思考框、折叠行全被收起；2026-12-15 恢复不并串（折叠行回来，单条过程组块模型保留）。
- 展开状态与相邻项分组在核心系统 `eikonal.fold`（`code/fold/`）：`FOLD-STATE` 按消息
  对象记开合（SBCL 上默认弱键，其他实现退化为强表），`FOLD-GROUP-ADJACENT` 把相邻
  可折项并成一组；聊天策略仍只决定「哪些折」，界面适配在 `chat/chat-fold-state.lisp`，
  画框/命中/快捷键在 `chat.lisp`。

### 3.2 模型提问的选择框

模型通过 `ask_user_question` 提问时，会话里有一条 `:QUESTION` 消息写**题干与细节**
（**不列选项** —— 选项由选择框负责，回复正文不把提问整个念一遍）；额外要画的是
**选择框**——当前高亮在哪一行、多选打了哪几个勾，高亮那一项的 `description`
**紧跟在该项下面**（不是整串选项之后）。**选一下就是用户说了一句**：答完
`QUESTION-ANSWER-TEXT` 把选中项写成一条**用户消息**（多选「、」连，自定义接在后面，
多问按 `1)` `2)` 分行），记录读起来像一段对话（与 dsh web 对齐，用户 2026-11-16）。

- **主聊天面板是 document surface 时**：`CHAT-QUESTION-CHOICE-NODES`
  （`questions.lisp`）把 `QUESTION-CHOICE-ROWS` 的每一行做成 `text-run` +
  `line-break`，作为 `EXTRA-NODES` 接在 `CHAT-SESSION-DOCUMENT` 末尾。这些节点不进
  会话、不进消息缓存；答完 `CHOICE` 清掉，下一次重画框就消失。
  `REFRESH-QUESTION-CHOICE` 在 surface 模式下直接重建 surface，不做输出记录的局部重画。
- **没有旧窗格分支**：主聊天面板从第一帧就是 document surface；选择框只在 surface 上
  以 `EXTRA-NODES` 画，不存在按输出记录画的 fallback。

按键都在 frame 线程上从标准输入窗格读（`READ-QUESTION-CHOICE`）：`↑`/`↓` 移动、
空格多选打勾、回车确认、`Esc` 取消；敲 `1..n` 也能直接把高亮挪过去。**`C-c C-c` 在框里
自己认**（`QUESTION-INTERRUPT-GESTURE-P`）：读键循环占着命令循环，不能等 `com-chat-interrupt`
排队 —— 认到就请后端打断回合，并把这一问取消。**用法提示是框的
最后一行**（选项下面，`QUESTION-CHOICE-HINT`）；迷你缓冲那一行只写 `[i/n] 当前：…`。

**工具调用的审批走同一块面板。** harness 的 approval 服务在工具被判 `:ask` 时派发
`approval/request`（`lisp-load {op:"compile"}`、`lisp-source {op:"replace-form"}`，以及
`editor-act {op:"call-command"}` 的 `revert-buffer`）；`lisp-eval` / `lisp-load {op:"load-file"}`
/ `{op:"load-system"}` 自 2026-11-24/26 起直接放行，不弹面板。合并后的工具按**原工具名**
审批：gate 在问之前把 call-id → 原工具记下来（`%MERGED-LIVE-TOOL-POLICY`，
[HARNESS-LIVE-GRANT](../code/chat/harness/harness-live-grant.lisp)），面板因此显示
`lisp-load {op:"compile"}` 这样的名字而不是只有合并名。eikonal 把剩下的请求折成同一份问答（「允许执行 X 吗？」
加「允许一次 / 拒绝」两个选项）。**`lisp-load {op:"compile"}` / `lisp-source {op:"replace-form"}`
/ `{op:"session-replay"}` 仍多一个「本会话内允许」**：选了它，本会话的同类工具不再逐次问
（授权绑在 agent 上，关会话、撤销或重启后失效，见
LV1）；**旧行为**：授权期间顶栏多一个 `live`
标签（2026-12-13 起不再画 `live` 标签，授权状态仍由后端 `:live-write` 报告），
`M-x live-write-revoke` 一键撤销。`revert-buffer` 仍只有两个选项。等待、超时与中止
的行为跟模型提问完全一致。界面取消
按 `:cancelled` 交回，没人可问时交回 `:unavailable`（fail closed）——模型分得清「人拒绝了」
「被取消」与「没有审批通道」。等待上限用 `EIKONAL_ANSWER_TIMEOUT` 改（秒；`0` 是立刻拒绝，
缺省 3600）。

### 3.3 surface 上的光标粒度

主聊天面板是 document surface 时，对话走**摊平投影**（T8c-2）：每条消息的显示行是顶层
节点，带 `:MESSAGE` 属性。于是：

- `←`/`→` 逐**字符**、`↑`/`↓` 逐行；`C-a`/`C-e` 行首行尾、`C-左`/`C-右` 逐词、
  `C-上`/`C-下` 逐段（段 = 空行隔开，聊天里就是一条消息）；
- `C-空格` 设 mark、`M-w` 复制选区、`C-x h` 全选；
- `C-c C-w` 复制**光标所在的那条消息**（整条，不是一个 run）；Tab 折叠/展开这条消息，
  翻完光标留在原消息；`C-c C-f` 跟到底部。

这些移动（行/词/段）在 `document-surface` 上是通用的，帮助窗口、document 窗口也能用；
判定按 document 的纯文本算（LINE-BREAK 的纯文本就是换行符），见
`document-surface-word-offset` 等。它们现在走 `DOCUMENT-SURFACE-MOVE` 的
`:character` / `:display-line` / `:line-edge` / `:word` / `:paragraph` 单位；
块内 C-a/C-e 用 `LAYOUT-LINE-EDGE-PATH-AT` 按这一折回答，不再把块当成一行。

软换行断点上 `←`/`→` 会各停一站：同一个 offset 先画在上一行行尾，再按一次画到下一行
行首（方块反白行首那个字），再按才跨过它。`↑`/`↓` 落到断点时也按目标行定侧，不会为了
「动一下」而跳过行首的字（2026-11-04 修）。

### 3.4 主题化外观

对话区的气泡/代码卡/表格框/过程行图标/时间都由**主题数据**驱动，core 只提供通用挂点：

- `EIKONAL.CHAT:*CHAT-PRESENTATION*` 是外观 plist（角色行/时间/气泡/代码卡/表格/
  过程行/间距）；不设为纯文本。
- 内置 `eikonal-chat-dsh` 主题只设这一个变量，启动时自动叠在配色主题上；
  `(load-theme 'eikonal-chat-dsh)` / `disable-theme` 可手动开关，
  `EIKONAL_CHAT_PRESENTATION=plain` 可保持纯文本。
- 用户消息按主题的最大宽度右对齐，由 `typeset-document` 的 `:paragraph-style`
  排版，光标/命中跟着走。气泡的下沿在文字下沿之外（`padding-bottom`，时间画在那里），
  排版把这段留白记成这一组的 `:after`，下一行从气泡外沿起排（见 theme.md §5.5）。
- 引用/水平线是 document block：连续 `>` 行在 Markdown codec 里合并成一个
  `:QUOTE` 块，`---` 是 `:RULE` 块；代码卡/表格仍由聊天自己的绘制钩子画，表头行
  由通用 `:TABLE-ROW` 块框铺底色，表头文字在 style context 里加粗。
- 过程串收成总账（`已完成 · N 次工具调用 · …`）之后，紧跟的那条正文第一行带
  `:AFTER-SUMMARY`，只用过程间距起排 —— 总账行和正文之间不再空出一整行。
- 过程串展开时**总账行留着**（抬头 + 折叠回去的把手），成员行缩进一档接在它下面：
  一个框包着那些折叠行，点抬头收回整串，点某条翻那一条。
- 代码卡右上角有“复制”按钮（hover 高亮，点击推进 kill ring）；表格不再有复制按钮。

值的完整形状与加载方式见 theme.md §5.5。

## 4. 输入框与状态行

- 输入框是一块真文本窗格（不是迷你缓冲）：点它或 `C-M-R` 进入，光标/退格/移动/
  多行走编辑器现成命令，`Return` 发送。**上下方向键移动多行光标**（粘贴长文后能逐行
  走）；输入历史用 `C-上` / `C-下` 翻，不再占用上下方向键。
- 输入框也是 **document surface**，所以能直接做数学输入：`C-m` 插行内公式、`C-S-m`
  （Ctrl+Shift+m）插 display 公式、`C-c C-m` 是那条通用的「插入公式」；进入 math 的输入
  上下文后 `Tab`/`Shift-Tab` 跳空槽、`M-f` 分数、`C-c C-/` 也是分数、`C-c C-]` 退出，
  与编辑区同一套公式键 —— 焦点在公式里时按键查的是 `SESSION-COMMAND-TABLE-OVERRIDE`
  给的 `FORMULA-EDITOR-TABLE`，编辑区和输入框走同一条判定；再按一次 `C-m` 退出公式
  （和 TeXmacs 里再按 `$` 收尾一样）。消息仍是纯文本，但公式的 **content** 投影
  自 CM3 T5 起是空串；LaTeX 在 **display** 投影里（display 是 `\[...\]`、行内是
  `$...$`，见 `eikonal.math` 的 `DOCUMENT-OBJECT-DISPLAY-TEXT`）。发送与占位判断走
  `DOCUMENT-RENDERED-TEXT`（`CHAT-INPUT-TEXT`），所以只有公式的消息不会被当成空输入，
  复制成文本/输入历史读到的都是这段 TeX。输入框只开放 `:inline.object` 这一档能力
  （不是页面：没有 markdown/块结构）。
- 退格：`Backspace` 删前一个字符，`C-Backspace` / `M-Backspace` 删前一个词，
  `Shift-C-Backspace` / `Shift-M-Backspace` 删光标所在的整条源码行（含行尾换行，
  进 kill ring）。这套键在输入框与编辑区共用。
- 高度三档（`CHAT-COMPOSER-EXPANDED-P`）：
  - **展开**：三行 + 18px；
  - **收起 · 有任务**：一行 + 18px，那一行是**任务条**（见 §4.2）；
  - **收起 · 什么都没**：高度 **0**，整块消失，对话区补上那两行。
  发出消息后自动收起；**回合结束自动展回三行并聚焦**（`COM-CHAT-COMPOSER-RESTORE`；
  人已经把字交给编辑区时不抢焦点）。点卡片 / 点任务条 / 按 `C-M-R` 也能展回来。
  输入框里有没发出去的草稿时收起会留一行（草稿不能藏进零行的窗格）。
  `Escape` 开/收编辑区；回合在跑、输入框收着时，**对话区和编辑区里的 `Escape` 都是
  开/收编辑区**（收着就开、开着就收，**不会把刚收起的输入框叫回来**，也不会在连按时
  先收掉聊天列再放回来 —— 用户 2026-11-19 / 2026-11-22 / 2026-12-15）；其它时候
  编辑区里 `Escape` 开/收
  聊天面板；**打开时先按当前页面的锚点重选会话**（祖先目录已有会话就继承，一个都没有
  就在当前目录挂一条新的），并在迷你缓冲提示当前文件，**放回来时光标跟着进聊天**（输入框
  收得了字就给它，收着就给对话区），收起时焦点回编辑区；两种情况都不展开输入卡片
  （用户 2026-11-16 / 2026-11-21），
  line view 里 `Escape` 回到可编辑 surface（**任何一级都不退出 eikonal**，见
  `mode-system.md`）；`M-方向键` 在输入框、对话区、编辑区之间搬焦点，**只导航、不展开
  卡片**（用户 2026-11-21）：思考中按 `M-左` 是把面板放回来、光标进对话区，要打字走点卡片
  或 `C-M-R`。四个量、七个意图的完整表见 `interaction-state.md` §2.1（唯一写入口
  `CHAT-LAYOUT-INTENT`）。对话区里
  `PageUp` / `PageDown` 和滚轮一样**停跟底**（否则下一片流式会把视图拽回最新一条），
  且翻页带着光标一起走。
- 顶部是 **AI 状态栏**（身份 / 模式 / 动作空间 / live 写授权 / 子代理 / 后台任务），替代菜单栏；
  底部 info 行写目录 + **当前对话标题** + 模型名（放不下时先截标题、再把目录从前面丢）。
- 对话区底部一行状态：计时 / token 用量 / 回到底部；上下文占用达到 **20%** 时
  「上下文N%」单独画成警告黄，达到 **80%** 时画成错误红，其余统计仍是正文色。
  颜色只由显示阈值决定，不跟自动压缩阈值绑定；自开发/修复档的自动压缩阈值仍是
  0.2，其他动作空间沿用上游默认 0.8；
  跑着时鲸鱼逐帧动画。
  鲸鱼直接复用 `eikonal.image` 的 APNG 播放（`chat/assets/running-whale.png`，
  28×28 / 60 帧 / 50 ms，按状态行墨色染色）；没有 eikonal.image 系统或资源时退回
  `chat-whale-frames.lisp` 的向量帧。
- 上下文可手动压缩：`M-x chat-compact` 让当前会话的模型上下文立即压缩一次（即使
  没到自动阈值）。命令在后台线程跑，结果记成一条系统消息；压缩期间挡住新回合和
  重复压缩。

## 4.1 目标 / 计划 / 待办（Emacs 风格入口）

三样协作状态**不占输入框上面的空间**：顶栏（AI 状态栏）用 minor-mode 式短标签显示
「计划」「目标」「目标·暂停」「待办 1/3」；输入框收起时它们占住卡片那一行（见 §4.2）。
目标正文与整张待办表用下面的命令看。
输入框只发模型消息，没有 `/goal` 这类斜杠命令。

| 命令 | 键 | 作用 |
| :--- | :--- | :--- |
| `M-x goal` | `C-c a g` | 新建或编辑目标（焦点留在聊天输入框，占位提示改成目标提示；回车提交、Esc 取消） |
| `M-x goal-status` | `C-c a s` | 显示当前目标 |
| `M-x goal-pause` | `C-c a p` | 暂停目标并停掉自动续跑 |
| `M-x goal-resume` | `C-c a r` | 恢复目标并重新挂上自动续跑 |
| `M-x goal-clear` | `C-c a c` | 清除目标（留墓碑，不丢历史） |
| `M-x plan-mode` | `C-c a m` | 进入 / 退出计划模式 |
| `M-x todos` | `C-c a t` | 显示当前待办表 |

数据来自 `CHAT-BACKEND-STATUS` 的 `:GOAL` / `:PLAN` / `:TODOS` 三个字段；标准档从
harness 的 `goal` 服务、`plan-mode` 控制器和 `todos` 投影读。目标 / 计划都挂在模型
会话的日志上，所以会话还没开时顶栏没有这些标签。命令结果记成一条系统消息，翻会话能
看到。回合跑着时命令会拒绝（目标的变更要写会话日志，不能和回合线程交错）。

## 4.2 任务条（输入框收起后的那一行）

发出消息后输入卡片收成一行（`CHAT-COMPOSER-COLLAPSE`）。这一行放什么由会话状态决定：

- 有目标 / 计划 / 待办：**任务条**（`CHAT-TASK-BAR.LISP`），格式照 dsh web 的 composer
  dock（`GoalBar` + `TodoPanel`）合成一行：

```
  [靶心] 进行中的目标  把登录页的按钮改成圆角…   待办 1/2   计划   [⏸] [✎] [🗑]
```

  阶段标签用 dsh web 的措辞：进行中的目标 / 待继续的目标（disarmed）/ 已暂停的目标 /
  受阻的目标；完成的目标不显示。目标正文单行省略（`CHAT-TASK-BAR-FIT-TEXT`），
  右边是动作图标：暂停（进行中且 armed）或恢复、编辑、清除 —— 和 dsh web 一样，
  动作只属于目标；只有待办/计划时条上没有动作（操作仍走 `C-c a` / M-x）。
- 没有任务：卡片高度 **0**，整块消失（用户 2026-11-15「输入框并没有完全收起来」），
  焦点交给对话区；回合结束 `COM-CHAT-COMPOSER-RESTORE` 再把三行输入框放回来并聚焦。
- 输入框里**有草稿**（非空白）时任务条不占位、卡片留一行：把打了一半的字藏进零行
  输入框比少一条任务条糟得多（`CHAT-COMPOSER-INPUT-EMPTY-P`）。

交互：

- **点条上任何非动作按钮的位置**，或按 `C-M-R`：展开回三行并聚焦输入框
  （都走 `CHAT-INPUT-START-TYPING`；它先 `CHAT-COMPOSER-SET-EXPANDED`）。
- 点动作图标：暂停/恢复/清除走 `CHAT-GOAL-ACTION`，编辑走 `CHAT-GOAL-EDIT`
  （迷你缓冲预填目标正文）；结果照旧记一条系统消息。
- 任务条占住那一行时输入窗格高度是 **0**（`CHAT-COMPOSER-INPUT-LINES`）：字不能打进
  看不见的窗格，点击也要落到卡片上，否则动作按钮会被输入窗格抢走。收起时焦点因此交给
  对话区（`CHAT-TRANSCRIPT-BUFFER-FOCUS`）。
- 高度三档：展开 `*CHAT-INPUT-HEIGHT*`（三行 + 18）；收起但有任务条或草稿
  `+CHAT-COMPOSER-COLLAPSED-HEIGHT+`（一行 + 18）；什么都没有就是 **0**
  （`CHAT-COMPOSER-COLLAPSED-ROWS`）。改高度只重排**聊天这一列**
  （`CHAT-COMPOSER-RELAYOUT`）：外面那层 `CLIPPING-SLOT-PANE` 的 `ALLOCATE-SPACE`
  不往下 `ALLOCATE`，整帧 `LAYOUT-FRAME` 走不到这里；腾出来的行由转录区接走。
- 回合结束的恢复走排队命令 `COM-CHAT-COMPOSER-RESTORE`（回合线程只排队，frame 线程
  执行）：卡片展回三行；焦点原来在对话区才交回输入框，人在编辑区时不抢。
- 数据与 AI 顶栏共用一份缓存（`CHAT-BACKEND-STATUS-CACHED`，一秒最多问后端一次）；
  绘制/布局只读缓存（`:PEEK T`），内容变了才重画（`REFRESH-CHAT-TASK-BAR`，
  由顶栏那口一秒的钟顺带叫）。

## 4.3 引用编辑区光标位置

在编辑面板里按 `C-.`（`M-x chat-reference-point`；`C-,` 是同义旧绑定）把当前光标——有选区时用选区——
引用到聊天输入框：追加一行 `@路径 (buffer/document) 行:列 [index, offset]`，下一行用
`>` 贴当前位置的原文（tree 页面/公式对象贴所在节点或块的可读文本）。已有草稿时空一行
隔开，光标停在引用之后，不发送。

- `[index, offset]` 是 `editor-act {op:"edit"}` 认的 document 位置；文本缓冲另有 `行:列`。
- 路径来自 `EDITOR-PAGE-DESCRIPTION`，所以 `.md` / `.eikon` tree 页面也能引用。
- 选区引用还会写 `selection [start]-[end]` 并贴选区原文（最多 600 字符）。
- 原审计：`dev/audits/check-chat-reference.lisp`（13 项；已随 2026-11-23 审计收缩退役）。

## 5. 后端

| 后端 | 说明 |
| :--- | :--- |
| 假后端（echo） | 不发任何请求；harness 没加载时的回落，用于界面开发与审计 |
| `eikonal.chat.harness` | 默认；同进程调 harness `boot/turn`；加载时自己登记 |

- `EIKONAL_CHAT=1`（默认）加载 harness；`EIKONAL_CHAT=0` 不加载。
- `EIKONAL_CHAT_PROFILE=minimal`：单工具问答树，不会自动继续。
- `EIKONAL_CHAT_PROFILE=standard`（默认）：文件、shell、搜索、技能、plan/goal、
  goal-round-driver；回合结束后可自动继续。
- **迁移（AM1，2026-11-02）**：以前任何会话都看得见全部平台工具；现在默认
  `editor-act` 下所有 `lisp-*` / `eval` / 审计工具**不可见**（按名字调用得
  `UNKNOWN_TOOL`）。2026-11-21 起 `run.sh` 默认开自开发回路，2026-12-05 起默认按
  `runtime-dev`（24 个平台工具）建树，`--lite` 切回 `runtime-dev-lite`（7 个）；
  `--no-dev` 回 `editor-act`；直接跑后端、不设 `EIKONAL_CHAT_MODE` 时仍是
  `editor-act`。要在聊天里用 `lisp-inspect {op:"describe"}` / `lisp-arglist` 等诊断，设
  `EIKONAL_CHAT_MODE=runtime-read`（只读档，不能改缓冲区）；要执行
  `lisp-eval` / `lisp-load {op:"compile" / "load-*"}`，设 `runtime-dev`
  （`lisp-eval` / `lisp-load` 的 load-* 与 compile-file op 直接放行，
  `lisp-compile` 逐次审批或授会话级 grant）。顶栏（AI 状态栏）在自开发档
  （`runtime-dev` / `runtime-dev-lite`）显示「自开发模式」，非自开发档显示
  「标准模式 / 极简模式」+ 动作空间短标签 `read` / `act` / `rread`；旧短标签
  `rdev` / `rdev-l` 与 `live` 自 2026-12-13 起不再显示（数据仍分别由
  `:self-dev` / `:live-write` 提供）。2026-12-16 起模式段本身可**鼠标点击**：
  选「标准模式 / 自开发模式 / 自开发模式（精简）」；切换调
  `CHAT-BACKEND-SET-ACTION-SPACE`，改后端默认档、已装树的监听与现有 agent 的
  工具限制/模式 prompt，下一回合生效。顶栏缓存立即清掉并重画；编辑区展开时
  模式段也保留（否则点不到）。`:standard` 档不画 `std` 短标签。
- **身份（persona，2026-11-22）**：每条对话可用 `M-x chat-persona` 选 `auto` 或
  `lisp-master` / `writing` / `math` / `mathematician` / `theoretical-physicist` /
  `gtempo-expert` / `research-plot` / `eikon-document-expert` / `research` / `general`；显式选择落盘，优先于
  `auto`。`auto` 不显式选择时当前统一用 `lisp-master`（2026-12-11 起；路径推断仍保留
  在 `chat-persona-for-path` 签名里，但不再按页面切换身份）。
  身份是**闭集**，只换 `deployment:persona-prefix` 一段的文本（agent 作用域遮蔽，
  不改工具面/动作空间）；用户输入不会直接改写 persona（防提示注入）。要改当前
  `.eikon` 里的数学/物理/图表/文档结构，手动选 `mathematician` /
  `theoretical-physicist` / `gtempo-expert` / `research-plot` / `eikon-document-expert`。数学/物理/GTEMPO/画图/文档身份不是一句标签：各身份仍是「第一行身份 + 空行 +
  3~4 条动词开头的短规则 + 一行 `Output style: concise` 输出尾句」；lisp-master
  只留身份 + 输出形状，工具路由/验收在模式 prompt 里。规则做成可核对
  的动作，而不是形容词堆叠——lisp-master 明确是 **Eikonal 开发**（先读 AGENTS /
  architecture / STYLE，守 document 事务与包边界），**行动优先**：先查/先改/先跑，
  回答先给结果与改动，取舍只在被问时给，不先讲计划、不再强制点名
  `make test` / `make smoke`；writing 只改被要求的部分、保留作者术语与
  语气、给全文或前后对照；math 每个操纵步骤都写出、LaTeX 写死为行内 `$...$`、行间
  `$$...$$`（禁 `\(...\)` 与 Unicode 上下标）、挑一个退化值检查；mathematician 与
  theoretical-physicist 都以**当前 `.eikon` 文档**为工作对象：mathematician 每个
  「therefore」前给理由、明确在证必要还是充分条件；theoretical-physicist 每步一句理由、
  只做**一次**一致性检查（极限/量纲/已知情形）并解释最终结果的物理含义；两者都给可粘贴
  的 Eikon math / LaTeX 形式；theoretical-physicist 在 `:standard` 下另加标准模式工作流：
  读当前页和相关文件，用 `lisp-eval`/bash 做符号或数值检查，先命名模型/对称性/尺度/
  展开参数，再检查极限/量纲/守恒/已知情形，最后落回当前页的具体编辑或明确说明无需
  编辑（其他模式不追加）；gtempo-expert 以当前 `.eikon` 文档里的 GTEMPO
  （Grassmann time-evolving matrix product operators）推导、数值核查与论文编辑为对象：
  掌握 IF/QuAPI/GMPS/zipup、PartialIF/TTI/ExactTTI/Infinite/multi-flavor/Nambu/polaron
  等 GTEMPO 家族与常见符号/排序/测度陷阱；标准模式下追加读 `~/Projects/gtempo` 与
  `~/Nutstore/Literature`、用工具做数值检查并落回当前页；research-plot（科研画图高手）
  以当前 `.eikon` 文档里的科研图表为对象：熟悉 `eikonal.image` 的图片对象、绘图 DSL、
  `eikonal.sketch` 与 figure，要求可复现并核对坐标轴/单位/图例/误差，验证渲染产物；
  标准模式下追加读图片源码、用工具渲染检查并落回当前页；eikon-document-expert（Eikon 文档
  专家）以当前 `.eikon` 文档的页面模型、节点/块、页面方言、样式与引用为对象，要求区分页面
  内容编辑和文档模型/provider/codec 改动，检查 load/save、引用解析与编号；标准模式下追加
  读文档/源码、用工具检查页面结构与引用并落回当前页；research 给每一点贴「已确立/假设/开放问题」标签、只在确定来源存在时引用，
  不确定就写 `unverified` 而不是编 URL；general 最多问一个澄清问题、结尾给具体下一步。
  所有身份统一要求简洁输出：先给结果/改动，再给必要步骤与验证；不贴源码、整页 form、
  diff 或长命令输出，也不要求把完整推导/代码/编辑贴进 final answer，除非用户要求
  （2026-12-16；2026-11-30 二次改版按 DeepSeek-V41-Flash 收成短行分条，审计锁形状
  与条款）。状态栏显示
  短标签（`Lisp master` / `writing` / `math` / …）；**点顶栏的身份标签**会弹菜单
  直接选取（与 `M-x chat-persona` 同一条落盘/生效路径，2026-11-27）。
- 凭据：进程环境 \> `~/.dsh/.credentials.json` \> `<cwd>/.env` \> `~/.dsh/.env`；
  `~/.eikonal.d/config.lisp` 可以 `(setf (uiop:getenv "DEEPSEEK_API_KEY") "…")`。
- `EIKONAL_CHAT_MODE=editor-read|editor-act|runtime-read|standard|runtime-dev|runtime-dev-lite|repair|document`：
  动作空间档，装树时按档裁**运行时工具面**（代码里仍叫 platform 工具）（后端默认
  `editor-act`；空/未设也是它；非法值报错。`run.sh` 自 2026-11-21 起默认开自开发回路，
  2026-12-05 起默认传 `runtime-dev`（24 个平台工具）；`--lite` 传 `runtime-dev-lite`）。
  - `editor-read` 2 个（`editor` 的 op 面 + `editor-present`；前者合并自 11 个只读工具）；
    `editor-act` 3 个（上面 2 个 + `editor-act`，合并自 edit/call-command/undo/redo）；
    `runtime-read` 13 个（2 + 11 个只读工具：`lisp-inspect` 一个 op 工具覆盖 18 个镜像查询，
    另留 10 个窄工具；**没有** `editor-act` 与 `lisp-load`）；
    `standard` 7 个（2026-12-16 加的日常工作档）：与 `runtime-dev-lite` 同一组平台工具
    （`editor` + `editor-present` + `editor-act` + `lisp-inspect` + `lisp-eval` /
    `lisp-load` / `lisp-source`）；prompt 按日常任务而不是自开发验收来定，
    不含 `run-test` / `run-probe` / `repair-verify` / `bug` / `lisp-build` / `run-audit`；
    `runtime-dev` 24 个（2026-12-05 起 `run.sh` 默认；含 lisp-inspect 的完整 op 面、
    委派管理与 workflow-plan）；
    `runtime-dev-lite` 7 个（`--lite`：`editor` + `editor-present` + `editor-act` +
    `lisp-inspect` + `lisp-eval` / `lisp-load` / `lisp-source`；`lisp-eval` / `lisp-load`
    的 eval 与 load-*（含 `compile-file`）op 免审批，`lisp-load {op:"compile"}` 默认
    逐次审批，选中「本会话内允许」后本会话不再问；`lisp-load {op:"compile-file"}`
    不弹审批（2026-12-05 用户决定；部署闸仍要求 EIKONAL_AGENT_RUNTIME_WRITE）；
    `run-audit` 在 child 里跑审计）；
    `repair` 11 个（EM1 S2 + EM3 S2 + BL1.2 的 `bug`）：`editor` + `editor-present` + `editor-act` +
    `lisp-inspect` + `lisp-eval` + `lisp-load` + `lisp-source` + `run-test` +
    `run-probe` + `repair-verify` + `bug`。修一个已报告 bug 的窄面，不挂 `lisp-build` /
    `run-audit` / `eval`；
    `document` 3 个（EM2 P1）：`editor` + `editor-present` + `editor-act`；同时把
    `bash`/`write`/`edit`/`apply_patch`/`pty` 从 harness 工具面藏掉（`read`/`grep`/
    `glob` 仍留），模式 prompt 换成文档事务、revision、undo、save 的完成定义。
    设 `EIKONAL_CHAT_MODE=repair`（配 `./run.sh --dev` 或直接跑后端）。
    `repair` 另有三道硬预算：`EIKONAL_REPAIR_MAX_STEPS`（默认 40 是一段的预算；小 bug 一段
    收口，复杂任务靠自动续段，最多约 120 步）、`EIKONAL_REPAIR_MAX_WALL_MS`（默认
    300000 = 5 分钟一段）与 `EIKONAL_REPAIR_MAX_TOKENS`（默认 0 = 关闭）；到顶时
    harness 以 `:budget` 收尾。**:budget 不再当最终回答**（2026-12-14）：续跑循环在 harness 的
    `RUN-TURN`（`:budget-continue-limit` / `:budget-continue-prompt`）；eikonal
    只读 `EIKONAL_BUDGET_CONTINUE`（默认最多 2 次，0 = 关掉）并把策略交过去。
    续跑那回合是 harness 里的一条 user 消息，面板不画。状态栏的步数/用量按切分的
    每段回合相加，是整次发送（含续跑）的数字；最后一段到顶后停手时面板会落一条
    预算说明，源码与会话状态保留，再发一句「继续」即可接着做。
    token cap 记的是**累计 prompt+completion（含 cache read）**，
    不是 driver 汇总的 input+output：200k 的 cap 在 9 步就会触发（used 215,312），
    所以默认关掉；要硬压 token 就显式设它。写坏报错。
  - **模式 prompt（EM1，2026-12-11）**：身份/路由/验收/自托管不再只靠 persona 叠加。
    `code/chat/harness/harness-mode-prompt.lisp` 在每个 agent 的作用域注册四段：
    `harness:identity`（遮蔽 native system-prompt 的全局 `DeepSeek Harness` 身份）、
    `eikonal:routing`、`eikonal:evidence`、`eikonal:self-hosting`。`:repair` 另加
    「只修一个已报告 bug、两次不中停手」的前置句。装配后的 system prompt 不再出现
    `You are an AI agent powered by DeepSeek Harness`；persona 只留身份与输出形状，
    细节仍由 `debugging.md` 提供。routing/evidence/self-hosting 按动作空间选取：只读档
    不提 Lisp 写工具，`editor-act` 走文档事务，`runtime-dev-lite` 明确 run-test /
    run-probe / repair-verify / lisp-build 不可用，改走 bash/lisp-eval 验收。
    `runtime-dev` / `runtime-dev-lite` / `standard` / `repair` / `editor-act` 的 routing 共用一段
    页面内容路由：当前 `.eikon` / `.md` 页里的文本、公式、对象节点走
    `editor {op:"document"}` + `editor-act call-command page-set-node`，不要把纯内容
    修改做成源码调查；`:document` 保留自己那组完整文档事务说明。
    探针：`dev/probes/check-mode-prompt.lisp`、`check-mode-switch.lisp`（运行时切换
    工具面与 prompt 两个方向）、`check-status-mode.lisp`（真实 SDL 点击打开选择卡）。
  - **每回合运行时快照（EM3 S1，2026-12-11）**：树根再挂一段动态
    `eikonal:runtime-snapshot`（紧跟 `app:eikonal-surface`）：image mode/hot/drift/
    loads、当前动作空间与允许的工具名、最近一次 `run-probe` 的 PASS/FAIL 与 `@@@`
    行、最近一次 `run-test` 的计数、frame/window/focus/overflow。它按
    (agent, turn) 缓存，同回合后续步骤复用；取不到就省略，总长上限 1200 字符。
    目的不是把 prompt 加长，而是让模型不必每回合用 bash/read 重新发现这些事实。
    探针：`dev/probes/check-mode-prompt.lisp` 的 snapshot 断言。
  - **一键验收（EM3 S2，2026-12-11）**：`repair-verify` 一次跑 HEAD 探针、父提交
    探针（detached worktree，冷建上限 10 分钟）、`eikonal.test` image 回归与可选
    `regressions` 探针，只回 `VERIFY: PASS|FAIL` + 每项的 `@@@` 行。父提交必须红、
    HEAD 必须绿；`parent_rev=none` 跳过父检查（新功能/不变量探针），`skip_tests=true`
    跳过回归。TESTS 失败时回失败名（最多 6 个），并提示先用 `skip_tests` 或更窄的
    `regressions` 排除既有失败，省得模型再翻日志。它不写 ledger、不 commit、不写
    finish 证据——`NEXT` 行只说剩下什么。
    父提交 worktree 按 commit 缓存（S4）：同 SHA 第二次不再冷建（实测 40.9s → 5.7s），
    `run-probe {prune:true}` 清理缓存；TTL/容量用
    `EIKONAL_PROBE_WORKTREE_TTL_SECONDS` / `EIKONAL_PROBE_WORKTREE_MAX`。
  - **文档上下文（EM2 P0，2026-12-12）**：树根再挂一段动态
    `eikonal:document-context`，只在当前页是 `.md`/`.eikon`/tree document 时给
    `[source|document]`、revision、未保存、选区、光标所在块；其它 buffer 返回空串，
    总长 600 字符，按 (agent, turn) 缓存。探针 `check-document-context` 10/0；
    真窗下的 selection/node 查询尚未验证。
  - **S3 bash 巡检门（2026-12-11，默认关）**：`:repair` 下可用
    `EIKONAL_REPAIR_BASH_GATE=1` 打开 `%repair-bash-gate`：拒绝第一段是
    `cat/ls/sed/head/tail/grep/find/wc/awk/...` 的 bash，提示改用 read/grep/editor；
    git/make/sbcl 探针/构建/进程控制仍放行。实测开门把 calls 从 103 降到 60、tokens
    从 131k 升到 314k 且仍未修好（read 全文比 bash 截断更贵），所以默认关，保留为
    实验开关；分类器探针 `dev/probes/check-repair-bash-gate.lisp` 29/0。
  - **场景与证据（2026-12-11）**：`editor {op:"scene"}` 给 image mode/id/hot/drift/
    loads、window/focus/pane rects、composer ring/region；`editor {op:"finish"}`
    过证据字段（L1/L2/L3；ui/startup/repaint 要 L3 + restart + 截图）。通过后写
    `<git-common-dir>/eikonal-evidence/<turn-id>.json`（0600）：claim + scene 摘要 + 截图
    path/sha256/mtime；截图必须在本回合内、sidecar 的 sha256 与文件一致、scene 的
    image id 与当前场景一致（`editor-act {op:"snapshot"}` 落同名 `.scene.sexp`）。
    `dev/finish-check.sh --evidence` 从证据生成 commit trailer，`--audit <rev>` 核对
    trailer 能否指回文件（报告，不阻断提交）。`editor {op:"verify"}` 生成
    fresh-context verifier prompt，`editor-act {op:"verify-run"}` 直接 spawn verifier
    子代理（verifier persona + tool-filter）并返回 VERDICT。前三者是 `editor` 的 op、
    最后一个是 `editor-act` 的 op，都不增加动作空间的工具计数。
  - **source index（SF1）**：`lisp-inspect {op:"source-outline"}` 按 path/缓冲区列顶层
    form 的 name/kind/package/行号/字符区间；`{op:"source-form"}` 取一块原文；两者只读。
    `lisp-source {op:"replace-form"}` 按 name/index 整块替换，必须带 outline 给的 revision
    （dry-run 只预览），一个事务一个 undo 条目；未打开的文件先打开。新增 `save` / `load`：
    `save` 把改后的 buffer 落盘；`load` 隐含 `save`，replace-form 只装回**这个 form**
    （不再整文件重跑，`defparameter` 之类的同文件副作用不会重放），`write-file` 才装
    整文件；结构改动一律返回 `:restart-required`（按 condition 类型分，不靠错误文本）。
    `write-file` 做整文件替换；`editor {op:"read-file"}` 在文件已打开时读 buffer（含
    未保存，带 `:disk-stale`），否则读磁盘，但只允许 eikonal 仓库或会话工作区内的
    路径、单次上限 8 MiB。`editor-act {op:"snapshot"}` 从 CLIM mirror 写 PNG，返回路径给
    `read_image`；它写文件，所以归 editor-act（只读档没有），输出路径只允许
    临时目录（默认 `/tmp/eikonal/screenshots/`）或会话工作区。
  - **eval session（AS1）**：`lisp-eval` 新增 `thread`（`worker` 纯 Lisp / `frame`
    buffer/CLIM 探针）与 `timeout`（秒，默认 15）；`frame` 走 `editor-call-on-frame`，
    墙钟硬上限 10 秒，到点看门狗打断 frame 线程，而不是只让调用方超时。
    eval/batch op 按**对话**隔离一个 eval
    session（chat agent 键 `chat:<chat-session-id>`；子代理键 `agent:<id>`；没有对话的
    直接调用者共享 `default`）。
    `(in-package ...)` 或 `(setf *package* ...)` 保留到同一对话的下一次调用；另一个
    对话仍是自己的包。`lisp-session` 查 id/package/条数，`lisp-transcript` 读最近的
    eval（form/status/package/输出），`lisp-session-reset` 清 package 与 history
    （transcript 保留并追加 reset 标记）。**reset 不是 image 回滚**：定义、已加载
    系统、全局变量都还在，要干净 image 就重启。
  - **session 持久化（SP1）**：package + transcript 以每会话快照落到状态目录
    `agent-eval-sessions/`（0600，临时文件 + rename）；重启后懒读回，坏文件改名
    `.corrupt`。`lisp-session-replay` 显式重放本对话的成功条目（默认最近 20 条，
    可 `dry-run`），过运行时写闸；U6 起**按每条 entry 记录的 package 读入**（包已
    消失的条目跳过并记 `:missing-package`），返回 `:ok`/`:partial` + `:diverged`
    + `:truncated`，每条新条目带 `:replay-of`；**不会**自动重放定义，重放失败默认停。
  - **image 新鲜度（IMG-09 / U5）**：`lisp-inspect {op:"stale"}` 按**内容哈希**列出
    已装载但字节已变/消失的文件；`load-file` 记该文件，`load-system` 记 ASDF 的每个
    `.lisp` 组件（不再只记系统名）。`image-status` 把三个问题分开：
    `:core-stale-p`（core 输入 vs 工作树，含 core 缺失）、`:image-drift`（live image
    是否 eval/load/replay/revert 过）、`:files-stale`（已装载文件的内容哈希）。
    同秒重写也能发现；只 touch 不改字节不算 stale。
  - **image 可复现（IM2）**：`lisp-checkpoint` 返回当前代数、最近 64 次装载和一份
    从冷 image 重建的有序配方（`:truncated` 为真时配方不完整，要重启重建）。
    `eval` 的 `:replay-session` 让 child 先重放本对话的成功条目（只支持 workspace，
    默认最近 20 条），再求值目标；child 的定义/结果不会带回主 image。
  - **image 自证（U0/U1/U2）**：`lisp-eval` / `lisp-load-*` / `lisp-source` /
    `eval` / `run-test` 的结果都带同一份 `IMAGE-IDENTITY`（`:boot-mode` /
    `:image-id` / `:root` / `:profile` / `:load-generation` /
    `:mutation-generation` / `:drift` / `:suspect`），首行统一
    `ok load=N mut=N drift=... suspect=... core=...`。`lisp-compile` 和定义类 eval
    会 bump mutation；任何 eval 置 drift，timeout/cancel/半装置 sticky suspect。
    `lisp-checkpoint` 是 `:kind :load-recipe`（不恢复 definitions/globals/buffers）。
    `revert-last-turn` 只回滚源码/缓冲区，并明确说镜像是否要 reload/restart；
    `:reload t` 先按顶层白名单预检，结构改动整体拒绝，不半装。回合目录按 generation
    的数字选最新（不是字符串排序），重启后也从已有目录分配新 generation；磁盘快照与
    buffer 快照分开保存，回合前的未保存 buffer 文本在回滚后留在 buffer 里（仍算未保存），
    不会被写进文件，也不会被旧磁盘快照覆盖。
  - **动作空间 fail-closed（U4）**：`tools/pre-execute` 按真实工具名查 per-agent
    允许集（后注册工具也挡），创建后 visible⊆allowed 子集断言。默认
    `EIKONAL_AGENT_TRUST=trusted`；`guarded` 把 `lisp-eval` 路由到 child
    （结果 `:guarded t`），`eval-batch` 拒绝，live load/compile 每次审批、会话
    grant 不生效。
  - **image 测试**：`run-test {mode:"image"}` 先通过记录过的 `load-system` 装
    `eikonal.test`（generation/checkpoint 可见），再在 image 内跑 `run-all`，返回
    计数、失败名和有界输出（不再把 382 行通过行塞进工具结果）。
  - **评测（AE1）**：`make agent-eval` 跑手动 tool-level suite（36 项：
    query/edit/recovery/session/image；image 组含 frame-eval、source-save-load、
    compile-load、snapshot-png、structural-load-refused、replace-form-loads-only-form、
    read-file-disk/disk-stale/outside-refused、snapshot-outside-refused、
    frame-eval-timeout、run-test-image），不进 `make test`；没有 model 数据，
    model-level 未做。`make headless-image-tools` 另跑无桥探针（36 项检查）。
  - **模式是部署级**：一个工作目录一棵树，改环境变量对已经装好的树不生效——要关掉 agent、
    等树回收或显式拆树之后重新装树。模式不是沙箱：harness 自带的 `bash` / `read` /
    `write` 仍在，写边界仍是沙箱与审批。
  - 默认档里的缓冲区写工具是 `editor-act {op:"edit"}`（审批 `:never`）与
    `editor-act {op:"call-command"}`（按命令元数据放行：`:agent-callable` / `:approval`，
    未声明即拒绝）；`lisp-eval` / `lisp-load`（含 compile-file、compile-load）免审批，
    `lisp-compile` 默认逐次审批、可授予会话级 grant；`revert-buffer` 始终逐次。
    `run-test` / `run-audit` / `lisp-build` 也免逐次审批（2026-12-10；trusted 部署，
    run-test 的 child/image 两种 mode）；它们不是只读工具，run-test 的 image 模式仍受
    运行时写闸 `EIKONAL_AGENT_RUNTIME_WRITE` 约束，run-audit 和 lisp-build 只在 child
    里跑；guarded 部署仍逐次问。
- 会话按 harness session id 续聊；空闲树可回收；关会话时拆 agent；回合在后台线程跑，
  0.3 秒轮询落盘行；看门狗检测停滞。

## 6. 按键

| 按键 | 作用 |
| :--- | :--- |
| `C-x e` | 开关编辑区（收着时字进输入框） |
| `C-x ←` / `C-x →` | 焦点在聊天时切上一条/下一条对话；在编辑区时切上一个/下一个缓冲区 |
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
| `C-x l` | 一次性整页窗口列出本工作区的全部对话（以及别的工作区正在跑的对话）；↑↓ 选，`RET` 切过去，`q`/`Esc` 关闭并销毁 |
| `C-c C-u` / `C-c C-n` / `C-c C-e` | 上翻 / 下翻 / 回到底部 |
| `C-c C-c` | 打断回合 |
| `C-,` | 把编辑区光标（或选区）的位置和原文引用到输入框 |
| `M-x chat-copy-markdown` | 把整段会话按 Markdown 复制到 kill ring（未绑定按键；`C-c C-m` 现绑 `lisp-compile-defun`） |
| `C-s` / `C-r` | 增量搜索 |
| `Escape` | 取消选区 / 回输入框 |

## 7. 已知边界

- 长会话**首帧**仍是线性的（800 条 / 96 万字约 0.8–0.9 秒，1600 条约 1.5 秒）；
  收尾追加已增量：同一视图第二次重画约 10–55ms，追加一条约 25–70ms；滚动仍是
  整块重画（CG3.2 起只有 record 路径；MND 页滚动 p95 70–102ms、735KB 页 46–68ms，
  见 git 历史）。
  基准见 [`dev/tools/bench-chat-layout.lisp`](../dev/tools/bench-chat-layout.lisp)。
- 折叠/选择已统一到节点坐标 `(消息下标 . 偏移)`；旧的半整数屏幕行已删（见 §3.1）。
- 关会话时真拆 agent、空闲回收有手动入口；后台线程的生命周期仍在打磨。
- 聊天输入框的整段替换走 document 写路径；命令外的直接编辑由 document 自己开事务。

## 8. 输入法手工验证

IME 目前只做手工验证（`check-ime-composition` 探针已不在仓库里）；按下面步骤验（本机已装 fcitx5）：

1. `fcitx5 -d`（或桌面环境自带的 fcitx5）；`fcitx5-remote` 应返回状态。
2. `./run.sh`，`C-M-R` 聚焦聊天输入框。
3. 切到拼音，输入 `nihao`：候选窗应贴着输入光标，组合串在输入框里带下划线，
   `空格` 上屏后正文变成「你好」；`Esc` 取消组合不应留下字符。
4. 同一个流程在编辑区再验一次；`C-M-y` 可把系统剪贴板的纯文本粘回。

> 2026-10-26 在 Xvfb + fcitx5 上试过：`XIM_SERVERS` 已注册为 fcitx（并强制
> `--enable=pinyin`、Ctrl+Space 切换），当时的 SDL2 后端仍收到字面 `nihaospace`。这是 Xvfb/
> 该 SDL2 构建的环境限制；用户在真实桌面确认 fcitx 可用，真键盘按可用处理。
> 组合态管线（preedit 下划线与 2px 光标）没有自动探针；原 `check-ime` / `check-ime-composition` 均已退役。

## 9. 相关文档

- 聊天视图迁移设计（归档）：迁移设计稿
- [architecture.md](architecture.md)：聊天在整体架构中的位置
- README.md：当前缺口
- ../dev/checks/：核心数据完整性检查（聊天 UI 不在其中）
