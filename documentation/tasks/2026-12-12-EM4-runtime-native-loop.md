# EM4 Runtime-native loop：把自开发回合压成更少、更便宜的调用

状态：**in-progress（slice 1 落地，2026-12-12）**；拥有文件：本文件、
`documentation/tasks/README.md`（只登记）、`CHANGELOG.md`、
`code/chat/harness/harness-devtools.lisp`、
`code/chat/harness/harness-tool-registration.lisp`、
`code/chat/harness/harness-tool-registration-platform.lisp`、
`dev/probes/check-repair-attempt.lisp`、`dev/probes/check-live-probe-smoke.lisp`、
`dev/probes/check-live-probe-fail-smoke.lisp`。

## 0. 为什么做

EM3 的负结果：eikonal 能修好，但仍是 DSH 的约 1.3× tokens / 1.7× steps；
`first edit` 到 `first green` 之间约 69 次调用，其中大量是
edit → cold `run-probe`（约 40s）→ 读日志 → 再 edit。eikonal 的结构性优势不是
“更多工具”，而是**被测代码已经在 image 里**。这一线只做一件事：让
“改一个 form → 验证一次”成为一次调用、秒级、可回滚，且仍然保留冷验证作为收口。

不在这一线做：更多 prompt 规则、评测体系、默认档切换。

## 1. 切片

### S1 delta 编辑 + 原子尝试（done，2026-12-12）

- `lisp-source {op:"patch-form"}`：在一个顶层 form 里替换唯一的 `old → new`，
  校验结果仍是一个可读 form，走 `lisp-source-replace-form` 的事务/保存/装载；
  返回 delta + diff。模型不再重写整段 form。
- `lisp-source {op:"repair-attempt"}`：patch + save/load + 一次探针；红且
  `rollback`（默认 t）时用旧 form 文本恢复；一次调用返回 delta、PASS/FAIL、
  `@@@` 行与回滚结果。冷探针仍是默认。
- `live:true`：在活 image 里 `load` 带 `LIVE-PROBE` 标记的 GUI-free 探针
  （worker 线程 + 超时），零冷建；未标记的探针拒绝。live PASS 明确标为
  **candidate**，收口仍要冷 `repair-verify`。
- 为什么不是新工具名：`patch-form` / `repair-attempt` 是 `lisp-source` 的 op，
  动作空间仍是 10 个平台工具，不新增第 11 个，也不改 `:repair` 允许集。

### S2 case brief（未做）

turn start 时由 harness 组装一段有界简报：失败探针 + `@@@` 行、对应 form 与
`file:line:revision`、最近触碰它的 commit/diff、匹配的 bug ledger、image/budget。
目标是省 10–15 次探索调用；作为第一条 tool result，而不是再加一段 system prompt。

### S3 repair-finish（未做）

冷 HEAD + parent + 相关测试一次跑完，写 ledger/证据并返回 commit-ready；
`editor-finish` 拒绝没有它 PASS 的 claim。目标是把绿后约 20 次协议调用压掉。

### S4 预热与工具面（未做）

- turn 开始时后台建 parent worktree（S4 缓存），编辑后后台跑 HEAD 冷探针；
- `runtime-snapshot` 加 budget 行；
- `:repair` 隐藏 web/goal/todo/subagent/workflow/skill（schema 不是 token 差，
  看 steps 是否动）。

## 2. 约束

- live 只给 GUI-free、带 `LIVE-PROBE` 标记的探针；GUI/冷启动/重绘仍冷跑。
- 不碰 `code/chat/harness/` 的 agent 依赖做热载实验；结构性改动仍返回
  `:restart-required`。
- live PASS 不是证据；`editor-finish` 的父红/头绿/真窗/冷启动口径不变。
- 不改默认档；不新增门禁；不把探针升级成 CI。

## 3. 结果（slice 1，2026-12-12）

- 新 op：`patch-form`、`repair-attempt`（`lisp-source` 合并工具内），
  `live:true` 跑标记探针；默认冷探针、默认回滚。
- 新探针 `check-repair-attempt` 16/0：
  - patch 唯一/缺失/重复/空 old/空 new 的判定；
  - live runner 跑 `check-live-probe-smoke` 得到 PASS，未标记探针被拒；
  - `repair-attempt` 是 `lisp-source` 的 op、`:repair` 允许 `lisp-source`；
  - fake platform 下 PASS / 红回滚 / 关闭回滚三条编排。
- `check-mode-prompt` 32/0、`check-action-space-lists` 全过；
  `EIKONAL_RUN=0 ./run.sh` BUILD-OK、0 own compile warning；
  `make test` 383/0、`make test-fast` 292/0。
- **未验**：真窗 frame 下的端到端（platform `lisp-source-replace-form` 需要
  frame；本轮的编排用 fake platform 验，live runner 在探针进程验）；真实 bug
  fixture 的 calls/tokens/wall 对照；case brief / repair-finish / 预热未做。

## 4. 下次会话从这里开始

先跑 `check-repair-attempt.lisp` 和 `check-mode-prompt.lisp`，再在真实窗口里用
一条纯层 bug 跑 `repair-attempt {live:true}`，记 calls/tokens/wall/first-green；
然后做 S2（case brief）与 S3（repair-finish），别先加 prompt 或门。
