# LM1 — 宿主 Lisp 模式：`.lisp` 随核心走，不新开仓库

> 状态：**completed**；2026-11-13 收口：L0–L4 落地（模式/package/reader、xref/describe、buffer REPL 与符号补全、font-lock、`check-lisp-mode` 55 项）；门禁 140/140。
> **结论：放核心，但保持一个独立系统。** 不新开 `../eikonal.lisp/`，也不把模式摊进
> `eikonal.base`；在 `code/lisp-mode/` 放一个核心自带的 `eikonal.lisp-mode` 系统，
> 由 `eikonal.editor` 依赖并加载。
> **排序按 AI 收益**：先做 package 跟踪 / reader / eval-defun，font-lock 与完整 REPL
> 后置。
> 上位：[EP1](2026-11-archive-batch3.tar.gz)（eval 协议）、[RP1](2026-11-archive-batch3.tar.gz)（agent 的
> eval/test 闭环）、[architecture.md](../architecture.md) §1.3（不变量，需同步修订）、
> [extending.md](../extending.md)（包/模式怎么写）。

## 0. 一句话

宿主 Common Lisp 是编辑器自己的语言，也是 agent 的工作语言；它的模式属于核心，
但不属于 `eikonal.base`——做成 `eikonal.lisp-mode` 系统，随核心发布、随核心测试，
不走包清单、不装、不跨仓。

## 1. 决定：核心自带，但不摊进 base

三条边界：

1. **它是核心系统，不是可安装包。** 没有 `eikonal-package.sexp`，没有
   `package-install` / `package-load`，没有 `:api-version` 门槛。
2. **它有独立系统。** `code/lisp-mode/` + `eikonal.lisp-mode.asd`，依赖
   `eikonal.base` / `eikonal.document` / `eikonal.theme`；`eikonal.editor` 依赖它。
   这样它能单独编译/测试，也不会把 reader、font-lock 摊进 `eikonal.base` 的包。
3. **它只用下层，不反向依赖 GUI。** 模式提供 `mode-evaluate` /
   `mode-defun-bounds` / `buffer-package` / font-lock；`eval-defun` / `compile-defun` /
   `load-file` 命令和 xref 在 `eikonal.editor`，通过泛型/钩子调用它。这样不会出现
   `lisp-mode → editor → lisp-mode` 的环。

## 2. 为什么不走包

包机制适合 Markdown、math、image 这类**可选语言/对象**；宿主 Lisp 不是可选项：

- 编辑器要编辑自己的源码；`.lisp` 打不开或没有 package 跟踪，是自举的缺口。
- agent 现在主要写 Lisp；`eval-defun` 要按 buffer 的包求值，`run-test` 要按 defun
  定位失败。这些是 AI 的基础设施，不该再经过一次安装/加载/版本闸。
- `EIKONAL_PACKAGES=0` 时仍然要能编辑 `.lisp`；核心自带最省事。
- 单人项目里，少一个 repo、少一个清单、少一次 `package-load`，就少一类 drift。
- 包机制仍有价值：Markdown / math / image / 以后的语言继续走包；Lisp 只是**明确例外**。

代价要认：

- 核心多一个系统、约一两千行；`make check` 的编译面变大。
- `architecture.md` §1.3 的「核心语言中立」要改写成「核心只内置宿主 Lisp，不依赖
  第三方语言分析器」。这不是文字游戏，是真正的取舍。
- 如果以后要把 Lisp 模式外包给包，`eikonal.lisp-mode` 的边界要足够干净——所以它
  不碰 `eikonal.editor` 的内部，只通过泛型/钩子接。

## 3. 与现有不变量怎么对齐

原文（[architecture.md](../architecture.md) §1.3）：

> 核心语言中立：`eikonal.editor` 不依赖任何语言分析器或语言包。

改成：

> **核心只内置宿主 Lisp 一种语言模式**（`eikonal.lisp-mode`）；它不依赖第三方语言
> 分析器或语言包。其他语言仍走包。

这样保留原意（核心不背第三方语言分析器的依赖），同时承认宿主 Lisp 是编辑器自身的
工作语言。`README.md`、`extending.md` 里「语言支持以包的形式接入」「内置只有 plain
text」的说法同步改。

## 4. 目标布局

```text
code/lisp-mode/
  eikonal.lisp-mode.asd
  packages.lisp
  mode.lisp
  reader.lisp
  eval.lisp
  font-lock.lisp
  faces.lisp
  test/
    packages.lisp
    reader.lisp
    eval-defun.lisp
    font-lock.lisp
    mode.lisp
```

ASDF：

```lisp
(defsystem "eikonal.lisp-mode"
  :license "BSD"
  :description "Host Common Lisp major mode (core-shipped, not a package)"
  :depends-on ("eikonal.base" "eikonal.document" "eikonal.theme")
  :serial t
  :components ((:file "packages")
               (:file "faces")
               (:file "reader")
               (:file "eval")
               (:file "mode")
               (:file "font-lock"))
  :in-order-to ((test-op (test-op "eikonal.lisp-mode/tests"))))
```

`eikonal.editor.asd` 的 `:depends-on` 加 `"eikonal.lisp-mode"`；这样
`quickload "eikonal.editor"` 就带出 `.lisp` 模式，`EIKONAL_PACKAGES=0` 也在。
`eikonal.lisp-mode` **不**依赖 `eikonal.api`（那是包契约；核心系统直接用 base）。

## 5. 模式提供什么

| 能力 | 实现 | 用到的 core 泛型/接口 |
| :--- | :--- | :--- |
| `.lisp` / `.asd` / `.cl` / `.lsp` 文件类型 | `define-file-type` | `eikonal.base` |
| `lisp-mode` / `lisp-interaction-mode` | `define-mode` | `eikonal.base` |
| `in-package` 跟踪 | `buffer-package` / `(setf buffer-package)` | EP1 新增 |
| defun 边界 | `mode-defun-bounds` | EP1 新增 |
| eval / REPL 求值 | `mode-evaluate` | EP1 新增 |
| font-lock | `add-decoration` + `:face` | `eikonal.base` / `eikonal.theme` |
| xref / describe | 模式只给 `mode-symbol-at-point`；命令在 `eikonal.editor` | `help-data` / `platform-runtime` |

核心命令 `eval-defun` / `eval-region` / `compile-defun` / `load-file` 在 RP1 A1；
`lisp-mode` 只提供边界与求值，不重复注册同名命令。

## 6. 阶段（AI 优先）

### L0 — 系统骨架 + 模式 + package + eval-defun（3–5 天，AI P0）

- `eikonal.lisp-mode` 系统骨架、packages、faces、mode；注册 `.lisp` 等后缀。
- `buffer-package`：扫 point 之前最后一个顶层 `(in-package ...)`，按
  `document-revision` 缓存；`(setf buffer-package)` 支持 `in-package` 求值后更新。
- reader：`read-form-at`（form + end offset）；不完整时 signal `incomplete-form`；
  边界扫描 `*read-eval* nil`，求值读取 `t`（与 `load` 一致）。
- `mode-defun-bounds`：v1 从 buffer 起点扫到 point；按 revision 缓存；大文件先接受
  O(n)，预算用 `check-lisp-mode` 计时。
- `mode-evaluate`：read/eval/print，返回 `(values values printed)`；`eval-result` 由
  core 填。
- `eikonal.editor.asd` 加依赖；`EIKONAL_RUN=0 ./run.sh` 构建；`EIKONAL_PACKAGES=0`
  下打开 `.lisp` 仍是 `lisp-mode`。
- 测试：reader（注释/字符串/`#| |#`/字符字面量/多字母转义）、`in-package`、
  eval-defun 边界、core 命令的 `:stale`/`:package`。
- 出口：打开 `.lisp` 自动进 `lisp-mode`；agent 的 `eval-defun` 带对包；
  `asdf:test-system "eikonal.lisp-mode"` 绿。

### L1 — xref / describe / arglist（3 天，AI P1）

- 模式提供 `mode-symbol-at-point`；`M-.` / `M-?` / `C-c C-d` 命令仍在
  `eikonal.editor`，用 `help-data` / `platform-runtime`。
- agent 用同一组数据回答「这个符号是什么/在哪定义/谁调用」。
- 出口：`.lisp` 里 `M-.` 跳到定义；`C-c C-d` 显示 arglist；`check-lisp-mode` 覆盖。

### L2 — REPL 接线（2–3 天，人侧 P2）

- `lisp-interaction-mode`：`mode-evaluate` 已在 L0；这里只接
  `C-c C-z` / `C-j` 到 core 的 `*Lisp*`（RP1 A4）。
- 出口：REPL 里 `(in-package :eikonal.lisp-mode)` 后能解析本包符号；多行 defun 可提交。

### L3 — font-lock + parens（5 天，人侧 P3，可晚于 0.1.0）

- faces：comment/string/keyword/symbol/function-name/paren；`defface` + 主题。
- 扫描器：字符串、`;` 注释、`#| |#`、`#\(`、`|sym|`；先整篇，按
  `document-edit-epoch` 失效；大文件按行区间增量。
- 出口：100k 行 font-lock 在预算内；**不阻塞 AI 验收**。

### L4 — 测试 / 文档 / 门禁（2–3 天）

- `check-lisp-mode` 进 `dev/audits/`、`manifest.sexp`、`groups.sexp`。
- `make check` 至少编译 `eikonal.lisp-mode`；`asdf:test-system` 跑单测。
- README 说明「核心自带，不是包」；`EIKONAL_PACKAGES=0` 的验收写进审计。
- 出口：`make check` 绿；`check-lisp-mode` 绿；不碰 `make packages`。

## 7. 文件所有权

| 文件 | 动作 |
| :--- | :--- |
| `code/lisp-mode/eikonal.lisp-mode.asd` | 新增 |
| `code/lisp-mode/packages.lisp` | 新增 |
| `code/lisp-mode/mode.lisp` | 新增 |
| `code/lisp-mode/reader.lisp` | 新增 |
| `code/lisp-mode/eval.lisp` | 新增 |
| `code/lisp-mode/font-lock.lisp` | 新增（L3） |
| `code/lisp-mode/faces.lisp` | 新增（L3） |
| `code/lisp-mode/test/*.lisp` | 新增 |
| `code/gui/clim-esa/eikonal.editor.asd` | `:depends-on` 加 `eikonal.lisp-mode` |
| `dev/audits/check-lisp-mode.lisp` | 新增 |
| `dev/audits/manifest.sexp`、`groups.sexp` | 登记 |
| `documentation/architecture.md` | §1.1 / §1.3 / §2.1 / §5 同步 |
| `README.md`、`documentation/extending.md` | 语言支持口径同步 |

**不碰**：`eikonal.base` 的 mode/docup 写路径、`eikonal.editor` 的 GUI 文件（除 asd
依赖）；`eval-defun` 等命令在 RP1 A1，不在本任务里另写一套。

## 8. 验收

- `EIKONAL_RUN=0 ./run.sh` 构建；`EIKONAL_PACKAGES=0 ./run.sh` 打开 `.lisp` 仍是
  `lisp-mode`（核心自带，不依赖包系统）。
- `asdf:test-system "eikonal.lisp-mode"` 绿；`check-lisp-mode` 绿。
- agent 通过 core 的 `eval` 工具，带 `:package` 对 `.lisp` buffer 做 `eval-defun`，
  返回 `eval-result` plist；`run-test` 能定位到 defun。
- 人：`C-M-x` / `C-c C-k` / `M-.` 可用；font-lock 可选。
- 不出现 `lisp-mode → editor → lisp-mode` 的依赖环；`eikonal.lisp-mode` 不依赖
  `eikonal.api`。

## 9. 与 EP1 / RP1 的顺序

| 周 | core（EP1 / RP1） | LM1 |
| :--- | :--- | :--- |
| 1 | EP1 + A0（结构化 eval） | 系统骨架、reader 单测（可先写） |
| 2 | A1（child + test + core 命令） | L0（mode + package + eval-defun） |
| 3 | A2 / A3（inspect / core） | L0 收尾 + L1（xref） |
| 4 | A4（人的 REPL / debugger） | L2（REPL 接线） |
| 5 | A5（socket / log / promotion） | L3（font-lock）+ L4（测试/门禁） |

LM1 依赖 EP1 的 `buffer-package` / `mode-defun-bounds` / `mode-evaluate` 与 RP1 A1
的 `eval-defun` 命令；RP1 不依赖 LM1。LM1 可以先用 text-mode + 默认 `CL-USER` 跑
reader 单测，等 EP1 A0 落地后再接 `mode-evaluate`。

## 10. 风险

- **核心变大**：多一个系统、一两千行；`make check` 编译面变大。用独立系统和
  `asdf:test-system` 控制，不摊进 `eikonal.base`。
- **依赖环**：`lisp-mode` 只依赖 base/document/theme，`eikonal.editor` 依赖它；
  xref/命令留在 editor，通过泛型/钩子接。
- **reader 边界**：`#.`、readtable、多字母转义、`#| |#` 都是老坑（
  [STYLE.md](../../STYLE.md#L114-L121) 记过 Python 扫描器在这上面翻车）。用 Lisp 的
  `read` 做边界，不手写扫描器。
- **font-lock 性能**：100k 行整篇扫描可能超预算；放 L3，先预算后增量；不阻塞 AI。
- **不变量口径**：`architecture.md` / `README.md` / `extending.md` 必须同步改，否则
  文档说「只有 plain text」、代码却自带 `lisp-mode`，`check-doc-facts` 之外也会漂。
- **未来外包**：如果以后要把 Lisp 模式拆回包，`eikonal.lisp-mode` 的边界要干净；
  现在不依赖 `eikonal.editor` 内部就是为这一天留的。

## 11. 结果

### 2026-11-12 — L0 第一片（已落地）

- 新增核心系统 `eikonal.lisp-mode`（`code/lisp-mode/`），`eikonal.editor` 依赖它；
  不是可安装包。
- `eikonal.base` 新增 `buffer-package` / `(setf buffer-package)` /
  `mode-evaluate` / `mode-defun-bounds`，放在 base 供核心模式特化。
- `lisp-mode`：`.lisp` / `.asd` / `.cl` / `.lsp` 文件类型、`IN-PACKAGE` 扫描、
  `mode-evaluate`、`mode-defun-bounds`。
- `eval-defun` 用户命令（`C-M-x`）：从 buffer 取 point offset、走
  `mode-defun-bounds`，求值仍走 `eval-string`，结果用 `eval-result-summary` 显示；
  `:agent-callable :no`（agent 用 `eval` 工具，不给它开 live 命令旁路）。
- `M-:` `eval-expression`：迷你缓冲读一个 form，走 `eval-string`，结果用
  `eval-result-summary` 显示；`:agent-callable :no`。
- `C-x C-e` `eval-last-sexp`：取 point 前一个 form，走同一条 `eval-string` /
  `*Lisp*` 结果 buffer。
- `M-:` / `C-M-x` / `C-x C-e` 的结果都会追加到 `*Lisp*` 结果 buffer，并分屏显示；
  `C-c C-z` 重新显示，`M-x clear-lisp-results` 清空。只是最小结果历史，不是完整
  REPL（A4 再做输入/历史/折叠）。
- L1：`mode-symbol-at-point` / `buffer-character-offset` 进 API stable（v15）；
  `mode-symbol-at-point` 在 lisp-mode 里按 token 取符号；
  `help-symbol-at-point` 优先用它，所以 `M-.` / `M-?` / `C-c C-d` / `C-h`
  在 `.lisp` buffer 里默认拿到光标下的 Lisp 符号。
- `C-c C-d` 绑到 `lisp-describe-symbol-at-point`：直接描述光标下符号，不再
  先弹迷你缓冲；`M-.` / `M-?` 仍是全局 xref 命令。
- L2 最小 REPL：`M-x lisp-repl`（`C-c C-r`）在迷你缓冲里循环读 form，
  `incomplete-form` 时继续提示 `Lisp...` 续读，Escape/空输入退出；结果进 `*Lisp*`。
  `M-x lisp-repl-last` 重跑最近一个完整 form，`lisp-run-repl-history` 按索引重跑，
  `lisp-insert-repl-history` 把条目插入输入尾巴（历史最多 50 条；持久化到
  `_eikonal-fasl/lisp-repl-history.sexp`，带 `:version 1`；损坏时移到
  `.corrupt` 并清空，REPL 启动时会提示，`M-x lisp-history-status` 可查，有 roundtrip/版本/损坏审计），
  `M-x lisp-show-repl-history` 列出历史，`lisp-search-repl-history` 按子串过滤；
  迷你缓冲里 `M-p` / `M-n` 上下翻。
- L3 第一片：`lisp-comment` / `lisp-string` / `lisp-keyword` face；`mode-enter`
  时整缓冲区扫描注释、字符串和关键字并加 decoration（`#|...|#` 跨行只做了简单支持）。
  关键字只认常见定义/控制 form（`defun` / `let` / `if` / `loop` 等）。`mode-enter`
  安装 document change listener；变更时从**首个变化行**扫到末尾，保留前缀
  decoration，块注释状态用 line cache 续上。编辑后自动更新，`C-c C-f` 仍可
  手动全量刷新。
- `M-x lisp-show-last-result`：把上一次 `eval-result` 按 status/values/printed/
  output/duration/image/condition/restarts/batch/backtrace 分节展开到 `*Lisp*`。
- `M-x lisp-show-last-error`：把上一次结果的 condition 与 worker backtrace
  展开到 `*Lisp*`。
- `C-c C-e` `eval-region`：按选区取文本求值，结果进 `*Lisp*`。
- eval-defun / eval-region / eval-last-sexp / eval-expression / REPL / load-file
  后重扫 buffer 的 `IN-PACKAGE`，求值 `(in-package ...)` 会更新后续 form 的包。
- `M-x lisp-eval-buffer`：读 buffer 里所有顶层 form，交给 `eval-batch` 一次求值；
  记录每个 form 的范围，`M-x lisp-goto-eval-form` 可按索引跳回并高亮，
  `M-x lisp-goto-first-failure` 跳到第一个失败 form，`lisp-goto-next-failure`
  循环下一个失败 form，`lisp-show-failures` 按源码文本列出失败 form；
  reader error 也包装成 `eval-result`（带字符位置），不冒泡成命令错误；
  `M-x lisp-goto-last-error` 跳回出错位置并高亮一个字符（`:error` face）；
  eval-buffer 的出错/成功路径都会记住 buffer。
- `C-c C-m` `lisp-compile-defun`：DEFUN 走 `COMPILE`，其他 form 回退 `EVAL`；
  编译失败时高亮该 form 并记录范围，可配 `lisp-goto-eval-form`。
- `C-c C-k` `lisp-load-file`：从磁盘 `LOAD` 当前 buffer 的文件；缓冲区有
  未保存修改时询问，输入 `save` 先保存再加载，回车取消。
- `dev/audits/check-lisp-mode.lisp`：55 项全绿（2026-11-13 加 `lisp-repl-mode`、`C-j`/`C-RET` 提交与 Lisp 符号补全；file-type、package、eval、
  defun/region bounds、region 文本边界、reader safety、result/batch 格式 /
  last-result / last-error / reader-jump / form-jump / failure-jump / failure-list
  命令、reader decoration、lisp-repl / lisp-repl-last / repl-clear / repl-history /
  repl-search / repl-run / repl-insert / repl-persist / history-version /
  history-corrupt / history-status / history-remove、buffer REPL、eval-buffer /
  reader position / form positions、font-lock refresh、eval-last-sexp /
  eval-expression / eval-defun / eval-region / load-file / compile-defun /
  describe-at-point 注册、font-lock、incremental font-lock、symbol-at-point、
  package refresh、change listener、last in-package）。
- 已知限制：历史导航没有 `M-p` / `M-n` 键（用 `M-x lisp-insert-repl-history` / `lisp-search-repl-history` / `lisp-run-repl-history`）；`C-g` 取消当前求值未接。
