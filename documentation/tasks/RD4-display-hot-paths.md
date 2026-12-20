# RD4 显示热路径：脏区、默认端口与输出记录平移

> 状态：`completed`（2026-12-21 全部切片完成；RD4.1 性能目标未达但保留清理与探针，RD4.2/4.3/4.4/4.5/4.6 完成）。
> 来源：作者 2026-12-20 从 GUI 工程师视角评价 `eikonal.clim` 后追问运行效率；
> 已确认 HarfBuzz/Pango 必要性较低（它们是文字整形/排版能力，不是当前效率杠杆），
> 本页把效率规划收口为任务。
> 范围：document surface 的脏区上报、SDL3 呈现路径与默认端口、output record 子树平移/回放，
> 以及渲染器里轴对齐直线/矩形描边与字形 mask 合成。工作跨 `eikonal` 与 `eikonal.clim`；
> 不改 document 模型、排版算法、字体映射和交互语义，不引入文字整形库，不设门禁。
> 相关：[RD2 渲染效率](RD2-rendering-efficiency.md)、
> [debugging.md](../debugging.md)、
> [clim-foundation.md](../clim-foundation.md)、
> [profile-editor-caret-long.lisp](../../dev/probes/profile-editor-caret-long.lisp)、
> [document-surface-repaint.lisp](../../code/gui/clim-esa/document-surface-repaint.lisp)。
>
> 本页只登记规划，不是已开窗的实现记录。开工前由作者确认切片与顺序；结果写回 §6。

## 0. 一句话

当前效率瓶颈主要集中在「每步滚动/光标的呈现与输出记录回放」，不在文字整形；先收窄脏区、
验证更便宜的呈现路径，再削减输出记录树的每步平移和渲染器通用路径的开销。

## 1. 基线与证据

2026-12-20 在本机工作树重跑了现有探针（工作树 `eikonal` HEAD `d53bbc41`，含未提交任务页；
`eikonal.clim` 工作树 `03f085b`；`dev/deps.sexp` 的 pin 仍是 `1e41148`；SBCL 2.6.0；
SDL3 offscreen，默认路径 `:sdl3`，即软件呈现）：

```sh
SDL_VIDEODRIVER=offscreen sbcl --non-interactive \
  --load dev/probes/profile-editor-caret-long.lisp
```

样本：400 行文本、300 步光标移动，2944 个样本；滚动型光标移动每步 p50=7 ms、p95=18 ms，
非滚动型每步 p50=5 ms、p95=15 ms。证据：
`.scratch/profile-editor-caret-long-current.out`、
`.scratch/profile-editor-caret-long.flat.txt`。

本次主要热点（`sb-sprof` 采样占比，跨线程且调用链会重叠，只用于定位）：

| 观察 | 采样占比 | 说明 |
| :--- | ---: | :--- |
| SDL 事件循环的 `%LOOP-PORT` / 呈现请求 | 48.5% / 48.2% | 其中 `SDL_UpdateWindowSurfaceRects` 46.3% |
| `REDISPLAY-FRAME-PANE` | 16.6% | 与下面的 replay 部分重叠 |
| `REPLAY-OUTPUT-RECORD` | 12.2% | 部分更新路径仍走到回放 |
| `DOCUMENT-SURFACE-TRANSLATE-CONTENT` | 11.4% | 每步平移 retained history 根记录 |
| `(setf OUTPUT-RECORD-POSITION)` 调用链 | 约 11.5% | compound / coord-seq / rectangle / ink / transformation 方法叠加 |
| `MAP-OVER-OUTPUT-RECORDS-1` | 10.5% | 平移时的子记录遍历 |
| `%STROKE-PATHS` / `AA-STROKE-PATHS` | 7.6% / 7.1% | 直线/边框仍走通用 AA 路径 |
| `SOFT-RENDER-COMPOSITE-GLYPHS` | 3.8% | 字形 mask 合成；2× 高分屏会放大 |

注意：这是离屏软件路径的采样，**不是真实窗口的 L3 验收**。事件循环和 frame 线程都在
采样内，百分比不能直接相加；各切片必须用同一机器、同一探针做前后对照。

## 2. 切片

### RD4.1 收敛 blit-scroll 的整 pane 脏区（高，先做）

**现状**：[document-surface-blit-scroll](../../code/gui/clim-esa/document-surface-repaint.lisp)
在每步滚动完成后无条件调用：

```lisp
(eikonal.clim.render:note-sheet-region-painted
 pane (eikonal.clim:sheet-region pane))
```

`note-sheet-region-painted` 的定位是给「绕过图像脏区上报、直接改像素」的客户端补报，
而 `copy-area`、露出带绘制、decoration 绘制本来就会经 `%notify-image-updated` 上报各自
脏区（[实现](../../../eikonal.clim/extensions/render/backend/port.lisp)）。整 pane 宣布会
覆盖精确脏区，让 staging、上传和 `SDL_UpdateWindowSurfaceRects` 都按整 pane 做。

**做法**：

- 在快路里收集实际改动区域：搬运后的目的区、露出带、旧/新光标矩形、实际绘制的
  decoration/overlay 矩形；用它们的并集（或只对这些区域分别）调用
  `note-sheet-region-painted`，不要传整 pane。
- 先确认 `document-surface-display` 内的每条绘制路径都确实上报像素；若某条路径不上报，
  只补它自己的矩形，不恢复整 pane。整块刷新路径
  [document-surface-paint.lisp](../../code/gui/clim-esa/document-surface-paint.lisp) 的
  整 pane 声明保持不动。
- 在探针里加轻量计数（每次 present 的脏区 bbox/面积、present 次数），作为前后证据，
  不进生产路径常开 instrumentation。

**验收**：

- 同一 300 步滚动探针下，present 的脏区从整 pane 收敛到带/光标区域，事件循环样本和
  p50/p95 至少一项改善且没有 >10% 回归；
- `check-caret-editor-scroll`、`check-scroll-display-erases`、`check-page-reuse`、
  `check-caret-scroll-stream-ghost` 和像素一致性检查通过；
- 这是一处残影/空白高发路径：至少留一条真实窗口的 L3 证据（滚动、按住方向键、滚轮、
  滚动条拖动），未验证就写明「只在离屏验证」。

### RD4.2 验证 SDL3 硬件呈现并决定默认端口（高）

**现状**：`*SERVER-PATH-SEARCH-ORDER*` 的第一项是 `:sdl3`，而
[medium-sw.lisp](../../../eikonal.clim/backends/sdl3/medium-sw.lisp) 把 `:sdl3` 映射到
`sdl3.sw.port`（软件呈现）；应用没有显式指定端口时默认走的是软件路径，不是
`:sdl3-hw`。本次 profile 的呈现热点就落在这条路径上。

**做法**：

- 用同一探针分别显式选择 `(:sdl3-soft)` 与 `(:sdl3-hw)`，在离屏、真实 X11 和真实
  Wayland 下对比：呈现耗时、按键到上屏延迟、事件循环 CPU、滚动/输入 p50/p95、
  帧耗时抖动。只看数值，不把 offscreen 结果当真实显示器结论。
- 若硬件路径稳定且更快：让默认端口选择优先 `:sdl3-hw`，失败时回退 `:sdl3-soft`；
  显式 `:sdl3-soft` / `:sdl3-hw` 保持可用。默认可以在应用层选，也可以在
  `eikonal.clim` 的搜索顺序里选，二选一并写清理由。
- 若没有稳定收益或驱动不稳：保留软件默认，记录对照数据；RD4.1 仍然有效。
- 改 `eikonal.clim` 时按 [clim-foundation.md](../clim-foundation.md) 更新
  `dev/deps.sexp` 的 pin 并跑兼容检查。

**验收**：

- 真实窗口的 soft/hw 对照表（机器、驱动、场景、p50/p95、CPU 样本/耗时）；
- `eikonal.clim/test`、`eikonal.clim.sdl3/test`、`eikonal.clim.raster-image/test` 与
  应用侧冒烟通过；
- 显式软件/硬件路径都不回归；真实窗口验收附录截图或探针输出，不能只交差；
- 如果改变默认端口，README 和 [SDL3 后端说明](../../../eikonal.clim/backends/sdl3/README.org)
  同步更新。

### RD4.3 输出记录树平移快路（中高）

**现状**：滚动快路每步都移动 retained history 根
（[document-record.lisp](../../code/gui/clim-esa/document-record.lisp) 的
`document-surface-translate-content`），`(setf output-record-position)` 会依次经过
compound、coord-seq、rectangle、ink、transformation 等通用方法；profile 中相关调用链
合计约三成 UI 线程样本。

**做法**：

- 先测清 retained page 的记录规模与每步平移成本，确认是否逐节点移动了视口外的记录。
- 优先在 `eikonal.clim` 侧加内部批量平移原语：对已知 output record 类直接更新坐标槽，
  跳过无关的 graphics-state 变换（例如常量 color ink 不需要 `transform-region`），
  compound 只递归一次并在最后批量刷新 band 索引；保留现有
  `(setf output-record-position)` 的语义和公开协议。
- 应用层可选方案（需单独立项或切片内先确认）：滚动只记录视图偏移，replay 和命中测试
  带偏移，不急切平移整棵树。它会改记录坐标契约，风险大于工具层快路，除非工具层快路
  仍不够，否则不先做。
- 坐标变换、presentation 命中、记录 band 索引和旧/新滚动量一致性必须有测试覆盖；
  不能靠删除测试或放宽像素验收换速度。

**验收**：

- 同一 profile 下 `DOCUMENT-SURFACE-TRANSLATE-CONTENT` 及 setter 链样本明显下降；
- 平移后点击/拖选/presentation/describe、滚动条、页复用与像素一致性探针不回归；
- 记录变化涉及的类清单与不适用路径（非平移变换、带非 color ink、coordinate-seq 等）
  写进任务页 §6。

### RD4.4 核对增量重画后的重复 redisplay / replay（中）

**现状**：profile 中 `REDISPLAY-FRAME-PANE` 占 16.6%、`REPLAY-OUTPUT-RECORD` 占 12.2%，
同时增量路径已经通过 damage/`document-surface-blit-scroll` 画过像素。尚不能确定前者是
必要性路径（expose、装饰、命令结束后的统一落帧）还是命令循环的重复工作。

**做法**：

- 先用调用栈/临时计数确认 `REDISPLAY-FRAME-PANE` 的触发点和触发频率；不要因为看到数字
  就先删回放。
- 如果是同一 pane 在增量重画后的重复全量回放，让已经完成精确重画的 pane 跳过这次
  redisplay；若是 expose/overlay 的必要路径，记录理由并停止这一片。
- 覆盖命令循环、拖选、滚轮、跨页和窗口 expose 的场景；重点检查 overlay/decorations
  是否被新路径盖住。

**验收**：

- 给出触发源结论（保留/删除）和一条可复现命令；
- 若优化：profile 中 redisplay/replay 样本下降且无残影、无漏画、presentation 命中不变；
- 若确认必要：本切片可以只留调查记录关闭，不强行改行为。

### RD4.5 轴对齐直线/边框的描边快路（中）

**现状**：[medium-draw-line*](../../../eikonal.clim/extensions/render/backend/medium.lisp)
无论方向都构造 path 再走 `%medium-stroke-paths`；profile 里 `%STROKE-PATHS` /
`AA-STROKE-PATHS` 合计约 7.6%。UI 的边框、下划线、分隔线、光标和图标中有大量
水平/垂直线与轴对齐矩形。

**做法**：

- 只对常见且安全的情形加快路：轴对齐、实线（无 dash）、纯平移或恒等变换、默认 cap/join
  的可判定情形；用矩形填充实现水平/垂直粗线和矩形边框，其余一律回退通用 stroke。
- 保持 clip、线宽、cap/join 视觉效果与现有 AA 像素一致；对半像素位置、奇偶线宽做专项
  像素对照，不能按主观观感验收。
- 先写一个微基准/像素探针，再改路径；若快路条件过窄导致收益低，记录失败并停止。

**验收**：

- 线 dash/cap/join、变换、裁剪和矩形填充测试不回归，新增轴对齐快路的像素等价用例；
- 同一 UI 样本下 stroke 路径样本下降，或「快路不可用场景占比过高」的结论有数字；
- 保留通用路径作为兜底，不做大规模画布抽象重写。

### RD4.6 字形 mask 合成快路（中低）

**现状**：[fill-image-mask](../../../eikonal.clim/extensions/render/image.lisp) 与
[octet-blend-function*](../../../eikonal.clim/extensions/render/utilities.lisp) 走通用
逐像素混合；profile 中字形合成约 3.8%，2× 高分屏会随像素数放大。

**做法**：

- 增加「8 位 mask、前景不透明、背景不透明」等常见合成的专用路径，避免通用 blend 的
  多次判零/整数除法；先测清常见 ink 与背景的覆盖比例。
- 保留通用 alpha 路径；半透明 ink、透明背景、2× 缩放和旋转/仿射文字都走原有路径。
- 不以替换字体光栅化或引入 HarfBuzz/Pango 为前提；本片只处理合成。

**验收**：

- 现有文字/变换/裁剪/2× 像素测试与合成透明度的像素对照通过；
- 相同文本和窗口尺寸下字体合成耗时样本下降；若收益低于噪声，记录并保留现状。

## 3. 顺序与边界

- 默认顺序：**RD4.1 → RD4.2 → RD4.3 → RD4.4 → RD4.5 → RD4.6**。
- RD4.1 的证据最直接、改动面最小，先落地；RD4.2 是独立的环境对照，可在 RD4.1 前先跑
  基准，但不要和 RD4.1 混在一个提交里。
- RD4.3 会改 `eikonal.clim` 的内部记录协议；开工前先补齐像素与命中测试，避免出现
  「快但坐标错了」的提交。RD4.5/RD4.6 属于渲染器局部快路，与 RD4.1–RD4.4 文件不重叠，
  默认仍按单切片推进。
- 每片保持可逆；一片不达标可以只留探针和失败数据，不改默认行为。

## 4. 验收与度量口径

- 每个切片用同一探针、同一机器、同一端口做 before/after，记录：滚动/非滚动 p50/p95、
  present 脏区面积或 bbox、present 次数、事件循环样本、相关调用链样本、测试结果。
- 按 [debugging.md](../debugging.md) 的打磨口径：至少一项改善、没有 >10% 回归；
  不设新的 p95 数值门禁，不接 CI。
- GUI 变化要有真实窗口或离屏 frame 证据；RD4.1 的残影/空白风险要求至少一次真实窗口
  验收，RD4.2 必须真实显示驱动对照。
- 修改 `eikonal.clim` 时跑其核心/raster/SDL3 套件，更新 `dev/deps.sexp` 的 pin；
  修改应用时跑 `make test`、`make test-fast` 与相关离屏探针。命令与数字写回 §6。

## 5. 不做 / 风险

- **不做**：引入 HarfBuzz/Pango 或任何文字整形库（已确认不是当前效率杠杆）；重写
  document 模型、排版、字体映射、交互语义；重写 SDL 事件循环或线程模型；为动画/图形
  重写 GPU 渲染栈；加 CI/门禁。
- **风险**：
  - RD4.1 漏报脏区会让屏幕停在旧帧或拼贴（历史上正是这类问题），必须用像素等价和
    真实窗口滚动验收；必要路径保留整 pane 作为保守回退。
  - RD4.2 的硬件呈现依赖驱动，离屏 offscreen 不能代表真实显示器；只按真实窗口数据决定
    默认端口。
  - RD4.3 会触及记录坐标和 band 索引，presentation 命中/describe 容易回归；优先工具层
    快路，应用层偏移方案需要单独确认。
  - RD4.4 的 redisplay 可能承担 expose/overlay 职责，不能仅凭样本占比删除。
  - RD4.5 的 AA 像素差异和 cap/join 语义敏感；快路条件过窄时应接受低收益。

## 6. 待确认

- [ ] RD4.2 是否允许改默认端口；若改，默认放在应用层还是 `eikonal.clim` 搜索顺序，
      以及渲染器不可用时的回退策略。
- [ ] RD4.3 优先工具层批量平移原语，还是允许应用层改成视图偏移（后者改动更大）。
- [ ] RD4.4 若确认命令循环重复 redisplay，是否允许让已增量绘制的 pane 跳过该次回放。
- [ ] 是否给本轮设置相对目标（例如 present 脏区面积、滚动 p95），默认只记录前后数字，
      不新增数值门禁。

## 7. 记录

2026-12-20：新建任务，未开工。已登记本文 §1 的离屏基线（2944 samples；滚动 p50/p95 =
7/18 ms）。未修改代码；工作树当前 `eikonal.clim` 为 `03f085b`，`dev/deps.sexp` 仍 pin
`1e41148`，后续改工具层时需同步 pin。

2026-12-20：RD4.1 测完。`document-surface-blit-scroll` 末尾无条件补报整 pane 的调用移除
（`copy-area`、露出带擦底/display、decoration 都自己上报）。新探针
`check-scroll-dirty-region` 在 400 行/60 步（38 滚动步）下验证整 pane notify 38→0、像素与
整块刷新差 0；但 present 面积仍为 633916（pane 610812 + info 条）、p50/p95 约 12ms 不变。
原因是搬运目的区（height−distance）加露出带/光标区本就覆盖整个 pane，故本片只保留了
去冗余补报的清理，性能目标需窗口表面跟随滚动或硬件呈现才能达到。相关探针与
`check-caret-editor-scroll` / `check-scroll-display-erases` / `check-page-reuse` /
`check-caret-scroll-stream-ghost`、`make test`/`test-fast`/`smoke` 均通过；未做真实窗口 L3。

2026-12-21：RD4.2 完成。环境：TRX40 / AMD Ryzen Threadripper 3990X、SBCL 2.6.0.debian、
SDL3 3.4.2、NVIDIA RTX 3090（本会话 `nvidia-smi` 不可用，SDL3 `:sdl3-hw` 的
renderer driver 由程序自动选择）；同一 `profile-editor-caret-long.lisp` 用
`EIKONAL_PROFILE_PORT=soft|hw` 与 `EIKONAL_PROFILE_VIDEODRIVER=offscreen|x11|wayland`
运行，300 步光标里 278 步带动滚动：

| 驱动 | 端口 | 滚动 p50/p95 ms | user CPU (s) | sys CPU (s) | wall (s) | samples |
| --- | --- | --- | ---: | ---: | ---: | ---: |
| offscreen | soft | 8 / 19 | 14.22 | 4.10 | 12.12 | 2910 |
| offscreen | hw | 6 / 18 | 7.98 | 3.57 | 11.76 | 2235 |
| X11 (:0) | soft | 7 / 18 | 14.24 | 3.77 | 12.15 | 2435 |
| X11 (:0) | hw | 6 / 18 | 15.30 | 3.56 | 11.83 | 2273 |
| Wayland | soft | 9 / 20 | 15.00 | 3.95 | 72.83 | 3234 |
| Wayland | hw | 6 / 18 | 15.02 | 3.82 | 71.81 | 2437 |

硬件端口在三类驱动下 p50 都是 6ms（软件 7–9ms），p95 不高于软件；offscreen 的 user CPU
明显更低。Wayland 的 wall 含显示服务器空闲等待，user/sys 与 X11 同量级。两种显式端口
都可用且稳定，因此默认选择改为依赖 eikonal.clim 的搜索顺序：
`*server-path-search-order* = (:sdl3-hw :sdl3-soft :null)`，`find-port` 在硬件端口创建失败
时回退到软件端口，显式 `(:sdl3-soft)` / `(:sdl3-hw)` 保持可用；默认不放应用层是为了
让 CLIM 的所有调用方共享同一规则。eikonal.clim 改到 `cebfd3c`，`dev/deps.sexp` 的
eikonal.clim pin 同步为 `cebfd3c`。`eikonal.clim/test`、`eikonal.clim.raster-image/test`、
`eikonal.clim.sdl3/test` 通过；应用默认端口下 `make smoke`、`make normal-check` 5/5 通过，
真实 X11 与 Wayland 的 `check-ny1-real-window` 各 5/5；README 与 SDL3 README 同步。

2026-12-21：RD4.4 调查完成（保留现有行为，不改代码）。同一 profile 的 graph 显示
`DOCUMENT-SURFACE-APPLY-CARET` 下 `DOCUMENT-SURFACE-REPAINT-CARET-MOVE` 约 705 samples、
`REDISPLAY-FRAME-PANE` 约 442 samples；后者来自 `DOCUMENT-SURFACE-CARET-MOVED` →
`REFRESH-EDITOR-INFO-PANE` → `REFRESH-INFO-PANE` → `redisplay-frame-pane :force-p t`，
目标是独立的底部 info 窗格（刷新行号/路径），不是刚做完增量绘制的正文 pane 的重复
回放。该 redisplay 是必要路径（删除会让状态行停旧），因此本片只留调查记录，不改行为。
可复现命令即 RD4.2 的 profile 命令（例如
`EIKONAL_PROFILE_PORT=soft EIKONAL_PROFILE_VIDEODRIVER=x11 sbcl --non-interactive --load
dev/probes/profile-editor-caret-long.lisp`）。

2026-12-21：RD4.6 完成。`extensions/render/utilities.lisp` 的 `expand-value`
fill-form 增加「背景 alpha = #xff」快路：用 `%lerp` 直接合成 RGB、alpha 固定 #xff，
跳过通用 blend 的 gamma 计算与整数除法；背景透明、半透明 ink、flip ink 与其它
design 仍走原 `octet-blend-function*`。同一 soft/offscreen profile（400 行、300 步、
278 个滚动样本）缓存 FASL 后对照：`SOFT-RENDER-COMPOSITE-GLYPHS` 采样
108/2910（3.7%）→ 73/2780（2.6%），`OCTET-BLEND-FUNCTION*` 43（1.5%）→ 无采样；
滚动步 p50 8→8ms、p95 19→18ms；探针的像素一致性检查差 0。eikonal.clim 改到
`a14c31e`，`dev/deps.sexp` 的 eikonal.clim pin 同步为 `a14c31e`；
`eikonal.clim/test`、`eikonal.clim.raster-image/test`、`eikonal.clim.sdl3/test` 通过，
应用侧 `make normal-check` 5/5 通过。

2026-12-21：RD4.5 完成。`extensions/render/backend/medium.lisp` 给水平/垂直线的
butt/no-end-point、无 dash 线型直接构造与 `stroke-path` 等价的多边形，矩形边框在
miter 且线宽小于边长时直接构造 strokes 的两个轮廓，其余 cap/join/dash/非轴对齐/超粗
都回退原来的通用 stroke。`backends/rasterimage/test/output-to-image.lisp` 新增
`axis-aligned-stroke-pixel-parity`：把旧路径（`stroke-path` + `%medium-stroke-paths`）
逐像素对照新路径，覆盖水平/垂直、奇偶线宽、1.5px/半像素坐标、square/round 回退、
非轴对齐与超粗矩形；96/0 通过。同一 soft/offscreen profile（400 行、300 步、278 个
滚动样本，已缓存 FASL）：`AA-STROKE-PATHS` 194/2843（6.8%）→ 163/2804（5.8%），
`%STROKE-PATHS` 206→166；滚动步 p50 8→7ms、p95 18→19ms。eikonal.clim 改到
`29b9c17`，`dev/deps.sexp` 的 eikonal.clim pin 同步为 `29b9c17`；
`eikonal.clim/test`、`eikonal.clim.raster-image/test`（96/0）、`eikonal.clim.sdl3/test`
与 `make normal-check` 5/5 通过。

2026-12-21：RD4.3 完成（选择 setter 快路；没有新增直接槽批量原语，也没有改应用层
视图偏移）。改动三处：

- `with-output-record-offset` 宏在读取旧位置时直接调用
  `bounding-rectangle-position`；当前仓库里 `output-record-position` 只有
  `basic-output-record` 上的一个方法，且就是返回 `bounding-rectangle-position`，因此
  对现有记录类型等价，所有使用该宏的 setter 都省掉一次泛型分发。
- `displayed-output-record` 的 `(setf output-record-position) :around` 先在流上
  `stream-redisplaying-p` 为真时才读旧包围盒并传播 `propagate-to-updating-output`；
  非 redisplay 的增量重画/历史平移直接 `call-next-method`。
- `gs-ink-mixin` 的 `(setf output-record-position) :before` 对位置无关的
  `color` / `opacity` / `uniform-compositum` / `standard-flipping-ink` /
  `indirect-ink` 跳过 `transform-region`（这些 design 的 translation 变换本来也会
  返回原对象）。

涉及类：`basic-output-record`、`compound-output-record` /
`standard-tree-output-record`、`coord-seq-mixin`、`displayed-output-record`、
`gs-ink-mixin`，以及所有用 `with-output-record-offset` 的 setter（`draw-point`、
`draw-line`、`draw-rectangle`、`draw-ellipse`、`clipping-output-record`、
`gs-transformation-mixin` 等）。不适用路径：非 displayed 记录没有 bbox/传播分支；
redisplaying stream 上的 displayed 记录仍走旧 bbox 与 updating-output 传播；
图案/非恒定 ink 仍走 `transform-region`；compound 递归、`coord-seq`、各类坐标槽更新、
band 索引和 extent 语义全部保持原样；也没有引入新的公开协议。只做了 setter 层的
内部快路，没有把应用层改成“只记视图偏移”。

同一 soft/offscreen profile（400 行、300 步、278 个滚动样本，缓存 FASL）：
`DOCUMENT-SURFACE-TRANSLATE-CONTENT` 总样本 314/2804（11.2%）→ 268/2831（9.5%）；
`OUTPUT-RECORD-POSITION-STAR` EMF 339（12.1%）→ 286（10.1%）；
`displayed-output-record` :around 132（4.7%）→ 102（3.6%）；
`gs-ink-mixin` :before 34（1.2%）→ 25（0.9%）；滚动 p50 7→7ms、p95 19→18ms。
`eikonal.clim/test` 2236/0、`raster-image/test` 96/0、`sdl3/test` 180/0；
应用侧 `make normal-check` 5/5。交互/平移探针：
`check-caret-code-scroll-selection` 6/0、`check-document-scrollbar-gadget` 5/0、
`check-page-reuse` 6/0、`check-scroll-display-erases` 4/0、
`check-caret-editor-scroll` 6/0、`check-hit-test-fallback` 4/0、
`check-object-hit-test` 11/0、`check-block-record-ink-presentation` 8/0、
`check-selection-single-truth` 40/0。`check-block-click-translator` 与
`check-sdl-click-translator` 的点击后 caret 不动在同一工作树（去掉 RD4.3 改动）下也
同样失败，属于既有问题，不是本片回归；`check-selection-single-truth` 曾出现过一次
`DOCUMENT-SURFACE-CACHE-MISMATCH` 的偶发失败，随后连续 3 次 40/0，未能在基线复现。
eikonal.clim 改到 `5ade304`，`dev/deps.sexp` 的 eikonal.clim pin 同步为 `5ade304`。

| 切片 | 状态 | 改动文件 | 验证命令与结果 | 遗留 |
| :--- | :--- | :--- | :--- | :--- |
| RD4.1 | 已测，性能目标未达（保留清理） | `code/gui/clim-esa/document-surface-repaint.lisp`（移除 blit-scroll 末尾整 pane 补报）；新增 `dev/probes/check-scroll-dirty-region.lisp`，加入 `dev/probes/run-all.sh` | 离屏 400 行/60 步（38 滚动步）：整 pane notify 38→0，像素与整块刷新差 0；但 present 面积 633916（pane 610812 + info 条）前后不变、p50/p95 约 12ms 不变；`check-caret-editor-scroll` 6/0、`check-scroll-display-erases` 4/0、`check-page-reuse` 6/0、`check-caret-scroll-stream-ghost` 3/0；`make test` 388/0、`make test-fast` 通过、`make smoke` 通过 | 搬运目的区（height−distance）+ 露出带/光标区本就在并集上覆盖整个 pane，单靠去掉补报不能缩小 present；要缩小需窗口表面跟随滚动或改走硬件呈现（RD4.2 对照）；未做真实窗口 L3 验收，只有离屏证据 |
| RD4.2 | 完成 | `dev/probes/profile-editor-caret-long.lisp`（端口/显示驱动选择）、`../eikonal.clim/silex/windowing/ports.lisp`、`../eikonal.clim/README.md`、`../eikonal.clim/backends/sdl3/README.org`、`dev/deps.sexp` | 6 组同探针对照（offscreen/X11/Wayland × soft/hw）：hw p50 6ms、sw 7–9ms；p95 hw 17–18、sw 18–20；真实 X11/Wayland 都能创建并完成 300 步；默认搜索顺序改 `:sdl3-hw`→`:sdl3-soft`→`:null` 且创建失败回退；eikonal.clim 三套件通过；`make smoke`/`normal-check` 通过；真实 X11/Wayland `check-ny1-real-window` 5/5 | renderer driver 名称未采集（`nvidia-smi` 不可用、SDL3 自动选择）；Wayland wall 含显示服务器等待；没有自动化测试覆盖回退分支 |
| RD4.3 | 完成（setter 快路） | `../eikonal.clim/toolkits/clim/extended-output/output-record.lisp`、`../eikonal.clim/toolkits/clim/extended-output/redisplay.lisp`、`dev/deps.sexp` | `with-output-record-offset` 直接读 bounding rect、displayed 非 redisplay 跳过 bbox/传播、gs-ink 常量 design 跳过 transform-region；soft/offscreen profile translate 314/2804→268/2831、setter 339→286、displayed 132→102、gs-ink 34→25；`eikonal.clim` 三套件通过；`make normal-check` 5/5；交互/页复用/像素探针通过（两个 click 探针失败为基线既有） | 未做直接槽批量原语/应用层视图偏移（风险更高，当前收益已足够）；非 displayed / redisplaying / 图案 ink / coord-seq 等路径保持原行为；一次偶发 cache mismatch 未复现 |
| RD4.4 | 完成（调查结论：保留） | 无生产代码改动（profile 探针复用 RD4.2 参数） | profile graph 定位触发源：`DOCUMENT-SURFACE-CARET-MOVED` → `REFRESH-EDITOR-INFO-PANE` → `REFRESH-INFO-PANE` → `redisplay-frame-pane :force-p t` 刷新独立 info 窗格；不是正文 pane 增量重画后的重复全量回放，删除会让状态行停旧；保留行为并记录 | 若以后要省这部分，应做 info 窗格的增量更新，不在本片范围 |
| RD4.5 | 完成 | `../eikonal.clim/extensions/render/backend/medium.lisp`、`../eikonal.clim/backends/rasterimage/test/output-to-image.lisp`、`dev/deps.sexp` | 轴对齐直线/矩形边框精确多边形快路 + 回退；新像素对照测试 96/0；soft/offscreen 同 profile `AA-STROKE-PATHS` 194/2843→163/2804、p50 8→7ms、p95 18→19ms；`make normal-check` 5/5 | 其他非轴对齐/曲线/非 miter 仍走通用 stroke；未在 2× 屏上单独复测；Wayland 大 wall 属显示服务器等待（见 RD4.2） |
| RD4.6 | 完成 | `../eikonal.clim/extensions/render/utilities.lisp`、`dev/deps.sexp`、`dev/probes/profile-editor-caret-long.lisp`（共用探针） | 背景 alpha=#xff 时用 `%lerp` 快路，透明/其它走原路径；soft/offscreen 同探针 glyph 合成采样 108/2910→73/2780，`OCTET-BLEND-FUNCTION*` 43→无采样；p50 8→8ms、p95 19→18ms；像素差 0；eikonal.clim 三套件通过；`make normal-check` 5/5 | 未在 2× 高分屏上单独复测；`nvidia-smi`/driver 名称仍不可查（见 RD4.2） |
