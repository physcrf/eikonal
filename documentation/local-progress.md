# eikonal 本地进度日志（原 climacs-2）

> 最后更新：2026-10-20
> 基线版本：Second-Climacs `6cf7c3d` / CLIM `9448ae2` / esclados `61e2698`
> 已本地提交（未 push）：Second-Climacs `cf29b91` `141b326`；CLIM `94f1cd1` `38a4d2b`；esclados `d944e88`
> 环境：SBCL 2.6.0.debian，`DISPLAY=:0`（8192x2304，约 175 DPI），CLIM 的 SDL2 软件渲染后端
>
> 2026-09-23 起本树做过一次**大幅精简**：Common Lisp 语言支持、文件 I/O、8 个
> vendored 项目等已删除，全仓旧名统一为 `eikonal`。下面「当前状态」各节
> （§0–§7、§9）按精简后的树维护；§8 只保留按日期归并的里程碑，逐条变更
> （2026-09-20～10-19，约 200 条）在 git 历史里，检索方式见 §8。
>
> 2026-10-20 起：隔壁 harness（旧称 dsh）的系统名统一为 `eikonal.harness.*`；
> 文中「dsh」是同一个东西的历史叫法。

## 0. 一句话状态

核心编辑器（纯文本、语言中立）在本地 CLIM fork 上**已经可用**：能构建、能开窗、能打字、光标位置正确、按键不重复不错位、按键重绘不再是整屏。
目标收敛为四类对象——**文本、富文本、图片、公式**——都能作为 Lisp 对象经 CLIM
presentation 展示；编辑器能力只留打字与光标、命令与键绑定、多窗口/分区/标签栏。
文件读写做了，两种外部表示按后缀分派：纯文本（UTF-8）与 `.eik`（eikonal 文档 —— 一个
**页面**，写成一个可运行的 Lisp 形式，载入它就是跑它，得到页面对象）。
Common Lisp 语言支持（分析器、CL 视图、缩进）后来整体从树里**删掉**了（2026-09-23），
「Lisp 编辑」那一摊随之作废；扩展入口 `eikonal.extensions` 保留为空壳，以后加回语言
支持时从那里进。

## 1. 目标与边界

- 目标：在本地 CLIM（SDL2 fork）上把编辑器跑成"真的能编辑东西"的样子。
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
  `code/base/file-io.lisp`，路径那一层在 `code/gui/clim-esa/files.lisp`。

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
| 输出面板光标（上下走 / Tab 翻折叠框） | ✅ 焦点能从输入框交到**对话区**（点对话区、`C-c C-p`，或输入框里 `Shift-Tab`）：对话区**正文的字上**画一块与输入框同款的**实心方块**（一个字宽、块里的字反白、与编辑区光标同一个蓝；2026-10-19 之前是一根 3 像素竖条，用户当天要「和输入框一致」），`↑` / `↓` 在消息与展开的正文里**逐行**走（保留目标列）、`←` / `→` 在行内**按字**走（列号按每一段 run 的字数累加；2026-10-20 修过一处只加 1 的错 —— 行内代码之后的行按左会停在原地、走到第一段末尾才跳回去），走到项尾 / 行尾跨到下一项 / 下一行，点哪一行哪个字就停在哪个字上；光标压在折叠框上时 `Tab` 展开 / 收起那一项（串展开后停在某条成员上只翻那一条，与鼠标点它一致）；折叠行的命中区间从**画框前的流光标**起算（2026-10-20 修：框记录的外接矩形是在项记录里量的，y 比流坐标多出一行，光标 / Tab / 点击会差一行）；光标格的 x / 宽度与白字位置改用**这一行自己的前缀宽度**量（2026-10-20 修：`POSITION-FROM-TEXT-INDEX` 对「：62/62。」这类汉字标点后跟数字的混排报的字宽不对，方块盖不住原字、白字和原字错位）；`Escape` 回输入框，焦点在面板上时普通字符不会悄悄进输入框，输入框/编辑区那块文本光标同时灭掉。**移动光标只重画方块那一块**（删旧记录、画新记录、只重放旧新两块矩形；160 条回答的会话里一步 3ms，整段重放 36ms），不整段重放。面板没有缓冲区，所以锚的是**项的身份 + 项内第几行 + 行内第几个字**（项区间在每次重画时由 `CHAT-DRAW-TRANSCRIPT-ITEMS` 记下，行与字宽从这一项的输出记录里反查，走 CLIM 的 `POSITION-FROM-TEXT-INDEX` / `TEXT-INDEX-FROM-POSITION`），不靠文本 point | `dev/repl/probe-chat-transcript-cursor.lisp`（35/35：焦点 / 命令表 / 方块像素与宽度 / 字反白 / 移动后旧方块无残留 / 按行移动 / Tab 展开收起 / Escape 回去）、`dev/repl/probe-chat-cursor-runs.lisp`（7/7：一行多段 run（行内代码 / 粗体）时，从行尾往左每一步 x 都严格变小、往右每一步严格变大，不卡住也不跳回）、`dev/repl/probe-chat-cursor-speed.lisp`（5 项：走一步 ~3ms，整段重放 ~36ms，命令循环不再自动重放）；见 §8 2026-10-19（输出面板光标）、2026-10-19（面板光标改成与输入框一致的实心方块）与 2026-10-19（面板光标移动不再整段重放） |
| 输入框高度固定 | ✅ 输入框卡片（`chat-composer-pane`）的高度**永远是 `*CHAT-INPUT-HEIGHT*`**（三行正文 + 上下各 8 像素留白），输入区 scroller 永远是它减 18；窗口拉高 / 压矮时只有对话区跟着变长变短。做法是给卡片加一条 `compose-space`，只钉高度、宽度的 min/max 仍照 SPACING-PANE 算（子 scroller 的 `max-height` 是 `+FILL+`，不钉的话 vrack 会把多出来的高度也分给输入框） | `dev/repl/probe-chat-input-height.lisp`（12/12，离屏：默认 / +500 / -400 / 拉回默认，卡片与输入区高度始终 126 / 108）；另 `probe-input-border` 56/56、`probe-panel-look` 11/11；见 §8 2026-10-19（输入框高度固定） |
| 输入框边界与正文对齐 | ✅ 卡片的左右两条竖边与对话正文的**页区**边界重合：左边 16，右边 16 + 墨余量 8 = 24（`+CHAT-COMPOSER-RIGHT-INSET+`）。原来卡片两边都缩 16，右边比正文页区多探出 8 像素；现在卡片外沿正好压住页区两条竖边，里面的输入区按左右各 1 像素边框内缩 | `dev/repl/probe-input-border.lisp`（56/56，空着 / 有字 / 发出后 / 再打字 / C-x e 窄面板 / 收尾，每一帧都量卡片外沿 == 页区边界）；见 §8 2026-10-19（输入框边界与正文页区对齐） |
| 会话落盘 + 回合停滞看门狗 | ✅ 会话写进状态目录的 `chats.lisp`（默认 `~/.eikonal.d/`，可由 `EIKONAL_STATE_DIR` 改；审计与探针都指到临时目录）：Lisp 可读数据、原子替换（临时文件 + rename）、一把 bt 锁、回合内 0.5 秒节流；**没有任何已登记会话时绝不写**；**每条消息正文落盘截到 16K 字符并接一个明确标记（内存里的会话一个字不截）**；坏记录跳过时会 warning（说清第几条、哪个锚点）；以 `:running` 落盘的会话恢复成 `:idle` 并补一条「被打断」说明；回合连着 `*chat-turn-stall-seconds*`（默认 300）秒没有新消息就写说明、并把跑回合那个线程的栈 dump 到状态目录，同一段停滞只 dump 一次 | `dev/audits/check-chat-store.lisp`（45/45）、`dev/audits/check-chat-stall.lisp`（16/16）；见 §8 2026-10-09（会话落盘 + 看门狗）与 §8 2026-10-09（长消息略缩 + 落盘上限） |
| 正式回答整段、之间全折 + 过程内容合并（语言中立判断） | ✅ **助手写的正文一律整段铺开**（正式回答＝助手那步没有工具调用的 `:text`，`FINAL-P`；**中间叙述**＝同一对 role/kind 但显式 `FINAL-P NIL` —— 用户 2026-10-13 明确要「中间叙述不折叠」，那是模型写给用户看的说明）；**你的消息与模型提问照旧显示**；其余（思考 / 工具调用 / 工具结果 / **报错** / 打断 / 系统消息）**一律折**（2026-10-12 起报错也折，整块含报错就画红；普通过程串是**折叠灰** `+CHAT-FOLD-INK+`，2026-10-15 从 CLIM 的 `+GRAY+` 加深成自定的 0.50）；**助手两次写话之间的过程内容并成一个折叠块**（`CHAT-TRANSCRIPT-ITEMS` 切项：相邻的要折项并成一项 —— 助手正文把串截断；`CHAT-PROCESS-GROUP-SUMMARY` 报总账「已完成 / 已思考 · N 次工具调用 · N 条消息 · N 个 subagent」，只报非零的计数，状态词照 dsh web 的 turn-process 标题（2026-10-17 加））；**一条过程行照 dsh web 的工具行画**：一行是「[图标] 标题 · 一句总结」——行首图标 2026-10-17 起是照 dsh web 那套 SVG **画**的 16×16 线稿（方框边长取正文字号 26，见 `code/gui/clim-esa/chat-icons.lisp`：放大镜/子午线地球/文档框/方框 `>_`/铅笔/井号/清单/问号/四角星/原子），不再用单个字符顶替，且方框在**整行高**里居中（2026-10-19；之前按基线算，图标偏上 5~10 像素）（那句总结＝正文**第一句**，`CHAT-SUMMARY-PREVIEW`；**显示多长由面板宽度按像素定** —— 本机预览不按字数截断，用户 2026-10-16 要的，见 §8 2026-10-16；模型那侧另有 system prompt 要求**第一句先给总结**，见 §8 2026-10-15），展开的串里每条前面也画「[图标] 标题」（`CHAT-MESSAGE-DISPLAY-CATEGORY` / `-TITLE`：搜索 / 读取 / 终端 / 编辑 / 代码 / 认不出的圆点，标题按工具名给 Bash / 读取 / 编辑……）；**整串展开后里面每条各是一个自己的折叠行**（行级 DisclosureRow，2026-10-13 起：点总账那行翻整串、点某条成员只翻那一条，命中取最里层）；**回合跑着时本回合的过程行一概不折、收尾那一下才并成最终那一条**（2026-10-15 起照 DSH 默认：可折要求回合已收尾；**更早那些回合照旧并串** —— 跑着时把整段历史都拆成单项会让一次重画从 0.3 秒涨到 2 秒以上，见 §8 2026-10-15「回车之后卡顿」；模型正在生成的思考另有固定一行的实时框，见下一行）；**折叠行与助手正文（中间叙述 / 正式回答）之间、以及你发的那条之前空一行**（2026-10-16 起：折叠行彼此之间那道缝来自折叠行自己的上边距，而折叠行下面紧接正文时没有缝；同日又要「我输入的内容前面也要空一行」，见 §8 2026-10-16；**2026-10-17 起回合收尾那段（正式回答 / 出错 / 打断说明）前面也一律空一行** —— 上一项是中间叙述时同样空，见 §8 2026-10-17）；规则在 `EIKONAL.CHAT`（`code/chat/fold.lisp`），状态与点击在 `code/gui/clim-esa/chat.lisp` | `dev/audits/check-chat-fold.lisp`（62/62）、`dev/audits/check-chat-reasoning.lisp`（23/23）、`dev/repl/probe-chat-panel.lisp`（offscreen **140/140**；状态线跟对话区那 1 像素重叠随上下留白一起消失，见 §8 2026-10-17）、`dev/audits/check-chat-icons.lisp`（8/8，十档逐档离屏渲染点阵 + 鲸鱼 60 帧有墨/在动/静止帧与静态 SVG 重合）、`dev/repl/probe-chat-icons.lisp`（面板上的图标样张，留 PPM 给人看）；见 §8 2026-10-12（正式回答之间全折）、2026-10-13（中间叙述不折）、2026-10-13（过程行按 web 的图标＋标题）、2026-10-13（过程行的行级展开）、2026-10-15（折叠策略与图标照 DSH 默认）、2026-10-15（折叠行显示正文第一句、右边留白）与 2026-10-15（回车之后卡顿） |
| 思考实时一行滚动（流式） | ✅ 模型**正在生成**的思考由 dsh 的 `agent/assistant-stream` 分片折进会话的实时槽，面板画一行「⚛ 思考（实时） · 最新那一行」：**不画框、只占一行**（2026-10-16 去掉边框、标题与内容并成一行，见 §8 2026-10-16；2026-10-13 起内容只留最新那一行，原来固定 6 行看尾部、中间还试过整段铺开，都作废），槽变了只局部重画那一条记录（那口钟 0.25 秒看一次），**不整段重放**；那一步一落盘就清空、换成正式那条「思考」消息（跑着时它折成自己那一行，收尾后才并进过程总账） | `dev/audits/check-chat-live-reasoning.lisp`（13/13）、`dev/repl/probe-live-reasoning.lisp`（16/16，真窗口）；见 §8 2026-10-12 与 2026-10-13（实时框收成一行）、2026-10-16（不画框） |
| 请求级失败的说明（`turn/end` 为 `:error`） | ✅ 收尾说明里带上 dsh 记的**出错代码与消息**（`EMPTY_RESPONSE` / `TRANSPORT` / `RATE_LIMIT` / `CONTEXT_WINDOW_EXCEEDED` …），不再只剩「（收尾原因：error）」；「收尾了但没有正文」与「整回合没有任何产出」两条兜底都带；退化收尾（`EMPTY_RESPONSE`）由 dsh 自动重试，面板最后拿到的是正式回答 | `dev/audits/check-chat-empty-reply.lisp`（33/33）；见 §8 2026-10-13（`:error` 收尾带出错代码） |
| 助手回答的富文本（本机 Markdown） | ✅ 模型回答里的常见 Markdown 在**本机**解析成块与行内 run，按富文本画（加粗／斜体／代码／删除线／链接、标题、列表、引用、分隔线、围栏代码；**围栏代码块 2026-10-17 起画成一整张浅灰卡片**：0.92 的 banner + 语言标签 + 小一档的代码字；**表格**认成 `:TABLE` 块后画成表头加粗、竖线 `│`、表头横线、表头 0.95 浅灰底、圆角 8 的 0.78 灰外框、单元格左右各 8 像素内边距的对齐表，单元格里的行内 run（粗体 / 行内代码 / 链接）也保留（2026-10-17）；**列表 / 引用的长条目有悬挂缩进**，引用整块左边是一条连续竖线，见 §8 2026-10-17「列表/引用悬挂缩进」）；**标题（大字）走粗体黑体**（`:HEI` 族 → 系统里的 Noto Sans CJK SC **Bold**，正文不受影响），字体的粗来自真正的 Bold 字重，不再叠画合成；**字号按 dsh web 的比例 H1…H6 = 39/35/33/26/26/26，Markdown 里没写空行时上下各补一档空行**（2026-10-17）（见 §8 2026-10-13「字体层加 FreeType：标题用上真粗体」；再早的「标题再加重」已作废）；**不请云端模型转**，只对助手的正常回答这么做 | `dev/audits/check-chat-markdown.lisp`（27/27）、`dev/audits/check-chat-heading-font.lisp`（21/21）、`dev/repl/probe-heading-bold.lisp`（5/5，真窗口）；见 §8 2026-10-10（本机 Markdown 渲染）与 §8 2026-10-13（字体层加 FreeType） |
| 正文字体（中英文同一套） | ✅ 正文（编辑器、聊天、迷你缓冲）的 `:FIX` 映射到系统里的 **`Noto Sans Mono CJK SC`**（黑体，思源黑体同款设计）：拉丁**半宽**、汉字全宽（34 号下 17 / 34），等宽网格不破；`:ROMAN` / `:BOLD` 都指到它（Regular / Bold，`.ttc` 脸 7）。Noto 是 CFF 的 `.ttc`、zpb-ttf 打不开，走字体层的 FreeType 表（`*FREETYPE-FAMILIES/FACES*`）；它没有的图标字符（⚛ ⌕ ❯ ✎ ✦）与 emoji 由一条新的**「FreeType 主字体缺字 → zpb-ttf 退回」**交给 DejaVu Sans Mono 画。**斜体仍是 DejaVu Oblique**（Noto CJK 没有斜体那张脸），其中的汉字照旧由 FreeType 逐字退回（Noto Sans CJK SC Regular，脸 2）补。助手回答的标题另走 `:HEI`（同一份的 Bold），不受影响。**要重启 eikonal 才生效** | `dev/audits/check-body-font.lisp`（30/30）、`dev/audits/check-chat-heading-font.lisp`（21/21）；见 §8 2026-10-16（中文字体改成 Noto，英文字体一起换） |
| 每条消息自己的耗时 | ⚠ 后端仍把每条自己的耗时算好记在消息上（工具从调用到结果、思考那一步的生成时间；见 `dev/audits/check-chat-harness.lisp`），但**折叠行不再画**它（2026-10-15 起照 DSH 默认：单行没有耗时，用时在回合那一级的状态行） | `dev/audits/check-chat-fold.lisp`、`dev/audits/check-chat-store.lisp`、`dev/audits/check-chat-harness.lisp`；见 §8 2026-10-10（每条消息自己的耗时）与 §8 2026-10-15（照 DSH 默认去掉单行耗时） |
| C-c C-c 打断回合 | ✅ 正在跑的回合可以按 `C-c C-c`（命令 `com-chat-interrupt`，M-x 里叫 "Interrupt the running turn"）请求打断：后端接 `CHAT-BACKEND-INTERRUPT`，dsh 落到 `AGENT-CANCEL (:kind :user)`；跑着时底下那行状态写「打断中……」，收尾落一条 `:interrupt` 说明「这一回合被打断了。」；空闲时不打扰后端，下一个回合开始清掉记号 | `dev/audits/check-chat-interrupt.lisp`（18/18）、`dev/audits/check-chat-harness.lisp`（43/43）、`dev/repl/probe-chat-panel.lisp`（138/138）；见 §8 2026-10-10（C-c C-c 打断） |
| 聊天面板（界面） | ✅ **开窗默认只显示聊天面板**（整幅窗口就是对话与输入框；顶部那条浏览器式标签栏已去掉，缓冲区名只在底部那条 mode line 上。**注意**：菜单栏其实还留着 —— `(:menu-bar ...)` 删了但 CLIM 默认 T，见 §8 2026-10-09），`C-x e` 把右侧编辑区开出来/收回去 —— 收着时字直接进输入框，开着时面板回到窗口左侧、与文本编辑并排（Trae solo 的构型），不开新窗口；面板永远显示**当前缓冲区**的那条会话（切缓冲区即换），`C-M-O` 打开目录/文件；面板下头是**输入框** —— 一块真文本窗格加自己的缓冲区（`chat-input-mode` 给出命令表），点它就直接写、光标/退格/移动/多行走编辑器现成那套命令，回车发出、`Escape` 交回编辑器；随回合带给模型的正文只有**当前页面**那一块（输入框自己不算页面），且只在它跟盘上那份不一样时（没落盘、或改了没保存）；回合在**别的线程**上跑，等回答时编辑器不冻；模型的思考过程与**很长的消息**画成**略缩框**（**只有正式回答整段铺开，两个回答之间的东西并成一个折叠框**，口径与「图标 + 标题」看上面「正式回答整段、之间全折」那一行；点框展开、再点收回，**一串展开后里面每条也能单独点开**，`C-x t` 全部展开/收起；框里含报错就画红；**单条出错行前面一个红点 + 红字「处理失败：」**（2026-10-17，照 dsh web 的 turnErrorRow / message.turnProcess.failed）；**打断说明的标签写「已停止：」**（照 dsh 的 message.stopped））；**折叠行与助手正文（中间叙述 / 正式回答）之间、你发的那条之前、以及回合收尾那段之前空一行**（用户 2026-10-16 两次、2026-10-17 又一次要的，见 §8 2026-10-16 与 §8 2026-10-17）；**显示区域（对话区）离面板四边都留一档：左 16、右 16（另加一档墨余量）、上下也各 16**（左右是用户 2026-10-16 要的；上下 2026-10-17 照 dsh web 滚动区补的，见 §8 2026-10-17，走窗格的 `TEXT-MARGINS`：左 **16**、右 **16 + 8**、上 **16**、下 **16**；右边那 8 是 `+CHAT-TRANSCRIPT-RIGHT-INK-SLACK+` —— CLIM 逐输出记录换行时一行里多段 run（行内代码/链接）的墨会探出页区右沿约 8 像素，加在右边把它吃掉，**可见的右边界仍与左边一样是 16**；当日先定 16、因为 16 时汉字的墨会探出字距顶到右沿而加到 32，随后用户要「离左右两边边界的空白宽度减半」又改回 16，再后来「正式回答撞右边」才发现真正的原因是多段 run 的换行外溢，见 §8 2026-10-16 两条）；**助手写的正文（正式回答与中间叙述）都不带「dsh：」前缀**，直接铺正文（用户 2026-10-15 要的，见 §8 2026-10-15「助手写的正文都不带 dsh：前缀」）；**你自己发的那条靠右画、发送时间只写 `HH:MM` 跟在正文下面**（不写「你」，用户 2026-10-16 要的）、**正文字重与别的消息一样（不是粗体**，用户 2026-10-16 要的「字体不用黑体」）、**整块填一层淡蓝底色、不画边框**（用户 2026-10-16 先要「我输入的内容用浅蓝色框住」，2026-10-18 又明确「只要填充不要边框」；填充色 0.93/0.96/1.00，圆角 20（2026-10-17 照 dsh web 的 `--dsw-radius-xl:20px` 从 16 改）、左右各留 14（同日从 12 改）、最大宽度 82%（同日从 85% 改）；**填充是一条自己的顶层输出记录**，画在正文之前，这样滚动/重放后还能画回来 —— 原来直接画在镜像上的那几像素不进输出历史、一滚就没，是 2026-10-16「没有蓝色框」的根因，见 §8 2026-10-16）；**输出框（对话区）最下面一行**是状态（跑着是「深度求索中，用时 N 秒」+ 左边一只**逐帧在游**的蓝色鲸鱼图标（照 dsh web 的 28×28 / 60 帧 APNG 抽成 24 点折线，20 fps、3 秒一轮，2026-10-20；与字之间留 10 像素，整块（鲸鱼+字）对齐到对话区正文的左沿 16 像素（同日用户连着要「稍微右移一点」「鲸鱼尾巴也要一起右移」「多移动一点」）；数据在 `chat-whale-frames.lisp`）；**跑完照 dsh 统计显示 `N步 · 速度 tok/s · 总 token · 缓存命中N% · 上下文% · 结束 HH:MM`**（2026-10-18；**字号按当下的页区宽度挑**：面板铺满整幅时 22pt（正文 26 的 12/14，照 dsh web 的统计行；2026-10-19 用户报 16pt 太小），编辑区开着、面板 560 时退到 16/14（见 `CHAT-STATUS-STATS-STYLE`）；有统计时不显示发送箭头，避免折行；上下文的分子取最后一次请求的 prompt 侧 token、封顶 100%，2026-10-19；窗口取**整个会话**最后一条 `request/context`，不是只在本回合里找，2026-10-19）；**还没有回合数据时显示灰色操作提示「Enter 发送 · C-c C-c 打断」**，提示末尾有一个蓝色 `↑` 发送按钮（点它执行和回车同一个 COM-CHAT-SEND，2026-10-17）；**输入框空着时有一行灰色占位提示「发消息…」**（2026-10-17，见 §8）；**输入框外面包了一张圆角 16 卡片：左右 16 / 24（右边多 8 是正文页区的墨余量，卡片竖边与正文页区对齐）、上下 8 像素留白 + 1 像素 0.76 灰边（直边是 composer 留白环上的两个填充圆角矩形，四角另按设备像素用中点圆弧补画、并输入窗格重绘收尾再补一遍：四边与四角都整整一像素、0.76 灰，打字/发送/滚动都不消失；矩形从 composer 自己的留白算，上沿外扩 2 像素让开反白光标块，布局落定后再排一次重绘；2026-10-19）+ 底部三道 0.90/0.92/0.94 阴影线；状态行与输入框之间那条 2 像素灰线已去掉（2026-10-18）；卡片总高 126，输入区 108（`*CHAT-INPUT-HEIGHT*` 含卡片那 18 像素，否则 vrack 会裁掉卡片底边）**（2026-10-17，照 dsh web 的 composer，见 §8）；**滚动归属**是在底部跟底、翻上去守住位置，状态行右端另有 `↓` 回到底部（2026-10-17，见 §8） | `dev/repl/probe-chat-panel.lisp`（138/138，合成按键；去掉分隔线后删了 3 条分隔线断言）+ `dev/repl/probe-panel-look.lisp`（11/11，上下留白、第一项/蓝框不裁、空输入框占位提示、输入卡片留白/边框）+ `dev/repl/probe-input-border.lisp`（56/56（0.625 / 1.0 两种缩放），空着 / 有字 / 发出后 / 再打字 / C-x e 窄面板 / 收尾，四条边各恰好一条、四个圆角都有实灰）+ `dev/repl/probe-chat-scroll.lisp`（12/12，滚动归属：翻上去守住、在底部跟底、提交后恢复跟随、状态行 `↓` 回到底部）+ `dev/repl/probe-chat-whale.lisp`（9/9，离屏：记录每拍重挂 / 墨真的变 / 无残影 / 位置不漂 / 字还在 / 收尾清掉）；见 §8 2026-10-08 之十三、§8 2026-10-09（长消息略缩 + 落盘上限）与 §8 2026-10-17（对话区上下也留一档、滚动归属） |
| harness 后端（同进程） | ✅ 加载 `eikonal.chat.harness` 后，聊天由隔壁的 `eikonal.harness` 回答：一个工作目录一棵树、一次对话一个 agent、一回合的记录翻成聊天消息；回合 API 走 `eikonal.harness.boot.turn`，按 `:standard`／`:minimal` 装树；模型侧用脚本化 adapter 顶替 | `dev/audits/check-chat-harness.lisp`（43/43，2026-10-20）；见 §8 |
| 常驻 REPL 调试通道 | ✅ 从 `dev/repl/` 起停、收发正常（`(+ 1 2)` → `3`） | `dev/repl/` |

> 表中审计数字是各自最后一次实测值；2026-10-20 复跑 `check-chat-harness` 为 **43/43**。行内
> 「见 §8 2026-…」指向的逐条记录已压缩进 §8 的里程碑，细节在 git 历史里。

### 2.1 2026-10-20 设计审查修复

**聊天记录 buffer 化（2026-10-20 实装）**：`C-c C-v` 在旧消息面板与只读的
`CHAT-TRANSCRIPT-BUFFER-PANE` 之间切换；**2026-10-21 起开窗默认显示缓冲区窗格**，旧面板是回退。新窗格用独立的
`*chat-transcript-pane*` 缓冲区，只画最后一页（滚轮、`C-c C-u/n/e` 翻页），不走 eikonal
view 的整段测量。**2026-10-21 补完交互**：新窗格按 `CHAT-TRANSCRIPT-BUFFER-VIEW` 画折叠后
的纯文本，带自己的光标、选区和折叠 —— 方向键逐行/逐字、`C-SPC` 放锚点（再按取消）、
`Shift+方向键` 或鼠标拖动拉选区、`C-c C-w` 复制、`C-x h` 全选、`Tab` 翻摘要、`Escape`
先取消选区再交回输入框；普通左键落光标，`Shift+左键` 仍走 presentation describe。
方向键的性能也收口了：视图按会话指纹缓存、光标快路径只画两个字符格，并用
`COMMAND-INHIBITS-FRAME-REDISPLAY-P` 避免每个方向键再整帧 redisplay 一遍
（离屏 3000 条消息实测约 15–20ms/步，翻页约 60ms）；光标方块宽按实际排版步进算，
不再用会把拉丁字报成 em 宽的 `STREAM-CHARACTER-WIDTH`（否则左移时会擦到邻字）。
`C-c C-t` 把快照导出到普通缓冲区 `*chat-transcript*`（可搜索/复制/另存），`C-c C-f`
跟随它；`C-c C-b` 是旧面板里的纯文本原型。`*chat-transcript-pane*` 不再混进 `C-x b` /
标签表/模型缓冲区表。

这一轮先修掉了真实窗口里切过去会卡死/空白的根因：整段 `replace-buffer-text` 逐字删除、
eikonal view 为 2 万行做全量 `update-view`（16 秒）、以及新窗格从不更新分析器。现在：
`replace-buffer-text` 用按行 bulk clear + 插入；`C-c C-t` / `C-c C-f` 的 snapshot 走
lazy 布局（只量可视行）；新窗格按页画，并接上滚轮/翻页与整行点击（按行区间命中，不依赖逐字 presentation 框）；
窗格不再包 scroller，页滚动不会改变 native transformation；高度固定 `*chat-scroll-height*`，
第一次切换后整帧再重画一次，点击行与看到的行一致。
离屏实测（740,935 字符 / 20,002 行）：`C-c C-t` 约 0.7 秒（此前约 20 秒），
`C-c C-v` 首次 0.8 秒、再切 0.3 秒，追加一条消息并刷新约 0.1 秒。

审计：`check-analyzer-lines` 7/7、`check-buffer-items`、`check-undo` 63/63、
`check-file-io` 44/44、`check-decoration-editing` 0 失败、`check-chat` 72/72、
`check-chat-store` 48/48、`check-chat-fold` 62/62、`check-chat-presentation` 4/4、
`check-keybindings`、`check-buffer-switch` 36/36、`check-chat-harness` 43/43、
`check-editor-tools` 19/19、`check-chat-stream` 14/14、`check-transcript-buffer` 12/12、
`check-chat-transcript-pane` 12/12、`probe-chat-transcript-pane` 30/30（真窗口命令循环/
键鼠/窄面板）；`probe-chat-panel` 140/140（真实鼠标/滚动/折叠）；cluffer test system T。
见 [`chat-transcript-buffer.md`](chat-transcript-buffer.md)。

**回归**：本轮之后又跑了一轮关键审计：`check-file-io` 41、`check-undo` 63、
`check-decoration-editing` 0 失败、`check-extensions` 50、`check-rich-text-objects` 29、
`check-math-objects` 61、`check-image-object` 12、`check-chat` 72、`check-chat-store` 48，
全部通过。dsh 侧同轮回归：cordis 435、tools 2088、scope 83、agent-loop 2432。


- **原子保存**：`write-buffer-to-path` 先写同目录临时文件、成功后 rename；编码失败只删
  临时文件，旧文件不再被 `:supersede` 截断。`before-save-hook` 在动文件之前跑。
- **富文本往返**：`document-of-buffer` 读 decorations 上的 `:presentation`，用当前字符
  重新合成 `rich-text`（`document-decoration-object`）；改属性会让 `buffer-modified-p`
  变脏。字符串里的换行由 `insert-characters` 拆行并移动装饰；跨行富文本每行一段装饰。
- **`.eik` 版本**：写 `;;; eikonal-version: 1`；读侧比对，比本程序新的版本直接报错，
  老文件/无头文件按 1 读。
- **文件格式注册表**：`*file-formats*` / `register-file-format` / `file-format-for-path`；
  缓冲区记 `buffer-file-format`。未知后缀仍是 `:text`。
- **外部改动**：读入也记 `file-write-time`；`buffer-external-change-p` 在保存前发现盘上
  更新，问 `yes` 才覆盖；`C-x C-r`（`com-revert-buffer`）重读磁盘版本。
- **扩展生命周期**：global minor 用 `*command-table-generation*` 让所有缓冲区重算有效
  命令表；`mode-leave-hook`；`before/after-read/save`、`buffer-closed`、`after-command`
  钩子；`define-mode` 热重载**就地** reinitialize 已登记对象；`unregister-mode`、
  `unregister-file-type`、`retire-extension` / `unload-extension` 真正摘注册。
- **dsh 装配**：minimal/standard 的 `boot-tree` 接受 `:extra-rows` / `:patches`；
  `run-turn` 的第二个返回值是最后一个 `turn/end` 的 reason。
- **dsh 回合边界**：新增 live `agent/turn-start` / `agent/turn-end` 事件（durable
  `session/event` 之外给插件一个轻量钩子）；`assemble-context-for` 带上
  `:turn` / `:step`，system-prompt section 可以按回合/步变化而不用反推会话日志。
- **dsh 每部署调参**：dispatch timeout 进了 agent-loop 配置与 settings
  （`:dispatch-timeout-seconds`，池里用 thunk 读，改设置不影响在飞的组）；工具重试预算进了
  tool-runtime 配置（`:max-tool-retry-attempts`），不再只靠全局 special。
- **agent scope 默认服务隔离**：`create-scope ... :auto-isolate t` 让该 scope 提供的
  服务拿到 scope-local isolate label（agent loop 已启用）；两个 agent 提供同名服务不再
  撞 duplicate-service，也不会互相看见。root scope 行为不变。
- **cordis 作用域诊断**：非根 scope 里 `CONTEXT-PROVIDE` 一个落到 root realm 的服务会
  logger-warn（「它对所有 scope 可见」）；preset mount 的 `leaked-services` 仍是硬拒绝，
  这条是给不走 preset 的插件的早期提示。
- **cordis root 终态**：`fiber-dispose` 根 fiber 现在是真正的 terminal 转换
  （`FIBER-DISPOSE-ROOT`：卸掉子 fiber/effect、uid 清空、state `:DISPOSED`），不再
  「restart 一下继续 active」；拆过的 ctx 再 `CONTEXT-EFFECT` 会报 inactive。编辑器反复
  装/拆树因此有了可验证的终点。cordis 测试加了一条 `DISPOSING-THE-ROOT-IS-TERMINAL`。
- **回合游标**：`turn-transcript` 支持 `:since-seq`，eikonal 适配层改用事件序号；
  `session-derive-message-entries` 把消息与 seq 一起缓存，compaction 不再撕裂面板。
- **聊天并发**：`chat-append` / `chat-session-messages` 用会话写锁；问人改成队列
  （一次显示一问）；看门狗带回合代际，旧看门狗不再往新回合写；起线程失败用
  `chat-abort-turn` 复位；退出先 interrupt、有限等待再拆树。
- **渲染扩展点**：`register-chat-tool-presentation` 让 dsh 插件登记工具图标/标题，默认表
  仍兜底。
- **AI 编辑器桥**：窗口启动时填 `chat:*editor-bridge*` 与按 frame 的
  `*editor-bridges*`；dsh 树按会话选择器（`*editor-bridge-selector*`）找到回合所在的
  窗口，多 frame 时工具不会误用最后那个窗口。树把它注册成
  `editor_buffers` / `editor_read` / `editor_write` 三个工具，模型因此看得到、也改得了
  **没落盘**的纯文本缓冲区。带对象的缓冲区以 `DOCUMENT-FORM` 交给模型（不再是
  `#<FORMULA …>`）；`editor_write` 拒绝对象缓冲区，写走 frame 线程的命令与 undo group。
  审计 `check-editor-tools.lisp` 验证注册、读取、替换与对象拒绝。
- **对话文本可倒进普通缓冲区**：`C-c C-t`（`com-chat-transcript-buffer`）把当前会话
  按「【你】/【助手】/【工具 name】」写成纯文本，放进 `*chat-transcript*` 缓冲区，可搜索、
  复制、另存。再按一次**原地刷新**同一个 `*chat-transcript*`（不攒 `<2>`/`<3>`）。
  面板仍是渲染层；这是把对话 buffer 化的第一层，不假装已经替换面板。`C-c C-f`
  （`com-chat-transcript-follow`）开「跟随」：每次面板整段重放也刷新这个纯文本镜像。
  每次跟随刷新后把光标移到镜像末尾（读者跟着最新一条）。
  跟随刷新按**消息级公共前缀**只重写变化的尾巴（`replace-buffer-tail`），追加消息只追加、
  流式改最后一条只替换那一段；不记 undo。
- **`CHAT-APPEND-MESSAGE` 补齐元数据**：现在接受并转发 `:duration` / `:tool-name` /
  `:timestamp`，工具行经这个入口追加时不再丢掉工具名、耗时与时间。
- **问人模态框可被回合放弃**：`PENDING-QUESTION` 加 `ABORTED-P`；选择框每 0.2 秒
  `READ-GESTURE :TIMEOUT` 看一次，回合超时/被打断/窗口关掉就自动收起，不再留在前台吃键。
- **`EDITOR_WRITE` 多行局部替换**：多行 `old` 走原位删除/插入（行尾删除会 join 下一行，
  正是换行的消费方式）。带装饰时先捕获旧的 decoration 列表，编辑完再按 old→new 坐标
  重映射：完全在前/在后的 span 保留，碰边界的裁掉，跨整个区域的拆成前后两段，完全在
  区域内的丢弃（NEW 是纯文本）。不再整块重写把格式悄悄清掉。
- **`EDITOR_WRITE` 也能改对象缓冲区里的纯字符段**：按行建立「文本列 → item」映射，
  只删/插目标字符段；对象（图片/公式）本身和它的打印形式都不动。跨行或落在对象打印
  形式里的目标会被拒绝。图片审计用真实 `image-object` 验证替换后对象仍在。
- **会话落盘分文件**：状态目录下 `chats/<id>.lisp`（版本 2，一条会话一个文件），日常只写
  **脏会话**；`chats.lisp` 版本 1 仍可读，旧文件加载后标脏、下次保存迁移；退出时再把整份
  镜像回 `chats.lisp` 一次，供降级/导出。会话 id 是零填充的创建时间，文件名顺序即创建
  顺序，重启后同一锚点的「当前会话」仍然正确。
- **运行期权限同步**：`refresh-buffer-read-only` 重新查 `file-writable-p`，只加只读、不清
  `.eik` 头标志；`com-refresh-read-only`（`M-x`）手动触发。审计 `check-file-io` 44/44。
- **文件系统只读**：打开文件时用 `SB-POSIX:ACCESS` 查写权限，`chmod -w` 的文件直接进入只读缓冲区（`.eik` 头标志仍优先）。`C-x C-q` 可解除；保存到只读文件仍会按原保存路径报错/提示。审计
  `check-file-io` 43/43。
- **只读状态写进 `.eik`**：`write-document-to-stream` 在缓冲区只读时多写一行
  `;;; eikonal-read-only: t`；`check-document-version` 扫描开头注释并返回标志，
  `load-document-from-stream` 写进 `DOCUMENT-READ-ONLY-P`，打开路径时据此设置缓冲区只读。
  审计 `check-file-io` 42/42。
- **只读缓冲区**：`BUFFER-READ-ONLY-P` + `*ALLOW-READ-ONLY-EDIT*`；打字/删除/`EDIT:PERFORM`
  在只读缓冲区上报错，受控写入（对话镜像）用动态 override。`*chat-transcript*` 被设成
  只读，跟随刷新自己绕过；用户不能再手改镜像。模式级入口是 `read-only-mode`
  （`enable-minor-mode` / `disable-minor-mode` 接线 `BUFFER-READ-ONLY-P`）。
- **图片对象**：新增 `eikonal.image` 扩展，`image-object` 是一个缓冲区 item；位图延迟到
  度量/绘制才解码，缺 reader/缺图时画占位框（160×100）。`.eik` 写
  `(make-image "relative.png")`，相对路径按文档目录解析；删掉图片文件也不丢文档。
  `make-image-from-bytes` 可把 octet 向量嵌进 `.eik`（写成 `#(...)`，带 `:format`），
  解码时临时落一个文件交给 CLIM reader，随后删掉；路径与字节两种来源都 round-trip。
  审计 `check-image-object.lisp` 9/9。
- **候选路径跨对象共享**：`*IMAGE-CANDIDATE-CACHE*` 以候选 namestring 列表为 key，
  同一列表的多个图片对象共享解析结果；`refresh-image-object` 会 `remhash`。审计
  `check-image-object` 15/15。
- **候选路径 stat 缓存**：`IMAGE-OBJECT-CANDIDATE-PATH` 缓存第一个存在的候选，
  `REFRESH-IMAGE-OBJECT` 清掉缓存；避免每次解码都逐个 `probe-file`。审计
  `check-image-object` 14/14。
- **图片来源候选列表**：`MAKE-IMAGE` 的 SOURCE 可以是字符串/路径名，也可以是一组候选
  路径（按顺序找第一个存在的）；`.eik` 写成列表，round-trip 保留。审计
  `check-image-object` 13/13。
- **图片重新解码**：`REFRESH-IMAGE-OBJECT` 清掉 pattern/失败缓存，下一次度量/绘制重试；
  `com-reload-image`（presentation 参数）供图片文件后来出现或 reader 后来加载时用。
  审计 `check-image-object` 10/10。
- **多行富文本中间行末尾**：`RICH-TEXT-AT-POINT` 的 end-column 分支对每一段的
  `end-line` 都生效，所以中间行末尾也能找回同一个 run；审计覆盖。
- **富文本末尾也能找到**：`RICH-TEXT-AT-POINT` 在 decoration 半开区间之外，额外接受
  「同一行、列等于 end-column」的位置，光标停在 run 末尾也能编辑。
- **光标处对象判定**：`ITEM-AT-POINT` 先看光标下的非字符 item，再看光标前的非字符
  item，最后才是字符；光标在图片/公式前或后都能找到对象。
- **光标处对象编辑**：`ITEM-AT-POINT` 上移到 `eikonal.editor.base`；图片、公式都按 cluffer
  item 找，富文本按覆盖光标的 decoration 的 `:presentation` 找。`C-c C-i` / `C-c C-m` /
  `C-c C-r` 分别绑定 `com-edit-image-at-point` / `com-edit-formula-at-point` /
  `com-edit-rich-text-at-point`，不再强制 presentation 选择。
- **光标处图片编辑**：`IMAGE-OBJECT-AT-POINT` 取光标前/后的 cluffer item；`C-c C-i`
  现在绑定 `com-edit-image-at-point`（不需要 presentation 选择）。旧
  `com-edit-image-alt` 仍可用 `M-x`。
- **对象编辑命令按键**：`C-c C-i` 图片 alt、`C-c C-d` 重新解码图片、`C-c C-m` 公式源码、
  `C-c C-r` 富文本属性（都在扩展加载时注册；命令带 presentation 参数，按键会进入选择）。
- **对象编辑命令立即重绘**：`REFRESH-CURRENT-PANE` 取 `FRAME-CURRENT-PANES` 的第一个
  窗格强制重画；图片 alt、公式源码、富文本属性三个命令都调用它，不再等下一次无关重绘。
- **消息区间表用弱键**：`*CHAT-TRANSCRIPT-INTERVALS*` 以 buffer 对象为 key，改成
  `:weakness :key`，缓冲区关闭后表项不会把 buffer 留住。
- **对象内部编辑（富文本属性）**：`RICH-TEXT-ATTRIBUTES` 可写；改完后
  `REFRESH-RICH-TEXT-DECORATIONS` 按 `:presentation` 找回所有引用该 run 的 decoration，
  用新属性重建（`make-decoration` + `replace-decorations`），视图不会读到旧属性。
  `com-edit-rich-text-attributes` 读一个 plist。审计 `check-rich-text-objects` 27/27。
- **对象内部编辑（公式源码）**：`FORMULA-EXPRESSION` / `FORMULA-BOX` 可写；
  `RETYPESET-FORMULA` 重新跑数学排版并保留对象身份；`com-edit-formula-expression`
  （presentation 参数）读一个 Lisp 表达式。审计 `check-math-objects` 60/60。
- **对象内部编辑（图片 alt）**：`image-object-alt` 改为可写；新增
  `com-edit-image-alt`（presentation 参数，`M-x` 调用），改 alt 不动对象身份，
  `document-form` 随之变化。审计验证 before/after 文档形式不同且含新 alt。

## 3. 相对上游的本地改动（精简前的记录）

### 3.1 主体（eikonal）

构建与外观：

| 文件 | 改动 |
|---|---|
| `code/gui/clim-esa/base/text-pane.lisp` | 新增唯一字号开关 `*font-size*`（按设备像素；此显示器 ~175 DPI；取 26，对齐旁边那份 Emacs 的 JetBrains Mono——像素字号 26、字格 16×35） |
| `code/gui/clim-esa/gui.lisp` | 窗口 1600x1300；状态栏/迷你缓冲高度由字号推导；scratch buffer 改用 `fundamental-syntax:view`；scroller 给具体高度（SDL2 后端把 `+FILL+` 当 10^18 像素，`MAKE-IMAGE` 会拒） |
| `code/gui/clim-esa/view/fundamental/view.lisp` | 光标块用 ascent/descent；列→x 用实际绘制宽度；新增**行指纹增量重绘**（`replay-output-record` 只重画指纹变化的行） |
| `code/gui/clim-esa/view/fundamental/packages.lisp` | 导出 `display-lines`（CLIM 原生增量重绘路径，尚未接线，见 §5） |

输入与命令：

| 文件 | 改动 |
|---|---|
| `code/gui/clim-esa/base/motion-table.lisp` | `C-Space` 绑成 `(:space :control)`（带命令修饰键时 SDL2 不发 text input，事件只有键名 `:SPACE`）；两处 lambda list 默认值 `buffer` → `'buffer`；补左右方向键 `(:left)`/`(:right)` → `com-backward-item`/`com-forward-item`（见 §8 2026-10-08 之十一） |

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

### 3.2 CLIM（本地 fork：14 个提交 + 工作区 15 处改动）

> **2026-10-07 更新**：这个 fork 已移出本仓，成独立仓
> [physcrf/mcclim](https://github.com/physcrf/mcclim)（本地按 `local-projects/clim/`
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
| `Applications/Climacs/*`（10 个文件，删除） | 删掉 CLIM 自带的（第一代）Climacs 应用 | 与主体重名，容易混淆；它也不在本地的运行路径上 |
| `extensions/fonts/clim-native-ttf.lisp` | `make-glyph-pixarray` 里加**逐字符字体回退**：主字体没有这个码位就问第二个字体（默认 AR PL SungtiL GB，纯 .ttf，西文与汉字都有），两边各按自己的 units/em 换算缩放 | DejaVu 一个汉字都没有，而 `zpb-ttf:find-glyph` 对没有的码位一律回字形 0，也就是 .notdef 空框；于是界面上每个汉字都是方框（见 §8 2026-09-29） |
| `extensions/fonts/clim-native-ttf.lisp` | 老退回旁边新增 `*freetype-fallback-font-source*`（`(路径 . 脸序号)`）：zpb-ttf 打不开的字体（Noto CJK 那类 CFF `.ttc`）也能当逐字退回 | 把正文的汉字从宋体换成 Noto Sans CJK 黑体，而它是 `.ttc`/CFF、zpb-ttf 打不开（见 §8 2026-10-16） |
| `extensions/fonts/freetype-font.lisp` | 新增 `freetype-font-has-char-p` 与 `font-generate-glyph` 的 `:around` 方法（`cached-truetype-font`）：主字体没有的字形，若 `*freetype-fallback-font-source*` 指到的 FreeType 脸有，就用它在该字号画；两边都没有才退回老路 | 同上一行：正文缺字改由 Noto Sans CJK SC 画（见 §8 2026-10-16） |
| `extensions/fonts/freetype-font.lisp` | **反向**那条：新增 `*truetype-fallback-font-pathname*`（一个 zpb-ttf 的 `.ttf`）与 `font-generate-glyph` 的 `:around` 方法（`freetype-font`）：当**主字体本身**是 FreeType 脸、又没有这个字形时，用该文件在该字号画 | 正文换成 Noto Sans Mono CJK 后，它没有面板那几个图标字符（⚛ ⌕ ❯ ✎ ✦）与 emoji，退回 DejaVu Sans Mono（见 §8 2026-10-16「英文字体一起换」） |
| `extensions/fonts/truetype-package.lisp` | 导出 `*freetype-fallback-font-source*`、`*truetype-fallback-font-pathname*`、`freetype-font-has-char-p` | eikonal 侧要设置这两个开关（见 §8 2026-10-16） |

### 3.3 esclados（工作区 4 个文件）

| 文件 | 改动 |
|---|---|
| `command-table-manipulation/command-table-manipulation.lisp` | `:escape` → `#\escape`（CLIM 只接受字符，关键字会被 `ADD-KEYSTROKE-TO-COMMAND-TABLE` 拒） |
| `event-handling/event-handling.lisp` | `convert-to-gesture` 增加键名→字符回退（`*key-name->character*` 的第二份，供 esclados 自己的输入层用）；`:space` 故意不在表里 |
| `minibuffer/minibuffer-pane.lisp` | `compose-space` 不再硬编码 100px，改为尊重 pane 的 `:height`（否则迷你缓冲下方永远空一条） |
| `command-processing/packages.lisp` | 导出 `command-for-unbound-gestures`（2026-09-29 加）。它的文档字符串早就写着「子类该实现它」，上游只是忘了导出；不导出就得用 `::` 去实现那个方法 |

### 3.4 提交与改动快照

三个仓库的这组改动都已在**本地提交**（没有 push，远端未变）：

| 仓库 | 提交 | 主题 |
|---|---|---|
| Second-Climacs | `cf29b91` | GUI: make typing, the cursor and redraw correct at a usable font size |
| Second-Climacs | `141b326` | Make the core language-neutral and let Common Lisp enter as an extension |
| CLIM | `94f1cd1` | Remove the bundled Eikonal application |
| CLIM | `38a4d2b` | Fix typing, input gestures and software rendering for the SDL2 port |
| esclados | `d944e88` | Adapt to the SDL2 input layer and let the minibuffer honour :HEIGHT |

> **2026-10-07 更新**：CLIM 那一份已移出为独立仓并推送（见 §8），本表记的是当时
> 并入在本仓里的状态；esclados 仍在 `esclados/` 随本仓走。

之后本仓库还有几个本地提交（同样没有 push）：`09c6e32` 只留富文本框架、`684db62`
把数学例子移出默认扩展集、`fde6838` 修框架审计的断言数、`d917ecb` repaint 之后重画、
`cf671bc` 记录关不掉的窗口的根因。

`documentation/local-changes/` 下保留了从基线版本出发的 diff 快照，便于在别的
checkout 上 `git apply` 复现：

```
second-climacs.patch   629 行（13 个已跟踪文件）
clim.patch          2433 行（含删除 Applications/Climacs 的 2185 行）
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
   (eikonal.editor.fundamental-view:fundamental-table))` —— 继承 fundamental-table 是为了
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

命令的来源也进注册表：内部命令都走 `EIKONAL.EDITOR.BASE:DEFINE-COMMAND` 包装，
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
./eikonal-repl-up.sh
echo '(start-eikonal)' | ./repl-send.sh _eikonal-repl.fifo _eikonal-repl.out
./repl-eval.sh eikonal-tools.lisp        # 注入调试工具（先做括号配平检查）
echo '(sb-ext:exit)'   | ./repl-send.sh _eikonal-repl.fifo _eikonal-repl.out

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

现在有的（`view/fundamental/view.lisp` 的 layout engine + `base/eikonal.clim.view.lisp`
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
  （`base/eikonal.clim.view.lisp`，默认方法仍是网格）。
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

**CJK 已经不是方框（2026-09-29 修，见 §8）**：原来 CLIM 的字体族映射是硬编码的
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
- 行内对象协议在 `code/gui/clim-esa/base/inline-object.lisp`：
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
  得先把 CLIM/ESCLADOS 那一套修好。聊天输入框也不走它 —— 但它现在是一块普通缓冲区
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

命令 `com-switch-to-buffer-by-name`（`code/gui/clim-esa/buffers.lisp`），三条都是 Emacs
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


## 8. 变更记录（里程碑）

> 逐条记录已压缩为里程碑；每条的细节（现象、根因、改动文件、验证数字）在 git 历史里。
> 检索：`git log -p -- documentation/local-progress.md`，或 `git log -S "关键词"`。
> 2026-09-20～10-19 的约 200 条按日期归并如下。

| 日期 | 主题 |
|---|---|
| 2026-09-20 | 文本度量改成每行实测；富文本框架（decorations + 行内对象） |
| 2026-09-23 | 精简到四类对象；核心语言中立，语言支持删除 |
| 2026-09-24 | 模式层；窗口分区；标签栏；公式修复 |
| 2026-09-28 | 数学排版：括号、大运算符、根号等修正 |
| 2026-09-29 | 目录与文件是对象；聊天框接 harness；文件读写与 `.eik` |
| 2026-09-30 | 聊天输入框换成真文本窗格；面板挪左；正文留白与光标 |
| 2026-10-03 | 聊天接 standard 档；开窗只留聊天面板（`C-x e` 开关编辑区） |
| 2026-10-07 | clim/sdl2 移出为独立仓 |
| 2026-10-08 | 撤销/重做；`C-x b`；模型问人；实时思考；窗口位置；初始化文件 |
| 2026-10-09 | 标签栏去掉（改由 mode line）；折叠框；落盘与看门狗 |
| 2026-10-10～16 | Markdown/代码卡/表格；字体换 Noto + FreeType 回退；实时思考单行；输入框高度与边界；滚动归属 |
| 2026-10-17～18 | 统计行；代码卡复制按钮；用户消息淡蓝填充；图标线稿；折叠策略照 DSH |
| 2026-10-19 | 架构收口（会话追加 O(1)、事件驱动、装树原子化）；续聊/空闲回收/真拆 agent；光标与行内移动；线程 API 统一；dsh 改名 `eikonal.harness`；聊天对象的 REPL 视图与 presentation |
| 2026-10-20 | 结构精简：伞表生成、host 层拆出、`boot/turn` 抽取、钩子双代清理 |

### 最近保留的具体条目

- **聊天后端**：续聊（按 harness session id）、树按空闲回收、关会话真拆 agent、回答实时投影；
  回合在后台线程跑，0.3 秒轮询落盘行。
- **面板光标**：与输入框一致的实心方块，行内按字、跨项按行；移动只重画方块区（约 3ms/步）。
- **输入框**：高度固定（三行 + 8px），卡片竖边与正文页区对齐，四边/四角补实。
- **折叠**：回合跑着时不折、收尾并成一条；图标 16×16 线稿；`C-x t` 全部展开/收起。
- **缓冲区窗格**：`C-c C-v` 切换；独立只读缓冲区 `*chat-transcript-pane*`，按页画折叠后的
  纯文本，滚轮/`C-c C-u/n/e` 翻页；自绘光标/选区/折叠已完工（方向键、`C-SPC`、Shift+方向键、
  鼠标拖动、`C-c C-w`、`C-x h`、Tab、Escape），点击消息行落光标、Shift+左键 describe；
  `C-c C-t`/`C-c C-f` 的 snapshot 仍可搜索/另存。见 `chat-transcript-buffer.md`。
- **2026-10-20 结构精简**：`eikonal.harness` 拆成核心伞 + host 伞；`boot/turn` 抽为两档共用的
  回合 API；minimal 档的 profile 与进程宿主流分开；编辑器镜像不再含 socket/terminal。
  详见 [../../cl-deepseek-harness/log.md](../../cl-deepseek-harness/log.md) §零 与 [README](../README.md)。

## 9. 文件索引（合并为单仓后的位置）

```
eikonal/                                   编辑器本体（原 Second-Climacs；19 个子项目已并入）
├── run.sh / run.lisp                      构建入口（构建 + 加载校验，可开窗）
├── eikonal.extensions.asd                 扩展唯一入口（目前是空壳：语言支持已删）
├── code/                                  核心与扩展
│   ├── base/ syntax/fundamental/          语言中立的编辑器核心（含 object.lisp、undo.lisp）
│   ├── gui/clim-esa/                    GUI：窗口、标签栏、分区、视图、聊天面板（chat.lisp）、
│   │                                      C-x b 按名字切缓冲区（buffers.lisp）
│   ├── chat/ 聊天：会话模型与后端协议；harness 后端在 code/chat/harness/
│   │                                      （eikonal.chat.harness，可选系统）
│   └── extensions/math/ rich-text/        扩展：公式、富文本（显式加载，不在默认清单）
├── documentation/
│   ├── local-progress.md                  本文件（当前状态 §0–§7、里程碑 §8、文件索引 §9）
│   ├── rich-text.md                       富文本架构（decorations / segments / 行内对象 / 图片 / 公式）
│   └── local-changes/*.patch              改动快照
├── dev/                                   调试外围（见其 README.md）
│   ├── repl/                              常驻 REPL 通道与调试工具（check-live-*.lisp）
│   ├── audits/                            能力/按键/布局/富文本/撤销/切缓冲区审计脚本
│   ├── snapshots/                         真实窗口的截图（PPM 中间产物不入库）
│   ├── tools/                             符号表与字体度量生成、探针
│   ├── check-all.sh / check-structure.lisp  四仓结构门禁（伞表、焦点构建、host 拆层）
│   └── bootstrap.lisp                     各脚本共用的 ASDF 重定向前置
├── esclados/                              本地改动的 ESA 框架
├── cluffer/ text-editing/ stealth-mixin/  依赖项目
├── typesetting/                           排版库（公式扩展用）
├── utilities/print-items/                 工具库
├── papers/ TeXmacs/                       论文与只读的 TeXmacs 源码参考
└── tools/                                 check-style.py、inventory.py 等仓库工具

local-projects/                            （仓库之外）
├── clim/                                本地 SDL2 fork（独立仓 physcrf/mcclim，2026-10-07 移出）
├── sdl2/                                  SDL2 的 Lisp 绑定（独立仓 physcrf/sdl2，同批移出）
├── dsh/                                   harness（eikonal.harness.*；独立仓，2026-10-20 拆出 host 层）
├── system-index.txt                       外部工具自动生成的 ASDF 系统索引（勿手工维护）
└── _eikonal-fasl/                         编译缓存
```
