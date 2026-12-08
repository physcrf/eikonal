# 任务与并行窗口

> 状态：current；最后核对：2026-12-08。当前验证方式、工具数与启动时长以
> [../status.md](../status.md) §1 与 `make test` 的输出为准；本文件只维护窗口与规则，
> 不复制这些数字，避免两处漂移。
> 已完成并归档：DL1 / EP1 / RP1 / LM1 / GS1 / ST1 / LV1 / CP1 / EF1 / ER1 / TD1 /
> DI1 / PB1 / GB1 / G6 / CB1 / BK1 / EL1 / LR1 / MC2 / XR1 / HX1 / CD1 / EX1 /
> EX2 / EX3 / EX4 / AQ1 / LD1 / PJ1 / AT1 / AS1（batch1–batch5 各包）；2026-12-04 的
> B/C/E/F/G/H/I 七份与 B5 审计在
> [batch2](../archive/2026-12-archive-batch2.tar.gz)；2026-12-07 的
> A/K/L/N/O/Q/R/S/T/U 十份在
> [batch3](../archive/2026-12-archive-batch3.tar.gz)；2026-12-08 的
> CK1/CM1/D/DO1/DP1/DT1/ER2/GM1/GP1/IN1/KN1/PF1/PF2/PK1/PS1/RF1/RH1/RH2/TM1/
> TR1/TX1/V 二十二份在
> [batch4](../archive/2026-12-archive-batch4.tar.gz)。每份的当时目标、证据与现行替代见
> [../archive/README.md](../archive/README.md)。
> AM1 动作空间模式的跨仓文档在
> [`eikonal.harness/docs/history/2026-12-harness-history.tar.gz`](../../../eikonal.harness/docs/history/2026-12-harness-history.tar.gz)（`action-space-modes-plan.md`）。

## 0. 任务状态与规则

状态词汇：

- **design**：规划完成，未开工；文件可以引用，不要当成已实现。
- **in-progress**：已开窗口、有未提交改动；同一时间只让一个窗口改它。
- **completed**：工作项完成，等效果判据或归档；不再开新窗口。
- **output**：某任务的产出文档；只读引用，不单独开窗口。

新建/执行：

1. 挑一个**不依赖其他窗口**的条目，在本目录建 `<任务号>-<短名>.md`（路线图条目已按
   A–I 建好线级文件，拆窗口时在文件里补「拥有文件」），并在 §1 队列里登记。
2. 把任务文件全文给窗口（或让它先读文件），并要求它：
   - 只改「你拥有的文件」；
   - 只 `git add` 自己改的文件，禁止 `git add -A`；
   - 完成后在文件末尾的 **结果** 一节写清改了哪些文件、跑过哪些命令、数字与遗留。
3. 拿不准就把问题写进结果的「阻塞」，不要动共享文件。
4. 任务完成后：把文件移进 [../archive/](../archive/README.md)，更新归档索引，再从
   §1 队列与 [../README.md](../README.md) 的当前任务段里移除。较大的批次追加到对应的
   `.tar.gz`（2026-12-08 的批次见
   [../archive/2026-12-archive-batch4.tar.gz](../archive/2026-12-archive-batch4.tar.gz)）。

## 1. 任务队列与最近任务

**2026-12-06 范围冻结解除**：新功能/新包可以开窗，不再要求先完成收敛 release；
开窗前仍按 §0 建任务文件、登记队列、只改自己拥有的文件。

**当前队列（2026-12-08 更新）**：**IS1**（completed：IS1.0–IS1.6 全部落地；
真实窗口工具回合 `check-image-self-dev-round` 43/0，frame 交接修复见
[IS1](IS1-image-selfdev-loop.md) §8 末节）、
**NL1**（completed：原生文献库；NL1.0–NL1.7 全部落地（格式/API、codec+模型+
原子保存、database/索引/查询/store、`.bib` 导入/导出/幂等迁移、UI 切原生、
元数据/批量/虚拟库/列、上游 `.ebib` 兼容桥、恢复/打包），见
[NL1](NL1-native-library.md) §8）、
**TF1**（completed：字体接进主题；TF1.0–1.3 落地 + 1.4 文档，探针
`check-theme-fonts` 26/0，见 [TF1](TF1-theme-fonts.md) §8）与
**SM2**（completed：M-x 选择器延迟；P0–P3 落地，单键 show p95 4 ms、
16 字符连打 21 ms 一次重画、导航重画 p95 4 ms，见
[SM2](SM2-mx-latency.md) §6）、
**GP2**（completed 并归档 batch4：BASE 导出壳清理；123 → 0，探针
`check-package-bindings` 严格模式 0 missing，见
[batch4](../archive/2026-12-archive-batch4.tar.gz) 包内
`2026-12-GP2-package-export-cleanup.md`）、
**CM2**（completed 并归档 batch4：光标模型续；surface 直写 11 → 0，公式 C-k /
段落协议落地，见 [batch4](../archive/2026-12-archive-batch4.tar.gz) 包内
`2026-12-CM2-caret-model-continuation.md`）、
**CG1**（in-progress：CLIM 根基回归；CG1.0 已完成——accept 误诊解除、internals
18 → 3、公共面补齐，见 [CG1](CG1-clim-foundation.md) 与
[../clim-foundation.md](../clim-foundation.md)）、
**EX5**（design：`eikonal.export` 收进 core 的内部输出层；保留系统名与懒加载，
旧仓库验证后归档，见 [EX5](EX5-export-into-core.md)）。
2026-12-08
已把此前登记的 22 份 completed 任务文件归档为
[batch4](../archive/2026-12-archive-batch4.tar.gz)（CK1/CM1/D/DO1/DP1/DT1/ER2/GM1/
GP1/IN1/KN1/PF1/PF2/PK1/PS1/RF1/RH1/RH2/TM1/TR1/TX1/V，包内文件名加 `2026-12-` 前缀），
当时的排期、证据与遗留见包内文件与
[../archive/README.md](../archive/README.md) 的「2026-12-08 归档批次（batch4）」。

| 线 | 任务文件 | 状态 | 优先级 |
| :--- | :--- | :--- | :--- |
| IS1 image 自开发闭环：一个写入口、一个读入口、一个已验证代 | [IS1-image-selfdev-loop.md](IS1-image-selfdev-loop.md) | completed（2026-12-08：IS1.0–1.6；真实窗口工具回合 43/0；frame 交接修复 `eikonal.clim 333bd24`） | P1 |
| NL1 原生文献库：自写 `.ebib` 数据库（eikonal.ebib v2） | [NL1-native-library.md](NL1-native-library.md) | completed（2026-12-08：NL1.0–1.7；2.0.0/API 14；latex `.ebib`→`.bbl`、eikon 页头通过） | P1 |
| TF1 字体接进主题：设置、派生样式与运行时应用 | [TF1-theme-fonts.md](TF1-theme-fonts.md) | completed（2026-12-08：TF1.0–1.3 落地；`check-theme-fonts` 26/0；A/B 选 B，见 §8；待归档） | P1（GUI 字体/主题文件，不与 IS1 抢文件） |
| SM2 M-x 选择器延迟：一次重画、便宜背景、输入合帧 | [SM2-mx-latency.md](SM2-mx-latency.md) | completed（2026-12-08：P0–P3 落地；`check-smex-latency` 12/0；待归档） | P1（只动 `code/smex/` 与自己的探针） |
| CG1 CLIM 根基回归：每个关注点一个可写真相（presentation/output-record/accept/pane）收进 `eikonal.clim` | [CG1-clim-foundation.md](CG1-clim-foundation.md) | in-progress（2026-12-08：CG1.0 完成；CG1.1–1.7 规划） | P0（GUI 根基；先 CG1.0–1.2；CG1.3+ 碰 `code/gui` 时与 CM2 串行） |
| EX5 输出层归一：`eikonal.export` 收进 core | [EX5-export-into-core.md](EX5-export-into-core.md) | design（2026-12-08 开；按内部输出层收，不注册第七个包；未开工） | P1（`code/export/` + core Makefile + 文档；不抢 CM2/CG1 文件） |

CG1 是 2026-12-08 邻居会话 CLIM 讨论 + 只读审计后的重规划。口径：`eikonal.clim`
是个人 fork，不追上游，**CLIM 是 GUI 的根基**；判据从“有没有第二个消费者”改为
“是不是 GUI 机制”——presentation/output record/accept/redisplay/input context、
accepting-values/menu-choose/notify、layout protocol、gadget、minibuffer，能进
CLIM 的就进 CLIM，应用只留 document 模型、排版、编辑语义与聊天协议。主轴是
**每个关注点一个可写真相、缓存只做只读派生**（CG1 §2.3）：
显示=record 树、交互=presentation、焦点=input context、几何=layout protocol、
光标=view-state-caret。CG1 按
CG1.0（accept 误诊 + 公共面）→ CG1.1（迷你缓冲=accept）→ CG1.2（对话框）→
CG1.3（document = output record/presentation/redisplay）→ CG1.4（聊天增量）→
CG1.5（input context/命令循环）→ CG1.6（布局/gadget）→ CG1.7（ESA 收编）切片；
每片有拥有文件与验收，未开工。**CG1.0–1.2 不碰 `code/gui` 光标/公式文件**，
可与 CM2 并行；CG1.3+ 与 CM2 串行；CG1.7 会动 `eikonal/esclados/` 与
`eikonal.clim/` 的 ASDF，开工前先和对面的窗口对齐。**CG1.0 已完成（2026-12-08）**：
迷你缓冲的失效 `CLIMI::HANDLE-EMPTY-INPUT` 改成本地宏，internals 引用 18 → 3，
CLIM 公共面补齐 `frame-process` / `pane-user-height` / `make-named-color` /
`queue-head` / `event-queue-empty-p`；探针 `check-minibuffer-accept` 16/0。详见
[CG1](CG1-clim-foundation.md) §7 与 [../clim-foundation.md](../clim-foundation.md)。

IS1 是 2026-12-08 从 12-07 真实自开发会话复盘转出的 image 闭环。**2026-12-08
开窗：IS1.0（事务层、code-generation、verified-generation、change 记录）与
IS1.1（单 reader，`doc:` 局部昵称文件可 load）、IS1.2（eval 内字面 load 入账）、
IS1.3（run-test 已验证代）、IS1.4（revert inverse）、IS1.5（根谓词 + 工具/persona）已落地**，工具结果开始带
`:change`；IS1.6 的 headless 端到端探针已落地（43/0），真实窗口回合仍被
`lisp-source replace-form` 的 frame edit 交接超时挡住（`tr1-source-loop` 同样失败）。
真实会话里
`lisp-load` 在带 `doc:` 局部昵称的文件上两次失败（`Package DOC does not exist`），
agent 退回 `lisp-eval (load ...)`，18 次 load 后 generation 仍是 0；
`run-test {mode:"image"}` 的 generation 1 来自它自己 load `eikonal.test`。
目标是换成一个写入口、一个读入口、一个已验证代，让
`replace-form load:true → run-test → image-status(verified) → revert` 成为一条真实
回合；GP1 已完成，可开窗。详见 [IS1](IS1-image-selfdev-loop.md)。

NL1 是 2026-12-08 用户要求的「按 eikonal 风格自写一个数据库」：把 ebib 从
`.bib` 文件管理器改成论文/书籍文献库，自写单文件 S-expression `.ebib`，`.bib`
只做导入/导出。详细设计、格式示例、现有 Lisp 库调研与决策记录在
[eikonal.ebib/docs/native-library-plan.md](../../../eikonal.ebib/docs/native-library-plan.md)；
任务切片、拥有文件与验收在 [NL1](NL1-native-library.md)。先做 NL1.0（格式/API/
fixtures），再按 NL1.1–NL1.7 开窗；它只动 `eikonal.ebib` 与 latex/eikon 的文献
集成文件，不动 eikonal 核心/frame/GUI，不与 IS1 抢文件。

TF1 是 2026-12-08 用户改完聊天字体后问「为什么改字体需要这么长时间？检查一下
theme 相关代码」的审计结果：主题层目前只能驱动 face，不能驱动字体族/metrics/
code-family；且 `apply-appearance` 会把 `define-font-profile` 设的正文重置回
Noto Sans Mono（`config.lisp` 的 Noto Serif 实际每次启动都被主题加载打回）。
TF1 的目标是让字体成为主题可设置、运行中即时生效的单一真源；切片、证据与
拥有文件见 [TF1](TF1-theme-fonts.md)。它只动 GUI 字体/主题/外观文件与探针，
不动平台/IO，不与 IS1 抢文件。2026-12-08 11:21 的二次审查又补了 6 项
（Chat Document 窗口、只设代码族、粗斜体、环境变量 metrics、`run.sh` 文档、
小项），已挂到 TF1.0–TF1.5，见 TF1 §9。

SM2 是 2026-12-08 用户报「M-x 的选择框卡顿」后的测量结果：每按一个键
`smex-overlay-show` 约 35.9 ms，其中整块浮层 redisplay 约 19–21 ms，而且每次
按键会重画两遍（`smex-overlay-show` 里的 `%eikonal-overlay-open` → `open-overlay`
已经 redisplay 一次）；候选匹配、按键查询、docstring 都 < 1 ms。SBCL 采样显示
成本在软件光栅化（整卡圆角 AA 填充、字形混合、清屏）。SM2 按
「一次重画 → 便宜背景 → 输入合帧 → 只重画选中两行」分期，单键目标 p95 < 10 ms；
切片、拥有文件与验收见 [SM2](SM2-mx-latency.md)，不与 IS1/TF1/NL1 抢文件。

2026-12-07 检查器清理（CK1）后，旧任务文件里出现的 `make docs` / `make style`
/ `make error-policy` / `make manifest-check` / `make release-check` 都是**当时的
记录**；这些命令与脚本已删除，不要照跑。当前只保留 `make test` / `make test-fast`
/ `make smoke` 与 `dev/probes/`（见 [../no-gates.md](../no-gates.md) §7）。

下一项新工作仍先在本目录建任务文件、登记队列再开窗（规则见 §0）。D/V/RF1 的窗口
都已随 batch4 归档；引用它们时先解包
[../archive/2026-12-archive-batch4.tar.gz](../archive/2026-12-archive-batch4.tar.gz)。

GP2（2026-12-08 完成，随 batch4 归档）是光标/移动复查（CM1 后续）时的包绑定
审计结果：`EIKONAL.EDITOR.BASE` 曾导出 123 个三态全无的兼容壳（GP1.1 后搬到
surface/platform/chat 的定义），`eikonal.editor.api` 一度把 `EVAL-FORM` /
`EVAL-RESULT-*` 当作已绑定导入。清理后 BASE missing 123 → 0，保留 26 个设计符；
新增 `dev/probes/check-package-bindings.lisp`（严格模式 0 missing）。

CM2（2026-12-08 完成，随 batch4 归档）接手 CM1 之后剩下的光标模型问题：位置真相
仍是 `view-state-caret`，buffer 的 `document point` 是它的投影。CM2 把 surface 上下文
的 point 直写收进 session/apply 写入点，新增 `check-caret-point`（caret 行 == point
行，严格模式 surface 直写 0）；再给公式补 C-k 清格 / 段落先退出公式的
`INLINE-OBJECT-KILL` / `-PARAGRAPH` 协议（模型 24/0、真实 `.eikon` surface 33/0）。

EX5 是 2026-12-08 用户提出「`eikonal.export` 是否该收进 eikonal 仓库」后的
迁移规划：结论是按 core 内部输出层收（`code/export/`），保留 `eikonal.export` /
`eikonal.export/latex` / `eikonal.export/tests` /
`eikonal.export/latex/tests` 四个系统名与懒加载、API 不变，
不注册第七个包；旧仓库验证后打 tag/快照并归档。它只动 `code/export/`、core 构建
入口与文档，不碰包导出/光标/CLIM 文件，可与 CM2/CG1 并行；`eikonal.eikon` 的
LaTeX fallback 去重另开一刀（EX5.5）。详见 [EX5](EX5-export-into-core.md)。

**共同不做**：远程/MCP 接入、完整 REPL/交互式 debugger、in-image 回滚（理由见
各文 §2；架构口径见 [../architecture.md](../architecture.md) §1.2 与
[../../../eikonal.harness/docs/history/2026-12-harness-history.tar.gz](../../../eikonal.harness/docs/history/2026-12-harness-history.tar.gz) §1.8）。

路线图本身（唯一验收场景、原则、波次与依赖）见 [../roadmap.md](../roadmap.md)；
每条线的现状/条目/判据只在对应任务文件里维护。

### 1.1 窗口规则

- 一次只开一个改 `document-position` 的窗口（UD1 Stage 1 已归档，约束留给后续路径改动）。
- 每个窗口只改自己拥有的文件，只 `git add` 自己改的文件，禁止 `git add -A`。
- `make test` 绿后直接提交，不等人看 diff；验收靠人试用窗口（见
  [2026-11-platform-roadmap.md](../archive/2026-11-archive-batch5.tar.gz) §P4）。
  需要窗口栈的改动跑 `make smoke` 或在活镜像里试。
- 完成的任务移进 [../archive/](../archive/README.md)，更新 archive 索引，并从本文件
  §1 队列与 [../README.md](../README.md) 的当前任务段移除。

## 2. 已归档（只读引用）

完整索引（每份文档的「当时是什么 / 归档原因 / 现行替代」）在
[../archive/README.md](../archive/README.md)。2026-11-14～11-25 的 EP1/RP1/GS1/ST1/
LV1/Q1、DI1/TD1/ER1、GB1/PB1 已打进
[../archive/2026-11-archive-batch3.tar.gz](../archive/2026-11-archive-batch3.tar.gz)；
LM1、UD1、WB1 仍可读；Q1 报告、DS1/CL1、W1–W4、LP1 等在包内。2026-12-04 的
B/C/E/F/G/H/I 七份任务文件与 B5 supervisor 审计打进
[../archive/2026-12-archive-batch2.tar.gz](../archive/2026-12-archive-batch2.tar.gz)；
E4 系统合并审计与 H2–H4 决策记录作为决定记录留在 archive 下可读。

2026-12-08 的 batch4 收走 22 份 completed 文件，随后 GP2 与 CM2 也追加进同一个包
（[../archive/2026-12-archive-batch4.tar.gz](../archive/2026-12-archive-batch4.tar.gz)）；
本目录现在只剩 IS1 / NL1 / TF1 / SM2 四份已完成待归档文件、
CG1 / EX5 两份 design 文件与这份 README。

归档文档只读：引用结论时以原文的「结果」一节为准，当前事实以
[../status.md](../status.md) 为准。

## 3. 归档

已完成任务统一在 [../archive/](../archive/README.md)；2026-11 之前的任务文档打包在
`../archive/2026-11-archive-docs.tar.gz`，2026-11-14～11-25 的旧窗口打包在
`../archive/2026-11-archive-batch3.tar.gz`（解包后文件名不变）。2026-12-04 的
B/C/E/F/G/H/I 与 B5 审计打包在 `../archive/2026-12-archive-batch2.tar.gz`；
E4/H2–H4 两份决定记录与其它 2026-12 任务分开，打进 archive/2026-12-archive-decisions.tar.gz。
2026-12-08 的 22 份 completed 任务打包在
`../archive/2026-12-archive-batch4.tar.gz`（包内文件名加 `2026-12-` 前缀）；同日两份
审查报告打包在 `../archive/2026-12-archive-reviews.tar.gz`。
