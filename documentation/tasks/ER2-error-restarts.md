# ER2 · 模型层条件与 restart（design）

> 状态：**completed**（2026-12-08：ER2.1–ER2.5 全部落地）。来源：2026-12-07 的 Lisp 视角复审
> （条件系统只在核心协议里是词汇表；模型层仍有大量字符串 error，GUI/agent 无法
> 按类型恢复）。
> 相关：[../error-surface.md](../error-surface.md)（用户可见错误契约，T4）、
> [../no-gates.md](../no-gates.md)；错误计数是人工探针，不是门禁。
> 这是**程序化**条件层，不是 T4 的 `user-error` 摘要层；两者不互相替代。

## 0. 问题

核心协议的条件是清楚的：

- `eikonal.error` 根 + bug / user / environment 词汇
  （[conditions](../../code/conditions/)）；
- `document-boundary-error`、`document-immutable-error`、
  `document-transaction-error`、`document-edit-outside-transaction`
  （[protocol.lisp:42](../../code/document/protocol.lisp#L42)、
  [transaction.lisp:215](../../code/document/transaction.lisp#L215)）；
- 每个条件带字段与 `:report`。

但往上走一层就退化成字符串：

```lisp
(error "没有打开的 document 事务，无法记录 ~s。" edit)          ; transaction.lisp:463
(error "撤销不能在打开的 document 事务里进行。")                  ; undo.lisp:207
```

后果：

1. GUI 和 agent 只能显示一句话，不能按类型分派（`:retry` / `:continue` / `:abort`）；
2. `restart` 没有产生端：`execute-command :recovery :retry` 和
   `lisp-command-restart-toggle` 已经有接受端，但模型层很少挂 restart；
3. 错误报告里的 document/revision/路径只能靠 `:report` 拼，agent 的工具结果拿不到
   结构化字段。

## 1. 现状证据（2026-12-07 读码）

| 观测 | 位置 | 结论 |
| :--- | :--- | :--- |
| 模型层很多普通 `error` 字符串 | `code/document/`、`code/buffer/`、`code/base/` | 条件只在少数协议入口 |
| `document-note-edit` 用字符串 | [transaction.lisp:463](../../code/document/transaction.lisp#L463) | 明明有 `document-edit-outside-transaction` |
| `document-undo/redo` 用字符串 | [undo.lisp:208](../../code/document/undo.lisp#L208)、[:231](../../code/document/undo.lisp#L231) | 没有 `document-state-error` |
| 严格事务检查已有条件 | [transaction.lisp:236](../../code/document/transaction.lisp#L236) | 可复用形状 |
| 用户可见错误已有契约 | [error-surface.md](../error-surface.md) | 不要把两者混在一起 |
| 静态错误清单已存在 | `dev/error-sites.sexp`（S1，生成物） | 可加一类 `plain-error` 做棘轮 |

## 2. 目标与非目标

### 目标

- **G1 一个小词汇表**：模型层新增不超过 6 个条件，覆盖「状态错 / 只读 / 磁盘过期 /
  保存冲突 / 线程错」；不追求给每个错误都造类型。
- **G2 有 restart 的失败可恢复**：保存冲突、磁盘过期、只读、事务状态错至少各挂一个
  restart；GUI/agent 能列出并调用。
- **G3 结构化结果**：agent 的 eval/command 结果里带 `condition-type`、字段、
  `restart` 名字；不再只有 prose。
- **G4 棘轮**：模型层的普通 `error` 字符串不增加；新增条件替代时数字下降。

### 非目标

- 不把 GUI 的每个 `with-noted-errors` 都改成条件（那层是绘制边界，不是模型）。
- 不替代 T4 的 `user-error` 摘要；`user-error` 仍负责“用户看到什么”。
- 不做完整的交互式 debugger/REPL（`architecture.md` §1.2 的“不做”仍有效）。
- 不新增门禁；棘轮只是人工 `grep` 探针。

## 3. 设计

### 3.1 条件

| 条件 | 父类 | 字段 | 用在哪 |
| :--- | :--- | :--- | :--- |
| `document-state-error` | `document-error` | `operation`、`document`、`revision` | 无事务时编辑、事务内 undo/redo、非法状态迁移 |
| `buffer-read-only-error` | `eikonal.error` | `buffer`、`operation` | 只读缓冲区的写入口 |
| `buffer-stale-error` | `eikonal.error` | `buffer`、`file`、`disk-time` | 磁盘比缓冲区新 |
| `save-conflict` | `eikonal.error` | `path`、`buffer`、`disk-time` | 保存时目标已存在/被改 |
| `thread-ownership-error` | `eikonal.error` | `expected-thread`、`actual-thread`、`operation` | TX1 的 frame 线程检查 |
| `document-commit-error` | `document-error` | `original`、`commit-error` | TX1 的 commit-on-error 双现场 |

命名与现有 `eikonal.conditions` 一致；`document-state-error` 可以吸收
`document-edit-outside-transaction`（后者保留为子类或别名，视调用点而定）。

### 3.2 Restart

| restart | 语义 | 挂在 |
| :--- | :--- | :--- |
| `retry` | 重跑当前命令（沿用现有 `:recovery :retry`） | 所有模型层失败 |
| `continue` | 跳过当前对象，继续命令的其余部分 | 批量操作（保存全部、替换全部） |
| `abort` | 放弃当前命令，回到命令前状态 | 所有 |
| `save-anyway` | 忽略磁盘更新，仍写当前缓冲区 | `buffer-stale-error` / `save-conflict` |
| `reload-from-disk` | 丢掉缓冲区改动，重读磁盘 | `buffer-stale-error` |
| `use-value` | 由调用方给一个替代值 | 只读/不可用对象的查询 |

实现上用 `restart-case` 包在**命令边界**（`execute-command` / `execute-command
:recovery`），不要在深层 helper 里到处挂；模型层只负责 `signal` 条件，restart 由
命令层提供。这样 agent 与键盘走同一套。

### 3.3 棘轮

- 用 `grep -n '(error "'` 人工统计模型层（`code/document`、`code/buffer`、
  `code/base`、`code/page`）的裸 `error` 数；2026-12-07 起没有生成器与账本。
- 模型层 plain error 数不增加；新增条件后应下降（人工记账）。
- 仍然不是门禁：红是信息，不阻断提交。

### 3.4 Agent / GUI 接线

- `eval` / `command` 的失败结果已经有 condition/restarts/backtrace（A2）；
  ER2 只补「条件类型与字段」和「restart 名字列表」，不重做结果协议。
- GUI 的 `lisp-command-restart-toggle` 已有提示；ER2 让模型层真的提供 restart，
  提示才有内容。
- `user-error` 的六个面（T4）保持不变；需要时从条件映射到 `user-error`。

## 4. 切片

| 切片 | 内容 | 规模 | 判据 |
| :--- | :--- | :--- | :--- |
| ER2.1 | `document-state-error` + 替换 `document-note-edit` / `document-undo` / `document-redo` 的字符串 | 1 窗 | 调用点按类型可捕获；`make test` 全绿 |
| ER2.2 | `buffer-read-only-error` / `buffer-stale-error` / `save-conflict` + `save-anyway` / `reload-from-disk` | 1–2 窗 | 模拟磁盘更新：两个 restart 都可调用；不丢改动 |
| ER2.3 | `thread-ownership-error`（与 TX1.3 同窗） | 0.5 窗 | strict 下跨线程编辑可捕获；正常路径零告警 |
| ER2.4 | `plain-error` 人工计数（grep） | 0.5 窗 | 模型层计数不增加；文档写清怎么降 |
| ER2.5 | agent 结果补 condition 字段/restart 名；GUI 提示接真 restart | 0.5–1 窗 | 工具结果可读类型；`M-x` 提示能调 restart |

## 5. 拥有文件

- `code/conditions/`（条件定义、导出）
- `code/document/transaction.lisp`、`undo.lisp`（替换字符串 error）
- `code/buffer/`、`code/file-io/`（只读/磁盘过期/保存冲突）
- `code/base/user-error.lisp`（只在需要映射时；不改 T4 形状）
- `code/gui/clim-esa/eval-results.lisp`、`command-outcome.lisp`（结果字段）
- `dev/tools/classify-error-sites.py`、`dev/error-sites.sexp`（生成物）
- `documentation/error-surface.md`（程序化条件与用户错误的分界）
- `documentation/document-model.md`（状态错的条件名）

## 6. 验收

- `document-note-edit` 在无事务时抛 `document-state-error`（不是 `SIMPLE-ERROR`），
  `:report` 带 operation/document/revision。
- 模拟「磁盘比缓冲区新」：`save-anyway` 能写、`reload-from-disk` 能读回，
  两个 restart 都能从 agent 调用。
- agent 的失败结果里有 `condition-type` 与 `restarts`；GUI 的 restart 提示能列出。
- 模型层 plain-error 的人工 `grep` 计数不增加；`make test` 全绿。

## 7. 风险与回退

| 风险 | 回退 |
| :--- | :--- |
| 条件类型扩散，调用者要记一堆名字 | 只保留 6 个；宁可用字段区分，不再加类型 |
| 模型层改条件影响现有 `handler-case` 的 `(error ...)` 捕获 | 新条件是 `error` 子类，现有宽捕获仍工作；逐个调用点检查 |
| restart 挂在深层导致重复/嵌套 | 只在命令边界挂；模型层只 signal |
| 与 T4 的 `user-error` 重复 | 明确分层：条件是程序化，`user-error` 是用户摘要；必要时做映射函数 |
| 棘轮变成门禁 | 只打印，不阻断；文档写明 |

## 8. 结果

（未开工。）

## 7. 实施记录（2026-12-08）

### ER2.1 `document-state-error`

- 新条件（`document-error` 子类，字段 `operation` / `document` / `revision`，
  `:report` 带三者）替换三处字符串：
  - `document-note-edit` 无事务；
  - `document-undo` / `document-redo` 在事务内。
- 调用方现在按类型捕获并读取字段，不必解析 `:report`；document 套件加两条用例
  （捕获条件、断言字段），`check-document-transaction` 的重入撤销探针改匹配新
  report 文案。
- `make test`：document **90/90**、typesetting 215/215、4 条核心检查绿。

### 已由 TX1 覆盖的部分

- `thread-ownership-error`（TX1.3）与 `document-commit-error`（TX1.4）已存在于
  `eikonal.document`，字段与 ER2 设计一致（前者带 operation/owner/current 线程，
  后者带 `:original` / `:commit-error`）。

### ER2.2 buffer 条件与保存 restart

- 三个条件在 `eikonal.buffer`：`buffer-read-only-error`（buffer/operation）、
  `buffer-stale-error`（buffer/file/disk-time）、`save-conflict`
  （path/buffer/disk-time）。
- `check-buffer-writable` 从字符串改为信号 `buffer-read-only-error`。
- `document-save` 保存前检查目标：本缓冲区从未写过但文件已存在 →
  `save-conflict`；写过但磁盘时间变了 → `buffer-stale-error`。
- `call-with-save-restarts` 提供两个 restart：
  - **`save-anyway`**：绑定 `*force-save*` 重跑保存，缓冲区改动覆盖磁盘；
  - **`reload-from-disk`**：返回 `:reload-from-disk`，**不动缓冲区**（重读由命令层
    负责，因为它持有 view/cursor）。
- 探针 `dev/checks/check-buffer-conditions.lisp`（**7/0**）：只读字段、磁盘更新
  信号、`save-anyway` 覆盖、`reload-from-disk` 指令且不丢缓冲区、已有文件
  `save-conflict`。

### ER2.4 plain-error 棘轮（人工探针）

- `dev/tools/count-plain-errors.py` 统计 `code/document`、`code/buffer`、
  `code/base`、`code/page` 的裸 `(error "…")` 行（跳过注释与测试）。
- 2026-12-08 实测 **40**；ER2.1 替换 3 处（document）、ER2.2 替换 1 处（buffer），
  所以 ER2 前为 **44**。这不是门禁：数字涨/降都要在变更说明里写出来。

### ER2.5 结果字段

- `command-outcome-plist` 新增：
  - `:condition-type`（条件类名小写，如 `"document-state-error"`）；
  - `:restarts`（restart 名字列表，如 `(:retry :abort)`）；
  - 原有 `:recoveries`（带 label）与 `:message` 不变，消息与结构字段分开。
- 探针 `dev/checks/check-command-outcome-fields.lisp`（**4/0**）验证四项。

### 收口

ER2.1（document-state-error）、ER2.2（buffer 条件 + save-anyway/
reload-from-disk）、ER2.3（thread-ownership-error / document-commit-error，随
TX1）、ER2.4（计数探针 40/44）、ER2.5（结果字段 + 探针）全部落地。GUI 的
restart 提示在 LD1.5 已有，本线只保证它背后有真 restart 与结构字段。
