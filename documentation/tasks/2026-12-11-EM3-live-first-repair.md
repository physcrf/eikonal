# EM3 Live-first repair：把预算从探索/验证移到活 image

状态：**completed（带偏差，2026-12-11）**；拥有文件：本文件、`documentation/tasks/README.md`、
`documentation/README.md`（只登记）。S1/S2/S4 落地，S3 默认关，S5/S6/S7 见 §5；
eikonal 能修好但总成本仍高于 DSH（约 1.3× tokens / 1.7× steps）。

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

## 5. 结果

### S1 运行时快照（2026-12-11，已落地）

- 新文件 `code/chat/harness/harness-runtime-snapshot.lisp`，在 `harness-backend`
  之后、`harness-surface` 之前加载；`register-eikonal-surface` 在树根同时注册
  `app:eikonal-surface`（10100）与 `eikonal:runtime-snapshot`（10150），返回两者
  合起来的 disposer。
- 每回合第一次装配时取一次（按 `(agent, turn)` 缓存，weak key；同回合后续步骤
  复用，不重复查 frame）。内容：
  - image：boot mode / hot / drift / loads / unverified（`IMAGE-IDENTITY`，找不到
    平台就省略；和 `app:eikonal-surface` 已有的 image/页面/窗格段不重复）；
  - tools：当前动作空间与允许的平台工具名；
  - last probe：最近一次 `run-probe` 的名字、PASS/FAIL、耗时、revision、最多 3 条
    `@@@` 行；
  - last test：最近一次 `run-test` 的 mode/status/tests/failures/耗时；
  - frame：window/sheet/focus/overflow（`:scene`，1.5s 超时；无 bridge/超时省略）。
- 边界：总长 1200 字符（超长按整行截断并标 `[truncated]`）；所有取数
  `handler-case` 包住，取不到就省略；prompt 仍以事实为主，不加规则。
- 记账点：`%run-dev-probe`（HEAD 与 rev 两支）、`run-test` 工具、`repair-verify`
  （复用前两者）。这样模型下一步看到的 `last probe` 是刚发生的，而不是要自己再读
  日志。

### S2 一键验收（2026-12-11，已落地）

- 新工具 `repair-verify`（`code/chat/harness/harness-tool-registration-platform.lisp`），
  `:repair` 允许集从 9 增到 10；加入 `+NO-APPROVAL-AGENT-TOOLS+`（例行验证，
  run-test image 自己的写闸不变）。参数：
  `probe` / `env` / `parent_rev`（默认 `HEAD^`，`none` 跳过）/ `regressions`
  （逗号或空白分隔的额外探针）/ `timeout_ms` / `test_timeout_sec` / `skip_tests`。
- 顺序：HEAD 探针 → （HEAD 红就停，不冷建父提交）→ 父提交探针（detached worktree，
  冷建上限 600s）→ `eikonal.test` image 回归 → 额外 regression 探针。父提交必须红、
  HEAD 必须绿；父探针跑不起来时回 `PARENT: CANNOT_CHECK` 并让 VERIFY FAIL（不能把
  “没跑”当绿）。失败只回 `@@@` 行（最多 20 行失败行），不回整份日志。
- PASS 的 `NEXT` 行给出剩余的 ledger / commit / `editor-finish` 字段；本切片**不**
  自动写 ledger、不自动 commit、不伪造 finish 证据。父提交 worktree 仍然每次冷建，
  S4 的缓存/`prune` 未做。
- finish 证据目录：`%finish-evidence-directory` 改用
  `git rev-parse --git-common-dir`（新 `%git-common-directory`），`dev/finish-check.sh`
  同步；链接工作树里 `.git` 是文件，不再假设它是目录。
- 顺手修了 `%probe-shell` 的命令字符串：`printf '\n@@@ EXIT:%d\n'` 在 Lisp 字符串里
  被读成字面 `n@@@ EXIT:0n`，现在用 `~%`，`run-probe`/`repair-verify` 的 `@@@` 行
  干净了（判定逻辑不变）。

### 探针与构建

- `dev/probes/check-mode-prompt.lisp`：31/0（新增 snapshot 段、last probe、长度上限、
  repair-verify 允许/可见共 8 项）。
- `dev/probes/check-repair-verify.lisp`（新）：17/0。真跑 `repair-verify` 对
  `check-util.lisp`（`parent_rev=none`、`skip_tests=true`）得到 `VERIFY: PASS`；
  非法探针名在起进程前被拒；`%git-common-directory` 在主 checkout 与临时链接工作树
  都指回主 `.git`；finish 证据目录跟 common dir。
- `dev/probes/check-finish-evidence.lisp`：9/0（worktree 改造后证据仍能生成/核对）。
- `dev/probes/check-action-space-lists.lisp`：18 项全过（repair 10 个）。
- `make test-fast`：6069/0（2321ms）；`make test`：383/0（6012ms）；`EIKONAL_RUN=0 ./run.sh`
  BUILD-OK（8 条 own compile warning 均为既有：platform 2、live-stream 1、goal 2、
  status 3；新文件 0 warning）。

### S4 探针缓存（2026-12-11，已落地）

- `%probe-worktree` 现在按 SHA 把 detached worktree 留在状态目录
  `verify-worktrees/<sha>/`，同一 revision 第二次直接复用（探针文件每次从当前
  checkout 覆盖，fasl 留用）；输出加 `reused NIL/T`。
- 上限：TTL 默认 7 天（`EIKONAL_PROBE_WORKTREE_TTL_SECONDS`）、容量默认 8 个
  （`EIKONAL_PROBE_WORKTREE_MAX`）；每次 rev 前按 TTL/容量回收，`run-probe
  {prune:true}` 是显式全清入口，随后 `git worktree prune`。
- 只接受 `verify-worktrees/` 下的路径做删除（`%path-prefix-p` 守卫）。
- 实测（`check-probe-cache.lisp`，9/0）：父提交探针第一次 40,985ms（建+冷编译），
  第二次 5,709ms（复用），同一 SHA、`built-p T`；prune 后目录和 `git worktree
  list` 都不再出现。`repair-verify` 的父提交检查因此第二次起不再付冷建。
- 未做：worktree 的 `_eikonal-fasl` 与 probe 的 `EIKONAL_STATE_DIR` 仍共用；并发
  两个父提交检查没有额外隔离（S4 只缓存，不做并发调度）。

### 单跑记录（2026-12-11 22:19，N=1，非判据）

控制 fixture 用真实模型跑过一轮（`dev/agent-eval/bugfix/run.py --fixtures
control-add control-edit control-answer`，`:repair`，deepseek-flash）：

| fixture | pass | calls | tokens | tool-errors |
| :--- | :--- | ---: | ---: | ---: |
| control-add | 3/3 | 6 | 18,623 | 0 |
| control-edit | 3/3 | 6 | 18,495 | 0 |
| control-answer | 3/3 | 2 | 17,057 | 0 |

EM1 当时（2026-12-11 20:28）的 control-edit 是 29,670 tokens / 5 次工具调用、
control-answer 18,920 / 1 次；这次更低，但 N=1、控制 fixture 也不含运行时状态，
**不能当成 S1 的收益**。结果文件 `.scratch/em1/results-20261211-221944.json`。

### caret fixture 单跑（2026-12-11 22:25，N=1；不是 DSH 对照）

用 `6b570ffa` 的隔离 worktree（复制当前 `code/chat/harness` + persona）跑
`real-caret-prompt.txt`，`:repair`，deepseek-flash：

| 版本 | 通过 | calls | tokens | steps | tool-errors |
| :--- | :--- | ---: | ---: | ---: | ---: |
| EM1 v5（仅 5 个 mode 文件，无快照） | 是 | 88 | 127,058 | 81 | 0 |
| EM3 S1/S2（本轮） | 是 | 101 | 183,789 | 97 | 5 |

- 前 10 次调用仍全是 `read`/`bash`/`run-probe`，**live 工具 0 次**；第一次源码编辑在
  第 58 次（v5 是第 33 次）；`repair-verify` 在第 85 次用了 1 次，`run-test` 2 次，
  `editor` 1 次。5 个 tool-error 含 `ask_user_question` 与两次 `run-test` 失败。
- `repair-verify` 本次输出 `VERIFY: FAIL` 是正确的：HEAD 绿、父提交红，但两边 checkout
  的 image 套件是 384/2（`check-api-surface` 等旧 checkout 与复制代码的差异）、模型又
  选了在该 checkout 上红的 `check-line-prefix.lisp` 回归。工具没有掩盖红。
- 这次运行**没有显示 S1/S2 降低调用数**（数值反而更高），但：(1) N=1，v5 自身的四次
  运行就在 127k–358k/88–137 之间摆；(2) 该 fixture 是源码级 bug，前 10 次调用确实
  不该有 live 需求，符合「不硬逼 live」的不变量。因此不能据此判定 S1/S2 有效或无效；
  要判它，需要 S5 的 live-state fixture。
- 新发现的输出可读性问题已修：`PARENT: PASS` 在「父提交红」时也会出现，现改为
  `PARENT: RED (expected)` / `GREEN (unexpected: not a fix-vs-parent claim)`。

### S5 对照：paragraph-record-origin（2026-12-11 23:00，隔离 clone，单次）

**方法论教训（作废的第一次）**：一开始用主仓的 `git worktree` 做两个 fixture。两种树共享
同一个 object database，eikonal 从 `git log --all` 找到了未来的修复提交 `0dd19a98`，
DSH 又直接 `git show` 了 eikonal 刚提交的 `6bbc8715` —— 两边都在抄答案，数据作废。
S5 的 fixture 必须是**独立 clone**：clone 到 `.scratch` 下，`remote remove`、删分支/
tag、`reflog expire`、`gc --prune=now`，确认 `git log --all` 里没有未来修复。

隔离后同一 prompt（只有 probe 命令和症状，不给根因）：

| 侧 | 结果 | calls | steps | tokens (input+output) | wall | tool-errors |
| :--- | :--- | ---: | ---: | ---: | ---: | ---: |
| eikonal `:repair` | **FAIL**（`turn-end :budget max-steps 100`） | 103 | 100 | 131,240 | 434.8s | 2 |
| DSH headless | **PASS 7/0** | 77 | 62 | 106,246 | 未记 | 0 |

- eikonal 在第 25–28 次调用用了 `lisp-inspect` + `lisp-eval`，之后仍是大量 bash/read；
  到 100 步预算用完时还在加临时 trace，probe 仍 4 红。
- DSH 只用 bash/read/edit/grep 就定位到 `%document-surface-record-paragraph` 的
  `output-record-position`，第 62 步完成并让 probe 7/0。
- 不对称要说清：DSH 没有 100 步上限，eikonal `:repair` 有（EM1 的协议决定）。但比较
  的是**各自默认协议下完成同一任务**：DSH 62 步完成，eikonal 到 100 步仍在加临时
  trace，probe 仍红。即使把 eikonal 预算放宽，已经花掉的 103 calls / 131k 也高于 DSH
  的 77 / 106k；没有证据说 S1/S2 把成本降下来了。
- 结论：在这条 runtime-record fixture 上，S1 快照 + S2 一键验收**没有带来优势**；
  eikonal 的探索/协议成本高于 DSH。按 §1 的判据，接下来要么做 S3（限制 bash 巡检、
  强制 live 优先），要么承认 `:repair` 的 100 步预算/路由不是这两片能救的，先改预算
  与路由再谈 prompt。不能把这次失败归因于「fixture 太难」——DSH 在同一 clone 上过了。
- 复现材料：`.scratch/em5/prompt.txt`、`iso-eik/run/result.json`、`iso-dsh-run/events.jsonl`、
  两侧 `code/gui` diff（`iso-eik-gui.diff` / `iso-dsh-gui.diff`）。

### S3 bash 巡检门（2026-12-11，opt-in，默认关）

- 门本身：`%repair-bash-gate` 在 `:repair` 的 `tools/pre-execute` 上拒绝第一段是
  `cat/ls/sed/head/tail/grep/find/wc/awk/...` 的 bash，提示换 read/grep/editor；
  git/make/sbcl 探针/进程控制/`cd` 前缀/管道过滤仍放行。`EIKONAL_REPAIR_BASH_GATE=1`
  打开，默认关。
- 分类器探针 `check-repair-bash-gate` 29/0（放行/拒绝两组）。
- **同一隔离 clone 上开门实测（N=1）**：

| 配置 | 结果 | calls | steps | tokens | wall | errors |
| :--- | :--- | ---: | ---: | ---: | ---: | ---: |
| S1/S2（S5，门关） | FAIL（100 步预算） | 103 | 100 | 131,240 | 434.8s | 2 |
| S1/S2 + S3 门 | FAIL（模型自己停手） | 60 | 51 | 314,308 | 350.3s | 4 |

- 门把 calls 从 103 降到 60，但 tokens 从 131k 升到 **314k**：被赶去 `read` 全文
  （18 次）与 `grep`（16 次），上下文远大于 bash 的截断输出。模型试了一处
  `make-typeset-painter :x` 的改法，probe 仍 4 红，按 repair prompt 的「两次不中
  停手」规则还原改动、写了台账，没有修好。
- 结论：S3 的实现本身按设计工作（分类器/门都对），但**没有改善成本或结果**；默认关。
  下一步不该再加固化门，而该检查 repair prompt 的停手规则与预算：DSH 在同一 clone
  上 62 步修好，eikonal 的两次失败分别是「100 步预算用完」和「两次假设后主动停手」。

### S6 停手规则与预算（2026-12-11，同一隔离 clone，单次）

S3 的失败被归因于「两次假设后停手」：模型先把 H1（painter x）改了一次，probe 数字
不动，就按 repair prompt 停手——而正确答案 H2（`output-record-position` 取
`x + box-x`）就在下一步。S3 台账还写了「同函数平移不可能让 60 变 >150」，实际是
漏了「设置记录 position 会移动子记录」。

改法（只改 prompt 措辞，不加工具）：
- routing 的 40-call 规则从「probe 还红就停」改成「**报告不能复现**才停；probe 还
  按报告失败不算不能复现，一次失败只排除一个原因，继续测到绿色或步数上限」。
- repair evidence preamble 明说「A failed fix is not a failure to reproduce」。

同一 clone、同一 prompt 的三次结果：

| 配置 | 结果 | calls | steps | tokens | wall | errors |
| :--- | :--- | ---: | ---: | ---: | ---: | ---: |
| 旧措辞，cap 100（S5） | FAIL | 103 | 100 | 131,240 | 434.8s | 2 |
| 新措辞，cap 100 | probe 绿但预算在提交前截断 | 102 | 100 | 124,298 | 382.7s | 0 |
| 新措辞，cap 150 | **PASS + 提交** | 127 | 122 | 206,282 | 672.7s | 1 |
| DSH headless | PASS 7/0 | 77 | 62 | 106,246 | 未记 | 0 |

- 新措辞把「100 步内失败」变成「100 步内 probe 已绿」；100 的 cap 只是在提交前
  截断。放宽到 150 后同一任务 122 步完成并提交（`d03b2899` 风格：anchor-x）。
  所以 `+REPAIR-MAX-STEPS-DEFAULT+` 从 100 改为 **150**（上限，不是目标）。
- 但 eikonal 仍然 127 calls / 206k，比 DSH 77 / 106k 贵约 2×；差额主要在
  `repair-verify`/`run-test` 这套全套协议。下一刀：把 fix 后的验证从「全套测试 +
  证据 + 提交」缩成一次（或让 repair-verify 只跑相关回归），不要再加 prompt/门。

### S7 repair-verify 直接给失败测试名（2026-12-11）

S6 的 150 步运行在 probe 绿之后又多花 ~20 次调用：`repair-verify` 只回
`TESTS: FAIL image 384 tests / 1 failures`，模型不知道是哪一个，去 `run-test`、
翻 spill 日志、读 `check-api-surface.lisp`，最后发现是隔离 checkout 的既有失败。
`repair-verify` 现在在 TESTS 行带失败名（最多 6 个），reason 里也提示：

```
TESTS: FAIL image 384 tests / 1 failures (1657ms) [check-api-surface]
reason: the image regression is red (check-api-surface); if those are pre-existing
failures unrelated to this probe, rerun with skip_tests=true or a narrower
regressions list.
```

这是纯输出改动，不改变 VERIFY 的判定；`check-repair-verify` 18/0。没有为它再跑
一次整轮模型（下一轮如要验证，直接看模型是否还会翻日志）。

### S7 复测（S6 + S7，默认 150 步，2026-12-12 00:0x，单次）

同一隔离 clone、同一 prompt，修好并提交：

| 配置 | 结果 | calls | steps | tokens | wall | first green |
| :--- | :--- | ---: | ---: | ---: | ---: | ---: |
| 最终（S6 措辞 + S7 失败名 + 150） | PASS + commit | 109 | 104 | 142,618 | 450.8s | 81 |
| DSH headless | PASS 7/0 | 77 | 62 | 106,246 | 未记 | 66 |

- S7 的失败名避免了上一轮 `check-api-surface` 的翻日志/`make test` 支线：相比
  S6-only 的 127 calls / 206,282 tokens，降到 109 / 142,618，且一次提交完成。
- 仍然贵：tokens 1.34×、steps 1.68×、调用 1.42× DSH；差额从「后验验证」变小，
  主要是探索阶段（first edit 12，first green 81 vs DSH 66；eikonal 用了 55 次
  bash、28 次 read、12 次 grep）。这是 S6 之后剩余的真实差距，不是再调 prompt
  能解决的；EM3 到此收口。

### S8 源码读取窗口门 + runtime-dev 对照（2026-12-12，单次，负结果）

在读 gate 之前先定位 token 差：最终 repair 跑里 28 次 `read` 共 ~143k 字符，其中
一次 400 行（26k）、一次整文件（16k）；DSH 只有 12 次 read，多数用截断的 bash
切片。假设：限制源码整文件读能省 token。

- S8 gate（`EIKONAL_REPAIR_READ_GATE=1`，默认关）：`:repair` 下 `.lisp/.asd/.lsp`
  的 `read` 必须 `offset`+`limit` 且 `limit <= 200`，否则拒绝并提示
  `lisp-inspect source-outline`。
- 同一隔离 clone 实测：**156 calls / 147 steps / 394,060 tokens / 750.9s / 5 errors**；
  probe 最终绿了，但回合以内部错误收尾，且 read 反而涨到 48 次（被切成很多窗口）。
  门的判定/提示本身工作（`check-repair-read-gate` 11/0），但成本更差。
- 另一个对照：同一 fixture 用 `:runtime-dev`（没有 repair 停手/证据 preamble、无
  100 步预算）：**160 calls / 158 steps / 392,250 tokens**，最终修好并提交，但比
  `:repair` 的 109 / 104 / 142,618 更贵。说明 repair 的 guardrails 不是成本来源，
  去掉反而更散。
- 结论：read 窗口门默认关；当前最佳仍是 `:repair` + S6 措辞 + S7 失败名 + 150 步。
  继续压成本不应再加门/减 prompt；剩下的是「先绿后全套验证/台账/提交」这段协议本身
  （S7 已把翻日志去掉）。如果要严格比 fix-only，应另设一个「probe 绿即停」的
  fixture 对照组，而不是改产品默认。

### fix-only 对照（2026-12-12，单次）

上面的 109 / 142.6k 是 **full protocol**（probe + 回归 + 台账 + commit）。为了和
DSH 的 fix-only 对齐，又跑了一次同一隔离 clone，prompt 明确「probe 一绿就停，不写
台账/CHANGELOG、不 commit、不跑全套测试」：

| 侧 | 结果 | calls | steps | tokens | wall | errors |
| :--- | :--- | ---: | ---: | ---: | ---: | ---: |
| eikonal `:repair` fix-only（第 1 次） | PASS 7/0 | 89 | 87 | 126,444 | 359.9s | 0 |
| eikonal `:repair` fix-only（第 2 次） | PASS 7/0 | 131 | 128 | 208,936 | 631.1s | 2 |
| DSH headless（第 1 次） | PASS 7/0 | 77 | 62 | 106,246 | 未记 | 0 |

- 单次看差距缩到 **1.19× tokens / 1.40× steps**；但**第二次同配置是 131 calls /
  208,936 tokens**，方差很大。两次平均 ~167k，仍高于 DSH 的 106k。所以 1.19× 不能
  当作已达成，必须 N≥3 再判；DSH 侧也只有 1 次，同样要重复。
- 方差来源未定：第二次 11 次 edit、40 次 read、2 个 tool error；第一次 10/29/0。
  可能是模型探索路径，不是 harness 配置。
- 还差的 ~20k tokens 在探索：eikonal 29 次 read / 41 bash vs DSH 12 read / 59 bash；
  eikonal 的 read 结果更长（整文件/大窗口）。S8 试图限制它，反而把单次跑推到 394k，
  所以没有可用的门；下一步要量的是**每步的 system prompt + 工具 schema 体积**
  （eikonal 的 editor/lisp-inspect 合并工具 schema 很胖，可能是 per-step 成本）。

### per-step usage 与 low reasoning 对照（2026-12-12）

`run-turn` 现在导出 `:usage-rows` / `:usage-totals`（input/output/cache-read/cache-write
逐条 assistant message）。三个 fix-only 点：

| 运行 | calls | steps | tokens | input | output | cache-read |
| :--- | ---: | ---: | ---: | ---: | ---: | ---: |
| 默认（第 3 次） | 88 | 74 | 131,687 | 76,704 | 54,983 | 4,972,800 |
| 默认（第 1 次） | 89 | 87 | 126,444 | 未导出 | 未导出 | 未导出 |
| 默认（第 2 次） | 131 | 128 | 208,936 | 未导出 | 未导出 | 未导出 |
| `:reasoning-effort "low"` | 129 | 128 | 379,579 | 279,826 | 99,753 | 13,579,264 |

- `tokens` 只算 input+output；cache-read 是 5M～13.6M，**不计入**。每步 prompt+31 个
  工具 schema 主要走缓存，所以「裁 schema/prompt」不会直接改 `tokens` 这个口径。
- `low` 的 output 反而从 55k 升到 99.8k、input 从 77k 升到 280k，整跑 380k，是更差的
  样本（可能 low 不被 provider 支持，也可能只是第二个高方差样本）。不再用 low。
- 现在成本口径里最大的是 **input（工具结果历史）+ output（reasoning/文本）**；下一
  个可测杠杆是把 repair 的 tool-result pruner 收紧（例如 2048/1024/256），看 input
  是否下降而 probe 仍绿。

### 与 DSH 的 usage 对齐（2026-12-12）

DSH 的会话日志里有 `tokenUsage` 总量；同一次 fix-only（62 steps）是：

| 侧 | steps | uncached input | output | cache-read | counted total |
| :--- | ---: | ---: | ---: | ---: | ---: |
| eikonal 最佳默认 | 74 | 76,704 | 54,983 | 4,972,800 | 131,687 |
| DSH | 62 | 69,997 | 36,249 | 4,167,680 | 106,246 |

- 差距不是工具 schema/prompt 常量（两者 cache-read 同量级），而是 **output +18.7k**
  和 **uncached input +6.7k**；output 占差距的 ~75%。
- 后续三个试验都没有赢：
  - `:reasoning-effort "low"`：129 / 128 / 379,579（input 279,826 / output
    99,753 / cache 13.6M），更差；
  - `:reasoning-effort "medium"`：provider 直接拒绝
    `UNSUPPORTED_REASONING_EFFORT`（deepseek-flash 只支持 low/high）；
  - 收紧 tool-result pruner 到 2048/1024/256：101 calls / 93 steps / 171,123
    （input 105,650 / output 65,473 / cache 7.63M），probe 绿，但没有下降。
- 结论：不能靠 reasoning effort 或 pruner 压；下一个可测的是 **lean repair prompt**
  （去掉 evidence/self-hosting 两段，只留 identity+routing+停手规则），看 output 是否
  接近 DSH 的 36k。若仍不行，EM3 应承认「同模型同 provider 下 DSH 的 agent 循环更省」
  并停止改 eikonal。

### 每步 prompt + tool schema 预算（2026-12-12）

新测量探针 `check-prompt-budget`（无模型、无窗口）：

- `:repair` 的 system prompt **9,590 字符**；
- **31 个工具**，schema 总 **32,692 字符**；最大的 bash 3,480、lisp-inspect 2,355、
  lisp-source 2,028、repair-verify 1,537、ask_user_question 1,505、run-probe 1,504。
- 31 个工具里包含 web/goal/todo/subagent/workflow/skill 等 harness 树工具，repair 的
  平台面只有 10 个；这是现有设计（平台面收窄，树工具仍给）。
- 这些是每步常量，但 `usage-tokens` 只加 input+output，不含 cache-read；没有逐 step
  usage 就不能断定它们每次都进 token 账单。下一步要么给 run-turn 加 per-step usage
  导出，要么直接做「repair 隐藏 web/subagent/workflow/skill」的 A/B，看 calls/tokens
  是否真的动。

### 未做 / 判据（下次会话从这里开始）

- **S6 结论**：停手措辞是真实失败原因；改成「不能复现才停」后 probe 在 100 步内
  变绿，预算 100 在提交前截断（现默认 150）。下一步缩 **fix 后的全套验证**（127
  calls / 206k vs DSH 77 / 106k），不要继续加 prompt 或工具门。
- caret 那条源码级 fixture 的 DSH 对照仍未跑；但它的结论不会再改变 S5 的方向。
- DSH 对照要另起干净 workspace，并接受 96.7k/41 是 EM1 当时的数据，不是本轮复测。
- S3 live-first 门、S4 探针缓存、S5 live-state fixture 未开工；按原计划等 S1/S2
  的对照数据再决定。
- 没有自动 ledger/commit；`repair-verify` 只给 NEXT。真实模型是否会照 NEXT 做，
  要在 fixture 里看。
