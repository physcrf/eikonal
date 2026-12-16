# CM4 光标移动速度与流畅感

> 状态：**completed（待效果确认，2026-12-15）**。CM4.0–CM4.6 已落（未提交），
> 含永久探针与真实 X11 窗口验证；pin/提交仍待收尾。
> 按 [README](README.md) 默认一次只推进一个切片，结果写回 §5。

## 1. 为什么

用户 2026-12-14 报「光标上下移动卡顿」。离屏实测（2026-12-14，`SDL_VIDEODRIVER=offscreen`）：

| 场景 | 单步耗时 |
| :--- | :--- |
| 聊天转录 240 行代码块（加载 `eikonal.markdown`） | 35–45 ms |
| 主编辑区 400 行文本，带动整行的滚动 | 约 25 ms |
| 指针在窗格内、聊天代码块整块重录的兜底 | 约 875 ms |

根因：

- 代码块在 layout 里是**一个** `block-box`；旧遍历把块内 240 行全部交给叶子绘制，
  CLIM 裁剪只丢像素、不省 CPU。实测每步 4080 次 text-box 绘制。
- 长代码卡/气泡的圆角填充每次都构造整张卡片的路径。
- 主编辑区没有 `background-painter`，此前新加的 `blit-scroll` 快路不生效，
  光标带动滚动时每一步都整块重录。
- 原来的 `check-caret-move-cost` 没有加载 `eikonal.markdown`，量不到真正的
  code-block；主编辑区也没有对应探针。

## 2. 目标与非目标

目标：

- 主编辑区与聊天转录里，光标带动滚动上下移动时，典型单步 **< 16 ms**，像素与整块
  刷新一致，不留旧光标/旧文字。
- 长代码块、长气泡/卡片只重画可见带；不再为屏外内容付出绘制和记录成本。
- 指针停在窗格内、按住方向键、选区滚动等真实路径也可接受；不能只剩「鼠标移开才快」。
- 不改光标语义、布局和 document 模型；不新增永久门禁。

非目标：

- 不改变操作系统/SDL 的自动重复率本身，也不做光标平滑动画。
- 不重写 retained content/整页复用，不重新打开此前因残影被停用的路径。
- 不把 L2 离屏探针通过当成 L3 交互验收。

## 3. 切片

| 切片 | 状态 | 目标 | 落点/证据 |
| :--- | :--- | :--- | :--- |
| CM4.0 可见带绘制 | completed（未提交） | block/card 只画可见带；整页显示也按视口剪 | [paint-boxes.lisp](../../code/typesetting/clim/paint-boxes.lisp)、[paint.lisp](../../code/typesetting/clim/paint.lisp)、[document-surface-paint.lisp](../../code/gui/clim-esa/document-surface-paint.lisp)、[chat-presentation.lisp](../../code/gui/clim-esa/chat/chat-presentation.lisp) |
| CM4.1 主编辑区滚动快路 | completed（未提交） | 无 background-painter 的 surface 也走 blit-scroll | [document-surface-repaint.lisp](../../code/gui/clim-esa/document-surface-repaint.lisp) |
| CM4.2 指针在内滚动 | completed（未提交） | 指针在窗格内走快路，滚动条 thumb 轻量同步；p50≈9 ms | [document-surface-scroll.lisp](../../code/gui/clim-esa/document-surface-scroll.lisp) |
| CM4.3 选区滚动快路 | completed（未提交） | mark/selection 激活时也能滚动搬像素；不丢选区高亮、不残影；p50≈9 ms | blit-scroll 条件、选区 decoration 按视口/重画带裁剪、像素对拍 |
| CM4.4 重复键速度策略 | completed（未提交） | 慢帧时不丢移动步数，松键后不滑行；重复键按计数合并、keyup 清空 | `eikonal.clim` 事件队列/keyboard + eikonal `execute-frame-command`；repeat 探针 12/0 |
| CM4.5 通用 block-frame | completed（未提交） | 编辑器/预览的代码卡/表格/引用块框本身也按可见带裁剪 | [block-frames.lisp](../../code/typesetting/clim/block-frames.lisp)；主编辑区长代码块 p50 27→16ms、像素一致 |
| CM4.6 永久探针与活窗 L3 | completed（未提交） | markdown 代码块、主编辑区滚动、选区滚动各有可复跑探针；真实 X11 窗口 + 实际按键/鼠标/选区验证 | [check-caret-code-scroll.lisp](../../dev/probes/check-caret-code-scroll.lisp)、[check-caret-code-scroll-selection.lisp](../../dev/probes/check-caret-code-scroll-selection.lisp)、[check-caret-editor-scroll.lisp](../../dev/probes/check-caret-editor-scroll.lisp) |

### CM4.2 收口

指针在窗格内时滚动条可见；快路每步只更新 gadget value，不移动/缩放/raise 滚动条，
已把约 875 ms 的整块兜底降到 24–28 ms。收口时发现剩余成本是 gadget value 变化
经 immediate-repainting 把 6px 条带投影到顶层 sheet 重放；改用专用
`document-surface-thin-scrollbar` 子类，只同步重画滚动条自己的 sheet，并在
max/value 真变化时才写槽位。结果见 §5。

### CM4.3 收口

blit-scroll 原先要求 `mark`/`selection` 都为 NIL；Shift+方向键带动滚动时整块刷新
（实测约 850ms/步）。选区激活时也允许走快路，并把 selection decoration 限制在
视口/重画带内；像素对拍确认无旧选区碎片。

### CM4.4 收口

SDL 自动重复原先在队列已有同键 key-press 时直接丢弃重复事件；慢帧下会掉移动
速度。现在 key-press 事件带 `repeat-count`/`auto-repeat-p`，队列把同键 repeat
合并为计数，keyup 删掉纯 repeat 事件、把含原始按键的事件裁回 1；eikonal 命令层
按 `*current-gesture*` 的 repeat-count 执行命令。结果见 §5。

### CM4.5 收口

先量：主编辑区打开 240 行 markdown 代码块，光标带动滚动 21 步，p50 27ms、p95
48ms；把 `paint-block-frame` 临时改 no-op 后 p50 16ms，确认整块框绘制是主要
成本之一。于是把圆角填充/描边拆成椭圆、矩形、线，按 `*paint-clip-band*` 只画
可见部分：中段大矩形和竖边裁到带内，角与上下窄条只在带内出现；代码抬头、选择卡
阴影、引用/表格强调条、水平线、卡片行底色也按带跳过。结果见 §5。

### CM4.6 探针与活窗 L3

已落永久探针（都断言滚动步不走 `WINDOW-CLEAR`、非滚动步不整块重录、换完光标后
像素 == 整块刷新）：

- [check-caret-code-scroll.lisp](../../dev/probes/check-caret-code-scroll.lisp)：
  对话转录里 240 行 markdown 代码块，指针在窗格内。
- [check-caret-code-scroll-selection.lisp](../../dev/probes/check-caret-code-scroll-selection.lisp)：
  同上但选区激活。
- [check-caret-editor-scroll.lisp](../../dev/probes/check-caret-editor-scroll.lisp)：
  主编辑区 240 行 markdown 代码块，不装 background-painter（保留 block-frame）。

三条已加入 `dev/probes/run-all.sh`。冷启动活窗里按住方向键跨代码块、鼠标停在
窗格里、Shift 选区滚动各跑一次，截图/人工确认无残影；L2 绿不等价于 L3。结果
见 §5。

## 4. 约束与风险

- **像素是第一判据**：任何快路都以「换完光标后与整块刷新逐像素一致」收口；历史上
  本文件涉及的路径多次出现残影，不能只凭耗时下降接受。
- **不要重新打开整页复用开关**：`*document-surface-reuse-recorded-page*` 的残影历史
  仍在，本任务不碰它。
- **离屏窗口要显式加载可选包**：探针必须 `(ql:quickload "eikonal.markdown")`，否则
  代码块退化成普通文本，测不到 block-box / 代码卡。
- **CM4.2 的 SBCL 风险**：指针在内 + 手动同步滚动条的一次探针曾触发
  `Problem forcing cache flushes`（SBCL PCL）；同一探针复跑通过，暂不确定是否相关。
  真实 X11 窗口下重复跑 3 次未复现；若以后复现就回到「指针在内不走快路」的保守状态。
- **跨仓变更**：CM4.4 已改 `../eikonal.clim`（未提交）；提交后按规则更新 pin 并
  冷启动一次。CM4.0–CM4.3 只涉及 eikonal。
- **验证入口**：离屏探针 + `make test`（当前 388/0，TEST-OK）；不用永久门禁替代 L3。
- **既有红探针（CM4.5 之前就有）**：`check-block-record-pane` 8/2
  （history 里已有 1 条前置记录）和 `check-records-replay` 5/1（updating=0）；
  用 HEAD 的 `block-frames.lisp` 复跑同样失败，与本切片无关，留后续探针整理。

## 5. 结果

### CM4.0–CM4.1 完成、CM4.2 初版（2026-12-14，未提交）

改了哪些文件：

- [paint-boxes.lisp](../../code/typesetting/clim/paint-boxes.lisp)：block-box 子行按
  `*paint-clip-band*` 剪掉完全落在带外的行。
- [paint.lisp](../../code/typesetting/clim/paint.lisp)：新增并导出 `*paint-clip-band*`。
- [document-surface-paint.lisp](../../code/gui/clim-esa/document-surface-paint.lisp)：
  局域重画传 damage 带，整页重画传窗格视口带；整页录制仍保持内容原点语义。
- [chat-presentation.lisp](../../code/gui/clim-esa/chat/chat-presentation.lisp)：圆角
  气泡/代码卡按可见带裁剪；同时穿过上下两个圆角时回退整条路径。
- [document-surface-repaint.lisp](../../code/gui/clim-esa/document-surface-repaint.lisp)：
  blit-scroll 不再要求 background-painter，去掉指针在内的一刀切拒绝；结束时同步
  滚动条。
- [document-surface-scroll.lisp](../../code/gui/clim-esa/document-surface-scroll.lisp)：
  新增只更新滚动条 value 的轻量函数，避免每步 move/resize/raise。

实测：

- 240 行代码块的行数绘制从 4080 次 text-box/步降到约 50–70 次；非滚动步 3–5 ms，
  滚动步稳定态约 8 ms（首步/GC 偶有尖峰）。
- 主编辑区 400 行文本滚动从约 25 ms 降到 8–10 ms。
- 指针在窗格内、聊天代码块滚动从 875 ms 的整块兜底降到 24–28 ms（CM4.2 仍需继续）。

跑过的命令/探针：

- 临时离屏探针：markdown 代码块 6/0、主编辑区 6/0、普通聊天 6/0；用户气泡 6/0、
  聊天光标像素 14/0。
- `make test`：核心检查 388/0，TEST-OK。
- 活窗冷启动：未跑。

口径说明（2026-12-14）：上面的毫秒数是探针墙钟；同场景 `sb-sprof` 采样输出
（`.scratch/profile-editor-moves-only.out`）里滚动 p50≈12 ms、p95≈23 ms，含采样
开销，只用于占比对照。CM4.6/CL2.0 同时记录无采样 p50/p95 与采样占比。

### CM4.2 收口（2026-12-14，未提交）

改了 [document-surface-scroll.lisp](../../code/gui/clim-esa/document-surface-scroll.lisp)：
新增 `document-surface-thin-scrollbar` 子类并覆写 `dispatch-repaint`，滚动条的
value 变化只同步重画自己的 sheet；`document-surface-update-scrollbar-value`
只在 max/value 真变化时写槽位。

实测（指针在窗格内、markdown 240 行代码块、29 个滚动步 × 3 次）：

- 24–28 ms -> p50 9 ms、p95 14 ms、首步约 20 ms；3 次复跑均未复现
  `Problem forcing cache flushes`。
- 像素判据：换完光标后 == 整块刷新，差 NIL px。
- 探针：`check-document-scrollbar-gadget` 5/0、`check-thin-scroll-bar` 3/0、
  `check-caret-move-cost` 6/0；`make test` 核心检查 388/0，TEST-OK。

遗留：SBCL cache-flush 观察仍留到活窗验收确认。

### CM4.3 收口（2026-12-14，未提交）

改了：

- [document-surface-repaint.lisp](../../code/gui/clim-esa/document-surface-repaint.lisp)：
  blit-scroll 允许 `:selection` decoration 和活跃 mark/selection。
- [document-surface-paint.lisp](../../code/gui/clim-esa/document-surface-paint.lisp)：
  selection decoration 默认按视口裁剪；display 的 under 层按重画带画。

实测（markdown 240 行代码块、指针在窗格内、选区激活；29 个滚动步 × 3 次）：

- 约 850 ms -> p50 9 ms、p95 13 ms、最大 18 ms、均值 10 ms。
- 像素判据：换完光标后 == 整块刷新，差 NIL px。
- 探针：`check-caret-scroll-stream-ghost` 3/0、`check-repaint-idempotence` 6/0、
  `check-scroll-display-erases` 4/0、`check-selection-single-truth` 40/0、
  `check-chat-caret-repaint` 14/0、`check-focus-repaint-narrow` 7/0、
  `check-caret-move-cost` 6/0；`make test` 核心检查 388/0，TEST-OK。

已知既有不一致：`check-clim-repaint-contract` 仍是 11/1（它的旧静态断言不允许
`document-surface-repaint.lisp` 出现 `with-output-recording-options`，HEAD 已有），
本轮未改，留 CM4.6 统一探针合同。

### CM4.4 收口（2026-12-15，未提交）

改了：

- `../eikonal.clim/silex/windowing/events.lisp`：`key-press-event` 增加
  `repeat-count` / `auto-repeat-p`。
- `../eikonal.clim/backends/sdl2/keyboard.lisp`：不再丢 repeat keydown，事件带
  计数身份交给队列。
- `../eikonal.clim/silex/windowing/queues.lisp`：同键 repeat 合并计数；keyup
  清纯 repeat、把含原始按键的事件裁回 1。
- `../eikonal.clim/tests/keyboard.lisp`：加 repeat coalescing 单测。
- [gui-commands.lisp](../../code/gui/clim-esa/gui-commands.lisp)：
  `execute-frame-command :around` 通过 `*current-gesture*` 的 repeat-count 展开
  同一命令；命令边界/撤销/outcome 仍逐次走原路径。
- [check-key-repeat-coalesce.lisp](../../dev/probes/check-key-repeat-coalesce.lisp)：
  改为验证计数、keyup 清理与命令层展开。

验证：

- `check-key-repeat-coalesce` 12/0（burst 1 事件/计数 10；keyup 清空；原始+repeat
  计数 11；keyup 裁回 1；命令层 count 5/1 分别执行 5/1 次）。
- `eikonal.clim/test` 2223/0；`eikonal.clim.sdl2/test` 139/0；
  `eikonal.clim.raster-image/test` 81/0。
- eikonal `make test` 核心检查 388/0，TEST-OK；`make doc-refs` 通过。
- eikonal.clim 改动未提交，`dev/deps.sexp` 的 pin 更新/冷启动检留在提交后完成。

### CM4.5 收口（2026-12-15，未提交）

改了：

- [block-frames.lisp](../../code/typesetting/clim/block-frames.lisp)：
  `%block-frame-fill-rounded` / `%block-frame-stroke-rounded` 在
  `*paint-clip-band*` 存在时按原 `draw-rounded-rectangle*` 的分解方式只画可见
  的椭圆角、窄条、中段矩形和边线；代码卡抬头、选择卡伪阴影/行底色、引用条、
  表格强调条、水平线也按带跳过。无带（导出/整页录制）仍走原绘制。

实测（主编辑区打开 markdown，240 行代码块，光标带动滚动 21 步）：

- 改前 p50 27ms、p95 48ms、最大 200ms；no-op 对照 p50 16ms、p95 30ms。
- 改后 p50 16ms、p95 36ms、最大 198ms；像素判据：换完光标 == 整块刷新，差 NIL px。
- 表格 42 步 p50 7ms、引用 39 步 p50 12ms，像素判据同为 NIL px。
- 探针：临时 `.scratch/check-caret-editor-md-code.lisp`、`...-md-table.lisp`、
  `...-md-quote.lisp` 各 6/0；`check-caret-code-scroll-md-pointer` /
  `...-selection-pointer` 各 6/0；`check-repaint-idempotence` 6/0；
  `check-table-cell-up-down` 14/0；`check-caret-move-cost` 6/0；
  `check-typeset-block-record` 11/0；`check-block-record-display` 5/0；
  `check-block-fold-cost` 2/0；`check-chat-process-group-block` 6/0。
- eikonal `make test` 核心检查 388/0，TEST-OK。

### CM4.6 永久探针（2026-12-15，未提交）

新增三条永久探针并加入 [run-all.sh](../../dev/probes/run-all.sh)：

- [check-caret-code-scroll.lisp](../../dev/probes/check-caret-code-scroll.lisp)
  6/0：对话转录 240 行 markdown 代码块，29 个滚动步，指针在窗格内；p50 约 9ms。
- [check-caret-code-scroll-selection.lisp](../../dev/probes/check-caret-code-scroll-selection.lisp)
  6/0：同上，选区激活；29 个滚动步。
- [check-caret-editor-scroll.lisp](../../dev/probes/check-caret-editor-scroll.lisp)
  6/0：主编辑区 240 行 markdown 代码块，21 个滚动步；p50 约 16ms。

三条都验证：滚动步 `WINDOW-CLEAR` 0 次、非滚动步整块重录 0 次、换完光标后像素 ==
整块刷新（差 NIL px）。`make test` 核心检查 388/0，TEST-OK。

### CM4.6 冷启动活窗 L3（2026-12-15）

真实 X11 窗口（`DISPLAY=:0 SDL_VIDEODRIVER=x11`）下：

- 三条永久探针各跑一次，窗口真实显示（日志有 `Window shown`），检查各 6/0：
  `check-caret-code-scroll`、`check-caret-code-scroll-selection`、
  `check-caret-editor-scroll`；像素差均 NIL px。
- 重复跑 `check-caret-code-scroll` 3 次，均为 6/0，未再出现
  `Problem forcing cache flushes`。
- 实际 SDL 输入注入（`.scratch/live-key-mouse-x11.lisp`）：鼠标移到对话转录窗格
  内后 `pointer-inside=T`；注入 200 个上方向键（首个非 repeat、其后自动 repeat、
  最后 keyup），scroll 4171→810，caret index 5→3，证明真实按键/重复键路径跨过
  代码块。
- 实际 Shift+上方向键（`.scratch/live-key-shift-x11.lisp`）：scroll 810→0，
  caret index 2，`selection=T`，证明 Shift 选区滚动走同一条 GUI 路径。
- 以上均为离屏 frame 之外的冷启动新进程；没有只靠纯层探针下结论。

CM4 收口。eikonal.clim 的 CM4.4 改动仍未提交，`dev/deps.sexp` pin 与冷启动
复验在提交后更新。
