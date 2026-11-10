# 工程健康度路线（Q2）

> 状态：current；2026-11-10 建立。
> Q1（[2026-11-Q1-engineering-health.md](archive/2026-11-Q1-engineering-health.md)）在
> 2026-11-05 收口：变异 30/30、`--full` 全绿、恢复演练与容器脚本落地。Q2 接的是
> Q1 没覆盖的那一半：**验证本身可不可信、失败可不可见、面积能不能减**。
>
> 本文只写**要做什么、判据、顺序**；能力事实归 [status.md](status.md)，编辑面骨架归
> [roadmap.md](roadmap.md)。数字是建立时（2026-11-10）的实测，权威值以脚本输出为准。

## 0. 一句话

Q1 把「有没有验证」补上了；Q2 补「验证是不是唯一评审、失败会不会被重跑吃掉、代码面积
会不会只增不减」——**先减面积，再谈新能力**。

## 1. 原则

1. **每条有判据。** 判据是脚本、数字或一份可核对的记录，不是「感觉更稳」。
2. **删除优先。** 能删的测试、导出、探针、死路径先删；删不掉的写清保留理由。
3. **门禁是唯一评审，所以门禁要有见证人。** 本机今天的绿不算数；要有定时运行与
   历史报告，失败要能定位到审计名与日志。
4. **一次只开一条承重线。** Q2-A 清完之前不开 Q2-C；Q2-B 内部按 B1→B4 顺序做，
   不同时铺开。

## 2. 排序

| 序 | 项 | 规模 | 判据 |
| --- | --- | --- | --- |
| A1 | APNG 审计收口 | 1 小时 | 归档/门禁/删除三选一，两处文档不再互相矛盾 |
| A2 | 缓存键分类（revision vs epoch） | 半天 | 每个 `document-revision` 使用点有类别；事务内重画有检查 |
| A3 | `probe-render.lisp` 清理 | 半小时 | `dev/tools/*.lisp` 全部可 load，或从 README 移除 |
| A4 | `with-document-edit` 单次求值 | 半小时 | 宏展开只出现一次 document 形式；有副作用形式的检查 |
| B1 | `ignore-errors` 棘轮 | 1–2 天 | 脚本进 `make check`，allowlist 只减不增 |
| B2 | 秒级测试子集 | 2–3 天 | `make test-fast` < 5s，覆盖 document/typesetting 纯层 |
| B3 | flaky 审计隔离 | 1 天 | 连续 10 次 `--full --jobs 4` 零重跑，或 quarantine 有记录 |
| B4 | nightly 门禁 | 半天 | 连续 7 天有 `gate-report`，失败能定位 |
| C1 | `eikonal.api` 收缩 | 2–3 天 | 导出 ≤ 200，manifest/边界审计仍绿 |
| C2 | 长行性能用例 | 半天 | 1MB 单行有上限数字，超限红 |
| C3 | 第二双眼睛（不变量审查） | 持续 | 承重提交附「不变量 + 验证」段；抽查 10 次有记录 |
| C4 | 删除决定记录 | 持续 | 每个删测试/功能的提交写明归档位置或理由 |

## 3. Q2-A 正确性与回归（先做）

### A1 APNG 审计收口

`98d60f68` 删除了 `check-image-animation-render` / `check-image-animation-surface`，
理由是「不在门禁」；但 [Q1-B6 盘点](archive/2026-11-Q1-B6-inventory.md) 当时的结论是
「保留，并接入 `--full` 或在 README 标注手工跑」，因为删掉会永久丢掉 APNG 播放的
像素级断言。两处记录现在互相矛盾。

- **动作**：从 `98d60f68^` 取回两个脚本，各跑一次；绿就把至少 render 那条接进
  `--full`（不开窗，成本低），或把两条都补进 `documentation/history/2026-11-eval.tar.gz`；
  红就把失败原因写进归档再删。
- **判据**：`dev/audits/README.md`、Q1-B6 盘点、实际文件三者一致；`--full` 的审计
  计数与 `check-doc-facts` 对齐。

### A2 缓存键分类：revision 还是 edit-epoch

`1731600e` 修了输入框「事务内重画用旧版面」：`document-revision` 只在事务提交时前进，
而输入框在命令体里就 redisplay；现在 layout 缓存并进 `document-edit-epoch`。同类使用点
还有 `document-window` 的 tick、`gui-frame` 的 buffer 信息、`autosave` 的跳过判断。

- **动作**：`grep -rn 'document-revision' code` 逐个归类：
  **画图/派生视图** → `document-edit-epoch`；**CAS/一致性检查/落盘** → 保持 revision
  （提交后才算数）。不要无差别替换。
- **判据**：每个使用点在文档或注释里有类别；新增一条检查覆盖 `document-window` 的
  「事务内 tick 重画」；`check-layout-authority` 仍绿。

### A3 `probe-render.lisp` 清理

它引用的 `line-cache-view` / `make-eikonal.clim.view` / `update-view-from-analyzer`
都已删除，文件现在**读不进去**；`dev/README.md` 只标了「已失效」。

- **动作**：按 surface 重写，或删除（git 历史保留）。
- **判据**：`dev/tools/` 下每个 `.lisp` 都能 `sbcl --load` 通过；不能的从 README 移除。

### A4 `with-document-edit` 单次求值

宏展开把 `document` 形式求值两次；当前调用点都传变量，属 latent。

- **动作**：用 `once-only` / gensym 包一次；加一条用 `(progn (incf n) doc)` 形式的检查。
- **判据**：展开里只出现一次；审计检查通过。

## 4. Q2-B 工程健康（本月）

### B1 `ignore-errors` 棘轮

`code/` 现有 655 处（2026-11-10）。大多数在重绘/可选功能边界，可以理解；但在一个把
「工作台认识自己」当目标的项目里，吞掉的错误正是最该报告的。

- **动作**：照 `check-file-size.py` 做 `tools/check-error-swallowing.py`：先只统计、
  生成 per-file allowlist，之后只减不增；优先收 `platform.lisp`、`document-surface-paint.lisp`、
  `chat-input.lisp`。持久化边界（autosave / store / package install）改
  `handler-case` + 一条消息。
- **判据**：脚本进 `make check`；allowlist 只减不增；季度目标 ≤ 400。

### B2 秒级测试子集

`asdf:test-system` 现在 shell 出去跑约 8 分钟门禁。改一个函数要等 8 分钟才有反馈，
对人和 agent 都太慢。

- **动作**：给纯层（`eikonal.document`、`eikonal.typesetting`）加 in-image 快速套件，
  `make test-fast` 目标；与 `--full` 的分工写清楚（快速套件管协议/排版，门禁管集成）。
- **判据**：`make test-fast` < 5s；连续一周每次改纯层先跑它；`--full` 不因此减少断言。

### B3 flaky 审计隔离

`chat-document` / `document-unification` 在 quickload 阶段偶发退 1、重跑即绿
（2026-11-10 聚焦跑观察到两次）。重跑通过不能算通过。

- **动作**：查是不是并行 fasl/state 目录竞争；给每个审计独立 `EIKONAL_STATE_DIR`；
  仍复现的进 `dev/audits/quarantine.sexp` 并记录 owner/原因。
- **判据**：连续 10 次 `--full --jobs 4` 零重跑；或 quarantine 有记录且不计入绿。

### B4 nightly 门禁

不接 GitHub Actions 是决定，但「127/127」不能只是某天的本地事实。

- **动作**：一台机器 nightly 跑 `./dev/check-all.sh --full --jobs 4`，把
  `dev/gate-report.sexp` 按日期存档（例：`dev/reports/2026-11-10.sexp`）。
- **判据**：连续 7 天有报告；失败能在 `dev/gate-status.sh` 与 `dev/.gate.log` 定位到审计名。

## 5. Q2-C 面积与结构（下一批）

### C1 `eikonal.api` 收缩

492 个导出里 315 个是 `:internal`，仍然 `:export`。分层靠审计守，编译器帮不了。

- **动作**：internal 默认不导出，或拆 `eikonal.api.internal`；保留清单由
  `check-package-api-boundary` 的扫描结果决定。
- **判据**：第一阶段 internal 默认不 `:export`；长期目标导出 ≤ 200（stable 92 +
  experimental 85 + 必要的单包 internal）；manifest、`check-api-surface`、九个包
  测试仍绿。

### C2 长行性能用例

`check-perf-budget` 的 10MB 文本是 99 字符一行；document 是「一行一个节点」，
1MB 单行（minified JSON、日志）是这套设计的病理情况。

- **动作**：加一个 1MB 单行的建模/编辑/排版场景。
- **判据**：有上限数字（ms/MB），超限红；基线写进 `dev/bench/budgets.sexp`。

### C3 第二双眼睛：审不变量，不审风格

风格有 `check-style.py`，门禁管行为；缺的是「这次改动碰了哪条不变量」的复核。

- **动作**：写 `dev/review-invariants.md`（10 条问题：写路径/事务/注解/位置/缓存/错误），
  承重提交在消息里附「不变量 + 验证」两段；人或另一个模型按它审 diff。
- **判据**：抽查最近 10 个承重提交，8 个有这两段；发现的问题记进 CHANGELOG 或归档。

### C4 删除决定记录

APNG 这次的矛盾来自「删了但没写为什么、归档在哪」。

- **动作**：`AGENTS.md` 加一条：删测试/审计/功能必须写明归档位置或理由；
  `documentation/archive/decisions.md` 建一张表（日期 / 删了什么 / 为什么 / 在哪取回）。
- **判据**：之后每个删除提交都有一行；`98d60f68` 补一条。

## 6. 不排期

- 类型化热路径（`single-float` + `(speed 3)`）：等 profiling 说排版内核是瓶颈再说；
  现在的性能靠缓存与增量。
- 每 document 事务替代全局 `*document-transaction*`：收益大、风险大，先写设计笔记，
  不直接改。
- CI SaaS、LSP、严格乱序 undo、HTTP 归档：维持 [status.md](status.md) §4 的「不排期」。

## 7. 与 Q1 的关系

Q1 的变异测试、恢复演练、容器脚本、`--full` 分组继续保留，不重开。Q2 只加三件事：
**失败可见（B3/B4）、面积可减（B1/C1）、决定可追（A1/C4）**。

## 8. 相关

- 能力与缺口：[status.md](status.md)
- 编辑面骨架：[roadmap.md](roadmap.md)
- 工作台阶段：[platform-roadmap.md](platform-roadmap.md)（已降级）
- Q1 归档：[2026-11-Q1-engineering-health.md](archive/2026-11-Q1-engineering-health.md)
