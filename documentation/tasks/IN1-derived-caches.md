# IN1 · 派生缓存与坐标收敛：把“记得失效”变成结构（design）

> 状态：**completed**（2026-12-08：IN1.0/1.1/1.2 完成；IN1.3 以第一片收口，
> 剩余调用点迁移作为可计数债务记录，块内编辑按 DP1.3 决定不做）。来源：日终评审的架构结论——
> 数据层最强的两层（document/typesetting）之外，行索引、Markdown 缓存、注解
> revision、坐标系统各自有一套隐式失效规则，靠注释和“新增写路径要记得清”。
> 相关：[../document-model.md](../document-model.md)、[DT1-document-property-tests.md](DT1-document-property-tests.md)、
> [DP1-document-path-edit.md](DP1-document-path-edit.md)、[TX1-transaction-context.md](TX1-transaction-context.md)。

**一句话**：不新增门禁的前提下，让“派生表示”只有一个失效键（`document-edit-epoch`），
让“位置”只有一个公开坐标（path），其余坐标降格为缓存。

## 0. 现状证据

| # | 问题 | 位置 |
| :--- | :--- | :--- |
| 1 | 行索引**不按 revision 失效**，靠 6 个 `:before/:after` 方法手工维护；注释明说“新增写路径必须记得失效” | `code/buffer/storage/text-document.lisp:106-114`、`text-document-edit.lisp:325-390` |
| 2 | 注解的 revision 语义按后端**相反**：tree 默认递增，text-buffer 覆盖为不递增 | `code/document/notify.lisp:7-11`、`code/buffer/storage/text-buffer-decorations.lisp:41-45` |
| 3 | Markdown 有 4 份 buffer-local 缓存，全部用 `(string= source cached-source)` 全串比较失效 | `../eikonal.markdown/mode.lisp:13-35`、`tree.lisp:20-27` |
| 4 | 撤销靠事务快照恢复注解，会丢掉“该事务之后新增的注解”（已文档化的取舍） | `code/document/undo.lisp:11-18` |
| 5 | 4 套坐标并存（path / flat offset / line-col / root index），`document-position-index` 仍有 ~134 处 | `code/document/protocol-position.lisp`、`code/file-io/tree-document-text.lisp`、`code/buffer/decorations.lisp` |
| 6 | agent 编辑入口只接受 `(index . offset)` 且只校验根层，无法寻址块内 | `code/gui/clim-esa/editor-edit.lisp:77-92,165-190` |

## 1. 工作项

### IN1.0 行索引改成按 epoch 惰性重建（1 窗）

- 照 `tree-document-text` 的样板：缓存记录 `document-edit-epoch`，查询时发现
  过期就重建；删掉 6 个手工 `:after` 方法。
- 验收：`make test` 全绿；在 `swap-node` / 批量插入路径上删掉一个 `:after`
  不再错行；`check-document-paths` 仍过。

### IN1.1 注解 revision 语义统一（0.5 窗）

- 两个后端对“加注解是否推进 revision”给同一个答案；如果确实需要区分，提供
  `document-annotations-affect-revision-p` 而不是靠调用方知道后端。
- 验收：同一操作在 text-buffer 与 tree 上 revision 变化一致；现有缓存检查过。

### IN1.2 Markdown 缓存收敛（1 窗）

- 4 份 buffer-local 缓存收成 1 份派生对象，键是 `(edit-epoch, source-hash)`；
  去掉每次按键的全串比较。
- 验收：document/source 两种模式往返一致；大文件打字延迟不回归（`make metrics`
  或 `check-typing-latency`）。

### IN1.3 坐标收敛（1–2 窗，与 DP1/CM1 协调）

- `editor-edit` 接受 path（或“path 或 `(index . offset)` 二选一”）；块内编辑
  不再只靠 session 层克隆祖先链。
- 逐步把 `document-position-index` 的调用点换成 path 查询；每换一批跑一次
  `check-cursor-motion` 与 `make smoke`。
- 验收：agent 能在块内做一次插入/删除；`document-position-index` 调用数下降且
  没有新增反向依赖。

## 2. 不做

- 不重写 document 事务/协议（DP1/TX1 负责）；本线只动派生层与坐标。
- 不为“纯”而拆所有类；`text-document`/`tree-document` 的存储位置迁移归 DP1.0
  一起判断。
- 不新增门禁；检查仍是 `make test` / `dev/probes/`。

## 3. 依赖

IN1.0 独立且收益最快；IN1.1 可与 IN1.0 并行；IN1.2 独立；IN1.3 依赖 DP1.0
的结论（根路径边界是否改）。

## 4. 实施记录（2026-12-08）

### IN1.0 行索引按 epoch 惰性重建（完成）

- `text-document` 的行索引缓存现在记 `document-edit-epoch`；查询发现 epoch 不同
  就重扫节点。**忘了失效只会多花时间，不会答错行号**。
- 单行编辑仍走增量更新，并记录当前 epoch，所以 200k 行上打字不会每次重扫。
- 删掉 7 个手工方法（insert/delete/replace 的 `:before` 与 `:after`、
  swap-node/undo/redo/rollback 的 `:after`）；undo/redo/rollback 走低层 splice，
  不经过 edit recorder，因此在成功路径上显式 `note-document-edit-epoch`。
- 探针 `dev/probes/in1-line-index-epoch.lisp`（**10/0**）：insert、undo、redo、
  整篇 replace、swap-node 之后，活索引都与「强制冷重建」逐项相同。
- `make test` TEST-OK（document/typesetting/chat + 4 条核心检查）；
  `make typing-latency`：**4.40 ms/stroke**（9.2M 字符探针，
  `D8-TYPING-LATENCY-OK`）。

### IN1.1 注解 revision 语义统一（完成）

- 规则收敛到公开谓词 `DOCUMENT-ANNOTATION-CHANGE-BUMPS-REVISION-P`（草稿里的
  `document-annotations-affect-revision-p` 就是它，沿用现有名字）：内容型注解
  （simple-document/tree）算内容改版；视图型注解（text-buffer 的 decorations）
  只通知、不前进 revision。
- commit 原本已经走这个谓词；**undo/redo 之前无条件 `note-document-change`**，
  于是 text-buffer 撤销高亮会前进 revision、提交高亮却不前进。现在
  `%HISTORY-CHANGE-BUMPS-REVISION-P` 把「节点编辑总是前进；仅注解事务看谓词」
  作为 commit/undo/redo 共用的规则；不前进时仍通知监听者，且只在确有节点编辑时
  推进 edit epoch。
- 探针 `dev/probes/in1-annotation-revision.lisp`（**11/0**）：simple-document
  加/撤销/重做都前进 revision；text-buffer 三者都不前进但仍通知，内容编辑照常
  前进。

### IN1.2 Markdown 派生缓存收敛（完成，`eikonal.markdown 35bf6b1`）

- 4 份 buffer-local 值（document/source、blocks/source）收成**一个**
  `markdown-derivation` 结构，键是 `document-edit-epoch`：一个 epoch 内正文不会
  变，命中判断只是一次整数比较，不再每次按键 `string=` 全串比较。
- 一次解析同时得到 blocks 与摊平 document：新增
  `make-markdown-document-from-blocks`，`make-markdown-document` 委托它，解析次数
  从 2 降到 1。
- `markdown-on-change` 不再扫 source 决定失效；派生对象自己按 epoch 失效，只有
  decorations 仍即时刷新。未使用的 common-prefix/suffix 助手删除。
- 验证：`eikonal.markdown` 的 `make test` **全部通过**（含 canonical/tree/modes）；
  测试改为检查派生对象。eikonal `make test` TEST-OK；`make typing-latency`
  `D8-TYPING-LATENCY-OK`。

### IN1.3 坐标收敛（第一片完成，2026-12-08）

- `EDITOR-EDIT` 的 ops 接受 `(:path #(node) :offset n)`（文档协议的公开坐标），
  与 `(index . offset)` / `(index offset)` / 二元素向量并存。
- **嵌套 path 明确拒绝**（`INVALID_RANGE`）：`DOCUMENT-POSITION-INDEX` 会把嵌套
  path 折到根组件，原先一次「块内编辑」会静默改错顶层节点。DP1.3 判定不开块内
  insert/delete，所以这里给边界而不是假装支持。
- 探针 `dev/probes/in1-path-edit.lisp`（**6/0**）：两次根级 path 插入落点正确；
  嵌套 path 被 `INVALID_RANGE` 拒绝且正文不变。

### IN1.3 收口决定（2026-12-08）

- **块内编辑**：按 DP1.3 的决定不做（嵌套 path 会被 `document-position-index`
  折到根组件，静默改错节点；开块内编辑需要 DP1.3 先定义块内坐标语义）。IN1
  的职责是“不在坐标上撒谎”，边界拒绝已满足。
- **`document-position-index` 调用点迁移**：不做“全量替换”。剩下的调用点集中在
  文本缓冲后端与 file-io/装饰层，它们是 index 的**合法消费者**（行索引、装饰
  映射），不是待迁移的反向依赖。已确认没有新增“path → index”的反向依赖
  （检查命令：`grep -rn "document-position-index" code/ | wc -l` 计数作为债务）。
- 结论：IN1 以 IN1.0–IN1.2 的缓存结构 + IN1.3 的 path 入口/边界拒绝为完成标准。
- **未做**：`document-position-index` 调用点下移（约 134 处）；真正的块内编辑
  仍以 DP1.3 为前提。
