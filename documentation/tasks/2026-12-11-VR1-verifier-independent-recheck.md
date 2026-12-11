# VR1 verifier 能独立造「父提交红」

状态：**design**（2026-12-11，未开工）；拥有文件：`code/chat/harness/harness-tool-registration-platform.lisp`
（verifier allow list / run-probe 定义）、`code/gui/clim-esa/platform-ui.lisp`（只读查询面，如需）、
`dev/probes/check-verifier-run.lisp`（新建）、`documentation/debugging.md` §4.2（新增一节）。
**只加只读能力；不把 verifier 变成执行者。**

## 0. 为什么现在做

- verifier 子代理的 tool-filter 是严格只读：`read/grep/glob/read_image/editor/run-probe/
  lisp-inspect`，**没有 git、没有 editor-act**（`9bc73ed2`）。
- `run-probe` 用编辑进程的 `uiop:getcwd`，没有 `:rev`/`:cwd` 参数。
- 因此 verifier 无法在父提交上跑探针，也无法看 `git diff`；它只能把「父提交红」写成
  `CANNOT_CHECK`——而这一项正是整套证据门里最吃重的。
- `verify-run` 的真实 spawn 路径到 2026-12-11 窗口结束都没有端到端跑过（提交自述）。

## 1. 目标

1. verifier 能读 git 历史与 diff（只读白名单），不依赖父代理转述。
2. verifier 能在**父提交的代码**上跑同一份探针，自己拿到红。
3. 一次真实 `verify-run` 端到端记录：父提交红 + HEAD 绿 + `VERDICT: PASS`。

## 2. 切片

### S1 只读 git 命令面

- 新工具或 `lisp-inspect` 的 op：`git {op:"show"|"log"|"diff"|"rev-parse"|"status"|
  "ls-tree", ...}`，白名单命令、参数不接受任意 shell；输出有界（行数/字节上限）。
- 禁止：`checkout`、`commit`、`reset`、`clean`、`stash`、`worktree`、`config`、`push`。
- 只对 verifier 子代理开放（在 tool-filter 里加），父代理不需要。

**验收**：verifier 能回答「父提交 `c7f33df1^` 的 `document-surface-paint.lisp` 与 HEAD
差在哪」，且尝试 `git checkout` 被拒。

### S2 run-probe 的 `:rev`

- `run-probe` 加 `:rev`（默认 HEAD）与 `:cwd`（限制在会话工作区/仓库内）。
- `:rev` 实现：`git worktree add --detach <state-dir>/verify-<sha> <rev>`，
  在临时树里跑探针；探针需要构建时用 `EIKONAL_RUN=0` 的离屏路径，**超时 10 分钟**，
  结束/失败/超时都要 `git worktree remove --force` 清理。
- 探针必须是离屏（GUI 探针在父提交上开窗没有意义，也不该由 verifier 做）。
- 构建成本写进工具描述与结果（`elapsed-ms`、`built-p`），别让「等 8 分钟」变成默认。

**验收**：对 RK1 的修复，verifier 用 `run-probe {name:"check-record-reuse-equivalence.lisp",
rev:"<parent>"}` 得到 exit 1，对 HEAD 得到 exit 0；结果里有两个 exit。

### S3 端到端 verify-run

- 在真实会话里跑一次 `editor-act {op:"verify-run"}`（真实模型），把 verifier 的完整输出
  落盘（`dev/probes/` 或状态目录），贴 `VERDICT` 行。
- 若 verifier 仍写 `CANNOT_CHECK`，要说明是「能力不够」还是「它没做」；本条的判据是
  至少一项原先 `CANNOT_CHECK` 的证据变成可复核。

**验收**：记录一次真实 spawn：prompt 摘要、工具调用序列、parent-red、HEAD-green、
`VERDICT: PASS`；失败也照实写。

## 3. 约束

- 只读是硬边界：git 白名单 + worktree 临时目录，不写主树、不改 pin、不提交。
- worktree 放在状态目录，不放在仓库里；失败清理要有测试（故意中断一次）。
- verifier 仍是「同一模型的 fresh context」，不是对抗性证明；文档里不要写成「独立第三方」。
- 不要把 `editor-act` 放回 verifier；live 按键只能由父代理提供。

## 4. 新会话 brief

先读 `+verifier-persona+`、`editor-verify-run` 的 tool-filter、`run-probe` 的现有实现
（`harness-tool-registration-platform.lisp`），确认 spawn provider 的真实入口。
先做 S1（低成本、立刻能验 diff），S2 用一条**纯数据探针**（不需要开窗）跑通 worktree，
最后才做 S3 的真实模型回合。开工前 acquire 锁。

## 5. 结果（未开工）

（完成后写：git 白名单、worktree 探针的耗时、一次真实 verify-run 的 VERDICT、
哪些项仍是 CANNOT_CHECK 以及原因。）
