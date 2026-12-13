# 2026-12-11 光标困在块里循环

- 状态：fixed（2026-12-11；S3 细胞邻居落地；纵向/横向单调探针 3/0）
- 用户报告：「经常性的光标被困在一段内容里面循环」，从最开始就有；怀疑结构设计。
- 目标运行态：任何（离屏可复现，不需要冷启动）
- 目标身份：`editor {op:"state"}` 的 caret 屏幕坐标 + 连续按键轨迹

## 假设

| # | 假设 | 验证 | 结果 | 下一步 |
| - | --- | --- | --- | --- |
| 1 | 表格单元格 ↑/↓ A→B→A | UP1（`check-table-cell-up-down.lisp`） | 今天已修 | 排除 |
| 2 | 纵向落点只检查「候选行 y」，不看落点实际 y | `check-caret-escape`：起点 `(6 2)`，上一步 `(6 1 1)`（y=329.64），再上一步到 `(6 1 0)`，y 仍是 329.64、x 从 180 变 36 | **成立**：方向检查用的是候选行，不是写入后细胞的 y | 见修法 1 |
| 3 | 落点在写入时会被折成另一个位置，几何却按原位置算 | 直接调 `%document-surface-move-display-row` 返回块起点 `#(6 1)`，`DOCUMENT-SURFACE-SET-CARET` 把它折成块内第一叶 `#(6 1 0)`——同一 y | **成立**：判断几何的位置 ≠ 实际入 state 的位置 | 见修法 2 |
| 4 | 表格/卡片/嵌套块的「多行共用块起点」本身是根 | `check-caret-escape`：引用块、代码卡片、嵌套引用 + 表格 | 单靠严格 y 不能挡住，块起点折叠才是最后一步；加 fixture 后红→绿 | 已覆盖 |

## 现场

- 探针：[check-caret-escape.lisp](../../../dev/probes/check-caret-escape.lisp)
  - fixture：文字 + 三行引用块 + 三行代码卡片 + 列表项里嵌套引用块 + 两行两列表格
  - 189 个可达停点；每个起点连按 ↑/↓ 四步、→/← 六步
  - 修前：13 处纵向不单调（首例 `(6 2)` 上两步 y 不变）
- 关键单步（调试脚本，未提交）：
  - `start (6 2)/0 y=355.70`
  - `up1  (6 1 1)/0 y=329.64`
  - `up2  (6 1 0)/0 y=329.64 x=36` ← 按上却没往上
  - 直接调 unit：返回 `#(6 1)`；`set-caret` 折成 `#(6 1 0)`
- 机制：块的每一行都从**同一个块起点缝隙**起算；`layout-gap-at-pixel` 在候选行上命中
  块起点，几何看起来在目标行；写入时 `set-caret` 把块路径折成块内第一叶缝隙，几何又
  回到当前行 —— 位置变了、y 没变，再按上下就会在块内来回。

## 修法

1. **方向检查看落点细胞**：`%DOCUMENT-SURFACE-MOVE-DISPLAY-ROW` 要求
   `to-y` 严格小于/大于 `from-y`（0.5 容差），不再只信候选行的 y。同一 y 的落点被
   跳过，继续找更远的候选行；找不到就不动。
2. **先用写入后的位置算几何**：把 `DOCUMENT-SURFACE-SET-CARET` 里的「块路径 → 块内
   第一叶缝隙」折成一个函数 `DOCUMENT-SURFACE-FOLD-BLOCK-GAP`；移动路径在命中之后、
   算 side/几何之前就调用它。判断的位置 = 最终写入的位置。
3. 横向/纵向单调探针作为契约：`check-caret-escape` 3/0；`check-table-cell-up-down`
   14/0；`check-caret-spelling` 5/0；`check-caret-cell-involution` 4/0。

## 结论

- 这不是单个键处理错误，而是**光标移动的落点判定与光标写入不是同一个函数**：
  搜索用「候选行 y + 像素命中」，写入又折叠一次位置；两者对「这个缝隙在屏幕上哪」
  的回答可以不同。只要新的排版结构（表格、卡片、嵌套块）让同一个缝隙出现多次，
  就会长出「在块里循环」。
- 本次把「判断的位置 = 写入的位置」立成不变量。垂直移动仍是一个带跳过规则的搜索，
  下一步（S3）可以把它换成显式的细胞邻居：`cell-above/cell-below` 是总函数，
  `check-caret-escape` 的单调性就是它的契约。

## S3：细胞邻居（2026-12-11 同天落地）

「落点判定/写入不一致」修完后，纵向移动仍是「搜索 + 跳过规则」。S3 把它换成排版层
的总函数：

- `CARET-CELL`（position + side，块路径折叠、side 只在共享行边界保留 :NEXT）；
- `CARET-CELL-NEXT` / `CARET-CELL-PREV`（左右的总函数，边界翻侧收进来）；
- `CARET-CELL-VERTICAL`（纵向邻居：候选行必须在方向上、落点细胞 y 必须真的变；
  同一 y 跳过、到头 NIL）；
- GUI 的 `%DOCUMENT-SURFACE-CHARACTER-TARGET` / `%DOCUMENT-SURFACE-MOVE-DISPLAY-ROW`
  现在只交换细胞，不再各自搜索/判断 boundary。

验收：`check-caret-escape` 3/0（189 停点）、`check-table-cell-up-down` 14/0、
`check-caret-spelling` 5/0、`check-caret-cell-involution` 4/0、
`check-caret-line-start` 13/0、`check-caret-point` 16/0、
`check-chat-caret-repaint` 14/0、`check-repaint-idempotence` 6/0、
`check-chat-transcript-up-motion` 5/0、`make smoke` 22/0。

## S4：单一 cell→box 度量（2026-12-11 同天落地）

`document-surface-caret-metrics` 收掉「这一格画多宽」：字符格 / 行内对象旁 2px /
空处 blank width 只在这里决定；`document-surface-draw-caret` 和
`document-surface-caret-rect` 都从它取 X/Y/ASCENT/DESCENT/WIDTH/CHARACTER/STYLE。
以前绘制路径会改宽度、重画矩形不知道，对象/空白格/前缀附近可能「画的和擦的不是
同一个矩形」。回归：caret-line-start 13/0、caret-point 16/0、chat-caret-repaint 14/0、
repaint-idempotence 6/0、escape 3/0、表格 14/0。

## 未完成

- 活窗口目视仍是最后一步（离屏全绿）。
- 活窗口目视：离屏 fixture 全绿，仍要在 `./run.sh` 里在聊天/代码卡片/表格上各按一次。
