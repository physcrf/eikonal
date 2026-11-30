# LR5 · lisp-mode 的读缓存

> 状态：completed（2026-11-30 开窗并完成）。
> 来源：LR2 遗留的 lisp-mode 评价——`IN-PACKAGE` 跟踪与 `defun` 边界每次都
> `document-plain-text` + `read-from-string` 整篇重读。

## 0. 目标

M-. / eval-defun 反复问同一个缓冲区时，不再每次整篇读；缓存按 document revision
失效。结构化的 font-lock（`def*` 名字、包限定符号）不在本窗，见 §4 遗留。

## 1. 改动

- `reader.lisp`：新增 `buffer-form-spans`，一次读出全部顶层 form 的
  `(START . END)`；遇到读不完整的 form 就停，保留已读部分。
- `mode.lisp`：`lisp-mode-state` 新增 `form-spans` / `form-spans-revision`；
  `mode-defun-bounds` 用 revision 键缓存，找不到 state 时退回原来的
  `read-buffer-form`。
- `mode.lisp`：`refresh-buffer-package` 加弱哈希缓存（buffer → revision/package），
  未改动时只把缓存写回 `BUFFER-PACKAGE`。

## 2. 出口判据

- 缓存返回的 form 边界与 `read-buffer-form` 在首、中、尾、末尾空白处逐点一致。
- 编辑后 revision 变化，缓存重算。
- `EIKONAL_RUN=0 ./run.sh` 仍 `BUILD-OK`。

## 3. 结果

改了：

- `code/lisp-mode/reader.lisp`：`buffer-form-spans`。
- `code/lisp-mode/mode.lisp`：state 槽、revision 键的 `lisp-mode-form-bounds`、
  `refresh-buffer-package` 的弱哈希缓存。

跑过：

- REPL：两段 form 的文本，`buffer-form-spans` = `((0 . 15) (16 . 31))`；
  `mode-defun-bounds` 在 point 0/10/16/30 与 `read-buffer-form` 全部一致。
- `EIKONAL_RUN=0 ./run.sh`：`BUILD-OK`（own compile 0）。

遗留：结构化 font-lock / reader 感知缩进仍是更大的产品项，未在本窗做；
`mode-symbol-at-point` 仍取整篇文本，等下一次动 lisp-mode 时一起收。
