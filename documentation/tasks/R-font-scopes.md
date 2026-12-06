# R · 字体作用域：分区 / 模式 / 文段（design）

> 状态：**completed**（2026-12-06；P0–P5 落地）；最后核对：2026-12-06。
> 来源：2026-12-06 对「eikonal 字体系统对分区不同字体的支持程度」的盘点与规划讨论
> （现状基于 HEAD `f205e7cc` 与当日工作树）。
> 队列与窗口规则见 [README.md](README.md)；验证口径见
> [../no-gates.md](../no-gates.md)（不设门禁，检查是探针，不是关卡）。
> 不在 A–I 收敛线内：同 Q，不改 roadmap。**2026-12-06 范围冻结已解除**；先等 §2
> 那批工作树字体改动落地，再按 §5 的 P0→P5 切片开窗。
>
> 拥有文件（开窗时按切片补，不要一次全占）。**开窗前先确认 §2 开头那批工作树字体
> 改动已提交**：R 的 P0 与它们同文件。
>
> - P0/P4 字体层：`eikonal.clim/extensions/fonts/{clim-native-ttf,freetype-font,fontconfig,truetype-package}.lisp`。
> - P0/P1 字体安装与解析：`eikonal/code/gui/clim-esa/base/{cjk-font,ui-font,ui-scale,global-command-table,packages}.lisp`。
> - P1–P3 视图与布局：`eikonal/code/base/document-session.lisp`、
>   `eikonal/code/gui/clim-esa/{windows-ops,document-surface-layout,document-surface,theme}.lisp`。
> - P3 排版钩子：`eikonal/code/typesetting/{engine-document,engine-text}.lisp`、
>   `eikonal/code/typesetting/clim/{style-context,metrics}.lisp`。
> - P5 导出与收口：`eikonal/code/gui/clim-esa/document-export-commands.lisp`、
>   `eikonal/code/gui/clim-esa/chat/chat-render.lisp`、`eikonal/code/api/{packages,editor/packages}.lisp`。
> - 探针与快照：`eikonal/dev/repro/`、`eikonal/dev/snapshots/visual/`、
>   `eikonal/code/typesetting/test/`（只在纯层断言需要时）。
> - 文档：`eikonal/documentation/{theme,typesetting,architecture,command-layer,status,clim-fork}.md`、
>   `eikonal/CHANGELOG.md`、`eikonal/MIGRATION.md`。
>
> **不要**碰：`eikonal.math`、page codec、`eikonal.knowledge` 的并发改动；
> 别的窗口正在改的文件；构建期不要在另一个窗口批量重编译时抢 `_eikonal-fasl`。

## 1. 一句话

**现在字体按「角色」配置（正文 `:FIX` / 聊天 `:CHAT` / 界面 `:UI`），不按分区；
分区只有字号能独立，同一文档在两个分区里也不能有不同文段样式。** 把这几档补成
一套 **font profile**：profile 的 id 就是 CLIM 的 family 关键字，分区、buffer、
mode、装饰都只存 profile 名，排版时解析成 `(family face size)` 的 text-style。

## 2. 现状与证据（2026-12-06，HEAD `f205e7cc` + 工作树未提交的字体安装改动）

> **先看工作树**：截至 2026-12-06，`code/gui/clim-esa/base/{cjk-font,ui-scale,global-command-table}.lisp`
> 与 chat 三处有未提交改动，新增了 `set-body-font-family` / `set-chat-font-family` /
> `*chat-text-style*`，并给聊天窗格传 `:text-style`。R 的 P0 就是在这些改动上收成
> profile；**它们提交前不要开 R 的窗口**，否则同一批文件会互相踩。

### 2.1 已经支持的

- **每分区字号**：`C-+` / `C--` / `C-0` 改当前窗格的 `pane-text-style`，新窗格继承
  `*font-size*` / `*default-text-style*`（`code/gui/clim-esa/base/global-command-table.lisp`
  的 `com-set-font-size`；口径也写在 `documentation/status.md` §字号）。
- **按角色不同字族**：聊天转录是 `document-surface-pane` 子类，创建时传
  `:text-style *chat-text-style*`，和编辑区的 `:FIX` 不同族；界面文字另有 `:UI`
  （`code/gui/clim-esa/chat/chat-transcript-follow.lisp`、
  `code/gui/clim-esa/base/ui-font.lisp`）。聊天这套是**工作树未提交**的改动
  （`set-chat-font-family` / `*chat-text-style*`），已证明“一个 surface 一套字体”
  在现有排版/度量链上可行。
- **同一分区内逐文段换字体**：decoration 的 `:text-style` / `:face`，主题 face 的
  `:family` / `:face` / `:size` / `:text-style`；逐 run 度量，行高取该行最大
  ascent/descent（`code/typesetting/clim/style.lisp`、
  `code/typesetting/engine-lines.lisp`）。

### 2.2 不支持或半支持的

- **分屏创建时不带字体**：`split-surface-window` 的 `make-pane` 没有 `:text-style`
  （`code/gui/clim-esa/windows-ops.lisp`），于是落到 `document-surface-pane` 的
  `:default-initargs :text-style *default-text-style*`
  （`code/gui/clim-esa/document-surface.lisp`）。没有 `set-window-font` 一类命令，
  `set-body-font-family` / `set-chat-font-family` 都是全局。
- **同一文档跨分区不同文段样式**：注解/装饰挂在 document 上，分屏只是同一 document
  的两个 session（`clone-document-session-view` 共享 document，只独立光标/滚动），
  不是 view 级样式。
- **每 buffer / mode 字体**：没有。字体是 frame 级变量 + 角色默认；mode 只影响
  键表/解析等。
- **每分区回退链**：没有。zpb 与 FreeType 两条逐字回退都是全局表
  （`eikonal.clim/extensions/fonts/clim-native-ttf.lisp` 的
  `*fallback-font-pathname*` / `fallback-font-loaders`；
  `eikonal.clim/extensions/fonts/freetype-font.lisp` 的
  `*freetype-fallback-font-source*` / `configured-fallback-fonts`）。
- **版面缓存键里没有样式**：`document-surface-layout` 的键是 document 身份 /
  revision / 宽度 / 注解指纹 / 断行开关，没有 base text-style
  （`code/gui/clim-esa/document-surface-layout.lisp`）。`com-set-font-size` 靠显式
  `document-surface-invalidate-layout` 兜底；其它路径改样式不会自动重排。
- **正文等宽契约**：`:FIX` 的拉丁半宽、汉字全宽是有意设计
  （`code/gui/clim-esa/base/cjk-font.lisp` 头注释），换比例族会破坏列/代码块对齐。

### 2.3 为什么 profile 用 family 关键字承载

- text-style 是全栈的通货：排版盒、metrics、主题 face、SVG 导出都只认它。
- text-style 按 `(family face size)` 驻留（`eikonal.clim/silex/drawing/text-style.lisp`
  的 `make-text-style`），family 天然可以当缓存键；`*clim-run-cache*` /
  `*clim-char-width-cache*` 已经按 `(text-style, string/char)` 记忆。
- `text-style-mapping` 已经按 `(family face)` 查字体映射
  （`eikonal.clim/extensions/fonts/clim-native-ttf.lisp`），新增 profile 只要往
  `*families/faces*` / `*freetype-families/faces*` 注册条目。

## 3. 目标与非目标

### 目标

1. 新增 **font profile** 注册表：名字、四个 face 的 fontconfig 查询/文件、逐字回退
   链、metrics 策略（等宽/比例）；内置 `:fix` / `:chat` / `:ui` 改写成 profile，
   `set-body-font-family` / `set-chat-font-family` 成为薄包装。
2. **每分区**可独立选 profile（字族/字形）与字号；新分区继承默认，不继承上一次
   窗口的临时值。
3. **每 buffer / mode** 可给默认 profile，buffer-local 覆盖 mode；切模式生效。
4. **同一文档、不同分区、不同文段样式**：每视图样式覆盖，不复制 document。
5. **每 profile 回退链**：同一主字体、不同回退链的两个 profile 能画不同字形，
   且 glyph/metrics 缓存不串。
6. 角色默认、主题 face、逐 run `:text-style`、SVG/PNG 导出与现在一致。

### 非目标

- 不新增 ASDF 系统/包，不改 `.eikon` / `.md` 格式，不持久化每视图字体。
- 不让可编辑正文默认使用比例字体；不做按主题文件作用域分区的字体。
- 不改变 `:code` 强制 `:FIX`、标题按基准比例算、行内代码 chip 这些现有语义。
- 不重写 CLIM fork，不换字体后端；P4 只加 profile 维度。

## 4. 设计

### 4.1 数据模型与 API（提议名，开窗时定稿）

```lisp
(define-font-profile :fix
  :family "Noto Sans Mono CJK SC"        ; fc-match 查询串；或 :faces 显式给文件
  :faces ((:roman . "Noto Sans Mono CJK SC")
          (:bold  . "Noto Sans Mono CJK SC:weight=bold")
          (:italic . ...)
          (:bold-italic . ...))
  :fallback ((#p"/usr/share/fonts/truetype/dejavu/DejaVuSansMono.ttf" . 0))
  :metrics :monospace)
```

- 注册表在 `eikonal.clim.fonts/truetype`（字体层），GUI 只做解析/安装包装。
- profile 的 family 关键字进入 `*families/faces*` / `*freetype-families/faces*`，
  同时登记逐字回退链；`text-style-mapping` 不需要知道 profile 概念。
- 解析函数：`resolve-base-text-style (pane session)`；只在
  `document-surface-base-text-style` 一处接进排版/绘制。
- 命令/配置：`set-font-profile`（默认当前视图，前缀 buffer-local）、
  `set-default-font-profile`、`set-initial-font-profile`（config）。

### 4.2 解析顺序（从高到低）

| 层 | 存哪 | 粒度 |
| :--- | :--- | :--- |
| 装饰显式 `:text-style` / `:font-profile` | 节点属性 / annotation | 每个文字 run |
| 视图 span 样式函数 | `document-view-state` 新槽 + epoch | 同一文档、每个分区各自 |
| 视图 base profile | `document-view-state` 新槽 | 每个分区 |
| buffer-local | `editor-variable 'font-profile` | 每个 buffer |
| mode 默认 | `mode-variables` 的 `font-profile` | 每个模式 |
| 窗格角色默认 | 创建时的 `pane-text-style`（`:fix` / `:chat` / `:ui`） | 每类窗格 |

buffer/mode 一级复用现有的 `editor-variable` 五级查找
（`code/mode/mode-variables.lisp`：buffer 自己的值 → major mode → minor mode →
全局），不另造变量系统。没有 buffer 的 tree 文档直接查 `mode-variable`。

### 4.3 存储与失效

| 粒度 | 存储 | 改动后 |
| :--- | :--- | :--- |
| 角色默认 | `pane-text-style`（创建时） | 新窗格生效 |
| 分区 profile | `document-view-state` 的 `%font-profile` | 只 invalidate 该窗格 |
| 分区字号 | 暂沿用 `pane-text-style`；P5 再决定是否搬进 view-state | 只 invalidate 该窗格 |
| buffer-local | `buffer-editor-variables` | 命令显式 invalidate 该 buffer 的所有 pane |
| mode | `mode-variables` | `set-buffer-mode` 后 invalidate/重建 |
| 视图 span | 每视图样式函数 + `%view-style-epoch` | 改 epoch，只重排该窗格 |
| profile 注册表 | 全局 copy-on-write alist + `*font-epoch*` | 递增 epoch，layout 键失配 |

### 4.4 缓存键

- `document-surface-layout` 的键加：解析后的 base text-style（或 `*font-epoch*`）、
  `view-style-epoch`、view overlay 的指纹。
- `typeset-document` 的键加 `:view-style-key`（`code/typesetting/engine-document.lisp`
  现有 key 里只有 document/revision/宽度/metrics/style-context/annotation-key/断行）。
- 逐字宽度与整段缓存已经按 text-style 记忆；profile=family 后不同 profile 的
  text-style 不同，天然分开。**不要**再引入“同 family、不同回退”的第二种键。
- 改 profile / 主题 / 字号后走同一个 invalidation hook（参考
  `code/gui/clim-esa/theme.lisp` 的 `theme-refresh-view` 遍历）。

### 4.5 视图 span 样式：函数，不是第二份 annotation

给 `document-view-state` 加 `%view-style-function`（没有就 nil）和 epoch；
`document-surface-layout` 动态绑定，`document-surface-style-context` 在调
`clim-style-context` 前先跑：

```lisp
(funcall fn node start end attributes) ; -> 覆盖后的 plist
```

避免给 view 存 annotation 列表——那要维护编辑后的位置映射。需要 range 语义的包
可以自己维护 `(start end attrs)` 列表并在每次排版时按当前 document 位置判覆盖；
core 只提供函数钩子与一个可选的 range 辅助函数。

### 4.6 回退链跟着 profile 走（P4）

1. `truetype-font` / `freetype-font` 加 `fallback-chain` 槽（或包一层 profiled 字体）。
2. `text-style-mapping` 把 family 传给 `ensure-*`；`freetype-font-cache` 键从
   `(path index size)` 扩成 `(path index size profile)`；zpb 的 fonts 哈希也按
   family 分开，保证同一文件在不同 profile 下是不同 font 实例。
3. `glyph-source` 与 `font-generate-glyph :around` 改读 `(font-fallback-chain font)`；
   旧全局表只作为默认 profile 的链。
4. 每个 font 实例的 glyph 缓存因此按 profile 隔离；换 profile 不需要清全局缓存。

退路：若改 fork 的风险不可接受，P4 可降级为“所有 profile 回退链取并集，按注册
顺序试”——语义退回全局链，但 P0–P3 不受影响。

### 4.7 线程与一致性

- profile 注册表：写时换新 alist 再原子发布；display 线程只读。
- `*font-epoch*` 用原子递增；layout 只在键里比较，不做全表清理。
- 主题/配置/用户命令都走同一条“改注册表 → 递增 epoch → invalidate 相关窗格”的路。

### 4.8 等宽策略

profile 声明 `:metrics :monospace | :proportional`。可编辑 document surface 默认只
接受等宽；比例 profile 用于帮助/只读/聊天，或需要显式开关。违反时给一条 message，
不静默把列排版弄坏。

## 5. 阶段与切片

| 阶段 | 内容 | 拥有文件（相对本仓） | 完成判据 |
| :--- | :--- | :--- | :--- |
| **P0** | profile 注册表 + 解析 + epoch；把工作树里已有的 family installers 收成 profile；内置角色改写成 profile；不改外观 | `eikonal.clim/extensions/fonts/`、`code/gui/clim-esa/base/{cjk-font,ui-font,ui-scale}.lisp`、`document-surface-layout.lisp` | 无配置时截图与现在逐像素一致；`make test-fast` 同前 |
| **P1** | 每分区 profile / 字号；分屏复制；命令 | `code/base/document-session.lisp`、`code/gui/clim-esa/{windows-ops,global-command-table}.lisp`、`document-surface-layout.lisp` | 左右分屏两族/两号；光标、命中、软换行不串；新分区继承默认 |
| **P2** | buffer-local / mode 默认 | `code/gui/clim-esa/font-scopes.lisp`（或先放进 `global-command-table.lisp`）、`code/mode/mode-variables.lisp`（文档） | `.lisp` 默认等宽、`.md` 默认衬线；buffer 覆盖切模式不丢 |
| **P3** | 每视图 span 样式函数 | `code/base/document-session.lisp`、`document-surface-layout.lisp`、`code/typesetting/{engine-document,engine-text}.lisp`、`clim/style-context.lisp` | 同一 md 两分区标题样式不同；document revision 不变；只重排该窗格 |
| **P4** | 每 profile 回退链（先 spike） | `eikonal.clim/extensions/fonts/{clim-native-ttf,freetype-font}.lisp` | 同主字体、不同链的两个 profile 对 CJK/emoji/PUA 画不同字形；缓存不串 |
| **P5** | 字号解耦、chrome/导出、文档与探针 | `global-command-table.lisp`、`chat-render.lisp`、`document-export-commands.lisp`、`documentation/*` | `C-+` 只改当前窗格；导出与窗口一致；文档/API 收口 |

P2 的 `font-scopes.lisp` 若新增文件，属于结构改动，开窗前要重启；也可以先挤进
`global-command-table.lisp`，等稳定再拆。

## 6. 验证（探针，不是门禁）

- 构建：`EIKONAL_RUN=0 ./run.sh`；结构改动后重启一次。
- 纯层：`make test-fast`、`make test`（只在改动 document/typesetting 时）。
- 窗口：
  - 分屏，两边分别 `set-font-profile` + `C-+`，在两边打字、滚动、点击命中；
  - `.md` 同一文档两分区，右边用 P3 overlay 改标题/代码样式，左边不变；
  - `.lisp` 模式默认族 + buffer-local 覆盖 + 切模式；
  - 中文/emoji/面板图标（⚛ ⌕ ❯ ✎ ✦）在两套 profile 下的回退；
  - `M-x export-pane-svg` 与窗口逐像素对照。
- 截图：`dev/snapshots/visual/`（两份 profile 对照），用现有 snap 流程。
- 性能：`make metrics` / 分屏布局时间；不允许 >10% 回归（同 LD1 口径）。
- 文档：`python3 tools/check-doc-links.py`、`python3 tools/check-retired-terms.py`；
  改 API 导出后按 `documentation/api-stability.md` 记录版本。
- 复现：`dev/repro/2026-12-xx-font-scopes.lisp` 用 scenario DSL 固化至少
  “两分区不同族 + 光标/命中正确”。

## 7. 风险与未决问题

1. **P4 是唯一会把 vendored CLIM fork 拖进来的部分**：字体实例变多、缓存键变宽，
   回归面比 P0–P3 大。先 spike；不行就降级为并集链。补丁要记进
   [clim-fork.md](../clim-fork.md)。
2. **`C-+` 语义**：现在它同时改当前窗格和全局默认（新窗格继承）。改成“只改当前
   视图、默认另有命令”会改变手感，需要作者验收；也可以保留现状，只把默认写成
   显式变量。
3. **比例字体**：可编辑正文的等宽契约要不要硬拦；硬拦可能挡住“想要衬线正文”的
   合理需求，放行则 dired/代码块/列对齐会坏。建议默认拦，加显式开关。
4. **视图 span 的位置维护**：core 只给函数钩子；range 辅助函数的位置更新由调用方
   负责，文档要写清。
5. **导出**：`export-pane-svg` 复用 layout，overlay 自然生效；A4 `export-document`
   没有视图，overlay 不生效，需要显式 `:font-profile` 参数。
6. **主题 face 与 profile 的优先级**：theme face 的 `:family` / `:text-style` 是
   run 级显式样式，应继续保持最高；profile 只影响“没被 face 指定的部分”。
7. **性能/内存**：每个 profile 多几个 font 实例和 metrics 条目；上限可接受，但要
   在 `make metrics` 里确认布局时间与常驻没有明显上涨。

## 8. 结果

**completed（2026-12-06）**：P0–P5 落地。

落地：

- **P0 profile 注册表**：`code/gui/clim-esa/base/cjk-font.lisp` 里
  `font-profile` / `define-font-profile` / `*font-epoch*` / `install-font-profiles`；
  `:fix` / `:chat` / `:ui` 都登记，`set-body-font-family` / `set-chat-font-family`
  后刷新。`define-font-profile` 同时把回退链登记到 CLIM。
- **P1 每分区**：`document-view-state` 的 `view-font-profile`；
  `document-surface-base-text-style` 按 profile 解析 family；layout 缓存键加 profile
  + `*font-epoch*`；分窗复制视图 profile；`set-window-font-profile` + M-x
  `set-font-profile`（空串回继承）。
- **P2 buffer/mode**：editor variable `:font-profile`（keyword，避免包名歧义）；
  解析顺序视图 → buffer-local（`editor-variable` 自带 mode/全局回落）→ session mode
  → 窗格角色。
- **P3 视图 span**：`view-style-function` / `view-style-epoch`；style-context 先跑
  钩子再解析；`set-window-view-style-function`；改样式/字体时丢段落缓存。
- **P4 每 profile 回退**：CLIM `*family-fallbacks*` + `register-font-fallback`
  （eikonal.clim 仓 `0285061`）；font 带 `fallback-sources`；缓存键按
  family/fallback 分开；`glyph-source` 与两个 `font-generate-glyph :around` 读
  font 自己的链。
- **P5 收口**：`export-pane-svg` 用解析后的 base text-style；
  `eikonal.export:export-document` / `measure-pages` 新增 `:base-text-style`
  （A4 导出没有视图，调用方显式传 profile 解析出的 style）；`command-layer.md`
  记录 `define-font-profile` / `set-font-profile`。

验证：

- `EIKONAL_RUN=0 ./run.sh`：BUILD-OK（改动文件 0 own compile；其余在未改的
  theme/windows-layout/chat-render/eval）。
- `make test` 382/0；`make agent-eval` 36/0；`make headless-image-tools` 36/0；
  `make smoke` 5/0；`make font-scopes` 12/0；`make docs` OK。
- `eikonal.export` 套件 76 项 74 通过：2 条 `golden text` 像素容差失败
  （mean 20.80），是固定 golden PNG 与当前字体栅格化的偏差；未改 golden、未把
  它说成绿。
- 未开真窗口目测字体外观；P4 的回退字形只验证了 font 实例/链分离，没做像素对照。

口径：`C-+` / `C--` / `C-0` 仍按 DESIGN 的「当前窗格 + 新窗格继承全局默认」；状态栏/
chrome 高度仍按全局 `*font-size*`，分区字号不改 chrome——这是当前接受的口径。
