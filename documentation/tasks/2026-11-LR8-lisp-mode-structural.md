# LR8 · lisp-mode 的结构化高亮（第一片）

> 状态：completed（2026-11-30 开窗并完成）。
> 来源：LR5 遗留的“结构化 font-lock”评价——只高亮注释/字符串/关键字，
> `def*` 后面的名字仍是普通文本。

## 0. 目标

在现有按行扫描上补一层结构：`DEFUN`/`DEFMACRO`/`DEFCLASS`/... 后面的下一个 token
用 `lisp-function-name` face；`DEFPACKAGE`/`IN-PACKAGE` 后面的 token 用
`lisp-package-name`。行内完成，不做跨行/语言服务器。

## 1. 改动

- `code/lisp-mode/font-lock.lisp`：新增 `+definition-keywords+`、
  `+package-keywords+`、`%name-char-p`、`%next-name-span`；`%scan-keywords`
  在确认关键字未被注释/字符串覆盖后，给下一个名字加结构 face。
- `code/lisp-mode/faces.lisp`：新增 `lisp-function-name` / `lisp-package-name`
  两个 defface（light/dark 各一组颜色）。

## 2. 出口判据

- 对 `"(defun foo (x) x)\n(in-package :cl-user)\n"`：
  `defun` = `:lisp-keyword`（0:1-0:6），`foo` = `:lisp-function-name`（0:7-0:10），
  `in-package` = `:lisp-keyword`（1:1-1:11），`cl-user` = `:lisp-package-name`
  （1:12-1:20）。
- 注释/字符串里的 `defun foo` 不产生结构 face（沿用 `%covered-p`）。
- `EIKONAL_RUN=0 ./run.sh` 仍 `BUILD-OK`。

## 3. 结果

改了：

- `code/lisp-mode/font-lock.lisp`、`code/lisp-mode/faces.lisp`。

跑过：

- REPL：上述四个 span/face 全部符合；装饰按行/列打印。
- `EIKONAL_RUN=0 ./run.sh`：见提交记录。

遗留：跨行的定义名、reader 感知缩进、包限定符号前缀仍是后续片。
