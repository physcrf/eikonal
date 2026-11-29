# LR15 · lisp-mode 的第一个缩进实现

> 状态：completed（2026-11-30 开窗并完成）。
> 来源：LR2 遗留的“lisp-mode 只有高亮，没有 reader 感知缩进”；
> `MODE-INDENT-LINE` 之前是空扩展点。

## 0. 目标

给 lisp-mode 一个可用的第一片缩进：按上一个非空行到当前行的括号栈（忽略字符串/
注释）算列；`DEF*` 身体 +2；以 `)` 开头的行对齐到匹配的 `(`。不做完整 special-form
表，不接 TAB/RET 命令（命令层接线是下一步）。

## 1. 改动

- `code/lisp-mode/indent.lisp`：`%scan-line-parens`（字符串/注释/括号栈）、
  `lisp-indent-for-line`、`base:mode-indent-line` 的 lisp-mode 方法。
- `code/lisp-mode/eikonal.lisp-mode.asd`：`indent` 排在 `mode` 之后。

## 2. 出口判据

- `"(defun foo ()\n(bar)\n)"`：行 1 缩进 2，行 2（`)`）缩进 0；
  作用后文本为 `(defun foo ()\n  (bar)\n)`。
- 字符串/注释里的括号不改变缩进（扫描器按字符状态处理）。
- `eikonal.lisp-mode` / `eikonal.editor` 加载无错误，`EIKONAL_RUN=0 ./run.sh` 仍 OK。

## 3. 结果

改了上述两个文件 + 文档。

跑过：

- REPL：上述三段式文本，行 1 indent=2/col=2，行 2 indent=0/col=0；
  作用后文本符合预期。
- 加载 `eikonal.lisp-mode` 与 `eikonal.editor`：无编译错误。
- `EIKONAL_RUN=0 ./run.sh`：见提交记录。

遗留：没有 `TAB`/`RET` 命令绑定；没有 `let`/`cond`/`loop` 的专用缩进规则；
嵌套表达式按“最内层 `(` + 1”处理。下一次动命令层时再接 `mode-indent-line`。
