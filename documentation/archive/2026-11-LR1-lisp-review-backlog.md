# LR1 · Lisp 评价后的还债队列（P1–P5）

> 状态：completed（2026-11-26 对账：ER1 / PB1 / GB1 / DI1 / TD1 均已归档，
> 队列清空；本文保留当时的目标与判据，文件已移入 archive/，只作历史索引）。
> 来源：2026-11-24 的 Lisp 评价。P0 的 `.eikon` 格式已拆成
> [EF1](../archive/2026-11-EF1-eikon-format-v1.md)；这里只列剩下的五件。
> 规则：一次只把其中一个子项提升成 `<ID>-<短名>.md` 的开窗任务；不要并行改同一批文件。
> 文中的计数是 2026-11-24 的静态量级，不是验收基线；验收以各自的“出口判据”为准。

## 0. 总览

| 子项 | 优先级 | 依赖 | 一句话 |
| :--- | :--- | :--- | :--- |
| ER1 错误恢复 | P1 | EF1 的页面加载器（已完成） | 已完成并归档（2026-11-24） |
| PB1 包边界 | P2 | EF1 的 `eikonal.page`（已完成） | 已完成并归档（2026-11-24） |
| GB1 GUI 拆分 | P3 | PB1（已归档） | 已完成并归档（2026-11-25） |
| DI1 document 不变量 | P4 | 无 | 已完成并归档（2026-11-24） |
| TD1 小账 | P5 | 无 | 已完成并归档（2026-11-24） |

## ER1 · 错误恢复（P1）· 已归档

> 2026-11-24 完成并归档：[2026-11-ER1-error-recovery.md](../archive/2026-11-archive-batch3.tar.gz)。
> 下面保留当时的目标与判据，结果与数字以归档文 §4 为准。

**目标**：错误在边界可恢复，而不是在深处被吞掉。

- 先在 EF1 的页面加载器上立样板：`page-provider-not-declared` 带
  `load-provider` / `open-with-foreign` restart，让 `command-outcome` 的
  `recoveries` 第一次有真东西。
- 再推到五个边界：文件保存冲突、包安装、聊天回合、eval、`session-edit`。
- `ignore-errors` 只留 teardown；其余换成“捕获已知条件 + 至少记一次”。
- 323 处 `with-noted-errors ("函数:行")` 换成已有的 `definition-source`。

**现状证据**：约 380 处 `ignore-errors`、近百处 `(error () …)`、6 处
`restart-case`、`eikonal.error` 是空类、323 处手写行号。

**出口判据**：`ignore-errors` 数量减半；五个边界各有可枚举的 restart；
全仓没有 `"函数:行"` 字面量；`command-outcome` 的 `recoveries` 至少在一个真实
失败路径上被填满并被 agent 侧读到。

**所有权**：`code/base/conditions.lisp`、`code/gui/clim-esa/gui-commands.lisp`、
`code/gui/clim-esa/files.lisp`、`code/package/install.lisp`、`code/chat/`、
`code/gui/clim-esa/eval*.lisp`、`code/base/document-session.lisp`。

**依赖**：EF1 的页面加载器（已完成；`:load-provider` / `:open-with-foreign` 是第一个
restart 样板）。

## PB1 · 包边界（P2）· 已归档

> 2026-11-24 完成并归档：[2026-11-PB1-package-boundary.md](../archive/2026-11-archive-batch3.tar.gz)。
> 下面保留当时的目标与判据，结果/指标以归档文 §4 为准。

**目标**：包回到“接口”，而不是命名空间前缀。

- `eikonal.base` 拆成 buffer / mode-hook / file-io / page 几个包，内部 helper 不再 public。
- `eikonal.api` 收成协议 + 入口，导出目标 80 个以内；`depends-on` 去掉
  `eikonal.editor` / `eikonal.chat`。
- GUI 用 `:local-nicknames`（`doc`、`ed`）替掉 936 个全限定前缀；`::` 设只减不增的预算。

**现状证据**：`eikonal.base` 导出 415 个符号、chat 197、package 184、api 近 400；
936 处 `eikonal.document:` 前缀、62 处 `eikonal.editor.base::`。

**出口判据**：`eikonal.api` 不再依赖 GUI/chat；导出数与 `::` 数各降一个量级；
新代码不再直接写 `eikonal.base::`。

**所有权**：`code/base/packages.lisp`、`code/api/`、`code/gui/clim-esa/packages.lisp`、
各 `*.asd`。

**依赖**：EF1 已立 `eikonal.page`，作为“新包不塞进 base”的模板。

## GB1 · GUI 拆分（P3）· 已归档

> 2026-11-25 完成并归档：
> [2026-11-GB1-gui-split.md](../archive/2026-11-archive-batch3.tar.gz)。下面保留当时的
> 目标与判据，结果以归档文 §4 为准。

**目标**：GUI 能分块改、分块编译，坐标只有一套入口。

- 143 个组件的 `:serial t` 系统按 feature 拆开（surface / chat / dired / help / eval）。
- `focus-target` 的 kind 分派换 CLOS；四套坐标收进一个 `location` 协议
  （构造、比较、转换、失效），调用点只认它。
- `register-editor-tools`（620 行）、`document-surface-hit-test`（826 行）
  按“绘制 / 命中 / 命令”切开。

**现状证据（GB1 开窗时）**：`eikonal.editor` 一个系统 143 个组件、约 4.2 万行；上面两个长函数/文件；
index+offset / path / internal / line+column 四套坐标靠人肉换算。

**出口判据**：没有超过 500 行的文件（或设一个只减不增的上限）；坐标转换只出现在
一个模块里；改 chat 不再重编译整个 editor。

**所有权**：`code/gui/clim-esa/eikonal.editor.asd`、`document-surface-*.lisp`、
`windows-*.lisp`、`chat/`。

**依赖**：PB1（包边界稳定后再拆系统）。

## DI1 · document 不变量（P4）· 已归档

> 2026-11-24 完成并归档：[2026-11-DI1-document-invariants.md](../archive/2026-11-archive-batch3.tar.gz)。
> 下面保留当时的目标与判据，结果以归档文 §3 为准。

**目标**：静默的 document 错误在发生时就暴露；这不是门禁。

- `check-document-invariants`：只在 `*eikonal-strict*` 下、只查本次事务触及的范围，
  由命令边界调用。
- `run-document-fuzz`：随机 insert/delete/replace/undo + 不变量，REPL 里 5 秒。

**现状证据**：8 条核心审计、日常 3 条；FiveAM 只在 document/typesetting；GUI 基本靠眼睛。

**出口判据**：1 万步随机操作没有违反“位置合法、注解单调、行索引一致、undo 后
revision 单调”；没有新增门禁或 CI。

**所有权**：`code/document/`、`code/base/document-session.lisp`、`dev/` 里的探针。

**依赖**：无。

## TD1 · 小账（P5）· 已归档

> 2026-11-24 完成并归档：[2026-11-TD1-small-debts.md](../archive/2026-11-archive-batch3.tar.gz)。
> 下面保留当时的目标与判据，结论以归档文 §2 为准。

**目标**：把看得见的低价值债务收掉，随其他任务顺手做。

- `check-style` 现在红的 2 个文件（`chat-commands.lisp`、`gui.lisp`）清掉。
- 189 个 `+常量+` 用 `defparameter` 定义：决定“可重载伪常量”还是
  `defconstant` + 重定义保护。
- 121 处 SBCL 依赖里未跑过的 `#-sbcl` 分支：删门面，或至少编译一次。
- `base` 与 `eikonal.eikon` 两处重复的头部写法由 EF1 的 `write-page-header` 合并。
- Lisp 模式（419 行、行级 font-lock）：产品决定——接受“够用”，或给它一个
  reader/CST 模式。
- `gui-commands.lisp` 里“这里大概是错的”那条注释：改掉或写成明确的已知限制。

**出口判据**：`make style` 绿；上面每条要么有结论，要么有明确的“不做”理由。

**所有权**：分散；只在自己窗口拥有的文件里顺手改，别开一个“全仓格式化”窗口。

**依赖**：无。

## 不做

- 不做 legacy / 迁移。
- 不把验证做成门禁；只保留按需探针。
- 不做沙箱；白名单/注册表是信任边界，不是进程隔离。

## 顺序

1. EF1（已归档，2026-11-24）。
2. ER1（已归档，2026-11-24）。
3. PB1（已归档，2026-11-24）。
4. GB1（已归档，2026-11-25）。
5. DI1 已归档（2026-11-24）；TD1 也已归档，后续随手清账。
