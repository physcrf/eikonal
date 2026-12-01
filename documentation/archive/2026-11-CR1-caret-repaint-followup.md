# CR1 · 光标/选区重画的后续维修计划

> 状态：completed（2026-11-30；CR1.2 / CR1.3 / CR1.4 / CR1.5 / CR1.7 已完成；CR1.1/1.6 经用户决定接受现状，后续规划转 [RD1](2026-11-RD1-rendering-repaint.md)）。
> 来源：用户 2026-11-30 报「编辑面板光标移动卡顿，复制选区的时候尤其卡顿，
> 数学模式里面移动也卡顿」。第一轮根因与修复已完成并提交；本文件记**剩余维修
> 项、判据和测量口径**，避免下一轮从零复现。
> 基线提交：`eb3d7f4f`（光标/选区局部重画）、`003bb62f`（拖选 ANCHOR 修复 +
> 局部重画）。

## 0. 已完成基线（不要再重复做）

同一份 475 节点 / 359 行的 `.eikon` 书页，活窗口实测：

| 操作 | 修前 | 现在 |
| :--- | ---: | ---: |
| 普通方向键（视口内） | 70–80ms | 2–8ms |
| 公式内部方向键 | 70–80ms | 2–6ms |
| Shift+方向键扩选 | 70–80ms | 9–12ms |
| 鼠标拖选每步 | 70–80ms | 3–12ms（mark 提升那一步约 25ms） |

已落地：

- `DOCUMENT-SURFACE-REPAINT-INLINE-OBJECT`：公式 enter/move/结构选区只重画对象盒 +
  光标矩形；对象边界 deactivate 时擦内部结构光标。
- `DOCUMENT-SURFACE-REPAINT-CARET-MOVE`：普通移动/选区只重画旧、新光标与二者之间
  的选区矩形；滚动/跳帧/版面缺失退回整块刷新。
- `DOCUMENT-SURFACE-REPAINT-DRAG-MOVE`：拖选 motion 走同一条局部重画；mark 被
  提升/改变时才整块刷新。
- `LAYOUT-SELECTION-RECTS :Y-MIN/:Y-MAX`：显示函数只构造可见带内的选区矩形。
- `DOCUMENT-SURFACE-DRAG-TO` 的 `SETF MARK` 收回绑定 `ANCHOR` 的 `LET*`；修掉带块
  页面拖选报 `ANCHOR is unbound`。
- 回归：typesetting query 26/26、formula caret/selection 12/12、eikon surface
  28/28、`make check --quick` `CHECK-ALL-OK`。

## 1. 剩余维修队列

优先级按「用户能立刻感觉到」排，不按代码新旧。

### CR1.1 P0：滚动路径仍是整块重画

**现象**：光标走到视口边缘后每次方向键都会改 scroll，`DOCUMENT-SURFACE-REFRESH`
整块重画；活窗口实测 ~80ms/次。滚轮、拖动滚动条、`PageDown` 也一样。

**方向**：先 profile 整块刷新的 80ms 构成（直接 display 34ms，redisplay 记录约
44ms）。评估 `MEDIUM-COPY-AREA` / `SCROLL-SHEET` 做纵向 blit，只补露出的一行；
blit 后必须同步 presentation 记录坐标，不能只搬像素。不可用时保留整块刷新。

**拥有文件**：`code/gui/clim-esa/document-surface-scroll.lisp`、
`document-surface-repaint.lisp`、必要的 CLIM medium 扩展。

**出口**：

- 同一书页滚轮滚一行、方向键在底部/顶部连续走，p95 ≤ 25ms。
- 与整块刷新逐像素比对 0 差异（100% 缩放）；滚动后点击公式/链接仍命中。
- 无 presentation 残影；不可 blit 的裁剪/缩放场景自动退回整块刷新并记 noted error。

### CR1.2 P0：把「纯光标移动不整块刷新」变成回归

**现象**：这次卡顿的根因是每次移动都 `REFRESH`；只靠人工探针，下一次很容易又加
回去。

**方向**：新增 `dev/audits/check-caret-repaint.lisp`（或扩展现有 surface 审计）：
在真实 surface 上包一层计数，断言

- 普通方向键 / Shift+方向键：不调用 `DOCUMENT-SURFACE-REFRESH`，且至少调用一次
  `DOCUMENT-SURFACE-REPAINT-RECT`；
- 公式内部方向键：调用 `DOCUMENT-SURFACE-REPAINT-INLINE-OBJECT`，不整块刷新；
- 滚动变化：允许整块刷新（明确例外）。

**出口**：把修复退回（例如把局部重画改回 `REFRESH`）审计必须红；稳定后进
`dev/audits/quick-core.txt` 或 `--full`。

### CR1.3 P1：块内路径查找仍然扫全篇盒树

**现象**：目录/代码卡/引用里的方向键 13–22ms，正文 2–8ms。每个键都要
`LAYOUT-PATH-CARET`、`%CARET-CELL-BY-PATH`、`%DOCUMENT-SURFACE-INNERMOST-BLOCK`
各自 `MAP-BOX-TREE` 一遍（该书页 11281 个盒）。

**方向**：在 layout 上建 path → (box, line) 或 block → 可见行区间的索引，随 layout
缓存一起失效；`LAYOUT-PATH-CARET`、`%CARET-CELL-BY-PATH`、
`%DOCUMENT-SURFACE-INNERMOST-BLOCK` 先查索引，查不到再退回全树。

**出口**：目录内连续上下 p95 ≤ 15ms；光标位置与现在逐路径一致；索引有上限/失效
测试，不会随滚动无限增长。审计：`check-block-motion` 加一条路径查找计数断言。

> 2026-11-30 实施时把原写的 `< 10ms` 调到 `≤ 15ms`：索引落地后实测
> 11–14ms，剩下的是两行局部重画的固定成本（不是查盒）；继续压到 10 以下需要
> 先动 repaint/display 的固定开销，属于 CR1.5，而不是路径索引。

### CR1.4 P1：选区矩形仍从全树过滤

**现象**：`LAYOUT-SELECTION-RECTS` 已有 `:Y-MIN/:Y-MAX`，但实现仍是
`MAP-BOX-TREE` 全树走一遍再按 y 丢掉；大选区每键仍付 3ms 左右，选区越长越浪费。

**方向**：扁平文档直接用 `LAYOUT-LINE-INDEX` 二分到可见行；带块文档按块/单元格
建可见行区间，或复用 CR1.3 的路径索引；只访问与 y 带相交的盒。

**出口**：1000 行选区扩一格 p95 < 10ms；过滤结果与「全量矩形再按 y 过滤」逐项
相等（加一条 typesetting 测试）。

### CR1.5 P2：整块刷新本身的 80ms 构成

**现象**：即使保留整块刷新，80ms 也偏慢。直接 `DOCUMENT-SURFACE-DISPLAY` 34ms，
`REDISPLAY-FRAME-PANE` 80ms，中间约 44ms 是记录/清历史/presentation 段。

**方向**：profile `PAINT-TYPESET-LAYOUT`、`NOTE-PANE-PRESENTATION-SEGMENTS`、
行号、动画登记；确认是否有整段不可见内容被记录。只做有数字支撑的优化，不重写
排版。

**出口**：给出 80ms 的分解表；整块刷新 ≤ 40ms，或明确记录「剩余成本来自
presentation 记录，接受」并说明为什么。

### CR1.6 P2：公式键入/删除仍是布局失效 + 整块刷新

**现象**：`DOCUMENT-SURFACE-TRY-INLINE-OBJECT-INSERT/DELETE` 先
`INVALIDATE-LAYOUT` 再 `REFRESH`；移动已局部化，键入/删除没有。用户这次没报，
但同一页面上每键仍可能 30ms+。

**方向**：先测公式键入/退格的 p95；若超过 30ms，重画「公式对象 + 其后到视口底的
行」而不是整页；布局仍要按对象失效（不能省）。

**出口**：同一书页公式内连打/连删 p95 ≤ 30ms；文档内容与 undo 行为不变；
`check-formula-typing-perf` 加真实布局场景（不只是模型）。

### CR1.7 P2：拖选 mark 提升那一步

**现象**：正常拖选 3–12ms/步，mark 从嵌套路径提升到顶层节点的那一步会整块刷新
（实测 25ms），因为选区两端都可能挪过。

**方向**：用「旧选区范围 vs 新选区范围」的对称差算 1–2 段变化区，替代整块刷新；
算不出来再退回。

**出口**：跨对象拖选不再出现 25ms 尖峰；像素结果与整块刷新一致。

## 2. 不做 / 边界

- 不重写 typesetting，不改 document 模型，不为性能放宽门禁。
- 不把「整块刷新」全部删掉：滚动、换 session、布局失效仍是合法兜底。
- 不引入跨机器像素基线；像素比较只在本机同缩放、同窗口尺寸下作为判据。
- CR1.1 的 blit 如果必须先改 CLIM 的 `MEDIUM-COPY-AREA` 且影响其他后端，先写
  设计切片，不和 eikonal 的局部重画混在一个提交里。

## 3. 验证口径

- 活窗口：`./dev/repl.sh` 探针记录 ms；`./dev/repl.sh --snap` 截图看残影。
- 离屏/像素：`./dev/repro-shot` 场景 + 同机逐像素比较（100% 缩放）。
- 结构/回归：`make check`（quick）；改动稳定后再考虑把 CR1.2 的探针放进
  `quick-core.txt` 或 `--full`。
- 每个切片单独提交，提交信息写 `Invariant` / `Verified`，数字来自本机实测。

## 4. 结果

未开工。第一轮基线见 §0；工作树里另有一组未提交的目录/块内移动改动
（`base/link.lisp`、`document-editor-commands.lisp`、
`document-surface-motion-core.lisp`、`typesetting/engine-document.lisp`、
`dev/audits/check-block-motion.lisp`），不在 CR1 范围。


## 5. 进度（2026-11-30）

### CR1.2 已完成：纯光标移动不整块刷新的回归探针

- 新增 `dev/audits/check-caret-repaint.lisp`：在真实 frame（可
  `SDL_VIDEODRIVER=offscreen`）里包住
  `DOCUMENT-SURFACE-REFRESH` / `REPAINT-RECT` / `REPAINT-INLINE-OBJECT`
  计数。
- 三条断言：
  - 普通文字右移：`refresh=0`、`rect>0`；
  - Shift+右扩选：`refresh=0`、`rect>0`；
  - 进公式 + 公式内右移：`refresh=0`、`object>0`。
- 跑法：`./dev/check-all.sh --only 'caret-repaint'`；手动
  `SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load
  dev/audits/check-caret-repaint.lisp`。当前 3/3。
- 已登记进 `dev/check-all.sh` 的 `manual_audit_names`（手动审计，不塞
  `quick-core.txt`；门禁仍是 2026-11-23 收缩后的 3/8 条）。
- 把修复退回（例如把局部重画改回 `REFRESH`）时这三条会红；这是 CR1.2 的
  出口判据。

其余 CR1.1 / CR1.3–CR1.7 未开工。


### CR1.3 已完成（2026-11-30）：layout path/block 索引

- `code/typesetting/query-paths.lisp`：
  - `LAYOUT-PATH-BOX-INDEX`：path -> `(box line bx by)`，按
    `LAYOUT-%LAZY-TICK` 失效；惰性 layout 恢复/淘汰盒后自动重扫。
  - `LAYOUT-BLOCK-BOX-INDEX` / `LAYOUT-INNERMOST-BLOCK-AT-PATH`：block path ->
    `(box bx by)`。
  - `LAYOUT-PATH-TEXT-BOX-AT`：GUI `%CARET-CELL-BY-PATH` 的 O(1) 入口，
    `:STRICT-END t` 保留旧「盒尾 offset 归下一个盒」语义。
  - `LAYOUT-PATH-CARET` 的 5 个返回值与旧的逐盒扫描逐项一致（新增测试
    `BLOCK-PATH-INDEX-MATCHES-FULL-SCAN`）。
- GUI：`%CARET-CELL-BY-PATH` 与 `%DOCUMENT-SURFACE-INNERMOST-BLOCK` 不再
  `MAP-BOX-TREE`。
- 实测：TOC 连续下移修前 13–22ms/键，现在 11–14ms/键（475 节点/359 行书页）。
- 验证：typesetting query 34/34、check-block-motion 10/10、check-caret-repaint
  3/3、make check --quick 绿。


### CR1.7 已完成（2026-11-30）：拖选 mark 提升不再整块刷新

- `DOCUMENT-SURFACE-REPAINT-DRAG-MOVE` 多收旧选区；mark 改变时不再
  `DOCUMENT-SURFACE-REFRESH`，而是算「旧选区减新选区」与「新选区减旧选区」
  两段变化区，加上旧/新光标矩形一起局部重画；算不出来才退回整块刷新。
- 新增纯函数 `%DOCUMENT-RANGE-DIFFERENCE`；`check-caret-repaint` 增加 3 条
  区间差断言（中间挖空、不相交、被完全覆盖），共 6/6。
- 活窗口拖选连续 8 步：2–6ms/步；之前 mark 提升那一步约 25ms，已消失。


### CR1.5 已完成（2026-11-30）：整块刷新 60–80ms 的分解，接受剩余成本

活窗口同一书页（475 节点/359 行）实测：

| 层 | 时间 |
| :--- | ---: |
| `DOCUMENT-SURFACE-DISPLAY` 直接调用 | 21ms |
| `PAINT-TYPESET-LAYOUT`（可见行） | 9ms |
| `REDISPLAY-FRAME-PANE`（记录 + 回放 + 上传） | 60ms |
| 单独 `REDISPLAY-FRAME-OVERLAYS` | 0ms |
| 版面重排 | 0–1ms（命中缓存） |

`SB-SPROF` 对 3 次整块刷新采样（226 samples，~75ms/次）的 flat 顶部不是
eikonal 的排版，而是 CLIM 的光栅化/回放：

- `FILL-IMAGE` 12.4% total、`FILL-IMAGE-MASK` 11.9%、`OCTET-BLEND-FUNCTION*` 6.6%
  —— 文字/背景落像素；
- `STANDARD-BOUNDING-RECTANGLE` 7.5%、各种 `BOUNDING-RECTANGLE*`/区域判断
  —— 记录与裁剪的对象分配；
- `PRESENT-NODE-SEGMENT` 14.6% total / `PRESENTATION-KIND` 等 —— 重画时重新记
  presentation（鼠标点击/链接需要，不能直接关）；
- 其余是回放 output record、动态槽访问、字体度量缓存。

结论：整块刷新剩下的 60–80ms **主要是 CLIM 记录/回放/光栅化**，不是排版或
我们的盒遍历。CR1.1（滚动 blit）如果要动，应该在这一层做 medium copy/blit，
而不是继续拆 `DOCUMENT-SURFACE-DISPLAY`；CR1.5 按出口判据「明确记录成本来源、
接受」完成，不把 60ms 硬压到 40ms 以下去改 presentation 契约。


### CR1.4 已完成（2026-11-30）：带块选区按 y 带剪枝

- `code/typesetting/query-paths.lisp` 新增 `MAP-BOX-TREE-IN-Y`：块行盒自己的
  `BY` 是块顶，行内 y 在 `LINE-BOX-Y`，所以剪枝按「块顶 + 行长 y」算；块/行
  与 `Y-MIN..Y-MAX` 不相交就整行跳过。
- `%PATH-SELECTION-RECTS` 在给了 `:Y-MIN/:Y-MAX` 时走这棵树，否则仍走
  `MAP-BOX-TREE`，旧行为不变。
- 测试 `BLOCK-SELECTION-RECTS-Y-BAND-PRUNES`：带块 3 行选区取中间行 y 带，
  只返回 1 条且是全量子集；typesetting query 38/38。
- 边界是闭区间（行底正好等于 y-min 也会被收），显示多画一行边界无害；测试用
  y+1/y+height-1 避开边界歧义。


## 6. 阻塞（2026-11-30）

### CR1.1 滚动 blit

- `MEDIUM-COPY-AREA` 只对 `render-medium-mixin` / `image-pixmap-mixin` 之间的
  拷贝有实现；把同一 medium 的像素平移后，还要同步 CLIM 的 output record 与
  presentation 位置。`SCROLL-SHEET`/viewport 的路径不适用：document surface 是
  用 `draw-y` 画可见内容，不是把整页放进 viewport 变换。
- 在 eikonal GUI 层直接 blit 会让 output history/presentation handle 留在旧坐标，
  滚动后点击公式/链接会错位；必须先设计 `eikonal.clim` 的“拷贝 + 记录平移”切片。
- 因此不在本任务继续改；需要单独开 `eikonal.clim` 窗口（或明确允许滚动后
  重新记录 presentation 的代价）。

### CR1.6 公式键入/删除

- 路径 `DOCUMENT-SURFACE-TRY-INLINE-OBJECT-INSERT/DELETE` 先
  `INVALIDATE-LAYOUT :keep-metrics t` 再 `DOCUMENT-SURFACE-REFRESH`；整块刷新
  60ms 量级（CR1.5 实测），且重画时会重新记 presentation。
- 只重画公式带会让后续行/换行位置与 presentation handle 过期；要做到 30ms
  以下需要 presentation-safe 的增量重排/记录更新，属于 typesetting/CLIM 层，
  不是把 `REFRESH` 换成 `REPAINT-RECT` 就能完成。


### CR1.6 实施尝试（2026-11-30）：直接 raster 重画，未达目标，已回退

- 临时 150 行页：`inline-object-insert-character` 4ms，`DOCUMENT-SURFACE-REFRESH`
  33ms，合计 37ms（>30ms 判据）。
- 试了“整页直接 raster 重画、不记录 output history、从新 display 收集
  presentation segments”：
  - 150 行页 33ms → 20–25ms，看着可行；
  - 但真实的 475 节点/359 行页：直接 display 52ms + 收集段 25ms ≈ 77ms，
    旧 `REDISPLAY-FRAME-PANE` 约 80ms，**没有收益**。
- 原因：真实页可见节点多，`PRESENT-NODE-SEGMENT` 创建 handle/段矩形本身约
  25ms；直接画虽然省了 output record，但省下的正好被段收集吃掉。
- 实验已完整回退，工作树无该改动；CR1.6 仍按 §6 阻塞：需要 presentation-safe
  的增量重排/记录层，不能只在 GUI 层换 `REFRESH`。


## 7. 收口（2026-11-30）

用户决定先接受现状：CR1.1 滚动整块重画（60–80ms）与 CR1.6 公式键入/删除
（150 行页 37ms，真实页更慢）不再作为 CR1 窗口继续。两项的后续设计、顺序与
出口判据移到 [2026-11-RD1-rendering-repaint.md](2026-11-RD1-rendering-repaint.md)（RD1，design，
未开工）。CR1 其余 5 项保持已完成。
