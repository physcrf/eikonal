# DI1 · document 不变量：strict 断言 + 5 秒 fuzz

> 状态：completed（2026-11-24；已归档为
> [../archive/2026-11-DI1-document-invariants.md](../archive/2026-11-DI1-document-invariants.md)）。
> 所有权：`code/document/`、`code/base/document-session*.lisp`、`dev/audits/`。

## 1. 出口判据

- 1 万步随机 `insert/delete/replace/undo/redo/annotation` 不违反：
  位置合法、注解单调、行索引一致、undo 后 revision 单调；
- 没有新增门禁或 CI；
- 严格模式（`*eikonal-strict*`）由命令边界按需调用。

## 2. 落点

- `code/document/invariants.lisp`：`document-invariant-error`、
  `check-document-invariants`、`run-document-fuzz`。
- `code/base/document-invariants.lisp`：`check-document-line-index`、
  `check-document-invariants-strict`。
- `code/base/document-session-edit.lisp`：`session-edit :after` 只在
  `*eikonal-strict*` 下调用两个检查。
- `dev/audits/check-document-invariants.lisp`：10k 步 fuzz + 坏 annotation +
  行索引 + strict hook。

## 3. 结果

### 3.1 改了哪些文件

- `code/document/invariants.lisp`（新）：`document-invariant-error`、
  `check-document-invariants`、`run-document-fuzz`（可带每步 `:check` 钩子）。
- `code/base/document-invariants.lisp`（新）：`check-document-line-index`、
  `check-document-invariants-strict`。
- `code/base/document-session-edit.lisp`：`session-edit :after` 在
  `*eikonal-strict*` 下调用结构 + 行索引检查。
- `code/document/eikonal.document.asd`、`code/document/packages.lisp`、
  `code/base/eikonal.base.asd`、`code/base/packages.lisp`：组件与导出。
- `dev/audits/check-document-invariants.lisp`（新）。

### 3.2 跑过哪些命令/探针

- `sbcl --non-interactive --load dev/audits/check-document-invariants.lisp`
  → 7/7；10k 步随机操作 0 违反（0.046s，revision 8030）。
- `dev/check-all.sh --full` → `CHECK-ALL-OK`。
- `make docs` → 链接与退役术语绿。

### 3.3 数字与遗留

- 四类不变量都覆盖：位置合法（节点边界 + 文本 run 内采样）、注解非空/端点合法、
  行索引与 plain text 一致、undo/redo 后 revision 不回退。
- 不是门禁：`*eikonal-strict*` 默认 NIL；`check-document-invariants` 只由
  `session-edit :after` 在严格模式下调用，`run-document-fuzz` 只在 REPL/手动审计跑。
- 结构检查目前走整个 document，而不是只查本次事务范围；严格模式是调试开关，
  这个代价可接受。
