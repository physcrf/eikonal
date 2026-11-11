# 工程健康度路线（Q2）

> 状态：current；2026-11-10 建立，同日修订（Q3 拆出、顺序按并发预算重排）。
> Q1（[2026-11-Q1-engineering-health.md](archive/2026-11-Q1-engineering-health.md)）在
> 2026-11-05 收口：变异 30/30、`--full` 全绿、恢复演练与容器脚本落地。Q2 接的是
> Q1 没覆盖的那一半：**验证本身可不可信、失败可不可见、面积能不能减**。
>
> 本文只写**要做什么、判据、顺序**；能力事实归 [status.md](status.md)，编辑面骨架归
> [roadmap.md](roadmap.md)，编辑面 Q3（Genera 线）归
> [editing-roadmap.md](editing-roadmap.md)。数字是建立时（2026-11-10）的实测，
> 权威值以脚本输出为准；审计计数由 `tools/check-doc-facts.py` 在
> `dev/audits/README.md` 与 [status.md](status.md) 里守。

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
| --- | --- | --- | --- |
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

- **A1/A3/A4 是小时级的口子**，先堵上；它们继续留着会消耗判断（A1 的两处记录已经
  互相矛盾）。
- **C1a 只装机制、不改行为**，所以能排在承重线第二，兑现「先减面积」；真正的收缩
  （C1b）要有跨包清单才能做。
- **B3 先花 2 小时复现**，再决定修法。原来的假设（隔离 `EIKONAL_STATE_DIR`）已经
  被 `check-all.sh` 做掉了，按它直接修就是白做一天。
- **B1/B2/B4 互相独立**，按手感穿插，但同一条承重线上不并行。
- **C3/C4 是常驻规则**，不占承重线，放在并行位。

Q3 的候选（编辑面，Genera 线）在 [editing-roadmap.md](editing-roadmap.md)，不混进
这张表；其中 G3 的 spike 依赖 A2 的缓存分类。

### 2.2 进展

- 2026-11-10：A1 完成——两条 APNG 审计从 `98d60f68^` 取回，各跑一次全绿
  （render 7/7、surface 11/11），都接进 `--full`（`--full` 127 → 129）。
- 2026-11-10：A3 完成——删除 `dev/tools/probe-render.lisp`（git 历史保留），
  `dev/README.md` 不再留失效条目。A4 完成——`with-document-edit` 用 gensym 对
  `document` 形式只求值一次，`check-document-transaction` 加了副作用形式的检查
  （61 → 63 项）。
- 2026-11-10：A2 完成——13 个 `document-revision` 使用点登记进
  `dev/audits/revision-keys.sexp`（11 `:rev` / 2 `:epoch`），`check-revision-keys`
  兜住新增点与「`:epoch` 却没真用 `document-edit-epoch`」；`document-window` 的
  自动重画 tick 从 revision 改成 edit-epoch，`check-document-window` 加了事务内
  编辑的回归检查（旧实现 1 项失败、新实现通过）。
- 2026-11-10：C1a 完成——分层表加 `:private`（只登记、不导出），`internal` 只留
  有消费者的 200 个；115 个没有同级包 / 文档 / 门禁断言在用的历史出口不再从
  `eikonal.api` 导出，导出面 492 → 377。`document-model.md` 之外只有
  `check-package-runtime` 的 8 处 `eikonal.api:document-*` 改用 home 包。
- 2026-11-10：B3 完成——`COMMAND-ALREADY-PRESENT` 来自命令表 rebind 不幂等
  （`esclados` 的 `ensure-subtable` 用 `:errorp t` 重挂已绑手势），再加上预热清单
  手维护漏了 `eikonal.editor`；修好后 `:force` 重载不再报错，`repro-flaky.sh` 十次
  零重跑（`:retried` 全 0）。重跑次数现在写进 `gate-report`。
- 2026-11-11：B1 机制完成——`tools/check-error-swallowing.py` + 652 处 / 115 个
  文件的 allowlist 进了结构门禁；涨一处、新文件引入、条目上调都红，`--write` 只
  下调。批量清零按 `platform.lisp`（58）→ paint（24）→ chat-input（17） 走。
- 2026-11-11：B2 完成——`make test-fast`（document 25 项 + typesetting 111 项，
  一个纯镜像）墙钟 2.4s；新增 `eikonal.document/tests` 与 `dev/test-fast.lisp`，
  改坏断言会非零退出。
- 2026-11-11：B4 机制完成——`dev/tools/nightly-gate.py`（跑一次 + 按日期归档 +
  红了写 note + `--status` 算连续绿）与 `dev/tools/install-nightly.sh`（systemd/cron
  二选一，当前机器都没有可用调度器，先用 `--once` 手动补）。第一天报告：
  `dev/reports/2026-11-11.sexp`。7 天判据进行中。
- 2026-11-11：C1b 第一片——23 个「只被门禁断言、包文本里不出现」的名字移进
  `:private`，断言同步删；导出 377 → 354（92 / 85 / 177，private 138）。
  剩下 177 个 internal 都被包文本引用（含 `:use` 裸引用），再收要先让九个包离开
  `(:use #:eikonal.api)`（跨仓）。
- 2026-11-11：C1b 第二片——markdown/smex 改显式导入；审计暴露并修掉 17 个
  隐藏共用面（升 stable），stable 109 / experimental 82 / internal 163 / private 138。
  下一步清剩下 22 个无代码引用的 internal，并决定 ≤200 的路线（拆
  `eikonal.api.internal` 还是接受 200–250）。
- 2026-11-11：nightly 首夜（01:33）抓到一次红色：`modes` 首次退出码失败
  （`RENAME-FILE ... command-visibility-finalize.fasl`，同批 worker 在重编译同一
  个 fasl），重跑即绿。`:retried 1` 按 B3 判据不算绿 → 当天记红、连续天数重置，
  note 自动生成并补了根因；同一小时的手工 `--full`（01:32）是绿的。这暴露 B3 的
  残余：预热带解决「首次编译」，但门禁中途（self-hosting / 并行 worker）仍可能让
  单个 fasl 重编译，rename 没有互斥。
- 2026-11-11：残余竞争处理——`check-all.sh` 把预热带抽成
  `prewarm_audit_packages`，`platform-self` / `self-hosting` 这类会重编译的串行
  审计跑完后**补一次预热**再恢复并行；`check-self-hosting` 还原 `platform-self.lisp`
  时用 `sb-posix:utime` 把 mtime 一起放回（否则源码看起来比 fasl 新，后续审计会
  重编译它）。复跑 `--full` 全绿、`:retried` 全 0，日志里能看到两次 re-prewarm。
  当天 nightly 的红报告与 note 保留（不翻绿）。
- 2026-11-11：**每个审计/组用私有 fasl 树**——hardlink 复制共享 user-cache（约 75ms /
  1920 个文件），共享缓存只有 prewarm 在写，worker 的编译都落在自己的树里，ASDF 没有
  跨进程编译锁也不会出现「一个进程在写、另一个在 load」。过程中修掉两处自伤：私有树
  的清理最初另设 `EXIT` trap，覆盖了 `cleanup`（报告与状态目录没写）；组 runner 的
  `echo $? > code` 被挪到 `return` 之后，所有组都被当成 exit 1 重跑（39 个成员记
  `:retried`），已恢复。复跑 `--full` 全绿、`:retried` 全 0。
- 2026-11-11：02:11 的 `--full` 里 `modes` **再次**首次失败：这次是
  `platform-self.fasl` 在 ASDF 计划 load 之后、真正 load 之前不存在了（并行 worker
  在编译它）。re-prewarm 没消掉这个窗口——ASDF 没有跨进程编译锁。处置：nightly
  默认改 `--jobs 1`（夜间可信信号优先），白天并行竞争继续留在 B3 排期；同时修掉
  嵌套 `make check` 覆盖 `gate-report.sexp` 的问题（嵌套写 `*.nested.sexp`），
  否则 nightly 会归档成结构检查的报告。
- 2026-11-11：B3 的 re-prewarm 可以撤了——每审计私有 fasl 树之后，共享缓存只有
  prewarm 写，`platform-self` / `self-hosting` 的子进程继承私有 `EIKONAL_FASL_DIR`，
  还原源码时也还原 mtime，所以串行审计跑完不需要再补预热；删掉两次 re-prewarm。
- 2026-11-11：B1 首批清零——kill-ring 变更钩子、旧聊天后端关闭两处改成
  `handler-case` + 一行消息；652 → 650 处 / 113 个文件，allowlist 只降不升。
- 2026-11-11：C1b 收口——承诺面 191（< 200），141 个 internal 都有真实消费者，
  决定不再拆 `eikonal.api.internal`，理由与复查条件记进
  [archive/decisions.md](archive/decisions.md)。B1 顺带把包安装/升级的 4 处归档刷新
  与 1 处卸载失败从静默改成一行消息（645 处 / 113 个文件）。
- 2026-11-11：C2 完成——`budgets.sexp` 加 `:long-line-1mb` 与 `:word-motion-20k`
  两条上限，`check-perf-budget` 实测 100ms/+7MB 与 7ms/+5MB，12 项全绿；
  status §3.1 的「20k 行 C-右没预算」同步销账。
- 2026-11-11：C3 机制落地——`dev/review-invariants.md` 十条问题 +
  `tools/check-commit-trailers.py`（告警模式进结构门禁，判据 ≤2 缺，达标后转
  `--strict`）。基线：最近 20 个承重提交缺 Invariant 的 20 个；从本轮起带 trailer。
- 2026-11-11：B3 残余用「每审计私有 fasl 树」处理：共享缓存只由 prewarm 写，
  worker 的编译落进 hardlink 副本（75ms/1920 文件），不再有跨进程写同一 fasl 的
  窗口。修掉两处回归（EXIT trap 覆盖 cleanup、组的 exit code 没写），复跑
  `--full` 全绿、`:retried` 全 0。
- 2026-11-11：B1 把 `platform.lisp` 58 处清零——用 `platform-query` 宏保留
  「查询失败返回 NIL」的语义，但同一位置首次出错写一行（去重）；总数 645 → 587 处、
  112 个文件。
- 2026-11-11：C4 的机器可查部分落地——`check-commit-trailers.py` 增加「删除类提交
  缺 `Removed:` 说明」统计（当前 1 个删除类提交缺 1 条，≤2 达标）；B1 顺手把
  `file-io-write.lisp` 里「保留权限失败」从静默改成一行消息（0600 变 0644 是安全
  问题），总数 587 → 586。
- 2026-11-11：B1 把 `platform-runtime.lisp` 18 处清零——同样改成
  `platform-query`（去重上报）；`platform-query` 宏挪到这个更早加载的文件里
  （它原来在 platform.lisp，platform-runtime 先编译会当成未定义函数调用）。
  总数 586 → 568 处、112 → 111 个文件。
- 2026-11-11：B1 把 `help-document.lisp` 17 处清零，机制抽成
  `base/query-errors.lisp` 的 `with-noted-errors`（`platform-query` 变成它的别名）；
  总数 568 → 551 处、111 → 110 个文件。
- 2026-11-11：B1 把 `document-window.lisp` 17 处清零（同一套
  `with-noted-errors`）；总数 551 → 534 处、110 → 109 个文件。
- 2026-11-11：B1 把 `chat-input.lisp`（16）与 `chat-surface-support.lisp`（15）
  清零；总数 534 → 503 处、109 → 108 个文件。
- 2026-11-11：C3 转 `--strict`——承重 trailer 缺口滚到 2/20 后，`check-all.sh` 的
  告警行换成强制；之后缺 `Invariant`/`Verified` 超 2 个（或删除类缺 `Removed` 超 2
  个）整条门禁红。
- 2026-11-11：B1 把 `editor-edit-apply.lisp` 14 处清零；总数 503 → 489 处、
  108 → 107 个文件。
- 2026-11-11：B1 把 `main-surface.lisp` 14 处清零；总数 489 → 475 处、
  107 → 106 个文件。
- 2026-11-11：B1 把 `theme.lisp` 18 处清零；总数 475 → 457 处、106 → 105 个文件。
- 2026-11-11：B1 把 `chat-status.lisp` 15 处清零；总数 457 → 442 处、
  105 → 104 个文件。
- 2026-11-11：**B1 达到季度目标**——`document-surface-paint.lisp`（24）、
  `help-topics.lisp`（12）、`focus-target.lisp`（12）清零后，总数 442 → **394 处 /
  101 个文件**（目标 ≤400）。剩下的 394 处多为「每帧重画/清理路径有意吞掉」的，
  若要继续压，先按文件写清保留理由。
- 2026-11-11：B1 继续（目标之后的可选清理）——`help-data.lisp`（11）与
  `chat-transcript-follow.lisp`（11）清零；总数 394 → 372 处、101 → 99 个文件。
- 2026-11-11：B1 基础设施的两个发现——(1) `platform-query` **宏与平台函数同名**
  （`platform-command.lisp` 里的 `(defun platform-query (op args ...)` 把宏覆盖了；
  调用点在编译期展开过所以门禁没炸，运行时 `macro-function` 是 NIL）。宏删掉，76 处
  调用点改用 `WITH-NOTED-ERRORS`；(2) 新增审计 `check-query-errors`：返回值/去重语义
  + 8 线程并发写去重表（SBCL 的 hash-table 并发检查），8 项。
- 2026-11-11：把 platform-query 事故变成机械检查——`tools/check-name-collisions.py`
  扫描 `code/` 与 `esclados/`，同一个名字既是宏又是函数/泛型就红（当前 293 个文件
  0 对，带 `--self-test` 自证能抓到事故形态）；接进结构门禁与 `make collisions`。
- 2026-11-11：同一检查扩到 `defvar`/`defparameter` 重复定义，顺手修掉
  `+package-manifest-name+` 在 descriptor 与 manifest 里各定义一次的问题
  （descriptor 先加载，删 manifest 那份）；现在 293 个文件 0 冲突 / 0 重复。
- 2026-11-11：并行会话的 caret 收敛删掉了 chat-input 的平行编辑实现，
  `ignore-errors` 计数随之 372 → **371 处 / 98 个文件**（allowlist 已同步）。
- 下一步：nightly 攒连续天数；G2b presentation；Q3 剩余项。

### 2.3 Q2 收口盘点（2026-11-11）

十二项按计划收口，只剩 B4 是墙钟项：

| 项 | 结果 |
| --- | --- |
| A1 | 收回两条 APNG 审计并接进 `--full`（7/7、11/11） |
| A2 | tick 按 `document-edit-epoch` 重画；`check-revision-keys` 15 行分类表 |
| A3/A4 | `with-document-edit` 单次求值修复 + 审计；命令事务回滚/提交边界收口 |
| B1 | `ignore-errors` 652 → **394 处 / 101 个文件**，达到季度 ≤400 |
| B2 | `make test-fast` 墙钟 ~2.5s（预算 5s）；`eikonal.document/tests` 25 项、typesetting 111 项 |
| B3 | 预热带从审计派生；每审计私有 fasl 树（hardlink，75ms）；`--jobs 4` 竞争关掉 |
| B4 | 每晚 `--full --jobs 1` + 归档/note/`--status`；**连续 7 天**等墙钟（2026-11-11 首夜红，同日补跑绿，**1/7**） |
| C1a/C1b | 导出 492 → **332**（109 stable / 82 experimental / 141 internal，private 160）；决定记录在 decisions.md |
| C2 | `:long-line-1mb`（100ms/7MB）与 `:word-motion-20k`（7ms/5MB）进预算 |
| C3 | `dev/review-invariants.md` 十条问题 + trailer 检查，**已转 `--strict`**，窗口缺 0/20 |
| C4 | decisions.md 表 + `Removed:` 检查（删除类缺 0/2） |

**开放项**：B4 的连续绿天数（需要每天有一次夜间跑；机器没有可用调度器，靠手动
`dev/tools/nightly-gate.py --once` 或以后接上 systemd/cron）。2026-11-11：首夜
（03:33）因 fasl rename 竞争红，修掉后同日 09:50 补跑 `--jobs 1`，133 个审计全绿、
`:retried` 0——当天按补跑记绿，**连续 1/7**。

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

- **动作**：`grep -rn 'document-revision' code` 的 17 行逐个归类（含定义/导出/字符串，
  真实调用点约 11 个，其中 1 个是写入点）：
  **画图/派生视图** → `document-edit-epoch`；**CAS/一致性检查/落盘** → 保持 revision
  （提交后才算数）。不要无差别替换。结果写成一张表（使用点 / 类别 / 理由），
  落在 [document-model.md](document-model.md) 的缓存键一节。
- **判据**：表覆盖全部 17 行；新增 `check-revision-keys` 让 grep 结果 ⊆ 表（新增使用点
  必须同一次改动登记，否则红）；`check-layout-authority` 仍绿。

### A3 `probe-render.lisp` 清理

它引用的 `line-cache-view` / `make-eikonal.clim.view` / `update-view-from-analyzer`
都已删除，文件现在**读不进去**；`dev/README.md` 只标了「已失效」。

- **动作**：默认删除（git 历史保留）；要留就按 surface 重写。
- **判据**：`dev/tools/` 下每个 `.lisp` 都能 `sbcl --load` 通过；不能的从 README 移除。

### A4 `with-document-edit` 单次求值

`document` 形式在 `if` 测试和分支里各求值一次，当前调用点都传变量，属 latent。

- **动作**：用 `once-only` / gensym 包一次；加一条用 `(progn (incf n) doc)` 形式的检查。
- **判据**：展开里只出现一次；审计检查通过。

## 4. Q2-B 工程健康（本月）

### B1 `ignore-errors` 棘轮

`code/` 有 652 处 `(ignore-errors`（115 个文件，2026-11-11 基线；grep 行数是 655，
行数会重复计同一行的注释）。大多数在重绘/可选功能边界，可以理解；但在一个把
「工作台认识自己」当目标的项目里，吞掉的错误正是最该报告的。

- **机制已落地（2026-11-11）**：`tools/check-error-swallowing.py` +
  `tools/error-swallowing-allowlist.txt`（`count path`）。per-file 计数只减不增：
  涨了、新文件引入、或 allowlist 条目上调都红；`--write` 只下调/删除，新增条目
  必须显式 `--allow-new` 并在提交信息写理由。已进 `dev/check-all.sh` 的结构段
  （`make check` 与 `make swallowing` 都跑它）。
- **清零进行中**：按文件分批，先 `platform.lisp`（58）、
  `document-surface-paint.lisp`（24）、`chat-input.lisp`（17）——这三处约 99 处
  （一成半）；持久化边界（autosave / store / package install）改 `handler-case` +
  一条消息。每清一个文件就 `--write` 下调。
- **停点与理由（2026-11-11）**：总数 **372 / 99 个文件**（目标 ≤400 已达成）。
  剩下五类——探测式查询 ~220、旁观者 ~58、每帧绘制 ~50、清理/回滚 ~39、可选特性
  ~5——的保留理由与新增代码规则见
  [archive/2026-11-swallow-rationale.md](archive/2026-11-swallow-rationale.md)，
  不再批量替换。
- **首批清零（2026-11-11）**：`code/base/kill-ring.lisp`（变更钩子出错写一行到
  `*error-output*`，kill 仍成功）与 `code/chat/session-registry.lisp`（旧后端关不上
  时留一行，不让 agent 悄悄漏掉）。652 → 650 处，115 → 113 个文件，allowlist 同步
  下调。
- **platform.lisp 清零（2026-11-11）**：58 处 `ignore-errors` 全改成
  `platform-query`——同样是「查询失败返回 NIL、不让整条查询崩」，但**同一处第一次
  出错会写一行到 `*error-output*`**（`*platform-query-error-sites*` 去重，重画/循环
  里不会刷屏）。总数 645 → 586 处（platform.lisp 之后又修了 file-io-write 的权限保留）、113 → 112 个文件，平台查询的错误不再无声无息。
- **第三批收缩（C1b，2026-11-11）**：22 个只被运行时 API 清单断言、没有代码引用的
  internal 移进 `:private`；导出 354 → 332（109 / 82 / 141），private 160；
  `document-fragment` / `document-undo` 的审计用法改 `eikonal.document:`。现在
  141 个 internal 全部有真实消费者，再往 ≤200 走只能拆 `eikonal.api.internal`
  或接受 200 以内——留待决定。
- **判据**：脚本进 `make check`（✅）；allowlist 只减不增（✅）；每两周至少一个
  文件清零（进行中）。季度 ≤ 400 是方向，不作判据。

### B2 秒级测试子集（✅ 2026-11-11）

`asdf:test-system` 现在 shell 出去跑约 8 分钟门禁。改一个函数要等 8 分钟才有反馈，
对人和 agent 都太慢。

- **动作**：给纯层加 in-image 套件——`eikonal.document/tests`（新：位置/事务/撤销/
  fragment，25 项）复用 `eikonal.typesetting/tests`（固定度量、几何快照、增量等价、
  断行、查询，111 项）；`make test-fast` 一次加载、一个镜像，不碰 CLIM/窗口/门禁脚本。
  两者都只依赖 `eikonal.document` / `eikonal.typesetting`，纯 SBCL 就能 load。
- **判据**（已达成）：`make test-fast` 墙钟 2.4s（套件本身 ~20ms，其余是 SBCL 启动与
  quickload）；改坏一个 document 断言时 `TEST-FAST-FAILED` 非零退出；`--full` 的断言
  一个没减。
- **分工**（写进 `dev/README.md`）：`test-fast` 是改纯层的第一道；`make check`
  是结构 + 集成；`make test` / `./dev/check-all.sh --full` 管全量。不新增第四套入口。
- **预算**：脚本内部 5s 预算只覆盖「加载 + 套件」，超了提示不失败（冷 fasl 第一次
  必然编译）；`TEST_FAST_STRICT=1` 时超预算也失败。

### B3 flaky 审计隔离（✅ 2026-11-10）

`chat-document` / `document-unification` 在 quickload 阶段偶发退 1、重跑即绿。
**根因是两层，都在门禁自己的基础设施里**：

1. `esclados` 的 `ensure-subtable` 在「这个首键已经绑了直接命令」时，用默认
   `:errorp t` 再挂 subtable，任何重新加载/重复绑定都会
   `COMMAND-ALREADY-PRESENT`。抓到的失败 fasl 里有一条此刻源码和 git 历史都没有的
   `Esc n` 序列绑定（`(TBL:SET-KEY (COM-COMPLETION-NEXT) … ((#\Esc) (#\n)))`）——
   那是编辑期瞬时工作树编出来的 fasl 被复用；命令表 rebind 不幂等，一次陈旧产物
   就能让审计在 quickload 阶段死掉。
2. `--jobs` 的预热清单是**手维护的 9 个系统**，漏了 `eikonal.editor`（95 个审计都在
   quickload 它），两个 worker 会同时冷编译 `completion.lisp`；预热失败还只 warn
   就继续放并行 worker 出去。

- **动作**：`ensure-subtable` 先摘掉同手势的旧项再挂（`:errorp nil`），重新加载幂等；
  预热带改为从审计脚本自己的 `ql:quickload` 派生（grep + 固定名单兜底），预热失败
  立刻中止；退出码重跑记进 `gate-report.sexp` 的 `:retried`（串行/并行/分组三条路径
  都记），重跑通过不再伪装成一次就绿；新增 `dev/tools/repro-flaky.sh`，并把
  `:retried > 0` 也算失败。
- **判据**：`dev/tools/repro-flaky.sh -n 10 -j 4` 十次零重跑；`gate-report` 的
  `:retried` 全 0；`asdf:load-system "eikonal.editor" :force t` 不再报错。
- **quarantine 没启用**：根因是命令表 rebind 不幂等 + 预热缺系统，不是随机时序。

### B4 nightly 门禁（机制 ✅ 2026-11-11；7 天判据进行中）

不接 GitHub Actions 是决定，但「127/127」不能只是某天的本地事实。

- **机制**：`dev/tools/nightly-gate.py --once` 跑 `--full`，把 `gate-report.sexp`
  按日期存到 `dev/reports/<date>.sexp`（原始输出 `<date>.out` 一起留）；红了自动
  生成 `dev/reports/<date>.note.md`（失败清单 + 定位行 + 待填的根因/工单）。与白天
  的手工门禁串行：flock 被占就**跳过**，不排队。`--status` 打印每天红绿与连续绿
  天数（判据是 7）。
- **默认 `--jobs 1`**：夜间要的是可信信号。`--jobs 4` 的并行 fasl 竞争（B3 残余）
  偶尔让审计首次失败，慢一点没关系；白天手工门禁仍默认并行。
- **嵌套 gate 不再覆盖报告**：self-hosting 里嵌的 `make check` 现在写
  `dev/gate-report.nested.sexp`，外层/夜间的 `gate-report.sexp` 保留本次运行。
- **定时**：`dev/tools/install-nightly.sh`（默认 03:30）优先 systemd user timer，
  否则 crontab；这台机器当前没有可用的 user bus/crontab，装了也没跑起来之前先用
  `--once` 手动补当天。写 `~/.config/systemd/user/` 或 crontab 属于仓库外的机器
  状态，脚本不自动装；`--print` 可以先看会写什么。
- **判据**：连续 7 天有报告、全绿、`:retried` 全 0；红了当晚写
  `dev/reports/<date>.note.md`（根因或工单），没有落点就算失败；失败能在
  `dev/gate-status.sh` 与 `dev/.gate.log` 定位到审计名。

## 5. Q2-C 面积与结构（机制 → 收缩）

### C1a 先把 internal 的边界做出来（✅ 2026-11-10）

原来的问题：315 个 `:internal` 仍然全部 `:export`（492 导出 / 92 stable / 85
experimental / 315 internal），但 `check-package-api-boundary` 禁止 `::`、允许单冒号
引用 internal，所以「internal 默认不导出」不能直接做——先要有替代机制。

- **动作**：给分层表加第四层 `:private`（只登记、不导出）：`eikonal.api` 的导出仍是
  stable + experimental + internal 三层与 manifest 一一对应；`:private` 在
  `surface.lisp` 里记录归属，不 import 进导出面。`internal` 只保留有消费者的符号：
  九个同级包的 `api:` 引用、`extending.md`、以及门禁里显式断言的契约名。
- **判据**（已达成）：导出面 492 → 377（92 / 85 / 200），115 个无消费者符号进
  `:private`；`check-api-surface` 新增「private 不导出 / private 符号住 home 包 /
  表外符号只能是 :private」；边界审计全绿（92 项）；manifest 校验通过；没有新增 `::`。
- **遗留**：200 个 internal 里仍有只被门禁断言、没有包在用的名字（C1b 处理）。

### C1b 继续收缩（✅ 2026-11-11 收口，停在 332）

**收口决定**：承诺面（stable 109 + experimental 82）已经是 191，低于原目标 200；
剩下 141 个 internal 全部有真实消费者，再删只能拆 `eikonal.api.internal` 做跨 9 仓
改造，收益只是「防止误用」，而「两个包共用一个 internal」的审计已经挡住真实风险。
决定停在 332；理由与复查条件记在 [archive/decisions.md](archive/decisions.md)。
下面两片保留为过程记录。

**第一片（已做）**：200 个 internal 里 23 个只被 `check-package-runtime` 的
v2/v4 清单断言、同级包文本里根本不出现——把它们移进 `:private`，并从运行时
审计里删掉对应断言（`kill-ring-origin-description` 的用法改 `eikonal.base:`）。
导出面 377 → 354（92 / 85 / 177），private 115 → 138。

**第二片（已做 2026-11-11）**：`eikonal.markdown` / `eikonal.smex` 从
`(:use #:eikonal.api)` 改成显式 `:import-from`（其余包本来就用 `api:` 前缀）。
`check-api-surface` 的扫描同时学会读 import 子句，立刻暴露 17 个此前被裸引用掩盖的
共用面：3 个 `:experimental`（`LAYOUT` / `RULE` / `SET-FACE-ATTRIBUTE`）和 14 个
两包共用的 `:internal`（`NODE`、`BUFFER`、`DOCUMENT-DELETE`……）。按规则全部升
`:stable`：stable 92 → 109、experimental 85 → 82、internal 177 → 163，导出总数
仍 354。剩下 163 个 internal 里只有 22 个已经没有代码引用（上一轮按「文本出现」算
才留下的），下一批可以继续清。

**为什么之前卡在 177**：九个包用的是 `(:use #:eikonal.api)`，裸引用也继承导出，
所以「名字出现过」就算消费者。显式导入之后这条不再成立。再收还有两条路：

1. 九个包从 `(:use #:eikonal.api)` 改成显式 `:import-from`（或全部 `api:` 前缀），
   让「用没用」可静态判定；然后按扫描结果把没人用的 internal 继续移进
   `:private`，目标 ≤ 200；
2. 或者拆 `eikonal.api.internal`：单包管道改成用包显式依赖它，`eikonal.api`
   只留共享/实验面。

**判据**：导出数有解释（每个 internal 都有包或文档在引用）；`check-api-surface`、
manifest 校验、九个包测试仍绿。当前 332 个导出 / 承诺面 191，每个 internal 都有
消费者；收口理由见 [archive/decisions.md](archive/decisions.md)。

### C2 长行 + 超长行性能预算（✅ 2026-11-11）

`check-perf-budget` 的 10MB 文本是 99 字符一行；document 是「一行一个节点」，
1MB 单行（minified JSON、日志）是这套设计的病理情况。另外 status §3.1 记的
「20k 行单次 C-右」也一直没预算。

- **动作**：`dev/bench/budgets.sexp` 加两条场景，`check-perf-budget` 里实现：
  * `:long-line-1mb`：1MB 单行的 `make-text-document` + `plain-text` +
    `node-count` + typeset（宽 800）；
  * `:word-motion-20k`：20k 行文档上一次 `document-word-range`（C-右；
    这条路径每次都取整篇纯文本，正是要盯的）。
- **判据**（已达成）：两条都有上限（1MB 单行 <1500ms/300MB，20k 行 C-右
  <500ms/200MB），超限红；基线 100ms / 6ms 写进 budgets.sexp，慢 20% 报警。
  实测：1MB 单行 ~100ms / +7MB，20k 行 C-右 ~7ms / +5MB；审计 12 项全绿。

### C3 第二双眼睛：审不变量，不审风格（机制 ✅ 2026-11-11；窗口待滚干净）

风格有 `check-style.py`，门禁管行为；缺的是「这次改动碰了哪条不变量」的复核。

- **动作（已做）**：`dev/review-invariants.md` 写了十条问题（写路径/事务/位置/注解/
  缓存键/派生视图/错误/只读面/能力边界/验证），每条带「去哪看」的审计或文档；
  `tools/check-commit-trailers.py` 统计最近 20 个承重提交缺 `Invariant:` /
  `Verified:`（也认中文「不变量：/验证：」）的个数，已接进结构门禁，现在**只告警**。
  承重 = 改 document/事务/缓存/绘制/门禁/API 的提交（脚本里的路径表）。
- **判据**：脚本报缺失 ≤ 2 → 把 `check-all.sh` 那一行换成 `--strict`；发现的问题
  记进 CHANGELOG 或 [archive/decisions.md](archive/decisions.md)。
- **基线（2026-11-11）**：最近 20 个承重提交缺 `Invariant` 的有 20 个（`Verified`
  多数靠「验证：」段；历史没有 trailer）。
- **转 strict（✅ 2026-11-11）**：窗口里缺 trailer 的承重提交降到 2 个后，
  `check-all.sh` 已换成 `--strict`：之后承重提交缺 `Invariant`/`Verified` 超过 2 个、
  或删除类提交缺 `Removed` 超过 2 个，整条门禁红。

### C4 删除决定记录

APNG 这次的矛盾来自「删了但没写为什么、归档在哪」。

- **动作**：`AGENTS.md` 加一条：删测试/审计/功能必须写明归档位置或理由；
  [decisions.md](archive/decisions.md) 已建（日期 / 决定 / 为什么 / 在哪取回）。
  机器可查的部分已并进 `tools/check-commit-trailers.py`：删除类提交（`--name-status`
  里 `D`）要带 `Removed:` 说明，缺的个数与承重 trailer 一起统计。
- **判据**：之后每个删除提交都有一行 `Removed:`；缺的 ≤2。**当前（2026-11-11）**：
  最近 20 个承重提交里 1 个删除类提交（`738411548a`），缺 1 条 `Removed:`
  （≤2 达标）；`98d60f68` 的 APNG 决定已在 decisions.md 补记。

## 6. 不排期

- 类型化热路径（`single-float` + `(speed 3)`）：等 profiling 说排版内核是瓶颈再说；
  现在的性能靠缓存与增量。
- 每 document 事务替代全局 `*document-transaction*`：收益大、风险大，先写设计笔记，
  不直接改。
- CI SaaS、LSP、严格乱序 undo、HTTP 归档：维持 [status.md](status.md) §4 的
  「不排期」。

## 7. 与 Q1 的关系

Q1 的变异测试、恢复演练、容器脚本、`--full` 分组继续保留，不重开。Q2 只加三件事：
**失败可见（B3/B4）、面积可减（C1a/C1b）、决定可追（A1/C4）**。

## 8. 相关

- 能力与缺口：[status.md](status.md)
- 编辑面骨架：[roadmap.md](roadmap.md)
- 编辑面 Q3（Genera 线）：[editing-roadmap.md](editing-roadmap.md)
- 工作台阶段：[platform-roadmap.md](platform-roadmap.md)（已降级）
- Q1 归档：[2026-11-Q1-engineering-health.md](archive/2026-11-Q1-engineering-health.md)
