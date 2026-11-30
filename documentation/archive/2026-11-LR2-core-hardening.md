# LR2 · Lisp 评价第二轮：核心加固

> 状态：completed（2026-11-29 开窗并完成 P0）。
> 来源：2026-11-29 的 Lisp 评价、宏讨论与合并建议。
> 规则：**不建门禁、不加审计、不搬 check-* 脚本**。验收只用
> `EIKONAL_RUN=0 ./run.sh` 构建、`./dev/repl.sh --compile/--load`、真实窗口一次。
> 一次只改本文件列出的「本窗拥有」文件；工作树里别人的改动（例如
> `code/gui/clim-esa/base/cjk-font.lisp`）不碰、不提交。

## 0. 目标

先修会伤数据的（事务/撤销），再修会误导人的（页面登记、API 文档），最后做纯清理。
宏只保留“让定义只剩一处”的三条，不做检查型宏。

## 1. 清单

| 子项 | 状态 | 一句话 |
| :--- | :--- | :--- |
| LR2.1 | 完成 | `define-page-function`：函数与页面白名单合成一个 form |
| LR2.2 | 完成 | `surface.lisp` 只在 docstring 缺失时补占位 |
| LR2.3 | 完成 | 事务回滚改用 O(1) 内容快照，不再依赖 edit 日志 |
| LR2.4 | 完成 | undo/redo 出错时恢复快照、事务放回原栈 |
| LR2.5 | 完成 | 注解边界检查；嵌套路径位置明确拒绝 |
| LR2.6 | 完成 | 命令宏去重、第三个参数改名，不动调用点 |
| LR2.7 | 完成 | 死代码与过期文档清理（`*document-command-context-p*` 保留） |

不在本窗：backend 协议化、布局权威收敛、存储/绘制重写、lisp-mode 重做、
API 生成化。它们等真实痛点或下一个架构窗口。

## 2. 子项与出口判据

### LR2.1 `define-page-function`

- 文件：`code/page/page-whitelist.lisp`、`code/page/packages.lisp`、
  `code/rich-text/rich-text.lisp`（第一个迁移点）。
- 形状：`(define-page-function (name &key provider documentation) lambda-list body...)`
  展开成 `defun` + `eval-when` 里的 `define-page-operator`。
- 出口：`make-rich-text` 改用宏；`.eikon` 页面里的 `make-rich-text` 仍能读回。

### LR2.2 docstring 守卫

- 文件：`code/api/surface.lisp`。
- 出口：加载 `eikonal.api` 不再覆盖已存在的函数/类/变量文档。

### LR2.3 事务内容快照

- 文件：`code/document/transaction.lisp`、`code/document/simple-document.lisp`、
  `code/document/undo.lisp`。
- 观察：`%simple-nodes` 与 annotations/decorations 都是 `setf` 新对象，快照只是引用，
  O(1)。
- 出口：事务体在 splice 与 note-edit 之间报错时，节点、注解、revision、undo 栈
  全部回到事务前；对象编辑仍用 revert 闭包回退。

### LR2.4 undo/redo 压栈顺序

- 文件：`code/document/undo.lisp`。
- 出口：undo/redo 中途报错时内容恢复到操作前，事务仍在原栈。

### LR2.5 注解边界与路径

- 文件：`code/document/simple-document.lisp`、`code/document/simple-document-edit.lisp`、
  `code/document/protocol-document.lisp`。
- 出口：越界注解在写入时被拒；`depth > 1` 的路径位置在编辑时明确报错，
  `document-position-from-path` 不再放行穿过叶子的路径。

### LR2.6 命令宏去重

- 文件：`code/gui/clim-esa/base/command-source.lisp`。
- 出口：三个宏共用 `%expand-command`，第三个参数改名为 `docstring-or-empty`，
  现有调用点不动。

### LR2.7 清理

- 文件：`code/typesetting/box.lisp`、`code/base/document-session.lisp`、
  `code/gui/clim-esa/chat/chat-surface-support.lisp`、`code/base/eikonal.base.asd`、
  `code/chat/store.lisp`、`STYLE.md`。
- 出口：`vbox-from-boxes` 与两个没人读的特殊变量要么删、要么真正使用；
  过期注释与“0 问题/round-trip 一字不差”的说法改成事实。

## 3. 本窗拥有

- `code/page/`、`code/api/surface.lisp`、`code/document/`、`code/rich-text/rich-text.lisp`、
  `code/gui/clim-esa/base/command-source.lisp`、上面 LR2.7 列出的文件。
- 不碰 `code/gui/clim-esa/base/cjk-font.lisp` 及其他窗口的未提交改动。

## 4. 结果

### 2026-11-29 · P0 全部落地

改了：

- `code/page/page-whitelist.lisp` / `code/page/packages.lisp`：新增并导出
  `define-page-function`；`code/rich-text/rich-text.lisp` 的 `make-rich-text`
  改成宏定义（旧 `eval-when` 登记删除）。宏处理了 body docstring 与
  `:documentation` 同时存在时的重复 docstring 警告：函数用 body 的 docstring，
  操作符用 `:documentation`。
- `code/api/surface.lisp`：稳定面 docstring 只在缺失时补占位，不再覆盖实现文档。
- `code/document/transaction.lisp`、`simple-document.lisp`、`undo.lisp`：
  新增 `document-content-snapshot` / `restore-document-content`（O(1)，节点向量 +
  change state 两个引用）；事务开始时抓快照，rollback 恢复快照并只回退对象编辑；
  undo/redo 失败时恢复快照并把事务放回原栈。
- `code/document/simple-document.lisp`：注解端点必须落在文档内；允许 text-run
  的 `offset == length` 以兼容既有注解。
- `code/document/simple-document-edit.lisp`、`protocol-document.lisp`：
  编辑入口拒绝 `depth > 1` 的路径位置；`document-position-from-path` 不再放行
  穿过叶子的路径。
- `code/gui/clim-esa/base/command-source.lisp`：三个命令宏共用
  `%expand-command-definition`；第三位改名 `docstring-or-empty` 并注明不是
  CLIM arg-descriptors。
- `code/typesetting/box.lisp` / `packages.lisp`：删除无调用者、无纵向布局的
  `vbox-from-boxes`。
- `code/chat/store.lisp`：文件头不再声称“round-trip 一字不差”，写明 16K 截断。
- `code/base/eikonal.base.asd`：删掉指向不存在的 `TEXT-BUFFER.LISP` /
  `DOCUMENT-CURSOR.LISP` 的注释。
- `STYLE.md`：把“机械/结构都是 0”改成 2026-11-29 的实际 19 个文件（记账项）。
- `code/gui/clim-esa/chat/chat-surface-support.lisp`：删除没人读的
  `*chat-pane-drawing*`。

**保留**：`*document-command-context-p*` 没有删。原以为没人读，但
`dev/audits/check-document-model.lisp` 会绑它；它是给包/探针的扩展点，保留
defvar、export 与命令循环里的绑定。

跑过：

- `sbcl --non-interactive --no-userinit --load dev/bootstrap.lisp` +
  `ql:quickload` 加载 `eikonal.document` / `eikonal.page` / `eikonal.api` /
  `eikonal.rich-text` / `eikonal.typesetting` / `eikonal.editor` / `eikonal.buffer-storage`。
- REPL 探针：未记录的 splice 后报错 → 文本回到 `"abc"`、`undoable=NIL`；
  正常插入 + undo 回到 `"abc"`；text-buffer 同样；越界注解、叶子路径、
  嵌套路径插入都报 `DOCUMENT-BOUNDARY-ERROR`；合法注解仍可加；
  `document-insert` 的 docstring 仍是实现里那段，不是 API 占位。
- `(asdf:test-system "eikonal.document")`：25/25 通过。
- `EIKONAL_RUN=0 ./run.sh`：`BUILD-OK`；own compile 警告 11 条，均在
  package/descriptor 与 harness，非本次改动文件（rich-text 的重复 docstring
  警告已修掉）。

遗留（不在本窗）：backend 协议化、布局权威收敛、存储/绘制、lisp-mode、
API 生成化。建议下一个窗口只挑一个，不要并行。
