# climacs-2 本地进度日志

> 最后更新：2026-09-24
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
presentation 展示；编辑器能力只留打字与光标、命令与键绑定、多窗口/分区/标签栏，
文件读写不做。
Common Lisp 语言支持（分析器、CL 视图、缩进）后来整体从树里**删掉**了（2026-09-23），
「Lisp 编辑」那一摊随之作废；扩展入口 `eikonal.extensions` 保留为空壳，以后加回语言
支持时从那里进。

## 1. 目标与边界

- 目标：在本地 McCLIM（SDL2 fork）上把编辑器跑成"真的能编辑东西"的样子。
- 架构决定（2026-09-20）：**核心语言中立**。核心不加载任何语法分析器；每种语言（包括 Common Lisp）都是平权的扩展，通过统一入口进入。
  理由：Lisp 专属代码此前被核心依赖，导致"核心必须带着一个半成品 Lisp 实现"；而 Lisp 编辑能力实际并未完成，反而拖住了核心。

## 2. 当前验证到的状态

| 能力 | 状态 | 证据 |
|---|---|---|
| 核心构建 + 加载 | ✅ `=== BUILD-OK ===` / `=== CORE-IS-LANGUAGE-NEUTRAL ===` | `./run.sh` |
| 扩展可选加载 | ✅ `=== EXTENSIONS-LOADED ===` | `EIKONAL_EXTENSIONS=1 ./run.sh` |
| 核心不含任何语言扩展 | ✅ 语言支持已整体从树里删掉（见 §0），扩展入口是空壳 | `./run.sh` 的 `CORE-IS-LANGUAGE-NEUTRAL` 断言 |
| 开窗 + 渲染 | ✅ SDL2 窗口出现，文字/光标正常 | `dev/snapshots/` 里的窗口截图 |
| 输入正确性 | ✅ 编辑键（Return/Backspace/Tab）、Shift 字符、字符不重复、`C-Space` | `dev/audits/check-keybindings.lisp` |
| 光标几何 | ✅ 列位置按实际字宽、光标块高度按 ascent/descent | `dev/audits/check-variable-text-layout.lisp` |
| 按键重绘性能 | ✅ 纯文本视图按行指纹局部重绘；SDL2 只提交变更矩形 | `view/fundamental/view.lisp` 注释中的实测数字 |
| 不等宽 / 不等高文本 | ✅ fundamental 视图按行实测宽高、每行一个 text style、列→x 实测、命中测试/滚动走布局协议（8 项断言 + 真实窗口各一次） | `dev/audits/check-variable-text-layout.lisp`、`dev/repl/check-live-layout.lisp`；见 §6.2 |
| 富文本（一行内混排 + 行内对象） | ✅ decorations 属性 span + segment 布局 + 行内对象协议（图片/公式的机制）；断言全过，真实窗口验证 | `dev/audits/check-rich-text.lisp`、`dev/repl/check-live-rich-text.lisp`；见 §6.3 与 `documentation/rich-text.md` |
| 标签栏（浏览器式标签） | ✅ 顶部一行可点标签，当前那个白底凸起；点击 → 窗格 `HANDLE-EVENT` → 切缓冲区，**画面跟着重画**；新建缓冲区名字不重复（`*scratch*`、`*scratch*<2>`…）；20 项断言全过，截图确认 | `dev/repl/test-tabs.lisp`（20/20）、`dev/snapshots/tab-bar.png`；见 §8 2026-09-25 与 2026-09-24 |
| 窗口分区（分/合） | ✅ 左右分、上下分、混合分、收成一块，落点全部正确（两块同 x、同宽、上边 83、下边 1246）；18 项断言全过 | `dev/repl/test-split-layout.lisp`（18/18）；见 §8 2026-09-24 会话 9 |
| 模式（mode） | ✅ 模式 = 命令表 + 每缓冲区状态 + 编辑器变量 + 视图工厂；切模式换视图与命令表，未设模式时老行为逐字节不变；模式状态在缓冲区上（一个缓冲区切模式不动别的）；`M-x Set mode` 作用于当前窗格上显示的缓冲区；66 项断言全过（含真按键） | `dev/repl/test-modes.lisp`（66/66）；见 §4 与 §8 2026-09-24 会话 10 |
| 常驻 REPL 调试通道 | ✅ 从 `dev/repl/` 起停、收发正常（`(+ 1 2)` → `3`） | `dev/repl/` |

## 3. 相对上游的本地改动（精简前的记录）

### 3.1 主体（eikonal）

构建与外观：

| 文件 | 改动 |
|---|---|
| `code/gui/mcclim-esa/base/text-pane.lisp` | 新增唯一字号开关 `*font-size*`（按设备像素；此显示器 ~175 DPI，故 26 看着偏小，现为 34） |
| `code/gui/mcclim-esa/gui.lisp` | 窗口 1600x1300；状态栏/迷你缓冲高度由字号推导；scratch buffer 改用 `fundamental-syntax:view`；scroller 给具体高度（SDL2 后端把 `+FILL+` 当 10^18 像素，`MAKE-IMAGE` 会拒） |
| `code/gui/mcclim-esa/view/fundamental/view.lisp` | 光标块用 ascent/descent；列→x 用实际绘制宽度；新增**行指纹增量重绘**（`replay-output-record` 只重画指纹变化的行） |
| `code/gui/mcclim-esa/view/fundamental/packages.lisp` | 导出 `display-lines`（CLIM 原生增量重绘路径，尚未接线，见 §5） |

输入与命令：

| 文件 | 改动 |
|---|---|
| `code/gui/mcclim-esa/base/motion-table.lisp` | `C-Space` 绑成 `(:space :control)`（带命令修饰键时 SDL2 不发 text input，事件只有键名 `:SPACE`）；两处 lambda list 默认值 `buffer` → `'buffer` |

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
| `Applications/Climacs/*`（10 个文件，删除） | 删掉 McCLIM 自带的（第一代）Climacs 应用 | 与主体重名，容易混淆；它也不在本地的运行路径上 |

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
**注意**：这些 patch 只含已跟踪文件的改动；主体的 `run.sh`、`run.lisp`、
`eikonal.extensions.asd` 是后续提交里的新增文件，不在 patch 里。

仓库之外的东西：`_eikonal-fasl/`（编译缓存）与 `system-index.txt`（ASDF 系统索引）。
`clouseau-stub/`（clouseau 依赖的本地替身）已随精简删除。

## 4. 扩展机制：以后怎么加一门语言

核心**没有**视图注册表，也**没有**默认的模式对象：开缓冲区时直接实例化 fundamental 视图，
`buffer-mode` 是 NIL 就等于「fundamental 行为」（命令表 `fundamental-table`、视图纯文本）。
加一门语言 = 写一个**模式**，三步：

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
        :view-maker #'造视图)         ; 可选，一个参数的函数（缓冲区 → 视图）
     ;; 这里给这张表绑按键
     )
   ```
   视图工厂返回 `eikonal.syntax.fundamental:view` 的子类实例（富文本/公式的机制就在那
   个视图上，见 §6.3 与 `documentation/rich-text.md`）。
3. 写进 `eikonal.extensions.asd` 的 `:depends-on`（模式随扩展系统一起加载）。

切模式用 `M-x Set mode`（`com-set-mode`），它会换掉显示这个缓冲区的每个窗格上的视图，
并保持标签表不变。缓冲区局部变量用 `(setf (eikonal.base:editor-variable 缓冲区 名字) 值)`，
查找顺序是**缓冲区 → 模式（沿父链）→ 全局表 → 调用方给的默认值**。

Common Lisp 原来走的是另一条路（分析器在 `eikonal.syntax.common.lisp`，GUI 侧是
`eikonal.clim.common.lisp.view`），**没有任何特殊待遇**；这套东西后来整体从树里
删掉了（见 §0），所以扩展入口现在是空的 —— 加回语言支持时就按上面三步走。

**还没做**：minor mode、按文件类型自动选模式（树里没有 `com-find-file`，映射表会没有
调用者）、模式 hook。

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
cd ../audits
sbcl --non-interactive --load check-rich-text-framework.lisp
```

所有脚本都自己做 ASDF 重定向（fasl 进 `_eikonal-fasl/`），因为沙箱不允许写
`~/.cache/common-lisp`。

## 6. 已知缺口

### 6.1 通用（与语言无关）

- 没有撤销/重做：`text.editing` 与 `cluffer` 里都没有 undo 机制。
- 缓冲区切换只有标签栏与「Buffers」菜单两条路，没有 `C-x b` 命令。
- 没有 query-replace / 正则搜索（只有字面量增量搜索 `C-s`/`C-r`）。
- CLIM 原生增量重绘（`display-lines` + `updating-output`）已写好但未接线：
  `gui.lisp` 保持 `:display-time nil` 且关掉 output recording，实际生效的是
  `view/fundamental/view.lisp` 里的行指纹方案（该文件 `gui.lisp:66-77` 有 NOTE 说明还差哪两件事）。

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

仍然缺的：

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

## 7. 下一步（按性价比）

1. 撤销/重做（新做，或基于 `text.editing` 已有的 insertion-stack 做逆操作）。
2. `C-x b` 之类的缓冲区切换命令（标签栏与菜单已能切，缺一个键盘入口）。
3. query-replace 与正则搜索。
4. `CJK` 字体回退（在 McCLIM 侧，见 §6.2）。
5. 富文本（见 `rich-text.md` §7）：多 item 单位与粘贴的属性迁移 → decoration 失效
   粒度 → 折行开关与按显示行移动 → 公式字形保真 / LaTeX 解析。
6. 需要语言支持时，按 §4 的三步把语言作为模式加回来；模式层本身还差的
   （minor mode、按文件类型自动选模式、模式 hook）也记在 §4 末尾。

## 8. 变更记录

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
│   ├── audits/                            能力/按键/布局/富文本审计脚本
│   ├── snapshots/                         真实窗口的截图（PPM 中间产物不入库）
│   ├── tools/                             符号表与字体度量生成、探针
│   └── bootstrap.lisp                     各脚本共用的 ASDF 重定向前置
├── mcclim/                                本地 SDL2 fork（原独立 checkout，已并入）
├── esclados/                              本地改动的 ESA 框架
├── cluffer/ text-editing/ stealth-mixin/ sdl2/    依赖项目
├── typesetting/                           排版库（公式扩展用）
├── utilities/print-items/                 工具库
├── papers/ TeXmacs/                       论文与只读的 TeXmacs 源码参考
└── tools/                                 check-style.py、inventory.py 等仓库工具

local-projects/                            （仓库之外）
├── system-index.txt                       外部工具自动生成的 ASDF 系统索引（勿手工维护）
└── _eikonal-fasl/                         编译缓存
```
