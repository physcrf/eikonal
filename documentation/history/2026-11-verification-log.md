# 2026-11 逐日验证记录

> 状态：archive；2026-11-10 从 [status.md](../status.md) §1 拆出，保留原文。
> 只回答「当时跑过什么、数字是多少、有没有已知红」；当前状态与能力矩阵见
> [status.md](../status.md)，更早（2026-11-01 前）的记录在
> [2026-11-history-logs.tar.gz](2026-11-history-logs.tar.gz)。
> 这里不再追加：新的验证结果写回 status.md §1 的「当前」段。

2026-11-10（分组默认）：`--full` 默认按 `dev/audits/groups.sexp` 分组
（document-core 14、typesetting 4、chat-model 6、editor-core 15，共 39 个）；
每组先用 `--no-grouped` 对拍，逐项 checks 一致、0 失败。全量 `--full`
**127/127 CHECK-ALL-OK**，18:49:03→19:03:56（**14m53s**）；同一工作区逐审计
基线 16m26s（17:03:39→17:20:05）。`--no-grouped` 保留。

2026-11-10（预加载 core，否定）：把 `eikonal.editor` 闭包装进 SBCL core
（`_eikonal-fasl/audit.core`，77MB），审计用 `sbcl --core` 启动，想省掉每个审计
约 4s 的 quickload。实测全量跑到 113/127 只快 **8s**（12m45 vs 12m53）；且
`markdown-surface` 等会开 CLIM/SDL 端口的审计在 `SDL2::ADD-USER-DATA` 里
memory fault —— SDL2 的 C 侧状态不能跨 `save-lisp-and-die` 复用（init 过的
mutex/队列指针在重启后失效）。已回退，`--full` 仍按 groups.sexp 分组。
下一步若继续深层，只剩**并行分片**（每片独立 state dir、GUI 串行、fasl 只读）。

2026-11-10（并行审计，`--full` 默认 `--jobs 4`）：组仍串行，其余单审计最多 4 路；
并行前预热审计用到的包，`self-hosting` / perf / `agent-eval` / `platform-self`
等先排干队列再串行。实测 **127/127 CHECK-ALL-OK**，21:01:49→21:09:47
（**7m58s**，热缓存，**0 次重跑**），比分组串行的 14m53s 快 6m55s；
逐项 checks 与串行基线一致。`--jobs 1` / `EIKONAL_AUDIT_JOBS=1` 关掉并行。

2026-11-02 目标 A（document 契约）：新增 [document-contract.md](../document-contract.md)
与 `check-document-write-paths` / `check-annotation-authority` / `check-layout-authority`；
P0–P4 收口，Cluffer undo 引擎与 `code/base/undo.lisp` 已删，`check-undo` 改为
document 事务。`./dev/check-all.sh --full` exit 0（`check-extended-command-fallback`
首次抖动、重跑通过）。
2026-11-04：xref 扩到 11 个同级 checkout（`check-xref` 16 项）、聊天流式正文改成
50ms 核对 / 60ms 限流（`check-chat-surface` 93 项、`check-chat-document` 53 项）；
`./dev/check-all.sh` 与 `--only 'xref*'`、`--only 'platform-write'` 均 `CHECK-ALL-OK`。
2026-11-04（Q1 第一批）：新增六个审计（`check-document-properties` /
`check-edit-fuzz` / `check-soft-wrap` / `check-chat-replay` / `check-perf-budget` /
`check-versions`），风格结构类与文档链接接进门禁；`dev/mutation-check.sh` 20 颗种子
**20/20 变红**（报告 `dev/audits/mutation-report.md`）；`./dev/check-all.sh --full`
（112 个审计）**CHECK-ALL-OK**。
2026-11-05（Q1 收口）：变异种子加到 **30/30 全红**，`--full` \*\*113 个审计
CHECK-ALL-OK\*\*；新增恢复演练、容器脚本与 `tools/check-doc-links.py`，细节见
[Q1](../archive/2026-11-Q1-engineering-health.md)。
2026-11-05（Q1 之后）：位置语义收口（`LINE-BREAK` 行尾、行/列换算走 adapter、末尾
`DOCUMENT-END-POSITION`）与自动保存（[autosave.md](../autosave.md)）；
`check-document-surface` 106 项、`check-main-surface` 93 项、`check-chat-input` 45 项；
`./dev/check-all.sh` **CHECK-ALL-OK**。
2026-11-06（UD1/WB1 收口）：13 个相关审计全绿（`=== CHECK-ALL-OK ===`，命令见
`dev/.gate.log` 的 gate start 行）：`word-motion` 101、`document-unification` 37、
`block-edit-fuzz` 109、`tree-editing` 29、`document-paths` 44、`markdown-surface` 22、
`document-write-paths` 20。全量 `--full` 仍以 `dev/.gate.log` 为准。
2026-11-06（W1，Cut 3a 第一片）：`--changed` 选择器落地；只改文档 10s / 0 审计，
`code/document/` 4 条 26s；回落 `--full` 的 124 个审计 10m09s 跑完，唯一失败是
`visual-baseline` 的 12 张 heading/emphasis（当时待重建；同日已重建，见下条）。
2026-11-06（视觉基线重建）：`VISUAL_UPDATE=1` 重建 30 张里的 12 张 heading/emphasis。
逐像素对比旧/新：差异只落在行内代码 chip 的矩形内（灰底仍在，只是内缩/圆角；墨色
像素数不变），其余 18 张逐字节相同。`check-visual-baseline` 31 项全过；同一轮的
`--full` 124 个审计 **CHECK-ALL-OK**（9m38s）。
2026-11-06（W2，Cut 1d 出口）：树文档 IME/搜索补测与修复；`check-document-surface`
108 → **125 项**；`main-surface` 93、`word-motion` 101、`tree-editing` 29、
`block-edit-fuzz` 109、`markdown-surface` 22、`document-paths` 44 全绿；全量 `--full` 124 个审计 **CHECK-ALL-OK**（12m32s）。
2026-11-06（W3 slice 1，Cut 2）：命令边界产出 `COMMAND-OUTCOME`；`EXECUTE-COMMAND`
与键盘共用同一条 `execute-frame-command`；`platform-call-command` 失败抛
`COMMAND-FAILED`（条件带 outcome）；esclados 的 `:around` 透传命令返回值。
`check-command-outcome` 13 项；`--full` 125 个审计 **CHECK-ALL-OK**（13m33s）。
2026-11-06（W3 slice 2a）：恢复选择器（迷你缓冲列 `:recoveries`、选中即
`invoke-restart`）与 `:recovery` 重调；只读 `:allow-once` 与保存冲突
`:overwrite`/`:save-as`/`:cancel` 两条 restart 落地；`check-restarts` 10 项；
`--full` 126 个审计 **CHECK-ALL-OK**（见 `dev/.gate.log`）。
2026-11-06（W3 slice 2b，Cut 2 收口）：5 条 restart 齐了——坏页面 `:open-source`
（纯文本只读打开源码）、包加载 `:skip`（标失败、启动继续）、损坏快照 `:discard`；
`check-restarts` 17 项；`--full` 126 个审计 **CHECK-ALL-OK**（13m37s）。
2026-11-07（Cut 3b 分组 runner）：\`./dev/check-all.sh --grouped --only
'document-_,annotation-_,layout-_,tree-_,block-edit-fuzz'\` 选中 22 个审计，16 个
document 审计走一个镜像（`dev/audits/groups.sexp` 的 `document-core`），其余单跑；
**CHECK-ALL-OK**，1m32s，`dev/gate-report.sexp` 里逐审计有 `checks/failures`。
`--full` 的默认行为不变（分组是 opt-in）。
2026-11-07（Cut 5 指标收口）：`./dev/check-all.sh --full` **127/127 CHECK-ALL-OK**
（22:18，含上一条修掉的两个跨仓漂移审计与 chat 并发压测）；harness
`./run-tests.sh` **167/167**。发布（版本号/tag/CHANGELOG）另行决定。
2026-11-07（个人工作室口径）：定位文档与 `eikonal.api` 共享面收缩（`stable`
200 → 92，`internal` 316，导出 493）；`check-api-surface` 31 项全过；
`./dev/check-all.sh --full` **127/127 CHECK-ALL-OK**（23:38，14m02s）。
九个包与运行时 API 13 未改。
2026-11-07（文档对齐）：定位、API 分层与包边界口径统一；`make check`
**CHECK-ALL-OK**（07:59）。
2026-11-08（markdown 边界收口）：`eikonal.markdown` 改用 `eikonal.api:`，补
`mode-word-boundary-kind` / `open-document-session` 到 `:internal`；导出 495 /
internal 318；`check-package-api-boundary` **97/97** 通过；`make packages`
**EXIT 0**（08:17）；`make check` **CHECK-ALL-OK**（08:18）。
2026-11-07（P2 三项）：**上游**冻结为 `dsh-0.2.2-alpha.2-351`，Lisp 树是唯一真源
（harness `docs/upstream-strategy.md`）；**包 API** 实测 168 包 6,025 个导出、生产
跨包内部引用 1 处（属性键）、测试 126 处进棘轮，不做 `-internal` 拆分
（`docs/package-api.md` + `check-package-internals.py` 已进阶段守卫）；
**并发**契约成文（`docs/concurrency-contract.md`），chat 侧 8×50 压测与落盘脏标记
加锁落地。
2026-11-07（Cut 5 指标）：harness `./run-tests.sh` **167/167**（\`TESTS-SUMMARY
selected=167 passed=167 failed=0`）。第一次跑选了 167 个但含第三方 `serapeum/tests\`：
`.scratch-home/.quicklisp` 是整棵 quicklisp 树的 symlink，`**/*.asd` 扫描把发行版
也扫了进来。改成 stub `setup.lisp` + 枚举跳过点目录后，选中的正好是本仓 167 个
`/tests` system。
2026-11-07（Cut 4 收口 + 全量回归）：`--full` 127 个审计里 125 个绿；两个红是
跨仓漂移——harness 的 `view` 已返回 `tool-view` 结构，`action-space` / `agent-eval`
还在 `(getf … :visible)`。改用 `tool-view-visible` 后
`--only 'action-space,agent-eval'` **CHECK-ALL-OK**（action-space 195 项、agent-eval
20 个任务全过）。同一轮的 `--only 'chat-*'` 28 个审计也全绿。
2026-11-07（跨仓收口）：harness 的 RETIRE 清零（168 生产系统 = 162 核心 + 6 宿主）；
`dev/check-workspace` 移除已删除的 subagent 测试系统后 8 项全过；本仓代码未改，
只同步了审计名单与文档计数。
更早的验证记录（2026-11-01 及以前）见
[2026-11-history-logs.tar.gz](2026-11-history-logs.tar.gz)；这里只保留最近一次。
