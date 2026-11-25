# 工程健康度路线（Q2）

> 状态：current；最后核对：2026-11-16（文档对齐；2026-11-14 核对内容不变）。
> Q1（[2026-11-Q1-engineering-health.md](archive/2026-11-Q1-engineering-health.md)）在
> 2026-11-05 收口：变异 30/30、`--full` 全绿、恢复演练与容器脚本落地。Q2 接的是
> Q1 没覆盖的那一半：**验证本身可不可信、失败可不可见、面积能不能减**。
> 
> 本文只写**要做什么、判据、顺序**；能力事实归 [status.md](status.md)，编辑面骨架归
> [roadmap.md](roadmap.md)，编辑面 Q3（Genera 线）归
> [editing-roadmap.md](editing-roadmap.md)。数字是建立时（2026-11-10）的实测，
> 权威值以脚本输出为准；审计计数不再自动对账（2026-11-23 起
> `check-doc-facts` 退役），以源码与本地报告为准。

## 0. 一句话

Q1 把「有没有验证」补上了；Q2 补「验证是不是唯一评审、失败会不会被重跑吃掉、代码面积
会不会只增不减」——**先修正确性，再把面积机制装上（C1a），最后才谈新能力**。

## 1. 原则

1. **每条有判据。** 判据是脚本、数字或一份可核对的记录，不是「感觉更稳」。
2. **删除优先。** 能删的测试、导出、探针、死路径先删；删不掉的写清保留理由。
3. **门禁是唯一评审，所以门禁要有见证人。** 本机今天的绿不算数；要有定时运行与
   历史报告，失败要能定位到审计名与日志。
4. **一条承重线 + 一个并行位。** 承重线按 A → C1a → B3 → B1/B2/B4 推，一次只推一条。
   并行位只放**独立**的项：不碰 document 写路径、不与承重线共用审计（C3、C4、G4、
   Q2-A 之后的 G1/G2a）。两条线不同时改同一批文件。

## 2. 排序

| 序 | 项 | 规模 | 判据 |
| :--- | :--- | :--- | :--- |
| A1 | APNG 审计收口 | 1 小时 | 归档/门禁/删除三选一，两处文档不再互相矛盾 |
| A2 | 缓存键分类（revision vs epoch） | 半天 | 17 行 grep 命中都有类别；`check-revision-keys` 核对 grep ⊆ 表 |
| A3 | `probe-render.lisp` 清理 | 半小时 | `dev/tools/*.lisp` 全部可 load，或从 README 移除 |
| A4 | `with-document-edit` 单次求值 | 半小时 | 宏展开只出现一次 document 形式；有副作用形式的检查 |
| C1a | `eikonal.api` 的 internal 边界（机制，前置） | 1–2 天 | 跨包 internal ↔ 导出清单一一对应；边界审计仍绿 |
| B3 | flaky 审计：先复现再定根因 | 2 小时 + 1 天 | 复现脚本 10 次零重跑，或 quarantine 有 owner/原因 |
| B1 | `ignore-errors` 棘轮 | 1–2 天 | 脚本进 `make check`；allowlist 只减不增；每两周一个文件清零 |
| B2 | 秒级测试子集 | 2–3 天 | `make test-fast` < 5s，覆盖 document/typesetting 纯层 |
| B4 | nightly 门禁 | 半天 | 连续 7 天有报告**且全绿**；红了当天有落点 |
| C1b | `eikonal.api` 收缩 | 2–3 天 | 导出 ≤ 200，manifest/边界审计仍绿 |
| C2 | 长行 + 超长行性能预算 | 半天 | 1MB 单行与 20k 行 C-右都有上限数字，超限红 |
| C3 | 第二双眼睛（不变量审查） | 持续 | 最近 20 个承重提交缺 trailer 的 ≤ 2；抽查有记录 |
| C4 | 删除决定记录 | 持续 | 每个删测试/功能的提交写明归档位置或理由 |

### 2.1 为什么是这个顺序

- **A1/A3/A4 是小时级的口子**，先堵上；它们继续留着会消耗判断（A1 当时两处记录
  互相矛盾，已解决）。
- **C1a 只装机制、不改行为**，所以能排在承重线第二，兑现「先减面积」；真正的收缩
  （C1b）要有跨包清单才能做。
- **B3 先花 2 小时复现**，再决定修法。原来的假设（隔离 `EIKONAL_STATE_DIR`）已经
  被 `check-all.sh` 做掉了，按它直接修就是白做一天。
- **B1/B2/B4 互相独立**，按手感穿插，但同一条承重线上不并行。
- **C3/C4 是常驻规则**，不占承重线，放在并行位。

Q3 的候选（编辑面，Genera 线）在 [editing-roadmap.md](editing-roadmap.md)，不混进
这张表；其中 G3 的 spike 依赖 A2 的缓存分类。

### 2.2 进展与实施记录

2026-11-10/11 的逐项进展、Q2-A/B/C 的动作/判据/基线与收口细节已移到
[history/2026-11-history-docs.tar.gz](history/2026-11-history-docs.tar.gz)。当前只剩 B4。

### 2.3 Q2 收口盘点（2026-11-11）

十二项按计划收口，只剩 B4 是墙钟项：

| 项 | 结果 |
| :--- | :--- |
| A1 | 收回两条 APNG 审计并接进 `--full`（7/7、11/11） |
| A2 | tick 按 `document-edit-epoch` 重画；`check-revision-keys` 15 行分类表 |
| A3/A4 | `with-document-edit` 单次求值修复 + 审计；命令事务回滚/提交边界收口 |
| B1 | `ignore-errors` 652 → **365 处 / 96 个文件**，达到季度 ≤400（2026-11-11 从 394 继续清到 367） |
| B2 | `make test-fast` 墙钟约 2.5s（预算 5s；以命令输出为准）；`eikonal.document/tests` 25 项、typesetting 111 项 |
| B3 | 预热带从审计派生；每审计私有 fasl 树（hardlink，75ms）；`--jobs 4` 竞争关掉 |
| B4 | 每晚 `--full --jobs 1` + 归档/note/`--status`；**连续 7 天**等墙钟（2026-11-11 首夜红、同日补跑绿；天数以 `--status` 为准） |
| C1a/C1b（2026-11-10） | 导出 492 → **332**（109 stable / 82 experimental / 141 internal，private 160）；`.eik` 退役后现 **376**（134 / 82 / 160）；决定记录在 decisions.md |
| C2 | `:long-line-1mb`（100ms/7MB）与 `:word-motion-20k`（7ms/5MB）进预算 |
| C3 | `dev/review-invariants.md` 十条问题 + trailer 检查，**已转 `--strict`**，窗口缺 **≤2**（具体数以 `tools/check-commit-trailers.py` 输出为准） |
| C4 | decisions.md 表 + `Removed:` 检查（删除类缺 ≤2） |

**2026-11-14 变异刷新**：种子 36 颗，**36/36 变红、0 跑不起来**（新增关闭确认、树快照、sidecar/format、v1 兼容、save 返回值 5 颗，独立 document-editor 帧扫描/关窗快照 2 颗，以及 Close buffer 空当前缓冲区 1 颗；`document-adapter` / API 版本等漂移种子已改到现路径）。报告：`dev/audits/mutation-report.md`。

**开放项**：B4 的连续绿天数（需要每天有一次夜间跑；机器没有可用调度器，靠手动
`dev/tools/nightly-gate.py --once` 或以后接上 systemd/cron）。2026-11-11：首夜
（03:33）因 fasl rename 竞争红，修掉后同日 09:50 补跑 `--jobs 1`，当时 133 个审计全绿、
`:retried` 0——当天按补跑记绿；连续天数以
`dev/tools/nightly-gate.py --status` 为准。

## 3. B4：连续 7 天（唯一开放项）

A1–A4、B1–B3、C1–C4 的详细动作、判据与基线在
[history/2026-11-history-docs.tar.gz](history/2026-11-history-docs.tar.gz)；结果见 §2.3 的盘点。

- **机制**：`dev/tools/nightly-gate.py --once` 跑 `--full --jobs 1`，把
  `gate-report.sexp` 按日期存到 `dev/reports/<date>.sexp`；红了自动写
  `<date>.note.md`；`--status` 打印每天红绿与连续绿天数。
- **当前（2026-11-26）**：报告 3 天（11-11、11-14、11-26），最近连续绿 1 天；
  连续天数以 `nightly-gate.py --status` 为准。11-26 首跑 `document-shape` 红
  （审计仍在构造 MC1 之前的 quoted-list 公式，报 `MAKE-MATH-FORMULA 只接受语义节点`），
  当天修审计后重跑 `--full --jobs 1` 全绿、`:retried` 0，报告已归档；根因与修复在
  `dev/reports/2026-11-26.note.md` 与提交 `test(doc-shape)`。首夜（11-11）的并行
  fasl rename 竞争也已修。连续 7 天从 11-26 重新起算。
- **判据**：连续 7 天有报告、全绿、`:retried` 全 0；红了当晚有 note（根因或工单），
  失败能在 `dev/gate-status.sh` / `dev/.gate.log` 定位到审计名。
- **定时**：`dev/tools/install-nightly.sh` 优先 systemd user timer，否则 crontab；
  当前机器没有可用调度器，先用 `--once` 手动补当天。

## 4. 不排期

- 类型化热路径（`single-float` + `(speed 3)`）：等 profiling 说排版内核是瓶颈再说；
  现在的性能靠缓存与增量。
- 每 document 事务替代全局 `*document-transaction*`：收益大、风险大，先写设计笔记，
  不直接改。
- CI SaaS、LSP、严格乱序 undo、HTTP 归档：维持 [status.md](status.md) §4 的
  「不排期」。

## 5. 与 Q1 的关系

Q1 的变异测试、恢复演练、容器脚本、`--full` 分组继续保留，不重开。Q2 只加三件事：
**失败可见（B3/B4）、面积可减（C1a/C1b）、决定可追（A1/C4）**。

## 6. 相关

- 能力与缺口：[status.md](status.md)
- 编辑面骨架：[roadmap.md](roadmap.md)
- 编辑面 Q3（Genera 线）：[editing-roadmap.md](editing-roadmap.md)
- 工作台阶段：[platform-roadmap.md](platform-roadmap.md)（已降级）
- Q1 归档：[2026-11-Q1-engineering-health.md](archive/2026-11-Q1-engineering-health.md)
