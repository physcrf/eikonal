# eikonal

eikonal 是一个用 Common Lisp 写的、类 Emacs 的文本编辑器。它跑在本地维护的
McCLIM fork 上，渲染后端是 SDL2。

它由 Second-Climacs 以及它所依赖的一批独立仓库收编而来，代码合并进同一个
仓库，系统名与包名统一加上 `eikonal.` 前缀。各部件从哪来、怎么改名见
[MIGRATION.md](MIGRATION.md)，代码与命名规范见 [STYLE.md](STYLE.md)。

编辑的目标收敛为四类对象，**文本、富文本、图片、公式**，它们都作为 Lisp 对象、
经 CLIM presentation 呈现。编辑能力只保留三样，打字与光标、命令与键绑定、
多窗口与分区与标签栏。文件读写不做，语言支持也不在核心里。

## 快速开始

前提条件

* 64 位 SBCL 与 Quicklisp
* 系统里装有 SDL2 运行库（Debian 系 `sudo apt-get install libsdl2-dev`）

构建并校验，不开窗

```sh
./run.sh
```

开窗

```sh
EIKONAL_RUN=1 ./run.sh
```

连扩展一起加载，扩展默认不加载

```sh
EIKONAL_EXTENSIONS=1 ./run.sh
```

也可以在 REPL 里直接来

```lisp
(ql:quickload "eikonal.clim")
(eikonal.clim.base:climacs)
```

`run.sh` 交给 `run.lisp` 与 `dev/bootstrap.lisp` 处理，编译产物被重定向到工作区内的
`_eikonal-fasl/`，不写 `~/.cache/common-lisp`。

## 目录与部件

| 路径 | 来源 | 作用 |
| --- | --- | --- |
| [`code/`](code) | 本项目 | 编辑器本体 |
| [`mcclim/`](mcclim) | 收编 | CLIM 实现，含 SDL2 后端 |
| [`sdl2/`](sdl2) | 收编 | SDL2 的 Lisp 绑定 |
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

### code/ 编辑器本体

分四块。

* [`code/base/`](code/base) 语言中立的编辑器核心。缓冲区协议、视图基类、分析器
  接口、属性表（decorations）、模式机制、应用与条件。
* [`code/syntax/fundamental/`](code/syntax/fundamental) 纯文本（fundamental）语法，
  对应的分析器与视图。
* [`code/gui/mcclim-esa/`](code/gui/mcclim-esa) GUI 层。frame 与窗口布局、标签栏、
  光标、命令表与编辑命令（插入、删除、移动、变换）、文档协议、行内对象、
  模式接线，以及按行实测的视图与布局引擎。
* [`code/extensions/`](code/extensions) 扩展。`math/` 把 TeX 盒变成行内公式，
  带符号表与度量数据；`rich-text/` 是富文本对象。

### mcclim/ McCLIM，收编

CLIM II 的一个实现，本地维护成单后端 fork，只留 CLIM 核心与 SDL2 后端。它提供
编辑器用到的全部窗口、绘图、字体、事件与 presentation 机制，目录里是
`backends/{sdl2,rasterimage,null}`、`silex/`（可移植层与窗口系统）、
`toolkits/clim/`（ESA 用的 toolkit）、`extensions/{fonts,render,layouts,bitmap-formats}`。

本地改动集中在三处。补 SDL2 后端的键盘映射与输入手势，修好软件渲染的局部提交与
擦除坐标，删掉 fork 自带的那个 Climacs 应用，另有主题与字号调整。改动快照在
[documentation/local-changes/mcclim.patch](documentation/local-changes/mcclim.patch)。

### sdl2/ cl-sdl2，收编

SDL 2.0 的 Common Lisp 绑定，McCLIM 的 SDL2 后端通过它调用 C 库。这份是从
Quicklisp 分发的 `cl-sdl2-20231021-git` 复制进来的，没有 git 历史。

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
语言支持经 [eikonal.extensions.asd](eikonal.extensions.asd) 进入，目前该入口是空壳，
Common Lisp 语言支持已从树里删除。加一门语言要写一个模式，三步见
[documentation/local-progress.md](documentation/local-progress.md) 第 4 节。

**四类对象都是 Lisp 对象。** 富文本用缓冲区之外的属性表加行内对象协议实现，
图片直接用 CLIM pattern，公式用 typesetting 的 TeX 盒，它们经 CLIM presentation
呈现，能作为命令的参数被指认。

**布局按行实测。** fundamental 视图记每行自己的宽高，支持一行内多段样式、行内
对象与软换行，光标与命中测试都走同一套几何协议。

**模式是组合。** 一个模式包含命令表、每缓冲区状态、编辑器变量与视图工厂，
用 `M-x Set mode` 切换，状态放在缓冲区上。

## 测试与验证

审计脚本不开窗，结论以 `@@@` 行输出

```sh
cd dev/audits
sbcl --non-interactive --load check-math-forms.lisp
```

九套审计合计 270 项断言，另有 typesetting 自身的 639 项。风格检查

```sh
python3 tools/check-style.py
```

当前的验证状态与已知缺口，包括撤销重做、CJK 字体回退、竖线括号的段间空隙等，
记在 [documentation/local-progress.md](documentation/local-progress.md)。

## 许可

各部件保留自己的许可。编辑器主体与文档是 BSD，见 [LICENSE-BSD](LICENSE-BSD)。
收编的部件里，cl-sdl2 与 typesetting 是 MIT，esclados、cluffer、stealth-mixin
是 BSD 系，McCLIM、text-editing 与 print-items 是 LGPL。详见各目录下的许可文件。