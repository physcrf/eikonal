# EM3 Live-first repair：把预算从探索/验证移到活 image

状态：**design**（2026-12-11）；拥有文件：本文件、`documentation/tasks/README.md`、
`documentation/README.md`（只登记）。**只规划；实现时另开窗口改代码。**

## 0. 为什么现在做

- EM1 的 v5 是目前最便宜的 eikonal pass：127,058 tokens、88 次调用、81 steps、
  404s，提交 `b78bee50`，独立探针 3/0。但 DSH 同一条 fixture 是 96,705 tokens、
  41 steps。eikonal 仍约 1.3× tokens / 2.1× steps。
- v5 的 88 次调用里，吃活 image 的只有 `lisp-eval` 2 次 + `editor` 1 次；主力是
  `bash` / `read` / `run-probe` / `edit`。**活工具占比很低，不是没有工具，而是
  运行时事实都要模型自己用 bash/read 找。**
- 粗略看，第一次源码编辑在第 33 次调用、最后编辑约在第 51 次；之后 ~37 次是
  回归探针、`run-test`/`make test`、bug ledger、CHANGELOG、commit、`editor finish`。
  这些也不该由模型一步步做。
- EM1 已经证明：加 prompt 规则能降 token，降不下调用数；软预算会被忽略。要改的是
  **默认可达路径**——让 harness 先把运行时事实摆好，让验证变成一次工具调用。

## 1. 目标与不变量

**目标**

1. **S1 回合快照**：每回合由 harness 注入一段有界的 `eikonal:runtime-snapshot`：
   image mode/generation/verified/drift/last-load、当前 buffer/page/mode/modified/
   revision、可见工具、最近一次探针的 `@@@` 行、frame/pane/focus/overflow。
2. **S2 一键验证**：`repair-verify` 跑 acceptance probe（当前/父提交）+ 小回归集 +
   `run-test`，返回紧凑 pass/fail 和失败行；绿了再写 ledger/commit（或给出下一步）。
   同时修 `editor finish` 在 git worktree 上把 `.git` 当目录的问题。
3. **S3 live-first 门**：`:repair` 下 `lisp-inspect`/`lisp-eval` 免审批；`bash` 只允许
   git、探针、构建；`ls`/`cat`/`sed`/`grep` 这类只读巡检要求走 `read`/`grep`/
   `editor`，或在门里要一句理由。
4. **S4 探针缓存**：`run-probe` 按 commit 缓存 worktree/fasl，或让当前 checkout 的
   探针走 live image 执行，减少冷建。
5. **S5 live-state fixture**：选一条必须看运行时状态的 bug（bubble/paint/frame），
   做稳定红探针，配对 DSH；这是“活 image 优势”的唯一证明。

**不变量**

- 不硬逼 live：源码级 bug 用 `read`/`grep`/`edit` 是对的；只在运行时状态任务上
  要求 live 优先。
- 不 fork `eikonal.harness`；只用 system-prompt sections、平台工具、tool-runtime
  restrict/gate 组合。
- 不新增仓库门禁；评测仍按需。
- 保留“通过 + 证据/提交”；比较时区分 **fix-only** 与 **full protocol**，
  不拿 eikonal 的全套协议对比 DSH 的修复-only。
- `:repair` 仍 opt-in；有数据再谈默认。

## 2. 切片

### S1 回合快照（P0，1 天）

- 在 eikonal 的 chat 层加一条**动态** prompt section（与 `app:eikonal-surface` /
  turn prompt 同层），装配时从当前 frame/agent 取：
  - image：boot mode、code generation、verified/unverified、hot/drift、last load；
  - editor：当前 buffer/page/path、mode（source/document）、modified、revision、
    caret/selection；
  - tools：`:repair` 可见工具名（一行）；
  - last probe：最近一次 `run-probe`/`run-test` 的 `@@@` 行（有界）；
  - frame：window/pane rects、focus、overflow（有界）。
- 要求有界（几百 token），取不到就省略，不抛错；在 frame 线程取数要有超时。
- 验收：同一条 caret fixture 的第一版快照对比——前 10 次调用里“为拿运行时事实而
  发的 bash/read”减少；不增加工具调用。

### S2 一键验证（P0，1–2 天）

- 新 `repair-verify` 工具（平台工具或 `editor-act` 的 op，二选一，别新增两个名字）：
  - 参数：`probe`、`rev`（默认 HEAD/父提交）、`regressions`（默认小集）、
    `finish`（是否写证据/ledger/commit）；
  - 输出：`(:status :ok/:fail :probe ... :parent ... :regressions ... :failure-lines ...)`；
  - 失败只回 `@@@` 行，不回整份日志；绿了才写 ledger/commit。
- 修 `editor finish` 的 worktree 路径：用 `git rev-parse --git-dir` 找 evidence 目录，
  不假设 `.git` 是目录。
- 验收：一次调用替代 ~10 次“run-probe + bash 读日志 + run-test”；证据文件仍能被
  `finish-check --audit` 认。

### S3 live-first 门（P1，1–2 天；S1/S2 有数据后再做）

- `:repair` 的 tool-runtime 允许集：`lisp-inspect`/`lisp-eval` 免审批；`bash` 白名单
  （`git`、`make`、`sbcl` 跑探针、进程控制）；只读巡检类命令拒绝，提示改用
  `read`/`grep`/`editor`。
- 给一条“前 N 次调用至少一次 live 查询”的软提醒，但不做硬失败；真正的门是 bash
  白名单。
- 验收：一条 live-state fixture 上 live 工具占比上升；没有误伤 git/探针/构建。

### S4 探针缓存（P1，1 天）

- `run-probe` 的 worktree/fasl 按 commit 缓存，结束不立即删；带 TTL/容量上限，
  `prune` 入口。当前 checkout 的探针优先在 live image 执行（若探针不需要冷启动）。
- 验收：同一 commit 连续跑两次，第二次不再冷建；`worktree list` 无泄漏。

### S5 live-state fixture（P1，1–2 天）

- 从 `2026-12-11-user-bubble-far-left.md` / `gui-frame-geometry.md` /
  `paint-trace` 里选一条能稳定红的；DSH 必须用 shell 反复重建/观察状态，
  eikonal 可以直接 `editor state/records` / `lisp-inspect`。
- 先跑 eikonal vs DSH 的 fix-only 对照，再跑 full protocol 对照；记录 live 占比、
  前/后调用数、tokens、steps、wall、pass、证据。

## 3. 约束

- 只改拥有的文件；只 `git add` 自己的文件。
- 不把 prompt 再加长来解决行为问题；S1/S2 是 harness 侧，S3 才是门。
- 不为 live 而 live：源码任务不强制 `lisp-eval`。
- 评测用独立 `EIKONAL_STATE_DIR`/`DSH_HOME`/workspace；不碰真实会话。
- 不把“127k 最低值”当保证；N 小，先测再下结论。

## 4. 新会话 brief

只带这一页。先读：

- EM1 任务书 §5（v1–v5 数据、预算校准）；
- `code/chat/harness/harness-mode-prompt.lisp`、`harness-surface.lisp`、
  `harness-live-stream.lisp`；
- `dev/agent-eval/bugfix/`（driver、fixtures、README）。

先做 S1 + S2，不要先改 prompt 或加 gate；用同一条 caret fixture 量“前 10 次调用的
live 占比、修完后调用数、总 steps/tokens”。S1/S2 没有改善再做 S3/S4；S5 另开。

## 5. 结果（待填）

- S1/S2：待开工。
- S3/S4/S5：待 S1/S2 判据。
