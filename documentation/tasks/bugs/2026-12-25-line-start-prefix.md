# 2026-12-25 C-a 跳过行首生成前缀：章节标题行按 C-a 停在文字开头而不是章节编号之前

- 状态：patching（L1 离屏探针已红→绿；L3 活窗口待重启加载后验证）
- 用户报告：「在章节名那一行按 C-A，光标应该移动到章节编号前面。简单来说，所有只读不可写对象在光标移动上应该和其他对象没有分别。唯一区别就是没有编辑命令」
- 种类：ui
## 假设

| # | 假设 | 验证 | 结果 | 下一步 |
| - | --- | --- | --- | --- |
| 1 | 章节编号不是文档位置，`LAYOUT-LINE-EDGE-PATH-AT` 只能给文档位置，所以行首永远落在文字开头 | 左右方向键早已有 `DOCUMENT-SURFACE-CARET-PREFIX` 停靠位（`DOCUMENT-SURFACE-PREFIX-TARGET`），C-a/C-e 却直接走 `:LINE-EDGE` 单位、从不写这个槽 | 根因 | C-a 在行首有前缀时一并写前缀停靠位 |
| 2 | C-e 也受影响（粘在前缀里出不去） | `DOCUMENT-SURFACE-APPLY-CARET` 先经 `SET-CARET` 清前缀槽，C-e 本来就会离开前缀 | 排除 | — |

## 修法

- `code/gui/clim-esa/document-surface-repaint.lisp`：把「前缀可见字符停靠位」抽成 `DOCUMENT-SURFACE-PREFIX-STOPS`（左右移动与 `ENTER-STARTING-PREFIX` 共用），新增 `DOCUMENT-SURFACE-LINE-PREFIX-STOP`：给一个文档位置，返回它所在行前缀最左的停靠位。
- `code/gui/clim-esa/document-surface-motion.lisp`：`DOCUMENT-SURFACE-LINE-EDGE` 在 `:START` 时若目标行有生成前缀，就带 `:PREFIX` 写光标（等价于 `DOCUMENT-SURFACE-APPLY-CARET ... :prefix 0`）。只读前缀不产生文档位置，不能改内容；移动上跟普通字符一致。

## 验收

- 探针：`dev/probes/check-line-start-prefix.lisp`（11 检查 0 失败，`LINE-START-PREFIX-OK`）
  - 章节 1 按 C-a → `caret-prefix = 0`，x 比文字开头左
  - 已在最左停靠位再按 C-a → 原地不动
  - 前缀里按 C-e → 离开前缀停在行尾
  - 多级编号 `1.1 `：C-a → 停靠位 0（最左的 1）；最左停靠位按右 → 停靠位 1（小数点），不是一下跳回文字开头；从编号中间按 C-a → 回到停靠位 0
- 父提交 `fb692c4f`（红：探针 FAIL）
- HEAD `fdce428d`（绿）
- `repair-verify`：VERIFY PASS（HEAD 绿 / HEAD^ 红 / 回归 `check-heading-number-caret.lisp` 仍绿）
- `make test-fast`：507 / 6446 / 539 检查，0 失败
- L3 活窗口：待重启加载后在 derivations.eikon 某章节标题行按 C-a，截图 `/tmp/eikonal/line-start-prefix-live.png`
- 同一原则的其它入口（2026-12-25 复查，第二批已做）：
  - 鼠标点在编号上：走 `layout-gap-at-pixel` 返回 `(values position prefix)`，`document-surface-click` 已把 `:prefix` 传给 `document-surface-apply-caret`；探针实测已通（章节 1 首字符 → 停靠位 0；`1.1 ` 的 `.` → 停靠位 1）。
  - 上下方向键：新增 `DOCUMENT-SURFACE-MOVE-VERTICALLY`（`code/gui/clim-esa/document-surface-repaint.lisp`）：按当前光标格（停在前缀停靠位时取该前缀字符）的版面 x 作目标列走显示行；目标位置是行首、该行有生成前缀、目标列在前缀右缘左侧时，写到该行前缀的停靠位（x ≤ 目标列的最右停靠位，否则最左）。`document-surface-move-caret` 的 `:up`/`:down` 改走它。
  - Shift+左（扩展选区）进前缀：`com-document-surface-extend-selection` 设 mark 后走同一条 `document-surface-move-caret`；探针实测 mark 保留、光标进停靠位 0。
  - 图表题注编号（`表 1` 等）走同一条 `content-line-prefix` 通道：C-a → 停靠位 0，x 比题注文字左，`document-surface-edit-at-caret-p` 为 NIL。
  - 行号、页码、页眉、显示公式编号 `(1)`：都是空路径的 DECORATION-BOX，不在 `content-line-prefix` 里，光标任何命令都停不上去（保持空装饰盒）。
- 第二批（上下 / 鼠标 / Shift+左 / 题注）：
  - 探针 `dev/probes/check-prefix-cursor-parity.lisp`（14 检查 0 失败，`PREFIX-CURSOR-PARITY-OK`）
  - 父提交 `a057ad66` 红（上下三项失败：光标落在文字开头而不是编号停靠位）；HEAD 绿
  - 回归 `check-heading-number-caret.lisp`、`check-line-start-prefix.lisp` 绿
  - `make test-fast`：539 检查，0 失败
  - L3 活窗口：待重启加载后验证
- commits：fdce428d（第一批 fix + probe）
