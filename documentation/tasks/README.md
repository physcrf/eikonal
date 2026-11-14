# 任务与并行窗口

> 状态：current；最后核对：2026-11-14（EP1 / RP1 / LM1 收口，队列清空；门禁全量 140/140、
> `--core` 120/140 约 171s、`--fast` 129 项约 131s；工具 34（11/15/21/34）；
> 按 AI 收益排序；
> EV1 / Q1 / UD1 / WB1、W1–W4、LP1 与 DS1 / CL1 均已归档，见
> [../archive/](../archive/README.md)。DS1（单一存储）与
> CL1（从 eikonal.clim 摘掉 Cluffer）都已完成；完成时门禁 127/127，当前 `--full` 140 项
> 见 [../status.md](../status.md) §1。缺口以 [../status.md](../status.md) §3 为准，
> 后续阶段见 [../platform-roadmap.md](../platform-roadmap.md)。
> AM1 动作空间模式的跨仓文档在
> [`eikonal.harness/docs/action-space-modes-plan.md`](../../../eikonal.harness/docs/action-space-modes-plan.md)。

## 0. 任务状态与规则

状态词汇：

- **design**：规划完成，未开工；文件可以引用，不要当成已实现。
- **in-progress**：已开窗口、有未提交改动；同一时间只让一个窗口改它。
- **completed**：工作项完成，等效果判据或归档；不再开新窗口。
- **output**：某任务的产出文档；只读引用，不单独开窗口。

新建/执行：

1. 挑一个**不依赖其他窗口**的条目，在本目录建 `<任务号>-<短名>.md`，并在
   [../README.md](../README.md) 的「任务与验证」表里登记。
2. 把任务文件全文给窗口（或让它先读文件），并要求它：
   - 只改「你拥有的文件」；
   - 只 `git add` 自己改的文件，禁止 `git add -A`；
   - 完成后在文件末尾的 **结果** 一节写清改了哪些文件、跑过哪些命令、数字与遗留。
3. 拿不准就把问题写进结果的「阻塞」，不要动共享文件。
4. 任务完成后：把文件移进 [../archive/](../archive/README.md)（大批次直接追加到
   `2026-11-archive-docs.tar.gz`），更新归档索引，再从 [../README.md](../README.md)
   的「已归档」表里删掉。

## 1. 当前任务（F1 浸泡中；EP1/RP1/LM1 已收口；LV1 已完成，V3 可选未做）

队列只放「下一步能开工」的窗口；阶段与判据归
[../platform-roadmap.md](../platform-roadmap.md)（原平台路线，已降级为个人排序），
缺口归 [../status.md](../status.md) §3。
W0（路线收口：P2 判据、本队列）已于 2026-11-06 随文档更新完成，不单独立
任务文件；L3 前提已随个人工作室口径取消（2026-11-07）。

| 序号 | 窗口 | 状态 | 出口判据 | 文件所有权 |
| --- | --- | --- | --- | --- |
| [F1](F1-foundation-hardening.md) | 基础加固与 4 周浸泡：关闭确认/树 autosave/变异/gate 可靠性 | in-progress | 7 天 nightly、4 周冻结面 0 语义迁移、无数据丢失；见文件 §4 | `code/gui/clim-esa/autosave.lisp`、`buffer-switch.lisp`、`dev/audits/`、本文件 |
| [EP1](EP1-eval-protocol.md) | eval 协议：**agent 第一**，人 / 页面 / 配置共用 | completed | 结构化 `eval-result`；child 默认；live 审批；API v15 | `code/api/`、`code/gui/clim-esa/eval.lisp`、`code/package/manifest.lisp` |
| [RP1](RP1-repl-image.md) | agent 的 eval/test 闭环 + image；人的 REPL 是 A4 | completed | `eval` / `run-test` / `run-audit` / `inspect` / `image-status` / child / core | `code/gui/clim-esa/eval*.lisp`、`image.lisp`、`inspector.lisp`、`debugger.lisp`、`repl.lisp`、`code/chat/harness/`、`run.sh`、`dev/` |
| [LM1](LM1-lisp-mode.md) | 宿主 Lisp 模式：核心自带 `eikonal.lisp-mode`，不新开仓库；package / reader / eval-defun 先行，font-lock 后置 | completed | `EIKONAL_PACKAGES=0` 下 `.lisp` 仍是 `lisp-mode`；agent 能按包 eval-defun、xref；font-lock 不阻塞 0.1.0 | `code/lisp-mode/`、`code/gui/clim-esa/eikonal.editor.asd`、`dev/audits/check-lisp-mode.lisp` |
| [GS1](GS1-gate-speed.md) | 门禁速度与全量回归：旧 15 分钟 → 当前 56 分钟的对照、headless core、分组/并行、失败与环境 | completed | 全量全绿；warm 8 路 ≤15m 或写清不可达的账；core 只用于 headless | `dev/check-all.sh`、`dev/audits/groups.sexp`、`dev/make-core.lisp`、`dev/bootstrap*.lisp`、`dev/README.md` |
| [ST1](ST1-startup-fast.md) | 交互启动速度：warm 源码 7.5s vs core 3.5s；`--core` 预检 + 回退取代自动 core；Quicklisp 单次加载 | completed | warm `./run.sh` ≤15s；stale core 不静默使用；`EIKONAL_RUN=0` 仍源码 | `run.sh`、`run.lisp`、`dev/make-core.lisp`、`dev/bootstrap*.lisp`、`dev/README.md` |
| [LV1](LV1-live-session.md) | live 会话式连续写：首次批准可选「本会话内允许」，之后 live 写工具不再逐次问；加 `eval-batch`；默认关，不动 harness 审批词表 | completed | 同会话第二次 live 写不弹、另一会话仍弹；`eval-batch` 一次批准跑一组且逐条结构化；撤销、子代理隔离、审计日志 `:approval :session` 全绿 | `code/chat/harness/`（interaction、platform-query、tool-registration、backend、mode）、`code/gui/clim-esa/platform-write.lisp`、`platform-command.lisp`、`dev/audits/check-approval-bridge.lisp` 等 |

**AI 收益优先的顺序：**

- **P0**：EP1 + RP1 A0/A1 + **GS1 基线** —— 结构化 eval、child image、
  `run-test` / `run-audit`；同时把门禁时间账算清，否则每个 edit 都变慢。
- **P1**：RP1 A2/A3 + LM1 L0/L1 —— inspect/backtrace/restarts、core/stale、
  `.lisp` 的 package 跟踪与 eval-defun、xref。
- **P2**：RP1 A4 + LM1 L2 —— 人的 `*Lisp*` / `*Debugger*` / inspector、
  `lisp-interaction-mode` 接线。这些是第二客户端，不阻塞 P0/P1。
- **P3**：RP1 A5 + LM1 L3 —— socket / eval log / child→live 提升、font-lock。
  人看得舒服，但对 AI 没有直接收益。

顺序：**EP1 → RP1 A0 → A1 → LM1 L0**；RP1 A2/A3 与 LM1 L0/L1 可并行，但同一时间只有
一个窗口改 `code/api/` 与 `eikonal.editor.asd`。EP1 与 RP1 共管 API v14→v15：先合 EP1 的
协议与导出，再合 RP1 的 API 部分。人的 REPL / font-lock 排在 A4 / L3，不要拿它们当
P0 的验收条件。

LM1 是**核心系统**，不是可安装包：没有 `eikonal-package.sexp`、没有 `:api-version`、
不新开 `../eikonal.lisp/`。它随 `eikonal.editor` 一起构建，`EIKONAL_PACKAGES=0` 时也在。
EP1 / RP1 / LM1 已收口（completed）。GS1 / ST1 于 2026-11-13 建立并同日收口：
warm 全量 **221–236s / 140 项 / 0 失败**（最新 234s；`--core` 170–173s、
`--core --fast` 129 项 / 131s，`--full` 仍 140）；warm 启动源码 **7.5s**、`--core` **3.5s**；
文档里的 56m / 1m34 是冷 fasl 缓存数字（见两份任务的结果节）。
状态以各文件末尾「结果」为准，不要按标题的状态词当成未开工。

W1–W4 与 LP1 的完整结果、遗留与先后理由见各自归档文件
（[../archive/README.md](../archive/README.md)）；P3（LSP / 第三方生态 / API 冻结）
已取消；出现第二个用户时再按 [../architecture.md](../architecture.md) §1.0 重新评估。

### 1.1 窗口规则

- 一次只开一个改 `document-position` 的窗口（UD1 Stage 1 已归档，约束留给后续路径改动）。
- 每个窗口只改自己拥有的文件，只 `git add` 自己改的文件，禁止 `git add -A`。
- agent 门禁绿后直接提交，不等人看 diff；验收靠人试用窗口（见
  [../platform-roadmap.md](../platform-roadmap.md) §P4）。
- 完成的任务移进 [../archive/](../archive/README.md)，更新 archive 索引，并从本文件
  §1 队列与 [../README.md](../README.md) 的当前任务段移除。

## 2. 已归档（只读引用）

完整索引（每份文档的「当时是什么 / 归档原因 / 现行替代」）在
[../archive/README.md](../archive/README.md)。2026-11-08 新增 W1–W4、LP1；
更早的 UD1 / WB1 / EV1 / Q1 与 Q1 三份产出也在那里。

归档文档只读；引用结论时以原文的「结果」一节为准，事实以
[../status.md](../status.md) 为准。

## 3. 归档

已完成任务统一在 [../archive/](../archive/README.md)；2026-11 之前的任务文档打包在
`../archive/2026-11-archive-docs.tar.gz`（解包后文件名不变）。
