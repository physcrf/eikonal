# 任务与并行窗口

> 状态：current；最后核对：2026-12-14。当前验证方式与启动时长以
> [../status.md](../status.md) 与 `make test` 的输出为准；本文件只维护窗口与规则，
> 不复制任务结果、检查数或实现细节，避免两处漂移。
> 已完成并归档：2026-11 及更早的 batch1–batch5；2026-12-04 的 B/C/E/F/G/H/I 与 B5
> 审计在 [batch2](../archive/2026-12-archive-batch2.tar.gz)；2026-12-07 的
> A/K/L/N/O/Q/R/S/T/U 在 [batch3](../archive/2026-12-archive-batch3.tar.gz)；
> 2026-12-08 的 22+6 份在 [batch4](../archive/2026-12-archive-batch4.tar.gz)；
> 2026-12-09 的 CG1/EX5 与 CG2 在 batch5/batch6；2026-12-10 的
> SK1/CM3/PF1.7、PA1/CG4 在 batch7/batch8；2026-12-12 的 EM1/EM2/EM3 与
> FM1/FM2/FM3/DC1 等 15 份在 batch9/batch10；2026-12-13 的 CG6/FM4/UC1 在
> [batch11](../archive/2026-12-archive-batch11.tar.gz)、UC2 在
> [batch12](../archive/2026-12-archive-batch12.tar.gz)、BL1 在
> [batch13](../archive/2026-12-archive-batch13.tar.gz)、2026-12 收敛路线图在
> [batch14](../archive/2026-12-archive-batch14.tar.gz)。每份的当时目标、证据与
> 现行替代见 [../archive/README.md](../archive/README.md)。
> AM1 动作空间模式的跨仓文档在
> [`eikonal.harness/docs/history/2026-12-harness-history.tar.gz`](../../../eikonal.harness/docs/history/2026-12-harness-history.tar.gz)
> （`action-space-modes-plan.md`）。

## 0. 任务状态与规则

状态词汇：

- **design**：规划完成，未开工；文件可以引用，不要当成已实现。
- **in-progress**：已开窗口、有未提交改动；同一时间只让一个窗口改它。
- **completed**：工作项完成，等效果判据或归档；不再开新窗口。
- **output**：某任务的产出文档；只读引用，不单独开窗口。
- **dropped**：取消留档；文件保留作历史证据，不再开窗口（EM4）。

新建/执行：

1. 挑一个**不依赖其他窗口**的条目，在本目录建 `<任务号>-<短名>.md`，并在 §1 队列
   里登记。
2. 把任务文件全文给窗口（或让它先读文件），并要求它：
   - 只改「你拥有的文件」；
   - 只 `git add` 自己改的文件，禁止 `git add -A`；
   - 完成后在文件末尾的 **结果** 一节写清改了哪些文件、跑过哪些命令、数字与遗留。
3. 拿不准就把问题写进结果的「阻塞」，不要动共享文件。
4. 任务完成后：把文件移进 [../archive/](../archive/README.md)，更新归档索引，再从
   §1 队列与 [../README.md](../README.md) 的当前任务段里移除；较大的批次追加到对应的
   `.tar.gz`。

## 1. 任务队列与最近任务

**in-progress：[LP1.3](2026-12-14-LP1-incremental-transcript-layout.md) 排版层首帧**
（2026-12-14 开窗）。首帧拆分探针已落：434ms = 投影 1 + 冷排版 78 + 擦除 137 +
录制 35 + 回放 161；排版只占 ~18%，p95 的下一步是记录/回放分块，然后才轮到
「首帧只排/只录可见尾部」。数字与切片见任务页 §6「首帧四段拆分」。

BL1（自开发闭环的脊梁）四片 BL1.1–BL1.4 已完成并活镜像验收，
2026-12-14 归档 [batch13](../archive/2026-12-archive-batch13.tar.gz)。

**completed：[LP1.0 / LP1.1](2026-12-14-LP1-incremental-transcript-layout.md)
转录区投影增量化**（2026-12-14）。LP1.0 先拆：2000 条消息上 items 0ms / flat 走查
1–2ms / sync 0–1ms / 版面 0–1ms，89ms 其实花在 FLAT 下白跑的
`MAPCAR MAKE-MESSAGE-NODE`（11–37ms）与 `DOCUMENT-SURFACE-APPLY-CARET` 的旧光标
矩形（~18ms）。LP1.1 删掉这两段：追加一条后的投影 **47→3ms**、整次刷新 **164→50ms**；
父提交 `1ffa799c` 上探针红（96ms > 20ms），HEAD 绿。**in-progress：[LP1.3](2026-12-14-LP1-incremental-transcript-layout.md)
启动首帧**（冷启动头 2 秒单键 p95 < 50ms）——2026-12-14 已开排版层窗口（见上）。
2026-12-14 开工后修正过计划：新探针 `check-startup-paint-count` 量到启动期转录区
整块重画 12 次 / >1s，去掉一次白画后仍是 2 次冷排版；票 110957 的采样也指到
「冷进程里整篇排一遍 + 字形第一次上屏」。`measure-first-paint-split` 再把首帧拆成
四段：排版 78ms、擦除 137ms、录制 35ms、回放 161ms —— 所以「只排可见尾部」是切片 B，
p95 的主要障碍在记录/回放分块（切片 A）。LP1.2（重放 band）要改
`document-surface-paint.lisp`，与残影票 20261214-100923-5726 同文件，按 §1.1 等
那张票收口后再开。

**completed：[GE1.2](2026-12-14-GE1-gui-evidence-loop.md) 冷启动守卫**（2026-12-14）：
`dev/probes/check-startup-frame.lisp` 离屏起 frame→等 panes→退出，`repair-verify` 对
`kind=ui|startup|repaint` 默认带上它；基线 `de152230` + clim `235463e` 上 4/4 红
（`invalid number of arguments: 1`），HEAD 4/0、10.5s。证据与偏差见包内「结果」。
**completed：[LP1.2](2026-12-14-LP1-incremental-transcript-layout.md) 重放增量**
（2026-12-14 13:26 解锁：残影票 `20261214-100923-5726` 已 CLOSED，ledger 提交
`1a5201cb`；同日收口）。基线 + 归因（`measure-transcript-replay`）：跟底追加 ~109–145ms 里，
**小刷新 <50ms 已稳定达成**：状态行指纹砍掉 65ms 白画后，把 `(sb-ext:gc :full t)`
放到计时窗外，3 进程 × 3 次热追加 **29–34ms**（9/9，无离群）；读历史 1–2ms、折叠
1–28ms。此前的 105–107ms 离群确认为 GC 停顿。**偏差（按 §4 重读后接受）**：present 面积只剩「折叠在视口内只重绘 band」一项
未做（当前重录一页，已在 <50ms 内）；读历史不重画、跟底整块 present 是 §4 要求的
正确语义。`make test` TEST-OK；同一探针 9/9 热追加 29–34ms（排除 GC）。收口证据
以任务页 §6 为准，折叠视口交集留作后续优化。

**completed：[GE1.1](2026-12-14-GE1-gui-evidence-loop.md)**（一次调用给出
notify / present / 差集，2026-12-14 用户确认接受）：clim 记录器（`5d7b8e5`）+
`editor {op:"paint-report"}`，探针 **10/0**（含差集合成单测）；活窗冷启动 + 2515 条
会话 + 真滚轮实测 `PRESENTED (0 0 1120 910)`、`UNPRESENTED NIL`，截图无叠印。
历史基线的 present 差未能复现，按「工具 + 活窗证据 + 合成单测」口径接受；以后残影
现场直接用 `paint-report` 取证。

**任务窗口：LP1.3 排版层（in-progress，2026-12-14）；bug 窗口在工作。**
未收口的票在状态目录 `~/.eikonal.d/bugs/` 与
[bugs/](bugs/README.md)（2026-12-14 时 5 张：5767 光标卡顿、9181 启动发灰、8516
状态行字号、100923 残影、110957 输入卡顿）。CG6/FM4/UC1/UC2 均已完成并归档；
任务页里的偏差以包内「结果」为准。

**下一步：LP1.3（启动首帧）**——已判定未过：`startup-frame.txt` 里窗口起来后
911ms 处的探针晚了 **861ms**，frame 线程连续占用约 0.86s，期间按键全堵住。
`measure-first-paint-split` 把首帧拆开（2000 条 / 4000 行）：

```
首次铺满 434ms = 投影 1 + 冷排版 78 + 擦除 137 + 录制 35 + 回放 161
第二次整块重画 206ms = 擦除 105 + 录制 4 + 回放 96
```

⇒ 切片顺序改为 **A 记录/回放分块 → B 首帧只排/只录可见尾部 → C 冷字形预热**；
A 是 p95 的主要障碍（~200ms/页），B 的上限只有 ~78ms 排版 + 按面积缩小的记录。
起点仍是 `document-surface-paint.lisp` 的 redraw/replay（A）与
`document-surface-layout` / `typeset-document` 的视口裁剪（B）；B 用
`measure-first-paint-split`（`PROBE_MESSAGES` 可调）与
`check-startup-first-paint-budget` 的 50/200/2000 三档对照。判据仍是冷启动头 2 秒
单键 p95<50ms（L3）。GE1.1 只剩用户选「接受/维持」。
GE1.2、LP1.0、LP1.1 已收。UC2 收口后 `eikonal.focus` 的绑定状态已接进叶子；
活窗 L3、`make smoke`、聊天面板是否纳入 manager pane 仍按需另开窗口。

**候选（未开窗）：** 把 `.lisp`/`.asd` 的原生 `edit` / `write` / `apply_patch` 路由到
编辑器事务（收敛路线图 §7.1，见 [batch14](../archive/2026-12-archive-batch14.tar.gz)）；
要开窗先按 §0 建任务文件。

最近归档：

- **batch15（2026-12-14）**：EM4（dropped，留档）；S1–S3 交付保留，S4 不续。
- **batch14（2026-12-14）**：2026-12 收敛路线图（completed）。
- **batch13（2026-12-14）**：BL1 一份；票对象 + `bug` 工具 + 症状入口 +
  `repair-verify close:true`（四片探针 31/0、20/0 父红、13/0 父红，活镜像走通）。
- **batch12（2026-12-13）**：UC2 一份；binding/binding-snapshot 带 cursor 的
  anchor/active/goal/marks，主编辑 `current-binding` 是 active path 叶子投影，
  A→B→A/OS 焦点不丢状态。
- **batch11（2026-12-13）**：CG6/FM4/UC1 三份；CLIM damage/projection/decoration/
  interaction/focus API、focus context 图、document/cursor/projection adapter。
- **batch10（2026-12-12）**：FM1/FM2/FM3/DC1 等 15 份与 5 张 live 截图。
- **batch9（2026-12-12）**：EM1/EM2/EM3。
- **bugs**：[bugs/README.md](bugs/README.md) 是独立工作记忆 ledger，不随任务归档。

历史任务细节、证据、偏差与现行替代只在
[../archive/README.md](../archive/README.md) 与包内文件维护；本页不再复制。

### 1.1 窗口规则

- 一次只开一个改 `document-position` 的窗口；同一时间只让一个窗口改共享文件。
- 每个窗口只改自己拥有的文件，只 `git add` 自己改的文件，禁止 `git add -A`。
- `make test` 绿后直接提交，不等人看 diff；验收靠人试用窗口（见
  [../no-gates.md](../no-gates.md)）。需要窗口栈的改动跑 `make smoke` 或在活镜像里试。
- 完成的任务移进 [../archive/](../archive/README.md)，更新 archive 索引，并从本文件
  §1 队列与 [../README.md](../README.md) 的当前任务段移除。

## 2. 已归档（只读引用）

完整索引（每份文档的「当时是什么 / 归档原因 / 现行替代」）在
[../archive/README.md](../archive/README.md)。归档文档只读：引用结论时以原文的
「结果」一节为准，当前事实以 [../status.md](../status.md) 为准。

2026-12-13 的 batch11 收 CG6/FM4/UC1 三份，batch12 收 UC2 一份；2026-12-14 的
batch13 收 BL1 一份，batch14 收 2026-12 收敛路线图，batch15 收 EM4（dropped，留档）。
[../archive/2026-12-archive-batch11.tar.gz](../archive/2026-12-archive-batch11.tar.gz)、
[../archive/2026-12-archive-batch12.tar.gz](../archive/2026-12-archive-batch12.tar.gz)、
[../archive/2026-12-archive-batch13.tar.gz](../archive/2026-12-archive-batch13.tar.gz)、
[../archive/2026-12-archive-batch14.tar.gz](../archive/2026-12-archive-batch14.tar.gz)、
[../archive/2026-12-archive-batch15.tar.gz](../archive/2026-12-archive-batch15.tar.gz)。
本目录现在只有 LP1（LP1.3 排版层 in-progress）、GE1（design）、`bugs/` 与这份 README。

## 3. 归档

已完成任务统一在 [../archive/](../archive/README.md)；2026-11 之前的任务文档打包在
`../archive/2026-11-archive-docs.tar.gz`，2026-11-14～11-25 的旧窗口打包在
`../archive/2026-11-archive-batch3.tar.gz`（解包后文件名不变）。2026-12 的批次按
batch2–batch15 分包；包内文件名与归档时一致，引用时先解包。新归档文件名加
`YYYY-MM-` 前缀，并在 archive README 补索引与现行替代。
