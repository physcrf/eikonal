# 2026-12-21 公式空白/错位（retained page 平移）

- 状态：verified（待用户重载/重启后确认）
- 用户报告：起初是"公式渲染（也可能是显示）延迟"，随后明确为：打开/切换 `.eikon` 后公式位置空白；文本插入光标走进公式位置时公式出现，移走又消失，之后可能重绘出来；左键点一下后公式整体错位。用户提供两张截图（~/Pictures/Screenshots，2026-12-21 19:27 错位、19:31 空白）。
- 目标运行态：默认 editor frame 的主编辑区 `.eikon` tree document；文本 caret；文档滚动后点击/重放。离屏 SDL 可复现。
- 相关既有探针：`dev/probes/check-rd1-formula.lisp`（键入刷新 p95 ≤ 30ms，另一个热路径；本次未解决）。

## 根因

`code/math/formula-draw.lisp` 的 `OUTLINE-CONTOURS-OUTPUT-RECORD` 把轮廓以**录制时的流坐标**存下，并覆盖了自定义的 `replay-output-record`。retained page 滚动时，`DOCUMENT-SURFACE-TRANSLATE-CONTENT` 只平移输出历史根记录的 `OUTPUT-RECORD-POSITION`（递归移动子记录的位置/边界）：

- 文字记录（标准 output record）replay 时会应用自己的位置，跟着滚动走。
- 这个公式轮廓记录的 replay 只用了父级 `x-offset`/`y-offset`，没有应用自己位置的增量；轮廓坐标还是原录制位置的绝对坐标。于是文字移动到新位置，公式字形留在旧位置，行内公式框变成空白，或者错位到别的行/文字上。
- 光标进入公式时触发的局部重画/直接显示能在当前位置把公式画出来；光标离开后 retained replay 又按旧坐标画回去，因此出现"光标进去才有、移走又没、之后又出来"的抖动。左键点击走 `DOCUMENT-SURFACE-APPLY-CARET :REFRESH :FULL`，触发同一条 retained replay，所以错位会突然出现。

这不是排版/字体/provider 加载问题，也不是鼠标指针偏移；命中坐标与排版几何都是对的。RD1 的公式键入刷新耗时是另一个 record/replay/GC 性能问题，不能解释公式在错误坐标上重画。

## 改法

- `code/math/formula-draw.lisp`：`outline-contours-output-record` 记录录制时的初始 bounds；`replay-output-record` 用当前 `output-record-position` 减初始 bounds 得到 retained 平移的 delta，并把 delta 加到 `x-offset`/`y-offset` 上再画轮廓。初始渲染 delta=0，行为不变。
- 新增手动回归探针 `dev/probes/check-formula-retained-translation.lisp`：开一页 100 段的行内公式，滚动 45px，强制一次 retained `document-surface-refresh`（与左键的 full refresh 同路径），读取最上面那个可见公式的 layout 框，检查镜像里仍有字形墨迹。它取最上面公式，避免上面一行的错位公式补进检查框造成假绿。

## 证据

- 修复前（临时回退 `formula-draw.lisp` 改动并重建）：新探针失败，`dark=0`，框内是白的；日志 `.scratch/check-formula-retained-translation-before-fix-top.out`。
- 修复后：新探针通过，`dark=12`；日志 `.scratch/check-formula-retained-translation.after-fix2.out`。
- 修复前用离屏滚动截图也确认过同一形态（行内空档 + 公式错位到别的行）；该临时截图随后被修复后版本覆盖，用户的两张截图是最直接证据。修复后同一滚动 + retained replay 路径公式回到行内。
- `make test`（388 项）、`make test-esa`（12 packages）、`check-outline-piece-cache.lisp`（9/9）、`check-math-render-gui.lisp`（4/4）通过。
- `check-rd1-formula.lisp` 仍红：公式键入 refresh p95 约 77ms、删除约 146ms，预算 30ms。这是另一条热路径，本次未修，留给后续性能任务。

## 后续

- 用户需要重载/重启当前编辑器镜像才能拿到这次修复；活窗口里跑的还是旧代码。
- 曾尝试用用户的 `main_v2.eikon` 做真实文档回归，但该文件在 2026-12-21 19:33 后已不在原路径；回归改用自生成的 100 段公式文档。用户若在活窗口里还有未保存内容，重启前先另存。
- 用户确认效果后可删除本 ledger；若公式再次错位，先看对应 output record 的 `output-record-position` 是否被 retained 平移，以及自定义 replay 是否应用了它。
