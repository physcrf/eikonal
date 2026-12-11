# DR1 文档与跨仓对账：把漂移的数字收回到一处

状态：**完成**（2026-12-11）；拥有文件：`documentation/status.md`、
`documentation/tasks/README.md`、`documentation/package-index.md`、`documentation/clim-fork.md`、
`documentation/chat.md`、`dev/checks/check-action-space-lists.lisp`、`dev/README.md`、
`dev/move-system.sh`（新建）。**只对账，不改行为；16-bit 的描述归 MM1。**

## 0. 为什么现在做

2026-12-11 窗口里出现的漂移（每条都能指到文件/行）：

- `runtime-dev` 实际 **22** 个工具，`harness-mode.lisp` 顶部注释、`check-action-space-lists`
  与 status/AGENTS 仍写 **21**；postmortem 0001 把这笔记成 `a284ffb4` 加了 `eval`
  （实际加的是 `run-probe`），且 `check-action-space-lists` 仍是红的。
- UP1 曾出现队列写 design、任务文件写 completed、表格里没有 UP1 行；本轮登记时
  已补齐（段落 + 表格行），以后完成任务要两处同时改。
- CG5 文件 §2 说 wrapper/跨页缓存「完成」，§3 又写「尝试过但回退/仍未采用」，
  且 7/0 与 8/0 并存。
- `status.md` 头「最后核对 2026-12-10」，正文已有 12-11 的 CG5；`clim-fork.md` 仍写
  「当前 HEAD `f6a578d`」与「fork 以来 59 个提交」（实际 121）。
- `package-index.md` 写 ebib `1.0.0 / API 13`；`manifest.sexp` 与实际是 `2.0.0 / API 14`。
- `eval/README.md` 头部状态写 **2026-12-12**（未来日期）。
- `status.md:212` 仍写 `dev/probes/check-cursor-motion.lisp` 23 项；该探针在 HEAD 上
  `read` 就失败（`eikonal.typesetting:layout-path-caret` 已随 CM3 删除），见 UP1 文件 §6 遗留。
- 跨仓搬文件：`80093352`（标题是 chat rack）删了 13 个 `code/sketch/` 文件，
  59 秒后 `827b425` 才在 eikonal.eikon 补上，中间依赖是断的。

## 1. 目标

1. 同一条事实只在一个地方维护；其余引用生成它或注明来源。
2. 工具数、版本、HEAD 这类可生成的数字，不再手写。
3. 跨仓搬文件有固定顺序，提交信息能看懂。

## 2. 切片

### S1 数字与状态对账

- 工具数：让 `dev/checks/check-action-space-lists.lisp` 从实际模式表（`harness-mode.lisp`
  或注册表）读期望值，删掉手写 21/22；运行并让它绿。status/AGENTS/chat.md 的 21 改成
  「以 `lisp-inspect {op:"tool-surface"}` 为准」或直接写 22。
- UP1：队列标 completed，表格补行，链接到文件 §6。
- CG5：§3 只留最终采用的结果；回退的尝试移到 §2 的「尝试过但回退」，删掉重复的 7/0。
- `status.md` 头更新到 2026-12-11，或改成「最后核对见 §1 最新条目」。
- `package-index.md` 的 ebib 版本与 `manifest.sexp` 对齐；`clim-fork.md` 的 HEAD/提交数
  改成「以 `git -C ../eikonal.clim rev-parse --short HEAD` 为准」。
- `eval/README.md` 的 2026-12-12 改成实际日期。

**验收**：`grep -rn "21 个" documentation AGENTS.md` 只剩「以工具面为准」；UP1/CG5
两处状态一致；`check-action-space-lists` 绿。

### S2 chat.md 的公式消费方

- CM3 T5 后公式的 `plain` 是空、`$...$` 在 `display`；`chat.md:311` 与
  `chat-commands-presentation.lisp:144` 仍写「靠 plain 投影成 LaTeX」。
- 先确认「只有公式的消息发送/输入框占位」是否受影响（写一条小探针）；受影响就修，
  不受影响就改文档并说明为什么。

**验收**：一段只有公式的消息，输入框占位与发送内容都保留 `$...$`；文档与代码一致。

### S3 跨仓搬文件

- `dev/move-system.sh`：固定「先在新仓 `git add` 并提交 → 再在旧仓删除并提交 →
  两仓 pin 同一次收口」；提交信息模板 `move: <system> → <repo> (adds N, deletes N)`。
- `dev/README.md` 加一段：搬文件不要藏在别的标题下；依赖必须连续。
- 用 SK2 的历史做一次演练（在临时 clone 上），不重写已有历史。

**验收**：脚本 dry-run 能列出两仓的 add/delete 与 pin 变更；演练通过。

## 3. 约束

- 只对账，不改行为；唯一例外是 S2 若探针证明是真 bug（那也单独提交）。
- 不要用「删掉声明」修文档；这次要补数字和状态。
- 不新增检查器/门禁；`check-action-space-lists` 是既有探针，只修它的期望来源。
- 改 `tasks/README.md` 时注意别把别的窗口正在登记的行冲掉；只做增量。

## 4. 新会话 brief

按 S1 的清单逐条对，每条给出「文件:行 → 改成什么」。先把工具数这条做掉（它最影响
agent 的自我描述），再做 UP1/CG5，最后 S3。开工前 acquire 锁；只 `git add` 自己改的文件。

## 5. 结果（2026-12-11，完成）

对账逐条：

- **工具数**：`runtime-dev` 实际 22（2 + 1 + 11 + 8）。`harness-mode.lisp` 顶部
  注释、`run.sh`、`AGENTS.md`、`status.md`、`chat.md` 的 21 全部改成 22；
  `dev/probes/check-action-space-lists.lisp` 不再手写期望数，改成断言
  `editor-act/runtime-read/runtime-dev/runtime-dev-lite` 的允许集等于各自声明
  分量的并集（重复项去掉），实测 `@@@ ACTION-SPACE-LISTS OK`。
- **UP1/CG5**：任务 README 的 UP1 段落 + 表格行都已是 completed；CG5 §3 的
  「第二轮（仍未采用）」改成「最终采用」，删掉重复的 7/0，保留 `check-cg3-record-only`
  自己的 7/0；跨页缓存与 wrapper 的当前数字统一成 8/0、26/26。
- **status.md**：头改成「最后核对 2026-12-11（SD1/RK1/EA1 完成）」；
  `check-cursor-motion.lisp` 的 23 项改成「读已删的 layout-path-caret，不再作为证据」，
  只留 `check-cursor-writes.py`。
- **package-index.md**：ebib `1.0.0 / API 13` → `2.0.0 / API 14`（与
  `manifest.sexp` 一致）。
- **clim-fork.md**：HEAD 改成「以 `git -C ../eikonal.clim rev-parse --short HEAD`
  为准（2026-12-11 时 `23ad686`）」，fork 以来提交数改成以
  `git rev-list --count` 为准（当时 121），不再写死 59。
- **eval/README.md**（harness）：头部状态 `2026-12-12` → `2026-12-11`。
- **S2 公式消费方（真 bug，已修）**：`chat-input-send` 用 `BASE:BUFFER-TEXT`、
  `chat-input-display` 用 `DOCUMENT-PLAIN-TEXT` 判空；CM3 T5 后公式的 content 投影
  是空串，所以只有公式的消息会被当成空输入，占位还会盖在公式上。新增
  `CHAT-INPUT-TEXT` = `DOCUMENT-RENDERED-TEXT`（LaTeX 在 display 投影里），
  发送与占位都走它；`chat.md` 与 `chat-commands-presentation.lisp` 的注释同步改成
  display 投影。探针 `dev/probes/check-chat-formula-input.lisp` 4/0：
  行内 `$x=1$`、display `\[x=1\]`、空输入仍是空串。
- **S3 搬文件**：新建 `dev/move-system.sh`（`--plan` / `--apply`），固定
  「目标仓 add+commit → 源仓 rm+commit → `make pin`」；提交模板
  `move: <system> → <repo> (adds N, deletes 0)` / `(adds 0, deletes N)`。
  `dev/README.md` §7.6 记了 80093352/827b425 的断依赖现场。
  演练：在临时 git 仓上 `--plan` 列出 1 个 add/delete 与 pin 动作，`--apply` 后
  目标仓提交 `adds 1, deletes 0`、源仓 `adds 0, deletes 1`，文件真的搬过去。

验证：`make test` 383/0；`check-action-space-lists` 绿；两个新探针 4/0、绿。
未做：SK2 真实历史的临时 clone 演练（只用临时 git 仓做了同序演练）；文档链接
没有自动检查器，人工过了一遍。
