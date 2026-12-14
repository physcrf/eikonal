# 2026-12-11 光标格左右/上下不对称

- 状态：cancelled（2026-12-14 用户取消任务；S1+S2 已提交、S3/S4 不做，现场与探针保留）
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

- 探针（都可红，手动跑）；**修后全绿**：
  - `dev/probes/check-caret-spelling.lisp`：5/0（修前 2 红）
  - `dev/probes/check-caret-cell-involution.lisp`：4/0（修前 1 红；「同一屏幕格
    唯一」要按 `VIEW-STATE-SCROLL` 归一 y，否则滚动会被当成歧义）
  - 回归：`make test` 383/0、`make test-fast` OK、`make smoke` 22/0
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

### 已落地（2026-12-11）

- S1：`CANONICAL-DOCUMENT-POSITION` 改为委托 `DOCUMENT-POSITION-CANONICAL`
  （非法值才回落到旧夹取），view state 只存规范缝隙。探针：
  `check-caret-spelling` 5/0。
- S2：`%ASSIGN-LINE-POSITIONS` 把行首/行尾折成规范缝隙（layout 现在带
  `DOCUMENT` 槽）；`LAYOUT-LINE-INDEX` 入口折叠位置；`%DOCUMENT-SURFACE-MOVE-DISPLAY-ROW`
  的命中先折叠成规范缝隙再落进 caret；上下移动的 X 用当前细胞（带 side）算。
  探针：`check-caret-cell-involution` 4/0。
- 没有改 `POSITION=` 的语义（仍比拼法）：它在文档内部被范围/比较热路径使用；
  统一写入+布局边界已经足够让 GUI 只看到一种位置。

### 后续切片

- **S3 已落地（2026-12-11）**：`EIKONAL.TYPESETTING:CARET-CELL` +
  `CARET-CELL-NEXT/PREV/VERTICAL`；字符/上下移动只交换细胞，块折叠在判断几何之前。
  见 [caret-trap-in-blocks](2026-12-11-caret-trap-in-blocks.md)。
- **S4 已落地（2026-12-11）**：`DOCUMENT-SURFACE-CARET-METRICS` 是绘制、光标矩形
  和 IME 位置的唯一度量来源（X/Y/ASCENT/DESCENT/WIDTH/CHARACTER/STYLE）；
  `DRAW-CARET` 与 `CARET-RECT` 不再各自决定宽度。

## 未完成

- S3/S4 未做（见上）。
- 表格、列表生成前缀两种 fixture 的整条路径互逆还没加进探针；当前 fixture 是
  纯文本 + 硬换行 + 软换行。
- 活窗口目视：本次改的是文档/排版/GUI 位置换算，`make test`、`make test-fast`、
  `make smoke` 与两条探针都过了，但按 AGENTS「L3 才算修好」仍要在 `./run.sh` 里
  按一次行尾/段落末尾的左右与上下。
