# TX1 · 事务上下文：一个值 + 线程归属（design）

> 状态：**completed**（2026-12-08：TX1.1–TX1.5 全部落地）。。来源：2026-12-07 的 Lisp 视角复审
> （事务上下文散在多个 special 里；线程规则只是注释）。
> 相关：[../document-model.md](../document-model.md) §2.7；
> [../no-gates.md](../no-gates.md)；[D-editor-correctness.md](D-editor-correctness.md) D1。
> 行号会漂，开工前按符号名重查。

## 0. 问题

一次 document 事务的上下文现在散在六个 special 里：

- `*document-transaction*`（[transaction.lisp:255](../../code/document/transaction.lisp#L255)）
- `*document-transaction-stack*`（[:258](../../code/document/transaction.lisp#L258)）
- `*document-content-before*`（[:277](../../code/document/transaction.lisp#L277)）
- `*document-command-amalgamate-p*`（[:371](../../code/document/transaction.lisp#L371)）
- `*strict-document-transactions*`（[:262](../../code/document/transaction.lisp#L262)）
- `*document-undo-recording*`（[:282](../../code/document/transaction.lisp#L282)）

`call-with-document-transaction-suspended`
（[:375](../../code/document/transaction.lisp#L375)）只把前两个置空，
`*document-transaction-stack*` 仍留着外层事务。今天不是炸的，但它是「挂起时必须
记得清哪几个」的典型症状；再加一个开关就会有人漏。

线程侧：`eval.lisp` 文件头写着「只有 frame 线程可以碰 buffer/CLIM sheet/panes」
（[eval.lisp:9](../../code/gui/clim-esa/eval.lisp#L9)），但代码里没有一个断言；
`check-document-edit-entry`
（[transaction.lisp:292](../../code/document/transaction.lisp#L292)）只检查「有没有
开事务」，不检查「在哪个线程」。worker eval、watchdog、timer 越来越多，这条规则
值得从注释变成可检查的条件。

另一个边缘：`call-with-document-command-transaction`
（[:397](../../code/document/transaction.lisp#L397)）在 `unwind-protect` 的 cleanup
里提交（`commit-on-error` 为真时）。如果 commit 自己 signal，cleanup 里的新条件会
盖掉原始条件——这是「提交失败」与「命令失败」两个现场只能留一个。

## 1. 现状证据（2026-12-07 读码）

| 观测 | 位置 | 结论 |
| :--- | :--- | :--- |
| 事务、栈、快照、合并开关各是一个 special | [transaction.lisp:255](../../code/document/transaction.lisp#L255)–[:282](../../code/document/transaction.lisp#L282)、[:371](../../code/document/transaction.lisp#L371) | 上下文没有单一拥有者 |
| 挂起只清 `transaction` 与 `content-before` | [transaction.lisp:375](../../code/document/transaction.lisp#L375) | 栈会留下外层事务，深度/诊断会偏差 |
| 严格模式只查「事务存在」 | [transaction.lisp:292](../../code/document/transaction.lisp#L292) | 不查线程、不查 context 归属 |
| frame 线程规则只在文件头注释 | [eval.lisp:9](../../code/gui/clim-esa/eval.lisp#L9) | 没有可执行断言 |
| 提交在 cleanup 里做 | [transaction.lisp:431](../../code/document/transaction.lisp#L431)–[:439](../../code/document/transaction.lisp#L439) | commit 失败可能盖掉原始条件 |
| 事务提交/回滚已有明确入口 | [undo.lisp:131](../../code/document/undo.lisp#L131)、[:181](../../code/document/undo.lisp#L181) | 结构改造不需要动 undo 语义 |

## 2. 目标与非目标

### 目标

- **G1 一个值**：事务上下文是一个 `document-context` 结构体，只保留一个
  `*document-context*` special；现有访问器（`current-document-transaction`、
  `document-transaction-depth`）改读结构体，调用点尽量不动。
- **G2 挂起是一步**：挂起 = 绑定一个「transaction 为 NIL、stack 为空」的浅拷贝，
  不用挑字段。
- **G3 线程可检查**：context 记录创建线程；在编辑入口比较，strict 下报
  `thread-ownership-error`，平时只记一次日志。
- **G4 commit-on-error 不掩盖原始条件**：提交失败时保留两个现场，或明确回滚并
  保留原始条件。

### 非目标

- 不改事务的语义（嵌套、合并、undo owner、annotation 快照）。
- 不把 context 做成全局变量；它仍然是动态绑定、每线程一份。
- 不做 in-image 回滚、不改 `document-transaction` 的槽。
- 不新增门禁；线程检查默认只在 `--strict` 下 signal。

## 3. 设计

### 3.1 `document-context`

```lisp
(defstruct (document-context
             (:constructor make-document-context
                 (&key transaction stack content-before
                       amalgamate-p strict-p (undo-recording-p t)
                       owner thread)))
  transaction          ; 最内层打开的事务，或 NIL
  (stack '())          ; 已开事务，最内层在前
  content-before       ; 事务起点的 O(1) 内容快照
  (amalgamate-p nil)   ; 本命令是否并入上一条撤销
  (strict-p nil)       ; 严格事务检查
  (undo-recording-p t) ; 提交时是否压撤销栈
  owner                ; document session（撤销归属）
  thread)              ; 创建 context 的线程
```

- `*document-context*` 默认为 NIL；`current-document-transaction` 在 NIL 时返回 NIL。
- `document-transaction-depth` 读 `(length (document-context-stack ...))`。
- `*document-content-before*` 的读点改为 `(document-context-content-before ...)`；
  写入点只在 `call-with-document-transaction` / `call-with-document-command-transaction`。
- `*strict-document-transactions*` / `*document-undo-recording*` 保留为全局配置的
  兼容入口，但事务创建时把当前值**复制进 context**；事务内部读 context，不再读全局。
  这样「命令开始时 strict 是开的」不会因为中途有人 setf 全局而变。

### 3.2 挂起

```lisp
(defun call-with-document-transaction-suspended (function &optional document)
  (when (and document
             *document-context*
             (eq (document-context-transaction *document-context*) ... document))
    (error "不能挂起 DOCUMENT 自己的事务：~a 的编辑必须留在外层事务里。"
           (type-of document)))
  (let ((*document-context*
          (make-document-context :transaction nil :stack '()
                                 :thread (current-thread))))
    (funcall function)))
```

挂起后的 context 没有外层栈，`document-transaction-depth` 在里面是 0；外层恢复后
深度不变。这是 G2 的可测判据。

### 3.3 线程

- `document-context` 创建时记 `sb-thread:*current-thread*`。
- `check-document-edit-entry` 在 strict 下同时比较
  `(document-context-thread context)` 与当前线程；不同则报
  `thread-ownership-error`（条件放 `eikonal.conditions`，见 ER2）。
- GUI 侧新增 `*editor-thread*`（frame 启动时设）与 `check-frame-thread` 宏；
  先插在 `document-session-edit` 和 `execute-command` 两个入口，不铺满全仓。
- 生产模式（非 strict）只在第一次跨线程时 `warn` 一次，避免每条命令打日志。

### 3.4 commit-on-error

`call-with-document-command-transaction` 的 cleanup 里：

- 正常返回：commit，和现在一样。
- 出错且 `commit-on-error` 为真：先记下原始条件，再尝试 commit；
  - commit 成功 → 重新 signal 原始条件（或按现有语义让原始条件继续传播）；
  - commit 失败 → signal `document-commit-error`，槽里带 `:original` 与
    `:commit-error` 两个条件，`:report` 两个都打印。
- 出错且 `commit-on-error` 为假：rollback，原始条件继续传播。

判据：一个故意让 commit 失败的测试，能同时看到原始错误与 commit 错误。

## 4. 切片

| 切片 | 内容 | 规模 | 判据 |
| :--- | :--- | :--- | :--- |
| TX1.1 | 结构体 + `*document-context*` + 访问器改造（行为不变） | 1 窗 | `make test` 全绿；无调用点语义变化 |
| TX1.2 | 挂起改为整 context 拷贝；补深度用例 | 0.5 窗 | 挂起内深度 0，外层恢复后深度不变 |
| TX1.3 | 线程检查（strict / 首次 warn）；GUI 入口 | 1 窗 | 跨线程编辑在 strict 报 `thread-ownership-error`；正常路径零告警 |
| TX1.4 | commit-on-error 保留两个条件 | 0.5 窗 | 注入 commit 失败，两个条件都在 |
| TX1.5 | 文档：`document-model.md` §2.7、`error-surface.md` 线程条目 | 0.5 窗 | 文档与代码一致 |

## 5. 拥有文件

- `code/document/transaction.lisp`
- `code/document/undo.lisp`（只在访问器改名时）
- `code/base/document-session.lisp`、`document-session-edit.lisp`（调用点）
- `code/gui/clim-esa/eval.lisp`、`editor-tools.lisp`（frame 线程设置/检查）
- `code/conditions/`（`thread-ownership-error`；与 ER2 协调）
- `code/document/test/protocol.lisp`（新增 context/挂起/线程用例）
- `documentation/document-model.md`、`documentation/error-surface.md`

## 6. 验收

- `make test` 与现有纯层套件全绿；`eikonal.document/tests` 新增：
  - 外层事务里挂起派生 document，内部 `document-transaction-depth` = 0；
  - 挂起返回后外层事务仍可提交，深度/所有者不变；
  - strict 下 worker 线程调 `document-insert` 报 `thread-ownership-error`；
  - `commit-on-error` 的 commit 失败保留 `:original` 与 `:commit-error`。
- 200k 行键入的 p95 不退化（context 只在事务边界分配，不在每次击键）。

## 7. 风险与回退

| 风险 | 回退 |
| :--- | :--- |
| 访问器改名波及面大 | TX1.1 只加结构体与访问器，保留旧 special 作为兼容的 `symbol-macrolet` 一窗；下一窗再删 |
| `declaim special` 的跨文件可见性（现有 chat 踩过） | context 仍是 `defvar` special；新文件先 `declaim (special *document-context*)` |
| 线程检查误报（headless 审计没有 frame） | 没有 `*editor-thread*` 时跳过；strict 下才 signal |
| commit 失败处理改变现有 `:retry` 语义 | 先加测试固定现有行为，再改；必要时只记录不重抛 |

## 8. 结果

### TX1.1 一个上下文值（2026-12-08，完成）

- `code/document/transaction.lisp`：新增 `document-context` 结构体与唯一 special
  `*document-context*`（事务、栈、内容快照、amalgamate、strict-p、
  undo-recording-p、owner、thread）。`current-document-transaction` /
  `document-transaction-depth` 改读它；旧 `*document-transaction*` /
  `*document-transaction-stack*` / `*document-content-before*` /
  `*document-command-amalgamate-p*` 删除（全仓只有 2 个外部读点，已改）。
- 严格/undo 配置在 context 创建时复制；`check-document-edit-entry` 读 context。
- 行为不变：`eikonal.document/tests` 69/69（当时）、`make test` TEST-OK。

### TX1.2 挂起是一步（完成）

- `call-with-document-transaction-suspended` 换成「没有事务、没有栈」的 context，
  严格/undo 配置沿用外层。
- 新用例 `suspended-transaction-has-empty-context`：挂起内深度 0、给派生 document
  开自己的事务，返回后外层深度仍 1。

### TX1.3 线程归属（完成）

- `thread-ownership-error`（`eikonal-bug`）：strict 下 context 线程 ≠ 当前线程时
  报错；非 strict 第一次 `warn` 一次（`*thread-ownership-warned-p*`）。
- 用例 `strict-cross-thread-edit-signals-thread-ownership`：把 context 带到别线程
  编辑 → 条件命中且正文不变。
- **GUI 入口**：`*editor-thread*` / `note-editor-thread` / `check-editor-thread`
  在 `eikonal.base`；`make-editor-frame` 与 `gui-commands` 的 frame 创建时
  `note-editor-thread`，`session-edit` 与 `execute-command` 入口调用
  `check-editor-thread`。没有 editor thread 时第一次调用认领当前线程，所以
  headless 探针不受影响；strict 下别的线程进来报同一个
  `thread-ownership-error`，平时第一次 warn。
- 新探针 `dev/checks/check-editor-thread.lisp`（**5/0**）：认领、strict 跨线程
  报错且正文不变、非 strict 只 warn 一次、同线程零告警。

### TX1.4 commit-on-error 保留两个现场（完成）

- 命令事务在 body 出错后尝试提交；提交自己 signal 时改发
  `document-commit-error`，槽里带 `:original` 与 `:commit-error`，report 两行。
- 用例 `commit-on-error-keeps-both-conditions`（用测试钩子让提交失败）同时断言两个
  条件。

### TX1.5 文档（完成）

- `document-model.md` §2.7 增事务上下文/线程/commit-error 三条；
  `error-surface.md` 新增 §4「开发期条件（不进用户错误面）」。

### 证据

`eikonal.document/tests` **80/80**（新增挂起/线程/commit 用例）；`make test`
TEST-OK（typesetting 215/215、核心 382/0）；`check-editor-thread` 5/0；
`check-block-boundary-edit` 12/0、`check-page-definitions` 27/0、DP1 探针 10/10、
`make smoke` 5/0、eikonal.eikon 全部通过。TX1 线完成。
