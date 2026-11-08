# Document 契约（目标 A）

> 状态：current；2026-11-06（UD1 块内位置已落地）。**目标 A**：document 是唯一编辑契约与语义真相；
> 文本后端（Cluffer）是私有存储，不是第二套语义。迁移阶段见 §5，能力状态见
> [status.md](status.md)，模型细节见 [document-model.md](document-model.md)。

> 2026-11-05（2026-11-06 对齐）：块内位置不再是永久非目标。`.md` / `.eikon` 解析到
> 同一套 document 模型（各自一棵树），格式只是 codec，位置是路径（块/单元格可寻址）。
> [UD1](archive/2026-11-UD1-unified-document.md) Stage 0–5 已落地：`.md` 树文档、块内路径、
> 可编辑块；聊天只读，折叠/选择仍用 `(消息下标 . 偏移)`。

## 0. 一句话

所有内容修改都经过 document 事务；所有内容属性只有一份权威（annotation）；
view/cache 只能从 document 派生。Cluffer 可以继续做文本存储，但任何写都必须经过
`code/base/document-adapter.lisp`。

## 1.「唯一真相」的准确含义

「唯一」指语义，不指物理存储：

| 层 | 拥有 | 不拥有 |
| --- | --- | --- |
| document | 节点、位置、区间、注解、片段、事务、撤销 | 光标/滚动/折叠；文本存储实现 |
| buffer backend | Cluffer 文本存储、节点投影、位置换算 | 第二套属性/撤销语义 |
| tree backend | 节点即存储 | view state |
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

buffer backend 必须实现：

- 读：`document-nodes`、`document-position`、`document-node-at`、annotation 查询；
- 写：`document-insert` / `document-delete` / `document-replace`，只接受节点边界；
- 事务：`current-document-transaction`、`document-note-edit`、undo/redo；
- 位置：`(line,column) ↔ document-position` 双向换算。

tree backend 必须实现同一组读/写/事务。两个后端共用 `check-document-model` 与
`check-document-write-paths` 的断言；新增后端必须接进 conformance。

## 5. 迁移阶段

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

> 2026-11-08：DS1 任务（[tasks/DS1-single-storage.md](tasks/DS1-single-storage.md)）
> 正在评估重开本条（目标 D：去掉 cluffer，document 成为唯一存储）。在 G0 决策修订
> 合并前，本条仍然有效；DS1 开工前必须先改这份契约。

- 不把存储换成节点（目标 B）；Cluffer 保留。
- 不做 per-character node。
- **软换行是 Cluffer 行粒度（永久边界）**：每个源码行投影成 line-break 节点，
  `typeset` 按硬换行分段；Markdown 的软换行不做成语义节点。裁决：**不实现** document
  position 级软换行（那是另立任务的大工程），把「一行 = 一个节点」写成永久边界。
  推论：`C-a`/`C-e`/`↑`/`↓`/isearch 这些按行工作的命令**不许**把「可视行」当成
  document 不变量；要软换行请走 surface 的视觉行映射，不要往 document 里塞
  soft-break 节点。审计：`dev/audits/check-document-bypass.lisp` 断言 400 字符的
  一行仍是一个节点，并核对本节仍写着「永久边界」。
- 不做 CRDT / 协同编辑。
- 不做跨缓冲区原子编辑。

## 7. 相关

- 模型：[document-model.md](document-model.md)
- 状态：[status.md](status.md)
- 审计：[check-document-write-paths.lisp](../dev/audits/check-document-write-paths.lisp)
