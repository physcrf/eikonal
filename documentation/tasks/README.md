# 任务与并行窗口

> 状态：current；最后核对：2026-12-01。当前验证方式、工具数与启动时长以
> [../status.md](../status.md) §1 与 `make test` 的输出为准；本文件只维护窗口与规则，
> 不复制这些数字，避免两处漂移。
> 已完成并归档：DL1 / EP1 / RP1 / LM1 / GS1 / ST1 / LV1 / CP1 / EF1 / ER1 / TD1 /
> DI1 / PB1 / GB1 / G6 / CB1 / BK1 / EL1 / LR1 / MC2 / XR1 / HX1 / CD1 / EX1 /
> EX2 / EX3 / EX4 / AQ1 / LD1；每份的当时目标、证据与现行替代见
> [../archive/README.md](../archive/README.md)。当前没有 in-progress 窗口；
> 2026-11-29/30 的 LR2–LR18、BF1 与 2026-11-30 的 CR1、GF1、GT1、RD1、IMG1、
> LD1 已全部归档（2026-11-30 批次）。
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
4. 任务完成后：把文件移进 [../archive/](../archive/README.md)，更新归档索引，再从
   [../README.md](../README.md) 的「任务与验证」段里移除。较大的批次追加到对应的
  `.tar.gz`（2026-11-21 的批次见 `2026-11-archive-batch2.tar.gz`）。

## 1. 任务队列与最近任务

**当前队列（2026-12-01）**：2 个 design 窗口。

- **PJ1 · eikonal.project（design，未开工）**：
  [PJ1-project-index.md](PJ1-project-index.md)。把 ASDF 图 + 文件头/包/顶层定义
  join 成一个**活查询面**（`project-systems` / `project-file` /
  `project-find-definition` / `project-dependents` / `project-check`）；不建第二棵
  ASDF 树、不逐文件写 `:description`、不把全量索引塞进 prompt。快照
  `documentation/project-index.sexp` 由 Lisp 生成、`make docs` 查漂移；运行时按需
  加载，不进核心依赖。

- **AT1 · array 与表格（design，未开工）**：
  [AT1-array-and-table.md](AT1-array-and-table.md)。数学阵列补齐到 LaTeX `array`
  的水平（`array*`：`:rules` / `:colsep` / `:rowsep` / `:cell-style` / 跨度、
  `layout-grid` 内核、行列命令与模板），文档表格收口 `:aligns` 的两处真源并按列对齐
  导出 `tabular`；公式保持原子对象，不把文本表格搬进公式，`math-align`（行号）
  单独立项。

其余队列为空（2026-11-30）：LD1 Lisp 原生调试/打磨已完成并归档，任务文件在
[../archive/2026-11-LD1-lisp-native-debug.md](../archive/2026-11-LD1-lisp-native-debug.md)
（从 `../lisp-native-debug-roadmap.md` 移入；`debug-report`、scenario DSL、
自省工具、strict 模式、live restart、打磨度量）。
IMG1 图片/绘图已完成并归档，任务文件在
[../archive/2026-11-IMG1-image-drawing.md](../archive/2026-11-IMG1-image-drawing.md)
（从 `../image-roadmap.md` 路线图移入，统一 `image-object`/provider、SVG/PDF include、
DSL 代码绘图、LaTeX figure 导出）。
RD1 渲染/重画已完成并归档，任务文件在
[../archive/2026-11-RD1-rendering-repaint.md](../archive/2026-11-RD1-rendering-repaint.md)。
GT1（门禁拆除与验证下沉）已完成并归档，任务文件在
[../archive/2026-11-GT1-gate-teardown.md](../archive/2026-11-GT1-gate-teardown.md)。
现行验证入口是 `make test`（4 条核心检查 + 纯层套件）、`make smoke` 与
`dev/repro/`。

2026-11-29/30 的 LR2–LR18、BF1 与 2026-11-30 的 CR1、GF1 已全部完成并归档；每份的
目标、证据、边界与现行替代见
[../archive/README.md](../archive/README.md) 的「2026-11-30 收口批次」。
CR1.1/1.6 的后续规划已由 RD1 完成：
[../archive/2026-11-RD1-rendering-repaint.md](../archive/2026-11-RD1-rendering-repaint.md)。

### 更早的已完成任务（只读）

已完成窗口不再复述结果；每份的目标、证据、边界与现行替代见
[../archive/README.md](../archive/README.md)。按归档日：

| 归档日 | 窗口 |
| :--- | :--- |
| 2026-11-30 | LR2–LR18、BF1、CR1、GF1、GT1、RD1、IMG1 |
| 2026-11-28 | AQ1、EX2、EX3、EX4 |
| 2026-11-27 | XR1（含第一轮审查修复）、HX1、CD1、EX1；四份清空的路线图移入 archive |
| 2026-11-26 | CB1、BK1、EL1、LR1、MC2 |
| 2026-11-25 | MC1、MI3、GB1、G6 |
| 2026-11-24 | EF1、ER1、TD1、DI1、PB1、CP3、MI2、MR1 |
| 2026-11-23 | CP1、CP2、CP2b、MI1 |
| 2026-11-22 | GC1、UD2 |
| 2026-11-21 | DL1 |
| 2026-11-14 | EP1、RP1、LM1、GS1、ST1、LV1 |
| 更早 | UD1、WB1、DS1、CL1、W1–W4、LP1 等（batch2/docs 包内） |

- CR1.1/1.6 的后续规划由 [RD1](../archive/2026-11-RD1-rendering-repaint.md) 完成并归档。
- 2026-11-28 批次的审计数与遗留（AQ1 13/13、EX2/EX3 31/31、EX4 24/24）在
  [../archive/README.md](../archive/README.md) 对应小节，不在这里重复。

### 1.1 窗口规则

- EF1 / ER1 / TD1 / DI1 / PB1 / GB1 / CB1 / BK1 / EL1 / LR1 / MC2 / XR1 / HX1 / EX1
  / EX2 / EX3 / EX4 / AQ1 / LR2–LR18 / BF1 / CR1 / GF1 / GT1 / RD1 / IMG1 已归档；
  PJ1 是 design，未开工；当前没有 in-progress 窗口；LD1 已归档。
  开窗口前先按任务文件的出口判据确认范围；同一时间仍只开一个改共享文件的窗口。
- 一次只开一个改 `document-position` 的窗口（UD1 Stage 1 已归档，约束留给后续路径改动）。
- 每个窗口只改自己拥有的文件，只 `git add` 自己改的文件，禁止 `git add -A`。
- `make test` 绿后直接提交，不等人看 diff；验收靠人试用窗口（见
  [2026-11-platform-roadmap.md](../archive/2026-11-platform-roadmap.md) §P4）。
  需要窗口栈的改动跑 `make smoke` 或在活镜像里试。
- 完成的任务移进 [../archive/](../archive/README.md)，更新 archive 索引，并从本文件
  §1 队列与 [../README.md](../README.md) 的当前任务段移除。

## 2. 已归档（只读引用）

完整索引（每份文档的「当时是什么 / 归档原因 / 现行替代」）在
[../archive/README.md](../archive/README.md)。2026-11-14～11-25 的 EP1/RP1/GS1/ST1/
LV1/Q1、DI1/TD1/ER1、GB1/PB1 已打进
[../archive/2026-11-archive-batch3.tar.gz](../archive/2026-11-archive-batch3.tar.gz)；
LM1、UD1、WB1 仍可读；Q1 报告、DS1/CL1、W1–W4、LP1 等在包内。

归档文档只读：引用结论时以原文的「结果」一节为准，当前事实以
[../status.md](../status.md) 为准。

## 3. 归档

已完成任务统一在 [../archive/](../archive/README.md)；2026-11 之前的任务文档打包在
`../archive/2026-11-archive-docs.tar.gz`，2026-11-14～11-25 的旧窗口打包在
`../archive/2026-11-archive-batch3.tar.gz`（解包后文件名不变）。
