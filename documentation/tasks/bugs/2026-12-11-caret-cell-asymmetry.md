# 2026-12-11 光标格左右/上下不对称

- 状态：open（已复现；设计切片未动）
- 用户报告：「按左键往左、按右键往右，到同一个位置时候行为可能不一致；上下键也有
  同样问题。到同一个位置，光标就应该是同样的表现。」从最开始就有。
- 目标运行态：任何（离屏即可复现；不依赖冷启动/热装载）
- 目标身份：`editor {op:"scene"}` 的 `surface` caret + `editor {op:"state"}` 的
  caret/屏幕坐标

## 假设

| # | 假设 | 验证 | 结果 | 下一步 |
| - | --- | --- | --- | --- |
| 1 | 方向键处理函数本身不对称 | `check-caret-cell-involution` 纯文本右键走 37 步再左键走回 | **排除**：左右互逆 0 处不同 | — |
| 2 | 同一个缝隙有两种拼法，被当成两个位置 | `check-caret-spelling`：`canon(0,3)=(1,0)`，但 `position=` 说两者不等；view state 里也各存一份 | **成立**：同一缝隙画在两个屏幕格 `(40 13)` 与 `(13 56)` | 见结论 S1 |
| 3 | 上下移动落点用布局的原始拼法，不折叠 | `check-caret-cell-involution`：起点 `(5,0)`，上 `(2,8)`，下 → `(4,10)` | **成立**：`(4,10)` 与 `(5,0)` 是同一缝隙、同一屏幕格，但 state 不同 | 见结论 S1/S2 |
| 4 | 软换行侧（side）与「行尾/行首」用不同机制编码 | 代码：`CARET-PRESENTATION` 的 side 只覆盖软换行；硬换行靠 line-box 的两种拼法 | **成立（读代码）** | 见结论 S2 |
| 6 | 滚动让 y 变化，被误当成「同一屏幕格多状态」 | 探针按 `VIEW-STATE-SCROLL` 归一 y 后重跑 | **排除**：歧义 0、左右互逆 0 | 上下互逆仍红 |
| 5 | 表格里同一屏幕格有多个 offset 落点 | `%document-surface-same-display-cell-p` 注释（`1217:0` / `1217:1`） | 未测 | 加表格 fixture |

## 现场

- 探针（都可红，手动跑）：
  - `dev/probes/check-caret-spelling.lisp`：4 项中 2 项红
    （「协议相等」与「两种拼法同一值」）
  - `dev/probes/check-caret-cell-involution.lisp`：4 项中 1 项红（上下互逆）；
    左右互逆与「同一屏幕格唯一」在纯文本 fixture 上是绿的（后者要按 scroll 归一
    再比 y，否则会把滚动当成歧义）
- 关键数字：
  - `DOCUMENT-POSITION-CANONICAL` 把 `(0,3)` 折成 `(1,0)`；
    `POSITION=` 仍说两者不等（它比路径+偏移的拼法，不比缝隙）。
  - GUI 的 `CANONICAL-DOCUMENT-POSITION` **故意不折**（保留 run-end 拼法），
    于是 `(0,3)` 与 `(1,0)` 同时能进 view state。
  - 两者画出来：`(40,13)`（行尾）与 `(13,56)`（下一行行首）——
    同一个文档缝隙，屏幕上两个位置。
  - 上下互逆：`(5,0)` → 上 `(2,8)` → 下 `(4,10)`；`(4,10)` 的规范拼法就是
    `(5,0)`，同一屏幕格、不同 state。
- 线框位置：`%ASSIGN-LINE-POSITIONS` 直接抄盒的 start/end 拼法；行尾是
  `(0,N)`（run-end），下一行行首是 `(i+1,0)` 或 `(i+2,0)`。布局里
  `%GAP<=`/`POSITION=` 都按拼法比较，于是「同一个缝隙」在行尾与行首是两种东西。

## 结论

- **是光标设计问题，不是方向键处理问题。** 光标的身份是「文档缝隙」（这对编辑语义
  是对的：插入点），但用户操作的单位是「屏幕格」。代码里用**四种互不归一的编码**
  表示「哪个屏幕格」：
  1. 缝隙的拼法（run-end vs 下一个缝隙）；
  2. `CARET-PRESENTATION-SIDE`（软换行两侧）；
  3. line-box 的 start/end 原始拼法（硬换行两侧靠它区分）；
  4. `DOCUMENT-SURFACE-CARET-PREFIX`（行首生成前缀里的字符位）。
  这四种编码各自被某些路径写、被某些路径读，`POSITION=` 又只认拼法，所以
  「同一个位置」可以有多个 state，后续按键和绘制各按其中一种解释。
- 不是「重写光标」才能修：先把**一个屏幕格 = 一个 state** 立成不变量，再逐个收口。

### 修复切片（建议顺序）

- **S1 单一拼法**（最小、收益最大）：`CANONICAL-DOCUMENT-POSITION` 改为委托
  `DOCUMENT-POSITION-CANONICAL`（保留边界夹取）；所有写入（set-caret、点击、
  翻页、layout hit-test 的落点）都走它。`POSITION=` 或新增
  `POSITION-SAME-GAP-P` 按规范缝隙比较。验收：
  `check-caret-spelling` 全绿。
- **S2 行边界用 side 而不是拼法**：`%ASSIGN-LINE-POSITIONS` 把 start/end 折成
  规范缝隙；`LAYOUT-LINE-INDEX` / `LAYOUT-STOP-GEOMETRY` 对「行尾」按 side
  NIL 取上一行行尾、`:next` 取下一行行首（把现在只给软换行的规则推广到硬换行）。
  `LAYOUT-STOP-GEOMETRY` 要给「规范行尾缝隙」一个行尾 x 的兜底（现在找不到盒会
  落到行首）。验收：`check-caret-cell-involution` 的上下互逆与同格唯一全绿。
- **S3 光标格成为一等对象**：`(position, side)` 的 `CARET-CELL` +
  `CELL-NEXT`/`CELL-PREV`/`CELL-NORMALIZE`；字符移动、上下移动、点击都只交换
  cell；前缀作为 cell 的第三坐标（prefix 停靠位不是文档位置）。验收：探针加
  表格、列表前缀、软换行三种 fixture 的整条路径互逆。
- **S4 一个绘制入口**：`CELL-BOX` 由 drawing/hit-test/caret-rect 共用，删掉
  「按拼法选行」的分支。

## 相关

- 代码：[document-surface-caret.lisp](../code/gui/clim-esa/document-surface-caret.lisp)、
  [content-lines.lisp](../../code/typesetting/content-lines.lisp)、
  [document-surface-repaint.lisp](../code/gui/clim-esa/document-surface-repaint.lisp)
- 文档：[interaction-state.md](../../documentation/interaction-state.md) §1（光标仍是
  「view-state caret + buffer point」两份存储；side+goal 已合成 presentation）
