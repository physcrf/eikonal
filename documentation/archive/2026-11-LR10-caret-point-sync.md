# LR10 · caret 的唯一公开 setter

> 状态：completed（2026-11-30 开窗并完成）。
> 来源：LR2 遗留的“光标有两份”——`view-state-caret` 是真相，buffer 的 point 是
> 投影；GUI 有多处直接 `SETF VIEW-STATE-CARET`，point 停在旧位置，行号/搜索读串。

## 0. 目标

只保留一个公开入口 `session-set-caret`：写 caret 并同步 buffer point；GUI/包不再
直接 `SETF`。内部 undo 也走 `%session-note-caret`。

## 1. 改动

- `code/base/document-session-edit.lisp`：新增并导出 `session-set-caret`。
- `code/base/packages.lisp`：导出 `#:session-set-caret`。
- `code/base/document-session-undo.lisp`：改成 `%session-note-caret`。
- GUI：`windows-ops`、`document-editor`、`hyperlink-commands`、
  `chat-transcript-follow`（两处）、`chat-commands` 改用 `base:session-set-caret`。

## 2. 出口判据

- 全仓直接 `SETF (VIEW-STATE-CARET ...)` 只剩 `document-session-edit.lisp` 里的
  唯一实现。
- buffer session 设 caret 到 1:1 后，`edit:point` 的 line/column 也是 1:1。
- `EIKONAL_RUN=0 ./run.sh` 仍 `BUILD-OK`。

## 3. 结果

改了：上面 6 个文件 + 本任务/README。

跑过：

- `grep` 确认只剩 `document-session-edit.lisp:89` 一处 setf。
- REPL：buffer session `session-set-caret` 到 (1,1)，caret 与 `edit:point` 都是
  1:1。
- 加载 `eikonal.editor` 无编译错误；`EIKONAL_RUN=0 ./run.sh` 见提交记录。

遗留：tree/builder session 没有 point，`session-set-caret` 只动 caret（与旧行为
一致）；未做真实窗口验收。
