# LR17 · lisp-mode 缩进的 M-x 入口

> 状态：completed（2026-11-30 开窗并完成）。
> 来源：LR15 只实现了 `MODE-INDENT-LINE` 扩展点，没有用户入口。

## 0. 目标

加一个用户命令 `lisp-indent-line`（M-x 可见），把当前缓冲区交给
`MODE-INDENT-LINE`；非 lisp-mode 只显示消息，不猜。TAB 绑定留给交互设计，
本窗不做。

## 1. 改动

- `code/gui/clim-esa/lisp-indent-command.lisp`：`define-user-command
  (lisp-indent-line ... :command-table global-table)`；只对
  `eikonal.lisp-mode:lisp-mode` 调用。
- `code/gui/clim-esa/eikonal.editor.asd`：组件排在 `gui-commands` 之后。

## 2. 出口判据

- 加载 `eikonal.editor` 后，`LISP-INDENT-LINE` 的 `fboundp` 为 T、
  `user-command-p` 为 T。
- `EIKONAL_RUN=0 ./run.sh` 仍 `BUILD-OK`。

## 3. 结果

改了上述两个文件 + 文档。

跑过：

- 加载 `eikonal.editor`：命令符号 `fboundp=T`、`user-command-p=T`。
- `EIKONAL_RUN=0 ./run.sh`：见提交记录。

遗留：没有 TAB/RET 绑定；命令只在 M-x 里。真实窗口未演练。
