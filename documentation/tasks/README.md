# 任务与并行窗口

> 状态：current；最后核对：2026-11-08（0.3.1 已发布；EV1 / Q1 / UD1 / WB1 均已归档；
> W0/W1/W2/W3 完成（路线收口、Cut 3a 第一片、树 surface 出口、Cut 2 命令结果），
> W4（命令交接的 accessor / 重绘断言）已完成（2026-11-08）；LP1（harness 深层 Lisp 化）
> 已完成（2026-11-08，object-first 收口，见 §1）；DS1（单一存储，目标 D）为
> design，2026-11-08 新建，见 §1。
> LM1 地基最后一公里与 CH1 聊天输入框/焦点地基均已完成并归档，见
> [../archive/](../archive/README.md)；缺口以 [../status.md](../status.md) §3 为准，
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

## 1. 当前任务（待开工/进行中）

队列只放「下一步能开工」的窗口；阶段与判据归
[../platform-roadmap.md](../platform-roadmap.md)（原平台路线，已降级为个人排序），
缺口归 [../status.md](../status.md) §3。
W0（路线收口：P2 判据、本队列）已于 2026-11-06 随文档更新完成，不单独立
任务文件；L3 前提已随个人工作室口径取消（2026-11-07）。

| 序号 | 窗口 | 状态 | 出口判据 | 文件所有权 |
| --- | --- | --- | --- | --- |
| W1 | Cut 3a 第一片：`gate-report.sexp` + 10 条 `manifest.sexp` + `--changed` | completed（2026-11-06） | 只改文档的 diff 跑 0 个审计且 <30s；改 `code/document/` 命中 3–5 条；`--full` 行为不变 | `dev/check-all.sh`、`dev/audits/manifest.sexp`、`dev/gate-report.sexp`、`dev/audits/check-audit-contract.lisp` |
| W2 | Cut 1d：树 surface 出口（line view 只读） | completed（2026-11-06） | 树文档 IME 提交只改被碰 span；搜索偏移 ↔ 路径位置往返；line view 只读丢弃提交；相关审计全绿 | `dev/audits/check-document-surface.lisp`、`code/gui/clim-esa/isearch.lisp`、`code/gui/clim-esa/document-surface-motion.lisp`、`dev/audits/check-main-surface.lisp` |
| W3 | Cut 2：`execute-command` + `command-outcome` + 5 条 restart | completed（2026-11-06；tag `cut-2`） | 键盘/agent/脚本走同一条路径；5 条失败可恢复；新增 `check-restarts` | `code/gui/clim-esa/command-outcome.lisp`、`gui-commands.lisp`、`editor-tools.lisp`、`platform-command.lisp`、`dev/audits/` |
| W4 | 命令交接：`editor-call-on-frame` 的 frame accessor 与 minibuffer 重绘断言 | completed（2026-11-08） | 真实 frame 上 reads/edits/commands 的交可观测（`check-command-contract` 147 项）；`restarts` 连跑 5/5；`COM-EDITOR-CALL-COMMAND` 与 `pending-editor-command` 已删 | `code/gui/clim-esa/editor-tools.lisp`、`gui-commands.lisp`、`dev/audits/check-command-contract.lisp`、`check-restarts.lisp` |
| LP1 | harness 深层 Lisp 化：去双表示、restart 策略接口、协议取代回调表、值类型、拆 god files | completed（2026-11-08；object-first 收口，值类型明确不做） | session reader 默认对象、生产 restart 6 条、`event-message` 协议、`core/tools` 2,882→732；全量 166/167（唯一红为 fs-sandbox 环境项） | 见任务文件 §4；只改 `../eikonal.harness/`，不碰 eikonal 的 CLIM/GUI |
| DS1 | 单一存储（目标 D）：去掉 cluffer，document 成为唯一存储；行级节点 + 一条光标/事务/布局路径 | design（2026-11-08） | 见 [DS1-single-storage.md](DS1-single-storage.md) §11：G0 决策修订 → G1 conformance+基准 → G2 127 审计全绿 → G3 删 cluffer；100k 行 ≤1.5× 基线 | 见任务文件 §10；P0 只动 documentation/ 与 dev/bench/ |

W1 结果（2026-11-06）：只改文档的 `--changed` 10s / 0 审计；改 `code/document/` 命中
4 条、26s；真实工作区（`dev/` 有未映射改动）打印未映射文件后回落 `--full`，
124 个审计 10m09s 跑完，唯一失败是已知的 `visual-baseline` 12 张 heading/emphasis
（当天已重建，现 `--full` 全绿；见 [../status.md](../status.md) §1），与 W1 无关。
每次运行的 `name/status/exit/duration/checks/failures` 落在
`dev/gate-report.sexp`（gitignore）。
剩余：选择器自身没有专门审计；`manifest.sexp` 与门禁脚本的改动仍回落 `--full`。

W2 结果（2026-11-06）：1d 的结构部分（line view = 同一块 surface 换只读 session）在
T8b-2a 已落地，这一窗补的是出口判据。`check-document-surface` 108 → **125 项**：树文档
IME（preedit 不进 document、提交走 tree session、段落/代码块/表格只重写被碰 span、
撤销逐字节回原文、line view 丢弃提交）与搜索（偏移 ↔ 路径往返、块内命中）各一组。
代码侧把 `ISEARCH-DOCUMENT-POSITION` 并进 `DOCUMENT-SURFACE-POSITION-FROM-FLAT`
（按路径递归走块；`ISEARCH.LISP` 也因此回到 813 行 ratchet 以内），
`DOCUMENT-SURFACE-FLAT-POSITION` 改为按路径累加同块前面的兄弟；
`main-surface` 93 项、`word-motion` 101 项、`tree-editing` 29 项、`block-edit-fuzz` 109 项、
`markdown-surface` 22 项、`document-paths` 44 项全绿；全量 `--full` 124 个审计
**CHECK-ALL-OK**（12m32s）。遗留：真实窗口的 IME 手工回归仍
在人这边（离屏审计只覆盖合成事件）。

W3 结果（slice 1，2026-11-06）：命令边界产出 `COMMAND-OUTCOME`
（`:status/:value/:code/:message/:recoveries/:undo-group`），`EXECUTE-COMMAND` 与键盘
共用同一个 `execute-frame-command`；agent 的 `platform-call-command` 成功返回
`:status/:value`，命令体失败改抛 `COMMAND-FAILED`（条件带完整 outcome）。命令返回值
不再被 esclados 的 `:around` 吞掉。新审计 `check-command-outcome` 13 项；`--full`
125 个审计 **CHECK-ALL-OK**（13m33s）。剩余：5 条 restart（保存冲突/
只读/坏页面/包加载失败/autosave 恢复）、工具结果透出 `:recoveries`、删帧交接包装。

W3 结果（slice 2a，2026-11-06）：恢复选择器（`*COMMAND-RESTART-CHOOSER*`）与
`:recovery` 重调落地——人机交互时迷你缓冲列出 `:recoveries` 并 `invoke-restart`，
agent 先拿 `:recoveries` 再带名字重调。两条真实 restart：只读 `:allow-once`、
保存冲突 `:overwrite`/`:save-as`/`:cancel`。`check-restarts` 10 项；`--full`
126 个审计 **CHECK-ALL-OK**（见 `dev/.gate.log`）。

W3 结果（slice 2b，2026-11-06）：5 条 restart 全部落地——只读 `:allow-once`、保存冲突
`:overwrite`/`:save-as`/`:cancel`、坏页面 `:open-source`（纯文本只读逃生口）、包加载
`:skip`（包标失败、启动继续）、损坏快照 `:discard`。`check-restarts` 17 项；全量
`--full` 126 个审计 **CHECK-ALL-OK**（13m37s）。剩余：真实窗口里交互式选择器的
验收由人做。

W4 缘起（2026-11-07）：复核「删 frame 交接包装」时发现 `editor-call-on-frame` 里写的
`eikonal.clim::frame-process` 是未定义符号（真源在 `eikonal.clim.internals`），
所以 reads/edits/commands 的交接一直走直接调用；改正 accessor 后命令确实回到 frame
线程，但 `check-restarts` 连续跑会触发 CLIM minibuffer 的 `ADD-OUTPUT-RECORD`
断言（两次复现），故本 Cut 不删包装，登记为 W4。

W4 结果（2026-11-08）：accessor 改对后还发现第二层——`frame-state :enabled` 早于
process 槽绑定，审计只看 state 就会在 NIL process 窗口里直接调用（门禁绿、交接没发生）。
现在 `%FRAME-PROCESS-OR-WAIT` 等 process 出现，审计也等它；命令/读/编辑统一骑
`COM-EDITOR-BRIDGE-READ`，`COM-EDITOR-CALL-COMMAND`、`PENDING-EDITOR-COMMAND` 与
frame 槽已删。`check-command-contract` 147 项、`check-restarts` 连跑 5/5、三审计连跑
3/3 全绿；2026-11-07 的 minibuffer 断言本轮未复现。全量 `--full` 126/127，唯一红是
harness 窗口拆文件时的瞬时缺文件，10:00 单跑已绿；真实窗口验收见
[W4-command-handoff.md](W4-command-handoff.md) §5 的遗留。

W1 先做的理由：它只动 `dev/`，失败不伤编辑器，且把全量的 15–25 分钟压成秒级，
是 W2/W3 的公共成本项。W2 已按“当周摩擦”先开（树文档 IME/搜索是期末真实风险）；
W3 已收口（tag `cut-2`）。P3（LSP / 第三方生态 / API 冻结）已取消；出现第二个
用户时再按 [../architecture.md](../architecture.md) §1.0 重新评估。

### 1.1 窗口规则

- 一次只开一个改 `document-position` 的窗口（UD1 Stage 1 已归档，约束留给后续路径改动）。
- 每个窗口只改自己拥有的文件，只 `git add` 自己改的文件，禁止 `git add -A`。
- agent 门禁绿后直接提交，不等人看 diff；验收靠人试用窗口（见
  [../platform-roadmap.md](../platform-roadmap.md) §P4）。
- 完成的任务移进 [../archive/](../archive/README.md)，更新归档索引，再从
  [../README.md](../README.md) 的「已归档」表里删掉。

## 2. 已归档（只读引用）

| 文档 | 内容 | 状态 |
| --- | --- | --- |
| [2026-11-UD1-unified-document.md](../archive/2026-11-UD1-unified-document.md) | 统一 document 与可编辑块：`.md`/`.eikon` 同一套模型、路径位置、源保真 codec；可编辑代码块/表格 | 已完成（2026-11-05） |
| [2026-11-WB1-word-boundary.md](../archive/2026-11-WB1-word-boundary.md) | 词边界统一：C-左/右、`M-d`/`M-BS`/`M-@` 共用 `next-word-boundary`；buffer/document 两个适配器；默认 Unicode，中文分词可选 | 已完成（core，2026-11-05）；分词器包外置 |
| [2026-11-EV1-eval-harder.md](../archive/2026-11-EV1-eval-harder.md) | Tier B 评测集加难（P2 判据的最后一格）：hard 12 任务 × 3 = 36/36 仍饱和；五次换题型都没区分度，结论见 §1.8 | 已收口（判据未满足） |
| [2026-11-Q1-engineering-health.md](../archive/2026-11-Q1-engineering-health.md) | 工程健康度：变异自检、属性测试/fuzz、冷启动与恢复、两条架构缝、文档漂移。A1–A7、B1–B7、C1/C2、D1–D4 全部落地；只剩效果判据要等两个版本回看 | 已完成（2026-11-05） |
| [2026-11-Q1-A1-audit-inventory.md](../archive/2026-11-Q1-A1-audit-inventory.md) | Q1-A1 产出：20 个审计盘点 + 12 个升级候选 | 只读 |
| [2026-11-Q1-B6-inventory.md](../archive/2026-11-Q1-B6-inventory.md) | Q1-B6 产出：16 个无消费者/低消费者候选与删除风险 | 只读 |
| [2026-11-Q1-B7-drill.md](../archive/2026-11-Q1-B7-drill.md) | Q1-B7 产出：按只读文档写最小包的冷启动演练与卡点 | 只读 |

归档文档只读；引用结论时以原文的「结果」一节为准，事实以
[../status.md](../status.md) 为准。

## 3. 归档

已完成任务统一在 [../archive/](../archive/README.md)；2026-11 之前的任务文档打包在
`../archive/2026-11-archive-docs.tar.gz`（解包后文件名不变）。
