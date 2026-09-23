# climacs-2 本地进度日志

> 最后更新：2026-09-20
> 基线版本：Second-Climacs `6cf7c3d` / McCLIM `9448ae2` / esclados `61e2698`
> 已本地提交（未 push）：Second-Climacs `cf29b91` `141b326`；McCLIM `94f1cd1` `38a4d2b`；esclados `d944e88`
> 环境：SBCL 2.6.0.debian，`DISPLAY=:0`（8192x2304，约 175 DPI），McCLIM 的 SDL2 软件渲染后端

## 0. 一句话状态

核心编辑器（纯文本、语言中立）在本地 McCLIM fork 上**已经可用**：能构建、能开窗、能打字、光标位置正确、按键不重复不错位、按键重绘不再是整屏。
Common Lisp 语言支持（分析器、CL 视图、缩进）后来整体从树里**删掉**了（2026-09-23），
「Lisp 编辑」那一摊随之作废；扩展入口 `eikonal.extensions` 保留为空壳，以后加回语言
支持时从那里进。

## 1. 目标与边界

- 目标：在本地 McCLIM（SDL2 fork）上把 Second Climacs 跑成"真的能编辑东西"的编辑器。
- 架构决定（2026-09-20）：**核心语言中立**。核心不加载任何语法分析器；每种语言（包括 Common Lisp）都是平权的扩展，通过统一入口进入。
  理由：Lisp 专属代码此前被核心依赖，导致"核心必须带着一个半成品 Lisp 实现"；而 Lisp 编辑能力实际并未完成，反而拖住了核心。

## 2. 当前验证到的状态

| 能力 | 状态 | 证据 |
|---|---|---|
| 核心构建 + 加载 | ✅ `=== BUILD-OK ===` / `=== CORE-IS-LANGUAGE-NEUTRAL ===` | `Second-Climacs/run.sh` |
| 扩展可选加载 | ✅ `=== EXTENSIONS-LOADED ===` | `EIKONAL_EXTENSIONS=1 ./run.sh` |
| 核心不含 Lisp 分析器 | ✅ 语言支持已整体从树里删掉（见 §0） | 本次核对 |
| 扩展进入后可用 | ✅ 解析 367 行真实 .lisp：4093 wad，与拆分前一致 | 同上 |
| 开窗 + 渲染 | ✅ SDL2 窗口出现，文字/光标正常 | `Second-Climacs/dev/diagnostics/climacs2.log` |
| 输入正确性 | ✅ 编辑键（Return/Backspace/Tab）、Shift 字符、字符不重复、`C-Space` | `Second-Climacs/dev/diagnostics/*.log` |
| 光标几何 | ✅ 列位置按实际字宽、光标块高度按 ascent/descent | 代码注释 + `repro.log` |
| 按键重绘性能 | ✅ 纯文本视图按行指纹局部重绘；SDL2 只提交变更矩形 | `view/fundamental/view.lisp` 注释中的实测数字 |
| 不等宽 / 不等高文本 | ✅ fundamental 视图按行实测宽高、每行一个 text style、列→x 实测、命中测试/滚动走布局协议（8 项断言 + 真实窗口各一次） | `Second-Climacs/dev/audits/check-variable-text-layout.lisp`、`Second-Climacs/dev/repl/check-live-layout.lisp`；见 §6.3 |
| 富文本（一行内混排 + 行内对象） | ✅ decorations 属性 span + segment 布局 + 行内对象协议（图片/公式的机制）；10 项断言全过，真实窗口验证 | `Second-Climacs/dev/audits/check-rich-text.lisp`、`Second-Climacs/dev/repl/check-live-rich-text.lisp`；见 §6.4 与 `documentation/rich-text.md` |
| 常驻 REPL 调试通道 | ✅ 从新目录 `Second-Climacs/dev/repl/` 起停、收发正常（`(+ 1 2)` → `3`） | 本次验证 |

## 3. 三个仓库的本地改动

### 3.1 Second-Climacs（工作区 13 个文件修改 + 3 个新增）

构建与外观：

| 文件 | 改动 |
|---|---|
| `code/gui/mcclim-esa/base/text-pane.lisp` | 新增唯一字号开关 `*font-size*`（=26，按设备像素；此显示器 ~175 DPI） |
| `code/gui/mcclim-esa/gui.lisp` | 窗口 1600x1300；状态栏/迷你缓冲高度由字号推导；scratch buffer 改用 `fundamental-syntax:view`；scroller 给具体高度（SDL2 后端把 `+FILL+` 当 10^18 像素，`MAKE-IMAGE` 会拒） |
| `code/gui/mcclim-esa/view/fundamental/view.lisp` | 光标块用 ascent/descent；列→x 用实际绘制宽度；新增**行指纹增量重绘**（`replay-output-record` 只重画指纹变化的行） |
| `code/gui/mcclim-esa/view/fundamental/packages.lisp` | 导出 `display-lines`（CLIM 原生增量重绘路径，尚未接线，见 §6） |
| `code/gui/mcclim-esa/view/common-lisp/drawing-utilities.lisp` | 字符宽度改用 `stream-string-width "M"`（`stream-character-width` / `text-style-width` 都会四舍五入，导致每列漂移 1px） |

输入与命令：

| 文件 | 改动 |
|---|---|
| `code/gui/mcclim-esa/base/motion-table.lisp` | `C-Space` 绑成 `(:space :control)`（带命令修饰键时 SDL2 不发 text input，事件只有键名 `:SPACE`）；两处 lambda list 默认值 `buffer` → `'buffer` |
| `code/gui/mcclim-esa/base/debug-table.lisp` | 移除 `com-print-expression-tree`：它走 `edit.exp` 表达式树，而该协议的唯一实现属于 Common Lisp 扩展，放在核心里既不可用又逼核心依赖 `utilities.print-tree` |

扩展拆分（2026-09-20）：

| 文件 | 改动 |
|---|---|
| `code/gui/mcclim-esa/second-climacs-clim.asd` | 核心去掉 `second-climacs-clim-common-lisp-view` 依赖 |
| `code/gui/mcclim-esa/base/second-climacs-clim-base.asd` | 去掉 `second-climacs-syntax-common-lisp` 依赖 |
| `code/gui/mcclim-esa/base/packages.lisp` | 删掉无人使用的 `#:cl-syntax`、`#:ip` 两个 nickname，并注明"这里只准出现语言中立的系统" |
| `code/gui/mcclim-esa/view/common-lisp/common-lisp-command-table.lisp` | 接收从核心迁来的 `com-print-expression-tree` |
| `code/gui/mcclim-esa/view/common-lisp/packages.lisp` | 加 `#:edit.exp` nickname |
| `code/gui/mcclim-esa/view/common-lisp/second-climacs-clim-common-lisp-view.asd` | 显式声明它自己需要的 `utilities.print-tree` |

新增文件（未纳入 git）：

| 文件 | 作用 |
|---|---|
| `second-climacs-extensions.asd` | **扩展唯一入口**，含"新增一种语言的三步"约定 |
| `run.sh` / `run.lisp` | 构建入口：默认只建核心并断言 `CORE-IS-LANGUAGE-NEUTRAL`；`EIKONAL_EXTENSIONS=1` 才加载扩展；`EIKONAL_RUN=1` 开窗 |
| `documentation/local-progress.md` | 本文件 |
| `documentation/local-changes/*.patch` | 三个仓库本地改动的快照（见 §3.4） |

### 3.2 McCLIM（本地 fork：14 个提交 + 工作区 14 处改动）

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
| `Applications/Climacs/*`（10 个文件，删除） | 删掉 McCLIM 自带的（第一代）Climacs 应用 | 与 Second Climacs 重名，容易混淆；它也不在本地的运行路径上 |

### 3.3 esclados（工作区 3 个文件）

| 文件 | 改动 |
|---|---|
| `command-table-manipulation/command-table-manipulation.lisp` | `:escape` → `#\escape`（McCLIM 只接受字符，关键字会被 `ADD-KEYSTROKE-TO-COMMAND-TABLE` 拒） |
| `event-handling/event-handling.lisp` | `convert-to-gesture` 增加键名→字符回退（`*key-name->character*` 的第二份，供 esclados 自己的输入层用）；`:space` 故意不在表里 |
| `minibuffer/minibuffer-pane.lisp` | `compose-space` 不再硬编码 100px，改为尊重 pane 的 `:height`（否则迷你缓冲下方永远空一条） |

### 3.4 提交与改动快照

三个仓库的这组改动都已在**本地提交**（没有 push，远端未变）：

| 仓库 | 提交 | 主题 |
|---|---|---|
| Second-Climacs | `cf29b91` | GUI: make typing, the cursor and redraw correct at a usable font size |
| Second-Climacs | `141b326` | Make the core language-neutral and let Common Lisp enter as an extension |
| McCLIM | `94f1cd1` | Remove the bundled Climacs application |
| McCLIM | `38a4d2b` | Fix typing, input gestures and software rendering for the SDL2 port |
| esclados | `d944e88` | Adapt to the SDL2 input layer and let the minibuffer honour :HEIGHT |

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
**注意**：这些 patch 只含已跟踪文件的改动；Second-Climacs 的 `run.sh`、`run.lisp`、
`second-climacs-extensions.asd` 是本仓库后续那个提交里的新增文件，不在 patch 里。

其他工作区里的东西（不属于任何仓库）：`clouseau-stub/`（clouseau 依赖的本地替身）、
`_dsh-fasl/`、`_eikonal-fasl/`（编译缓存）、`Second-Climacs/dev/`（调试外围，见其 README）。

## 4. 扩展机制：以后怎么加一门语言

核心**没有**视图注册表：它只装 fundamental 视图与语言中立的命令表，应用开缓冲区时
直接实例化 fundamental 视图。加一门语言 = 两步：

1. 写一个独立 ASDF 系统（放 `code/` 下），只依赖核心 base，不要依赖应用系统；
   语言自己的视图类随这个系统一起带进来。
2. 把它写进 `eikonal.extensions.asd` 的 `:depends-on`。

Common Lisp 原来走的就是这条路（分析器在 `eikonal.syntax.common.lisp`，GUI 侧是
`eikonal.clim.common.lisp.view`），**没有任何特殊待遇**；这套东西后来整体从树里
删掉了（见 §0），所以扩展入口现在是空的 —— 加回语言支持时就按上面两步走。

## 5. 怎么构建 / 运行 / 调试

```sh
# 核心：构建 + 加载校验（不开窗）
cd eikonal && ./run.sh

# 核心 + 扩展（扩展入口目前是空壳，等于只多加载 eikonal.extensions 本身）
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
cd ../Second-Climacs/dev/audits
sbcl --non-interactive --load check-extensions.lisp
```

所有脚本都自己做 ASDF 重定向（fasl 进 `_eikonal-fasl/`），因为沙箱不允许写
`~/.cache/common-lisp`。

## 6. 已知缺口

### 6.1 通用（与语言无关）

- **`C-x C-s` 实际上拒绝保存**：`esclados/buffer/buffer.lisp` 里 `%needs-saving` 初值为 nil，
  而置脏的那行在 `code/gui/mcclim-esa/base/insert-table.lisp:10` 被注释掉了
  （`TODO too annoying for testing`）。`com-save-buffer` 因此总走 "No changes need to be saved"
  分支，**不写文件**；退出时的 "Save buffer?" 也不会问。目前只能靠 `C-x C-w` 落盘。
- 没有撤销/重做：`text.editing` 与 `cluffer` 里都没有 undo 机制。
- 没有 buffer 切换（无 `C-x b`）、没有分窗，frame 只持有一个窗口。
- 没有 query-replace / 正则搜索（只有字面量增量搜索 `C-s`/`C-r`）。
- CLIM 原生增量重绘（`display-lines` + `updating-output`）已写好但未接线：
  `gui.lisp` 保持 `:display-time nil` 且关掉 output recording，实际生效的是
  `view/fundamental/view.lisp` 里的行指纹方案（该文件 `gui.lisp:66-77` 有 NOTE 说明还差哪两件事）。

### 6.2 Lisp 编辑（等扩展阶段）

- **自动缩进没有生效**：`second-climacs-syntax-common-lisp-indentation`（41 文件 ≈1900 行）
  没有出现在任何 `:depends-on` 里；GUI 的 `indentation.lisp` 被 `#+(or)` 排除；
  唯一的调用点 `drawing-wads.lisp:16` 也是 `#+(or)`。
  实测：加载它之后重新分析 367 行文件，**4093 个 wad 里缩进有值的 = 0**，`indent-line` 无效果。
- **求值/编译是空壳**：`second-climacs-buffer-compilation` 全部源码只有一个 10 行的
  `packages.lisp`，而且加载会失败（`Component "common-boot" not found`）。
- 没有 `comment`/`uncomment` 命令（`text.editing` 已实现这两个操作，只是没暴露成命令，故没有 `M-;`）。
- 拼写检查默认作用于**符号**：`incrementalist/code/text.lisp` 的 `make-text-wads` 硬编码
  `checkp = t`。实测一份 367 行 Lisp 文件有 **117 个词**被标为拼错（`climacs`、`clim`、`max`…），
  会在 CL 视图里画橙色虚线。
- **CL 视图走的是没优化的重绘路径**：`view/common-lisp/common-lisp-view.lisp:111-122`
  每次仍然 `clear-viewport` + 重渲染所有可见 wad；行指纹优化只在 fundamental 视图里。
- 没有补全 / arglist / `M-.` xref / REPL / SLIME 集成。

### 6.3 文本度量模型：每行实测（2026-09-20 实现，不等宽 / 不等高）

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
  （`base/climacs-clim-view.lisp`，默认方法仍是网格，CL 视图继承它们）。
  `cursor-visibility.lisp` 的 `viewport-area`/`scroll-to` 与 `motion-table.lisp` 的
  指针命令都改走这个协议，不再自己除 `text-style-width/height`。
- **重绘**：`replay-output-record` 用行顶/行高定位、逐行擦除；某行高度变了
  （换字体/字号）会把下面所有行强制重画（`painted-heights` + `repaint-rest`），
  指纹里也带上了该行的 text style。

实测（`Second-Climacs/dev/audits/check-variable-text-layout.lisp`，RasterImage 后端 +
真 TTF，8 项断言全过；行 1 = 40 号 `:fix`，行 2 = 26 号 `:sans-serif`）：

```
行高 = (14.78 32.85 21.35)        行顶 = (0 14.78 47.64)
bounding-rectangle* = 68 x 68.99
比例字体行：列 1 的 x = 16，列 10 的 x = 64（网格假设会是 160）
命中 (5, 行 1 中间) = (1 0)
墨迹 y 跨度：26 号 = 6 px，40 号 = 20 px
```

真实窗口里也验证过（`Second-Climacs/dev/repl/check-live-layout.lisp`）：1600x1300 的
SDL2 窗口里 `view-line-top/height`、`view-layout-height/width`、`position-at-pixel`
都对；把某一行的样式改成 40 号并 `invalidate-layout` 后总高从 151.33 变 167.63，
走一遍真实 `update-view` 重绘没有报错。

仍然缺的：

- **CL 视图还是网格**：`view/common-lisp/drawing-utilities.lisp` 的 `text-position`
  仍是 `column × character-width`，只有 fundamental 视图用了新布局。
- **CJK 仍是方框**：McCLIM 的字体族映射是硬编码的
  （`extensions/fonts/fontconfig.lisp` 的 `default-font/family-map`：只有
  `:fix`/`:serif`/`:sans-serif` × 4 个 face → cl-dejavu 的 DejaVu TTF），
  **没有逐字符字体回退**。实测 `中` 在三种族下宽度恒为 11，位图是一个空心方框
  （.notdef）；显式写 `(make-text-style "AR PL UMing CN" :roman 26)` 直接报错。
- **首次布局要遍历全部行**：`bounding-rectangle*` 需要总高/最宽，所以第一次会把
  每一行量一遍并把它们拉进 analyzer 的 prefix；之后靠缓存。
- 底层字体度量的实测数字（同一份脚本）：`:fix` 是真等宽（26 号下 `M`=`i`=11），
  `:serif`/`:sans-serif` 是比例字体（serif 26：`MMMM`=76、`iiii`=24），加粗会改宽度
  （sans-serif 26：roman `M`=16 / bold `M`=18），行高随字号变（18/26/31 →
  14.78/21.35/25.46）。所以"每行实测"是必须的，而不是可选优化。
- 上游文档在 `sec-internals-common-lisp-mode-indentation.tex` 开头承诺
  "At the end of this chapter, we describe how a buffer ... can be displayed using
  a proportional font"，但该章最后一节是 "Indenting lambda lists"，**那段设计从未写出**。

### 6.4 富文本框架：decorations + 行内对象（2026-09-20 实现）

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
- 验证：`Second-Climacs/dev/audits/check-rich-text.lisp` 11 项断言全过
  （一行 4 段、加粗段 advance 17 vs 默认 8、对象占 1 列 30px、命中左右半、行内对象
  画了 609 个红像素、bounding 92x32.85）；真实窗口里也验证过
  （`Second-Climacs/dev/repl/check-live-rich-text.lisp`）。
- **属性会跟着编辑移动**：`adjust-decorations-for-insertion` / `-deletion`（行内单 item）
  与 `adjust-decorations-for-line-split` / `-join`（换行被插入/删除时，下面所有行一起挪，
  跨断点的 span 连成一段），`com-insert-item` / `com-open-line` / `com-delete` 接线；
  21 项断言全过（`check-decoration-editing.lisp`）。
  未接线：一次删多个 item 的单位（词/句/C-k/区域）与粘贴复制的属性。
- 属性表里 `:text-style` / `:ink` / `:background-ink` 三种都会画（底色先填后写文字）。
- **公式（例子，不是框架的一部分）**：新增扩展 `second-climacs-math`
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

## 7. 下一步（按性价比）

1. 打开 `insert-table.lisp:10` 的置脏（或挂到 text.editing 的修改钩子上）→ `C-x C-s` 立刻可用。
2. 符号不做拼写检查（`checkp` 只对 comment/string 为 t）→ CL 视图不再满屏橙线。
3. 把 fundamental 的行指纹重绘下沉到 CL 视图的 `replay-output-record` → Lisp 视图打字跟上。
4. 在**扩展**里接回缩进：取消三处 `#+(or)`、绑 `Tab`/`C-i`、Return 改成 insert-newline-and-indent。
5. 在**扩展**里加 `M-;`（复用 `text.editing` 的 comment/uncomment）。
6. 撤销（新做，或基于已有的 insertion-stack 做逆操作）；buffer 切换 + 分窗；query-replace。
7. 求值/编译集成（要补 `common-boot`，接 trucler/clostrum 宿主环境）。
8. 文本度量：把 CL 视图从网格搬到布局协议；`CJK` 回退在 McCLIM 侧。
9. 富文本（见 `rich-text.md`）：属性随编辑移动 → decoration 失效粒度 → 软换行 →
   复制粘贴带属性 → `:background-ink` → 公式渲染器（typesetting 盒→CLIM）。

## 8. 变更记录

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
- 顺带两条调试结论（都写进了 `Second-Climacs/dev/README.md`）：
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
  仍然缺：一行内的 run、CL 视图、CJK 字体回退、非文本 item。见 §6.3。

### 2026-09-20（会话 3，续：文本度量审计）

- 实测了「不等宽 / 不等高」能力：布局是固定网格（单一 `character-width` +
  `line-height`），比例字体与混合行高都会让定位失配；CJK 因 McCLIM 只有 DejaVu
  的硬编码族映射而渲染成 .notdef 方框；非字符 item 会在渲染层 `coerce` 报错。
  细节与数字见 §6.3。
- 新增三个审计脚本（`Second-Climacs/dev/audits/`）：`check-font-metrics.lisp`、
  `check-glyph-dump.lisp`、`check-buffer-items.lisp`，都不开窗。

### 2026-09-20（会话 3）

- 整理工作区：调试脚本/日志移入 `Second-Climacs/dev/`（`repl/`、`audits/`、`diagnostics/`，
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

## 9. 文件索引（合并为单仓后的位置）

```
eikonal/                                   编辑器本体（原 Second-Climacs；19 个子项目已并入）
├── run.sh / run.lisp                      构建入口（构建 + 加载校验，可开窗）
├── eikonal.extensions.asd                 扩展唯一入口（目前是空壳：语言支持已删）
├── code/                                  核心与扩展
│   ├── base/ syntax/fundamental/          语言中立的编辑器核心
│   ├── gui/mcclim-esa/                    GUI：窗口、标签栏、分区、视图（fundamental 视图）
│   └── extensions/math/ rich-text/        扩展：公式、富文本（显式加载，不在默认清单）
├── documentation/
│   ├── local-progress.md                  本文件
│   ├── rich-text.md                       富文本架构（decorations / segments / 行内对象 / 图片 / 公式）
│   └── local-changes/*.patch              改动快照
├── dev/                                   调试外围（见其 README.md）
│   ├── repl/                              常驻 REPL 通道与调试工具
│   ├── audits/                            能力/按键/解耦审计脚本与输出
│   ├── snapshots/ tools/                  抓图与探针工具
│   └── *.log *.png                        构建日志与窗口截图
├── mcclim/                                本地 SDL2 fork（原独立 checkout，已并入）
├── esclados/                              本地改动 3 个文件
├── cluffer/ text-editing/ stealth-mixin/ sdl2/    依赖项目
├── typesetting/                           排版库（公式扩展用）
├── utilities/print-items/                 工具库
├── papers/ TeXmacs/                       论文与只读的 TeXmacs 源码参考
└── tools/                                 check-style.py、lowercase-dirs.py 等仓库工具

local-projects/                            （仓库之外）
├── system-index.txt                       外部工具自动生成的 ASDF 系统索引（勿手工维护）
└── _dsh-fasl/ _eikonal-fasl/       编译缓存
```
