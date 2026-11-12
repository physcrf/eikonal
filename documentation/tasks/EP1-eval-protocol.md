# EP1 — eval 协议：人、agent、页面、配置走同一条求值路径

> 状态：**design**；2026-11-12 建立，未开工。
> 上位：[architecture.md](../architecture.md) §1.0（同一命令三个调用者）、
> [command-layer.md](../command-layer.md)（命令结果与可见性）、
> [api-stability.md](../api-stability.md)（v14 导出规则）。
> 实现分在 [RP1](RP1-repl-image.md)（core）与 [LS1](LS1-eikonal-lisp-package.md)
> （`eikonal.lisp` 包，跨仓）。
> 相关：[chat.md](../chat.md)（运行时写与审批）、[status.md](../status.md)（当前缺口）。

## 0. 一句话

把「读一个 form、在哪个线程求值、值和条件怎么带回来、谁能取消、谁能审批」收成一套
`eval-request` / `eval-result`；人、agent、`.eikon` 页面、`config.lisp` 都走它，差别只在
策略，不在第二条求值路径。

## 1. 现状（2026-11-12 核对）

| 入口 | 现在走哪 | 线程 | 结果 | 恢复 |
| --- | --- | --- | --- | --- |
| 人的 eval / REPL | **没有** | — | — | — |
| agent | `platform-lisp-eval`（[platform-write.lisp](../../code/gui/clim-esa/platform-write.lisp)） | 调用线程（工具线程） | 手写 plist | 部署闸 + 逐次审批 |
| `.eikon` 页面 | [file-io-read.lisp](../../code/base/file-io-read.lisp) 直接 `eval` | frame（打开文件时） | 条件 | 无 |
| `config.lisp` | [init-file.lisp](../../code/gui/clim-esa/init-file.lisp) 直接 `load` | 启动阶段 | 日志 | 无 |

问题不是「有没有 eval」——agent 侧已经有 `lisp-eval`、`describe`、`arglist`、`callers`、
`load-system`，甚至有 image 代际计数（[platform-self.lisp](../../code/gui/clim-esa/platform-self.lisp#L12-L30)）。
问题是**四个入口各写各的**：线程假设不同、结果形状不同、审批规则不同、取消语义没有。
人这一侧则完全是零。

## 2. 范围

**做：**

- `eval-request` / `eval-result` 两个类型与访问器；
- `:worker` / `:frame` / `:child` 三层线程矩阵与「读—算—呈现」拆分；
- 条件、restart、输出、耗时、image 代际的统一携带；
- 取消、超时、审批的策略接口；
- 四个入口的迁移路径与 API v14 的导出清单。

**不做：**

- 不做 Swank/SLIME 兼容（[RP1](RP1-repl-image.md) R5 只做本地 socket，协议稳了再谈）；
- 不做远程/多用户鉴权；
- 不做完整的 debugger 协议（RP1 R3 只做 `*Debugger*` 的 condition/restart/backtrace）；
- 不做语言 parser（`eikonal.lisp` 包自己实现）。

## 3. 类型

### 3.1 `eval-request`

| 槽 | 类型 | 默认 | 说明 |
| --- | --- | --- | --- |
| `form` | t | — | 已读出的 Lisp 对象；`eval-form` 的输入 |
| `source` | keyword | `:repl` | `:repl` / `:command` / `:tool` / `:page` / `:config` / `:child` |
| `package` | package | `*package*` | 求值时绑定的包 |
| `readtable` | readtable | `*readtable*` | 读 form 用的 readtable（只有 `eval-string` 用） |
| `buffer` | buffer / nil | nil | 来源缓冲区，用于 source location 与呈现 |
| `mode` | mode / nil | nil | 决定 `mode-evaluate` / `mode-defun-bounds` |
| `thread` | `:worker` / `:frame` / `:child` | `:worker` | 见 §4 |
| `timeout` | real / nil | 5 | 秒；nil = 不超时（只给可信入口） |
| `approval` | `:none` / `:ask` / `:deny` | `:none` | agent / socket 用 `:ask` |
| `restart` | keyword / nil | nil | 预选的 restart 名（agent 重试） |
| `generation` | integer / nil | nil | 调用方看到的 image 代际；与当前不符时在结果里标记 |

### 3.2 `eval-result`

| 槽 | 类型 | 说明 |
| --- | --- | --- |
| `status` | `:ok` / `:failed` / `:cancelled` / `:timeout` | 与 `command-outcome` 对齐 |
| `values` | list | 实际值（进程内调用者）；可能不可序列化 |
| `printed` | string | `prin1` 截断后的展示；agent / socket 用这个 |
| `output` | string | 求值期间捕获的标准输出 |
| `condition` | condition / nil | 原始条件对象（进程内）；plist 投影见 §6 |
| `restarts` | list | `(:name :label :description)`，条件还活着时捕获 |
| `duration` | real | 毫秒 |
| `generation` | integer | 求值后的 image 代际 |
| `source` | keyword | 回显请求来源 |
| `form` | t | 读出的 form（`eval-string` 时非 nil） |

`eval-result` 是值对象，不是条件；失败也正常返回（agent 不需要 `handler-case`）。

### 3.3 条件

- `incomplete-form`：读到一个不完整的 form（REPL 多行输入用）；`:text` 槽带已读部分。
- `eval-denied`：审批拒绝、部署闸关闭、socket 未授权。
- `eval-timeout` / `eval-cancelled`：取消/超时；`eval-result` 的 status 已经表达，
  条件只给需要 `handler-case` 的内部调用者。

## 4. 线程矩阵

| 层 | 跑在哪 | 能碰什么 | 默认 | 出口 |
| --- | --- | --- | --- | --- |
| `:worker` | 工作线程 | 纯 Lisp、文件、数据 | 是 | 不碰 buffer/sheet；结果回 frame 呈现 |
| `:frame` | frame 线程 | buffer、CLIM、重画 | 否 | 走 [`editor-call-on-frame`](../../code/gui/clim-esa/editor-tools.lisp#L308) |
| `:child` | 子进程 + core | 独立 image | 否 | 输出 plist，不共享内存 |

铁律：**只有 frame 线程能碰 CLIM/sheet/buffer**。`editor-call-on-frame` 是唯一门；
RP1 R0 加 `*frame-thread*` 绑定与入口断言。

「读—算—呈现」：

```text
frame:   从 buffer 取文本 / 找 defun 边界
   ↓
worker:  read + eval（仅字符串入口；eval-form 已带 form）或 child
   ↓
frame:   写结果 buffer / 回显 / 弹 debugger
```

`:frame` 只给「求值本身就要改编辑器」的形式（`eval-defun` 改 buffer、`M-x` 命令），
并且必须短；长形式一律 `:worker`，否则 UI 冻结。

## 5. 求值协议

```lisp
(eval-form form &key source package buffer mode thread timeout approval restart)
;; => eval-result

(eval-string string &key ...)
;; 读一个 form；读不完整 => incomplete-form；读不完 => failed

(eval-region buffer start end &key ...)
(eval-defun buffer &key ...)          ; 边界由 MODE-DEFUN-BOUNDS 给
```

`eval-defun` 是**命令层**的便利入口（`define-user-command`），不是 `eikonal.api` 的
函数导出；包要用的是 `eval-form` + `mode-defun-bounds`。命令的可见性按
[command-layer.md](../command-layer.md) 走，不进 API 分层表。

模式协议（core 只定义泛型，包实现）：

| 泛型 | 回答 | 谁实现 |
| --- | --- | --- |
| `mode-evaluate` | `(mode text package) -> (values values printed)`；不完整时 signal `incomplete-form` | `eikonal.lisp`、未来的语言包 |
| `mode-defun-bounds` | `(mode buffer point) -> (start end)` | `eikonal.lisp` |
| `mode-form-at-point` | 可选：`(mode buffer point) -> form` | `eikonal.lisp` |
| `buffer-package` / `(setf buffer-package)` | buffer 的默认包 | core 默认 `cl-user`；`eikonal.lisp` 扫 `in-package` |
| `mode-eval-thread` | 默认 `:worker` / `:frame` | 模式可覆盖 |

`mode-evaluate` **不构造** `eval-result`：它只返回值和打印串，或 signal 条件；
status、condition、restart、duration、generation 由 core 的 `eval-form` 填。这样包不需要
知道线程、image 代际和结果协议。

`eval-string` **不复用** `read-command-argument`（它关 `*read-eval*`，是命令参数读取器，
见 [extended-command-read.lisp](../../code/gui/clim-esa/extended-command-read.lisp#L235-L245)）。
REPL/eval 用独立 reader，绑 `*package*`、`*readtable*`、`*read-default-float-format*`，
并处理 `in-package`：求值后更新 buffer 的 package（`(setf (buffer-package buffer) ...)`）。

## 6. 结果形状

进程内用 `eval-result`；工具/线协议用 plist：

```lisp
(:status :ok
 :values ("42")
 :printed "42"
 :output ""
 :condition nil
 :restarts nil
 :duration-ms 1.2
 :generation 3
 :source :tool)
```

失败：

```lisp
(:status :failed
 :condition (:class "DIVISION-BY-ZERO" :message "..." :code "EVAL_FAILED")
 :restarts ((:name :retry :label "Retry" :description "...")
            (:name :use-value :label "Use a value" :description "...")))
```

- `:restarts` 与 `command-outcome` 的 `:recoveries` 同形（`(:name :label ...)`），
  不另造词汇（[command-outcome.lisp](../../code/gui/clim-esa/command-outcome.lisp#L95-L115)）。
- `:values` 给进程内调用者；`:printed` 给 agent/socket，受 `*print-length*` /
  `*print-level*` 限制（沿用 `platform-runtime-print`）。
- 条件的 `:code` 用 `command-condition-code` 的同一套；没有 code 时 `"EVAL_FAILED"`。

## 7. 取消、超时、审批

| 入口 | approval | timeout | 取消 |
| --- | --- | --- | --- |
| 人的 REPL | `:none` | nil（`C-g` 手动） | `C-g` → `interrupt-thread` |
| 人的 eval-defun | `:none` | 5s | 同上 |
| agent | `:ask`（部署闸 + 审批） | 5s | 工具取消 |
| socket | `:ask` | 5s | `:cancel` 请求 |
| `.eikon` 页面 | `:none` | nil | 打开文件即信任 |
| `config.lisp` | `:none` | nil | 启动阶段 |

- `C-g` 实现：worker 线程句柄存在时 `sb-thread:interrupt-thread` + 一个
  `eval-cancelled` 条件；不保证锁一定释放，最终兜底是冷启动。这一条要写进用户文档，
  不假装安全。
- `:child` 的取消是杀进程，干净。
- 审批：复用 [`platform-write-check-form`](../../code/gui/clim-esa/platform-write.lisp) 的符号闸；
  `eval-denied` 只带原因，不执行。

## 8. 版本与导出

- `+runtime-api-version+` 13 → **14**（`code/package/manifest.lisp`）。
- `eikonal.api` 新增 stable：
  - `eval-form`、`eval-string`、`eval-region`（函数）；
  - `eval-result` + 访问器（`eval-result-status` / `-values` / `-printed` /
    `-condition` / `-restarts` / `-generation`）；
  - `eval-request` 的构造器/访问器（至少 `make-eval-request`）；
  - `mode-evaluate`、`mode-defun-bounds`、`buffer-package`（+ setf）；
  - `eval-result-plist`（线协议投影）；
  - REPL 集成面：`repl-insert-output`、`repl-prompt`（单包使用，但它是包接入 REPL 的
    唯一入口，放 `:stable` 比放 `:internal` 更诚实）。
- `eval-defun` / `compile-defun` / `load-file` 是命令，按
  [command-layer.md](../command-layer.md) 定义；它们可以调用 API 函数，但**不**进
  `eikonal.api` 的导出表（api-stability §2.7：命令可用性由命令层保证）。
- 同步：`code/api/api-manifest.sexp` → `tools/api-manifest.py --write`；
  `code/api/surface.lisp` 分层；`check-api-surface`、`check-package-runtime`、
  `check-package-api-boundary` 全绿。
- 九个同级包的 `:api-version` 仍是 13；`eikonal.lisp` 用 14；不要求旧包升级。

## 9. 验收

1. **一条路径**：同一个 `(+ 1 2)` 从四个入口（REPL、agent、`.eikon`、config）得到同一个
   `eval-result` 形状；`check-eval-protocol` 静态扫描确认没有第二处裸 `eval`
   （白名单：`init-file.lisp`、`file-io-read.lisp`、`platform-write.lisp`，且都要标
   `EVAL-PATH` 注释）。
2. **线程**：worker 线程调用 buffer/sheet 入口必须断言失败；`check-eval-protocol` 覆盖。
3. **取消**：`(loop)` 在 1s 内被 `C-g` 打断，status = `:cancelled`；`:child` 超时被杀。
4. **条件/restart**：`(error "x")` 的 result 带 condition 与至少一个 restart；
   agent 带 `:restart :retry` 能重试。
5. **API**：`make check` 绿；`check-api-surface` / `check-package-api-boundary` 绿；
   `eikonal.lisp` 的 `:api-version 14` 能加载。
6. **文档**：[extending.md](../extending.md) 加一节「eval / REPL 的包怎么接」；
   [api-stability.md](../api-stability.md) 记 v14；[command-layer.md](../command-layer.md)
   记 eval 命令的可见性。

## 10. 开放问题

- `:values` 给 agent 时，是否只给 `printed`？当前选择：agent 只拿 `printed`，避免把
  不可序列化对象塞进线协议。
- `eval-result` 的 `condition` 在 unwind 后还能不能 `invoke-restart`？不能；所以
  「选 restart 继续」必须走 RP1 R3 的 live debugger，v1 的 `:restart` 只支持
  `:retry`（重新求值）与 `:abort`。
- socket 的 token 放 `~/.eikonal.d/repl.token` 还是只靠 0600？先 0600 + 可选 token。
- `config.lisp` 是否也走 `eval-form`（`source :config`）？建议是，但它在 frame 创建前，
  只能 `:frame` 或直接 `load`；v1 先保留 `load`，在 RP1 R4 统一。

## 11. 结果

（未开工。）
