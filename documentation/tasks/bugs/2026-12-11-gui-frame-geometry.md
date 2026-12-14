# 2026-12-11 GUI 帧几何 / 重绘所有权

- 状态：instrumenting（离屏探针绿；冷启动真窗目视未确认，按 bugs/README 证据门不能记 fixed）
- 用户报告：「输入框四个圆角断了，缝在接合处」「看不见卡片，只剩底部一条任务条」
  「状态行被挤成 9 像素」「连续按上残影，中间还有内容不显示」
- 目标运行态：冷启动活窗（L3）；热装载 image 的 composer region 与冷启动不同
- 目标身份：`editor {op:"scene"}` → `:image` / `:window` / `:frame`

## 假设

| # | 假设 | 验证 | 结果 | 下一步 |
| - | --- | --- | --- | --- |
| 1 | 装饰 pass 裁剪区不够大 | 探针 7/0 | 绿，用户再报 | 5 |
| 2 | 装饰层不该裁剪 | 探针 9/0 | 绿，用户再报 | 6 |
| 3 | 任务条盖掉上沿 | 探针 11/0 | 绿，用户再报 | 7 |
| 4 | 缺像素被 3×3 宽容窗顶绿 | 加 strict 探针 | 真红过（角缺 4 像素） | 8 |
| 5 | 重画路径是开放集合，补画不完 | 读代码 + 活窗 | 成立：surface/光标/滚条都画 | 几何不重叠 |
| 6 | 弧落进输入区矩形（半径 12 时约 3.5px） | 活窗几何 | **成立**：`c7f33df1` 内缩 PAD | 完成 |
| 7 | frame sheet 比窗口高 → 后端整帧缩放 | 活窗实测 951 vs 833 | **成立**：1px 弧被重采样抹平 | 8 |
| 8 | 内容一长（composer 展开/流式变高）就让顶层 sheet 撑到首选尺寸 | 读 `%LAYOUT-SHEET` + `layout-frame` | **成立**：裸 `layout-frame` 把 sheet resize 成 `compose-space` 首选尺寸 | 9 |
| 9 | 流式刷新在聊天线程直接画 | 72e0fc97 的 400 次刷新实验 | **成立**：paint lock 只串行化，没改所有权 | 10 |

## 现场

- 冷启动窗口实测：sheet 951 vs 窗口 833（`b517b167`）
- 空白/残影：history 清空窗口期两线程交错（`72e0fc97`）
- 圆角：环矩形与输入区矩形重叠 `r×(1−1/√2)`（`c7f33df1`）

## 结论

- 根因（三类，不是一类）：
  1. **帧几何没有闭环**：`eikonal.clim` 的 `layout-frame` 不给尺寸时把顶层 sheet
     resize 成 `compose-space` 的首选尺寸；内容一长 sheet 就比窗口大，SDL2 后端
     `COPY-TEXTURE-TO-OUTPUT` 把整张 texture 缩到窗口，1px 弧/光标被重采样吃掉。
  2. **装饰与输入区几何重叠**：弧比输入区内沿还往里拐，输入窗格逐字重画时擦掉。
  3. **绘制所有权**：流式刷新在聊天线程画，靠每 surface 一把锁互斥。
- 改法：
  - fork：`layout-frame` 对已 graft 的 frame 按窗口现有尺寸排；后端在
    texture > window 时 `log:warn`（`note-unexpected-downscale`）。见
    [clim-fork.md](../../clim-fork.md) §2。
  - 后端不再静默吞掉「整帧缩小」；缩放在 HiDPI 只会放大，缩小一定是布局溢出。
  - composer：输入区整体内缩 `+CHAT-COMPOSER-CORNER-PAD+`，弧与矩形不重叠。
  - rack：`allocate-space` 在授予高度内从下往上分，装不下按固定顺序让步。
  - 重绘：`document-surface-refresh` / `repaint-rect` 不在 frame 线程时只登记 +
    排 `SURFACE-REFRESH-EVENT`，由 frame 线程画；`editor {op:"paint-trace"}` 给出
    最后落笔者（线程/入口/脏区）。
  - `editor {op:"scene"}` 增加 `:frame`（sheet 尺寸、rack/slot 溢出清单）；
    `finish` 拒绝「截图窗口与当前窗口不一致」和「当前帧仍溢出」的 UI claim。
- 验收：`dev/probes/check-frame-geometry.lisp`（1、3 两类在父提交上红）；
  `make test-fast`；`make smoke`。
- 证据：`.git/eikonal-evidence/`（跑 `editor {op:"finish"}` 后写入）。
- `editor {op:"verify"}` 的 verifier 结果：待冷启动后跑。

## 未完成

- 冷启动真窗目视（`c7f33df1` 含 DEFCLASS，热装载被拒；fork 改动必须重启）。
- `CHAT-RACK-PANE` 的 `height-ceiling`（把 compose-space 钉在上一帧分到的那一格）
  还在：`layout-frame` 修好后它不再是必需的，但拆它要重新量 rack 的分配，留到
  冷启动确认之后单独做（拆掉后首帧/窗口缩放不再滞后一帧）。
- `%place-windows` 的手摆 sheet-region 仍是 CG4.4 的正式例外；本次没有拆它，
  只加了 `dev/probes/check-placement-writers.py` 静态审计，防止再长出新的手摆点。
