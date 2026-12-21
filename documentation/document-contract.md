# Document 契约

> 状态：current；最后核对：2026-12-21。当前存储是**目标 D**：document 节点树是唯一存储；纯文本是只有
> `text-run` / `line-break` 的退化 document（`text-buffer`），对象页面/Markdown 是
> tree document。旧的 Cluffer、`standard-buffer`、`document-adapter`、
> `stealth-mixin` 已删除；能力状态见 README.md，模型细节见
> [document-model.md](document-model.md)。`.md` / `.eikon` 解析到同一套 document
> 模型（各自一棵树），格式只是 codec，位置是路径。

## 0. 一句话

所有内容修改都经过 document 事务；所有内容属性只有一份权威（annotation）；view/
cache 只能从 document 派生。存储是 document 节点树，没有 Cluffer，也没有
buffer→document 适配层。

## 1.「唯一真相」的准确含义

「唯一」指语义，不指物理存储：

| 层 | 拥有 | 不拥有 |
| :--- | :--- | :--- |
| document | 节点、位置、区间、注解、片段、事务、撤销 | 光标/滚动/折叠 |
| text-buffer backend | document 节点即正文 + 行索引 + 文件元数据（当前唯一缓冲存储） | 第二套属性/撤销语义 |
| tree backend | 节点即存储（`.md` / `.eikon`） | view state |
| view | 布局、命中、绘制、光标、选区、折叠 | 正文、内容属性 |

判定 A 是否达成用三个测试：删掉所有 view/cache/decorations 能否从 document 重建
内容；任意命令执行完 document 撤销栈是否只多一条；text-buffer 与 tree document 是否
满足同一套 document 契约（`check-document-model` / `check-document-paths` /
`asdf:test-system "eikonal.document"`）。

## 2. 写路径规则

1. **命令边界 = 事务边界。** `execute-frame-command :around` 用
   `call-with-document-command-transaction` 包住命令；命令里的
   `document-insert/delete/replace` 都进同一事务。
2. **命令只走 document 协议。** 不直接调用 editor 的原始 item 写；需要能力检查时走
   `session-edit`。命令写路径（包括 `:INSERT-NODES` 的粘贴）先过只读与 mode 可编辑
   门；`:INSERT-NODES` 可跳过逐节点能力，但不能跳过只读。只读的单一答案是
   `PAGE-READ-ONLY-P`（session 标志与 document 标志一起看）。撤销按策略允许（回退
   不是新写），重做与 tree 存盘在只读时拒绝。`document-editor-*` 兼容原语已迁移：
   写用 `session-edit`，撤销/重做走 `session-undo`/`session-redo`；结构命令直接交换
   节点，但 `replace-top-level-block`/`move-top-level-block` 也先过
   `ensure-document-editable` 门。
3. **正文只有一个写者。** `document-insert` / `document-delete` /
   `document-replace`；`text-buffer` 行索引随 document 编辑增量维护，没有中间
   adapter。
4. **白名单只减不增。** 目前允许两条 raw 写：`code/buffer/storage/derived-buffer.lisp`
   （派生只读 transcript 的整体重建原语 `clear-buffer-text` / `truncate-buffer-at`，
   调用方在随后的整体插入上显式 `with-undo-suppressed`，不是用户正文）与
   `code/buffer/storage/document-cursor-edit.lisp`（text-document 后端的 text.editing
   方法，扫描器按方法名命中，写的是 document 协议）。新增 raw 写仍必须在这里登记
   并写理由；读盘不走 raw 写（`fill-text-buffer-from-stream` 在一个事务里整体替换并
   清历史）。
5. **raw 写要标记。** 新增的临时 raw 写用带 `RAW-WRITE` 的注释标出（中英文件都可，
   后写原因），由 review 与运行时断言兜底。

### 2.1 旁路与写路径

| 旁路/写路径 | 入口 | 分类/约束 |
| :--- | :--- | :--- |
| 命令内编辑 | `session-edit` / `call-with-document-command-transaction` | 事务：一条命令一个事务、一个撤销条目 |
| 命令外直接写 | `document-insert` / `-delete` / `-replace` | 自己开事务；留且只留一条撤销条目 |
| 注解写入 | `document-add-annotation` / `document-clear-annotations` | 事务；`simple-document` 上 revision 也 +1 |
| 跨 document 写 | 别的文档事务开着时 | **拒绝**（`document-transaction-error`）；B 的正文与 revision 都不动 |
| 公式结构编辑/打字 | `NOTE-DOCUMENT-OBJECT-EDIT`（原地 object-edit，`WITH-FORMULA-EDIT`；`:key` 合并） | 命令事务内的对象编辑，非节点写路径；presentation replace / `formula-replace-in-document` 仍换节点 |
| 派生缓冲区重建 | `code/buffer/storage/derived-buffer.lisp` | 派生视图（调用方对整体插入 `with-undo-suppressed`），不豁免用户正文 |
| 测试/探针直接改 buffer | `fill-text-buffer-from-stream` 等 | 读入不算编辑；各审计自己清历史 |

**跨文档写不做**：document 事务是单文档的（`*document-transaction*` 一个全局，跨
文档嵌套直接报错）。一条命令要原子改两个缓冲区就得引入多文档事务与跨缓冲区回滚，
是「明确不做」项。命令因此只应写当前缓冲区；派生投影（聊天 transcript）要在命令
事务开着时重建，必须显式走 `call-with-document-transaction-suspended` 挂起外层
事务。

**GUI 直接 document 写路径**：常规命令经 `session-edit`；结构命令
（`document-structure-actions.lisp` / `document-structure-move.lisp`）直接交换节点前
先过 `ensure-document-editable`（`check-structure-read-only`）；编辑器 agent bridge
（`editor-edit-apply.lisp` / `editor-tools.lisp`）走 `page-read-only-reason` 并自己开
目标文档事务；粘贴/剪贴板注解（`document-yank.lisp`）正文先走 `session-edit`，注解
在同一事务内补写；query-replace 走 `session-edit`（无 session 的旧
`current-buffer` 路径是 legacy buffer fallback）；legacy buffer/fundamental 层
（`delete-table.lisp`、`base/document.lisp`、`chat/chat-input.lisp`）、
`platform-ui.lisp` 的探针状态恢复是基础设施/测试写，不构成新的用户编辑入口。
结论：当前 document-surface 只读页的用户写入口全部经过只读门。

## 3. 属性权威

- **内容属性**（bold/italic/code/link/`:PRESENTATION`）→ annotation；tree 的不可变
  节点把属性放在节点 attrs。
- **view 状态**（语法颜色、诊断、折叠）→ decoration/cache，可丢、可重建，不写页面。
- **一个属性只能有一个写者。** decorations 只能是 annotation 的派生投影，不能再存
  一份内容属性或一份可写 span 列表。

## 4. 存储实现契约

只有一种存储语义（document 节点树），两个落地类型：

- `text-document` / `text-buffer`：行级节点 + 增量 line-start 索引；**位置可以落在
  text-run 内部**，行内位置翻译成行编辑；纯文本写出按行补换行。
- `simple-document` / tree document：块与行内对象都是节点；`.md` / `.eikon` 用它。
  位置可落在 `text-run` 内部（与 text-buffer 同一契约）：编辑层把 run 拆成
  prefix/suffix 再替换，并按 run 内规则重映射注解（`simple-document-edit.lisp` 的
  `%simple-insert-in-run` / `%simple-delete-span`）。位置落在非文本节点上时 offset
  必须为 0，越界报 `document-boundary-error`。**注解与 fragment 接受嵌套路径**：
  端点必须是 gap（text-run 允许 `0 ≤ offset ≤ 长度`）；块内范围的 fragment 切该块
  的孩子序列；fragment 把某个块当单个节点时块内注解不可表示、取片段时丢弃。
  **块内注解编辑重映射只有一条规则**：`MAKE-BLOCK-EDIT-ANNOTATION-MAPPER` +
  position 端点函数，会话层只选块/run，不再有第二套 annotation→annotation 平移。
  `DOCUMENT-INSERT` / `-DELETE` / `-REPLACE` 接受根级或**同一容器内**的嵌套范围
  （跨容器仍报 `document-boundary-error`；见 document-model.md §2.4）。

两者都必须实现：

- 读：`document-nodes`、`document-position`、`document-node-at`、annotation 查询；
- 写：`document-insert` / `document-delete` / `document-replace`（一个事务、一次
  通知、一条撤销）；
- 事务：`current-document-transaction`、`document-note-edit`、undo/redo；
- 位置：`(line,column) ↔ document-position` 双向换算（text-buffer）。

覆盖：document tests（text 存储）、`check-document-model` /
`check-document-paths`、`check-document-transaction`（跨文档/事务边界）；同一组断言
钉在当前实现上，没有第二个后端可对拍。

## 5. 非目标

仍然成立的非目标（永久边界）：

- 不做 per-character node。纯文本是**行级**节点（一行一个字符串或 `text-run` +
  `line-break`）。
- **软换行是行粒度**：每个源码行投影成 line-break 节点，`typeset` 按硬换行分段；
  Markdown 的软换行不做成语义节点。**不实现** document position 级软换行，把「一行 =
  一个节点」写成永久边界。推论：`C-a`/`C-e`/`↑`/`↓`/isearch 等按行工作的命令**不许**
  把可视行当成 document 不变量；要软换行走 surface 的视觉行映射，不要往 document 塞
  soft-break 节点。
- 不做 CRDT / 协同编辑；不做跨缓冲区原子编辑。

存储换节点（目标 D）已实施：document 节点树为唯一存储，Cluffer /
`standard-buffer` / `document-adapter` / `stealth-mixin` 均已删除。

## 6. 相关

- 模型：[document-model.md](document-model.md)
- 状态：[README.md](README.md)
- 检查：dev/checks/ 的 document model / transaction
