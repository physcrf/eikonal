# LS1 — `eikonal.lisp` 包：`.lisp` 模式、reader、eval-defun 与 REPL 接线

> 状态：**design**；2026-11-12 建立，未开工。
> 跨仓：本任务只改 `../eikonal.lisp/`（新 repo）；eikonal 侧只由
> [EP1](EP1-eval-protocol.md) / [RP1](RP1-repl-image.md) 加 API。登记在这里是因为
> 任务队列只有这一处（与 LP1 的登记方式相同），eikonal 侧不跟着改。
> 上位：[EP1](EP1-eval-protocol.md)（eval 协议）、[RP1](RP1-repl-image.md)（REPL 与
> image）、[extending.md](../extending.md)（包怎么写）、
> [package-system.md](../package-system.md)（清单/安装/加载）、
> [api-stability.md](../api-stability.md)（v14 导出与边界）。

## 0. 一句话

把 `.lisp` 从「纯文本」变成「有 package、有 reader、有 eval-defun、有 font-lock、能接
REPL」的语言包；core 保持语言中立，Lisp 语法与策略都在这个包里。

## 1. 为什么是包，不是 core

- core 的不变量：**不依赖语言分析器**，内置只有 plain text（[architecture.md](../architecture.md) §1.3）。
- `.lisp` 现在是 text-mode：没有 file-type、没有 package 跟踪、没有 eval-defun。
  见 [text-mode.lisp](../../code/base/text-mode.lisp#L82)（只注册了 txt/text）。
- 包能独立测试、安装、卸载，也能给未来的 Python/JS 模式做模板。
- 这正好是第十个同级包：九个已有包都在 `../eikonal.*/`，`eikonal.lisp` 与它们同构。

## 2. 现状（2026-11-12 核对）

| 项 | 事实 |
| --- | --- |
| `.lisp` file-type | 未注册；text-mode 兜底 |
| package 跟踪 | 无；没有 `buffer-package` |
| eval-defun / compile-defun | 无 |
| font-lock | 无（Markdown 包有块样式，Lisp 没有） |
| xref | core 有 `help-data` / `help-find-symbol` / `platform-lisp-callers`，但没有 `.lisp` 模式入口 |
| API | `eikonal.api` v13；EP1 升 v14 后可用 `eval-form` / `mode-evaluate` / `buffer-package` |
| REPL | core 在 RP1 R2 提供 buffer；包提供 `lisp-interaction-mode` 与 `mode-evaluate` |

## 3. 范围

**做：**

- `eikonal-package.sexp` + `eikonal.lisp.asd` + `packages.lisp`；
- `lisp-mode` / `lisp-interaction-mode`；
- `.lisp` / `.asd` / `.cl` / `.lsp` file-type；
- `in-package` 扫描 + `buffer-package`；
- reader（form 边界、incomplete、`#.` 策略）；
- `eval-defun` / `eval-region` / `compile-defun` / `load-file`；
- font-lock（注释/字符串/括号/符号/关键字/`#| |#`）；
- `M-.` / `M-?` / `C-c C-d` 接 core 的自省；
- 测试与打包。

**不做：**

- 完整 SLIME（不实现 swank、不实现 inspector 协议）；
- 完整缩进引擎（先做 `TAB` 对齐到上一行，语义缩进后置）；
- 结构化编辑（paredit 类）；
- 跨包重构/rename。

## 4. 目标仓库

```text
../eikonal.lisp/
  eikonal-package.sexp
  eikonal.lisp.asd
  packages.lisp
  mode.lisp
  reader.lisp
  eval.lisp
  font-lock.lisp
  xref.lisp
  repl.lisp
  faces.lisp
  tests/
    packages.lisp
    reader.lisp
    eval-defun.lisp
    font-lock.lisp
    mode.lisp
  README.md
  Makefile
```

清单（照 [extending.md](../extending.md) 与九个包的现状）：

```lisp
(:name "lisp"
 :version "0.1.0"
 :api-version 14
 :kind :runtime
 :summary "Common Lisp major mode for eikonal"
 :description "`.lisp` 主模式：package 跟踪、eval-defun、font-lock、REPL 接线"
 :systems ("eikonal.lisp")
 :entry-system "eikonal.lisp"
 :requires ()
 :provides (:modes ("lisp-mode" "lisp-interaction-mode")
            :file-types ("lisp" "lsp" "cl" "asd"))
 :commands ()
 :hooks (lisp-mode-hook))
```

`:commands ()` 是刻意的：`eval-defun` / `eval-region` / `compile-defun` / `load-file`
是 core 命令（RP1 R1），按 mode 的 `mode-defun-bounds` 工作，包不重复注册一套同名命令。
包只注册模式、文件类型与 `mode-evaluate`；L2 若加 `lisp-describe-symbol` 这类包特有
命令，再往 `:commands` 里加。

ASDF：

```lisp
(defsystem "eikonal.lisp"
  :license "BSD"
  :description "Common Lisp major mode for eikonal (package)"
  :depends-on ("eikonal.api" "eikonal.document" "eikonal.rich-text")
  :serial t
  :components ((:file "packages")
               (:file "faces")
               (:file "reader")
               (:file "eval")
               (:file "mode")
               (:file "font-lock")
               (:file "xref")
               (:file "repl")))
```

包名 `#:eikonal.lisp`；短别名只在包内部用（例如 `#:lisp` 作为 `:local-nicknames` 的
别名），不要导出 `lisp:` 前缀去和 `CL` 抢读者。

## 5. API 需求（v14）

| 需求 | 符号 | 层 | 谁加 |
| --- | --- | --- | --- |
| eval 入口 | `eval-form` / `eval-string` / `eval-result-*` | stable | EP1 |
| 模式协议 | `mode-evaluate` / `mode-defun-bounds` / `buffer-package` | stable | EP1 |
| 命令定义 | `define-user-command` | stable | 已有 |
| 文件类型 | `define-file-type` | stable | 已有 |
| 装饰 | `add-decoration` / `replace-decorations` / `:face` | stable | 已有 |
| 自省 | `find-definition` / `symbol-source` / `callers` / `describe` | stable | EP1 补（若 API 没有） |
| REPL 接入 | `repl-insert-output` / `repl-prompt` | stable | EP1/RP1 |
| source location | `definition-source` / `source-location` | internal/stable | 已有 |

`eikonal.lisp` **只许**引用 `eikonal.api`、`eikonal.document`、`eikonal.rich-text`；
不许出现 `eikonal.base::` / `eikonal.editor.base::`（`check-package-api-boundary` 会红）。
如果发现某个能力只有内部符号，先在 EP1 把它升到 `eikonal.api`，不要在包里用 `::`。

## 6. 阶段

### L0 — 骨架 + 模式 + eval-defun（3–5 天）

- repo 骨架：清单、asd、packages、mode；注册 `.lisp` / `.asd` / `.cl` / `.lsp`。
- `buffer-package`：扫当前 buffer 里 point 之前最后一个顶层 `(in-package ...)`；
  按 `document-revision` 缓存；`(setf buffer-package)` 支持 `in-package` 求值后更新。
- reader：`read-form-at`（返回 form 与 end offset）；不完整时 signal `incomplete-form`；
  边界扫描用 `*read-eval* nil`，真正的求值读取用 `t`（源码可信，和 `load` 一致）。
- 命令：`eval-defun`（`C-M-x`）、`eval-region`（`C-c C-r`）、`compile-defun`
  （`C-c C-c`）、`load-file`（`C-c C-k`）；全部 `define-user-command`，
  `:safety :write`，agent 可调用时显式 `:agent-callable :yes`。
- 测试：reader（注释/字符串/`#| |#`/字符字面量/多字母转义）、`in-package`、
  `eval-defun` 边界、`load-file` 的 fasl 位置。
- 出口：打开 `.lisp` 自动进 `lisp-mode`；`C-M-x` 在 point 处求值；`C-c C-k` 载入文件；
  `EIKONAL_RUN=0` 下 `make packages` 绿。

### L1 — font-lock + parens（5 天）

- faces：`lisp-comment` / `lisp-string` / `lisp-keyword` / `lisp-symbol` /
  `lisp-function-name` / `lisp-paren`；放 `faces.lisp`，用 `defface`。
- 扫描器：字符串、`;` 注释、`#| |#`、`#\(`、`|sym|`；先整篇扫，按行范围产出
  decorations；大文件走增量（按 `document-edit-epoch` 失效）。
- 括号匹配高亮；`C-M-f/b` 前后括号（可后置）。
- 出口：100k 行文件打开与一次编辑后的 font-lock 在预算内（以 `check-lisp-mode` 的
  计时为准）；`check-lisp-mode` 覆盖 20+ 项。

### L2 — xref / describe / arglist（3 天）

- `M-.` 找定义：用 core 的 `find-definition` / `symbol-source`；找不到给消息，不静默。
- `M-?` 调用方：用 `platform-lisp-callers` 的 API 包装（EP1 升 stable）。
- `C-c C-d` describe：`describe` / `arglist`；结果进 `*Lisp*` 或帮助 buffer。
- 出口：在 `.lisp` buffer 里 `M-.` 跳到 `defun`；`C-c C-d` 显示 arglist。

### L3 — REPL 接线（2–3 天）

- `lisp-interaction-mode`：`mode-evaluate` 实现 read/eval/print，返回
  `(values values printed)`，绑 `*package*` / `*readtable*`；`in-package` 更新 buffer
  package。`eval-result` 由 core 填，包不碰线程/代际。
- `C-c C-z` 从 lisp buffer 切到 `*Lisp*`；`C-c C-c` / `C-j` 在 REPL 里提交。
- `M-p`/`M-n` 历史由 core REPL buffer 提供；包只提供 mode 与求值。
- 出口：REPL 里 `(in-package :eikonal.lisp)` 后 `(lisp-mode)` 能跑；多行 defun 可提交；
  错误带 condition/restart，与 EP1 的形状一致。

### L4 — 打包 / 文档 / 门禁（2–3 天）

- 清单校验、`make packages`、`check-package-api-boundary`、`check-api-surface`。
- 安装/加载/卸载演练；`M-x list-packages` 能看见 `lisp`。
- README：安装、键位、与 core REPL 的关系、已知限制（缩进、`#.`）。
- 出口：`package-install` → `package-load` → 打开 `.lisp` → eval-defun 全通；
  `unload-package` 后 `.lisp` 回到 text-mode。

## 7. 关键设计

### 7.1 reader 策略

| 场景 | `*read-eval*` | 理由 |
| --- | --- | --- |
| 找 defun 边界 / 扫 form | nil | 只读，不执行 `#.`；避免移动光标就执行代码 |
| REPL / eval-defun 求值 | t | 源码可信；与 `load` 一致 |
| 读 `.asd` / 配置 | nil | 数据，不是求值 |

`read-form-at` 要返回 `(values form end-offset)`；读到 EOF 且括号未闭合时 signal
`incomplete-form`，REPL 据此继续收输入。

### 7.2 defun 边界

v1 从 buffer 起点用 reader 扫到 point，记最后一个顶层 form 的 `(start end)`；按
`document-revision` 缓存。大文件下这是 O(n)，先用预算兜住（`check-lisp-mode` 计时），
后续再换「向前扫 + 括号配对」的 O(区域) 版本。

### 7.3 `eval-defun` / `compile-defun` / `load-file`

- `eval-defun`：把 region 文本交给 core `eval-string`（`thread :worker`；文本已在 frame
  取出），由 `mode-evaluate` 读、求值、打印。
- `compile-defun`：对定义形式 `eval` 即可（SBCL 编译）；不另造编译路径；报告
  `compiled-function` / 名字 / 耗时。
- `load-file`：`compile-file` 到状态目录的 fasl 缓存，`load` 之；绑 `*load-pathname*`；
  失败把 condition 交给 core，不吞。

### 7.4 font-lock

用 decorations，不建第二套属性表；`*face*` 属性由主题解析。整篇扫描先做，按
`document-edit-epoch` 失效；一次编辑只重扫受影响的行区间（v1 可整篇，预算说话）。

### 7.5 与 core REPL 的分工

| 层 | 提供 |
| --- | --- |
| core（RP1） | `*Lisp*` buffer、prompt、history、`C-j`、取消、结果呈现 |
| `eikonal.lisp` | `lisp-interaction-mode`、`mode-evaluate`、`in-package`、补全候选 |

core 不认识 Lisp 语法；包不认识 buffer/CLIM 之外的 GUI 细节。这条边界与
[architecture.md](../architecture.md) §1.3 的「核心语言中立」一致。

## 8. 测试与验收

**单测（headless，`sbcl --non-interactive --load tests/run.lisp`）：**

- `reader`：注释、字符串、`#| |#`、`#\(`、`|A#|`、不完整 form、尾随垃圾。
- `eval-defun`：point 在 defun 内/外/末尾；嵌套 form；注释在 form 前。
- `mode`：`.lisp` / `.asd` 走 `lisp-mode`；`in-package` 改变 `buffer-package`。
- `font-lock`：注释/字符串/关键字/paren 的 span；`#| |#` 不吞后面的代码。
- `repl`：`mode-evaluate` 的 read/eval/print；`in-package` 后符号解析。

**包级：**

- `make packages` 全绿；`check-package-api-boundary` 的 `::` = 0；
- `check-package-runtime` 的 API 符号都有定义；
- `package-install` → `package-load` → `unload-package` 三步演练。

**手工：**

1. 打开 `foo.lisp`，状态行显示 `Lisp`；`C-M-x` 求值当前 defun，echo 区显示值。
2. `C-c C-k` 载入文件；错误进 `*Lisp*`，带 condition/restart。
3. `M-.` 跳到定义；`C-c C-d` 显示 arglist。
4. `C-c C-z` 进 `*Lisp*`，`(in-package :foo)` 后能解析 `foo:` 符号。
5. font-lock：注释/字符串/括号/关键字着色；100k 行不卡。

## 9. 跨仓顺序

| 周 | core（EP1 / RP1） | `eikonal.lisp`（LS1） |
| --- | --- | --- |
| 1 | EP1 + R0（eval 原语） | repo 骨架、reader 单测（可先写） |
| 2 | R1（模式协议 / eval-defun 命令） | L0（模式 + package + eval-defun） |
| 3 | R2（REPL buffer） | L1（font-lock）/ L2（xref） |
| 4 | R3（debugger / inspector） | L3（REPL 接线） |
| 5 | R4（core / image） | L4（打包 / 文档） |
| 6 | R5（child / socket / agent） | 发布 0.1.0；补审计 |

依赖是单向的：LS1 依赖 EP1 的 API 与 RP1 R1/R2 的 REPL buffer；RP1 不依赖 LS1。
LS1 可以先用 text-mode + 默认 `CL-USER` 跑 L0 的 eval-defun，等 RP1 R1 落地后再接
`mode-evaluate`。

## 10. 风险

- **reader 边界**：`#.`、readtable、多字母转义、`#| |#` 都是老坑（
  [STYLE.md](../../STYLE.md#L114-L121) 记过 Python 扫描器在这上面翻车）。用 Lisp 的
  `read` 做边界，不手写扫描器；只对「不完整」做条件判断。
- **font-lock 性能**：100k 行整篇扫描可能超预算；先整篇 + 预算，再按行区间增量。
- **fasl 位置**：`compile-file` 的输出要落到 `_eikonal-fasl`/状态目录，不能写进源码树；
  加载前清 stale fasl。
- **包边界**：一不小心就用 `eikonal.base::`；EP1 没升 stable 的能力先在 EP1 补，
  不在包里绕过审计。
- **缩进**：v1 只做 `TAB` 对齐，别承诺 Emacs 级缩进；用户会拿它和 SLIME 比。
- **API 版本**：`eikonal.lisp` 的 `:api-version 14` 要求核心先升到 14；顺序不能反。

## 11. 结果

（未开工。）
