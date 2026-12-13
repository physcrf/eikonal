# BL1 自开发闭环的脊梁：工单 + 捕获 + 收口

> 状态：in-progress；开窗 2026-12-13。目标不是修某个 bug，而是让「报症状 → 复现 →
> 修 → 自证 → 提交」在 eikonal 内部闭环，人只做接受/拒绝。

## 1. 为什么

修复环路的**工具面**已经齐了：`:repair` 档、`repair-verify`（HEAD 绿 / 父提交红 /
回归 / TESTS）、`editor-finish` 证据门、`editor-verify-run` 独立 verifier。缺的是：

- **没有跨回合的工单状态**。「哪个 bug、查到哪一步、现场是什么」只活在一轮对话里；
  回合结束、编辑器卡死重启、换一个会话，就只剩 ledger 里一段散文。
- **症状进不了环**。`harness-case-brief` 只在 prompt 里出现 probe 名或 `.lisp` 文件时
  才出 brief；一句「输入框卡顿」什么都不给。crash log 落在状态目录，没人读。
- **收口靠自觉**。`repair-verify` PASS 后只回 NEXT「去写 ledger 并 commit」，commit
  与证据是两条独立的路，模型可以只走一条。

## 2. 切片

| # | 切片 | 状态 | 文件 |
| - | --- | --- | --- |
| BL1.1 | 工单对象 + 落盘 + 状态机 + ledger 渲染 | 完成（探针 31/0） | `code/chat/bug-ticket.lisp`、`code/chat/packages.lisp`、`code/chat/eikonal.chat.asd` |
| BL1.2 | `bug` 平台工具（open/capture/update/list/close） | 完成（活镜像走通，`78edea79`） | `code/gui/clim-esa/platform-command.lisp`、`harness-tool-registration-platform.lisp`、`harness-tool-registration.lisp`、`harness-mode.lisp`、`harness-platform-query.lisp` |
| BL1.3 | 症状入口：`bug {op:"capture"}` 抓现场 + ticket/crash 进 case brief 与上下文 | 完成（探针 20/0，父提交红） | `harness-case-brief.lisp`、`harness-context-providers.lisp`、`dev/probes/check-case-brief.lisp` |
| BL1.4 | 收口一次完成：`repair-verify close:true` 写 ledger + 探针登记 + 提交 | 完成（探针 13/0，父提交红） | `harness-tool-registration-platform.lisp`、`dev/probes/check-repair-close.lisp` |

## 3. 设计口径

- **票是机器状态，ledger 是给人读的投影**。票里没有的东西（假设、排除过程）只写
  ledger；票不复制叙事，ledger 不复制状态。这和「不要第二份内容真相」同一条。
- **一个目录就是清单**（`<状态目录>/bugs/<id>.sexp`），不写索引文件 —— 抄一份列表
  就会有过期的第二真相，和 `chats/` 同一条约定。
- **落盘复用 `chat-store-write-value`**：同目录临时文件 + rename，写一半崩掉不留半截。
- **状态机是闭集** `:open → :reproducing → :patching → :verified → :closed`，只许往前
  （任意状态可直接 `:closed`）。不设提交门禁：本仓不设门禁，票的状态是给下一个会话
  看的路标，不是关卡。

## 4. 验证

- 探针：`dev/probes/check-bug-ticket.lisp`（31 项），纯层、状态目录指到临时目录。
  钉住：开票/落盘/round-trip/现场不被空抓拍抹掉/列表排序/坏文件跳过/状态前进/
  ledger 渲染与不覆盖/票号路径穿越。
- 构建：`EIKONAL_RUN=0 ./run.sh --source`；`make test`。
- 已跑（BL1.2）：重启后的活窗口。`lisp-inspect {op:"tool-surface"}` 看到 `bug`；
  动作空间 `runtime-dev` 22 → **23**、`repair` 10 → **11**（`lite` 仍 7）；
  `open → capture → list → update → close` 在活镜像里走通（票
  `20261213-221330-1680`，ledger 落在 `documentation/tasks/bugs/`）。

## 5. 结果

BL1.1（2026-12-13，提交 `a04e6c2d`）：

- 改动：新增 `code/chat/bug-ticket.lisp`（450 行）、`dev/probes/check-bug-ticket.lisp`；
  `code/chat/eikonal.chat.asd` 加一站、`packages.lisp` 导出 24 个符号；任务页登记。
- 跑过：`check-bug-ticket` **31/0**（新探针，纯层，`EIKONAL_STATE_DIR` 指临时目录）；
  `EIKONAL_RUN=0 ./run.sh --source` **BUILD-OK**（产出 `bug-ticket.fasl`，36 own
  warnings 均为既有）；`make test` **383/0**；`make index` 重生成（468→469 个文件）；
  `check-doc-links` 76 份通过。
- 没跑：活窗口（BL1.2 的工具面还没有；票现在只能从 Lisp 调）。
- 遗留：BL1.2–BL1.4 未开工。BL1.2 要把 `:bug` 加进
  `code/gui/clim-esa/platform-command.lisp` 的分派（capture 在 frame 线程抓
  `:scene`/`:ui-state`/`:output-records`/`:paint-trace`），再注册 `bug` 工具并同步
  动作空间允许集与计数检查；这一片需要活窗口验工具面，交给镜像内的会话更合适。

BL1.2（2026-12-13，提交 `78edea79`，镜像内会话）：

- 改动五处：`:bug` / `:bug-capture` 进 `platform-command.lisp` 的分派（`+platform-frame-local-ops+`
  加 `:bug-capture`，capture 在 frame 线程抓 scene / ui-state / output-records /
  paint-trace，空手抓拍不覆盖旧现场；close 把 ledger 写到
  `<checkout>/documentation/tasks/bugs/`）；`bug` 工具定义与注册
  （`harness-tool-registration-platform.lisp` / `harness-tool-registration.lisp`，
  op 缺省 `list`，输出 `bug-ticket-one-line`）；允许集 `repair` 10→11、
  `runtime-dev` 22→23；审批面把 `bug` 归进 `+NO-APPROVAL-AGENT-TOOLS+`（写票文件，
  不碰源码/image）；文档手抄计数（status.md / AGENTS.md / README.md）。
- 顺手补的既有红：`check-approval-surface` 的覆盖表漏了 `run-probe`（父提交上
  `allowed=22 covered=21` 本来就红），补上后 25/0。
- 跑过：`check-bug-ticket` **31/0**、`check-action-space-lists` **OK**、
  `check-approval-surface` **25/0**、`EIKONAL_RUN=0 ./run.sh --source` **BUILD-OK**
  （0 own compile warnings）。
- 活窗口（重启后 `boot-4006159951-52A9DC`，`drift=NONE`）：`lisp-inspect {op:"tool-surface"}`
  `:allowed(23)` 含 `bug`；`action-space-allowed-tools :repair` = 11（含 `bug`）、
  `:runtime-dev` = 23、`:runtime-dev-lite` 仍 7。工具侧走完
  `open → capture → list → update → close`：票 `20261213-221330-1680` 落盘到
  `~/.eikonal.d/bugs/`（13 994 字节），现场四段都非空（scene 1917 / state 4550 /
  records 1840 / paint-trace 5059 字符），`update` 推到 `verified`、`close` 记
  commit `00f8773a` 并渲染出 ledger
  `documentation/tasks/bugs/2026-12-13-bl1-2-bug.md`（217 行：状态/现场四段/假设
  表/验收/备注）。冒烟那张 ledger 记完就删了（`bugs/` 只放真 bug 的账本），票本身
  留在状态目录里。
- 遗留：BL1.3（症状入口 + case brief/context）、BL1.4（`repair-verify close:true`）
  未开工。`bug` 目前不进 `runtime-dev-lite`：那一档是「7 个常用工具」，开票属于
  自开发回路。

BL1.3（2026-12-13，镜像内会话）：

- 改动：
  - `harness-context-providers.lisp`：新增共享 helper `%symptom-open-tickets`
    （`:closed` 之外的票，最多 3 张）、`%symptom-crash-head`（`<状态目录>/crash-*.log`
    按写时间取最新，最多读 8 KiB，砍在 `--- backtrace ---` 之前，最多 12 行）、
    `%symptom-crash-field`；新 provider `:bug-tickets`（priority 85 / max-tokens 200）
    —— 票一行一张 + crash 一行（`crash-<n>.log <时间>: <condition>`），整段
    `ignore-errors`，没有票也没有 crash 就是 NIL。
  - `harness-case-brief.lisp`：触发条件加一路 —— 没有 probe/路径命中但有**未收口
    的票**时也出 brief，内容是「open tickets」那几行 + 最新 crash 头部；仍然受
    `+CASE-BRIEF-MAX-CHARS+` 约束，`EIKONAL_CASE_BRIEF=0` 仍然整段关掉。
  - 顺手钉住一条边界：**触发只认票**。状态目录里躺着几天前的 crash log 不该让每个
    回合都带 brief（第一版按「票或 crash」触发，`短跟进没有 case brief` 当场就红）。
- 探针：`dev/probes/check-case-brief.lisp` 11 → **20 项**：临时状态目录 + 一张真票
  + 一条真 crash log，钉住「一句话症状也出 brief / 票行在 / crash 头部的
  时间·线程·条件在 / 不带 backtrace / 仍然有界 / provider 也给 / 票收口后不再出 /
  `EIKONAL_CASE_BRIEF=0` 关掉」。**HEAD 20/0；父提交 `53c51212` 红 4 项**。
- 活镜像验收（重启后 `boot-4006161341-52A9DC`，`drift=NONE`）：开了一张真票
  `20261213-223617-8650`，"## bug-tickets" 那一段立刻把它和最新 crash log 的一行带进
  上下文（票行 + `crash-4006161254.log …: Sheet … is not grafted.`），没写任何额外接线；
  `bug {op:"open"}` 落盘正常。
- 构建：`EIKONAL_RUN=0 ./run.sh --source` BUILD-OK（0 own compile warnings）。
- 没做（按 §7）：不自动开票、不扫 `documentation/tasks/bugs/`、不加定时器。

BL1.4（2026-12-13，镜像内会话）：

- 改动（`harness-tool-registration-platform.lisp`）：
  - `repair-verify` 新参数 `close`（布尔，隐含 `finish`）：PASS 之后先跑证据门，
    **ACCEPTED 才收口** —— 票推 `:closed`、`:probe` 记上本次探针、`commit` 进
    票的 commits、ledger 骨架写进 `<checkout>/documentation/tasks/bugs/`，回票号 +
    ledger 路径。没过门就 `CLOSE: not closed`，票不动。
  - 票的选取 `%repair-open-ticket`：`bug` 是票号就用它；否则取**唯一一张**未收口
    的票；一张都没有就只回「没有 open 票，未写 ledger」（不报错、不现开一张）；
    两张以上不猜，回票号列表要求显式传。
  - `%repair-finish-text` 现在回 `(values text accepted)`，NEXT 改成「写 ledger 并
    commit，或 `close:true` 一次收口」；`close` 已在跑时不再让人手写 ledger。
  - 按 §7 不建 `dev/probes/registry.sexp`：探针名记在票的 `:probe` 上，回归探针仍由
    调用方显式传 `regressions`。
- 探针：新增 `dev/probes/check-repair-close.lisp`（13 项，临时状态目录 + 真
  `documentation/tasks/bugs/`）：没有 open 票只回一句话且不开票 / 两张不猜 / 证据门
  没过不关票 / ACCEPTED 后 `:closed` + `:probe` + commit + ledger 落盘（ledger 里
  有票号与 commit）/ 再收一次仍只回一句话。收尾按「跑之前的文件集」做差集删掉本次
  新增的 ledger，崩溃也不在 `bugs/` 里留账本。**HEAD 13/0；父提交 `cd8f5a62` 红**
  （`%repair-close-text` 还不存在）。
- 构建：`EIKONAL_RUN=0 ./run.sh --source` BUILD-OK（0 own compile warnings）。
- 活镜像冒烟（重启后 `boot-4006161341-52A9DC`）：镜像内开一张真票
  `20261213-223748-8990`，用 `:bug <票号> :commit ff78703e` 调收口那半边 —— 票
  `:CLOSED`、`:probe` 记成 `check-repair-close.lisp`、commits 记上 `ff78703e`、
  ledger 写进 `<checkout>/documentation/tasks/bugs/2026-12-13-bl1-4.md`，回文本里票号 /
  ledger 路径 / commit 都在。冒烟那份 ledger 记完即删（`bugs/` 只放真 bug 的账本）。
- 说明：`repair-verify` 本身不在这个 agent 的工具面里（`runtime-dev` 没有它），所以
  「证据门 → 收口」的整条链路只在这一档由模型直接调用时才会走到；探针 13/0 钉的是
  收口这一半，`finish` 那一半仍由 `check-repair-verify` 覆盖。
- 补（`bf42daee`）：这个缺口已关——`repair-verify` 进 `runtime-dev`（23→24，
  `repair` 维持 11），默认自开发档现在也能走「证据门 → 收口」。`check-action-space-lists`
  OK；构建 BUILD-OK。活镜像要重启后才看得到新的工具面。

## 6. 交接（BL1.2 给镜像内会话，2026-12-13）

> 已由镜像内的会话完成（`78edea79`，结果见 §5 BL1.2）。这一节留作当时的交接记录。

BL1.1 已由外部会话提交（`a04e6c2d`）。BL1.2 需要活窗口验工具面，交给镜像内的会话：

**前置**：`git log -1` 含 `a04e6c2d`；`git status --short` 只有你自己要改的文件；
`./dev/agent-lock.sh status` 是 `free`（不是就先看谁拿着）。

**已经有**（不要重写）：

- `eikonal.chat` 的票 API：`make-bug-ticket`、`bug-ticket-load`、`bug-ticket-list`、
  `bug-ticket-capture`、`bug-ticket-set-status`、`bug-ticket-note`、
  `bug-ticket-close`（`&key ledger-directory commit`）、`bug-ticket-one-line`；
- 落盘 `<状态目录>/bugs/<id>.sexp`；探针 `dev/probes/check-bug-ticket.lisp`（31/0）。

**要改的五处**：

1. `code/gui/clim-esa/platform-command.lisp`：`platform-query` 的 `case` 加两个 op——
   `:bug`（纯 op：open/list/update/note/close，不碰 frame）与 `:bug-capture`
   （frame-local，抓现场）。把 `:bug-capture` 加进 `+platform-frame-local-ops+`。
   capture 直接用现成的 `platform-scene` / `platform-ui-state` /
   `platform-output-records` / `platform-paint-trace`，把结果写进票。
2. `code/chat/harness/harness-tool-registration-platform.lisp`：注册 `bug` 工具
   （参数 `op`/`id`/`title`/`symptom`/`kind`/`status`/`notes`/`commit`），执行体走
   `%platform-query`，输出用 `bug-ticket-one-line` / 列表行。
3. 允许集：`code/chat/harness/harness-mode.lisp` 的 `+action-space-repair-tools+` 与
   `+action-space-runtime-dev-extra-tools+` 加 `"bug"`。
4. 计数（改了允许集就要同步）：`dev/checks/check-action-space-lists.lisp`
   （repair 10→11、runtime-dev 22→23），以及 `documentation/status.md`、
   `AGENTS.md`、`README.md` 里手抄的 22/10。
5. 探针：`dev/probes/check-bug-ticket.lisp` 保持 31/0；工具面用活镜像
   `lisp-inspect {op:"tool-surface"}` 验，不要为它新写离屏假树。

**验收**：

- 重启后 `lisp-inspect {op:"tool-surface"}` 在 `runtime-dev` 与 `repair` 里都能看到 `bug`；
- 活镜像里 `bug {op:"open"}` → `bug {op:"capture"}` → `bug {op:"list"}` →
  `bug {op:"close"}` 走通；票文件在 `~/.eikonal.d/bugs/`，ledger 在
  `documentation/tasks/bugs/`；
- `EIKONAL_RUN=0 ./run.sh --source` BUILD-OK；`make test` 按需；
- 任务页 BL1.2 标完成、写结果；只 `git add` 自己改的文件。

**别做**：新加定时器、加门禁、把 ledger 变成第二份真相；也别动
`chat-surface-support.lisp` / `chat-live-refresh.lisp`（另一条线刚改过）。

## 7. 交接（BL1.3 + BL1.4 给镜像内会话，2026-12-13 晚）

BL1.1/BL1.2 已提交，`bug` 工具在活镜像里验过。剩下两片都在 harness 层，镜像内的会话
有活窗口、能顺手把验收做完。

**前置**：`git log -1` 含 `7dac5878`；`git status --short` 只有你要改的文件；
`./dev/agent-lock.sh status` 是 `free`。**先 `lisp-load {op:"load-file"}` 装一下
`code/gui/clim-esa/document-surface-paint.lisp`**（`6e0600c6` 的未 graft 守卫；不装的话
重画/重启相关的验证还是旧行为），或者干脆重启一次。

### BL1.3 症状入口（让「一句话」进环）

现在 `harness-case-brief.lisp` 的 `case-brief-text` 只在 prompt 里出现 probe 名或
`.lisp` 路径时才给 brief；一句「输入框卡顿」什么都不带。要改两处：

1. `code/chat/harness/harness-case-brief.lisp`
   - 触发条件加一路：没有 probe/路径命中、但有**未收口的票**（`bug-ticket-list`
     `:status` 非 `:closed`）时也出 brief。
   - 内容：最多 3 张 open 票，一行一张（`bug-ticket-one-line`）；再加**最近一条
     crash log 的头部**（`<状态目录>/crash-*.log` 按写时间取最新，读前 8 KiB，
     取 condition/线程/时间那几行，最多 ~12 行）。
   - 仍然受 `+CASE-BRIEF-MAX-CHARS+` 约束；`EIKONAL_CASE_BRIEF=0` 仍然整体关掉；
     不跑探针、不写文件。
2. `code/chat/harness/harness-context-providers.lisp`
   - 新 provider `:bug-tickets`（priority 85、max-tokens 200）：open 票一行一张 +
     crash 一行；整段 `ignore-errors`，没有票/没有 crash 就给 NIL。

**别做**：不要自动开票（开票是模型的动作，`bug {op:"open"}`）；不要每回合扫
`documentation/tasks/bugs/`（那是叙事，不是状态）。

### BL1.4 收口一次完成（别让「写 ledger + 提交」靠自觉）

`repair-verify` PASS 后现在只回一句 NEXT「去写 ledger 并 commit」。加一个显式开关：

- 新参数 `close`（布尔）+ `bug`（票号，可省）+ `commit`（短哈希，可省）：
  只有在**证据门 ACCEPTED**之后才 `bug-ticket-close`：状态 `:closed`、记 commit、
  把 ledger 写到 `<checkout>/documentation/tasks/bugs/`，返回 ledger 路径与票号。
  没 ACCEPTED 就**不关**，照旧回 NEXT。
- 没给 `bug` 时：取唯一一张 open 票；一张都没有就只回一句「没有 open 票，
  未写 ledger」，不要报错、不要现开一张。
- 同时把 `%repair-finish-text` 的 NEXT 改成「写 ledger 并 commit，或 `close:true`
  一次收口」。
- **不建 `dev/probes/registry.sexp`**：探针名已经记在票的 `:probe` 上，再建一份机器
  索引就是第二份真相；回归探针仍由调用方显式传 `regressions`。

### 验收

- BL1.3：`run-probe check-…` 没有；用活镜像验——报一句症状（不点名 probe/文件），
  下一回合的 brief 里能看到 open 票那行和 crash 头部；`EIKONAL_CASE_BRIEF=0` 时没有。
  顺手看一眼 prompt 字符数（`dev/probes/check-prompt-budget.lisp` 打 `:repair` 的
  system prompt / 工具数；brief 进的是用户回合，不是 system prompt）。
- BL1.4：活镜像里对一张小票跑一次 `repair-verify close:true`，确认 ledger 落在
  `documentation/tasks/bugs/`、票变 `:closed`、commit 记上了；证据门不过时不关票。
- 两片都要：`EIKONAL_RUN=0 ./run.sh --source` BUILD-OK；`make test` 按需；
  任务页 §2 标完成、§5 写结果；只 `git add` 自己改的文件。

**别做**：新加定时器、加门禁、把 ledger 变成第二份真相；也别动
`chat-surface-support.lisp` / `chat-live-refresh.lisp` / `document-surface-paint.lisp`
（刚改过的那条线）。
