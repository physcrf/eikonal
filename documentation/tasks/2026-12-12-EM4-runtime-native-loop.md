# EM4 Runtime-native loop：把自开发回合压成更少、更便宜的调用

状态：**取消（dropped，2026-12-12；S1–S3 已交付并保留，S4 不再续）**；拥有文件：本文件、
`documentation/tasks/README.md`（只登记）、`CHANGELOG.md`、
`code/chat/harness/harness-devtools.lisp`、
`code/chat/harness/harness-tool-registration.lisp`、
`code/chat/harness/harness-tool-registration-platform.lisp`、
`code/chat/harness/harness-case-brief.lisp`、
`code/chat/harness/harness-live-stream.lisp`、
`code/chat/harness/eikonal.chat.harness.asd`、
`dev/probes/check-repair-attempt.lisp`、`dev/probes/check-case-brief.lisp`、
`dev/probes/check-live-probe-smoke.lisp`、
`dev/probes/check-live-probe-fail-smoke.lisp`。

> 2026-12-12 决定：DC1 完成后**不重新规划 EM4**。S1–S3 的功能保留
> （`patch-form` / `repair-attempt` / case brief / `repair-finish` 的
> `finish:true`），S4（预热 / 工具面）取消。本文件留作历史证据，不再开窗口；
> 后续自开发成本实验另开独立窗口，不挂在 FM2 S4b/S4c 下。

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

### S2 case brief（done，2026-12-12）

`:repair`/`:runtime-dev` 的回合在用户消息前拼一段 <=2400 字符的事实简报：

- 最近一次探针的 PASS/FAIL、耗时、revision、`@@@` 行；
- prompt 里点名的 Lisp 文件的磁盘 outline（前 8 个顶层 form，index/kind/name/L 范围）
  与最后提交；
- 最近两份 bug ledger、image/budget；
- 短跟进（没有 probe/file 路径）不拼；`EIKONAL_CASE_BRIEF=0` 可关（A/B）。

它不跑探针：不把 40s 冷建加到每回合；简报明说“last run, not a reproduction”。
选择拼在用户消息里而不是 system prompt，是因为 EM3 S1 的 snapshot 证明模型会忽略
system prompt 里的建议。

### S3 repair-finish（done，部分：finish 标志）

`repair-verify {finish:true}` 在 PASS 后直接跑 `editor-finish` 证据门：
`probe_name` / `probe_parent` / `probe_head` 由刚测到的结果填，模型只给
`bug/kind/level/reproduced/before/after`（UI 另给 screenshot，L3 另给
restarted）。ACCEPTED 时写 finish 证据并回 NEXT（ledger + commit 仍由模型做）；
缺字段时回 NOT ACCEPTED，不写证据。**不自动写 ledger/commit**：pure 层可以，
UI 仍要看真窗；先把“验证 + 证据”合成一次调用，提交仍保留人在环上。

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

## 3. 结果（S1 + S2，2026-12-12）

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
- S2：`harness-case-brief.lisp`（新文件，接在 `harness-devtools` 之后、
  `harness-live-stream` 之前）；`chat-backend-send` 在 `:repair`/`:runtime-dev`
  下 `maybe-prepend-case-brief`。`check-case-brief` 11/0；`check-mode-prompt`
  仍 32/0（"say OK" 不含路径，不拼）；`check-repair-attempt` 仍 16/0。
  `make test-fast` 292/0；`EIKONAL_RUN=0 ./run.sh` BUILD-OK 0 own warning。
- S3：`repair-verify` 新增 `finish:true` 与 claim 字段；`%repair-finish-args`
  把 probe 三字段填好，`%repair-finish-text` 追加 finish 判定。`check-repair-verify`
  23/0（新增 claim 字段检查 + finish:true 缺字段 NOT ACCEPTED、不写证据）。
- **真模型离屏冒烟（2026-12-12 09:02）**：临时 workspace 的
  `.scratch/em4/live/sample.lisp`（`ATTEMPT-SAMPLE` 返回 1）+ 新探针
  `dev/probes/check-attempt-sample.lisp`（`LIVE-PROBE`）；prompt 直接给出
  `repair-attempt` 的精确参数，`EM1_MODE=repair` 跑 `run-turn.lisp`。
  结果：`completed`，1 次 `lisp-source` 调用（转录里工具对出现两次，`tool-count`
  1）、2 steps、**22,042 tokens**（input 21,158 / output 884 / cache-read
  21,632）、**7.9s**、0 tool-error；`PROBE: PASS (live)`、`@@@ 通过
  attempt-sample returns 2`、`ROLLBACK: not needed`；盘上 sample 为 2；没有
  bash/write/edit。模型 reasoning 提到 case brief 的 “probe file hasn't been
  run”，说明 S2 真的进了用户回合。
  这不是 benchmark：prompt 把参数喂死了，22k/7.9s 是下限；自然 bug 还要不带精确
  参数跑。
- **真窗（socket 驱动）冒烟（2026-12-12 09:09）**：用 `EIKONAL_RUN=1
  EIKONAL_CHAT_MODE=repair` 开真窗口，`EIKONAL_STATE_DIR`/`DSH_HOME` 指到可写
  `.scratch`，启动后把会话权限切到 `danger-full-access`、`grant-live-write`，
  通过 REPL socket 对活会话 `chat-send` 同一 prompt。结果：窗口可见、文件从 1
  改成 2 并 `已保存`；模型 **2 次** `lisp-source` 调用、3 steps、input 25,154 /
  output 1,932 / cache-read 48,384 tokens，第二次 `PROBE: PASS (live)`。
  **发现**：文件已在编辑器打开时，case brief 给的是**磁盘 stamp**
  （2528009893），而 `repair-attempt` 要的是 **buffer revision**（1）；第一次
  调用因此 `DOCUMENT_CHANGED`，模型看到错误后用 revision 1 重试才过。这是 S2
  的真实缺陷：brief 应经 session/bridge 查打开 buffer 的 revision，或同时给
  “disk stamp / buffer revision” 并标明用哪个。截图 `.scratch/em4/live/window2.png`
  （忽略目录）。
- **未验**：真窗人手按键的 L3（本次是 socket 驱动，不是用户点键）；自然 bug
  fixture 的 calls/tokens/wall 对照；finish:true 的 **ACCEPTED** 路径；自动
  ledger/commit、父提交预热。
- **S2.1–S2.3 修复**：`case-brief-text` 收 session，经 `chat:editor-query
  :lisp-source-outline` 查打开 buffer（bridge 忙时回退 `:read-file`，再回退磁盘
  并标明）；`repair-attempt` 在文件已打开时用 `:read-file` 把磁盘 stamp 解析成
  buffer revision，结果报 `REVISION: used ... instead of ...`；成功 bridge outline
  标成 `buffer outline`。提交 `46f8291e` / `b7579f80` / `2bac3d6f`。
- **真窗复测（09:15，S2.1–S2.3 后）**：同一真窗/socket，`sample4.lisp` 从 1 改 2。
  实际 prompt 里 brief 是 `buffer outline, revision 1`；模型 **1 次**
  `repair-attempt`、**2 steps**、input 22,266 / output 912 / cache-read 23,936、
  `PROBE: PASS (live)`，盘上为 2；截图 `.scratch/em4/live/window3.png`。此前
  09:13 那次用磁盘 stamp 1814134817 失败，是因为 bridge 在 turn start 忙、
  brief 回退磁盘；现在 brief 带 buffer revision，一次过。
- **自然 mini-fixture（2026-12-12 09:19，离屏真模型）**：`sample5.lisp` 的
  `ATTEMPT-SAMPLE` 返回 3，探针 `check-attempt-sample.lisp` 期望 2；prompt 只给
  绝对路径、症状和“优先 repair-attempt”，**不给** old/new/revision。结果：
  `completed`、**13 steps / 16 tool calls / 42,116 tokens**（input 34,811 /
  output 7,305）、**40.3s**、2 次 tool-error；模型先用 lisp-inspect/bash/read/grep
  探索，然后
  `repair-attempt {name:ATTEMPT-SAMPLE, old:"3", new:"2", revision:1097746452,
  probe:check-attempt-sample.lisp, live:true}` 一次 patch+live probe 通过，盘上为
  2；绿后还 read 了一次确认。
  - 传进去的 1097746452 是磁盘 stamp；工具解析成 buffer revision 1 后成功，
    说明 S2.2 在自然输入下也生效。
  - 这是合成的小任务，不是仓库真 bug，也没有 DSH 对照；42k/13 steps 不能直接
    当“比 DSH 快”的证据。
- **真 bug 对照（paragraph-origin，2026-12-12 14:29–14:32）**：两个 fresh clone
  都在 `a32e77b0`（future fix 已 scrub），同一份 prompt（只改路径），deepseek-flash。
  | 臂 | 结果 | steps | calls | tokens (in+out) | cache-read | wall |
  | :--- | :--- | ---: | ---: | ---: | ---: | ---: |
  | eikonal `:repair` + EM4 | PASS 7/0 | 51 | 58 | 89,938 (65,870+24,068) | 2.85M | 153.2s |
  | DSH headless | PASS | 41 | 51 | 86,294 (62,356+23,938) | 2.11M | ~160.6s |
  - 比值：tokens **1.04×**、steps **1.24×**、calls **1.14×**、wall **0.95×**。
    **没有做到“更省”**：墙钟略快，token/steps/calls 都更高；这不是“更快更省”，
    是“墙钟略快、成本略高”。
  - eikonal 用了新的 `patch-form`（3 次），但没用 `repair-attempt`/`repair-verify`
    （探针是 GUI/offscreen，不能 live）；探针仍走 bash，34 次 bash + 14 次 read
    与 DSH 相同。eikonal 的 `editor finish`/证据门与两次 lisp-inspect 是它多出的
    steps；DSH 没有 finish 门（协议不对称）。
  - 两边都提交：eikonal `b51fdd2e`、DSH `d383fb1c`；改的都是
    `%document-surface-record-paragraph` 的 `x → x + box-x`。
  - EM3 的 DSH 旧记录是 77/62/106.2k，这次 fresh run 是 51/41/86.3k；方差很大，
    以同一天的 fresh 对照为准。
- **S2.4 trial（eik2，14:37–14:46）：负结果，已 revert。** 给 case brief 加了
  “从 probe/ledger 推断源文件 + 一行 acceptance: repair-verify finish:true”，
  fresh clone `a32e77b0` 同 prompt 重跑：**100 steps / 109 calls / 152,609 tokens
  / 421.9s，`turn-end :budget max-steps 100`，没有提交**；模型自己加了
  `%probe-be-diagnostic` 打点并把括号改坏，越修越远。比 eik1（51/58/89.9k/PASS）
  和 DSH（41/51/86.3k/PASS）都差。
  - 失败原因（可见部分）：brief 同时给了 `document-surface-paint`（probe）和
    `engine-document`（ledger 旧根因）两个源文件；文件 outline 只列前 8 个
    form，目标 `%document-surface-record-paragraph` 在 ~L660，没进 brief；
    一行 finish 提示也没有阻止诊断环路。
  - 处理：`8c4e53b7` 把 S2.4 revert 回 S2.3（已知最好）；保留 eik1 的对照结论。
- **下一步**：若再做 brief，直接给**推断出的定义 form 文本**（函数名 + 行范围 +
  函数体），而不是文件前 8 个 form；不要从 ledger 引入旧根因文件。或者接受
  “eikonal 在 GUI 冷路径上不省”的结论，转向纯层 live 路径。
- **评测交互**：带 `check-*.lisp` 的 repair prompt 现在会多一段 brief；回放
  EM1/EM3 的 calls/tokens 对照时设 `EIKONAL_CASE_BRIEF=0`。

## 4. 下次会话从这里开始

先跑 `check-repair-attempt.lisp` 和 `check-mode-prompt.lisp`，再在真实窗口里用
一条纯层 bug 跑 `repair-attempt {live:true}`，记 calls/tokens/wall/first-green；
然后做 S2（case brief）与 S3（repair-finish），别先加 prompt 或门。
