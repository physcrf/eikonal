# Document 契约（目标 A → D）

> 状态：current；最后核对：2026-12-08（DP1：注解/fragment 接受嵌套路径、块内注解重映射收口；
> 审计路径与旁路表沿用 2026-12-04 的 PB1/T7/LR/BF1 复核）。
> **目标 D（当前实现）**：document 节点树是唯一存储；纯文本是只有 `text-run` /
> `line-break` 的退化 document（`text-buffer`），对象页面/Markdown 是 tree document。
> 旧的 Cluffer、`standard-buffer`、`document-adapter`、`stealth-mixin` 已在 DS1 P4
> 删除（决策与回滚条件见 §6.1，落地记录见
> git 历史）。
> 能力状态见 README.md，模型细节见 [document-model.md](document-model.md)。

> 2026-11-05（2026-11-06 对齐）：块内位置不再是永久非目标。`.md` / `.eikon` 解析到
> 同一套 document 模型（各自一棵树），格式只是 codec，位置是路径（块/单元格可寻址）。
> UD1 Stage 0–5 已落地：`.md` 树文档、块内路径、
> 可编辑块；聊天只读，折叠/选择仍用 `(消息下标 . 偏移)`。

## 0. 一句话

所有内容修改都经过 document 事务；所有内容属性只有一份权威（annotation）；
view/cache 只能从 document 派生。存储是 document 节点树：没有 Cluffer，也没有
buffer→document 的适配层。

## 1.「唯一真相」的准确含义

「唯一」指语义，不指物理存储：

| 层 | 拥有 | 不拥有 |
| :--- | :--- | :--- |
| document | 节点、位置、区间、注解、片段、事务、撤销 | 光标/滚动/折叠 |
| text-buffer backend | document 节点即正文 + 行索引 + 文件元数据（当前唯一缓冲存储） | 第二套属性/撤销语义 |
| tree backend | 节点即存储（`.md` / `.eikon`） | view state |
| view | 布局、命中、绘制、光标、选区、折叠 | 正文、内容属性 |

判定 A 是否达成，用三个测试：

1. 删掉所有 view/cache/decorations，能从 document 重建内容吗？
2. 任意命令执行完，document 撤销栈是不是只多一条？
3. text-buffer 与 tree document 是否满足同一套 document 契约（`check-document-model` /
   `check-document-paths` / `asdf:test-system "eikonal.document"`）？

## 2. 写路径规则

1. **命令边界 = 事务边界。** `execute-frame-command :around` 用
   `call-with-document-command-transaction` 包住命令；命令里的
   `document-insert/delete/replace` 都进同一事务。
2. **命令只走 document 协议。** 不直接调用 editor 的原始 item 写；需要能力检查时走
   `session-edit`（模式允许什么操作由它判断）。**命令写路径**——包括
   `:INSERT-NODES` 的粘贴——先过只读与 mode 可编辑门；`:INSERT-NODES` 可以跳过
   逐节点能力，但不能跳过只读。只读的单一答案是 `PAGE-READ-ONLY-P`（session 标志
   与 document 标志一起看，2026-11-21）。撤销按策略允许（回退不是新写），重做与
   tree 存盘在只读时拒绝。`document-editor-*` 兼容原语已迁移：写用
   `session-edit`，撤销/重做走
   `session-undo`/`session-redo`；结构命令直接交换节点，但
   `replace-top-level-block`/`move-top-level-block` 也先过同一个
   `ensure-document-editable` 门（DF1.4d）。
3. **正文只有一个写者。** `document-insert` / `document-delete` /
   `document-replace`；`text-buffer` 的行索引在 document 编辑后增量维护，没有中间
   adapter。
4. **白名单只减不增。** 目前允许两条 raw 写：
   - `code/buffer/storage/derived-buffer.lisp`：派生只读 transcript 的整体重建原语
     （`clear-buffer-text` / `truncate-buffer-at`；chat 侧不再直接写），
     撤销被显式关掉，不是用户正文。
   - `code/buffer/storage/document-cursor-edit.lisp`：text-document 后端的 text.editing
     方法定义（`insert-items` / `delete-item-*`）；扫描器按方法名命中，显式登记，
     写的是 document 协议。

   原 `dev/audits/check-command-layer.lisp` 的 T7 静态扫描已随 2026-11-23 审计收缩退役；
   运行时跨文档/事务边界由 `dev/checks/check-document-transaction.lisp` 覆盖（GT1 起）；
   原 `dev/audits/check-document-bypass.lisp` 的逐条旁路断言已随 2026-11-23 审计收缩退役，
   新增 raw 写仍必须在这里登记并写理由。读盘不再走 raw 写：`fill-text-buffer-from-stream` 在一个 document
   事务里整体替换并清历史。
5. **raw 写要标记。** 新增的临时 raw 写用带 `RAW-WRITE` 的注释标出（中英文件都可，
   后面写原因）；静态白名单扫描已退役，靠 review 与运行时断言兜底。

### 2.6 旁路表（每条都有审计）

原 `dev/audits/check-document-bypass.lisp` 曾把「不是用户正文写」但会改 document 的路径
逐条钉住；它已随 2026-11-23 审计收缩退役。跨文档/事务边界现由
`dev/checks/check-document-transaction.lisp` 覆盖，其余旁路靠 review。

| 旁路 | 在哪 | 分类 | 审计断言 |
| :--- | :--- | :--- | :--- |
| 派生缓冲区重建 | `code/buffer/storage/derived-buffer.lisp` | 派生视图（`with-undo-suppressed`） | 显式关撤销；原 T7 白名单已退役 |
| 跨 document 写（命令事务开在 A、命令改 B） | `document-insert` / `-delete` | **永久边界**：直接 `document-transaction-error` | B 的正文与 revision 都不动 |
| 直接编辑（不在命令里） | `document-insert` 的兜底 | 允许：自己开事务 | 留且只留一条撤销条目 |
| 公式多行替换 | `with-formula-edit` / 公式结构编辑 | 命令级事务，非 document 节点写路径 | `check-formula-nodes`（包仓库）+ K1d |

**跨文档写为什么不做**：document 事务是单文档的（`*document-transaction*` 一个全局，
跨文档嵌套直接 `document-transaction-error`）。一条命令要原子改两个缓冲区就得引入
多文档事务与跨缓冲区回滚，这是「明确不做」的项。命令因此只应写当前缓冲区；派生投影
（聊天 transcript）要在命令事务开着时重建，必须显式走
`call-with-document-transaction-suspended` 挂起外层事务，不能靠「悄悄不记撤销」。

### 2.6.1 写路径表（Q1-C2）

**目标**：把「所有会改 document 的路径」列全，逐项标清楚是不是事务；审计从「静态扫
raw 写」升级成「静态扫 + 运行时逐条数事务」。

| # | 写路径 | 入口 | 是否事务 | 运行时断言 |
| :--- | :--- | :--- | :--- | :--- |
| 1 | 命令内的编辑 | `session-edit` / `call-with-document-command-transaction` | 是（一条命令一个事务、一个撤销条目） | `check-document-transaction`：revision +1、undo +1、通知 1 次（原 `check-document-bypass` 已删） |
| 2 | 命令外直接写 | `document-insert` / `-delete` / `-replace` | 是（自己开事务） | 同上 |
| 3 | 注解写入 | `document-add-annotation` / `document-clear-annotations` | 是 | 同上（`simple-document` 上 revision 也 +1） |
| 4 | 跨 document 写 | 在别的文档事务开着时 | **拒绝**（`document-transaction-error`，永久边界） | `check-document-transaction`：B 的正文与 revision 都不动、A 的 revision 不动 |
| 5 | 公式结构编辑 | `NOTE-DOCUMENT-OBJECT-EDIT`（原地 object-edit，`WITH-FORMULA-EDIT`） | 是（命令事务内的对象编辑）；presentation replace / `formula-replace-in-document` 仍走 `session-edit :insert-object` 换节点 | `check-formula-nodes` / `check-formula-undo`（包仓库） |
| 6 | 公式打字（原地 object-edit） | `NOTE-DOCUMENT-OBJECT-EDIT`（revert/redo 闭包，`:key` 合并，可带 `:node-index`） | 是（命令事务内的对象编辑）；**不是**节点写路径 | `check-formula-inline` / `check-formula-undo`（包仓库） |
| 7 | 测试与探针直接改 buffer | `check-*` 里的 `fill-text-buffer-from-stream` 等 | 否（读入不算编辑） | 各审计自己清历史（`document-clear-undo-history`） |

**例外白名单**（只减不增；T7 静态扫描已退役，下面保留为当前边界说明）：

| 文件 | 上限 | 为什么 |
| :--- | :--- | :--- |
| `code/buffer/storage/derived-buffer.lisp` | 4 | 派生 transcript 重建：撤销被显式关掉，不是用户正文；C2 收成一处显式 API |
| `code/buffer/storage/document-cursor-edit.lisp` | — | text-document 的 text.editing 方法定义；扫描器按方法名命中，显式登记 |

**C3（公式多行替换）已拆成两行**：结构编辑与打字现在都走第 5/6 行的原地
object-edit；换节点只保留给 presentation replace / `formula-replace-in-document`。
真正要补的对照测试在公式包里，不在核心。

### 2.6.2 GUI 直接 document 写路径判定（DF1.4d，2026-12-15）

| 写路径 | 位置 | 判定 |
| :--- | :--- | :--- |
| 常规命令编辑 | 绝大多数 GUI 写命令经 `session-edit` | 有意；只读与 mode 可编辑门都在 `ensure-document-editable` |
| 结构命令（标题/列表/代码语言/块交换） | `document-structure-actions.lisp`、`document-structure-move.lisp` | **原缺口，已收口**：直接交换节点前先过 `ensure-document-editable`；`dev/probes/check-structure-read-only.lisp` 9/0 |
| 编辑器 agent bridge | `editor-edit-apply.lisp`、`editor-tools.lisp` | 有意；`%ensure-editor-edit-writable` 走 `page-read-only-reason`，且自己开目标文档事务 |
| 粘贴/剪贴板注解 | `document-yank.lisp` | 有意；正文先走 `session-edit`，注解在同一事务内补写，只读时插入已被拒绝 |
| query-replace | `isearch-query-replace.lisp` | session 路径走 `session-edit`；只有无 session 的旧 `current-buffer` 路径直接 `document-replace`，属于 legacy buffer fallback，不是 document-surface 只读页路径 |
| 旧 buffer 命令与底层 helper | `base/delete-table.lisp`、`base/document.lisp`、`chat/chat-input.lisp` | legacy buffer/fundamental 层；document-surface 只读页用 `document-surface-table`（不继承 `fundamental-table`），不从这里取键。文件装载/回退和派生视图重建属于基础设施写，调用方显式处理只读标志 |
| 探针状态恢复 | `platform-ui.lisp` 的 `%restore-input-state-in-frame` | 只给测试/探针恢复输入；不是用户命令 |
| `document-editor-*` 兼容原语 | `document-editor-commands.lisp` | 已改为 `session-edit` / `session-undo` / `session-redo`；只读时写与重做拒绝，撤销允许 |

结论：当前 document-surface 只读页的用户写入口全部经过只读门；仍需保留的直接层路径
只有 legacy buffer/fundamental 层、文件/派生重建设施和测试探针，不构成新的用户编辑
入口。DF1.4d 的结构命令缺口由新探针和 `make test` 共同覆盖。

## 3. 属性权威

- **内容属性**（bold/italic/code/link/`:PRESENTATION`）→ annotation；tree 的不可变
  节点把属性放在节点 attrs。
- **view 状态**（语法颜色、诊断、折叠）→ decoration/cache，可丢、可重建，不写页面。
- **一个属性只能有一个写者。** decorations 只能是 annotation 的派生投影；不能再存
  一份内容属性或一份可写 span 列表。

## 4. 存储实现契约

只有一种存储语义（document 节点树），两个落地类型：

- `text-document` / `text-buffer`：行级节点 + 增量 line-start 索引；**位置可以落在
  text-run 内部**（光标就在那里），行内位置翻译成行编辑；纯文本写出按行补换行。
- `simple-document` / tree document：块与行内对象都是节点；`.md` / `.eikon` 用它。
  位置可以落在 `text-run` 内部（与 text-buffer 同一份契约）：编辑层把 run 拆成
  prefix/suffix 再替换，并按 run 内规则重映射注解（见 `simple-document-edit.lisp` 的
  `%simple-insert-in-run` / `%simple-delete-span`）。位置落在非文本节点上时 offset
  必须为 0，越界仍报 `document-boundary-error`。
  **注解与 fragment 接受嵌套路径（DP1.1）**：端点必须是 gap（text-run 允许
  `0 ≤ offset ≤ 长度`）；块内范围的 fragment 切该块的孩子序列；fragment 把某个块当成
  单个节点时，块内注解不可表示、取片段时丢弃。**块内注解的编辑重映射只有一条规则
  （DP1.2）**：`MAKE-BLOCK-EDIT-ANNOTATION-MAPPER`（document 层）+ position 端点函数，
  会话层只选块/run，不再有第二套 annotation→annotation 平移。
  `DOCUMENT-INSERT` / `-DELETE` / `-REPLACE` 仍是根级（D3 不变）。

两者都必须实现：

- 读：`document-nodes`、`document-position`、`document-node-at`、annotation 查询；
- 写：`document-insert` / `document-delete` / `document-replace`（一个事务、一次通知、
  一条撤销）；
- 事务：`current-document-transaction`、`document-note-edit`、undo/redo；
- 位置：`(line,column) ↔ document-position` 双向换算（text-buffer）。

覆盖：document tests（text 存储）、`check-document-model` /
`check-document-paths`（节点/位置/事务）、`check-document-transaction`（跨文档/事务边界；原 `check-document-bypass` 已删）。
DS1 P1 的双 backend conformance 审计已在 P4 删除——没有第二个后端可对拍，同一组断言
改为直接钉在当前实现上。

## 5. 迁移阶段

> 本节是**目标 A** 的迁移阶段（2026-11-02 完成）。DS1 的 P0–P4 是另一组阶段
> （存储换节点），见 git 历史 §4；
> 两处的 P 编号不要混用。

| 阶段 | 工作 | 状态 | 出口 |
| :--- | :--- | :--- | :--- |
| **P0** | 契约 + 写路径审计 + 基线 | ✅ 2026-11-02 | `check-document-write-paths` 进当时的 audit 门禁（2026-11-30 已拆），0 个无白名单写（该审计后并入 `check-document-bypass`） |
| **P1** | 关闭事务外写路径 / 确认派生 buffer 的定位 | ✅ 2026-11-02 | transcript 归为派生只读 view；0 个未声明写；命令事务由 `check-document-transaction` 覆盖 |
| **P2** | 单一属性权威 | ✅ 2026-11-02 | buffer 的 decoration 是 annotation 存储；text-run 不重复存属性；Markdown 行级 decoration 是从文本派生的 cache |
| **P3** | 布局按节点 | ✅ 2026-11-02 | 编辑面/文档窗口走 `typeset-document`；typesetting 不依赖 Cluffer；软换行仍是行粒度（记录在 §6） |
| **P4** | 删回落 / 发布 | ✅ 2026-11-02 | Cluffer undo 引擎与 `undo.lisp` 已删；`check-undo` 改为 document 事务；`document-edits.lisp` 当时只留原始编辑记录（DS1 P4 已并入 document 协议并删除） |

P4 收尾时删掉了 `code/base/undo.lisp`（旧撤销组、回放、第二套历史）。DS1 P4
（2026-11-10）又把 `document-edits.lisp`、`standard-buffer` 的引导填充一并删掉：
读盘走 `fill-text-buffer-from-stream`（document 事务 + 清历史），整体重建走
`derived-buffer.lisp` 的两个原语。

### 5.1 块内位置（UD1，已落地 2026-11-05）

块内 node-index 与顶层 position 的映射不再是永久非目标：位置是路径
`(child-index … . offset)`，表格单元格/代码行可寻址。聊天只读，折叠/选择用
`(消息下标 . 偏移)`，不构成新的块内位置语义。见
UD1。

## 6. 非目标

> 2026-11-09（DS1 P0，G0）：**撤销「不把存储换成节点（目标 B）」**。本契约选择
> **目标 D**：document 节点树做唯一存储，Cluffer 在 DS1 G3 之后删除；决策、收益/代价
> 与回滚条件见 §6.1。实施计划与门槛见
> git 历史。

仍然成立的非目标（永久边界）：

- 不做 per-character node。纯文本是**行级**节点（一行一个字符串或
  `text-run` + `line-break`），不是一字一节点；DS1 §5
  的 fallback 也不允许往这个方向换性能。
- **软换行是行粒度（永久边界）**：每个源码行投影成 line-break 节点，
  `typeset` 按硬换行分段；Markdown 的软换行不做成语义节点。裁决：**不实现** document
  position 级软换行（那是另立任务的大工程），把「一行 = 一个节点」写成永久边界。
  推论：`C-a`/`C-e`/`↑`/`↓`/isearch\` 这些按行工作的命令**不许**把「可视行」当成
  document 不变量；要软换行请走 surface 的视觉行映射，不要往 document 里塞
  soft-break 节点。原 `dev/audits/check-document-bypass.lisp` 曾断言 400 字符的一行仍是一个节点；
  该审计已随 2026-11-23 审计收缩退役，这条永久边界保留为评审约定。
- 不做 CRDT / 协同编辑。
- 不做跨缓冲区原子编辑。
- \~\~不做「没有 conformance、没有基准」的大爆炸切换：G1 之前不开 G2，G2 之前不删
  Cluffer。\~\~（DS1 的过程约束，已按 §6.1 执行完毕；2026-11-10 P4 删除了 Cluffer。）

已撤销的非目标：

- ~~不把存储换成节点（目标 B）；Cluffer 保留。~~（已撤销）→ 目标 D：document 为唯一存储。

### 6.1 G0 决策：目标 D（2026-11-09，已于 P4 实施完成）

> 以下保留决策当时的论证与回滚条件；P4 已于 2026-11-10 完成，Cluffer /
> `standard-buffer` / `document-adapter` / `stealth-mixin` 均已从树里删除。

**为什么 §6 原来那条不再成立。** 目标 A（2026-11-02）的隐含前提是「cluffer 能装下
所有 Lisp 对象，复杂对象有自己的子编辑面，光标能轻松进入」。实现不是这样：
cluffer 只装扁平 item（字符、换行、`inline-object`）；表格/列表/代码块是
`simple-document` 的 block 树；`document-adapter` 只接受 text / line-break /
inline-object，block 直接拒绝；光标进表格走 document 的 path 位置，不是 cluffer
item。也就是说「cluffer 统一对象序列 + 光标进任意容器」从未存在，双 backend 实际是
两套坐标：`(line,column)` 与 `(path . offset)`。保留 Cluffer 的代价是 3,476 行存储
- 76 行 stealth mixin + adapter 的 block 拒绝 + 两处 raw 写白名单 +
completion/isearch/platform 的长期特判（P0 盘点见 DS1 §6.1，2026-11-09 实测活代码
仍有 239 处 `cluffer:`、26 处 `buf:`、66 处 `edit:point`）。

**目标 D 的收益。** 一个存储（节点树；纯文本是只有 `text-run` / `line-break` 的退化
document）、一个位置 `(path . offset)`、一个光标（document cursor）、一个事务/撤销
（一次命令只多一条根撤销）、一个布局入口（`typeset-document`）、一个通知源
（document revision）；嵌套容器天然支持，不再有「buffer 装不下表格」；删除
cluffer、stealth-mixin、adapter 的 block 拒绝与两处 raw 写白名单。

**代价与风险。** `text-editing` 的 point/site 适配要重写（6,742 行；`edit:point`
66 处、`move-cursor-to-line` 58 行）；按行命令（C-a/C-e/↑/↓/isearch）要改用 document
位置 + 视觉行映射，软换行边界不能破；buffer 语义（read-only / modified /
file-format / 懒布局 / properties / 文件名元数据）要逐项迁移；Markdown 源码保真
在 G6 前由 codec raw span 承担，G6 起改由 source 模式承担，document 模式只保证
canonical 语义，不能指望换存储顺手解决；100k 行的大文本性能与内存要过
DS1 §5 的门槛。P0 已量到：cluffer 100k 行打开 3.74s、isearch 3.26s 且默认 1GB 堆
直接耗尽——这两项是 D 必须改善或至少不劣化的硬点。

**回滚条件。** G1 要求 conformance 双 backend 一致且基准达标（或 DS1 §5 的 fallback
方案被接受）。若 G1 失败、且 fallback（`text-line` 一行一个字符串 / rope /
懒索引分块）也失败，则**回到目标 A**：保留 Cluffer，记录失败场景与数字，不硬推；
P0 的 conformance 套件与基准脚本保留，作为下一次决策的证据。G2 之前不删 Cluffer，
所以回滚只需回退代码，不需要回退数据。

## 7. 相关

- 模型：[document-model.md](document-model.md)
- 状态：README.md
- 检查：dev/checks/ 的 document model / transaction（原 `check-document-bypass` 已删）
