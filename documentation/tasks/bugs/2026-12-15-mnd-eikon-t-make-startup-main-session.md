# 2026-12-15 重启后打开 mnd.eikon 光标仍在 T 上（启动路 make-startup-main-session 没设前缀）

- 状态：closed（ticket `20261215-112741-0682`）
- 用户报告：我打开mnd.eikon，光标还是停留在The model的T上，而不是章节1
- 种类：ui
## 复现

- 冷启动带文件（`eikonal mnd.eikon`）：`make-startup-main-session`（gui-layout.lisp）在 layout 阶段
  直接把读好的 tree 文档装成主窗格 session，**不经过 `open-path` / `open-tree-main-surface`**；
  上一修只挂在后者上，所以启动打开后 `document-surface-caret-prefix` 仍是 NIL，caret metrics
  `x=37.0 char #\T`（文字起点），编号「1」没被盖住。
- 上一工单 `20261215-111634-3003` 的探针用 `open-path` 打开（运行中打开），因此绿；
  探针没覆盖真实启动路。

## 假设

| # | 假设 | 验证 | 结果 | 下一步 |
| - | --- | --- | --- | --- |
| 1 | 启动后 `document-surface-enter-starting-prefix` 真正在活窗格上跑也不生效 | live frame eval 直接调用返回 0、metrics `x=15.0 char #\1` | 否（函数本身没问题） | 查谁该调用它 |
| 2 | 启动路不走 `open-path` / `open-tree-main-surface` | gui-layout.lisp:341 `make-startup-main-session` 直接 setf session；`open-tree-main-surface` 只有 files-open.lisp:325 一个调用点 | 成立 | 启动装 session 时记待办，第一次 display 兑现 |
| 3 | 在 `make-pane` 阶段立即量版面 | 报 `Sheet #<DOCUMENT-SURFACE-PANE STUFF> is not grafted` | 立即兑现不可行 | 只记待办（`document-surface-defer-starting-prefix`），首次 display 兑现 |

## 验收

- probe：`dev/probes/check-open-caret-start.lisp`（改为 `EIKONAL_OPEN_FILE` 启动 frame，走真实启动路，10 项）
- 父提交：`HEAD^`（`7ab16e3d`）worktree RED（EXIT:1）；`OLD_OPEN_CARET=1` 4/10 失败（`prefix=NIL x=37.00`）
- HEAD：10/10 通过（`@@@ OPEN-CARET-START-OK`）；`repair-verify` PASS（388 tests / 0 failures；
  regressions `check-heading-number-caret.lisp`、`check-caret-display-formula.lisp` 绿）
- 冷启动实窗 image `boot-4006294109-3F356C`：打开时 `prefix=0 pending=NIL metrics (15.0 ... #\1)`；
  实键 Right（focus EDITOR）后 `prefix=NIL metrics (37.0 ... #\T)`、offset 0（离开前缀回文字开头）；
  实键 Left 回到前缀格，focus EDITOR 截图蓝块盖住「1」：
  `/home/crf/Nutstore/Notes/sf/open-caret-start-startup-fixed.png`
- `make test-fast`：`@@@ TEST-FAST-OK`
- commits：95dfec68

## 备注

修复：pane 加槽 `caret-prefix-pending-p`（document-surface.lisp）；`gui-layout.lisp` 装启动 session 后
`document-surface-defer-starting-prefix` 记待办；`document-surface-display`（document-surface-paint.lisp）
第一次有版面时 `document-surface-fulfil-starting-prefix` 一次性兑现（光标若已被移走则不设）；
运行中打开仍走 `document-surface-request-starting-prefix`（open-tree-main-surface）。两个入口都导出到
`EIKONAL.EDITOR.SURFACE`（surface-packages.lisp）。
