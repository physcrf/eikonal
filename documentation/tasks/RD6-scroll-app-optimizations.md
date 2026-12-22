# RD6 无框架滚动优化：应用侧 GC 与重画

> 状态：`completed`（RD6.1–RD6.4 已实现/复测；待效果确认）（2026-12-22 立案）。
> 来源：作者 2026-12-22 讨论「为什么 LaTeX PDF 浏览顺滑、eikonal 卡顿」后明确：
> 先只做**不改 `eikonal.clim`** 的优化，并写进 tasks。
> 范围：只改 eikonal 应用侧（document surface、状态栏/信息条、事件与缓存路径）；
> 目标是无框架改动地消掉滚动/输入的 GC 离群与重复工作，不改排版、document、
> 字体、布局或交互语义。若某项优化必须动 `eikonal.clim` 的 present/tile/焦点
> 接口，另立框架任务，不在本任务里夹带。
> 不做：tile/slab 纹理、GPU 文本/路径、异步栅格化、整帧上传改成纹理坐标滚动、
> 新的 CLIM API、改变的像素输出、降低绘制质量、以全局 GC 调参代替消除分配。
> 相关：[RD5 滚动/输入基线与剩余结论](RD5-scroll-repaint-tail.md)、
> [profile-editor-caret-long.lisp](../../dev/probes/profile-editor-caret-long.lisp)、
> [key-latency.lisp](../../dev/tools/key-latency.lisp)、
> [document-record.lisp](../../code/gui/clim-esa/document-record.lisp)、
> [document-surface-repaint.lisp](../../code/gui/clim-esa/document-surface-repaint.lisp)、
> [document-surface-scroll.lisp](../../code/gui/clim-esa/document-surface-scroll.lisp)、
> [document-surface-paint.lisp](../../code/gui/clim-esa/document-surface-paint.lisp)、
> [gui.lisp](../../code/gui/clim-esa/gui.lisp)、
> [ui-icons.lisp](../../code/gui/clim-esa/ui-icons.lisp)。

## 0. 一句话

RD5 已经在不改框架的情况下把普通滚动步降到约 4–9ms；剩余体感代价主要是
**每次滚动平移 retained history 的 Lisp 分配触发 GC**、以及状态栏/信息区等每步
重复的文本/测量/重画工作。本任务只清这些应用侧成本，目标是让日常滚动不再出现
周期性 15–50ms 离群，并把 p95 稳定压到接近基础步；不追 PDF 阅读器的 tile/GPU
上限。

## 1. 基线与定位（2026-12-22）

- RD5.2 后，300 步/278 滚动步的实测（nearest-rank p95）：
  - offscreen：p50/p95/max = 4/4/17ms，≥10ms 步 5，GC 54ms；
  - X11：4/5/17ms，≥10ms 步 6，GC 52ms；
  - 2× offscreen：7/9/50ms，≥10ms 步 6，GC 92ms；
  - Wayland：5/6/41ms，≥10ms 步 5，GC 95ms。
- 普通滚动已经 `refresh=0`、`rebuild=0`；页面复用和 blit-scroll 快路都在，不是
  每步重新排版。RD5 结论：剩余离群采样集中在
  `document-surface-translate-content` 的 retained history 整棵平移；状态栏
  图标位图缓存已消掉一轮分配尖峰。
- 每步仍走的状态栏/信息条/滚动条重画、文本宽度测量、字符串生成等尚未逐项核算；
  它们属于应用侧绘制路径，可在不动 CLIM 的前提下减少分配和重复工作。
- present 面积仍接近整窗（搬运目的区 + 露出带 + 光标区），这部分上限归
  `eikonal.clim` 的呈现层；本任务不通过改 present 来凑数，只验证应用侧成本下降后
  现有呈现路径是否已经够顺。
- `document-surface-translate-content` 每次把 history 根记录按滚动差
  `setf output-record-position`，compound record 递归平移子记录并刷新 band 索引；
  这是当前最明确的剩余应用侧分配点。

## 2. 目标与非目标

目标：

- 在不改 `eikonal.clim` 的前提下，测出并消掉滚动/光标移动热路径上剩余的主要
  分配和重复重画；目标是减少 GC 次数/时长与 ≥10ms 步，而不是只让平均值好看。
- 优先做“少做工作”：延迟不必要的 history 平移、缓存稳定文本/测量结果、避免每步
  重建相同字符串/对象。
- 保持像素、presentation/hit-test 坐标、页面复用、滚动条、光标/选区、IME、
  折叠/装饰全部等价；所有快路都有回退路径。
- 每个改动先用现有 profile/key-latency 证明收益，再保留；没有收益就记录后放弃。

非目标：

- 不改 `eikonal.clim`（包括其 `internals`、backend、present、纹理上传、
  damage 队列、焦点 API）；需要这些时另立任务。
- 不做 tile/slab/页面纹理缓存、异步光栅化、GPU 文本、流式只上传露出带；
  不承诺 PDF 阅读器级的 60fps 上限。
- 不改 document 模型、排版算法、字体映射、布局/焦点协议、命令语义；不降低字体/
  抗锯齿/选择/caret 质量，不删现有功能或隐藏内容。
- 不用改 SBCL 全局 GC 参数作为主要方案；不把离屏探针结果当作真实交互验收。

## 3. 候选优化与边界

### 3.1 retained history 平移延迟/减量

当前 [document-record.lisp](../../code/gui/clim-esa/document-record.lisp) 的
`document-surface-translate-content` 在每个滚动步移动 history 根。候选：

- 在“只搬像素、不立刻重放/命中的”滚动路径里，先只记录当前 `scroll` 与
  `recorded-scroll` 的差，把 history 平移延迟到真正需要屏幕坐标的操作前：
  `document-surface-replay-content`、指针 hit-test/presentation 查询、选区/
  装饰需要坐标的路径、页面重建/重新录制前。
- 建立一个唯一的同步入口（例如 `document-surface-sync-retained-history`），
  所有需要 history 屏幕坐标的地方先调用；不能靠每个调用点各自记得。
- 编辑/换页/窗口 resize/主题或字体变化/清 history 时清掉 pending 差量，不能把
  旧坐标混进新 record；滚动条/光标不依赖 history 的路径不被迫同步。
- 若延迟后仍有分配，再评估是否能以更小粒度移动或复用已有记录；不要求为了让一个
  快路变快而引入第二棵记录树或第二份正文。

### 3.2 状态栏/信息条/滚动条的每步工作

- 用 profile 确认状态栏文本、`status-bar-text-width`、字符串拼接、分段测宽等每步
  的 consed 字节；能在应用侧稳定的测量/字符串缓存就缓存，缓存须按
  `text-style`、字符串、字体/主题/缩放、DPI 与 pane 字体等 owner 变化失效。
- 只在内容实际变化时重画或重算状态栏段，避免光标/滚动只改一个值时重建整条；
  不绕过既有 `display-message`/模式行/错误显示语义。
- 滚动条 thumb 的 geometry/状态若每步重复计算，可缓存稳定输入；几何仍要与
  `document-surface-scroll-value` 同一来源，不新建第二份滚动真值。

### 3.3 输入与帧合并

- 现状已有 `document-surface-scroll-pending-p` 的滚动合并；复测真实滚轮/连续事件
  下是否仍有“中间帧做完整工作、最后一帧再做一次”的情况。
- 只在应用事件处理层合并/推迟工作，不改 CLIM 事件循环；合并不得吞掉最终滚动
  位置、不得丢 Esc/点击/键盘事件、不得让 caret/选择停在旧位置。
- 观察 60Hz 下的帧预算；如果应用侧已经 <10ms 但仍感知卡顿，记录为 present 层
  上限并转框架任务，不在本任务用休眠/丢弃事件伪造顺滑。

### 3.4 其他按 profile 驱动的点（不乱开）

- 只有采样或 consed 计数指向的路径才改；优先公共热路径，不给每个小函数加缓存。
- 任何缓存都写清 owner、失效条件和上界；不得保存 document 节点/窗口对象的悬空
  引用导致泄漏。
- 如果发现某个问题是 CLIM 内部行为（例如输出记录平移本身无法避免地分配），记录
  证据并转入“框架优化”候选，不在本任务改 `eikonal.clim`。

## 4. 切片与验收（默认一次一个）

### RD6.1 无框架基线复测（先做，只测量）

- 用现有 `profile-editor-caret-long.lisp` 和 `key-latency.lisp` 重跑 offscreen、
  X11、Wayland、2×；记录 p50/p95/max、≥10ms 步、GC 次数/时长、consed 与每步
  refresh/rebuild/page-changed。
- 采样确认：现在剩余离群是否仍集中在 history 平移，状态栏/信息条/滚动条各占多少
  consed；把结果写回本页，决定 RD6.2/6.3 的具体优先级。
- 验收：不改生产代码；探针可重复；记录环境（驱动、HiDPI、文档规模）。

### RD6.2 延迟 retained history 平移（按 RD6.1 结论）

- 引入唯一 pending-scroll/同步入口，让纯滚动像素搬运不立刻递归平移整棵 history；
  replay、指针/hit-test、presentation、选区/装饰、页面重建前同步。
- 验收：GB 级 GC 离群减少（或至少 GC/consed 明显下降），≥10ms 步减少；
  `check-page-reuse`、`check-caret-editor-scroll`、
  `check-scroll-display-erases`、`check-caret-scroll-stream-ghost`、
  `check-scroll-dirty-region`、`check-selection-single-truth`、
  `check-hit-test-fallback` 通过；滚动/点击/选择/拖动滚动条像素等价；无
  `WINDOW-CLEAR` 新路径。

### RD6.3 状态栏/滚动条每步分配与重画收敛（按 RD6.1 结论）

- 缓存稳定测量/字符串，减少每步重复文本/宽度计算；能只重画变化段时再减少绘制，
  否则至少消除分配。
- 验收：状态栏/模式行/错误/caret 位置的视觉和语义不变；profile 的 consed/GC 与
  ≥10ms 步下降；`check-chooser-*` 不因状态栏重画误伤。

### RD6.4 输入/滚动合并与最终验收

- 复测连续滚轮/键盘/指针事件；若仍有中间整帧工作，限制在应用事件层合并；
  不改 CLIM 事件循环。
- 验收：真实 X11/Wayland 和 2× 各跑 300 步 profile；普通步 p95/离群不退化；
  应用侧达到“日常不卡”的目标；剩余 present/纹理上限明确留给框架任务，不在
  本页声称解决。

## 5. 不变量与停止条件

- **零框架改动**：`eikonal.clim/` 工作树无 diff；若某项收益必须先改 CLIM，
  停止该项并另立框架任务。
- **唯一真值**：history 的坐标、滚动量、页面缓存、光标/选区仍只有一个所有者；
  延迟只改变“何时移动记录”，不引入第二份布局/内容/滚动状态。
- **语义等价**：点击命中、presentation、选区、拖拽、滚动条、IME、撤销/重做、
  换页、窗口 resize、主题切换后的像素与行为一致；快路失败必须回退。
- **质量不降**：不降低字体/抗锯齿/装饰质量，不删 caret/选区/状态栏信息，不用
  全局 GC 参数或丢弃事件换数字。
- **度量口径**：GC/consed 受环境噪声影响，记录原始数据与重复次数；不设门禁，
  以真实窗口体感确认。

## 6. 待确认

- RD6.1 之后是否接受“延迟 history 平移”较复杂的状态同步；若收益很小，
  优先做无状态的小缓存而不是引入 pending 状态。
- 状态栏缓存是否值得做（RD5 的图标缓存已消掉大头）；若剩余只是 <2ms 的分配，
  记录后关闭该项。
- 是否需要同时记录“框架上限”任务页（tile/present 层），把应用侧达不到的剩余
  卡顿明确交接；本任务不预先开。

## 7. 记录

- 2026-12-22：立案为 `design`；只做无框架优化的范围和切片设计，未改生产代码。
- 2026-12-22：RD6.1 无框架基线复测（不改生产代码）。环境：SBCL
  2.6.0.debian、SDL3 3.4.2、400 行纯文本、300 步（278 个滚动步），nearest-rank
  p50/p95。结果：

  | 驱动 | p50/p95/max ms | ≥10ms 步 | GC ms（有 GC 的步） | consed bytes | refresh/rebuild/page |
  | :--- | :--- | :--- | :--- | :--- | :--- |
  | offscreen | 4/5/17 | 6 | 54（5 步） | 285,311,440 | 0/0/7 |
  | 2× offscreen | 7/9/44 | 8 | 90（6 步） | 316,689,136 | 0/0/7 |
  | X11 | 4/5/38 | 6 | 118（6 步） | 285,065,440 | 0/0/7 |
  | Wayland | 5/6/59 | 6 | 102（6 步） | 285,305,440 | 0/0/7 |

  22 个非滚动步：p50 1–3ms、p95 2–4ms、max 5–9ms，无 ≥10ms、无 GC。普通滚动
  仍无 refresh/rebuild，跨页仍 7 次；离群步与 GC 仍然对齐。sb-sprof（1ms，1784
  样本）flat/graph 里 `DOCUMENT-SURFACE-TRANSLATE-CONTENT` 累计 248 样本（13.9%），
  `DRAW-EDITOR-STATUS-BAR` 累计 53（3.0%）；`OUTPUT-RECORD-POSITION` 的 setf
  家族占主要热点。分配归属（consed 按函数）现有探针未分项，只记录每步总 consed；
  但采样仍把最大应用侧成本指向 retained history 平移，RD6.3 的状态栏/滚动条
  优先级低于 RD6.2。`key-latency.lisp` 最初的每键 33s 超时后来查明是环境里没有
  `DEEPSEEK_API_KEY`，chat input sheet 被禁用，键没有进入 chat buffer；用一次性
  dummy key 启用输入（不发送消息、不联网）后重跑，20 键：0 条对话端到端中位
  10ms/最小 2ms/最大 16ms，60 条对话中位 7ms/最小 3ms/最大 29ms；
  `EIKONAL_PROFILE_KEYS=1` 时插入命令从热身后的 13ms 降到 4–5ms/键。下一步按
  结论实施 RD6.2（延迟历史平移）并在同环境复测；RD6.3/6.4 条件未触发。
- 2026-12-22：RD6.4 输入/滚动合并复测与最终验收。事件合并沿用现有应用层机制：
  `document-surface-scroll-pending-p` 只在队列里还有后续滚动事件时先改模型、
  最后一步落帧；键盘自动重复由现有 repeat-count 合并，命令层按计数执行一次；
  本切片不改 CLIM 事件循环、不改滚动/输入语义。探针：
  `check-key-repeat-coalesce` 12/12（纯 repeat 突发只留一个 key-press、count 累加、
  keyup 清理；命令层 5 次/1 次正确）、`check-document-scroll-integer` 4/4、
  `check-document-scrollbar-gadget` 5/5、`check-thin-scroll-bar` 3/3、
  `check-caret-code-scroll` 6/6。真实 chat 输入端到端（dummy key 仅启用输入，
  20 键）：0 条对话中位 10ms/最小 2ms/最大 16ms，60 条对话中位 7ms/最小 3ms/
  最大 29ms；`EIKONAL_PROFILE_KEYS=1` 后段插入命令 4–5ms/键。最终四驱动
  RD6.3+ 状态 300 步 profile（括号为 RD6.1 基线）：
  offscreen p50/p95/max 3/3/44（4/5/17），≥10ms 2（6），GC 50ms/2 步（54/5），
  consed 101.4M（285.3M）；2× p50/p95/max 6/8/25（7/9/44），≥10ms 4（8），
  GC 28ms/2 步（90/6），consed 133.1M（316.7M）；X11 p50/p95/max 2/2/52
  （4/5/38），≥10ms 2（6），GC 90ms/2 步（118/6），consed 101.0M（285.1M）；
  Wayland p50/p95/max 5/6/60（5/6/59），≥10ms 2（6），GC 69ms/2 步（102/6），
  consed 102.7M（285.3M）。结论：consed 降约 64%，p95 改善或持平，≥10ms 步
  和 GC 次数明显下降，普通滚动/键入中位在 2–10ms；但 offscreen/X11/Wayland
  仍有单次 44–60ms 的 GC 停顿，不能宣称周期性大停顿已消除。该剩余是 GC 停顿，
  不是 present/纹理上限；应用侧这一轮已按计划完成，继续下降需要另立 GC/输出
  记录存活体积调查（或框架任务），本任务不夹带。`check-scroll-display-erases`
  S1/S2 对照仍受 chat transcript 当前状态影响，需 chat 稳定后复核。
- 2026-12-22：RD6.2 落地并保留。`document-surface.lisp` 增
  `content-pending-scroll`；`document-record.lisp` 把
  `document-surface-translate-content` 改为只记目标，新增
  `document-surface-sync-retained-history` 与
  `document-surface-content-effective-scroll`；`replay-content` 前同步，
  `document-surface-cursor-at-pixel`、指针按下/移动、CLIM 的
  `frame-find-innermost-applicable-presentation` /
  `frame-input-context-button-press-handler` 钩子先同步；滚动快路比较改用
  effective-scroll，页面重录/wrap 清 pending。`document-surface-display` 落帧后
  记录目标但继续推迟平移。新增
  `dev/probes/check-deferred-history-sync.lisp` 3/3（滚动后 pending=260、
  record=0，命中后 pending 清零、record=260）。四驱动同负载复测（RD6.1 → RD6.2）：
  offscreen p50/p95/max 4/5/17→3/3/57，≥10ms 6→2，GC 54→65ms（GC 步 5→2），
  consed 285.3M→101.6M；2× offscreen 7/9/44→6/8/24，≥10ms 8→5，GC 90→27ms
  （6→2），316.7M→133.3M；X11 4/5/38→2/2/55，≥10ms 6→2，GC 118→66ms（6→2），
  285.1M→100.9M；Wayland 5/6/59→5/6/48，≥10ms 6→2，GC 102→54ms（6→2），
  285.3M→102.5M。consed 降约 64%，p95 改善或持平，GC 次数稳定减到 2；但单次
  最大停顿仍在 offscreen/X11/Wayland 约 48–57ms（offscreen GC 总时长略升），
  这是后续 RD6.4/框架评估的遗留，不能宣称已消除周期性大停顿。探针：
  `check-page-reuse` 6/6、`check-caret-editor-scroll` 6/6、
  `check-scroll-dirty-region` 5/5、`check-caret-scroll-stream-ghost` 3/3、
  `check-selection-single-truth` 40/40、`check-hit-test-fallback` 4/4、
  `check-formula-retained-translation` 3/3、`check-caret-editor-text-scroll` 6/6、
  `make test`（388，0 失败）与 `make smoke` 通过。
  `check-scroll-display-erases` 的 display-vs-full 通过，但 S1/S2 整块刷新对照
  差 0（chat transcript 当前两次滚动落点相同），需在 chat 模块稳定后复核；本轮
  未能据此判定是否与 RD6.2 平移延迟相关。RD6.3/6.4 仍未开工。
- 2026-12-22：RD6.3 状态栏宽度缓存落地。`gui.lisp` 的 `info-pane` 增
  `status-text-width-cache`（equal hash，上界 512）与 style/epoch/scale 三枚
  失效槽；`status-bar-text-width` 仅在未显式传 style 且 pane 为 info-pane 时
  按文本复用 `stream-string-width`，字体/主题 epoch、UI scale 或 pane 自己的
  text-style 变化时清空。滚动条部分复核现有 `document-surface-thin-scrollbar`
  的 `dispatch-repaint :around` 与 `document-surface-update-scrollbar-value`
  已经只同步滚动条自身区域、只改 gadget value，不新增改动。验证：
  `check-status-line` 12/12 且状态栏单次重画 50 次平均 0.40ms（旧日志
  1.40–1.48ms，参照值非本轮同树基线，不能单独归因于缓存）；
  `check-status-mode` 12/12、`check-info-bar-caret-line` 4/4、
  `check-info-bar-percent` 4/4、`check-status-permission` 5/5、
  `check-chat-info-narrow-effort` 7/7、`check-chat-status-font-size` 5/5。
  RD6.3 后 offscreen 复测：p50/p95/max 3/3/44，≥10ms 2，GC 50ms（2 步），
  consed 101.42M；与 RD6.2 的 3/3/57、2、65ms、101.56M 相比，consed 只降
  约 0.14M（在噪声量级），GC 最大停顿下降但仍是单次 40ms 级离群。缓存是低风险
  小收益，保留；RD6.4 和最终验收仍待做。
