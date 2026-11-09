# Document 契约（目标 A → D）

> 状态：current；2026-11-06（UD1 块内位置已落地）。
> **目标 A**：document 是唯一编辑契约与语义真相；文本后端（Cluffer）是私有存储，
> 不是第二套语义。**2026-11-09（DS1 P0，G0）：存储也换成 document 节点（目标 D）**，
> 见 §6.1；G2 之前实现仍是目标 A。迁移阶段见 §5（目标 A，已完成）与
> [tasks/DS1-single-storage.md](tasks/DS1-single-storage.md)（目标 D，P0–P4）；
> 能力状态见 [status.md](status.md)，模型细节见 [document-model.md](document-model.md)。

> 2026-11-05（2026-11-06 对齐）：块内位置不再是永久非目标。`.md` / `.eikon` 解析到
> 同一套 document 模型（各自一棵树），格式只是 codec，位置是路径（块/单元格可寻址）。
> [UD1](archive/2026-11-UD1-unified-document.md) Stage 0–5 已落地：`.md` 树文档、块内路径、
> 可编辑块；聊天只读，折叠/选择仍用 `(消息下标 . 偏移)`。

## 0. 一句话

所有内容修改都经过 document 事务；所有内容属性只有一份权威（annotation）；
view/cache 只能从 document 派生。过渡期内 Cluffer 仍是文本存储，但任何写都必须经过
`code/base/document-adapter.lisp`；DS1 P4（G3 之后）删除 Cluffer。

## 1.「唯一真相」的准确含义

「唯一」指语义，不指物理存储：

| 层 | 拥有 | 不拥有 |
| --- | --- | --- |
| document | 节点、位置、区间、注解、片段、事务、撤销 | 光标/滚动/折叠；文本存储实现 |
| buffer backend | Cluffer 文本存储、节点投影、位置换算（**过渡期实现**，DS1 P4 删除） | 第二套属性/撤销语义 |
| tree backend | 节点即存储（DS1 后成为唯一存储） | view state |
| view | 布局、命中、绘制、光标、选区、折叠 | 正文、内容属性 |

判定 A 是否达成，用三个测试：

1. 删掉所有 view/cache/decorations，能从 document 重建内容吗？
2. 任意命令执行完，document 撤销栈是不是只多一条？
3. buffer 与 tree 两个后端跑同一套 conformance，结果一致吗？

## 2. 写路径规则

1. **命令边界 = 事务边界。** `execute-frame-command :around` 用
   `call-with-document-command-transaction` 包住命令；命令里的
   `document-insert/delete/replace` 都进同一事务。
2. **命令只走 document 协议。** 不直接调用 Cluffer 原语；需要能力检查时走
   `session-edit`（模式允许什么操作由它判断）。
3. **只有 `code/base/document-adapter.lisp` 可以实现 Cluffer 写。** 它提供
   `document-insert` / `document-delete` / `document-replace` 三个方法。
4. **白名单只减不增。** 目前允许两处 raw 写：
   - `code/base/standard-buffer.lisp`：`fill-buffer-from-stream` 的引导填充（只读载入，
     没有 undo/document）；
   - `code/base/derived-buffer.lisp`：派生只读 transcript 的整体重建原语
     （`clear-buffer-text` / `truncate-buffer-at`；chat 侧不再直接写）
     （undo suppressed，不是用户正文；它是 chat 的 view cache，不是 document）。

   每一处的数量上限写在 `dev/audits/check-document-write-paths.lisp`；新增 raw 写必须
   同时改白名单并写理由，否则门禁失败。P1 已确认 transcript 属于 view cache，不迁
   document。旧 Cluffer undo 引擎已在 P4 删除。
5. **raw 写要标记。** 新增的临时 raw 写用带 `RAW-WRITE` 的注释标出（中英文件都可，
   后面写原因）；审计会把没有白名单的写入口列为失败。

### 2.6 旁路表（每条都有审计）

`dev/audits/check-document-bypass.lisp` 把「不是用户正文写」但会改 document 的路径
逐条钉住；`check-document-write-paths` 管 raw Cluffer 写的白名单与数量 ratchet。

| 旁路 | 在哪 | 分类 | 审计断言 |
| --- | --- | --- | --- |
| `standard-buffer` 引导填充 | `code/base/standard-buffer.lisp` | 永久例外（没有 document/undo） | raw 写 1 处上限 + `RAW-WRITE` |
| 派生缓冲区重建 | `code/base/derived-buffer.lisp` | 派生视图（`with-undo-suppressed`） | raw 写 ≤ 4 处 + 显式关撤销 |
| 跨 document 写（命令事务开在 A、命令改 B） | `code/base/document-adapter.lisp` 的 `document-insert`/`-delete` | **永久边界**：改正文、不记撤销 | 改 B 的正文但 B 撤销条目为 0；A 的 revision 不动 |
| 直接编辑（不在命令里） | adapter 的 `document-insert` 兜底 | 允许：自己开事务 | 留且只留一条撤销条目 |

**跨文档写为什么不做**：document 事务是单文档的（`*document-transaction*` 一个全局，
跨文档嵌套直接 `document-transaction-error`）。一条命令要原子改两个缓冲区就得引入
多文档事务与跨缓冲区回滚，这是「明确不做」的项。命令因此只应写当前缓冲区；
`document-insert/-delete` 在「另一个文档的事务开着」时按派生写处理（不记撤销），
这是保留的、有断言的旁路，不是悄悄放过。

### 2.6.1 写路径表（Q1-C2）

**目标**：把「所有会改 document 的路径」列全，逐项标清楚是不是事务；审计从「静态扫
raw 写」升级成「静态扫 + 运行时逐条数事务」。

| # | 写路径 | 入口 | 是否事务 | 运行时断言 |
| --- | --- | --- | --- | --- |
| 1 | 命令内的编辑 | `session-edit` / `call-with-document-command-transaction` | 是（一条命令一个事务、一个撤销条目） | `check-document-write-paths`：revision +1、undo +1、通知 1 次 |
| 2 | 命令外直接写 | adapter 的 `document-insert` / `-delete` / `-replace` | 是（`with-document-edit` 自己开） | 同上 |
| 3 | 注解写入 | `document-add-annotation` / `document-clear-annotations` | 是 | 同上（`simple-document` 上 revision 也 +1） |
| 4 | 跨 document 写 | adapter 在别的文档事务开着时 | **否**（派生写，永久边界，见上表） | `check-document-bypass`：改正文、撤销条目为 0、A 的 revision 不动 |
| 5 | 公式多行替换 | `with-formula-edit` / 公式结构编辑的 text.editing 直驱 | 是（命令级事务记逆操作）；**不是** document 节点写路径 | `check-formula-nodes`（包仓库）+ K1d 的 object-edit 回落断言 |
| 6 | 测试与探针直接改 buffer | `check-*` 里的 `fill-buffer-from-stream` 等 | 否（读入不算编辑） | 各审计自己清历史（`document-clear-undo-history`） |

**例外白名单**（只减不增，`check-document-write-paths` 的 `*allowlist*` 是唯一来源）：

| 文件 | 上限 | 为什么 |
| --- | --- | --- |
| `code/base/standard-buffer.lisp` | 1 | `fill-buffer-from-stream` 引导填充：只读载入，没有 document/undo |
| `code/base/derived-buffer.lisp` | 4 | 派生 transcript 重建：撤销被显式关掉，不是用户正文；C2 收成一处显式 API |

**C3（公式多行替换）归入本表第 5 行**，不单列：它验证的是「同一操作走节点写路径与
旧路径结果逐字节一致」（K1a–K1d 的对拍），而**写路径归属**就是第 5 行说的「命令级
事务、非 document 节点写路径」。真正要补的对照测试在公式包里，不在核心。

## 3. 属性权威

- **内容属性**（bold/italic/code/link/`:PRESENTATION`）→ annotation；tree 的不可变
  节点把属性放在节点 attrs。
- **view 状态**（语法颜色、诊断、折叠）→ decoration/cache，可丢、可重建，不写页面。
- **一个属性只能有一个写者。** decorations 只能是 annotation 的派生/过渡实现；不能
  在 decorations 里再存一份内容属性。

## 4. 后端契约

buffer backend（**过渡期**：DS1 P4 删除）必须实现：

- 读：`document-nodes`、`document-position`、`document-node-at`、annotation 查询；
- 写：`document-insert` / `document-delete` / `document-replace`。**位置可以落在
  text-run 内部**（光标就在那里）：buffer adapter 和 DS1 的 `text-document` 自己把
  行内位置翻译成行编辑；`SIMPLE-DOCUMENT` 这类纯投影只接受整节点边界
  （`document-boundary-error`）。这条是 P1 conformance 校正的：契约原来写成「只接受
  节点边界」，与 buffer 一直以来的行为不符；
- 事务：`current-document-transaction`、`document-note-edit`、undo/redo；
- 位置：`(line,column) ↔ document-position` 双向换算。

tree backend 必须实现同一组读/写/事务。两个后端共用 `check-document-model` 与
`check-document-write-paths` 的断言；新增后端必须接进 conformance。DS1 P1 起，
conformance 套件是「buffer backend 与 text-document backend 跑同一组用例、逐项比较」
的唯一入口（见 [tasks/DS1-single-storage.md](tasks/DS1-single-storage.md) §6）。

## 5. 迁移阶段

> 本节是**目标 A** 的迁移阶段（2026-11-02 完成）。DS1 的 P0–P4 是另一组阶段
> （存储换节点），见 [tasks/DS1-single-storage.md](tasks/DS1-single-storage.md) §4；
> 两处的 P 编号不要混用。

| 阶段 | 工作 | 状态 | 出口 |
| --- | --- | --- | --- |
| **P0** | 契约 + 写路径审计 + 基线 | ✅ 2026-11-02 | `check-document-write-paths` 进 `make audit`，0 个无白名单写 |
| **P1** | 关闭事务外写路径 / 确认派生 buffer 的定位 | ✅ 2026-11-02 | transcript 归为派生只读 view；0 个未声明写；命令事务由 `check-session-undo` 覆盖 |
| **P2** | 单一属性权威 | ✅ 2026-11-02 | buffer 的 decoration 是 annotation 存储；text-run 不重复存属性；Markdown 行级 decoration 是从文本派生的 cache |
| **P3** | 布局按节点 | ✅ 2026-11-02 | 编辑面/文档窗口走 `typeset-document`；typesetting 不依赖 Cluffer；软换行仍是行粒度（记录在 §6） |
| **P4** | 删回落 / 发布 | ✅ 2026-11-02 | Cluffer undo 引擎与 `undo.lisp` 已删；`check-undo` 改为 document 事务；`document-edits.lisp` 只留原始编辑记录 |

P4 收尾时删掉了 `code/base/undo.lisp`（旧撤销组、回放、第二套历史），保留
`code/base/document-edits.lisp` 的四个原语记录；`standard-buffer` 只留
`fill-buffer-from-stream` 的引导填充。

### 5.1 块内位置（UD1，已落地 2026-11-05）

块内 node-index 与顶层 position 的映射不再是永久非目标：位置是路径
`(child-index … . offset)`，表格单元格/代码行可寻址。聊天只读，折叠/选择用
`(消息下标 . 偏移)`，不构成新的块内位置语义。见
[UD1](archive/2026-11-UD1-unified-document.md)。

## 6. 非目标

> 2026-11-09（DS1 P0，G0）：**撤销「不把存储换成节点（目标 B）」**。本契约选择
> **目标 D**：document 节点树做唯一存储，Cluffer 在 DS1 G3 之后删除；决策、收益/代价
> 与回滚条件见 §6.1。实施计划与门槛见
> [tasks/DS1-single-storage.md](tasks/DS1-single-storage.md)。

仍然成立的非目标（永久边界）：

- 不做 per-character node。纯文本是**行级**节点（一行一个字符串或
  `text-run` + `line-break`），不是一字一节点；[DS1](tasks/DS1-single-storage.md) §5
  的 fallback 也不允许往这个方向换性能。
- **软换行是行粒度（永久边界）**：每个源码行投影成 line-break 节点，
  `typeset` 按硬换行分段；Markdown 的软换行不做成语义节点。裁决：**不实现** document
  position 级软换行（那是另立任务的大工程），把「一行 = 一个节点」写成永久边界。
  推论：`C-a`/`C-e`/`↑`/`↓`/isearch` 这些按行工作的命令**不许**把「可视行」当成
  document 不变量；要软换行请走 surface 的视觉行映射，不要往 document 里塞
  soft-break 节点。审计：`dev/audits/check-document-bypass.lisp` 断言 400 字符的
  一行仍是一个节点，并核对本节仍写着「永久边界」。
- 不做 CRDT / 协同编辑。
- 不做跨缓冲区原子编辑。
- 不做「没有 conformance、没有基准」的大爆炸切换：G1 之前不开 G2，G2 之前不删
  Cluffer（见 §6.1 与 DS1 §11）。

已撤销的非目标：

- ~~不把存储换成节点（目标 B）；Cluffer 保留。~~ → 目标 D：document 为唯一存储。

### 6.1 G0 决策：目标 D（2026-11-09）

**为什么 §6 原来那条不再成立。** 目标 A（2026-11-02）的隐含前提是「cluffer 能装下
所有 Lisp 对象，复杂对象有自己的子编辑面，光标能轻松进入」。实现不是这样：
cluffer 只装扁平 item（字符、换行、`inline-object`）；表格/列表/代码块是
`simple-document` 的 block 树；`document-adapter` 只接受 text / line-break /
inline-object，block 直接拒绝；光标进表格走 document 的 path 位置，不是 cluffer
item。也就是说「cluffer 统一对象序列 + 光标进任意容器」从未存在，双 backend 实际是
两套坐标：`(line,column)` 与 `(path . offset)`。保留 Cluffer 的代价是 3,476 行存储
+ 76 行 stealth mixin + adapter 的 block 拒绝 + 两处 raw 写白名单 +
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
file-format / 懒布局 / properties / 文件名元数据）要逐项迁移；Markdown 源码保真仍由
codec raw span 承担，不能指望换存储顺手解决；100k 行的大文本性能与内存要过
DS1 §5 的门槛。P0 已量到：cluffer 100k 行打开 3.74s、isearch 3.26s 且默认 1GB 堆
直接耗尽——这两项是 D 必须改善或至少不劣化的硬点。

**回滚条件。** G1 要求 conformance 双 backend 一致且基准达标（或 DS1 §5 的 fallback
方案被接受）。若 G1 失败、且 fallback（`text-line` 一行一个字符串 / rope /
懒索引分块）也失败，则**回到目标 A**：保留 Cluffer，记录失败场景与数字，不硬推；
P0 的 conformance 套件与基准脚本保留，作为下一次决策的证据。G2 之前不删 Cluffer，
所以回滚只需回退代码，不需要回退数据。

## 7. 相关

- 模型：[document-model.md](document-model.md)
- 状态：[status.md](status.md)
- 审计：[check-storage-boundary.lisp](../dev/audits/check-storage-boundary.lisp)（raw 写/Cluffer 边界）
