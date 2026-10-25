# eikonal

eikonal 是一个用 Common Lisp 写的、类 Emacs 的文本编辑器。它跑在本地维护的
CLIM fork 上，渲染后端是 SDL2。

它由 Second-Climacs 以及它所依赖的一批独立仓库收编而来，代码合并进同一个
仓库，系统名与包名统一加上 `eikonal.` 前缀。各部件从哪来、怎么改名见
[MIGRATION.md](MIGRATION.md)，代码与命名规范见 [STYLE.md](STYLE.md)。
设计框架、插件系统与后续路线见 [documentation/design.md](documentation/design.md)；
下一阶段的 document 模型与迁移计划见 [documentation/document-model.md](documentation/document-model.md)。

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
（带包名）加参数**，这件事由 CL 标准的 `make-load-form` 给出：公式、富文本、图片与链接
各有自己的方法（颜色与文本样式 CLIM 自己就有）。所以 `(load "x.eik")` 能跑，
`eikonal.base:load-document` 跑完把那个页面交给你。`C-x C-f` 找文件、`C-x C-s` 保存、
`C-x C-w` 另存、`C-x b` 按名字切缓冲区（TAB 补全），`C-M-O` 打开一条路径 —— 目录开成只记路径的锚点标签页，文件把正文读进来
（打开一个 `.eik` 就是跑它，与打开一个 `.lisp` 一样，只该打开信得过的文件）。

**复制/粘贴走 Emacs 的 kill ring**：`C-w` 剪切、`M-w` 复制、`C-y` 粘贴、`M-y` 往回翻；
环是**整个编辑器一份**，在 A 缓冲区剪的正文能到 B 缓冲区粘。连续 `C-k` / `M-d` 接成环里
同一条，`C-d` / `Backspace` 这类普通删除不进环；`C-M-w`（Append Next Kill）因为那个手势
已经是关缓冲区，只留在 M-x 里。环顶同步到系统剪贴板，聊天窗格里 `C-c C-w` 复制的正文也进
同一个环。从缓冲区剪下的片段还记着**来源**（源缓冲区、当时的模式、行:列与文件路径）：
`C-c C-y` 打开 kill-ring 查看器，每条列出预览与来源，点来源可跳回原缓冲区/模式/位置，
在公式、图片、富文本混用的不同模式之间查阅时不必自己记原处。

在此之上有**对象**这个概念：目录与文件都是对象，每个对象可以展示为一个标签页，也都
接通一个 AI 聊天框。AI 管理的地方就是它被打开的地方，目录就在该目录上、文件就在它
所在的目录上（eikonal 不列目录，AI 要看哪份文件自己读）。**开窗默认只显示聊天面板**
（Trae solo 的构型：整幅窗口就是那条对话与下面的输入框），不开新窗口，永远显示**当前
标签页**的那条对话；聊天列顶上不是菜单栏，是 **AI 状态栏**（身份 / 模式 / 运行状态 / 子代理 /
后台任务，2026-10-22 起替代菜单栏，见
[ai-status-bar.lisp](code/gui/clim-esa/ai-status-bar.lisp)）；窗口最下面的 info 行
写聊天目录 + 模型名 + 思考强度。编辑区展开时，顶栏只留身份 / 子代理 / 后台任务，
底部聊天 info 只留模型 + 思考强度（目录交给右侧编辑 info）。`C-x e` 把右侧那块编辑区
开出来 / 收回去，收着的时候字直接进输入框，开着的时候面板回到窗口左侧、与文本编辑并排。
面板下头是**输入框**：点它或 `C-M-R` 直接写，光标/退格/移动/多行走编辑器现成命令，
回车发出；`Escape` 开/收编辑区，编辑区里 `Escape` 开/收聊天面板（打开时焦点自动落到输入框），`M-方向键` 在输入框、
对话区、编辑区之间搬焦点。**对话区是唯一的聊天窗格**（旧的独立消息面板已删），默认是
**document 视图**（按像素滚动、字符级选区），但排版沿用上一版富文本/折叠外观：正式回答
铺开，思考/工具调用/工具结果折成「已完成 · N 次工具调用 · N 条消息」一行，Markdown、
用户淡蓝气泡、报错红都照 dsh web；`C-c C-d` 切到旧的分页富文本视图，
`M-x show-chat-document` 可把当前会话开成独立的 document 窗口。点对话区或 `C-c C-p` 获得焦点，`↑`/`↓`/`←`/`→` 移动，
`C-SPC` / `Shift+方向键` / 鼠标拖选，`C-c C-w` 复制、`C-x h` 全选、`Tab` 翻折、
`C-c C-u/n/e` 翻页，`Escape` 取消选区再回输入框。`C-s` / `C-r` 是字面量增量搜索（输入框
有字搜输入框，空着搜对话历史），`C-x t` 全部展开/收起，`C-c C-c` 请求打断回合；对话区底部
一行是状态（计时/用量），输入框高度固定（三行 + 8px）。随回合带给模型的只有**当前页面**
正文，且只在它跟盘上那份不一样时带；聊天锚点继承最靠根的已有会话祖先目录，开新对话不删
旧会话。细节见 [documentation/chat-transcript-buffer.md](documentation/chat-transcript-buffer.md)。
聊天的回答方是一层后端协议，自带的假后端不发任何请求；接入隔壁的
[eikonal.harness](../eikonal.harness)（原 eikonal.harness） 是加载可选的 `eikonal.chat.harness`（同进程调
它的 `boot/turn` 跑回合，装哪棵树分 minimal / standard 两档，见「快速开始」）。

## 快速开始

前提条件：64 位 SBCL + Quicklisp；与本仓并列的 `../eikonal.clim` 一份 checkout（SDL2 绑定
在它的 `sdl2/` 里，不再单独检出）；SDL2 运行库（Debian：`sudo apt-get install libsdl2-dev`）。

```sh
./run.sh                      # 开窗 + harness 标准档（默认）
EIKONAL_RUN=0 ./run.sh        # 只构建与加载校验，不开窗
EIKONAL_CHAT=0 ./run.sh       # 不加载聊天后端
EIKONAL_CHAT_PROFILE=minimal ./run.sh
EIKONAL_DIRECTORY=/tmp ./run.sh
```

`EIKONAL_RUN` / `EIKONAL_CHAT` / `EIKONAL_CHAT_PROFILE` 的默认值在 `run.sh` 顶部；
`EIKONAL_DIRECTORY` 默认是本 checkout 的上一级（工作区根），也是 `C-x C-f` 相对路径与
无 filepath 缓冲区的 AI 锚点。

插件管理器只发现 `eikonal-plugin.sexp`，不加载代码：

```sh
EIKONAL_EXTENSIONS=1 ./run.sh
```

内置插件在 `code/extensions/*/`，用户插件放 `~/.eikonal.d/plugins/<名字>/`（或
`EIKONAL_PLUGIN_PATH`）。开窗后 `M-x list-plugins` / `load-plugin`；REPL 里：

```lisp
(ql:quickload "eikonal.editor")
(asdf:load-system "eikonal.extensions")
(eikonal.extensions:load-plugin "math")
(eikonal.extensions:load-plugin "markdown")
(eikonal.editor.base:eikonal)
```

聊天接 harness 时，凭据放 `~/.eikonal.d/config.lisp`（像 `.emacs`，开窗时读）：

```lisp
(setf (uiop:getenv "DEEPSEEK_API_KEY") "…")
```

也可以用环境变量；harness 的查找顺序是「进程环境 > `~/.dsh/.credentials.json` >
`<cwd>/.env` > `~/.dsh/.env`」。`DSH_HOME`（默认 `~/.dsh`）是 harness 的会话/存储目录。
后端与插件的细节见 [documentation/local-progress.md](documentation/local-progress.md) §4、§6；
harness 的档位见 [eikonal.harness/log.md](../eikonal.harness/log.md)。

`run.sh` 交给 `run.lisp` 与 `dev/bootstrap.lisp`，编译产物重定向到 `_eikonal-fasl/`，
不写 `~/.cache/common-lisp`。

模型看到的界面上下文是 `app:eikonal-surface` 这一段（不是 dsh web 的 `app:web-surface`）：
它说明当前在 Eikonal 编辑器里、当前缓冲区的名字/路径/有没有未保存改动、以及
`editor-buffers` / `editor-read` / `editor-write` 能看见盘上看不到的内容；**每一回合都**
还会说明 eikonal 正处在开发阶段（毛边、缺功能、回归都是预期内的，按开发中的工作看，不当成
成品的契约）。当前页面正文仍只在它跟盘上不一样时随用户消息附上。

## 帮助系统（仿 Emacs 的 C-h）

`C-h` 前缀与 Emacs 同名同位：`C-h f` 函数/命令、`C-h v` 变量、`C-h o` 符号、
`C-h k` / `C-h c` 按键、`C-h w` 绑定、`C-h b` 按键表、`C-h m` 模式、`C-h a` apropos、
`C-h l` lossage。内容写进只读 `*Help*` 缓冲区，符号与源码位置是 CLIM presentation，
`RET` 跟随、`l` / `r` 前进后退、`s` 看源码、`q` 关闭。设计见
[documentation/help-system.md](documentation/help-system.md)。

## M-x：ido / Emacs 风格的选择器

`M-x` 不走普通的前缀补全，而是按 Emacs ido 的习惯选命令：按下 `M-x` 后迷你缓冲**临时
加高**，第一行是查询与 `(n/m)`，下面列出匹配到的命令和它们的按键（如 `C-x C-s`）；
**候选名就是 Emacs 风格的函数名**（`save-buffer`、`execute-extended-command`，即命令
符号去掉 `com-`），不再显示菜单里的标题式名字。候选按**最近使用 + 使用次数 + 匹配质量**
排序，前缀 / 子串 / 字符按顺序出现（fuzzy）都算命中。可打印字符收窄查询，`TAB` 把当前
候选填进查询，`↑`/`↓`、`C-n`/`C-p` 或 ido 的 `C-s`/`C-r` 换候选，`RET` 执行，
`Escape`/`C-g` 取消并恢复原来的迷你缓冲；空查询 `RET` 执行最近一条。历史与计数保存在
状态目录的 `smex.sexp`（`EIKONAL_STATE_DIR` 可改），下次启动还在。实现见
[`smex.lisp`](code/gui/clim-esa/smex.lisp)，命令的参数仍由原来的逐项读取逻辑处理。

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
| [`documentation/`](documentation) | 本项目 | Markdown 设计/进度文档；`legacy/` 是历史资料 |
| [`papers/`](papers) | 参考 | 增量解析论文 |
| [`tools/`](tools) | 本项目 | 风格检查器 |

「收编」指这个部件是直接从上游挪进来的，不是本项目写的。它保留自己的许可，
本地只做了必要的适配改动。

其中两块**不在本仓**：CLIM fork 与 SDL2 绑定各自成仓
（[physcrf/eikonal.clim](https://github.com/physcrf/eikonal.clim)、
[physcrf/sdl2](https://github.com/physcrf/sdl2)），使用时按 `local-projects/` 里与本仓
并列的两份 checkout（`eikonal.clim/`、`sdl2/`）取出。ASDF 的源码树是整棵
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
  [`chat.lisp`](code/gui/clim-esa/chat/chat.lisp) 加 `gui.lisp` 里 `chat` 那一项）也在这里；
  输入框与发送拆在 [`chat-input.lisp`](code/gui/clim-esa/chat/chat-input.lisp)、底下状态行在
  [`chat-status.lisp`](code/gui/clim-esa/chat/chat-status.lisp)、命令表与按键在
  [`chat-commands.lisp`](code/gui/clim-esa/chat/chat-commands.lisp)、窗口销毁清理在
  [`chat-lifecycle.lisp`](code/gui/clim-esa/chat/chat-lifecycle.lisp)、用户消息/实时思考/
  Markdown 等富内容渲染在 [`chat-render.lisp`](code/gui/clim-esa/chat/chat-render.lisp)，
  对话区的富文本/折叠视图在
  [`chat-transcript-view.lisp`](code/gui/clim-esa/chat/chat-transcript-view.lisp)、
  text-run 绘制在
  [`chat-transcript-render.lisp`](code/gui/clim-esa/chat/chat-transcript-render.lisp)；
  聊天列顶上的 AI 状态栏在
  [`ai-status-bar.lisp`](code/gui/clim-esa/ai-status-bar.lisp)，行首/工具图标线稿在
  [`chat-icons.lisp`](code/gui/clim-esa/chat/chat-icons.lisp)、运行状态鲸鱼帧数据在
  [`chat-whale-frames.lisp`](code/gui/clim-esa/chat/chat-whale-frames.lisp)。
  [`questions.lisp`](code/gui/clim-esa/chat/questions.lisp) 是模型问人时的那一问答（问题与
  选项框画在面板上，`↑` / `↓` 挪高亮、回车选，见上面聊天那一节）。
  [`help.lisp`](code/gui/clim-esa/help.lisp) 是帮助系统：帮助缓冲区、可点的 CLIM
  presentation 链接、`C-h` 一族与 `apropos` / `where-is` / `view-lossage`；帮助模式的
  按键也在这里绑。[`kill-ring-view.lisp`](code/gui/clim-esa/kill-ring-view.lisp) 是
  `C-c C-y` 打开的 kill-ring 查看器：片段预览、来源缓冲区/模式/位置，点来源跳回去。
  [`smex.lisp`](code/gui/clim-esa/smex.lisp) 是 M-x 的 ido / Emacs 式选择器：加高的
  迷你缓冲、候选列表、历史/计数排序、fuzzy 匹配、按键显示与状态文件。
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
* [`code/extensions/`](code/extensions) 插件。`math/` 把 TeX 盒变成行内公式，
  带符号表与度量数据；`rich-text/` 是富文本对象；`image/` 是图片对象（按路径延迟解码，
  缺 reader/缺图时画占位框，`.eik` 里写成 `(eikonal.image:make-image "x.png")`，
  或用 `make-image-from-bytes` 把 octet 向量嵌进去）；`markdown/` 是 Markdown 主模式。
  每个插件目录有 `eikonal-plugin.sexp`（名字、版本、API 版本、系统、模式、文件类型），
  由 [`manifest.lisp`](code/plugin-manager/manifest.lisp) 发现、[`registry.lisp`](code/plugin-manager/registry.lisp)
  加载；插件管理器还接受 `~/.eikonal.d/plugins/` 和 `EIKONAL_PLUGIN_PATH` 里的用户插件。
  `M-x list-plugins` / `load-plugin` / `unload-plugin` 是真窗口入口
  （[`plugins.lisp`](code/gui/clim-esa/plugins.lisp)）；插件只应依赖公共包
  [`eikonal.api`](code/api/packages.lisp)。

### CLIM（独立仓 [physcrf/eikonal.clim](https://github.com/physcrf/eikonal.clim)）

由 [McCLIM](https://common-lisp.net/project/mcclim/)（CLIM II 的开源实现）修改而来的单后端
fork，只留 CLIM 核心与 SDL2 后端；系统与包自 2026-10-21 起统一用 `eikonal.clim*` 前缀。它提供
编辑器用到的全部窗口、绘图、字体、事件与 presentation 机制，目录里是
`backends/{sdl2,rasterimage,null}`、`silex/`（可移植层与窗口系统）、
`toolkits/clim/`（ESA 用的 toolkit）、`extensions/{fonts,render,layouts,bitmap-formats}`。

本地改动集中在三处。补 SDL2 后端的键盘映射与输入手势，修好软件渲染的局部提交与
擦除坐标，删掉 fork 自带的那个 Eikonal 应用，另有主题与字号调整。改动快照在
历史见 [physcrf/eikonal.clim](https://github.com/physcrf/eikonal.clim)。

它原先并在本仓（`clim/`），2026-10-07 移出为独立仓并推送，本地按
`local-projects/eikonal.clim/` 检出。移出时它留下的 git 元数据只剩一个没有 `objects/`、
`refs/` 的空壳，所以新仓是从工作树起的快照提交。系统名当时仍是 `eikonal.mcclim*`，
2026-10-21 统一改为 `eikonal.clim*`（编辑器主系统则改名为 `eikonal.editor`）。

编辑器只加载 `eikonal.clim.core`、`eikonal.silex`、`eikonal.clim`、
`eikonal.clim.null`、`eikonal.clim.sdl2` 与 `eikonal.clim.render`（后端的
staging 层）。同仓的 `examples/`、`extensions/`（字体、位图、tab 布局）、`tests/` 与
`backends/rasterimage`（只在 `dev/audits` 的像素检查里用）都是可选系统，不进编辑器构建。

### cl-sdl2（并入 [`../eikonal.clim/sdl2/`](../eikonal.clim/sdl2)）

SDL 2.0 的 Common Lisp 绑定，CLIM 的 SDL2 后端通过它调用 C 库。这份是从
Quicklisp 分发的 `cl-sdl2-20231021-git` 复制进来的。原先并在本仓（`sdl2/`），
2026-10-07 移出为独立仓，2026-10-25 又并回 CLIM 仓的 `sdl2/`；不再有独立的
`sdl2` checkout，系统 `eikonal.sdl2` 由 `../eikonal.clim/sdl2/eikonal.sdl2.asd` 提供。

### esclados/ ESA 框架，收编

Emacs 风格的应用框架，位于编辑器与 CLIM 之间。提供 top-level 命令循环、
minibuffer、命令解析与处理、命令表操作、键绑定、keyboard macros、info pane
与 frame。本地改动集中在输入层，`convert-to-gesture` 增加键名到字符的回退，
minibuffer 高度改为尊重 `:height`。快照在
改动已随 `esclados/` 收进本仓。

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

设计框架与路线图 `design.md`、document 模型 `document-model.md`、富文本架构文档
`rich-text.md`、进度日志 `local-progress.md` 与各主题文档。`legacy/second-climacs-book/`
是 Second-Climacs 时代的 LaTeX 手册，只作历史/协议参考，不再维护。

### papers/ 参考材料

`papers/incremental-parsing/` 是一篇关于增量解析的论文，与已删除的语言支持相关。
生成数学符号表还需要一份 TeXmacs 源码作只读参考（不入库）：用 `--mogan` 或
`MOGAN_SOURCE` 指过去。

### tools/ 仓库工具

代码风格检查器 `check-style.py`，是 [STYLE.md](STYLE.md) 的可执行版本。

## 架构要点

**核心语言中立，语言支持是插件。** 核心只带 fundamental 视图与通用命令表，不加载任何
语法分析器。一个插件是一个目录：`eikonal-plugin.sexp`（名字、版本、要求的插件 API 版本、
ASDF 系统、模式、文件类型）+ 自己的 ASDF 系统。插件管理器在启动/按需时扫描内置
`code/extensions/*/`、`~/.eikonal.d/plugins/` 与 `EIKONAL_PLUGIN_PATH`，只登记清单，
`(eikonal.extensions:load-plugin "名字")` 才加载代码。Common Lisp 语言支持已从树里删除；
加一门语言就是写一个插件，四步见
[documentation/local-progress.md](documentation/local-progress.md) 第 4 节。
插件只应依赖公共包 [`eikonal.api`](code/api/packages.lisp)；清单里的 `:API-VERSION`
对不上会被拒绝加载。公共 API 现在是 **v2**：除了模式/文件类型/命令/视图，还导出
document 模型（节点、位置、注解、片段、事务/撤销）与渲染器协议
（`NODE-METRICS` / `RENDER-NODE` / `DRAW-DOCUMENT`）；v1 插件仍兼容。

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
（`COMMAND-SOURCE`）。插件有生命周期：加载后跑 `REGISTER-PLUGIN-LIFECYCLE` 登记的
初始化函数，卸载前跑清理函数；`UNLOAD-PLUGIN` 会摘模式、文件类型与钩子，并把状态记成
`:DISABLED`。ASDF 没有 unload，代码仍在镜像里，命令表/键绑定的清理是下一阶段的事；
真正干净的卸载仍是重启（见 `local-progress.md`）。

**对象是上下文，聊天是后端协议。** 目录与文件都是对象，每个对象是一个标签页的锚点；
聊天以对象的锚点目录为工作目录去问模型，同一个锚点共享同一条对话（文件对象的锚点取
最靠根的已有会话祖先，没有就取它自己的目录）。当前页面那一块正文若跟盘上那份不一样
（还没落盘、或者改了没保存），随回合一并带给模型 —— **只有当前页面那块**，别的标签页
不传。聊天分两层，模型与后端协议在
`eikonal.chat`（语言中立、界面无关），界面在 GUI 里；harness 后端是可选的系统，加载时自己
登记，所以核心不依赖任何模型侧的东西。

## 测试与验证

审计不开窗，结论以 `@@@` 行输出。`dev/audits/` 下有 62 个 `check-*.lisp`；
`./dev/check-all.sh --full` 跑其中 17 个（19 阶段），其余按需单独跑：

```sh
cd dev/audits && sbcl --non-interactive --load check-math-forms.lisp
```

真窗口检查在 `dev/repl/`（`probe-chat-transcript-pane.lisp`、`test-modes.lisp`、
`test-multi-window.lisp`、`test-split-layout.lisp`、`check-live-*.lisp`），需要
`SDL_VIDEODRIVER=offscreen` 或真 X。约定与坑见 [dev/README.md](dev/README.md)。

风格检查：`python3 tools/check-style.py`。结构门禁：`./dev/check-all.sh`（`--full` 另跑
17 个审计：document、渲染、事务、聊天、isearch、help、插件、Markdown、kill-ring、smex 等）。
当前验证状态与已知缺口见 [documentation/local-progress.md](documentation/local-progress.md)。

## 许可

各部件保留自己的许可。编辑器主体与文档是 BSD，见 [LICENSE-BSD](LICENSE-BSD)。
收编的部件里，cl-sdl2 与 typesetting 是 MIT，esclados、cluffer、stealth-mixin
是 BSD 系，CLIM、text-editing 与 print-items 是 LGPL。详见各目录下的许可文件。
