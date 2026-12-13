# 任务与并行窗口

> 状态：current；最后核对：2026-12-12。当前验证方式、工具数与启动时长以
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
> [batch4](../archive/2026-12-archive-batch4.tar.gz)；2026-12-09 的 CG1/EX5 两份在
> [batch5](../archive/2026-12-archive-batch5.tar.gz)，同日的 CG2 在
> [batch6](../archive/2026-12-archive-batch6.tar.gz)，2026-12-10 的 SK1/CM3/PF1.7
> 三份在 [batch7](../archive/2026-12-archive-batch7.tar.gz)，2026-12-10 的 PA1/CG4 两份在
> [batch8](../archive/2026-12-archive-batch8.tar.gz)。每份的当时目标、证据与现行替代见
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

**当前队列：UC1（completed（带偏差）：UC0–UC1.7 完成；UC1.8 拆 UC2；UC1.9 收口）、FM4（design，F4.0 文档收敛已完成，代码未开工）、CG6（completed（带偏差），CLIM 运行时 2026-12-12；eikonal adapter 已由 UC1.6/1.7 接上）。**
**三任务边界（2026-12-12 评审）**：CLIM damage/projection/decoration/focus API 归 CG6；focus-context/binding/port 迁移归 FM4；document/cursor/selection 与几何 adapter 归 UC1。CG6.1 先落，UC1.7 即可接；CG6.2 泛型先落，UC1.6 并行；CG6.3 在 UC1.6 后。
FM1/FM2 全局/FM2 S4bc/FM3/DC1/SD1/RK1/EA1/EV1/VR1/MM1/DR1/UP1/CG5/CG3 均已完成，随
[batch10](../archive/2026-12-archive-batch10.tar.gz) 归档（2026-12-12，含 5 张 live
截图）；EM1/EM2/EM3 随 batch9 归档。EM4 取消（S1–S3 交付保留，S4 不续），仍留本目录。
新工作先在 §0 建任务文件、登记队列；已完成窗口的证据与偏差以包内文件为准。

| 线 | 任务文件 | 状态 | 结果 |
| :--- | :--- | :--- | :--- |
| FM4 焦点上下文图：scope 树 + modal layer + 文档收敛 | [2026-12-12-FM4-focus-context-graph.md](2026-12-12-FM4-focus-context-graph.md) | **completed（带偏差，2026-12-13；F4.0–F4.7 完成；binding-stack 作为叶子兼容缓存保留，活窗 L3 未跑）** | F4.0 文档收敛/红基线 → F4.1 context 类型/registry/active path → F4.2 scope 代数（enter/exit/suspend/resume/reconcile/reanchor）→ F4.3 modal layer（base-path/anchor，modal-from-picker）→ F4.4 pane/frame/history + focus/visibility 拆分 → F4.5 binding 叶子/owner/command-table/capability/IME 合成 → F4.6 path 事务/queue revalidate/`:deferred` 投影 → F4.7 迁移清理/活窗 L3。核心：栈不够，用 context 树 + active path；`binding` 只是叶子投影；一个 view 一份 live cursor，挂起 context 存 `focus-state` 快照；goal 归 `text-cursor`；C3/C4/C7/C11/C19/C30 重写；导出 341/port 13 的文档口径在 F4.0 收敛，port 代码迁移在 F4.4/F4.6 调 CG6.5 API（≤3 由 FM4 收口）。F4.0 文档部分已做（focus-model 第三版/§14 漂移表/C 状态表），红基线与代码未动。 |
| CG6 CLIM 投影运行时：damage / decoration / interaction target | [2026-12-12-CG6-clim-projection-runtime.md](2026-12-12-CG6-clim-projection-runtime.md) | **completed（带偏差，2026-12-12）** | 前提：`eikonal.clim` 是自己的 GUI 库、不跟上游；CLIM 只做 GUI 机制，document/focus 留在 eikonal。CG6.0 边界/基线/fake view → CG6.1 唯一 damage 队列（`queue-repaint`/`damage-sheet`）+ paint lock → CG6.2 projection-pane 泛型/生命周期（revision/layout/draw/hit-test/ensure-visible）→ CG6.3 decoration（caret/selection/preedit + IME 自动锚点；改写 caret 记录探针）→ CG6.4 interaction target（position/range 命中；presentation 仍管对象级）→ CG6.5 focus routing（只交付 CLIM API；eikonal 调用点/port ≤3 归 FM4）→ CG6.6 清理/presentation 有效性/pin。核心决定：presentation 不泛化；caret/selection 走 transient target；`eikonal.focus` 仍纯层；CLIM 只认 opaque position/region/revision/role。**顺序**：CG6.0+6.1 先行，UC1.7 即可接；CG6.2 泛型先落，UC1.6 并行；CG6.3 在 UC1.6 后；CG6.4/6.5 分别等 UC1.5/1.6 与 FM4 binding。**结果（2026-12-12）**：CLIM 侧 CG6.0–CG6.6 落并验证（CLIM test 2216/0；新探针 12/11/18/10/11/8 全绿；eikonal `make test` 383/0、`make smoke` 22/0）；eikonal 局域重画迁 damage 队列、删 `SURFACE-REFRESH-EVENT`、GUI `medium-clip`/`with-sheet-medium` 清零；projection/damage adapter 已由 UC1.6/1.7 接上；CG6.3 decoration（caret/selection 出 history）与 CG6.4 interaction-target 分派也已完成；剩余 presentation 有效性、port 直写 10→≤3（FM4）与活窗 L3。详见任务页 §10。 |
| UC1 根基统一：document 对象序列 + cursor 指针 + GUI 投影 | [2026-12-12-UC1-document-cursor-projection.md](2026-12-12-UC1-document-cursor-projection.md) | **完成（带偏差，2026-12-12：UC0–UC1.7 完成；UC1.8 拆 UC2；UC1.9 收口）** | UC0–UC9 规划：content 按 backend 分权（`:TREE`/`:BUFFER` 是节点树，`:BUILDER`/chat 是 builder/message list，document 是投影；layout/record 按自己的键失效）、pointer 唯一（`document-cursor` 做 `focus:text-cursor` 兼容子类；location+position+revision；子环境 scope 用 `navigable=`；任意对象/子环境可跳转）、selection 唯一（cursor anchor/active/goal；site/pane/view-state 全部投影；mark 是可写代理或 per-view site）、projection 完整（geometry/hit-test/IME/damage 走 focus 协议）、全单位 parity、子环境单入口、L2 接入（binding 机制归 FM4）；目标棘轮 cursor writes 28→GUI 仅适配器/总 ≤5（allowlist 在 UC0）、rederive 16→≤5；port 13→≤3 归 FM4，UC1 只读引用。**UC0 已完成（2026-12-12）**：新增 content-truth 27/3 红、cursor-single-truth 19/13 红、pointer-coverage 44/2 红、projection-total 4/3 红、`check-cursor-reads.py` 基线 72（`gui-caret` 19）；四个决定写进 §0.8（site/scope/readonly/builder），静态清单在 §1.5。**UC1.1 完成**：content-truth 31/0 绿；`document-projection`（chat 投影标 :builder、只读 session 选 :builder）、tree text index 加 edit-epoch、buffer `%annotations` 死槽不再复活；模型合同（§1.1 + I10–I14）落进 `model-and-interaction.md`。`make test` 383/0。**UC1.2 完成**：`document-cursor` 成为 `focus:text-cursor` 子类、`edit:point` 与 session cursor 同类；`navigable=`/`navigable-identity`（table cell 两次 `location=` 稳定）；document 11 个单位、`:line` 列保留、`:line-start` 派生，parity 1025/0；buffer-storage→focus 依赖无环，systems/index 重生成。**UC1.3 完成**：`current-cursor` 返回 session cursor，`%caret-cache`/`%session-sync-buffer-point` 删除，19 个 GUI `edit:point` 读点清零（reads 基线 55/`gui-caret` 0），`com-move` 在 surface 上走 session cursor；新增 `check-view-pointer` 8/0，caret/completion/isearch/table 探针全绿。**UC1.4 完成**：selection-active-p/goal 进 cursor，view-state/pane/site 的 mark/selection 全部投影，`document-site` 可写 mark 代理；`check-selection-single-truth` 40/0。**UC1.5 完成**：只读 focus-mode、公式方向键走 `document-surface-focus-move`、pointer-coverage 73/0、child-focus-routing 16/0、math formula-navigable 12/0。**UC1.6 完成**：`document-focus-view` 唯一几何/命中实现者，surface 继承 `projection-pane-mixin`，projection-total 7/0、cursor-single-truth 20/0。**UC1.7 完成**：caret dirty 走 cursor-delta/damage-between + CG6 `damage-sheet`，cursor-damage 11/0。**UC1.8 拆成 UC2**：FM4 binding 未开工，不新增 port/binding 写点。**ownership（2026-12-12 评审）**：UC1.6/1.7 是 CG6 的 projection/damage adapter；UC1.8 是 FM4 binding 叶子的状态接入；port 写点迁移归 FM4。 |
| SK1 Sketch 演示动画对象：把 sketch 的 API 移植成 CLIM 绘制，文档里放行内对象 | [2026-12-SK1-sketch-animation.md](../archive/2026-12-archive-batch7.tar.gz) | 已归档（batch7，2026-12-10） | 新系统 `eikonal.sketch`（只依赖 CLIM）+ `.eikon` 的 `sketch-object`：惰性、显式 run、逐帧只重画对象矩形；鼠标走新的行内对象协议 + 指针捕获，键盘走 view-state 焦点 + 会话命令表 provider（`C-x`/`M-x` 归编辑器、`C-c`/`C-g` 归 sketch、Esc 退出）。实测核心 `make test` 383/0，sketch 套件 48/0；eikon `check-sketch` 30/0。详见文末「结果」 |
| CM3 光标缝隙模型：位置/几何/移动/编辑一次归一，删对象侧别与扁平/路径两套几何 | [2026-12-CM3-caret-gap-model.md](../archive/2026-12-archive-batch7.tar.gz) | 已归档（batch7，2026-12-10） | T1 位置代数、T2 内容行/停靠几何（旧几何已删）、T3 gap 移动/退格、T4 同容器嵌套 replace、T5 plain/rendered 投影；`make test` 383/0、`make smoke` 22/0，探针 10/0+8/0+7/0 |
| PF1.7 `.eikon` pagedata 的 zlib 压缩（PF1.2 尾部二进制段） | [2026-12-PF1.7-pagedata-zlib.md](../archive/2026-12-archive-batch7.tar.gz) | 已归档（batch7，2026-12-10） | 条目可带 `:compression :zlib`；写端 `:auto`（≥1 KiB 且省 ≥2%）；`check-page-pagedata` 26/0、`check-eikon-format` 42/0、`make test` 383/0 |
| CG2 CG1 补完：surface accept/焦点、聊天消息 cache、大文档 record、布局收尾 | [2026-12-CG2-clim-completion.md](../archive/2026-12-archive-batch6.tar.gz) | 完成（带偏差，2026-12-09） | CG2.1 完成；CG2.2/2.3 以实测带偏差；CG2.4 权限 presentation 完成、`%place-windows` 保留 |
| CG1 CLIM 根基回归：每个关注点一个可写真相（presentation/output-record/accept/pane）收进 `eikonal.clim` | [2026-12-CG1-clim-foundation.md](../archive/2026-12-archive-batch5.tar.gz) | 完成（带偏差，2026-12-09） | CG1.0–1.7 全部结项；偏差逐片写在包内文件 |
| EX5 输出层归一：`eikonal.export` 收进 core | [2026-12-EX5-export-into-core.md](../archive/2026-12-archive-batch5.tar.gz) | done（2026-12-09） | `code/export/` 内部输出层；四个系统名与 API 不变，旧仓退役 |

已完成任务（FM1/FM2 全局/FM2 S4bc/FM3/DC1/SD1/RK1/EA1/EV1/VR1/MM1/DR1/UP1/CG5/CG3）已随
[batch10](../archive/2026-12-archive-batch10.tar.gz) 归档（2026-12-12，含 5 张 live
截图）。EM4 取消（S1–S3 交付保留，S4 不续），仍留在
[本目录](2026-12-12-EM4-runtime-native-loop.md)；`bugs/` 是独立 ledger，不随任务归档。

CG1（2026-12-09 结项，带偏差）把 CLIM 重新作为 GUI 根基：迷你缓冲走 `accept`、
对话框走 `accepting-values`/`menu-choose`/`notify`、document/chat 走 output record、
点击走 presentation translator、布局/滚动条/任务按钮用 CLIM layout protocol 与
gadget，`esclados` 收编为单系统 `eikonal.clim.esa`。已知缺口在包内逐片列明：
拖拽 translator、surface 上的 CLIM `accept`、焦点 input context 未独立验证，
自研 `presentation-accept` 保留，`%place-windows` 保留为 manual rack 的 placement
adapter。**CG2 已补 surface accept/焦点、删 `presentation-accept`；拖拽 translator
与 `%place-windows` 仍保留**（见 [batch6](../archive/2026-12-archive-batch6.tar.gz)）。
面向读者的摘要见 [../clim-foundation.md](../clim-foundation.md)。

CG4 直接承接 CG3 §9.3 的偏差，已于 2026-12-10 完成并随
[batch8](../archive/2026-12-archive-batch8.tar.gz) 归档：CG4.0 基线收口、CG4.1
页窗口 retained content、CG4.2 光标/选区记录独立、CG4.3 overlay adapter、CG4.4
manual rack 正式例外、CG4.5 字体多级链、CG4.6 收口。偏差（50 字 ≤2 块、独立
overlay pane、图片仿射/device recording/拖拽）见包内文件 §9。

IS1 / NL1 / TF1 / SM2（2026-12-08 完成）已随 batch4 归档：IS1 image 自开发闭环
（真实窗口工具回合 43/0）、NL1 原生 `.ebib`（2.0.0 / API 14）、TF1 字体接进主题
（`check-theme-fonts` 26/0）、SM2 M-x 选择器延迟（show p95 4 ms）。当时的切片、
证据与遗留见包内 `2026-12-*` 文件与 [../archive/README.md](../archive/README.md)；
引用结论以原文「结果」一节为准。

2026-12-07 检查器清理（CK1）后，旧任务文件里出现的 `make docs` / `make style`
/ `make error-policy` / `make manifest-check` / `make release-check` 都是**当时的
记录**；这些命令与脚本已删除，不要照跑。当前只保留 `make test` / `make test-fast`
/ `make smoke` 与 `dev/probes/`（见 [../no-gates.md](../no-gates.md) §7）。

下一项新工作仍先在本目录建任务文件、登记队列再开窗（规则见 §0）。D/V/RF1 与
CG1/EX5 的窗口都已归档；引用它们时先解包
[batch4](../archive/2026-12-archive-batch4.tar.gz) 或
[batch5](../archive/2026-12-archive-batch5.tar.gz)。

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

EX5（2026-12-09 结项，随 batch5 归档）：`eikonal.export` 按 core 内部输出层收进
`code/export/`，保留 `eikonal.export` / `eikonal.export/latex` /
`eikonal.export/tests` / `eikonal.export/latex/tests` 四个系统名与懒加载、API 不变，
不注册第七个包；旧同级 checkout 已打 tag/bundle 并退役。`eikonal.eikon` 的 LaTeX
fallback 去重仍另开一刀（EX5.5，不在原任务内）。详见包内
`2026-12-EX5-export-into-core.md`。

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

2026-12-08 的 batch4 共收 28 份 completed 文件（22 份原批 + GP2/CM2/IS1/NL1/
TF1/SM2 追加，[../archive/2026-12-archive-batch4.tar.gz](../archive/2026-12-archive-batch4.tar.gz)）；
2026-12-09 的 batch5 收 CG1/EX5 两份（[../archive/2026-12-archive-batch5.tar.gz](../archive/2026-12-archive-batch5.tar.gz)）；
batch6 收 CG2 一份（[../archive/2026-12-archive-batch6.tar.gz](../archive/2026-12-archive-batch6.tar.gz)）。
2026-12-12 的 batch10 收 15 份 completed（FM1、FM2 全局、FM2 S4bc、FM3、DC1、SD1、
RK1、EA1、EV1、VR1、MM1、DR1、UP1、CG5、CG3）与 5 张 live 截图
（[../archive/2026-12-archive-batch10.tar.gz](../archive/2026-12-archive-batch10.tar.gz)）。
本目录现在有 FM4/UC1 两个 design 与 CG6 一份 design、EM4 取消留档、`bugs/` 与这份
README。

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
审查报告打包在 `../archive/2026-12-archive-reviews.tar.gz`。2026-12-09 的 CG1/EX5
打包在 `../archive/2026-12-archive-batch5.tar.gz`；同日 CG2 打包在
`../archive/2026-12-archive-batch6.tar.gz`（包内文件名加 `2026-12-` 前缀）；
2026-12-10 的 PA1/CG4 打包在
`../archive/2026-12-archive-batch8.tar.gz`（包内文件名保持 `2026-12-` 前缀）；
2026-12-12 的 EM1/EM2/EM3 打包在
`../archive/2026-12-archive-batch9.tar.gz`（包内文件名保持 `2026-12-` 前缀）；
同日 FM1/FM2 全局/FM2 S4bc/FM3/DC1/SD1/RK1/EA1/EV1/VR1/MM1/DR1/UP1/CG5/CG3
15 份 completed 与 5 张截图打包在
`../archive/2026-12-archive-batch10.tar.gz`。
