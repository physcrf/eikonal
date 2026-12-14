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
> [batch14](../archive/2026-12-archive-batch14.tar.gz)、EM4 在
> [batch15](../archive/2026-12-archive-batch15.tar.gz)、LP1/GE1 与 bug ledger 在
> [batch16](../archive/2026-12-archive-batch16.tar.gz)。每份的当时目标、证据与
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
   §1 队列里移除；较大的批次追加到对应的 `.tar.gz`。

## 1. 任务队列与最近任务

**in-progress：无。** 2026-12-14 用户取消 tasks 里的任务：LP1.3 记为 dropped、
GE1 不再跟进；状态目录里未收口的 5 张 bug 票以 `:closed` + 取消备注收口。LP1、GE1
与 7 份 bug ledger（含 3 张 live 截图）同日打包归档
[batch16](../archive/2026-12-archive-batch16.tar.gz)。本目录现有这份规则、UD3
与 [bugs/README.md](bugs/README.md)；任务页的「结果」与首帧拆分基线以包内原文为准。

**进行中：** [UD3 eikon 文档模型统一](UD3-eikon-document-model.md) ——
eikon 成为唯一文档模型，`eikonal.eikon` 与 `eikonal.math` 收进 eikonal 仓，
math/image/sketch 作为可选内容子系统，markdown 解析到同一模型；表格/代码块
与块折叠作为 eikon 的基础能力（模型、操作、命令、版面/视图状态）归
core/eikonal；聊天正文也统一为 eikon 文档投影（markdown 解析、math 公式、
image 图片，思考/过程折叠框走 eikon 通用折叠与稳定过程组）；用户口径：
不考虑历史兼容。UD3.1a/1b/1c、UD3.2、UD3.3、UD3.4 已完成；UD3.5 的聊天标准块
转换/代码着色已收口，待完成过程组的 eikonal 可折叠块适配与流式收尾。

**下一步：** 完成 UD3.5 剩余验收并更新 §6；要重启其他线，按 §0 新建任务文件，
不要直接改已归档的旧页。

**候选（未开窗）：** 把 `.lisp`/`.asd` 的原生 `edit` / `write` / `apply_patch` 路由到
编辑器事务（收敛路线图 §7.1，见 [batch14](../archive/2026-12-archive-batch14.tar.gz)）；
要开窗先按 §0 建任务文件。

最近归档：

- **batch16（2026-12-14）**：LP1（LP1.0–1.2 completed，LP1.3 dropped）、GE1
  （GE1.1/GE1.2 completed，取消跟进）与 7 份 bug ledger。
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
- **bugs**：[bugs/README.md](bugs/README.md) 是独立工作记忆 ledger 的规则；规则保留，
  已收口的 ledger 随 batch16 归档（本批按用户要求与任务页一起打包）。

历史任务细节、证据、偏差与现行替代只在
[../archive/README.md](../archive/README.md) 与包内文件维护；本页不再复制。

### 1.1 窗口规则

- 一次只开一个改 `document-position` 的窗口；同一时间只让一个窗口改共享文件。
- 每个窗口只改自己拥有的文件，只 `git add` 自己改的文件，禁止 `git add -A`。
- `make test` 绿后直接提交，不等人看 diff；验收靠人试用窗口（见
  [../no-gates.md](../no-gates.md)）。需要窗口栈的改动跑 `make smoke` 或在活镜像里试。
- 完成的任务移进 [../archive/](../archive/README.md)，更新 archive 索引，并从本文件
  §1 队列移除。

## 2. 已归档（只读引用）

完整索引（每份文档的「当时是什么 / 归档原因 / 现行替代」）在
[../archive/README.md](../archive/README.md)。归档文档只读：引用结论时以原文的
「结果」一节为准，当前事实以 [../status.md](../status.md) 为准。

2026-12-13 的 batch11 收 CG6/FM4/UC1 三份，batch12 收 UC2 一份；2026-12-14 的
batch13 收 BL1 一份，batch14 收 2026-12 收敛路线图，batch15 收 EM4（dropped，留档），
batch16 收 LP1、GE1 与 7 份 bug ledger（含 3 张 live 截图）。
[../archive/2026-12-archive-batch11.tar.gz](../archive/2026-12-archive-batch11.tar.gz)、
[../archive/2026-12-archive-batch12.tar.gz](../archive/2026-12-archive-batch12.tar.gz)、
[../archive/2026-12-archive-batch13.tar.gz](../archive/2026-12-archive-batch13.tar.gz)、
[../archive/2026-12-archive-batch14.tar.gz](../archive/2026-12-archive-batch14.tar.gz)、
[../archive/2026-12-archive-batch15.tar.gz](../archive/2026-12-archive-batch15.tar.gz)、
[../archive/2026-12-archive-batch16.tar.gz](../archive/2026-12-archive-batch16.tar.gz)。
本目录现在还有这份 README、[UD3](UD3-eikon-document-model.md)（design）与
[bugs/README.md](bugs/README.md)；已完成的任务与 bug ledger 文档都在 batch16 及
更早批次里。

## 3. 归档

已完成任务统一在 [../archive/](../archive/README.md)；2026-11 之前的任务文档打包在
`../archive/2026-11-archive-docs.tar.gz`，2026-11-14～11-25 的旧窗口打包在
`../archive/2026-11-archive-batch3.tar.gz`（解包后文件名不变）。2026-12 的批次按
batch2–batch16 分包；包内文件名与归档时一致，引用时先解包。新归档文件名加
`YYYY-MM-` 前缀，并在 archive README 补索引与现行替代。
