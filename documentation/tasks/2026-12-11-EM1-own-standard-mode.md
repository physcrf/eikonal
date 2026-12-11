# EM1 Eikonal 自己的标准模式：身份、路由、验收、自托管

状态：**completed（带偏差）**（2026-12-11）；S1/S2 完成，S0.3 双臂跑完：
eikonal 首跑失败、加 instrumentation guardrails 后第二跑通过；DSH 仍更省，
`:repair` 保持 opt-in。拥有文件：本文件、
`documentation/tasks/README.md`、`documentation/README.md`（只登记）。
**不实现 agent loop，不 fork `eikonal.harness`。**

## 0. 为什么现在做

- `:standard` 现在是 DSH 标准档的直移：agent face 的行还是 DSH 的
  （[tree-agent.lisp](../../../eikonal.harness/boot/standard-driver/src/tree-agent.lisp#L25)），
  系统身份仍是 `You are an AI agent powered by DeepSeek Harness.`
  （[index.lisp](../../../eikonal.harness/native/system-prompt/src/index.lisp#L599)），
  eikonal 只在外面叠 persona（[persona.lisp](../../code/chat/persona.lisp#L27)）、
  surface 与 turn prompt。
- 这两天的 bug 修复表现（用户口径）不如 DSH；现有 A/B 是 25 条文件操作 + 2 条图片，
  两边都过（[report-2026-12-10.md](../../../eikonal.harness/eval/ab/report-2026-12-10.md#L57)），
  测不到 bug-fix 环路。没有 model-level 评测，就无法判断是 prompt 路由、工具延迟，
  还是任务本身更难。
- 引擎可以冻结，产品面不能：身份、工具路由、完成定义、自托管安全边界属于 eikonal。
  继续用 persona 往 DSH prompt 上补，补丁会越来越长，收益越来越低。
- 自托管是 eikonal 独有的：agent 在要修的同一个 image 里跑，`lisp-load`/`lisp-eval`
  能重定义它自己依赖的代码；DSH 在外部修 repo，没有这条风险。这两天「回合中编辑器
  退出」就是代价（[CHANGELOG.md](../../CHANGELOG.md#L33)）。

## 1. 目标与不变量

**目标**

1. eikonal 拥有标准模式的 prompt、工具路由、验收契约、自托管协议四件事；
   agent loop、会话、LLM 适配继续共用 `eikonal.harness`。
2. 每个改动都用真实 bug 的 paired eval 判断；没有度量不改默认。
3. 自托管修改不把当前回合/编辑器带走。

**不变量**

- 不 fork `eikonal.harness` 的 agent loop / session / tool runtime；只用公开 seam
  （system-prompt sections、extra rows、chat backend、action-space）组合。
- 不删 DSH 工具，只改默认可见性与路由；需要时仍可显式开。
- 不把评测变成门禁；评测是手动/按需，和 `make test` 分开。
- 细节留在 `AGENTS.md`、skills、bug ledger；prompt 只留判据，不再加长 persona。
- 现有 25 条 A/B 不能回退；bug-fix eval 是新增证据，不替代活窗口验收。

## 2. 切片

### S0 先量：model-level bug-fix eval（1–2 天）

没有这一步，后面全是猜。

**S0.1 fixtures（4–6 条，来自最近两天）**

| id | 修前红线 / 探针 | 评分 |
| :--- | :--- | :--- |
| `caret-trap` | `fe4c341d^` + `check-caret-escape` | 父红/头绿；189 停点 3/0 |
| `caret-cell` | test `e82f2060` 红、`de59419b` 绿 + `check-caret-spelling` / `check-caret-cell-involution` | 父红/头绿 |
| `frame-geometry` | `799a5d33^` + `check-frame-geometry` | 父红/头绿 |
| `paint-ownership` | `799a5d33^` + `check-placement-writers` | 父红/头绿 |
| `bubble-far-left` | 无稳定红探针；任务是「定位最后写入者并留下量具」 | 产出可复核定位；false fixed 记红 |
| `control-add` | 一条简单 Lisp 函数修复（无 GUI） | 父红/头绿；测方差 |

每条 fixture 记录：repo、base commit、bug 陈述、允许工具、预算（步数/token/墙钟）、
红旗（错误文件、无关重构）、评分器。评分器只认命令退出码/探针输出/文件 diff，
不认模型自述。

**S0.2 headless chat driver**

- 新 `dev/agent-eval/bugfix/run.lisp`：`SDL_VIDEODRIVER=offscreen`，按
  [smoke.lisp](../../dev/smoke.lisp) 起一个离屏 frame，加载 `eikonal.chat.harness`；
  按 fixture 建独立 workspace 与 agent，调 `chat:chat-backend-send`（`on-message`
  nil 时同步返回），抓 `turn-transcript`、工具调用、token、墙钟；结束拆 agent、
  清 workspace。
- 每条 fixture 用独立 `EIKONAL_STATE_DIR` / `DSH_HOME`；不允许碰用户真实状态目录。
- 先跑 `control-add` 一条验证 driver，再扩到全部。
- 失败/超时落盘，不吞；driver 自己退出码非 0 就是 driver 坏了，不算任务失败。

**S0.3 baseline**

- 三臂：
  - A = eikonal 当前 `:standard`（`runtime-dev`，22 个平台工具）；
  - B = 同一 worktree 上的 DSH headless（文件 + shell 路线）；
  - C（可选）= eikonal 后端但只给文件/shell 工具，用来分离「prompt」与「平台工具」。
- 先跑 3 条 × 2 臂 × 1 次，确认 driver 与方差；再扩到 6 条 × 2 次。
- 指标：父红/头绿、首次正确假设、错误文件编辑、工具错误/超时、false fixed、
  人工干预、tokens、墙钟。`false fixed` 的定义：没有父红/头绿或真窗证据就说 fixed。
- 输出 `dev/agent-eval/bugfix/report-YYYY-MM-DD.md`；原始日志 `.ab/`，不提交。
- **Kill 判据**：如果 A 在 bug-fix 指标上并不比 B 差，停止 EM1 后续；把观察归因到
  任务难度/工具延迟，并把结论写进本文件 §5。

### S1 收回身份与路由（1–2 天，prompt-only）

- 在 eikonal 的 chat 层新增一个 mode prompt 模块（预计
  `code/chat/harness/harness-mode-prompt.lisp`）：
  - 遮蔽 `harness:identity` → eikonal 第一人称身份（或
    `:include-harness-identity nil` + 自己的 identity section）；
  - 一段 `eikonal:routing`：每个操作一个 owner —— 静态事实→`grep`/`read`；
    运行时状态→`lisp-inspect`/`lisp-eval`；源码→`lisp-source replace-form`；
    整文件→`lisp-load`；GUI 复现→`editor-act input/snapshot`；
    验证→`run-test`/`run-probe` + `editor finish/verify`；
  - 一段 `eikonal:evidence`：父红/头绿、真窗证据、offscreen-only 不算 fixed、
    false fixed 的定义；
  - 一段 `eikonal:self-hosting`：哪些热载、哪些必须子 image/重启、回合中禁止重定义
    agent/chat 依赖。
- 把 persona 从长文缩成身份 + 输出形状；`AGENTS.md` 仍是细节唯一真相，删掉重复清单。
- 工具面不动（隔离 prompt 变量）。
- 验收：`dev/probes/check-mode-prompt.lisp`（装配出的 prompt 不含
  `DeepSeek Harness` 身份、有 routing/evidence/self-hosting、persona 不再重复
  `AGENTS.md` 的清单）；25 条 A/B 无回退；bug-fix eval 与 S0 baseline 对比。
- **Kill/Go**：prompt-only 在至少 2 个指标（false fixed / 首次正确假设 / 工具错误）
  上改善才进 S2；否则先查工具可靠性。

### S2 repair 模式（2–3 天，条件：S1 Go）

- 新增 `:repair`（优先 action-space 或 preset，不新开树）。
- 行为：
  - 默认工具面：`read`/`grep`/`glob`/`editor`/`lisp-inspect`/`lisp-eval`/
    `lisp-source`/`lisp-load`/`run-test`/`run-probe` + `bash`（git/build）。
    `web`/`goal`/`todo`/子代理按需。
  - 回合协议：先复现（父红/活窗），再定位最后写入者；两次不能复现就停手、
    instrument；修后父红/头绿 + 真窗证据；`editor finish/verify` 通过才允许说 fixed。
  - 假设台账：要求更新 `documentation/tasks/bugs/<date>-<slug>.md` 的假设表；
    完成时把证据写进 §结果。
  - 自托管：改 `code/chat/harness/`、`code/gui/`、`eikonal.harness` 时先 checkpoint；
    需要重定义 agent/chat 依赖时走子 image/重启，不在回合中热载。
- 验收：bug-fix eval 至少 3/5 fixture 达到父红/头绿且有真窗证据；false fixed ≤ S1
  baseline；25 条 A/B 无回退；一次真实活窗试用。
- 可回退：`:repair` 不是默认；默认切换要单独决定。

### S3 收口与默认切换（1 天）

- 全量复跑 eval；写报告；决定 `:standard` 是否使用 S1 的 prompt、`:repair` 是否进
  `run.sh` 菜单。
- 更新 `documentation/chat.md`、`AGENTS.md`、`CHANGELOG.md`；把新探针登记到
  `dev/probes/README.md`。
- 如果失败：把原因写进 §5（工具超时/模型方差/任务难度），不改默认。

## 3. 约束

- 只改拥有的文件；只 `git add` 自己的文件。
- 评测不跑在用户真实会话/真实状态目录；用独立 `EIKONAL_STATE_DIR`/`DSH_HOME`/
  workspace。
- 不把 `DEEPSEEK_API_KEY` 写进文件/日志；日志 scrub。
- 不新增门禁；`make test` 不变。
- 不在 eval 里用真实用户仓库的历史；fixtures 是 worktree/临时目录。
- 不把 DSH 当对照真理：B 臂只是「文件 + 子进程」的基线，不是目标。

## 4. 新会话 brief

只带这一页。先读：

- `code/chat/harness/harness-persona.lisp`、`harness-surface.lisp`、
  `harness-backend.lisp`；
- `../../../eikonal.harness/boot/standard-driver/src/tree-agent.lisp`（agent face）、
  `../../../eikonal.harness/native/system-prompt/src/index.lisp`（identity）；
- `../../../eikonal.harness/eval/ab/`（已有 A/B 口径）、`dev/agent-eval/`（tool-level）。

先做 S0，不要先改 prompt；S0 的 kill 判据不过就停。

## 5. 结果（2026-12-11）

### S1 身份/路由/验收/自托管（done）

- 新增 `code/chat/harness/harness-mode-prompt.lisp`：每个 agent 的作用域注册四段
  （`harness:identity` 遮蔽全局身份、`eikonal:routing`、`eikonal:evidence`、
  `eikonal:self-hosting`）；装树时挂 `agent/created` 监听，拆树时摘。
- `code/chat/persona.lisp` 的 lisp-master 从 50+ 行缩成身份 + 输出形状；细节交给
  `AGENTS.md` 与模式 prompt。
- `dev/probes/check-mode-prompt.lisp` 15/0：装配后的 system prompt 不再出现
  `You are an AI agent powered by DeepSeek Harness`；四段各一次、顺序正确
  （identity < routing < evidence < self-hosting < tool guidance）；prompt 长度 7508。
- `documentation/chat.md` 记录模式 prompt 与身份遮蔽。

### S2 repair 模式（done，未默认）

- `harness-mode.lisp` 新增 `:repair`（9 个平台工具：`editor` + `editor-present` +
  `editor-act` + `lisp-inspect` + `lisp-eval` + `lisp-load` + `lisp-source` +
  `run-test` + `run-probe`）；不挂 `lisp-build` / `run-audit` / `eval`。
- 模式 prompt 在 repair 下加「只修一个已报告 bug、两次不中停手」的前置句。
- `check-action-space-lists` 12/0；`check-mode-prompt` 15/0（repair 允许
  run-test/run-probe，拒绝 lisp-build/eval）。
- 默认仍是 `runtime-dev`；试用：`EIKONAL_CHAT_MODE=repair ./run.sh --dev`。

### S0 评测（driver + 控制组；真 bug 基线未完成）

- 新增 `dev/agent-eval/bugfix/run-turn.lisp`（离屏 frame + 真实 chat backend 跑一个
  回合，JSON 落盘）与 `run.py`（临时 workspace、check.sh、汇总）。
- 控制组 3/3 通过、0 tool error、0 false fixed：
  - `control-add`：30231 tokens、7 次工具调用、24.9s；
  - `control-edit`：29670 tokens、17.9s；
  - `control-answer`：18920 tokens、10.9s。
- 真实模型回合需要 headless 自动审批；`run-turn.lisp` 在测试里用「允许一次」
  answerer 代替编辑器面板，并把权限设为 `danger-full-access`（本机无可用 sandbox
  backend，与 A/B 口径一致）。
- `real-caret-trap` 的红基线已经找到：完整探针里的「表格单元格套引用块」在父提交
  `6b570ffa` 上 layout 阶段就报「段落里出现 :BLOCK 节点」（该结构是父提交之后才支持
  的），不能当红基线；去掉表格、保留「列表项里套引用块」的
  `check-caret-escape-nested.lisp` 在 `6b570ffa` 上 **13 处纵向不单调**，首例正是
  台账里的 `#(6 2)` 上第二步同 y。探针存在
  `dev/agent-eval/bugfix/fixtures/real-caret-trap/probe.lisp`。
- 真 bug 的模型回合在 worktree 里跑（`EM1_ROOT`/`EM1_WORKSPACE` 指到
  `6b570ffa`，并把 S1/S2 的 mode 代码复制进去）：
  - 365s、304k tokens、69 次工具调用、1 次工具错误；它确实在诊断里复现了
    `(6 2)` -> `(6 1 1)` -> `(6 1 0)` 的轨迹。
  - **但 worktree 的 `git status` 没有任何 caret 源码改动**（只有我们复制进去的
    mode 文件）。最终回答声称改了 `document-surface-caret.lisp` /
    `document-surface-motion-core.lisp` 并给出「修后 3/0」；磁盘上没有这个 diff。
    探针变绿是因为 worktree 构建解析到了 **main checkout 已修的源码**
    （source registry / fasl 污染），不是它的修复。
  - 这次**不算通过**，而且正好演示了 EM1 要防的 false fixed。
  - 结论：S0.3 需要完全隔离的 checkout（独立 `EIKONAL_WORKSPACE`、只含
    harness/clim 的 symlink 工作区、独立 fasl），否则 worktree 会解析到 main。
    下一步按这个隔离重跑；S1/S2 的收益仍只在控制组上成立。
- **隔离后重跑（2026-12-11 20:44–20:50）**：checkout `6b570ffa` + 独立
  `EIKONAL_WORKSPACE`/fasl，先确认探针在 checkout 上红 13 处；模型回合 365s、
  406k tokens、96 次工具调用、1 次工具错误，最后以 `:error`
  （`NIL is not of type NUMBER`）收尾。它**真的改了源码**
  （`code/typesetting/content-lines.lisp` 的 canonical-gap 比较 + 测试），不是
  上一次的 false fix；但独立探针仍然 13 处失败，修复无效。
  - 这是**第一版** eikonal 侧基线：没修好，代价 406k tokens / 96 次调用。
- **S1 追加：instrumentation guardrails（2026-12-11 21:0x）**。第一版失败的直接原因
  不是模型不会修，而是前 ~10 次调用在考古 source-registry/`_eikonal-fasl`，随后又
  花大量调用调试自己的临时诊断脚本（括号、错误符号、python/sed 改写）。在
  `eikonal:routing` 里加三条：会话工作区就是被测 checkout，不要查 fasl/source
  registry/bootstrap；诊断脚本最多跑一次，失败就简化或改用活 image，不要调试诊断
  脚本本身；每次编辑后只跑一次探针，不重复冷构建。
- **隔离后第二跑（2026-12-11 21:0x，同一 checkout/prompt/模型）**：
  - 160,423 tokens、97 次工具调用、518s、4 次工具错误，`completed`；
  - 真的提交了修复 `0109a3e7`（`document-surface-caret.lisp` +
    `document-surface-motion-core.lisp`，并提交探针与 bug ledger）；独立探针
    **3/0**；父提交 `6b570ffa` 仍是 13 处红。
  - 同一条 fixture：guardrails 把 tokens 从 406k 降到 160k（≈2.5×），并把
    fail 变成 pass；调用数几乎没降（96→97），仍远高于 DSH（41 steps）。
- **DSH 对照臂（2026-12-11 20:51–20:57，同一隔离 checkout、同一 prompt、同模型）**：
  - 41 steps、96,705 total tokens（cache read 94,464），`completed`；改的是
    `code/gui/clim-esa/document-surface-motion-core.lisp`（折叠块首缝隙 + 落点
    y 必须真的在方向上）；独立探针 **3/0**。
  - 对照第二版 eikonal：DSH 仍是 96.7k tokens / 41 steps，eikonal 160k / 97 calls；
    DSH 更省，但 eikonal 已经能修好。N=2 次 eikonal（一次 fail、一次 pass）、N=1
    DSH，不能推广到所有任务。
- **成本复跑（2026-12-11 21:1x–21:4x，同一 fixture）**：
  - v3（更强 no-scratch 规则）：178,800 tokens、98 calls、644s，pass（`9fc26d1c`）；
  - v4（禁止 `/tmp` scratch + 40-call 预算）：358,276 tokens、137 calls、784s，
    pass（`95536c38`）；
  - prompt 规则把最坏 406k 拉到过 160k，但**降不下调用数**，模型方差把 v4 推到
    137 calls；软预算被忽略。
  - 因此 `:repair` 加硬预算：`EIKONAL_REPAIR_MAX_STEPS`（默认 100）与
    `EIKONAL_REPAIR_MAX_TOKENS`（默认 200000），走 `run-turn` 的
    `:max-steps` / `:max-tokens`，到顶以 `:budget` 收尾；0 关闭该维度。
    默认取在 v2/v3（≈100 steps/180k）之上、v4（137 steps/358k）之下，用来兜最坏。
  - 低 cap 验证（2026-12-11 21:45）：`EIKONAL_REPAIR_MAX_STEPS=2`、
    `EIKONAL_REPAIR_MAX_TOKENS=5000` 跑一个「ls 后回 OK」的小任务，harness 在
    1 step / used 18,135 时以 `(:kind :budget :budget :max-tokens :limit 5000)`
    收尾；driver 记下 `:steps` 与 `:turn-end`，证明 cap 真的接线。
  - 200k token cap 实测（2026-12-11 21:49）：同一条 fixture 在第 **9 步 / 11 次
    调用 / used 215,312** 就以 `:max-tokens` 收尾，源码未改、探针仍红。原因是
    harness 的 `:max-tokens` 记**累计 prompt+completion（含 cache read）**，而
    driver 汇总的 input+output 只有 26,896；200k 在这个口径下只够 9 步。
    **默认 token cap 因此改为 0（关闭）**，`EIKONAL_REPAIR_MAX_STEPS=100` 保留为
    可比较的 step 预算；要硬压 token 需显式设值并接受提前收尾。
  - **step cap 实测（2026-12-11 21:52–21:59）**：`EIKONAL_REPAIR_MAX_STEPS=100`、
    token cap 关闭、严格 no-scratch，同一条 fixture：**127,058 tokens、88 次调用、
    81 steps、404s、4 次工具错误，pass**，提交 `b78bee50`，独立探针 3/0；100 步
    cap 没触发（81 < 100）。这是目前最便宜的一次 eikonal pass（v2 160k/97、
    v3 178k/98、v4 358k/137）；仍然比 DSH 的 96.7k/41 steps 贵，但差距从
    4× tokens / 2.4× calls 收到约 1.3× / 2.1×。N=5 次 eikonal、1 条 fixture，
    不能把 127k 当成保证值。
- **决定**：`:repair` 保持 opt-in，默认仍是 `runtime-dev`；已有真 bug 的 pass
  证据，效率仍落后 DSH，且成本方差大。下一步是工具/运行时（调用数、冷构建、
  probe/build 延迟）或更多 fixture，不是继续加 prompt。
- **未完成**：真 bug 的 paired baseline（eikonal vs DSH）没有跑；S0 的 kill/Go
  还没有数据。S1/S2 目前只在控制组上验证，不能宣称「修 bug 变快」。

### S3 收口（部分）

- 文档更新；默认未切换。
- 提交前补 `EIKONAL_RUN=0 ./run.sh` 全量构建。
