# climacs-2 本地进度日志

> 最后更新：2026-10-19
> 基线版本：Second-Climacs `6cf7c3d` / McCLIM `9448ae2` / esclados `61e2698`
> 已本地提交（未 push）：Second-Climacs `cf29b91` `141b326`；McCLIM `94f1cd1` `38a4d2b`；esclados `d944e88`
> 环境：SBCL 2.6.0.debian，`DISPLAY=:0`（8192x2304，约 175 DPI），McCLIM 的 SDL2 软件渲染后端
>
> 2026-09-23 起本树做过一次**大幅精简**：Common Lisp 语言支持、文件 I/O、8 个
> vendored 项目等已删除，全仓旧名统一为 `eikonal`。下面「当前状态」各节
> （§0–§7、§9）已按精简后的树重写；§8 的变更记录按日期保留，早于该日的条目
> 描述的是精简前的状态。

## 0. 一句话状态

核心编辑器（纯文本、语言中立）在本地 McCLIM fork 上**已经可用**：能构建、能开窗、能打字、光标位置正确、按键不重复不错位、按键重绘不再是整屏。
目标收敛为四类对象——**文本、富文本、图片、公式**——都能作为 Lisp 对象经 McCLIM
presentation 展示；编辑器能力只留打字与光标、命令与键绑定、多窗口/分区/标签栏。
文件读写做了，两种外部表示按后缀分派：纯文本（UTF-8）与 `.eik`（eikonal 文档 —— 一个
**页面**，写成一个可运行的 Lisp 形式，载入它就是跑它，得到页面对象）。
Common Lisp 语言支持（分析器、CL 视图、缩进）后来整体从树里**删掉**了（2026-09-23），
「Lisp 编辑」那一摊随之作废；扩展入口 `eikonal.extensions` 保留为空壳，以后加回语言
支持时从那里进。

## 1. 目标与边界

- 目标：在本地 McCLIM（SDL2 fork）上把编辑器跑成"真的能编辑东西"的样子。
- 架构决定（2026-09-20）：**核心语言中立**。核心不加载任何语法分析器；每种语言（包括 Common Lisp）都是平权的扩展，通过统一入口进入。
  理由：Lisp 专属代码此前被核心依赖，导致"核心必须带着一个半成品 Lisp 实现"；而 Lisp 编辑能力实际并未完成，反而拖住了核心。
- 文件读写（2026-09-29）：两种外部表示**按后缀分派** —— 纯文本（UTF-8）与 `.eik`
  （eikonal 文档）。`.eik` 是**一个页面，写成一个可运行的 Lisp 形式**：
  `(eikonal.base:document "文本" :line (eikonal.math:make-math-formula '(= x 1)))` ——
  头是构造函数 `DOCUMENT`，行内对象写成**它自己的构造函数名（带包名）加参数**（由 CL
  标准的 `make-load-form` 给出），载入就是跑它、Lisp 自己求值，跑完得到页面对象。
  自己写而不引 cl-store 那一类持久化库：要人看得懂、能 diff、AI 能 `cat`，也能直接
  `load`，而本机 quicklisp 里没有那些库、装它们要拉整套发行版，且 `code/` 现在不依赖
  任何 quicklisp 系统。格式与编解码在
  `code/base/file-io.lisp`，路径那一层在 `code/gui/mcclim-esa/files.lisp`。

## 2. 当前验证到的状态

| 能力 | 状态 | 证据 |
|---|---|---|
| 核心构建 + 加载 | ✅ `=== BUILD-OK ===` / `=== CORE-IS-LANGUAGE-NEUTRAL ===` | `./run.sh` |
| 扩展可选加载 | ✅ `=== EXTENSIONS-LOADED ===` | `EIKONAL_EXTENSIONS=1 ./run.sh` |
| 核心不含任何语言扩展 | ✅ 语言支持已整体从树里删掉（见 §0），扩展入口是空壳 | `./run.sh` 的 `CORE-IS-LANGUAGE-NEUTRAL` 断言 |
| 开窗 + 渲染 | ✅ SDL2 窗口出现，文字/光标正常 | `dev/snapshots/` 里的窗口截图 |
| 窗口位置（屏幕坐标） | ✅ 记住上次退出时窗口在屏幕上的位置，下次启动开回原处（客户端坐标；用户 2026-10-16 要的「以后启动的时候，面板放现在这个位置」）：状态目录里 `window-position.lisp`（`EIKONAL_STATE_DIR` 或 `~/.eikonal.d/`，与 `chats.lisp` 同处），原子替换；窗口每次被搬动由 SDL2 的 `WINDOW-CONFIGURATION-EVENT` 记下，拖动按秒节流、退出兜底；恢复先把位置交给 frame 几何槽让窗口显示时就靠近，显示出来后精确摆一次（见 §8 2026-10-16） | 真窗口实测（`EIKONAL_RUN=1 EIKONAL_CHAT=0 EIKONAL_STATE_DIR=/tmp/…`，用 xwininfo 量客户端坐标：种 `(1018,548)` → 正好落在 `(1018,548)`，再种一次仍不动；`(2000,900)` → `(2000,900)`；无文件时首次落盘）；见 §8 2026-10-16（窗口位置） |
| 输入正确性 | ✅ 编辑键（Return/Backspace/Tab）、Shift 字符、Shift 下的非 ASCII 字符（中文全角括号）、字符不重复、`C-Space`、四个方向键（左右按 item，上下按**显示行**：`(:left)`/`(:right)`/`(:up)`/`(:down)`） | `dev/audits/check-keybindings.lisp`、`dev/audits/check-soft-wrap.lisp` |
| 光标几何 | ✅ 列位置按实际字宽、光标块高度按 ascent/descent 减去上下各收进的一小档（上 10% / 下 5%）；光标画成 Emacs 那种**实心方块**（box cursor，一个字符格宽、反白字迹、淡一档的蓝），不是细竖条 | `dev/audits/check-variable-text-layout.lisp`、`dev/audits/check-cursor.lisp`；见 §8 2026-10-13（光标改成 Emacs 实心方块）与 2026-10-19（收矮一档、颜色淡一档） |
| 按键重绘性能 | ✅ 纯文本视图按行指纹局部重绘；SDL2 只提交变更矩形 | `view/fundamental/view.lisp` 注释中的实测数字 |
| 不等宽 / 不等高文本 | ✅ fundamental 视图按行实测宽高、每行一个 text style、列→x 实测、命中测试/滚动走布局协议（8 项断言 + 真实窗口各一次） | `dev/audits/check-variable-text-layout.lisp`、`dev/repl/check-live-layout.lisp`；见 §6.2 |
| 富文本（一行内混排 + 行内对象） | ✅ decorations 属性 span + segment 布局 + 行内对象协议（图片/公式的机制）；断言全过，真实窗口验证 | `dev/audits/check-rich-text.lisp`、`dev/repl/check-live-rich-text.lisp`；见 §6.3 与 `documentation/rich-text.md` |
| 标签栏（浏览器式标签） | ⛔ **已去掉**（2026-10-09）：曾经是窗口顶部一行可点标签，现在缓冲名由底部 info 那条 mode line 承担（Emacs 惯例），切缓冲区走 `C-x b`（TAB 补全、空输入回上一个缓冲区）/ `C-M-N` / `C-M-W` / `C-x C-f` / `C-M-O`；窗格类、绘制、点击区间与只测标签栏的探针都删了 | 见 §8 2026-10-09；历史记录见 §8 2026-09-25 与 2026-09-24 |
| 窗口分区（分/合） | ⚠ 分区本身落点正确（左右分 `(572 0 496 1192)` + `(1092 0 496 1192)`、两块同 x/同宽；上下分上边 29、底 1192；收成一块回基线），但 **`test-split-layout.lisp` 现在 12/18**：红的是 6 条「基线与分区后逐项相等」，根因是**菜单栏**（它第一次命令之后才长出 29 像素，基线量在它长出来之前；改动前后一样红，见 §8 2026-10-09） | `dev/repl/test-split-layout.lisp`；见 §8 2026-09-24 会话 9 与 2026-10-09 |
| 模式（mode） | ✅ 模式 = 命令表 + 每缓冲区状态 + 编辑器变量 + 视图工厂；切模式换视图与命令表，未设模式时老行为逐字节不变；模式状态在缓冲区上（一个缓冲区切模式不动别的）；`M-x Set mode` 作用于当前窗格上显示的缓冲区；66 项断言全过（含真按键） | `dev/repl/test-modes.lisp`（66/66）；见 §4 与 §8 2026-09-24 会话 10 |
| 对象（目录与文件） | ✅ 磁盘上的一条路径（目录或文件）加一个名字，按路径去重，能取所在目录、列各级祖先目录；每个对象可展示为一个标签页（只记路径，目录不列不读） | `dev/audits/check-chat.lisp`（对象那 12 项）；见 §8 2026-09-29 末 |
| 文件读写 | ✅ 两种外部表示按后缀分派：纯文本（UTF-8）与 `.eik`（一个页面，写成可运行的 Lisp 形式 —— 头是构造函数 `DOCUMENT`，行内对象写成带包名的构造函数名加参数，由 `MAKE-LOAD-FORM` 给出）；载入就是跑它、返回页面对象；`C-x C-f` / `C-x C-s` / `C-x C-w` / `C-M-O`；「改没改」拿现在的页面形式与上次读写盘时那份比 | `dev/audits/check-file-io.lisp`（41/41）；见 §8 2026-09-29 收尾与「.eik 改成可运行的页面」 |
| 聊天（会话与后端协议） | ✅ 语言中立的会话模型（消息、锚点目录、后端、状态）与后端协议；同一个锚点取**最近登记的当前会话**（开新对话后旧会话留在表里、照常落盘），文件对象的锚点继承**最靠根**的已有会话祖先（没有就取它自己的目录）；随回合附带「当前页面正文」并与上一段去重；自带不发请求的假后端；一次失败的回合只记成一条 `:error` 消息 | `dev/audits/check-chat.lisp`（71/71） |
| 开新对话（M-x / `C-x n`） | ✅ 为当前标签页的锚点目录再开一条干净会话：面板清空、模型侧上下文从头开始，旧会话不删（照常落盘）；上一回合还在跑时拒绝（提示等它答完）；旧会话的后端在这里释放（dsh 的 agent 摘掉，共享的树不拆） | `dev/audits/check-chat.lisp`、`dev/audits/check-chat-store.lisp`、`dev/audits/check-chat-harness.lisp`、`dev/audits/check-extended-command.lisp`；见 §8 2026-10-10（开新对话） |
| 输入框历史（上下键翻） | ✅ 输入框里按上/下像 bash/readline 那样翻**这条会话里已经发出去的用户消息**（会话落盘，所以跨编辑器重启保留）：从正在编辑的那行按上先把它记成 draft、再跳到最新那条；逐条往前，到最旧那条停住；按下逐条回来，过了最新那条恢复 draft（一个字不改）；翻之前那一行若改过，改动写回**工作副本**（翻回去还看得见改过的样子），而会话里真正的用户消息一字不动；空历史什么都不做；发送成功与换会话时复位 | `dev/audits/check-chat-history.lisp`（43/43）；见 §8 2026-10-09（输入框上下键翻历史） |
| 输出面板光标（上下走 / Tab 翻折叠框） | ✅ 焦点能从输入框交到**对话区**（点对话区、`C-c C-p`，或输入框里 `Shift-Tab`）：对话区**正文的字上**画一块与输入框同款的**实心方块**（一个字宽、块里的字反白、与编辑区光标同一个蓝；2026-10-19 之前是一根 3 像素竖条，用户当天要「和输入框一致」），`↑` / `↓` 在消息与展开的正文里**逐行**走（保留目标列）、`←` / `→` 在行内**按字**走，走到项尾 / 行尾跨到下一项 / 下一行，点哪一行哪个字就停在哪个字上；光标压在折叠框上时 `Tab` 展开 / 收起那一项（串展开后停在某条成员上只翻那一条，与鼠标点它一致）；`Escape` 回输入框，焦点在面板上时普通字符不会悄悄进输入框，输入框/编辑区那块文本光标同时灭掉。**移动光标只重画方块那一块**（删旧记录、画新记录、只重放旧新两块矩形；160 条回答的会话里一步 3ms，整段重放 36ms），不整段重放。面板没有缓冲区，所以锚的是**项的身份 + 项内第几行 + 行内第几个字**（项区间在每次重画时由 `CHAT-DRAW-TRANSCRIPT-ITEMS` 记下，行与字宽从这一项的输出记录里反查，走 McCLIM 的 `POSITION-FROM-TEXT-INDEX` / `TEXT-INDEX-FROM-POSITION`），不靠文本 point | `dev/repl/probe-chat-transcript-cursor.lisp`（35 项：焦点 / 命令表 / 方块像素与宽度 / 字反白 / 移动后旧方块无残留 / 按行移动 / Tab 展开收起 / Escape 回去）、`dev/repl/probe-chat-cursor-speed.lisp`（5 项：走一步 ~3ms，整段重放 ~36ms，命令循环不再自动重放）；见 §8 2026-10-19（输出面板光标）、2026-10-19（面板光标改成与输入框一致的实心方块）与 2026-10-19（面板光标移动不再整段重放） |
| 输入框高度固定 | ✅ 输入框卡片（`chat-composer-pane`）的高度**永远是 `*CHAT-INPUT-HEIGHT*`**（三行正文 + 上下各 8 像素留白），输入区 scroller 永远是它减 18；窗口拉高 / 压矮时只有对话区跟着变长变短。做法是给卡片加一条 `compose-space`，只钉高度、宽度的 min/max 仍照 SPACING-PANE 算（子 scroller 的 `max-height` 是 `+FILL+`，不钉的话 vrack 会把多出来的高度也分给输入框） | `dev/repl/probe-chat-input-height.lisp`（12/12，离屏：默认 / +500 / -400 / 拉回默认，卡片与输入区高度始终 126 / 108）；另 `probe-input-border` 56/56、`probe-panel-look` 11/11；见 §8 2026-10-19（输入框高度固定） |
| 输入框边界与正文对齐 | ✅ 卡片的左右两条竖边与对话正文的**页区**边界重合：左边 16，右边 16 + 墨余量 8 = 24（`+CHAT-COMPOSER-RIGHT-INSET+`）。原来卡片两边都缩 16，右边比正文页区多探出 8 像素；现在卡片外沿正好压住页区两条竖边，里面的输入区按左右各 1 像素边框内缩 | `dev/repl/probe-input-border.lisp`（56/56，空着 / 有字 / 发出后 / 再打字 / C-x e 窄面板 / 收尾，每一帧都量卡片外沿 == 页区边界）；见 §8 2026-10-19（输入框边界与正文页区对齐） |
| 会话落盘 + 回合停滞看门狗 | ✅ 会话写进状态目录的 `chats.lisp`（默认 `~/.eikonal.d/`，可由 `EIKONAL_STATE_DIR` 改；审计与探针都指到临时目录）：Lisp 可读数据、原子替换（临时文件 + rename）、一把 bt 锁、回合内 0.5 秒节流；**没有任何已登记会话时绝不写**；**每条消息正文落盘截到 16K 字符并接一个明确标记（内存里的会话一个字不截）**；坏记录跳过时会 warning（说清第几条、哪个锚点）；以 `:running` 落盘的会话恢复成 `:idle` 并补一条「被打断」说明；回合连着 `*chat-turn-stall-seconds*`（默认 300）秒没有新消息就写说明、并把跑回合那个线程的栈 dump 到状态目录，同一段停滞只 dump 一次 | `dev/audits/check-chat-store.lisp`（45/45）、`dev/audits/check-chat-stall.lisp`（16/16）；见 §8 2026-10-09（会话落盘 + 看门狗）与 §8 2026-10-09（长消息略缩 + 落盘上限） |
| 正式回答整段、之间全折 + 过程内容合并（语言中立判断） | ✅ **助手写的正文一律整段铺开**（正式回答＝助手那步没有工具调用的 `:text`，`FINAL-P`；**中间叙述**＝同一对 role/kind 但显式 `FINAL-P NIL` —— 用户 2026-10-13 明确要「中间叙述不折叠」，那是模型写给用户看的说明）；**你的消息与模型提问照旧显示**；其余（思考 / 工具调用 / 工具结果 / **报错** / 打断 / 系统消息）**一律折**（2026-10-12 起报错也折，整块含报错就画红；普通过程串是**折叠灰** `+CHAT-FOLD-INK+`，2026-10-15 从 CLIM 的 `+GRAY+` 加深成自定的 0.50）；**助手两次写话之间的过程内容并成一个折叠块**（`CHAT-TRANSCRIPT-ITEMS` 切项：相邻的要折项并成一项 —— 助手正文把串截断；`CHAT-PROCESS-GROUP-SUMMARY` 报总账「已完成 / 已思考 · N 次工具调用 · N 条消息 · N 个 subagent」，只报非零的计数，状态词照 dsh web 的 turn-process 标题（2026-10-17 加））；**一条过程行照 dsh web 的工具行画**：一行是「[图标] 标题 · 一句总结」——行首图标 2026-10-17 起是照 dsh web 那套 SVG **画**的 16×16 线稿（方框边长取正文字号 26，见 `code/gui/mcclim-esa/chat-icons.lisp`：放大镜/子午线地球/文档框/方框 `>_`/铅笔/井号/清单/问号/四角星/原子），不再用单个字符顶替，且方框在**整行高**里居中（2026-10-19；之前按基线算，图标偏上 5~10 像素）（那句总结＝正文**第一句**，`CHAT-SUMMARY-PREVIEW`；**显示多长由面板宽度按像素定** —— 本机预览不按字数截断，用户 2026-10-16 要的，见 §8 2026-10-16；模型那侧另有 system prompt 要求**第一句先给总结**，见 §8 2026-10-15），展开的串里每条前面也画「[图标] 标题」（`CHAT-MESSAGE-DISPLAY-CATEGORY` / `-TITLE`：搜索 / 读取 / 终端 / 编辑 / 代码 / 认不出的圆点，标题按工具名给 Bash / 读取 / 编辑……）；**整串展开后里面每条各是一个自己的折叠行**（行级 DisclosureRow，2026-10-13 起：点总账那行翻整串、点某条成员只翻那一条，命中取最里层）；**回合跑着时本回合的过程行一概不折、收尾那一下才并成最终那一条**（2026-10-15 起照 DSH 默认：可折要求回合已收尾；**更早那些回合照旧并串** —— 跑着时把整段历史都拆成单项会让一次重画从 0.3 秒涨到 2 秒以上，见 §8 2026-10-15「回车之后卡顿」；模型正在生成的思考另有固定一行的实时框，见下一行）；**折叠行与助手正文（中间叙述 / 正式回答）之间、以及你发的那条之前空一行**（2026-10-16 起：折叠行彼此之间那道缝来自折叠行自己的上边距，而折叠行下面紧接正文时没有缝；同日又要「我输入的内容前面也要空一行」，见 §8 2026-10-16；**2026-10-17 起回合收尾那段（正式回答 / 出错 / 打断说明）前面也一律空一行** —— 上一项是中间叙述时同样空，见 §8 2026-10-17）；规则在 `EIKONAL.CHAT`（`code/chat/fold.lisp`），状态与点击在 `code/gui/mcclim-esa/chat.lisp` | `dev/audits/check-chat-fold.lisp`（62/62）、`dev/audits/check-chat-reasoning.lisp`（23/23）、`dev/repl/probe-chat-panel.lisp`（offscreen **140/140**；状态线跟对话区那 1 像素重叠随上下留白一起消失，见 §8 2026-10-17）、`dev/audits/check-chat-icons.lisp`（10/10，逐档离屏渲染点阵）、`dev/repl/probe-chat-icons.lisp`（面板上的图标样张，留 PPM 给人看）；见 §8 2026-10-12（正式回答之间全折）、2026-10-13（中间叙述不折）、2026-10-13（过程行按 web 的图标＋标题）、2026-10-13（过程行的行级展开）、2026-10-15（折叠策略与图标照 DSH 默认）、2026-10-15（折叠行显示正文第一句、右边留白）与 2026-10-15（回车之后卡顿） |
| 思考实时一行滚动（流式） | ✅ 模型**正在生成**的思考由 dsh 的 `agent/assistant-stream` 分片折进会话的实时槽，面板画一行「⚛ 思考（实时） · 最新那一行」：**不画框、只占一行**（2026-10-16 去掉边框、标题与内容并成一行，见 §8 2026-10-16；2026-10-13 起内容只留最新那一行，原来固定 6 行看尾部、中间还试过整段铺开，都作废），槽变了只局部重画那一条记录（那口钟 0.25 秒看一次），**不整段重放**；那一步一落盘就清空、换成正式那条「思考」消息（跑着时它折成自己那一行，收尾后才并进过程总账） | `dev/audits/check-chat-live-reasoning.lisp`（13/13）、`dev/repl/probe-live-reasoning.lisp`（16/16，真窗口）；见 §8 2026-10-12 与 2026-10-13（实时框收成一行）、2026-10-16（不画框） |
| 请求级失败的说明（`turn/end` 为 `:error`） | ✅ 收尾说明里带上 dsh 记的**出错代码与消息**（`EMPTY_RESPONSE` / `TRANSPORT` / `RATE_LIMIT` / `CONTEXT_WINDOW_EXCEEDED` …），不再只剩「（收尾原因：error）」；「收尾了但没有正文」与「整回合没有任何产出」两条兜底都带；退化收尾（`EMPTY_RESPONSE`）由 dsh 自动重试，面板最后拿到的是正式回答 | `dev/audits/check-chat-empty-reply.lisp`（33/33）；见 §8 2026-10-13（`:error` 收尾带出错代码） |
| 助手回答的富文本（本机 Markdown） | ✅ 模型回答里的常见 Markdown 在**本机**解析成块与行内 run，按富文本画（加粗／斜体／代码／删除线／链接、标题、列表、引用、分隔线、围栏代码；**围栏代码块 2026-10-17 起画成一整张浅灰卡片**：0.92 的 banner + 语言标签 + 小一档的代码字；**表格**认成 `:TABLE` 块后画成表头加粗、竖线 `│`、表头横线、表头 0.95 浅灰底、圆角 8 的 0.78 灰外框、单元格左右各 8 像素内边距的对齐表，单元格里的行内 run（粗体 / 行内代码 / 链接）也保留（2026-10-17）；**列表 / 引用的长条目有悬挂缩进**，引用整块左边是一条连续竖线，见 §8 2026-10-17「列表/引用悬挂缩进」）；**标题（大字）走粗体黑体**（`:HEI` 族 → 系统里的 Noto Sans CJK SC **Bold**，正文不受影响），字体的粗来自真正的 Bold 字重，不再叠画合成；**字号按 dsh web 的比例 H1…H6 = 39/35/33/26/26/26，Markdown 里没写空行时上下各补一档空行**（2026-10-17）（见 §8 2026-10-13「字体层加 FreeType：标题用上真粗体」；再早的「标题再加重」已作废）；**不请云端模型转**，只对助手的正常回答这么做 | `dev/audits/check-chat-markdown.lisp`（27/27）、`dev/audits/check-chat-heading-font.lisp`（21/21）、`dev/repl/probe-heading-bold.lisp`（5/5，真窗口）；见 §8 2026-10-10（本机 Markdown 渲染）与 §8 2026-10-13（字体层加 FreeType） |
| 正文字体（中英文同一套） | ✅ 正文（编辑器、聊天、迷你缓冲）的 `:FIX` 映射到系统里的 **`Noto Sans Mono CJK SC`**（黑体，思源黑体同款设计）：拉丁**半宽**、汉字全宽（34 号下 17 / 34），等宽网格不破；`:ROMAN` / `:BOLD` 都指到它（Regular / Bold，`.ttc` 脸 7）。Noto 是 CFF 的 `.ttc`、zpb-ttf 打不开，走字体层的 FreeType 表（`*FREETYPE-FAMILIES/FACES*`）；它没有的图标字符（⚛ ⌕ ❯ ✎ ✦）与 emoji 由一条新的**「FreeType 主字体缺字 → zpb-ttf 退回」**交给 DejaVu Sans Mono 画。**斜体仍是 DejaVu Oblique**（Noto CJK 没有斜体那张脸），其中的汉字照旧由 FreeType 逐字退回（Noto Sans CJK SC Regular，脸 2）补。助手回答的标题另走 `:HEI`（同一份的 Bold），不受影响。**要重启 eikonal 才生效** | `dev/audits/check-body-font.lisp`（30/30）、`dev/audits/check-chat-heading-font.lisp`（21/21）；见 §8 2026-10-16（中文字体改成 Noto，英文字体一起换） |
| 每条消息自己的耗时 | ⚠ 后端仍把每条自己的耗时算好记在消息上（工具从调用到结果、思考那一步的生成时间；见 `dev/audits/check-chat-harness.lisp`），但**折叠行不再画**它（2026-10-15 起照 DSH 默认：单行没有耗时，用时在回合那一级的状态行） | `dev/audits/check-chat-fold.lisp`、`dev/audits/check-chat-store.lisp`、`dev/audits/check-chat-harness.lisp`；见 §8 2026-10-10（每条消息自己的耗时）与 §8 2026-10-15（照 DSH 默认去掉单行耗时） |
| C-c C-c 打断回合 | ✅ 正在跑的回合可以按 `C-c C-c`（命令 `com-chat-interrupt`，M-x 里叫 "Interrupt the running turn"）请求打断：后端接 `CHAT-BACKEND-INTERRUPT`，dsh 落到 `AGENT-CANCEL (:kind :user)`；跑着时底下那行状态写「打断中……」，收尾落一条 `:interrupt` 说明「这一回合被打断了。」；空闲时不打扰后端，下一个回合开始清掉记号 | `dev/audits/check-chat-interrupt.lisp`（18/18）、`dev/audits/check-chat-harness.lisp`（38/38）、`dev/repl/probe-chat-panel.lisp`（138/138）；见 §8 2026-10-10（C-c C-c 打断） |
| 聊天面板（界面） | ✅ **开窗默认只显示聊天面板**（整幅窗口就是对话与输入框；顶部那条浏览器式标签栏已去掉，缓冲区名只在底部那条 mode line 上。**注意**：菜单栏其实还留着 —— `(:menu-bar ...)` 删了但 McCLIM 默认 T，见 §8 2026-10-09），`C-x e` 把右侧编辑区开出来/收回去 —— 收着时字直接进输入框，开着时面板回到窗口左侧、与文本编辑并排（Trae solo 的构型），不开新窗口；面板永远显示**当前缓冲区**的那条会话（切缓冲区即换），`C-M-O` 打开目录/文件；面板下头是**输入框** —— 一块真文本窗格加自己的缓冲区（`chat-input-mode` 给出命令表），点它就直接写、光标/退格/移动/多行走编辑器现成那套命令，回车发出、`Escape` 交回编辑器；随回合带给模型的正文只有**当前页面**那一块（输入框自己不算页面），且只在它跟盘上那份不一样时（没落盘、或改了没保存）；回合在**别的线程**上跑，等回答时编辑器不冻；模型的思考过程与**很长的消息**画成**略缩框**（**只有正式回答整段铺开，两个回答之间的东西并成一个折叠框**，口径与「图标 + 标题」看上面「正式回答整段、之间全折」那一行；点框展开、再点收回，**一串展开后里面每条也能单独点开**，`C-x t` 全部展开/收起；框里含报错就画红；**单条出错行前面一个红点 + 红字「处理失败：」**（2026-10-17，照 dsh web 的 turnErrorRow / message.turnProcess.failed）；**打断说明的标签写「已停止：」**（照 dsh 的 message.stopped））；**折叠行与助手正文（中间叙述 / 正式回答）之间、你发的那条之前、以及回合收尾那段之前空一行**（用户 2026-10-16 两次、2026-10-17 又一次要的，见 §8 2026-10-16 与 §8 2026-10-17）；**显示区域（对话区）离面板四边都留一档：左 16、右 16（另加一档墨余量）、上下也各 16**（左右是用户 2026-10-16 要的；上下 2026-10-17 照 dsh web 滚动区补的，见 §8 2026-10-17，走窗格的 `TEXT-MARGINS`：左 **16**、右 **16 + 8**、上 **16**、下 **16**；右边那 8 是 `+CHAT-TRANSCRIPT-RIGHT-INK-SLACK+` —— CLIM 逐输出记录换行时一行里多段 run（行内代码/链接）的墨会探出页区右沿约 8 像素，加在右边把它吃掉，**可见的右边界仍与左边一样是 16**；当日先定 16、因为 16 时汉字的墨会探出字距顶到右沿而加到 32，随后用户要「离左右两边边界的空白宽度减半」又改回 16，再后来「正式回答撞右边」才发现真正的原因是多段 run 的换行外溢，见 §8 2026-10-16 两条）；**助手写的正文（正式回答与中间叙述）都不带「dsh：」前缀**，直接铺正文（用户 2026-10-15 要的，见 §8 2026-10-15「助手写的正文都不带 dsh：前缀」）；**你自己发的那条靠右画、发送时间只写 `HH:MM` 跟在正文下面**（不写「你」，用户 2026-10-16 要的）、**正文字重与别的消息一样（不是粗体**，用户 2026-10-16 要的「字体不用黑体」）、**整块填一层淡蓝底色、不画边框**（用户 2026-10-16 先要「我输入的内容用浅蓝色框住」，2026-10-18 又明确「只要填充不要边框」；填充色 0.93/0.96/1.00，圆角 20（2026-10-17 照 dsh web 的 `--dsw-radius-xl:20px` 从 16 改）、左右各留 14（同日从 12 改）、最大宽度 82%（同日从 85% 改）；**填充是一条自己的顶层输出记录**，画在正文之前，这样滚动/重放后还能画回来 —— 原来直接画在镜像上的那几像素不进输出历史、一滚就没，是 2026-10-16「没有蓝色框」的根因，见 §8 2026-10-16）；**输出框（对话区）最下面一行**是状态（跑着是「深度求索中，用时 N 秒」+ 左边一只蓝色鲸鱼图标；**跑完照 dsh 统计显示 `N步 · 速度 tok/s · 总 token · 缓存命中N% · 上下文% · 结束 HH:MM`**（2026-10-18；**字号按当下的页区宽度挑**：面板铺满整幅时 22pt（正文 26 的 12/14，照 dsh web 的统计行；2026-10-19 用户报 16pt 太小），编辑区开着、面板 560 时退到 16/14（见 `CHAT-STATUS-STATS-STYLE`）；有统计时不显示发送箭头，避免折行；上下文的分子取最后一次请求的 prompt 侧 token、封顶 100%，2026-10-19；窗口取**整个会话**最后一条 `request/context`，不是只在本回合里找，2026-10-19）；**还没有回合数据时显示灰色操作提示「Enter 发送 · C-c C-c 打断」**，提示末尾有一个蓝色 `↑` 发送按钮（点它执行和回车同一个 COM-CHAT-SEND，2026-10-17）；**输入框空着时有一行灰色占位提示「发消息…」**（2026-10-17，见 §8）；**输入框外面包了一张圆角 16 卡片：左右 16 / 24（右边多 8 是正文页区的墨余量，卡片竖边与正文页区对齐）、上下 8 像素留白 + 1 像素 0.76 灰边（直边是 composer 留白环上的两个填充圆角矩形，四角另按设备像素用中点圆弧补画、并输入窗格重绘收尾再补一遍：四边与四角都整整一像素、0.76 灰，打字/发送/滚动都不消失；矩形从 composer 自己的留白算，上沿外扩 2 像素让开反白光标块，布局落定后再排一次重绘；2026-10-19）+ 底部三道 0.90/0.92/0.94 阴影线；状态行与输入框之间那条 2 像素灰线已去掉（2026-10-18）；卡片总高 126，输入区 108（`*CHAT-INPUT-HEIGHT*` 含卡片那 18 像素，否则 vrack 会裁掉卡片底边）**（2026-10-17，照 dsh web 的 composer，见 §8）；**滚动归属**是在底部跟底、翻上去守住位置，状态行右端另有 `↓` 回到底部（2026-10-17，见 §8） | `dev/repl/probe-chat-panel.lisp`（138/138，合成按键；去掉分隔线后删了 3 条分隔线断言）+ `dev/repl/probe-panel-look.lisp`（11/11，上下留白、第一项/蓝框不裁、空输入框占位提示、输入卡片留白/边框）+ `dev/repl/probe-input-border.lisp`（56/56（0.625 / 1.0 两种缩放），空着 / 有字 / 发出后 / 再打字 / C-x e 窄面板 / 收尾，四条边各恰好一条、四个圆角都有实灰）+ `dev/repl/probe-chat-scroll.lisp`（12/12，滚动归属：翻上去守住、在底部跟底、提交后恢复跟随、状态行 `↓` 回到底部）；见 §8 2026-10-08 之十三、§8 2026-10-09（长消息略缩 + 落盘上限）与 §8 2026-10-17（对话区上下也留一档、滚动归属） |
| dsh 后端（同进程） | ✅ 加载 `eikonal.chat.harness` 后，聊天由隔壁的 dsh 回答：一个工作目录一棵树、一次对话一个 agent、一回合的记录翻成聊天消息；模型侧用脚本化 adapter 顶替 | `dev/audits/check-chat-harness.lisp`（38/38）；见 §8 2026-09-29 |
| 常驻 REPL 调试通道 | ✅ 从 `dev/repl/` 起停、收发正常（`(+ 1 2)` → `3`） | `dev/repl/` |

## 3. 相对上游的本地改动（精简前的记录）

### 3.1 主体（eikonal）

构建与外观：

| 文件 | 改动 |
|---|---|
| `code/gui/mcclim-esa/base/text-pane.lisp` | 新增唯一字号开关 `*font-size*`（按设备像素；此显示器 ~175 DPI；取 26，对齐旁边那份 Emacs 的 JetBrains Mono——像素字号 26、字格 16×35） |
| `code/gui/mcclim-esa/gui.lisp` | 窗口 1600x1300；状态栏/迷你缓冲高度由字号推导；scratch buffer 改用 `fundamental-syntax:view`；scroller 给具体高度（SDL2 后端把 `+FILL+` 当 10^18 像素，`MAKE-IMAGE` 会拒） |
| `code/gui/mcclim-esa/view/fundamental/view.lisp` | 光标块用 ascent/descent；列→x 用实际绘制宽度；新增**行指纹增量重绘**（`replay-output-record` 只重画指纹变化的行） |
| `code/gui/mcclim-esa/view/fundamental/packages.lisp` | 导出 `display-lines`（CLIM 原生增量重绘路径，尚未接线，见 §5） |

输入与命令：

| 文件 | 改动 |
|---|---|
| `code/gui/mcclim-esa/base/motion-table.lisp` | `C-Space` 绑成 `(:space :control)`（带命令修饰键时 SDL2 不发 text input，事件只有键名 `:SPACE`）；两处 lambda list 默认值 `buffer` → `'buffer`；补左右方向键 `(:left)`/`(:right)` → `com-backward-item`/`com-forward-item`（见 §8 2026-10-08 之十一） |

扩展拆分（2026-09-20）：核心去掉对 CL 分析器与 CL 视图的依赖，`packages.lisp` 只留
语言中立的系统名。这条路上的 CL 侧文件（`view/common-lisp/*`、CL 命令表、调试表里的
`com-print-expression-tree`）后来随语言支持整体删除，改动记录见 §8。

新增文件（未纳入 git）：

| 文件 | 作用 |
|---|---|
| `eikonal.extensions.asd` | **扩展唯一入口**，含"新增一种语言"的约定 |
| `run.sh` / `run.lisp` | 构建入口：默认只建核心并断言 `CORE-IS-LANGUAGE-NEUTRAL`；`EIKONAL_EXTENSIONS=1` 才加载扩展；`EIKONAL_RUN=1` 开窗 |
| `documentation/local-progress.md` | 本文件 |
| `documentation/local-changes/*.patch` | 三个仓库本地改动的快照（见 §3.4） |

### 3.2 McCLIM（本地 fork：14 个提交 + 工作区 15 处改动）

> **2026-10-07 更新**：这个 fork 已移出本仓，成独立仓
> [physcrf/mcclim](https://github.com/physcrf/mcclim)（本地按 `local-projects/mcclim/`
> 检出）；移出时那份 git 元数据（当时叫 `.git-local`）已经没有 `objects/`、`refs/`，
> 下面这段「14 个提交」是当时的历史记录，新仓是从工作树起的快照提交。见 §8。

这个 checkout **没有 remote**，14 个提交就是本地历史（不是上游 master）。最近几条：

```
9448ae2 text: larger default font sizes
da63e48 panes: flat light theme, flat scroll bars, larger default fonts
449b1a9 Add Climacs, an Emacs-like editor for the SDL2 fork
70200dd Fix the SDL2 loop robustness and the full system load
0a293b4 Examples: tolerate a missing default frame icon
```

工作区未提交的部分：

| 文件 | 改动 | 为什么 |
|---|---|---|
| `backends/sdl2/keyboard.lisp` | 新增 `*key-name->character*`（`:return/:backspace/:tab/:delete`）与 `key-produces-text-p` | 这些编辑键 SDL2 不发 textinput，事件没字符就永远匹配不上 `(#\Return)` 这类字符手势；而可打印键又必须避免 keydown 与 textinput 双重派发（否则每个字符插入两次） |
| `backends/sdl2/medium-sw.lisp` | 逐像素 `mem-ref` 改每行一次 `memcpy`；新增 `update-window-surface-region` 用 `SDL_UpdateWindowSurfaceRects` 只提交变更矩形 | 原来每次 present 推整窗 ~8 MB、9.5 ms，且跑在派发按键的同一个 SDL2 线程上 |
| `silex/drawing/medium.lisp` | 给 `basic-medium` 补一个不画东西的 `medium-draw-polygon*` 主体方法 | 它此前没有 primary method，SW 后端重绘 scroller 时任何线/矩形/椭圆都 `NO-PRIMARY-METHOD-ERROR`（从该方法内部再画会无限递归，所以故意 no-op） |
| `toolkits/clim/extended-input/gestures.lisp` | 事件带字符时匹配前清掉 shift 位 | 否则 `#\A`、`#\!`、`#\(` 这类 shift 字符一个命令都匹配不上 |
| `Applications/Climacs/*`（10 个文件，删除） | 删掉 McCLIM 自带的（第一代）Climacs 应用 | 与主体重名，容易混淆；它也不在本地的运行路径上 |
| `extensions/fonts/mcclim-native-ttf.lisp` | `make-glyph-pixarray` 里加**逐字符字体回退**：主字体没有这个码位就问第二个字体（默认 AR PL SungtiL GB，纯 .ttf，西文与汉字都有），两边各按自己的 units/em 换算缩放 | DejaVu 一个汉字都没有，而 `zpb-ttf:find-glyph` 对没有的码位一律回字形 0，也就是 .notdef 空框；于是界面上每个汉字都是方框（见 §8 2026-09-29） |
| `extensions/fonts/mcclim-native-ttf.lisp` | 老退回旁边新增 `*freetype-fallback-font-source*`（`(路径 . 脸序号)`）：zpb-ttf 打不开的字体（Noto CJK 那类 CFF `.ttc`）也能当逐字退回 | 把正文的汉字从宋体换成 Noto Sans CJK 黑体，而它是 `.ttc`/CFF、zpb-ttf 打不开（见 §8 2026-10-16） |
| `extensions/fonts/freetype-font.lisp` | 新增 `freetype-font-has-char-p` 与 `font-generate-glyph` 的 `:around` 方法（`cached-truetype-font`）：主字体没有的字形，若 `*freetype-fallback-font-source*` 指到的 FreeType 脸有，就用它在该字号画；两边都没有才退回老路 | 同上一行：正文缺字改由 Noto Sans CJK SC 画（见 §8 2026-10-16） |
| `extensions/fonts/freetype-font.lisp` | **反向**那条：新增 `*truetype-fallback-font-pathname*`（一个 zpb-ttf 的 `.ttf`）与 `font-generate-glyph` 的 `:around` 方法（`freetype-font`）：当**主字体本身**是 FreeType 脸、又没有这个字形时，用该文件在该字号画 | 正文换成 Noto Sans Mono CJK 后，它没有面板那几个图标字符（⚛ ⌕ ❯ ✎ ✦）与 emoji，退回 DejaVu Sans Mono（见 §8 2026-10-16「英文字体一起换」） |
| `extensions/fonts/truetype-package.lisp` | 导出 `*freetype-fallback-font-source*`、`*truetype-fallback-font-pathname*`、`freetype-font-has-char-p` | eikonal 侧要设置这两个开关（见 §8 2026-10-16） |

### 3.3 esclados（工作区 4 个文件）

| 文件 | 改动 |
|---|---|
| `command-table-manipulation/command-table-manipulation.lisp` | `:escape` → `#\escape`（McCLIM 只接受字符，关键字会被 `ADD-KEYSTROKE-TO-COMMAND-TABLE` 拒） |
| `event-handling/event-handling.lisp` | `convert-to-gesture` 增加键名→字符回退（`*key-name->character*` 的第二份，供 esclados 自己的输入层用）；`:space` 故意不在表里 |
| `minibuffer/minibuffer-pane.lisp` | `compose-space` 不再硬编码 100px，改为尊重 pane 的 `:height`（否则迷你缓冲下方永远空一条） |
| `command-processing/packages.lisp` | 导出 `command-for-unbound-gestures`（2026-09-29 加）。它的文档字符串早就写着「子类该实现它」，上游只是忘了导出；不导出就得用 `::` 去实现那个方法 |

### 3.4 提交与改动快照

三个仓库的这组改动都已在**本地提交**（没有 push，远端未变）：

| 仓库 | 提交 | 主题 |
|---|---|---|
| Second-Climacs | `cf29b91` | GUI: make typing, the cursor and redraw correct at a usable font size |
| Second-Climacs | `141b326` | Make the core language-neutral and let Common Lisp enter as an extension |
| McCLIM | `94f1cd1` | Remove the bundled Climacs application |
| McCLIM | `38a4d2b` | Fix typing, input gestures and software rendering for the SDL2 port |
| esclados | `d944e88` | Adapt to the SDL2 input layer and let the minibuffer honour :HEIGHT |

> **2026-10-07 更新**：McCLIM 那一份已移出为独立仓并推送（见 §8），本表记的是当时
> 并入在本仓里的状态；esclados 仍在 `esclados/` 随本仓走。

之后本仓库还有几个本地提交（同样没有 push）：`09c6e32` 只留富文本框架、`684db62`
把数学例子移出默认扩展集、`fde6838` 修框架审计的断言数、`d917ecb` repaint 之后重画、
`cf671bc` 记录关不掉的窗口的根因。

`documentation/local-changes/` 下保留了从基线版本出发的 diff 快照，便于在别的
checkout 上 `git apply` 复现：

```
second-climacs.patch   629 行（13 个已跟踪文件）
mcclim.patch          2433 行（含删除 Applications/Climacs 的 2185 行）
esclados.patch          92 行（3 个文件）
```

重新生成：`git -C <repo> diff <基线> > .../local-changes/<repo>.patch`。
**注意**：这些 patch 只含已跟踪文件的改动；主体的 `run.sh`、`run.lisp`、
`eikonal.extensions.asd` 是后续提交里的新增文件，不在 patch 里。

仓库之外的东西：`_eikonal-fasl/`（编译缓存）与 `system-index.txt`（ASDF 系统索引）。
`clouseau-stub/`（clouseau 依赖的本地替身）已随精简删除。

## 4. 扩展机制：以后怎么加一门语言

核心**没有**视图注册表，也**没有**默认的模式对象：开缓冲区时直接实例化 fundamental 视图，
`buffer-mode` 是 NIL 就等于「fundamental 行为」（命令表 `fundamental-table`、视图纯文本）。

现在的模式系统按 Emacs / Lem 的分工做成了三层：

* **major mode**：`DEFINE-MODE` 定义，决定视图、基础命令表和变量默认值；一个缓冲区一个。
* **minor mode**：`DEFINE-MINOR-MODE` 定义，只叠命令表和钩子，不换视图；一个缓冲区可以
  开任意多个，`DEFINE-GLOBAL-MINOR-MODE` 定义的则对所有缓冲区生效。
* **钩子**：`DEFINE-HOOK` / `ADD-HOOK` / `RUN-HOOK`；`DEFINE-MODE` 默认给
  `<名字>-HOOK`，`SET-BUFFER-MODE` 换模式时跑，参数是缓冲区。`ADD-HOOK :BUFFER` 挂
  缓冲区局部层，语义同 Emacs（局部表里有 `T` 才连全局一起跑）。

加一门语言 = 写一个**模式 + 文件类型关联**，四步：

1. 定义模式自己的命令表：`(eikonal.clim:define-command-table 名字 :inherit-from
   (eikonal.clim.view.fundamental:fundamental-table))` —— 继承 fundamental-table 是为了
   基本编辑键仍然有效；然后在里面 `define-command` 并 `set-key`。
2. 登记模式：
   ```lisp
   (eikonal.base:define-mode 我的模式
       (:description "…"
        :parent 某个父模式            ; 可选，变量沿这条链继承
        :variables ((缩进宽度 4))     ; 可选
        :command-table '那张表        ; 可选，**指称**（符号/字符串/表对象）
        :hook 我的模式-hook           ; 可选，不给就是 我的模式-hook
        :view-maker #'造视图)         ; 可选，一个参数的函数（缓冲区 → 视图）
     ;; 这里给这张表绑按键
     )
   ```
   视图工厂返回 `eikonal.syntax.fundamental:view` 的子类实例（富文本/公式的机制就在那
   个视图上，见 §6.3 与 `documentation/rich-text.md`）。
3. 把后缀/文件名/shebang 关联到模式（可选）：
   ```lisp
   (eikonal.base:define-file-type ("foo" "bar") 我的模式)
   (eikonal.base:define-file-association ("Makefile") 我的模式)
   (eikonal.base:define-interpreter-mode ("mylang") 我的模式)
   ```
   打开文件时 `MAKE-FILE-BUFFER` 调 `FIND-MODE-FOR-PATHNAME`，匹配顺序是
   **显式 `-*- mode: … -*-` → 目录级 `.eikonal-modes` → 精确文件名 → shebang → 后缀**。
   项目目录还可以放一份 `.eikonal-modes` 覆盖全局关联（最近的目录先赢）：
   ```lisp
   (:file-types (("foo" . 我的模式))
    :file-names (("Makefile" . 我的模式))
    :interpreters (("mylang" . 我的模式))
    :mode 兜底模式)
   ```
   文件按数据读（`*read-eval*` 关掉，符号读成 keyword 再按名字 `FIND-MODE`），
   坏掉的配置只 warning 并忽略。
4. 在扩展清单里声明（这样 `M-x`/审计/用户都能枚举到它）：
   ```lisp
   (eikonal.base:define-extension "mylang"
       :description "…"
       :systems ("eikonal.mylang")
       :modes (我的模式)
       :file-types ("foo" "bar"))
   ```
   然后把系统加进 `eikonal.extensions` 的 `*KNOWN-EXTENSIONS*`，或直接
   `(eikonal.extensions:load-extension "mylang")`。清单只登记元数据；加载仍然走 ASDF。
   扩展系统也可以在加载时自己调 `DEFINE-EXTENSION`（同一个宏），这样不必改中央表；
   `*KNOWN-EXTENSIONS*` 的作用是让**还没加载**的系统也能被枚举到。
   加载后可以 `DISABLE-EXTENSION` / `ENABLE-EXTENSION` / `UNLOAD-EXTENSION`：
   禁用后 `LOAD-EXTENSION` 拒绝再加载；ASDF 没有 unload，已进镜像的代码仍在，
   真正卸载要重启。

命令的来源也进注册表：内部命令都走 `EIKONAL.CLIM.BASE:DEFINE-COMMAND` 包装，
`COMMAND-SOURCE` / `COMMAND-SOURCE-STRING` 能回答“这条命令从哪个文件来”；直接用
CLIM 宏定义的三方命令没有来源，返回 NIL。

切模式用 `M-x Set mode`（`com-set-mode`），它会换掉显示这个缓冲区的每个窗格上的视图，
并保持标签表不变；minor mode 用 `M-x Toggle minor mode` 开关。命令表是**叠**出来的：
局部 minor 优先于 major，major 优先于 global minor（见 GUI 的
`EFFECTIVE-COMMAND-TABLE`）。缓冲区局部变量用
`(setf (eikonal.base:editor-variable 缓冲区 名字) 值)`，查找顺序是**缓冲区 → major
mode（沿父链）→ 局部 minor（最近开的优先）→ global minor → 全局表 → 调用方给的默认值**。

Common Lisp 原来走的是另一条路（分析器在 `eikonal.syntax.common.lisp`，GUI 侧是
`eikonal.clim.common.lisp.view`），**没有任何特殊待遇**；这套东西后来整体从树里
删掉了（见 §0），所以扩展入口现在只带清单、没有默认语言 —— 加回语言支持时就按
上面四步走。

**还没做**：完整 `dir-locals` 的变量/求值（现在只做模式关联）、卸载已加载的**代码**
（ASDF 没有 unload；现在只有禁用/半套卸载，重启才干净）、扩展清单的自动扫描/包管理器
（现在是 `code/extensions/registry.lisp` 里的一张表）。

## 5. 怎么构建 / 运行 / 调试

```sh
# 核心：构建 + 加载校验（不开窗）
cd eikonal && ./run.sh

# 核心 + 扩展清单（清单默认不加载 math/rich-text；用 load-extension 按需加载）
EIKONAL_EXTENSIONS=1 ./run.sh

# 开窗
EIKONAL_RUN=1 ./run.sh
EIKONAL_EXTENSIONS=1 EIKONAL_RUN=1 ./run.sh

# 常驻 REPL：一边跑编辑器一边查（沙箱里拿不到 TTY，走命名管道）
cd dev/repl
./climacs-repl-up.sh
echo '(start-climacs)' | ./repl-send.sh _climacs-repl.fifo _climacs-repl.out
./repl-eval.sh climacs-tools.lisp        # 注入调试工具（先做括号配平检查）
echo '(sb-ext:exit)'   | ./repl-send.sh _climacs-repl.fifo _climacs-repl.out

# 只加载、不开窗的能力审计（结论以 @@@ 行打印）
cd ../audits
sbcl --non-interactive --load check-rich-text-framework.lisp
```

所有脚本都自己做 ASDF 重定向（fasl 进 `_eikonal-fasl/`），因为沙箱不允许写
`~/.cache/common-lisp`。

## 6. 已知缺口

### 6.1 通用（与语言无关）

- 没有 query-replace / 正则搜索（只有字面量增量搜索 `C-s`/`C-r`）。
- CLIM 原生增量重绘（`display-lines` + `updating-output`）已写好但未接线：
  `gui.lisp` 保持 `:display-time nil` 且关掉 output recording，实际生效的是
  `view/fundamental/view.lisp` 里的行指纹方案（该文件 `gui.lisp:66-77` 有 NOTE 说明还差哪两件事）。
  （撤销/重做 2026-10-08 做掉了，见 §6.5；`C-x b` 也做掉了，见 §6.6。）

### 6.2 文本度量模型：每行实测（2026-09-20 实现，不等宽 / 不等高）

**这一节在 2026-09-20 之后变了**：原来布局是"一个字符宽度 × 一个行高"的固定网格，
现在 fundamental 视图按行实测。下面先写现在的状态，再写仍然缺什么。

现在有的（`view/fundamental/view.lisp` 的 layout engine + `base/climacs-clim-view.lisp`
的布局协议）：

- **每行一个 text style**：`CLIM-BASE:VIEW-TEXT-STYLE`（默认是 pane 的样式），
  `FUNDAMENTAL-VIEW` 额外接受 `TEXT-STYLE-FUNCTION`，扩展不用写子类就能给某些行
  不同的字体/字号；改了之后调用 `INVALIDATE-LAYOUT` 重新度量。
- **每行实测宽高**：`line-metrics` 存该行的 style / width / ascent / descent；
  `metric-tops` 是累计的 y，所以某一行可以是 40 号、下一行 26 号。
- **列 -> x 是量出来的**：`column-x-of` 用该行自己的样式量前缀宽度（`stream-string-width`），
  比例字体不再按"列 × 单字符宽"漂移；`column-at-x-of` 用二分 + 实测宽度反查，
  指针点击落在正确的列上。
- **几何协议**：`view-line-top/-height/-width`、`view-layout-height/-width`、
  `view-line-at-y`、`view-column-x/-at-x`、`view-position-at-pixel`
  （`base/climacs-clim-view.lisp`，默认方法仍是网格）。
  `cursor-visibility.lisp` 的 `viewport-area`/`scroll-to` 与 `motion-table.lisp` 的
  指针命令都改走这个协议，不再自己除 `text-style-width/height`。
- **重绘**：`replay-output-record` 用行顶/行高定位、逐行擦除；指纹 = **行顶 + 行高 +
  布局 key（内容与装饰）+ 光标**，所以「指纹没变」等价于「屏幕上的像素还对」——
  某行高度变了，它下面每一行的行顶都跟着变、指纹就变，必然重画
  （`painted-heights` + `repaint-rest` 是同一件事的兜底）。某行按新 key 重新量出来、
  行高和量过的表不一致时，`line-layout-for` 会从那一行起作废重来，保证「擦的框」
  和「画的框」是同一个（详见 `documentation/rich-text.md` §7）。这一轮改成**三段式**：
  先量完所有可见行的布局（量行会作废下方的行顶），再擦「新框 ∪ 上次画的旧框」
  （行会上下来回挪），最后从下往上画脏行**以及被擦到的行**（否则越界的框会把上一行
  切成只剩上半截）。「擦的框和画的框是同一个」还有**后端那一半**：`medium-clear-area`
  必须按 sheet 坐标擦、不能拿 sheet 坐标当设备坐标用——见 §8 2026-09-24。

实测（`dev/audits/check-variable-text-layout.lisp`，RasterImage 后端 +
真 TTF，8 项断言全过；行 1 = 40 号 `:fix`，行 2 = 26 号 `:sans-serif`）：

```
行高 = (14.78 32.85 21.35)        行顶 = (0 14.78 47.64)
bounding-rectangle* = 68 x 68.99
比例字体行：列 1 的 x = 16，列 10 的 x = 64（网格假设会是 160）
命中 (5, 行 1 中间) = (1 0)
墨迹 y 跨度：26 号 = 6 px，40 号 = 20 px
```

真实窗口里也验证过（`dev/repl/check-live-layout.lisp`）：1600x1300 的
SDL2 窗口里 `view-line-top/height`、`view-layout-height/width`、`position-at-pixel`
都对；把某一行的样式改成 40 号并 `invalidate-layout` 后总高从 151.33 变 167.63，
走一遍真实 `update-view` 重绘没有报错。

**CJK 已经不是方框（2026-09-29 修，见 §8）**：原来 McCLIM 的字体族映射是硬编码的
（`extensions/fonts/fontconfig.lisp` 的 `default-font/family-map`：只有
`:fix`/`:serif`/`:sans-serif` × 4 个 face → cl-dejavu 的 DejaVu TTF），**没有逐字符
字体回退**，实测 `中` 在三种族下宽度恒为 11、位图是一个空心方框（.notdef）。现在
`make-glyph-pixarray` 对主字体没有的字符会去问第二个字体（默认
`/usr/share/fonts/truetype/arphic-gbsn00lp/gbsn00lp.ttf`，纯 .ttf，西文与汉字都有），
两边各按自己的 units/em 换算。**字体族映射本身没动**：显式写
`(make-text-style "AR PL UMing CN" :roman 26)` 仍然报错，那要另做 fontconfig 那一层。

仍然缺的：

- **首次布局要遍历全部行**：`bounding-rectangle*` 需要总高/最宽，所以第一次会把
  每一行量一遍并把它们拉进 analyzer 的 prefix；之后靠缓存。
- 底层字体度量的实测数字（同一份脚本）：`:fix` 是真等宽（26 号下 `M`=`i`=11），
  `:serif`/`:sans-serif` 是比例字体（serif 26：`MMMM`=76、`iiii`=24），加粗会改宽度
  （sans-serif 26：roman `M`=16 / bold `M`=18），行高随字号变（18/26/31 →
  14.78/21.35/25.46）。所以"每行实测"是必须的，而不是可选优化。

### 6.3 富文本框架：decorations + 行内对象（2026-09-20 实现）

**范围（2026-09-20 明确）**：这里只做**框架**——属性、行内对象、几何协议、折行。
具体实现（LaTeX / 任何标记语言的解析、特定图片格式、CM 字形保真、具体语言的模式）
**不属于框架**，以后作为扩展进入：框架已经留好接口（见 `rich-text.md` §3 的扩展点清单、
§5 的"不在框架范围内"）。已经接进来的公式扩展只当例子看。

**架构说明单独写在 `documentation/rich-text.md`**，这里只记状态：

- 属性（`:text-style` / `:ink` / 其他）挂在缓冲区之外，按 `(行, 列)` 区间存
  （`code/base/decorations.lisp`，`standard-buffer` 混入 `decorated-buffer-mixin`）；
  一行之内的多种样式因此成立，属性变化只让受影响的行重新度量。
- 行内对象协议在 `code/gui/mcclim-esa/base/inline-object.lisp`：
  `inline-object-p` / `inline-object-metrics` / `draw-inline-object`；
  **CLIM pattern（图片）开箱即用**，`make-box-object` 供临时对象使用；
  非字符且非对象的 item 按打印形式当文本画（整数 42 → "42"，不再报错）。
- 一行现在被切成 segment（`:text` 同属性一段 / `:object` 一个 item），
  行盒取各段最大 ascent/descent，段内每个 item 的 x 偏移预计算。
- 验证：`dev/audits/check-rich-text.lisp` 11 项断言全过
  （一行 4 段、加粗段 advance 17 vs 默认 8、对象占 1 列 30px、命中左右半、行内对象
  画了 609 个红像素、bounding 92x32.85）；真实窗口里也验证过
  （`dev/repl/check-live-rich-text.lisp`）。
- **属性会跟着编辑移动**：`adjust-decorations-for-insertion` / `-deletion`（行内单 item）
  与 `adjust-decorations-for-line-split` / `-join`（换行被插入/删除时，下面所有行一起挪，
  跨断点的 span 连成一段），`com-insert-item` / `com-open-line` / `com-delete` 接线；
  21 项断言全过（`check-decoration-editing.lisp`）。
  未接线：一次删多个 item 的单位（词/句/C-k/区域）与粘贴复制的属性。
- 属性表里 `:text-style` / `:ink` / `:background-ink` 三种都会画（底色先填后写文字）。
- **公式（例子，不是框架的一部分）**：扩展 `eikonal.math`
  （`code/extensions/math/`，核心不依赖它），
  把 `typesetting` 的 TeX 盒变成行内对象 —— 度量用盒的 width/height/depth，
  绘制用 CLIM 遍历盒树；10 项断言全过（`check-formula-inline.lisp`）：
  x² 占 20.4×17.3 像素、分数有 13.7 像素 depth 把行撑到 35.86、命中落在公式列、
  公式盒内有墨迹。字形来自系统字体（版面是 TeX 的，字形不是 CM），cmex 尺寸变体和
  LaTeX 解析还没做。
- **软换行**：一行比窗格宽时折成多个显示行（`row`），按视口宽度折、优先在空白处断、
  超宽 item 独占一行；光标/命中先定行再定列（协议新增 `VIEW-POSITION-PIXELS`），
  行高是各行之和、layout 宽度不再超过窗格（横向滚动条因此没用了）。12 项断言全过
  （`check-soft-wrap.lisp`），真实窗口 1600px 里 281 个字符折成 3 行
  （wrap 宽度 1588，行宽 1568/1568/1360，行高 90.8）。
  折行宽度是**视图属性**（`view-wrap-width`），由 `update-view` 在重绘时从 pane 视口取，
  所以命令线程不会去读 pane（读 pane 会在 SDL2 后端上撞线程问题，见下）。
- 还没做：多 item 单位与粘贴的属性迁移、decoration 变化的失效粒度偏粗（整屏重画）、
  折行的开关/边距与按显示行的上下移动、复制粘贴带属性、公式字形保真/LaTeX 解析、
  CJK 回退。详见 `rich-text.md` §7。

### 6.4 聊天的缺口（2026-09-29 实现，界面与后端都已跑通）

- **回合已经是后台线程（2026-09-29 改面板时一并做的）**：`CHAT-BEGIN-TURN` 记下用户那条
  并立刻重画，`CHAT-FINISH-TURN` 交给另一个线程跑完再重画。**思考与回答都有实时分片**
  （2026-10-19）：dsh 的 `agent/assistant-stream` 每来一片就 emit 一次，`:reasoning-delta`
  与 `:text-delta` 分别折进会话的实时思考/回答槽，面板画一行「思考（实时） / 回答（实时）」
  （见 §8 2026-10-19）。轮询那条路（0.3 秒）负责把**已落盘**的整步记录逐条交给面板；
  所以实时行是「最新一行」，正式回答仍在那一步落盘后整段出现 —— 不是把整段正文逐字铺在
  对话里。
- **汉字能显示也能输入了（2026-09-29）**：渲染见 §6.2；输入走
  `COMMAND-FOR-UNBOUND-GESTURES`（见 §8 2026-09-29 最后一节），编辑区与聊天输入框
  都收得下（输入框 2026-09-30 起就是一块普通缓冲区，两处走的是同一条路）。
  **没验的是输入法那一段**：合成按键能证明「一个汉字手势会变成插入那个字」，但真键盘上
  还取决于输入法把候选字交给 SDL2 的 textinput 事件。
- **滚动归属（2026-10-17 修）**：读者在底部时新消息跟到新底部；翻上去看历史时保持原位，不被新消息拽回底部；发出自己那条后恢复跟随；回到底部放在状态行右端的 `↓`（不是 dsh web 那个浮动圆钮，动作相同）。
- **对话面板只在内容变时重画**（2026-10-08 之六，见 §8）：以前它每个命令都重放整段对话，
  打字因此变成一键一秒；现在窗格的 `:DISPLAY-TIME` 是 `T`（画一次后落回「不需要重画」），
  刷新都收口在 `REFRESH-CHAT-TRANSCRIPT` 那几处。**代价**是每次刷新仍是整段重放，会话
  特别长（几万字）时那一次会花上一两秒 —— 想再快就得让增量重画在这个端口上能用（实测
  现在那条路画不出新消息）。
- **会话按锚点目录常驻**：一条对话挂在它的锚点目录上（登记表按锚点去重），缓冲区关掉对话
  还在，再开同一个锚点（或它下面、子目录下面的文件）会接回同一条。
- **假后端会顶上**：没加载 `eikonal.chat.harness` 时，默认后端退回 `echo`（面板上写明了
  用的是哪个后端），免得看起来像「模型答了个 echo」。
- 命令里的自由文本用自己读手势那条路（见 §8 2026-09-29）：`ACCEPT` 在迷你缓冲上不可用。
  这既是一个缺口（没有输入编辑的历史、补全），也意味着以后要用 `ACCEPT` 的地方
  得先把 McCLIM/ESCLADOS 那一套修好。聊天输入框也不走它 —— 但它现在是一块普通缓冲区
  （2026-09-30 起），按键照常走命令循环，见下一条。
- **后端接进窗口的开关**（2026-10-08 之三，见 §8）：`EIKONAL_CHAT=1
  EIKONAL_CHAT_PROFILE=standard EIKONAL_RUN=1 ./run.sh` 一条起来；真窗口里跑通 standard 档
  那一回合的证据在 `dev/repl/check-live-chat-harness.lisp`（要凭据与网络）。
- **模型能停下回合问人，面板上问、面板上选（2026-10-08 之四；2026-10-12 改成选择框，
  2026-10-13 起框里第一行就是问题，见 §8）**：
  standard 树挂了 `ask_user_question`；问题（带选项、可多选、也能让人自己写一段）以一条
  `:QUESTION` 消息画在对话面板上，选项接在它下面摆成一个**选择框**（框里第一行是这一问
  的问题、带它的 header；`↑` / `↓` 挪高亮、回车交答案、`Esc` 取消这一问、可多选时空格
  打勾，最后一行「自己写…」回到迷你缓冲写一段；用法提示只留在最下面迷你缓冲那一行）。
  **没有窗口时立刻拒掉**（模型拿到一个工具错误自己接着走）—— 这一条是硬要求：没人接的时候
  干等会把回合永远挂住（第一次真跑 standard 档就是这么卡死的）。

### 6.5 撤销/重做（2026-10-08 实现）

架构与理由写在 `code/base/undo.lisp` 的文件头；这里只记状态与缺口。

**记在哪一层**：Cluffer 的**四个原始编辑**（`insert-item-at-position`、
`delete-item-at-position`、`split-line-at-position`、`join-line`）上挂 `:around`，记下
「怎么倒回去」。打字、`C-d`、`Backspace`、`C-k`、粘贴、大小写变换都只是在这四个之上换
单位（`text.editing` 的 `perform`）或者换命令，所以**新命令不用各自申报怎么撤销**。

- 撤销按时间**倒着**放：放到第 i 条时缓冲区恰好回到「第 i 条刚做完」的那一刻，于是记录
  里存**行号**（不存行对象）。合行会销毁后一行那个对象，存对象的话更早那条「插入」的逆
  操作会落在已经不在缓冲区里的对象上、静默失效 —— `check-undo.lisp` 第 6 节就是这条回归。
- 装饰也进历史，入口是唯一的写口 `(setf decorations)`（`add-decoration` /
  `clear-decorations` / `adjust-decorations-*` 最后都走它）。表不可变，旧表存引用即可。
- **分组 = 一次命令**，边界由 `gui.lisp` 的 `execute-frame-command :around` 给：非打字的
  命令**执行前**先把攒着的打字封口（不然这条命令自己的编辑会并进上一段打字），执行完再把
  这条命令碰过的缓冲区封口。`com-insert-item` 的普通字符**不封口**，于是打一个词再 `C-_`
  撤的是整个词（Emacs 的 amalgamation），上限 `+undo-amalgamation-limit+`（1000 条）。
  `C-_` 自己会先封口，所以打字打到一半按它撤的是刚打的这段。
- **重做就是再倒一次**：撤销期间执行的原始编辑照样被记录，只是进另一个方向的组；重做栈在
  新的编辑落定（组封口）时作废。
- **光标不单独记**：它按行/位置的粘性语义自然跟着回去（撤一次删除，恢复出来的 item 停在
  光标左边）。
- **「改没改」是比出来的**（`buffer-modified-p` 拿当前正文跟落盘那份比）：撤销回到落盘
  那一份时自然又变回「没改」，不需要谁去置位。
- **命令之外不记**：读文件（`read-path-into-buffer` 还会显式 `clear-undo-history`）、
  重画期间分析器/扩展改装饰（`redisplay-frame-panes :around` 把记录关掉）都不进历史。

**按键**：`C-_`、`C-/`、`C-x u` 撤销；`C-?` 重做（Emacs 自己没有默认重做，这个组合取自
undo-fu）。命令是 `global-table` 里的 `com-undo` / `com-redo`（编辑区的 `fundamental-table`
继承它），扩展也可以用 `eikonal.base:undo-once` / `redo-once` 直接驱动。**没进菜单**：菜单栏
2026-10-03 已经去掉了，现在没有可点的菜单。

**验证**：

| 验的是什么 | 怎么验 | 结果 |
|---|---|---|
| 引擎、分组、装饰、行号回归、modified、上限、绑定 | `dev/audits/check-undo.lisp` | 63 项断言全过 |
| 真窗口里按 `C-_`/`C-?`、打字合并、换行断开 | `dev/repl/check-live-undo.lisp`（常驻 REPL） | 15 项全过 |

**仍然缺的**：

- **历史没有长度上限**：组一直攒着（只限制「一组最多多少条」，不限制「一共多少组」）。
  长会话里内存会一直长，将来得给个总量上限或者丢弃最旧的组。
- **不记光标与 mark**（Emacs 的 undo 会恢复 point/mark）：现在只按粘性语义回到附近。
  撤销一个删除时，恢复出来的 item 停在光标**左边**，而 Emacs 会停在它左边那个位置
  （两者在「打字打到一半」这类情形下观感不同）。
- **没有「区域撤销」**（`undo-in-region`）、没有撤销历史落盘。
- `text.editing` 里那个 `operation-history-mixin`（`site.lisp`）**不是**这套东西：它只按
  `perform` 记下调用序列、没有逆操作、而且无上限，本仓库没用它 —— 别把它当成撤销的底座。
- 一次命令里若先删后插同一个位置，逆操作靠断言（`invert-undo-entry` 里那条 `error`）保证
  对得上；真对不上时报错而不是静默改错地方，但还没有「历史与缓冲区脱节」时的恢复路径。

### 6.6 按名字切缓冲区（`C-x b`，2026-10-08 实现）

命令 `com-switch-to-buffer-by-name`（`code/gui/mcclim-esa/buffers.lisp`），三条都是 Emacs
的行为：

- **空输入 = 上一个缓冲区**：frame 上有一张「最近显示过的缓冲区」表（最近的在前），
  `show-buffer` 每次显示都往里挪一条，`other-buffer` 取第一个不是当前那块、又还在标签栏
  里的。于是连按两次 `C-x b` 在最常用的两块之间来回跳。
- **TAB 补全**：候选是全部标签页的名字（聊天输入框那块不算）。规则在 `chat.lisp` 的
  `complete-string` / `longest-common-prefix`：只剩一个候选就整个补上，否则补到最长公共
  前缀；补不动就 BEEP 并把候选列在迷你缓冲上（下次按键重画时擦掉）。大小写敏感。
- **名字不认识就开一块同名的**（Emacs 的 `C-x b 新名字 RET`）：名字撞车由
  `unique-buffer-name` 加 `<2>` 后缀。
- **编辑区收着时会自己开出来**（`set-editor-visible`）：开窗默认只留聊天面板，而 C-x b 的
  意思就是「我要去编辑那块」；它顺带把字从聊天输入框交回编辑器。
- Escape 取消（返回 NIL，与「输入了空串」区分开）。

**读一行那条路（`read-minibuffer-line`）这一轮长出了三样**：`:default`（空输入取默认值）、
`:completions`（TAB 补全）、Escape 取消。它是本树里读自由文本的唯一一条路，所以补全、
默认值、取消三件事对**所有**问文本的命令都生效（`C-x C-f` 那一族问路径时也吃到了取消）。

**仍然缺的**：

- 补全只到最长公共前缀，没有「循环切换候选」、没有模糊/子串匹配（`C-x b` 那一套
  ido/helm 式即时收窄没有）。
- 没有「最近用过的名字」的输入历史（迷你缓冲里按 `M-p` 之类翻上一次输入的东西）。
- 名字是唯一标识：两块缓冲区不能同名（`unique-buffer-name` 自动加后缀），所以没有
  Emacs 那种「同名不同文件」的区分问题。
- 标签切换仍然只有 `C-TAB` / `C-M-N` / `C-x b` 与点标签这几条；没有 `C-x C-b` 那样的
  缓冲区列表。

## 7. 下一步（按性价比）

1. query-replace 与正则搜索。
2. 富文本（见 `rich-text.md` §7）：多 item 单位与粘贴的属性迁移 → decoration 失效
   粒度 → 折行开关（方向键的**按显示行移动**已于 2026-10-09 接上）→ 公式字形保真 /
   LaTeX 解析。
3. 需要语言支持时，按 §4 的三步把语言作为模式加回来；模式层本身还差的
   （minor mode、按文件类型自动选模式、模式 hook）也记在 §4 末尾。
4. 聊天（见 §6.4 与 §8）：会话续聊、树的空闲回收、思考/回答实时分片、关会话时真正拆 agent、
   以及 Markdown / 摘要的渲染缓存都已在 2026-10-19 落地。下一件是**长会话整段重放**（几万字
   时回合收尾那一下 1–2 秒；缓存省掉了重复解析与摘要扫描，但 CLIM 把整段输出记录重画一遍
   这件事还在，增量重画在这个端口上还没打通）。**2026-10-19 跟用户确认：这条留作单独的
   渲染层任务，不在本轮范围。** 回收有手动入口（`M-x` "Reclaim idle agent trees"）。
   汉字输入已经通了。

## 8. 变更记录

### 2026-10-19（dsh 库改名为 eikonal.harness）

按 mcclim / sdl2 的命名方式，把 dsh 这一整套库收进 eikonal 前缀：

- dsh 仓：197 个 `dsh*.asd` 改名为 `eikonal.harness*.asd`；393 个系统名
  `dsh.*` / `dsh` 改为 `eikonal.harness.*` / `eikonal.harness`；386 个包名
  `dsh.*` 改为 `eikonal.harness.*`；源码里的包限定符、字符串包名、测试系统同步。
  目录仍保留 `dsh/`。
- eikonal 后端：`code/chat/dsh/` → `code/chat/harness/`，
  `eikonal.chat.dsh` → `eikonal.chat.harness`，`dsh-chat-backend` →
  `harness-chat-backend`，默认后端名与 `CHAT-BACKEND-LOADED` 显示改为 `harness`。
- 旧会话已全部删除（`~/.eikonal.d/chats.lisp`），所以不再为 `:backend "dsh"` 或旧环境变量
  留兼容别名：`EIKONAL_HARNESS_TREE_IDLE_SECONDS` 是唯一名字。未知后端仍按通用规则退回
  默认后端；`DSH_HOME` 保持上游 dsh 的约定不变。
- 验证：`eikonal.chat.harness` 构建通过；`check-chat-harness` 43/43、
  `check-chat-resume` 18/18、`check-chat-questions` 47/47、`check-chat-stream` 14/14；
  `eikonal.harness` 整棵伞系统 `ql:quickload` 通过；`check-style` 189 文件 0 问题。

### 2026-10-19（线程栈 API 统一到 bordeaux-threads / trivial-backtrace）

看门狗原来直接用 `sb-thread:interrupt-thread` 与 `sb-debug:print-backtrace`，是 eikonal 里
最后一块 SBCL 专有的线程 API：

- [watchdog.lisp](code/chat/watchdog.lisp) 改用 `bt:interrupt-thread`；目标线程里的栈改用
  `trivial-backtrace:print-backtrace-to-stream`。`eikonal.chat.asd` 增加
  `trivial-backtrace` 依赖。
- [run.lisp](run.lisp) 的未处理条件日志改用 `bt:thread-name` / `bt:current-thread` 与
  `trivial-backtrace`；`sb-ext:*invoke-debugger-hook*` 本身没有可移植等价物，保留但显式
  `#+sbcl`。
- `dev/repl/probe-threads.lisp`、`dev/tools/find-spell-ref.lisp` 同步改用 bt /
  trivial-backtrace；两个探针的 `sb-ext:exit` 改成 `uiop:quit`。
- 剩下未统一的 `sb-posix:open /dev/ptmx` 是 PTY 设备测试，不属于线程 API；bordeaux-threads
  不提供 POSIX 封装，仍留在 SBCL 审计里。

验证：`EIKONAL_RUN=0 EIKONAL_CHAT=1 ./run.sh` 通过；`check-chat-stall` **23/23**（含真实
线程栈 dump）；`check-style` 189 个文件 0 问题。

### 2026-10-19（面板光标移动不再整段重放：59ms → 3ms/步）

用户 2026-10-19 报「在面板移动光标的时候卡顿严重」：`CHAT-TRANSCRIPT-MOVE` 每走一步都
`REFRESH-CHAT-TRANSCRIPT`，把整条会话从头重放一遍。会话越长越慢 —— 160 条回答的会话实测
一步 **58.8ms**（整段重放一次 40ms，另加光标换算与滚动），按住方向键就像卡住。

- **只重画光标**（`CHAT-TRANSCRIPT-REDRAW-CURSOR`）：删掉这一帧那条光标记录、在新位置
  画一条，再用 `REPAINT-SHEET` 只重放**旧、新两块矩形**覆盖的输出历史 —— 旧方块靠重放
  底下的正文擦掉（记录已删），新方块盖上去（`STREAM-REPLAY` 只走与矩形相交的几十条记录）。
- 光标记录挂在窗格槽 `CHAT-TRANSCRIPT-CURSOR-OUTPUT-RECORD` 上；整段重放的显示函数开始
  时把它清空（输出历史这时已经清过，旧记录不在里面了）。
- 移动顺序改成先 `CHAT-TRANSCRIPT-SCROLL-CURSOR-INTO-VIEW` 再重画：滚动之后两块矩形仍在
  内容坐标里，`REPAINT-SHEET` 会按当前视口裁。
- 没有旧记录（面板刚聚焦、这一帧还没重画过）或焦点不在面板上时回落整段重放；Tab 展开 /
  收起改的是正文，仍走整段重放；`CHAT-TRANSCRIPT-FOCUS` 换焦点时也仍整帧重画。
- 命令循环不会把这次局部重画抵消：面板虽是 `:DISPLAY-TIME T`，CLIM 在每次重画之后把
  `PANE-NEEDS-REDISPLAY` 清成 NIL（见 FRAMES.LISP 的 `REDISPLAY-FRAME-PANE :AROUND`），
  探针里量过，是 NIL。

验证：`dev/repl/probe-chat-cursor-speed.lisp` **5/5** —— 160 条回答：整段重放 37~41ms，
**一步 ~3ms**（改前 58.8ms，两次复测 3.0 / 3.6ms），往回 ~3ms，`PANE-NEEDS-REDISPLAY` 为 NIL。
`probe-chat-transcript-cursor` 扩到 35 项，新增两条像素检查：往右一步后屏上仍只有一块
方块（624 个深蓝像素，没有旧方块残留）、上移之后旧那一行 0 个深蓝像素；原有检查不回归
（仍只差那条改前就失败的「光标停在折叠框上」）。`check-chat-frame-cleanup` 12/12。

### 2026-10-19（面板光标改成与输入框一致的实心方块）

用户 2026-10-19 要「在输出面板光标也和输入框的一致」：输入框那块是 Emacs 式**实心方块**
（一个字宽、字反白、淡一档的蓝，见 2026-10-13 与 2026-10-19「光标块收矮一档、颜色淡一档」
那两节），面板那根却还是 3 像素宽、上下各收 10% 的圆角竖条。

- **形状**：`CHAT-DRAW-TRANSCRIPT-CURSOR` 改画 `DRAW-RECTANGLE*`（方角、填满），宽取
  **当前字的字符格宽**（`CHAT-TRANSCRIPT-COLUMN-CELL` 量 column 与 column+1 的 x 差），
  行尾取一个空格宽；中文整格、粗体 / 行内代码各按自己那档。
- **上下内缩**换成输入框同一套比例：顶 10%、底 5%（`CARET-BLOCK-INSETS`），不再是上下各 10%。
- **反白**：方块用同一个蓝填满后，把格子里的字照原基线用白字重画一遍 —— text-style 取那条
  run 的，基线 = run 底 − descent（`TEXT-METRICS` 的第 4 个值），与输入框的 `DRAW-CURSOR`
  一样；不然光标落上去那个字就被方块盖没了。
- **光标记录加了类** `CHAT-TRANSCRIPT-CURSOR-RECORD`：反白的字是记录里的一条文本记录，
  收行（`CHAT-TRANSCRIPT-ITEM-LINES`）时必须跳过它，否则那个字会被算成正文，行长度每次
  重画都多一、行尾光标多走一格。
- 老接口不动：`CHAT-TRANSCRIPT-CURSOR-POSITION` / `-COLUMN-POSITION` 仍只回
  `(x y height)`（滚动、Tab、探针都按三个值解构），方块要的值走新加的
  `CHAT-TRANSCRIPT-CURSOR-CELL` / `-COLUMN-CELL`。

验证：`dev/repl/probe-chat-transcript-cursor.lisp` 扩到 33 项，新增「方块宽 = 字宽」
（实测 28/28）与「块里有近白字迹」（182 像素）两条，均过；其余 31 条里 30 条过，**1 条改前
就失败**（「光标停在折叠框上」：把光标放到折叠框的 y 区间里，落回的是框上方那行文本；
同一次改动前的基线跑出来也是这一条失败，与方块无关，这次没动）。无窗审计 `check-chat-fold`
62/62、`check-chat-frame-cleanup` 12/12。

### 2026-10-19（架构收口：会话追加 O(1)、窗口缓存清理、dsh 事件驱动、装树原子化）

按 2026-10-19 的代码结构评估先做一轮低风险收口，不碰渲染层的整段重放：

- **会话消息追加 O(1)**：`chat-session` 加尾指针与条数（`%MESSAGE-TAIL` / `%MESSAGE-COUNT`），
  `CHAT-APPEND` 不再 `NCONC` 走整条链；`CHAT-SESSION-MESSAGE-COUNT` 让界面不必反复
  `LENGTH`。`STORE` 恢复与探针直接 `(SETF %CHAT-MESSAGE-LIST)` 的路径由 `:AFTER` 方法
  同步尾指针/条数（这里踩过一次「第一条被数两次」，审计 `check-chat` 抓到 3 vs 2）。
- **窗口缓存搬进窗格 / frame 槽 + 销毁清理**：折叠区间、项区间、实时行记录、已画条数、
  在跑标记、状态行两个按钮区间这七张按 pane 索引的表，搬进 `CHAT-TRANSCRIPT-PANE` /
  `CHAT-STATUS-PANE` 的槽（窗格死、缓存死）；重画排队、面板锁、实时行上一拍搬进
  `climacs` 的 frame 槽。`DISOWN-FRAME` / `DISABLE-FRAME` 的 `CHAT-FORGET-FRAME` 复位
  这些槽，并摘掉会话→窗口表里指向死窗口的条目。新增
  `dev/audits/check-chat-frame-cleanup.lisp`（12 项）覆盖槽复位与 frame 级清理。
- **dsh 回合改成 `session/event` 驱动**：不再每 0.3 秒轮询并整份复制事件向量；事件只当
  「有变化」信号，按 0.1 秒合并，收尾无条件补一拍。订阅挂不上时保留原轮询回退。
  `session/event` 回调在回合线程上跑，`ON-MESSAGE` 实测交出了回答且收尾不重复。
- **装树原子化**：`ENSURE-DSH-DEPLOYMENT` 的查表 + `BOOT-TREE` 整段拿 backend 锁，消除两个
  会话同时打开同一目录各装一棵树的竞态；新增 `:OPENING` 短引用（`CHAT-BACKEND-OPEN` 在
  `UNWIND-PROTECT` 里放掉），回收线程见到引用不拆。审计加了一项「OPEN 之后引用归零」。
- **dsh 依赖收窄**：`eikonal.chat.harness` 不再依赖整个 `dsh` 伞（伞连 `.../tests` 都列），
  改成按实际引用点名 9 个系统。热 fasl、不开窗实测：`6.49s / 188MB` → `5.5s / 170MB` 左右。
- **构建路径可移植**：`dev/bootstrap.lisp` 的 `*WORKSPACE*` 从 `*CHECKOUT*` 的父目录推导，
  不再写死 `/home/crf/.quicklisp/local-projects/`。
- **CHAT.LISP 拆分**：输入（当前页面正文、读一行、输入框、历史、发送）拆到
  `chat-input.lisp`，状态行拆到 `chat-status.lisp`，命令表/按键拆到 `chat-commands.lisp`，
  窗口销毁清理拆到 `chat-lifecycle.lisp`，用户消息/实时思考/Markdown/代码块/标题渲染拆到
  `chat-render.lisp`；主文件 4335 → **2229** 行。ASDF 顺序为
  chat → chat-render → chat-input → chat-status → chat-commands → chat-lifecycle；主文件
  对后几个文件的前向调用用 `declaim ftype` 声明。真窗探针 `probe-chat-panel.lisp` 复跑
  **140/140**。
- **项级输出记录缓存**：每个项（一条消息或一串过程内容）的整条排版结果缓存成一条输出
  记录；整段重放只把记录按当前 y 挂回去，不再量字/建子记录。键包含项身份、页宽、整串/
  成员展开状态、每条消息的耗时；宽度/折叠/耗时变了就重排。用
  `WITH-OUTPUT-TO-PARENT-RECORD` 在真实流上下文里排版，避免 pristine viewport 把行宽
  算成窗格全宽（踩过一次：右边距顶到窗格沿）；记录挂回时补页区左边距（第二次踩到：
  用户消息 x1=0）。折叠区间按相对 y 存，重放时随记录平移。缓存上限 256 项。
  真窗探针加了两项：长回答命中缓存、再刷新复用同一记录；71 项热缓存 **16ms** /
  清缓存冷重排 **31ms**。
- 相关审计：`check-chat` 72、`check-chat-harness` 43、`check-chat-store` 45、
  `check-chat-frame-cleanup` 12、`check-chat-stream` 14、`check-chat-history` 43、
  `check-chat-resume` 18、`check-chat-render-cache` 7，失败数均为 0。

**还没做**：`CHAT.LISP` 主文件仍有 2229 行（面板/折叠/项循环/光标/刷新还在里面）；
长会话每次刷新仍**整段重放**，现在所有项都复用输出记录（排版不再重做），但每次仍要把
全部记录按 y 重新挂进输出历史；进一步要做可视区渲染/增量历史（见 §7 第 4 条）；
`CHATS.LISP` 仍是全量重写。
按 frame 索引的重画排队 / 面板锁 / 实时行上一拍也已搬进 `climacs` 的 frame 槽；
只剩按会话索引的两张（会话→窗口、last-chat-frame）还是全局。

### 2026-10-19（聊天后端：续聊、空闲回收、关会话真拆 agent、实时回答）

上一轮审计列出的几个缺口一起处理了。核心是**让 dsh 的会话身份跨拆树/重启活下来**：

- **续聊（resume）**：第一次 `CHAT-BACKEND-OPEN` 把 `CREATE-AGENT` 回的 session id 记到聊天
  会话的 `BACKEND-SESSION`（落盘，见 `STORE.LISP` 的 `CHAT-SESSION-PLIST`）。之后再开
  （同一进程里关过、或编辑器重启）先按它 `RESUME-AGENT`，读不回来才新建并换 id；读不回来
  时面板落一条 `:error` 说明，不再出现「面板有旧对话、模型从零开始」的分裂。
- **dsh 驱动补公开门面**：`minimal-driver` 导出 `resolve-config` / `boot-tree` /
  `dispose-tree` / `create-agent` / `resume-agent` / `run-turn` / `turn-transcript`，
  Eikonal 侧不再用 `::`。`CREATE-AGENT` 与 `RESUME-AGENT` 都多回一个**拆解函数**。
- **关会话真拆 agent**：`CHAT-BACKEND-CLOSE` 调那个拆解函数（取消、关会话写句柄、摘注册），
  不再只是从表里丢对象 —— 否则同一个 id 再续会被持久化层以「正被写」拒绝。
- **空闲回收**：一目录一棵树仍然共享，但「没有 agent、空闲够久」的树会被回收线程拆掉
  （默认 30 分钟，`EIKONAL_HARNESS_TREE_IDLE_SECONDS` 可改，0 关自动回收；也有手动入口
  `M-x` "Reclaim idle agent trees"）。再打开同一个目录
  重新装树并按 `BACKEND-SESSION` 续上，对话不丢。
- **实时回答**：`agent/assistant-stream` 的 `:text-delta` 现在也进会话的实时槽，面板那一行
  实时行会在「思考（实时）」与「回答（实时）」之间切换；正式回答仍在那一步落盘后整段出现。
- **修掉的一个 dsh 侧坑**：`agent-factory-resume` 的 setup 返回值会被 `%SETUP-AND-PUBLISH`
  当作提交 thunk 调用；预设 mount 回的是字符串 `"standard"`，于是 resume 在标准树上直接
  以 `TYPE-ERROR` 失败。resume 的 setup 现在显式回 `nil`。
- **渲染缓存**：Markdown 解析结果与折叠行那句本机摘要第一次画时算，之后挂在消息对象上
  复用（不落盘；正文只读，不会失效）。长会话每次收尾都要整段重放，省掉的是同一批消息
  的重复解析与摘要扫描：2000 条 × 2.2KB 的模拟里第一遍 0.54 秒，第二遍 0.00 秒
  （见 `check-chat-render-cache`）。

**验证**：`check-chat-resume` **18/18**（含拆树后重开、关会话后真的关写句柄、空闲回收、读不回的 id）；
`check-chat-harness` **40/40**；`check-chat-live-reasoning` **14/14**（新增 `:text-delta` 两条）；
`check-chat-render-cache` **7/7**（Markdown/摘要缓存的命中、内容、尾部换行与互不串）；
回归 `check-chat` 71 / `check-chat-store` 45 / `check-chat-fold` 62 / `check-chat-status` 21 /
`check-chat-empty-reply` 33，失败均为 0；`EIKONAL_RUN=0 ./run.sh` 仍 `BUILD-OK` +
`CHAT-BACKEND-LOADED: dsh (STANDARD)`。

**真模型也跑了一次**：临时脚本加载 `~/.eikonal.d/config.lisp` 里的凭据，用 standard 树真连
DeepSeek，问「只回 OK」，面板拿到 `"OK"`（`:text`、非 error）。脚本跑完即删，没留下凭据或
会话（home 指到 `/tmp`）。

### 2026-10-19（面板光标能在行内左右走，不再只停在行首）

用户 2026-10-19 接着报「面板光标只能在行首」：上一节那根面板光标锚的是「项 + 项内像素
偏移」，只够上下走，横向永远停在页区左边那条留白里（x≈5）。

- **锚**改成「项 + 第几行 + 行内第几个字」（GUI.LISP 的 `CHAT-TRANSCRIPT-CURSOR-LINE`
  / `-COLUMN` / `-GOAL-COLUMN`）。每次整段重放之后，同一段内容的行 / 列仍然对得上。
- **行与字的位置从输出记录里反查**（`CHAT-TRANSCRIPT-ITEM-LINES`）：拿项区间（每次重画
  由 `CHAT-DRAW-TRANSCRIPT-ITEMS` 记下）去输出历史做一次区域查询 —— 历史是
  `STANDARD-TREE-OUTPUT-HISTORY`，按矩形剪枝；把命中的文本 run
  （`DRAW-TEXT-OUTPUT-RECORD`）按 y 归行、按 x 排序。折叠框 / 代码卡里的文本藏在复合
  记录里，递归收；同一 y 上分开的几条记录（表格一行里的几个单元格）归成一行。
- **字宽不自己猜**：用 McCLIM 内部的 `POSITION-FROM-TEXT-INDEX` /
  `TEXT-INDEX-FROM-POSITION`（选择 / 拖拽用的同一套，按 run 自己的 text-style 逐字量），
  中文全宽、粗体 / 行内代码各按自己那档。光标画在字与字之间（一根 3 像素的蓝竖条）。
- **键**：`←` / `→` 行内按字走，越过行首 / 行尾跨到上一行末尾 / 下一行开头；`↑` / `↓`
  按行走并保留目标列（行长不够先夹到行尾，再往下还回那一列）；鼠标点哪一行哪个字，光标
  就停在哪个字上。上下落在一行上时跳过前导空白（右对齐的用户消息），左右仍可走进那段
  空白。
- 顺带修一个收集器 bug：递归收 run 时把列表**按值**传下去，递归里的 `PUSH` 改的是各自
  的局部绑定，外层永远是空的；改成共享一个 CONS 单元。

验证：`dev/repl/probe-chat-transcript-cursor.lisp`（**31/31**，离屏真窗口：焦点 / 命令表 /
光标块灭、面板里数到深蓝竖条、`x` 落在正文第一个字上、右 / 左各走一个字（列 ±1、x 跟着
变）、上下与命令、Tab 展开收起、Escape 回去、点一行中间落在点中的字上）；原有
`probe-chat-panel` 不回归。

### 2026-10-19（输入框边界与正文页区对齐）

用户 2026-10-19 要「输入框的边界和面板文字的边界对齐」。

输入卡片的左边距是 16，和对话页区左沿一样；右边原来也按 16 缩，可对话页区的右沿是
16 + `+CHAT-TRANSCRIPT-RIGHT-INK-SLACK+`（8）—— 那一档是给多段 run 的墨外溢留的。
于是卡片的右边界比正文页区多探出 8 像素。

改法：新增 `+CHAT-COMPOSER-RIGHT-INSET+` = 16 + 8 = 24，卡片的 `allocate-space` /
`compose-space` / 边框与圆角的设备矩形 / 底部阴影线都改用它；左边仍是 16。卡片的外沿
现在正好压住正文页区的两条竖边，里面的输入区按左右各 1 像素边框内缩。高度那三条约束
不变（见同一天的「输入框高度不随窗口拉伸」）。

验证：`probe-input-border` 扩到 56/56（每抓一帧都断言卡片外沿 == 页区边界）；
`probe-chat-input-height` 12/12、`probe-panel-look` 11/11、`probe-chat-panel` 137/137、
`probe-chat-transcript-cursor` 26/26 不回归。

### 2026-10-19（输入框高度不随窗口拉伸）

用户 2026-10-19 要「让输入框的高度不随着窗口拉伸而变化」。

聊天面板是一条 vrack（对话区 scroller / 状态行 / 输入卡片）。对话区该跟着窗口长，
但卡片也在长：`chat-composer-pane` 是 SPACING-PANE，`compose-space` 把孩子 scroller
的要求原样抄上来，而 scroller 的 `max-height` 永远是 `+FILL+`，于是 vrack 把多出来的
高度也按 `(max - 当前)` 分给它。

改法：给 `chat-composer-pane` 加一条 `compose-space`，高度三项都钉成
`*CHAT-INPUT-HEIGHT*`；宽度的 min/max 仍从孩子算（vrack 会按面板宽把卡片撑满）。
卡片自己的 `allocate-space` 再把子 scroller 的高度算成「高 - 18」，与 `MAKE-CHAT-RACK`
里给的 `(- *CHAT-INPUT-HEIGHT* 18)` 对得上。

验证：`dev/repl/probe-chat-input-height.lisp` 12/12（默认 126/108，窗口 1800 高时仍是
126/108、对话区拿到 +500；窗口 900 高时仍是 126/108、对话区让出 -400；拉回默认不漂）；
原有 `probe-input-border` 56/56、`probe-panel-look` 11/11、`probe-chat-panel` 137/137、
`probe-chat-transcript-cursor` 26/26 不回归。

### 2026-10-19（输出面板上的光标：上下走、Tab 展开折叠框）

用户 2026-10-19 要「光标能放到输出面板上移动；当光标移动到折叠框的时候可以按 Tab 展开」。

面板是一块 application-pane，画的是一段段输出记录，没有缓冲区、没有 point，所以不能
直接复用文本窗格那套光标。做法：

- **焦点**：frame 上新增 `CHAT-TRANSCRIPT-ACTIVE`，与 `CHAT-INPUT-ACTIVE` 互斥；它**不改**
  `PRESENT-WINDOW`（那里仍指输入框/编辑区，`frame:present-buffer`、光标可见性这些老代码
  不用改），但 `FRAME:FIND-APPLICABLE-COMMAND-TABLE` 在它为真时查新表
  `CHAT-TRANSCRIPT-TABLE`（继承 global-table）。输入框/编辑区的块光标由 `CARET-SHOWN-P`
  统一灭掉。入口：点对话区、`C-c C-p`、输入框里 `Shift-Tab`；`Escape` / `C-M-R` 回输入框。
- **光标位置**：`CHAT-DRAW-TRANSCRIPT-ITEMS` 每画完一项记一条 `(KEY ITEM Y1 Y2)` 区间
  （项的身份 = 过程串第一条消息，见 `CHAT-FOLD-ITEM-KEY`；项内偏移按**像素**，不按行号）；
  `↑`/`↓` 按该项行高走，项尾跨到下一项。显示函数最后在左边距（x≈5、宽 4）画一根
  一档行高的淡蓝竖条，走自己的顶层输出记录，滚动/重画后还在。
- **Tab**：拿光标 y 去撞现有的 `*CHAT-FOLDED-REGIONS*`，命中哪个框翻哪个；没命中就翻
  光标所在项。串展开后停在某条成员上只翻那一条。
- 焦点在面板上时 `CMD:COMMAND-FOR-UNBOUND-GESTURES` 返回一个空命令，普通字符不会
  悄悄写进输入框。

验证：`dev/repl/probe-chat-transcript-cursor.lisp`（26/26，离屏，含左边距里真数到深蓝
光标像素）；原有 `probe-chat-panel` 137/137、`probe-panel-look` 11/11 不回归。

### 2026-10-19（最底下的消息栏：minibuffer 那行字被窗口下沿裁掉）

用户 2026-10-19 报「最下面的消息栏，Attempt to access 这句话位置偏低」。实窗口里那条
cluffer 报错（`Attempt to access beyond the beginning of the buffer.`，光标在输入框
第 0 列按 C-b 就会出）贴着窗口最下沿，下半截（g 的尾巴、逗号）看不见。

量出来的账（离屏窗口 1600×1300，与用户窗口同尺寸）：

- minibuffer 窗格在 `1264..1300`，高 **36**；而 26pt 那一档的行高是
  `STREAM-LINE-HEIGHT` = **39.648** —— 窗格比它自己那行字还矮，文字墨迹从 y=1280
  一直画到窗口底边 1299（最后一行的 219 个像素就是被裁剩的笔画）。
- info 行没这个问题：它没有自己的 `COMPOSE-SPACE`，被字体度量撑到 **44**。可窗口高度
  是按「两条 36」算的（`*WINDOW-SCROLL-HEIGHT*` 1228），布局只好把上方 rack 压到
  1220，聊天面板内部仍是 1228 —— 底部那 8 像素其实一直压在 info 行上。
- 根因两处：`*STATUS-PANE-HEIGHT*` = 1.4×26 = 36 比行高矮；minibuffer 的
  `COMPOSE-SPACE` 认死这个常量（info 认的是字体度量）。

改法（`code/gui/mcclim-esa/gui.lisp`）：

- 新增 `*BOTTOM-BAR-HEIGHT*` = 1.8×字号（26pt → **47**；0.625 缩放、16pt 那一档
  → **29**，与那边 info 被撑到的高度一致）。1.7 在 16pt 下只有 27，字的尾巴仍贴到
  窗口底边，所以取 1.8。info 与 minibuffer 两条都用它；
- `*WINDOW-SCROLL-HEIGHT*` 与 `PLACE-WINDOWS` 里按窗口实际高度重算的那份 scroll 高度
  也改成减两条（1300−94 = **1206**），聊天面板内部于是正好 1206，不再压 info 行；
- 面板内部的行高（输入框 3 行、回合统计行）仍按 `*STATUS-PANE-HEIGHT*`，这几像素
  只在窗口最底下两条上让出来，输入卡片高度不变。

**验证**（`dev/repl/probe-minibuffer.lisp`，离屏真窗口 + 合成 C-b，两种缩放都 **6/6**）：

- 1.0：info `1206..1253`、minibuffer `1253..1300`（高 47），两条首尾相接、底边正好在
  窗口下沿；聊天面板底边 1206 ≤ info 上沿；消息墨迹 `y=1269..1294`（修前 1280..裁到
  1299），最后一行 1299 干净，文字下方留 5 像素；
- 0.625：两条 `754..783` / `783..812`（高 29），消息墨迹 `794..810`，下方留 1 像素，
  不再碰到窗口最后一行；
- `EIKONAL_RUN=0 EIKONAL_CHAT=0 ./run.sh` 仍是 `BUILD-OK` / `CORE-IS-LANGUAGE-NEUTRAL`。

### 2026-10-19（光标块收矮一档、颜色淡一档）

用户 2026-10-19 说「光标高度稍微低一点，颜色稍微淡一点」。改的是 `draw-cursor`
（`code/gui/mcclim-esa/view/fundamental/view.lisp`）—— 编辑器与聊天输入框共用这一条
路径，所以两处的光标一起变。

- **高度**：方块原先正好铺满行盒（`(- y ascent)` 到 `(+ y descent)`，26 号字的行高在
  离屏光栅里是 37.648 像素）。现在上下各收进行高的一小档：上沿
  `round(行高 × 0.10)`（约 4 像素）、下沿 `round(行高 × 0.05)`（约 2 像素）。离屏审计里
  块高 **38 → 32**，真窗口截图里 **39 → 33**（1.0 缩放）。收进量按行高的比例算，
  0.625 缩放（100% 显示）跟着缩，不用另配一套数。
- **位置**：基线与行盒都不动，只把方块自己的上沿往下挪 4 像素、下沿往上挪 2 像素。
  输入框第一行那块因此不再贴着 composer 卡片的上边：1.0 缩放下卡片上边 y=1102，
  光标块上沿从 1103 落到 1107，中间空出 4 像素白。
- **颜色**：新增 `*caret-ink*`，从 CLIM 的 `+BLUE+`（0,0,255）换成
  `(make-rgb-color 0.28 0.47 1.00)`（实测 71,119,255）。反白字迹仍是白的；字号 26 下
  白字压在 71,119,255 上对比度约 3.9:1，仍读得清。
- 收进量小到字仍留在块里：压在字符上时反白那套照旧（`check-cursor` 的「块里有近白
  字迹」仍过）。输入法候选窗报的仍是**整个行盒**（`NOTE-CARET-POSITION` 没动 —— 它只要
  指针附近一个矩形，与画出来的块不必逐像素相同）。
- 测试侧的判据跟着放宽：`check-cursor` 的蓝色判据从「红绿都 < 120」改成「蓝通道明显
  压过红绿」（`B-R > 100`、`B-G > 60`），否则淡蓝会被当成没画；`probe-chat-panel` 的
  `blue-pixels-in` 同步（它是「光标只画在收字那一块」那几条的眼睛）。

**验证**：

- `check-cursor` **10/10**：上沿 = 4、块高 = 32（`ceiling(37.648)` 减 4 减 2）、块色
  71,119,255，反白与行尾那几条照旧。
- `probe-chat-panel`（offscreen）**137/137**（「空缓冲区 / 空输入框里光标有高度」、
  「光标只画在收字那一块」都过）。
- `probe-input-border`（offscreen）**50/50**，`EIKONAL_UI_SCALE=0.625` 与缺省 1.0 各跑
  一遍（四条边、四个圆角都不受光标收进影响）；1.0 的截图已按新光标重抓
  （`dev/snapshots/input-border.png`：上沿 1107、高 33、色 71,119,255）。
- `tools/check-style.py --scope main` 177 文件 0 问题。

**没验到的**：真窗口里肉眼确认「淡一档」够不够淡。0.625 档只跑了边框探针（它的断言不
看光标像素），没有单独抓一张 0.625 的光标图。

### 2026-10-19（输入框去掉 `❯` 提示符）

用户 2026-10-19 说「输入框不需要提示符了」。去掉的是 `chat.lisp` 里那枚画在光标行左边的
`❯`（2026-09-30 之七加的），不是空着时的灰色占位「发消息…」。

- 输入框不再给视图设 `VIEW-PROMPT`，正文 / 命中测试 / 光标从与编辑区相同的内边距（1.0
  缩放下 6 像素）起；提示符原来占的那一档宽度一并退回。
- 这套「视图在左边留一条提示符」的机制只为输入框加过（`climacs-clim-view` 的
  `%PROMPT`、`LINE-PROMPT`、`LINE-INSET` 里的加宽、`UPDATE-VIEW` 折行宽度的扣减、
  `DRAW-LINE` 里的绘制），没有第二个用户，故一并删掉，免得留下永远为 NIL 的死路径。
  `%PLACEHOLDER` 与占位提示照旧。
- 注释同步：输入框那两处说明改成「不画提示符，正文从内边距起」。

验证：`probe-chat-panel` 137/137（提示符那四条换成三条：光标 x 与编辑区同为 6、
输入框最左 4 像素无墨迹、编辑区同一位置也干净）；`check-soft-wrap` 失败 0；`./run.sh`
BUILD-OK + CORE-IS-LANGUAGE-NEUTRAL；`tools/check-style.py --scope main` 177 文件 0 问题。

### 2026-10-19（折叠行图标垂直居中；输入框四个角补回实灰）

用户 2026-10-19 又报两条观感问题：「折叠框的图标位置稍微偏上」「输入框的四个角没了」。
两条都不是配色问题，是坐标与重绘顺序。

**折叠行图标**（`CHAT-DRAW-FOLD-LINE`）：原代码注释以为 `STREAM-CURSOR-POSITION` 的 y 是
**基线**，于是把图标框的顶放在 `y - (ASCENT - 方框) / 2`。McCLIM 的 `STREAM-CURSOR-MOTION`
里基线是 `y + ascent`（y 是**行顶**），减去那个偏移正好把图标往上推：字号 26 时图标比正文
高约 10 像素（1.0 缩放实测图标中线 98.5、正文中线 108.5），字号 16 时高约 5 像素。
改成在**整行高**里居中：`offset = round((STREAM-LINE-HEIGHT - +CHAT-ICON-BOX+) / 2)`，
图标顶取 `y + offset`。2026-10-19 实测：

- 1.0 缩放：图标中线 107.5、正文中线 108.5（差 **-1.0** 像素）；
- 0.625 缩放（100% 显示）：两边都是 **67.5**（差 0.0）。

**输入框四个角**：上一节把边框改成「外圈填灰 + 内圈填白」两个圆角矩形，直边是整像素、很干
净；但圆角处的灰只有 1 像素宽，内圈白的抗锯齿在 45° 附近几乎把它洗成白。更麻烦的是**子窗格
盖住圆角**：composer 先画、scroller / 输入窗格随后按自己的**矩形**白底重画，圆角落进这个
矩形里，重绘顺序一反（1.0 缩放就是）弧就整段不见了；0.625 下偶尔反过来，看着像好的。

改法（都在 `chat.lisp`）：

- 卡片的设备矩形改从 **composer 自己的矩形 + 固定留白**算，不再拿输入 viewport 的变换定
  位 —— 发完一轮时 viewport 会在 691 / 692 之间抖，上沿跟着跳一行，跳进光标块清掉的那一
  行就整条不见。外沿由内沿推：左 / 右 / 下外扩 1 像素，上沿外扩 2 像素（1 像素灰边 + 1
  像素白空隙让开反白光标块），灰边因此永远正好 1 像素；
- `ALLOCATE-SPACE` 末尾无条件再排一次 composer 重绘：布局中途画的那一圈会停在中间位置，
  等布局落定再画一次才回到最终坐标（不加这一次，发出去之后上沿仍会消失）；
- 四角改为**设备像素的 1 像素弧**：整数中点圆走一个八分圆，再 `(X,Y)` / `(Y,X)` 拼成
  四分之一圆（`CHAT-DRAW-COMPOSER-CORNER-RING`）；直边仍由两个填充矩形画；
- 弧在**两处**补：composer 的 `HANDLE-REPAINT :AFTER` 画一遍（补到子窗格矩形外面的最上 /
  最外那一行），输入窗格的 `HANDLE-REPAINT :AROUND` 在 `CALL-NEXT-METHOD` 之后**再画一
  遍** —— 那是视图把改到的行清掉、重画之后，弧一定在文字层之上，打字 / 发送都吃不掉。
  输入窗格上方那一行白空隙在输入矩形外面，只画在它身上会被裁掉，所以 composer 那一遍
  带一个 `EXCLUDE`（输入窗格的设备矩形），只补外面的点、不压到输入框里的字；两遍合起
  来弧是连续的（2026-10-19 实测：0.625 下角上 689→700 每一行都有灰点）。

**验证**：

- `dev/repl/probe-input-border.lisp` 扩到 **50/50**（两种缩放各跑一遍）：六种状态下四条边
  各恰好一条，四个圆角各数到至少 `RADIUS` 个 0.76 实灰像素（0.625 下 17~18 个，1.0 下
  26~27 个）；留 `dev/snapshots/input-border.png`。
- `dev/repl/probe-fold-style.lisp` 加印图标 / 正文中线：1.0 差 -1.0、0.625 差 0.0。
- `tools/check-style.py --scope main` 177 文件 0 问题。

**没验到的**：真窗口（`DISPLAY=:0`）里改窗口宽度时圆角弧的观感；探针只量了像素，没有拿
真窗截图比对。弧是 1 像素点阵（不是抗锯齿曲线），半径 16 时侧面会有几行同列，肉眼仍应是
圆角，但不是矢量那种平滑。

### 2026-10-19（输入框卡片边框：有字 / 发出后「上边界不见了」）

用户 2026-10-19 报「输入框在有文字的时候，挨着的边界消失；现在上面边界不见了」。两个根因：

- **画在了输入窗格自己的重绘里**（`CHAT-INPUT-PANE` 的 `HANDLE-REPAINT :AFTER`，2026-10-18
  为修四角挪进去的）。输入框每改一个字，视图就把改到的那一行**整行宽**清掉再重画（见
  `view/fundamental/view.lisp` 的 `REPLAY-OUTPUT-RECORD`，B 步 `MEDIUM-CLEAR-AREA`），边框
  正好在那一行里，于是被一条一条吃掉；空输入框有关键字焦点时，第一行的反白光标块还会探到
  窗格顶上边一行，把上沿整条清掉。
- **1 像素描边在分数坐标上抗锯齿**：composer 的高度是浮点数（状态行实际分到 44 / 36，发完
  一轮面板重排），同一条线会摊成相邻两行半透明的灰（0.76 的灰摊成两行 224，看着又淡又像
  两条），布局一动还会在相邻两行各留一条。

改法（`chat.lisp`）：

- 边框挪回 `CHAT-COMPOSER-PANE` 的留白环上，输入窗格的行级清除碰不到；
- 不再画描边线，改成**两个填充的圆角矩形**（外圈 0.76 灰、内圈白），坐标按**输入 viewport
  的设备像素**取整（`CHAT-COMPOSER-RING-DEVICE-RECT`）：四边各整整一像素；上沿取 viewport
  顶上方两行（让开光标探出的那一行）；
- 内圈的白在子窗格之前画，子窗格随后按同一条重绘区域重画，不会吃掉输入框里的字。

**验证**：

- 新探针 `dev/repl/probe-input-border.lisp` **26/26**：离屏真窗口，空着 / 有字 / 发出去之后 /
  再打字 / C-x e 窄面板 / 收尾六种状态，四条边**各恰好一条**（上 1102、下 1211、左 16、右 1583），颜色是
  0.76 的 194，不再是两行 224；留 `dev/snapshots/input-border.png`。
- `probe-panel-look` **11/11**：输入框上沿仍数到 1554 个边框像素、底部阴影 4610 个。
- `probe-status-stats` 与新探针都通过；`tools/check-style.py --scope main` 177 文件 0 问题。

**没验到的**：真窗口（`DISPLAY=:0`）里改变窗口宽度时四角弧线的观感；探针只量了直边与四角
附近的像素。

> 2026-10-19 稍后补：这一版的探针只量四条直边，**四个圆角其实还是被内圈白的抗锯齿洗掉**
> （用户随后报「输入框的四个角没了」），发完一轮上沿也还会消失。圆角、上沿稳定性与探针的
> 四角断言见上一节；探针现为 **50/50**。

### 2026-10-19（统计行字号：铺满整幅时 22pt，不再固定 16pt）

用户 2026-10-19 报「最后总结信息（56步，token 速度等等）字体太小」。16pt 是 2026-10-19
「缓存命中」那次为了塞进 560 像素面板降下来的（18pt 含行首空格 594、放不下；16pt 528），
可面板**默认铺满整幅**（编辑区收起，1600 像素），那一档就白小了：同一行 22pt 实测宽 726，
离页区还远。

- 照 dsh web 的比例定最大档：统计行 12px、正文 14px → 面板正文 26 取 **22pt**；
- `CHAT-STATUS-STATS-STYLE` 在显示时按**当下页区宽度**从 22 往下降到 14 试，取第一档放得下
  的：铺满整幅 → 22，编辑区开着、面板 560 → 16（宽 528），再窄还有 14 兜底；
- 状态行高度（一行）与「有统计时不画发送箭头」都没动。

**验证**：

- `check-chat-status` **21/21**（统计文本与各格式化函数的断言不变）。
- `probe-status-stats` **3/3**：窄面板 560 挑到 16pt（宽 528）、宽面板 1592 挑到 22pt（宽
  726，不再是 16pt）。
- `tools/check-style.py --scope main` 177 文件 0 问题。

**没验到的**：真窗口里跑完一轮后的观感（字号与宽度都用同一套字体量过，但没有为 22pt 单独
抓一张状态行截图）。

### 2026-10-19（「上下文」只在第一回合显示：窗口改从整个会话里找）

用户 2026-10-19 报「现在没有显示上下文了」。原因是窗口（`:context-window'）只在**本回合**
的事件里找，而 dsh 只在上下文**变了**的时候才发 `:request/context'：一次会话通常只有
开头那一条。实测当天的 session v4 日志（`~/.dsh/sessions/…`）：

- 一个新会话：`turn/start seq=4`、`request/context seq=11`、`turn/end seq=988` —— 第一回合
  里有那条，所以第一回合的统计行有「上下文」；
- 同一个会话的第二回合：`turn/start seq=337` 到 `turn/end seq=769` 之间**一条
  `request/context` 都没有**，`window` 于是 NIL，`(:USED … :WINDOW …)` 记不下来，「上下文」
  那项就消失了。

改法（`code/chat/harness/dsh.lisp` 的 `NOTE-TURN-USAGE`）：窗口改为在**整个会话**的事件里取
最后一条 `:request/context' 的 `:context-window'。dsh 在上下文真变了时会再发一条，取最后
一条仍然是最新值；分子（最后一次请求的 prompt 侧 token）照旧只从本回合里取。

**验证**：

- `check-chat-harness` **40/40**（多了两条）：第二回合跑完后，先断言整个会话里
  `request/context` 只有 **1** 条（证明 dsh 确实不再发，第二次能记下来靠的是会话级回退），
  再断言第二回合的上下文照样是 `(:USED 500 :WINDOW 128000)`。
- 第一回合那条原断言照旧通过（`(:USED 550 :WINDOW 128000)`）。

**没验到的**：真窗口里第二回合的观感（逻辑与第一回合同一条路径，只是窗口来源变了）。

### 2026-10-19（统计行的「缓存N%」改写成「缓存命中N%」）

用户 2026-10-19 要「缓存99%显示改成缓存命中」。照 dsh web 的 `stats.cacheHit`
（`缓存命中 {percent}%`）把缓存那项的标签补齐：

- `CHAT-STATUS-TEXT` 里那项从 `缓存~d%` 改成 `缓存命中~d%` —— 百分比照旧是
  cache read / (uncached + cache read + cache write)，只改标签，不动算法。
- 多出两个汉字让那行变宽：18pt 含行首空格实测 **594**，560 像素面板放不下（会折行、
  尾巴被裁）。统计字体因此从 18pt 降到 **16pt**（实测 **528**，放得下；20pt 是 610）。

**验证**：

- `check-chat-status` **18/18**（当时；随后上下文那三条加上后是 21/21，见下一节）。
- `probe-status-stats` **2/2**：字段齐全；含行首空格在 560 像素里不折行（宽 528）。

**没验到的**：真窗口里 16pt 的观感（比原来的 18pt 小一档），没有再开窗抓图。

### 2026-10-19（「上下文」超过 100%：分子误用了整回合合计）

用户 2026-10-19 问「上下文为什么超出 100% 了」。那个百分比是 `CHAT-FORMAT-CONTEXT-PERCENT`
拿 `:USED` / `:WINDOW` 除出来的，而 `:USED` 原先取 `DERIVE-TURN-TOKEN-USAGE` 的
`TOTAL - 输出` —— 那是**整回合所有 attempt 的合计**：多步回合每一步都把整段对话重发一遍，
token-meter 把每次的 prompt 都加进去，合计 prompt token 于是能超过模型窗口（窗口来自
`:request/context` 的 `contextWindow`，是**单次请求**的容量），百分比就破了 100。多步
工具回合 + 长会话最容易撞上（deepseek 的窗口是 1,000,000，几次重发就能顶破）。

改法照 dsh web 的 `contextPressure` / `contextOccupancy`：

- 新增 `TURN-LAST-PROMPT-TOKENS`（`code/chat/harness/dsh.lisp`）：取这一回合**最后一次请求**
  的用量样本（`assistant/message` 自己的 `:usage`，否则它的 `:stream` 里最后一个 `:usage`
  分片 —— 与 token-meter 的 `%USAGE-OF` 同口径），prompt 侧 = `TOTAL - 输出`，没有 TOTAL
  就 `输入 + 缓存读 + 缓存写`。事件是**向量**，按序列走（`MAP NIL`）。回合合计仍用于
  「N tok」与缓存命中；`CHAT-FORMAT-CONTEXT-PERCENT` 封顶 100（dsh web 是
  `Math.min(100, Math.round(…))`）。

**验证**：

- `check-chat-harness` **38/38**：一个会报 `:context-window` 的 adapter 跑完整回合，会话上记成
  `(:USED 550 :WINDOW 128000)`；另有四条分子口径的单测（两步合计 100k 时给 60k、没有
  TOTAL 时按输入+缓存读+写、没有用量给 NIL、坏样本退回输入不给负数）。
- `check-chat-status` **21/21**：新增「19% 照常四舍五入」「131k/128k 封顶 100」「缺分子/
  窗口不写」。

**没验到的**：真实 dsh 回合里这个数与 dsh web 的 `projectedTokens` 的差（没补 surface
增量，回合收尾时应该很小）；1,000,000 窗口的长会话没有重跑一轮核对。

### 2026-10-19（dsh 的工具结果变成 `:tool` 消息；界面尺寸收进一个全局缩放）

dsh 这一侧换了会话的 V4 形状：工具结果不再包在 user 消息里，而是自己的 `:tool` 角色消息
（调用号在消息的 `:tool-call-id` 上、失败标记 `:is-error` 也在消息上）。面板后端跟着改：

- `TURN-TOOL-DURATIONS` 直接读结果消息的 `:tool-call-id`；`TURN-ROW-DURATIONS` 对
  `:tool` 角色单独出行，不再从 content 里找 `tool-result` 块。行的条数不变 —— dsh 的
  `TURN-TRANSCRIPT` 已经按同样的规矩走。
- 两个审计里的脚本 adapter 跟上 dsh 的 `adapter-stream … &key on-chunk` 签名，否则
  dsh 一调用就报「不接受关键字」。

同时把界面的尺寸收进一个全局缩放：

- `eikonal.clim.base:*ui-scale*` 读 `EIKONAL_UI_SCALE`（0.25–4.0，缺省 1.0）。布局是按
  125% 显示写的（XWayland 的 X 屏 8192 px 对 5120 px 显示器，26 px 字号落成 16.25
  物理像素）；100% 时同一串数字直接变成物理像素、整块大 1.6 倍，`0.625` 把它缩回去。
- 跟着缩的不只是字号：窗口 1600×1300、面板 560、输入区高度、代码块字号/内边距/圆角、
  标题档位、行首图标方框、对话区四边留白、用户消息气泡（右边距/内边距/圆角）、折叠行
  右边距、表格单元格内边距、编辑器正文的 `*text-margin*` 都从同一个 `*ui-scale*` 取。
  `*ui-scale*` 从 `eikonal.clim.base` 导出，基本视图那层用 `clim-base:*ui-scale*`。
- `run.sh` 按 `xdpyinfo` 的 X 屏宽度选：8192 → 1.0，5120 → 0.625，其它 → 1.0；显式
  `EIKONAL_UI_SCALE` 总是优先。
- 缩放值在**加载时**定（多数是 `defparameter`），所以换档要重启 eikonal。

**验证**：

- `check-chat-harness` **34/34**、`check-chat-empty-reply` **34/34**（断言条数与行为都没改，
  只是结果形状换了）。
- `EIKONAL_RUN=0 EIKONAL_UI_SCALE=0.625 ./run.sh` 与 `…=1.0` 都 `BUILD-OK` +
  `CORE-IS-LANGUAGE-NEUTRAL` + `CHAT-BACKEND-LOADED: dsh (STANDARD)`。

**没验到的**：0.625 档的真窗观感（离屏审计的像素断言都按 1.0 写，换档后不适用；需要
开窗看一眼）。

### 2026-10-18（info 行：模型名后面跟思考强度）

用户要求面板 info 栏也写模型思考强度。现在 info 行右边显示：

`DeepSeek-V41-Flash · 思考强度 高`

- 新增通用接口 `CHAT-BACKEND-REASONING-EFFORT`；dsh 后端默认回 `"high"`（eikonal 建 agent
  时只传 provider/model，dsh 模型目录默认档是 high），配置覆盖里有 `:REASONING-EFFORT`
  就按覆盖值；
- 显示层把 `off/low/high/max` 映射成 `关闭/低/高/最高`，未知值原样显示；
- 仍然走 `CHAT-DIRECTORY-AND-MODEL-LINE`：模型名变长后目录会自动从前面截短，info 行
  不会折行。

**验证**：

- `check-chat-status` **18/18**：新增「info 行的模型名带思考强度」断言（假后端
  `Test-Model` + `high` → `Test-Model · 思考强度 高`）。
- 真窗 seed 会话确认 info 行显示 `DeepSeek-V41-Flash · 思考强度 高`；截图
  `dev/snapshots/panel-real.png`。
- `EIKONAL_RUN=0 ./run.sh` BUILD-OK + CORE-IS-LANGUAGE-NEUTRAL + CHAT-BACKEND-LOADED；
  `tools/check-style.py --scope main` 176 文件 0 问题。

**没验到的**：dsh 设置里把思考强度改成 `max` 后是否立刻反映（当前显示默认 high / 配置
覆盖；没有读用户 settings 文档）。

### 2026-10-18（回合结束统计：步数 / 速度 / token / 缓存 / 上下文 / 结束时间）

dsh 完成之后会统计步数、输出速度、token 用量、缓存命中、上下文占用量与结束时间；面板
原来只有 token 用量与总时间。这一轮把 dsh 那组数字接到面板最后一行：

- 会话新增三个统计字段：`CHAT-SESSION-TURN-STEPS`、`CHAT-SESSION-TURN-ENDED-AT`
  （UNIVERSAL-TIME）、`CHAT-SESSION-TURN-CONTEXT`（`:USED` / `:WINDOW`），随会话落盘；
  开回合清空，通用收尾也记结束时间。
- dsh 收尾时从这一回合的事件里算：步数 = `:step/start` 条数；结束时间 = `:turn/end`
  的 `:time`（毫秒）折成本机时间；上下文 = 最新 `:request/context` 的 `:context-window`
  与用量里的 prompt 侧 token（uncached + cache read + cache write）。
- 状态行拼成 `3步 · 7.5 tok/s · 1.5k tok · 缓存38% · 上下文19% · 18:42`：
  - 速度 = output tokens / 回合总秒数；
  - 缓存命中 = cache read / (uncached + cache read + cache write)；
  - 上下文 = prompt 侧 token / context window；dsh 没报 window 就不写这一项；
  - 结束时间取 `HH:MM`。
- 统计行用 **18pt**：20pt 实测宽 610，560 像素面板放不下；18pt 含行首空格 **558**，
  刚好不折行。统计时不画发送箭头（箭头会让那一行超宽）。

**验证**：

- `dev/audits/check-chat-status.lisp` **17/17**：新增全量统计（3步 / 速度 / 1.5k tok /
  缓存38% / 上下文19% / 结束时间）与格式化检查。
- 新探针 `dev/repl/probe-status-stats.lisp` **2/2**：字段齐全；含行首空格在 560 像素里
  不折行（宽 558）。
- `probe-chat-panel` **138/138**、`probe-panel-look` **11/11**、`probe-chat-tail` **6/6**、
  `probe-chat-scroll` **12/12**；`EIKONAL_RUN=0 ./run.sh` BUILD-OK +
  CORE-IS-LANGUAGE-NEUTRAL + CHAT-BACKEND-LOADED；`tools/check-style.py --scope main`
  176 文件 0 问题。
- 真窗 seed 会话抓图确认统计行显示；`panel-real.png`。

**没验到的**：真实 dsh 回合的 steps/context 数字没有在真窗口跑一轮核对；没有 context
window 的会话不显示上下文百分比。

### 2026-10-18（用户消息改成淡蓝填充、无边框）

用户 2026-10-16 先要「我输入的内容用浅蓝色框住」，当时只描边不填；2026-10-18 明确
「只要填充不要边框」。这一轮改成：

- 新常量 `+CHAT-USER-MESSAGE-FILL-INK+` = (0.93 0.96 1.00)，很淡的蓝；原来的描边常量删掉。
- `CHAT-DRAW-USER-MESSAGE-BOX` 画**填充**（`:filled t`，不描边），仍是一条顶层输出记录。
- 关键顺序：填充记录**先画**、正文和时间后写，否则填色会把字盖住。上下沿按
  「正文行数 × 正文行高 + 时间那一行 + 上下内边距」估，左右仍按正文块 + 14 像素。
- 去掉描边后，框的圆角、靠右、最大宽度 82%、时间位置都不变。

**验证**：

- `probe-chat-panel` **138/138**：用户那条的像素检查从「数 1 像素宽的描边」改成
  「数一大片 (237 245 255) 左右的填充」（≥1000 像素），靠右/时间/填充记录仍在。
- `probe-panel-look` **11/11**（第一项/蓝底不裁、输入卡片仍完整）；留一张
  `dev/snapshots/panel-look.png`。
- `probe-chat-tail` **6/6**、`probe-chat-scroll` **12/12**、`probe-table` **9/9**、
  `probe-code-block` **4/4**；`EIKONAL_RUN=0 ./run.sh` BUILD-OK +
  CORE-IS-LANGUAGE-NEUTRAL + CHAT-BACKEND-LOADED；`tools/check-style.py --scope main`
  175 文件 0 问题。

**真窗复验**：`DISPLAY=:0` 抓了一张带用户消息的面板，填充是淡蓝、没有边框，四角圆角
都在；截图替换 `dev/snapshots/panel-real.png`。没验到的：多行用户消息的填充高度按行高
估，尚未单独截图。

### 2026-10-18（消息框四角可见 + 去掉状态/输入之间的长横线）

用户报「消息框四个角显示缺失」，并要求去掉「面板和消息框之间的长横线」。

- **长横线**是状态行与输入框之间那块 2 像素高的 `CHAT-SEPARATOR-PANE` 灰条；把它从
  rack 里删掉，并删掉 `*CHAT-SEPARATOR-HEIGHT*`、frame 的 `chat-separator` 槽和相应
  探针断言；`*CHAT-SCROLL-HEIGHT*` 不再减那 2 像素。
- **四个角**：卡片边框原来画在 `CHAT-COMPOSER-PANE` 的 `HANDLE-REPAINT :AFTER` 上，
  输入 scroller 子窗格盖住了上沿和四个圆角。改成在 `CHAT-INPUT-PANE` 自己的
  `HANDLE-REPAINT :AFTER` 里画一圈圆角边框（比输入可见区缩进 1 像素），这样边框在文字
  层之上，四个角都露出来；外层的边框绘制删掉，只留底部三道阴影。
- `probe-panel-look` 的上沿边框扫描从「输入框上方 3 行」改成「上下各 3 行」，因为边框
  现在在输入窗格内 1 像素处。

**验证**：

- `probe-panel-look` **11/11**（上沿边框 1537 像素、底部阴影 4608 像素）；留一张
  `dev/snapshots/panel-look.png`。
- `probe-chat-panel` **138/138**（去掉 3 条分隔线断言后的数）；`probe-chat-tail` **6/6**、
  `probe-chat-scroll` **12/12**、`probe-table` **9/9**、`probe-code-block` **4/4**；
  `EIKONAL_RUN=0 ./run.sh` BUILD-OK + CORE-IS-LANGUAGE-NEUTRAL + CHAT-BACKEND-LOADED；
  `tools/check-style.py --scope main` 175 文件 0 问题。

**真窗复验**：`DISPLAY=:0` 抓了一张带表格 + 代码的面板，composer 四角都在、状态行与
输入框之间没有横线；截图替换 `dev/snapshots/panel-real.png`。没验到的：真窗点击输入框
四角时的命中（边框只是绘制，不挡输入）。

### 2026-10-18（去掉两处小号「复制」）

用户 2026-10-18 要求「把小号『复制』去掉」，确认范围是**两处都去掉**：

- 删掉助手正式回答下面的 `复制`（16pt）以及它的 `*CHAT-COPY-REGIONS*`、
  `CHAT-DRAW-COPY-ACTION`、`CHAT-COPY-REGION-AT`、`HANDLE-EVENT` 里的复制分支；
- 删掉代码卡 banner 右端的 `复制`（14pt）以及代码卡里注册复制区间的整段；
- 没有语言的代码卡不再保留空白 banner（`header-p` 回到「有语言标签才画」），
  0.92 banner 仍只给有语言的代码卡；
- 相应删掉 `probe-copy-action.lisp`、`probe-code-copy.lisp` 与两张截图；
  README/总结里的复制说明同步去掉。

**验证**：

- `probe-chat-panel` **141/141**、`probe-panel-look` **11/11**、`probe-table` **9/9**、
  `probe-code-block` **4/4**、`probe-chat-tail` **6/6**、`probe-chat-scroll` **12/12**。
- `EIKONAL_RUN=0 ./run.sh` BUILD-OK + CORE-IS-LANGUAGE-NEUTRAL + CHAT-BACKEND-LOADED；
  `tools/check-style.py --scope main` 175 文件 0 问题。

**真窗复验**：`DISPLAY=:0` 抓了一张去掉复制后的面板（表格 + 代码 + composer +
状态提示），替换 `dev/snapshots/panel-real.png`；代码卡 / 回答下面都没有「复制」了。
没验到的：点状态行 `↑` 的鼠标发送（命令路径和回车相同）。

### 2026-10-17（状态行提示末尾的蓝色 `↑` 发送按钮）

dsh composer 右下角有一个蓝色发送钮；面板原来只能按回车。这一轮在状态行提示
`Enter 发送 · C-c C-c 打断` 末尾追加一个蓝色 `↑`：

- 只在**没翻上去、也不在跑回合**时出现；翻上去时右端仍是回到底部的 `↓`，跑回合时不显示
  （不能发）；
- 点击区间记在 `*CHAT-STATUS-SEND-REGIONS*`，`HANDLE-EVENT` 命中就
  `EXECUTE-FRAME-COMMAND` 执行 `COM-CHAT-SEND` —— 和回车同一个命令；
- **不能把箭头画到状态行最右端**：`FORMAT` 写远处的 x 会把状态窗格的 desired width 撑到
  1594，整个面板布局跟着坏（`probe-chat-panel` 从 141 掉到 134）。所以箭头直接跟在提示
  文本后面（同一行、x≈330），不碰窗格宽度。

**验证**：

- `probe-panel-look` **11/11**（输入框上沿、阴影、占位都还在）；留一张
  `dev/snapshots/panel-look.png`。
- `probe-chat-panel` **141/141**（特意复跑，确认没有把面板撑宽）；`probe-chat-tail`
  **6/6**、`probe-chat-scroll` **12/12**；`EIKONAL_RUN=0 ./run.sh` BUILD-OK +
  CORE-IS-LANGUAGE-NEUTRAL + CHAT-BACKEND-LOADED；`tools/check-style.py --scope main`
  177 文件 0 问题。

**没验到的**：真窗点击 `↑` 是否真的发出（命令路径和回车相同，未做鼠标点击验证）。

### 2026-10-17（真窗复验：代码块 banner 0.92 + 两处「复制」）

seed 会话在 `DISPLAY=:0` 复验最新组合：代码卡 0.92 banner 在真窗里可见，`lisp` 标签
和右上「复制」在 banner 上；助手回答下面的「复制」在页区左沿；表格外框、composer、
状态提示都正常。真窗截图替换 `dev/snapshots/panel-real.png`。

**没有改代码**：这是对 `a56aeb7`（banner 0.92）与 `61f2c29`（无语言 banner）的联合确认；
探针数字保持 panel 141/141、look 11/11、code-block 4/4、code-copy 4/4、copy-action 3/3。

**没验到的**：真窗点击/系统剪贴板；表格外框在真窗里仍比较淡。

### 2026-10-17（代码块 banner 底色 0.92）

dsh 的代码块 banner 和代码体有底色差；面板的代码卡原来整张 0.955，语言那一条看不出来。
这一轮在卡片背景记录里先填整张 0.955，再给 `top` 到 `top + padding-y + header-height`
填一条 **0.92** 的圆角 4 banner，最后画边框：

- 有语言：`lisp` 标签 + 右上「复制」在 0.92 底上；
- 无语言：空白 banner + 右上「复制」；
- 代码体仍是 0.955；banner 与代码的分界清楚但不抢。

**验证**：

- `probe-code-block` **4/4**、`probe-code-copy` **4/4**（有/无语言两张卡）；留一张
  `dev/snapshots/panel-code-copy.png`。
- `probe-chat-panel` **141/141**、`probe-chat-tail` **6/6**、`probe-chat-scroll`
  **12/12**；`EIKONAL_RUN=0 ./run.sh` BUILD-OK + CORE-IS-LANGUAGE-NEUTRAL +
  CHAT-BACKEND-LOADED；`tools/check-style.py --scope main` 177 文件 0 问题。

**没验到的**：真窗里 banner 的观感；系统剪贴板仍未在真窗验证。

### 2026-10-17（没写语言的代码卡也保留 banner / 「复制」）

上一版代码卡的 header 只在有语言标签时存在，所以无语言代码块没有右上角「复制」。
现在 `header-p` 只要代码正文非空就为真：header 高度照留，`lisp` 标签只在有语言时画，
右上角「复制」始终画；没有语言的卡片顶部就是一条空白 banner + 右端「复制」。这样与 dsh
代码块「有没有语言都有 toolbar」一致。

**验证**：

- `probe-code-copy` 从 3 加到 **4/4**：新增第二个无语言 fenced code，点它的复制区间返回
  `(no language)`；有语言的代码卡仍返回 `(defun foo (x)…)`。
- `probe-code-block` **4/4**、`probe-chat-panel` **141/141**、`probe-chat-tail` **6/6**、
  `probe-chat-scroll` **12/12**；`EIKONAL_RUN=0 ./run.sh` BUILD-OK +
  CORE-IS-LANGUAGE-NEUTRAL + CHAT-BACKEND-LOADED；`tools/check-style.py --scope main`
  177 文件 0 问题。
- 留一张 `dev/snapshots/panel-code-copy.png`（两张代码卡，一张有语言、一张没有）。

**没验到的**：真窗里空白 banner 的观感；系统剪贴板仍未在真窗验证。

### 2026-10-17（代码卡右上角的「复制」）

dsh 的代码块 banner 右上角有 copy 动作；面板的代码卡原来只有 `lisp` 标签。这一轮在
代码卡 header 右侧加一个小号「复制」（14pt、0.55 灰），点击复制**原始代码**：

- 只对带语言标签的代码卡（`header-p`）画，位置在卡片右内边距内；
- 区间取那条文本输出记录的外接矩形，正文是 `(format nil "~{~a~^~%~}" codes)` 的原始行；
- 两个复制动作偶尔重叠：`CHAT-COPY-REGION-AT` 现在取**正文最短**的那个（代码通常比整条
  回答短，重叠时优先代码；不重叠时各自照常）。

**验证**：

- 新探针 `dev/repl/probe-code-copy.lisp` **3/3**：代码卡里有「复制」、代码复制区间存在
  且文本是原始代码、点区间中心返回 `(defun foo (x)…`；留一张
  `dev/snapshots/panel-code-copy.png`。
- `probe-code-block` **4/4**、`probe-copy-action` **3/3**、`probe-chat-panel`
  **141/141**、`probe-chat-tail` **6/6**、`probe-chat-scroll` **12/12**；
  `EIKONAL_RUN=0 ./run.sh` BUILD-OK + CORE-IS-LANGUAGE-NEUTRAL + CHAT-BACKEND-LOADED；
  `tools/check-style.py --scope main` 177 文件 0 问题。

**没验到的**：真窗里点代码卡「复制」后系统剪贴板是否真的变（内部往返已过）。

### 2026-10-17（表格外框 0.82 → 0.78 灰）

表格外框 0.82 在真窗里偏淡；改成 **0.78**（≈199 灰），比内部竖线 0.72 略浅，仍不抢
表头黑字。圆角 8、单元格内边距 8、表头 0.95 底都不变。

**验证**：

- `probe-table` **9/9**：表头/数据/行内 run、三列对齐、最右 x=289 ≤ 页右沿 1576 都过；
  留一张 `dev/snapshots/panel-table.png`。
- `probe-chat-panel` **141/141**；`EIKONAL_RUN=0 ./run.sh` BUILD-OK +
  CORE-IS-LANGUAGE-NEUTRAL + CHAT-BACKEND-LOADED；`tools/check-style.py --scope main`
  176 文件 0 问题。

**没验到的**：真窗里 0.78 的观感；表格行底色没做。

### 2026-10-17（状态行空闲时显示操作提示）

状态行在没有回合数据时是空的，正好在 composer 上方留一条空白带；这一轮给它一行灰色
提示 `Enter 发送 · C-c C-c 打断`（`+CHAT-STATUS-HINT+`）：

- 只在 `CHAT-STATUS-TEXT` 为空（没有会话 / 还没跑过回合）时显示，灰色；
- 回合跑着 / 跑完仍是原来的蓝色运行文案或黑色用量，不显示提示；
- `CHAT-STATUS-TEXT` 纯函数不变（审计照旧），提示只在 `DISPLAY-CHAT-STATUS` 里补。

**验证**：

- `probe-panel-look` **11/11**（状态行多了提示，其它边距/占位/边框/阴影不变）；
  `probe-chat-panel` **141/141**、`probe-chat-tail` **6/6**、`probe-chat-scroll`
  **12/12**；`EIKONAL_RUN=0 ./run.sh` BUILD-OK + CORE-IS-LANGUAGE-NEUTRAL +
  CHAT-BACKEND-LOADED；`tools/check-style.py --scope main` 176 文件 0 问题。
- 留一张 `dev/snapshots/panel-look.png`。

**没验到的**：真窗里提示的观感；提示是 eikonal 自己的补白，dsh 底部是 composer 控件。

### 2026-10-17（真窗复验：表格外框 + 复制按钮左对齐）

seed 会话在 `DISPLAY=:0` 复验最新组合：表格有外框（0.82 灰、圆角 8）；助手回答下面
「复制」在页区左沿，和正文对齐；代码卡、标题、用户气泡、composer 都正常。真窗截图替换
`dev/snapshots/panel-real.png`。

**没有改代码**：这是对 `c060759`（表格外框）与 `cf47fac`（复制按钮回左沿）的联合确认；
探针数字保持 panel 141/141、look 11/11、table 9/9、code-block 4/4、copy-action 3/3。

**没验到的**：真窗滚动/点击；系统剪贴板（内部往返已过）；表格外框在真窗里比较淡。

### 2026-10-17（「复制」按钮固定回页区左沿）

助手回答下面的「复制」原来按**当前光标 x** 画；如果回答最后一块是代码卡/表格，光标 x
可能停在卡片右边，按钮跟着跑到右边（实测 x=1536），点击区间和正文不对齐。改成固定
`+CHAT-TRANSCRIPT-SIDE-MARGIN+`（16）后，复制按钮始终跟正文左边对齐；记录区间仍取
文本输出记录的外接矩形，不受影响。

**验证**：

- `probe-copy-action` **3/3**（文字、点击区间、内部剪贴板往返）；留一张
  `dev/snapshots/panel-copy-action.png`。
- `probe-chat-panel` **141/141**、`probe-chat-tail` **6/6**、`probe-chat-scroll`
  **12/12**；`EIKONAL_RUN=0 ./run.sh` BUILD-OK + CORE-IS-LANGUAGE-NEUTRAL +
  CHAT-BACKEND-LOADED；`tools/check-style.py --scope main` 176 文件 0 问题。

**没验到的**：代码卡/表格后面的复制按钮真窗位置（截图只覆盖纯回答）。

### 2026-10-17（助手正式回答下面的「复制」小按钮）

dsh web 的助手回答下面有一排 action（复制等）；面板一直没有。这一轮加一个**常驻小字
「复制」**（16pt、0.55 灰）：

- 只画在**助手的正式回答**下面（`final-p` 且 `:text`），中间叙述不算；
- 点击区间按那条文本输出记录的外接矩形记（不是拿光标 y 猜基线，字号不同会对不上）；
- 点击走 `HANDLE-EVENT` 最前面的 `CHAT-COPY-REGION-AT`，命中就
  `EIKONAL.CLIM.EXTENSIONS:PUBLISH-SELECTION :clipboard … 'string`，不重画面板；
  剪贴板失败静默（没有 selection 支持的端口不炸）。
- 点击区间表 `*CHAT-COPY-REGIONS*` 跟折叠区间一样，整段重放时清空。

**验证**：

- 新探针 `dev/repl/probe-copy-action.lisp` **3/3**：回答下面画出了「复制」；点它的
  区间中心，`CHAT-COPY-REGION-AT` 返回整条回答正文；内部剪贴板
  `PUBLISH-SELECTION → REQUEST-SELECTION` 往返得到 `"copy-test"`；留一张
  `dev/snapshots/panel-copy-action.png`。
- `probe-chat-panel` **141/141**、`probe-chat-tail` **6/6**、`probe-chat-scroll`
  **12/12**；`EIKONAL_RUN=0 ./run.sh` BUILD-OK + CORE-IS-LANGUAGE-NEUTRAL +
  CHAT-BACKEND-LOADED；`tools/check-style.py --scope main` 176 文件 0 问题。

**没验到的**：真窗口里点「复制」后系统剪贴板是否真的变（内部 publish/request 往返已过；
XTest 的鼠标按键在真窗里没撞到动作区，系统剪贴板读回来是空，未定性）；小字按钮常驻，
dsh 那边是 hover 工具条。

### 2026-10-17（表格外框：圆角 8、0.82 灰，替代原来的表体底线）

面板的表格原来只有内部竖线、表头横线和表体底线，没有外框；dsh 的表格是一个完整的
卡片。这一轮给整张表套一个圆角 8、0.82 灰的 1px 外框：

- 在**表头浅灰底之后、表头文字之前**画外框，这样边框不会被表头底色盖住，文字也不会
  压到边框上。
- 高度按 `(2 + 行数) × 行高` 估（表头一行 + 表头横线一行 + 数据行）；原来那条单独的表体
  底线去掉，由外框底边承担。
- 单元格左右内边距 8、表头 0.95 底、竖线、行内 run、三列对齐都不变。

**验证**：

- `probe-table` **9/9**：表头、数据、行内 run、三列对齐（±2px）、最右 x=289 ≤ 页右沿
  1576、表头浅灰像素仍过；留一张 `dev/snapshots/panel-table.png`（能看到完整外框）。
- `probe-chat-panel` **141/141**；`EIKONAL_RUN=0 ./run.sh` BUILD-OK +
  CORE-IS-LANGUAGE-NEUTRAL + CHAT-BACKEND-LOADED；`tools/check-style.py --scope main`
  175 文件 0 问题。

**没验到的**：真窗里外框的观感（截图是离屏）；超宽表格缩列后外框是否仍完整；行底色没做。

### 2026-10-17（真窗最新样式复验：表头 0.95 + composer 126/阴影）

用 seed 会话在 `DISPLAY=:0` 复验最新样式：表头 0.95 浅灰底在真窗里清楚可见；composer
完整 126 高（左右 16 / 上下 8、0.76 边框、底部三道阴影）、输入区 108、占位提示；表格 /
代码卡 / 标题 / 用户气泡都正常。真窗截图替换 `dev/snapshots/panel-real.png`。

**没有改代码**：这是对 `ccebbf9`（表头 0.95）和 `9142ffc`（rack 补 18）的联合真窗确认；
探针数字保持 panel 141/141、look 11/11、table 9/9、code-block 4/4、tail 6/6、scroll 12/12。

**没验到的**：真窗滚动/点击；阴影仍是三条直线；附件/复制按钮没做。

### 2026-10-17（composer 底部阴影加深：0.90 / 0.92 / 0.94）

卡片底下的三道阴影线原来是 0.93 / 0.95 / 0.97，真窗里几乎看不见；改成
**0.90 / 0.92 / 0.94**（≈229/235/240 灰），仍是 1px 横线、不做高斯模糊。位置没动：
卡片底边下面 1/2/3 像素，左右避开圆角。

**验证**：

- `probe-panel-look` 从 10 加到 **11/11**：新增「卡片底部有三道淡阴影线」，
  在输入框下沿 y=1211 起 5 行里数到 **4614 个** 225–245 的阴影像素；
  上沿边框 **1546 个**仍过；留一张 `dev/snapshots/panel-look.png`。
- `probe-chat-panel` **141/141**；`EIKONAL_RUN=0 ./run.sh` BUILD-OK +
  CORE-IS-LANGUAGE-NEUTRAL + CHAT-BACKEND-LOADED；`tools/check-style.py --scope main`
  175 文件 0 问题。

**没验到的**：真窗里加深后的观感（截图是离屏）；阴影仍是三条直线，不是高斯模糊。

### 2026-10-17（表格表头底色 0.965 → 0.95）

真窗 seed 截图里表头浅灰底（0.965）几乎和白底一样；把
`+CHAT-TABLE-HEADER-INK+` 改成 **0.95**（≈242 灰），表头与表体分开得更清楚，仍不抢
表头黑字。

**验证**：

- `probe-table` **9/9**：表头浅灰像素判定区间 240–252 仍过（0.95 × 255 ≈ 242）；
  三列对齐、行内 run、表体底线不变；留一张 `dev/snapshots/panel-table.png`。
- `probe-chat-panel` **141/141**；`EIKONAL_RUN=0 ./run.sh` BUILD-OK +
  CORE-IS-LANGUAGE-NEUTRAL + CHAT-BACKEND-LOADED；`tools/check-style.py --scope main`
  175 文件 0 问题。

**没验到的**：真窗里 0.95 的观感（截图是离屏）；表格外框 / 行底色没做。

### 2026-10-17（真窗复验：rack 补 18 后 composer 卡片完整）

上一轮把 `*CHAT-INPUT-HEIGHT*` 补了 18 像素；这一轮用同一套 seed 会话在 `DISPLAY=:0`
复验：用户气泡、`## 表格`、表头浅灰底/表体底线、`lisp` 代码卡、正文、**完整 126 高的
composer 卡片（底边和底部阴影线都在）**、占位提示、状态行、mode line 全部正常。
真窗截图替换了 `dev/snapshots/panel-real.png`。

**没有改代码**：这是对上一轮 18 像素修复的真窗确认；探针数字保持 panel 141/141、
look 10/10、table 9/9、code-block 4/4、tail 6/6、scroll 12/12。

**没验到的**：真窗里的滚动/点击交互；阴影在真窗里仍很淡；附件/复制按钮没做。

### 2026-10-17（composer 卡片底边被裁：输入 rack 高度补上卡片的 18 像素）

这一轮把 composer 的左右/上下留白拆成 16/8 后，离屏标准像里发现卡片**底边和阴影线
不见了**：`*CHAT-INPUT-HEIGHT*` 还是 `3 × *STATUS-PANE-HEIGHT*` = 108，而卡片自己要求
`子 scroller 108 + 2×8 + 2×1 = 126`。vrack 只分到 108，于是卡片底部被模式行裁掉 18 像素。

- `code/gui/mcclim-esa/gui.lisp`：`*CHAT-INPUT-HEIGHT*` 从 `3 × 行高` 改成
  `3 × 行高 + 18`（卡片的上下留白 8×2 + 边框 1×2），并写清为什么。
- `*CHAT-SCROLL-HEIGHT*` 跟着少 18，对话区相应缩一点；卡片总高 126、输入区 108
  （仍是三行），左右 16 / 上下 8 的留白与底部三道阴影线都完整可见。
- 这不是纯样式：之前真窗截图里 composer 底边看不到，根因就是这 18 像素。

**验证**：

- `probe-panel-look` **10/10**：输入框 x=17，上沿 y=1104 附近三行数到 **1546 个**
  边框像素；卡片底边/阴影在标准像里可见；留一张 `dev/snapshots/panel-look.png`。
- `probe-chat-panel` **141/141**、`probe-chat-tail` **6/6**、`probe-chat-scroll` **12/12**；
  `EIKONAL_RUN=0 ./run.sh` BUILD-OK + CORE-IS-LANGUAGE-NEUTRAL + CHAT-BACKEND-LOADED；
  `tools/check-style.py --scope main` 175 文件 0 问题。

**没验到的**：真窗里补高后的 composer（截图是离屏）；三道阴影线在真窗里可能仍很淡。

### 2026-10-17（输入框卡片竖向留白 16 → 8，输入区回到 99 像素）

上一版 composer 卡片用 `SPACING-PANE` 的 `:thickness 17`，左右和上下都留 16 像素，输入区
只剩 83 像素。dsh composer 的侧向留白是 16、上下的内边距更小，于是这一轮把横竖拆开：

- `+CHAT-COMPOSER-INSET+` 仍是 **16**（左右），新增
  `+CHAT-COMPOSER-INSET-Y+` **8**（上下）。
- `chat-composer-pane` 只重写 `ALLOCATE-SPACE`：子 scroller 放在 (17, 9)、大小
  `(w−34, h−18)`；卡片总高仍是 117，输入区从 83 回到 **99**。
- 边框画在 (16, 8) 的内沿，1px 0.76 灰，圆角 16；因为线宽可能四舍五入到输入框上沿前
  一两行，`probe-panel-look` 改成扫输入框上沿附近三行来数边框像素。
- 视觉上卡片离左右各 16、离上下各 8，比之前更接近 dsh composer。

**验证**：

- `probe-panel-look` **10/10**：输入框 x=17（16 留白 + 1 边框），上沿附近三行数到
  **1536 个**边框像素；留一张 `dev/snapshots/panel-look.png`。
- `probe-chat-panel` **141/141**、`probe-chat-tail` **6/6**、`probe-chat-scroll` **12/12**；
  `EIKONAL_RUN=0 ./run.sh` BUILD-OK + CORE-IS-LANGUAGE-NEUTRAL + CHAT-BACKEND-LOADED；
  `tools/check-style.py --scope main` 175 文件 0 问题。

**没验到的**：真窗里上下 8 / 左右 16 的观感（截图是离屏）；阴影仍没做。

### 2026-10-17（真窗有内容验证：seed 会话显示标题 / 表格 / 代码 / 气泡 / composer）

上一轮真窗截图里只有一条用户消息和后端只读文件系统导致的错误；这一轮用
`CHAT-STORE-WRITE` 往临时状态目录塞了一条完整会话，再在 `DISPLAY=:0` 上开窗：
anchor 是 `/home/crf/.quicklisp/local-projects/`，消息是一条用户提问 + 一条带
`## 标题`、Markdown 表格、`lisp` 围栏代码和正文的助手回答。抓下
`dev/snapshots/panel-real.png`。

真窗里确认：

- 用户气泡靠右、浅蓝圆角框、时间 `HH:MM`；
- 标题「代码与表格」是 39 号 Bold 黑体，上下有空行；
- 表格表头浅灰底、竖线、表头横线、表体底线、三列对齐都在；单元格内边距 8 看得出；
- 代码卡片浅灰底 + `lisp` 标签 + 暗红代码；
- composer 圆角卡片（0.76 灰边）、占位提示、底部状态行与 mode line 都正常。

**没有改代码**：这一轮是验证，不是新样式；所有离屏探针（panel 141/141、look 10/10、
table 9/9、code-block 4/4、error-marker 4/4 等）继续成立。真窗截图替换了上一轮的
错误态截图。

**没验到的**：真窗里的滚动/点击交互（只抓了首屏）；阴影、附件、复制按钮仍没做。

### 2026-10-17（真窗验证：用户气泡 / 错误行 / composer；卡片边框 0.80 → 0.76）

这一轮在真显示 `DISPLAY=:0` 上实际开窗，用 XTest 点进输入框、键入 `hello eikonal` 并回车，
抓了一张有内容的真窗截图（`dev/snapshots/panel-real.png`）：

- 用户气泡靠右、浅蓝圆角框、时间 `HH:MM`；错误行红点 + 「处理失败：」红字；状态行
  「用时 0.7 秒」；输入框圆角卡片 + 占位提示——这些在真窗里都按预期画出来了。
- 这次回合本身因为运行环境是**只读文件系统**，后端报
  `Read-only file system (30)`，所以截图里那条错误是环境问题，不是面板渲染问题。
- 真窗里 0.80 灰的 composer 边框仍偏淡，于是把 `+CHAT-COMPOSER-BORDER-INK+` 从 0.80 改成
  **0.76**（0.76 × 255 ≈ 194）；圆角 / 留白 / 高度不变。

**验证**：

- `probe-panel-look` **10/10**：边框像素判定区间从 200–238 放宽到 185–238（0.76 的
  194 落在里面），输入框上沿仍数到 **1544 个**边框像素；留一张
  `dev/snapshots/panel-look.png`。
- `probe-chat-panel` **141/141**；`EIKONAL_RUN=0 ./run.sh` BUILD-OK +
  CORE-IS-LANGUAGE-NEUTRAL + CHAT-BACKEND-LOADED；`tools/check-style.py --scope main`
  175 文件 0 问题。

**没验到的**：真窗截图是在 0.80 下抓的；0.76 之后没有重新开真窗。阴影仍没做。

### 2026-10-17（输入框卡片边框 0.86 → 0.80 灰）

真窗截图里输入框卡片的 1px 边框几乎看不见（0.86 灰在白底上只剩一条很淡的影子）。
把 `+CHAT-COMPOSER-BORDER-INK+` 从 0.86 改成 **0.80**：边框仍在、还是淡灰，但能看出
卡片的边界；圆角 / 留白 / 输入区高度都没动。

**验证**：

- `probe-panel-look` **10/10**：输入框 x=17、上沿那一行仍数得到卡片边框像素（0.80 ×
  255 ≈ 204，落在 200–238 的判定区间里）；留一张 `dev/snapshots/panel-look.png`。
- `probe-chat-panel` **141/141**；`EIKONAL_RUN=0 ./run.sh` BUILD-OK +
  CORE-IS-LANGUAGE-NEUTRAL + CHAT-BACKEND-LOADED；`tools/check-style.py --scope main`
  175 文件 0 问题。

**没验到的**：真窗口里 0.80 的观感（本轮真窗截图是在 0.86 下抓的，只用来发现「几乎
看不见」）；没有加阴影。

### 2026-10-17（用户气泡横向内边距 12 → 14、最大宽度 85% → 82%）

dsh web 的用户气泡横向内边距是 16px、`userStack` 最大宽度是 82%；面板原来取 12 和 0.85。
这一轮只动横向：

- `+CHAT-USER-MESSAGE-BORDER-PADDING-X+` 12 → **14**；纵向仍 5（再大框顶就贴到页区上沿，
  见 +CHAT-TRANSCRIPT-VERTICAL-MARGIN+）。
- `+CHAT-USER-MESSAGE-MAX-WIDTH-FRACTION+` 0.85 → **0.82**，正好是 dsh 的 82% 上限。
- 圆角 20、浅蓝描边、时间位置、靠右的量法都没变；边框离面板右沿从 8 变 6 像素。

**验证**：

- `check-chat-user-message` 从 23 加到 **24/24**：新增「内边距 14/5、最大宽度 82%」；
  `probe-panel-look` **10/10**（蓝框仍不裁、框记录 y1=10）。
- `probe-chat-panel` **141/141**、`probe-chat-tail` **6/6**、`probe-chat-scroll` **12/12**；
  `EIKONAL_RUN=0 ./run.sh` BUILD-OK + CORE-IS-LANGUAGE-NEUTRAL + CHAT-BACKEND-LOADED；
  `tools/check-style.py --scope main` 175 文件 0 问题；留一张
  `dev/snapshots/panel-look.png`。

**没验到的**：真窗口里 14/5 内边距的观感（截图里变化很小）；短消息看不出 82% 上限。

### 2026-10-17（输入框卡片左右留白 8 → 16，照 dsh composer side clearance）

dsh web 的 composer 有 `--dsh-composer-side-clearance: 16px`；面板上一版卡片只离面板
8 像素，看起来几乎是整幅宽。这一轮把 `+CHAT-COMPOSER-INSET+` 从 8 改成 **16**：

- `CHAT-COMPOSER-PANE` 的 `:thickness` 从 9 改成 17（16 留白 + 1 边框），子 scroller 从
  99 改成 **83**（117 − 34）；卡片总高仍是 `*CHAT-INPUT-HEIGHT*`，`*CHAT-SCROLL-HEIGHT*`
  不动。
- 圆角 16、1px 淡灰边框、输入焦点 / 占位 / C-x e 布局都不变；只是卡片左右各多缩进 8 像素。
- 输入文字可见高度从 99 降到 83（约 2.1 行），写长了仍在自己的 scroller 里滚。

**验证**：

- `probe-panel-look` **10/10**：输入框 x=17（16 留白 + 1 边框，rack x=0）、上沿 y=1129
  数到 **1544 个**淡灰边框像素；留一张 `dev/snapshots/panel-look.png`。
- `probe-chat-panel` **141/141**、`probe-chat-tail` **6/6**、`probe-chat-scroll` **12/12**；
  `EIKONAL_RUN=0 ./run.sh` BUILD-OK + CORE-IS-LANGUAGE-NEUTRAL + CHAT-BACKEND-LOADED；
  `tools/check-style.py --scope main` 175 文件 0 问题。

**没验到的**：真窗口里窄一点的卡片和 83 像素输入区的观感；阴影没做。

### 2026-10-17（表格单元格内边距 4 → 8）

面板的表格单元格原来左右各留 4 像素，文字几乎贴着竖线；dsh web 的表格单元有更宽的
横向内边距。这一轮把 `+CHAT-TABLE-CELL-PADDING+` 从 4 改成 **8**：

- 列宽计算本来就加 `+CHAT-TABLE-CELL-PADDING+`，所以改一个数，表头 / 数据 / 行内 run
  的列边界一起变宽，`CHAT-TABLE-FIT-WIDTHS` 的总宽收缩逻辑照旧。
- 表头浅灰底、表头横线、表体底线、三列对齐都不受影响。

**验证**：

- `probe-table` **9/9**：三列对齐仍在 ±2 像素内（x1 16/17/18、x2 181/183/180、中心
  260/262/260），最右 x=289 ≤ 页右沿 1576；留一张 `dev/snapshots/panel-table.png`。
- `probe-chat-panel` **141/141**、`probe-chat-tail` **6/6**；
  `EIKONAL_RUN=0 ./run.sh` BUILD-OK + CORE-IS-LANGUAGE-NEUTRAL + CHAT-BACKEND-LOADED；
  `tools/check-style.py --scope main` 175 文件 0 问题。

**没验到的**：真窗口里 8 像素内边距的观感；表格外框 / 行底色没做。

### 2026-10-17（状态文案照 dsh：处理失败 / 已停止）

dsh web 的回合失败写 `message.turnProcess.failed`「处理失败」，被停止写
`message.stopped`「已停止」；面板原来分别写「出错：」「打断：」。这一轮把两处文案对齐：

- `CHAT-MESSAGE-LABEL`：`:error` → `处理失败：`，`:interrupt` → `已停止：`（行内前缀）。
- `CHAT-MESSAGE-FOLD-LABEL`：`:error` → `处理失败`，`:interrupt` → `已停止`（摘要兜底）。
- 颜色不变：失败红、停止灰；出错行前面的红点也不变。
- 回合请求打断**过程中**底下那行仍写「打断中……」，收尾落下的 `:interrupt` 说明才写
  「已停止：」—— 前者是请求状态，后者是结果状态。

**验证**：

- `check-chat-fold` **62/62**：两条精确文案改成
  `处理失败：3 行 / 13 字` 与 `已停止：3 行 / 13 字`；`CHAT-MESSAGE-DISPLAY-TITLE`
  对 `:error` 也改成「处理失败」。
- `probe-error-marker` 从 3 加到 **4/4**：行内有 `● 处理失败：`、红点与文案同一行、
  3215 个红色像素、还有一条 `已停止：这一回合被打断了。`；留一张
  `dev/snapshots/panel-error.png`。
- `probe-chat-panel` **141/141**、`probe-chat-tail` **6/6**；
  `EIKONAL_RUN=0 ./run.sh` BUILD-OK + CORE-IS-LANGUAGE-NEUTRAL + CHAT-BACKEND-LOADED；
  `tools/check-style.py --scope main` 175 文件 0 问题。

**没验到的**：真窗口观感；`:interrupt` 的正文仍是后端那句「这一回合被打断了。」，
只有标签改成「已停止」。

### 2026-10-17（出错行前面加一个红点，照 dsh 的 turnErrorRow）

dsh web 的出错行是「红点 + 红色「处理失败」+ 消息」；面板原来只有红色「出错：」前缀。
这一轮在出错行的前缀前面加了一个 **14 pt 的 `●`**（红色），与 dsh 的 turnErrorDot 对齐。

- `CHAT-DRAW-MESSAGE-UNFOLDED` 只在 `(and LABEL (eq KIND :ERROR))` 时先写 `● `，再写
  `出错：`；别的消息（提问 / 打断 / 系统消息）不加。
- 用**文本字符**而不是 `DRAW-CIRCLE*`：直接画在窗格上的墨不进输出历史，一滚就没
  （同 `CHAT-ICONS.LISP` 里那条实测）；`●` 是文本 run，跟着消息记录走。
- 字号压到 14，别让 26 号正文的圆点抢眼；颜色跟 `chat-message-ink` 走（报错红）。

**验证**：

- 新探针 `dev/repl/probe-error-marker.lisp` **4/4**：输出历史里有 `●`、`●` 与「出错：」
  同一行（y=16）、出错行数到 **2835 个**红色像素；留一张
  `dev/snapshots/panel-error.png`。
- `probe-chat-panel` **141/141**、`probe-chat-tail` **6/6**；
  `EIKONAL_RUN=0 ./run.sh` BUILD-OK + CORE-IS-LANGUAGE-NEUTRAL + CHAT-BACKEND-LOADED；
  `tools/check-style.py --scope main` 175 文件 0 问题。

**没验到的**：真窗口里的红点观感；`●` 是字体点，不是 dsh 的矢量 10px 圆。**文案在本轮末尾
已改成 dsh 的「处理失败」与「已停止」，见上面「状态文案」一条。**

### 2026-10-17（输入框卡片改成圆角 16，照 dsh composer）

上一版输入框卡片是 `outlining` 画的直角矩形；dsh web 的 composer 是圆角 16
（`--dsw-radius-lg`）。这一轮换成自定义 pane：

- 新类 `CHAT-COMPOSER-PANE`（`spacing-pane` 的子类）：`:thickness 9`，子 scroller 四周
  留 9 像素；卡片总高仍是 117（子 scroller 99），`*CHAT-SCROLL-HEIGHT*` 不动。
- `HANDLE-REPAINT :AFTER` 在离面板左 / 右 / 下 8 像素处画
  `DRAW-ROUNDED-RECTANGLE*`（半径 16、1px 淡灰、`FILLED NIL`）。**不在
  display-function 里 DRAW-RECTANGLE***：2026-10-17 在状态行上实测过那样会让 `C-x e`
  的重新布局不生效；`HANDLE-REPAINT` 是画边框的常规位置。
- 只改边框，不加阴影；输入文字、占位提示、焦点、C-x e 的布局都没动。

**验证**：

- `probe-panel-look` **10/10**：输入框 x=9（8 留白 + 1 边框）、上沿 y=1121 数到
  **1558 个**淡灰边框像素（圆角比直角少 25 个，正是四个角）；留一张
  `dev/snapshots/panel-look.png`。
- `probe-chat-panel` **141/141**、`probe-chat-tail` **6/6**、`probe-chat-scroll` **12/12**；
  `EIKONAL_RUN=0 ./run.sh` BUILD-OK + CORE-IS-LANGUAGE-NEUTRAL + CHAT-BACKEND-LOADED；
  `tools/check-style.py --scope main` 174 文件 0 问题。

**没验到的**：真窗口里圆角的观感（截图是离屏镜像）；阴影没做。**左右留白同日晚些
从 8 改成 16（照 dsh 的 composer side clearance），见上面「输入框卡片左右留白」一条。**

### 2026-10-17（用户气泡圆角 20；表格表体加一条底线）

- **用户气泡**：`+CHAT-USER-MESSAGE-BORDER-RADIUS+` 从 16 改成 **20**，照 dsh web 的
  `--dsw-radius-xl: 20px`（正文 14px）。面板正文 26 仍取同一个 token、不按字号放大；
  只描边不填底色的做法不变。
- **表格**：`CHAT-DRAW-MARKDOWN-TABLE` 在最后一条数据行下面再收一条 1px 浅灰底线
  （位置取 `光标 y - 1`，因为每行画完已经 `TERPRI` 到下一行顶）；没有数据行时不画。

**验证**：

- `probe-panel-look` **10/10**（蓝框不裁、圆角 20 后仍在上下 16 的页区内）、
  `probe-chat-panel` **141/141**、`probe-chat-tail` **6/6**；
  `check-chat-user-message` **23/23**；`probe-table` **9/9**（底线不改变表头/列对齐，
  最右仍 ≤ 页右沿）。
- `EIKONAL_RUN=0 ./run.sh` BUILD-OK + CORE-IS-LANGUAGE-NEUTRAL + CHAT-BACKEND-LOADED；
  `tools/check-style.py --scope main` 174 文件 0 问题。
- 留两张图：`dev/snapshots/panel-look.png`（圆角 20）、`dev/snapshots/panel-table.png`
  （表体底线）。

**没验到的**：真窗口里圆角 20 与底线的观感（截图是离屏镜像）；底线很淡，0.72 灰的
1px；表格外框 / 行底色没做。

### 2026-10-17（表格表头铺一层浅灰底）

dsh web 的 Markdown 表头有底色；面板的表头原来只有加粗和下面一条 `─`，跟表体一样白。
这一轮在表头那一行先铺一层 0.965 的浅灰圆角矩形（半径 4），再把表头文字画上去。

- 渲染层 `CHAT-DRAW-MARKDOWN-TABLE`：列宽 / 表头样式算好之后，先按 `:TABLE` 的
  `:HEADER` 行高（`TEXT-STYLE-ASCENT + TEXT-STYLE-DESCENT`）画一条
  `DRAW-ROUNDED-RECTANGLE*`，再把光标放回表头左上，照常画文字。矩形进输出历史，滚动
  / 重放后还在。
- 颜色是 `+CHAT-TABLE-HEADER-INK+`（0.965 灰）；表体仍是白底。

**验证**：

- `probe-table` 从 8 加到 **9/9**：在表头那行的矩形范围里数到 **1236 个** 240–252 的
  浅灰像素（0.965 × 255 ≈ 246）；其余 8 条（表头 / 数据 / 横线 / 竖线 / 三列对齐 /
  不探出页区 / 行内 run）仍过；留一张 `dev/snapshots/panel-table.png`。
- `probe-chat-panel` **141/141**、`probe-chat-tail` **6/6**；
  `EIKONAL_RUN=0 ./run.sh` BUILD-OK + CORE-IS-LANGUAGE-NEUTRAL + CHAT-BACKEND-LOADED；
  `tools/check-style.py --scope main` 174 文件 0 问题。

**没验到的**：真窗口里 0.965 的浅灰是否够看得见（截图里比较淡）；表格外框 / 行底色没做。

### 2026-10-17（输入框包一张 composer 卡片：8px 留白 + 1px 淡灰边）

dsh web 的输入框是一张浮在面板底部的 composer 卡片（圆角、边框、四周留白）；面板原来是
一块直接铺满宽度的白底文本窗格，只有上面一条 2px 灰分隔线，看起来像「编辑区」而不是
「输入卡片」。这轮给它包一层卡片：

- `MAKE-CHAT-RACK` 里把输入 scroller 套进 `(spacing 8)` + `(outlining :thickness 1)`：
  距面板左 / 右 / 下各 8 像素，卡片边框取 0.86 的淡灰（`+CHAT-COMPOSER-BORDER-INK+`）。
- 卡片总高仍是 `*CHAT-INPUT-HEIGHT*`：内层 scroller 从 117 改成 99（少 2×8 + 2×1），
  所以 `*CHAT-SCROLL-HEIGHT*` 不用动，对话区高度、状态行、分隔线位置都不变。
- 当时卡片是**直角**的（McCLIM 的 `outlining` 只给矩形边框，没有圆角），也没有阴影；
  同日晚些改成圆角 16，见上面「输入框卡片改成圆角」一条。

**验证**：

- `probe-panel-look` 从 8 加到 **10/10**：输入框 x=9（8 留白 + 1 边框，rack x=0）、
  输入框上沿 y=1121 那一行数到 **1583 个**淡灰边框像素；留一张
  `dev/snapshots/panel-look.png`。
- `probe-chat-panel` **141/141**（输入框焦点/光标/占位/发送都没受影响）、
  `probe-chat-tail` **6/6**、`probe-chat-scroll` **12/12**；
  `EIKONAL_RUN=0 ./run.sh` BUILD-OK + CORE-IS-LANGUAGE-NEUTRAL + CHAT-BACKEND-LOADED；
  `tools/check-style.py --scope main` 174 文件 0 问题。

**没验到的**：真窗口里卡片的观感（截图是离屏镜像）；圆角/阴影没做；卡片左右只缩进 8 像素，
比 dsh web composer 两侧的留白窄。

### 2026-10-17（表格单元格里的行内 Markdown：粗体 / 行内代码 / 链接）

上一版表格只把单元格当纯文本，`**foo**` / `` `code` `` / `[链接](url)` 会按字面量显示。
这一版把解析层的行内 run 带进表格：

- **解析层**：`:TABLE` 块除了 `:HEADER` / `:ROWS`（纯文本，给审计和量宽用）外，多存
  `:HEADER-RUNS` / `:ROW-RUNS`（每个单元格是 `CHAT-MD-INLINE` 的 run 表）。
- **渲染层**：
  - `CHAT-RUNS-TEXT` 把 run 表拼回纯文本，用来算列宽 / 截断 / 补空格；`CHAT-TABLE-DRAW-CELL`
    把光标摆到「单元格左沿 + 对齐偏移」，用 `CHAT-DRAW-MARKDOWN-RUNS` 画 run，再把光标
    摆到「单元格左沿 + 列宽」—— 所以粗体、行内代码、链接都不会把列边界推歪。
  - 单元格放不下时退回纯文本截断补「…」（保留列宽，不溢出）。
  - 表头仍是 Bold；表头里的行内 run 也会保留。
- 探针的表格样例改成 `**foo** | 12 | `code`` 和 `中文 | 3 | [链接]`，并量三列的对齐。

**验证**：

- `dev/repl/probe-table.lisp` 从 5 加到 **8/8**：
  - 表体里的粗体 / 行内代码 / 链接都找得到；
  - 第一列左沿 16/17/18（±2）、第二列右沿 181/183/180（±2）、第三列中心 260/262/260（±2）；
  - 最右 x=289 ≤ 页右沿 1576，竖线与表头横线都在。
- `check-chat-markdown` **27/27**；`probe-chat-panel` **141/141**；
  `EIKONAL_RUN=0 ./run.sh` BUILD-OK + CORE-IS-LANGUAGE-NEUTRAL + CHAT-BACKEND-LOADED；
  `tools/check-style.py --scope main` 174 文件 0 问题。

**没验到的**：列宽仍按纯文本量（粗体 / 行内代码和正文同一套 Noto Mono，宽度一致；将来
换成比例字体就会偏）；单元格里的图片 / 公式没有做。

### 2026-10-17（Markdown 表格：表头加粗、竖线、表头横线，按像素对齐）

dsh web 的 Markdown 表格是有表头、边框和对齐的；面板原来把 `| a | b |` 当普通正文，
竖线一字排开、完全看不出列。这一轮把表格认出来并画成一张对齐的表。

- **解析层**（`code/chat/markdown.lisp`）：新增 `CHAT-MD-TABLE-CELLS` /
  `CHAT-MD-TABLE-ALIGN` / `CHAT-MD-TABLE-START-P`。表头行 + 对齐分隔行（`---` / `:---` /
  `---:` / `:---:`）认成 `:TABLE` 块，后面的数据行并进去，直到列数不匹配或行里没有 `|`。
  单元格暂存**纯文本**（行内 `**` / 代码先不解析，渲染层也不做富文本）。
- **渲染层**（`chat.lisp` 的 `CHAT-DRAW-MARKDOWN-TABLE`）：列宽按每列最宽单元格的像素宽
  算（中英文混排也能对齐），总宽超过页宽就从最宽列开始缩，单元格放不下补「…」；表头用
  `:HEI` Bold，竖线 `│` 与表头横线 `─` 用浅灰；数据行按分隔行的 `:LEFT` / `:RIGHT` /
  `:CENTER` 对齐。
- 表格只占内容需要的宽度，不强行撑满页宽；表格后接正文从页区左沿重新开始。

**验证**：

- `check-chat-markdown` 从 25 加到 **27/27**：表格头 / 对齐 / 行解析，以及「没有分隔行
  不算表格」。
- 新探针 `dev/repl/probe-table.lisp` **5/5**：表头、数字 / 中文数据、表头横线、竖线、最右
  x=306 ≤ 页右沿 1576；留一张 `dev/snapshots/panel-table.png`。
- `probe-chat-panel` **141/141**、`probe-chat-tail` **6/6**、`probe-chat-scroll` **12/12**、
  `probe-code-block` **4/4**、`probe-markdown-indent` **6/6**；`EIKONAL_RUN=0 ./run.sh`
  BUILD-OK + CORE-IS-LANGUAGE-NEUTRAL + CHAT-BACKEND-LOADED；`tools/check-style.py
  --scope main` 174 文件 0 问题。

**没验到的**：单元格里的行内 Markdown（粗体 / 行内代码 / 链接）在这一版还是字面量；表格
没有外框 / 行底色；列数不齐的表格会在不齐的那一行截断、后面按正文画。**同日晚些补了行内
run，见上面「表格单元格里的行内 Markdown」一条。**

### 2026-10-17（Markdown 标题上下补一档空行：没写空行时也不贴住正文）

dsh web 的标题有上下 margin；面板只按 Markdown 的空行给间距，所以模型写成
`# 标题` 紧接正文、或正文紧接 `## 标题` 时，标题会贴住相邻段落。字号按比例调大之后
这个问题更明显。

- `CHAT-DRAW-MARKDOWN` 现在记着上一个块：画标题前，若上一块不是 `:BLANK`，先 `TERPRI`
  补一档；画完标题后，若下一块不是 `:BLANK`，也补一档。已经有空行的不重复补。
- 代码块分组那条路也把 `previous` 设为最后一条 `:CODE`，后面紧接标题时同样补。
- 只补标题这一种块；段落、列表、引用的间距仍按 Markdown 原文。

**验证**：

- 新探针 `dev/repl/probe-heading-spacing.lisp` **3/3**：`# 大标题` 后紧接正文的 gap=43、
  `## 小标题` 与上一段的 gap=43、与下一段的 gap=43（未补时贴在一起）；留一张
  `dev/snapshots/panel-heading.png`（同时能看到 39/35 两档标题）。
- `check-chat-heading-font` **21/21**；`probe-heading-bold` **5/5**；
  `probe-chat-panel` **141/141**；`EIKONAL_RUN=0 ./run.sh` BUILD-OK +
  CORE-IS-LANGUAGE-NEUTRAL + CHAT-BACKEND-LOADED；`tools/check-style.py --scope main`
  173 文件 0 问题。

**没验到的**：真窗口里标题的观感（截图是离屏镜像）；标题上下各一档空行比 dsh web 的
24/12 px margin 略大（面板一行 39 px），没有做半行微调。

### 2026-10-17（Markdown 标题字号照 dsh web 的比例：39/35/33/26）

dsh web 的 markdown 标题是 21/19/18/14 px（正文 14），比例 1.5 / 1.36 / 1.29 / 1.0。
面板正文 26，原来取 +8/+5/+3/+1（34/31/29/27）：H1 比 dsh web 的比例小一截，H4 反而比
正文大一档。现在按同一比例重排：

  H1 39、H2 35、H3 33、H4/H5/H6 26（仍用 Noto Sans CJK SC Bold，靠字重区分）

- 新增 `+CHAT-HEADING-SIZE-STEPS+` 与纯函数 `CHAT-HEADING-SIZE`；`CHAT-DRAW-MARKDOWN-BLOCK`
  的 `:heading` 分支改用它，不再在分支里写 `case`。
- 标题的字体族仍是 `:HEI`（真正的 Bold 文件），正文与标题内嵌 run 的族不受影响。

**验证**：

- `check-chat-heading-font` 从 20 加到 **21/21**：新增「H1…H6 = 39/35/33/26/26/26」；
  `probe-heading-bold` **5/5**（标题仍只画一遍、后面正文回左边距）。
- `probe-chat-panel` **141/141**；`EIKONAL_RUN=0 ./run.sh` BUILD-OK +
  CORE-IS-LANGUAGE-NEUTRAL + CHAT-BACKEND-LOADED；`tools/check-style.py --scope main`
  172 文件 0 问题。

**没验到的**：真窗口里大标题换行/与上下段的间距（截图没有专门的标题页；尺寸是纯函数
钉住的）；标题的上下留白没有按 dsh web 的 margin 调，仍靠 Markdown 里的空行。

### 2026-10-17（过程总账前面加状态词：已完成 / 已思考）

dsh web 的 turn-process 标题是「已完成，用时 …」/「已思考」；面板那一行原来只有
「N 次工具调用 · N 条消息」，少了那个状态词。用户 2026-10-13 明确要保留计数，所以做成
**状态词 + 计数**的混合行，不删计数：

  `已完成 · N 次工具调用 · N 条消息 · N 个 subagent`
  `已思考 · N 条消息`

- `CHAT-PROCESS-GROUP-SUMMARY`（`code/chat/fold.lisp`）：整串里只要有工具调用 / 工具结果 /
  subagent 就写「已完成」，否则写「已思考」；后面的计数照旧只报非零项。单条过程行仍走
  `CHAT-MESSAGE-FOLD-SUMMARY`，不受影响。
- 这一行仍由 `CHAT-DRAW-FOLD-LINE` 画成灰字、无边框、无箭头；总账行本来就没有行首图标
  （与 dsh web 一致）。
- 在 560 宽的面板上「已完成 · 1 次工具调用 · 3 条消息」仍放得下，不会被截成省略号。

**验证**：

- `check-chat-fold` **62/62**：四条总账文案改成带状态词；「只有思考」是
  `已思考 · 2 条消息`，「有工具结果」是 `已完成 · 2 条消息`，单条过程行仍照旧。
- `probe-chat-panel` **141/141**；`probe-panel-look` **8/8**（默认状态标准像里两条总账
  现在写「已完成 · …」）；`probe-chat-tail` **6/6**；`EIKONAL_RUN=0 ./run.sh` BUILD-OK +
  CORE-IS-LANGUAGE-NEUTRAL + CHAT-BACKEND-LOADED；`tools/check-style.py --scope main`
  172 文件 0 问题。

**没验到的**：真窗口里看这一行（截图是离屏镜像）；dsh web 的「已完成，用时 …」里的用时
没有搬过来 —— 面板的用时在回合那一级的状态行。

### 2026-10-17（运行状态行：鲸鱼图标 + 蓝色字，照 dsh web 的 RunningWhaleTail）

dsh web 跑着时那行是「鲸鱼尾 + 深度求索中，用时 …」，鲸鱼尾是 `RunningWhaleTail` 的
SVG path（APNG 动画的静态回退），字是 deep-diving 蓝色。上一轮只把文案改对，这轮把图标和
颜色补上。

- `chat-icons.lisp` 新增 `+CHAT-WHALE-CURVES+` / `+CHAT-WHALE-POINTS+` / `:whale` 档：
  照 dsh web `M8.844 13.742 …` 那条 path 的 15 段三次曲线，按 6 段采样成折线，在 16×16
  网格上画线稿（线宽同其它图标）。不是拿字符/椭圆拼的近似。
- `display-chat-status`：会话 `:running` 且**没有请求打断**时，在状态行最左边画 26 px
  的鲸鱼；文字从图标右边起排并改成蓝色。请求打断中不画鲸鱼、字回黑色；回合收尾后照旧
  黑字用量。
- 图标是直接画在状态行上的（不滚），状态行 `:display-time T`，每次刷新重画。

**验证**：

- 新探针 `dev/repl/probe-running-status.lisp` **3/3**：那行写「深度求索中，用时 N 秒」、
  整行有蓝色像素、左边图标那一小条有蓝色像素；留一张 `dev/snapshots/panel-running.png`。
- `probe-chat-panel` 从 140 加到 **141/141**（新增「运行行左边画了鲸鱼图标」）；
  `check-chat-status` **16/16**；`probe-chat-tail` **6/6**、`probe-chat-scroll` **12/12**、
  `probe-code-block` **4/4**、`probe-markdown-indent` **6/6**；`check-chat-fold`
  **62/62**、`check-chat-user-message` **23/23**、`check-chat-markdown` **25/25**；
  `EIKONAL_RUN=0 ./run.sh` BUILD-OK + CORE-IS-LANGUAGE-NEUTRAL + CHAT-BACKEND-LOADED；
  `tools/check-style.py --scope main` 171 文件 0 问题。

**没验到的**：dsh web 那只鲸鱼是 APNG 动画，这里是静态线稿；真窗口里肉眼看鲸鱼尾部是否
一眼认得出（截图放大后是鲸鱼尾的形状，但 26 px 下比较小）。

### 2026-10-17（Markdown 列表 / 引用的悬挂缩进；引用整块左边一条竖线）

列表项 / 引用原先只把 `• ` / `1. ` / `│ ` 写在行首，长起来交给窗格 `:wrap`，续行回到
页区左沿（16），看起来像另起一段、而不是同一项。dsh web 的列表续行与首行文字对齐、引用
则是一整块 `border-left`。

- `CHAT-DRAW-MARKDOWN-INDENTED-BLOCK`：行首标记照旧画在页区左沿，正文用
  `WITH-TEMPORARY-MARGINS :left (:absolute indent)` 把**这一块的页区左沿**挪到标记右边，
  于是 `:wrap` 的续行和第一行文字对齐；画完把光标 x 摆回原处（y 已由 `TERPRI` 往下走一
  行）。列表 / 有序列表都走这条。
- **引用不再画 `│ ` 字符**：`:bar t` 时在整块左边画一条 2 像素竖线（一条输出记录，从块顶
  到块底），每行都有、滚动/重放后还在；竖线画在标记宽度以内，不压正文。整块文字仍用灰
  色。
- 临时页区只改左沿，右沿不变；页区在 `WITH-TEMPORARY-MARGINS` 出栈后恢复。

**验证**：

- 新探针 `dev/repl/probe-markdown-indent.lisp` **6/6**：长列表项正文记录高 162（折行）、
  正文最左 x=57 在行首标记 x=26 右边；长引用正文高 121、竖线记录 (20 262 22 385)、正文
  x=57 在竖线右边。留一张 `dev/snapshots/panel-markdown-indent.png`。
- `probe-chat-panel` **140/140**、`probe-chat-tail` **6/6**、`probe-chat-scroll` **12/12**、
  `probe-code-block` **4/4**；`check-chat-markdown` **25/25**、`check-chat-fold` **62/62**、
  `check-chat-user-message` **23/23**；`EIKONAL_RUN=0 ./run.sh` BUILD-OK +
  CORE-IS-LANGUAGE-NEUTRAL + CHAT-BACKEND-LOADED；`tools/check-style.py --scope main`
  171 文件 0 问题。

**没验到的**：嵌套列表（解析层本来就不支持）；多行引用（每行一个 `>`）会各画各的竖线，
相邻两块之间可能留一道小缝，只有「一条长引用折行」这一种验过；真窗口里肉眼看缩进。

### 2026-10-17（运行文案照 dsh web；用户蓝框圆角 16、左右 12）

- **运行状态那一行**：原来写「思考中…… 12.3 秒」，dsh web 的运行文案是
  `chat.deepDivingFor`「深度求索中，用时 {duration}」；改成 `深度求索中，用时 12.3 秒`。
  C-c C-c 打断中仍写「打断中…… 12.3 秒」（那是请求打断，不是运行）。收尾后的
  「用量 + 用时」不动。
- **你自己的消息蓝框**：原来圆角是 CLIM 默认的 7、左右内边距 8，看着还是个直角框、字贴
  着边。改成**圆角 16**、左右各 **12**（更接近 dsh web 用户气泡的 20px 圆角 / 16px 内边距，
  但仍是用户要的「只描边、不填底色」）；上下内边距仍是 5 —— 对话区上边距只有 16，再大框
  的上边就贴到窗格顶了。框离面板右沿因此从 12 变成 8 像素，仍留着一档。

**验证**：

- `check-chat-status` **16/16**：跑着那行含「深度求索中 / 用时 / 秒」，新回合开始也回到
  「深度求索中」；收尾的用量与用时不变。
- `probe-panel-look` **8/8**（默认状态标准像更新：蓝框圆角、占位提示）；`probe-chat-panel`
  **140/140**、`probe-chat-tail` **6/6**、`probe-chat-scroll` **12/12**、
  `probe-code-block` **4/4**；`check-chat-fold` **62/62**、`check-chat-user-message`
  **23/23**、`check-chat-markdown` **25/25**；`EIKONAL_RUN=0 ./run.sh` BUILD-OK +
  CORE-IS-LANGUAGE-NEUTRAL + CHAT-BACKEND-LOADED；`tools/check-style.py --scope main`
  170 文件 0 问题。

**没验到的**：真窗口里肉眼看圆角 16 与运行文案（截图是离屏镜像；文案只在回合跑着时出现，
没在真窗口跑一整回合）。

### 2026-10-17（空输入框显示 dsh 式灰色占位提示）

dsh web 的 composer 空着时有一行灰色占位文案（「发消息或创建任务, / 调用指令, @ 文件或
对话」）。面板的输入框空着时只有一个 `❯` 和光标，看不出这里可以写什么；info 行在有会话
时又只写目录与模型名。

- `climacs-clim-view` 新增 `%PLACEHOLDER` / `VIEW-PLACEHOLDER`（缺省 NIL，编辑器不用）：
  纯装饰，不进布局、不进光标几何、不进缓冲区。
- `DRAW-LINE` 在**第一条空行**、且 `BUFFER-TEXT` 为空时，用灰色在提示符之后画它；因为
  输入框的光标是**实心方块**，占位提示往后让一个字符格，不然「发」会被光标块盖掉（实测
  截图里只剩「消息…」）。输入一个字之后 `BUFFER-TEXT` 非空，下一次重画就不再画。
- 聊天输入框把它设成短版 **「发消息…」**；info 行仍写目录 / 模型名，两处不重复。

**验证**：

- `probe-panel-look` 从 6 项加到 **8/8**：视图上确实有 `"发消息…"`、输入框第一行数到
  **686 个灰色像素**；默认状态标准像 `dev/snapshots/panel-look.png` 更新（光标 + 「发消息…」）。
- `probe-chat-panel` **140/140**、`probe-chat-tail` **6/6**、`probe-chat-scroll` **12/12**、
  `probe-code-block` **4/4**；`check-chat-fold` **62/62**、`check-chat-user-message`
  **23/23**；`EIKONAL_RUN=0 ./run.sh` BUILD-OK + CORE-IS-LANGUAGE-NEUTRAL +
  CHAT-BACKEND-LOADED；`tools/check-style.py --scope main` 170 文件 0 问题。

**没验到的**：真窗口里输入一个字、再退格退光时占位提示的出现 / 消失（探针只验了空着时
的文案与像素；条件在 `DRAW-LINE` 里按 `BUFFER-TEXT` 是否为空判断）。

### 2026-10-17（围栏代码块照 dsh web 画成一整张浅灰卡片）

dsh web 的 Markdown 代码块是一整块浅灰卡片：语言标签在左上角、代码在下面、右侧还有复制
按钮。面板原来把围栏里每一行各画成一个 `:CODE` 块，只缩进四格、用暗红正文画，行与行之间
没有「这是一整块」的视觉边界 —— 一段代码看起来像缩进过的普通段落。

- **相邻 `:CODE` 块并成一组**（`chat-draw-markdown`）：`chat-markdown-blocks` 仍一行一个
  `:CODE` 块（语言只在首行给），界面把连续的几块收成一组交给
  `CHAT-DRAW-MARKDOWN-CODE-BLOCK`。
- **卡片是一条输出记录**（`with-output-to-output-record` + `STREAM-ADD-OUTPUT-RECORD`）：
  先画浅灰底 + 一圈更浅的描边，再画语言标签和代码行 —— 直接画矩形不进输出历史，滚一下
  就没了（同 2026-10-16「我发的消息蓝框」那条实测）。卡片满页宽（左沿 = 正文左沿，右沿 =
  页区右沿），内边距 12/8，圆角 8，上下各留 6 像素。
- **代码字比正文小一档**：`+CHAT-CODE-FONT-SIZE+` = 22（正文 26），照 dsh web 的
  11px 对 14px；语言标签再小一档、灰色。代码仍用原来的暗红，不做语法高亮 / 复制按钮。
- **长代码行自己按字符宽度切段**（`CHAT-CODE-LINE-CHUNKS`）：窗格是 `:wrap`，但 CLIM
  折出来的续行从页区左沿（16）起排，不会从卡片代码内边距（x0+12）起排；长行会贴着卡片
  左边，像漏出去了。按可用宽度逐字符切段、每段从同一个 x 画，段数就是卡片里的显示行数，
  卡片高度不再估折行，续行也保持缩进。
- 画完把光标挪到卡片下方（卡片底 + 6），后面的正文不会压在卡片上。

**验证**：

- 新探针 `dev/repl/probe-code-block.lisp` **4/4**：代码块是一条非文本卡片记录 (15 231
  1577 337)、代码文本记录落在卡片里面 (31 264 189 297)、卡片下面还有后续正文、卡片
  内部取色是浅灰（不是白底）；留一张标准像 `dev/snapshots/panel-code-block.png`。
- `probe-chat-panel` **140/140**、`probe-chat-tail` **6/6**（续画/整段重放仍逐像素一致）、
  `check-chat-markdown` **25/25**、`check-chat-fold` **62/62**、`check-chat-user-message`
  **23/23**；`EIKONAL_RUN=0 ./run.sh` BUILD-OK + CORE-IS-LANGUAGE-NEUTRAL +
  CHAT-BACKEND-LOADED；`tools/check-style.py --scope main` 169 文件 0 问题。

**没验到的**：真窗口里长代码行折行后的观感（探针用 1600 宽、代码行没折；窄面板按字符
切段的逻辑没有单独截一张图）；复制按钮 / 语法高亮 / 横向滚动都没有做 —— 只对齐了「一整
块灰底卡片」这个形。

### 2026-10-17（滚动归属：翻上去看历史时，新消息不把人拽回底部）

dsh web 的 README「滚动归属」写得很清楚：读者在底部时新内容跟着走；读者翻上去看历史时，
新消息不改变阅读位置；提交输入会恢复跟随。面板原来**每次整段重放都落到新底部** —— 实测
把滚动位置放到 5000，追加一条再刷新，y 直接跳到新的 MAX-Y（11547.5），读历史时来一条消息
就被甩回末尾。

- `CHAT-TRANSCRIPT-SCROLL-STATE` / `CHAT-TRANSCRIPT-RESTORE-SCROLL`（`chat.lisp`）：读
  `SHEET-DELTA-TRANSFORMATION` + `UNTRANSFORM-POSITION` 得当前 y，内容高 − 视口高得
  MAX-Y；**AT-BOTTOM-P 留 2 像素容差**（scroller 坐标是分数）。重画前记下，重画后：原来在
  底部 → 取**新的** MAX-Y；原来在上面 → 恢复旧 y，再拿新上限夹一次。
- `REFRESH-CHAT-TRANSCRIPT`（整段重放）与 `REFRESH-CHAT-TRANSCRIPT-LIVE`（跑着时只续画
  尾巴）都走这一对；`APPEND-CHAT-TRANSCRIPT-MESSAGE` 显式 `:FOLLOW T`（提交输入恢复跟随）；
  `SHOW-CHAT-SESSION` 只在**换了会话**时跟底，同一条会话重画（切回同一锚点 / 面板重画）
  保持读者位置。
- **状态行右端的 `↓` 回到底部按钮**（dsh web 那个浮动圆钮的等价物，放在始终可见的状态
  行上，省一块浮动窗格）：`DISPLAY-CHAT-STATUS` 在读者翻上去时把 `↓` 靠右画在状态文字
  后面，并把它的横向区间记进 `*CHAT-STATUS-BUTTON-REGIONS*`；`HANDLE-EVENT` 撞到就
  `CHAT-SCROLL-TRANSCRIPT-TO-BOTTOM` 再刷状态行；M-x 另有 `COM-CHAT-SCROLL-TO-BOTTOM`。
  `SCROLL-EXTENT :AFTER` 负责读者自己滚（滚轮 / 拖动）后刷新状态行；`*CHAT-PANE-DRAWING*`
  在面板重画（已持锁）时把这条刷新压住，否则同一把非递归锁会报 recursive lock。
- 探针 `probe-chat-panel` 第 7 节的几何检查顺手改对：状态行该拿 **viewport** 的下缘量，
  不再拿 transcript 的内容外接矩形 —— 修好滚动归属后，探针跑到那里时读者可能翻在上面，
  内容矩形会伸到 viewport 外面。

**验证**：

- 新探针 `dev/repl/probe-chat-scroll.lisp` **12/12**：整段重放翻在上面 5000→5000、在底部
  11547.5→11629.5；增量续画 5000→5000、在底部 11706.5→11781.5；提交自己那条 5000→
  11835.5；翻上去时状态行出现 `↓` 区间 `(1565 1591)`，点一下 `11835.5` 回到底部、箭头
  收掉。
- `probe-chat-panel` **140/140**；`probe-chat-tail` **6/6**（续画与整段重放仍逐像素一致）；
  `probe-blue-box-scroll` **4/4**（长会话末尾蓝框在可视区）。
- `check-chat-fold` **62/62**、`check-chat-user-message` **23/23**；
  `EIKONAL_RUN=0 ./run.sh` BUILD-OK + CORE-IS-LANGUAGE-NEUTRAL + CHAT-BACKEND-LOADED；
  `tools/check-style.py --scope main` 169 文件 0 问题。

**没验到的**：真窗口里滚轮/拖动滚动条之后的行为（探针用 `SCROLL-EXTENT` 摆位置，不走真实
滚轮事件）；回到底部是状态行右端的一个 `↓` 文字按钮，不是 dsh web 那个浮在正文右下角的
圆形按钮（位置不同，动作相同）。

### 2026-10-17（对话区上下也留一档：16，第一项不再贴着窗格顶边）

用户把这一轮的目标定成「和 dsh 面板对齐」。先把两边的**滚动区留白**对了一遍：dsh web 的
对话滚动区是 `padding:16px <左右>`（`ChatView` 的 `.EvIC1a_scroll`），**上下也各 16**；
面板这边只有 `TEXT-MARGINS` 的左右两档（2026-10-16 定的 16 + 墨余量 8），上下沿用 CLIM
默认的 **5**。于是会话第一项贴着窗格顶边 —— 你自己那条带浅蓝框的，框的上边直接被裁掉
（探针实测框记录 y1=-1），最后一项也一直顶到状态行上沿。

- **`code/gui/mcclim-esa/chat.lisp`**：新增 `+CHAT-TRANSCRIPT-VERTICAL-MARGIN+` = **16**，
  并把 `chat-transcript-pane` 的 `TEXT-MARGINS` 补成四边：`:top (:absolute 16)`、
  `:bottom (:relative 16)`（左/右不动）。CLIM 的 `:absolute`/`:relative` 方向不能写反
  —— 上边用 `:absolute` 是「离窗格顶边的 y」，下边用 `:relative` 是「离窗格底边的距离」；
  两个都写 `:absolute` 会把底沿钉在 y=16、页区高度变负。页区因此从 y=16 开始、在
  「窗格高 − 16」结束，第一项与最后一项都留出和左右同一档的呼吸空间。
- **顺带收口的两条旧红**：状态行与对话区那 **1 像素**重叠（`probe-chat-panel` 第 7 节）
  在页区高度取整变化之后消失（对话区下沿与状态行上沿现在正好 1067/1067）；分隔线那条
  「有色像素占比 0.50」是 2 像素灰条落在半像素坐标上只画满一行，不是线没画 —— 探针改成
  「至少一整行 ≥ 90% 有色」，并保留一行/两行的说明。
- **`dev/bootstrap.lisp` / `run.sh`**：编译缓存从**工作区根**的 `_eikonal-fasl/` 挪到
  **本 checkout** 的 `_eikonal-fasl/`。本会话沙箱只允许写 checkout，改过源码后第一次编译
  写到上一级会直接 `Read-only file system`；源码树仍注册整个工作区。`probe-chat-panel`
  收尾那张图也改落到 `dev/snapshots/`，不再往 `_icon-cmp/` 写（同上，那个目录在 checkout
  外面）。

**验证**：

- 新探针 `dev/repl/probe-panel-look.lisp` **6/6**：页区上/下各 16、页区真的从 y=16 到
  「窗格高 − 16」、最上面的文本记录 y1=16、蓝框记录 y1=10（都不是被裁剩的半条）、窗格最上面 8 行是干净白底；同时留
  一张默认状态的标准像 `dev/snapshots/panel-look.png`（你的消息 + 过程总账 + 中间叙述 +
  正式回答）。
- `dev/repl/probe-chat-panel.lisp`（offscreen）**140/140**：状态线那 1 像素重叠转绿；
  分隔线那条按「至少一整行」判也转绿（最好一行 1.00）。
- `dev/audits/check-chat-fold.lisp` **62/62**、`dev/audits/check-chat-user-message.lisp`
  **23/23**；`EIKONAL_RUN=0 ./run.sh`：**BUILD-OK** + `CORE-IS-LANGUAGE-NEUTRAL` +
  `CHAT-BACKEND-LOADED: dsh (STANDARD)`。
- **要重启 eikonal 才生效**（`TEXT-MARGINS` 在窗格创建时定）。

**没验到的**：真窗口里肉眼看第一项/最后一项的上下留白（探针与截图都是离屏镜像）；dsh web
在窄面板下用的是 `side-clearance + 16`（8+16=24），这里仍按用户 2026-10-16 定的 **16**，
没有跟着视口宽度变。

### 2026-10-17（行首图标照 dsh web 的线稿**画**：字符做不出地球、清单、文档框）

用户第三次提「图标和 dsh web 仍然没有对齐」。先把两边**都渲染成图**比了一遍（dsh web 那边
从 `packages/client/ui-primitives/src/icons/index.tsx` 的 SVG 用 rsvg 渲染，面板这边从字体
里排字），对出来的差是硬的：

| 行 | dsh web 画的是 | 面板原来那个字 |
|---|---|---|
| `web_search` | **子午线地球** | `⊕`（圆圈加号） |
| `run_code` | **井号** | `λ` |
| `bash` / `pwsh` | **圆角框里的 `>_`** | `❯` |
| `read` / `web_fetch` | **带两条横线的文档框** | `▤` |
| `todo_write` | **清单**（两个圆环 + 两条横线），标题「更新任务清单」 | 没有这一档，落到 `✦` |
| 上下文注入 | 文档框 + 下箭头 | 没有这一档 |

根子不在「选错了字符」：字体里**根本没有**能对的单字符 —— 🌐 / 🜨 / 🌍 在 Noto Sans Mono
CJK SC 与 DejaVu Sans Mono 里都缺（用 fontTools 查 cmap 实测），文档框、方框终端、清单同理。
所以照用户选的路子改成**画**：

- 新 `code/gui/mcclim-esa/chat-icons.lisp`：每一档在 **16×16 网格**上按那些 SVG 自己的几何
  重画（放大镜 = 圆 + 柄；地球 = 外圆 + 竖椭圆子午线 + 赤道；文档 = 圆角矩形 + 两横；
  终端 = 圆角框 + `>` + `_`；铅笔 = 斜笔杆 + 笔尖 + 底线；代码 = 井号；清单 = 两圆环 + 两横；
  问号 = 外圆 + 圈里的 `?`；**思考 = 照那条 path 拍平的交织环结 + 中心一点**（不是拿椭圆拼的近似：外轮廓填墨、五个挖空用背景色填掉）；别的 = 三颗四角星）。
  每个分支上方注明它描的是哪个 SVG 与控制点来源。
- **方框边长 = 正文字号（26）**，不是照搬 web 的 16：那边 14 px 图标挨着 ~10 px 的大写字高
  （约 1.4 倍），面板正文 26、字高约 19，等比就是 26 上下。先照搬 16 画出来明显小一号，
  改 26 之后与 web 的观感一致。
- 图标与正文**两段分开画**：图标先收进一条输出记录再 `STREAM-ADD-OUTPUT-RECORD` 挂到输出
  历史（直接画不进历史，面板一滚就没了 —— 与 2026-10-16 那条用户消息框同一个坑）。
  `CHAT-DRAW-FOLD-LINE` 的 `icon` 参数从「图标字符串」变成「哪一档」，宽度预算改按方框算。
- **`+chat-category-glyphs+` 那张字符表删掉**（连同 `CHAT-CATEGORY-GLYPH` /
  `CHAT-CATEGORY-ICON-STRING` / `+CHAT-FOLD-ICON-BOOST+` / `CHAT-FOLD-ICON-TEXT-STYLE`）：
  图标不再是字，也就不再有「放大一档字号」这回事。
- `todo_write` 补上档位与标题：`EIKONAL.CHAT` 的 `CHAT-TOOL-DISPLAY-CATEGORY` 加 `:checklist`、
  标题表加「更新任务清单」（照 dsh web 的 `todo.rowTitle`）。

**验证**：新审计 `dev/audits/check-chat-icons.lisp` 把十档逐个离屏渲染成点阵，**10/10 有墨**
（认不出/画空会当场现形）；新探针 `dev/repl/probe-chat-icons.lisp` 把九条工具行 + 一条思考
真画在面板上、留一张 PPM 给人看（`_icon-cmp/panel-icons.ppm`，本轮据此把方框从 16 调到 26）；
面板探针 `probe-chat-panel.lisp` **137/139**（两条红是既有：状态线那 1 像素重叠、分隔线的有色
像素占比 0.50 —— 把方框设成 0 复跑一遍，两条红照旧，证明与本改动无关）；`check-chat-fold`
**62/62**、`check-chat-reasoning` **23/23**、`tools/check-style.py` 167 个文件 **0** 问题、
`EIKONAL_RUN=0` **BUILD-OK** + `CHAT-BACKEND-LOADED: dsh (STANDARD)`。

### 2026-10-17（回合收尾那段前面也空一行：最后那句总结别挂在中间叙述尾巴上）

用户：「最后总结句前面也要有空格」。上一批（10-16）补的是**折叠行下面**那道缝，可
**中间叙述 → 正式回答**这两段不折的正文之间从来没空过 —— 模型连着写下来时，收尾那句
总结就贴在上一条说明的尾巴上。

判据仍只有一处（`CHAT-BLANK-LINE-BEFORE-P`，`code/gui/mcclim-esa/chat.lisp`），补第三种
情形：ITEM 是**回合收尾那一段**时先空一行。新谓词 `CHAT-TURN-CLOSING-ITEM-P` 认的就是
它 —— 助手的正式回答（`:text` + `FINAL-P` 为真，见 `code/chat/chat.lisp` 的
`CHAT-MESSAGE`；中间叙述是同一对 role / kind 但显式 `FINAL-P NIL`，不算），以及收尾的
出错 / 打断 / 系统消息（那几种不折、带标签整段显示，同样别贴着上一条）。于是不管上一项是折叠行、
中间叙述还是你自己那条，正式回答都自成一段；这一问直接得到回答（中间没有过程）时，
回答也不贴着蓝框下面那行时间。反方向（正文 → 折叠行）与「中间叙述 → 中间叙述」照旧
不空 —— 那些还是同一段正文里的事。

**验证**：

- `dev/audits/check-chat-user-message.lisp` **23/23**：新增五项（中间叙述 → 正式回答空、
  你那条 → 正式回答空、正式回答 → 中间叙述不空、中间叙述 → 中间叙述不空、收尾的出错 /
  打断说明前面也空），原来那条「助手正文之前只有紧跟折叠行才空」按新口径改写。
- `dev/repl/probe-chat-panel.lisp` 第 13 节多造「正式回答 → 中间叙述 → 正式回答」，按文本
  输出记录的矩形量那道缝（**叙述→回答 43 像素，行高 39**）；探针整体 **140/141**，唯一的
  红仍是既有的状态线跟对话区那 1 像素重叠。
- 顺手修了同一份探针 7d 的取景：原来滚到底（4000 像素）再找「看得见的折叠框」，本轮每段
  正式回答前多一行、回答更高，底部的框被顶出可视区就挑不出 candidate。改成**按最后一个
  折叠框的 y1 定滚动偏移**（滚动偏移 331，照样验证了「屏幕 → 窗格」那一层变换），不再随
  内容长短变红。
- `tools/check-style.py` 167 个文件 **0** 问题。

### 2026-10-16（我发的消息：框进输出历史才活得下来 + 正文字重不再用粗体）

用户看完上一轮的真窗口后报两件事：「现在我输入的没有蓝色框，修改一下」+「顺便字体不用
黑体」。前一条是**真 bug**（框画了却活不过一次滚动/重绘），后一条按用户确认只是「我发的
那条不用粗体，别处不动」。

**框活不下来的根因**：上一轮的框是拿 `DRAW-ROUNDED-RECTANGLE*`（`CHAT-DRAW-USER-MESSAGE`
里）**直接画在镜像上**的。实测（离屏探针，往输出历史里数顶层记录）——那条消息画完，
顶层记录里**只有文本记录、没有矩形那条**，也就是说框的墨**根本不进输出历史**：它只挂在
「画的那一瞬间」那帧镜像上。长会话里发一条消息面板就会滚（或下一次重绘），那几像素当场
被擦掉，再也画不回来，于是「没有蓝色框」。

- `code/gui/mcclim-esa/chat.lisp`：新增 **`CHAT-DRAW-USER-MESSAGE-BOX`**，把这一笔画进一条
  **自己的顶层输出记录**（`WITH-OUTPUT-TO-OUTPUT-RECORD` 收进
  `STANDARD-SEQUENCE-OUTPUT-RECORD`，再 `STREAM-ADD-OUTPUT-RECORD` 挂到输出历史）；记录
  原点在 (0,0)、里面按**流坐标**画。这样滚动重放时框跟着正文一起重画。**不套
  `SURROUNDING-OUTPUT-WITH-BORDER`**（那会把正文收成它的子记录、坐标变局部，见
  `CHAT-DRAW-FOLDED` 的实测）——正文仍是顶层文本记录，框是**另一条**顶层记录。
- **正文字重**：`CHAT-MESSAGE-TEXT-STYLE` 里用户那条从 `:BOLD` 改成 `:ROMAN`（与别的消息
  同一档）；身份仍由靠右 + 浅蓝框 + 下面的时间给。量宽/折行用的就是这一档样式，所以宽度
  口径不变（Noto Mono 的 Regular 与 Bold 同宽）。

验证：
- `dev/audits/check-chat-user-message.lisp` **17/17**（新增两条：你那条是 `:ROMAN`、助手
  没被牵连）；
- `dev/repl/probe-chat-panel.lisp`（离屏真窗口）加一条**「框是输出历史里的一条非文本顶层
  记录」**（第 12 节，`bounding-rectangle-width` ≥ 100、高 ≥ 20）——原来那条「数镜像里的
  浅蓝像素」只证明「此刻画出来了」，证明不了「滚出去再滚回来还在」，这条才是回滚回归的
  判据；
- 另跑临时探针（已在本次收工前删掉）量到：框记录在「增量追加」与「整段重放」两条路上都
  进输出历史；把消息顶出视口再重放，记录照旧在（`STANDARD-SEQUENCE-OUTPUT-RECORD`），
  旧代码那条记录则是缺的。

- **没验到的**：真窗口里滚动以后肉眼看框（探针只按记录与像素量）。

### 2026-10-16（正式回答撞右边边界：多段 run 的换行外溢，右边单加一档墨余量）

用户换了字体之后说「正式回答和右边边界撞上了」。查下来**不是汉字墨外溢**（那是本日早些
时候的猜测），是 CLIM 的换行**按一条条输出记录**算：同一行里有几段样式不同的 run（行内
代码、链接、加粗）时，最后一段的**墨**会探出页区右沿几个像素；单段纯文本不探。

- 复现（offscreen 探针）：往对话面板真塞长正式回答，量文本记录的最右 `x2`。单段纯文本 /
  纯中文：最右的墨落在页区里 6~7 像素；一行里带行内代码 / 链接 / 长代码行：探出 **8 像素**
  （1600 宽面板下页区右沿 1584、最右的墨到 **1592**）。窄面板（560）探出 2 像素。
- `code/gui/mcclim-esa/chat.lisp`：新增 `+CHAT-TRANSCRIPT-RIGHT-INK-SLACK+` = **8**，只加在
  窗格 `TEXT-MARGINS` 的 **:right** 上（左仍是 `+CHAT-TRANSCRIPT-SIDE-MARGIN+` 16）。页区
  右沿因此提前 8 像素，探出来的墨正好吃在余量里，**看得见的右边界仍是 16**、与左边一致
  —— 这正是原来把整条边距加到 32 在办的事，只是不必把左边也一起加宽。靠右的元素（你的消息 /
  折叠行，右沿取页区右沿）跟着往左 8 像素，仍在留白里。
- `dev/repl/probe-chat-panel.lisp`：第 14 节的页宽改成「窗格 − 左 16 − 右(16+8)」；新增
  **第 15 节**：真塞进带行内代码 / 链接的长正式回答，断言最右的 `x2` ≤ 窗格 − 16
  （**旧行为下这条会红**：实测 1592 > 1584）。

验证：`dev/repl/probe-chat-panel.lisp`（offscreen）—— **136 通过 / 1 失败**（唯一红的还是那
条已知的分隔线像素抖动），第 15 节最右 `x2`=**533**（窄面板 560，可见边距 16 → 阈值 544）。
**要重启 eikonal 才生效**（窗格的 `TEXT-MARGINS` 在启动时建）。

- **没验到的**：比 8 像素更大的外溢没见过（长 URL / 长代码行都只探 8）；真窗口里的观感
  （探针按记录矩形量）。

### 2026-10-16（英文字体也换成 Noto：正文中英文同一套 Noto Sans Mono CJK SC）

上一轮刚把正文的汉字从宋体换成 Noto Sans CJK（逐字退回，见下面那条），用户随即说
「把英文字体一起更换了」—— 意思是拉丁也别再是 DejaVu，跟汉字用同一套。选的是
**Noto Sans Mono CJK SC**（不是比例那张 Noto Sans CJK SC）：拉丁半宽、汉字全宽，
编辑器逐字等宽的网格不破。

- mcclim `extensions/fonts/freetype-font.lisp`：新增**反向**逐字退回
  `*TRUETYPE-FALLBACK-FONT-PATHNAME*` 与一条 `FONT-GENERATE-GLYPH` 的 `:AROUND`
  方法（`FREETYPE-FONT`）：主字体**本身**是 FreeType 脸、又没有这个字形时，用该
  zpb-ttf 字体在同字号画。上一轮那条是「zpb-ttf 主字体缺字 → FreeType 补」，这条是
  「FreeType 主字体缺字 → zpb-ttf 补」，两个方向合起来缺字都接得住。
  `extensions/fonts/truetype-package.lisp` 导出新开关。
- eikonal `code/gui/mcclim-esa/base/cjk-font.lisp`：新增 `*BODY-FONT-SOURCE*`
  （`NotoSansCJK-Regular.ttc` 脸 **7** = Noto Sans Mono CJK SC Regular）与
  `*BODY-BOLD-FONT-SOURCE*`（`NotoSansCJK-Bold.ttc` 脸 7），把 `:FIX` 的 `:ROMAN` /
  `:BOLD` 注册进 `*FREETYPE-FAMILIES/FACES*`；`*BODY-FALLBACK-FONT-PATHNAME*` =
  `DejaVuSansMono.ttf` 装进上面那条反向退回。加载即 `INSTALL-BODY-FONT`。原来那条
  `*CJK-FALLBACK-FONT-SOURCE*`（脸 2）**保留** —— 斜体、`:SERIF` / `:SANS-SERIF` 这些
  还是 zpb-ttf 主字体，汉字仍靠它。
- **斜体是个缺口**：Noto CJK 没有斜体那张脸，映射过去只能拿 Regular 硬顶（斜体记号就
  没了），所以 `:ITALIC` / `(:BOLD :ITALIC)` 不注册、照旧走 DejaVu Oblique；里面的
  汉字再由 `*CJK-FALLBACK-FONT-SOURCE*` 补。用户没提斜体，先按「保住斜体记号」选。
- **图标**：面板那几个单字符图标（⚛ ⌕ ❯ ✎ ✦）是照 DejaVu Sans Mono 的字形挑的
  （见 `CHAT.LISP`），Noto Sans CJK 里没有；反向退回正好把它们接住，一个像素都没变。
- `code/gui/mcclim-esa/base/eikonal.clim.base.asd` 不动（`cjk-font` 仍在 `packages`
  之后）。**要重启 eikonal 才生效**（字体映射在启动时建）。

验证：新增 `dev/audits/check-body-font.lisp`（**30 项，失败 0**）—— 逐像素证明正文的
「A」与 Noto Mono 一致、与 DejaVu 不同，「中」与拉丁同族；34 号下 `A`=17、`中`=34、
全角 = 两个半宽、`M`=`i`；Bold 与 Noto Mono Bold 参考逐像素一致且比 Regular 暗；
⚛ ⌕ ❯ ✎ ✦ 与 DejaVu 参考逐像素一致（反向退回确实接住了）；斜体的「中」仍 ==
Noto Sans CJK SC Regular（脸 2）；emoji 不报错。原 `check-cjk-fallback-font.lisp`
（它钉的是「拉丁仍是 DejaVu」）**已删**，内容并入这份。回归（全部真跑过）：
`check-chat-heading-font` 20/20、`check-cursor` / `check-soft-wrap` /
`check-variable-text-layout` / `check-rich-text` / `check-decoration-editing` /
`check-layout-cache` / `check-keybindings` 各 0 失败，`check-chat-fold` 62/62、
`check-chat-markdown` 25/25、`check-chat-user-message` 10/10、`check-math-forms`
163/163、`check-math-objects` 59/59、`check-rich-text-objects` 25/25、
`check-file-io` 41/41、`check-chat` 71/71、`check-undo` 63/63、
`check-buffer-switch` 36/36，以及 `check-chat-store` / `check-chat-status` /
`check-chat-stream` / `check-chat-summary` / `check-chat-history` /
`check-chat-questions` / `check-chat-reasoning` / `check-chat-stall` /
`check-chat-interrupt` / `check-init-file` 全绿。

- **没验到的**：真窗口里的观感（探针只逐像素比字模）；Noto Mono 的拉丁是半宽
  （26 号下一格 13 像素，比 DejaVu 窄），一行能放的字符变多，与旁边那份 Emacs 的
  16×35 字格也不再对齐 —— 这是换字体的必然，用户没提要不要跟着调 `*FONT-SIZE*`。

### 2026-10-16（对话区正文的左右留白再减半：32 → 16）

> **后续（同日）**：用户随后报「正式回答和右边边界撞上了」。查清真正的原因是 CLIM 逐输出
> 记录换行时**多段 run**（行内代码/链接）的墨外溢，不是下面说的「汉字墨比字距宽」；右边因
> 此单加了一档 8 像素的墨余量（左仍是 16）。见 §8 上面那条「正式回答撞右边边界」。下面记
> 的是当时的状态。

用户看过 32 那一档之后要「离左右两边边界的空白宽度减半」。上一轮（同日）刚因为「有些文字
感觉还是碰到右边边界了」把 `+CHAT-TRANSCRIPT-SIDE-MARGIN+` 从 16 加到 32，这次按用户
当面的要求又改回 **16**。

- `code/gui/mcclim-esa/chat.lisp`：只改这一个数（`+CHAT-TRANSCRIPT-SIDE-MARGIN+` 32 → 16）。
  它给对话窗格的 `TEXT-MARGINS` 用：页区左右各让一档之后，正文左沿、自动换行的右沿、
  Markdown 分隔线、靠右的折叠行 / 你的消息都以页区右沿为基准跟着走，不必逐条改。
- **已知代价照旧、并没有消掉**：16 那一档实测过正文最右的墨会落到 x=1599（面板右沿
  1600）—— 汉字的墨比字距宽，这个外溢在 16 时就顶到边；32 只是把外溢包进留白里。用户这次
  看过之后明确要更窄，就按他要的来。

验证：真窗口探针 `dev/repl/probe-chat-panel.lisp` —— **135 通过 / 1 失败**（唯一红的还是那
条已知的分隔线像素抖动），第 14 节三条按记录矩形量到：最左文本 x1=**16**（就在边距上）、
最右 x2=**514**（窗格宽 560，离右沿 46）、页宽 **528** = 560 - 2×16；`EIKONAL_RUN=0
EIKONAL_CHAT_PROFILE=minimal ./run.sh` → `BUILD-OK` / `CHAT-BACKEND-LOADED: dsh (MINIMAL)`；
`tools/check-style.py` 163 个文件 0 问题。**要重启 eikonal 才生效。**

- **没验到的**：面板铺满整幅（1600）那一档下最右的墨具体落在哪（16 时按历史是 1599，这一轮
  只量了 560 那一档的几何）。

### 2026-10-16（中文字体改成 Noto Sans 黑体：正文缺字走 FreeType 逐字退回）

> **已被同日上面那一节取代**（「英文字体也换成 Noto」）：这一节里「拉丁仍是 DejaVu、
> 只有缺字才换」的说法已经不作数 —— 正文的拉丁也换成了 Noto Sans Mono CJK SC。
> 下面记的是当时的状态，里面那条 `check-cjk-fallback-font.lisp` 同日已删、并进
> `check-body-font.lisp`。

用户先问「系统上有没有思源黑体」—— **没有装**，但系统里有 **Noto Sans CJK**（和思源黑体
是 Adobe/Google 同一套设计的不同品牌，`Source Han Sans` = `Noto Sans CJK`）。用户随后说
「把 eikonal 中文字体改成 Noto Sans 黑体」。

原来正文（编辑器、聊天、迷你缓冲）的汉字走 mcclim 字体层的**全局 zpb-ttf 退回字体
GBSN00LP**（AR PL SungtiL GB，宋体，见 §3.2 最后一行）。Noto Sans CJK 是
OpenType/PostScript（CFF）的 `.ttc`，**zpb-ttf 打不开** —— 标题那条路（`:HEI`）当初就是
为此才另走 FreeType（见 2026-10-13「字体层加 FreeType：标题用上真正的粗体黑体」）。这次
把同一条 FreeType 通道补成**逐字退回**，正文缺的字也交给它。

- mcclim `extensions/fonts/mcclim-native-ttf.lisp`：新增
  `*FREETYPE-FALLBACK-FONT-SOURCE*`（`(路径 . 脸序号)`，NIL 关掉），就在老退回
  `*FALLBACK-FONT-PATHNAME*` 旁边。
- mcclim `extensions/fonts/freetype-font.lisp`：给 `FONT-GENERATE-GLYPH` 加一条
  `:AROUND` 方法（`CACHED-TRUETYPE-FONT`）：主字体没有这个字形、而配置的 FreeType 脸有，
  就用它在该字体的**同一个字号**下画；两边都没有才 `CALL-NEXT-METHOD` 走老的 zpb-ttf
  宋体退回。`FREETYPE-FONT-HAS-CHAR-P` 问 `FT_Get_Char_Index`（0 即 .notdef），
  `FREETYPE-FALLBACK-FONT` 走 `ENSURE-FREETYPE-FONT`（按 port/路径/脸/字号缓存，与标题
  共用）。两个新符号从 `eikonal.mcclim.truetype` 导出。
- eikonal 新增 `code/gui/mcclim-esa/base/cjk-font.lisp`：
  `*CJK-FALLBACK-FONT-SOURCE*` = `NotoSansCJK-Regular.ttc` 脸 **2**（SC Regular；JP 0 /
  KR 1 / SC 2 / TC 3 / HK 4），加载即 `INSTALL-CJK-FALLBACK-FONT`；文件不在就不装，行为
  与从前一样（退回宋体）。`eikonal.clim.base.asd` 里排在 `packages` 之后。
- **只有缺字才换**：字体层只在主字体没有那个字形时才动手，所以正文的拉丁仍是 DejaVu
  等宽，汉字与全角标点才走 Noto。助手回答的标题仍走 `:HEI`（同一份的 **Bold**），不受
  影响。

验证：新增 `dev/audits/check-cjk-fallback-font.lisp`（**11 项，失败 0**；**同日「英文字体
一起换」时并入 `check-body-font.lisp`，本文件已删** —— 下面这句「拉丁的 A 仍不同于 Noto」
已作废）—— 逐像素证明
正文的「中」与 Noto Sans CJK SC Regular 画的**一模一样**、与旧退回 GBSN00LP 画的**不同**；
拉丁的「A」仍不同于 Noto（没被牵连）、宽度仍是等宽那一格；emoji 走老退回不报错。回归：
`dev/audits/check-chat-heading-font.lisp`（**20 项，失败 0**，标题没受影响）。
**要重启 eikonal 才生效**（字体映射在启动时建）。
- **没验到的**：真窗口里的观感（探针只逐像素比了几张字模）；Noto 汉字与 DejaVu 拉丁混排
  时的基线与行高观感。

### 2026-10-16（对话区正文的左右留白 16 → 32：汉字的墨会探出字距）

用户看了真窗口后说「有些文字感觉还是碰到右边边界了」。截图量下来：正文最右的墨落在 x=**1599**
（面板右沿 1600），而那一段本来是换在页区右沿 x=1584 上的 —— 多出来的 15 像素是**汉字外溢**：
CLIM 的换行按**字距**（advance）判断一个字符放不放得下，而汉字的实际墨迹（尤其底部那几笔）
常比字距宽一截，于是刚好落在换行点上的那个字，底部会探到字距之外、顶到面板边。

- `code/gui/mcclim-esa/chat.lisp`：`+CHAT-TRANSCRIPT-SIDE-MARGIN+` **16 → 32**。页区左右各多
  让一档之后，同样那个字的外溢落在 1583 上下，离右沿还有一档多。折叠行（离右沿 56）、你的
  消息（离右沿 20）、Markdown 分隔线这些都以页区右沿为基准，跟着一起往左让，不用逐个改。
- 这也把左边那档一起加宽了（原来左右同一个常量）；只想改右边的话再拆一个常量不难。

验证：`dev/repl/probe-chat-panel.lisp`（真窗口 **135 项，失败 0**；第 14 节量到左 32 / 右 502 /
页宽 496，都对上 32 那一档）；另起一个实例、把真实会话（`chats.lisp`）拷进临时状态目录跑起来
截图：转录区最右的墨在 **x=1552**，离面板右沿 47 像素，右边 40 像素内一点墨都没有（改之前
最右是 1599）。`EIKONAL_RUN=0 ./run.sh` → `BUILD-OK`；`tools/check-style.py` 0 问题。
**要重启 eikonal 才生效。**
- **没验到的**：真窗口里 32 这一档的观感（探针与截图只量了几何）；面板很窄（编辑区打开、560
  宽）那一档下的观感。

### 2026-10-16（折叠行的显示长度交给面板宽度：本机预览不再按字数截断）

用户要求「折叠行的显示长度根据面板宽度来定，不用提前省略号」。原来两道截断叠在一起：语言
中立那一层 `CHAT-SUMMARY-PREVIEW` 先把正文第一句砍到 `+CHAT-SUMMARY-PREVIEW-LIMIT+`（60 字）
并补「…」，画的时候 `CHAT-FOLD-FIT` 再按像素截一次。面板铺满整幅（1600 宽）时像素预算足够
长，第一道 60 字先截就成了「面板明明放得下，行尾却早早一个省略号」。

- `code/chat/summary.lisp`：删掉 `+CHAT-SUMMARY-PREVIEW-LIMIT+` 与 `CHAT-SUMMARY-TRUNCATE`；
  `CHAT-SUMMARY-PREVIEW` 给完整的第一句（仍压掉行内连续空白）。这一层语言中立、不知道面板
  多宽，截断只该由知道宽度的那一层做。
- `code/chat/packages.lisp`：去掉新删符号的导出（限长常量本来就导出；`CHAT-SUMMARY-TRUNCATE`
  不导出）。
- 画那一层一个字没动：`CHAT-DRAW-FOLD-LINE` / `CHAT-FOLD-FIT` 照旧按**像素**截到离右沿
  `+CHAT-FOLD-RIGHT-MARGIN+` 为止、放不下才补「…」，并且保证只占一行（窗格是 `:WRAP`，让它
  自己折行的话续行从窗格左沿起排、行首图标会对不上）。于是「显示多长」现在只由面板宽度说了算。

验证：`dev/audits/check-chat-summary.lisp`（27/27；那条「超过上限截断并补省略号」改成「不按
字数截断、也不补省略号」：180 个字的正文第一句原样给全）；`dev/audits/check-chat-fold.lisp`
（62/62）；`dev/repl/probe-chat-panel.lisp`（真窗口 **135 项，失败 0**）；`EIKONAL_RUN=0
./run.sh` → `BUILD-OK`；`tools/check-style.py` 0 问题。**要重启 eikonal 才生效。**
- **没验到的**：编辑区打开、面板只有 560 宽那一档下，行尾具体截在哪个像素（截断走的是
  `CHAT-FOLD-FIT` 现成那套逻辑，这一轮只量了它保证「一行、不越右沿」，没单独量窄面板的行尾）。

### 2026-10-16（窗口位置：下次启动开回原处）

用户要求「以后启动的时候，面板放现在这个位置」。窗口在屏幕上的位置是一种**本机状态**：
以前每次开窗都交给窗口管理器重摆，用户挪到哪儿下次都不作数。

新文件 `code/gui/mcclim-esa/window-position.lisp`（在 ASDF 里接在 `windows` 之后加载）：

- **落盘**：状态目录（`EIKONAL_STATE_DIR`，默认 `~/.eikonal.d/`，与 `chats.lisp` 同一处 ——
  复用 `CHAT-STATE-DIRECTORY`）里的 `window-position.lisp`，内容是一个 plist `(:X … :Y …)`，
  跟会话落盘一样走 `PRIN1` / `READ` 且**原子替换**（临时文件 + rename）；读不回来只 warning、
  当没存过，照旧交给窗口管理器摆。
- **记录**：给 `WINDOW-CONFIGURATION-EVENT` 挂 `:AFTER` 方法 —— 事件的 native region 就是新的
  窗口矩形，左上角就是客户端坐标（`SDL_GetWindowPosition` 报的那套）。位置真的变了才动文件；
  拖动时每个像素一条事件，落盘按 1 秒节流，退出时 `FLUSH-WINDOW-POSITION` 兜底一次。
- **恢复**分两道，原因是本机实测：只走 CLIM 的 frame 几何槽（`MAKE-APPLICATION-FRAME` 的
  `:LEFT` / `:TOP` → `ADOPT-FRAME-PANES` 里的 `MOVE-AND-RESIZE-SHEET`）时，窗口管理器会把显示
  前设的位置再按标题栏补一道偏移（本机每次都多往下约 74 像素，于是重启一次漂一点，直到被
  工作区底边夹住）；只等窗口显示出来再摆，窗口又会先从窗口管理器的默认位置跳过去。于是启动
  时先把位置交给 `:LEFT` / `:TOP` 让窗口**显示时就靠近**，再由 `WINDOW-CONFIGURATION-EVENT`
  那一层在显示后精确摆一次（`MOVE-AND-RESIZE-SHEET`，最多试两次，不到位就认了现实位置）。
  窗口管理器给的起点位置**不记**，免得把存好的那份覆盖掉。

验证：真窗口（另起进程 `EIKONAL_RUN=1 EIKONAL_CHAT=0 EIKONAL_STATE_DIR=/tmp/eikonal-wp-test
./run.sh`，用 `xwininfo` 量客户端绝对坐标）—— 种 `(1018,548)` → 客户端正好落在 `(1018,548)`，
再种一次仍不动；种 `(2000,900)` → `(2000,900)`；没有文件时窗口由窗口管理器摆、随即把
`(0,138)` 落盘（首次记住）。`tools/check-style.py` 161 个文件 0 问题。**要重启 eikonal 才生效**；
本机已把用户现在那扇窗的位置 `(1018,548)` 写进 `~/.eikonal.d/window-position.lisp`，重启即开回
原处。
- **没验到的**：显示器布局变了之后那个坐标可能落在屏幕外（只把存下的位置原样交给 frame
  manager，没有拿当前屏幕尺寸去夹）；启动瞬间那一下「靠近 → 精确」的观感（探针只量最终坐标）。

### 2026-10-16（对话显示区域离面板左右边沿各留一档）

用户要求「面板显示区域离左右边界稍微留一点距离」。面板铺满整幅时对话区的正文原来一直贴到
窗口左右边上（只有折叠行、你自己那两条各自还留了右边一截）—— 助手正文、标题、分隔线的
左沿与自动换行的右沿都顶着窗格边画。

改动只在排版这一层（`code/gui/mcclim-esa/chat.lisp`），消息模型与落盘一个字不动：

- 新增 `+CHAT-TRANSCRIPT-SIDE-MARGIN+` = **16**（像素），落在窗格的 **TEXT-MARGINS** 上
  （`CHAT-TRANSCRIPT-PANE` 的 `:default-initargs`）：CLIM 的页区 = 视口再往里缩这么多，
  于是左沿、换行宽度、右沿、Markdown 分隔线、靠右的折叠行 / 你的消息全都跟着走，不必在
  每条绘制路里各自补空格。右边那一档**必须写 `:relative`** —— CLIM 的 `:absolute` 在右沿上
  是「绝对 x 坐标」的意思，写成 `(:absolute 16)` 会把页区右沿钉在 x=16（实测页宽直接变 0、
  每行都折成一两个字；探针上表现为整段几何全红），这是这一轮踩到并修掉的坑。
- **靠右定位改用页区右沿**：新增 `CHAT-PAGE-RIGHT-EDGE`（`STREAM-TEXT-MARGIN`，量不到退回
  页宽加左边距）。折叠行截断与你发的那条（`CHAT-DRAW-FOLD-LINE` / `CHAT-DRAW-USER-MESSAGE`）
  原来拿**页宽**当右沿，页区左右各让一档之后那样算会漏掉左边一档、算出的右沿偏左；现在两处
  都取页区右沿本身，留白与常量一致。

验证：`EIKONAL_RUN=0 ./run.sh` → `BUILD-OK` + `CHAT-BACKEND-LOADED: dsh (STANDARD)`；真窗口
`probe-chat-panel` 新增第 14 节三条（离屏开窗、编辑区露出来时面板 560）：最左文本 x1=**16**
（就在边距上）、最右 x2=**516**（离右沿 44）、页宽 **528** = 560 - 2×16 —— **135 通过 / 1
失败**，唯一红的还是那条已知的分隔线像素抖动；`tools/check-style.py` 160 个文件 0 问题。
**要重启 eikonal 才生效。**
- **没验到的**：真窗口里 16 像素的实际观感（探针只量了几何）；面板铺满整幅（1600）那一档的
  几何只在临时探针里量过（页宽 1568、正文最左 16、最右 1558），没做成永久断言。

### 2026-10-16（折叠行与助手正文之间空一行）

用户要求「折叠行与中间叙述以及最终结果之间也加间隔」。现状是：折叠行**彼此之间**本来就隔着
一行 —— 那是折叠行自己带的一道**上边距**（折叠行外面套的那层 `SURROUNDING-OUTPUT-WITH-BORDER`
略缩记录把光标往下推，实测约 22 像素，见 §8 2026-10-15「折叠行显示正文第一句、框右边留白」
那一批），所以「折叠 → 折叠」看着有空行；可折叠行**下面**紧接助手的中间叙述 / 正式回答时一点
缝都没有，正文像粘在折叠行上。

改动只在排版这一层（`code/gui/mcclim-esa/chat.lisp`），消息模型与落盘一个字不动：

- 新增 `CHAT-BLANK-LINE-BEFORE-P`：**上一项是折叠行、这一项是助手正文**（中间叙述或正式
  回答，`CHAT-MARKDOWN-MESSAGE-P`）时先 `TERPRI` 空一行再画。**同日稍后又补一条**：用户要
  「我输入的内容前面也要空一行」—— ITEM 是**你发的那条**（`CHAT-USER-MESSAGE-P`，靠右的
  浅蓝框）时，只要 PREVIOUS 不是 NIL 就先空一行（会话第一句之前本来没东西，不空）。上一回合
  的回答与这一问之间于是也隔开了。
- 新增 `CHAT-DRAW-TRANSCRIPT-ITEMS`：整段重放、追加一条、增量续画**三条绘制路共用的唯一
  排版口** —— 空行判据只写在这里，三条路才不会画出三种间距。`REFRESH-CHAT-TRANSCRIPT-LIVE`
  续画时把上一条已画好的消息交给它；**追加你刚发的那条也走同一条** ——
  `APPEND-CHAT-TRANSCRIPT-MESSAGE` 把紧挨着的那条（`APPEND-CHAT-TRANSCRIPT-ITEMS` 新增的
  `PREVIOUS-ITEM`）交给它，否则**第一条**新消息该不该空行就判不出来、追加与整段重放会差一行。
- 反方向（正文 → 折叠行）本来就有折叠行自己的上边距，不重复加；助手正文与助手正文之间也不
  加（那是同一段正文里的事，用户没要）。

验证：真窗口 `probe-chat-panel` 第 13 节按输出记录矩形量那道缝与行高 —— **折叠→叙述 /
折叠→回答都 ≥ 0.6 个行高**，并且**折叠→叙述 > 叙述→折叠**（证明只补了一侧；本轮离屏
**131/132**，唯一红的还是那条已知的分隔线像素抖动）；`probe-chat-tail` 新增一步：跑着时先
续画一条折叠行、再续画一条正文，屏与整段重放**逐像素一致**（6/6）。**补「你那条也空一行」
之后同理**：`check-chat-user-message` 新增第 3b 节把判据钉死（15/15），`probe-chat-tail`
第 2 步「追加你那条消息与整段重放逐像素一致（不同像素 0）」当场验追加那条路也空对了 ——
否则追加与整段重放会差一行；`probe-chat-panel` 仍是 **137 项、2 项已知红**（状态行几何 /
分隔线像素抖动），本次没添新红。

### 2026-10-16（实时思考行：不画框、标题与内容并成一行）

用户要求「实时思考框也不显式把框画出来，只占一行」。原来 `CHAT-DRAW-LIVE-REASONING`
（`code/gui/mcclim-esa/chat.lisp`）把内容套在 `SURROUNDING-OUTPUT-WITH-BORDER`
（圆角、padding-x 6 / padding-y 4）里、画**两行**：第一行标题「思考（实时）」，第二行最新
那行思考。

现在改成与折叠行同一档的**一行**（走 `CHAT-DRAW-FOLD-LINE`）：

- **不画框**：直接不建边框记录（不是 `:filled t` 那种「填白遮掉」—— 记录树里一个
  `BORDERED-OUTPUT-RECORD` 都没有）。
- **只占一行**：行首是思考那一档的图标 `⚛`，后面接「思考（实时） · 最新那一行」；超宽按
  像素截断补「…」，不会自己折成第二行。
- `UPDATING-OUTPUT` + 只 `REDISPLAY` 这一条的局部重画、那口钟、落盘清空那套一个字没动。

验证：`probe-live-reasoning`（真窗口、offscreen）**16/16** —— 新增两条判据（记录树里没有
带 `BORDER` 的记录、标题与内容同一行「思考（实时） · line-12」整串在），其余照旧（只留最新
一行、局部刷新 0 次整段重放、槽清空后收掉、那口钟自己带最新一行上屏）。

### 2026-10-16（我发的消息：外面套一圈浅蓝框）

用户要求「我输入的内容用浅蓝色框住」（延续上一条：面板里你自己发的那条）。改动只在**画法**上
（`CHAT-DRAW-USER-MESSAGE`，`code/gui/mcclim-esa/chat.lisp`），消息模型与落盘一个字不动：

- **只描边、不填底色**：新常量 `+CHAT-USER-MESSAGE-BORDER-INK+` =
  `(MAKE-RGB-COLOR 0.60 0.78 0.94)`；框用 `DRAW-ROUNDED-RECTANGLE*` 画（与选择框同一档圆角），
  左右各留 `+CHAT-USER-MESSAGE-BORDER-PADDING-X+`（8）、上下各
  `+CHAT-USER-MESSAGE-BORDER-PADDING-Y+`（5）像素。
- **框不套在正文外面画**：`SURROUNDING-OUTPUT-WITH-BORDER` 会把正文收进一条记录、里面的坐标
  是外层记录的**局部坐标**（折叠框那套实测过，见 `CHAT-DRAW-FOLDED` 的注释），而探针与别处量
  正文位置靠的是**顶层**记录的外接矩形 —— 套起来会把它们全带偏。第一版正是那么写的：真窗口
  探针第 12 节的「你的消息靠右」与第 14 节的「最左 x1」「页宽」当场量出局部坐标与负的 x1。
  所以正文照旧是顶层记录、靠右那套一个字不改；框**另画**：
  * 上下沿按这一条**新画出来的顶层记录**的外接矩形量（`CHAT-USER-MESSAGE-DRAWN-EXTENT`；
    这是绘制层给出的事实，比按行高推算稳）；
  * 左右按**正文块**算（`块左沿 - padding-x` 到 `右沿 + padding-x`），**不是**按记录的外接
    矩形 —— 顶到左沿的前导空格也在记录里，按记录量框会撑到页区左沿；
  * 画完把光标挪到框下沿，后面的正文接在框下面，不压那条下边。
- 靠右、时间在正文下面、不写「你」那些一个字不改。

验证：真窗口离屏探针 `probe-chat-panel` 第 12 节加一条**数像素**的断言 —— 扫整幅镜像，
`+CHAT-USER-MESSAGE-BORDER-INK+` 那一档浅蓝（那 1 像素线落在分数坐标上、与白底各混一半，
实测最常见的是 `(204 226 247)`）要数到 ≥ 50 个（本轮 896 个）；并确认第 12/13/14 节那些按
矩形量的断言回到原口径（本轮 **137 项、2 项红**）。红的还是最底下那条状态行 / 分隔线：那条
几何断言按**未裁剪的**对话 sheet 量，本改动给每条消息外面多画一圈框、内容高了几像素，超过
viewport 一滚动它就红（状态行本身仍紧贴 viewport 下缘、在输入框上面 —— 相邻那条按 viewport
量的断言通过），是既有脆弱断言被内容高度带出来的，不是布局坏了。`check-chat-user-message`
10/10、`check-chat-fold` 62/62 没动。

### 2026-10-16（我发的消息：不写「你」、发送时间放到正文下面）

用户要求「我输入的内容不用写『你』，时间放内容下面」。改动只在**画法**上
（`CHAT-DRAW-USER-MESSAGE`，`code/gui/mcclim-esa/chat.lisp`），消息模型与落盘一个字不动：

- **去掉「你」**：原来正文**上面**先画一行灰色「你 · 14:32」（没有时间戳的旧会话就只写
  「你」）；现在不写「你」。
- **时间移到正文下面**：先把正文整块贴右沿画完，再画一行只写 `HH:MM` 的灰色时间 —— 仍
  与正文同一条右沿，`+CHAT-USER-MESSAGE-RIGHT-MARGIN+` / 自己折行那套排版一个字不改。
- **没有时间戳就整行不画**（旧会话），不再拿「你」占位。

`CHAT-MESSAGE-TIMESTAMP` 与 store 的落盘往返照旧（`check-chat-store` 那批没动）；改的只是
谁先画、画什么字符串。

验证：`check-chat-user-message` 10/10（时间格式化与「靠右」判定那半没动）、
`check-chat-fold` 62/62；真窗口 `probe-chat-panel` 第 12 节改口径 —— 按文本输出记录的
**矩形 y** 量出时间那行在正文**下面**、字符串里不带「你」、右沿照旧贴面板右边
（这次 **129/129**，那条已知的分隔线像素抖动这次没出现）。

### 2026-10-15（折叠 / 过程噪音的灰加深：`+GRAY+` → 自定的 0.50）

用户报「折叠的消息灰色有点淡，稍微加深一点」。过程噪音（思考 / 工具调用 / 工具结果 /
打断）原来用的是 CLIM 的 `+GRAY+`（0.7451，偏「银灰」），白底上确实浅、读着费劲。改成
项目自定的 `+CHAT-FOLD-INK+` = `(MAKE-GRAY-COLOR 0.50)`（`code/gui/mcclim-esa/chat.lisp`）：
折叠行那一行、展开后的正文、实时思考框都用它；正文黑与报错红不动，想再深/再浅只改这一个数。
`check-chat-reasoning` 那条「普通过程串是灰的」跟着改成认这个常量（23/23）。

### 2026-10-15（助手写的正文都不带「dsh：」前缀）

用户先要「中间叙述不用 dsh: 开头，直接回答就行」，随即补一句「正式回答也不要了」—— 于是
**助手写的正文（正式回答与中间叙述）一律不写前缀**，直接铺正文。两者在模型那一层是同一对
role/kind（助手 `:text`，中间叙述只是显式 `FINAL-P NIL`，见 §8 2026-10-12）；面板画不折的
消息时本来都会先写一个行内前缀（`CHAT-MESSAGE-LABEL`），助手的默认是「dsh：」。

`CHAT-DRAW-ITEM` 现在按 `CHAT-MARKDOWN-MESSAGE-P`（助手 + `:text`，正式回答与中间叙述都算）
决定：是就不写前缀，不是才写。前缀只留给模型提问 / 报错 / 打断 / 系统消息那几种。有窗探针
6e 节两条：各造一条中间叙述与正式回答，断言两者正文前都没有「dsh：」。

### 2026-10-15（回车之后卡顿：跑着时**只**不并串本回合；增量续画尾巴；一次回车只落一次盘）

用户报「每次输入按回车之后又卡顿」。真会话已经 3000 条消息，离屏探针（用真实会话的副本）
量下来是三件事叠在一起：

- **每来一条消息就整段重放，而重放时把整段历史都拆成单项**：`CHAT-TRANSCRIPT-ITEMS` 传
  `:RUNNING` 时旧口径对**所有**消息都不并串，2926 条消息的会话一次重画要建 **2926** 项、
  实测 **1.7~2.5 秒**（空闲时并串成 388 项、0.27 秒）。这是卡顿的主项，而且画面上会把整段
  历史都拆开。修法：跑着时**只有最后一回合**（最后一条你的消息**之后**）不并串，更早的回合
  照旧并串（`code/chat/fold.lisp`）—— 一次重画回落到 **~0.3 秒**。新增两条审计钉住它
  （`check-chat-fold` 60→**62**）。
- **同步那一段本来就有两笔浪费**：`APPEND-CHAT-TRANSCRIPT-MESSAGE` 没压
  `*CHANGING-STREAM*`，每个 `FORMAT` 各触发一次 `seos-finish-output`（长会话里一次
  33~37ms），一条用户消息两三行就白等两三拍（实测 73~87ms）；`CHAT-BEGIN-TURN` 里
  「追加用户消息」的节流保存与「写 :RUNNING」又各写一次整份 4.6MB 的盘（各 ~57ms）。
  修法：前者用新的 `CHAT-TRANSCRIPT-DEFERRED-DRAW` 压到末尾一次刷（~37ms）；后者加
  `*CHAT-STORE-HOLD-SAVES*` 挡掉前一次，一次回车只写一次盘。新增两条审计（`check-chat-store`
  37→**45**）。
  - **踩到的一个编译顺序坑**：`*CHAT-STORE-HOLD-SAVES*` 的 `defvar` 在 STORE.LISP，而
    `CHAT-BEGIN-TURN` 在**先编译**的 CHAT.LISP；不先 `(declaim (special …))` 的话那个 `LET`
    会被当**词法**绑定、STORE.LISP 里读的是全局值，挡不住（实测还是写两次）。已在 CHAT.LISP
    顶部与那几个 `ftype` 放一起补上声明。
- **增量续画尾巴**：新增 `REFRESH-CHAT-TRANSCRIPT-LIVE` —— 回合跑着、上次也是**跑着时**整段
  重放过的、**实时思考框不在**、没有待答问题时，只把新来的那几条消息续画在面板末尾，不整段
  重放（实测 40~46ms）；别的时机一律回落整段。`COM-CHAT-REFRESH` 走这条；折叠摘要有新内容
  时另排 `COM-CHAT-REFRESH-ALL`（那改的是已经画好的那一行，必须整段重放）。
  - **实时思考框的出现/消失仍走整段重放**：框画在末尾，新消息得插到它**前面**；试过「摘掉
    框、续画、再把框画回去」，像素级比对（增量屏 vs 整段重放屏）对不上 —— 摘框让面板总高
    变短、滚动位置与整段重放差出一段。放弃那条路，框在的时候就回落整段（它 0.25 秒才变一次，
    内容变化另有局部重画，见 `REFRESH-LIVE-REASONING`；实测局部重画 ~10ms）。
- **顺手修一条过时的探针断言**：`6d07815` 去掉了折叠行最右端的箭头，但
  `probe-chat-panel.lisp` 里那条「箭头贴最右」还在（拉进来的那次没跟着改），一直红着。改成
  「折叠行不画箭头」，并把注释里的箭头说法一并订正。

验证：16 套 chat 审计全绿（含上面新增的 4 条）；新增探针 `dev/repl/probe-chat-tail.lisp`
（**5/5**，合成一条 541 条消息的会话、拿窗口镜像**逐像素**比对续画屏与整段重放屏，并断言
续画更快）；`probe-chat-panel` 离屏 **128/129**（唯一红的是那条**已知**的分隔线像素抖动，
见 §8 2026-10-13）。离屏探针（真实会话副本、3048 条消息）的数字：跑着时整段重放
**1686~2541ms → ~480ms**（多出来的就是本回合不并串的那一段），只续画两条消息 **~42ms**，
实时框首次出现 314→339ms（仍整段重放）、局部刷新 **~10ms**；`EIKONAL_RUN=0 ./run.sh`
BUILD-OK。

### 2026-10-15（折叠行显示正文**第一句**：模型第一句先给总结；框右边留白）

用户要「折叠框折叠完后显示第一句」，随后两次提折叠行「贴着面板右边」、要离边沿留一点空白。
两件事都在这一轮：折叠行那句本机预览从「正文第一**行**」改成「正文第一**句**」，另外请模型
把**第一句就写成总结**（这样那一行不等模型压句也看得懂）；折叠框右侧新增常量留白。

- **本机预览取第一句**（`code/chat/summary.lisp`）：新增 `CHAT-SUMMARY-SENTENCE-END` ——
  句末标点（中文 `。！？` 与 ASCII `!?`）算进这一句，**换行也断句**；ASCII 的 `.` 要后面跟
  空白或行尾才算句末（`store.lisp`、`3.14` 这类不从中间切开）。`.` 后面又是句末标点或
  另一个 `.` 也算（`...` 的常见写法）。找不到句末标点就回到行尾/文末。`CHAT-SUMMARY-PREVIEW`
  仍压掉行内连续空白并按 +CHAT-SUMMARY-PREVIEW-LIMIT+ 截断。
- **模型侧第一句先给总结**（`code/chat/harness/dsh.lisp`）：新增 system prompt section
  `eikonal:reply-summary-first`（函数 `REGISTER-REPLY-SUMMARY-GUIDANCE`），内容要求每条写给
  用户的回复**第一句就是总结**、并明说**思考不在此列**（思考那条自己会折，第一句就是思维的
  开头，先写总结反而挤掉真正的想法）。注册方式与既有的「改文件前先 read」那段完全相同：
  标准档树上才有 system-prompt 服务，minimal 档跳过；disposer 记在 deployment plist 的
  `:reply-guidance` 上，`DSH-CHAT-BACKEND-STOP` 拆树前按 answerer / guidance 同样的顺序摘掉。
- **框右边留白**（`code/gui/mcclim-esa/chat.lisp`）：新增 `+CHAT-FOLD-RIGHT-MARGIN+` = **56**
  （原来写死 12）。留白按**框记录的外接矩形**实测，不能按文本宽度算（边框自己还往外撑一截，
  顶开的空格又只能整格取整）。新增探针 `dev/repl/probe-fold-margin.lisp` 扫 12～72 各档，
  56 档离屏实测：面板铺满窗口时框右沿离右沿 **46 像素**、编辑区露出来（面板宽 560）时
  **37 像素**（24/32 只剩 14，40/48 是 30）。
- **顺带补一处上一条漏掉的**：上一轮（06a77dc）只把耗时从「单条/整串那一行」去掉，
  **展开后每条成员行**（`CHAT-DRAW-FOLDED-MEMBER`）还印着「（1.2 秒）」。这次一并去掉，
  与 DSH 默认一致（它的单行没有耗时）。
- **顺带修一处探针旧文案**：`dev/repl/probe-live-reasoning.lisp` 收尾那条还在找
  「过程：思考 1 · 工具调用 1」，而 06a77dc 已把总账改成只报计数 —— 改成
  「1 次工具调用 · 2 条消息」；跑着时那条原来只判「没有「过程：」」，现在拿计数文案判
  「有没有并串」，否则文案一改它就自动变空断言。
- **验证**：`EIKONAL_RUN=0 ./run.sh` → `BUILD-OK` + `CHAT-BACKEND-LOADED: dsh (STANDARD)`；
  `check-chat-summary` **23 → 27**（新增第一句、换行断句、中文问叹号、英文句点跟空白四条，
  `store.lisp` 那条改写成「句点不算句末」）；`check-chat-harness` **31 → 33**（新增两条：标准档
  树上挂着「第一句先给总结」与「改文件前先 read」两段 section —— 只看 `SYSTEM-PROMPT-ASSEMBLE`
  装出来的 section，不调 `RENDER-PROMPT`，免得给 persona 的 `{{model}}` 插值）；回归
  `check-chat-fold` 60、`check-chat-live-reasoning` 13、`check-chat-reasoning` 23、
  `check-chat` 71，失败数都是 0；`probe-fold-margin`（离屏开窗）打出上表各档数字；
  `probe-live-reasoning`（离屏开窗）**14/14**；`probe-chat-panel`（离屏开窗）**122/123**，
  唯一红的还是那条已知的分隔线像素抖动；`tools/check-style.py` **157 个文件 0 问题**。
  **要重启 eikonal 才生效。**
- **没验到的**：真模型看到这段 prompt 后**第一句真的是总结**（只验到 section 挂进了标准档
  的组装结果）；真窗口里右侧留白的观感（探针只量了几何）；同一段文字换个长度时留白在一格
  之内的跳动（探针只跑了夹具那一段）。

### 2026-10-15（面板折叠策略与图标改成 DSH 默认那一套）

用户：「把 eikonal 面板的折叠策略和图标按你（deepseek harness 默认）的来做」。对照的权威
来源是 DSH 客户端：`ui-chat`（`ChatNodeSeat` 的 `processWindowReady`、`turn-process.ts` 的
`TURN_PROCESS_INDEPENDENT_KINDS`、`TurnProcessNodeView`＋`locales.ts` 的组行文案、
`ReasoningRow`）、`ui-tool`（`tool-call-model.ts` 的 `TOOL_VARIANTS`/`TOOL_TITLE_KEYS`、
`GenericToolCard.tsx` 的 `VARIANT_ICONS`）。

- **折叠策略**（`code/chat/fold.lisp` 的 `chat-message-default-fold-p`）：折的只有**过程
  噪音** —— 思考、工具调用、工具结果、**中间叙述**；不折 —— 正式回答（DSH 那边它就是
  answer 锚点、不在过程窗口里）、你的消息、模型提问、出错 / 打断 / 系统消息（DSH 把
  turn-error 等当独立节点）。**回合跑着时一概不折**（DSH 的 foldable 要求 `turnClosed`），
  收尾才并成折叠块；`chat-transcript-items` 里那个 `running` 分支因此删掉。
  **这两条与 2026-10-13 的用户口径相反**（当时要「中间叙述不折叠」与「跑着时也折（先不并
  串）」）—— 按用户这次「照默认做」的要求改过来。
- **组行文案**（`chat-process-group-summary`）：照 `TurnProcessNodeView`＋`locales.ts` 的
  `message.turnProcess.*` —— 只报非零的 `N 次工具调用 · N 条消息 · N 个 subagent`，全零写
  「已思考」；不再有「过程：思考 3 · 工具结果 2」那种按种类罗列，也不报行数/字数。
- **单行摘要去耗时**：DSH 那一行没有耗时（用时在回合那一级），`chat-fold-item-duration`
  与折叠行末尾的「（1.2s）」一并删掉。摘要本身仍是「标题 · 本机预览（正文第一非空行）」，
  与默认的「原始片段」（首行；跑着时最后一行）一致（模型总结那条路已随 Qwen 一起去掉）。
- **图标**（`+chat-category-glyphs+`，都实测过 DejaVu Sans Mono 有字形）：**先把上游那 12
  个 SVG 逐个渲染成图看过**（不是照名字猜 —— 这一步纠了两处：`IconThinkOutline` 是**原子**
  不是星号，`IconApiOutline`（bash 那档）是**圆角框里的 `>_` 终端提示符**、不是命令键）。
  于是：`others`（认不出的工具）从 `•` 换成 **✦**（默认的 Sparkle，大小两颗四角星）；
  `web_search` 另立 **globe 档 ⊕**（带经纬线的地球，不再并进 search）；模型提问是 **?**；
  **思考从 ✻ 换成 ⚛（原子）**；bash/pwsh 仍是 **❯**（终端提示符，本来就对）；其余（搜索 ⌕、
  读取 ▤、编辑 ✎、代码 λ）与标题表本来就和默认一致，未动。
- **没做的一条**：DSH 的**单行** chevron 在 leading（悬停/展开时替换图标），eikonal 仍按
  2026-10-13 的要求贴最右（组行在右这条两边一致）。这条要不要也照默认挪，等用户定。

验证：`./run.sh`（默认参数）`BUILD-OK`＋`CHAT-BACKEND-LOADED: dsh (STANDARD)`；
`check-chat-fold` **60 项 0 失败**（其中 12 条断言按新口径改过）；`check-chat-live-reasoning`
13、`check-chat-reasoning` 23、`check-chat-empty-reply` 33，失败数都是 0；`check-style.py`
156 个文件 0 问题。（`dev/repl` 里那几个真窗口探针断言的是旧文案，下次动它们时一起改。）

### 2026-10-15（去掉本地 Qwen 提供方：折叠行的总结改回本机预览）

用户：「之前我让 eikonal 接入本地的 qwen 模型，现在去掉」。

- 删掉 `code/chat/qwen/`（整个 `eikonal.chat.qwen`，310 行：拼提示词、拿 curl 打
  `127.0.0.1:11434` 的 Ollama、从回答里抠 `response`、清理模型那句）与它的审计
  `dev/audits/check-chat-qwen.lisp`（26 项）。
- `run.lisp` 里那段「按需加载并提供 `SUMMARY-PROVIDER` 横幅」一并去掉（它是**可选**加载，
  所以删掉只影响折叠行那句话的来源）。构建输出里不再有那一行。
- **总结那一层保留**（`code/chat/summary.lisp`）：它本来就是提供方无关的（提供方登记、
  按消息缓存、后台串行、失败节流、生成好回调），没有提供方时 `CHAT-MESSAGE-SUMMARY`
  直接给 NIL，折叠行画**本机预览**（正文第一非空行），功能照常。代码与注释里指向 qwen 的
  地方改成「由宿主登记，本仓库默认不装」。
- 顺带清掉指向它的文档/探针注释（`dev/README.md` 里那一行、`dev/repl` 两个探针、
  `check-chat-summary.lisp` 的文件头）；§8 里 2026-10-13 那两条是历史，留着。
- 本机没留残骸：`~/.qwen` 不存在，`~/.eikonal.d/config.lisp` 里也没有 qwen 开关。

验证：`./run.sh`（默认参数）`BUILD-OK` + `CHAT-BACKEND-LOADED: dsh (STANDARD)`，构建输出里
**没有** `SUMMARY-PROVIDER` 那一行；`check-style.py` 156 个文件 0 问题；`check-chat-summary`
23 项、`check-chat-fold` 60 项、`check-chat-live-reasoning` 13 项，失败数都是 0。

### 2026-10-13（中间叙述不折：助手写的正文一律整段铺开）

用户要「**中间叙述不折叠**」（这句话当天先在 dsh web 那侧落实，口径记在工作区的
`dsh-web-live-fold.md`：折叠窗只收思考 / 工具行 / 上下文注入 / 重试行，**助手叙述与正式回答
都始终可见**；随后要求把这套语义落回 eikonal 面板、dsh 源码不动）。eikonal 原来按「两个正式
回答之间的东西全折」把中间叙述也折进过程块，模型写给用户看的说明就此看不见了。

- **判断层**（`code/chat/fold.lisp`）：`CHAT-MESSAGE-DEFAULT-FOLD-P` 里那条「其余全是过程
  噪音：折」前面多一条 —— **助手 + `:text` 一律不折**（正式回答与中间叙述都留着）；
  `CHAT-MESSAGE-FINAL-ANSWER-P` 继续区分「哪一条才是这一回合的正式回答」（它不再决定折
  不折），文件头与相关 docstring 一并改口径。并串那一步不受影响：助手正文把要折的串截断，
  于是过程内容仍各自并框、只是中间叙述自己占一条。
- **验证**：`dev/audits/check-chat-fold.lisp` **60/60**（四处旧口径改掉：显式 NIL 的中间叙述
  不折、超长中间叙述不折、并串用例里中间叙述把串截成两段 —— 前后各一个过程框、跑着时助手
  正文照旧不折）；`check-chat` 71/71、`check-chat-markdown` 25/25、`check-chat-reasoning`
  23/23、`check-chat-live-reasoning` 13/13；`tools/check-style.py --scope main` 153 文件
  0 问题。**要重启 eikonal 才生效。**
- **没验到的**：真窗口里「中间叙述整段铺开」的观感（有窗探针那一节用的夹具里没有中间叙述）。

### 2026-10-13（折叠行显示本地模型生成的一句总结；折叠箭头挪到最右）

用户要「折叠框里面显示总结语句，而不是多少字多少行。折叠箭头放最右边」，并点明 `~/.qwen`
里有一个本地模型可以用它生成摘要；随后明确**合并后的总账保留计数**（那一行继续报「过程：
思考 3 · 工具调用 2」）。

- **折叠行那一行换内容**（`code/gui/mcclim-esa/chat.lisp`）：单条过程行从「[图标] 标题 ·
  N 行 / M 字」变成「[图标] 标题 · 一句话总结」；那句总结由本地模型现生成，等它的时候先显示
  **本机预览**（正文第一个非空行，压掉连续空白、超长截断补「…」，见 `CHAT-SUMMARY-PREVIEW`）。
  合并后的总账（`CHAT-PROCESS-GROUP-SUMMARY`）照旧报计数 —— 用户明确要的。
- **箭头贴最右**：新 `CHAT-DRAW-FOLD-LINE` 把「图标 + 标题 · 摘要（耗时）」靠左写、用空格顶到
  右沿、再画 ▸/▾、换行；`CHAT-FOLD-FIT` 按**像素**截断摘要、`CHAT-FOLD-PAD-STRING` 按空格宽
  算顶多少格。右沿取 `STREAM-LINE-WIDTH`，当前左沿取 `STREAM-CURSOR-POSITION`（展开后的成员
  行缩进 16 像素要减掉）。`CHAT-DRAW-ICON` 换成 `CHAT-CATEGORY-ICON-STRING`（整行要先拼成一个
  字符串去量宽）。
- **语言中立的调度层**（新 `code/chat/summary.lisp`，系统 `eikonal.chat`）：提供方登记
  （`CHAT-REGISTER-SUMMARY-PROVIDER`）、按消息 EQ 缓存、**一条后台线程串行**生成（不与界面
  线程抢 GPU）、生成好之后回调（`CHAT-REGISTER-SUMMARY-UPDATED-HOOK`；界面拿它请 frame 线程
  重画）、失败记时刻并按 `+CHAT-SUMMARY-RETRY-SECONDS+` 节流重试。`CHAT-MESSAGE-SUMMARY` 只查
  缓存 / 排队、**立刻返回 NIL**，绝不阻塞画面。
- **本地模型提供方**（新系统 `eikonal.chat.qwen`，`code/chat/qwen/`）：把消息拼成提示词
  （系统提示词钉成「一句不超过 30 字的摘要」，正文按 4000 字截断），用 `curl` 打 Ollama 的
  `/api/generate`（`think:false`、`temperature 0.2`、`num_predict 96`），从回答里抠 `response`
  字段（自带 JSON 转义 / 字符串解码，不拉 JSON 库）。模型 / 端点 / curl / 超时都能用环境变量
  覆盖（`EIKONAL_SUMMARY_MODEL` / `_URL` / `_CURL` / `_TIMEOUT`）；`EIKONAL_SUMMARY=0` 或
  `QWEN-SUMMARY-DISABLE` 关掉，关掉只是退回本机预览。`RUN.LISP` 默认加载它 —— 加载只登记一个
  函数，不连模型、不起线程，第一条折叠行出现时才生成。
- **验证**：
  - `EIKONAL_RUN=0 ./run.sh` → `BUILD-OK` + `CORE-IS-LANGUAGE-NEUTRAL` +
    `SUMMARY-PROVIDER: qwen` + `CHAT-BACKEND-LOADED: dsh (STANDARD)`；
  - 新无窗审计 `dev/audits/check-chat-summary.lisp` **23/23**（预览、缓存、后台线程、待办去重、
    失败节流、回调、串行顺序）；`dev/audits/check-chat-qwen.lisp` **26/26**（JSON 转义 / 解码、
    抠 `response`、清理那句、提示词、请求体、开关、端点打不通返回 NIL）；既有 `check-chat-fold`
    **60/60**；
  - **真模型试跑**：拿现场这段思考问 `qwen3.8:27b`（Ollama 已起、权重热着），约 0.5 秒回
    「检查store.lisp会话持久化非原子写入问题」；
  - 活窗口（offscreen）`probe-live-reasoning` **14/14**（跑着时那行显示本机预览「思考 ·
    line-40」、箭头在右端；收尾并成总账「过程：思考 1 · 工具调用 1」照旧计数）；`probe-chat-panel`
    **123 通过 / 1 红**，红的还是那条已知分隔线像素抖动；
  - `tools/check-style.py` 159 文件 0 问题。**要重启 eikonal 才生效。**
- **没验到的 / 已知缺口**：总结是**内存缓存**，不进会话落盘，重启后重新生成；两个活窗口探针都
  **不加载** `eikonal.chat.qwen`，所以它们看到的仍会是本机预览（真模型那一句只在 REPL 手验过，
  真窗口里的观感没看）；第一次请求要把 16G 权重量进显存（约十几秒），
  `EIKONAL_SUMMARY_TIMEOUT` 默认 120 秒兜住；提供方假定 `ollama serve` 已经起着（端点是
  `http://127.0.0.1:11434`），没起时按「这次没生成出来」处理、60 秒后重试。

### 2026-10-13（光标改成 Emacs 那种实心方块）

用户要「光标改成 emacs 那种，粗的」。原来 `DRAW-CURSOR` 画的是 3px 宽的蓝竖条
（`(1- x)` 到 `(+ x 2)`）。改成 Emacs 的 **box cursor**：

- **实心方块**（`code/gui/mcclim-esa/view/fundamental/view.lisp` 的 `DRAW-CURSOR`）：
  宽 = 光标下那个字符格子的宽（行尾没有字就用一个空格的宽，按该行结束时的样式量），
  高 = 行高（`ascent + descent`），左沿 = 行的 inset + 光标前那些字的宽度。
- **反白**：方块先画蓝，再把光标下那个字按它自己的 text style 用**背景色（白）**重画
  一遍 —— 就是 Emacs 的反显。字符所在的 segment 由已有的 `SEGMENT-OF-ITEM` 找出来，
  样式对得上；行尾没有字就不画。
- **行尾样式**：方块跨到行尾时用 `LINE-CARET-STYLE`（该行最后一个 segment 的样式）量空格，
  不能顺手用窗格当前样式 —— 那是默认样式，`TEXT-STYLE-FUNCTION` 给这一行换过字体就不对。
- **IME 候选框**：`NOTE-CARET-POSITION` 报的宽度从 2 改成方块宽，候选框跟着方块走。
- **验证**：新增无窗审计 `dev/audits/check-cursor.lisp` **11/11**（等宽 26 下字格 11px >
  旧竖条；方块左沿/上沿/高对得上布局；压在 `b` 上有 23 个近白像素 = 反白；行尾是空格宽的
  空蓝块、没有反白字迹）；回归 `check-soft-wrap`、`check-variable-text-layout` 失败数 0；
  `probe-chat-panel`（真窗口/offscreen）**122 通过 / 1 红**，红的还是那条已知分隔线像素抖动；
  `tools/check-style.py --scope main` 153 文件 0 问题。
- **一处坑**：新加的取 segment 的辅助函数一开始也叫 `SEGMENT-OF-ITEM`，与同文件已有的
  那个（接 segment 列表、`ITEM-X-IN-ROW` 在用）重名，把软换行弄坏了（`check-soft-wrap`
  立刻报 type error）；改成复用已有的那个（`ROW-OF-ITEM` 找行、再 `SEGMENT-OF-ITEM` 找
  segment）。

### 2026-10-13（字体层加 FreeType：标题用上真正的粗体黑体）

上一轮找不到粗体中文，只好在画标题时叠画几遍假装加粗。用户说「系统里面字体应该是齐全的，
你再检查一下」。这次把整个文件系统扫了一遍（6329 个字体文件，按 CJK 覆盖 + 字重 + 轮廓
类型筛）：**粗体中文是有的**，Noto Sans CJK / Noto Serif CJK / Fandol / Harano Aji 全是
OpenType/PostScript（CFF，sfnt magic `OTTO`），而且大多在 `.ttc` 集合里；纯 TrueType
`glyf` 且 weight ≥ 700 的中文一个也没有（`glyf` 的粗体 CJK 只有韩文 Un 那两份，简体覆盖
不全）。上一轮的说法里有一处错：`zpb-ttf` **并不是打不开 `.ttc`**（它支持 collection，
`open-font-loader` 有 `:collection-index`，实测能开 `uming.ttc`）；它拒绝的是 **CFF
轮廓**。也就是说字体不缺，缺的是渲染层读 CFF 的能力。

- **新字体层**（`mcclim/extensions/fonts/freetype-font.lisp`，新文件）：用 CFFI 接系统
  `libfreetype`（只声明读得到的字段：`FT_FaceRec` 到 `glyph`、`FT_GlyphSlotRec` 到
  `bitmap-top`），实现 McCLIM 那套字形协议（`FONT-PORT` / `FONT-GLYPH-INFO` /
  `FONT-ASCENT` 等），度量算术与 `MAKE-GLYPH-PIXARRAY` 一字不差（`ORIGIN-X/Y`、
  `ADVANCE-DX/DY`、包围盒），所以中排与布局不用改。`FONT-GLYPH-INFO` 是共用的，只是多一个
  `FREETYPE-FONT` 分支。
- **接进映射**（`mcclim-native-ttf.lisp`）：`*FREETYPE-FAMILIES/FACES*` 与 `*FAMILIES/FACES*`
  同形，值是 `(:PATH … :INDEX n)`（集合里选脸）；`TEXT-STYLE-MAPPING` 先查这张表、
  再落回 zpb-ttf；端口上多一张 `FREETYPE-FONT-CACHE`（`(路径 索引 字号)` → 字体），
  `INVALIDATE-PORT-FONT-CACHE` 会 `FT_Done_Face`。`FT_Face` 不线程安全，加载/取位图
  一步上锁（`*FREETYPE-LOCK*`）。
- **面板**（`code/gui/mcclim-esa/chat.lisp`）：`:HEI` 改注册到 FreeType 表，指到
  `/usr/share/fonts/opentype/noto/NotoSansCJK-Bold.ttc` 的 **SC** 脸（索引 2）；五个 face
  都指过去。**叠画加重（`*CHAT-HEADING-THICKEN-OFFSETS*` / `CHAT-DRAW-THICKENED-STRING`）
  整个删掉**，标题的粗来自 Bold 字重。机器上没有那份文件时退回 LXGW Neo XiHei。
- **验证**：`check-chat-heading-font` **20/20**（`:HEI` 在 FreeType 表上、五个 face 都指 SC
  Bold；标题 run 换族换字号、正文不受影响；同一个「中」标题黑体与正文回退宋体位图不同、
  都有墨；**同族 Bold 比 Regular 暗像素明显更多**（392 vs 267）；五个 face 与 `**加粗**`
  都映射得开；一个 CJK 标题字宽 34 = 全角）；`probe-heading-bold`（真窗口/offscreen）
  **5/5**（标题在输出记录里只出现**一遍**，后面正文回左边距 x=6）。回归：`check-chat-fold`
  60/60、`check-chat-markdown` 25/25、`check-chat-reasoning` 23/23、`check-chat` 71/71；
  `tools/check-style.py --scope main` 153 文件 0 问题。
- **没验到的**：真窗口里 Bold 标题的观感（审计只量了墨量、位置、宽度）；`FT_LOAD_RENDER`
  的 hinting 开关对观感的影响；竖排（`:top-to-bottom`）路径只按水平度量近似（聊天不用）。

### 2026-10-13（跑着时也折、只是先不并串；实时思考框收成一行）

上一条刚落「跑着时不折、整段铺开」，用户看完又改口径：**「在运行的时候，还是要折叠，只是
不折叠成最终的一条。思考框留一行滚动思考内容」**。问清后选定：跑着时**每条过程各自折一行、
先不并串**；实时思考框**固定一行、只显示最新那一行（跟随结尾）**。上一条那个「跑着时不折」
于是作废。

- **判断层**（`code/chat/fold.lisp`）：`CHAT-MESSAGE-DEFAULT-FOLD-P` 不再因 `:RUNNING` 说不折
  —— 跑着时折哪些与收尾后**完全一样**（正式回答 / 你的消息 / 模型提问不折，其余全折），
  `:RUNNING` 关键字留着只为接口兼容（旧脚本按它调用）。**区别只剩并串**：
  `CHAT-TRANSCRIPT-ITEMS` 在 `:RUNNING` 时把每条要折的**各自成一项**（不攒串），收尾时才回到
  「相邻要折项并成一项」的老规则 —— 于是跑着时面板是一列一行高的过程行，收尾那一下才并成
  「过程：思考 N · 工具结果 M」那一条总账。
- **画面层**（`code/gui/mcclim-esa/chat.lisp`）：`CHAT-DRAW-ITEM` 去掉 `:RUNNING` 分叉 ——
  它只按语言中立那层说的折不折走，跑着的切法由 `CHAT-TRANSCRIPT-ITEMS` 决定；于是跑着时每个
  过程框照旧记区间、点得开（上一条跑着时不记区间）。
- **实时思考框**：`CHAT-LIVE-REASONING-LINES`（整段折行）换成 `CHAT-LIVE-REASONING-LINE` ——
  只取尾部一截（新常量 `+CHAT-LIVE-REASONING-TAIL-CHARS+` 4000，只为最后一行不为整段重折）
  按窗宽折行后的**最后一行**（结尾空行不算）。框固定一行高；局部重画那套（`UPDATING-OUTPUT`
  + 只 `REDISPLAY` 这一条）原样不动，尺寸稳定后每次重画还更省。
- **验证**：`check-chat-fold` **60/60**（5c 节六条改口径：跑着时各色过程都折、正式回答与你照旧、
  要折的也各成一项且顺序不变、收尾才并串、旧名字照旧说折、单条思考也那一项就是自己）；
  `check-chat-live-reasoning` 13/13 不变；`probe-live-reasoning`（真窗口、offscreen）**14/14**
  （框里只有最新一行、只画一行、局部刷新 0 次整段重放、换行时老行让位、跑着时思考折一行且正文
  抠不出、两条过程各占一行且没有「过程：」、收尾才并成一条且只剩一个框、那口钟带最新一行上屏）；
  `probe-chat-panel`（真窗口、offscreen）**122 通过 / 1 红**，红的还是那条
  `整条线真的画出来了（那一条上不是白底）` 分隔线像素检查（有色像素占比 0.50，与上一条同款、
  上一次跑还是绿的，属像素抖动，代码没碰那一段）；顺带回归 `check-chat-reasoning` 23/23、
  `check-chat` 71/71；`tools/check-style.py --scope main` 152 文件 0 问题。
- **没验到的**：真模型长思考时「一行滚动」的观感（0.25 秒一拍的换行手感）；极窄窗宽下中文按字符
  折行取最后一行的裁切形状。

### 2026-10-13（标题再加重：叠画几遍，因为系统里没有粗体 CJK .ttf）

> **已被取代**：用户当天说「系统里面字体应该是齐全的，你再检查一下」，重查发现粗体中文是
> 有的，只是 CFF 轮廓 zpb-ttf 读不了；字体层因此加了 FreeType，标题改用真正的 Bold，叠画
> 加重整个删掉。见上面那条「字体层加 FreeType：标题用上真正的粗体黑体」。下面记的是当时
> 那个权宜做法。

用户看了上一条的黑体标题，说「不够黑」。查了一圈：系统里根本没有能用的粗体 CJK 字体 ——
`fc-list` 里带 bold/black 的中文字体只有 Noto Sans CJK / Fandol 那几份，而它们是 `.ttc`
（OpenType Collection）或 CFF 轮廓的 `.otf`，ZPB-TTF 两种都直接拒（实测报
「PostScript outlines not supported」）；纯 TrueType `glyf` 的中文 `.ttf` 只有 arphic 那一套
（宋/楷）和 Droid Sans Fallback（Regular），都不比 LXGW Neo XiHei 重。

- **改法：在界面这一层合成加粗**（`code/gui/mcclim-esa/chat.lisp`）：
  `*CHAT-HEADING-THICKEN-OFFSETS*` = `((0 . 0) (1 . 0) (0 . 1) (1 . 1))`；标题的每一串走
  `CHAT-DRAW-THICKENED-STRING` —— 第一遍正常写、后面三遍把光标往右下各错一格再写，画完把
  光标放回第一遍的结尾。第一遍不偏，所以汉字左沿仍与正文对齐；后面的内容位置一个像素不动。
  只有标题这么画（`CHAT-DRAW-MARKDOWN-RUNS` 多一个 `:THICKEN`，`CHAT-DRAW-MARKDOWN-BLOCK`
  的 `:HEADING` 传它），正文/列表/引用一个字节不动。
- **为什么用 `WRITE-STRING` 而不是 `DRAW-TEXT*`**：面板是可滚动、可重画的输出记录流，只有
  `WRITE-STRING` 的每一遍才进记录；`DRAW-TEXT*` 画在记录流上不保证进文本记录，滚动重画会丢。
- **加重多少**：离屏量同一串（34 号「你要做的」）的暗像素，单遍 654 → 叠画四遍 **1223**
  （约 +87%）。
- **验证**：`check-chat-heading-font` **17 → 20**（新增三条：按偏移叠画的墨明显更多、偏移
  第一遍不偏且其余只往右下、偏移不止一遍）；新增活窗口 `probe-heading-bold` **4/4**（真面板
  流上标题进输出记录四遍 —— 证明四遍都走了记录、滚动重画不丢；标题后面那行正文记录左沿
  x=6，证明光标放回了一串结尾）；`check-chat-markdown` 25/25 不变；`tools/check-style.py
  --scope main` 153 文件 0 问题。
- **没验到的**：真窗口里的观感（加重后的字重与行高），探针只量了墨量与位置；1–6 级标题各
  字号档的加重观感也没逐档看。

### 2026-10-13（助手回答的标题改用黑体）

> **后续**：用户说这份黑体标题「不够黑」，当天先加了叠画加重，随后又改成用系统里的真粗体
> （字体层加 FreeType，见上面那条「字体层加 FreeType：标题用上真正的粗体黑体」）。这份
> LXGW 现在只是机器上没有 Noto CJK 时的退回。

用户要「回复里面的大字应该用黑体」——面板里助手回答的 Markdown 标题是唯一被放大的字，
而它原来只把字号加大、族仍随正文；正文的汉字走 McCLIM 那个全局回退字体 GBSN00LP（宋体，
见 §6.2），所以放大的汉字还是宋体。

- **黑体来源**：系统里现成的中文黑体多是 Noto CJK 那类 .ttc，ZPB-TTF 打不开；用的是
  texlive 里那份纯 .ttf 的 LXGW Neo XiHei（霞鹜新晰黑，
  `/usr/share/texlive/texmf-dist/fonts/truetype/public/lxgw-fonts/LXGWNeoXiHei.ttf`），
  简繁都收，ZPB-TTF 实测能开（family=`LXGW Neo XiHei`，`中`/`这`/`A` 都有）。
- **怎么接进 McCLIM**：`code/gui/mcclim-esa/chat.lisp` 把这份 .ttf 注册成一个新族 `:HEI`
  —— 往 `EIKONAL.MCCLIM.TRUETYPE:*FAMILIES/FACES*` 里加 `:ROMAN` / `:BOLD` / `:ITALIC`
  等五个 face 的条目 —— 画标题那一档把族传成它；正文、思考、用户那条一个字节都不动。
  注册只在这份文件存在时发生，机器上没有就退回原样（标题随窗格默认族）。
- **为什么五个 face 都指同一份文件**：标题里可以嵌 `**加粗**`，而这份黑体只有 Regular
  一个字重；不指过去的话，一个粗体 run 会让 `TEXT-STYLE-MAPPING` 报「can't map the text
  style」，把整段回答打断。
- **验证**：新增 `dev/audits/check-chat-heading-font.lisp` **17/17**（:HEI 注册与五个 face、
  标题 run 的族/字号、正文不被牵连、RasterImage 下「中」在标题黑体与回退宋体下的位图不同且
  都有墨迹、标题里嵌 `**加粗**` 能映射）；`check-chat-markdown` 25/25 不变；
  `tools/check-style.py` 152 文件 0 问题。
- **没验到的**：真窗口里的观感（黑体标题与等宽正文并排的字重与行高），探针没单独量标题。

### 2026-10-13（思考的时候先不折，最后再整块折：跑着的回合整段铺开）

> **已被取代**：用户当天又改成「跑着时也折、只是先不并串；实时思考框收成一行」，见上面那条
> 「跑着时也折、只是先不并串；实时思考框收成一行」。下面记的是当时那个口径。

用户要「eikonal 在思考的时候先不总折叠，最后再整块折」。原来的口径（2026-10-12）是**任何时候**
都把两个正式回答之间的东西并成一个折叠框，实时思考只露尾部 6 行滚动 —— 也就是**边跑边折**。
用户要改成**跑着时不折、收尾那一下才折**：模型正在想的、刚调过的工具，都整段铺开看得见；
回合 `turn/end` 之后才收成一个过程框。

- **规则加在语言中立那一层**（`code/chat/fold.lisp`）：`CHAT-MESSAGE-DEFAULT-FOLD-P` /
  `CHAT-MESSAGE-FOLDABLE-P` / `CHAT-MESSAGE-PROCESS-P` / `CHAT-TRANSCRIPT-ITEMS` 都多接一个
  `:RUNNING` 关键字；为真时**一条都不折、也不并串**（每条消息各成一项）。界面把
  `CHAT-SESSION-STATE` 是 `:RUNNING` 翻成这个关键字。不传（默认 NIL）行为一个字不变 ——
  收尾后照旧按 2026-10-12 的规则并成一个框。
- **实时思考不再截尾**（`code/gui/mcclim-esa/chat.lisp`）：`CHAT-DRAW-LIVE-REASONING` 画的框
  从「固定 6 行、看尾部」改成**整段铺开、跟着内容往下长**；相应的
  `+CHAT-LIVE-REASONING-LINES+`、`+CHAT-LIVE-REASONING-TAIL-CHARS+`、`CHAT-LIVE-TAIL-TEXT`
  都删了。局部重画那套没动：框长大也还是只 `REDISPLAY` 那一条记录（`refresh-live-reasoning`），
  实测灌到 23 行仍旧 0 次整段重放（探针）。
- **跑着的回合整段画**：`CHAT-DRAW-ITEM` 多接 `:RUNNING`，为真时一律走
  `CHAT-DRAW-MESSAGE-UNFOLDED`（过程行带自己的「思考：」「工具结果：」前缀）；
  `DISPLAY-CHAT-TRANSCRIPT` 把会话状态翻成它，并且跑着时**不记折叠区间**（没有可点的框）。
  收尾那条 `queue-chat-refresh` 照旧把面板重画一遍，于是整块折起来。
- **验证**：`check-chat-fold` **54 → 60**（新增 5c 节 6 项：跑着时思考 / 工具 / 中间叙述 / 报错都
  不折、正式回答与你照旧、不并串且顺序不变、收尾后并串与跑着时不同、只一条思考也各成一项）；
  活窗口 `probe-live-reasoning` **10 → 14**（实时框整段 12 行都在、再灌 10 行仍旧 0 次整段重放且
  老行还在、跑着时思考 12 行整段在面板上且折叠区间为空、收尾回 `:idle` 后折成「思考 · 12 行」摘要
  正文抠不出来）；`probe-chat-panel` 在临时把状态摆成 `:running` 那一节补了一次整段重画（否则下一节
  拿「跑着时铺开」的记录数去比收尾后的，会白红一条），本轮 offscreen 跑 **121/122** —— 唯一红的是
  `整条线真的画出来了（那一条上不是白底）` 那条**分隔线像素**检查（有色像素占比 0.50），那一段在
  「跑着时」那次刷新**之前**就量了、代码也没碰分隔线窗格，属这个环境里已有的像素抖动，不是本次改动
  引起；`tools/check-style.py` 150 文件 0 问题。
- **没验到的**：真模型长思考时整段越铺越长的手感（探针一次灌 23 行是合成的）；真回合里
  「落盘一条 → 面板重画 → 实时框接着长」这条交替路的观感；也没量过「整段铺开」在长会话 + 超大
  工具结果下的整段重画耗时（跑着时每次新消息都要整段重放，折叠本来是为了省这个 —— 这是用户
  明确换来的取舍）。

### 2026-10-13（真凶找到了：`tool/result` 的失败标记在 dsh 里有两种拼写）

接下面那条（`:error` 收尾不再只说「error」）：面板把出错代码说出来之后，当场那次就看清了 ——
`format v3 tool/result at seq 672 carries error metadata for a non-error tool result`。**根因在 dsh
那一侧，不在面板**：LLM 层建工具结果消息时写的是 `:error-p`，而会话格式的 v3 编码器（从上游
`isError` 逐字端口）要求 `:is-error` —— 于是**只要工具失败带结构化错误信息（`:error (:name … :code …)`），
编码器就拒，回合当场结束**；而内存里的 append 已经成功，所以面板看得见那条工具结果、会话日志里却
没有（10:22 那次「日志停在 tool/call」是同一件事）。改法：让 LLM 层说会话格式自己的拼写
`:is-error`（读的时候兼容旧的 `:error-p`，已落盘的日志照样读得出）。细节、复现与 11 套验证数字见
dsh 的 `log.md` §4.33。**要重启 eikonal 才生效。**

### 2026-10-13（选择框第一行改成问题本身；用法提示退回最下面的迷你缓冲）

用户报「给选择框的时候，提问直接在面板上面显示，而不是显示在最下面」。查下来：框里第一行
是那句通用用法提示（「请选择：↑/↓ 移动，回车确认，Esc 取消」），而**问题本身**只出现在
上面那条 `:QUESTION` 卡片与**最下面迷你缓冲**那一行（`[1/2] 午饭吃什么？ ↑/↓ 移动…`）——
框就在眼前，问题却要抬头看卡片、低头看迷你缓冲。

- **改法**（`code/gui/mcclim-esa/questions.lisp`）：`QUESTION-CHOICE-ROWS` 顶上那一行从
  用法提示换成**这一问的问题**，带它的 header（`~@[【~a】~]~a`，如「【午饭】午饭吃什么？」）；
  用法提示单拎成纯函数 `QUESTION-CHOICE-HINT`（按多选决定有没有「空格打勾」），
  `READ-QUESTION-CHOICE` 的迷你缓冲行改成 `[i/n] + 提示`，同一句话不再上下各说一遍。
- **验证**：`check-chat-questions` **46 → 47**（框第一行带 / 不带 header 两种、提示纯函数
  多选含「空格打勾」单选不含、「顶上那句」的断言改写成「顶上是问题」）；活窗口
  `probe-question-box` **13 → 14**（新增一条：框那条输出记录抠出来的文本里，问题在
  「▸ 1. 面」之前）；`tools/check-style.py` 150 文件 0 问题。
- **没改的**：`:QUESTION` 卡片消息照旧整段写进对话（多问一组的全貌、细节都在那儿，答完也
  作为记录留着），所以框头上那一行与卡片里的问题**在屏幕上会各出现一次** —— 要不要收掉
  其中一处，等看过真窗口的观感再定。

### 2026-10-13（过程行**逐行**展开：整串一个开关、串里每条各一个）

接上一条线（「过程行照 dsh web 的工具行画」）：两个回答之间的过程内容并成一个折叠框之后，
打开整串是**一口气把每条正文都排出来**，想细看某一条没别的办法。dsh web 那边是行级
DisclosureRow（`TurnProcessNodeView` 是整串那个开关，串里每条消息各由自己的行渲染，行有
自己的展开状态；串收着时成员根本不渲染）。这一轮把面板也改成行级。

- **状态分两格**（`code/gui/mcclim-esa/chat.lisp`）：整串的展开状态记在新的
  `*CHAT-EXPANDED-GROUPS*`（键 = 串的第一条消息），每条成员仍记在 `*CHAT-EXPANDED-MESSAGES*`
  （键 = 消息对象）。**必须分开**：串的键一直是第一条消息（串往后长时第一条稳定），而第一条
  自己现在也是一个可按的行 —— 共用一格的话，点整串与点第一行就是同一个开关。
- **画法**：新增 `CHAT-DRAW-FOLDED-MEMBER`，把一条成员画成自己的折叠行「▸ [图标] 标题 ·
  N 行 / M 字（耗时）」，展开时那行下面跟全文；整串展开时逐条调用它（原先是套在整串框里
  逐条画图标 + 标题 + 全文）。
- **一条实测出来的坑（要紧）**：成员画在整串框**里面**时，它的外接矩形是外层
  `WITH-OUTPUT-TO-OUTPUT-RECORD` 的**局部坐标** —— 实测整串区间是 `y=(727 891)`，成员却是
  `(56 94)`，拿它撞点击的流坐标永远不中。所以成员是整串框的**兄弟**、接在下面画、缩进
  16 像素，各是顶层记录；整串那行总账自己的区间仍只盖那一行。命中新增
  `CHAT-FOLDED-REGION-AT`（有多个盖住 Y 时取**最矮**那条，兜底），于是布局怎么变都不会
  点错目标。
- **`C-x t` 两批都管**：`FOLDABLE-MESSAGES` 从「一串只算串头」改成「每条成员都算」，
  另加 `FOLDABLE-GROUPS` 列串头；`TOGGLE-ALL-CHAT-MESSAGE-EXPANDED` 两批一起看（还有
  收着的就全展开）。
- **顺带修一处上一批的回归**：`CHAT-DRAW-MESSAGE-UNFOLDED` 的 LABEL 分支上一批改成了
  「图标 + 标题」，而 `CHAT-DRAW-ITEM` 对**不折**的消息（正式回答、你的消息、模型提问）
  也传 LABEL —— 于是正式回答顶上会多出一行「• 中间叙述」、你的消息变成「• 你的消息」。
  现在过程行的图标 + 标题只在 `CHAT-DRAW-FOLDED-MEMBER` 画，这一分支恢复原来的行内前缀
  （「你：」「dsh：」「问题：」，`CHAT-MESSAGE-LABEL` 也因此不再是死代码）。
- **验证**：`check-chat-reasoning` **23/23**（原 17 + 新增 6：整串与成员两格状态、翻整串
  不动成员、`C-x t` 两批、`FOLDABLE-MESSAGES` / `FOLDABLE-GROUPS`）；`check-chat-fold`
  **54/54**（未动）；活窗口 `probe-chat-panel` **122/122**（原 118；§6c 改写：整串展开后
  总账仍一行高、每条成员各有一个在整串下面且互不重叠的区间、点第一条只翻第一条、再点收回、
  点总账收回；§9 的 `C-x t` 顺带断言过程串也一并打开/收起）。
- **没验到的**：真眼睛下的观感（成员行是**接在整串下面、缩进 16 像素的小圆角框**，与 web
  那种「无边框、悬停才出 chevron」的行不同 —— 本仓没有悬停态）；`CHAT-FOLDED-REGION-AT`
  的「取最矮」在真实布局里没遇到需要兜底的嵌套（成员与总账现在互不重叠，是防御性写法）。

### 2026-10-13（过程行照 dsh web 的工具行画：图标 + 标题 · 摘要）

接上一条线（「正式回答之间全折 + 思考实时滚动」，见 §8 2026-10-12）：两个回答之间折成一块
之后，块里每一行还是「思考：N 行 / M 字」「工具结果：N 行 / M 字」这种纯文字。dsh web 那边
每一行是「[图标] 标题 · 摘要 [chevron]」（工具名决定图标与标题：Bash、读取、编辑、Grep……）。
这一轮把那一套搬到面板上。**逻辑那一半 10:22 就写了，但 GUI 那半、用例与记账都没跟上**，
`check-chat-fold` 也因为改动后的合并摘要口径一直红着 3 项 —— 这次把它收口。

- **逻辑层**（`code/chat/fold.lisp`）：`CHAT-MESSAGE-TOOL-NAME` 从 `%TOOL-NAME` 或正文开头
  认工具名；`CHAT-TOOL-DISPLAY-CATEGORY` 按 dsh web 的 `TOOL_VARIANTS` 分档（搜索 / 读取 /
  终端 / 编辑 / 代码 / 认不出）；`CHAT-MESSAGE-DISPLAY-CATEGORY` 给这条消息挑图标（思考是
  `:think`，工具行按工具名，别的 `:generic`）；`CHAT-TOOL-DISPLAY-TITLE` /
  `CHAT-MESSAGE-DISPLAY-TITLE` 按 dsh web 的 `TOOL_TITLE_KEYS` 给标题（Bash / 读取 / 读取图片 /
  编辑 / 写入 / 代码 / 查看 / 运行 Cordis 插件……）。这次补上 `run_code → :code` 与几条 cordis
  标题，跟 web 那两张表对齐。
- **一处真缺陷**：`chat-message` 结构里新加的 `%TOOL-NAME` 槽**没有读法**，而 `FOLD.LISP`
  调的是 `%CHAT-MESSAGE-TOOL-NAME` —— 一跑到「后端给了名字」这条就 `undefined function`。
  在 `CHAT.LISP` 补一个包装 `%CHAT-MESSAGE-TOOL-NAME`（读结构槽 `CHAT-MESSAGE-%TOOL-NAME`）。
- **界面层**（`code/gui/mcclim-esa/chat.lisp`）：新增 `+CHAT-CATEGORY-GLYPHS+` /
  `CHAT-DRAW-ICON` —— 每档一个 DejaVu Sans Mono 里有字形的字符（思考 ✻、搜索 ⌕、读取 ▤、
  终端 ❯、编辑 ✎、代码 λ、认不出 •；用 `check-glyph-dump` 那一套实测过）。折叠框那行：
  **单条**过程行画成「▸ [图标] 标题 · N 行 / M 字（耗时）」（`CHAT-FOLD-ITEM-SUMMARY` 改成
  web 口径），串起来那块仍是总账那一行（web 的总账行本来就没有图标）；展开时串里每条先画
  一行「[图标] 标题」再跟正文（`CHAT-DRAW-MESSAGE-UNFOLDED`），不再用「思考：」那种旧前缀。
- **验证**：`check-chat-fold` **54/54**（原 44；3 条按新总账口径改写，新增 10 条钉工具名 /
  档位 / 标题 / 总账分类）；`EIKONAL_RUN=0 ./run.sh` → `BUILD-OK` + `CORE-IS-LANGUAGE-NEUTRAL`
  + `CHAT-BACKEND-LOADED: dsh (STANDARD)`；活窗口探针 `probe-chat-panel` 新增一节（摘要行与
  展开行都要有那个字符图标、展开后正文真画出来）—— **118/118**；`tools/check-style.py`
  150 文件 0 问题。**要重启 eikonal 才生效。**
- **没验到的**：真键盘 / 真眼睛下的观感（图标在 26 px DejaVu Sans Mono 下的粗细，与 web 那些
  细线图标的差距）；web 的每一行是**各自**可展开的 DisclosureRow（点单行展开它自己的正文），
  本仓仍是「整块一个开关、展开就把串里每条的正文都排出来」，没做行级展开 —— 那要先改点击
  命中与展开状态键，记在这里备后续。

### 2026-10-13（`:error` 收尾不再只说「error」：说明里带上 dsh 记的出错代码）

用户报「eikonal 再次报错卡住」。翻当场那份会话记录与 dsh 自己的会话日志，时间线是：

- 回合 2 跑到第 92 步，模型那次 `edit`（要改 `code/chat/store.lisp`）失败：它引的 `old_string`
  里把 `` `:FINAL-P` `` 写成了 `` ` :FINAL-P` ``（反引号后多一个空格），dsh 的编辑工具把「最接近
  的一段 + 第一处差异」都报了出来。
- **0.39 秒后**面板上就多出了那条说明 —— 工具结果、下一次请求、失败、收尾全挤在这 0.39 秒里：
  请求是**一发出就被拒**，不是超时。
- dsh 记的收尾原因是 `(:kind :error :error (:message … :code …))`（`%TURN` 的 `handler-case` 折的，
  见它 core/agent-loop 的 `agent.lisp`）。可 `TURN-OUTCOME` **只取 `:kind`**，那一格被丢掉，面板
  于是只剩「（dsh 记的收尾原因：error）」加一句猜的「多半是模型那侧返回了空回复」。
- 用户随后发「继续」又一次失败：那一回合一行产出都没有，落到 `(t …)` 那支的硬编码正文，同样没有
  出错代码。

- **改法**（`code/chat/harness/dsh.lisp`）：`TURN-OUTCOME` 换成 `TURN-END-REASON`，把收尾原因的**整份
  plist** 交给收尾那几支；新增 `TURN-ERROR-FACTS`（收尾原因是 `:error` 时那句 `(:message … :code …)`）
  与 `TURN-ERROR-TEXT`（拼成「出错代码 X：message」）。`EMPTY-ANSWER-NOTE` 与新的 `NO-OUTPUT-NOTE`
  都把它写进去；原来写在 `(t …)` 里的硬编码正文搬进函数，两种情形（有/没有出错事实）分开措辞 ——
  有事实时说「这次不是模型说完的，是请求那一层先失败了」，没有时才保留原来那句猜测。
- **验证**：`dev/audits/check-chat-empty-reply.lisp` 新增 E（工具有产出之后请求失败）、F（一行产出
  都没有就失败）与 **G（退化收尾被 dsh 自动重试）** 三节；E/F 用一个**不可重试**的失败码
  （`MALFORMED_RESPONSE`）让断言与「要不要自动重试」无关，G 则走真链路：`EMPTY_RESPONSE` 的收尾
  进 dsh 的重试策略、`llm/retry` / `llm/retry-started` 两条记录落盘、第二次答复进面板、整场没有
  出错说明 —— **33 全过**（原 20 + 新增 13）；`EIKONAL_RUN=0 ./run.sh` → `BUILD-OK` +
  `CHAT-BACKEND-LOADED: dsh (STANDARD)`；`tools/check-style.py` 0 问题。
  **要重启 eikonal 才生效。**
- **没验到的**：那条说明在真窗口里的观感（红框 + 摘要里的「出错」仍按 `FOLD.LISP` 的规则推）。
- **顺带查清（「卡住」的根因，修在 dsh 那侧）**：这类失败**根本不会被重试**。dsh 的 `%STEP` 在
  attempt 以 `:error` 收尾时会向 `agent/request-error` 这个 waterfall 问「要不要重试」，而
  **`llm-retry` 插件没有移植**（`llm/llm-retry/` 只有判定核心 `recover-request-error`；两棵树的
  文件头都写着这一行没带）。默认可重试表里 `EMPTY_RESPONSE`（提供方偶尔发的零内容退化收尾）排
  第一个、默认 5 次、抖动指数退避 —— 策略齐了、执行的人没到。`compaction-basic` 只认
  `CONTEXT_WINDOW_EXCEEDED`，所以这回合以 `:error` 收尾恰好说明不是上下文超限。**插件已随本轮在
  dsh 那侧补齐**（见 dsh 的 `log.md` §4.31：插件挂到 `agent/request-error`，两棵树都挂了行，判定
  核心与事件常量顺带修了两处旧缺陷）；eikonal 这一侧的 G 节就是这条链的正面证明 —— 退化收尾 →
  重试 → 正式回答。

### 2026-10-13（模型最后一步没有正文：面板不再静悄悄收尾）

用户报「eikonal 思考完成之后没有动作」。翻当场那份会话记录（`~/.eikonal.d/chats.lisp`，
08:38:37–08:51:12 那一趟，79 步 / 121 次工具调用）：回合状态 `:IDLE`、`TURN-DURATION`
756.067986d0，而面板上最后一条是**工具结果**；12 条助手 `:text` 全部 `FINAL-P = NIL`，
79 条 `:reasoning` 里最后一条正是第 79 步那段的 —— 也就是说**整场没有一条正式回答**，
收尾那一步（第 80 步）连思考都没产出。

- **成因（dsh 那边是按设计，漏的是面板这一侧的兜底）**：dsh 的收尾规则是「这一步没有工具
  调用 = 这一趟结束」（Lisp 端口 `core/agent-loop` 的 `%STEP`；上游 TS 那份是
  `if (toolCalls.length === 0) return { kind: 'completed' }`，同一条），而 `TURN-TRANSCRIPT`
  （`boot/minimal-driver`）**按内容块产行**：模型最后一步若交一条空回复（一个内容块都没有）
  就一行都不产出，只有思考的也只产出一条思考行。于是回合以 `:completed` 正常收尾，而
  `CHAT-BACKEND-SEND` 里原有的两条兜底都不成立 —— `(null outcome)` 不成立（收尾了），
  「没有任何产出」也不成立（有工具调用/结果）。面板因此**静悄悄地停在半路**，与 §8 前面
  那条「用户报的『然后就停止了』」是同一类毛病。
- **改法**（`code/chat/harness/dsh.lisp`）：加 `TURN-FINAL-ANSWER-P`（这一回合的行里有没有
  「助手那一步没有工具调用、而且有正文」的 `:text` 行；全空白也算没有）与
  `EMPTY-ANSWER-NOTE`，在打断、未收尾两条之后加一条分支：**收尾了却没有正式回答**就补一条
  `:error` 说明（写明 dsh 记的收尾原因）。`:error` 进折叠块会把框画成红色、摘要里也点得出
  「出错」（见 `FOLD.LISP`），不会跟着过程内容一起被忽略。
- **顺带堵掉的另一半**：`((or ON-MESSAGE ROWS) messages)` 改成 `((or ROWS messages) messages)`
  —— 整段空回复（连工具都没调用）时 `ROWS` 全空、`messages` 也空，原来那个条件因为
  `ON-MESSAGE` 为真照样成立，于是连「这一回合没有产出任何内容」那条都落不下来（它自己的
  注释写的「standard 树漏了 HTTP transport 那次就是这么表现的」正是这个）。现在按 `ROWS` 判。
- **验证**：新增审计 `dev/audits/check-chat-empty-reply.lisp`（真跑 dsh，脚本化 adapter，
  不连网、不开窗）—— A 空回复 / B 只有思考 / C 正常正文（对照组）/ D 整段空回复，**20 全过**；
  `EIKONAL_RUN=0 ./run.sh` → `BUILD-OK` + `CHAT-BACKEND-LOADED: dsh (STANDARD)`。
  **要重启 eikonal 才生效。**
- **没验到的**：真模型真返回空回复那一下（这一次只到「dsh 真跑到那一步、面板真拿到说明」为止）；
  以及那条说明在真窗口里的观感（红框 + 摘要里的「出错」是按 `FOLD.LISP` 的规则推的）。

### 2026-10-12（等用户答题不再被看门狗误报成卡住）

§8 上一条末尾列的「顺带查清的第 1 件」：18:49 那份 dump 里跑回合的线程不是卡死，而是
`SLEEP 0.2` 轮询在 `ANSWER-USER-QUESTIONS` —— **模型停下来在面板上等用户选选项**
（`ask_user_question`）。看门狗只按「后端交出来的消息条数」判进度，等人期间一条不涨，300 秒
就 dump 线程栈、往面板写一条「可能卡住」的说明。但等人是**有界的等待**（那一问自己有一小时
上限），不是卡在不可打断的调用上。

- **记号的立与放**（`code/gui/mcclim-esa/questions.lisp`）：`ANSWER-USER-QUESTIONS` 摆下
  pending 就 `CHAT-SESSION-NOTE-AWAITING-USER session t`，`unwind-protect` 收尾时放下；
  `CHAT-BEGIN-TURN` 开新回合、`CHAT-FINISH-TURN` 异常收尾各兜底清一次（`code/chat/chat.lisp`）。
  会话上新增短暂的 `%AWAITING-USER-P` 槽（不进消息表、不落盘）与导出的
  `CHAT-SESSION-AWAITING-USER-P` / `CHAT-SESSION-NOTE-AWAITING-USER`。
- **看门狗**（`code/chat/watchdog.lisp`）：`CHAT-WATCHDOG-START` 多收一个 `:WAITING-P` 谓词
  （槽 `WAITING-P`），主循环每一拍先问它 —— 为真就把停滞计时往后推、并清掉「这段已经 dump 过」
  的标记，所以等人期间绝不 dump；等人一结束从**那一刻**重新起算，之后的真停滞照旧抓。
  `CHAT-FINISH-TURN` 把 `(lambda () (CHAT-SESSION-AWAITING-USER-P session))` 传进去。
- **一个命名坑**：槽 `WAITING-P` 的访问器就叫 `CHAT-WATCHDOG-WAITING-P`，那个「读谓词」的
  helper 因此叫 `CHAT-WATCHDOG-AWAITING-USER-P` —— 同名三参版会覆盖访问器（本树踩过
  `LINE-LAYOUT-KEY` 那次，症状是读槽报 invalid number of arguments）。
- **验证**：`check-chat-stall` 新增第 5 节（直接驱动看门狗，阈值 2 秒、等人连着 5 秒）——
  **23 全过**（原 19 + 新增 4）：等人期间无 dump / 无说明、刚答完的一瞬间不报、等人结束之后
  真的不动了照旧报；`check-chat-questions` 新增「记号立/放往返、没会话不报错」—— **46 全过**
  （原 43 + 新增 3）；活窗口探针 `probe-question-box` 新增第 2 节，走真
  `ANSWER-USER-QUESTIONS`（回合线程）—— **13 全过**（原 8 + 新增 5）；`EIKONAL_RUN=0 ./run.sh`
  → `BUILD-OK` + `CHAT-BACKEND-LOADED: dsh (STANDARD)`。
  **要重启 eikonal 才生效。**
- **没验到的**：真模型问人、晾过 300 秒阈值那边看门狗不响 —— 要真跑一次 `ask_user_question`
  并等够阈值；本次只把「等人期间计时被推后」在审计里直接驱动到那一刻。

### 2026-10-12（`edit` 报 `old_string not found`：引用只差一格缩进，dsh 侧给字面编辑加缩进容错）

用户报面板又出错，这次是 `Error: old_string was not found in "…/code/chat/chat.lisp"`。翻会话记录
（`~/.eikonal.d/chats.lisp`）确认：模型要在 `:turn-open-p` 那段后追一个 `:waiting-p` 分支，`old_string`
引的正是同一段，但**每行前面多了一个空格**（21 vs 文件里的 20）。dsh 的字面编辑用精确 `search`，差一格
就整个不命中。

修在 dsh 侧（见 dsh `log.md` §4.15）：`fs/fs-local` 的 `apply-literal-edit` 改成两级匹配 —— 先精确，
精确一条没有时退到「忽略每行行首空白」的整行匹配，替换仍用**正文自己的那几行**（含真实缩进）。只差
缩进之外的文本、或忽略缩进后重复出现，照旧按原错误码拒绝。`fs/tool-fs` 的锚点检查仍是精确，所以「没读
过 / 读过但过期」且只差缩进的引用仍会先请模型 `read` 一次，重试后再走这条回退。

- **验证**：`dsh.fs.fs-local` **379 全过**（原 374 + 新增 5）；`dsh.fs.tool-fs` **429 全过**；
  `EIKONAL_RUN=0 ./run.sh` → `BUILD-OK` + `CHAT-BACKEND-LOADED: dsh (STANDARD)`。
  **要重启 eikonal 才生效。**

### 2026-10-12（看门狗不再被界面的 `:IDLE` 停掉：界面以为结束、后端还开着时照旧留栈）

接上一条末尾列的「顺带查清的第 2 件」：**看门狗仍会被 eikonal 侧的收尾停掉**。`CHAT-FINISH-TURN`
在界面这侧一收尾就 `CHAT-WATCHDOG-STOP`，而它此前是「置标志 + 无条件 `bt:join-thread`」——于是
「界面以为回合结束了、dsh 侧其实还有一个没收尾的回合」这种时刻，看门狗被立刻停掉，最该留的栈反而
留不下（本次那个重试 `edit` 卡了 9 分钟就是一条栈都没有）。这次把收工判据从「界面这侧收了」改成
「**界面这侧收了 _并且_ 后端那边也关了**」。

- **后端那个判据怎么来**：新增泛函 `CHAT-BACKEND-TURN-OPEN-P`（`code/chat/chat.lisp`，默认答 NIL），
  看门狗收工前问它。dsh 侧的实现（`code/chat/harness/dsh.lisp`）直接读会话事件流：扫描 `session-events`，
  看最后一个 `:turn/start` 是不是落在最后一个 `:turn/end` 之后。**是则「还开着」。**
- **看门狗结构**（`code/chat/watchdog.lisp`）加 `turn-open-p` 槽与 `CHAT-WATCHDOG-OPEN-P`；主循环收工
  条件改成「`stop-p` 且非 `open-p`」；孤儿态（界面收了、后端还开着）报过一次就自己退，**不留孤儿线程**。
  `CHAT-WATCHDOG-NAP` 也改成「先睡再查停止标志」——标志置起来后可能还要继续盯，一置就返回会让外层
  空转。`CHAT-WATCHDOG-STOP` 只在「非 open」时才 `join`，否则会把回合收尾卡住；它自己随后会退。
- **验证**：`dev/audits/check-chat-stall.lisp` 新增第 4 节 orphan 用例（界面立刻收尾、`turn-open-p`
  恒真），断言「看门狗没被停掉、照旧 dump 一次、随后自己退出、进程里不留看门狗线程」——
  **19 全过**（原 16 + 新增 3）；`check-chat-harness.lisp` **28 全过**；`EIKONAL_RUN=0 ./run.sh` →
  `BUILD-OK` + `CHAT-BACKEND-LOADED: dsh (STANDARD)`；`tools/check-style.py` **0 问题**。
  **要重启 eikonal 才生效。**

### 2026-10-12（「写前不读」再修：`edit` 的锚点放宽也覆盖「读过但过期」）

用户又报「写文件之前不读」。面板最后那条其实是 `FS_STALE_VERSION`（`file changed since it was read —
re-read the file, then retry`），不是 `FS_NOT_OBSERVED`。序列是模型先 `bash grep` 找行号、再直接
`edit`，而它读过的版本早过期了（这个文件整个面板 AI 自己一直在改）。system prompt 里本来就有
「Read a file with the read tool before editing it」，所以问题不在提示词，而在这条守卫没覆盖「读过但
过期」这一路。修在 dsh 侧（见 dsh `log.md` §4.14）：`edit` 的锚点放宽从只认 `FS_NOT_OBSERVED` 扩到
也认 `FS_STALE_VERSION`，判据仍是「`old_string` 确实在当前正文里才重读并重试一次」，否则照旧拒绝。

- **对面板的效果**：这类「读过、但文件已经变了」的编辑不再直接失败，模型不必手工重读再改。
- **验证**：`dsh.fs.tool-fs` **427 全过**（原 422 + 新增 5）；`dsh.fs.tool-str-replace-editor` **113
  全过**；`dsh.boot.standard-driver` **151 全过**；`EIKONAL_RUN=0 ./run.sh` → `BUILD-OK` +
  `CHAT-BACKEND-LOADED: dsh (STANDARD)`。**要重启 eikonal 才生效。**

**顺带查清两件事**：

1. **看门狗会假警报。** 18:49 那份 dump 里，跑回合的线程不是卡死，而是 `SLEEP 0.2` 轮询在
   `ANSWER-USER-QUESTIONS` —— **模型停下来在面板上等用户选选项**（`ask_user_question`），300 秒没进展
   就 dump 了。之前几次「静悄悄停住」里，可能有一部分就是这样在等人。**（已改，见本节上方那条。）**
2. **看门狗仍会被 eikonal 的 `:IDLE` 停掉**，所以「回合没结束却又没有栈」的情况留不下现场（本次那个
   重试 `edit` 卡了 9 分钟就没有栈）。**（已改，见本节上方那条。）**

### 2026-10-12（正式回答之间全折 + 思考实时滚动）

用户要两件事：**「所有正式回答之间的内容全部折叠」**与**「思考的时候，折叠框实时滚动显示思考
内容」**。

- **折叠口径换成「只摊开正式回答」**（`code/chat/fold.lisp`）：正式回答 = 助手那一步**没有工具
  调用**的 `:text`（新的 `CHAT-MESSAGE-FINAL-P`，默认就按角色+种类打上）。你的消息与模型提问
  照旧整段显示；其余 —— 思考、工具调用、工具结果、**中间叙述**（模型在工具调用之间写的话）、
  **报错**、**打断**、系统消息 —— 一律折，并**并进同一个**折叠框（`CHAT-TRANSCRIPT-ITEMS` 现在
  并所有相邻的要折项，报错不再把串截成两段）。框里含报错就画**红色**（`CHAT-FOLD-ITEM-INK`），
  摘要点得出「工具报错」「出错」。旧的 2000 字符上限与「报错不折」两条规则随之作废。
- **后端桥**（`code/chat/harness/dsh.lisp` + dsh 的 `turn-transcript`）：dsh 给 `:text` 行加
  `:final`（那一步有没有工具调用），`TRANSCRIPT-ROW-MESSAGE` 翻成 `FINAL-P`；会话落盘带上它，
  旧文件缺这个键就按角色+种类回退（助手 text 仍当正式回答）。
- **实时思考**：轮询那条路只读「已经落盘的派生消息」，而助手那一步要整步跑完才落盘 —— 模型
  思考的几十秒里面板本来是空的。dsh 的 agent-loop 每来一片就 emit `agent/assistant-stream`，
  桥现在挂在 **agent 自己的 scope** 上（`WATCH-LIVE-REASONING`），把 `:reasoning-delta` 折进
  会话新的实时槽（`CHAT-SESSION-NOTE-LIVE-REASONING`）；那一步一落盘就清空、换成正式那条
  「思考」消息（`EMIT-TURN-ROWS`）。面板画一个「▾ 思考（实时）」框：**尾部最多 6 行**、跟着新
  内容往上滚；槽变了只 `REDISPLAY` 框那**一条**记录（那口钟 0.5 → 0.25 秒看一次槽），不整段
  重放。
- **一个坑**：`UPDATING-OUTPUT` 的显示体是闭包，`REDISPLAY` 重跑它时**捕获的字符串**是建记录
  那一刻的旧值（实测局部刷新后抠出来的文本一直不动）；改成在显示体里现读会话的槽（可变对象），
  与选择框那套捕获可变 `CHOICE` 同一个道理。
- **验证**：`check-chat-fold` **44/44**（重写：正式回答/用户/提问不折、其余全折、中间叙述与报错
  也折、一串合并、实时槽读改写）；新增 `check-chat-live-reasoning` **13/13**（合成流式帧、dsh 的
  `:final`、真 agent scope 上挂/摘监听并真送一条事件进去）；新增活窗口探针
  `probe-live-reasoning` **10/10**（真窗口：12 行只留最新 6 行、再灌 10 行仍 **0 次整段重放**、
  清空后框收掉）；`probe-chat-panel` **116/116**；`check-chat-stream` **14/14**（行投影跟着带
  `FINAL-P` 并清实时槽）；`check-chat-store` **39/39**（新增 `FINAL-P` round-trip）；`check-chat`
  **71/71**、`check-chat-questions` **43/43**、`check-chat-harness` **31/31**、`check-chat-history`
  **43/43**、`check-chat-interrupt` **18/18**、`check-chat-stall` **16/16**、`check-chat-status`
  **16/16**、`check-chat-markdown` **25/25**、`check-chat-reasoning` **17/17**（新增「折叠框含报错画红」两条）；
  `EIKONAL_RUN=0 ./run.sh` → `BUILD-OK`。
- **没验到的**：真键盘上手感、以及真模型长思考时 0.25 秒一拍的观感（要用户确认）；实时框那
  6 行是按字符贪心折出来的，超长英文单词会被硬折（中文没有这个问题）。

### 2026-10-12（选择框 ↑/↓ 不再整段重放对话面板：只重画框那一条输出记录）

用户报「出现选项上下移动的时候略微卡顿」。量下来根因很直接：`READ-QUESTION-CHOICE` 每读一个键
（↑/↓/空格/数字）都调 `REFRESH-CHAT-TRANSCRIPT` —— 那是**整段重放**（清屏 + 按会话从头画一遍），
会话越长越慢。2 万字时每按一下要重放一遍（实测 65MS），整趟 112～158MS。

- **改法**（`code/gui/mcclim-esa/questions.lisp`）：选择框整体包进 `UPDATING-OUTPUT`（固定
  UNIQUE-ID），显示函数把返回的那条记录记进新的 `*CHAT-QUESTION-CHOICE-RECORDS*`；新
  `REFRESH-QUESTION-CHOICE` 只 `REDISPLAY` 这一条（与整段重放共用同一把面板锁；没有记录、窗格
  没挂上时回落到整段重画）。挪高亮 / 打勾 / 数字键改走它；开场那一遍与迷你缓冲那两处仍是整段
  刷新。
- **验证**：新探针 `dev/repl/probe-question-choice-redraw.lisp`（真窗口、灌 100 条 / 约 20 万字、
  真送方向键）**17 项全过**：每次 ↓ **0 次整段重放**、只局部重画 1 次；把框那条输出记录的文本
  抠出来逐次核对（高亮行真的挪、说明行跟着高亮出现 / 消失）；↑ 前后镜像快照有像素变化（局部
  重画真落到屏幕上）。同一会话里整段重放一次（含重画）约 **190～210MS**，框局部重画**平均 58MS**
  —— 剩下的是这个软件端口重画 / 呈现那一截的底噪，**不随会话变长**（2 万字与 20 万字都是这个数）。
  旧探针 `probe-question-box` 8 项仍全过（框摆得出、↑/↓ 挪得动、回车交得回、框收得掉）。
  `EIKONAL_RUN=0 ./run.sh` → `BUILD-OK`；`tools/check-style.py` 147 文件 0 问题；
  `check-chat-questions` / `check-chat-fold` / `check-chat` / `check-chat-reasoning` /
  `check-chat-harness` 失败数都是 0。
- **没验到的**：那 58MS 里没再细分「记录更新」与「呈现」各占多少（记录更新那一截 <15MS：探针
  轮询到记录文本变新比 `REDISPLAY` 返回早得多）；真键盘上按方向键的手感要请用户确认。

### 2026-10-12（回合没在 dsh 侧收尾时不再静悄悄停住：桥接层落一条 :error 并点出挂着的工具）

用户报「再次出现写前没有读的错误，然后就停止了」。查现场：面板那条其实是它的姊妹守卫
`FS_STALE_VERSION` —— 模型改 `documentation/local-progress.md`（284KB，而且面板 AI 自己也在改它）
被拒（"file changed since it was read — re-read the file, then retry"）。随后模型**重试**同一个
`edit`（dsh 会话 `d247012d` 的 seq 980），那条**再没有 `tool/result`**，回合也**没有 `turn/end`**。

**根因（桥接层）**：`TURN-OUTCOME` 在「这一回合没有 turn/end」时返回 NIL，而 `CHAT-BACKEND-SEND`
只把 `(null outcome)` 与「有打断记号」合起来当作打断；否则落进「有产出就是正常回合」那条。于是
**一个没在 dsh 侧收尾的回合被当成正常回合**，面板停住却什么都不说，也不留栈（看门狗只随回合
生命周期起停，回合既然「正常」收尾，它早就停了）。

**改法**（`code/chat/harness/dsh.lisp`）：新增分支 `(null outcome)`（打断那条已在前一个分支处理），落
一条 `:error` 说明「dsh 侧没有正常收尾」，并用新函数 `UNCLOSED-TURN-STALLED-TOOL` 按 dsh 调度器的
head-of-line 规则（结果从模型顺序前端连续落盘，故第「已答数 + 1」个调用就是第一个没答的）点出
**还挂着哪个工具**。

- **验证**：桥接审计 `check-chat-harness` **30 → 31**（新增「正常收尾的回合不报挂着没答的工具调用」
  这条防误报）；`EIKONAL_RUN=0 ./run.sh` → `BUILD-OK`；`tools/check-style.py` 146 文件 0 问题。
- **没验到的**：没有真造出一个「有产出但没有 turn/end」的回合去验正路径（那要在 dsh 侧注入故障）；
  也没拿到那次挂死那把锁的栈（看门狗没武装，`gdb -p` 又被 `ptrace_scope` 挡）。下次再现时，面板会
  直接写出是哪个工具挂在那一步。

### 2026-10-12（试过又回退：给「独占工具」也加派发超时走不通，§4.11 只管并行组）

承接 §8 2026-10-10 那两条（并行派发有界等待、HTTP 传输层超时）：这两处只管**并行**工具组与**模型
请求**。`edit`/`write`/`bash` 是独占、内联在回合线程上跑的，不经过 channel，所以它们卡住仍然能挂死
回合。尝试把有界等待也套到内联调用上，**两条路都被实测证伪，改动全部回退**（dsh 侧不改，见 dsh
`log.md` §4.13）：

- 把内联 body 挪到新线程跑：新线程丢掉调用线程的动态绑定，dsh 套件里那条协作取消用例直接挂
  （body 里的 `is` 在新线程上抛错）；该用例的注释本就写着内联必须跑在调用线程上。
- 留在调用线程、用 SBCL 的 `with-deadline` 兜：实测打不断阻塞在系统调用里的线程（1 秒 deadline 包一个
  无数据管道上的阻塞读，进程一直挂到外部 `timeout` 杀）。
- 另查清 `sb-thread:interrupt-thread` 能打断阻塞的系统调用，但「注入超时错误」会被工具注册表
  吞成普通工具错误，归类不可靠。

- **净效果**：对面板**没有变化** —— §4.11 的并行超时与 §4.12 的 300 秒请求上限照旧保留；独占工具卡在
  不可打断的系统调用上仍没有通用兜底，要治只能在阻塞源上设超时。dsh 套件回退后 **2429 全过**。
- **没做的**：没有真窗口复现独占工具的挂死并取栈（当时那次 `edit` 挂死没有留下栈）。

### 2026-10-12（模型问人：选项改成面板上的选择框，↑/↓ 选、回车确认）

用户要「让用户选择的时候，改成在面板上弹出一个框，可以用键盘上下选择」。原来那一问的选项
只能写编号：问题卡片画在面板上，答案却回到迷你缓冲里按 `1` / `1 3` 读。现在面板上问题卡片
下面接一个**选择框**，`↑` / `↓` 挪高亮、回车交答案、`Esc` 取消这一问；可多选的那一问空格
打勾 / 取消，框里最后一行「自己写…」回车后回到迷你缓冲自由写一段（老写法 `1`、`1 3` 照样认）。

- **状态是纯逻辑**（`code/gui/mcclim-esa/questions.lisp`）：新 `QUESTION-CHOICE` 结构
  （问的是哪一问、标签、高亮下标、多选打了哪些勾），加 `QUESTION-CHOICE-MOVE`（到底绕回
  另一头）、`-TOGGLE`、`-SELECTED-LABELS`、`-ROWS`（把状态翻成一行行 `(文本 种类 高亮吗)`）。
  高亮能落到「选项数 + 1」行 —— 最后一行「自己写…」；这些函数全部无窗可验。
- **画框**：`CHAT-DRAW-QUESTION-CHOICE` 由面板显示函数 `DISPLAY-CHAT-TRANSCRIPT` 接在整段
  对话后面画（`SURROUNDING-OUTPUT-WITH-BORDER` 的圆角框；高亮那一行蓝字加粗，多选打勾的行
  带 `[×]` / `[ ]`）。它**不是一条消息**、不进会话，所以按 frame 上挂着的那一问画 —— 任何
  一次重画都画得出它（窗口缩放之类不会把框弄丢），问完把 `CHOICE` 清掉框自然收起。因为
  `CHAT.LISP` 排在 `QUESTIONS.LISP` 前面编（`eikonal.clim.asd` 的 `:serial t`），那边加了
  一句 `DECLAIM FTYPE` 前置声明。
- **读键**：`READ-QUESTION-CHOICE` 还是那条「命令循环里直接 `READ-GESTURE`」的路（与
  `READ-MINIBUFFER-LINE` 同一套：键是整个 frame 共享的那串事件，只有命令循环能读）。每读
  一个键改一下 `CHOICE` 再 `REFRESH-CHAT-TRANSCRIPT`，高亮跟着走；顺带认数字键 `1..n`
  （老习惯的顺延：挪高亮，再按一次回车）。迷你缓冲那一行只写一句用法提示，问完擦掉。
- **没选项的问照旧**：新 `QUESTION-CHOICE-NEEDED-P` 只看有没有选项 —— 没有就还是
  `READ-MINIBUFFER-LINE` 读一行（自由文本），面板上不出框。
- **验证**：`check-chat-questions` **28 → 43**（框的行文与高亮、↑/↓ 绕圈、多选空格打勾 /
  取消、单选交高亮那一项、高亮在「自己写…」上时什么都不选、没有选项不摆框）；新审计的
  纯逻辑一段把上面每一条都逐字对过。`EIKONAL_RUN=0 ./run.sh` → `BUILD-OK` +
  `CORE-IS-LANGUAGE-NEUTRAL`；`tools/check-style.py` 145 文件 0 问题。
- **没验到的**：真窗口里的那一趟（`dev/repl/check-live-chat-harness-question.lisp` 的真按键那
  一段已改成先 `↓` 再 `↑` 再回车），要凭据与网络，本机没跑；方向键在真键盘上的手势形状
  （`KEYBOARD-EVENT-KEY-NAME` = `:UP` / `:DOWN`）照 `READ-MINIBUFFER-LINE` 那条已经跑通的
  路走，但**没有真人按过**。

### 2026-10-12（过程内容并成一个折叠块：两个回答之间只占一个框）

面板原来一条过程内容一个略缩框（思考、工具调用、工具结果各一行摘要）。两个正式回答之间夹
十几条时，十几行摘要照样把面板占满，「回答与回答之间」那一段还是看不清。现在把**相邻**的
过程内容并成**一个**框、报个总账（「过程：思考 3 · 工具结果 2 · 共 5 条 / 88 行 / 12345 字」），
点开才一条条看。

- **语言中立那一层**（`code/chat/fold.lisp`）：新 `CHAT-MESSAGE-PROCESS-P`（思考 / 工具调用 /
  工具结果；**工具报错不算** —— 它要一眼看见，也把过程串截成两段）、`CHAT-TRANSCRIPT-ITEMS`
  （把消息表切成**项**：一条消息，或一串相邻过程内容）、`CHAT-PROCESS-GROUP-SUMMARY`（按种类
  数条数，行数与字数按各条去两端空白后相加），并把行数/字数抽成 `CHAT-TEXT-FOLD-SIZE` 供合并
  复用。单独一条过程内容不包成列表，于是「一个回合只有一条思考」与原来一个框逐字节一样。
- **界面那一层**（`code/gui/mcclim-esa/chat.lisp`）：面板整段重画改成按**项**画
  （`CHAT-DRAW-ITEM`），一串展开时一条条带前缀列出来；展开状态记在**项键**上（一串取它的
  第一条消息 —— 串是往后长的，第一条稳定，新来的过程内容不会把状态抖掉），点框用
  `TOGGLE-CHAT-FOLD-ITEM`；`C-x t` 的 `FOLDABLE-MESSAGES` 也按项去重（一串只算一个键）。
- **这一批的代码是上一轮留下的、没走过真窗口，于是查出并修掉三个真缺陷**：
  ① `CHAT-TRANSCRIPT-ITEMS` 的收尾 `(FLUSH)` 写在 `LABELS` **作用域之外**，`EIKONAL.CHAT::FLUSH`
  未定义 —— 这个函数**每次调用都炸**（`C-x t` 与按项重画都会碰到）；
  ② 面板整段重画的循环**没有换成按项**（还是逐条 `CHAT-DRAW-MESSAGE`），合并等于没接上；
  ③ 点框那条路还用 `TOGGLE-CHAT-MESSAGE`（对一串过程内容会拿列表去问展开状态访问器），
  改用 `TOGGLE-CHAT-FOLD-ITEM`。
- **验证**：`check-chat-fold` **23 → 37**（过程内容判定；切项：相邻合并 / 单独一条不包列表 /
  工具报错截断 / 无过程 / 全过程 / 空；合并摘要的种类计数与逐项 trim 的总账；只有一条照旧）；
  `dev/repl/probe-chat-panel.lisp` 真窗口 **111 → 116**（新增 §6c：相邻两条思考合成一个框、
  点一下整框展开、再点收回；§6 的两条思考改由一条正文隔开，好继续验「两个框不重叠」那一套；
  真鼠标那两节与 §9 末尾「思考框区间照旧」改成**按项**找键）；`EIKONAL_RUN=0 ./run.sh` →
  `BUILD-OK` + `CORE-IS-LANGUAGE-NEUTRAL` + `CHAT-BACKEND-LOADED: dsh (STANDARD)`；
  `tools/check-style.py` 146 文件 0 问题。
- **没验到的**：真窗口里没造出「一串里同时有思考 + 工具调用 + 工具结果」的**混合**串逐条展开
  核对（探针造的是两条思考；混合串的种类计数与行数字数在无窗审计里逐字对过）；没有真人用
  鼠标点过合并框（探针那两节走的是 port 的真事件分发，仍不是真鼠标）。

### 2026-10-10（字号 34 → 26：以旁边那份 Emacs 为准）

用户开着 Emacs，让字号参考它。用 `emacsclient -e` 直接问了那份 Emacs（Doom，
JetBrains Mono）：`(font-info (frame-parameter nil 'font))` 给出的像素字号是 26，
字格 16×35（ascent 27 / descent 8）。

eikonal 这边 `*font-size*` 就是设备像素（SDL2 端口的字体 DPI 钉在 `*METRICS-DPI*` = 72，
所以 `units->pixels = size / em`），于是 34 → 26。26 px 下 DejaVu Sans Mono（`:fix
:roman` 那份）的 cap / x 高 18.95 / 14.22 px，JetBrains Mono 18.98 / 14.30 px —— 字形
一样大；只有行高 DejaVu 天生紧（30 px），JetBrains Mono 是 35 px。`*status-pane-height*`
等从 `*font-size*` 推出来的值自动跟着走。

验证：`tools/check-style.py` 145 文件 0 问题；`EIKONAL_RUN=0 ./run.sh` BUILD-OK +
CORE-IS-LANGUAGE-NEUTRAL + CHAT-BACKEND-LOADED: dsh (STANDARD)。

### 2026-10-10（C-c C-c 打断正在跑的回合：回合不再只能等它自己跑完）

用户要一条 C-c C-c 打断模型运行的键。做出来是命令 `com-chat-interrupt`（显示名 "Interrupt
the running turn"，M-x 里敲 `chat-interrupt` 也认），按键 `C-c C-c`。它把请求交给后端新增的
`CHAT-BACKEND-INTERRUPT`，dsh 后端落到 `AGENT-CANCEL`（cause 用 `:user`）：清掉排队的输入、
中止当前活动的信号，跑回合那个线程在下一个检查点收尾（回合以 `:aborted` 结束）。

- **语言中立那一层**（`code/chat/chat.lisp`）：新泛函 `CHAT-BACKEND-INTERRUPT`（默认返回
  NIL —— 不会打断的后端什么都不做）；`CHAT-INTERRUPT-TURN` 只在会话正跑着时打扰后端，
  后端接了才把新槽 `%INTERRUPT-REQUESTED-P` 立起来（`CHAT-BEGIN-TURN` 在下一回合开始时清掉）。
  这个记号只表示「请求送出去了」，**不是「真打断了」** —— 那件事以回合记录为准。
- **dsh 后端**（`code/chat/harness/dsh.lisp`）：`AGENT-CANCEL` 本来就是**跨线程**的公开接口
  （上游是 `machine.cancel(...)` 从别处调），所以从命令线程调正合它的用法；回合收尾时
  `TURN-OUTCOME` 读 dsh 记录里最后一次 `turn/end` 的 `:kind`，是 `:aborted` 就落一条
  `:kind :interrupt` 的说明「这一回合被打断了。」。`INTERRUPTS` 表只在「请求送出去了、记录里
  又还没有 turn/end」时兜底（打断落在 turn/start 之前），收尾时清掉。没有它的话，一个什么都没
  产出的打断回合会落成那条「这一回合没有产出任何内容（多半是请求失败）」的通用错误 —— 不对。
- **界面**（`code/gui/mcclim-esa/chat.lisp`）：新命令 `com-chat-interrupt` + `C-c C-c`（绑在
  `global-table` 上，编辑区 `fundamental-table` 与输入框 `chat-input-table` 都继承得到）；
  `:interrupt` 那种消息画成灰的「打断：」；跑着时若记号已立，底下那行状态写「打断中…… N 秒」
  （没记号照旧「思考中……」）。
- **验证**：新增 `dev/audits/check-chat-interrupt.lisp` **18/18**（默认协议 NIL、空闲不打扰
  后端、跑着且后端接了才立记号、下一个回合清掉、后端不接就不立、状态行两种写法、C-c C-c 在
  三张命令表里都解析到 `com-chat-interrupt`、M-x 的命令名与必填参数）；`check-chat-harness`
  **24 → 30**（复刻 dsh 自己的 `acting-call` 夹具：模型这一趟自己按 C-c C-c、那条回复不会被
  消费，回合以 `:aborted` 收尾、面板落打断说明、`INTERRUPTS` 表收尾后清空）；`check-chat`
  **71/71**、`check-chat-status` **16/16**、`check-chat-fold` **23/23**、`check-chat-store`
  **37/37**、`check-chat-stream` **10/10**、`check-chat-questions` **28/28**、
  `check-keybindings`、`check-extended-command` 全过；`dev/repl/probe-chat-panel.lisp` 真窗口
  **108 → 111**（新增一节：活窗口的适用命令表里按显示名与符号名找得到那条打断命令、没有回合
  时执行它不报错也不改状态）；`EIKONAL_RUN=0 ./run.sh` → `BUILD-OK` +
  `CHAT-BACKEND-LOADED: dsh (STANDARD)`；风格检查 145 文件 0 问题。
- **没验到的**：真按 C-c C-c（合成按键与真键盘都没跑这一条）—— 活窗口那一节只查了命令表与
  命令执行，`C-c C-c` 这个**手势**解析在无窗审计里逐张命令表验过，真按键路径由命令循环一直
  跑着。另有一处**实现上的限度**：dsh 的 aborts 要到**下一个检查点**才被看到，模型请求正卡在
  socket 上时按 C-c C-c，回合要等那个请求返回（或撞上 `util/http` 的 300 秒上限）才收尾 ——
  这跟 dsh 自己的取消语义一致，不是这次引入的。

### 2026-10-10（开新对话：M-x 的 "Start a new chat" / `C-x n`，同一个目录换一条新会话）

用户要一条 M-x 命令开新对话。做出来是命令 `com-new-chat`（显示名 "Start a new chat"，M-x 里
敲 `new-chat` 也认），按键 `C-x n`：给当前标签页的锚点目录**再登记一条当前会话**，面板清空、
模型侧的上下文从头开始。旧会话**不删**（照常落盘，不丢历史），只是当前不再显示它。

- **登记表改成「一个锚点一组」**（`code/chat/chat.lisp`）：原来 `REGISTER-CHAT-SESSION` 按锚点
  去重，开新对话会把旧会话顶掉。现在只去重**同一个对象**；同一个锚点上的另一条一个字不动。
  `FIND-CHAT-SESSION` 仍按锚点找，给的是**最近登记的那条**（当前会话）；旧的仍能在
  `ALL-CHAT-SESSIONS` 里看到。`NEW-CHAT-SESSION` 就是「登记一条新的、返回它」。
- **旧后端的释放**：`NEW-CHAT-SESSION` 会 `CHAT-BACKEND-CLOSE` 旧会话；dsh 补了那个方法，
  把该会话的 agent 从 `AGENTS` 表里摘掉（工作目录那棵树是共享的，不拆）。这条会话若之后再
  被发送（别的窗口还显示着它），`RUN-TURN` 见没有 agent 会按需重新 `OPEN`。
- **上一回合还在跑时不换**：返回 NIL，界面提示「等它答完再开新对话」—— 换掉会让那个回合的
  收尾落到一条已经不在显示位置的会话上，用户也看不到它的答案。
- **落盘读回**（`code/chat/store.lisp`）：不再把「同一个锚点重复」当异常丢弃 —— 全部登记；
  文件按「最早的在前」写、后登记的顶到最前，所以读回来当前会话仍是最新的那条。
- **界面**（`code/gui/mcclim-esa/chat.lisp`）：新命令 `com-new-chat` + `C-x n`；命令在
  `global-table` 上，M-x 因此按显示名与符号名都找得到（扩展命令审计补了断言）。
- **验证**：`check-chat` **71/71**（新增 8 项）、`check-chat-store` **37/37**（新增 3 项：
  两条都写进文件、读回当前是新的、旧的那条也在）、`check-chat-harness` **24/24**（新增 2 项：
  `CLOSE` 丢掉 agent、不拆共享的树）、`check-extended-command` **23/23**（新增 3 项：命令名里
  有 "Start a new chat"、按符号名 `new-chat` 找得到、没有必填参数）；
  `dev/repl/probe-chat-panel.lisp` 真窗口 **108/108**（新增一节：在活窗口的
  `find-applicable-command-table` 上按显示名与符号名各找一次 —— 那正是 M-x 的查表 ——
  再直接执行命令，旧会话 27 条 → 新会话 0 条、当前会话换成新的、旧的还在）；
  `EIKONAL_RUN=0 ./run.sh` → `BUILD-OK` +
  `CHAT-BACKEND-LOADED: dsh (STANDARD)`；`python3 tools/check-style.py` 144 文件 0 问题。
- **没验到的**：真窗口里**按 M-x 敲名字**走完整读取流那一趟（探针在活窗口上验的是 M-x 的
  查表与直接执行；`read-minibuffer-line` 的读取流本身由 `C-x b` 一直跑着），以及 `C-x n`
  的真键盘那一趟。

### 2026-10-10（助手回答按**本机** Markdown 渲染成富文本：不请云端模型再转一遍）

用户要求：面板里模型的回答要按 eikonal 的富文本显示，**转换在本机做**，不再请云端模型把
Markdown 转一遍。解析放在语言中立那一层，于是无窗审计就能把规则钉住。

- **新文件 `code/chat/markdown.lisp`**（`EIKONAL.CHAT`，不认识 CLIM）：`CHAT-MARKDOWN-BLOCKS`
  把一段回答解析成「块」与「行内 run」。行内认 `**加粗**`／`__加粗__`、`*斜体*`／`_斜体_`、
  `` `行内代码` ``、`~~删除线~~`、`[文字](URL)`，且能嵌套（`**a `b` c**` 里那个代码 run
  同时带 `:BOLD` 与 `:CODE`）；不误伤 snake_case、`a * b`、转义 `\*`，配不上的定界符原样留。
  块认 1–6 级标题、无序／有序列表、引用、分隔线、空行、围栏代码（info 串当语言、闭合行不进
  结果、里面不再解析行内标记）。故意只做「模型回答里常用的那点」，不是完整 CommonMark、不做 HTML。
- **界面**（`code/gui/mcclim-esa/chat.lisp`）：`CHAT-MARKDOWN-MESSAGE-P` 只认**助手的正常
  回答**（用户那侧、思考、工具过程、错误照旧纯文本），`CHAT-DRAW-MARKDOWN` 按 run 的属性
  分段画（加粗／斜体／代码／删除线／链接、标题字号、列表 marker、分隔线、引用）。
- **接线**：`code/chat/eikonal.chat.asd` 加 `markdown`，`code/chat/packages.lisp` 导出
  `CHAT-MARKDOWN-BLOCKS`。
- **验证**：新增 `dev/audits/check-chat-markdown.lisp` **25/25 全过**（行内与嵌套、不误伤、
  各类块、空回答）；`dev/repl/probe-chat-panel.lisp` 真窗口 **103/103**（面板整体无回归）；
  `EIKONAL_RUN=0 ./run.sh` → `BUILD-OK` + `CHAT-BACKEND-LOADED: dsh (STANDARD)`。
  审计里有一条断言原来去看 `:TEXT` 块的顶层 `:TEXT`（那类块把文字放在 `:RUNS` 里），已改成
  看 run 文本。
- **没验到的**：真窗口里画出来是什么样（加粗／代码／标题／列表的观感）。

### 2026-10-10（每条消息自己的耗时：折叠框上的「（2.3 秒）」取代「点一下展开 / 收起」）

用户嫌折叠框上那句「（点一下展开 / 收起）」没用（可点本来就由行首箭头表示），要去掉，
省下的位置写**这件事自己的耗时**（工具从调用到结果、思考那一步的生成时间）。

- **消息模型**（`code/chat/chat.lisp`）：`CHAT-MESSAGE` 多一个 `DURATION` 槽（秒，可为
  NIL），`MAKE-CHAT-MESSAGE` 收 `:DURATION`；没有耗时的消息（假后端、旧会话、与时间无关的
  正文）就是 NIL。
- **落盘**（`code/chat/store.lisp`）：`:DURATION` **只在有**的时候才写（旧格式读回 NIL），
  重启之后折叠框还写得出那个数。
- **dsh 后端**（`code/chat/harness/dsh.lisp`）：工具调用与工具结果那条要等结果回来才算得出耗时，
  由回合收尾的 `TURN-ROW-DURATIONS` 补写；正文那条不给。
- **界面**（`code/gui/mcclim-esa/chat.lisp`）：摘要后面画「（2.3 秒）」，算不出就只留箭头，
  不硬编一个数。
- **验证**：`dev/audits/check-chat-fold.lisp` **23/23**（新增 4 项：默认 NIL、能造能补、
  耗时**不进摘要字符串**）；`dev/audits/check-chat-store.lisp` **34/34**（新增 round-trip 1 项）；
  `dev/audits/check-chat-harness.lisp` **22/22**（新增 5 项：工具调用与工具结果写同一个非负秒数、
  正文那条没有）；`dev/repl/probe-chat-panel.lisp` 真窗口 **103/103**（面板整体无回归）；
  `EIKONAL_RUN=0 ./run.sh` → `BUILD-OK` + `CHAT-BACKEND-LOADED: dsh (STANDARD)`。
- **没验到的**：真窗口里肉眼看那个「（N.N 秒）」（合成按键与真窗口探针都没跑这一条）。

### 2026-10-10（模型请求的 SSL 写卡死也有超时了：dsh 传输层加 300 秒请求上限）

上一节查现场时，加固后的看门狗**第一次成功 dump 出全部 15 条线程的栈**，栈证实这次的挂死不是并行
派发，而是**模型请求的 SSL 写**：跑回合的线程卡在 `poll(:OUTPUT)` 写 POST 请求体去 DeepSeek 的
socket，全程没有超时。修在 dsh 的 `util/http`（见 dsh `log.md` §4.12）：`HTTP-REQUEST` 给整条请求
加 `*REQUEST-DEADLINE-SECONDS*`（默认 300，与 `streamIdleTimeoutMs` 同值），超时抛
`HTTP-REQUEST-TIMEOUT-ERROR`。

- **对面板的效果**：这种「请求卡在写上」以前也是无限挂；现在最坏 300 秒后回合带着错误结束、面板出得来。
- **位置**：改动全在 dsh `util/http`（`src/{http,errors,package}.lisp` 与 `tests/transport.lisp`）；
  eikonal 侧一个字没动。
- **验证**：`dsh.util.http` **37 全过**（原 35 + 新增 2）；`dsh.llm.llm-deepseek` **496 全过**；
  `EIKONAL_RUN=0 ./run.sh` → `BUILD-OK` + `CHAT-BACKEND-LOADED: dsh (STANDARD)`。
- **注意**：① 这是**整条请求**的上限（一次 API 调用 = 一个 model step），不是 idle 上限；真正做 idle
  超时得改用逐块读，代价更大。② 改动要**重启 eikonal 重编译 dsh** 才生效。

### 2026-10-10（回合不再被卡住的工具挂死：dsh 并行派发加 180 秒有界等待，超时 dump 全部线程栈）

承接前面几节查到的现场：卡住的回合是 **dsh 的并行工具派发在 `receive-result` 上无限等一个卡住的
工具 body** —— `turn/end` 永不写、面板一个字不出。修在 **dsh 侧**（见 dsh `log.md` §4.11）：
`%run-group` 改用有界接收（`lparallel:try-receive-result`，默认 180 秒），超时即抛新条件
`DISPATCH-TIMEOUT-ERROR`、回合带结构化错误结束，并在超时那一刻把所有线程的栈 dump 到终端。

- **对面板的效果**：以前是**无声挂死**（面板停在「思考中」、不出字）；现在最坏情况是 180 秒后回合
  结束、面板出现一条结构化错误，终端同时打出全部线程的栈 —— 正是这次一直拿不到的那份现场。
- **位置**：改动全在 dsh `core/agent-loop`（`src/{dispatch-pool,tool-calls,errors,package}.lisp`
  与 `tests/tool-calls.lisp`）；eikonal 侧一个字没动。
- **验证**：`dsh.core.agent-loop` **2429 全过**（原 2425 + 新增 4）；`dsh.boot.standard-driver`
  **151 全过**；`EIKONAL_RUN=0 ./run.sh` → `BUILD-OK` + `CHAT-BACKEND-LOADED: dsh (STANDARD)`。
- **没验到的**：真窗口里再撞一次卡住，看终端是否真的打出线程栈 —— 那一步才能指认 body 卡在哪把锁
  （本次审计已排除 lparallel 用法与弱哈希表并发，真正的锁仍要栈才能定）。
- **两点注意**：① 180 秒是保守值，一次 >180 秒不出任何结果的长工具（如一次很长的构建）会被当成
  卡住而中止，要调就改 dsh 的 `*DISPATCH-TIMEOUT-SECONDS*`；② 改动要**重启 eikonal 重编译 dsh**
  才生效。

### 2026-10-10（按 Alt+X 显示 undefined：M-x 改走 READ-MINIBUFFER-LINE，不再碰 ACCEPT）

用户报「按 alt+x（M-x）显示 undefined」。**根因**：M-x 一直绑在 ESA 的
`COM-EXTENDED-COMMAND`（`esclados/standard-key-bindings`），它用 `eikonal.clim:accept` 读命令名
与参数；而本树把输入行换成了真窗格之后，迷你缓冲**不是 interactor pane**，`accept` 在那条路上
内部会报「The function COMMON-LISP:STREAM is undefined」——用户看到的那个 `undefined` 就是它。
同一原因早先已经让 `C-x b` 与「模型提问」改走 `READ-MINIBUFFER-LINE`（本树读自由文本的唯一
一条路），只有 M-x 这条 ESA 留下的老绑定没换。

- **改法**（新文件 `code/gui/mcclim-esa/extended-command.lisp`，接在 `files.lisp` 之后）：
  `com-execute-extended-command` 在迷你缓冲上读命令名（TAB 补全的候选**直接从命令表来** ——
  `MAP-OVER-COMMAND-TABLE-NAMES` 的显示名，去重排序；菜单里看得见的名字就是 M-x 认的名字），
  先按显示名、再按符号名（`save-buffer` 这种）找命令，必填参数逐个读（`mode` 走 `FIND-MODE`、
  `(member …)`/`(or …)`/`completion`/`string`/`integer` 各按各的读法，其余退化成只读一个完整
  对象的 `READ-FROM-STRING`，`*READ-EVAL*` 为 NIL）。最后 `EXECUTE-FRAME-COMMAND`。
  命令绑在**本树的** `global-table`（子表自己的按键先查，盖掉继承来的 ESA 那条；
  `SET-KEY` 对 `:meta` 手势顺带补上 `ESC x`）。
- **验证**：新增 `dev/audits/check-extended-command.lisp` **20/20 全过**（M-x 在 `global-table`、
  编辑区的 `fundamental-table`、输入框的 `chat-input-table` 三处都按命令循环真正的走法
  `FIND-GESTURES-WITH-INHERITANCE` 解析到本树的命令而不是 ESA 那条、命令名有序去重且含
  `Set mode`/`Save buffer`、按显示名与符号名都找得到、`com-set-mode` 一个必填参数而
  `com-save-buffer` 没有、`mode`/`member`/`or`/`integer`/`string` 与默认值的解析、`mode`
  与 `member` 的补全）；`check-keybindings` 0 失败；`EIKONAL_RUN=0
  ./run.sh` → `BUILD-OK` + `CHAT-BACKEND-LOADED: dsh (STANDARD)`；风格检查 144 文件 0 问题
  （顺带把看门狗那条 132 字的格式串拆了一行）。
- **没验到的**：真窗口里按 M-x 走完整一趟（合成按键/真键盘都没有）—— headless 审计钉的是命令表
  与参数解析，`READ-MINIBUFFER-LINE` 那条读取路本身由 `C-x b` 在真窗口里一直跑着。

### 2026-10-10（加固回合停滞看门狗：卡住时 dump **全部**线程的栈、文件无条件落盘、终端也打一行）

用户报「eikonal 很多时候没有最后回答，现在似乎又停止了」。查用户自己起的实例 pid 174302：
dsh 会话日志里 `turn/start` 有、`turn/end` 没有，`step/start` 82 次、`step/end` 81 次 —— 回合
停在 **step 82**：模型吐了两条 `read` 工具调用，之后**再没有 `tool/result`**；进程 14 条线程
全在睡、主线程卡 `futex_do_wait`、CPU≈0 —— 是**死锁/等锁**，不是崩溃、也不是面板不重画。

问题在于看门狗本该把栈留下来，可**全盘找不到 `turn-stall-*.log`**；而且它原来只 dump 跑回合
那**一个**线程的栈 —— 死锁要同时看「谁拿着锁、谁在等锁」，只看一个够不着根因。所以先加固
它，下次卡住才拿得到现场。

- **改法**（`code/chat/watchdog.lisp`）：`CHAT-WATCHDOG-DUMP-STACK` 改成先把跑回合那个线程打
  一遍（完整等 `+CHAT-WATCHDOG-DUMP-WAIT-SECONDS+`=5 秒），再把**其余活着的线程**逐个
  `sb-thread:interrupt-thread` 打一遍（每个 `+CHAT-WATCHDOG-OTHER-THREAD-WAIT-SECONDS+`=1
  秒），每段带线程名；文件**无条件**写出来（一份栈没拿到也留头部与线程清单），返回答上来的
  线程条数。`CHAT-WATCHDOG-REPORT` 另外往 `*error-output*` 打一行（万一面板那条路也走不动，
  终端仍能看到卡了、栈在哪儿）；`CHAT-WATCHDOG-STALL-TEXT` 改成照实写「N 条线程答上了栈」。
- **验证**：`dev/audits/check-chat-stall.lisp` **16/16 全过**（含「dump 里有 SLEEP 帧」、
  「同一段停滞只 dump 一次」、「守护线程都退出」）；`EIKONAL_RUN=0 ./run.sh` → `BUILD-OK` +
  `CHAT-BACKEND-LOADED: dsh (STANDARD)`。
- **下一步**：重启后再撞一次卡住，终端会打出 dump 路径，`~/.eikonal.d/turn-stall-*.log` 里就是
  全部线程的栈 —— 拿它定位真正的死锁点（怀疑在 poller 线程 / lparallel 工具派发池 / 面板重画
  锁这条链上）。

### 2026-10-10（eikonal 打不开：面板 AI 改坏的 `chat.lisp` 少一个右括号，构建被卡住）

用户报「eikonal 打不开了」。上一节把 dsh 的沙箱修复做进去之后要重启，杀掉旧进程、`EIKONAL_RUN=0
./run.sh` 验证构建时 `BUILD-FAILED`：`code/gui/mcclim-esa/chat.lisp` 从第 338 行 `CHAT-DRAW-FOLDED`
起 form 读不到结尾（`end of file`）。这是面板里那个 AI 之前写 fold 展开框时留下的括号账：
它的 `(let ((record (with-drawing-options …)))` 少关了一层 —— 第 385 行 `text))))))` 只关了
format / if / when / surrounding-output-with-border / with-drawing-options / record 绑定，
**漏了关 bindings 列表**那层，于是 386 行往后的正文全被当成绑定、整段 defun 一直没闭。

- **改法**：第 385 行末尾补一个 `)`（`))))))` → `)))))))`）。语义恢复成「record 绑定之后、
  let 正文照排」，就是它本来要写的样子。
- **验证**：`EIKONAL_RUN=0 ./run.sh` → `BUILD-OK` + `CORE-IS-LANGUAGE-NEUTRAL` +
  `CHAT-BACKEND-LOADED: dsh (STANDARD)`；随后 `./run.sh` 开窗成功（窗口 shown / exposed）。

### 2026-10-10（面板里 `write` 全量覆盖既有文件必炸「NIL is not of type REAL」：根因在 dsh 的沙箱子类漏声明 `config`）

用户报「现在又出现 Error 了」。会话落盘最后那几条原样是：模型用 `write` 去**整体重写**
`code/chat/markdown.lisp`（一个已存在的文件），工具结果标红
`Error: The value NIL is not of type REAL`；模型反复重试、改用 `edit` 逐行修括号，锚点又对不上
（`old_string was not found`），回合就耗在那里。这条 `NIL is not of type REAL` 正是之前
「窗口出现 error 然后不动了」那次记下的同一条 —— 这次把**根子**找到了，在 dsh 侧。

**根因。** standard 档挂的是 `sandboxed-file-system`（`fs/fs-sandbox`），它继承本地后端的写入。
本地写入在「目标已存在」这一支要算一次 diff 基准的字节上限（`fs/fs-local/src/index.lisp` 的
`(and existing (< (%utf8-byte-length content) limit))`），`limit` 来自服务的 `:config` 校验器
补齐的 schema 默认值（10 MiB）。上游 TS 里 `static Config` 是继承的，但本移植按**类名**登记
校验器、子类不继承，而 `sandboxed-file-system` 的 `defservice` **漏写了 `:config`**，于是它的
`SERVICE-CONFIG` 是那一行原样的配置（standard 树里那行没给配置 → `NIL`），`limit` 读到 `NIL`，
`(< 字节数 NIL)` 直接抛 REAL 类型错。**新建**文件能让过，是因为 `and` 在 `existing` 为假时短路、
根本没走到那个 `<` —— 这正解释了为什么「新建」一直没事、只有「覆盖既有文件」必炸。

**修法**（dsh 侧，一处）：给 `sandboxed-file-system` 的 `defservice` 补
`:config #'dsh.fs.fs-local:validate-config`，文件头「Differences from the original」记下这个偏差。
见 dsh 的 `log.md` §4.10。

**验证**：`dsh.fs.fs-sandbox` **46 全过**（新增一条「覆盖既有文件落地」用例 —— 原来只测新建与
越界，覆盖这条恰好没人测）；`dsh.fs.fs-local` 371 全过；`dsh.fs.tool-fs` 422 全过；
`dsh.boot.standard-driver` 151 全过。另用真机树探针（装 standard 树、取 `fs` 服务）确认修复前
`SERVICE-CONFIG` 为 `NIL`、覆盖抛 REAL 错，修复后为 `(:CWD … :DIFF-BASIS-MAX-BYTES 10485760)`、
覆盖成功。

**没验到的**：eikonal 正在跑的旧进程要**重启重编译 dsh** 才会带上这个修复；重启前面板里覆盖既有
文件仍会炸。

### 2026-10-10（中文全角括号报「NIL is not bound」：Shift 字符是一条**事件对象**，回调只认裸字符）

用户报「中文的括号输入的时候显示 NIL is not bound」。中文全角括号 `（` / `）` 是在
**按住 Shift** 敲 `(` / `)` 时由输入法交出来的，而 SDL2 后端的 textinput 事件按**当时**
的修饰键态构造（见 `backends/sdl2/keyboard.lisp` 的 `translate-text-input`）——Shift 还
按着，事件就带着 Shift 位。这条事件在这一版 McCLIM 里**不会被折成字符**（扩展输入流的
`STREAM-PROCESS-GESTURE` 要求修饰键态为 0；带 Shift 的字符改由命令表匹配前清 Shift 位，
见 `toolkits/clim/extended-input/gestures.lisp`），所以命令循环拿到的是**带字符的事件对象**。

`COMMAND-FOR-UNBOUND-GESTURES`（`chat.lisp`）原先只认 `(CHARACTERP gesture)`，事件对象
落空 → 返回 NIL → 顶层循环按 `UNBOUND-GESTURE-SEQUENCE` 报 `"~A is not bound"`，而事件
没有键名（textinput 那条路不设 `:KEY-NAME`），`GESTURE-NAME` 打出来正是 **NIL**，于是
「NIL is not bound」。汉字平时不按 Shift，事件是裸字符，所以那一路一直是通的 —— 只有
**需要 Shift 的非 ASCII 字符**（中文全角括号、全角冒号等）会撞上。

- **改法**：新增 `GESTURE-CHARACTER`（`chat.lisp`）——裸字符给字符、`KEYBOARD-EVENT` 走
  `KEYBOARD-EVENT-CHARACTER`（事件里的字符不看修饰键态），`COMMAND-FOR-UNBOUND-GESTURES`
  与 `GESTURE-CHAR-OR-KEY-NAME`（读行那条路）都改从它取字符。功能与语义没变，只是不再漏
  事件这一种形状。
- **验证**：`dev/audits/check-keybindings.lisp` 新增 4 项断言（合成一条带 Shift、带全角
  括号文字的 `:KEY-PRESS-EVENT`）：插得进去、读行那条路取得到、裸字符照旧、只有键名不带
  字符的不插东西 —— **4/4 通过**，另有方向键那 4 项与失败数 0 照旧。审计不开窗。
- **没验到的**：真键盘上 fcitx / ibus 把 `（` 交给 SDL2 `textinput` 之后、到这条回调之间
  的整段（与汉字那条路同一个缺口，见 §6.2 / 上面的「输入正确性」行）。

### 2026-10-10（「又出现了写之前没有读」：那条规则其实已经在 prompt 里、出现两次）

用户报面板里的 AI 又一次没读就改文件（这次是 `README.md`）。会话落盘里那一串原样是：先
`bash` 用 `sed -n '38,50p' README.md` 看了要改的那一段，紧接着 `edit` 那个文件 →
`cannot modify "…/README.md": file has not been read — read the file, then retry`
（`FS_NOT_OBSERVED`）。

顺手把「那条规则到底进没进 prompt」验了一遍（原来只验到编译一级）：新探针装 standard 树，取
`system-prompt` 服务、`SYSTEM-PROMPT-ASSEMBLE` + 检查各节 —— **规则在**，而且排在
**第 3 / 16 节**（1 `harness:identity`、2 `deployment:persona-prefix`、3 我们那段
`eikonal:tool-usage-guidance`，之后才是 `plan:policy` 与各 `tool:*` 节）；dsh 自己那节
`tool:edit` 的正文里也写着「Read the file first (the default fs-observation-policy requires
it)」。也就是**规则出现两次、位置很靠前，模型照样犯规** —— 这不是「没写规则」，是模型行为
加上闸太死。

**改在 dsh 那一侧**（用户选定）：`edit` 收到 `FS_NOT_OBSERVED` 时，若 `old_string` **确实在文件
当前的正文里**，工具自己把目标读一遍（这次读就是那条观察，与 `read` 工具同一条路径）、再重试
一次；`old_string` 不在文件里就照旧拒绝（那才是闸要拦的盲改），`write` 全量覆盖**要求一点没变**。
见 dsh 的 `fs/tool-fs/src/edit.lisp`（新函数 `%OBSERVE-ANCHORED-EDIT-TARGET`）与它 `log.md` 的
§4.9。`fs/fs-observation-policy` 与错误文本一个字没动 —— 策略照旧拒绝，是工具侧放行。

**验证**：`asdf:test-system "dsh.fs.tool-fs"` → **422 checks 全过**（原 421 + 新增 1：锚点不在
文件里仍旧拒）；`dsh.fs.tool-str-replace-editor` 113 全过（另一个编辑工具，未改）；`dsh.boot.standard-driver`
151 全过（挂 `edit` 工具那棵树）；`asdf:load-system "dsh"` 无新 warning。eikonal 侧仍
`EIKONAL_RUN=0 ./run.sh` `BUILD-OK`。

**没验到的**：真回合里模型再撞那条闸时是否真的被这张网接住（要重启 eikonal 之后有真回合才知道）。

### 2026-10-10（info 行按**窗口**宽度量，不再被 status 窗格那 48 像素带出去）

用户报「eikonal 窗口出现 error，然后就不动了」，去查那条（见下一条）：顺手把「模型名被切掉一截」
这个老毛病查清了并修了。

- **根因**：status 窗格（info 行那块）**比顶层 sheet（就是窗口）宽 48 像素** —— 实测 sheet 1600
  时窗格 1648、sheet 1400 时 1448、sheet 1000 时 1048。右端那 48 像素永远在窗口外面，而
  `CHAT-DIRECTORY-AND-MODEL-LINE` 原来只按窗格自己那份宽度（`STREAM-LINE-WIDTH`）算右对齐，
  于是模型名的尾巴正好落进那 48 像素里 —— 看着就是「模型名不见了」（用户截图里是
  `DeepSeek-V41-Flas` 加半个字）。
- **改法**：新增 `CHAT-VISIBLE-LINE-WIDTH` —— 可用宽度取「窗格那份」与「窗口宽 - 窗格左边距」
  里小的那个；量不到就直接用窗格那份（老样子总比不画好）。
- **验证**：真窗口探针（跑完已删）在 sheet 1600 / 1400 / 1200 / 1000 四档各量一次，那一行都
  落在**窗口**里面；再按用户那个窗口宽度（**1402**）配一条带模型名的会话：那一行 1380 像素 ≤
  看得见的 1402 → 整行都看得见（修前约 1420~1440，尾巴被切）。
- **没验到的**：真窗口里肉眼看那一行（截短后的样子）。

### 2026-10-10（「窗口出现 error 然后不动了」查到的：那条 error 是 dsh 的写文件闸，窗口是**不再重画**）

**那条 error**：不是 eikonal 报的，是 dsh 侧两个 `write` 工具失败，面板按规矩红着整段显示
（`工具报错`）：

1. `Error: The value NIL is not of type REAL`；
2. 重试时 `cannot write "…/dev/repl/probe-resize-model.lisp": file no longer exists — re-read the
   file, then retry` —— 这是 dsh 的文件观察闸：模型先把文件观察了一遍、接着用 `rm` 删掉它，
   再写同一个路径，闸就判「观察失效」。第 1 条看着像同一个闸里拿 `file-write-date` 的 NIL 去
   比大小（dsh 侧的事，不是 eikonal）。

**「不动了」**：实测**窗口不再重画**，但进程没死：

- 进程还活着（线程全在 futex/poll，CPU 几乎为 0）；
- **真 X 输入仍被收下**：用 `dev/repl/x-test-input.py` 合成按键，SDL2 主循环那条线程
  CPU 明显在涨（100 个键 +67 tick）；
- **但窗口一个像素都没变**：前后两张 `import` 截图**逐字节相同**（md5 一样），中途还打了
  三个 ASCII 字符进去也没出现 —— 也就是「输入进得来、画面出不去」。
- 会话落盘那头是好的：`~/.eikonal.d/chats.lisp` 里那条会话已经 `:IDLE`、回合用时 2 分 57 秒、
  用量 409 万 token（那一回合是面板里的 AI 在仓库里干活，工具调用很多）。

**没查到的**：为什么画面出不去。从外面拿不到那台 Lisp 的调用栈（没有 REPL、`/proc/*/syscall`
也读不到），而这条路的嫌疑点不止一个（SDL2 后端的 staging / image 两把锁，以及
`%mirror-force-output` 那条异步上传链路；它的注释自己就写着「classic deadlock」那类风险）。
**待办**：让用户把出问题那一刻终端里的输出的贴回来（后端忽略错误时会写 `Ignoring the error …`），
或者按「黑屏时按 C-x e 看窗口会不会变」这类最小实验再缩一缩范围。

### 2026-10-09（聊天面板去掉上下滑动块）

用户要求「去掉上下滑动块」；问清后是**对话区与输入框两条都去掉**，而且**滚轮还要能滚**。

- `MAKE-CHAT-RACK`（`chat.lisp`）里那两个 scroller 都改成 `:scroll-bar nil`：对话区原来是
  `:scroll-bar :vertical`（只去掉横条），输入框那处没写 `:scroll-bar`，而 McCLIM 的默认值是
  `t`（横竖都造）。现在两条都不造滚动条，正文因此拿到面板的整块宽度（对话区 548 → **560**）。
- **滚轮照旧能滚**：滚动走的是 scroller 的 `SCROLL-EXTENT`（由 `SCROLL-SHEET` 调）→
  `scroller-pane/scroll-boundaries` 算边界、`MOVE-SHEET` 搬视口 —— 全程不碰滚动条那个 gadget
  （`scroll-extent` 里对滚动条的两次写都包在 `(when hscrollbar …)` / `(when vscrollbar …)` 里）。
- **审计**：`dev/repl/probe-chat-panel.lisp` 那条「面板宽就是指定的 560（差值 12 是滚动条那一列）」
  改成 `(= 560 tw)`，名字也改成「不再留滚动条那一列」。
- **验证**：不 muffle warning 重编译 0 warning；`EIKONAL_RUN=0 ./run.sh` → `BUILD-OK` +
  `CORE-IS-LANGUAGE-NEUTRAL` + `CHAT-BACKEND-LOADED: dsh (STANDARD)`；`tools/check-style.py`
  140 文件 0 问题。临时真窗口探针（跑完已删）：两条 scroller 的孩子里**除 viewport 外一个都没有**
  （滚动条没了）、对话区与输入框都拿到面板整块宽（1600，编辑器藏着那档）、往会话塞 120 条把内容
  撑到 5163 像素（视口 1010）之后**滚轮向上 y 4153 → 3321、再向下 3321 → 4153**，滚轮那条路
  照走。
- **没验到的**：真窗口里肉眼看（面板右侧那 12 像素的列没了之后观感如何）。

### 2026-10-09（目录与模型名只写在 info 行上；缩窄窗口时目录自动截短）

用户先要「把『后端：dsh    AI 管着：…』那一句放最下面，替换『写一条给 AI』」，随后改口定下来：
**info 行显示目录与模型名称，「后端 / AI 管着」那一句不要了**，最后连**面板顶上那一行也不要了**
—— 目录与模型名只剩窗口最下面那条 info 行这一处。之后又报「左右缩放一下面板，DeepSeek-V41-Flash
就不见了」，这一条一并修了。

- **对话面板顶上不再写任何东西**（`chat.lisp` 的 `DISPLAY-CHAT-TRANSCRIPT`）：面板从第一条消息
  开始，原来顶上那一行（起先是「后端：…    AI 管着：…」，中途改过「目录 + 模型名」）整段去掉，
  连它后面那个空行一并去掉；`CHAT-DRAW-HEADER` 这个函数因此删了。
- **窗口最下面那条 info 行**（`gui.lisp` 的 `DISPLAY-INFO` 里「字在聊天输入框里」那一支）
  写**目录在左、模型名在右**（`CHAT-DIRECTORY-AND-MODEL-LINE`，把 info 窗格当流交给它量宽度）；
  还没有会话时退回原来那句「写一条给 AI（回车发出，Escape 回编辑器）」。`gui.lisp` 比
  `chat.lisp` 先加载，所以照 `MAKE-CHAT-RACK` 的做法补了 `DECLAIM`。
- **缩窄窗口时目录自动截短**（`CHAT-FIT-DIRECTORY`，修「模型名不见了」）：那一行比窗格宽就会
  折行，而 info 行**只有一行高**，折出去的部分看不见 —— 实测窗口 1600 时那一行 1420 像素
  （目录 1060 + 模型名 360）装得下；缩到 1200（窗格 1248，page 1238）时原来会退化成「目录 +
  两个空格 + 模型名」= 1460 像素 → 折行 → 模型名看不见。现在余量不够就**从前面丢掉目录的整段**
  （冠一个「…」，末尾那几段才是有用的信息），模型名总是留着；连最后一段都放不下就只画模型名。
  细处：宽度按 `PAGE - 一个空格` 算（留一格保险，折行是按 page 判的），量不到宽度的那一项按 0
  算（宁可当它窄，别当它宽）。
- **模型名**走新加的后端泛函 `chat-backend-model`（`eikonal.chat`，默认 NIL）：dsh 后端实现它
  —— 从**解好的驱动配置**里取 `:MODEL`（目录里的 id，默认 `deepseek-flash`），再到 llm-deepseek
  那份模型目录（`+DEFAULT-MODELS+`）里换成给人看的 `:NAME`（`DeepSeek-V41-Flash`）。解配置
  不装树（`RESOLVE-CONFIG` 只是拼一个 plist、读几个环境变量），第一次问过之后记在后端上
  （配置在同一个后端上不会变）。
- **验证**：`EIKONAL_RUN=0 ./run.sh` → `BUILD-OK` + `CORE-IS-LANGUAGE-NEUTRAL` +
  `CHAT-BACKEND-LOADED: dsh (STANDARD)`；不 muffle warning 重编译改过的文件 **0 warning**；
  `tools/check-style.py` 140 个文件 0 问题。临时探针（跑完已删）：① 直接问后端，实得
  `chat-backend-model` → `"DeepSeek-V41-Flash"`、echo → NIL、目录里没有的 id 原样给 id；
  ② 一条假流上（固定字宽 20，与真字体下实测的 20 像素/字一致）**把窗格宽从 1648 一路扫到 400**：
  每一档那一行都 ≤ 该档的窗格宽（前版在 1200/1248 这一档超宽，正是这个 bug），且模型名每一档
  都在；③ 真窗口里造配置事件把窗口缩到 1200 / 1000 / 900 / 700 再放大回 1600，在 **frame 线程
  的显示路径里**记下的「那一行像素 vs page 宽」每一档都装得下（修前 1200 那档是 1460 > 1238）。
- **没验到的**：真窗口里肉眼看那一行的观感（截短成「…/eikonal/dev/repl/」好不好看、右对齐是否
  贴着边）。
- **顺带发现（不是本次改动引起的）**：`probe-chat-panel.lisp` 现在 **91/134（43 红）**，根因是
  **合成按键被拉慢又丢字**（实测 20 个合成按键要 ~4 秒、只进去 10~11 个），与面板那两行无关 ——
  那些按键期间对话面板**一次都没重画**（0 次）、`DISPLAY-INFO` 一共 3~5 ms、`ON-WINDOW-RESIZE`
  /`PLACE-WINDOWS`/`REFRESH-PANE-CONTENTS` 全是 0 次；把 IME 的 `NOTE-CARET-POSITION` 换成空操作
  之后一模一样。所以它不是这次的两行带来的，但也**没查清是谁带来的**（另案）。

### 2026-10-09（窗口缩放时内部面板跟着缩放）

用户报：用窗口管理器把 eikonal 窗口拉大/缩小时，窗口本身变了，里面的**聊天面板**不跟着变
（右边那块文本区也停在旧位置）。

根因：聊天面板的宽度要求写死成 `*WINDOW-WIDTH*`（编辑区藏起来时），而 McCLIM 顶层 sheet 的
宽度会被**逐级 sum 上来的最小宽**钳住 —— `ALLOCATE-SPACE ((PANE TOP-LEVEL-SHEET-PANE) ...)`
把 width clamp 到缓存的 space requirement 的 min/max 再往下传。面板 min-width 写死 1600，
顶层 sheet 的 min-width 也就是 1600，于是窗口缩到 1100 时子布局仍拿到 1600（实测：顶层
`1100x800`，而聊天 rack 仍是 `1600x704`）。编辑区**可见**时没有这个问题 —— 那种情况下
`horizontally` 按各孩子 min/max 分宽，面板固定 560，文本区拿剩余，宽度本来就跟着缩。

- **改动**（都在 `code/gui/mcclim-esa/`）：
  1. `gui.lisp`：`climacs` frame 加一个 `window-size` 槽（`frame-window-size`），记上一次
     布局用的 `(宽 高)`，用来挡住尺寸没变的配置事件。
  2. `windows.lisp`：新增 `frame-window-dimensions`（读顶层 sheet 现在的宽高，没 graft 时退回
     常量）、`sync-pane-widths`（按实际窗口宽重设聊天面板的 `width`/`min-width`/`max-width` 三处）、
     `on-window-resize`（尺寸真变了才动：重设面板宽 + 重画各窗格）。
  3. `windows.lisp`：`place-windows` 尾部不再用常量，改按 `frame-window-dimensions` 推
     chat-width / scroll-height / 编辑区宽；`set-editor-visible` 原内联的整幅宽也改用
     `sync-pane-widths`；把 `layout-after-change` 尾部的重画逻辑抽成 `refresh-pane-contents`
     （整帧重画 + 逐块 `update-view` 重放文本，按新的可视区宽度重新折行）。
  4. `windows.lisp` 末尾加 `handle-event :after`（特化在最一般的 `sheet` 上，
     `top-level-sheet-pane` 未从 `eikonal.clim` 导出）—— 事件落到顶层 sheet 时调 `on-window-resize`。
- **为什么不走 `layout-after-change`**：它内部用 `layout-frame frame (1+ width) height` 那套
  「先给个不同尺寸逼重排」的手法，会让顶层 sheet 区域先变成「宽 + 1」；顶层 sheet 有镜像，
  区域一变就 `set-mirror-geometry` → 真去缩放 OS 窗口（实测日志出现过 `Window size changed to
  1601 1300`），可能形成反馈。改尺寸要求本身则只触发一次按**当前**尺寸的 `allocate-space`，
  不动顶层区域。
- **验证**：`dev/repl` 的真窗口探针实测 —— 初始（编辑区隐藏）顶层 `1600x1300` / chat-rack
  `1600x1204`；缩到 `1100x800` 后 chat-rack 变 `1100x704`、split-rack x 变 1100；打开编辑区
  得 split-rack `(560 0) 540x704` / 文本窗格 `(572 0) 516x692`；再缩到 `900x700`、放大到
  `1300x1000` 文本窗格都跟着变。clean compile（`ql:quickload "eikonal.clim"` 不 muffle warning）
  0 warning；`test-split-layout` 与文档记载基线一致（18 项 6-7 红，全是已知的菜单栏/宽度漂移项，
  非本次回归）。
- **没验到的**：真鼠标拖动窗口边框时肉眼确认（探针是直接设窗口尺寸触发的配置事件，没走真拖动）。

### 2026-10-09（输入法候选框跟随文本光标）

用户报：eikonal 里输入法的候选框出现在窗口左上角，不在文本光标附近。根因：SDL2 后端的代码
**从不调 `SDL_SetTextInputRect`**（`sdl` 那个函数由 autowrap 生成、但没人用），SDL 于是拿默认
矩形 (0,0)，候选框就贴在窗口左上角。

- **三层改动**（跨三个仓库）：
  1. `sdl2`：`src/keyboard.lisp` 加薄包装 `SET-TEXT-INPUT-RECT (x y width height)`（用生成的
     `with-rects` 造 `SDL_Rect` 再调 autowrap 的 `sdl-set-text-input-rect`），`src/package.lisp`
     导出。
  2. `mcclim` 核心：`silex/windowing/protocol.lisp` 加一条 port 泛函
     `NOTE-TEXT-INPUT-POSITION (port sheet x y width height)`（坐标是 **sheet 坐标**，默认方法
     什么都不做，所以没有 IME 的后端不受影响），`silex/system/packages.lisp` 从公共包
     `eikonal.clim` 导出。
  3. `mcclim` 的 SDL2 后端：`backends/sdl2/keyboard.lisp` 特化到 `sdl2-port` —— 用
     `(transform-position (sheet-native-transformation sheet) x y)` 把 sheet 坐标换成窗口坐标
     （`sheet-native-transformation` 是「sheet → native」，mirrored sheet 的 native 是 identity，
     所以对普通 pane 就是窗口坐标），再经 `define-sdl2-request` 发请求（跨线程同步由宏负责）。
  4. `eikonal`：`code/gui/mcclim-esa/view/fundamental/view.lisp` 在**画光标那一处**
     （`caret-shown-p` 为真时）顺带上报光标框 —— 新增私有 `NOTE-CARET-POSITION`，`ignore-errors`
     包住（上报失败绝不影响重画）。
- **验证**：`EIKONAL_RUN=0 EIKONAL_CHAT=0 ./run.sh` → `BUILD-OK` + `CORE-IS-LANGUAGE-NEUTRAL`；
  另用 `dev/bootstrap.lisp` 的临时脚本 `ql:quickload` 加载 `eikonal.sdl2` 与 `eikonal.mcclim.sdl2`
  编译 0 warning，且确认 `eikonal.sdl2:set-text-input-rect` 已 fbound、
  `eikonal.clim:note-text-input-position` 是 external 泛函、后端有 `(sdl2-port ...)` 方法；eikonal
  `tools/check-style.py` 140 个 .lisp 文件 0 问题。
- **没验到的**：候选框的**真实落点**。这需要真机 + 真输入法（还要开窗），本次没有开窗、也没
  装输入法可测；坐标换算的方向是读 `sheet-native-transformation` 的实现推出来的，逻辑上成立，
  但没在真 X + fcitx/ibus 下肉眼确认过。

### 2026-10-09（system prompt 里补一句「改文件前先 read」）

用户实测撞过一次工具报错：模型只用 `bash grep/sed` 看过
`mcclim/toolkits/clim/extended-input/protocol.lisp`，就直接调 `edit`，被 dsh 的 fs 观察策略
拒了（`FS_NOT_OBSERVED`：「file has not been read — read the file, then retry」）—— 那道闸
只认 fs 自己的 `read` 类操作记下的观察，**走 shell 看文件不算**。`edit` 工具自己的提示里其实
已有半句「Read the file first」，但埋在工具说明里容易漏。用户要求把这条规则明确补进
**system prompt**。

- **做法（只动 eikonal，不改 dsh）**：`code/chat/harness/dsh.lisp` 新增
  `+TOOL-USAGE-GUIDANCE+` 与 `REGISTER-TOOL-USAGE-GUIDANCE` —— 在**这棵树的上下文**上，
  经 dsh 的 `DSH.CORE.SYSTEM-PROMPT:SYSTEM-PROMPT-SECTION` 注册一段 section
  （名字 `"eikonal:tool-usage-guidance"`，`ORDER` 取 `:deployment-persona-prefix` 那一档、
  名字排在它后面，于是紧跟 persona 前缀）。`ENSURE-DSH-DEPLOYMENT` 建树时挂上、disposer 记进
  deployment 的 `:guidance`，`DSH-CHAT-BACKEND-STOP` 拆树前先摘。
  persona 文本本身在 dsh 的 standard 树里硬编码（`boot/standard-driver/src/tree.lisp` 的
  `system-prompt` 行），没有配置入口 —— 从 eikonal 侧加一段自己的 section 是最省事、也不跨仓
  的做法。
- **档的差异**：standard 树挂了 `system-prompt` 服务，这段就生效；minimal 树没有该服务，
  `REGISTER-TOOL-USAGE-GUIDANCE` 拿不到服务直接给 NIL（跳过）—— 不是错误。
- **验证**：无窗起 standard 树，`SYSTEM-PROMPT-ASSEMBLE` 出来的 sections 里**有**这一条
  （`@@@ 有我们的 section = T`），且它前面那个正是 `"deployment:persona-prefix"`；minimal
  档走 `check-chat-harness.lisp` **19/0 全通过**（第一节就是 minimal）。`check-style.py` 140 个
  .lisp 文件 0 问题。
- **没验到的**：没在真会话里跑一回合看模型是否真的照着做（那要凭据与网络）；也没确认它不会再
  犯 —— 这是提示性规则，不是硬约束（硬约束本来就是 fs 那道闸）。

### 2026-10-09（工具调用与工具结果一律折、报错不折并标红）

用户先后报三件：面板上有「工具：bash {…}」这样的行没折；修完又报「有些工具结果还是没折」；
再要求「报错不折叠，并且标红」。
查下来**都不是折叠逻辑有 bug，是阈值不匹配**：`:tool-call` 与 `:tool-result` 共用
`+chat-fold-tool-message-chars+` = 400 字符，超过才折。把用户那条落盘会话读出来数过：

- `:tool-call` 的正文是 dsh 后端拼的 `"bash " + 参数 JSON`（见 `transcript-row-message`），
  **79 条全部 ≤ 2069，其中 75 条 ≤ 400**（量级 ~330）—— 绝大多数够不到 400，永远不折；
- `:tool-result` 79 条里 **62 条 > 400**（本来会折），剩下 **17 条 ≤ 400**（最短 4 字符
  `---`、11 字符 `(no output)`，最长 389）按规则不折 —— 就是「还是有些没折」那些。

那个 400 本是给工具结果那几万字定的，对一行命令与短回执都偏高。既已决定工具调用一笔一律折，
工具结果同样属「模型跑了什么」的过程噪音，一并收进来。

- **改动**：`code/chat/fold.lisp` 的 `CHAT-MESSAGE-DEFAULT-FOLD-P` —— **报错一律不折**
  （`:error` 那类与带 `error-p` 的「工具报错」，再长也不折，先判这一条），其余**过程性的三种**
  （`:reasoning` / `:tool-call` / `:tool-result`）**一律折，不看长度**；别的种类
  仍按 `+chat-fold-text-message-chars+`（2000）。`:tool-call`/`:tool-result` 不再按长度判断，
  于是 `+chat-fold-tool-message-chars+` 与那个 `TOOL-LIMIT` 关键字**没人用了，一并删掉**
  （`packages.lisp` 的导出也去掉）。界面侧 `chat-message-ink`（同一文件）把**报错都画红**：
  `:error` 本来就是红，「工具报错」（`:tool-result` + `error-p`）原来跟工具结果一样是灰的，
  现在也改红。文件头规则、GUI 里那两处「折哪些」的注释、README 与 `dev/README.md` 一并跟上。
- **审计**：`dev/audits/check-chat-fold.lisp` 把两条工具边界断言换成「工具调用一律折」
  「工具结果一律折」（空/短/400/401 全折），再加「工具报错不折」「`:error` 不折（再长也不折）」
  「过程性三种不受上限影响」；「两个上限可传参」收成「正文上限可传参（过程性的仍一律折）」。
  **19 项 0 失败**。
- **验证**：`check-chat-fold.lisp` 19/19；`python3 tools/check-style.py` 140 个 .lisp 文件 0 问题。
- **没验到的**：探针与颜色都没跑 —— 探针合成的会话里没有 `:tool-call`、也没断言墨色（它只量
  高度/像素数），**红色那一半无窗验不到**（只有 `chat-message-ink` 这个纯函数可单独测，本次
  没为它加断言）；要看真窗口效果得在真会话里跑一回合。

### 2026-10-09（dsh 后端默认档：minimal → standard）

用户报「答完不自动继续」。查下来**不是续跑坏了**：回合结束后的自动续跑只有 dsh 的
`goal-round-driver` 一家（监听 `agent/status` 变 `:idle`，再 `agent-followup` 起下一轮），
触发条件是**该 agent 有 armed、active 的 goal**；而 minimal 档的树（timer / llm /
tool-runtime / persistent-bash / agent-loop）根本没有 goal/计划/待办，也就没有续跑。

- **改动**：`code/chat/harness/dsh.lisp` 的 `CHAT-PROFILE-FROM-ENVIRONMENT` 默认档从 `:MINIMAL`
  改成 `:STANDARD`（`+CHAT-PROFILES+`、类槽注释、`CHAT-PROFILE-FROM-ENVIRONMENT` 文档串、
  类文档串、`PACKAGES.LISP` 的导出注释、`run.lisp` 与 `check-live-chat-harness.lisp` 的说明
  一处一处跟上）。`run.sh` 本来就 `EIKONAL_CHAT_PROFILE:=standard`，所以这只把**代码层
  默认**与它对齐 —— 不经过 `run.sh`（REPL 里 quickload、或在别处 `EIKONAL_CHAT=1`）的
  路径也会拿到 standard 的 goal/计划/待办与自动续跑。要轻量只问答仍可用
  `EIKONAL_CHAT_PROFILE=minimal`。
- **审计**：`dev/audits/check-chat-harness.lisp` 第一节原来靠默认档 = minimal，现在显式
  `:profile :minimal`（既保住那一节验的就是最小树，也免得 standard 树往真的 `~/.dsh` 写
  会话/存储 —— standard 那一节自己把 `:home` 指到临时目录）。
- **验证**：`env -u EIKONAL_CHAT_PROFILE` 下 quickload 后端，档 = `:STANDARD`；
  `EIKONAL_CHAT_PROFILE=minimal` 下 = `:MINIMAL`（覆盖仍生效）。`python3 tools/check-style.py`
  **140 个 .lisp 文件 0 问题**。
- **没做的**：eikonal 仍**没有**设置 goal 的入口（没有命令/面板调 `goal-service-create`），
  所以 standard 档下若模型不自己建 goal，普通对话仍是「答完即停」。要真会自己续跑，还得
  加一个设目标的命令（把 `harness-chat-backend-context` 取出的 ctx 上的 goal 服务接进来）。

### 2026-10-09（启动慢的真正根因：面板写入逐条触发整帧重画）

用户报「启动很久，似乎是历史消息渲染太慢」。实测（`SDL_VIDEODRIVER=offscreen`，用户那条
**288 条消息的会话**，落盘截断后正文共 123491 字符）：面板**整段重画一次 12.5 秒**，冷启动
第一次 **108 秒**；而上一节做的「长消息默认略缩」只把它从 8.4s 压到 6.0s —— 因为它省的是
**字符**，慢的却是**每条消息**。

- **剖析结论**（`sb-sprof` + 分步计时）：把整段重画拆开后，「建输出记录」本身只要 **201ms**、
  末尾那一次真正的重画只要 **85ms**；那 12 秒全在**写入期间被逐条触发**的重画上 ——
  每写一次字都走到 `stream-force-output` 的后置方法 → `seos-finish-output` → 滚动 /
  `change-space-requirements` / 重画那一块，**288 条就是 288 次**（实测：每条消息的固定开销
  **~18ms，与正文长度无关**；空消息也一样）。所以折叠帮不上忙，`with-output-buffered`（只把
  缓冲交到 medium 的像素层）与 `:draw nil`（force-output 走的是另一条路）都挡不住它。
- **修法（只动 eikonal 一侧，McCLIM fork 不碰）**：`code/gui/mcclim-esa/chat.lisp` 的
  `DISPLAY-CHAT-TRANSCRIPT` 里，把整段写入包在 `*CHANGING-STREAM*` 非 NIL 的绑定里
  （`eikonal.clim.internals::*changing-stream*` = pane、`*deferred-stream-changes*` = `'()`）：
  这样 `stream-force-output` 的 `:around` 只把流记进推迟表、不再真刷。记录照建（`stream-add-
  text-output` 不看这个变量），折叠框要读的光标位置/外接矩形也照样对。真正的那一次重画由
  `DO-REDISPLAY-PANE` 末尾的 `SEOS-FINISH-OUTPUT` + `DISPATCH-REPAINT` 收口（那时绑定已出栈，
  是真刷）。推迟表**故意丢掉**：它们要的只是「立刻重画一次」，末尾那一次已经画出此刻该显示的
  全部内容。
- **结果**：整段重画 **12508ms → 286ms**（建记录 201ms + 收尾重画 85ms）；冷启动那 ~100 秒的
  一次性开销一并消失（第一次就是 545ms）。探针里合成的那条长会话：折着 **345ms → 41ms**、
  全展开 **638ms → 308ms**。
- **验证**（`SDL_VIDEODRIVER=offscreen`）：`dev/repl/probe-chat-panel.lisp` **103/103**（含
  像素断言 —— 折叠框、点击展开、光标墨迹、状态行都照旧）；无窗审计 `check-chat-fold` 19、
  `check-chat-reasoning` 15、`check-chat` 63、`check-chat-status` 16、`check-chat-history` 43
  全 0 失败；`python3 tools/check-style.py` **140 个 .lisp 文件 0 问题**。
- **没验到的**：只在 `offscreen` 后端量过，没在真 X 上肉眼看过启动；也没量真实窗口后端
  （SDL2 + 真渲染器）上的绝对耗时 —— 但省下的是同一个「逐条重画」量，方向与量级应一致。

### 2026-10-09（长消息默认略缩 + 落盘正文 16 KB 上限）

用户实测：编辑器启动慢，根因**不是读盘** —— `~/.eikonal.d/chats.lisp` 574782 字节，
`CHAT-STORE-LOAD` 读回 + 建对象只要 **0.004 秒**；恢复出来的会话有 **288 条消息、正文
共 480728 字符**（工具结果一家 346676，最长一条 19440）。慢的是**面板把整条会话逐条画成
输出记录**（CLIM 要排这 47 万字符）。用户拍板「两件都做」：

- **长消息默认略缩（一个字节都不丢）**：判断与摘要文本放进**语言中立**那一层（新文件
  `code/chat/fold.lisp`，`EIKONAL.CHAT` 导出 `CHAT-MESSAGE-DEFAULT-FOLD-P` /
  `CHAT-MESSAGE-FOLD-SUMMARY` / `CHAT-MESSAGE-FOLD-LABEL` / `CHAT-TEXT-FOLD-SUMMARY`
  与两个上限常量）：工具调用与工具结果正文超过 **400 字符**折，别的种类（`:text` /
  `:error` / `:question`）超过 **2000 字符**才折（助手的正常回答因此不会被折），
  `:reasoning` 照旧**一律折**、行为与阈值一个字没改。GUI 把原来那套「思考框」**推广**成
  通用的略缩框（`CHAT-DRAW-FOLDED`、`*CHAT-EXPANDED-MESSAGES*`、`*CHAT-FOLDED-REGIONS*`、
  `FOLDABLE-MESSAGES` / `TOGGLE-ALL-CHAT-MESSAGE-EXPANDED`），思考那几个旧名字
  （`CHAT-REASONING-EXPANDED-P` / `TOGGLE-CHAT-REASONING` / …）留成薄包装，`C-x t`
  （`COM-CHAT-TOGGLE-FOLDED`）现在管「思考 + 长消息」这一整批。默认不画长正文，画的是一
  行摘要。
- **落盘正文 16 KB 上限**：`+CHAT-STORE-MESSAGE-TEXT-LIMIT+` = 16384 **字符**；在
  `CHAT-STORE-WRITE` 写出去那一刻按**副本**截，超出就接一个明确标记
  `…（已截断，原文 N 字）`（标记里的「字」与上限同一口径；截在字符边界，UTF-8 写出不会
  切坏多字节字符）。**内存里的会话一个字都不截** —— 展开那条消息仍看得到全文。写文件仍
  是原来的 `prin1`（写入本来就快，没为此改格式）。
- **顺手查的异常**：用户看到文件里有过两条 `:ANCHOR`、而 `CHAT-STORE-LOAD` 只恢复出一条。
  查下来「坏记录」这条路原来是 `IGNORE-ERRORS`：读不动的记录被**静默跳过**（文件里明明有、
  恢复出来却没有，外面完全看不出来）。现在改成 `HANDLER-CASE` + `WARN`，说清**第几条**与
  **哪个锚点**，照样跳过它、别的照常恢复；锚点重复的记录也会出声（`REGISTER-CHAT-SESSION`
  按锚点去重，后一条会覆盖前一条）。当前那份 `chats.lisp` 再查只有**一条**记录（288 条
  消息、正文 480728 字符），所以「两条」是当时那个瞬间的状态（文件每回合/退出都会原子
  重写）—— 上述两条静默路径是那次现象仅有的代码解释。
- **验证**（`SDL_VIDEODRIVER=offscreen`）：
  * 新审计 `dev/audits/check-chat-fold.lisp` **19 项 0 失败**（阈值与边界、助手正常回答
    不折、思考一律折且不受上限影响、上限可传参、摘要按种类认得出且数法一致）。
  * `dev/audits/check-chat-store.lisp` 25 → **33 项 0 失败**（新增：上限是 16384 字符、
    保存后内存不截、未超限一字不差、超限读回是截断的且带标记、截在字符边界；坏记录被
    跳过但 warning 说清第几条与锚点）。
  * `dev/repl/probe-chat-panel.lisp` 92 → **103/103**（新增一节：很长的工具结果与很长的
    正文默认画成 **94 像素**高的一行摘要，点一下展开到 **38794 像素**；`C-x t` 全部
    展开/收起仍有效；思考框那套回归仍通过）。
  * 回归全绿：`check-chat-reasoning` 15、`check-chat` 63、`check-chat-history` 43、
    `check-chat-stall` 16 全 0 失败（顺带跑了 `check-chat-status` 16、`check-chat-stream`
    10、`check-chat-questions` 28、`check-chat-harness` 19，也都 0 失败）；
    `python3 tools/check-style.py` **0 问题**（提交树里 139 个 .lisp —— 上次 137 加本次
    `code/chat/fold.lisp` 与 `dev/audits/check-chat-fold.lisp` 两个新文件；本机工作区当时
    是 140 个，多出的 `dev/audits/check-layout-cache.lisp` 是同期另一件工作的未跟踪文件）；
    `EIKONAL_RUN=0 ./run.sh` → `BUILD-OK` + `CORE-IS-LANGUAGE-NEUTRAL`。
- **顺手量了「每来一条新消息重画一笔」**：面板每次刷新都是**整段重画**
  （`DISPLAY-CHAT-TRANSCRIPT` 从头 `dolist` 全部消息、`REFRESH-CHAT-TRANSCRIPT` 强制重画
  整块），所以对话一长，流式更新每来一条都要重排全部消息 —— 折叠之后默认只画摘要行，这一
  笔跟着降。探针里造了 900 行（约 4 万字符）的长工具结果/长正文量了一把：**折着 345 ms /
  2376 像素高 / 146 条输出记录；全部展开 638 ms / 118476 像素高 / 3748 条输出记录** ——
  输出记录数约 25 倍、内容高度约 50 倍（off 屏后端把栅格化裁到可视区，所以耗时差没有内容
  高度差那么夸张；决定性的是内容高度与记录数）。**没有**在用户真实的 47 万字符会话上量。
- **没验到的**：
  * 没在真 X（`DISPLAY=:0`）上开窗肉眼看过 —— 断言都在 `SDL_VIDEODRIVER=offscreen` 下跑。
  * 没在真实那份 47 万字符 / 288 条的会话上量折叠前后的面板耗时与输出记录数（只在合成的
    约 4 万字符会话上量了；真实会话要开真窗口排整条，太慢且没有可比基线）。
  * 16 KB 按**字符**算（中文更自然），所以纯中文正文在盘上占的**字节**可以到约 48 KB ——
    上限与标记都按「字」说，两者一致，没有再按字节设一道。

### 2026-10-09（去掉窗口顶部的浏览器式标签栏：缓冲名归底部 mode line）

用户要：把窗口顶部那条浏览器式标签栏去掉，缓冲区名由底部已有的 mode line
（`info-pane` → `DISPLAY-INFO`）承担（Emacs 惯例）；只动 eikonal 仓库。

- **拆掉标签栏窗格**：`code/gui/mcclim-esa/gui.lisp` 的 `:PANES` / `:LAYOUTS` 去掉
  `tab-bar`（`:LAYOUTS` 里 `VERTICALLY` 的第一个孩子不再是它）；`code/gui/mcclim-esa/tab-bar.lisp`
  删掉窗格类 `TAB-BAR-PANE`、`DISPLAY-TAB-BAR`、`TAB-REGIONS`、`*TAB-PADDING*`、
  `TAB-NATIVE-POSITION`、点击用的 `HANDLE-EVENT`，以及只为它们服务的 `REFRESH-TAB-BAR`
  （`files.lisp` / `mode.lisp` 里那两次调用一并删）。**保留**切缓冲区要用的 `SHOW-BUFFER` /
  `HIDDEN-VIEW-OF` / `UNIQUE-BUFFER-NAME` / `FRAME:PRESENT-BUFFER` 与「Buffers」菜单表
  （`BUFFERS-TABLE` / `BUFFER-MENU` / `REFRESH-BUFFER-MENU`）。
- **高度算式**：规则是「编辑区可见的像素高度不变」—— 窗口整体矮掉一条标签栏。
  `*WINDOW-HEIGHT*` = 1300（原来是 1300 + `*TAB-BAR-HEIGHT*`）；`*WINDOW-SCROLL-HEIGHT*`
  = window − 2×status（不减标签栏，值仍是 1204 = 1300 − 2×48）；`WINDOWS.LISP` 的
  `PLACE-WINDOWS` 里那笔 Y 偏移删掉（给 0）；`*TAB-BAR-HEIGHT*` 整个删掉
  （`grep -rn "\*tab-bar-height\*"` 为空）。窗口宽度、status/minibuffer 高度都没动。
- **删脚本**：`dev/repl/` 的 `test-tabs.lisp`、`probe-tab-click.lisp`、`probe-tab-layout.lisp`、
  `probe-tab-repaint.lisp`、`probe-multi-tabs.lisp`、`probe-menu-bar.lisp` 一并删
  （最后一个测的就是菜单栏/标签栏那套）；`dev/repl/climacs-tools.lisp` 里只为它们服务的
  `FIND-TAB-BAR` 删掉（`PUSH-KEY` / `PUSH-BUTTON` 注释里拿标签栏举例的地方改成聊天面板）。
- **三个真窗口脚本显式开编辑区**：`test-split-layout.lisp` / `test-modes.lisp` /
  `test-multi-window.lisp` 在 `START-CLIMACS`（或 `MAKE-CLIMACS-FRAME`）之后补
  `SET-EDITOR-VISIBLE` —— 开窗默认只留聊天面板（Trae solo），那时编辑键到不了编辑缓冲区、
  `BUFFER-SUMMARY` 读的是输入框；这些脚本说的都是编辑区的事。
- **后果与文档**：顶部标签栏去掉之后，切缓冲区只能走键盘 —— `C-x b`（TAB 补全、空输入回
  上一个缓冲区）、`C-TAB` / `C-S-TAB` 换下一个/上一个、`C-M-N` 新建、`C-M-W` 关闭、
  `C-x C-f` / `C-M-O` 打开。README、`dev/README.md` 与本文件 §2 表都写清了这一点。
- **验证**（`SDL_VIDEODRIVER=offscreen`）：
  * `dev/repl/probe-chat-panel.lisp` **92/92**（0 失败）。缓冲名那条 mode line 就是它在看的
    那行，本来就在底部，没动它。
  * `dev/repl/test-modes.lisp` **66/66**。
  * `dev/repl/test-multi-window.lisp` **9/11**：红的两项是「屏幕上有几个 climacs 窗口」——
    `offscreen` 后端不建 X 窗口，`xwininfo` 数到 0，这两项在这个驱动下必然红（不是这次改的）。
  * `dev/repl/test-split-layout.lisp` **12/18**：分区本身落点对（左右分 `(572 0 496 1192)` +
    `(1092 0 496 1192)`、上下分上边 29 底 1192、收成一块回基线），红的 6 条是「基线与分区后
    逐项相等」；**改动前后一模一样**（改动前用同一套脚手架跑过，也是 18 项 6 红）。根因不在
    标签栏：`DEFINE-APPLICATION-FRAME` 里 `:MENU-BAR` 的**缺省值是 T**
    （`define-application-frame.lisp` 的 `(menu-bar t menu-bar-p)`），所以 2026-10-07 那次
    「去掉菜单栏」只删了 `(:menu-bar buffer-menu)` 一项，McCLIM 又照默认造了一条 **1600×29**
    的 `HMENU-PANE`，`REFRESH-BUFFER-MENU` 把「Buffers」那一套填进去（8 条），它第一次命令
    之后才长出 29 像素 —— 基线量在它长出来之前，于是和分区后差 29。**这条缺陷是既有的，
    本次没顺手修**：实测给 `(:menu-bar nil)` 之后左右分会两块完全重叠（布局引擎重画时又把
    分组摆了一遍），要连布局一起处理，另开一件。
  * `dev/audits/check-chat.lisp` **63 项 0 失败**（确认没被连带弄坏）。
  * `python3 tools/check-style.py` **137 个 .lisp 文件 0 问题**（临时脚手架用 `.e2e-*.lisp`，
    跑完删掉；顺手清掉两个遗留的未跟踪临时脚本 `dev/audits/.dump-cmd-args.lisp` 与
    `dev/repl/.probe-mx-diag.lisp` —— 后一个在时计数是 138，删干净才是常态的 137）。
  * `EIKONAL_RUN=0 ./run.sh` → `BUILD-OK` + `CORE-IS-LANGUAGE-NEUTRAL`。
- **没验到的**：
  * **真窗口/真显示器上没看过**：所有断言都在 `SDL_VIDEODRIVER=offscreen` 下跑，没在真 X 上
    开窗、没截新图（改的是顶栏少一条，画面靠合成事件与几何量，没有肉眼确认）。
  * 真鼠标/真键盘没按过（标签栏那套点击已经删掉，现在顶栏没有可点的东西）。
  * `test-split-layout` 那 6 条红项只解释、没修（菜单栏那件要单独做）；菜单栏的发现
    （`:menu-bar` 默认 T）没有改代码，只记在注释与文档里。

### 2026-10-09（输入框上下键翻历史：像 bash 那样）

用户要：AI 聊天输入框里，上/下方向键像 bash 那样翻历史输入。

- **语言中立那一半放在 `code/chat/`（新文件 `history.lisp`，无窗可审计）**：历史 = 这条
  会话里 **role 为 `:user`** 的消息正文，最旧在前（助手回答、思考、工具调用/结果都不算）；
  因为会话落盘，历史自然跨编辑器重启保留。翻的状态放在 `CHAT-HISTORY-CURSOR` 上：一个
  **工作副本**（`simple-vector`）、当前在第几条（NIL = 还在 draft）、以及 draft 文本。
  `CHAT-HISTORY-PREVIOUS` / `CHAT-HISTORY-NEXT` 各返回两个值「该显示的新文本」与「有没有
  变化」（没变化就给 NIL，界面什么都不做），语义与 readline 一致：从 draft 按上先把它记成
  draft、再跳到最新；逐条往前到最旧停住；按下逐条回来、过了最新那条恢复 draft（一字不改）；
  **翻之前那一行若改过就写回工作副本**（翻回去还看得见），会话里真正的用户消息一字不动；
  空历史什么都不做。`CHAT-HISTORY-RESET` 是复位入口（发送成功、换会话时调）。
- **GUI 那一半在 `code/gui/mcclim-esa/chat.lisp`**：`chat-input-table` 里把 `(:up)` /
  `(:down)` 绑到新命令 `COM-CHAT-HISTORY-PREVIOUS` / `COM-CHAT-HISTORY-NEXT`。那张表继承
  `fundamental-table`，在这里直接绑就**覆盖**了 `motion-table` 那套「按显示行移动」——
  **编辑区一个字没动**（`BASE/MOTION-TABLE.LISP` 不改），`check-keybindings` 与
  `check-soft-wrap` 照旧全绿。命令拿 `frame-chat-session` 与 `frame-chat-input-buffer`，
  问那一层要新文本，变了才把输入框**整个**换掉（照 `chat-input-clear` 的现成写法：清空后
  用 `EDIT:INSERT-ITEMS` 插整段，光标自然落在**行尾**）。游标按输入框缓冲区存在一个 EQ
  哈希里；`chat-input-send` 成功那条路与 `show-chat-session` **换了会话**时复位（还是同
  一条会话不动，免得用户正在翻时被重画清掉）。
- **顺手**：`code/chat/eikonal.chat.asd` 的 components 加 `history`（排在 `chat` 之后）；
  `code/chat/packages.lisp` 导出历史条目、游标与其访问器、两个翻页接口与复位。
- **验证**：
  * 新审计 `dev/audits/check-chat-history.lisp` **43 项 0 失败**（只挑用户消息、顺序最旧
    在前；从 draft 按上到最新、到最旧停住不再变、按下逐条回来、过了最新恢复 draft；翻之前
    改过的那行写回工作副本而**会话里那条用户消息没被改**；draft 写一半翻上去再翻回来一字
    不改；空历史、只有一条的边界；发送后复位（含翻到一半的位置）、换会话不串历史；多行
    条目原样保留）。
  * 真窗口探针 `dev/repl/probe-chat-panel.lisp`（`SDL_VIDEODRIVER=offscreen`）80 → **92/92**：
    加了 12 项 —— C-M-R 进输入框、真发「第一条」「第二条」、按上给最新、再按上给前一条、
    按下回来、再按下恢复 draft（空）、翻出来接着打字接在行尾、改过的工作副本翻走再翻回来
    还看得见、会话里那条用户消息条数与正文都没变、draft 写一半翻上去再翻回来内容还在。
  * 回归：`check-keybindings` 0 失败（`motion-table` 的 `(:up)` 仍绑
    `com-previous-display-line`）、`check-soft-wrap` 0 失败、`check-chat` 63、
    `check-chat-store` 25、`check-chat-stall` 16 全 0 失败；其余二十一套审计
    （`check-chat-questions` 28、`check-chat-harness` 19、`check-chat-reasoning` 15、
    `check-chat-status` 16、`check-chat-stream` 10 等）也全部 0 失败。
  * `python3 tools/check-style.py` **143 个 .lisp 文件 0 问题**；`EIKONAL_RUN=0 ./run.sh`
    → `BUILD-OK`。
  * **没验到的**：真键盘上的箭头键（探针合成的是与 SDL2 后端同形状的键名事件
    `:up`/`:down`，但「真键盘 → SDL2 → 命令表」那一段仍只在代码里，没在真设备上按过）；
    跨标签页换会话的串历史只在无窗审计里验（探针只在一条会话里翻，没有真切标签）；会话
    落盘之后**重启编辑器再按上**只在无窗审计里验了历史条目那一层，没在真窗口里重启一遍。

### 2026-10-09（会话落盘 + 回合停滞看门狗）

用户要两件事：对话要**活过编辑器重启**（存到 `~/.eikonal.d/`，下次打开接着聊），以及回合
卡住时能**留下现场**（这个移植版的 dsh 没有 idle watchdog，一次卡住的请求或工具调用没有
上限）。

- **会话落盘（新文件 `code/chat/store.lisp`）**：把 `(ALL-CHAT-SESSIONS)` 写成一个 Lisp
  可读的 plist —— `(:version 1 :sessions ((:anchor … :backend … :state … :turn-duration …
  :turn-usage … :messages ((:role … :text … :kind … :error-p …) …)) …))`。用 `prin1` 写、
  `*read-eval*` 绑 NIL 读，消息里的换行 / 引号 / 中文 / 制表符 / 反斜杠 round-trip 一字不差；
  写入端另外把 `*print-length*` / `*print-level*` 绑成 NIL（宿主的 config.lisp 若设过它们，
  `prin1` 会把列表截成 `...`，读回来是个合法符号 —— 表现是静默丢消息）。
- **状态目录**：`EIKONAL_STATE_DIR` 非空就用它，否则 `~/.eikonal.d/`。**注意本机的
  `~/.eikonal.d` 是个符号链接 → `~/Nutstore/.eikonal.d`：`chats.lisp` 会被坚果云同步到
  云端，而它是频繁整体重写的** —— 这也正是「原子替换」在这儿尤其要紧的原因（同步客户端
  不该看到半截文件）。
- **写入是原子的**：先写同目录临时文件，再 `uiop:rename-file-overwriting-target` 覆盖；
  一把 `bt` 锁把并发写串起来（流式回合里轮询线程会频繁触发保存）；**没有任何已登记会话时
  什么都不做**（绝不用一个空文件把用户已有的 `chats.lisp` 覆盖掉）；出错只 warning、不冒泡。
  触发点：`CHAT-APPEND` 之后（**0.5 秒节流**，期间只标脏）、`CHAT-BEGIN-TURN` 之后、
  `CHAT-FINISH-TURN` 收尾（状态回 `:idle` 之后）、`SHUTDOWN-CHAT` **最前面** —— 正在跑的
  回合因此以 `:running` 落盘。读的时候用一个「正在读」标志挡住保存：否则第一条恢复完就
  落盘，会把文件里还没读到的会话覆盖掉。
- **恢复（`CHAT-STORE-LOAD`）**：GUI 的 `CLIMACS` 在 `LOAD-INIT-FILE` 之后、造 frame 之前
  调一次（那时 dsh 已加载，`DEFAULT-CHAT-BACKEND` 才是 dsh）。**幂等**（一个进程只真读
  一次）；后端按记录里的名字找回，那个后端没加载就退回默认后端；`:state` 是 `:running`
  的恢复成 `:idle` 并补一条「上一次回合在编辑器退出时被打断，没有跑完」的 `:error` 消息，
  `turn-duration` / `turn-usage` 一并恢复（面板底下那行还有上一回合的数字）。**不恢复
  `%last-context`**：新进程里模型侧上下文是空的，下一次该重新附上当前页面。
- **回合停滞看门狗（新文件 `code/chat/watchdog.lisp`）**：`CHAT-FINISH-TURN` 起回合时起一条
  守护线程，拿「这一回合产出的消息条数」当进度（包在 `on-message` 外面一层；**看门狗自己
  写的那条说明不走这一层**，否则同一次停滞会被它自己清掉标记、反复 dump）。每 1 秒看一次，
  连着 `*chat-turn-stall-seconds*`（默认 300）秒不动就：**(A)** 往会话追加一条 `:error`
  说明（「可能卡在某个工具调用或请求上」，措辞是**可能**不是断言；带上 dump 路径），走
  `CHAT-FINISH-TURN` 包好的那个 `on-message`（界面重画与落盘都走到）；**(B)** 把跑这一回合
  那个线程的栈 dump 到状态目录的 `turn-stall-<时间戳>.log`。打栈用
  `sb-thread:interrupt-thread` + `sb-debug:print-backtrace`，配一个「跑完了」标志加有限
  等待，确认写完再关文件。同一段停滞只 dump 一次，进度恢复后再停滞可以再 dump；回合收尾
  `chat-watchdog-stop` 置标志 + `bt:join-thread`，不留线程在进程里。任何一步出错都只
  `ignore-errors`。**先 dump 再写说明**：拿不到栈时说明里就写「没能拿到」，不假装知道。
  **为什么阈值默认给 300 秒**：一次 `./run.sh` 构建本来就会长时间不吐消息，阈值再小会天天
  误报。
- **顺手**：`code/chat/eikonal.chat.asd` 加 `bordeaux-threads` 依赖与两个新组件；
  `code/chat/packages.lisp` 导出状态目录 / 落盘 / 恢复 / 停滞阈值；`chat.lisp` 里
  `CHAT-APPEND` / `CHAT-BEGIN-TURN` / `CHAT-FINISH-TURN` / `SHUTDOWN-CHAT` 接上落盘，
  `CHAT-FINISH-TURN` 接上看门狗（用 `(declaim (ftype …))` 先说一声，和 GUI 的
  `MAKE-CHAT-RACK` 一个做法，免得编译 `chat.lisp` 时报「没这个函数」）。
- **隔离真实状态目录**：`check-chat`、两个新审计、`probe-chat-panel` 与两个
  `check-live-chat-harness*` 都把 `EIKONAL_STATE_DIR` 指到 `/tmp/…` —— 否则它们真登记会话，
  会往用户真实的 `~/.eikonal.d/chats.lisp`（坚果云同步目录）里塞假会话。`dev/bootstrap.lisp`
  是审计**与真编辑器共用**的前置，所以不动它。
- 验证：
  * 新审计 `dev/audits/check-chat-store.lisp` **25 项 0 失败**（状态目录与文件名、消息/锚点/
    用量 round-trip 一字不差、`*PRINT-LENGTH*` 截断陷阱、没登记的会话不写、没有已登记会话
    时不覆盖已有文件、`:running` 存下来恢复成 `:idle` 并多出一条「被打断」说明、读取幂等、
    文件不在不报错）。
  * 新审计 `dev/audits/check-chat-stall.lisp` **16 项 0 失败**（睡 6 秒的假后端 + 阈值 1 秒：
    面板侧拿到说明、说明是 `:error`、写了「没有任何新进展」与 dump 路径、dump 文件里认得出
    `SLEEP` 帧、开头写了锚点、同一段停滞只有一个文件、一直有新消息就不 dump、同步路径也
    追加进会话、回合结束后看门狗线程退出）。
  * 原有 `check-chat` 63、`check-chat-stream` 10、`check-chat-reasoning` 15、
    `check-chat-status` 16、`check-chat-questions` 28、`check-chat-harness` 19 **全 0 失败**。
  * `python3 tools/check-style.py` **141 个 .lisp 文件 0 问题**；`EIKONAL_RUN=0 ./run.sh`
    → `BUILD-OK` / `CORE-IS-LANGUAGE-NEUTRAL` / `CHAT-BACKEND-LOADED: dsh (STANDARD)`。
  * 真窗口探针 `dev/repl/probe-chat-panel.lisp`（`SDL_VIDEODRIVER=offscreen`）**80/80**。
  * **没验到的**：真窗口里看门狗会不会误报（那要真跑一次卡住的模型回合；审计验的是阈值
    与报的机制）；`chats.lisp` 被坚果云真同步之后的行为；GUI 启动恢复只在探针里间接碰到
    （无窗审计验的是 `CHAT-STORE-LOAD` 本身）。

### 2026-10-09（上下方向键：绑到按**显示行**移动，左右之外那半截接上了）

用户报「上下键依然没有绑定」—— 在编辑区或聊天输入框里按 ↑ / ↓，迷你缓冲回一句
`... is not bound`。2026-10-08 之十一补左右时**故意留了上下**：上下要按显示行走，而当时
软换行还没做。现在软换行（见 `dev/audits/check-soft-wrap.lisp`）已经在了，把这半截接上。

- **根因与左右同源**：SDL2 后端的箭头键只有**键名** `:UP` / `:DOWN`、没有字符，命令表里
  一条裸上下都没绑，于是掉进 `COMMAND-FOR-UNBOUND-GESTURES` →「is not bound」。写成
  `(#\Up)` 那种字符手势也匹配不上。
- **不能简单镜像 C-p / C-n**：那两条走 `edit:line` 单位、按**缓冲区行**跳，而软换行把一行
  画成好几个显示行 —— 逻辑行一跳会把中间那几个折行整个跳过去。修法是按**显示行**挪：
  `DISPLAY-ROW-NEIGHBOR` 先用 `VIEW-POSITION-PIXELS` 问光标在哪（得到窗格坐标里的 x、相对
  行顶的 y，以及该显示行的 ascent/descent），把 y 加/减**这一显示行的高**，再用
  `VIEW-POSITION-AT-PIXEL` 问那个像素落在哪个（行, 列）—— 和鼠标命中测试走同一套几何。
  往下时「行顶 + 行高」正好是下一显示行的行顶；往上减 1 像素，免得正好落在边界上又回到
  自己那一行。命令是 `(:down)` → `com-next-display-line`、`(:up)` →
  `com-previous-display-line`，多光标逐个按各自位置挪；挪完顺手把 site 的 preferred
  column 设成新列 —— 这条移动没走 `PERFORM`，不设的话之后的 C-n / C-p 会跳回箭头之前
  的旧列。
- **一处顺带**：光标 x 走进下一显示行/下一缓冲区行时，若那边更短就落到行尾（和鼠标、和
  C-p/C-n 的「列被截到行尾」一致）—— 不做 Emacs 那种跨多次按键的 goal column。
- 验证：
  * `dev/audits/check-keybindings.lisp` 新加两条断言，`:up` / `:down` 都绑到显示行命令，
    `@@@ 失败数 = 0`（左右两条仍在）。
  * `dev/audits/check-soft-wrap.lisp` 新增 6 项断言，直接盯 `DISPLAY-ROW-NEIGHBOR`：
    20 字符折成 `(0 . 12) (12 . 20)` 两行后，`(0,0)` 下移 = `(0,12)`、`(0,12)` 上移 =
    `(0,0)`、行内 `(0,5)` 下移 = `(0,17)`（保留列）、`(0,19)` 下移落到下一缓冲区行
    `(1,4)`、顶上 `(0,0)` 上移不动、末尾下移不动；`@@@ 失败数 = 0`（共 18 项）。
  * `EIKONAL_RUN=0 ./run.sh` → `BUILD-OK` / `CORE-IS-LANGUAGE-NEUTRAL` /
    `CHAT-BACKEND-LOADED: dsh (STANDARD)`；`tools/check-style.py` 140 个文件 0 问题。

### 2026-10-09（思考框点不中：区间不该靠文本光标）

用户报「思考框点击不展开」。这是 2026-10-08 之十二那个略缩框的真 bug；
`probe-chat-panel` 原来那条「点一下展开」没抓到，因为它是在**编辑区可见**（窄面板）
下测的 —— 折行把症状盖住了。

- **根因一：区间记成了零高度。** `CHAT-DRAW-REASONING` 原来靠「画框前后各读一次
  `STREAM-CURSOR-POSITION`」记区间，并以为先 `FINISH-OUTPUT` 就稳。真窗口的重画路上不稳：
  `STREAM-FINISH-OUTPUT` 有个 `:AROUND` 方法，`*CHANGING-STREAM*` 非 NIL 时把整件事
  **压后**（`FINISH-OUTPUT` 实际成了空操作），文本输出记录因此不收，光标读到的还是画框
  之前那个 y —— 实测两个框都记成同一个 `(177 177)`，任何点击都撞不中。换成
  `STREAM-CLOSE-TEXT-OUTPUT-RECORD` 直接收也不行（见根因二）。
- **根因二：框记录不推进光标。** `SURROUNDING-OUTPUT-WITH-BORDER` 把框插进当前文本记录
  之后，文本光标**不往下走**。满幅面板（开窗默认）里后果很直观：两个框画在**同一行**上、
  后一个接着前一个的 x，后面的正文也跟着排到框右边；窄面板里因为折行到下一行，看起来
  「正常」，区间也成了正的（123 像素 = 折行后的高度），把根因一掩盖了。
- **修法**（`code/gui/mcclim-esa/chat.lisp`）：画完框先 `STREAM-CLOSE-TEXT-OUTPUT-RECORD`
  把记录收掉（收掉之后框记录才被摆进流坐标，`BOUNDING-RECTANGLE*` 才是流坐标；在那之前
  读到的是它自己的局部坐标，从负值起算），**直接取框记录的外接矩形 y1/y2 当点击区间**，
  再把光标显式设到框下沿（`(SETF (STREAM-CURSOR-POSITION PANE) (VALUES cx y2))`）——
  后面的内容（下一个框、正文）才会排在框下面。这样区间和光标都从**同一条输出记录**来，
  不再依赖文本光标。
- **验证**：
  * 活窗口探针 `probe-chat-panel` 加一组**满幅面板**检查（开窗默认的构型，也是原来唯一
    漏掉的构型）：区间都非零、两个框纵向不相交、点一下能展开；原来那条「两个框不重叠」
    也收紧成「高度为正、后一个 y 严格大于前一个的下沿」。
  * 顺手修掉探针自己的一个坐标 bug：本地 `CLICK-PANE` 把**窗格坐标**当**原生坐标**传，
    等于多减了一次窗格在窗口里的原点 —— 老的「一个略缩框 123 像素高」把这个错误盖住了；
    现在先 `TRANSFORM-POSITION` 正算成原生坐标再传。
  * 用 XTEST（`dev/repl/x-test-input.py` 那一套，服务器层真事件）在**独立窗口**上真点了一下：
    修前 `HANDLE-EVENT` 收到的 y 是 808（区间零高度，点不中），修后收到 308（区间 282..333）
    并真的展开了 —— 这补上了 `probe-chat-panel` 的合成事件测不到的那一层。

### 2026-10-08 之十三（面板最下面那行：回合跑着是耗时，跑完是 token 用量与总时间）

用户要「AI 框最下面显示 deep diving 的时间；结束之后显示 token 使用量和总时间」。

- **模型层**（`code/chat/chat.lisp`）：会话多三个槽 —— 回合起始时钟、上一回合的总秒数、
  上一回合的 token 用量。`CHAT-SESSION-TURN-ELAPSED` 读前两个：正在跑就是「到现在」，
  跑完就是总秒数，一次都没跑过给 NIL。`CHAT-BEGIN-TURN` 立时钟并清掉上一回合的数字
  （面板于是从零开始走），`CHAT-FINISH-TURN` 在 `unwind-protect` 的收尾处记总秒数 ——
  **失败的回合也记**。
- **用量从哪来**（`code/chat/harness/dsh.lisp`）：dsh 的 token-meter 有现成的
  `DERIVE-TURN-TOKEN-USAGE`（拿一个回合自己的事件折算精确用量）。后端在回合前后各记一次
  事件条数，收尾时把那一段切出来喂给它，结果记到会话上。**切出来要从 `turn/start` 起算**：
  那一段开头还夹着回合之外的事件（实测有 `agent/inbox/spliced`），token-meter 见到
  「回合开始之前就有事件」直接判不成立、整笔账不给 —— 第一次跑就是 NIL，把事件打出来才
  看出来。模型没报用量时它照样给 NIL，那行就只写用时、不假装知道。
- **界面层**（`code/gui/mcclim-esa/chat.lisp`）：对话区与输入框之间多了一块一行的
  `chat-status-pane`（不进 scroller，永远在输入框上面那一行），显示函数画
  `CHAT-STATUS-TEXT`（纯函数：没跑过空串 / 跑着「思考中…… N 秒」/ 跑完「用量，用时」）。
  回合期间另起一口「钟」，每 `+CHAT-CLOCK-INTERVAL+`（0.5 秒）请 frame 线程**只重画那一行**
  （不是整段对话），回合一结束自己停、补最后一拍 —— 模型想事儿几十秒不吐字时，那行时间
  才是走的。
- **顺手修了一处旧账**：`dev/audits/check-chat.lisp` 的假后端方法没写 `&key on-message`，
  而实时投影（之九）给 `CHAT-BACKEND-SEND` 加了这个关键字参数之后，两者**不再同余**，
  SBCL 加载那份审计时当场报错 —— 也就是它从那以后一直没跑成。补上 `&key` 后 **63 项 0 失败**。
- **「思考中……」只在最下面那一行说**：对话区顶上原来还会写一句「（回合进行中……）」，
  同一件事在两处各说一遍 —— 用户要的是「那些信息都显示在输出页面最下方」，删掉了。探针
  为此加 2 项（66 → **68**）：把会话临时摆成「跑着」的样子刷一次，那行写「思考中…… N 秒」
  而且真画在底下（截图里就是 `思考中…… 0.1 秒`）。
- 验证：新审计 `dev/audits/check-chat-status.lisp` **16 项 0 失败**（两种写法、那行文字、
  开回合立时钟并清旧数字、收尾记秒数、后端不报用量就只写用时、失败的回合也收尾）；
  `check-chat-harness.lisp` 加 2 项（17 → **19**）：回合的用量真记到了会话上（用一条**完整**的
  用量样本 —— 不完整的样本 token-meter 不给账，夹具那条注释写明了）、耗时也有。活窗口探针
  `dev/repl/probe-chat-panel.lisp` 加 4 项（62 → **66**）：那行是块真窗格、位置在对话区
  下面输入框上面、跑完写着用时、真画出了字（截图里就是 `用时 0.0 秒` 那一行）。`./run.sh`
  → `BUILD-OK`／`CORE-IS-LANGUAGE-NEUTRAL`／`CHAT-BACKEND-LOADED: dsh (STANDARD)`；
  `check-style.py` 140 个文件 0 问题。

> **同日续（应要求「那些信息都显示在输出页面最下方，思考中……也一样」→「是输出框（上面的
> 面板）的最下方」）**：把对话区顶上那句「（回合进行中……）」删了 —— 同一件事只在**输出框
> （上面那块对话区）的最下面那一行**说。为此把对话区 scroller 的**横向滚动条关掉**
> （`:scroll-bar :vertical`）：对话是折行的，不需要横条，而那条 12 像素的横条正好卡在
> 对话区与状态行之间，看着像两截、状态行倒像输入框的头。现在「对话 + 状态」是同一块白区，
> 输入框在下面另起一块（它的滚动条那一列有自己的边界）。探针再加 2 项（66 → **68**）：
> 会话临时摆成「跑着」，那行写「思考中…… N 秒」且真画在最底下；又加 1 项**紧贴检查**
> （状态行的顶 = 对话区 **viewport** 的底，中间不许有横条或缝），共 **69/69**。
>
> 顺带记一个坑：**别在 `CHAT-STATUS-PANE` 的显示函数里 `DRAW-RECTANGLE*`**。试过用它画一条
> 分隔线（想让状态行与输入框分开），结果 `C-x e` 那次布局不生效 —— 编辑区收不回来、面板
> 一直铺满整幅，而画面里一个错都不报（`place-windows` 之后的 `redisplay-frame-panes` 里
> 出的错被吞了）。改成只写字、靠位置表达，就正常了。
>
> **又把那条线加回来（用户要「输入框上面一条看得见的分隔线」）**：这回它是**一块两像素高的
> 灰条窗格**（`CHAT-SEPARATOR-PANE`，夹在状态行与输入框之间），由 McCLIM 自己刷背景 ——
> 不碰任何显示函数，上面那个坑照旧绕开。探针再加 3 项（69 → **72**）：那是一条真窗格、
> 位置夹在状态行与输入框之间、整条线在画面里真有颜色（有色像素占比 1.00）。
>
> 顺手修了那条**紧贴检查**量错的地方：原来量的是 `scroller` 的底 —— 横滚动条是 scroller
> **内部**的子窗格，卡在 viewport 与 scroller 下缘之间，只把 viewport 往上压 12 像素，
> scroller 自己的矩形下缘一动不动；于是「量 scroller」有没有横条都贴齐，那条断言**恒真、
> 白测**。改成量 `viewport` 的底（横条在时 viewport 会短 12 像素，断言就真能红）。

### 2026-10-08 之十四（输出内容画两遍：跨线程重画撞在一起）

用户报「现在输出的内容都输出了两次」。查下来**模型侧与消息表都没问题**：拿真模型（脚本化
adapter 与真 deepseek 各跑一遍，多步回合带工具调用）验过，`ON-MESSAGE` 交出来的条数 +
返回值 = 会话里的条数，每条恰好一次；用量也照记。

问题在**面板重画**：`REFRESH-CHAT-TRANSCRIPT` 是**整段重放**（先把窗格清了，再按会话从头画
一遍），而它会被两个线程同时调 —— 回合线程在收尾时直接 `REDISPLAY-FRAME-PANE`，命令循环
那一侧同时还在跑排队进来的 `COM-CHAT-REFRESH`。两边各画一份，屏上的对话就成倍。实测
（dev/repl 的探针里那一段）：**四个线程同时刷，输出记录 42 → 168 条、内容高度 2755 →
11011 像素**（同一段对话画了四遍），而且只有等下一次干净的刷新才恢复。

- **修法两层**：①**回合线程改成排队**（新 `QUEUE-CHAT-REFRESH`：`EXECUTE-FRAME-COMMAND`
  跨线程只是排队，由命令循环接走）——这正是 NOTE-CHAT-MESSAGE-LIVE 一直写着的规矩，收尾
  那两行直接调是漏网的；②面板重画**上一把每窗口一把的锁**（`*CHAT-PANE-LOCKS*`），对话区
  与状态行共用 —— 万一还有谁跨线程调，也只是排队，不会画成几份。
- 验证：探针加 1 项「四个线程同时重画面板，内容还是一份」（17 → **17** 条输出记录；修之前
  同一份代码是 42 → 168），全套 **73/73**；四个聊天审计 63／10／15／16 全 0 失败；
  `check-style.py` 140 个文件 0 问题；`./run.sh` → BUILD-OK。


### 2026-10-08 之十二（思考过程太长：画成略缩框，点一下展开）

用户报「思考过程太长了」。之九 把它做成边跑边画之后，一个回合几十上百行全铺在面板上，
对话本身被挤没了。现在思考一律画成一个**框**：

- **默认略缩**：框里只有一行「思考 ▸ N 行 / M 字（点一下展开）」。N／M 是正文去掉两端
  空白后的行数与字数（`CHAT-REASONING-SUMMARY`）—— 模型常把整段包在一串换行里，不去掉
  的话一个字的思考也会算成三行。
- **点框展开 / 收起**：状态按**消息对象**记（`*CHAT-EXPANDED-REASONING*`，EQ 哈希），
  所以同一条会话里可以只展开你关心的那几段；后长出来的思考不会继承前面那条的状态。
- **`C-x t` 全部展开 / 全部收起**：只要还有收着的就全展开，否则全收起，不留半开半合。
- **点得中**靠显示时记下的纵向区间：画每个框前后各读一次文本光标，得到 `(message y1 y2)`；
  `HANDLE-EVENT` 拿点击的 y 去撞这些区间 —— 与标签栏同一套做法（那里的区间是横的）。
- **踩到的两个坑**（都是真窗口探针照出来的）：
  1. **必须先 `FINISH-OUTPUT` 再读光标**。`SURROUNDING-OUTPUT-WITH-BORDER` 是把正文记进
     一个记录、再把它插回流里；插入之后挂着的文本输出记录还没收，`STREAM-CURSOR-POSITION`
     读到的还是插之前那个 y —— 实测两块框都记成同一个区间、点了不动，框的区间是零高度。
  2. **别拿那个宏返回的记录的外接矩形当区间**。那矩形是**记录自己坐标空间**里的（两块框
     都从同一个负 y 起算），也不是流坐标。
- 验证：新审计 `dev/audits/check-chat-reasoning.lisp` **15 项 0 失败**（略缩说法、默认略缩、
  逐条翻、全部展开 / 收起、只有思考消息参与、状态不跟位置跑）；活窗口探针
  `dev/repl/probe-chat-panel.lisp` 加 6 项（56 → **62/62**，`SDL_VIDEODRIVER=offscreen`）：
  默认略缩、两个框的位置都记下来了、两框不重叠（框画完光标真的往下走）、点一下展开、
  展开后框变高（123 → 252 像素）、再点收回。`./run.sh` → `BUILD-OK`／
  `CORE-IS-LANGUAGE-NEUTRAL`／`CHAT-BACKEND-LOADED: dsh (STANDARD)`；`check-style.py`
  139 个文件 0 问题。

### 2026-10-08 之十一（左右方向键：绑到按 item 移动，之前一直报 "is not bound"）

用户报「把左右按键实现了，之前一直是 ubound」——在编辑区/聊天输入框里按 ← / →，迷你缓冲
回一句 `... is not bound`。

- **根因不是「没这条命令」，而是「键名与手势写法对不上」**：SDL2 后端的箭头键不在那张
  `*KEY-NAME->CHARACTER*` 里（那张表只补 `Return` / `Backspace` / `Tab` / `Delete`），
  所以事件只有**键名** `:LEFT` / `:RIGHT`、没有字符；命令表里原先只有 transform-table 那
  两条**带修饰**的 `(:left :control)` / `(:right :control)`（eject/absorb），裸箭头一条都
  没绑，于是掉进 `COMMAND-FOR-UNBOUND-GESTURES` → `UNBOUND-GESTURE-SEQUENCE` →「is not
  bound」。写成 `(#\Left)` 那种字符手势也救不了：事件与它根本匹配不上。
- **修法**：在 `motion-table` 补两条 `bind-key`，`(:right)` → `com-forward-item`、
  `(:left)` → `com-backward-item`（就是 `C-f` / `C-b` 那两条，单位同为 `edit:item`）。
  编辑区用的 `fundamental-table` 与聊天输入框的 `chat-input-table` 都继承 motion-table，
  所以两处一起生效。
- **只做左右、不做上下**：上下要按**显示行**（折行）移动，是 §7 第 2 条里的缺口；现在按
  逻辑行上下跳反而更糟，等折行那条做完再一起配。
- 验证：`dev/audits/check-keybindings.lisp` dump 出 `left → COM-BACKWARD-ITEM`、
  `right → COM-FORWARD-ITEM`；该审计新加两条断言（`@@@ 通过 方向键 :left/:right …`，
  `@@@ 失败数 = 0`），绑丢了就会红。`tools/check-style.py` 135 个文件 0 问题。

### 2026-10-08 之十（配置迁到 `~/.eikonal.d/config.lisp`；默认启动参数写进 `run.sh`）

两件事凑在一起：面板里那个 agent 把用户要的「配置收进 `~/.eikonal.d`」做完了（未提交），
用户又要「eikonal 默认启动参数直接写进 `run.sh`」。

- **配置目录**：初始化文件的首选路径从 `~/.eikonalrc` 改成 **`~/.eikonal.d/config.lisp`**
  （`~/.eikonal.d` 软链到 `~/Nutstore/.eikonal.d`，`config.lisp` 指到那份真文件）；
  旧的 `~/.eikonalrc`、更旧的 XDG `~/.config/eikonal/init.lisp` **依次兜底**。本机那份
  已经从 `~/Nutstore/.eikonalrc` 迁到 `~/Nutstore/.eikonal.d/config.lisp`（`~/.eikonalrc`
  已不在）。
- **`run.sh` 的默认启动参数**：`EIKONAL_RUN=1`、`EIKONAL_CHAT=1`、
  `EIKONAL_CHAT_PROFILE=standard` 用 `: "${VAR:=默认}"` 写在 `run.sh` 开头并 export ——
  于是**直接跑 `./run.sh` 就是「开窗 + dsh 标准档」**，而 `EIKONAL_RUN=0`（只构建）、
  `EIKONAL_CHAT=0`（不加载后端）、`EIKONAL_CHAT_PROFILE=minimal` 这些覆盖照常生效
  （`:=` 只在「没给」或「给了空」时才填 ✓）。要改默认值就改那三行。
- 验证：`./run.sh` 不带任何环境变量**真的开出了窗口**（这是默认值生效的直接证据）；
  `EIKONAL_RUN=0 ./run.sh` → `BUILD-OK` + `CHAT-BACKEND-LOADED: dsh (STANDARD)` 且**不开窗**
  （屏幕上没有多出窗口）；`EIKONAL_CHAT=0` → 不打那行；`EIKONAL_CHAT_PROFILE=minimal` →
  `dsh (MINIMAL)`；`check-init-file` 审计 **11 项 0 失败**（首选/两处兜底/run.sh 不再 source
  ✓）；另外拿本机真文件跑了一遍：首选路径 = `~/.eikonal.d/config.lisp`，实际读了
  `~/Nutstore/.eikonal.d/config.lisp`，读之前 KEY=无 → 读之后 KEY=有（35 字符）、
  MODE=`danger-full-access`；`check-style.py` 135 个文件 0 问题。
- **（2026-10-08 补）上面那条「`EIKONAL_RUN=0` 且不开窗」当时并不成立。** `run.lisp` 用的是
  `(unless (uiop:getenv "EIKONAL_RUN") …)` —— 它看的是「设没设」，而 `"0"` 也是非空字符串，
  所以 `EIKONAL_RUN=0` 照样走到开窗那一支（实测：SDL2 循环启动、窗口出现在 `DISPLAY=:0`）。
  现在改成**只有等于 `"1"` 才开窗**，其余任何值（含 `0`）只做构建与加载校验。复验：
  `EIKONAL_RUN=0 ./run.sh` → `BUILD-OK`、`CORE-IS-LANGUAGE-NEUTRAL`、
  `CHAT-BACKEND-LOADED: dsh (STANDARD)`，随后打印「set EIKONAL_RUN=1 to launch the
  frame」并退出 0，全程没有窗口。
- **（同日补）默认目录改成工作区根。** 编辑器的「默认目录」就是进程当前目录：没有
  filepath 的缓冲区（scratch 页、聊天输入框）的 AI 锚点取 `(uiop:getcwd)`（`chat.lisp`
  的 `BUFFER-ANCHOR`），`C-x C-f` 的相对路径也从它算（`files.lisp`）。原来它跟着启动时
  所在的目录走 —— 在 `eikonal/` 里跑就是 eikonal 自己。现在 `run.sh` 在 exec 之前
  `cd` 到**本 checkout 的上一级**（本机 `~/.quicklisp/local-projects`，即工作区根），
  要换就设 `EIKONAL_DIRECTORY`。验证：默认 `pwd` = `local-projects`、
  `EIKONAL_DIRECTORY=/tmp` 覆盖生效；镜像内
  `(eikonal.clim.base::buffer-anchor (eikonal.base:make-empty-standard-buffer))` =
  `/home/crf/.quicklisp/local-projects/`；`EIKONAL_RUN=0 ./run.sh` 照常
  `BUILD-OK` + `CHAT-BACKEND-LOADED` 且不开窗。

### 2026-10-08 之九（把思考过程实时刷在面板上：边跑边画，不用等回合结束）

用户要「把思考过程实时的显示出来」。以前面板要等**整个回合跑完**才看到东西 ——
`RUN-TURN` 是同步的，返回时回合已经结束。可是**事件本来就是边跑边记的**：dsh 把
step/assistant/tool 实时追加进会话，只是没人去读（实测：卡住的那一趟里三条 `tool/call`
的时间戳是 14:40:27/29/32，面板却一片空白）。

- 中立层加一个钩子：`CHAT-BACKEND-SEND` / `CHAT-FINISH-TURN` / `CHAT-SEND` 都收
  `:ON-MESSAGE`。**给了它就表示界面想边跑边看**：后端每产出一条消息就立刻交出来，并且
  **只返回没能当场交出去的那些**（通常就是 NIL）—— 交出去的 + 返回的合起来每条恰好一次，
  这是这一圈最容易出错的地方，审计专门盯它。没给就照老样子一次性返回（假后端、脚本化
  审计不受影响）。
  消息**由 CHAT-FINISH-TURN 先记进会话再转给回调**，所以界面那侧只负责重画，不用自己记、
  也不会漏。
- DSH 后端：跑回合的同时另起一个轮询线程（BORDEAUX-THREADS），每 **0.3 秒**把「这一轮新
  长出来的行」用 `TURN-TRANSCRIPT` 读出来交出去，收尾再补一次；轮询只碰一个共享计数、
  且在 `JOIN` 之后才被读，所以不用锁。读会话撞上别人追加消息就跳过这一拍。
- 界面：`SEND-CHAT-MESSAGE` 把 `:ON-MESSAGE` 传下去，回调里排一条 `COM-CHAT-REFRESH`
  （`global-table`，道理同 `COM-ANSWER-USER-QUESTION`：跨线程排队，由 frame 线程的命令循环
  接走）—— 面板于是边跑边重画，而且**不违反上一节那条「只在内容变时重画」**（每次刷新都
  是内容真变了）。
- **粒度说清楚**：dsh 这个移植的传输层没有流式（见它自己的注释：no cancellation and no
  timeout），所以看到的是**按步**实时（一次模型调用/一次工具调用结束就刷新），不是逐字。
- 验证：新审计 `dev/audits/check-chat-stream.lisp` **10 项 0 失败**（边跑边交 / 只返回收尾 /
  面板上每条恰好一次 / 没给 ON-MESSAGE 的老路 / 后端忽略回调 / 行投影只交新的）；真模型
  那边跑了一趟「两次 `sleep 2` + `echo`」的回合：**11.3 秒里 8 条消息边跑边到**，其中
  6 条在回合结束**之前**，返回值 0 条 —— `+3787MS` 思考+工具调用、`+5588MS` 工具结果、
  `+7989MS` 第二步、`+10090MS` 结果、`+11290MS` 最终答复；`BUILD-OK`、风格 135 个文件 0 问题。

### 2026-10-08 之八（迷你缓冲读行：真键盘的手势形状要认全，否则「按回车没反应」）

用户报「选择的时候无法回车」——模型用 `ask_user_question` 问出来、面板上也写了那条
`问题：`，敲了数字按回车却不结束。从会话记录能看出症状：那一问的答案是
`selected: []`、`custom: "111111"` —— 数字**进去了**（读行那条路在跑），前面几次回车被
**吃掉**，最后那次把攒着的一行交上去当成了「自定义答案」。

根因是 `READ-MINIBUFFER-LINE` 只认三种形状里的两种：**字符**（`#\Return` / `#\Newline`）、
`ACTIVATION-GESTURE-P`、和几个写死的键名（`:TAB` / `:BACKTAB`）。真键盘上编辑键的字符是
SDL2 后端照自己的 `*KEY-NAME->CHARACTER*` 补的（只有 `:RETURN` / `:BACKSPACE` / `:TAB` /
`:DELETE` 四格），**小键盘回车之类没有那一格**：那种手势只有键名（`:KP-ENTER`），既不是字
符、`ACTIVATION-GESTURE-P` 也未必认，于是被 `COND` 默默丢掉。合成按键（`PUSH-KEY`）自己
带着 `:KEY-CHARACTER`，所以一直测不出来 —— 这也是为什么 live 检查全绿而真人按不动。

- 新 `GESTURE-CHAR-OR-KEY-NAME`：先把手势规整成「字符或键名关键字」（字符原样；关键字原
  样；**事件对象**取 `KEYBOARD-EVENT-CHARACTER` / `KEYBOARD-EVENT-KEY-NAME`），读行那条
  `COND` 三种形状都判。
- 结束手势放宽到 `#\Return` / `#\Newline` / `:RETURN` / `:NEWLINE` / `:ENTER` / `:KP-ENTER`
  / `:LINEFEED`；退格放宽到 `:BACKSPACE` / `:DELETE`；补全放宽到 `:ISO-LEFT-TAB`。
- 验证：`./run.sh` 的 `BUILD-OK`；`check-style.py` 134 个文件 0 问题。**真键盘那一趟要用户
  在窗口里按**（`dev/repl/x-test-input.py` 那条路要在别人的窗口上按键，不适合代跑）。

### 2026-10-08 之七（`~/.eikonalrc` 变成 Lisp 初始化文件，像 .emacs）

用户在面板里让 agent 做的（「`.eikonalrc` 用 lisp 代码，像 `.emacs` 那样」）。它问清了三个
设计问题、写完代码、把本机那份文件也迁了，窗口一关改动留在工作区；这一条是把它验完、提交。

- 新 `code/gui/mcclim-esa/init-file.lisp`（48 行）：`INIT-FILE-PATHNAME` = `~/.eikonalrc`，
  `LOAD-INIT-FILE` 把它当 Lisp 读（`*PACKAGE*` 绑在 `CL-USER`，所以能写不带包名的 Lisp，
  文件自己的 `(in-package …)` 照常生效），文件不存在给 NIL，**读/跑出错只报到 stderr、
  继续启动**（和 Emacs 对 init file 一样，不把编辑器挡在门外）。老位置
  `~/.config/eikonal/init.lisp` 仍然兜底（只在 `~/.eikonalrc` 不在时才读）。
- `climacs`（GUI.LISP）在造 frame 之前调它；`run.sh` **不再 source** 这个文件（里面是
  Lisp，shell 读不了）—— 凭据改由文件里的 `(setf (uiop:getenv "DEEPSEEK_API_KEY") …)` 设进
  进程环境。dsh 的凭据层把进程环境当最高优先级来源，而凭据是**跑回合时**才读的，所以开窗
  时设也来得及。
- 本机那份 `~/Nutstore/.eikonalrc`（软链到 `~/.eikonalrc`）已迁成 Lisp：两处 `setf getenv`
  （key 与 `DSH_PERMISSION_MODE`），**没有另留 .shell.bak** —— 旧内容只有那两行 export，
  Nutstore 的版本历史里拿得回来。
- 验证：新审计 `dev/audits/check-init-file.lisp` **9 项 0 失败**（路径、文件里的 Lisp 真跑
  了、能设环境变量、`*PACKAGE*` 绑在 CL-USER、文件不存在给 NIL、报错不挡启动、`run.sh`
  不再 source）；另外直接拿**本机那份真文件**跑了一遍：读之前 KEY=无、MODE=NIL，
  `LOAD-INIT-FILE` 读了 `~/Nutstore/.eikonalrc` 之后 KEY=有（35 字符）、
  MODE=`danger-full-access`；`./run.sh` 的 `BUILD-OK`；`check-style.py` 134 个文件 0 问题
  （agent 在 `base/packages.lisp` 里写了中文注释，那是英文注释的文件，提交前改成英文）。

### 2026-10-08 之六（输入卡顿：对话面板不再每个命令都重画）

用户报「输入卡顿很严重」。量出来的数字是：**聊天输入框打一个字 ~1100MS，编辑区也一样**
（`C-x e` 打开编辑区之后仍是 `700~1100MS` 一个字），而真正**插入**那个字只要 5MS —— 慢的是
**重画**。

根因在对话面板窗格的 `:DISPLAY-TIME :COMMAND-LOOP`：McCLIM 那边
`PANE-NEEDS-REDISPLAY` 的值就是这个 `:DISPLAY-TIME`，而 `REDISPLAY-FRAME-PANE`
（frames.lisp）在重画一次后**会把它落回 NIL** —— 除非那个值是 `:COMMAND-LOOP` 或
`:NO-CLEAR`。于是面板**每执行一个命令都重放整段对话**，打字就是每按一个键重放一遍。会话
长到 34 条 / 3190 字（这里多半是汉字，这个 SDL2 软件端口画一个汉字约 0.37MS ⇒ 一次重放
约 1.2S）之后，就变成一键一秒。原来写 `:COMMAND-LOOP` 是短对话时图省事（注释里写着
「清掉再整段重画，省得自己做增量」），没想到会话一长就变成打字延迟。

- **改成 `:DISPLAY-TIME T`（默认值）** + 保留 `:INCREMENTAL-REDISPLAY NIL`：第一遍画出来
  之后就不再自动重画，只在**显式刷新**时画。面板内容变的地方本来就已经都收口在
  `REFRESH-CHAT-TRANSCRIPT` 那一处（回合开始/结束、追加一条消息、切标签、开新对话，
  见 CHAT.LISP 里它的文档字符串），所以这一改不影响正确性；开机首画由第一遍命令循环
  重画负责（实测开机后墨迹 13493，面板有内容）。
- **也试过增量重画（`:INCREMENTAL-REDISPLAY T` + 显示函数里包 `UPDATING-OUTPUT`）**：
  打字确实也变快，但那条「不强制」的路（frames.lisp 里走 `REDISPLAY` 旧记录）**画不出新
  追加的消息** —— 实测追加一条后面板墨迹一点没变（67623 对 67623）。这个端口的增量路径
  靠不住，所以没用它，代码里也把这段实测写进了注释。
- 代价：显式刷新仍是整段重放（内容越多越慢：3190 字约 0.1S，灌到 8.5 万字时 2.7S）。它只
  在面板内容真变了时发生，不再是每个键一次。
- 实测（改后，8.5 万字的会话里）：**聊天输入框打字 2 / 17 / 16MS，编辑区 18MS**；空会话下
  21 / 26MS（原来是 700~1100MS）；开机墨迹正常；`check-live-chat-harness` 里「面板上多出了
  内容（镜像里的深色像素变多）」仍然通过（13387 → 16784）；真的跑一回合 3 秒答完
  （会话记录 13:19:07 → 13:19:10：`:TURN/END (:KIND :COMPLETED)`）。

### 2026-10-08 之五（应用名改成 Eikonal：窗口标题、进程名，以及按名字找窗口的脚本）

用户让面板里的 agent 做「把本 app 名字改成 Eikonal」；它改到「验证构建」那一步时窗口被
关掉，回合随进程一起断了，改动留在工作区。这一条是把它收口、验证、提交。

- `gui.lisp`：frame 加 `(:pretty-name "Eikonal")`（不给的话取 frame 类名 CLIMACS →
  "Climacs"），`CLIMACS` 的 `process-name` 也从 `"Climacs"` 改成 `"Eikonal"`。
- `dev/repl` 四个**按窗口名找窗口**的地方跟着改（`climacs-tools.lisp` 的
  `CLIMACS-WINDOW-IDS`、`close-stray-windows.py`、`test-multi-window.lisp`、
  `x-test-input.py`）：窗口标题变了，脚本不改就找不到窗口，输入测试与关窗工具都会失灵。
- **类名与命令表名不动**（frame 类 `CLIMACS`、`climacs` 命令表、`climacs-init.lisp`
  这些）：那是内部标识，不是给人看的名字。
- 验证：`./run.sh` 的 `BUILD-OK` 与 `CORE-IS-LANGUAGE-NEUTRAL`；窗口真以 "Eikonal" 开出来
  （`xwininfo` 里 `0x… "Eikonal": ("sbcl" "sbcl")`），改过的 `close-stray-windows.py`
  能列到它；`dev/audits` 二十套失败数都是 0；`check-style.py` 132 个文件 0 问题。

### 2026-10-08 之四（模型问人：面板上问、迷你缓冲答；没界面就立刻拒掉）

用户报的是「第二条消息没有回应」。查下来不是没回应：那一回合**卡在 `ask_user_question`
这个工具调用上**。standard 树挂了 `tool-ask-user`（模型可以停下回合问人一句，带选项、可
多选、也能让人自己写一段），dsh 那侧走它自己的 answerer waterfall（事件
`user-questions/request`，按 agent 的 scope 派发）；**eikonal 这边一个 answerer 都没有**，
于是那个调用永远不返回 —— 会话记录停在那条 `tool/call` 上，面板一直等，回合永远不结束。

- **接缝放在中立层**：`eikonal.chat:*user-question-answerer*` —— 一个
  `(REQUEST SESSION &KEY ABORT-P)` 的函数，没装（NIL）就是「这个宿主没有界面」。请求与
  回答的形状照抄 dsh 的约定（写在 CHAT.LISP 那一节的注释里，省得两边漂）。界面**不认识**
  dsh 的中止信号，所以后端把「这一问被没被中止」包成一个谓词传进去（`ABORT-P`）——
  这一层是分层的关键：GUI 里没有一行 dsh 的类型（第一版在 GUI 里直接引了
  `dsh.util.timeout`，读文件时就报 `Package DSH.UTIL.TIMEOUT does not exist`，正好说明
  依赖方向反了）。
- **后端（CODE/CHAT/DSH）挂 answerer**：装树之后在**树的上下文**上挂一个
  `user-questions/request` listener，一棵树一份（waterfall 的准入规则里**没打标签的
  listener 全局准入**，所以按 agent 的 scope 派发也听得到）。有界面就把答案交回；没有
  界面就把请求交回 NEXT，由 waterfall 报它自己的 NO_PROVIDER —— **绝不干等**。界面别的
  错误包成 `user-question-error` 的 `EIKONAL_UI_ERROR`，界面自己的拒绝（用户取消之类）
  原样过。listener 的正文单独抽成 `ANSWER-USER-QUESTION-REQUEST`，审计直接调它。
- **界面（GUI 的 QUESTIONS.LISP）分两个线程**：回合线程在 `ANSWER-USER-QUESTIONS` 里等，
  frame 线程跑 `COM-ANSWER-USER-QUESTION` 读键 —— 键是**整个 frame 共享**的那一串，只有
  命令循环能读（CHAT.LISP 里 READ-MINIBUFFER-LINE 那段注释说过）。交接是「填 frame 的
  USER-QUESTION 槽 → 从回合线程 `EXECUTE-FRAME-COMMAND`（会排队）→ 轮询等答案」，轮询
  同时看答案、取消、中止谓词、窗口还在不在、以及一个一小时的上限。
- **问题整段写进面板**（一条 `:QUESTION`，蓝色「问题：」），答案在迷你缓冲里按编号读：
  `1 3`／`1,3` 是多选、单个数字是单选、越界数字与别的内容都当「自己写的答案」、空输入是
  「什么都不选」。迷你缓冲只有一行，装不下三个选项，所以问题卡片走面板。
- 两个踩到的坑，都写进代码注释了：**① 这条命令必须在 `global-table` 里**。命令循环按
  **焦点窗格**那张表筛命令（聊天输入框是 `chat-input-table`），挂在 `climacs` 表上会被当
  「现在够不着」丢掉 —— 实测命令一直没跑、卡片也没出现。**② 回答里的 `:custom` 只在真有
  自定义答案时才带上**：dsh 的输出 schema 说它是「可选的字符串」，带成 NIL 就是
  `"custom": null`，工具当场拒收（`invalid output: value.answers[0].custom must be a
  string`）；第一版每问都带上，全被拒。
- **验证**：新审计 `dev/audits/check-chat-questions.lisp` **28 项 0 失败**（解析那一行输入
  的十一种情形、卡片与提示两段文字、有界面/没界面/界面拒绝/界面崩了/中止谓词五条路）；
  新窗口检查 `dev/repl/check-live-chat-harness-question.lisp` **9 项 0 失败**（真模型：它问
  「午饭吃什么？面/饭」，用真按键在迷你缓冲里打 `1` 回车，工具结果
  `{"answers":[{"id":"lunch","selected":["面"]}]}`，模型最后回「好，那就吃面。」）；
  `check-chat-harness` 17 项仍 0 失败；风格检查 132 个文件 0 问题。

### 2026-10-08 之三（在 climacs 里拉起 dsh 的 standard 档）

用户的要求就一句：「先在 climacs 拉起 dsh 的标准模式」。标准档的驱动早就接好了（见
2026-10-03 之三/之四），这一轮补的是**让它在这台机器上真能跑起来**的三件事。

- **缺的第三方系统补齐了。** `eikonal.chat.harness` 依赖整棵 `dsh`，而 dsh 的 `util/json`
  直接依赖 `com.inuoe.jzon`、`util/http` 直接依赖 `dexador` —— 本机 quicklisp 里这两个
  （连同依赖树）都不在（只有 45 个系统）。**开发沙盒不让 quicklisp 往 `~/.quicklisp`
  写**（`ensure-installed` 报 `Read-only file system`），所以按**分发版的原始 tarball**
  （版本与 dist 完全一致，不是 git HEAD）解到 `local-projects/_quicklisp-extra/` 下，
  ASDF 的源码树扫描自己就找到了。一共 21 个包：jzon、dexador、usocket、quri、fast-http、
  smart-buffer、chunga、chipz、cl+ssl、cl-base64、cl-cookie、cl-utilities、fast-io、idna、
  local-time、proc-parse、static-vectors、trivial-mimes、xsubseq，以及后来才发现还差的
  两个 —— plump、array-utils（第一轮只按 HTTP 那条闭包算，漏了整棵 dsh 伞；后来用 ASDF
  静态走了一遍整棵树，203 个系统，比一个个试快得多）。正常 shell 里一条
  `(ql:quickload "dexador")` + `(ql:quickload "com.inuoe.jzon")` 就够；
  `_quicklisp-extra/` 只是沙盒里的替代放置，随时可删。
- **`run.sh` 多了 `EIKONAL_CHAT=1` 开关。** 以前要把后端接进窗口，得照 README 手抄两句
  `--eval`（`asdf:load-system` + `climacs`），而那两句会绕过 `dev/bootstrap.lisp` 给 ASDF
  做的重定向与源码树注册。现在 `EIKONAL_CHAT=1 EIKONAL_CHAT_PROFILE=standard
  EIKONAL_RUN=1 ./run.sh` 一条就起来；不带 `EIKONAL_RUN=1` 时它把登记到的档打印出来
  （`=== CHAT-BACKEND-LOADED: dsh (STANDARD) ===`），是「后端装没装起来」最快的检查。
  开关放在 `CORE-IS-LANGUAGE-NEUTRAL` 断言**之后**：核心仍然不依赖它。
  写这一块时又踩到「`run.lisp` 是被 `LOAD` 当**源码**读的」：直接写 `eikonal.chat.harness:…`
  会在**读取期**报「Package EIKONAL.CHAT.DSH does not exist」，改成运行期 `find-symbol`。
- **验证。** `dev/audits/check-chat-harness.lisp` 现在 **17 项 0 失败**（它本来就有一段
  standard 档：显式 `:PROFILE :STANDARD` → 装树 → 跑一个脚本化回合 → 拆干净）；两个档都
  经 `run.sh` 加载成功；真模型那边 standard 档一回合拿到 `4`。最后
  **9 项在真窗口里全过** —— 新脚本 `dev/repl/check-live-chat-harness.lisp`：
  `EIKONAL_CHAT_PROFILE=standard` 起编辑器，往面板输入框打「只回答一个数字：2+2 等于几？」
  按回车，面板那条会话的后端是 dsh、档是 STANDARD、回合跑完状态回 `:idle`、拿回来的是
  真回答而不是兜底那条 `:error`，屏幕上墨迹也真的多了。
- **两个只有沙盒里才需要的环境变量**（正常 shell 都不用）：
  `DSH_HOME=…/local-projects/_dsh-home` —— standard 树的家目录（会话与存储写在它下面），
  沙盒不让写 `~/.dsh`；那种失败的表现就是「这一回合没有产出任何内容」，查法是读 dsh 会话
  `:turn/end` 记录里的 `:reason`（两次实测分别是 `MKDIR Read-only file system` 与
  `MISSING_CREDENTIAL` —— 后者是因为 REPL harness 不像 `run.sh` 会 source
  `~/.eikonalrc`）。两条都写在 `check-live-chat-harness.lisp` 的头注释里。

### 2026-10-08 之二（`C-x b`：按名字切缓冲区，读一行那条路加补全 / 默认值 / 取消）

§7 里的下一项（当时写的是「`C-x b` 之类的缓冲区切换命令」）。状态见 §6.6；新文件
`code/gui/mcclim-esa/buffers.lisp`、`dev/audits/check-buffer-switch.lisp`（36 项断言）、
`dev/repl/check-live-buffer-switch.lisp`（真窗口 10 项）。

- **切缓冲区本身早就有了**（`com-switch-to-buffer`，点标签与菜单走的就是它），缺的是
  「从键盘给一个名字」这条路。所以这一轮加的不是「怎么切」，而是**怎么读一个名字**：
  `com-switch-to-buffer-by-name` 在迷你缓冲上读一行，空输入取默认值、TAB 补全、Escape
  取消、不认识的名字开一块新的。
- **读一行那条路（`read-minibuffer-line`，chat.lisp）长出三个关键字参数**：`:default`
  空输入取默认值、`:completions` TAB 补全、以及 Escape 返回 `(values NIL T)`。
  「空串」与「NIL」因此是两件事：前者是「读到了空输入」（调用方可以拿默认值），后者才是
  取消。`C-x C-f` 那一族问路径的 `read-path-argument` 顺带也吃到了取消（Escape 不再被
  无声吞掉）。
- **补全规则**（`complete-string` / `longest-common-prefix`）：候选里以输入开头的那些，
  只剩一个就整个补上，否则补到最长公共前缀；补不动就 BEEP 并把候选列在迷你缓冲上。
  按**字符**比，不按字节（候选里有汉字时按 `string=` 一段段砍会砍出半个字符）。
  写这一对函数时踩到一个真窟窿：`longest-common-prefix` 原来拿 `(rest strings)` 当被比的
  一侧，而 `first` 是从 `strings` 里挑出来的 —— 两个候选等长时 `reduce` 返回后一个，
  于是「自己跟自己比」永远相等，`"abc"`/`"def"` 的前缀算成了 `"def"`。审计里那条
  「没有公共字符给空串」就是它。
- **「上一个缓冲区」是一张 MRU 表**，挂在 frame 上（`buffer-history`）：`show-buffer` 每次
  显示都把它挪到最前（`note-buffer-in-history`，纯函数），`other-buffer` 取第一个不是当前
  那块、还在标签栏里的（跳过已经关掉的）。于是连按两次 `C-x b` 在最常用的两块之间来回跳。
  没有历史时退回标签顺序里的下一个；只有一块标签时给 NIL（那时没有「另一个」）。
- **编辑区收着时会自己开出来**：开窗默认只留聊天面板，字交给聊天输入框（2026-10-03 之五），
  而 `C-x b` 的意思是「我要去编辑那块」—— `switch-to-buffer-by-name` 先
  `set-editor-visible`，顺带把字交回编辑器。
- **一个把「什么都没发生」演得一模一样的分支**：`read-minibuffer-line` 里新加的四个局部
  函数（`text` / `redraw` / `replace-text` / `try-complete`）互相调用，第一版写的是
  `flet` —— `flet` 的名字只在 body 里可见、**不在彼此的定义里**，于是那些调用被编成对
  全局函数的调用，运行时一进来就报 `The function EIKONAL.CLIM.BASE::TEXT is undefined`。
  这个错误不是 `climacs-error`，从 `execute-frame-command` 的 handler-case 里逃出去，
  表现是「按下 C-x b 什么都没发生」（第一次真窗口检查 6 条红全是它）。改成 `labels`，
  并在 `dev/audits/audit-tools.lisp` 里顺手修掉同一类问题：那里用
  `CLIMI::COMMAND-MENU-ITEM-COMMAND-NAME`（这棵树里没有这个函数）被 `ignore-errors`
  静默吞掉，命令表的 dump 一直打的是 `#<...>`。
- **验证**：`dev/audits/check-buffer-switch.lisp` **36 项断言 0 失败**（补全规则 9、
  最长公共前缀 4、名字查找 6、MRU 表 4、另一个缓冲区 7、按键与命令表 5，以及
  「这条命令没有必填参数」—— 有必填参数的话按键会去 ACCEPT 一个 presentation，而
  ACCEPT 在这棵树的迷你缓冲上不可用）；`dev/repl/check-live-buffer-switch.lisp` 在真窗口里
  **10 项全过**（C-x b 空输入切上一个并自己开编辑区、`"*s"` + TAB 补成 `"*scratch*"` 而
  不是新开 `"*s"`、`fresh` 新开一块、连按两次来回跳、Escape 取消）。
  回归：`check-chat`、`check-file-io`、`check-keybindings`、`check-undo`、
  `check-decoration-editing`、`check-soft-wrap`、`check-rich-text` 全部 0 失败；
  `tools/check-style.py` 128 个文件 0 问题。

### 2026-10-08（撤销/重做）

§7 的下一步第一项。新文件 `code/base/undo.lisp`（引擎）、
`code/gui/mcclim-esa/base/undo-table.lisp`（命令与按键）、
`dev/audits/check-undo.lisp`（63 项断言）、`dev/repl/check-live-undo.lisp`（真窗口 15 项）；
状态与缺口见 §6.5。

- **挂在四个原始编辑上，不挂在命令上。** 缓冲区的一切改动都走 Cluffer 的
  `insert-item-at-position` / `delete-item-at-position` / `split-line-at-position` /
  `join-line`，在这四个上挂 `:around` 记「怎么倒回去」，命令层一声不用吭 —— 以后新命令
  （包括扩展里的）自带撤销。加进去的 `:around` 特化在 `eikonal.cluffer:line` 上，所以
  `simple-line` 那些实现也一样经过；缓冲区不是 `undoable-buffer-mixin` 就什么都不记。
- **记行号，不记行对象。** 合行把后一行并进前一行，后一行那个对象从此不在缓冲区里；
  撤销是倒着放、放到第 i 条时缓冲区正好是「第 i 条刚做完」的状态，那一刻的**行号**才对得
  上。第一版按行对象写，`check-undo.lisp` 第 6 节那条回归（先往第二行插字、再合行、再撤）
  就会静默不动 —— 现在是按行号重新找。
- **装饰也进历史**，入口取唯一的写口 `(setf decorations)`（`decorations.lisp` 里
  `add-decoration` / `clear-decorations` / `adjust-decorations-*` / `map-decorations`
  最后都走它）。装饰结构体不可变，旧表存引用就够；写回去时顺手 `note-decoration-change`
  把「从哪一行起布局作废」也算成新旧两表的较小者。
- **分组 = 一次命令，边界在 `gui.lisp` 的 `execute-frame-command :around`。** 第一版只在
  命令末尾封口，于是「打 ab、回车、再打 cd」时回车那条命令的拆行会先并进上一段打字、
  再一起被末尾那一封口封成一组 —— 第二次 `C-_` 把 ab 也撤掉了（审计里量出来的）。
  现在非打字的命令**执行前**先封掉攒着的打字；`com-insert-item` 的普通字符两头都不封，
  于是打一个词再 `C-_` 撤整个词（Emacs 的 amalgamation），上限 1000 条
  （`+undo-amalgamation-limit+`），换行/`C-o` 不算打字、自成一步。
- **重做是同一个机制的另一个方向**：撤销期间执行的原始编辑照样被记，只是进 :REDO 方向的
  组；`KEEP-REDO-P` 让「连着按重做」一次往回走一步，而新的编辑一落定就把重做栈作废。
- **不记光标与 mark**：撤销删掉的东西时，恢复出来的 item 按右粘语义停在光标左边。
  这是有意的（少一份状态、少一处不一致），缺口记在 §6.5。
- **命令之外不记**：`*undo-recording*` 只在命令边界与 `with-undo-group` 里为真；读文件
  （`read-path-into-buffer` 另外显式 `clear-undo-history`，读进来的是「盘上那份」）、
  重画期间分析器/扩展改装饰（`redisplay-frame-panes :around` 关掉记录）都不进历史。
- **「改没改」不用改**：`buffer-modified-p` 本来就是拿当前正文跟落盘那份比出来的
  （`file-io.lisp`），撤销回落盘那一份自然回到「没改」—— 这条当初写日志时就预见到了
  （「以后的 undo 都会直接动缓冲区」），现在兑现了。
- **按键**：`C-_`、`C-/`、`C-x u` 撤销，`C-?` 重做（Emacs 没有默认重做，取自 undo-fu）。
  命令进 `global-table`，纯文本编辑区用的 `fundamental-table` 从它继承（审计里连这条继承
  一起验）；扩展/脚本也可以直接调 `eikonal.base:undo-once` / `redo-once`。菜单栏已去掉，
  所以没有菜单入口。
- **验证**：`dev/audits/check-undo.lisp` **63 项断言 0 失败**（打字合并、一次撤销撤一组、
  换行断组、删除的逆操作、拆行/合行、行号回归、装饰往返、modified 往返、重做作废、
  命令外不记、合并上限 1001 字符、两块缓冲区互不影响、`C-_`/`C-/`/`C-x u`/`C-?` 真的绑到
  两条命令）；`dev/repl/check-live-undo.lisp` 在真窗口里（先 `C-x e` 打开编辑区）
  **15 项全过**：三个真实按键命令合成一组、一次 C-_ 全撤、C-? 重做、换行断开、
  一步一步撤销/重做、光标收在 (1 2)。
  回归：`check-decoration-editing`、`check-analyzer-lines`、`check-buffer-items`、
  `check-rich-text*`、`check-soft-wrap`、`check-variable-text-layout`、`check-file-io`、
  `check-keybindings`、`check-chat`、`check-formula-inline` 全部 0 失败；
  `tools/check-style.py` 125 个文件 0 问题。

### 2026-10-07（mcclim 与 sdl2 移出为独立仓；两个 CI workflow 跟上）

> **同日追加（应要求）**：CI 整体去掉 —— `eikonal/.github/workflows/build-binary.yml`
> 与 `mcclim/.github/workflows/CI.yml` 删除，随后连收编进来的
> `text-editing/.github/workflows/{test,publish-documentation}.yml` 也一并删除（它们
> 本来就不运行：GitHub 只读仓库根目录的 `.github/workflows`）。仓库里不再有任何
> workflow，所以下面那段里的 `CI_TOKEN`／兄弟仓 checkout 都不再需要（远端 Actions
> 里那几次失败的 run 记录还留着，仓库页上不再触发新的）。mcclim 那处键盘测试与后端
> 行为的对齐是独立的修正，留在提交里：手动 `asdf:test-system` 仍可跑，headless 下
> 135 checks 全过。

把本仓里的两份「收编」checkout 拆出去：`eikonal/mcclim` 与 `eikonal/sdl2` 移到
`local-projects/` 根下、各自成仓并推送（[physcrf/mcclim](https://github.com/physcrf/mcclim)、
[physcrf/sdl2](https://github.com/physcrf/sdl2)）。两者都没有可用的本地历史 —— mcclim
的 `.git-local` 是个没有 `objects/`、`refs/` 的空壳，sdl2 连 git 目录都没有 —— 所以新仓
各是一次快照提交：mcclim 698 个文件、sdl2 51 个。系统名（`eikonal.mcclim*` /
`eikonal.sdl2`）没变，`dev/bootstrap.lisp` 注册的源码树是整棵 `local-projects/`，所以
编辑器构建照旧找得到它们（`asdf:find-system` 与 `eikonal.clim.lisp` 从新位置编译都复核过）。
本仓随之删掉这两个目录（767 个文件）。

拆完 CI 立刻红了两处，原因与修法：

- **两个 workflow 都只 checkout 自己那一个仓。** 拆仓前 mcclim、sdl2 就在树里，所以
  `build-binary` 能编；拆出去之后它要 `eikonal.mcclim`（mcclim 仓）与 `eikonal.sdl2`
  （sdl2 仓），而 mcclim 的 `CI.yml` 要 `eikonal.sdl2`（sdl2 仓）与 `eikonal.cluffer*`
  （**本仓**：CLIM core 依赖 cluffer 的 fork，依赖闭包实测）。现在两边都在自己那次
  checkout 之后把兄弟仓检进工作区（`path: mcclim` / `path: sdl2` / `path: eikonal`），
  递归扫描的源码树即可发现。三个仓都是私有的，跨仓 checkout 用默认 `GITHUB_TOKEN`
  读不到，所以 workflow 写的是 `token: ${{ secrets.CI_TOKEN || github.token }}`：在
  mcclim 与 eikonal 两个仓各加一个名为 `CI_TOKEN` 的 PAT secret（对三个仓
  Contents: Read）即可，或者把三个仓设为 public 走默认 token。
- **mcclim 的 `CI.yml` 测试步骤改成先 `ql:quickload` 再 `asdf:test-system`。** ASDF 能
  通过 dist 索引找到 Quicklisp 的系统，但它们的源码只有被载入时才解包，直接
  `asdf:test-system` 会缺依赖；`libsdl2-2.0-0` 也换成 `libsdl2-dev`，编 SDL2 绑定那步
  要头文件。
- **mcclim 的 `test-keyboard-events` 在 headless 下会把整个套件中止。** 它还按「可打印键
  的 keydown 也作为 key 事件投递」的老行为断言，而后端 `keyboard.lisp` 的 `:keydown`
  handler 故意丢掉它（字符由 `:TEXTINPUT` 事件带，两个都投就插两遍）；于是它等 3 个事件
  只来 2 个，`keyboard-event-key-name` 收到 NIL 抛 `NO-APPLICABLE-METHOD`。现在断言按
  后端实际行为写（文本事件带字符与派生键名、keyup 带键名无字符），且每条检查都容忍事件
  缺失 —— 超时算一条 `[FAIL]`，不再中止套件。`SDL_VIDEODRIVER=offscreen` 本机实测
  **135 checks、0 failures**。

### 2026-10-03 之五（开窗只留聊天面板：去掉顶上那行缓冲区按钮，`C-x e` 开关编辑区）

用户用起来之后提的界面要求：**开窗时只显示 AI 窗口，去掉最上面那一行 buffer 按钮**。
问清楚是两件事 —— 顶上那行是**菜单栏**（`Buffers / New buffer / …`），不是标签栏；「只
显示 AI 窗口」是要**默认把右侧编辑区收起来，只留左边那块聊天面板**，而且得有路切回去。
那一行是 `code/gui/mcclim-esa/gui.lisp` 的 `(:menu-bar buffer-menu)`。

- **去掉菜单栏。** 删掉 frame 的 `(:menu-bar buffer-menu)` 一项。那一行里的命令全都在命令
  表与快捷键上（`C-M-N` 新建、`C-M-W` 关、`C-x C-f` / `C-x C-s` / `C-x C-w`、`C-M-O`），
  所以只少了一条点击入口；`REFRESH-BUFFER-MENU` 找不到菜单栏本来就自己跳过（见
  `tab-bar.lisp`），不报错。窗口顶上一行现在只剩标签栏。
- **编辑区开关。** frame 多两个槽：`EDITOR-VISIBLE-P`（`initform NIL`，**开窗默认就是
  收着**）与 `CHAT-RACK`（聊天面板那条 vrack，`MAKE-CHAT-RACK` 建）。三处按它分派：
  `MAKE-CHAT-RACK` 给面板定宽（开着 = `*CHAT-PANEL-WIDTH*` 560，收着 = 整幅
  `*WINDOW-WIDTH*`）；`PLACE-WINDOWS` 摆编辑区（收着时宽 0、x 推到窗口右边，等于不在画面
  里）；`FRAME:PRESENT-WINDOW` 在收着时直接给聊天输入框 —— 否则字会打进那块看不见的编辑
  区，屏幕上什么也不动。
  `SET-EDITOR-VISIBLE` 负责切换：改面板的 space requirement（560 ↔ 1600）、
  `LAYOUT-AFTER-CHANGE`、**开出来时把 `CHAT-INPUT-ACTIVE` 清掉**（字交回编辑区）。
  `COM-TOGGLE-EDITOR` 绑在 `C-x e`（`TBL:SET-KEY` 的两手势写法，与 `C-x C-f` 一族同）。
- **关掉标签页时不再误判。** `CLOSE-BUFFER-TAB` 原来拿「还剩几个视图」决定要不要连窗口一起
  收，聊天输入框那块视图也算在内 —— 于是关掉最后一个真标签页时窗口留着（`test-tabs` 里
  炸出来过）。现在判「还有没有别的视图」时把输入框那块视图排除掉；`test-tabs` 20/20。
- **验证**：真窗口（`DISPLAY=:0`，standard 档）起来就是聊天面板铺满（实测宽 1588）、没有
  菜单栏、迷你缓冲写着「写一条给 AI…」；`C-x e` → 编辑区出来、迷你缓冲「编辑区：开」，
  再按一次回去「编辑区：关（C-x e 再开）」。探针 `probe-chat-panel.lisp` 加 4 条断言
  （52 → **56/56**）：默认只留面板、面板铺满（宽 ≥ 1500）、默认字打给输入框
  （`PRESENT-WINDOW` 落到它）、`C-x e` 之后编辑区可见。**探针里合成按键的一处老毛病也顺手
  治了**：`C-M-O` 那一下偶尔会在命令循环开始读迷你缓冲之前被吃掉，路径落进编辑区
  （实测三条断言一起红，同一份代码再跑又全绿）；现在 `OPEN-PATH-VIA-KEYS` 每试一次都看结
  果，没成且路径确实在编辑区里就把它退掉再试，最多三趟。这套老毛病与这次改动无关，只是
  它挡着「探针得是全绿」这件事。
- 十七套审计失败数全 0（合计 375 项）；风格检查 0 问题。README 的聊天面板那一段与
  `documentation/local-progress.md` §2 的计数（`check-chat` 63、`check-chat-harness` 17）一并跟上。

### 2026-10-03 之四（真用起来之后：standard 树漏 HTTP transport，失败回合不再静默）

接上 standard 档、把 key 放进 `~/Nutstore/.eikonalrc` 之后真的开窗用了一次，第一回合面板
上只有用户那句、没有任何回复。查 dsh 的会话记录：

```
assistant/attempt → chunk finish reason=error:
  "DeepSeek Messages request to https://api.deepseek.com/anthropic failed", code=TRANSPORT
```

- **根因在 dsh，不在 eikonal。** `llm-deepseek` 的 `fetch` 默认是 `NO-HTTP-TRANSPORT`：
  挂这行的人得把 HTTP transport 传进去。minimal 树的 `llm-deepseek` 行传了
  `:fetch 'dsh.util.http:http-request`，**standard 树那行漏了** —— 于是每次请求在本地
  立刻失败（实测 seq 10→13 只隔 8ms），被包成 `TRANSPORT`。修法：给 standard 树的
  `llm-deepseek` 行补上同一个符号，并在 `dsh.boot.standard-driver.asd` 的 `:depends-on`
  里声明 `dsh.util.http`。修完真跑一个 standard 回合，回的是「收到」。
- **eikonal 这一侧：没有产出的回合不再静默。** dsh 把出错原因记在「回合」上而不是记成
  一条消息，`TURN-TRANSCRIPT` 因此一行都没有，原来的 `CHAT-BACKEND-SEND` 直接返回空 ——
  面板上只剩用户那句，看着像消息根本没发出去（用户就是这么报的）。现在 transcripts 为空
  时落一条 `:error` 消息；`check-chat-harness` 用「脚本用完后 adapter 报错」验这一条
  （11 → 15 → 17 项）。

### 2026-10-03 之三（聊天接上 dsh 的 standard 档）

用户要「接上 standard mode」。做法不是换一套回合机制，而是**换一棵树**：

- **两档驱动，一套回合。** `dsh.boot.standard-driver` 今天刚落（它把 standard 档的 host 面
  + agent 面挂起来），但它**没有 transport、也没有回合入口** —— 它自己的文档写着「模型侧
  那些面仍由 minimal driver 驱动」。而 minimal driver 的 `CREATE-AGENT` 只是在 ctx 里取
  `agent-loop` 服务，standard 树挂的正是同一个（超集）。所以 `eikonal.chat.harness` 的
  `CREATE-AGENT`/`RUN-TURN`/`TURN-TRANSCRIPT` 一句不动，只在**装树/拆树**那两步按
  `:PROFILE` 分派：minimal 走内部符号 `%RESOLVE-CONFIG`/`BOOT-TREE`，standard 走它导出的
  `RESOLVE-CONFIG`/`BOOT-TREE`。deployment plist 多记一个 `:profile`，拆的时候照它分派。
- **怎么选档。** 后端多一个 `:PROFILE` 槽（`DSH-CHAT-BACKEND-PROFILE` 读它），默认按环境
  变量 `EIKONAL_CHAT_PROFILE`（没设/空 = `:MINIMAL`；只认 `minimal`/`standard`，别的值报
  错）。系统加载时登记的那个默认后端取的是**加载时**的值；同一进程里换档就显式
  `(make-instance 'harness-chat-backend :profile :standard)`。后端在登记表里的名字仍是 `dsh`
  —— 两档共用一个后端，不是两个。
- **审计**：`check-chat-harness` 加一段 standard 档：显式 `:PROFILE :STANDARD` → 装出 standard
  树（deployment 记着 `:STANDARD`）→ 把脚本化 adapter 注册进那棵树 → 一个回合回得来 →
  拆干净。11 → 15 项。standard 树里有会写 HOME 的行（会话持久化等），审计把 `:HOME` 指到
  临时目录，不动真的 `~/.dsh`。

验证：`check-chat-harness` 15/15；整套十七套审计失败数全 0（合计 373 项）；风格检查 0 问题；
`eikonal.clim` + `eikonal.extensions` 编译通过、`CORE-LEAKS: NIL`。另外单独跑过 standard
driver 自己的 `MAIN`：**68 rows declared, 0 inactive**、`STANDARD-MAIN => T` —— standard
档那棵树本身挂得干净，这里接的就是它。

### 2026-10-03 之二（审查后第二批：chat 收尾、公式出错路径、几处小口子）

接着上一批往下修，仍是每处配断言。

- **chat 退出时不再漏树。** 会话/agent/装出来的 dsh 树原来没人回收：`CHAT-BACKEND-CLOSE`
  在模型层无人调用，`DSH-CHAT-BACKEND-STOP` 全仓只有审计在调。新增按进程的
  `CHAT-BACKEND-SHUTDOWN`（默认什么都不做）与 `CHAT:SHUTDOWN-CHAT`（先关每个会话，再收
  每个已登记的后端）；dsh 后端实现前者（拆树 + 删临时文件），`CLIMACS` 在
  `RUN-FRAME-TOP-LEVEL` 返回后用 `UNWIND-PROTECT` 调它。`check-chat` 用一个记账后端验
  「每个会话关一次、每个后端收一次」。
- **失败的回合不再把「正文已经给过」记下。** `CHAT-ATTACH-CONTEXT` 是在拼的时候记的，
  后端失败（没凭据、网络断）后原来那份记号还在，下一回合同一段没变过的未保存正文就不再
  附上，模型只能照盘上旧内容答。`CHAT-FINISH-TURN` 现在记下旧值，出错时退回。
- **chat 的消息与校验更稳一点。** `MAKE-CHAT-MESSAGE` 校验 role/text/kind/error-p
  （后端回 nil 正文原来会在绘制/拼接处以别的面貌炸开）；`CHAT-SESSION-MESSAGES` 给副本
  （界面遍历时 worker 可能正在 `NCONC`）。
- **公式的缺参数/畸形结构不再静默排成别的样子。** 缺一个参数就是 NIL，而 NIL 是符号，
  原来会被排成正体的 “nil”（`(frac x)`、`(^ a)`、`(sqrt)`、`(over)` 都看起来排好了）；
  `(big)` 少了名字同理；`(matrix a)` 的行不是 `(row …)` 时抛的是原始 type-error；畸形
  码位名 `"#"` 会 `SUBSEQ` 越界。现在 `MATH-NOADS` 显式拒绝 NIL，`BIG-NOADS` 校验名字，
  `MATRIX` 校验每一行（按符号名比较，跨包也认），`"#"` 落到普通字符那条路。
  `check-math-forms` 补五条。
- **分窗时「关标签」关得掉了。** 同一缓冲区在两个窗格里各有一个 view，原来只摘第一个，
  另一个还撑着标签（点了没反应），那个窗格也没人管。`CLOSE-BUFFER-TAB` 现在把该缓冲区
  的 view 都摘掉，每个曾显示它的窗格各自换显示别的缓冲区（退回 `EDITOR-WINDOW`，不用
  `PRESENT-WINDOW` —— 免得把聊天输入框那块换掉）。**活窗口复核又抓出一条旧 bug**：
  聊天输入框那个 view 也在 `BASE:VIEWS` 里（可 `FRAME:BUFFERS` 把它滤掉了），原来判
  「还剩别的标签吗」时把它算作 remaining，于是**最后一个真标签会被关掉**（关完标签表就
  空了，还会把 `*chat*` 显示进编辑窗格）。现在判据只用能当标签的 view，改 `BASE:VIEWS`
  时仍保留输入框那个。
- **收字那一块的光标缓存补齐。** 实际增量重绘用的是 `LINE-FINGERPRINT`，它原来没带
  `CARET-SHOWN-P`（只有没接线的 `DISPLAY-LINES` 缓存值带了）；现在两处一致，焦点在编辑器
  与聊天输入框之间切换时不会留下残影。
- **几个小口子。** 目录锚点标签按 `C-x C-s` 不再掉进「另存为」（原来会把那一行路径写进
  新文件、还把锚点改掉）；`EXECUTE-FRAME-COMMAND :AROUND` 里 `CURRENT-WINDOW` 为 NIL 时
  不再调 `MOVE-VIEWPORT-TO-CURSOR`（那个错误会逃出命令循环冻住窗口）；`EIKONAL.CHAT`
  补声明 `uiop`；`EIKONAL.RICH.TEXT` / `EIKONAL.MATH` 补声明直接引用的 `EIKONAL.MCCLIM`；
  dsh 包里没人用的 `base` nickname 删掉；`*DRAW-TRACE*` 的定义挪到用它之前（原来编译期
  当成未定义变量）。

验证：十七套审计失败数全 0（`check-math-forms` 163、`check-chat` 63，合计 369 项）；
`eikonal.clim` 与 `eikonal.extensions` 编译通过、`CORE-LEAKS: NIL`；风格检查 0 问题。
**真窗口复核也做了**（`DISPLAY=:0`）：`probe-chat-panel` **52/52**（含「字交给输入框后
编辑区光标灭、`Escape` 后重新亮」——`LINE-FINGERPRINT` 那条）、`test-tabs` **20/20**、
另加一条自写的分窗关标签探针 **5/5**；跑完屏幕上 0 个 Climacs 窗口（没有僵尸窗）。

### 2026-10-03（代码审查后的一批修复）

对 `code/` 通读审查了一遍，高严重度的先修，每处都补了断言（审查报告里列的低优先级项、
chat 生命周期/超时、dsh 部署竞态等还没动）。

- **删尾行后 analyzer 多一行（幽灵行）。** cluffer 的 update 协议不报告「缓冲区末尾的行
  被合并掉」（遍历停在 :MODIFY，CREATE 也不清理），被删行的 entry 一直留在 suffix，
  `prefix + suffix` 比缓冲区多，视图把那行陈旧内容又画出来（实测 3 行合并最后一行：
  buffer=2 而 analyzer=3）。`scavenge` 现在在 update 之后调 `trim-analyzer-to-buffer`
  把账收平。注意 suffix 那侧的 `list-length` 槽是「入栈时 suffix 的条数」而不是行号
  （`line-count` 读的就是 front 那个槽），收的时候按这个约定重标，不是按行号。
  新增审计 `check-analyzer-lines`：合并、合并再切分、删末尾换行、改中间一行（suffix 非空）。
- **行切分时下面各行不下移。** `map-position-after-line-split` 先比列后判行，`line >
  split-line` 且 `column <= split-column` 的端点原样返回，于是切点下面那几行的装饰不跟着
  走（实测第 1 行的 span 在切第 0 行后停在第 1 行）。改成先判行、只对切点所在行看列。
  `check-decoration-editing` 补两条（切点在上面、隔一行）。
- **行内富文本的宽度是一个「M」。** `TEXT-STYLE-WIDTH` 是单个字符的宽度（实测 11px），
  拿它当行内 item 的宽度，任意长的 run 只占一格，后面的内容全叠上来、命中也不对。改用
  `STREAM-STRING-WIDTH` 量整串。`check-rich-text-objects` 的断言从「> 0」改成与整串宽度比。
- **公式的多参数运算符丢参数/丢运算符。** `(cup a b c)` 只插一个 ∪（`operator-noads` 按
  index 取名字，这里只传了一个）；`(mod a b c)` 中间那个参数被 `tex:nl` 重链抹掉（同一个
  operator 节点 append 了两次）。改成每个间隙现造一个节点、按间隙数重复名字。
  `check-math-forms` 补三条（数 noad：n 个参数 -> 2n-1 个）。
- **非 ASCII 字母在公式里消失。** 字母一律按「字符码当 cmmi 槽位」走，α 是 945，找不到
  度量、整字不见。新增 `letter-noad`：ASCII 走 cmmi，其余按码位查符号表（α 就是 cmmi 11
  的 alpha；查不到再退到 cmr 的码位）。`check-math-forms` 补两条（字面 α 与 alpha 同盒、
  混排文本里的字母有宽度）。
- **`.eik` 里不自求值的属性写不回来。** `document-value-form` 对普通数据原样返回，可一个
  list 或非关键字符号不是自求值的：`(make-rich-text "x" :tags '("a" "b"))` 写出去读回来会
  被当函数调用。新增 `document-self-evaluating-p`，那两类加引号；富文本的属性键也走同一个
  编码器。`check-rich-text-objects` 补两条（list 与符号属性往返）。
- **chat 能并发跑两个回合，且拼正文出错会把会话卡在 :RUNNING。** `chat-begin-turn` 现在
  在 :RUNNING 时拒绝（两个 worker 会同时动一个后端 agent 与一份消息表，答案会重复/丢失/
  乱序，:IDLE 还会被先回来的那个提前置回）；拼正文那一步挪进 `chat-finish-turn` 的
  `handler-case` + `unwind-protect` 里面，出错也记一条 :error 并复位；面板据此把输入框里
  的字留住（原来会先清空，字就没了）。`check-chat` 补六条。
- README 的审计计数跟着更新（十六 → 十七，340 → 361）。

验证：十七套审计失败数全 0；`eikonal.clim` 与 `eikonal.extensions` 都编译通过、
`CORE-LEAKS: NIL`；风格检查 121 文件 0 问题。**没验**：真窗口的 `probe-chat-panel` ——
这一批没动绘制路径，但聊天输入框那两条改到了交互，值得真鼠标/真键盘复核一次。

### 2026-09-30 之七（输入框的提示符）

用户要「聊天框来一个提示符」。做成一枚 `❯`（U+276F），画在**光标所在那一行**的左边。

- **提示符是视图的一个槽**：`VIEW-PROMPT`（`climacs-clim-view`，导出），输入框那个视图
  设成 `*CHAT-INPUT-PROMPT*`（`">"`，`chat.lisp`）。编辑视图不设，所以编辑区没有它。
  一开始写成 `"> "`，实测正文要从 46 像素处起，在 560 像素宽的面板里太空，改成裸 `">"`。
- **它占的宽度是从正文左边算起的**：`LINE-INSET` = 内边距 + 提示符宽（无提示符时就是
  内边距）。绘制、命中测试、光标几何、折行宽度统统改走这一个函数，所以正文、光标、
  点击位置会一起往右让，不会各走各的。
- **它跟着光标走，但不跟着焦点灭**：画在光标那一行（`DRAW-LINE` 里，与光标同一处算
  出的 baseline），但没有焦点时照样画 —— 它说的是「这个框是干什么的」。光标块才只看
  焦点（见上一条）。旧的那一行「点这一行或按 C-M-R」的字（那一版是迷你缓冲）早就没了，
  提示符接上的就是这个位置。
- **顺带把一处不一致收齐**：`VIEW-POSITION-PIXELS` 原来交的是**行内** x，而
  `VIEW-POSITION-AT-PIXEL` 收的是**窗格**坐标 —— 一个加内边距、一个减，只有它是漏的。
  现在它交窗格坐标（内边距与提示符都算进去）。
- **验证**：`probe-chat-panel` 48 → **52/52**，新增四条：提示符设在视图上（输入框 `">"`，
  编辑区 NIL）、正文与光标右让（输入框里光标 x=26，编辑区里 x=6）、提示符那一小条上真
  有墨迹（96 个暗像素）、编辑区那条干净。字形是 U+276F，字体里排得出（看过的放大截图是那个粗箭头本身，
  不是缺字的空框）。十六套审计里 `check-soft-wrap` 红了一条
  （它把行内 x 喂给窗格坐标的接口，与前面 `check-formula-inline` 是同一类事），
  改的是审计那两处；其余失败数全 0。`./run.sh` `BUILD-OK`，风格检查 120 文件 0 问题。

### 2026-09-30 之六（照 Emacs 的「靠墙」处理：正文左边那条灰墙去掉）

用户开了一个 Emacs，让我参考它界面靠墙的部分。量了一下（Doom Emacs，GTK，浅色主题）：

| | Emacs | eikonal（改前） |
|---|---|---|
| 正文左边 | 与正文**同一个底色**，空白约 8–14 像素 | 一条 12 像素的灰条 (190 190 190) |
| 正文右边 | 同一底色（这一份没开滚动条） | 12 像素灰条 (178 178 178)，是滚动条 |
| 正文上边 | 第一行墨迹在 y=7（再上面没有别的东西） | 上面是标签栏 (245 245 245) |
| 正文下边 | 模式行 (225 225 225) + echo area (240 240 240) | 状态窗格 + minibuffer |

结论是 Emacs 的 fringe 就是**底色的一条空白**，正文旁边没有任何色条。于是把
`MAKE-GUTTER-PANE` 的 `:BACKGROUND +GRAY+` 去掉，让它跟正文同一个底色 —— 光标打在
第一列时不再撞墙，正文那一块从分界一直到右边缘是一个颜色的面。实测改后：分界右边缘
(x=560) 到光标 (x=578) 中间全是白色，原来那条 (190 190 190) 不见了。

**没跟着改的两处**（都有 Emacs 里没有对应的东西，留给用户定）：面板与编辑区之间那条
12 像素分界（(178 178 178)）是聊天面板的边界，Emacs 没有面板；右边缘那条 12 像素是
滚动条，Emacs 这一份是 Doom 把滚动条关掉了，不是 Emacs 的默认样子。

### 2026-09-30 之五（正文两边留一条空白）

用户接着提：「两边应该略有空白，不然光标直接贴墙」。原来光标画在 `(max 1 x)` —— 紧贴
窗格左边缘；长行折到哪算哪，右边也贴着滚动条。

- **一个数管住一圈内边距**：`*TEXT-MARGIN*`（6 像素，`view/fundamental/view.lisp`）。
  给它的是**左右**两条边（上下没动）。绘制那一侧加在 `draw-text-segment`、行内对象与
  光标上；布局协议那一侧跟着走 —— 折行宽度减掉两个 margin、`column-x-of` 加、
  `column-at-x-of` 减。一处说加、一处说减，两边合起来保证「量出来的位置」和「画出来的
  位置」不会各走各的。
- **改到的地方**（都在同一个文件）：`draw-text-segment` 的 x（背景、正文、presentation
  三处共用同一个局部变量）、`draw-line` 的行内对象与光标、`column-x-of`、
  `column-at-x-of`、`update-view` 里设 `view-wrap-width` 那一句。
- **一条靠断言抓住的连带影响**：`check-formula-inline` 原来拿 `segment-x`（**行内相对**）
  直接喂给 `view-position-at-pixel`（**窗格坐标**），加了 margin 之后命中就偏了 ——
  审计当场红了一条。修的是审计：那三处 x 都补上 margin（那里也写明了为什么），
  不是去改产品代码。
- **验证**：`probe-chat-panel` 仍 **48/48**；十六套审计失败数全 0；`./run.sh` 仍
  `BUILD-OK` + `CORE-IS-LANGUAGE-NEUTRAL`；风格检查 120 文件 0 问题；截图量到空缓冲区里
  的光标从 x=573 挪到 x=578（窗格左边缘 572 + 6），人眼看过的裁图里灰条与正文之间
  有了那一条空白。

### 2026-09-30 之四（光标只画在收字那一块）

用户接着说：「现在两个窗口都有光标」—— 编辑区与聊天输入框同时亮着光标，看不出字会打到
哪里。

- **根因**：光标是「字会打到这里」的记号，可它是照**缓冲区的 point** 画的 —— 一个缓冲区
  的 point 属于缓冲区，凡是显示它的窗格都会画一个。输入框换成真文本窗格之后，它自己的
  point 于是也亮起一个（它没有焦点时也一样亮）。
- **改法**：新增 `CARET-SHOWN-P`（`gui.lisp`，导出给 view 用）—— **只有
  `FRAME:PRESENT-WINDOW` 那块窗格画光标**，也就是「字打给谁」。`draw-line` 与
  `display-lines` 的每行缓存值都过它：缓存值也要带上这件事，否则交回焦点的瞬间，
  刚失去光标的那一行看着「内容没变」，增量重绘不会擦掉那个光标。
- **顺带一个后果（有意的）**：分区出来的**非当前**窗格不再画光标。这棵树里
  `PRESENT-WINDOW` 认的是第一块，切标签也只换第一块，别的块本来就是被动视图、不收字，
  不给它们画光标反而是老实话（分出来的两块显示同一个缓冲区时，原来那两处光标也在同一个
  位置，本来就只是重复）。
- **验证**：`probe-chat-panel` 45 → **48/48**，新增三条**数截图里蓝像素**的断言
  （光标块是蓝的）：启动时编辑区 120 个、输入框 0 个；字交给输入框之后输入框 120 个、
  编辑区 0 个；`Escape` 交回之后又是编辑区 120 个、输入框 0 个。十六套审计失败数全 0，
  `./run.sh` 仍 `BUILD-OK`，风格检查 120 文件 0 问题。

### 2026-09-30 之三（空行也要有高度：光标在空缓冲区里看不见）

用户试输入框时报的：「空白页面光标不显示，要打字之后才显示」—— 空的编辑缓冲区同样如此。

- **根因在布局那一步**：`compute-line-layout`（`view/fundamental/view.lisp`）把一行的高度
  算成它各 segment 的 ascent/descent 的最大值，而**空行一个 segment 都没有**，于是 0。
  行高 0 于是光标块（`draw-cursor` 从 `(- y ascent)` 画到 `(+ y descent)`）也高 0，
  屏幕上什么都不画 —— 打第一个字之后那一行有了 segment，光标才冒出来。
- **改法**：空行的行高取这一行的**默认字型**（`line-text-style` 给的那个，也就是窗格
  自己的字型）；有内容的行照旧取各 segment 的最大值。一处改动同时修好两件事：行高
  （进而是整块布局的高度）与 `caret-position-in-layout` 交出去的 ascent/descent。
- **验证**：`probe-chat-panel` 43 → **45/45**，新增两条量光标几何的断言 ——
  空的编辑缓冲区与空的输入框里 `(x y ascent descent)` 的 ascent/descent 都为正
  （实测 `(0 0 31.56 8.02)`；修之前是 `(0 0 0 0)`）；另外数了截图里的蓝像素：
  空编辑区 120 个、空输入框 120 个（就是那个光标块），对话区 0 个。十六套审计失败数
  全 0（布局那几套也在内），`./run.sh` 仍 `BUILD-OK`，风格检查 120 文件 0 问题
  （这条注释写在英文文件里，所以用英文）。

### 2026-09-30 之二（聊天输入框换成真文本窗格）

用户看着窗口提了一条：「聊天框应该是直接输入的，而不是单独开个 minor buffer 来输入」。
当时那条输入行**确实**是个迷你缓冲的亲戚：`CHAT-INPUT-PANE` 继承 `mini:minibuffer-pane`，
只画一行提示、把字收进一个**字符串**（没有光标、改不了中间的字），而且要先点它一下或按
`C-M-R` 才收字。这一轮把它换成一块**真文本窗格**。

- **输入框 = 一块文本窗格 + 一个缓冲区**（`CHAT-INPUT-PANE` 改继承 `TEXT-PANE`）。
  它自己的缓冲区叫 `*chat*`，带 `CHAT-INPUT-MODE`，模式给的表是 `CHAT-INPUT-TABLE`
  （**继承 `FUNDAMENTAL-TABLE`**，所以打字、退格、移动、`C-k` 全照旧），只把回车换成
  发出、`Escape` 换成交回编辑器。三行高，写长了自己滚。
- **「字打给谁」只有一处机关**：`FRAME:PRESENT-WINDOW` 在 `CHAT-INPUT-ACTIVE` 为真时
  返回输入框那块窗格（见 `gui.lisp` 那条方法与 `chat-input-focus`）—— 编辑器的命令都
  作用于当前窗格，于是插入、退格、移动、多行**一条都不用为输入框另写**。
  `FRAME:FIND-APPLICABLE-COMMAND-TABLE` 里原来那句「人在输入行里就查 CHAT-INPUT-TABLE」
  随之删掉：表跟着当前窗格的视图走，而视图跟缓冲区的模式走。原来那一整套
  `com-chat-insert` / `com-chat-backspace` / `com-chat-submit` / 字符串累加 / 淡黄底色的
  `display-chat-input` 全删了。
- **为什么不用 CLIM 的键盘焦点**：这棵树里按键事件是**整个 frame 共享**的一条队列
  （读它的是命令循环的 `READ-GESTURE`），事件到不了窗格的 `HANDLE-EVENT`。所以「谁收字」
  只能由 `PRESENT-WINDOW` 这个变量说了算，而不是 `set-keyboard-focus`。
- **「页面」与「当前窗格」分了家**：字在输入框里时两件事指的是不同的东西 —— 打字打到
  输入框，但「当前页面」「当前标签页」「往哪块分区」说的都是**编辑区**。于是新增
  `EDITOR-WINDOW` / `EDITOR-PAGE-BUFFER`（`gui.lisp` / `chat.lisp`），随回合带给 AI 的
  正文、面板跟哪条会话、`show-buffer`、`split-window` / `delete-window` /
  `delete-other-windows` 都改问它们。输入框那块窗格与它的缓冲区也从 `FRAME:WINDOWS` /
  `FRAME:BUFFERS` 里滤掉（它不是编辑窗口、不是标签页），关标签与 `C-x C-s` 另外加了
  一道挡：都会说「那块是聊天输入框」。
- **两个真 bug（都是这一轮量出来的）**：`REDISPLAY-FRAME-PANES` 的 `:after` 原来读
  `*APPLICATION-FRAME*`，而这条路也会从没有那个绑定的地方被调到（合成一次「点输入框」
  就崩在 `(UPDATE-VIEW NIL ...)`）—— 改用传进来的 frame；文本窗格都是
  `:DISPLAY-TIME NIL`，重画要走 `UPDATE-VIEW`，所以输入框也得跟着每一次命令走一遍，
  否则打进去的字在缓冲区里有、屏幕上不出现（第一次截图就是空的）。
- **验证**：`probe-chat-panel` 37 → **43/43**（新增：点输入框就进去写、当前窗格变成它、
  输入框不是标签页也不是编辑窗口、发完输入框空而编辑区没被动过）；`repl` 那边新增
  `editor-text-pane-p`（`climacs-tools.lisp`），六个按 `TEXT-PANE` 盘点窗格的脚本改用它，
  免得把输入框算成一块编辑窗格；临时脚本直接调 `split-window` 量过四种状态（基线 /
  上下分 / 收成一块 / 左右分）与原值一致，且焦点在输入框上时收合不会把输入框关掉；
  `./run.sh` 仍 `BUILD-OK` + `CORE-IS-LANGUAGE-NEUTRAL`；十六套审计失败数全 0；风格检查
  120 文件 0 问题；截图核过（输入框里显示着打进去的字与光标）。

### 2026-09-30（聊天面板挪到左边）

用户要 Trae solo 那种构型：面板在左、文本在右。代码只动了两处，外加一个分区之后才
露出来的摆放问题。

- **`:LAYOUTS` 里换成 `chat` 在前**（`gui.lisp`）：横向那一排两个 frame pane 的顺序一换，
  面板就落到左边；`*chat-panel-width*`、`*editor-pane-width*` 那些值一个都不用改。
  面板宽 560、文本区拿剩下的 1040，这条没变。
- **文本区那块 rack 的 X 偏移跟着面板走**（`windows.lisp` 的 `PLACE-WINDOWS`）：文本区的
  位置是这里**手工摆**的（布局引擎在这个 frame 上摆放不一致，理由见文件里那段注释），
  原来钉在 `(0, 标签栏高)`、宽按整窗；现在右移一个面板的宽、宽取 `*editor-pane-width*`。
  不改的话文本区会落到面板底下 —— 面板盖住每一行的开头，而多出来的宽又画在窗口外面。
- **面板的宽要 `min` = `max`**（`gui.lisp` 的 `chat` 那一项）。这条是改动之后**量出来**
  的：分区（`C-M-2` / `C-M-3`）之后文本区那块 rack 会被换成一个**没有宽度提示**的新 rack
  （见 `SPLIT-WINDOW`），布局引擎于是把多出来的空间全塞给面板 —— 收成一块之后量到面板
  981、文本只剩 583 ✗（面板本该一直是 560）。给面板钉上 `:min-width` / `:max-width` 之后，
  四种状态量到的是同一个答案：面板 `(0 83 548)`、文本 `(572 83 1016)`；上下分两块各
  1016 宽、左右分两块各 496 宽。**这一类 bug 原来就有**（`gui.lisp` 里那句「实测面板
  拿到了 912」是同一回事），只是换了边之后更容易撞上。
- **验证**：`probe-chat-panel` 36 → **37/37**，新增的那条量绝对位置（面板 x ≤ 2、
  文本 x ≥ 572），钉住「面板在左、两块互不重叠」；`test-split-layout` 那几条不变量这次
  用临时脚本**直接调 `SPLIT-WINDOW`** 量了一遍（那几个 `repl-eval` 脚本要活 REPL，这次
  没起），量到的与它写的一致；`check-chat` 54/54；`./run.sh` 仍 `BUILD-OK` +
  `CORE-IS-LANGUAGE-NEUTRAL`；风格检查 120 文件 0 问题；单块与左右分各截一张图，人眼核过。
- 说法一并改掉：README 三处、`chat.lisp` 与 `gui.lisp` 的注释里「右侧」都成了「左侧」
  （历史上那几条「选了右侧常驻面板」的记录留着不动，那是当时的决定）。

### 2026-09-29 末（改版：目录与文件都是对象；面板跟随标签页；锚点继承）

用户看过第一版（下面「项目概念与聊天框」那一节）之后改了形态：**不要 project 这个概念**。

- **对象取代项目。** 目录与文件都是对象（`code/base/object.lisp`，取代已删的
  `project.lisp`），一个对象就是一个标签页的锚点。`*CURRENT-PROJECT*`、`PROJECT` 类、
  项目登记表全没了。界面上的「当前对象」由当前标签推出来（`BUFFER-OBJECT` 读缓冲区的
  `filepath`）。
- **面板跟着当前标签页走。** 面板永远显示当前标签页那条会话，于是删掉了「看项目聊天 /
  看本标签页聊天」两条命令（`C-M-C` / `C-M-S`）—— 只剩 `C-M-O` 打开一个目录或文件、
  `C-M-R` 进输入行。切标签（`SHOW-BUFFER`）与 frame 刚启用（`ENABLE-FRAME`）都调
  `REFRESH-CHAT-PANEL`。
- **会话锚定在目录上。** `CHAT-SESSION` 的槽从「项目/缓冲区」换成**锚点目录**（`ANCHOR`），
  会话登记表按锚点去重（同一个锚点共享同一条对话）。`CHAT-ANCHOR-FOR-PATH` 定这条规则：
  **目录对象挂它自己；文件对象从它所在目录往上找，取最靠根那个已有会话的祖先目录当锚点，
  一个都没有就挂它自己的目录。** dsh 那侧跟着改：`CHAT-WORKSPACE` 用锚点目录（dsh 的
  workspace 永远是目录，文件对象不当作 workspace）。
- **目录/文件标签页只做锚点**：不列目录（不做 dired）、不读文件内容、不写盘保存。`C-M-O`
  打开时造一个空缓冲区，filepath 记那条路径、正文只有一行路径。
- **修掉的两处**：`REFRESH-CHAT-PANEL` 原来写 `(FRAME:CURRENT-BUFFER FRAME)`，而那是
  **零参数**函数（读动态变量 `*ESCLADOS-INSTANCE*`）；`ENABLE-FRAME` 那一趟它还没绑在当前
  frame 上，于是「invalid number of arguments: 1」，窗口还没显示就整个崩掉 —— 改成
  `(FRAME:PRESENT-BUFFER FRAME)`。探针里另有一处括号不配（`LET` 少一个右括号，读到文件末尾
  才现形），补上。
- **随回合带给 AI 的正文只有当前页面那一块。** 收尾时补了两条规则：还没落盘的缓冲区也能挂
  AI（盘上没它这份文件，唯一办法是把正文放进消息里 —— dsh 只看 workspace 目录，工具是
  `bash`）；并且**只有它正处于当前页面时才传**，不在当前页面的缓冲区一律不传。落在
  `CHAT-ATTACH-CONTEXT`（`code/chat/chat.lisp`，只管把正文拼在问题前面，并记下「上次附过的
  那段」以去重）与 `CURRENT-PAGE-CONTEXT`（`code/gui/mcclim-esa/chat.lisp`，判定用
  `FRAME:PRESENT-BUFFER` 取当前页面，且只取**没有 filepath** 的缓冲区）。用户消息本身始终
  记原话。
- **验证**：`check-chat` 从 31 涨到 **54/54**（新增「对象登记、按路径去重、取所在目录、
  列祖先目录」与「锚点继承」一组断言：没有祖先时会话挂自己目录、目录对象不继承、打开某目录
  之后再开它下面的文件（含子目录）继承那个目录、有多个祖先会话时取最靠根的、文件与祖先目录
  共享同一条对话；另加一组「当前页面正文」：正文连名字一起带上、用户消息仍是原话、同一段不
  重复带、改了才再带、会话记着最近附过那段，空串/纯空白/不传 context 都不附）；
  `check-chat-harness` **11/11** 不变；真窗口探针 `probe-chat-panel.lisp` 重写为 **28/28**
  （新增「面板跟着当前标签页」「`C-M-O` 打开目录对象」「再开子目录里的文件时继承那个目录的
  会话」「当前页面正文随回合带上，换到文件标签页之后不再传」）；`./run.sh` 仍 `BUILD-OK` +
  `CORE-IS-LANGUAGE-NEUTRAL`；风格检查 117 文件 0 问题。

### 2026-09-29 收尾（文件读写；eikonal 文档 .eik）

> **这一节说的 `.eik` 格式当天就改掉了**（改成可运行的页面，见下一节）：「带版本头的
> S 表达式」「读时 `*READ-EVAL*` 绑成 NIL」「扩展登记一对编解码方法」都不再成立。
> 纯文本那一半、`C-x C-f` 那一组键、`filepath`、「改没改」比形式这些结论照旧。

上一节把文件标签页定成「只当锚点，不读内容」；这一节把它改成真的文件，并给文档立了一个
格式。

- **纯文本读写。** `C-x C-f` 找文件、`C-x C-s` 保存、`C-x C-w` 另存、`C-M-O` 打开一条
  路径 —— 目录仍是锚点标签页（只记路径，不列不读），文件把正文读进来（UTF-8）。
  `OPEN-PATH` 接住读盘的错误并在迷你缓冲里说一声：从命令里逃出去的错误会把窗口冻住。
  新文件在 `code/gui/mcclim-esa/files.lisp`（`OPEN-OBJECT` / `MAKE-ANCHOR-BUFFER` /
  `FIND-BUFFER-FOR-OBJECT` 从 `chat.lisp` 搬了过来）。
- **eikonal 文档（`.eik`）。** 正文是一串 Lisp 对象，写成一个带版本头的 S 表达式：
  `(:eikonal-document :version 1 :document ("文本" (:object 标签 …) (:line) …))`。
  行内对象（公式就是 item）原样保住；认得的对象**由扩展自己登记**（
  `DOCUMENT-OBJECT-FORM` 与 `DOCUMENT-OBJECT-FROM-FORM` 一对方法，公式与富文本各一对；
  颜色与文本样式这两种 CLIM 对象在 GUI 基础层 `base/document-forms.lisp`）。
  读的时候 `*READ-EVAL*` 绑成 NIL（`#.` 不执行），版本比认识的新的、没登记的标签、
  不认识的元素都报错并指名道姓。写读两边把 `*PACKAGE*` 绑在 CL-USER：读时没限定包名的
  符号要被 intern，intern 到编辑器自己的包里就成了污染。
- **自己写，不引持久化库。** 要人看得懂、能 diff、AI 能 `cat`，而 cl-store、cl-persistence
  那一类是不透明的；更要紧的是加载状态 —— 本机 quicklisp 里没有它们，装它们要把整套
  发行版拉进来，而 `code/` 现在不依赖任何 quicklisp 系统（全部收编在树内）。
- **「改没改」是问出来的，不是每键置位的标志。** `BUFFER-MODIFIED-P` 拿缓冲区**现在的
  文档形式**跟「上一次读写盘时那份」比（`BUFFER-SAVED-DOCUMENT`，读盘/写盘之后由
  `NOTE-BUFFER-SAVED` 更新）。比文档而不是比字符串：`.eik` 的缓冲区里有对象，字符串会把
  公式印成 `#<FORMULA …>`。理由：改动不止命令那一条路（REPL、扩展、以后的 undo 都会
  直接动缓冲区），逐个入口去置位一定会漏，比一次是纯函数、好审计（一个回合问一次）。
  于是 `insert-table.lisp` 里那句 `(setf (buf:needs-saving buffer) t)` 的 TODO 保持注释。
- **随回合带给 AI 的正文因此改了判定。** 原来是「还没落盘（没有 filepath）」，现在是
  **「跟盘上那份不一样」**：落盘的文件改了还没保存，正文必须带上，并在那句话里点明
  「还没保存」（AI 只能 `cat` 磁盘，照盘上那份旧内容回答等于骗它）；没改过的不带，
  让 AI 自己去读。判定在 `CURRENT-PAGE-CONTEXT`，拼与去重还是 CHAT 的
  `CHAT-ATTACH-CONTEXT`。
- **`.eik` 保不住的那一样（已知、有意）。** 「字符 + 装饰」那一路（`INSERT-DOCUMENT`
  对富文本的默认落法）在缓冲区里已经不剩对象 —— `document.lisp` 自己写着「插入是单向
  的」，而 `.eik` 只看 item，所以那样进去的富文本写出来只剩字符；**作为 item 放进去的**
  富文本与公式都保得住。这条有断言钉着（`check-rich-text-objects` 最后一条）。
- **验证**：新增 `check-file-io` **38/38**；`check-math-objects` 51 → **59**（公式写进
  `.eik` 再读回来：写的是表达式不是排好版的盒子，scale 与颜色都在）、
  `check-rich-text-objects` 14 → **22**（属性里的颜色与文本样式各走自己的编解码）；
  真窗口探针 28 → **36**（打开文件读到正文、没改过的不传、改了没保存的随回合传出去并
  点明「还没保存」、`C-x C-s` 之后盘上真的变了且不再传）；`check-chat` 54、
  `check-chat-harness` 11 不变；`./run.sh` 仍 `BUILD-OK` + `CORE-IS-LANGUAGE-NEUTRAL`；
  风格检查 121 文件 0 问题。
- **探针抓到的一个真 bug**：`MAKE-FILE-BUFFER` 漏设 `filepath` —— 文件读进来了，可它
  在别处看起来还是个没落过盘的临时缓冲区（于是 C-x C-s 去问路径、正文照传）。补上之后
  审计里也加了一条断言（打开文件造的标签页：filepath、正文、改动三样都要对）。

### 2026-09-29 收尾之二（.eik 改成可运行的页面）

用户看过上面那一版之后提了两条：名字要写上包名；`eik` 要能**直接载入运行**、返回一个
Lisp 对象（页面）。于是整个格式换掉 —— 比上一版**少**很多东西。

- **文件就是一个可运行的形式**：

  ```lisp
  (eikonal.base:document
    "第一行"
    :line
    (eikonal.math:make-math-formula '(= x 1)))
  ```

  头是构造函数 `DOCUMENT`（`code/base/file-io.lisp` 里那个 `(defun document (&rest elements))`），
  跑完得到一个 `DOCUMENT` 实例 —— **页面**。元素只有三类：字符串（文本）、`:line`
  （关键字，自求值，所以它在一个可运行的形式里也合法）、对象。
- **对象写成它自己的构造函数名加参数**，这件事由 **CL 标准的 `MAKE-LOAD-FORM`** 给出：
  不再是「扩展登记一对关键字标签的编解码方法」，因此**登记表、版本头、`*READ-EVAL*`
  守卫、`DOCUMENT-OBJECT-FORM` 那一对泛函数全没了** —— 读的一侧就是求值（Lisp 自己认
  构造函数），写的一侧就是问 `MAKE-LOAD-FORM`。公式那个方法在 `math-objects.lisp` 末尾
  （写的是表达式，不是排好版的盒子），富文本那个在 `rich-text.lisp` 末尾。**颜色与文本
  样式一句都不用我们写**：McCLIM 自己就有 `make-load-form`（颜色连名字一起保住，
  文件里是 `(climi::make-named-color '"red" …)`）。没写过方法的类写不出去，报错点它的名。
- **读就是跑**：`LOAD-DOCUMENT-FROM-STREAM` 与 LOAD 一样把 `*PACKAGE*` 绑在 CL-USER 上、
  一个形式求值一次、返回**最后一个**形式的值（必须是一个页面）；另有 `LOAD-DOCUMENT`
  （吃路径，返回页面）。`(load "x.eik")` 也能跑 —— 但它的返回值按标准只是「加载成功」
  （SBCL 给 T），**要那个页面对象就用 `LOAD-DOCUMENT`**。**打开一个 .eik 也是跑它**：
  与打开一个 `.lisp` 是一个道理，只该打开信得过的文件；这一条明写在 `file-io.lisp` 头里。
- **文档元素的写法跟着统一**：`INSERT-DOCUMENT-OBJECT` 多了 `:line` 一个方法；老的
  `(:line)` 写法落进「cons 是分组」那一条，照旧能用，但不再写它。
- 其余照旧：纯文本那一半、`C-x C-f` / `C-x C-s` / `C-x C-w` / `C-M-O`、`filepath`、
  「改没改」比**页面形式**（`DOCUMENT-FORM`）。
- **验证**：`check-file-io` 按新格式重写，**41/41**（含「CL 的 LOAD 跑它不出错」
  「`LOAD-DOCUMENT` 返回页面」「手写一个页面文件也能载入」「文件跑完给出的不是页面就报错」
  「可以先有别的东西，取最后一个形式的值」）；`check-math-objects` **59/59**、
  `check-rich-text-objects` **22/22** 都改成按新写法断言；`./run.sh` 仍 `BUILD-OK` +
  `CORE-IS-LANGUAGE-NEUTRAL`。

### 2026-09-29（项目概念与聊天框；同进程接 dsh）

> 这一节记的是**改版前**的形态（项目概念、`C-M-C` / `C-M-S`），已被上一节取代；留着看
> 思路的来路。

要做的三件事：把「项目」这个概念落进代码、做一个聊天框、准备接隔壁的 `dsh`
（`local-projects/dsh`，DeepSeek harness 的 Common Lisp 移植）。用户定的形态是
「指定一个文件夹为项目主目录，独立的 frame 是主聊天口，每个标签页还能开自己的聊天框，
同进程直连 dsh」。

**项目。** 新增 `code/base/project.lisp`（语言中立，不认识 CLIM）：一个 `PROJECT`
就是磁盘上的一个目录加一个名字，**只记目录、不读写文件**（文件读写不在核心里）。
按根目录去重（`MAKE-PROJECT` 反复打开同一个文件夹拿到同一个对象）、按名字/目录/符号
都能找、`*CURRENT-PROJECT*` 是当前项目。模式行现在显示「项目 · 缓冲区 (视图)」。

**聊天的模型与后端协议。** 新系统 `eikonal.chat`（`code/chat/`，只依赖 `eikonal.base`，
不认识 CLIM、也不认识 dsh）：`CHAT-SESSION`（消息序列、项目/缓冲区、后端、状态）、
`CHAT-MESSAGE`（角色、正文、种类、是否错误）、后端协议四个泛函数（名字、开、发、关）、
后端登记表，以及一个**不发任何请求**的假后端 `ECHO-CHAT-BACKEND`（供无窗审计与
「dsh 还没加载」时用）。`CHAT-SEND` 把用户那条与后端回来的那些按顺序记下；后端报错只
变成一条 `:error` 消息，聊天框照常。

**dsh 后端（同进程）。** 新系统 `eikonal.chat.harness`（`code/chat/harness/`）用隔壁
`dsh.boot.minimal-driver` 的入口：`%RESOLVE-CONFIG` + `BOOT-TREE` 装树、`CREATE-AGENT`
建 agent、`RUN-TURN` 跑一回合、`TURN-TRANSCRIPT` 读记录。**一个工作目录一棵树、一次
对话一个 agent**（树要读配置、写临时文件、起若干服务，不该每个聊天框各装一棵；agent
各自一份上下文，主聊天口与标签页互不串话）。这几处是它的**内部符号**（它只导出
START/STOP/MAIN/REPL 那一圈 socket 入口），这里故意直接用，理由写在文件头。
真跑模型要 `DEEPSEEK_API_KEY`（端点可用 `DEEPSEEK_BASE_URL`）。

**聊天框（界面）。** `code/gui/mcclim-esa/chat.lisp`：`CHAT-FRAME` 是一个**独立的
frame**（自己的窗口、自己的顶层循环），一次对话一个会话；`open-project-chat` 开主聊天口
（绑当前项目），`open-buffer-chat` 开当前标签页自己的那个（一个缓冲区至多一个，关掉再开
接着那段对话）。命令接进菜单栏与键：`C-M-O` 打开项目、`C-M-C` 主聊天口、`C-M-S` 本标签页
的聊天框。

**这一轮踩的坑（都在真窗口里，逐条记下来）**

- **聊天框的顶层必须自己 `ENABLE-FRAME`** ✗：ESA 的顶层循环开头就做这件事，而它不是
  `RUN-FRAME-TOP-LEVEL` 替我们做的。少了它，第一次重画就报「Sheet ... is not grafted」，
  顶层线程当场死掉 —— 窗口留着、画面不动、点它没反应。实测抓到过。
- **创建与运行 frame 必须在同一个进程里** ✗（与 `dev/repl/climacs-init.lisp` 同规矩）：
  SDL2 后端要求初始化 SDL2 的进程就是跑事件循环的进程，否则窗口画得出来、真实键鼠
  事件永远送不到。所以造 frame 与 `run-frame-top-level` 都放进同一个新进程。
- **不要用 ESA 的命令循环来读自由文本参数** ✗：走命令循环时，把命令叫起来的那次 Return
  会留在输入流里，被后面的 `ACCEPT` 当成「空输入 + 激活手势」，于是 `ACCEPT 'STRING`
  去插默认值 —— 默认值是 NIL 时插进去的**字面就是 "NIL"**，真发出去过一条正文为 "NIL"
  的消息（审计当场抓到）。
- **不用命令循环、直接调 `ACCEPT` 也不行** ✗：每一次调用都在内部报
  「The function COMMON-LISP:STREAM is undefined」。同一个调用在编辑器里从来没被跑通过
  （树里别的带提示的命令参数都有默认值，Return 直接吃默认值，从不真读文本），病根在
  McCLIM/ESCLADOS 的输入编辑那一套里。
- **于是自己读手势** ✓：像 `READ-TOKEN` 那样在迷你缓冲上 `READ-GESTURE`，可打印字符
  累积、退格删、Return 结束，每读一个手势重画整行（`READ-MINIBUFFER-LINE`，聊天框与
  `C-M-O` 打开项目共用它）。`ACTIVATION-GESTURE-P` 对**裸字符**手势未必认得（它内部走
  `EVENT-MATCHES-GESTURE-NAME-P`，而那个对裸字符不可靠 —— esclados 的输入层注释里记着
  同一件事），所以 `#\Return` / `#\Newline` 自己再判一次：少了这一判，打字进去、
  按 Return 不结束，消息发不出去（实测）。
- **`com-open-project` 第一版写错了** ✗：它把目录声明成带提示的字符串参数
  `(directory 'string :prompt "Project directory")`，于是**照样**落进上面那条坏掉的
  ACCEPT —— 菜单里点「Open project」和按 `C-M-O` 都会当场报错，等于项目这个概念在界面上
  根本设不了 ✗。改成无参数命令、用 `READ-MINIBUFFER-LINE` 自己读目录名（空串算取消），
  真窗口里合成按键验过 ✓。**教训**：这个树里凡是要用户敲一段自由文本的地方，都只能走
  自己读手势那条路。
- **对话面板不要给 `:WIDTH`/`:HEIGHT`** ✗：那是「用户指定」，会压过 McCLIM 按输出历史
  算出来的尺寸，面板于是变成 `+FILL+` = 10^18 见方（实测 `1.0d18x1.0d18`），换行宽度
  也就没有意义。不给的话 scroller 按视口给宽度、按内容给高度。

**这一轮的收获** ✓：`code/gui/mcclim-esa` 的 `frame-standard-input`、命令表、
`adopt-frame`（`FRAME:WINDOWS` 那张表）三处一接线，ESA 的顶层循环就把窗口、显示函数、
事件队列全都照顾到了；`PANE-MIXIN` 必须混进对话面板，否则 `EXECUTE-FRAME-COMMAND`
的 `:AFTER` 方法写「上一个命令」时会报 `NO-APPLICABLE-METHOD`。

**验证**

- `check-chat` **31/31**（项目 12 项 + 消息/回合/脚本/报错/按缓冲区独立/登记表 19 项），
  `check-chat-harness` **11/11**（一棵树、两个 agent、两个回合不重复记旧答复、拆树后表空）。
- `dev/repl/probe-chat-frame.lisp` **18/18**（真窗口 + 合成按键，**当晚被
  `probe-chat-panel.lisp` 取代**，见下面那条后补）：聊天框开起来、窗格齐、
  对话面板画出了字（正文区 1467 个暗像素）、打字→Return→会话多出「用户 `probe-input`
  + 助手 `echo: probe-input`」两条、面板跟着重画（1467 → 2477）；编辑器里
  `C-M-O` + 路径 + Return 把当前项目设成了敲进去的那个目录（不是漏出来的 NIL）、
  且复用登记表里同一个项目对象；`C-M-S` 开出了绑着**当前缓冲区**的聊天框（范围
  `:buffer`），再按一次还是那一个（不会开出第二个窗口）；`C-M-C` 在关掉旧的之后
  开出了新的主聊天口，会话绑着当前项目。
- 回归（真窗口、常驻 REPL）：`test-tabs` 20/20、`test-modes` 66/66、`test-split-layout`
  18/18；十五套审计全部失败数 0；风格检查 117 文件 0 问题；`./run.sh` 的
  `BUILD-OK` + `CORE-IS-LANGUAGE-NEUTRAL`（核心没有把 `eikonal.chat.harness` 拖进来）。

**还没做的**：聊天回合是**同步**的（dsh 这个移植里没有事件循环，`RUN-TURN` 返回时回合
才跑完），所以等回答时窗口不动、也看不到流式输出；对话面板不做「自动滚到底」；
`ECHO` 假后端在没加载 dsh 时会顶上（窗口里写了用的是哪个后端）；每标签页的聊天框在
它的缓冲区关掉之后仍留在屏幕上。

**后补（同日）：依赖改成整个 dsh。** `eikonal.chat.harness.asd` 的 `:depends-on` 不再逐个
点 `dsh.boot.minimal-driver`、`dsh.core.agent`、`dsh.core.session`，而是写成 `"dsh"`。
那是 dsh 检出里的伞形系统，它自己的 `dsh.asd` 只列 58 个系统的名字、没有组件，代码
引用到的三个都在这份名单里。核对过名单与树里的主系统逐一对得上（59 个，含伞自己，
无漏也无多）。`check-chat-harness` 11/11 仍通过，`./run.sh` 仍是 `BUILD-OK` +
`CORE-IS-LANGUAGE-NEUTRAL`。

**后补（同日）：汉字不再是方框。** 用户开起编辑器看了一眼就关掉，说「有方块」。抓真窗口
的截图（`write-ppm` 抓镜像）看清了：编辑器窗口本身一个方块都没有（菜单栏、标签
`*scratch*`、模式行 `*scratch* (fundamental)` 全是 ASCII），方块全在**聊天框**里 ——
面板上本该是「后端：echo    范围：eikonal」的那行画成了 `□□□echo    □□□eikonal`，
「按 Return 写一条，回车发出。」画成了 `□ Return □□□□□□□□`。

根因不在那几行界面代码，而在渲染栈：McCLIM 的 `zpb-ttf:find-glyph` 对字体没有的码位
一律回**字形 0**，也就是 .notdef 空框，而 DejaVu 一个汉字都没有。所以修在
`extensions/fonts/mcclim-native-ttf.lisp` 的 `make-glyph-pixarray`：主字体没有这个字符
就问第二个字体要字形（默认 `/usr/share/fonts/truetype/arphic-gbsn00lp/gbsn00lp.ttf`），
缩放按各自的 units/em 换算。这是**逐字符回退**，不是换字体族：西文仍由 DejaVu 画，
汉字由第二个字体画，正文区、模式行、聊天框一视同仁。

选第二个字体的两条要求，实测定的：西文与汉字都得有（不然一个东西的方块换成另一个
东西的方块 —— 先试的 Droid Sans Fallback 就只有汉字，`A`/`i`/`W` 全落到 .notdef），
以及必须是**纯 .ttf**（Noto CJK 是 PostScript 味的 .ttc，zpb-ttf 直接拒开：
「OpenType font with PostScript outlines not supported」）。

踩的坑：第一版把字形换过去了，**光栅化那一步却还在用主字体的缩放**
（`transf` 里写死 `units->pixels`），于是回退字形被画成半大、缩在字身框左上角，
标点干脆看不见。改成 `scale` 之后才对。「画小了」与「没画出来」长得像，是靠放大截图
逐字读才分开的。

验证：聊天框那两行现在读出「后端：echo    范围：eikonal」「按 Return 写一条，回车发出。」，
正文区插进「中文混排」也正常；十五套审计失败数全 0，`./run.sh` 的 `BUILD-OK` +
`CORE-IS-LANGUAGE-NEUTRAL`，风格检查 117 文件 0 问题。**还没验**：方块字与西文混排时
行高仍按主字体算（汉字比 DejaVu 高，暂未见裁切），以及按字体族显式指定的路径
（`(make-text-style "AR PL UMing CN" …)`）依旧报错，那要另做 fontconfig 那一层。

**后补（同日）：聊天从独立 frame 改成右侧常驻面板。** 用户要的是「不开新窗口，开标签，
参考 Trae 的聊天窗口和文本编辑的构型」。两条路（正文区的一个标签 / 右侧常驻面板）里选了
**右侧常驻面板**，并要求把同步回合一起改成后台线程 —— 面板进了编辑器窗口之后，同步回合
冻的就不是一个聊天窗口，而是**整个编辑器**。

于是删掉 `CHAT-FRAME` 那一整套（自己的窗口、顶层循环、线程、迷你缓冲、命令表），面板
变成 climacs frame 自己的两个窗格：对话面板 + 输入行，横向排在一个六级嵌套的布局里
（`vertically(tab-bar, horizontally(window, chat), status, minibuffer)`）。`C-M-C` / `C-M-S`
从「开窗口」变成「换面板显示的会话」，多一个 `C-M-R` 写一条。

三个坑，都是实测才看清的：

- **两个读取者会抢同一串按键**。第一版给输入行配了自己的读取线程（照搬原来那个 frame
  的做法），结果它把打字**全吃掉**了：编辑器一个字都收不到，聊天输入行上却出现
  「Message: x」。这棵树里 `READ-GESTURE` 读的那串事件是**整个 frame 共享的**，不是每个
  窗格一份（`DISTRIBUTE-EVENT` 只决定事件排进哪个窗格的队列，读的时候却不是按窗格分的）。
  改成 `C-M-R` 时**在命令里同步读一行** —— 与 `M-x` 提示参数同一条路，只有一个读取者。
- **横向 rack 会把余量按 +FILL+ 分掉**。只给面板一边 `:width 560`，实测面板拿到 912、
  文本区被挤到 652；两边都给具体值（文本区 = 1600 − 560）才对得上。
- **`PROJECT-CHAT-SESSION` 第一版永远返回 NIL**：它用
  `(EQ (AND *PROJECT-CHAT-SESSION* …) PROJECT)` 判断「换了项目没有」，而在「会话还是
  NIL、项目也是 NIL」时 `(EQ NIL NIL)` 为真，于是判定「已经有了」直接返回 NIL。命令跑了、
  没报错，面板却一直空着 —— 查了半天才想到是这里。

同时把回合一分为二（`CHAT-BEGIN-TURN` + `CHAT-FINISH-TURN`，`CHAT-SEND` 仍是同步内核，
审计仍走它）：界面记下用户那条立刻重画，真正阻塞的那一半丢到另一个线程，回来再重画。

验证：`dev/repl/probe-chat-panel.lisp` **9/9**（真窗口 + 合成按键）—— 面板 548~560 宽、
文本区 1016、`C-M-C` 后面板拿到项目会话、`C-M-R` 之后输入行出现 `Message: ` 提示、打字
回车后会话里是「用户 `panel hello`」与「助手 `echo: panel hello`」、回合回到空闲、之后
编辑器照样把 `abc` 收进缓冲区、`C-M-S` 切到绑着当前缓冲区的会话。回归：十五套审计失败数
全 0（`check-chat` 31/31、`check-chat-harness` 11/11 不变），`./run.sh` 的 `BUILD-OK` +
`CORE-IS-LANGUAGE-NEUTRAL`，风格检查 117 文件 0 问题。**还没验**：从别的线程重画对话面板
（`REDISPLAY-FRAME-PANE`）与命令循环自己的重画可能撞上，实测没看到问题，但没做过压力测试。

**后补（同日）：输入行改成「点进去就能打字」。** 上一版让 `C-M-R` 在命令里同步读一行，
代价是写消息那几秒编辑器不响应别的键。这版把输入行做成 Trae 那样的输入框 —— 一个字
一个字地收，不用「等一行读完」。

做法是换命令循环**查哪张表**，不是再开一个读取者。顶层循环每轮都重新求值
`(COMMAND-TABLE FRAME:APPLICABLE-COMMAND-TABLE)`（esclados 的 top-level.lisp 把这句话
写在循环体里），所以让 `FIND-APPLICABLE-COMMAND-TABLE`（gui.lisp）在人点中面板输入行时
返回一张新的 `CHAT-INPUT-TABLE` 就够了：那张表把可打印字符绑到「往输入行尾巴上追加一个
字」、`Return` 绑到发出、`Escape` 绑到退出、退格绑到删字，并且**继承 GLOBAL-TABLE**，
所以人在输入行里还能按 `C-M-C` / `C-M-S` 换会话、`C-M-N` 开标签。点一下文本区（任何
`TEXT-PANE` 上的指针按下）就把开关关回去。打字期间**缓冲区一个字都不长** —— 探针专门
验了这一条（缓冲区前后都是空串，输入行上是 `panel hello`）。

另外把输入行上正在写字的样子改得一眼能认：铺一条淡黄的底色再写 `Message: …`。

验证：`probe-chat-panel.lisp` 从 9 项扩到 **15/15** —— 新增「打字进输入行而非缓冲区」、
「退格删一个字符」、「发完输入行空了、人还在输入行里」「`Escape` 退出之后编辑器重新
收键」（缓冲区 `"" → "abc"`）。回归不变：十五套审计失败数全 0，`./run.sh` 的 `BUILD-OK`
+ `CORE-IS-LANGUAGE-NEUTRAL`，风格检查 117 文件 0 问题。

**这时还没做**：`CHAT-INPUT-TABLE` 只绑了 ASCII 32–126（与编辑器的 `ascii-insert-table`
一样，见 insert-table.lisp），打汉字会报「is not bound」—— 渲染那一侧汉字已经能显示，
输入这一侧还没做。**这一条随后就修了，见下一节。**

**再后补（同日）：汉字能输入了。** 上一条说的限制修掉了，而且不是只修聊天 —— 输入这一侧
原来缓冲区与聊天输入行**都**打不了汉字（两张表都只逐个绑了 ASCII 32–126）。

修的地方是 ESA 早就留好的口子：`COMMAND-FOR-UNBOUND-GESTURES`。它在
`PROCESS-GESTURES` 里这样被用（esclados 的 command-processing.lisp）

```
(item (or (find-gestures-with-inheritance gestures command-table)
          (command-for-unbound-gestures command-processor gestures)))
```

也就是说「一条命令都没匹配上」的按键会交给这个方法，它返回一个命令就按那个命令跑、
返回 NIL 才报 `unbound-gesture-sequence`。于是 `climacs` 上实现它：**只要这个手势是个
`GRAPHIC-CHAR-P` 的字符**，人待在聊天输入行里就返回 `(COM-CHAT-INSERT 字符)`，否则返回
`(COM-INSERT-ITEM 字符)`。汉字、以及任何非 ASCII 的可打印字符，两边都收得下了。

顺带把 `CHAT-INPUT-TABLE` 里那圈逐字符绑定删了：可打印字符现在统一走这个口子，
那张表只剩 Return / Newline / 退格 / Escape 四条。

这个方法**上游没导出**（它自己的文档字符串写着「子类该实现它」，导出列表里却没有），
所以在 esclados 的 `command-processing/packages.lisp` 里加了这一行导出（§3.3 第 4 处
改动），而不是用 `::` 去实现它。

验证：探针从 15 项扩到 **18/18**，新增「编辑器里送两个汉字过去，缓冲区从 `"abc"` 变成
`"abc汉字"`（不再是 is not bound）」「汉字之前的内容还在」「聊天输入行里送两个汉字，
输入行上是 `"你好"`」。回归不变：十五套审计失败数全 0，`./run.sh` 的 `BUILD-OK` +
`CORE-IS-LANGUAGE-NEUTRAL`，风格检查 117 文件 0 问题。

**还没验的是输入法那一段**：合成按键证明的是「一个汉字手势会变成插入那个字」，真键盘上
还要输入法把候选字交给 SDL2 的 textinput 事件 —— 那一步在这台机器上没试过。

### 2026-09-28 又续之三（⊕/⊗ 改走区域代数：孔保留、边缘抗锯齿）

用户接着报「圆圈有点锯齿」。上一轮为修「大黑圈」自己写了个逐扫描线的奇偶填充
（`fill-contours-even-odd`），孔是对了，但它用 `draw-rectangle*` 逐整数行画横条，边缘是
**硬边**，圆环看着就是台阶。方案定为「改走 McCLIM 自己的区域代数，让光栅器去填」。

**先做小验证**（临时探针，用完即删）：拿 ⊕ 的真实轮廓（`uni2A01.v1`，5 条）分别试
`region-union` / `region-difference` / `region-complement`。结论：`region-complement` 会
**爆栈**（`storage-condition`，`handler-case` 接不住，禁用）；`region-difference` 可用，
`region-union` 的结果再参与 `region-difference` 也可用。关键一次修正是**符号方向**：LM 走
CFF/PostScript 约定，外轮廓逆时针，经我们那个「CLIM 的 y 向下」翻转后，**外轮廓的有向面积
是负的**（⊕ 的外圆 −1335239、4 条十字臂 +234792 各）。按正负分「实心/孔」正是把它分反才
一度什么都没画出来。

**做了什么**

1. **`draw-glyph-outline` 的多轮廓分支改走区域代数**：对每条轮廓 `make-polygon*` 造区域，
   求**对称差**（新的 `region-xor` = `union(diff a b, diff b a)`；几何包里有
   `region-exclusive-or` 但没导出，这里自己拼），`draw-design :filled t` 交给光栅器。
   对称差正是奇偶规则要的语义 —— **被奇数条轮廓包住的点才涂**，所以 ⊕（5 条：圆盘减四条
   十字臂）、⊗（同构）、⊙（3 条：圆环加孔里一个点，**嵌套两层**）都对，且边缘自带抗锯齿。
   单轮廓字形（括号、根号、∪/∩/∮）仍走 `draw-polygon*` 不变。`fill-contours-even-odd` 删掉。
2. **审计加一条抗锯齿断言**（`outline-partial-pixels`）：画一遍 cmex 的字形，数**既非全黑
   也非底色**的部分覆盖像素。实测 ⊕=272、⊗=267（老的逐行填充是 **0**），所以这条在旧行为下
   必然变红。原来那条「圆环是空心的」覆盖率断言保留（⊕=0.28、⊗=0.24，实心圆约 0.78）。

**验证**：`check-math-forms` 从 152 涨到 **153**；typesetting 自己的 639/639 不掉；风格检查
105 文件 0 问题（新探针已删）；`./run.sh` 的 `BUILD-OK`。窗口重开，第 6 节的 ⊕/⊗ 是带抗锯齿
的圆环，不再是黑圈，也没有台阶。

### 2026-09-28 又续（用户报的三条：sum 的上限、根号粗、to 不显示）

用户看过窗口，报了三条：「`sum_i^n`，n 不在 sum 上面」「根号比较大的时候比较粗」
「`lim_{x\to0}`，to 没显示」。逐条量下来，一条是 demo 写错，两条是真 bug。

**1. n 不在 sum 上面 —— demo 把上限写漏了，引擎是对的。** 离屏量 `(big sum i n B)`：
盒子是
```
VLIST   HLIST(CHAR n) 在 y=819203   ← 上限，在上
        HLIST(CHAR ∑) 在 y=0
        HLIST(CHAR i) 在 y=-773236  ← 下限，在下
```
也就是 `n` **本来就叠在上面**。用户看到的那个式子来自 `demo-formulas.lisp` 第 89 行
`(big sum i 1 n (frac 1 (^ 2 i)))` —— `big` 的签名是 `(big NAME lower upper BODY...)`，
于是 `lower=i`、`upper=1`，**`n` 掉进了 body**（排在 Σ 右边）。这与上一轮 Euler 公式
的 ∞ 是同一类错误。改法是照 TeX 的 `\sum_{i=1}^{n}` 写：下限给一个表达式
`(= i 1)`、上限给 `n`，即 `(big sum (= i 1) n (frac 1 (^ 2 i)))`；`prod` 那行同理。

**2. 根号比较大的时候比较粗 —— cmex 的根号设计没有走轮廓。** 排版盒里长大的根号用的是
cmex 的设计（`(sqrt (frac a b))` 是 cmex 114 = 24pt），而 `draw-glyph-outline` 的轮廓表
`*cmex-fence-glyph-names*` 只列了括号，没有根号，于是回退到「把显示字体的 U+221A 缩进
24pt 的盒里」——笔画跟着放大，就粗了。这与上一轮括号是同一个毛病。改法：把轮廓表的
范围扩到**长大的根号**（cmex 112..115 = 12/18/24/30pt 的 surd 设计，外加可扩展件 116/117/118），
变量与函数相应改名 `*cmex-outline-glyph-names*` / `cmex-outline-name`。LM 的名字
（`radical.v1..v4`、`uni23B7`、`radical.ex`、`radical.tp`）在 `glyph-paths.lisp` 里本来就有。
10pt 的根号（cmsy 112）不动：它就是按自己的大小画的，没有变粗。

**3. to 没显示 —— 重音的缩放劫持了关系箭头。** `(lim (to x 0) …)` 里的 `to` 走别名表
解析成 `rightarrow`（cmsy 33），组件也画了出来，但 `DRAW-TRACE` 说它被画成了 `size=5`：
墨迹盒表按**码位**索引，而 U+2192 既是 `\to`（关系，按自己大小画）又是 `\vec`（重音，
必须缩进重音的小盒，上一轮为它把 `(250 -750)` 塞进了 `*ink-boxes*`）。一张按码位的表
没法同时说两件事，重音的缩放就把关系箭头也缩到了 5px —— 屏幕上几乎看不见。改法：
新增按 **(字体 . 槽位)** 索引的 `*ink-boxes-by-code*`，`\vec` 的数值挪进去（cmr 23），
`\to`（cmsy 33）不再有墨迹盒，按自己的大小画。查询收进 `glyph-ink-box`。

**验证**

- `check-math-forms` **135/135**（上一轮 126，新增 9 条 = 2 条 sum 叠放（叠在上抬高
  asc 且不加宽，排到右边会加宽）、2 条 `to`（墨迹盒按槽位分开、`(to x 0)` 的墨迹比
  `(list x 0)` 多）、4 条长大根号轮廓（12/18/24/30pt 各一条，量墨迹落在盒里）、
  1 条嵌套分数根号的整式墨迹）。
- **旧行为下会红**（反证脚本已删）：把 U+2192 的墨迹盒放回按码位那张表，`glyph-ink-box`
  的 cmsy 33 报 `(250 -750)`，`to` 那两条变红（`(to x 0)` 从 56 px 掉回 44 px）；
  把根号从轮廓表里去掉，`cmex-outline-name` 的 cmex 114 报 NIL，4 条根号轮廓断言报
  「一点墨迹都没有」，画 cmex 114 的墨迹是 0 px。sum 那两条**解释**的是既有正确行为
  （引擎没改），拿旧代码跑也过，它们钉的是这个行为不再回退。
- 回归：`check-math-objects` 51/51、`check-formula-inline` 0 失败、`check-rich-text-objects`
  15/15，另五套审计失败数全 0；typesetting 自己的 **639/639**；风格检查 105 文件 0 问题；
  `./run.sh` 的 `BUILD-OK` + `CORE-IS-LANGUAGE-NEUTRAL`。
- **真窗口**：`dev/repl/demo-formulas.lisp` 第 6 节的 sum/prod 改成 `(= i 1)` 下限 +
  `n` 上限，根号与 `lim (to x 0)`（第 8 节）那几行原样铺进去（看一眼：`\sum_{i=1}^{n}`
  的 n 在 Σ 正上方、大根号是细的、`\lim_{x\to0}` 有箭头）。
- 随后按用户要求把 demo **扩成 55 行十节**，逐节覆盖 `math-objects.lisp` 文件头那张形式表
  里的每一种写法（数字与比例、算术与关系含 ASCII 拼法、上下标与根号与二项式、十个重音、
  括号各套矩阵、大运算符的上下限叠放与在右边、矩阵与方程组与行列式、函数名与 lim 与
  div/mod、希腊字母与符号表、六个真式子）。开窗前用一份临时脚本把每个公式**逐条量过**
  （`@@@ formulas=… bad=0`），确认没有一条写法会报错。

### 2026-09-28 又续之二（第 5、6 节乱码：大运算符的显示器变体槽位、冷门括号的扩展件）

用户看了扩出来的 demo，报「5 和 6 乱码」。逐条打字形映射，是两个独立的问题。

**1. 大运算符的显示器变体没映射（第 6 节）。** display style 会沿 cmex10 的 NEXTLARGER
链把算子换成**另一档槽位**：`\sum` 80→88、`\prod` 81→89、`\int` 82→90、`\bigcup` 83→91、
`\bigcap` 84→92、`\bigoplus` 76→77、`\bigotimes` 78→79、`\oint` 72→73、`\coprod` 96→97。
盒子里带的是那一档，而这些槽位**不在符号表里**（符号表命名的是基座）。修之前它们退到排版
引擎那张预览表 `*cmex-glyph-unicode*`，而那张表的 88..95 条目是**按槽位猜的**：它把 91 当
积分、92 当求和，于是 `\bigcup` 画成积分、`\bigcap` 画成求和；表里没有的 73/75/77/79/97
则按码位当字符问显示字体，出来是 `I` `K` `M` `O` `a`。修法：`formula.lisp` 新增
`cmex-larger-chain`，把**基座与整条链的所有槽位**都答成基座的字形（`*symbols*` 里 family 3
的条目，加两个没有名字的 `\int`/`\oint`）；排版引擎那张表的 88..95 也一并改对，两处渲染
因此一致。实测：cup 91 → U+22C3、cap 92 → U+22C2、coprod 97 → U+2210、oplus 77 → U+2A01、
otimes 79 → U+2A02、oint 73 → U+222E。

**2. 冷门括号只有可扩展件、没有件字形（第 5 节）。** `lgroup`/`rgroup`、`lmoustache`/
`rmoustache`、`bracevert`、上下箭头、双竖线在 cmex 里**没有整档设计**，排版时是由一堆
**扩展件**拼出来的（`(delim lgroup …)` 的盒子是 cmex 56/57/58/59/62 …）。这些件槽位同样
没有字形映射，画出来是 ASCII（`8` `9` `:` `;` `>` `z` `?`）。件字形的对照表（CM 的件槽位
→ LM 的 `uni23A7`… 一套）还没做，容易猜错，所以这次**只摘不修**：demo 第 5 节去掉这几个
冷门括号，改铺一行说明；普通括号/方括号/花括号/取整/尖括号用的是**整档设计**（12/18/24/30pt），
不受影响。顺带记下大小写那个坑：`(delim Vert …)` 里 `Vert` 是普通符号，`name-key` 会把它
**小写化**成 `vert`（单竖线）——要大写那档得写 `:Vert`。

**3. 第 6 节空框 —— 显示字体没有那些字形，第二字体又装不了。** 字形答对之后用户接着报
「6 节有空框」：∪ ∩ ⊕ ⊗ ∐ ∮ 的码位是 U+22C2/C3、U+2A00..、U+222E，**DejaVu Serif
里没有**（`symbols-unicode.lisp` 给这些条目标的就是 `:free-serif`）。唯一有它们的第二
字体是 `FreeSerif.otf`（CFF/PostScript 轮廓），而 McCLIM 的字体层用 `zpb-ttf`，只收
TrueType 轮廓 —— 真去取就报 `UNSUPPORTED-FORMAT: OpenType font with PostScript outlines
not supported`（比空框更糟：整条公式画不出来）。所以走**渲染器自己画轮廓**那条路：
`gen-glyph-paths.py` 的 `BASES` 加上这些 n-ary 算子的码位（`22C2/C3`、`2A00..2A06`、
`22C0/C1`、`2210`、`222E`），生成的字形 169 → 191；`*cmex-outline-glyph-names*` 与排版
引擎的 `*cmex-glyph-names*` 各加「基础档 + 显示器档」两条（`uni22C3` / `uni22C3.v1` 等）。
一个例外要单独处理：**∮ 的 LM 设计比 CM 的盒宽**（基础档 665 units、显示器档 999 units，
对 cmex 72 的盒约 4.7pt），按自然大小画会露出盒外 1.6px；于是 `draw-glyph-outline` /
`outline-polygons` 加了**横向像素尺度**（按前进宽度贴合盒宽），括号与根号的 LM 前进宽度
本来就等于盒宽，横向尺度与纵向相同，行为一点没变。

**4. 第 6 节最后两个是「大黑圈」—— 多轮廓字形被逐条轮廓填充。** 用户接着报「6 里面最后
两个是大黑圈」，指的是 ⊕ 与 ⊗。它们和 ∪ ∩ ∮ 不一样：⊕ 的字形有 **5 条轮廓**（圆环的外圈
与内圈、十字的三块），而 `draw-glyph-outline` 原先把**每条轮廓各画一遍再 `:filled t`** ——
圆环的外圈单独一填就是实心圆，内圈再填也是实心圆，结果整个变成黑圆盘（十字也埋在里头）。
∪ ∩ 与括号/根号都只有 **1 条轮廓**，所以一直没事。**第一版修法**是把所有轮廓并成**一个**
多边形填充 —— 结果更糟，用户接着报「里面有黑色地带」：CLIM 对自交多边形用**奇偶规则**
（`specification/regions.tex`：`a self-intersecting polygon uses the odd-even winding rule`），
把多个轮廓拼成一个点列就多出**跨接边**，奇偶规则把这些边也当成穿越，于是整片区域被涂黑。
最终改法是自己**逐扫描线按奇偶规则**填（`fill-contours-even-odd`：每行求与所有边的交点、
排序、按奇偶配对画横条），孔自然出现，轮廓之间不存在任何边；单轮廓字形仍走 `draw-polygon*`。
判据用**墨迹覆盖率**（墨迹像素 / 墨迹外接矩形）：实心圆 ≈ 0.78，修完 ⊕=0.33、⊗=0.34，
单轮廓的 ∪ 是 0.17。**「墨迹落在盒里」那条抓不到它** —— 实心圆也在盒里；这和前面「空框
也有度量」是同一类断言盲区。渲染成 PNG 肉眼核对过：⊕ 圆圈带十字、⊗ 圆圈带叉、∪ 是 U 形，
无黑块。

**验证**：`check-math-forms` 从 136 涨到 **152**（12 条 n-ary 轮廓「墨迹落在盒里（容差
1px）」，含基础档与显示器档；3 条整式版：带上下限的 `\bigcup`/`\bigoplus`、`\oint`；
1 条「⊕/⊗ 的圆环是空心的」用覆盖率）；typesetting 自己的 639/639 不掉；风格检查 105 文件
0 问题；`./run.sh` 的 `BUILD-OK`。窗口里第 6 节的 ∪ ∩ ⊕ ⊗ ∐ ∮ 现在是轮廓，⊕/⊗ 也不再是
黑圈。

老实说，这一串里第 5 节的冷门括号**只摘没修**（件字形那个缺口留在明处），第 6 节两处
（空框、黑圈）是**真修**：都记在案。

### 2026-09-28 再续（括号改画 CM 自己的轮廓）

上一轮把「借来的字形按实测字宽居中」之后，长大的花括号不再越出盒了，但**形状还是不对**：
它依旧是把文字字体（DejaVu）的 `{` 按盒高缩放出来的一砣，而 CM 的高花括号是**只长高不长胖**
的设计（24pt 花括号宽 7.5pt、笔画细）。用户看过窗口说「按这个方案修复括号问题」，于是把
定界符改走 **LM 轮廓**那条路 —— SVG 渲染器（`typesetting/src/render.lisp`）一直就是这么画的。

**先纠正我自己说错的一句**：我先前讲「编辑器侧没有贝塞尔和多边形能力」。错了。我只 grep 了
本项目自己的目录（`code/gui/`、`typesetting/src/`），没查仓库里的 McCLIM fork —— 它被整体
改名成 `eikonal.*`，`eikonal.clim` 就是原来的 `clim` 包。实测（`find-symbol`）它导出
`DRAW-POLYGON` / `DRAW-POLYGON*` / `WITH-SCALING` / `WITH-TRANSLATION` /
`MEDIUM-DRAW-POLYGON*`。而且这里**不需要原生贝塞尔**：`glyph-paths.lisp` 里的路径只用了
`M L H V C Z` 六种**绝对**命令，按参数采样展平成折线交给 `draw-polygon*` 就够了。

**做了什么**

1. **轮廓数据补齐**（`typesetting/tools/gen-glyph-paths.py`）：`BASES` 原先只有
   ∑∏∫√ 和 `( ) [ ] { }`，加上 ⌊⌋⌈⌉、⟨⟩、`|` `‖`、`/` `\` 重新生成，条目 82 → 169。
   顺手验证了两件事：改之前先原样跑一遍，输出与已提交的文件**逐字节相同**（只差
   `in-package` 那一行是改名前的旧包名），所以这次是一次**纯新增**；而 LM 的
   `.v2/.v4/.v6/.v7` 正好是 12/18/24/30pt，与 `CM-METRICS.LISP` 装的 CM 变体链一一对应。
2. **画**（`formula.lisp` 新一节「Fences: Computer Modern's own outlines」）：
   `*cmex-fence-glyph-names*`（46 个槽位）、一个 SVG 路径读入器、de Casteljau 采样展平、
   `draw-glyph-outline`。映射与 SVG 渲染器同一套（`unit = 设计尺寸/1000`、字形墨迹底边贴住
   盒深、TeX 的 `shift_amount` 收尾），两个渲染器因此画出来一致。`draw-char` 先试轮廓，
   没有才退回原来的文字字形那条路。
   只对 **cmex**（长大那一档）生效。竖线 `|`、斜杠 `/` `\` 不走轮廓 —— LM 给它们的台阶
   （`divides.v1` 12.02pt、`slash.v1` 13.10pt）与 CM 的 12/18/24/30 对不上，没有尺寸能匹配。

**这轮踩的坑（都记下来）**

- **`(third (third entry))` 取的是 bbox 的 x1，不是 y0**。轮廓数据是点对表
  `(名字 前进宽 (x0 y0 x1 y1) . 路径)`，y0 是**第二个**。这一错，整个字形下移
  `(x1 − y0) = 31.9px` —— 与实测的 32px 完全吻合（花括号画到了盒底下面）。是打了中间量
  才定位的：算式手算给出 319（正是盒底），实测 350。
- **表要按字体查**：表是按 **cmex 槽位**编的，而槽位 105 在 cmex 是方括号、在 cmr 是字母
  `i`。第一版没看字体，于是 `\sin` 里的 `i` 画成了方括号、`+`（cmr 43）画成了尖括号、
  `big sum` 里的 `n`（cmmi 110）画成了花括号 —— 审计当场报了 4 条「墨迹不越出盒」，连
  **非括号的式子**都开始越出。加了字体判断（`fence-outline-name`）。
- `t` 是 CL 常量，不能当 lambda 参数名（那个参数改叫 `time`）；`parse-number` **不是** CL
  的函数（我凭印象写的），改用 `read-from-string` 并绑掉 `*read-eval*`。

**验证**

- 四份数学审计：`check-math-forms` **126/126**（上一轮 114，新加 12 条 = 字体判断 1、
  轮廓表一致 1、8 个槽位的「墨迹正好落在盒里（容差 1px）」、括号式子 2 条紧容差墨迹）、
  `check-math-objects` 51/51、`check-formula-inline` 失败数 0、`check-rich-text-objects`
  15/15；typesetting 自己的套件 **639/639**；风格检查 105 文件 0 问题；`./run.sh` BUILD-OK。
- **旧行为下会红**：把入口改回「不试轮廓」、并把取轮廓名改回不看字体，**9 条变红** ——
  字体判断那条的明细打出 `cmr 105 -> "bracketright.v4"`（串字体就是这个样子），另外 8 条是
  轮廓像素（`一点墨迹都没有（没走轮廓那条路）`）。
- **形状的凭据是图，不是断言**：把七种括号逐个渲染成 PNG 看一眼 —— 花括号、圆括号、方括号、
  尖括号、下取整、上取整都成了 CM 那种细长括号，横竖都贴合盒。这一点要写清楚：
  容差 1px 那 5 条**区分不出**轮廓与老路（老路缩得进盒，差的是笔画粗细与宽度比例），
  所以它们是「轮廓贴合它的盒」的钉子，不是这条改动的判据。
- 真窗口：`dev/repl/demo-formulas.lisp` 重新铺过（第 3、4、5 节全是括号）。

**还没弄的（窗口里能看见）**：竖线括号 `|…|` 是**断的**。它由 6pt 小段叠成（cmex 12 是可
扩展件），每段拿文字字体的 `|` 去缩放，而墨迹表里那一项的墨高比字形实际墨迹高，于是段与段
之间留空隙，看上去像虚线。这是**既有**问题（那一路这一轮根本没碰，它不在轮廓表里），
修它要按「可扩展件的装配」来画（LM 的 `divides` 带 `.tp/.ex/.bt` 三块），与这次「一档尺寸
一个设计」不是一回事，留作下一件事。

### 2026-09-28 续（更多数学公式：括号画不出来、是空框、长不高）

用户说「好了，开始测试更多数学公式」。做法沿用上一轮 —— 先把语料**离屏**逐条量一遍
（尺寸 + 墨迹外接矩形），再铺进窗口看 —— 但语料宽得多：**82 条**，覆盖大运算符
（limits/nolimits 十种）、矩阵与方程组、`delim` 七种括号、六层嵌套、希腊字母与符号表
（关系/集合/箭头/杂符）、函数名（含 `lim`/`max` 这类带上下限的）、比例与小数、
`over`/`under`，以及几个真式子（判别式、高斯积分、Taylor、Euler、平方和）。
四条毛病**全在括号上**，而上一轮那 104 条断言一条都没碰过它们。

**1. 具名括号根本没画出来**（`(delim lbrace x rbrace)` 静默变成空括号）

`fence` 拿 `(string name)` 去查 `*fences*`，而 Lisp reader 会把普通符号的名字**大写**：
查的是 `"LBRACE"`，表里是 TeXmacs 的小写拼法 `"lbrace"` —— 查不到就按「空括号」处理，
两边的括号连画都不画。只有 `|(|` 这种竖线引用写法碰巧能用（符号名就是 `"("`），所以
一直没露出来。实测：`(delim lbrace x rbrace)` 与裸字母 `x` 逐位同宽（16.2px），
写成 `(delim |lbrace| x |rbrace|)` 才是 31.4px。修法：`fence` 按 `name-key` 归一化名字
（与符号名同一条规矩：普通符号取小写、关键字取首字母大写 —— 于是 `lbrace` 认得，
`:Uparrow` 仍是双箭头，`uparrow` 是单箭头）。

**2. 括号画出来是空框或字母**（`{x}` 在屏幕上是 `f`）

窗口里的 `DRAW-TRACE` 说了实话：`(delim |[| (matrix …) |]|)` 画的是
`font=cmex code=2 char=#\Stx` —— **U+0002**，一个控制符，显示字体给 .notdef 空框，而且那个
空框的墨迹比盒还高 4px（盒 y276..314、墨迹 y272..313，`matrix bracket` 就是这么从
「墨迹不越出盒」里露出来的）。cmsy 那侧同理但更像"人话"：`{x}` 画的是
`font=cmsy code=102 char=#\f` —— 102 被当成了码位，于是 `{` 是 `f`、`\lfloor` 是 `b`、
`\langle` 是 `h`。根因在两张「槽位 → Unicode」表（`render.lisp`）：cmex 只列了圆括号
（0/16/18/40/41）与大运算符/根号，cmsy 只列了 0–12、18、49、112–115；其余槽位退化成
`(t code)`「码位就是字符」。修法：两张表都补齐 —— cmex 的
`[ ] ⌊ ⌋ ⌈ ⌉ { } ⟨ ⟩ | ‖` 与 `↑ ↓ ↕ ⇑ ⇓`（**以及它们 18/24/30pt 变体的槽位**，
因为同一个括号的各个尺寸映到同一个码位，缩放由渲染器按 TeX 盒做），cmsy 的 98–110。

**3. 非圆括号的括号长不高**（套矩阵时停在 12pt）

引擎自己的变体链只有圆括号 `0→16→18`（`mock-font.lisp` 里手写的）和可扩展根号；
`cm-metrics.lisp` 只带**度量**，不带 TFM 的 `NEXTLARGER`/`VARCHAR`。实测（内容 18.9pt 的
两行矩阵）：圆括号 18.0pt，方括号/花括号/尖括号/取整**都是 12.0pt**，竖线 10.0pt ——
而且 12pt 已经是终点。修法：`generate-cm-metrics.py` 改从 `tftopl` 读
`NEXTLARGER`/`VARCHAR`，新增 `*cm-larger-variants*` 与 `*cm-extensible*` 两张表，
`install-cm-metrics` 一并装上（与引擎已有的数据取并集：圆括号与大运算符本来就是同一组数）。
**这里有个必须记住的坑**：`tftopl` 的 `O` 是**八进制**，`NEXTLARGER O 150` 是十进制
**104** —— 按十进制读会把变体链引到不存在的码位上（链在第一档就断掉，而且看起来像
「真实 cmex10 就是这么短」）。修完八种括号都长到 18.0pt、嵌套分数时 24.0pt，
可扩展的竖线也搭出来了。**怎么确认数据是真的**：radical 那条
`(3 116 118 0 116 117)` 与 `mock-font.lisp` 里手写的
`(math-font-set-extensible-parts font 116 118 0 116 117)` 逐位相同。

**4. 顺带：长大的花括号墨迹探出盒 3px**

第 3 条一修，`(delim lbrace (frac (frac a b) c) rbrace)` 的墨迹就探出右边界 3px
（盒右 108、墨迹右 111）。根因与上一轮 `a≠b` 是同一类**借来的度量**：布局按 CM 的宽度
（24pt 的花括号只有 5.8pt 宽，与 12pt 的一样宽 —— CM 的高括号只长高不长胖），画的却是
显示字体自己的花括号（同样高度下**前进宽度** 23px），于是整个字形从盒左端往右铺出去。
上一轮只对「码位 >= #x80 且**没**被缩放进盒」的字形居中，这轮把**所有被缩放进盒的字形**
都算进来（它们画的都是别的字体的字形，度量都是借的）。修完 82 条语料墨迹全在盒内。

**怎么确认新断言不是空的**：把四处修改**逐个改回旧行为**（`fence` 回到 `(string name)`、
两张 Unicode 表回到原条目、`install-cm-metrics` 不装链、居中条件回到旧的那条）再跑一遍，
新加的 10 条断言里**恰好 5 条变红**，每条对着一个毛病：

- `括号名字的两种拼法是同一个括号` —— `lbrace (265921/16384 …) vs |lbrace| (514959/16384 15 5)`
- `括号的字形都是图形字符` —— 花括号那栏打印出 `#\GREEK_CAPITAL_LETTER_GAMMA`：名字认不出来
  时拿到的是**空括号**（cmr 槽 0 正好是 Γ）；方括号那栏是 `#\Stx` / `#\Etx`
- `括号跟着内容长高` —— `方括号=12.0pt/18.9pt … 花括号=0.0pt/18.9pt`
- `括号套矩阵比套一个字母高` —— `方括号: 655360->786440`（12pt 封顶）
- `墨迹不越出盒：方括号里的两行矩阵`

这一轮又踩了同一个坑，记下来：**断言的判据要选「不可能是对的那种值」**。空框（控制符）
有度量、也在盒内，所以「墨迹不越出盒」抓不到第 2 条；而「是不是空框」也抓不到 cmsy 那条
（`f` 是个规规矩矩的字母）。最后用的判据是「括号画出来的必须是**图形字符**，且**不是
字母数字**」—— 两头都堵住，两条毛病一起抓。

**修完的验证**：`check-math-forms` **114/114**（上一轮 104，新加 10 条 = 5 条 `check`
+ 5 条 `check-ink-inside-box`）、`check-math-objects` 51/51、`check-formula-inline` 失败数 0、
`check-rich-text-objects` 15/15；typesetting 自己的测试套件 **639/639**（这一轮动了
`render.lisp` 的两张表与生成的度量表，所以把引擎的套件也跑了一遍）；风格检查 105 文件
0 问题，`./run.sh` 的 BUILD-OK 照旧。**真窗口**：`dev/repl/demo-formulas.lisp` 重写成
**32 行八节**（十重音 / ASCII 关系 / 七种括号各套两行矩阵 / 符号与竖线拼法成对 /
五种括号套嵌套分数 / 矩阵·方程组·大运算符 / 嵌套·希腊字母·函数·数 / 重音套分数），
已铺进窗口（`@@@ 缓冲区里铺了 32 行，其中非字符对象 58 个`）。

**顺带发现（也修了）**：`dev/tools/run-typesetting-tests.lisp` 写的是
`(asdf:test-system :typesetting)`，而系统名是 `eikonal.typesetting`；
`eikonal.typesetting.asd` 的 `:perform` 写的是 `(uiop:symbol-call :typesetting-tests …)`，
而包名是 `eikonal.typesetting.tests`（同一个文件的第 24 行注释里写的却是对的）——
两处都会报「找不到系统/包」，这个脚本与 `test-op` 本来都跑不起来。都改成正确的名字了。

### 2026-09-28（公式的形式表与几何不变量：新审计 83 项）

起点是「增加更多数学公式测试」。已有的两份都没覆盖全：`check-math-objects.lisp`（51 项）
盯的是**对象 API 与符号表**，`check-formula-inline.lisp`（10 项）盯**公式作为行内对象怎么排进
一行**；而 `math-objects.lisp` 文件头那张**形式表**里有一半写法两边都没碰过 —— `/`、`binom`、
`(sqrt x n)`、`over`/`under`、`_`/`sub`、`<=`/`>=`/`neq`/`in`、名字当形式、别名当形式……

新增 `dev/audits/check-math-forms.lisp`（**104 项，失败数 0**），六节（外加一个 4.5）：

| 节 | 盯什么 |
|---|---|
| 1 | 形式表 **43 种写法**逐个：排得出（宽与 asc 为正），且 `formula-expression` 拿得回原式 |
| 2 | 几何差别：`^` 抬 asc、`_` 加 desc、三对同义词（`sup`/`^`、`sub`/`_`、`/`/`frac`）逐位相同、`*` 有 Bin 间距、关系号带间距（含 ASCII 拼法）、根号抬 asc、n 次根更宽、`binom` 更高、`over`/`under`、**重音抬 asc 但不加宽** |
| 3 | 嵌套只会更高或更宽：分数套分数、根号套分数、上标套根号、下标套分数、矩阵里放分数、大运算符接 body、括号包矩阵、重音套分数 |
| 4 | **墨迹不越出盒**：18 个形式画在离屏画布上，墨迹外接矩形必须落在 `formula-size` 给的盒内（容差 2px） |
| 5 | 度量是纯函数（同一式子量两次给同样的数）、`:scale` 加倍宽高大约加倍、`math` 宏与 `make-math-formula` 同盒 |
| 4.5 | **重音的记号本身不是空框**：把「裸字母」与「带重音的字母」各画一次，取高于裸字母顶边的墨迹 —— 真重音是一小撇（比字母窄），.notdef 空框是约 1em 的方框 |
| 6 | 出错路径：重音名写错要报错（并且错误里把十个名字列出来）、少了核也要报错 |

**这一轮发现并修掉的三个问题** ——

1. **`(accent NAME x)` 文件头写着支持，`form-noads` 里没有这个分支**（调用直接报
   `(ACCENT HAT X) is not a formula form.`）。旁证是「差一点就有」：`metrics.lisp` 补齐了
   `\bar` 的 macron 度量（cmr 22），`nucleus-field` 的注释也在讲 accent 的 skew，引擎那侧
   `make-accent-noad` 早就导出并在它自己的重音测试里用了（hat/dot/tilde = 94/95/126）。
   修法：`math-objects.lisp` 加 `*accent-chars*`（十个重音名 → plain.tex 的
   `\mathaccent"70XX` 码位）+ 一个 `accent` 分支，核走 `nucleus-field`（单个字符保持
   math_char，引擎才能算 skew）。**写审计时又抓出一个洞**：`(accent hat)` 少了核**不报错**
   —— `(second arguments)` 是 NIL，而 NIL **是个符号**，会一路被排成直立文本 "NIL"，
   于是「悄悄画出一个带重音的 NIL」。补了元数检查。
2. **`<=` / `>=` 写成形式与单独写不是同一个东西**：`(<= a b)` 走形式表映好的**规范名
   `leq`**（CM 的窄数学字形，45.8px）；而 `(list a <= b)` 把 `<=` 当名字去查 —— 它既不在
   符号表、也没有 Unicode 退化（`leq` 才有 U+2264），于是退化成**直立文本 "<=" 两个字**
   （61.4px）。修法：`noads.lisp` 加 `*ascii-name-aliases*`（`<=`→leq、`>=`→geq、
   `!=`→neq），`symbol-noads` 开头先过这张表，`known-symbol-p` 也认它 —— 于是三种 ASCII
   拼法无论写成形式还是单独写，都拿到同一个字形（`(!= a b)` 也成了一个合法形式）。
   `= < > neq in` 本来就走同一条路，逐位相同。
3. **重音在屏幕上画成了空框**（这一条是**用户说「打开我看看」之后抓图肉眼看出来的**，
   前两节的断言全过）：`(accent …)` 接上以后，十个重音里有五个是 .notdef 空框、`dot`/`ddot`
   还画成了 `_` 与 `\`。根因在**画的那一侧**：`formula.lisp` 的 `*glyph-unicode*` 对 cmr
   码 32..126 直接「码位就是 ASCII」，而重音槽位 18..23 连条目都没有 —— 于是画的时候拿
   18..23 去问显示字体要字符，那是 ASCII 控制符，必然是空框。修法：给这十个码位补
   Unicode 映射（18 `、19 ´、20 ˇ、21 ˘、22 ¯、92 ¨、94 ˆ、95 ˙、126 ˜、23 用 **U+2192 →**
   —— TeX 那个 U+20D7 组合右箭头 DejaVu Serif 与 FreeSerif 都没有，实测换成它就是空框）。
   **`vec` 的箭头**第一版没被缩放（箭头落在字母高度上、还比字母宽出一倍多）：U+2192 不在
   `*ink-boxes*` 里，而那条路是「把字形的墨迹缩放塞进 TeX 盒」。补了一对**按结果挑的**
   数值 `(250 -250)`（`top − bottom` 决定缩放、`top` 决定落点，于是出来是「半个盒高、
   顶对齐」的小箭头），现在它和别的九个一样浮在字母上方 ✓。审计里 `vec` 的宽度上限放宽到
   字母的 3 倍（箭头本来就横跨大概一个字母宽，TeX 的 `\vec` 也是；空框是 5 倍以上，
   照样拦得住）。
   **这一条暴露了断言的一个盲区**：空框**也有度量、也在盒内**，所以第 2、4 节的断言全过。
   补了第 4.5 节（十个重音逐个：取高于裸字母顶边的墨迹，真重音比字母窄、空框是约 1em 的
   方框）—— 第一版跑它就抓住了 `vec`。

**用户看窗口之后又报的两个（也修了）** ——

- **`vec` 的箭头太粗**：把墨迹盒的 `bottom` 从 -250 调到 **-750**（`top` 保持 250 管落点，
  差值管缩放），箭头缩到一半、笔画跟着细下来（墨迹宽 14px → 6px）。
- **`a≠b` 里 b 紧贴着 ≠**：**真 bug**。`neq` 的字形只来自 Unicode 退化表，而 `symbol-noads`
  那条兜底路径把类别**硬写成 `:ord`**，TeX 于是不给关系号间距（实测 29.2px，与「同一字形
  当 ord 文本写」一样宽）。补了一张 `*fallback-classes*`（`neq` → `:rel`，以后遇到别的
  兜底关系号再往里加），同一式子从 29.2px 变成 40.3px ✓。
  **这里还暴露了断言的第二类盲区**：原来那条「关系号两侧有间距」只跟「两个字母并排」比，
  而字形本身宽就混过去了 —— 换成「比**同一字形当 ord 文本**写更宽」才真的测到间距
  （主表里的 `= < >` 当文本写也会拿到 Rel，所以只有兜底的 `neq` 能被它区分出来）。

- **`a≠b` 里 ≠ 离两边不一样远**（用户接着报的）：量出来是**左 11px、右 7px**。根源是
  「布局按借来的度量走、墨迹按显示字体自己的字形落」—— 凡是非字母的退化字形都有，
  只是关系号两侧本来有间距才看得出来。按方案 (a) 一刀切：`draw-char` 里对**码位 >= #x80
  且没被缩放进盒**的字形（＝借来度量的那些），按显示字体实测的字宽在盒里居中。
  修完 **10 / 8**，与 CM 自己的 `≤`（10 / 12）同一水平；`≤`/`=`/`∈` 这些一点没动 ✓。
  审计补了一条**间隙对称**断言（`neq (10 8)；leq (10 12)；in (11 11)`，阈值 2px ——
  CM 字形自身的边距就不对称，钉 0 会假红）。

**怎么确认断言不是空的**：那 18 条像素断言用一个**金丝雀**验过 —— 把「画」的位置挪 20 像素、
盒子仍按原位算，断言立刻变红（`墨迹 x 61..66` vs `盒 x 40..51`，失败数 1）。新加的三组断言
（ASCII 拼法、重音、重音出错路径）也都是在修之前**先红过**的：前两组在旧行为下分别是
「并排 61.4px vs 形式 45.8px」和「`(ACCENT HAT X) is not a formula form.`」，第三组
（少了核要报错）正是它抓出了 `(accent hat)` 那个悄悄排成 "NIL" 的洞。

另外这轮写审计时踩了自己的坑，都记在这儿免得下次再踩：`~{…~}` 会把 append 进去的最后一个
参数也当成迭代列表吃掉（少一个参数就报 `error in FORMAT: No more arguments`）；断言的前提
要先**量一遍**再写（关系号那几条我一开始按直觉写成「形式比并排宽」，实测是「一样宽」或
「反过来」，来回改了三次才对 —— 三次里有两次是**代码没问题、断言前提错**）。

**修完的验证**：`check-math-forms` **104/104**、`check-math-objects` 51/51、
`check-formula-inline` 失败数 0、`check-rich-text-objects` 15/15；
`./run.sh` 的 `BUILD-OK` + `CORE-IS-LANGUAGE-NEUTRAL`；风格检查 104 文件 0 问题
（`math-objects.lisp` 是英文注释的文件，新加的注释也照它的语言写，否则 `check-style.py`
会报「注释中英混用」）。**真窗口**：`dev/repl/demo-formulas.lisp` 铺一屏十个重音 + 三行
ASCII 关系 + 重音套分数/根号 + 嵌套式，抓图肉眼比对过（十个重音都对，`vec` 是箭头）。

### 2026-09-25（点标签「没反应」：`present-buffer` 认错了缓冲区）

用户报「点击 iso-a 这种标签没反应」。查下来**点击本身一直是通的**（合成点击逐个标签都换
了窗格上的缓冲区），没反应的是**画面上的反馈**：白底那个「当前标签」和模式行里的名字
**永远不动**。

**根因**：白标签的高亮与模式行的名字都取 `(FRAME:CURRENT-BUFFER)`，而 ESCLADOS 的默认
实现是 `(FIRST (BUFFERS FRAME))` —— 也就是 `(BASE:VIEWS FRAME)` 里**第一个视图**的
缓冲区，和「窗格上正在显示哪个」没有关系。点标签只换窗格上的视图、**不动视图表顺序**
（`show-buffer` 复用该缓冲区已有的隐藏视图，而 `attach-view` 对已在表里的视图不再
`push`），所以它永远返回同一个缓冲区。实测（`dev/repl/probe-tab-click.lisp`）：

```
点「iso-a」：窗格 *scratch* -> iso-a；白标签 *scratch* -> *scratch*  ← 高亮没动
点「iso-b」：窗格 iso-a -> iso-b；白标签 *scratch* -> *scratch*  ← 高亮没动
点「four」：窗格 iso-b -> four；白标签 *scratch* -> *scratch*  ← 高亮没动
```

**修法**：给 `frame:present-buffer` 加一个方法（`tab-bar.lisp`），按**当前窗格上显示的
那个**来答（当前窗格用 `present-window`，与 `split-window` / `delete-other-windows` 一致；
布局早期没有窗格时退回默认实现）。一处修好，五处跟着对：标签栏高亮、模式行名字、
`com-close-buffer`（原先关的是最左那个标签）、`com-next-buffer`（起算点错）、
以及 `com-set-mode`（**上一个会话加的模式功能会作用到错的缓冲区上**）。

**为什么一直没被发现**：包里有**两个 `current-buffer`** —— `climacs-tools` 与
`eikonal.clim.base` 的那个读的是窗格上的视图（所以测试里一直是对的），而
`esclados.frame:current-buffer` 是上面那个「表头第一个」。名字撞车，测试又都查前者
（`test-tabs` 的 `tab-buffer`），于是这个 bug 一直住在两者的缝里。

**验证**：
- `dev/repl/test-tabs.lisp` **20/20**（新增 4 条高亮相关：白标签/模式行认的缓冲区跟着切、
  它与窗格上显示的是同一个、点的是最右那个（先断言它不是最左）、点当前那标签不换；
  5 条盯「新建出来的缓冲区名字不重复」；3 条盯「挂上视图要忘掉旧的绘制记录」，见下）。
- `dev/repl/test-modes.lisp` **66/66**（新增第 15 节：`com-set-mode` 改的是窗格上显示的那个，
  且标签表最左那个的模式**没被碰**）。§5 原来那种「先新建一个缓冲区」的写法**抓不到**这个
  bug —— 新视图必被推到表头，两种「当前」恰好重合；第 15 节故意用不在表头的缓冲区。
- **两条新断言都验过会在旧行为下变红**（按 `dev/README` §8 的约定）：把 `present-buffer`
  临时换回旧定义，`test-tabs` 报 `FRAME:CURRENT-BUFFER = three，点的那个 = one` 两条失败，
  `test-modes` 第 15 节两条失败（`iso-b = NIL`、`iso-a` 被误改），其余全过。
- 回归：`test-split-layout` 18/18、`test-multi-window` 77/77、十套审计失败数全 0、
  `./run.sh` 的 `BUILD-OK` + `CORE-IS-LANGUAGE-NEUTRAL`、风格检查 102 文件 0 问题。

**第二个 bug（同一轮修的）：新建缓冲区名字会重复**。铺测试标签时撞上的 —— ESCLADOS 给每个
新缓冲区的默认名字**都是** `"*scratch*"`（`esclados/buffer/buffer.lisp` 的
`:default-initargs :name "*scratch*"`），而菜单栏是按**名字**往 `buffers-table` 里加条目的，
两个同名缓冲区就让 `add-menu-item-to-command-table` 抛 `COMMAND-ALREADY-PRESENT`
（McCLIM `tables.lisp:412`，`errorp` 默认 T）。症状：REPL 直接掉进调试器、frame 里留下两个
`*scratch*`；从命令里（菜单「New buffer」或 `C-M-n`）撞上则很可能冻住窗口 ——
同一机制见 `tab-bar.lisp` 里 `close-buffer-tab` 的注释（不属于 `CLIMACS-ERROR` 的错误
会逃出 `gui.lisp` 的 `handler-case`）。

修法：新增 `unique-buffer-name` / `make-new-buffer`（`tab-bar.lisp`），建缓冲区时把名字
占位成 `*scratch*`、`*scratch*<2>`、`*scratch*<3>`…（Emacs 的习惯，标签栏上一眼也认得出）。
`com-new-buffer` 与 `split-window` 的兜底路径改用它；`test-tabs` 新增 5 条断言
（连开两个都不报错、两个名字不同、第二个带 `<2>`、标签多了两个），**在旧行为下会红** ——
旧路径是直接报错，所以那几条检查用 `handler-case` 包着，否则整个测试文件会就此中断。

**第三个 bug（同一轮修的）：切标签时「视图换了、画面没重画」**。第一次修完交给用户用真鼠标
验，反馈是「白底挪动了、模式行变了，**正文没变**」—— 高亮与模式行对上了（`present-buffer`
那一步生效），正文还留着上一个缓冲区的字。

根因：视图是**长期存在**的（每个缓冲区一个，切标签只是复用它），而「哪些行已经画在屏幕上」
这套记录（行指纹 + `painted-top/width/style`）**记在视图（的分析器）自己身上**，说的是
**上一次显示它时**那块屏幕。复用它时，重放里两道判断全部落空 ——
「`painted-top`/宽/字型和上次一样 → 不清屏」与「每行指纹没变 → 不重画」—— 于是新视图一个
像素都不画，窗格上留着上一个缓冲区的正文（`view/fundamental/view.lisp` 的 `changed` 与
`unless (and (eql first-line (painted-top …)) …)` 两处）。修法：`attach-view` 挂上视图时调
`forget-painted-state`（函数本来就在，注释写的正是「别的东西偷偷擦过屏幕就得先清掉它」），
并把它导出成视图包的对外接口（跟 `display-lines` 一样是给跨层用的）。

**为什么第一轮的探针没抓到**：`test-tabs` 与 `probe-tab-click` 查的一直是**模型**（窗格上的
视图、它认的缓冲区、`FRAME:CURRENT-BUFFER`）—— 这三样在「画面没重画」时**全都是对的**；
而 `probe-multi-tabs` 铺的缓冲区当时是空的（空 vs 空，屏幕上看不出差别）。

**活窗口的像素测不准**（这一轮的一条硬教训）：`mirror-image` 读出来的镜像里正文区只有一条
2 像素宽的竖线（文字根本不在里面），`import -window` 抓下来的是**撕裂的半张图**。
所以这条只能靠两个东西：① 用户的眼睛；② 直接盯绘制记录 —— `test-tabs` 新增的三条
（刚敲过字的视图确实记着记录 → 切走后它仍是隐藏视图且记录还在 → **重新挂上后立刻看，
必须是 `(0 NIL)`**）。第三条在旧行为下会红（实测 `(1 0)`、19/20），验法是临时把
`forget-painted-state` 改成空操作再跑一遍。

**还没验的**：真鼠标再点一遍（这一轮的第一次真鼠标点击已经验过了：白底与模式行跟着走、
`New buffer` 两次都不出错；正文不重画那个是它抓出来的，修完**要请用户再点一次**确认）。

**顺带发现、尚未处理**：`delete-window` 会把那个窗格视图**从 `(base:views frame)` 里删掉**，
而标签表就是从那张表派生的 —— 于是 `C-M-0` / `C-M-1` 关一块窗格会**连带关掉它的标签**；
若那个缓冲区只有这一个视图，它就彻底不可达了（`test-modes` 里 `iso-a` 就是这么没的）。
是「视图 = 标签」的有意设计、还是「关窗格不该关标签」，还没定。

### 2026-09-24（会话 10：模式（mode）层）

起点是「好的，按你的想法在 eikonal 实现 mode」——上一轮评审了 Lem 的模式设计，结论是
借它的「命令按当前上下文分派」，不借它的每缓冲区 CLOS 类与 keymap 链（eikonal 是 CLIM
语义，命令表本来就有继承链）。这一轮把它落成代码。

**分三层，各管各的**（新增三个文件）：

| 文件 | 管什么 |
|---|---|
| `code/base/mode.lisp` | 语言中立的核心：`mode` 类、注册表、`define-mode`、缓冲区模式状态、编辑器变量 |
| `code/gui/mcclim-esa/base/mode.lisp` | 「显示一个缓冲区该用哪个视图」的唯一入口 `make-view-for-buffer` |
| `code/gui/mcclim-esa/mode.lisp` | 有副作用的那一步：`set-buffer-mode`、`com-set-mode`、`mode` 呈现类型 |

**一个模式是六样东西**：名字、描述、父模式、编辑器变量、**命令表的指称**、视图工厂。
命令表与视图工厂都是「给了就换、没给就退回默认」——没给命令表就退回
`fundamental-table`，没给视图工厂就退回 `fundamental-syntax:view`。

**几条定下来的取舍**：

- **模式状态放在缓冲区上，不放在视图上**。一个缓冲区可以在多个窗格里各有一个视图
  （窗口分区就是这样），模式是缓冲区的东西，分区出来的两块查到的按键必须一样。
- **不设默认的 `fundamental-mode` 对象**：`buffer-mode` 为 NIL 就是「fundamental 行为」
  ——命令表退回 `fundamental-table`、视图退回纯文本视图。所以**没设模式之前，行为逐字节
  不变**（这一条有断言盯着）。
- **命令表槽存的是「表的指称」**（表名符号/字符串，或表对象本身），解成表是 CLIM 那一步
  的事（`find-command-table` 两种都收）。这样 `eikonal.base` 仍然与界面管理器无关 ——
  有 `base:view` 的 `%window` 槽作先例（「由界面管理器决定的对象」）。
- **不做** minor mode、不做每缓冲区类、不做并行 keymap 链。
- **命令表不用在切模式时另外去动**：视图的 `command-table` 方法**现读缓冲区的模式**
  （`view/fundamental/view.lisp`），缓冲区一换模式，下一次按键查的就是新的那张表。

**两个真踩过的坑**（都写在 `mode.lisp` 的注释里）：

1. **换视图会让标签跳到最前面** ✗：`attach-view` 把新视图推给 `(base:views frame)`，
   而那张表就是标签表。所以先用 `substitute` 把新视图放到旧视图在表里的位置，
   `attach-view` 里那句「已经在表里就不推」于是正好挡住那次 push ✓。
2. **没挂窗格的旧视图会被 `hidden-view-of` 复用** ✗：显示着的缓冲区切模式之后，那些按
   旧模式建的隐藏视图留着就等于模式没换。显示时删掉它们（标签由挂在窗格上的新视图撑着）；
   缓冲区没显示在任何窗格里时，那些隐藏视图**就是它的标签**，不能删，但同样得原地换成
   新模式建的 ✓。

**验证**：`dev/repl/test-modes.lisp`（新，**63 项全过**）——无模式时老行为不变、编辑器变量
四级查找（缓冲区 → 模式 → 全局 → 默认）与沿父子链继承、切模式后视图类与命令表都换、
标签数与顺序都不变、**真按键**（C-l 在模式表里的绑定真的被执行）、给没显示的缓冲区切模式、
以及用 `com-set-mode` 本身切到「既没给视图工厂也没给命令表」的子模式（两样都退回默认）。
**隔离**（这一轮补测的重点）：模式状态确实在**缓冲区**上——两个缓冲区用同一个模式对象
（`eq`）而各自状态独立；一个缓冲区切模式不动别的缓冲区的模式、视图对象与编辑器变量；
分区里两块显示不同缓冲区时，两块各按**自己缓冲区**的模式查表（左 `test-mode-table`、
右 `fundamental-table`），切左块的模式右块那个视图对象**没被换掉**；同一个缓冲区在两个
窗格里时切模式两块都换（各换成一个新实例，不共用）；切回 NIL 回到老行为；幂等（连切三次
标签与视图表都不长）；缓冲区内容与光标不受影响；新模式给的视图在窗格上真的量出了非零
宽高（不是个没人用的死对象）。
回归：`test-tabs` 8/8、`test-split-layout` 18/18、`test-multi-window` 29/29、
八套审计全绿、`./run.sh` 的 `BUILD-OK` + `CORE-IS-LANGUAGE-NEUTRAL`。

**没做（留给后面）**：minor mode、按文件类型自动选模式（树里没有 `com-find-file`，
那张表会没有调用者）、模式 hook。

### 2026-09-24（会话 9：修掉上下分摆错，顺带两条关窗 bug）

起点是「继续后面吧」，用户选了「上下分摆放（C-M-2）」。这个问题记在案：上下分之后两块
位置偏 96 像素、下面那块盖住 info、x 还掉到 0。

- **先量清楚，别猜** ✓：`probe-split-tree.lisp`（新）把整棵 sheet 树连同 `rel`（相对父）
  与 `native`（窗口坐标）打出来。一眼看到**整块文本区被摆到了 info / minibuffer 下面**
  （`rel y=150` 而不是 54）——所以根因不在 `PLACE-WINDOWS` 的算术，而在**孩子顺序** ✓。
  另一个关键线索：**收成一块之后也是错的** ✗（`(0 183 1588 1159)`，本该
  `(12 83 1576 1163)`）——问题不在「分」，在重排 ✓。
- **根因一：换掉一个孩子会丢掉它在父里的位置** ✓。`SHEET-ADOPT-CHILD` 把新孩子放到孩子
  列表的**一端**（`SHEET-MULTIPLE-CHILD-MIXIN` 是 `PUSH` ✓，读源码确认），而 frame 的
  `:LAYOUTS`（`VERTICALLY`）是**按孩子顺序**摆的 ✗ —— 换方向分区时新造的外层 rack 于是
  排到最后 ✗。修法：`REPLACE-CHILD` 换完用 `REORDER-SHEETS` 把顺序摆回去 ✓（新增的位置
  保持语义，`SPLIT-WINDOW` 与折叠路径都走它）。
- **根因二：上下分那块没有自己的左 gutter** ✗。原来只给了「横分界 + scroller」✗，于是
  下面那块文本左边缘落在 **x=0**、还宽 14 像素 ✗。现在上下分的分组也是「分界 + gutter +
  scroller」✓（`MAKE-WINDOW` 改成按方向自己拼分组）。
- **顺带修掉两条关窗的真 bug** ✓（混合场景「上下分再左右分」抓出来的，不是本轮引入的）：
  * `WINDOW-GROUP-OF` 只找「split rack 直接孩子里包含该窗格的那一个」✗ —— 分区是嵌套的，
    那个直接孩子可能是**一层装着分组的 rack** ✗，于是 `DELETE-WINDOW` 把**整层连同里面的
    其它窗格**一起摘掉 ✗（实测：树里只剩一块窗格，而 `frame:windows` 还认到两块 ——
    那些视图的 `window` 槽指着已经不在树里的窗格 ✗，下一次关窗就报 `(SHEET-PARENT NIL)` ✗）。
    现在用 `RACK-OF-GROUPS-P` 一路走到分组那一层 ✓。
  * 换方向分区会留下**一层空的「旧 rack」壳** ✗，而原来的折叠循环只处理「只剩一个孩子」✗，
    空壳卡在中间 → 上一层的分组没被收拾（那条 4 像素的横分界留着）✗，收成一块之后文本区
    停在 y=87 ✗。现在由 `TIDY-AFTER-REMOVAL` 一路往上收拾 ✓（空壳摘掉、单孩子层折掉、
    最后把独自待着的分组摘掉分界并折成那一横排 ✓）。分界也给了自己的类
    `HSEPARATOR-PANE` ✓，靠类型认它比靠「灰的、4 像素高」靠谱 ✓。
- **验证** ✓：`dev/repl/test-split-layout.lisp`（新，18 项）全过 —— 单块 / 左右分 / 收成一块 /
  **上下分** `(12 83 1576 574)` + `(12 672 1576 574)` ✓ / 上下分收成一块 / 混合三块 /
  混合收成一块 ✓。断言都相对「单块基线」写，字号变了也不会假红 ✓。
  另外 `test-tabs.lisp` 8/8 ✓、`test-multi-window.lisp` 19/19 ✓、九套审计失败数全 0 ✓、
  `check-style --scope=main` 0 问题（99 个文件）✓、`./run.sh` → `BUILD-OK` +
  `CORE-IS-LANGUAGE-NEUTRAL` ✓。
- **已知的小毛病**（与本轮无关，改动前就有）✗：frame 的**逻辑**宽度会漂 2 像素
  （1600 → 1602），于是上下分之后窗格宽 1578 而不是 1576。来源是
  `LAYOUT-FRAME-WITH-CURRENT-SIZE` 里「先按 `(1+ 宽)` 排一次逼它重排」那个手法
  （**改动前**的 sheet 树 dump 里就已经是 1602 了 ✓）。所以测试里那条宽度断言留了 4 像素
  容差 ✓。没修。

### 2026-09-24（会话 7：把真正的标签栏接回窗口顶部）

起点是一句「继续标签页和子窗口」。子窗口（分区）按用户的意思不动；标签页这边，真正的
`tab-bar-pane` 一直没进布局（顶部那一行是菜单栏的「Buffers」条目在顶替），于是先把
它接回来。

- **先推翻一条旧结论** ✓：`tab-bar.lisp` 里写着「别的窗格收不到指针手势，只有菜单栏能
  点」✗ —— 那条是 **McCLIM 修 `DISTRIBUTE-EVENT` 之前**得出的。当时 `POINTER-SHEET` 是
  NIL，方法末尾那句 `(WHEN POINTER-SHEET …)` 把每个 press/release/motion 都丢掉了 ✗；
  菜单栏走的是 frame manager 自己那条路 ✗，所以看起来像「只有菜单栏能点」✗。现在
  `DISTRIBUTE-EVENT` 用 `COMPUTE-POINTER-EVENT-SHEET` 兜底命中测试 ✓、
  `SYNTHESIZE-BOUNDARY-EVENTS` 按事件自己的坐标维护 `POINTER-SHEET` ✓、
  `DISPATCH-EVENT-COPY` 把坐标换算到目标窗格 ✓，而窗格是 `STANDARD-SHEET-INPUT-MIXIN`
  ✓ → 事件进所有窗格共用的那个队列 ✓，由命令循环里 minibuffer 的 `STREAM-INPUT-WAIT`
  读出来并 `(HANDLE-EVENT (EVENT-SHEET EVENT))` ✓ ——`EVENT-SHEET` 已经是那个最内层
  窗格了 ✓。**任何窗格都能收到点击**，只要它在布局里、且自己处理 press 事件 ✓。
- **接线的四处改动** ✓：
  * `gui.lisp`：`tab-bar-pane` 进 `:PANES`（`(tab-bar …)`）与 `:LAYOUTS` 的
    `VERTICALLY`（排在 rack 之前）；`*TAB-BAR-HEIGHT*` 从 `tab-bar.lisp` 挪到这里
    （frame 的布局要按它算高度）；`*WINDOW-HEIGHT*` 变成 `1300 + 标签栏高` ✓（标签栏是
    从上面**加**上去的，文本区因此和以前一样大）；`*WINDOW-SCROLL-HEIGHT*` 再减掉它 ✓。
  * `windows.lisp` 的 `PLACE-WINDOWS`：顶层那次调用把 split rack 的 Y 设成标签栏的
    高度 ✓（不设的话它被钉在 `(0, 0)`，正好压在标签栏底下 ✗）。顺带修掉一个自相矛盾处 ✓：
    循环刚按槽位设好子 rack 的变换 ✗，紧接着的递归调用又把它重置成 `(0, Y-OFFSET)` ✗
    （那句 setf 等于白写）——现在 `PLACE` 只设大小，位置由调用者设 ✓。
  * `tab-bar.lisp`：删掉挪走的 `*TAB-BAR-HEIGHT*`，新增 `REFRESH-TAB-BAR` ✓
    （`:DISPLAY-TIME :COMMAND-LOOP` 本来就会重画它，但 REPL / 脚本里直接调
    `SHOW-BUFFER` 时没有命令循环，得显式来一次），并改写了两处已经作废的注释 ✓。
  * `test-tabs.lisp`：`PUSH-BUTTON` 的坐标要带 `NATIVE-P` ✓ —— 见下。
- **一接线就崩在布局里，根因在 esclados** ✓：frame 起来后窗口在，但线程卡在
  NO-APPLICABLE-METHOD 上（进不了调试器 ✗，用 `probe-threads.lisp` 打断它才拿到
  backtrace ✓）。链是 `GENERATE-PANES` → `LAYOUT-CHILD` 给 rack 设变换
  `:DY 54` → `NOTE-SHEET-TRANSFORMATION-CHANGED`（本仓库在 `HRACK-PANE` 上的 `:AFTER`
  方法）→ `(FRAME:CURRENT-WINDOW)` → `(PRESENT-WINDOW *ESCLADOS-INSTANCE*)`，而
  `*ESCLADOS-INSTANCE*` 由**命令循环**绑定（`top-level.lisp`），布局跑在那之前 → 它是
  NIL → 泛函数对 NIL 没有方法 → 报错 → **整次布局被打断** ✗。
  这个入口以前不触发，是因为 rack 是 `VERTICALLY` 的**第一个**孩子、拿到的 Y 正好是
  `0`（和初始值一样 → 变换没变 → 不发通知）；标签栏排在它前面之后 Y 变成 54 ✓，
  通知才第一次发出来 ✓。
  修法是回到根上 ✓（`esclados/frame/query.lisp`）：`CURRENT-BUFFER` / `CURRENT-WINDOW`
  在没有实例时返回 NIL，不把 NIL 喂给泛函数 ✓。这样 `DISPLAY-INFO` 那两处「防
  PRESENT-WINDOW NIL」的补丁也就不再是必需的（留着无害）。
- **标签栏点击一开始「没反应」，其实全是通的** ✓：`PUSH-BUTTON` 的 `:x/:y` 会被
  `INITIALIZE-INSTANCE :AFTER DEVICE-EVENT` 用**窗格的原生变换**反算一次
  （`sheet-x` = `untransform(native-transformation, x, y)`），所以按窗格坐标点必须给
  `NATIVE-P T` ✓。标签栏的原点在窗口 `(0, 29)`，不带的话 `y=10` 变成 `-19` ✓，落在
  标签外面 → 命中测试失败 → 「点了没反应」✗。事件、命中测试、分发这一段一直是好的 ✓。
- **验证时又发现两条关标签的真 bug** ✓（`test-tabs.lisp` 原本 5/8）：
  * `SHOW-BUFFER` 每切一次就**新建**一个 view 并推给 `BASE:VIEWS` ✗，而 `BASE:VIEWS`
    就是标签表 ✓ → 同一个缓冲区攒出好几个 view（旧的只是被 `HIDE-VIEW` 掉、留在表里 ✗）。
    于是 `CLOSE-BUFFER-TAB` 的 `(FIND BUFFER VIEWS)` 可能命中那个**藏着的**重复 view ✗：
    标签数不掉 ✗，而窗格挂着的那个 view 被藏掉 → 窗格还停在**已经关掉的那个**缓冲区上 ✗
    （实测：三个标签关掉当前那个，数出来还是三个 ✗）。现在优先**复用**那个缓冲区自己的、
    当前没挂在窗格上的 view ✓（`HIDDEN-VIEW-OF`），没有才新建 ✓。副作用是标签顺序也稳了 ✓
    （`frame:buffers` 靠 `BASE:VIEWS` 的顺序，新建再推到最前面的话，切一次缓冲区那个标签
    就跳到最前面 ✗）。
  * `CLOSE-BUFFER-TAB` 收尾时**先摘再问** ✗：`HIDE-VIEW` 会清掉那个 view 的 `window`，
    而 `FRAME:WINDOWS` 只看有 `window` 的 view ✓ → 关掉的若是当前那个，`PRESENT-WINDOW`
    立刻变成 NIL ✗，之后再想问窗格就问不到了 ✗。而且 `(MEMBER (BUFFER-OF-PANE PANE)
    REMAINING)` 是拿一个**缓冲区**去 MEMBER 一个 **view** 列表 ✗，永远不成立 ✗ → 每次都
    多走一遍 `SHOW-BUFFER` ✗。现在先记住窗格 ✓、比的是缓冲区 ✓。
  * 顺手删掉没人调用的 `FORGET-VIEW-OF` ✓。
- **验证** ✓：
  * `dev/repl/test-tabs.lisp` **8/8**（开三个 → 点标签切 → 再点另一个 → 关当前那个会自动
    切到剩下的 → 最后一个不让关）✓；标签顺序稳定 ✓。
  * 布局树实测（`probe-tab-layout.lisp`）：`TAB-BAR-PANE (0 29 1600 54)` ✓（正好在 29 像素
    的菜单栏下面）、split rack `(0 83 …)` ✓、文本窗格 `(12 83 1576 1163)` ✓ —— 文本区
    和接标签栏之前**一样大** ✓；info / minibuffer 仍在底部 ✓，窗口 1600×1354 ✓。
  * 截图 `dev/snapshots/tab-bar.png`：菜单栏下面一行标签，当前那个白底凸起、其余灰底 ✓。
  * 八套审计 + 按键审计全部失败数 0 ✓；`check-style --scope=main` 0 问题 ✓；
    `./run.sh` → `BUILD-OK` + `CORE-IS-LANGUAGE-NEUTRAL` ✓。
  * 分区重量过（`probe-split.lisp`）：单块 `(12 83 1576 1163)` ✓、左右分两块并排同高
    且都在标签栏下面 ✓、收成一块恢复 ✓；**上下分仍然不对** ✗（y 多 96、下面那块盖住
    info）——那是**早就有**的毛病 ✓（早先量到 y=102 而单块在 y=29，多出的同样是
    modeline 那一截），不是标签栏带进来的 ✓。**当天晚些的会话 9 把它修掉了** ✓，根因不是
    `PLACE-WINDOWS` 的算术，而是**孩子顺序**（换方向分区时新造的外层 rack 被排到了父的
    孩子列表末尾 ✗）——见上面会话 9 ✓。
- **真鼠标确认过了** ✓（会话 9 开头用户回「可以了」）：点标签栏能切缓冲区 ✓。

### 2026-09-24（会话 8：顶栏不再重复列缓冲区，顺带修掉菜单里的死条目）

标签栏接回去之后，菜单栏顶栏上每个缓冲区那一条就和标签栏重复了。现在只留「Buffers」
子菜单当兜底入口。

- `refresh-buffer-menu` 只往 `buffers-table`（子菜单）里加条目 ✓，顶栏 `buffer-menu`
  只留「Buffers」「New buffer」「Close buffer」✓。
- **顺带修掉一个真 bug** ✓：原来刷新菜单是「删掉**当前**缓冲区那些名字再重新加」✗，
  于是**关掉的**缓冲区名字永远留在菜单里 ✗。实测子菜单里积着 `*scratch*` / `three` /
  `two` 三个早就没有的缓冲区 ✗（顶栏那份因为每次加载 `tab-bar.lisp` 会重置成字面量
  而看不出来 ✗）。现在两个表都**整个清空再铺** ✓（`CLEAR-MENU`，先收集再删 —— 映射
  过程中不能改那张表 ✗；`:INHERITED NIL` 免得删到 `INHERIT-FROM` 的表上 ✗）。
- 顶栏那份保留的理由（唯一被真实鼠标验证过的通道）写在 `tab-bar.lisp` 的注释与
  `dev/README` 第 6 条里 ✓，没有变。
- **验证** ✓：`probe-menu-bar.lisp`（新）量出顶栏 **3** 条（两个叶子 + 一个子菜单）✓、
  子菜单 **4** 项 = 标签栏那 4 个缓冲区 ✓（修之前是 7 项 ✗）；`test-tabs.lisp` 8/8 ✓；
  `./run.sh` → `BUILD-OK` + `CORE-IS-LANGUAGE-NEUTRAL` ✓；`check-style --scope=main`
  0 问题（94 个文件）✓。
- **真鼠标确认过了** ✓（会话 9 开头用户回「可以了」）：标签栏能点 ✓。顶栏那条「Buffers」
  子菜单**还没请人点过** ✗（它是兜底入口，主入口已经是标签栏 ✓）。

### 2026-09-24（会话 6，续：Euler 公式的 ∞ 跑到求和号右边）

现场报告：「Euler 公式 infty 位置不对，应该在求和号上面，现在在右边」。裁图核对渲染：
Σ 的**上方是 `1`、下方是 `n`** ✓ —— 也就是说引擎的 display-style 上下限叠放是**对的** ✓，
问题在**那条公式的写法** ✗。

- **根因**：`big` 的签名是 `(big NAME lower upper BODY...)` ✓（`math-objects.lisp`
  的 `big-noads` 与文件头的语法表都这么写），而 demo 里写成了
  `(big sum n 1 infty (frac 1 (^ n 2)))` ✗ —— 于是 `lower=n`、`upper=1`，
  **`infty` 掉进了 BODY** ✓。body 是排在算子右边的，所以 ∞ 落在 Σ 右侧 ✗，
  渲染成 `Σ_n^1 ∞ 1/n²` ✗。
- **改法**：下限写成**一个**表达式 `(= n 1)`，上限给 `infty` ✓：
  `(big sum (= n 1) infty (frac 1 (^ n 2)))` → `\sum_{n=1}^{\infty}` ✓。
  只动了 demo 一行，引擎与语法都没改 —— demo 里另外两处 `big int`
  （`(big int (- infty) (+ infty) BODY)`、`(big int 0 1 BODY)`）本来就是对的 ✓，
  所以两行积分一直正常 ✓。
- **验证**：和号自己的盒从“宽 130 高 36”变成“**宽 44.9 高 58.4**” ✓
  （宽变窄、高变高 = 上下限叠放 ✓），整式跟着变窄 ✓；重跑 demo 后裁图确认 ∞ 在
  Σ 正上方、`n=1` 在正下方 ✓；`dev/audits/check-math-objects.lisp` → 51 项、0 失败 ✓。
- 教训：这类“参数移位”不会报错 ✓（`BODY...` 是变参，多给一个表达式完全合法 ✓），
  但会在屏幕上表现为“某个符号跑到旁边去了” ✗ —— 公式在本编辑器里就是 Lisp 对象，
  所以“文档写错”就是唯一的错处 ✓。

### 2026-09-24（会话 6：残影与白条的根因 —— 后端擦除框漏了设备变换）

接着会话 5 那两条“未验证”的症状（多个光标残影、整行/半行被擦白）在真实窗口里复现，
这次定位到了**根因不在编辑器，而在 McCLIM 的 SDL2 渲染后端**。

- **现象（逐行量墨迹，窗口坐标固定）**：把光标从一行移到下一行后，**上面那一行**的暗
  像素会掉一截（“binomial:” 那个公式行 3626 → 3128，正好是它盒子的**下半 30 像素**）；
  在同一行内反复移动光标后，这一行上留下 8～9 根 3px 宽的纯蓝竖条（光标块的下半截）。
  两者都能在“整屏清 + 全量 replay”之后仍然存在——所以不是 replay 逻辑能修的。
- **挂桩定位**：给 `line-top-of`/`line-height-of`、`medium-clear-area`、`draw-line`
  三处挂桩后跑一轮交互（15 行 12 列起，30×C-f + 12×C-b）：`medium-clear-area` 在这轮里
  **只被调用在光标所在行的框上**（15 行、17 行，以及行高为 0 的空行），而被擦伤的那一行
  **从来不在调用列表里**；`draw-line` 读到的行顶/行高与擦除框的数值完全一致。
  也就是说：几何是对的，**擦的位置错了**。
- **根因**：`mcclim/extensions/render/backend/medium.lisp` 的 `medium-clear-area` 把参数
  **直接**喂给 `clear-image`，而镜像的像素数组是按**设备坐标**索引的。同一个文件里
  `medium-draw-rectangle*` 做了 `with-transformed-positions*`、
  `medium-draw-text*` 做了 `with-transformed-position`，都带上了
  `medium-device-transformation`，**只有清屏漏了**。文本窗格在窗口里的原点是 (12, 29)，
  于是每个擦除框都落在文字**上方 29 像素、左方 12 像素**：
  - 擦第 N 行的框实际擦掉第 N-1 行的下半 30 像素。第 N-1 行不在重画集合里，
    就一直“只剩字形上半截”；
  - 光标块高约 60，框只擦到它的上半，下半截留成蓝竖条——所以残影只出现在光标所在行，
    且随 C-f/C-b 一根一根累积。
- **修法**：与 `medium-draw-rectangle*` 同款——`climi::with-transformed-positions*`
  套上 `medium-device-transformation`，并把矩形规范化（`x2<x1`/`y2<y1` 时交换）。
  hw/sw 两个 sdl2 medium 类都继承 `render-medium-mixin`，一处覆盖两边。
- **验证（A/B 对照，`dev/repl/probe-clear-area.lisp`，可复跑）**：临时把
  `medium-clear-area` 换成可切换的两个实现（`:old` 旧写法 / `:new` 现在的写法），
  做同一个动作——光标停在第 15 行、在一行之内右移 5 次（这样只有第 15 行是脏的，
  第 14 行不会被重画，擦到哪就留在哪），量第 14 行（“binomial:”）的暗像素：
  - **旧写法 3438 → 2940（差 −498）**，正好是被切掉的那 30 像素高的一条；
  - **新写法 3438 → 3429（差 −9）**，只剩抗锯齿边缘的抖动。
  - 每个模式前面都先整屏重画一次取基线（旧写法只有整屏重画才修得干净：所有擦除都排在
    所有绘制之前）。
- **旁证（原复现路径，第 15 行第 12 列起 30×C-f + 12×C-b）**：各行墨迹基本不变
  （14 行 3613→3617，12 行/19 行完全相同，15 行的差异来自光标块本身遮住了字形）；
  蓝像素只剩光标所在行的**一根**（186 px），不再是多根残影；
  裁图目视确认 “binomial” 公式完整、没有蓝色竖条。
- 第一次测出这个数字时判据选错了（拿“光标在 14 行 vs 在 15 行”作前后两次测量），
  结果时好时坏：光标离开第 14 行会让它变脏、被重画，顺手就把误擦的那条补回来了。
  改成“一行之内移动”之后稳定复现。
- **结论**：会话 5 改的行指纹 + 布局不变量是**必要条件**（否则挪位的行根本不会重画），
  但**充分性在上游后端**——只改 replay 逻辑永远修不掉这两个症状。
- 顺带发现一条**次要遗留**（不是这次报的症状）：擦除框合法地压到邻行时（某行向上挪），
  那一行会被重画但不会被擦，抗锯齿边缘会叠加变深约 2% 的暗像素；落点修好后这种越界
  重叠已基本不再发生。

### 2026-09-23（会话 5：点击冻死 + 光标残影）

起因是两条现场报告：「光标有多个，而且光标点击的时候整行可能会被白条遮住」。

- **光标残影不是多光标**：`site-count` 一直是 1；把冻住那一帧的镜像量出来，是 7～8 个
  3px 宽、28～29px 高的纯蓝竖条（`+blue+`，即 `draw-cursor` 的矩形）留在 8 个不同行上。
- **点击会永久冻死窗口**：抓到了确凿的栈——
  `COM-MOVE-TO-POINTER` → `VIEW-POSITION-AT-PIXEL` 收到 `#<TEXTUAL-VIEW>` →
  `NO-APPLICABLE-METHOD` → 冲出 `top-level` 的 `handler-case`（它只接
  `unbound-gesture-sequence` 与 `abort-gesture`）→ frame 的事件线程进不了调试器
  （SBCL 前台锁，非主线程会一直等）→ 窗口冻死。触发条件是**点在任何不是文本窗格的地方**
  （菜单栏、左边 12px 的 gutter、info、minibuffer）：指针事件交给指针下最内层的 sheet
  （`silex/windowing/ports.lisp` 的 `distribute-event` 用 `compute-pointer-event-sheet`），
  那些窗格的 `stream-default-view` 是 `+textual-view+`。两条修法：
  `esclados/top-level/top-level.lisp` 的命令循环补一个 `error` 子句（在迷你缓冲里报错并
  继续读事件，任何命令报错都不再冻死窗口），`motion-table.lisp` 的两个指针命令先
  `pointer-event-view` 确认事件 sheet 上是 climacs 视图、否则什么都不做。
- **残影/白条的根因在增量重绘**：指纹原来只有「内容 + 装饰 + 光标列」，**不含行的位置**，
  而行的 y 是上面各行行高累加出来的；上面某行一变高/变矮（换字号、插入公式、窗口刚排布完
  时换行宽度从 nil 变成真实宽度），下面所有行都挪了位而指纹没变，于是一行都不重画。
  指纹补上**行顶 + 行高**；`line-layout-for` 另外补了「重新量出来行高变了就从该行起作废
  量过的表」这条不变量，`replay-output-record` 里改成先问布局再取位置，保证擦的框和画的框
  是同一个（详见 `rich-text.md` §7）。
- 验证：`check-style --scope=main` 0 问题；核心构建 `BUILD-OK`；
  `check-variable-text-layout` / `check-soft-wrap` / `check-rich-text-framework` /
  `check-rich-text` / `check-rich-text-objects` / `check-formula-inline` /
  `check-math-objects` 全部失败数 0。
- 未验证：残影与白条只在真实窗口里出现过，本轮结束后**没有活着的 SDL2 窗口**可复跑
  （调试 REPL 被上面那个冻死线程拖住，进程停在退出中途），需要重开窗口再确认一次。

### 2026-09-23（精简：只留四类对象 + 核心编辑器）

目标收敛为四类对象（文本、富文本、图片、公式）与三项编辑能力（打字与光标、命令与
键绑定、多窗口/分区/标签栏），其余整体精简。

- **删掉无调用者的代码**：`code/base/` 的 `window.lisp`（`update-window` /
  `update-window-from-view` / `view` 泛函数）、`null-analyzer.lisp`、`view-class.lisp`，
  以及 `analyzer.lisp` 的 `update-analyzer` / `update-analyzer-from-buffer` ——
  fundamental 视图走的是自己局部的 `update-analyzer` → `fundamental-syntax:scavenge`。
- **删掉语言支持与 I/O**：Common Lisp 分析器、CL 视图、缩进子系统，以及 `io.lisp`、
  `esclados/io`、paredit/search/debug 三张命令表；`eikonal.extensions` 因此变成空壳。
- **删掉 8 个已无依赖者的 vendored 项目**：eclector、incrementalist、
  concrete-syntax-tree、spell、trucler、bitfield、`utilities/print-tree`、
  cluffer-emacs-compatibility，外加 esclados 的 event-handling / help / example。
- **旧名统一为 `eikonal`**：环境变量 `EIKONAL_EXTENSIONS` / `EIKONAL_RUN`、缓存目录
  `_eikonal-fasl/`、`:build-pathname`、配置路径、LaTeX 书稿（`documentation/eikonal.tex`、
  `\sysname`）、三个生成脚本里写错的包名、CI。CI 另外去掉了不会被 ASDF 找到的克隆
  步骤，补上 `libsdl2-dev`（真正卡住 build 的是 `sdl2/src/library.lisp` 里 load 期的
  `(cffi:use-foreign-library libsdl2)`，不是缺头文件）。
- **书稿同步**：删掉只讲 CL 模式的四章（用户手册、语法内部、缩进内部、附录）与 12 张
  只被它们引用的图；`chap-intro` 里关于 Eclector 与 CLIM 依赖的说法改成现在的架构。
- 验证：`check-style --scope=main` 0 问题；核心与扩展两次构建 OK；
  `check-rich-text-framework` / `check-variable-text-layout` 失败数 0；
  CI 的 `build-binary` 全链路本地复现通过。

### 2026-09-21（会话 4：关不掉的窗口 + repaint 之后整窗变白）

起因：真实窗口里出现"点关闭没反应、留在屏幕上"的 Climacs 窗口，以及"内容自己变白"的
窗口。两个都是真问题，一个是调试外围的，一个是本仓库的。

- **repaint 之后整窗变白（本仓库的 bug，已修，`d917ecb`）**：每个 pane 都带
  `always-repaint-background-mixin`，任何 repaint（expose、滚动、显式
  `dispatch-repaint`）都会先用背景色把 pane 刷一遍，而这发生在 view 画完之后；增量
  重绘只画"指纹变了"的行，刷完之后一行都不匹配，于是窗口**一直白着**，直到缓冲区恰好
  变化——看起来就像卡死。修法：`clim:handle-repaint :after`（`text-pane`）里
  `forget-painted-state` + 立刻 `clim:replay`，让"擦掉它的那次 repaint"顺手把它画回来。
  复现与验证都在真实 SDL2 窗口里：`demo` 铺好内容后显式
  `(clim:dispatch-repaint pane clim:+everywhere+)`，修之前快照从 10 条文本带掉到 1 条，
  修之后前后两张快照逐字节相同（md5 相同）。6 个 headless 审计（framework 16 /
  variable-text 8 / rich-text 11 / decoration-editing 21 / formula 10 / soft-wrap 12）
  重跑全部 0 失败。
- 文档：`documentation/rich-text.md` §7 补了这段（增量重绘与 repaint 协议的交界）。

- **关不掉的窗口（调试外围的 bug，`cf671bc`）**：`stop-climacs` 用
  `(clim:frame-exit frame)`。对 `standard-application-frame` 它只是
  `(signal 'frame-exit)`（`toolkits/clim/frames/frames.lisp:373`）——这个 condition 是
  给 **frame 自己的顶层循环**接的，从 REPL 线程调用时那个线程里没有 handler，`signal`
  等于什么都没做：frame 一直 `:ENABLED`，窗口还在屏幕上，但没人再处理它的事件，于是
  关不掉。在干净的 SBCL 上可稳定复现（start 之后立刻 stop，10 秒内不 disown）。
  修法：走"窗口管理器要求关窗"这条路——往顶层 sheet 送一个
  `clim:window-manager-delete-event`，`handle-event` 会在 frame 自己的线程里
  `frame-exit`（`toolkits/clim/panes/composition.lisp:261`），之后照常 disown、销毁
  窗口；SDL2 的 `assert-sdl2-thread` 也不会被跨线程拆解踩到。验证：干净 REPL 里
  `(start-climacs)` → `(stop-climacs)` 后窗口立即消失、状态 `:DISOWNED`；失败时保留
  `*frame*` 以便重试，不再把僵尸对象当成"没有 frame"。
- 顺带两条调试结论（都写进了 `dev/README.md`）：
  - **不要**为了重跑演示直接用 `cluffer` 删行/并行清空缓冲区：那绕过了分析器的变更
    通知（只有 GUI 的 `insert-table`/`delete-table` 会通知它），分析器的 prefix 留下
    旧行，重绘把旧内容和新内容叠着画。要重来就重开 frame。
  - McCLIM 自带的 bitmap 写出器对 SDL2 后端的镜像图报
    `CLIM-EXTENSIONS:UNSUPPORTED-BITMAP-FORMAT`；改用自己写 PPM
    （`repl/climacs-tools.lisp` 的 `write-ppm` / `snapshot-frame`），再用
    `repl/ppm-tools.py` 转 PNG / 裁图 / 数文本带。
- `repl/demo-rich-text.lisp` 收成一个 `(demo)`：重开 frame → 铺 4 行演示内容
  （等宽正文 / 加粗放大 40 号 + 绿色 + 黄底 / 文字 + 行内图片 + 文字 / 长行软换行）
  → 打印几何 → 抓 PPM。实测几何 `(:wrap-width 1588 :line-heights (30 47 46 151)
  :line3-rows 5 :layout-width 1568)`，快照里 4 个逻辑行、第 3 行折成 5 个显示行。

### 2026-09-20（会话 3，续：富文本架构）

- 新增 `code/base/decorations.lisp`：`(行, 列)` 区间的属性表 + `decorated-buffer-mixin`
  + 变更行号（`consume-decoration-change`），`standard-buffer` 混入。
- 新增 `code/gui/mcclim-esa/base/inline-object.lisp`：行内对象协议，
  CLIM pattern（图片）直接支持，`make-box-object`；非字符 item 退化为打印形式。
- fundamental 视图的行布局从"每行一个样式"改成 **segment 序列**：
  文本段（同属性一段，逐 item 的 x 偏移）与对象段（一个 item，自报宽高），
  列→x / x→列、绘制、光标、bounding、缓存键（item + 该行 decorations）全部跟着改；
  decoration 变化在 `replay-output-record` 里被消费，从受影响行失效布局。
- 架构与图片/公式的接入方式写在 `documentation/rich-text.md`。
- 验证：`check-rich-text.lisp` 10 项断言全过；真实 SDL2 窗口里
  `check-live-rich-text.lisp` 走通（加粗放大 + 行尾插图，重绘正常、总高变大）。
- 期间修掉一个自己引入的 bug：`line-layout-key` 同时是 struct 访问器（1 参）和
  一个 3 参函数，后者覆盖了前者，导致真实窗口重绘时报
  "invalid number of arguments: 1" 并把 Mirror Lock 卡住；改名
  `compute-line-layout-key` 后消失（headless 测试没覆盖到，因为那条路径只在
  真实 pane 的红色重绘里走）。
- 属性随编辑移动（行内单 item）：`adjust-decorations-for-insertion` /
  `-deletion` + `com-insert-item` / `com-delete` 接线。
- 换行被插入/删除时的迁移：`adjust-decorations-for-line-split` / `-join`
  （端点映射，跨断点的 span 连成一段）+ `com-open-line` 接线，
  `check-decoration-editing.lisp` 扩到 21 项断言全过。
- 数学公式：新增扩展系统 `second-climacs-math`（`code/extensions/math/second-climacs-math.asd`
  + `packages.lisp` + `formula.lisp`）；`check-formula-inline.lisp` 10 项断言全过。
  后来（"只留框架"）把它从 `second-climacs-extensions` 的默认列表里摘掉，改成按需
  `asdf:load-system`；`check-formula-inline.lisp` 改为显式加载它。
- 软换行：行布局从"一行 = 一个显示行"改成 `line-layout` 含多个 `row`
  （`line-row-ranges` / `slice-segments` / `wrap-segments`），几何/绘制/命中/光标
  全部按显示行走；协议加 `view-position-pixels`，`scroll-to`/`viewport-area` 跟着改；
  `check-soft-wrap.lisp` 12 项断言全过（原有 4 个审计无回归）。
  期间踩了两个坑：`wrap-segments` 的 `dolist` 括号少了一层（导致每个 segment 都当成
  一行结束）、以及 object segment 的 `offsets` 是空向量（换行时不能按 item 宽度取）。
- **框架与具体实现解耦的验证**：`check-rich-text-framework.lisp` 16 项断言全过——
  只加载核心时 `typesetting` / `second-climacs-math` 都不在镜像里；在核心之外（CL-USER）
  新定义一个行内对象类、只实现三个导出的泛型，就能被布局度量（40px 宽）、撑起行高
  （27.0 vs 14.8）、被命中（左右半分别落到对象列/对象之后）、被画出来（1041 个蓝像素）；
  decorations 的公开 API 在核心之外可用（区间内生效、区间外不生效、变更通知报行、
  插入时 span 变长、clear 清空）；另外确认**扩展入口默认只带语言支持**，公式扩展不在
  列表里、但显式 `asdf:load-system` 仍然能单独加载。
- 文档口径按"只留框架"重写过：`rich-text.md` §3 是扩展点清单，§5 写明 LaTeX/图片格式/
  字形保真/语言模式都留给扩展，§6 只列框架层面的缺口。
- 另外查明一个**调试通道的坑**（不是编辑器的问题）：从 REPL 线程用
  `EXECUTE-FRAME-COMMAND` 驱动编辑器时，redisplay 跑在那个线程上，而 McCLIM 的 SDL2
  后端在 redisplay 里会读 SDL2 的全局鼠标状态表（`SDL2:PUSH-USER-EVENT` →
  `CLIM-SDL2-GET-GLOBAL-MOUSE-STATE`），那张表同时被 SDL2 事件循环线程写，于是 SBCL
  报 "Unsafe concurrent operations on #<HASH-TABLE>"（或干脆卡在 Mirror Lock 上）。
  现在的做法：REPL 里只用 `CLUFFER:INSERT-ITEM` 直接改缓冲区，再用
  `CLIM:DISTRIBUTE-EVENT` 送按键让 frame 自己的线程重绘。布局用到的三张表
  （metric-table / line-fingerprints / painted-heights）也改成 `:synchronized t`，
  免得命令线程和重绘线程同时碰它们。

### 2026-09-20（会话 3，续：不等宽/不等高布局实现）

- fundamental 视图不再用"一个字符宽 × 一个行高"的网格：新增 layout engine
  （每行实测 `line-metrics`、累计行顶、缓存与失效）与布局协议
  （`view-line-top/-height/-width`、`view-layout-height/-width`、`view-line-at-y`、
  `view-column-x/-at-x`、`view-position-at-pixel`，默认实现是网格，CL 视图继承）。
- 扩展点：`VIEW-TEXT-STYLE` + `FUNDAMENTAL-VIEW` 的 `TEXT-STYLE-FUNCTION`，
  改样式后 `INVALIDATE-LAYOUT`。
- `cursor-visibility.lisp`（视口/滚动）与 `motion-table.lisp`（指针定位）改走协议；
  `replay-output-record` 按行顶/行高定位与擦除，行高变化时重画下面的行。
- 验证：headless 8 项断言全过（`check-variable-text-layout.lisp`），真实 SDL2 窗口里
  几何/命中/改样式后重绘都正常（`repl/check-live-layout.lisp`）。
  仍然缺：一行内的 run、CJK 字体回退、非文本 item。见 §6.2。

### 2026-09-20（会话 3，续：文本度量审计）

- 实测了「不等宽 / 不等高」能力：布局是固定网格（单一 `character-width` +
  `line-height`），比例字体与混合行高都会让定位失配；CJK 因 McCLIM 只有 DejaVu
  的硬编码族映射而渲染成 .notdef 方框；非字符 item 会在渲染层 `coerce` 报错。
  细节与数字见 §6.2。
- 新增三个审计脚本（`dev/audits/`）：`check-font-metrics.lisp`、
  `check-glyph-dump.lisp`、`check-buffer-items.lisp`，都不开窗。

### 2026-09-20（会话 3）

- 整理工作区：调试脚本/日志移入 `dev/`（`repl/`、`audits/`、`diagnostics/`，
  见其 `README.md`）；修正脚本里写死的绝对路径；统一文件权限。
- 把三个仓库的改动本地提交（未 push）：Second-Climacs `cf29b91`、`141b326`；
  McCLIM `94f1cd1`、`38a4d2b`；esclados `d944e88`。见 §3.4。
- 本日志与 `documentation/local-changes/` 一并写入 Second-Climacs。
- 注意：`dsh/`、`typesetting/` 两个 checkout 也有未提交改动，与 climacs-2 无关，未处理。

### 2026-09-20（会话 2）

- 核心与语言扩展解耦：删除核心对 `second-climacs-syntax-common-lisp` /
  `second-climacs-clim-common-lisp-view` 的依赖，清掉两个死 nickname，
  把 `com-print-expression-tree` 从核心搬到 CL 扩展（它顺带是核心依赖
  `utilities.print-tree` 的唯一原因）。
- 新增 `second-climacs-extensions.asd` 作为扩展唯一入口；`run.lisp` 增加
  `CORE-IS-LANGUAGE-NEUTRAL` 断言与 `EIKONAL_EXTENSIONS` 开关。
- 验证：核心单独构建通过且不含任何语法分析器；扩展进入后解析结果与拆分前完全一致
  （4093 wad / 117 拼写标记）；`EIKONAL_EXTENSIONS=1 ./run.sh` 通过。

### 2026-09-20（会话 1，记录由本日志追溯）

- 打通在本地 McCLIM fork 上的构建（ASDF 产物重定向到工作区）。
- 修按键：编辑键字符、Shift 字符、字符重复插入、`C-Space`。
- 修渲染：字符宽度、光标块高度与列位置、窗口/字号、scroller 高度。
- 性能：行指纹局部重绘 + McCLIM 侧 memcpy / 局部 present。
- 修 McCLIM SW 后端 `medium-draw-polygon*` 缺 primary method 导致的崩溃。
- 建立常驻 REPL 调试通道与一批诊断脚本。

### 2026-10-19（聊天对象的 REPL 视图）

- `chat-session` / `chat-message` 补 `print-object` 与 `describe-object`：会话看
  锚点、状态、消息条数、backend 与回合统计；消息看 role、kind、tool、字符数、
  error/final、耗时与时间戳。
- 新审计 `dev/audits/check-chat-inspect.lisp`：**14/14**，无窗、不连模型。

### 2026-10-19（折叠行的 CLIM presentation）

- `chat-render.lisp` 定义 `chat-message-presentation`，并给
  `inline-object-presentation-type` 加 `chat-message` 方法。
- 折叠行照旧先画，再在**同一个矩形**上调用 `present-text-span` 记一条
  presentation：单条消息、以及展开串里的每条成员各一条；绘制、光标、折叠区间都不变。
- 点击接线：`handle-event` 先用
  `FIND-INNERMOST-APPLICABLE-PRESENTATION` 找 presentation，命中才走
  `THROW-HIGHLIGHTED-PRESENTATION`；translator 只绑 **Shift + 左键**
  （`:describe-chat-message`），所以普通左键照旧翻折叠框、焦点/光标行为不变。
- 命令 `COM-DESCRIBE-CHAT-MESSAGE` 在迷你缓冲报 role/kind/字数/工具名与前 80 字。
- 新审计 `dev/audits/check-chat-presentation.lisp`：**4/4**（类型、类型名、记录对象、
  translator 已登记）。**真窗口的 pointer 翻译还没验**：离屏审计不能证明
  command loop 的 `*input-context*` 在点击时是什么，留一个窗口探针。
- 另：本轮的 `chat-session`/`chat-message` REPL 视图见上一条。

## 9. 文件索引（合并为单仓后的位置）

```
eikonal/                                   编辑器本体（原 Second-Climacs；19 个子项目已并入）
├── run.sh / run.lisp                      构建入口（构建 + 加载校验，可开窗）
├── eikonal.extensions.asd                 扩展唯一入口（目前是空壳：语言支持已删）
├── code/                                  核心与扩展
│   ├── base/ syntax/fundamental/          语言中立的编辑器核心（含 object.lisp、undo.lisp）
│   ├── gui/mcclim-esa/                    GUI：窗口、标签栏、分区、视图、聊天面板（chat.lisp）、
│   │                                      C-x b 按名字切缓冲区（buffers.lisp）
│   ├── chat/ dsh/ 聊天：会话模型与后端协议；同进程接 dsh 的后端（可选系统）
│   └── extensions/math/ rich-text/        扩展：公式、富文本（显式加载，不在默认清单）
├── documentation/
│   ├── local-progress.md                  本文件（§6.5 撤销/重做、§6.6 C-x b）
│   ├── rich-text.md                       富文本架构（decorations / segments / 行内对象 / 图片 / 公式）
│   └── local-changes/*.patch              改动快照
├── dev/                                   调试外围（见其 README.md）
│   ├── repl/                              常驻 REPL 通道与调试工具（check-live-*.lisp）
│   ├── audits/                            能力/按键/布局/富文本/撤销/切缓冲区审计脚本
│   ├── snapshots/                         真实窗口的截图（PPM 中间产物不入库）
│   ├── tools/                             符号表与字体度量生成、探针
│   └── bootstrap.lisp                     各脚本共用的 ASDF 重定向前置
├── esclados/                              本地改动的 ESA 框架
├── cluffer/ text-editing/ stealth-mixin/  依赖项目
├── typesetting/                           排版库（公式扩展用）
├── utilities/print-items/                 工具库
├── papers/ TeXmacs/                       论文与只读的 TeXmacs 源码参考
└── tools/                                 check-style.py、inventory.py 等仓库工具

local-projects/                            （仓库之外）
├── mcclim/                                本地 SDL2 fork（独立仓 physcrf/mcclim，2026-10-07 移出）
├── sdl2/                                  SDL2 的 Lisp 绑定（独立仓 physcrf/sdl2，同批移出）
├── system-index.txt                       外部工具自动生成的 ASDF 系统索引（勿手工维护）
└── _eikonal-fasl/                         编译缓存
```
