# TD1 · 小账：style、伪常量、SBCL 分支、Lisp 模式与已知限制

> 状态：in-progress（2026-11-24 开窗，LR1 P5；随 ER1 的改动顺手开）。
> 所有权：`STYLE.md`、`COMPATIBILITY.md`、`code/gui/clim-esa/chat/chat-commands.lisp`、
> `code/gui/clim-esa/gui.lisp`、`code/rich-text/rich-text.lisp`、
> `code/gui/clim-esa/gui-commands.lisp`、本文件。

## 1. 出口判据（来自 LR1）

- `make style` 绿；
- 189 个 `+常量+` 用 `defparameter`：有结论；
- `#-sbcl` 分支：有结论（删掉或说明为什么留）；
- 头部重复：EF1 的 `write-page-header` 已合并；
- Lisp 模式：接受「够用」或做 reader/CST，二选一并留下理由；
- `gui-commands.lisp` 的「这里大概是错的」注释：改掉或写成已知限制。

## 2. 结论与改动

### 2.1 `make style` 绿

三个文件的注释中英混用清掉：
`code/gui/clim-esa/chat/chat-commands.lisp`（8 处英文注释译成中文）、
`code/gui/clim-esa/gui.lisp`（5 处）、`code/rich-text/rich-text.lisp`（5 处中文注释
译成英文，跟文件自身语言一致）。`python3 tools/check-style.py --tracked` 现在 381 个
文件、0 问题。

### 2.2 伪常量：`defparameter` 是有意选择

189 个 `+name+` 继续用 `defparameter`，不改成 `defconstant`。理由写进
[STYLE.md §7](../../STYLE.md)：这些值多是可调参数/默认路径/协议版本，热重载与 REPL
调试比编译期内联更重要；真需要编译期常量的个案在定义处单独加重定义保护。新代码
沿用同一约定。

### 2.3 `#-sbcl`：保留但不承诺

项目只支持 SBCL（当前基线 2.6）。`#-sbcl` 分支没有进日常门禁、也没有 CI 编译过；
保留它们只为别的实现至少能读到明确错误，不构成兼容承诺。新代码不再加 `#-sbcl`
门面；实现相关接口用 `#+sbcl` 包一层并注明（EF1 §6）。这条写进
[COMPATIBILITY.md](../../COMPATIBILITY.md)「实现与平台」。

### 2.4 头部重复：已由 EF1 合并

`base:write-document-to-stream` 与 `eikonal.eikon:write-eikon-document-to-stream`
现在共用 `EIKONAL.PAGE:WRITE-PAGE-HEADER`；EF1 归档 §7.1 有记录。TD1 不再重复做。

### 2.5 Lisp 模式：接受「够用」，不做 reader/CST

`eikonal.lisp-mode` 保持行级 font-lock + 现有的 package/reader/defun 命令，不新写
reader/CST。理由：日常编辑/阅读 Lisp 的收益主要在包跟踪、缩进、xref 与 eval，行级
font-lock 已经覆盖；CST 模式会引入第二套 reader/缩进/结构编辑状态，收益与维护成本
不成比例。已知限制写在模式自身的 docstring 与 `status.md`，不再作为 TD1 待办。

### 2.6 `gui-commands.lisp` 的「这里大概是错的」

改成明确的已知限制：命令只把**当前窗口**的视口带回光标，分窗里其他窗口不跟随；
`CURRENT-WINDOW` 可能为 NIL，用 `WHEN` 守住，不让错误逃出命令循环。

## 3. 结果

- 改了哪些文件：`STYLE.md`、`COMPATIBILITY.md`、
  `code/gui/clim-esa/chat/chat-commands.lisp`、`code/gui/clim-esa/gui.lisp`、
  `code/rich-text/rich-text.lisp`、`code/gui/clim-esa/gui-commands.lisp`、本文件。
- 跑过哪些命令/探针：`make style` → 381 文件 0 问题；`make docs` → 链接与退役术语绿。
- 数字与遗留：`ignore-errors`/restart 属于 ER1，不在 TD1 重复；Lisp 模式阅读器/CST
  明确不做；`#-sbcl` 分支保留为不承诺的兜底。
