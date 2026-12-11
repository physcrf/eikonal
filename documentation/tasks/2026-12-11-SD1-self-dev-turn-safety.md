# SD1 自开发回合安全：turn prompt 不再执行工作树脚本，pin 可见

状态：**完成**（2026-12-11）；拥有文件：`code/chat/harness/harness-surface.lisp`、
`dev/deps.sexp`、`Makefile`、`dev/README.md`、`AGENTS.md`（只加收口清单一行）、
`dev/tools/write-pins.py`、`dev/probes/check-turn-prompt-safety.lisp`。
**只动 turn prompt 与 pin；不碰审批面，不新增门禁。**

## 0. 为什么现在做

- `%eikonal-worktree-status-text` 每回合用 `bash dev/agent-lock.sh status`
  （[harness-surface.lisp:59](../../code/chat/harness/harness-surface.lisp#L59)）取锁状态。
  该脚本在 agent 可写的工作树里，而 agent 有 `lisp-eval`，可以 `sb-posix:chdir` 把进程 cwd
  换到别的仓：改一次脚本，编辑器会在**下一次回合开始、审批之前**执行任意代码，模型看不到
  这段输出。这是自开发回路里少有的「写 → 下一回合自动执行」的路径。
- [deps.sexp](../../dev/deps.sexp) pin `cbcd06cb / f6a578d / 52a0fcc`；2026-12-11 14:30 时
  HEAD 是 `9bc73ed2 / 23ad686 / ca3d10c`，落后 **+55 / +3 / +4**。harness 的三笔图像修复
  （`68e146c`、`03b785f`、`ca3d10c`）都在 pin 之后；按 pin 做 fresh checkout，agent
  又看不见自己的截图。**证据链的第一环是「运行组合可复现」，这一环现在是断的。**

## 1. 目标与不变量

1. turn prompt 的工作树/锁状态只读文件，不执行工作树里的任何脚本。
2. 「pin 落后」「本回合内 HEAD 被移动」在 turn prompt 里是一行事实，不是散文。
3. `make pin` 从三个仓的 HEAD 生成 `deps.sexp`，人工可 review。
4. 不改变现有审批语义；不新增阻断提交的门禁。

## 2. 切片

### S1 锁状态走 Lisp（无脚本执行）

- 新增 `%agent-lock-status`：直接读 `.git/agent-worktree.lock`（租约格式很简单），
  返回 `holder / acquired-at / expires-at / stale-p`；读不到就是 `free`。
- 删掉 `harness-surface.lisp:59` 的 `bash` 调用。若短期还要保留 `agent-lock.sh`，
  在 defconst 里钉它的 sha256；变了只显示 `lock: script changed (not run)`。
- `git status` 用 `--porcelain -uno`，按回合缓存一次（当前每回合一次全量 status，
  工作区大时是纯延迟）。

**验收**：手改 `dev/agent-lock.sh`（加一行 `echo HACKED`）后发起对话，turn prompt 里
不再出现 `HACKED`，而是 `lock: script changed (not run)`；`dev/agent-lock.sh acquire`
拿锁后，prompt 显示持有者与剩余分钟。

### S2 工作树/HEAD 的状态身份

- 记录回合开始时的 `HEAD`；回合中 `HEAD` 变了（另一个会话提交/回滚），在
  `Worktree:` 行后加 `HEAD moved: <old> -> <new> (another session?)`。
- 工作树脏且锁为 `free` 时，行尾给 `dirty + lock free`——这是 2026-12-11 双光标/
  气泡修法被并发丢弃的那个现场。

**验收**：两个会话分别改同一个仓，第二个会话的 turn prompt 出现 `HEAD moved` 或
`dirty + lock free`，不再是干净的三行。

### S3 pin 机制

- `make pin`：读 `git -C <repo> rev-parse --short HEAD`，按现有格式重写 `deps.sexp`
  （eikonal / eikonal.clim / eikonal.harness 三个 checkout），`created` 改成当天。
- turn prompt 加一行 `Pins: eikonal +<n>, clim +<n>, harness +<n>`
  （`git rev-list --count <pin>..HEAD`；不在仓库/不可解析就 `unknown`）。
- `AGENTS.md` 收口清单加一行：**改了 `../eikonal.harness` 就同步 `deps.sexp` 并重启**。
- `dev/README.md` 记一句：pin 是运行组合的唯一记录，不是装饰。

**验收**：`make pin` 后 `check-compatibility` 无 PIN-AHEAD；`fresh-checkout.sh` 出来的树里
`read_image` 能读一张真 PNG（这是本条的最终判据：眼睛要跟着 pin 走）。

## 3. 约束

- 只改 turn prompt / pin / 构建目标；不要顺手改审批（`%EDITOR-COMMAND-GATE` 在另一条线）。
- 不要为了「显示 pin」再起子进程跑脚本；全部在 Lisp 里读文件或 `git` 单命令。
- 不把 pin 落后做成阻断；它只出现在轮首，由模型自己决定先不同步。

## 4. 新会话 brief

只带这一页。先读 `harness-surface.lisp` 的 `%eikonal-worktree-status-text` 与
[dev/deps.sexp](../../dev/deps.sexp)，跑一次对话看当前三行输出；然后按 S1→S2→S3 做，
每片一个 commit。S1 的验收必须在**改过脚本的树上**做一次，证明它不被执行。

## 5. 结果（2026-12-11，完成）

改了：

- `code/chat/harness/harness-surface.lisp`：`%eikonal-worktree-status-text` 不再调用
  `bash dev/agent-lock.sh`；新增 `%agent-lock-status`（直接读
  `.git/agent-worktree.lock/owner` 的四行租约）、`%agent-lock-script-status`
  （`git hash-object` 比 `ac1f431f`，只报 `script changed (not run)`）、
  `%pins-status`（用 Lisp reader 读 `dev/deps.sexp`，每个 checkout 一次
  `git rev-list --count`）、`%worktree-root`（cwd 是工作区根时回退到 `eikonal/`）。
  `git status` 改成 `--porcelain -uno`；`*last-turn-head*` 让下一回合显示
  `HEAD moved: <old> -> <new> (another session?)`；脏 + 无锁显示
  `[dirty + lock free]`。修了租约 epoch 的换算（Unix 秒 → universal time，
  否则老把锁报成 22 亿秒）。
- `dev/probes/check-turn-prompt-safety.lisp`（新建，手动探针）：锁的四态
  free/held/stale/unreadable、脚本改了不执行、HEAD moved、dirty+free、pins 行。
- `dev/tools/write-pins.py`（新建）+ `Makefile` 的 `make pin`。
- `dev/README.md` §7.3、`AGENTS.md` 其余边界各一行：pin 是运行组合的唯一记录。
- `dev/deps.sexp`：由 `make pin` 写成 eikonal `36b3a56d`、clim `23ad686`、
  harness `ca3d10c`（2026-12-11）。

红前绿后：

- 旧实现（`git show HEAD:...harness-surface.lisp` 载入同一 image）在脚本首行加
  `echo HACKED` 后输出 `Agent lock: HACKED`——证明脚本在回合开始时被执行。
- 新实现同一棵树输出 `Agent lock: script changed (not run)`，`HACKED` 出现 0 次；
  `dev/probes/check-turn-prompt-safety.lisp` 10 项 0 失败（`@@@ TURN-PROMPT-SAFETY OK`）。
- 锁被 `acquire` 后提示行：`Agent lock: held by session-... (pid 3, 124s old, 28 min left) note: SD1 self-dev turn safety`。
- `Pins: eikonal +56, clim +3, harness +4`（改 pin 前）。

未做/已知：

- eikonal 自己的 pin 不能指向「包含这次 pin 更新的提交」（自指），所以提交后
  `check-compatibility.py` 对它通常显示 `PIN-AHEAD +1`；clim/harness 是 `PIN-OK`。
- `fresh-checkout.sh` 的 `read_image` 真 PNG 判据要等 pin 提交后在干净 clone 里跑；
  本轮先把 pin 写对，干净树验证见后续记录。
