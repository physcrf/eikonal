# 2026-12-25 自动重启与「没有自行触发重启」不一致

- 状态：patching（代码与用户 config 已改；当前运行 image 仍是旧代码，等用户手动重启加载）
- 用户报告：「eikonal在思考完成之后说没有自行触发重启，但实际上已经自动重启两次了」。
- 现场：
  - `~/.eikonal.d/selfmod/supervisor.log`：2026-12-25 16:57:14 重启 pid=747235
    （restarts=1），17:21:18 重启 pid=759531（restarts=2）。
  - 两次 `restart-request-*.sexp` 的 reasons 都是 `RUNTIME_COMPILE_REFUSED`：
    16:48 是 `content-lines.lisp` 顶层 `defstruct`，17:08 是 `display.lisp` 顶层 `let`；
    operations 都是 `:RESTART-REQUIRED`，session 都是
    `chat:4007154689-0308481883-00000002-143073`。
  - 该会话的回复说「按你的要求，我没有自行触发重启；重启后源码生效」。

## 假设

| # | 假设 | 验证 | 结果 | 下一步 |
| - | --- | --- | --- | --- |
| 1 | agent 显式调用了 `selfmod-request-pending-restart :operation :restart` | 两次审计的 operation 都是 `:restart-required`，原因是文件装载被拒，不是显式请求 | 排除 | 查结构装载 |
| 2 | 外部进程/用户触发了重启 | supervisor 日志里都有 pending-restart + restart-ready 握手；request 文件来自同一会话 | 排除 | 查 pending 的来源 |
| 3 | 结构文件装载被拒后自动建 pending，回合结束 harness 又写 ready，supervisor 按设计重启 | `platform-write.lisp` 的 `RUNTIME_COMPILE_REFUSED` 调 `selfmod-request-pending-restart`；`harness-live-stream.lisp` 收尾无条件 `selfmod-mark-restart-ready`；supervisor 只在 pending+ready 后 TERM | 根因 | 关闭自动重启通道 |
| 4 | `editor finish` 本身创建了 restart 请求 | finish 只读 pending 并返回 `FINISH: PENDING-RESTART`，不写 pending/ready | 排除 | — |

## 结论

- 根因：系统没有记录用户「不要自动重启」的持久偏好。agent 虽然没有显式请求
  restart，但它在结构文件上触发过 `RUNTIME_COMPILE_REFUSED`；pending-restart 是
  自动落的，随后 turn 收尾自动写 `restart-ready`，supervisor 按默认协议重启。agent
  的「没有自行触发重启」只描述了没有显式发请求，实际结果仍会自动重启。
- 改法：
  - 新增 `selfmod-auto-restart-enabled-p`，读 `EIKONAL_SELFMOD_AUTO_RESTART`；
    `selfmod-mark-restart-ready` 在关闭时不写 ready、记录
    `:restart-ready-suppressed`，pending 留给用户手动重启。
  - `editor finish` 的 `PENDING-RESTART` 结果和 pending 摘要显示
    `auto-restart: enabled/disabled`；runtime-dev 提示同步说明。
  - `~/.eikonal.d/config.lisp` 写入
    `(setf (uiop:getenv "EIKONAL_SELFMOD_AUTO_RESTART") "0")`；当前运行 image 也
    设了同名环境变量（但新判定函数需重启才加载）。
  - `documentation/self-modification.md`、`documentation/runbook.md`、`run.sh`
    说明关闭方式。
- 验证：`check-restart-lifecycle-state.lisp` 的「关闭自动重启不写 ready、重新启用
  又写 ready」检查通过；`make restart-lifecycle` 通过；`make test` 388/0；harness
  系统冷编译通过。
- 遗留：当前 image 的 `selfmod-mark-restart-ready` 仍是旧定义；用户手动重启后新
  代码与 config 才生效。生效后仍会记录 pending-restart（这是结构改动的真相），但
  不再自动重启；需要更新时由用户自己重启。
