# 任务与并行窗口

> 状态：current；最后核对：2026-11-12（0.4.1 已发布；EV1 / Q1 / UD1 / WB1 与 W1–W4、
> LP1 均已归档，见 [../archive/](../archive/README.md)；DS1（单一存储，目标 D）已完成：
> P0–P4 全部落地，cluffer / standard-buffer / adapter / stealth-mixin 已删（完成时门禁
> 127/127；当前 `--full` 134 项，见 [../status.md](../status.md) §1）。CL1（从 eikonal.clim 摘掉 Cluffer）也已完成并进 0.4.1：
> 同级 `../cluffer` 已删，见 [CL1-remove-cluffer-from-clim.md](CL1-remove-cluffer-from-clim.md)。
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
| DS1 | 单一存储（目标 D）：去掉 cluffer，document 成为唯一存储；行级节点 + 一条光标/事务/布局路径 | ✅ **完成**（2026-11-10，P0–P4；门禁 127/127） | 见 [DS1-single-storage.md](DS1-single-storage.md) §11：G0 ✅ 决策修订 → G1 ✅ conformance+基准 → G2 全量审计绿 → G3 删 cluffer；100k 行 ≤1.5× 基线（基线 §5、P1 实测 §5.1） | 见任务文件 §10；P0 只动 documentation/ 与 dev/bench/（已完成） |
| CL1 | 从 eikonal.clim 摘掉 Cluffer：Edward input editor 换成树内 line-buffer；删除同级 `../cluffer` | **completed**（2026-11-10，0.4.1） | 见 [CL1-remove-cluffer-from-clim.md](CL1-remove-cluffer-from-clim.md) §5：CLIM 的 `:depends-on` 与代码 0 引用、删 `../cluffer` 后核心与 CLIM 可构建、核心 full + 包测试全绿 | 见任务文件 §7：eikonal.clim 的 input-editor/system、eikonal 的 accept 调用点与 bootstrap/文档 |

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
