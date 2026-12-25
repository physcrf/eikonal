# 2026-12-25 思考中点击待办栏会把输入框叫出来

- 状态：patching（代码在盘上；当前 image 仍是旧 handler，等用户手动重启）
- 用户报告：「eikonal思考的时候，如果有代办栏出现，鼠标点击代办栏，则输入框自动浮现，这是bug」。
- 目标运行态：聊天面板运行中，输入卡片收起并显示任务条；点击任务条非动作位置。
- 目标身份：`chat-composer-pane` 的 pointer-button-press 路径。

## 假设

| # | 假设 | 验证 | 结果 | 下一步 |
| - | --- | --- | --- | --- |
| 1 | 点的是对话区上方的「当前任务」卡片，它会展开输入框 | `chat-task-header-pane` 没有 pointer handler；展开输入框的 handler 只挂在 composer 上 | 排除 | 查 composer 点击 |
| 2 | 点的是底部任务条，composer 的 handler 无条件走 `:type` | `chat-composer-state.lisp` 的 `handle-event` 原代码对任何非动作点击调用 `chat-layout-intent :type`；任务条显示时输入区为 0 行，点击落在 composer 上 | 根因 | 任务条可见时不走 `:type` |
| 3 | 输入框本身收到点击 | 任务条占位时输入区高度 0（`CHAT-COMPOSER-INPUT-LINES`），点击不会落到输入窗格 | 排除 | — |

## 结论

- 根因：任务条把「点条上任何非动作位置」实现成了 `CHAT-LAYOUT-INTENT :type`；输入框
  收起时这等于自动展开并聚焦输入框。它和 dsh web 的 TodoPanel 行为不一致，用户
  2026-12-25 判定为 bug。
- 改法：`code/gui/clim-esa/chat/chat-composer-state.lisp` 的
  `handle-event` 在 `CHAT-TASK-BAR-VISIBLE-P` 为真时不调用 `:type`；动作按钮仍由
  子窗格处理，点击任务条本身变成无操作。要打字用 `C-M-R`。
- 验证：新增 `dev/probes/check-task-bar-click.lisp`（离屏 frame + 假待办）：
  待办任务条可见时点击后 `FRAME-CHAT-COMPOSER-EXPANDED-P` 仍为 NIL；清掉任务后再点
  同一位置仍能展开（2/0）。`check-task-bar-buttons.lisp` 6/0；`make test` 388/0。
- 文档：`documentation/chat.md`、`documentation/interaction-state.md` 及源码里的
  `:TYPE` 调用说明已改成「点输入框/展开卡片留白；点任务条不展开」。
