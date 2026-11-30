# LR3 · session backend 协议化

> 状态：completed（2026-11-30 开窗并完成）。
> 来源：LR2 遗留的架构项；Lisp 评价指出 `:backend` 关键字 + `ecase` + `typep`
> 把开放协议退化成了封闭枚举。
> 规则：不建门禁、不加审计；验收用构建、REPL 与现有测试。

## 0. 目标

`session-backend` 的公开返回值保持关键字（`eikonal.eikon` 等兄弟包和 GUI 都在
`(eq ... :tree)`，不能无谓破坏），但 session 内部持有 backend **对象**，
插入/删除/替换由 CLOS 泛函数分派，而不是三个 `ecase`。

## 1. 形状

- `session-backend` 类 + `buffer-session-backend` / `tree-session-backend` /
  `builder-session-backend` 子类。
- `session-backend-object`（内部）返回对象；`session-backend`（公开）返回
  `:buffer` / `:tree` / `:builder`。
- `make-document-session :backend` 接受关键字或对象，统一规范成对象。
- `%session-insert` / `-delete` / `-replace` 改成对 backend 对象的泛函数方法。
- GUI/兄弟包现有的 `(eq (session-backend session) :tree)` 不改。

## 2. 出口判据

- `code/base/document-session-edit.lisp` 里不再有 `ecase (session-backend ...)`。
- `make-buffer-document-session` / `:tree` / `:builder` 三种 session 的编辑行为
  与改前一致；builder 仍报 `DOCUMENT-IMMUTABLE-ERROR`。
- 兄弟包 `eikonal.eikon` 的 `(eq (session-backend session) :tree)` 仍为真。
- `eikonal.document` 测试与 `EIKONAL_RUN=0 ./run.sh` 仍通过。

## 3. 本窗拥有

`code/base/document-session.lisp`、`code/base/document-session-edit.lisp`、
`code/base/packages.lisp`（只在需要导出新符号时）。

## 4. 结果

### 2026-11-30

改了：

- `code/base/document-session.lisp`：新增 `session-backend` 类及 buffer/tree/builder
  子类、`session-backend-kind`、`make-session-backend`；session 槽改持对象
  （`session-backend-object`，内部）；公开 `session-backend` 仍是关键字函数，
  GUI 与 `eikonal.eikon` 的 `(eq ... :tree)` 不需要改。
- `code/base/document-session-edit.lisp`：`%SESSION-INSERT` / `-DELETE` /
  `-REPLACE` 不再 `ecase`，改为对 backend 对象的 `backend-insert` /
  `backend-delete` / `backend-replace` 泛函数方法；builder 仍报
  `DOCUMENT-IMMUTABLE-ERROR`。
- 文档：本任务与 `documentation/README.md` / `tasks/README.md` 登记。

跑过：

- REPL：buffer session 插入后 `"abcY"`；tree session 插入后 `"aYbc"`，
  `(eq (session-backend s) :tree)` 为 `T`；builder 插入报
  `DOCUMENT-IMMUTABLE-ERROR`；`session-backend` 分别答 `:BUFFER` / `:TREE`。
- `(asdf:test-system "eikonal.document")`：25/25（改前基线，本次未动 document）。
- `EIKONAL_RUN=0 ./run.sh`：`BUILD-OK`；own compile 警告不含
  `document-session.lisp` / `document-session-edit.lisp`。

遗留：无。下一项建议按 `documentation/tasks/README.md` 的 LR 系列继续
（API 生成化 / lisp-mode / 布局 / 存储与绘制）。
