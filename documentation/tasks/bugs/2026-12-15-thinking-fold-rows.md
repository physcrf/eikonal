# 2026-12-15 思考时折叠行不见了，只剩思考框

- 状态：fixed（无 ticket；DSH 会话直接修，未走 eikonal ticket 门）
- 用户报告：eikonal 思考的时候，折叠行不见了，只剩下思考框。
- 种类：ui
- 目标运行态：聊天回合 `:running`、本回合最后一段过程内容正在追加；实时思考框与转录区并存。

## 假设

| # | 假设 | 验证 | 结果 | 下一步 |
| - | --- | --- | --- | --- |
| 1 | UD3.5（526df1de）把 `RUNNING` 改成「也并串」，本回合过程消息并进一个默认折叠的 `:chat-process-group`，思考时只剩总账与实时思考框 | 读 `chat-message-default-fold-p`（`(declare (ignore running))`）与 `chat-transcript-items`；旧注释仍写「跑着时不并串（用户 2026-10-13）」；`check-chat-running-fold-rows` 在父提交上跑出 `groups=(3)`（3 条过程消息并成一组） | 成立：折叠行被并进默认折叠的组里 | 恢复跑着时不并串 |
| 2 | 过程组折叠状态被刷新重置，用户展开的组又自己折回去 | 活镜像里把最后一个组展开，等实时刷新 4 秒后仍为展开；`sync-chat-process-group-folds` 只对新 key 写默认折叠 | 不成立：不是折叠状态丢失 | 结束 |
| 3 | 实时思考框把转录区最后一行挤出视口/盖住 | 截图核对实时思考框出现时总账行仍可见（117/129 条工具调用两帧都能看到）；点击/滚动探针无异常 | 不成立：不是覆盖/裁剪 | 结束 |

## 结论

- 根因：`526df1de` 的 UD3.5 改动把 `chat-message-default-fold-p` 的 `RUNNING` 分支删掉（`(declare (ignore running))`），`chat-transcript-items` 跑着时也把最后一段过程消息并成一个过程组；过程组首次出现默认折叠，所以思考中转录区只剩一条总账行，过程项自己的折叠行（思考/工具调用/工具结果）全被收进组里。实时思考框是单独的四行窗格，还在，于是看起来「折叠行不见了，只剩下思考框」。
- 改法：
  - `code/chat/fold.lisp`：`chat-message-default-fold-p` 恢复 `running → NIL`；`chat-transcript-items` 跑着时最后一段过程消息不并串，每条过程消息各包成单消息过程组（保留 UD3.5 的稳定 key 与块折叠模型），回合收尾才并成总账；合并工具结果留下的空占位消息不包成组（避免空折叠行），仍推进 `:MESSAGE` 下标。
  - `dev/probes/check-chat-running-fold-rows.lisp`：4 检查覆盖跑着时分组、思考项单独成组、收尾并串、RUNNING 谓词。
- 证据：
  - 新探针当前通过 4/0；父提交（HEAD）上红 2/4：`groups=(3)`、RUNNING 谓词返回 T。
  - `check-chat-process-group-block` 6/0；`check-chat-running-fold-rows` 4/0；`make test-fast` 539/0；`make test` 388/0。
  - commits：a02d7a36
- 未做/注意：
  - 没有重启用户正在运行的 eikonal 窗口，冷启动活窗未复验；活镜像还是旧分组逻辑，需重启（或热加载 `code/chat/fold.lisp`）后思考中的折叠行才会回来。
  - 工作树里 `code/chat/fold.lisp` 在本提交之后仍有别人未提交的清理（删掉 `chat-message-final-answer-p`、工具展示表、`chat-message-process-p`、`chat-group-duration` 等）；本提交只带本次修复，没有带那些清理。
  - UD3.5 的单条过程组块模型保留；回合收尾时单条组会并成一个总账组，这是 2026-10-13 的既有口径。
