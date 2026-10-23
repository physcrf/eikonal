# eikonal

eikonal 是一个用 Common Lisp 写的、类 Emacs 的文本编辑器。它跑在本地维护的
CLIM fork 上，渲染后端是 SDL2。

它由 Second-Climacs 以及它所依赖的一批独立仓库收编而来，代码合并进同一个
仓库，系统名与包名统一加上 `eikonal.` 前缀。各部件从哪来、怎么改名见
[MIGRATION.md](MIGRATION.md)，代码与命名规范见 [STYLE.md](STYLE.md)。

编辑的目标收敛为四类对象，**文本、富文本、图片、公式**，它们都作为 Lisp 对象、
经 CLIM presentation 呈现。编辑能力只保留三样，打字与光标、命令与键绑定、
多窗口与分区与切缓冲区。语言支持不在核心里。

文件读写有两种外部表示，**由后缀分派**：纯文本（UTF-8）与 `.eik`（eikonal 文档）。
`.eik` **就是一个页面，写成一个可以直接运行的 Lisp 形式** —— 载入它就是跑它，跑完得到
一个页面对象：

```lisp
(eikonal.base:document
  "第一行"
  :line
  (eikonal.math:make-math-formula '(= x 1)))
```

元素只有三类：字符串（文本）、`:line`（换行）、对象。**对象写成它自己的构造函数名
（带包名）加参数**，这件事由 CL 标准的 `make-load-form` 给出：给公式、富文本各写一个
方法就够（颜色与文本样式 CLIM 自己就有）。所以 `(load "x.eik")` 能跑，
`eikonal.base:load-document` 跑完把那个页面交给你。`C-x C-f` 找文件、`C-x C-s` 保存、
`C-x C-w` 另存、`C-x b` 按名字切缓冲区（TAB 补全），`C-M-O` 打开一条路径 —— 目录开成只记路径的锚点标签页，文件把正文读进来
（打开一个 `.eik` 就是跑它，与打开一个 `.lisp` 一样，只该打开信得过的文件）。

**复制/粘贴走 Emacs 的 kill ring**：`C-w` 剪切、`M-w` 复制、`C-y` 粘贴、`M-y` 往回翻；
环是**整个编辑器一份**，在 A 缓冲区剪的正文能到 B 缓冲区粘。连续 `C-k` / `M-d` 接成环里
同一条，`C-d` / `Backspace` 这类普通删除不进环；`C-M-w`（Append Next Kill）因为那个手势
已经是关缓冲区，只留在 M-x 里。环顶同步到系统剪贴板，聊天窗格里 `C-c C-w` 复制的正文也进
同一个环。

在此之上有**对象**这个概念：目录与文件都是对象，每个对象可以展示为一个标签页，也都
接通一个 AI 聊天框。AI 管理的地方就是它被打开的地方，目录就在该目录上、文件就在它
所在的目录上（eikonal 不列目录，AI 要看哪份文件自己读）。**开窗默认只显示聊天面板**
（Trae solo 的构型：整幅窗口就是那条对话与下面的输入框），不开新窗口，永远显示**当前
标签页**的那条对话；`C-x e` 把右侧那块编辑区开出来 / 收回去，收着的时候字直接进输入框，
开着的时候面板回到窗口左侧、与文本编辑并排。
面板下头是**输入框**：点它就直接写（`C-M-R` 也行），它是一块真文本窗格，光标、退格、
移动、多行全走编辑器现成那套命令（那块光标是实心方块，比行高上下各收进一小档、填一档
淡一点的蓝），回车发出、`Escape` 开/收编辑区 —— 编辑区收着时这一下先把它打开并把字
交回编辑器；已经展开时这一下把它收起，聊天面板回到整幅（编辑区在右、聊天面板在左）；
不是另开一个迷你缓冲读一行。
**编辑区里 `Escape` 开/收聊天面板**：收起后编辑区铺满整幅，再按一次放回来；`M-↑` /
`M-←` 也会把聊天面板放回来并聚焦输入框。
**`M-方向键` 直接搬焦点**：编辑区里 `M-↑` / `M-←` 进聊天输入框，`M-↓` / `M-→` 回编辑区
（编辑区收着时提示 `C-x e`）；输入框里再按 `M-↑` 上到对话区，对话区 `M-↓` 下回输入框。
**编辑区展开时顶栏与底栏都收一收**：AI 状态栏只属于左侧聊天列（编辑区头顶没有这一条，
编辑区从窗口顶开始），并且只写 AI 身份（模式、子代理、后台那些收起来）；聊天面板与编辑区
之间有一条一直连到窗口上缘的竖分界线。底下 info 条也分成左右两段：左段属于聊天列
（编辑区收着时写目录 + 模型名，展开时只留模型名），右段属于编辑区，写**当前目录 ·
缓冲区名 (主模式)**（minor mode 跟在后面）；两段中间那条竖线继续到底。
**`C-s` / `C-r` 是字面量增量搜索**：输入框里有字时搜输入框本身；输入框空着（或焦点在
对话面板上）时搜对话历史，命中就把面板光标/页偏移挪过去。`回车` 接受，`C-g` / `Esc`
取消并回原位，`Backspace` 删查询末字符。
**输入框的高度固定**（三行正文 + 卡片上下各 8 像素留白）：窗口拉高 / 压矮时只有对话区跟着
变长变短，输入框与底下那行状态一个像素都不动。卡片的左右两条竖边与对话正文的**页区**对齐
（左 16、右 24 —— 右边多出的 8 像素是页区给多段 run 留的墨余量）。
**对话区是唯一的聊天窗格**（旧的消息面板已经删掉）：它把对话画成**带样式的富文本**，
正式回答铺开、过程收成「图标 + 标题 · 摘要」一行；Markdown 标题 / 加粗 / 行内代码 / 链接 /
列表 / 引用 / 代码卡 / 表格、用户淡蓝气泡与时间、报错红、折叠灰都照 dsh web 那套。
点对话区（或按 `C-c C-p`，输入框里也可以按 `Shift-Tab`）就把焦点交给它：`↑`/`↓` 逐行、
`←`/`→` 逐字，光标是压在字上的实心方块；`C-SPC` 放锚点（再按一次取消），
`Shift+方向键` 或鼠标拖动拉选区，`C-c C-w` 复制、`C-x h` 全选，`Tab` 翻光标下的折叠摘要，
滚轮或 `C-c C-u/n/e` 翻页；`Escape` 先取消选区，没有选区时才回输入框。普通左键只落光标，
`Shift+左键` 仍 describe 一条消息。模型正在生成的实时思考行、以及模型向人提问时的选择框
也画在这块窗格里。
`C-c C-t` / `C-c C-f` 照旧把纯文本快照导出到 `*chat-transcript*` 并跟随。
模型的思考过程（reasoning）与**很长的消息**在面板上都画成一个**略缩框**：默认只有一行
摘要 —— 思考是「思考：N 行 / M 字」，工具调用与工具结果一律折成一行（不看长短），别的
正文超过 2000 字符也折成一行（助手的正常回答照旧整段显示）；**报错不折**（`:error` 那类
以及「工具报错」整段显示，并用**红色**画，一眼看见）；**点那个框**展开成全文、再点一下
收回；`C-x t` 是「全部展开 / 全部收起」。回合跑着的时候按 `C-c C-c`（命令
`com-chat-interrupt`，M-x 里叫 "Interrupt the running turn"）可以**请求打断它**：后端取消这一
回合，面板留着已经产出的部分、再落一条「打断：这一回合被打断了。」，底下那行状态在收尾前
写着「打断中……」。
**输出框（上面那块对话区）的最下面一行**是状态：回合跑着的时候是「思考中…… 12.3 秒」
（每半秒走一格），回合结束时换成这一回合的 **token 用量与总时间**（`输入 … / 输出 … /
合计 …，用时 …`；后端没报用量就只写用时）。它紧贴对话区的下缘 —— 对话区那条多余的横向
滚动条关掉了，所以「对话 + 状态」是同一块；状态行下面再有一条**灰色细线**把输入框分开。
一条规则管住继承：**在一个目录打开 AI 之后，再打开它下面（或子目录下面）的文件，聊天框
继承最靠根那个已有会话的祖先目录；直接打开文件而没有祖先会话时，就挂在它自己的目录上。**
另有一条管住「传什么」：随回合带给模型的正文只有**当前页面**那一块，而且只在它跟盘上
那份**不一样**时才带（还没落盘的临时缓冲区，或者改了还没保存的文件 —— 那种时候 AI 按
盘上那份旧的回答就等于骗它）；别的标签页不传，存过之后也不再传。
聊天的回答方是一层后端协议，自带的假后端不发任何请求；接入隔壁的
[eikonal.harness（cl-deepseek-harness）](../cl-deepseek-harness) 是加载可选的 `eikonal.chat.harness`（同进程调
它的 `boot/turn` 跑回合，装哪棵树分 minimal / standard 两档，见「快速开始」）。

## 快速开始

前提条件

* 64 位 SBCL 与 Quicklisp
* 与本仓并列的 `clim/`、`sdl2/` 两份 checkout（各自是独立仓，见「目录与部件」）
* 系统里装有 SDL2 运行库（Debian 系 `sudo apt-get install libsdl2-dev`）

构建并校验，不开窗

```sh
./run.sh
```

开窗

```sh
EIKONAL_RUN=1 ./run.sh
```

加载扩展清单（清单本身不加载 math / rich-text；它们仍按需加载）

```sh
EIKONAL_EXTENSIONS=1 ./run.sh
```

也可以在 REPL 里直接来

```lisp
(ql:quickload "eikonal.editor")
(eikonal.extensions:load-extension "math")   ; 需要先 (asdf:load-system "eikonal.extensions")
(eikonal.editor.base:eikonal)
```

把聊天接到隔壁的 harness：**这三个参数就是 `run.sh` 里的默认值**，直接跑就是「开窗 + harness
标准档」（要拉进 harness 的一大批系统，所以不在默认构建里；真跑模型需要凭据，见下）：

```sh
./run.sh                          # 开窗 + harness 标准档（= EIKONAL_RUN=1 EIKONAL_CHAT=1
                                  #   EIKONAL_CHAT_PROFILE=standard）
EIKONAL_RUN=0 ./run.sh            # 只做构建与加载检查，不开窗
EIKONAL_CHAT=0 ./run.sh           # 完全不加载聊天后端
EIKONAL_CHAT_PROFILE=minimal ./run.sh
EIKONAL_DIRECTORY=/tmp ./run.sh   # 换默认目录（默认是本 checkout 的上一级）
```

**默认目录**就是进程当前目录：没有 filepath 的缓冲区（scratch 页、聊天输入框）的 AI 锚点、
`C-x C-f` 的相对路径都从它算。`run.sh` 开跑前会 `cd` 到本 checkout 的上一级 —— 本机也就是
工作区根 `~/.quicklisp/local-projects` —— 所以开箱看到的是**整片工作区**而不是 eikonal 自己；
要换用 `EIKONAL_DIRECTORY=/some/dir`。

`EIKONAL_RUN=0` 只加载后端时会把登记到的档打出来（`=== CHAT-BACKEND-LOADED: harness
(STANDARD) ===`），是「后端装没装起来」最快的检查。REPL 里则是显式加载：

```lisp
(asdf:load-system "eikonal.chat.harness")
```

凭据放 `~/.eikonal.d/config.lisp` —— 它是**编辑器的 Lisp 初始化文件**（像 `.emacs`），
开窗时由 `EIKONAL` 读进来跑，里面用 `(setf (uiop:getenv "DEEPSEEK_API_KEY") "…")` 把变量
设进进程环境。它在**仓库之外**，本机的实际文件放在 `~/Nutstore/.eikonal.d/`，整个目录软链
到 `~/.eikonal.d`（与 `~/.doom.d` 同一个做法，换机器靠同步）。读的时候 `*PACKAGE*` 绑在
`CL-USER`，所以可以写不带包名的 Lisp；文件自己的 `(in-package …)` 也照常生效。旧的
`~/.eikonalrc` 与 XDG 的 `~/.config/eikonal/init.lisp` 仍然兜底，只有新位置不在时才依次
读它们；文件里的错误只打到 stderr 后继续启动（和 Emacs 对 init file 一样，不把编辑器挡
在门外）。也可以按
harness 的约定直接导出成环境变量（它自己的顺序是「进程环境 > `~/.dsh/.credentials.json` >
`<cwd>/.env` > `~/.dsh/.env`」）。

后端装哪一档由 `EIKONAL_CHAT_PROFILE` 选（**在加载那个系统之前设**，所以是环境变量而不是
REPL 里的一句话，也不能写进 `~/.eikonal.d/config.lisp` —— 那个文件在系统加载之后才读）；
`run.sh` 里的默认值是 `standard`：

```sh
EIKONAL_CHAT_PROFILE=minimal ./run.sh    # 极简，只有一个持久 shell
./run.sh                                 # 标准档（默认）
```

或者在同一个进程里显式造一个（登记表按名字 `harness` 去重，它会顶掉加载时登记的那个默认后端）：

```lisp
(eikonal.chat:register-chat-backend
 (make-instance 'eikonal.chat.harness:harness.chat.backend :profile :standard))
```

本机上调试时还有一个环境变量会用到：`DSH_HOME`（默认 `~/.dsh`）是 harness 那棵树的家目录，
会话与存储都写在它下面。开发沙盒只允许写工作区，所以在**沙盒里**要把它指进去
（`DSH_HOME=…/local-projects/_dsh-home`），正常 shell 里不用管。

`standard` 档装的是 harness 标准模式的 host 面 + agent 面（文件编辑、shell、检索、skills、
计划、目标……），并额外挂了 subagent 一族（`subagent` / `subagent_fork` / `send_message` /
`interrupt_agent` / `list_agents`）。workflow 没有照搬 dsh 的 JS 脚本运行时（port 里没有那套
engine）；eikonal 补的是原生的顺序 `workflow` 工具：一串 step，每步起一个 fresh subagent，
前一步的文本默认交给下一步。`minimal` 档只有一个持久 shell。**回合那一套是同一个**（
`eikonal.harness.boot.turn` 的建 agent/跑回合/读记录），差别只在挂哪棵树 —— standard 树挂的
服务是 minimal 的超集，`create-agent` 只在 ctx 里取 `agent-loop` 服务。编辑器只依赖
`boot/turn` 与两棵树，**不依赖进程宿主**（`boot/minimal-driver` 的 TCP socket 与交互终端）：
构建编辑器不会把 socket 和 `sb-bsd-sockets` 编进来。

standard 档下模型可以**停下回合问人**（harness 的 `ask_user_question`）：问题以一条 `问题：`
消息画在对话面板上，选项接在它下面摆成一个**选择框**，框里第一行就是这一问的问题
（带它的 header）—— `↑` / `↓` 挪高亮、`回车` 交答案、`Esc` 取消这一问；可多选的那一问
`空格` 打勾 / 取消打勾，框里最后一行「自己写…」回车后回到迷你缓冲自由写一段（`1`、`1 3`
这种老写法也照收），用法提示只留在最下面的迷你缓冲那一行。没有窗口（比如只加载后端不开窗）
时这一问会被**立刻拒掉**，模型拿到一个工具错误自己接着走 —— 不会干等着把回合挂死。

`run.sh` 交给 `run.lisp` 与 `dev/bootstrap.lisp` 处理，编译产物被重定向到工作区内的
`_eikonal-fasl/`，不写 `~/.cache/common-lisp`。

模型看到的界面上下文是 `app:eikonal-surface` 这一段（不是 dsh web 的 `app:web-surface`）：
它说明当前在 Eikonal 编辑器里、当前缓冲区的名字/路径/有没有未保存改动、以及
`editor_buffers` / `editor_read` / `editor_write` 能看见盘上看不到的内容；**每一回合都**
还会说明 eikonal 正处在开发阶段（毛边、缺功能、回归都是预期内的，按开发中的工作看，不当成
成品的契约）。当前页面正文仍只在它跟盘上不一样时随用户消息附上。

## 帮助系统（仿 Emacs 的 C-h）

`C-h` 是一个前缀，下面这一组与 Emacs 同名同位：

| 按键 | 命令 | 作用 |
| --- | --- | --- |
| `C-h C-h` / `C-h ?` | `help-for-help` | 帮助总览 |
| `C-h f` | `describe-function` | 函数/命令：签名、文档、按键、源码 |
| `C-h v` | `describe-variable` | 变量：当前值、文档、源码 |
| `C-h o` | `describe-symbol` | 一个符号能说的全说（函数/变量/类/模式） |
| `C-h k` | `describe-key` | 读一串键，说它绑到哪条命令 |
| `C-h c` | `describe-key-briefly` | 同上，只报一条迷你缓冲消息 |
| `C-h w` | `where-is` | 一条命令绑在哪些键上 |
| `C-h b` | `describe-bindings` | 当前缓冲区的完整按键表 |
| `C-h m` | `describe-mode` | 当前缓冲区的 major / minor mode |
| `C-h a` | `apropos-command` | 按正则找命令 |
| `C-h l` | `view-lossage` | 最近的按键 |

帮助内容写进一块只读的 `*Help*` 缓冲区（`help-mode`）。命令名、变量名、模式名和源码位置
都是 CLIM presentation：`RET` 跟随、鼠标点也行，`TAB` / `S-TAB` 在链接之间走，`l` / `r`
后退/前进，`s` 打开当前主题源码，`q` 关掉。`describe-function` 的按键表从 CLIM 命令表
现查、文档来自 Common Lisp 的 `DOCUMENTATION`、源码位置来自 SBCL 的 introspection，没有
另立一份名册；`apropos` 用 CL-PPCRE 做大小写不敏感的正则，匹配符号名、命令显示名和文档。
`C-h l` 只记命令循环收到的键 —— 迷你缓冲里输入的正文由 `read-minibuffer-line` 自己读，
不经过命令循环。没有 Info 阅读器，`C-h i` 不绑；`M-x apropos` 查所有符号。
设计与已知边界见 [`documentation/help-system.md`](documentation/help-system.md)。

## 目录与部件

| 路径 | 来源 | 作用 |
| --- | --- | --- |
| [`code/`](code) | 本项目 | 编辑器本体 |
| [`esclados/`](esclados) | 收编 | Emacs 风格的应用框架 |
| [`cluffer/`](cluffer) | 收编 | 缓冲区协议库 |
| [`text-editing/`](text-editing) | 收编 | 文本编辑操作协议 |
| [`stealth-mixin/`](stealth-mixin) | 收编 | stealth mixin 类工具 |
| [`typesetting/`](typesetting) | 本项目 | TeX 数学排版引擎 |
| [`utilities/print-items/`](utilities/print-items) | 收编 | 对象摘要打印库 |
| [`dev/`](dev) | 本项目 | 调试与审计外围 |
| [`documentation/`](documentation) | 本项目 | 书稿与本地架构文档 |
| [`papers/`](papers) | 参考 | 增量解析论文 |
| [`TeXmacs/`](TeXmacs) | 参考 | 墨干源码，只读 |
| [`tools/`](tools) | 本项目 | 仓库工具 |

「收编」指这个部件是直接从上游挪进来的，不是本项目写的。它保留自己的许可，
本地只做了必要的适配改动。

其中两块**不在本仓**：CLIM fork 与 SDL2 绑定各自成仓
（[physcrf/mcclim](https://github.com/physcrf/mcclim)、
[physcrf/sdl2](https://github.com/physcrf/sdl2)），使用时按 `local-projects/` 里与本仓
并列的两份 checkout（`clim/`、`sdl2/`）取出。ASDF 的源码树是整棵
`local-projects/`，所以编辑器照旧按系统名找到 `eikonal.clim*` 与 `eikonal.sdl2`
—— 构建前这两个目录要在。

### code/ 编辑器本体

分四块。

* [`code/base/`](code/base) 语言中立的编辑器核心。缓冲区协议、视图基类、分析器
  接口、属性表（decorations）、模式机制（major/minor/global minor）、钩子、
  文件类型关联、扩展清单、应用与条件。
* [`code/syntax/fundamental/`](code/syntax/fundamental) 纯文本（fundamental）语法，
  对应的分析器与视图。
* [`code/gui/clim-esa/`](code/gui/clim-esa) GUI 层。frame 与窗口布局、切缓冲区
  （`C-x b` / `C-M-N` / `C-M-W`，顶部标签栏已去掉、缓冲区名由底部 mode line 承担）、
  光标、命令表与编辑命令（插入、删除、移动、变换）、文档协议、行内对象、
  模式接线，以及按行实测的视图与布局引擎。常驻的聊天面板（`C-x e` 决定编辑区开不开，
  开着就与文本编辑并排，
  [`chat.lisp`](code/gui/clim-esa/chat.lisp) 加 `gui.lisp` 里 `chat` 那一项）也在这里；
  输入框与发送拆在 [`chat-input.lisp`](code/gui/clim-esa/chat-input.lisp)、底下状态行在
  [`chat-status.lisp`](code/gui/clim-esa/chat-status.lisp)、命令表与按键在
  [`chat-commands.lisp`](code/gui/clim-esa/chat-commands.lisp)、窗口销毁清理在
  [`chat-lifecycle.lisp`](code/gui/clim-esa/chat-lifecycle.lisp)、用户消息/实时思考/
  Markdown 等富内容渲染在 [`chat-render.lisp`](code/gui/clim-esa/chat-render.lisp)。
  [`questions.lisp`](code/gui/clim-esa/questions.lisp) 是模型问人时的那一问答（问题与
  选项框画在面板上，`↑` / `↓` 挪高亮、回车选，见上面聊天那一节）。
  [`help.lisp`](code/gui/clim-esa/help.lisp) 是帮助系统：帮助缓冲区、可点的 CLIM
  presentation 链接、`C-h` 一族与 `apropos` / `where-is` / `view-lossage`；帮助模式的
  按键也在这里绑。
* [`code/chat/`](code/chat) 聊天。`eikonal.chat` 是语言中立的会话模型与后端协议，
  自带一个不发请求的假后端；[`code/chat/harness/`](code/chat/harness) 是可选的
  `eikonal.chat.harness`，把隔壁的 harness 同进程接进来（一个工作目录一棵树，一次对话一个
  agent；装哪棵树分 minimal / standard 两档，`EIKONAL_CHAT_PROFILE` 选）。
* [`code/base/object.lisp`](code/base/object.lisp) 对象：磁盘上的一条路径（目录或
  文件）加一个名字，按路径去重，能取所在目录、列各级祖先目录。它只记路径，文件内容
  不在这里（读写在下面的 `file-io.lisp`）。
* [`code/base/file-io.lisp`](code/base/file-io.lisp) 文件的读与写：正文怎么取、
  「改没改」，以及 eikonal 文档（`.eik`）—— 一个页面写成一个可运行的形式，**载入就是
  跑它**（`load-document` 返回页面），对象由 CL 标准的 `make-load-form` 写成它自己的
  构造函数名加参数（公式与富文本各有方法，颜色与文本样式 CLIM 自带）。
* [`code/gui/clim-esa/files.lisp`](code/gui/clim-esa/files.lisp) 打开路径与存盘：
  按后缀分派（`.eik` 还是纯文本）、按文件类型自动设 major mode、`C-x C-f` / `C-x C-s` /
  `C-x C-w` / `C-M-O`，以及「打开文件时把正文读进来」。
* [`code/gui/clim-esa/buffers.lisp`](code/gui/clim-esa/buffers.lisp) `C-x b`：
  迷你缓冲上按名字切缓冲区，TAB 补全、空输入是上一个缓冲区、不认识的名字开一块新的
  （`chat.lisp` 的读行那条路也在这里加上了补全与取消）。
* [`code/extensions/`](code/extensions) 扩展与清单。`math/` 把 TeX 盒变成行内公式，
  带符号表与度量数据；`rich-text/` 是富文本对象；`image/` 是图片对象（按路径延迟解码，
  缺 reader/缺图时画占位框，`.eik` 里写成 `(eikonal.image:make-image "x.png")`，
  或用 `make-image-from-bytes` 把 octet 向量嵌进去）；
  `registry.lisp` 是 `eikonal.extensions` 的清单与按需加载入口
  （`list-extensions` / `load-extension`）。

### CLIM（独立仓 [physcrf/mcclim](https://github.com/physcrf/mcclim)）

由 [McCLIM](https://common-lisp.net/project/mcclim/)（CLIM II 的开源实现）修改而来的单后端
fork，只留 CLIM 核心与 SDL2 后端；系统与包自 2026-10-21 起统一用 `eikonal.clim*` 前缀。它提供
编辑器用到的全部窗口、绘图、字体、事件与 presentation 机制，目录里是
`backends/{sdl2,rasterimage,null}`、`silex/`（可移植层与窗口系统）、
`toolkits/clim/`（ESA 用的 toolkit）、`extensions/{fonts,render,layouts,bitmap-formats}`。

本地改动集中在三处。补 SDL2 后端的键盘映射与输入手势，修好软件渲染的局部提交与
擦除坐标，删掉 fork 自带的那个 Eikonal 应用，另有主题与字号调整。改动快照在
[documentation/local-changes/clim.patch](documentation/local-changes/clim.patch)。

它原先并在本仓（`clim/`），2026-10-07 移出为独立仓并推送，本地按
`local-projects/clim/` 检出。移出时它留下的 git 元数据只剩一个没有 `objects/`、
`refs/` 的空壳，所以新仓是从工作树起的快照提交。系统名当时仍是 `eikonal.mcclim*`，
2026-10-21 统一改为 `eikonal.clim*`（编辑器主系统则改名为 `eikonal.editor`）。

编辑器只加载 `eikonal.clim.core`、`eikonal.silex`、`eikonal.clim`、
`eikonal.clim.null`、`eikonal.clim.sdl2` 与 `eikonal.clim.render`（后端的
staging 层）。同仓的 `examples/`、`extensions/`（字体、位图、tab 布局）、`tests/` 与
`backends/rasterimage`（只在 `dev/audits` 的像素检查里用）都是可选系统，不进编辑器构建。

### cl-sdl2（独立仓 [physcrf/sdl2](https://github.com/physcrf/sdl2)）

SDL 2.0 的 Common Lisp 绑定，CLIM 的 SDL2 后端通过它调用 C 库。这份是从
Quicklisp 分发的 `cl-sdl2-20231021-git` 复制进来的。原先并在本仓（`sdl2/`），
2026-10-07 移出为独立仓并推送，本地按 `local-projects/sdl2/` 检出。

### esclados/ ESA 框架，收编

Emacs 风格的应用框架，位于编辑器与 CLIM 之间。提供 top-level 命令循环、
minibuffer、命令解析与处理、命令表操作、键绑定、keyboard macros、info pane
与 frame。本地改动集中在输入层，`convert-to-gesture` 增加键名到字符的回退，
minibuffer 高度改为尊重 `:height`。快照在
[documentation/local-changes/esclados.patch](documentation/local-changes/esclados.patch)。

### cluffer/ 缓冲区协议库，收编

Robert Strandh 的文本缓冲区表示库。定义缓冲区与行的协议，并给出 standard 与
simple 两套实现，编辑器用它存放文档内容。

### text-editing/ 文本编辑操作协议，收编

Jan Moringen 的库，把编辑操作抽成与具体编辑器无关的协议，使命令能跨光标复用。
编辑器的编辑命令建在它上面。

### stealth-mixin/ mixin 工具，收编

用于构造 stealth mixin 类的小库，供上层项目使用。

### typesetting/ 数学排版引擎，本项目

对照 `tex.web` 移植的数学排版引擎。数据模型是 TeX 的节点与盒，几何用 sp 定点
整数，排版结果是 TeX 盒树，也能输出 SVG。它是公式扩展的后端，自身是一个可独立
使用的库，见 [typesetting/README.md](typesetting/README.md)。

### utilities/print-items/ 打印摘要库，收编

为对象打印简短摘要的库，`text.editing` 依赖它。

### dev/ 调试与审计外围

不是编辑器源码，记录怎么验证与怎么踩坑。`audits/` 是不开窗的自动审计，
`repl/` 是常驻 REPL 通道与演示、探针，`tools/` 是生成符号表与度量的脚本，
`snapshots/` 是真实窗口的截图。约定与坑见 [dev/README.md](dev/README.md)。

### documentation/ 文档

LaTeX 书稿（`eikonal.tex` 与各章）、富文本架构文档 `rich-text.md`、进度日志
`local-progress.md`，以及三个仓库的本地改动快照 `local-changes/`。

### papers/ 与 TeXmacs/ 参考材料

`papers/incremental-parsing/` 是一篇关于增量解析的论文，与已删除的语言支持相关。
`TeXmacs/` 是墨干（TeXmacs）源码，作为只读参考，数学符号表与排版行为参考它。
它很大，不参与构建。

### tools/ 仓库工具

收编时用的脚本（`move-in.sh`、`import-history.sh`、`inventory.py`、
`make-migration.py`、各改名脚本）与代码风格检查器 `check-style.py`。
`check-style.py` 是 [STYLE.md](STYLE.md) 的可执行版本。

## 架构要点

**核心语言中立。** 核心只带 fundamental 视图与通用命令表，不加载任何语法分析器。
语言支持经 [eikonal.extensions.asd](eikonal.extensions.asd) 的清单进入：每个扩展声明
自己的 ASDF 系统、模式、文件类型与钩子，`(eikonal.extensions:load-extension "名字")`
按需加载。Common Lisp 语言支持已从树里删除，加一门语言要写一个模式 + 文件类型关联，
四步见 [documentation/local-progress.md](documentation/local-progress.md) 第 4 节。

**四类对象都是 Lisp 对象。** 富文本用缓冲区之外的属性表加行内对象协议实现，
图片直接用 CLIM pattern，公式用 typesetting 的 TeX 盒，它们经 CLIM presentation
呈现，能作为命令的参数被指认。

**布局按行实测。** fundamental 视图记每行自己的宽高，支持一行内多段样式、行内
对象与软换行，光标与命中测试都走同一套几何协议。

**模式是组合，并且分 major / minor。** major mode 决定视图与基础命令表，minor mode
只叠命令表/钩子，`DEFINE-GLOBAL-MINOR-MODE` 对所有缓冲区生效；命令表按
局部 minor → major → global minor 叠，状态放在缓冲区上。模式切换会跑
`<名字>-HOOK`；`M-x Toggle minor mode` 开关 minor；打开文件按显式 modeline →
目录级 `.eikonal-modes` → 精确文件名 → shebang → 后缀自动选 major mode
（`FIND-MODE-FOR-PATHNAME`）。目录配置支持 `:file-types` / `:file-names` /
`:interpreters` / `:mode`，最近的目录先赢；`*read-eval*` 关掉，只当数据读。

**注册表都带来源。** 模式和扩展记 `SOURCE-LOCATION`；内部命令走
`EIKONAL.EDITOR.BASE:DEFINE-COMMAND` 包装，命令符号 → 定义文件也进注册表
（`COMMAND-SOURCE`）。扩展可以 `DISABLE-EXTENSION` / `ENABLE-EXTENSION` /
`UNLOAD-EXTENSION`：禁用后拒绝再加载；ASDF 没有 unload，已进镜像的代码仍在，
真正卸载要重启（见 `local-progress.md`）。

**对象是上下文，聊天是后端协议。** 目录与文件都是对象，每个对象是一个标签页的锚点；
聊天以对象的锚点目录为工作目录去问模型，同一个锚点共享同一条对话（文件对象的锚点取
最靠根的已有会话祖先，没有就取它自己的目录）。当前页面那一块正文若跟盘上那份不一样
（还没落盘、或者改了没保存），随回合一并带给模型 —— **只有当前页面那块**，别的标签页
不传。聊天分两层，模型与后端协议在
`eikonal.chat`（语言中立、界面无关），界面在 GUI 里；harness 后端是可选的系统，加载时自己
登记，所以核心不依赖任何模型侧的东西。

## 测试与验证

审计脚本不开窗，结论以 `@@@` 行输出

```sh
cd dev/audits
sbcl --non-interactive --load check-math-forms.lisp
```

`dev/audits/` 下的三十四个 `check-*.lisp` 全跑一遍，失败数都是 0；其中带断言计数的几套
合计 835 项（`check-math-forms` 163、`check-chat` 71、`check-undo` 63、
`check-kill-ring` 43、
`check-math-objects` 59、`check-chat-questions` 43、`check-chat-history` 43、
`check-file-io` 41、`check-chat-fold` 37、`check-chat-store` 37、
`check-buffer-switch` 36、`check-extensions` 50、`check-chat-harness` 31、
`check-rich-text-objects` 25、`check-chat-stream` 10、`check-init-file` 11、
`check-analyzer-lines` 7、`check-chat-interrupt` 18、`check-chat-reasoning` 15、
`check-chat-status` 16、`check-chat-stall` 16），另有
typesetting 自身的 639 项。`check-chat-harness` 与 `check-chat-questions` 会拉进整棵
harness 的依赖（假模型 adapter 顶替真调用，不碰网络）。
另有真窗口探针 `dev/repl/probe-chat-transcript-pane.lisp`（开编辑器，**开窗默认只留聊天面板、
`C-x e` 把编辑区开出来**；走真正的命令循环与事件分发：焦点进聊天窗格、方向键逐行/逐字、
`C-SPC`/`Shift+方向键`/鼠标拖动拉选区、`C-c C-w` 复制、`C-x h` 全选、`Tab` 翻折叠、
`Escape` 回输入框、`C-c C-u/n/e` 翻页，以及 `C-x e` 窄面板里正文不溢出；26 项全过）。
另有三个真窗口脚本：`dev/repl/test-modes.lisp`（模式）**66/66**、
`dev/repl/test-multi-window.lisp`（多窗口）**9/11**（两项「屏幕上有几个窗口」在
`SDL_VIDEODRIVER=offscreen` 下数不到 X 窗口，必然红）、`dev/repl/test-split-layout.lisp`
（窗口分区）**12/18**（分区本身落点正确：左右分 `(572 …)`/`(1092 …)`、上下分上边 29、
底 1192、收成一块回基线；红的 6 条是「基线与分区后逐项相等」—— 菜单栏 `HMENU-PANE` 要
第一次命令之后才长出 29 像素，基线量在它长出来之前，**改动前后一样红**；根因见
`code/gui/clim-esa/gui.lisp` 上 `:pretty-name` 那一段）。这三个脚本都先
`set-editor-visible` 把编辑区开出来（开窗默认只留聊天面板）。
撤销/重做另有真窗口的
`dev/repl/check-live-undo.lisp`（先 `C-x e` 打开编辑区，再按真实按键：三个打字命令合成
一步、一次 `C-_` 全撤、`C-?` 重做、换行断开，15 项全过）；切缓冲区另有
`dev/repl/check-live-buffer-switch.lisp`（C-x b 空输入、TAB 补全、新名字开新块、来回跳、
Escape 取消，10 项全过）；还有一份**真连模型**的
`dev/repl/check-live-chat-harness.lisp`（`EIKONAL_CHAT_PROFILE=standard` 起编辑器的真窗口，
往面板输入框打一句话按回车，验会话后端是 harness、standard 档、拿回来的是真回答而不是兜底的
`:error`，9 项全过；它要凭据与网络，所以不在不开窗那一套里）。风格检查

```sh
python3 tools/check-style.py
```

四个 checkout（本仓、`../clim`、`../sdl2`、`../cl-deepseek-harness`）的结构门禁：

```sh
./dev/check-all.sh          # 伞表是否过期 + 编辑器不误装进程宿主 + host 伞单独加载
./dev/check-all.sh --full   # 另跑聊天后端审计
```

当前的验证状态与已知缺口，包括富文本复制粘贴还没有属性迁移、竖线括号的段间空隙、输入法到 SDL2 那一段还没
在真键盘上验过（合成按键这条路已经通了）等，记在
[documentation/local-progress.md](documentation/local-progress.md)。

## 许可

各部件保留自己的许可。编辑器主体与文档是 BSD，见 [LICENSE-BSD](LICENSE-BSD)。
收编的部件里，cl-sdl2 与 typesetting 是 MIT，esclados、cluffer、stealth-mixin
是 BSD 系，CLIM、text-editing 与 print-items 是 LGPL。详见各目录下的许可文件。
