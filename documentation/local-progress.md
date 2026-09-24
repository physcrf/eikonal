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
6. 需要语言支持时，按 §4 的两步把语言作为扩展加回来。

## 8. 变更记录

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
