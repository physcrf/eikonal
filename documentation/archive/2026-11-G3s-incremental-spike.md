# G3s：CLIM 增量重画的切片记录（2026-11-11）

> 目的：在自建 displayer 之前，先量清楚「现在怎么重画、CLIM 的 output record 能省
> 什么、哪里省不了」。判据（roadmap G3s）：一页记录——改了哪些调用点、耗时对比、
> CLIM 做不了什么。结论决定 G3 做不做。

## 1. 现在怎么重画

- `document-surface-display`（`document-surface-paint.lisp`）是**一个** display
  function：量版面 → 画选区 → 画正文 → 画光标，整块窗格一次画完；
- 45 处 `redisplay-frame-pane`，其中 **42 处 `:force-p t`**（整屏重画）；
  只有 info pane 与 ai-status pane 用 `:incremental-redisplay t`
  （`gui.lisp:68`、`ai-status-bar.lisp:73`）；
- 局域重绘靠 **clip band + 矩形裁剪**：`*document-surface-clip-band*` 把绘制收窄到
  坏掉的行，`repaint-pane-rects` 把介质裁到几块矩形。裁剪只丢像素、**不省 CPU**，
  所以 paint 里还有一道「band 之外不画」的判断（`document-surface-paint.lisp`
  里那次「一次方向键不该重画整个视口」的注释）；
- presentation（公式/图片/链接/块）在每次绘制时用 `with-output-as-presentation`
  **重新记录**；raster 输出流不 recording，所以记录不会进截图/审计。

## 2. 实测（`check-layout-perf`，2026-11-11，SBCL 2.6）

| 场景 | 实测 | 上限 |
| --- | --- | --- |
| 20k 行首次排版 | 229ms | 2000ms |
| 20k 行缓存命中 100 次 | 0ms | 200ms |
| 20k 行改一行 | 121ms | 400ms |
| 视口查询 1000 次 | 1ms | 200ms |
| **20k 行只画视口** | **61ms** | 200ms |
| 5000 条注解排版 | 36ms | 1500ms |
| 120 条聊天消息排版 | 0ms | 500ms |

结论：版面与查询已经很便宜（缓存命中 0ms）；**贵的是「画」**——20k 行只画视口也要
61ms，整屏（1110ms 量级）只在窗口尺寸/滚动大跳时才接受。方向键路径已经用 band 压到
9–13ms/步（paint 注释里的实测）。

## 3. 如果做表格块的增量切片，要改哪些点

1. `paint-typeset-layout`：现在只能整版面画；要能只画一个 `block-box`（给
   `paint-block-frame` 一个「只画这块」的入口）；
2. `document-surface-display`：把「遍历可见盒画一遍」改成 CLIM 的 `display` +
   `:incremental-redisplay t`，让 output record 按 id 复用；id 用什么？块路径
   （`block-box-path`）是现成的稳定指称；
3. `repaint-pane-rects` / clip band：与增量重画二选一或分层（记录级 vs 像素级）；
4. hit-test（`motion-table.lisp`、`document-surface-hit-test.lisp`）：现在从几何反查
   路径；如果记录带 id，命中可以直接读 id，省一次反查；
5. presentation 记录：要确认增量重画重放时 presentation 记录是否被复用；`present-*`
   目前在每次画时重建，若 displayer 每帧只重放记录，presentation 的 extent 可能失效。

## 4. CLIM 做不了 / 有代价的

- **output record 不重放到 raster**：审计、截图、`with-output-to-drawing-stream`
  走的是直接绘制路径，presentation 记录在那边不存在（我们刚在 G2b 的 raster 断言
  里确认 `stream-recording-p` 是 NIL）。增量重画只对**活窗格**有效；
- **presentation 的身份**：CLIM 的 presentation record 与 output record 是两层；
  增量重画能复用 output record，但 `with-output-as-presentation` 的重建时机需要
  实测，否则会出现「画了但点不到」；
- **CLIM 的 redisplay 语义按 pane**：document surface 是单 pane 单 display function，
  想按块增量就得把「一个 display function」拆成「多个可重放的记录」，这正好是
  G3 想避免的「再养一套失效系统」；
- 文本行仍是主体：20k 行里绝大多数是 line box，拆成每行一个 record 会显著增加记录
  数量与 redisplay 的 diff 成本——收益只在**大块/表格**上成立。

## 5. 建议

1. 只对**表格块**做一次切片实验（不碰文本行）：一个块、一个 frame、一条命令改一个
   单元格，量「现在整屏重画」vs「块级增量」的每步耗时；
2. 若每步耗时降不到 **30%**（例如 9–13ms/步 → <7ms），按 roadmap 止损砍掉 G3；
3. 实验前先确认 presentation 记录在增量重画下的行为（第 4 节第二条），否则会出现
   「快了但点不到」的回退；
4. 不把文本行拆成 record；行级仍走 clip band。

## 6. 开放问题

- mcclim 的 `:incremental-redisplay t` 在 offscreen/raster 下的行为（我们只在
  info pane 上用过，没有 presentation）；
- 记录 id 用路径后，块被删/移动时旧记录如何失效（`document-edit-epoch` 是否足够）；
- 两个窗格看同一 document 时，record 是否按 pane 独立（应该是，但要确认）。
