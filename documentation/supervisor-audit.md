# 回合/进程监督（B5 审计）

> 状态：B5 完成（2026-12-04）：登记/记录/复位/演练/restart；决策不 force-kill turn。这份清单回答「supervisor 要管什么、
> 现在谁能被停」，是 B5 动代码前的底稿。线程/进程创建点用
> `python3 dev/probes/check-thread-sites.py` 复核（当前 **25 处 / 24 文件**）。

## 1. 一个回合涉及哪些执行体

| 执行体 | 创建点 | 归谁 | 现在怎么停 |
| --- | --- | --- | --- |
| 聊天回合线程 | `chat-input-history.lisp` `send-chat-message`，名字 `eikonal chat turn` | 会话槽 `chat-session-turn-thread` | 后端 `chat-interrupt-turn`（异步 signal）；线程本身不被杀 |
| 回合停滞看门狗 | `chat/watchdog.lisp`，名字 `eikonal 回合停滞看门狗` | 每回合 watchdog 对象 | 默认 **不启动**（`*CHAT-TURN-STALL-SECONDS*` NIL）；启动后靠 stop 标志退出 |
| 回合里的工具 | 调度线程 / dispatch pool worker | 工具 registry | 默认预算 10min；超时/失败 kill pool body；bash 杀进程组 |
| 模型 HTTP | `util/http` 请求线程（`dsh http request`） | 每请求 | 流式/capped abort 关流；deadline 超时回收线程（B2） |
| child eval | `eval-in-child` 独立 SBCL | 每次求值 | SIGKILL 进程；全局 Stop |
| `:worker` eval | 调用线程 + watchdog（`eikonal worker eval watchdog`） | `*active-worker-evals*` | `EVAL-CANCELLED` 中断；Stop 会遍历 |
| `:frame` 交接 | frame 线程 + pending | frame 的 `frame-editor-read` 槽 | 只取消**未开始**的 thunk；已开始不 unwind |
| 子代理 / workflow | harness 线程或独立 spawn | harness 的 agent 树 | `agent-cancel`；进程树由 reaper 收 |

## 2. 崩溃隔离现状

- **frame 线程**：`with-noted-errors` 把失败收进 error inbox（B9），命令边界
  （`execute-command`）有 outcome，不把异常送回顶层。
- **聊天回合线程**：`chat-finish-turn` 的 `unwind-protect` 负责复位状态、停 watchdog；
  线程起不来时 `send-chat-message` 有 handler（abort-turn + 卡片恢复）。
- **child eval**：进程隔离，子进程崩溃只是一条失败结果。
- **worker eval**：watchdog + Stop；中断式，半成品不回滚。
- **工具**：bash 进程组可杀；通用工具只有协作 signal。
- **子代理**：同镜像线程或 spawn；没有独立 supervisor。

## 3. 缺口（B5 要补的）

1. **没有统一登记**：turn 线程、watchdog、poller、http 线程各在各的槽/闭包里；
   没有一个「这一回合的执行体集合」可以一次列出/一次停。
2. **turn 线程不可强制中止**：后端 `interrupt` 只是异步请求；如果回合卡在
   Lisp 里（不是模型请求），只能等。没有「先 signal，超时后杀线程」的兜底。
3. **restart 只有人工**：Stop 之后要用户再发一次；没有 `M-x restart-last-turn`
   或自动 restart/预算。
4. **`:frame` 已开始的 thunk 仍不可杀**（B4 决策：UI 线程安全）。
5. **崩溃后状态**：回合线程若被外部杀掉（非 unwind），会话可能停在 `:running`；
   没有 supervisor 扫「running 但没有活线程」的会话。
6. **子进程树**：harness 的 reaper 收 spawn 的树，但和编辑器的 Stop 不共享一个
   「kill tree」入口。

## 4. 建议的 B5 分片

- **B5.1 登记**：回合级 registry（session → turn thread/watchdog/poller/请求 signal），
  暴露 `M-x show-turn-threads`（只读）。
- **B5.2 取消序**：`Stop` = 先 signal → 等 N 秒 → 仍在跑则记录「不可中止」并
  dump 栈（不默认 `destroy-thread`）。
- **B5.3 restart**：`M-x restart-last-turn`（复用最后一条 user 消息）与会话自检
  （running 但没有活线程 → 复位成 IDLE + 一条说明）。
- **B5.4 崩溃演练**：离屏 frame 里强制杀掉回合线程，断言 frame 还活着、会话能复位
  （类似 `check-red-team-live`）。

## 5. 验证

- 静态：`python3 dev/probes/check-thread-sites.py`（报告）。
- 行为：`make smoke`（frame 起/编辑/撤销/存盘）、`make stop-paths`、
  `dev/probes/check-stop-worker-eval.lisp`；B5.4 落地后加一条「杀回合线程」的
  离屏探针。
- 没有窗口前不引入「自动杀 thread/destroy-thread」；先做只读登记与状态自检。

## 6. B5.1 结果（2026-12-04）

`M-x show-resources` 新增「回合线程（B5 登记）」：读 `all-chat-sessions` 的
`chat-session-turn-thread`，只列 `thread-alive-p` 为真的，显示状态与线程对象。
没有新增第二份登记表；`make turn-threads` 探针验证「活线程出现、死线程不出现」
（2/2）。

## 7. B5.3 结果（2026-12-04）

`chat-stale-turn-sessions` / `chat-repair-stale-turns`（eikonal.chat）：
`:running` 且 turn thread 为 NIL 或 `thread-alive-p` 为假 → 陈旧；
`M-x repair-stale-turns` 显式复位并留 `:error` 消息。`M-x show-resources`
显示「陈旧回合」计数。探针 6/6。**线程活着但卡死不属于这里**（B5.2）。

## 8. B5.2 结果（2026-12-04）

`chat-supervise-stop`：Stop 后等 `*STOP-SUPERVISOR-GRACE-SECONDS*`（默认 3s），
仍在 `:running` 的会话追加一条 `:error` 说明；`*STOP-SUPERVISOR-DUMP-BACKTRACES-P*`
为真时中断 turn 线程打印 50 行栈。**不 destroy-thread**；复位仍由 B5.3 或用户
重试完成。探针 4/4。

## 9. B5.4 结果（2026-12-04）

`make supervisor-drill`：离屏 frame + 假 `:running` 会话 + `bt:destroy-thread`
模拟外力杀线程；frame 全程存活，B5.3 判陈旧并复位，留 `:error` 消息。**8/8**。
`restart-last-turn` 仍未做。

## 10. restart 结果（2026-12-04）

`M-x restart-last-turn` / `%restart-last-turn`：重发最后一条 `:user` 消息；
忙/无会话/无用户消息时拒绝。`make restart-turn` 7/7。可 kill 的线程组与
kill-tree 仍未做。

## 11. B5 收口决定（2026-12-04）

B5 的「killable」按以下边界完成：turn 线程 **signal + 宽限记录 + dump**，不
`destroy-thread`；子进程由工具自身的 `kill-group` / SIGKILL / `kill-tasks` 停；
子代理树由 harness `agent-cancel` 沿父 signal 向下传播。没有第二套 kill-tree。
理由与风险见 [tasks/B §23](tasks/B-runtime-control.md)。
