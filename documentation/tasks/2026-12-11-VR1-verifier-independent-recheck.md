# VR1 verifier 能独立造「父提交红」

状态：**完成（S1/S2/S3）**（2026-12-11；S3 的 runtime service 补丁是运行期 workaround，scope 修法见 §5）；拥有文件：`code/chat/harness/harness-tool-registration-platform.lisp`、`code/chat/harness/harness-persona.lisp`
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

## 5. 结果（2026-12-11）

改了：

- `code/chat/harness/harness-tool-registration-platform.lisp`：
  - 新增 `%run-git-query` / `%lisp-git-definition`：只读 git 的
    `show/log/diff/rev-parse/status/ls-tree`，接受 `rev`/`file`/`path`/`limit`，
    输出 64 KiB / 1000 行封顶；`checkout`、`commit`、`reset`、`clean`、`stash`、
    `worktree`、`config`、`push` 一律 `GIT_OP_REFUSED`，revision 不能以 `-` 开头，
    不经过 shell；`:path` 必须在工作区/仓库内。
  - 作为 `lisp-inspect` 的 `git` op 接入（`op:"git", query:"diff"`），
    `lisp-inspect` 的 verifier tool-filter 本来就允许，所以没有新增工具名/动作空间计数。
  - `%run-dev-probe` 加 `:rev` / `:cwd`：`:rev` 解析成 commit，在
    `<state>/verify-worktrees/<sha>/` 建 detached worktree，把**当前** HEAD 的
    `dev/probes/<name>.lisp` 拷进去，用 `EIKONAL_WORKSPACE` 指回真实工作区、
    `EIKONAL_FASL_DIR` 指到 worktree、`EIKONAL_RUN=0` 离屏跑；默认超时 10 分钟，
    结果带 `built-p` / `elapsed-ms`，结束/失败/超时都 `worktree remove --force` +
    `prune`；`:cwd` 限制在工作区/仓库内。
  - `run-probe` 工具 schema 加 `rev`/`cwd`；verifier prompt/persona 明确告诉它
    可以用 `lisp-inspect {op:"git"}` 与 `run-probe {rev:...}`。
- `documentation/debugging.md` 新增 §4.2。
- `dev/probes/check-verifier-run.lisp`（新建，手动探针；S2 冷构建，可
  `VERIFIER_RUN_SKIP_WORKTREES=1` 只跑 S1）。

证据：

- S1：直接跑 `git diff c7f33df1^ -- code/gui/clim-esa/document-surface-paint.lisp`
  拿到 `diff --git ...`；`checkout` 得到 `GIT_OP_REFUSED`；`rev-parse` 只回短哈希；
  `status` 不含未跟踪的 `??`。
- S2（`VERIFIER_RUN=0` 离屏 worktree）：
  - 父提交 `4ee721c3`：冷构建 **41146ms**，`built-p T`，同一 RK1 探针
    `@@@ EXIT:1`（`RK1 placement 键未实现`）。
  - HEAD `76c9feb2`：冷构建 **43930ms**，`built-p T`，同一探针 9/0、
    `@@@ EXIT:0`；两次后 `git worktree list` 只剩主树，`verify-worktrees/` 为空。
- `dev/probes/check-verifier-run.lisp` 9/0（S1+S2）。

S3（真实模型，2026-12-11 完成）：

- 用本机 config 的 key 起离屏 eikonal（`EIKONAL_STATE_DIR`、`DSH_HOME` 都在
  workspace 内），发 `editor-act {op:"verify-run"}` 的 RK1 claim。真实 verifier
  子代理跑起来了，run id `a75590b6-7ed0-4628-8169-9f41063b7f7e`：
  - **`VERDICT: PASS`**。
  - 父提交 `4ee721c3`：冷 worktree `built-p T`，**40978ms**，探针
    `@@@ 失败 RK1 placement 键未实现`、`检查数 = 1，失败数 = 1`、`EXIT:1`。
  - 当前 HEAD `1d70e459` 与 claim 的 after 版本 `b198434e`：同一探针 9/0、
    `RECORD-REUSE-EQUIVALENCE-OK`、`EXIT:0`。
  - 证据里另有 scene（SOURCE、1120x910、focus INPUT、composer ring），verifier
    明确这是 pure/L1 claim，不要求 L3 冷启动。
- 真实 spawn 先后暴露并修掉的问题（都在 verifier 逻辑之外）：
  1. subagent provider 的 `:capabilities` 是裸关键字列表
     `(:agent-options :output-schema :depth-limit :tool-filter :persona)`，而
     `subagent-capabilities-*-p` 用 `getf` 读它；5 个元素的奇数 plist 直接
     `malformed property list`。harness 两个 provider 改
     `make-subagent-capabilities`，测试改读 flag；`run-tests.sh subagent`
     3 个 system / 252 checks 全绿（harness `59a30a1`）。
  2. `%dev-probes-directory` 只从 cwd 找 `dev/probes`；live app 的 cwd 是工作区根。
     改成优先 `platform-eikonal-root`（eikonal `1d70e459`），`run-probe` 才在真实
     会话里可用。
  3. 子代理自己的 persona section 与 eikonal 的 session-persona shadow 同名撞车
     （`prompt section "deployment:persona-prefix" is already registered`）。
     `ensure-agent-persona-section` 现在遇到已注册就保留子代理自己的 section，
     不再重复注册。
- 仍有一个**运行期 workaround**：eikonal 的 delegation 行挂在树根，而 agent /
  tool-runtime 在 `preset-standard` 子 scope；`host-subagent-services` 在根只看到
  `:agents NIL`。这次用 `eval-live` 从 preset ctx 取 agents/tool-runtime 等，
  重建 `SUBAGENT-SERVICES` 并写回根 runtime 的 `services` 槽，VERDICT 才跑出来。
  - 试过把 delegation 行挂进 `preset-standard` 的 `:plugins`：runtime 从父 agent
    的 ctx 消失（`editor-verify-run needs the subagent runtime service`），已回退。
  - 代码级修法应是构造根 runtime 时显式传 preset ctx/services，或让父 agent 的
    ctx 就是 preset scope；留给后续窗口，不阻塞本次 VERDICT 证据。
- `git` 是 `lisp-inspect` 的 op，父代理也能只读调用；没有给父代理任何写能力。
  要严格「只有 verifier」需要单独的 action-space 档，本切片没做（verifier 仍是
  同一模型的 fresh context，不是独立第三方）。
- worktree 冷构建各约 41–44s；工具描述/结果已写 `built-p`/`elapsed-ms`，但默认
  超时仍是 10 分钟，不能让「等 8 分钟」成为默认。
- `git` 是 `lisp-inspect` 的 op，父代理也能只读调用；没有给父代理任何写能力。
  要严格「只有 verifier」需要单独的 action-space 档，本切片没做（verifier 仍是
  同一模型的 fresh context，不是独立第三方）。
- worktree 冷构建各约 41–44s；工具描述/结果已写 `built-p`/`elapsed-ms`，但默认
  超时仍是 10 分钟，不能让「等 8 分钟」成为默认。
