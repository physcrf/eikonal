# 2026-12-13 选择框弹出时卡顿，chat turn 线程报 sheet not grafted

- 状态：closed（ticket `20261213-223617-8650`）
- 用户报告：弹出选择框（ask-user-question 卡片）时界面卡顿；随后 chat turn 线程报 "Sheet #<CHAT-TRANSCRIPT-SURFACE-PANE> is not grafted."（crash-4006161254.log，2026-12-13 22:34:14）。
- 种类：ui
## 假设

| # | 假设 | 验证 | 结果 | 下一步 |
| - | --- | --- | --- | --- |
| 1 | 弹框重画是整段转录区重画（`REDISPLAY-FRAME-PANE :FORCE-P T`），frame 线程被占满 | 活窗口真测：`redisplay-frame-pane :force-p t` 在 1440 records 时 40 ms/次（1670 records 时 128 ms）；4 倍限流间隔 504 ms | **成立** | 只重画卡片矩形 |
| 2 | "sheet not grafted" 是重画路径没守 graft 判断 | `%QUESTION-OVERLAY-REPAINT` / `%QUESTION-OVERLAY-CLOSE` 都守 `sheet-grafted-p`；crash 那条来自 chat turn 线程的 `with-turn-thread-error-boundary` | **排除**（本次未复现该 crash；重画范围收窄后那条整段重画不再存在） | 保留 guard，不另改 turn 线程 |
| 3 | 滚轮残影是滚动量取整问题（字落在半像素上） | 翻页/跟底/恢复视图直接 `SETF VIEW-STATE-SCROLL`，绕过 `DOCUMENT-SURFACE-SCROLL-TO` 的取整；实测 4837.81、5444.28 | **成立** | 在绘制侧唯一读口 `DOCUMENT-SURFACE-SCROLL-VALUE` 收口 |
| 4 | 滚轮事件本身没到窗口（残影另有来源） | 旧码 `editor-act {op:"input", wheel:…}` 直接 TYPE-ERROR（JSON double vs SDL single-float） | **成立且顺带修掉** | `coerce` 成 single-float |
| 5 | 卡片矩形几何能直接用真窗格量 | 离屏 frame 布局前编辑窗格是 `0 x 0` | **排除** | 探针用固定尺寸假窗格（走同一份代码） |

## 验收

- probe：check-question-overlay-repaint.lisp（13 检 0 失）
- 父提交：`7e323553` RED，6 项失败（滚动量 4837.81 / `REDISPLAY-FRAME-PANE` 1 次 / 无卡片矩形函数）
- 证据：真窗口（重启后 `boot-4006199785-52A9DC`）同一份代码量到卡片矩形 `(16 501 1104 681)`，矩形重画 **9 ms/次** vs 整段重画 **40 ms/次**；`editor-act {op:"input", wheel:{dx:0,dy:-3}}` 不再报错并真的滚动（4933.2563 → 5025.448，moved yes）；截图 `documentation/tasks/bugs/wheel-ghosting-after.png`（+ `.scene.sexp` 侧车）
- commits：a0c55523

## 备注

根因（弹框卡顿）：%QUESTION-OVERLAY-REPAINT 走 REDISPLAY-FRAME-PANE :FORCE-P T，整段转录区重画；活镜像量到 128 ms/次（1670 records），间隔 4 倍限流后仍 504 ms，弹框那一瞬 frame 线程占满，方向键排队。
修：新增 %QUESTION-OVERLAY-CARD-RECT（夹到可视区的卡片矩形），重画只走 DOCUMENT-SURFACE-REPAINT-RECT 那一块；%QUESTION-OVERLAY-CLOSE 摘 painter 前先算出矩形，摘完再补那一块。两次都守 sheet-grafted-p（crash-4006161254 的口径）。
根因（滚轮残影）：翻页/跟底/恢复视图直接 SETF VIEW-STATE-SCROLL，绕过 DOCUMENT-SURFACE-SCROLL-TO 的取整，实测 4837.81；绘制侧唯一读口 DOCUMENT-SURFACE-SCROLL-VALUE 改成取整收口。
顺带：platform-ui 的 wheel dx/dy 是 JSON double，SDL 只收 single-float，editor-act {op:"input", wheel:…} 直接 TYPE-ERROR —— 改成 coerce。
证据：dev/probes/check-question-overlay-repaint.lisp 13 检 0 失（HEAD+WIP）；同一探针在 7e323553（父提交）6 失：滚动量 4837.81、REDISPLAY-FRAME-PANE 1 次、无卡片矩形函数。离屏窗格布局前是 0x0，几何用固定尺寸假窗格量（走同一份代码）。
待办：活窗口按方向键 + 滚轮（真 SDL 事件）验收，需重启加载源码。
提交 a0c55523（3 个源文件 + 探针）。冷构建 exit 0；make test-fast 536 检 0 失。
活镜像（未重启，仍是旧码）复现滚轮路径故障：editor-act {op:"input", wheel:{dx:0,dy:-1}} → "The value 0 is not of type SINGLE-FLOAT"（platform-ui 未 coerce）。
未做：重启后的活窗口验收（方向键响应/滚轮 + 截图）。当前镜像 load=1 drift=EVALS，platform-ui 属桥接层不能热载。
