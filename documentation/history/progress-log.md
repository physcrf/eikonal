# eikonal 本地进度日志（原 climacs-2，归档）

> **归档**：2026-10-25 从 `documentation/local-progress.md` 移到这里。
> 当前状态见 [../status.md](../status.md)，变更摘要见 [../../CHANGELOG.md](../../CHANGELOG.md)。
> 以下保留原文与当时的判断；文档链接按 `documentation/history/` 的相对路径调整过。
>
> 最后更新：2026-10-25
> 基线版本：Second-Climacs `6cf7c3d` / CLIM `9448ae2` / esclados `61e2698`
> 已本地提交（未 push）：Second-Climacs `cf29b91` `141b326`；CLIM `94f1cd1` `38a4d2b`；esclados `d944e88`
> 环境：SBCL 2.6.0.debian，`DISPLAY=:0`（8192x2304，约 175 DPI），CLIM 的 SDL2 软件渲染后端
>
> 2026-09-23 起本树做过一次**大幅精简**：Common Lisp 语言支持与 8 个 vendored 项目
> 已删除，全仓旧名统一为 `eikonal`。下面「当前状态」各节（§0–§7）按精简后的树维护；
> §8 只保留按日期归并的里程碑，逐条变更
> （2026-09-20～10-19，约 200 条）在 git 历史里，检索方式见 §8。
>
> 2026-10-20 起：隔壁 harness（旧称 dsh）的系统名统一为 `eikonal.harness.*`；
> 文中「dsh」是同一个东西的历史叫法。

## 0. 一句话状态

核心编辑器（纯文本、语言中立）在本地 CLIM fork 上**已经可用**：能构建、能开窗、能打字、光标位置正确、按键不重复不错位、按键重绘不再是整屏。
目标收敛为四类对象——**文本、富文本、图片、公式**——都能作为 Lisp 对象经 CLIM
presentation 展示；编辑器能力只留打字与光标、命令与键绑定、多窗口/分区（顶部标签栏已去掉，缓冲区名走 mode line）。
文件读写做了，两种外部表示按后缀分派：纯文本（UTF-8）与 `.eik`（eikonal 文档 —— 一个
**页面**，写成一个可运行的 Lisp 形式，载入它就是跑它，得到页面对象）。
Common Lisp 语言支持（分析器、CL 视图、缩进）后来整体从树里**删掉**了（2026-09-23），
「Lisp 编辑」那一摊随之作废；扩展入口 `eikonal.extensions` 现在是插件清单 + 加载器，语言支持作为插件加。
下一阶段目标（2026-10-23 起）：**document 是唯一的持久 Lisp 对象序列，GUI 是它的投影，
kill-ring 存 document-fragment**。Phase 0–5 的协议、缓冲区后端、kill ring、`.eik`、
renderer、事务/撤销与聊天/帮助的 document view 均已落地；编辑区布局仍按 Cluffer 行，
是过渡。详见 [document-model.md](../document-model.md)，当前实现以代码和审计现跑为准。

## 1. 目标与边界

- 目标：在本地 CLIM（SDL2 fork）上把编辑器跑成"真的能编辑东西"的样子。
- 目标模型（2026-10-23，规划）：document 是唯一内容真相，view 只持有光标/选区/滚动/折叠；
  迁移用适配器，不一次性重写。见 [document-model.md](../document-model.md)。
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

2026-10-25 的状态；每条的证据在 `dev/audits/` 的对应脚本，项数以现跑为准，本文不写死：

- **核心**：`./run.sh` 输出 `BUILD-OK` / `CORE-IS-LANGUAGE-NEUTRAL`；扩展与插件按需加载。
- **编辑**：打字、实心方块光标、方向键（上下按显示行）、软换行、不等宽/不等高布局、
  撤销/重做、kill ring、`C-x b` 切缓冲区、`C-M-O` 开路径、文件读写（`.eik` 可运行）。
- **窗口**：开窗、分区/合窗、窗口位置、info 条、AI 状态栏；标签栏已于 2026-10-09 去掉。
- **对象**：文本 / 富文本 / 图片 / 公式都作为 Lisp 对象经 CLIM presentation 呈现。
- **聊天**：单一转录窗格（Markdown / 代码卡 / 表格 / 用户气泡 / 折叠 / 实时行 / 提问框）、
  输入框、历史、`C-s`/`C-r` 搜索、状态行、打断、harness 后端（minimal/standard）、
  会话落盘与看门狗。
- **插件**：`eikonal-plugin.sexp` 清单、`M-x list-plugins` / `load-plugin` / `unload-plugin`。
- **document 模型**：Phase 0–5 已落地。`eikonal.document` 协议
  （node / position / range / annotation / fragment + `simple-document`）；缓冲区节点
  投影（读 + 写）+ 注解可写（decorations 即注解实现）；kill ring 存 fragment（带原缓冲区/
  模式/位置的来源，`C-c C-y` 查看并跳回），公式/图片/富文本跨缓冲区粘贴；`.eik` 从
  document 的节点 + 注解序列化；`render-node` /
  `node-metrics` 注册表与 `DRAW-DOCUMENT`，编辑区与 document 视图共用文本/对象绘制；
  只读 document 窗口（`M-x show-document-window`，同一源复用）；插件列表、帮助与聊天
  默认 document view（聊天显示复用上一版富文本排版，`C-c C-d` 切分页视图）；`SIMPLE-DOCUMENT` 与缓冲区的命令级事务、document 级撤销/重做；
  聊天消息有 message-node、整个会话能投影成 simple-document。聊天/帮助与编辑区写路径见
  `documentation/document-model.md` §6；编辑区布局仍按 Cluffer 行，是过渡。
- **审计**：`dev/audits/` 62 个 `check-*.lisp`；真窗口探针/演示在 `dev/repl/`。

逐条的时间、根因与当时的验证数字在 §8 的里程碑与 git 历史里；能力细节见
`documentation/` 下各主题文档。

## 3. 相对上游的本地改动（精简前的记录）

2026-09 收编时对 Second-Climacs/CLIM/esclados 的逐文件改动与 diff 快照已完成使命：
CLIM 已移出为独立仓，esclados 随本仓走。逐条记录与 `.patch` 在 git 历史里
（`git log -p -- documentation/history/progress-log.md`），本文件不再维护。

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
4. 声明**插件清单**（这样 `M-x`/审计/用户都能枚举到它）。内置插件放
   `code/extensions/<名字>/`，用户插件放 `~/.eikonal.d/plugins/<名字>/`，目录里放
   `eikonal-plugin.sexp` 和自己的 `.asd`：
   ```lisp
   (:name "mylang"
    :version "0.1.0"
    :api-version 2
    :description "…"
    :systems ("eikonal.mylang")
    :provides (:modes ("mylang-mode")
               :file-types ("foo" "bar")))
   ```
   管理器扫描清单时只登记 `:declared`，不加载代码；
   `(eikonal.extensions:load-plugin "mylang")` 才按 `:systems` 走 ASDF，并在加载后跑
   插件登记的初始化函数。清单只登记元数据，实际模式/文件类型仍由代码里的
   `DEFINE-MODE` / `DEFINE-FILE-TYPE` 登记。加载后可以
   `DISABLE-EXTENSION` / `ENABLE-EXTENSION` / `UNLOAD-EXTENSION`：卸载会摘掉模式、
   文件类型、钩子；ASDF 没有 unload，代码仍在镜像里，命令/键绑定清理是 Phase 2，
   真正干净的卸载仍是重启。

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
（ASDF 没有 unload）、插件间依赖/版本、插件设置、命令/键绑定清理、本地安装/锁文件。
清单自动扫描已经做了（`code/plugin-manager/manifest.lisp` + `registry.lisp`），但没有
包管理器/网络索引。

document 模型落地后（[document-model.md](../document-model.md)），语言插件除了模式/文件类型，
还可以注册节点类型、annotation 与 renderer；当前仍以 text + annotation 为主，不要求插件
提前改成节点树。

模式系统的目标设计（类/实例分离、每缓冲区状态、确定的组合顺序、自省）见
[`mode-system.md`](../mode-system.md)；上面这四步是**现状**，那份文档描述的是**下一步**。

## 5. 怎么构建 / 运行 / 调试

构建、开窗、插件与聊天后端的开关见 [README](../../README.md) 的「快速开始」与
`run.sh` 顶部；审计脚本各自 `load ../bootstrap.lisp`，把 fasl 重定向到 `_eikonal-fasl/`。
常驻 REPL 通道（沙箱里没有 TTY，走命名管道）：

```sh
cd dev/repl && ./eikonal-repl-up.sh
echo '(start-eikonal)' | ./repl-send.sh _eikonal-repl.fifo _eikonal-repl.out
./repl-eval.sh eikonal-tools.lisp
echo '(sb-ext:exit)' | ./repl-send.sh _eikonal-repl.fifo _eikonal-repl.out
```

## 6. 已知缺口

> 这一节按日期记录实现与当时认识；与 §2 当前状态冲突时，以 §2 和代码为准。

### 6.1 通用（与语言无关）

- query-replace / 正则搜索已接（字面量 `M-r`、正则 `M-q`），另有字面量增量搜索
  `C-s`/`C-r`。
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
  项数以 `check-decoration-editing.lisp` 现跑为准。
  已接线：单 item、字符串/多行插入与删除、粘贴复制都走同一组映射。
- 属性表里 `:text-style` / `:ink` / `:background-ink` 三种都会画（底色先填后写文字）。
- **公式（例子，不是框架的一部分）**：扩展 `eikonal.math`
  （`code/extensions/math/`，核心不依赖它），
  把 `typesetting` 的 TeX 盒变成行内对象 —— 度量用盒的 width/height/depth，
  绘制用 CLIM 遍历盒树；10 项断言全过（`check-formula-inline.lisp`）：
  x² 占 20.4×17.3 像素、分数有 13.7 像素 depth 把行撑到 35.86、命中落在公式列、
  公式盒内有墨迹。字形来自系统字体（版面是 TeX 的，字形不是 CM），cmex 尺寸变体和
  LaTeX 解析按 2026-10-25 的决定留作扩展，不进核心。
- **P3 第一步：公式结构编辑模型（2026-10-25）**：公式表达式按参数路径定位
  （`NIL` 根、`(0)` 第一个参数），支持路径取值/替换/插入/删除、父/子/兄弟导航；
  `C-c C-e` 进入结构模式，`C-c C-q` 退出，`C-c C-n/p/u/f/l/r/i/k` 做导航和结构编辑。
  formula 对象新增 `formula-editor-active-p` / `formula-editor-path` 并画蓝色焦点框；
  `C-c C-/` / `C-c C-^` / `C-c C-_` / `C-c C-s` 把当前子式包成分数/上标/下标/根号；
  `C-c C-t` 在当前位置输入单字母变量、整数或文本。formula 会画结构光标：
  分数分子/分母、上下标、list 参数、fence 内容、根号内容和矩阵单元格已用
  真实盒位置。分数/上下标参数留空会生成 `(empty)` 可见空槽并聚焦。
  审计 `check-formula-structure` 39 项。
- **公式的 built-in 构造 API（2026-10-25）**：不移植 LaTeX 命令，直接在
  `eikonal.math` 加 Lisp 形式——`(text "if")`、`(upright "d")`、
  `(operator "argmax" x)`、`(operator-limits "argmax" l u body)`、
  `(fence :paren x)`（`:bracket`/`:brace`/`:angle`/`:bar`/`:double-bar`/
  `:floor`/`:ceil`）、`(spacing :thin)`（`:medium`/`:thick`/`:negative-thin`/
  `:quad`/`:qquad`）、`(above top x)` / `(below bottom x)`。每个形式另有同名
  构造函数，返回同样的数据，程序可以不用 backquote 直接拼公式；
  `(fence :paren (matrix ...))` 就是带括号矩阵，不另造 `pmatrix` 命令。
  `pmatrix`/`bmatrix`/`vmatrix`、`overset`/`underset`/`stackrel` 是普通函数。
  `array` 用 `(:left :center :right)` 列对齐；`grid`/`cases`/`aligned` 是函数。
  `fence` 负责左右定界符，`(mid :bar)` 在内容里放中间定界符，统一按整个
  left/right 组的高度增长。`above`/`below` 改成独立的 `:stack` noad，不再借用
  operator 的间距类。`make-math-formula` 新增 `:style :inline` / `:display`。
  `(neg x)` 用独立 `:neg` noad 叠印斜线；`left`/`right` 提供显式两侧定界符；`lsub`/`lsup` 用左侧脚本 noad，`lprime`/`rprime` 在它上面做撇号。`boxed` 用规则框；`cancel` 用专用 `:cancel` 对角线。`(not x)` 对 `=`/`in`/`<`/`>`/`<=`/`>=` 映射到现成否定关系，其余退回 `neg` 叠印。`wide`/`wide*` 可用 accent 名或任意符号名，经 `:wide-char` 横向缩放；bar/underbar/brace 走既有节点。`lscripts` 支持左右脚本同时挂在一个 base 上。`overline`/`underline` 是 over/under 的函数别名，`pmod` 用 text+fence+spacing 组合。`overbrace`/`underbrace` 用 cmex 的横向花括号片段拼装，`style` 用局部 `:styled` noad 切换 text/display/script 风格，`color` 用 `:color` noad 给子树挂局部 ink，绘制层按盒子的 ink 切换。`with` 把 `:color`/`:style` 属性组合到局部子树。审计 `check-math-forms` 203 项。
- **软换行**：一行比窗格宽时折成多个显示行（`row`），按视口宽度折、优先在空白处断、
  超宽 item 独占一行；光标/命中先定行再定列（协议新增 `VIEW-POSITION-PIXELS`），
  行高是各行之和、layout 宽度不再超过窗格（横向滚动条因此没用了）。12 项断言全过
  （`check-soft-wrap.lisp`），真实窗口 1600px 里 281 个字符折成 3 行
  （wrap 宽度 1588，行宽 1568/1568/1360，行高 90.8）。
  折行宽度是**视图属性**（`view-wrap-width`），由 `update-view` 在重绘时从 pane 视口取，
  所以命令线程不会去读 pane（读 pane 会在 SDL2 后端上撞线程问题，见下）。
- 还没做：decoration 变化的失效粒度偏粗（整屏重画）、折行的开关/边距、公式字形保真/
  LaTeX 解析（按 2026-10-25 的决定留作扩展）、CJK 回退。详见 `rich-text.md` §6。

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
2026-10-22 已换成 AI 状态栏，2026-10-25 又删掉了菜单表/刷新代码，现在没有可点的菜单。

**验证**：

| 验的是什么 | 怎么验 | 结果 |
|---|---|---|
| 引擎、分组、装饰、行号回归、modified、上限、绑定 | `dev/audits/check-undo.lisp` | 63 项断言全过 |
| 真窗口里按 `C-_`/`C-?`、打字合并、换行断开 | `dev/repl/check-live-undo.lisp`（常驻 REPL） | 15 项全过 |

**仍然缺的**：

- **历史有总组数上限**：`+UNDO-HISTORY-LIMIT+`（默认 1000 组，2026-10-23 加）超出丢最旧
  的组；一组里的条目上限仍由 `+UNDO-AMALGAMATION-LIMIT+` 管，所以不会把「打了一个词」
  拆开。按组丢而不是按字节丢：组就是用户按一次 `C-_` 的单位，丢整组比丢半组好解释。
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
  `show-buffer` 每次显示都往里挪一条，`other-buffer` 取第一个不是当前那块、又还在 `frame:buffers`
  里的。于是连按两次 `C-x b` 在最常用的两块之间来回跳。
- **TAB 补全**：候选是全部缓冲区的名字（聊天输入框那块不算）。规则在 `chat.lisp` 的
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

- TAB 仍只补到最长公共前缀；`C-n` / `C-p` 已在候选之间循环（2026-10-23 加，见 §6.7），
  但没有模糊/子串匹配（`C-x b` 那一套 ido/helm 式即时收窄没有）。
- 没有「最近用过的名字」的输入历史（迷你缓冲里按 `M-p` 之类翻上一次输入的东西）。
- 名字是唯一标识：两块缓冲区不能同名（`unique-buffer-name` 自动加后缀），所以没有
  Emacs 那种「同名不同文件」的区分问题。
- 标签切换仍然只有 `C-TAB` / `C-M-N` / `C-x b` 与点标签这几条；没有 `C-x C-b` 那样的
  缓冲区列表。

### 6.7 补全（2026-10-23，M1–M4 的前四步）

**分层**（照着 Emacs 的 CAPF 形状 + Lem 的会话工程，UI 自己画）：

- **provider / 匹配** 在 `code/base/completion.lisp`（`eikonal.base`）：`completion-spec`
  是「区间 + 候选 + kind/说明/exit」；`completion-functions` 是编辑器变量，值是
  `(lambda (buffer point) spec-or-nil)` 的列表，第一个给出合法 spec 的赢。位置是不可变的
  `completion-position (line column)`，v1 只支持单行区间。候选源可以是字符串列表，也可以
  是 `(lambda (prefix) ...)`；` :ASYNC T` 时是 `(lambda (prefix then) ...)`，结果可以由
  另一个线程通过 `then` 交回来。
- **会话 / 命令** 在 `code/gui/clim-esa/completion.lisp`：`completion-session` 挂在 frame
  上（buffer、pane、锚点、候选、选中、滚动）。会话活着时
  `frame:find-applicable-command-table` 返回 `completion-table`（继承
  `fundamental-table`，所以打字/退格照旧），不用临时 minor mode 污染模式行。
- **浮层** 在 `code/gui/clim-esa/view/fundamental/view.lisp` 的
  `draw-completion-overlay`：按光标所在行的像素几何画在光标下面（下面放不下就翻到上面），
  不占布局、不开新窗格。会话每次变化只在命令末尾 `REDISPLAY-FRAME-PANE :FORCE-P T` 一次
  —— 命令中途直接重画会按「视口还没挪到光标」的坐标画一版，滚动后留下两份。

**按键**：

| 场景 | 键 | 行为 |
|---|---|---|
| 缓冲区 | `C-M-i` / `M-TAB` | 开始补全；再按在候选间循环 |
| 会话 | `C-n` / `C-p` / `M-n` / `M-p` | 上下选 |
| 会话 | `RET` | 接受并跑 spec 的 `:exit` |
| 会话 | `TAB` | 补公共前缀；没得补就下一个 |
| 会话 | `ESC` | 取消（已插入的文本留着） |
| 会话 | `C-g` | abort 钩子收掉会话 |
| 迷你缓冲 | `TAB` | 补到最长公共前缀 |
| 迷你缓冲 | `C-n` / `C-p` | 在候选之间循环 |

**源**（按落地顺序）：

1. **当前缓冲区的词**（dabbrev 式，上下各扫 256 行）；`al|pha` 这种词中间也把区间扫到
   词尾，替换的是整个旧词。
2. **文件路径**：光标前的 token 里有 `/` 才出手，候选是从 token 起点开始的整段路径，
   目录、普通文件都列；相对路径按进程当前目录（和 `C-x C-f` 一致）。
3. 迷你缓冲的 **缓冲区名 / 命令名 / 参数候选** 仍走 `read-minibuffer-line` 的
   `:completions`；这一轮给它加了 `C-n`/`C-p` 循环（`gesture-control-key-p` + 同一批候选
   不重新做前缀匹配），TAB 的前缀匹配与公共前缀也改成调用 BASE 的同一套函数。
4. 语言符号 / LSP 还没接：本树核心里没有语言模式，等模式回来再挂 `completion-functions`。

**匹配风格**（M4 的同步部分）：编辑器变量 `completion-styles`，默认 `(:prefix)`，可以设
`(:prefix :substring)` / `(:flex)`；smart case（前缀里有大写就区分大小写）。`completion-rank`
按「完全相等 → 前缀 → 子串 → fuzzy」排，同档按长度、再按字典序，候选不会跳。

**异步源**：spec 标 `:ASYNC T` 时，`collection` 是 `(lambda (prefix then) ...)`；会话先挂
`pending`（浮层画一行「…」），provider 在任意线程调 `then`，GUI 用
`EXECUTE-FRAME-COMMAND` 把 `COM-COMPLETION-DELIVER` 投回 frame 线程。每轮请求有递增
token，旧结果回来时会话已经取消/换前缀/换缓冲区 → token 或 `COMPLETION-SESSION-ACTIVE-P`
对不上，直接丢。手动异步补全**先不插字**，等候选回来再选。

**自动触发**：minor mode `completion-mode`（默认**关**，`M-x toggle-minor-mode` 选
"completion" 打开）。打完一个词字符、前缀至少 2 个、光标在词尾时自动摆出候选框，但
**不往缓冲区里插任何字**；C-n/TAB/RET 才选中。词中间、只读缓冲区、输入法组合中不触发。

**验证**：

- `dev/audits/check-completion.lisp`：56 项（匹配风格、公共前缀、provider 选择、同步/
  异步 request、单词源、路径源、替换、装饰、只读、撤销）。
- `dev/repl/check-live-completion.lisp`（离屏 SDL）：30 项（C-M-i、循环、C-n/C-p/RET/ESC、
  打字收窄、TAB、C-g、自动补全、异步 pending/投递/取消后丢过期结果、编辑区）。
- 渲染证据：`dev/snapshots/completion-m2.png`。

**仍然缺的**（按优先级）：

- **LSP 客户端**：异步协议已经落地（` :ASYNC T` + `completion-request-candidates` +
  `COM-COMPLETION-DELIVER`；结果回 frame 线程，按 token/buffer/point 丢掉过期结果），但
  还没有真正接一个 LSP 服务器。
- 浮层**鼠标点选**与滚动条；当前只有键盘。
- 浮层重画仍是整块可视区（几十行），可以按矩形收窄。
- 迷你缓冲的**输入历史**（`M-n`/`M-p` 翻上一次输入）与候选列表的独立窗格。
- 迷你缓冲 `C-n`/`C-p` 的键盘路径只在离屏构建里编译过；`C-x b` 那条常驻 REPL 回归
  （`dev/repl/check-live-buffer-switch.lisp`）这一轮没重跑。
- 模式的 `completion-functions` 默认值还没有真实语言模式来用。

### 6.8 复制/粘贴：kill ring 存 document-fragment（2026-10-23；来源 2026-10-25）

**为什么不是每个缓冲区一条**：Emacs 的 kill ring 是**整个编辑器一份** —— 在 A 缓冲区
`C-w` 剪的正文，切到 B 缓冲区能 `C-y` 粘出来。`text.editing` 原本的 `insertion-stack`
挂在 site 上、跟着缓冲区走，正好不是这个语义；所以环放在 `code/base/kill-ring.lisp`，
命令层（`code/gui/clim-esa/base/delete-table.lisp`）负责往里放、往外取。

- **环里是 `document-fragment`**（Phase 1 起）：连续的节点 + 注解 + 纯文本投影，最新的
  在前，`+KILL-RING-MAX+` 默认 60 条，超出挤掉最旧的。`KILL-RING-PUSH` 仍接受字符串
  （聊天面板的 `C-c C-w`、审计、临时调用方），会包成只有文本与换行的片段；纯文本只是
  投影，系统剪贴板读的是它。
- **哪些删除进环**：`C-w`、`C-k`、`M-d`、`M-DEL`、句/段/表达式删除。`C-d`、`Backspace`、
  `M-^`、删尾随空白这类普通删除**不**进环（它们仍走 `text.editing` 的 insertion-stack，
  库自己的行为没改）。取片段的方式变了：**删除之前**按单位算出区间（`deletion-range`：
  区域用 point/mark，其余单位用 `move` 的词法范围；`semi-line` 在行首/行尾按「挪一个
  item」处理换行），`BUFFER-FRAGMENT` 快照节点与注解，然后才 `edit:perform` 删除。
- **连续 kill 接成一条**：`C-k C-k`、`M-d M-d` 用 `FRAGMENT-CONCATENATE` 拼节点，注解
  按节点数平移；向后 kill（`M-DEL`）把新片段放在旧片段**前面**。判断「上一条是不是
  kill」仍用 `base:*last-command*`，界面层在 `execute-frame-command` 结束时更新。
- **`M-w` 每次新开一条**：`text.editing` 的 `new-insertion-stack-entry-p` 对 `copy` 特化
  成永远新开，于是连按两次 `M-w` 不会把两段拼起来；现在复制前取的是片段。
- **`C-y` / `M-y`**：`C-y` 粘环顶并记下范围；`M-y` 只在上一条命令是 `C-y`/`M-y`、且还在
  同一个缓冲区时工作 —— 它删掉上一次粘的那段、换成环里下一条，到最旧就停住。插入统一走
  `BASE:INSERT-FRAGMENT`：文本逐字变成字符、换行变 `#\Newline`、行内对象还是那个对象；
  注解按片段坐标换算成缓冲区 (行,列) 落成 decorations。
- **对象与富文本**：公式/图片这类不可变对象共享；富文本的 `:PRESENTATION` 在粘贴时用
  `DOCUMENT-DECORATION-OBJECT` 以**片段正文**重造一个对象，不跟源共享（否则改一边、
  另一边对象的 TEXT 就旧了）。只含对象、纯文本为空串的片段仍然进环、也粘得出来。
- **来源（2026-10-25）**：从缓冲区 kill 时 `KILL-FRAGMENT` 生成 `KILL-RING-ORIGIN` ——
  源缓冲区对象、当时的模式名、行/列、文件路径和 document 位置 —— 随片段存进
  `document-fragment-origins`；连续 kill 的来源按片段顺序合并。`C-c C-y` 打开 kill-ring
  查看器（document 窗口）：每条列出片段预览与来源，来源行是链接，点一下经
  `OPEN-KILL-RING-ORIGIN` 跳回原缓冲区/模式/位置；缓冲区已关但有路径时重新打开。
  字符串调用（聊天 `C-c C-w` 等）没有来源，查看器显示「无来源」。来源只活在当前进程，
  不写 `.eik`、不随环持久化。
- **系统剪贴板**：环一变就跑 `KILL-RING-CHANGED-HOOK`（参数是环顶的纯文本投影），GUI
  挂的回调把它发布到 `:CLIPBOARD`（`publish-selection`，只有 SDL2 后端有真剪贴板）。
  没有窗口时跳过；发布失败只吞错误，不让 `C-w` 在编辑器里失败。聊天窗格 `C-c C-w`
  复制的正文也进同一个环，所以随后能在输入框 / 编辑区 `C-y` 粘回去。
- **与撤销的关系**：粘贴/换一条都走原始编辑（`insert-items`、`add-decoration`），所以
  `C-_` 能撤；撤销本身不动环（Emacs 同）。多行粘贴与 `M-y` 换掉一段时的 decorations 走
  `adjust-decorations-for-string-insertion` / `-region-deletion`（前者吃一个「一个 item
  一个字符」的形状串，行内对象占一列）。

**按键**：`C-w` 剪切、`M-w` 复制、`C-y` 粘贴、`M-y` 往回翻。命令是 `com-kill-region`、
`com-copy`、`com-yank`、`com-yank-pop`（都在 `delete-table`，编辑区的 `fundamental-table`
继承它）。

**验证**：`dev/audits/check-kill-ring.lisp` 现跑 75 项全过（原有 66 项：全局环、跨缓冲区、
连续 kill、普通删除不进环、向后 kill 接在前头、`C-M-w` 只吃一条、上限、`M-y` 替换与边界、
假钩子同步、按键、粘贴的撤销、撤销历史总上限、多行 decorations；新增 9 项：来源字段、
来源描述、查看器里的 origin 链接与文本 box、连续 kill 的来源合并）；
`check-document-model`、`check-undo` 仍全过。

**仍然缺的**：

- 没有「从系统剪贴板粘回来」的命令（现在只做了**写**剪贴板那一半）。
- 没有 `yank-handler` / `yank-excluded-properties`：粘贴会把语法/分析器挂在源缓冲区上的
  decorations 一起带过去，也不能按属性规则排除某些 key。
- 环没有持久化，来源也只活在当前进程。
- 跨行的单个注解会落成一条跨行 decoration；粘贴进来的多行 span 内部再编辑的调整以
  document 层当前的 `adjust-decorations-*` 为准（§6.3）。

### 6.9 注解协议与 `.eik` 序列化（2026-10-23，Phase 2）

**注解协议**：`decorations` 现在明确是 `eikonal.document:annotation` 的过渡实现。缓冲区
回答三个泛函数：

- `DOCUMENT-ANNOTATIONS`：每条 decoration 换算成 document position（行,列 → 节点索引 +
  run 内偏移），新的在前；
- `DOCUMENT-ADD-ANNOTATION`：反方向换算，再 `ADD-DECORATION`；越界或不是边界的位置报
  `DOCUMENT-BOUNDARY-ERROR`；
- `DOCUMENT-CLEAR-ANNOTATIONS`：就是 `CLEAR-DECORATIONS`。

当时节点写入仍是只读投影（后来补上了写半边，见 §6.12），注解是第一个可写的半边 ——
这就是 `document-model.md` §2.6 说的「过渡期保留 decorations 的语义，但换成一个协议」。

**`.eik` 从 document 层序列化**：`DOCUMENT-OF-BUFFER` 不再直接扫 Cluffer 的行与装饰，
而是取整块 `DOCUMENT-FRAGMENT`（节点 + 注解），再由 `FRAGMENT-DOCUMENT-ELEMENTS`：

- 文本 run → 字符串，行间断行 → `:LINE`，行内对象（公式/图片）→ 对象本身；
- 带 `:PRESENTATION` 且扩展认领的注解 → 用**当前正文**调
  `DOCUMENT-DECORATION-OBJECT` 合回对象（富文本样式与 `:link` 都在对象属性里）；
- 没有 presentation 的注解是视图状态（语法颜色、诊断），不写进去。

`.eik` 的形式没变（仍是 `(eikonal.base:document 元素…)`），已有文件照常读；变的是它由
哪一层投影出来。纯文本就是退化的 document：只有文本 run 与 `:LINE`。

**验证**：`dev/audits/check-document-eik.lisp` 33 项全过 —— 纯文本退化、富文本样式/链接
往返、公式与图片在元素序列和 item 列上的位置、注解协议可写可清、非文档性注解不进
`.eik`、在富文本中间打字后写的是当前正文、`buffer-modified-p`（存盘后假 / 改动真 /
撤销回假）、真文件 `load-document`；`check-document-model` 扩到 115 项。

**仍然缺的**：

- `.eik` 不写没有 `:PRESENTATION` 的注解；「链接、拼写、诊断」这类纯 span 还没有自己的
  可序列化元素（要么扩展提供一个对象，要么等节点属性）。
- `.eik` 仍是**页面**形式，不是 `simple-document` 本身；两者要到后面的阶段才合一。

### 6.10 节点渲染注册表与 document 绘制（2026-10-23，Phase 3 第一步）

**注册表**在 `code/gui/clim-esa/base/renderer.lisp`（`eikonal.editor.base`）：

- `NODE-METRICS` / `RENDER-NODE`：按节点类型分派，core 提供 text-run、line-break、
  inline-object、block；插件给新节点类加方法。`block` 的 metrics 按行算：行内横排、
  LINE-BREAK 换行、连续换行算空行。
- `RENDER-CONTEXT`：一次绘制的样式/颜色/底色/presentation；节点自己的属性是底，
  上下文（来自注解）覆盖它。
- 编辑区的文本 segment 与行内对象改走**同一组**原语：`RENDER-TEXT` 与
  `RENDER-INLINE-OBJECT`。fundamental view 不再自己写一份「怎么画文本」，只是把
  已量好的 segment 交给它；公式/图片也还是走既有的 INLINE-OBJECT 协议。
- `DRAW-DOCUMENT`：把 document 的节点序列直接画到流上。每行先量（ascent/descent/
  宽），再从 line-top + ascent 画；文本 run 在注解端点处切开，所以一个 run 里可以有
  多段样式。块级节点按自己的 `NODE-METRICS` / `RENDER-NODE` 整块占位（行内横排、
  LINE-BREAK 换行），`DRAW-DOCUMENT` 遇到块先封口当前行再画；给了 `:WIDTH` 就软换行
  （按词断，词比整行宽再按字符断），document 窗口按窗格宽折行。

**没有第二份正文**：`DRAW-DOCUMENT` 每次都通过 `DOCUMENT-NODES` 读节点，不缓存、
不复制；同一个 document 画到两个流上，像素与度量一致，document 的 revision 不变。

**验证**：`dev/audits/check-render-nodes.lisp` 27 项全过 —— text-run 度量与宽度、
两行排版、文本墨迹、注解的 `:INK`/`:BACKGROUND-INK`、节点自带属性、line-break 不占位、
行内对象度量与绘制、block 度量与 `RENDER-NODE`、`DRAW-DOCUMENT` 的块级排版、
软换行（按词/按字符、行宽限制）、同一个 document 画两遍像素一致且不改 document。既有的 rich-text / variable-layout /
soft-wrap / formula-inline / layout-cache 审计也都仍然通过。

**只读 document 窗口**（`code/gui/clim-esa/document-window.lisp`）：

- `M-x show-document-window` 给当前缓冲区开一个独立窗口；源也可以是 `simple-document`。
  窗口里没有正文副本：每次重画都通过 `DOCUMENT-NODES` 现读缓冲区（缓冲区就是同一份
  document 正文）。
- 所以帮助、聊天转录这些缓冲区都能用这个窗口按节点显示；插件列表更是已经默认用
  document 窗口（见下），「第二种 surface」已经真的存在。
- 滚动：`n`/`p`、上下键、`:next`/`:prior` 翻页、`g` 重画、`q` 退出；滚动量是像素偏移，
  夹在 `[0, 内容高 - 窗格高]`。
- 验证：`dev/audits/check-document-window.lisp` 24 项（窗口/窗格接线、源是引用、
  标题、内容高度、滚动与夹取、document 源、builder 源、builder 自动重画、缓冲区源
  编辑后自动跟随、退出）。
- 滚轮也能滚（每格三行左右）；快捷键 `C-c v` 当前缓冲区、`C-c d` 聊天、`C-c h` 帮助。
  窗口在 `enable-frame` 之后起一个 CLIM timer（0.5 秒）。builder 源每拍重画，所以插件
  列表与聊天 document（含 live-answer）会自己更新；缓冲区/document 源只在
  `DOCUMENT-REVISION` 前进时重画，所以编辑区里改字，窗口会自己跟上。

**插件列表已经默认是 document view**：`M-x list-plugins` 不再造 `*Plugins*` 缓冲区，
而是开一个 builder 窗口，每次 `g` 从注册表现建 `simple-document`（表头是加粗的
text-run）。`check-plugins` 里 3 项验它确实是 document、表头带样式、纯文本是投影。

**还没做**：

- fundamental view 的布局仍以 Cluffer 行为单位（segment/row/line-layout）；它共享的
  是绘制原语，不是布局引擎。
- document 窗口的光标、选区、搜索；静态缓冲区源不自动跟随（按 `g` 重画）。builder
  源会周期性重画（插件列表/聊天 document）。软换行已按窗格宽做
  （`DRAW-DOCUMENT :WIDTH`）。
- 聊天面板的 document 折叠/选择还部分建在旧视图坐标上；帮助与聊天默认 document view（聊天显示复用旧富文本排版）。

### 6.11 document 事务与 document 级撤销（2026-10-23，Phase 4）

`code/document/transaction.lisp` + `undo.lisp`：`SIMPLE-DOCUMENT` 的节点事务与撤销，
以及缓冲区上的命令级事务/文档栈（见下面的命令迁移段）。

- **事务**：`WITH-DOCUMENT-TRANSACTION` 把一段编辑变成一个事务；没有显式打开时，
  每条编辑方法自己包一层（`WITH-DOCUMENT-EDIT`），所以一次编辑仍是一条撤销步。
- **记录逆操作**：事务按**节点索引**记下插入的节点、删掉的节点与替换的两侧
  （`DOCUMENT-EDIT`），撤销时倒序应用；不需要整篇快照。
- **一次提交**：一次事务只前进一步 revision、只跑一次监听者；出错时回滚正文与注解、
  revision 不动、监听者不跑、事务不进历史。
- **嵌套**：同一 document 的嵌套事务并进外层（一个撤销步）；跨 document 的嵌套报
  `DOCUMENT-TRANSACTION-ERROR`，免得两份编辑日志交错。
- **撤销/重做**：历史挂在 document 上（`+DOCUMENT-UNDO-LIMIT+` 默认 500），新编辑清掉
  重做栈；撤销/重做各算一次变更（revision + 通知）。
- **注解**：用事务开始时的快照恢复。删除正文时跨过它的 span 已被装饰算术剪掉，反向
  插入文本不会带回来；快照能恢复它，但事务**之后**新加的注解会被一起回退。这是已知
  取舍（注解级历史留给后续）。

**验证**：`dev/audits/check-document-transaction.lisp` 全过 —— 自由编辑 = 一个
撤销步、多编辑合成、嵌套、回滚（正文/注解/revision/监听者/历史）、行内对象身份、
替换、注解与 presentation 恢复、重做栈、空历史、历史上限、跨 document 报错。

**进展（2026-10-23）**：编辑区的**删除、打字、`.eik`/对象插入与补全**都已改走
document 写路径（`COM-DELETE` → `DOCUMENT-DELETE`；`COM-INSERT-ITEM` /
`COM-OPEN-LINE` → `DOCUMENT-INSERT`；`INSERT-CHARACTERS` / `INSERT-DOCUMENT-OBJECT`
（公式、图片、富文本、帮助文本）→ `INSERT-NODES-AT-CURSOR`；补全替换 →
`DOCUMENT-REPLACE`）。装饰平移统一由 document 层做（多 item 单位不再把 span 留在旧
位置；打字和粘贴共用字符串插入映射）。
**还没做**：表达式结构变换/transpose、`extract-as-function`、编辑器工具的**多行**
局部替换仍直接驱动 text.editing；这些旧写路径由命令级事务覆盖，撤销不会漏。

### 6.12 缓冲区成为可写的 document 后端（2026-10-23）

`code/base/document-adapter.lisp` 补上写半边：`DOCUMENT-INSERT` / `DOCUMENT-DELETE` /
`DOCUMENT-REPLACE` 在 `standard-buffer` 上都有方法。

- 节点 → Cluffer item：文本 run 逐字、line-break 是 `#\Newline`（拆行）、inline-object
  是对象本身；插入用 `EDIT:INSERT-ITEMS`，删除用 `EDIT:DELETE`（游标区间，跨行会合行），
  都走与编辑命令相同的原语 —— 分析器、undo 包装、装饰算术照常看到一次普通编辑。
- 位置：插入/删除接受 run 内的偏移（`(节点索引, run 内偏移)`），由
  `DOCUMENT-POSITION-BUFFER-LOCATION` 换成 `(行,列)`；返回的位置是规范化的缝隙
  （行尾写成下一个节点/文档末尾）。
- 装饰：插入走 `ADJUST-DECORATIONS-FOR-STRING-INSERTION`（一个 item 一个字符的形状串），
  删除走 `ADJUST-DECORATIONS-FOR-REGION-DELETION`。
- 只读缓冲区拒绝写入（`CHECK-BUFFER-WRITABLE`）。
- undo：document 写入走 Cluffer 原始编辑，所以编辑器自己的 `C-_` 仍然能撤销
  （`WITH-UNDO-GROUP` 里的一次 document 写入 = 一个撤销步）。

**验证**：`check-document-model` 扩到 167 项 —— 文本/line-break/行内对象插入、跨行
删除、跨两个换行删除、替换、装饰移动、行内对象身份、只读拒绝、Cluffer undo，以及
缓冲区 revision 在普通插入/删除上也会前进。

**命令迁移（2026-10-23）**：`COM-DELETE` 不再调用 `EDIT:PERFORM 'DELETE`，而是先按
单位算出区间（`DELETION-RANGE`），再调 `DELETE-DOCUMENT-RANGE` → `DOCUMENT-DELETE`；
删完把点放回删除起点（向后删除的旧行为）。打字也不再走 `EDIT:PERFORM 'INSERT-ITEM`：
`COM-INSERT-ITEM` 把字符/换行包成节点，经 `INSERT-NODE-AT-POINT` 调 `DOCUMENT-INSERT`，
点落到返回的规范化位置；`C-o` 同理再往回挪一个 item。装饰因此按 document 的字符串
插入映射平移（和粘贴同一条规则）。

粘贴（`INSERT-FRAGMENT`）也改成走 `INSERT-NODES-AT-CURSOR`（片段注解仍落成目标缓冲区的
decoration，rich-text 的 presentation 仍按当前文本重建）；`INSERT-CHARACTERS` 改成先拼
节点（文本 run + line-break，CRLF 算一个），再调 `INSERT-NODES-AT-CURSOR`；公式/图片的 `INSERT-DOCUMENT-OBJECT` 也改成插一个
`inline-object` 节点；富文本、帮助文本、编辑工具的字符串替换因此一起走 document 层。
补全的区间替换改成 `DOCUMENT-REPLACE`（节点 -> item、装饰平移、只读检查在 document
层）。`COM-COPY` 仍走 `EDIT:PERFORM 'COPY`（它只更新 text.editing 自己的
insertion-stack）。大小写变换也改走 `DOCUMENT-REPLACE`：按单位算出区间、取区间文本、
按 Emacs 的 down/up/capital 规则变换、替换回去；因为大小写不改变字符数与换行数，替换
前后把 decoration 列表原样放回（否则整段替换会把跨过它的 span 剪掉）。`ALIGN-CURSORS`
的空格与聊天输入框的整段替换走 `INSERT-NODES-AT-CURSOR`。聊天输入框与帮助/重读文件的整块清空也改成整块 `DOCUMENT-DELETE`
（`ERASE-BUFFER-DOCUMENT`）；`delete-indentation`/删尾随空白/`fixup-whitespace` 与
`yank-pop` 的删除也走 document 层；编辑器工具的单行/对象缓冲区文本替换改成
`DOCUMENT-REPLACE`（多行替换仍保留旧的 deletion + decoration remap）。表达式结构
变换/transpose、`extract-as-function` 与多行替换仍直接驱动 text.editing，表达式单位
也还没有对应的节点区间，继续走旧路径。

**revision**：缓冲区现在有真正的 `DOCUMENT-REVISION`——四个 Cluffer 原语的 `:AROUND`
各 +1（不再是只有整块替换才动的 `CHANGE-GENERATION`），所以视图/缓存可以便宜地问
「内容变了吗」。document 窗口就用它做缓冲区源的自动跟随。

**缓冲区事务/监听者**：`WITH-DOCUMENT-TRANSACTION` 现在在缓冲区上也能用 —— 插入/删除/
替换各记一条按**缓冲区 (行,列)**的逆操作，嵌套并进外层，提交只通知一次
`DOCUMENT-ADD-CHANGE-LISTENER`，出错按逆操作回滚并恢复装饰快照（`DOCUMENT-CHANGE-STATE`
对缓冲区就是 decoration 列表）。普通编辑（没有显式事务）直接通知监听者，不建事务，
所以打字不会为一键一字分配事务对象。

**事务级 document undo/redo**：显式事务提交后进缓冲区的 document 撤销栈，
`DOCUMENT-UNDO`/`REDO` 按逆操作/正向操作重放并恢复装饰快照（插入、删除、替换、行尾
插入都有测试）。**命令级事务**：`execute-frame-command` 给当前缓冲区的每个命令开一个
`CALL-WITH-DOCUMENT-COMMAND-TRANSACTION` —— 命令里的编辑（document 写路径或旧
`TRANSFORM-TABLE` 写路径）在 Cluffer 四个原始操作上记逆操作并进同一个事务；成功提交，
出错也提交已经做的那部分（`COMMIT-ON-ERROR`），不回滚；连续打字合并成一个条目，
直接编辑封口当前打字组。**C-_/重做**先走 `DOCUMENT-UNDO`/`REDO`，没有 document 历史
才回落到 Cluffer（直接编辑、别的缓冲区）。

### 6.13 公共 API v2：document 与渲染器（2026-10-23）

`code/api/packages.lisp` 现在导出 document 模型与渲染器协议，`+PLUGIN-API-VERSION+`
从 1 升到 2（四个内置清单同步；v1 清单仍兼容）。

- 节点/文档：`node`、`text-run`、`line-break`、`inline-object`、构造器、
  `document-insert` / `-delete` / `-replace`、位置/范围/注解/片段、`simple-document`。
- 事务/撤销：`with-document-transaction`、`document-undo` / `-redo` / `-undoable-p` /
  `-redoable-p`（`SIMPLE-DOCUMENT` 与缓冲区都有；缓冲区的事务由命令级事务记录原始编辑）。
- 桥：`buffer-fragment`、`insert-fragment`、`buffer-document-position`、
  `document-position-buffer-location`、`buffer-document-range`。
- 渲染器：`render-context`、`node-metrics`、`render-node`、`draw-document`、
  `render-text`、`render-inline-object`。
- 聊天 document：`message-node`、`make-message-node`、`message-node-message`、
  `chat-session-document`。
- document 窗口：`open-document-window`（缓冲区/document 源，可选 builder）。

`BLOCK` 类没有重新导出（它会与 `CL:BLOCK` 撞名）；block 节点用
`MAKE-NODE-FROM-ELEMENT` 或直接依赖 `eikonal.document`。

**验证**：`check-plugins` 扩到 61 项 —— 四个内置清单要求 API 2、`plugin-api-version`
为 2、20 个公共符号外部可见，以及只用 API 组装/编辑/切片/撤销一个 document。

### 6.14 聊天消息的 document 投影（2026-10-23，Phase 5 第一步）

`code/chat/message-node.lisp`（`eikonal.chat` 现在依赖 `eikonal.document`）：

- **message-node** 是 `BLOCK` 的子类，块类型 `:MESSAGE`。子节点 = 角色行
  （`User` / `Assistant` / `System`）+ 正文按 Markdown 块拆开的 text-run / LINE-BREAK +
  空行；属性带 `:ROLE` / `:KIND` / `:FINAL-P` / `:TIMESTAMP`。
- 消息正文走 `CHAT-MESSAGE-MARKDOWN-BLOCKS`（按消息缓存）：粗体/斜体/代码落成节点属性
  `:BOLD` / `:ITALIC` / `:CODE`，标题整行加粗，列表加 marker，表格按行拼、表头加粗，
  围栏代码用 `:CODE` 的单行 text-run；`NODE-TEXT-STYLE` 再把属性翻成 CLIM 的
  family/face（文档层仍然不认识 CLIM）。
- `NODE-PLAIN-TEXT` 回答**消息原文**（不是「角色行 + 正文」），所以 document 的纯文本
  投影还是对话内容。
- 消息节点现在是完整的 Markdown run 化 + 工具标签；`CHAT-SESSION-DOCUMENT` 每次调用都从会话现取消息（一条消息一个节点），不缓存；
  document 窗口按 `g` 重画就能看到新消息。会话正在流式生成时，`LIVE-REASONING` 与
  `LIVE-ANSWER` 各以一条 `:LIVE T` 的 message-node 追加在末尾（思考在前），落成消息后
  自动消失；非正文种类（reasoning/tool-call/...）的角色行带种类标签，工具消息还带
  工具名与耗时。
- `DRAW-DOCUMENT` 补上块级排版：块先封口当前行，再按 `NODE-METRICS` 整块占位、用
  `RENDER-NODE` 画，最后推进 line-top。块内部的行内横排 / LINE-BREAK / 空行由块自己的
  metrics/render 做，所以 message-node 不需要任何专用渲染代码。
- `M-x show-chat-document`：把当前会话开成一个 document 窗口（builder 源）。

聊天面板的 document 视图按 `DRAW-DOCUMENT` 返回的 text-run 框做**字符级光标/选区**
（点击、拖动、方向键移动、Shift 方向键扩展、C-a/C-e 行首行尾、C-左/右按词、C-上/下逐段、C-SPC mark、C-x h 字符全选、C-c C-w 复制子串；点击 document 选区后焦点交给面板，
方向键/Tab 直接可用），同时保留
message-node 框的消息级选择；
过程消息（思考/工具调用/工具结果）默认折叠成一行摘要（`Tab` 展开选中消息）；
`C-s`/`C-r` 命中消息时选中并滚到它的绘制框，命中子串用字符选区高亮：
点击/拖动、`C-c C-w` 复制、`C-x h` 全选、`Esc` 取消。还没有逐字光标。

聊天面板**默认**用 document 视图：`CHAT-TRANSCRIPT-BUFFER-PANE` 的 display 走
`CHAT-SESSION-DOCUMENT`（message-node），支持像素滚动/跟随底部/滚轮；显示层复用
`CHAT-TRANSCRIPT-BUFFER-VIEW` 的带样式屏幕行，所以外观仍是上一版 dsh web 的富文本/
折叠排版。`C-c C-d` 切到旧的分页富文本视图；C-s/C-r、复制、折叠命令继续可用。

**Markdown 写入端与 mode codec**：`CHAT-MD-SERIALIZE-BLOCKS` 把块/run 写回 Markdown
（规范强调标记、连续代码行一个围栏、表格对齐分隔行）；块保存 `:SOURCE`，未编辑的块
原样写回；`MARKDOWN-DOCUMENT` + `DOCUMENT-PARSE`/`SERIALIZE` 的 `:MARKDOWN` codec
把文本来回接到 document。`check-chat-markdown` 含语义/精确/规范化 round-trip，已经
通过 Markdown 插件的 `before-save-hook` 与「Normalize Markdown buffer」命令接到保存路径。

**验证**：`dev/audits/check-chat-document.lisp`（含 Markdown 粗体/代码/删除线/
链接属性、表格分隔条、
流式 live reasoning/answer 的顺序与角色行、工具消息的角色行、`HH:MM` 时间）、`check-render-nodes`（含块内空行与软换行）；
`check-chat-document` 接进 `check-all.sh --full` 第 9 阶段（19 阶段）；`check-chat-markdown`
是第 18 阶段，`check-smex` 是第 19 阶段。项数以脚本输出为准。

**还没做**：聊天面板的折叠/选择还部分建在旧视图坐标上；整条 Markdown 渲染管线
（编辑器侧）还没有换成 text-run + annotation。聊天面板已经默认消费 message-node，
流式回答以 `:LIVE` 节点出现。document 视图现在支持按窗格宽软换行。

### 6.15 M-x 的 ido / Emacs 式选择器（2026-10-25）

参考 Emacs ido/smex，把 M-x 的「读一行 + TAB 前缀补全」换成命令选择器；后按用户要求
改成 Emacs 的「迷你缓冲临时加高」形态：

- 按下 `M-x` 后，迷你缓冲从一行临时加高成一块：第一行是 `M-x 查询 (n/m)`，下面列出
  匹配到的命令和按键；退出时摘掉这块、恢复原高度并重画底下那几块。临时 pane 挂在迷你
  缓冲所在的那层 rack 上，不重建 frame 布局（见 `smex-overlay-*`）。
- 候选名照 Emacs 用**函数名**（`save-buffer`、`execute-extended-command`）：CLIM 命令
  符号去掉 `com-`、转小写、保留连字符；菜单 / C-h 仍用原来的标题式显示名。旧
  `smex.sexp` 里按显示名存的历史/计数在排序时做兼容查找，升级不会清零。
- 候选按**最近使用、使用次数、匹配质量**排序；匹配同时收前缀、子串和 fuzzy（字符按
  顺序出现）。命令名和按键仍从 CLIM 命令表来，菜单里能看见的命令就是候选。
- `TAB` 填入当前候选；`↑`/`↓`、`C-n`/`C-p` 或 ido 的 `C-s`/`C-r` 换候选，选中行垫
  浅蓝；`RET` 执行，`Escape`/`C-g` 取消，空查询 `RET` 执行最近一条。
- 历史与计数落在状态目录的 `smex.sexp`（`EIKONAL_STATE_DIR` 可改，`*SMEX-SAVE-FILE*`
  可绑）；读文件时 `*read-eval*` 关掉，坏了就当空的，不阻塞 M-x。
- 实现在 `code/gui/clim-esa/smex.lisp`；命令参数仍由 `extended-command.lisp` 逐项读，
  选命令和读参数分开。`check-smex` 19 项（纯函数 + 离屏 M-x/加高/C-s/C-r/TAB/RET/C-g），
  接 `check-all.sh --full` 第 19 阶段。

## 7. 下一步（按性价比）

1. document 主线（见 [document-model.md](../document-model.md) §6）：Phase 3–5 的
   renderer、`DRAW-DOCUMENT`、只读 document 窗口、帮助与聊天默认 document view（聊天显示复用旧富文本排版）已完成。
   下一步是把聊天面板的折叠/选择完全建到节点坐标上，以及把编辑器 Markdown 的行级样式
   整体换成 text-run + annotation；表达式结构变换等旧写路径可以逐步迁到 document。
2. query-replace 与正则搜索：字面量 `M-r`、正则 `M-q`（`y/n/!/q`，分组 `\1`，
   一次命令一个 document 事务）已接上。
3. 富文本（见 `rich-text.md` §6）：属性迁移已接线，剩下的是 decoration 失效
   粒度 → 折行开关（方向键的**按显示行移动**已于 2026-10-09 接上）→ 公式字形保真 /
   LaTeX 解析（按 2026-10-25 的决定留作扩展）。
4. 需要语言支持时，按 §4 的三步把语言作为模式加回来；模式层本身还差的
   （minor mode、按文件类型自动选模式、模式 hook）也记在 §4 末尾。
5. 聊天（见 §6.4 与 §8）：会话续聊、树的空闲回收、思考/回答实时分片、关会话时真正拆 agent、
   以及 Markdown / 摘要的渲染缓存都已在 2026-10-19 落地。下一件是**长会话整段重放**（几万字
   时回合收尾那一下 1–2 秒；缓存省掉了重复解析与摘要扫描，但 CLIM 把整段输出记录重画一遍
   这件事还在，增量重画在这个端口上还没打通）。**2026-10-19 跟用户确认：这条留作单独的
   渲染层任务，不在本轮范围。** 回收有手动入口（`M-x` "Reclaim idle agent trees"）。
   汉字输入已经通了。


## 8. 变更记录（里程碑）

> 逐条记录已压缩为里程碑；每条的细节（现象、根因、改动文件、验证数字）在 git 历史里。
> 检索：`git log -p -- documentation/history/progress-log.md`，或 `git log -S "关键词"`。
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
| 2026-10-23 | 复制/粘贴：全局 kill ring；撤销历史总组数上限；补全；插件系统 Phase 1（清单/发现/API 版本/生命周期/Markdown）；代码与文档大整理：chat GUI 收进 `chat/`、插件管理器独立到 `code/plugin-manager/`、Second-Climacs LaTeX 手册归档到 `documentation/history/second-climacs-book/`；document 模型规划落盘（`document-model.md`）；document 模型 Phase 0 落地（`eikonal.document` 协议 + 缓冲区只读投影 + 113 项审计）；Phase 1 落地（kill ring 存 fragment，公式/图片/富文本跨缓冲区，66 项审计）；Phase 2 落地（注解协议可写、`.eik` 从 document 层序列化，33 项审计）；Phase 3 第一步（节点渲染注册表、`DRAW-DOCUMENT`、编辑区共用绘制原语，20 项审计）；只读 document 窗口与 builder 源（19 项审计）；插件列表改成默认 document 窗口（不再有 `*Plugins*` 缓冲区，列表 37 项审计）；Phase 4 协议层（`SIMPLE-DOCUMENT` 事务 + document 级撤销，46 项审计）；缓冲区成为可写的 document 后端（insert/delete/replace 落到 Cluffer 编辑，check-document-model 125 项）；删除命令改走 document 写路径（`COM-DELETE` → `DOCUMENT-DELETE`，装饰平移统一）；公共 API v2（document/渲染器协议，插件 API 版本升到 2，check-plugins 58 项）；聊天消息 document 投影（message-node + 会话 document + Markdown run 化 + 按行块级排版，20 + 27 项审计）；document 视图软换行（`DRAW-DOCUMENT :WIDTH`，窗口按窗格宽折行）；流式回答进 document 投影（`:LIVE` message-node，check-chat-document 20 项）；builder 窗口自动重画（CLIM timer 0.5s，聊天 document 跟上流式回答）；缓冲区真实 revision（普通编辑也前进）与 document 窗口跟随缓冲区编辑；缓冲区监听者、命令级事务（原始编辑逆操作）、C-_/重做走 document 栈与打字合并（check-document-model 172 项）；流式思考进 document 投影与聊天输入清空迁移（check-chat-document 26 项）；聊天 document 窗口复用 + 工具消息标签 + API 导出聊天 document（窗口 33、聊天 27、plugins 60 项）；粘贴改走 document 插入、事务逆操作按缓冲区 (行,列) 记录（check-document-model 140 项）；缓冲区事务级 document undo/redo（151 项）；整块清空走 ERASE-BUFFER-DOCUMENT、document 窗口支持滚轮；空白命令与 yank-pop 删除迁移；编辑器工具单行/对象替换改走 document（editor-tools 27 项）；命令级事务 + C-_/重做走 document 栈（check-document-model 172 项）；聊天消息角色行带 HH:MM（聊天 28 项）；document 视图快捷键 C-c v/d/h，C-c h 复用帮助 document 窗口，窗口里 Tab/RET 走帮助链接、l/r 后退/前进（help 47 项）；API 导出 open-document-window（plugins 61 项）；同一源复用 document 窗口（窗口 27 项）；C-_/重做切到 document 事务（167 项）；删除线/链接进 text-run 并参与渲染（聊天 30 项）；聊天 document 默认跟随底部；document 窗口 Space/Backspace/M-</M-> 导航（窗口 33 项）；Markdown 表格行加分隔条（聊天 31 项）；聊天面板默认 document 视图（C-c C-d 切回，聊天窗格 34 项）；聊天面板消息级选择/复制（聊天窗格 36 项）；Markdown 序列化/round-trip pilot（Markdown 30 项）；Markdown document codec（33 项，canonical 34 项）；API 导出 document-parse/serialize（plugins 64 项）；Markdown 插件把规范化结果写回缓冲区，进入模式时缓存 document、正文变化后重解析（Markdown 18 项）；API 导出 buffer-local-value（plugins 72 项）；文件钩子参数修正为
(BUFFER PATH)，Markdown 保存前刷新缓存（Markdown 19 项）；Markdown 行内标记装饰（Markdown 20 项）；Markdown Preview 把 document 渲染到只读窗口（Markdown 26 项，预览用 builder 自动刷新；
C-c C-p 预览、C-c C-n 规范化、C-c C-t 切换任务复选框；bind-key 支持键序列；
   API 提供当前行/列）；块 `:EDITED` 后忽略源文本走规范化（Markdown 35 项）；变更监听者自动标记编辑块（Markdown 22 项）；保存钩子把 edited 块规范化写回（Markdown 23 项）；edited 块保留内联源标记（document 窗口 36 项，链接点击复制/可配置打开钩子；Markdown codec 54 项，含多反引号/缩进代码/自动链接/引用链接/裸 URL/图片/图片 resolver/HTML 块/任务列表/嵌套列表/ATX+Setext 标题/表格对齐）；帮助默认 document 窗口（*HELP-DOCUMENT-VIEW-P*，help 48 项）；过程消息在 document 视图里折叠（聊天 33 项）；document 模式的 isearch 选中/滚动命中消息（isearch 10 项）；C-c C-m 导出会话 Markdown（Markdown 32 项）；聊天 document 字符级光标/选区、方向键、C-a/C-e、按词、逐段、mark/全选（聊天窗格 53 项），isearch 命中子串高亮、点击聚焦、跨消息选区换行 |
| 2026-10-25 | SDL2 绑定并回 CLIM 仓（`../eikonal.clim/sdl2/`），删除独立 sdl2 checkout |

### 最近保留的具体条目

- **聊天后端**：续聊（按 harness session id）、树按空闲回收、关会话真拆 agent、回答实时投影；
  回合在后台线程跑，0.3 秒轮询落盘行。
- **面板光标**：与输入框一致的实心方块，行内按字、跨项按行；移动只重画方块区（约 3ms/步）。
- **输入框**：高度固定（三行 + 8px），卡片竖边与正文页区对齐，四边/四角补实。
- **折叠**：回合跑着时不折、收尾并成一条；图标 16×16 线稿；`C-x t` 全部展开/收起。
- **聊天窗格**：唯一对话区；独立只读缓冲区 `*chat-transcript-pane*`，按页画折叠后的
  **富文本**（Markdown / 代码卡 / 表格 / 用户气泡 / 折叠图标 / 实时行 / 提问框），
  `C-c C-u/n/e` 翻页；自绘光标/选区/折叠已完工（方向键、`C-SPC`、Shift+方向键、
  鼠标拖动、`C-c C-w`、`C-x h`、Tab、Escape），点击消息行落光标、Shift+左键 describe；
  `C-c C-t`/`C-c C-f` 的 snapshot 仍可搜索/另存。见 [2026-10 归档](../archive/2026-10-document-migration.md) 里的 chat-transcript-design.md。
- **2026-10-20 结构精简**：`eikonal.harness` 拆成核心伞 + host 伞；`boot/turn` 抽为两档共用的
  回合 API；minimal 档的 profile 与进程宿主流分开；编辑器镜像不再含 socket/terminal。
  详见 [../../../eikonal.harness/log.md](../../../eikonal.harness/log.md) §零 与 [README](../../README.md)。
