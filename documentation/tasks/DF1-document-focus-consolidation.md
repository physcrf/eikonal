# DF1 document / focus 模型成熟度收口

> 状态：**completed（待效果确认，2026-12-15；DF1.1–DF1.5 已全部收口）**。
> 依据：2026-12-14 对 [document-model.md](../document-model.md) 与
> [focus-model.md](../focus-model.md) 的交叉评审，及同期
> `make test` 的输出（纯层套件全绿、4 个核心检查共 388 条 0 失败）。
> 开窗时一次只做一个 §3 切片，按 §4 验收，结果在 §5 记账。

## 1. 为什么是这组切片

评审判定：

- **document 模型接近稳定层**：单一节点树、缝隙位置、事务/撤销、注解随编辑
  映射、revision/edit-epoch/对象 revision 的失效规则都有明确落点；剩下的问题
  集中在“同一套模型、不同 backend 能力不一致”和几处注解/写路径接缝。
- **focus 模型设计完整、运行时收口不足**：context 图 / active path / scope 与
  modal 代数已经落地，但文档自己的快照仍是 15 条 done、14 条 probe、2 条
  deferred；FM4 带偏差（活窗 L3 未跑；公式 GUI 方向键已接但绕过
  `formula-editor-move`，由 [MC3](MC3-math-cursor-gui-path.md) 收口；表格已有
  Tab 单元格导航与纵向移动探针，GUI 命中与其余方向单位待核对；`binding-stack`
  兼容缓存仍在）。
- **主要风险不在分层，而在最薄的验收面**：纯层探针与活窗 GUI 之间还有一段
  没有闭环的路径；同时文档已出现数字漂移（焦点 port 写点文档写 13 处，
  [check-focus-port-writes.py](../../dev/probes/check-focus-port-writes.py)
  的 `--list` 当前报 total 0）。

本任务只做**收口**，不再增加抽象层。多光标、跨 buffer 事务、协同编辑等战略
能力先做明确决定；需要实现时另开任务。

## 2. 目标与非目标

目标：

1. 文档与探针/脚本的数字口径一致，漂移可复查；
2. focus 的 FM4 偏差和横向验收（异步、golden/fuzz/性能）闭环；
3. document 的能力矩阵与注解/写路径语义有显式合同；
4. 多光标、跨 buffer 事务、协同编辑、跨 frame 历史给出明确的不做/后做决定。

非目标：

- 不重写 context 图，不新增第二套焦点状态；
- 不把 `.md` source/raw 第二份文本的审计并入本任务（markdown 仓另开窗口）；
- 不新增永久门禁；探针按 [no-gates.md](../no-gates.md) 按需跑；
- 不在本任务里实现尚需战略决定的新能力。

## 3. 切片

| 切片 | 状态 | 依赖 | 出口/证据 |
| :--- | :--- | :--- | :--- |
| DF1.1 数字与文档漂移收口 | completed（未提交） | 无 | 当前口径 0/18/441/45/16-14-1（DF1.2c/3a 后）与探针一致；`make doc-refs` 通过 |
| DF1.2 focus 运行面收口 | completed（未提交） | MC3.1/3.2（仅公式部分） | 2a GUI 证据、2b 活窗焦点证据、2c 只读投影冻结（基线 23→18）已落 |
| DF1.3 focus 横向验收与导出面 | completed（未提交） | DF1.2 | C22 异步矩阵/探针、C24 QA 记录、导出面冻结在 441 已落 |
| DF1.4 document 接缝合同 | completed（未提交） | 无 | [document-model.md](../document-model.md) §2.1.2/§2.4/§2.8、[document-contract.md](../document-contract.md) §2.6.2；fragment/revision 测试与结构只读门探针 |
| DF1.5 能力边界决定 | completed（未提交） | 无 | [document-model.md](../document-model.md) §7.1、[focus-model.md](../focus-model.md) §11.2 |

### DF1.1 数字与文档漂移收口

- [focus-model.md](../focus-model.md) §0、§5.3、§6.2、§14 仍写
  `port-keyboard-input-focus` 写入点 13 处；当前
  `python3 dev/probes/check-focus-port-writes.py --list` 报 total 0，改为以探针
  输出和核对日期为准（§14 的历史记录如保留原值，也要标明是历史口径）。
- 同一口径核对：`frame-binding-stack` 引用数（
  `python3 dev/probes/check-focus-binding-legacy.py --list`，当前基线 23（DF1.2c 冻结后 18）；脚本按
  `git ls-files` 扫描，需跳过工作区已缺失的文件）、导出面（当前
  [dev/focus-exports.txt](../../dev/focus-exports.txt) 441）、context 写入点
  （[dev/focus-context-writes.json](../../dev/focus-context-writes.json) 45）、
  §7.1 的 C 状态计数。凡写进文档的易变数字，旁边写命令或脚本出处。
- 不新增门禁；不改探针口径来“凑”文档。

验收：文档中的数字都能用文中命令在当时工作树复现；`make doc-refs` 通过。

### DF1.2 focus 运行面收口

分三小片，依次做：

- **DF1.2a 表格/公式 GUI**：纯层 navigable 已有；表格已有 Tab/Shift-Tab 的
  surface 单元移动入口和纵向移动回归探针，本片核对 GUI 命中与剩余方向单位，
  缺什么补什么。公式方向键在 UC1.5 后已接入 GUI，但语义绕过
  `formula-editor-move`，由 [MC3](MC3-math-cursor-gui-path.md) 收口；本片在
  MC3.1/3.2 后只验公式 scope 与剩余 GUI 联动。证据：真实窗口或离屏 frame +
  走 surface 入口的探针（表格用 `check-child-focus-routing` /
  `check-table-cell-tab` / `check-table-cell-up-down`，公式用 MC3 的新 GUI 路径
  探针）；`check-focus-table` / `check-focus-formula` 只作纯层 scope 证据，不
  单独作为 GUI 完成依据。
- **DF1.2b FM4 活窗 L3**：按评审判定补跑并留证据，至少覆盖
  A→公式→B→表格→A 的挂起/恢复、选区/goal、OS 焦点丢失/恢复、modal 关闭。
  证据：活窗验证记录 + `check-focus-binding` / `check-focus-transition` /
  `check-multi-frame-focus`（检查名以实际输出为准）。
- **DF1.2c `binding-stack` 收尾**：在 2a/2b 完成后，把
  `frame-binding-stack`（[code/focus/transaction.lisp](../../code/focus/transaction.lisp)）
  的剩余用途要么删除，要么限定为只读投影并在代码/文档写死；不再保留第二份
  可写 active 状态。

验收：真实交互证据通过；不新增 context 写点；纯层套件与相关 `check-focus-*`
探针通过。没有活窗或离屏 frame 证据不判 GUI 完成。

### DF1.3 focus 横向验收与导出面

- **DF1.3a C22 异步**：列出问题框、M-x provider、补全、isearch、ask-pane 的
  pending/queue/timeout/cancel 与“五个关闭来源谁赢”；把 generation 丢弃过期
  回调写成矩阵并补探针。
- **DF1.3b C24 QA**：golden screenshot/record（亮/暗主题、DPI、pane 宽度）、
  随机事件 fuzz、10MB + 4 分窗与 1000+ 候选的延迟记录；对比度/HiDPI/RTL 的
  抽样检查。只记录预算，不设永久门禁。
- **DF1.3c 导出面**：当前 441 个导出符号；runtime 闭环后按文档承诺拆
  `eikonal.focus.internal`，拆之前新增导出必须更新
  [dev/focus-exports.txt](../../dev/focus-exports.txt) 并说明理由。

验收：C22/C24 的每项有结果或明确的 CANNOT_CHECK；导出面变更只降不升（除有
理由的新协议）。

### DF1.4 document 接缝合同

- **DF1.4a fragment 注解**：整块作为 fragment 节点时块内注解会被丢掉（见
  [document-model.md](../document-model.md) §2.4）；定策略（拒绝/保留/显式丢弃）
  并落测试。
- **DF1.4b 注解 revision**：text-buffer 的 decoration 写入不前进 revision，
  simple/tree document 的注解会；统一语义或把 backend 差异写进合同并补缓存
  测试。
- **DF1.4c backend 能力矩阵**：把 text-buffer / tree × 块、嵌套位置、嵌套注解、
  跨容器编辑、fragment、事务的差异写成一张表（放
  [model-and-interaction.md](../model-and-interaction.md) 或文档模型合同），
  每格有测试或明确的“不支持”。
- **DF1.4d 只读写路径**：GUI 里仍有直接调 `doc:document-*` 的路径（如
  editor-edit-apply/delete-table），而 `session-edit` 走 `ensure-document-editable`；
  撤销在只读页被有意允许、重做被拒绝（`session-undo`/`session-redo`）。逐条判定
  这些直接写路径是有意（写进合同）还是缺口（补测试/收口）。

验收：每个决定都有测试或文档合同；不静默丢数据；`make test` 绿。

### DF1.5 能力边界决定

只写决定，不改实现：

- 同一 view 多光标同时编辑：当前单 active binding/单活动 caret 不支持；是否
  做、何时做，写清；
- 跨 buffer 事务：当前是永久边界；是否继续保持；
- 协同/多线程写：当前单线程归属；是否明确不做；
- cross-frame manager / 全局 history：当前 per-frame 且推迟；是否保持。

验收：决定落到 README、[focus-model.md](../focus-model.md) 或
[document-model.md](../document-model.md) 的显式段落；需要实现的能力另开任务
（先 design，不直接开工）。

## 4. 验收口径

- 每个切片以真实证据收口：命令输出、探针结果、活窗或离屏 frame 截图/记录；
  只写“应该可以”不算。
- 纯层变化跑 `make test-fast` / 相关探针；命令层和 GUI 变化跑 `make test`，
  GUI 行为另留活窗证据；文档变化跑 `make doc-refs`。
- 不新增永久门禁；数字和预算以 §5 的当日输出为准。
- 默认一次只推进一个切片；显式并行的切片按任务 README 的共享协议规则记录。
  完成后在 §5 记账，并把状态更新到任务索引。

## 5. 结果

### DF1.1 数字与文档漂移收口（2026-12-14，未提交）

改了哪些文件：

- [focus-model.md](../focus-model.md)：`port-keyboard-input-focus` 写入点改为
  2026-12-14 复核的 0 处，旧 13 处只作历史；`frame-binding-stack` 23 引用补命令
  出处（DF1.2c 冻结后基线 18）；导出面 441、context 写入 45 补命令/基线出处；§7.1 当时标注 15 done / 14 probe
  / 2 deferred（DF1.3a 后为 16/14/1）；同步 MC3 后的表格/公式 GUI 覆盖口径。
- [check-focus-writes.py](../../dev/probes/check-focus-writes.py)：跳过 `git
  ls-files` 里工作区已删文件（与 port-writes / binding-legacy 一致）。

命令与数字：

- `python3 dev/probes/check-focus-port-writes.py --list` -> total 0。
- `python3 dev/probes/check-focus-binding-legacy.py --list` -> total 23；
  `--strict` 通过。
- `wc -l dev/focus-exports.txt` -> 441。
- `python3 dev/probes/check-focus-context-writes.py --strict` -> 基线 45 通过。
- `python3 dev/probes/check-focus-writes.py --strict` -> 基线 4 通过。
- `make doc-refs` 失败 0；`make test` 核心检查 388/0，TEST-OK。

遗留：无（DF1.1 收口）；DF1.2–DF1.3 仍待开窗。

### DF1.2a 表格/公式 GUI（2026-12-15，未提交）

本片无新增实现，核对并固定现有 GUI 证据：

- 表格：`check-table-cell-tab` **9/0**、`check-table-cell-up-down` **14/0**
  （含真实 frame 版面路径）、`check-child-focus-routing` **16/0**。
- 公式：新增的 [check-formula-key-path.lisp](../../dev/probes/check-formula-key-path.lisp)
  **5/0**（实际 SDL 方向键走 main editor 命令循环），
  [check-formula-surface-move.lisp](../../dev/probes/check-formula-surface-move.lisp)
  **19/0**（字符/算符/分式/矩阵/边界/嵌套/Esc）。
- GUI 命中侧：`check-surface-accept` 10/0、`check-object-hit-test` 11/0 已通过；
  不是纯层 navigable 证据。

#### DF1.2b FM4 活窗 L3（2026-12-15）

- 子环境挂起/恢复：[check-focus-child-restore.lisp](../../dev/probes/check-focus-child-restore.lisp)
  **12/0**（表格 cell A→B→A、公式 focus-state 恢复与失效回退）。
- A→B→A、选区 anchor/active/goal、OS 焦点丢失/恢复：
  [check-focus-binding.lisp](../../dev/probes/check-focus-binding.lisp) 离屏 **22/0**，
  真实 X11 窗口复跑 **22/0**。
- 分窗点击、问题框 modal 关闭、M-x 关闭：
  [check-focus-transition.lisp](../../dev/probes/check-focus-transition.lisp) 离屏
  **16/0**，真实 X11 窗口复跑 **16/0**。
- 多 frame OS-active 路由：[check-multi-frame-focus.lisp](../../dev/probes/check-multi-frame-focus.lisp)
  离屏 **10/0**，真实 X11 窗口重跑 **10/0**（首跑偶发并发启动
  `UNBOUND-SLOT PANE-FOREGROUND`，立即重跑通过；未能定位，留作风险）。
- 以上 A→公式/表格与 A→B→A 证据分散在两个现有探针；X11 运行的新进程均实际显示
  了窗口。

遗留：DF1.2c（见下节）。

### DF1.2c binding 投影冻结（2026-12-15，未提交）

- 选择“只读投影”而不是删字段：`focus-frame` 的 binding 叶子缓存改为外部
  reader（`FRAME-BINDING-STACK`），唯一内部写入口是 `%INSTALL-FRAME-BINDINGS`；
  其余位置只读，context active path 仍由 focus manager 管。
- 外部 `(setf (frame-binding-stack ...))` 已不再存在；`%SWITCH-BINDING` 的
  push/pop/replace/undo 都走内部安装器。
- 引用棘轮：`check-focus-binding-legacy.py` 23→**18**，baseline
  [dev/focus-binding-legacy.json](../../dev/focus-binding-legacy.json) 同步降为 18，
  `--strict` 通过。
- 纯层测试新增 `binding-projection-is-read-only`（锁定 public reader 无 setf、
  内部安装器存在）；`check-focus-protocol` **23/0**。
- 焦点回归：`check-focus-binding` 22/0、`check-focus-transition` 16/0、
  `check-focus-child-restore` 12/0、`check-focus-shadow` 20/0、
  `check-focus-unification` 33/0。
- 套件：`make test-fast` 539/0、`make test` 388/0；`make doc-refs` 0。

遗留：无（DF1.2 收口）。

### DF1.3a 异步赢家矩阵（2026-12-15，未提交）

- [focus-model.md](../focus-model.md) §5.7.1 新增问题框、M-x provider、补全、
  isearch、ASK-PANE 的 pending/queue/timeout/cancel 与五关闭来源矩阵，并记录
  generation/stale 防护；C22 从 deferred 移到 done。
- 新探针
  [check-focus-async-matrix.lisp](../../dev/probes/check-focus-async-matrix.lisp)
  **17/0**：generation 丢旧回调、cancel/timeout 先到不覆盖、settle 只写一次、
  completion token 派生；已进 `run-all.sh`。
- 表面回归：问题框 `check-question-focus` 48/0、ASK-PANE `check-ask-pane`
  12/0、超时 `check-ask-async` 4/0、M-x `check-mx-focus` 11/0、isearch
  `check-isearch-focus` 19/0、补全 `check-completion-focus` 16/0。
- 现状记实：当前生产路径真正接 `async-session` 的是补全；问题框/ASK-PANE 用
  一次性终态和 pane-state handle 防旧 watcher 重入；M-x provider 与 isearch 是
  同步实现，无异步过期回调（M-x 的“异步返回”当前为 N/A，若接入须复用
  `async-session` generation）。

遗留：DF1.3b（见下节）、DF1.3c 导出面。

### DF1.3b C24 QA 记录（2026-12-15，未提交）

结果表落在 [focus-model.md](../focus-model.md) §5.10.1；每项有结果或显式
CANNOT_CHECK，不新增门禁。

- 同状态 golden：`check-focus-golden` 5/0；临时加载 `eikonal-light` /
  `eikonal-dark` 各 5/0；窄 pane 720×910 变体 5/0。
- 纯层 fuzz：`check-focus-fuzz` 6/0（200 步，seed 20261212）。
- 延迟：`check-focus-latency` 8/0，分窗点击/问题框/M-x 六组 p95 均 <200ms；
  最大为问题框打开 25.7ms。
- 压力：`check-focus-bench` 10MB + 4 view + 1000 行 picker；key→caret+delta
  p50 0.88µs，1000 行 picker 打开/关闭 p50 248µs、过滤 p50 173µs、滚动
  1.19µs；每键不构造 transition/plan。
- 主题/几何：`check-theme-fonts` 26/0、`check-resize-caret` 11/0、
  `check-picker-i18n` 4/0。
- 显式 CANNOT_CHECK：跨主题/DPI/宽度的归一化 golden、混合 GUI 事件 fuzz、
  真实 4 分窗 GUI 压力、对比度比率、RTL 实际排版；不以通过伪装。

遗留：无（DF1.3 收口）。

### DF1.3c 导出面冻结（2026-12-15，未提交）

- 决定冻结而非在本轮拆 `eikonal.focus.internal`：导出面保持 **441** 个符号，
  [dev/focus-exports.txt](../../dev/focus-exports.txt) 不变；不再新增 public
  导出，runtime 闭环后需要时再拆。冻结期任何新增/删除仍必须显式更新 baseline
  并说明理由（写进 [focus-model.md](../focus-model.md) §8/C31）。
- 验证：`wc -l dev/focus-exports.txt` = 441；`check-focus-protocol` **23/0**，
  其中导出面基线一致、无 `%` 内部前缀、`eikonal.api` 分层通过。

遗留：无（DF1.3c 收口；DF1 全部切片完成）。

### DF1.4a/b/c document 接缝合同（2026-12-15，未提交）

- **DF1.4a fragment 注解**：策略已在 [document-model.md](../document-model.md)
  §2.4 写死：根级 fragment 把整块当一个节点，块内注解无法表示，取片段时显式
  丢弃；嵌套 fragment 保留并重定基。新增
  [protocol.lisp](../../code/document/test/protocol.lisp) 的
  `root-block-fragment-drops-inner-annotations` 直接锁住两条路径。
- **DF1.4b annotation revision**：[document-model.md](../document-model.md) §2.8
  已有后端差异合同；扩展现有
  [in1-annotation-revision.lisp](../../dev/probes/in1-annotation-revision.lisp)，
  加测 text-buffer 的 `add-decoration` 推进 `decoration-change-serial`。
  探针 **12/0**。
- **DF1.4c backend 能力矩阵**：[document-model.md](../document-model.md) §2.1.2
  新增 text-buffer/text-document 与 tree/simple-document 的能力矩阵（块、嵌套
  位置、嵌套注解、跨容器、fragment、事务、annotation revision），不支持项明确
  标为拒绝或边界。

验证：`make test-fast` 536/0，`make test` 核心检查 388/0，`make doc-refs` 0 失败。

#### DF1.4d 只读写路径审计（2026-12-15，未提交）

- 审计表落在 [document-contract.md](../document-contract.md) §2.6.2：常规命令走
  `session-edit`；agent edit bridge 自身有 `PAGE-READ-ONLY-P` 门；粘贴注解在
  `session-edit` 的同一事务内；legacy buffer/fundamental 命令、文件装载/派生
  视图重建和探针恢复不属于 document-surface 用户编辑入口。
- 确认并修掉一个真实缺口：标题/列表/代码语言通过
  `replace-top-level-block`、块交换通过 `move-top-level-block` 直接改节点，而
  这些命令在 `global-table`，只读页也能从 M-x 调。两处入口现在先过
  `ensure-document-editable`。
- 新探针
  [check-structure-read-only.lisp](../../dev/probes/check-structure-read-only.lisp)
  覆盖只读标题升降/块交换拒绝、document 不变，以及只读页 undo 允许 / redo
  拒绝；**9/0**，已进 `run-all.sh`。
- 回归：`check-block-move-undo-live` **8/0**；`make test` 核心 **388/0**。
- 合同旧句「`document-editor-*` 兼容原语仍直接走 document 层」已过期，按实际
  `session-edit` / `session-undo` / `session-redo` 路径改正。

遗留：无（DF1.4 收口）。

### DF1.5 能力边界决定（2026-12-15，未提交）

在 [document-model.md](../document-model.md) §7.1 写入四项明确边界，并在
[focus-model.md](../focus-model.md) §11.2 对齐推迟项：

- 同一 view 多光标同时编辑：不支持，需要时另开 design 任务；
- 跨 buffer 事务：保持永久边界，不承诺一条事务/undo 回滚多个 buffer；
- 协同/多线程写：当前单线程归属，后台命令必须 marshal 到 frame 线程；
- 跨 frame manager / 全局 history：保持 per-frame。

`make doc-refs` 通过。无代码改动。

遗留：无（DF1 全部切片收口；交叉仓 pin/冷启动仍按提交后规则处理）。

## 6. 风险与不做

- 本任务不把 focus 的“设计完成”写成“运行时完成”；活窗 L3、异步与 QA
  的延期项必须先销账或明确接受。
- `frame-binding-stack` 的清理可能牵动 GUI 焦点恢复；必须在 DF1.2a/2b 有证据
  后再做，不能为了删字段破坏当前交互。
- 不把 `.md` raw/plain 第二份文本的跨仓审计混入本任务；那属于 markdown 包的
  单独窗口。
- 不把 DF1.5 的决定当成实现承诺；需要新能力的另立 design 任务。
