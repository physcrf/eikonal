# EP1 — eval 协议：agent 第一，人 / 页面 / 配置共用一条路径

> 状态：**completed**；2026-11-13 收口：结构化 `eval-result`、child 默认、live 审批、eval log、API v15；`check-eval-protocol` 31/31、`check-agent-eval`、`check-action-space` 33。
> **排序按 AI 收益**：agent 是第一客户；人的 REPL 是同一协议上的第二个客户端，UI 后置。
> 上位：[architecture.md](../architecture.md) §1.0（同一命令三个调用者）、
> [command-layer.md](../command-layer.md)（命令结果与可见性）、
> [api-stability.md](../api-stability.md)（v15 导出规则）。
> 实现分在 [RP1](2026-11-RP1-repl-image.md)（core + agent tools）与
> [LM1](2026-11-LM1-lisp-mode.md)（核心自带的 `eikonal.lisp-mode`，不是可安装包）。
> 相关：[chat.md](../chat.md)（运行时写与审批）、[status.md](../status.md)（当前缺口）、
> [已归档的 agent 评测说明](../archive/2026-11-EV1-eval-harder.md)（Tier A/B 形状）。

## 0. 一句话

把「读一个 form、在哪个 image 求值、值和条件怎么带回来、怎么复现、谁能取消、谁能批准
进 live image」收成一套 `eval-request` / `eval-result`；agent 的工具、人的 REPL、
`.eikon` 页面、`config.lisp` 都走它，差别只在策略，不在第二条求值路径。

## 0.1 排序原则：AI 收益优先

现在主要是 agent 在写代码。它的循环是：

```text
读代码 → 改文件/缓冲区 → 编译 → 跑测试/审计 → 看失败、条件、restart → 再改
```

每一步都在等三件事：**结构化结果**、**隔离的执行环境**、**知道自己测的是哪一版**。
所以本协议按这个顺序做取舍：

1. **agent 是第一客户。** 人的 REPL / debugger / inspector 是同一协议上的第二个客户端，
   不是第一期的验收对象；先让 agent 的 `edit → compile → test → inspect` 闭环跑通。
2. **默认 child，live 要显式批准。** agent 的实验在一次性 image 里跑，不碰 live image；
   只有「把已验证的改动装进 live image」才需要审批。
3. **结果是数据，不是散文。** 工具返回 `eval-result` 的 plist/sexp 块，不返回
   `"→ 42"` 这种要模型再解析的字符串。
4. **测试/审计/describe/backtrace 都是工具。** 不让 agent 用 shell 跑 `sbcl` 再解析
   `@@@`；给结构化结果。
5. **每个结果带 image 身份。** generation、source hash、core id、loaded systems 都要在
   结果里；agent 必须知道「我测的是盘上那一版，还是 live image 那一代」。
6. **人侧 UI 后置。** `*Lisp*` buffer、`*Debugger*`、font-lock 都重要，但排在
   agent 的 eval/test/inspect 之后；先有闭环，再谈手感。

## 1. 现状（2026-11-12 核对）

### 1.1 四个入口

| 入口 | 现在走哪 | 线程 | 结果 | 恢复 |
| :--- | :--- | :--- | :--- | :--- |
| 人的 eval / REPL | **没有** | — | — | — |
| agent | `platform-lisp-eval`（[platform-write.lisp](../../code/gui/clim-esa/platform-write.lisp)） | 调用线程（工具线程） | 手写 plist → 再格式化成字符串 | 部署闸 + 逐次审批 |
| `.eikon` 页面 | [file-io-read.lisp](../../code/base/file-io-read.lisp) 直接 `eval` | frame（打开文件时） | 条件 | 无 |
| `config.lisp` | [init-file.lisp](../../code/gui/clim-esa/init-file.lisp) 直接 `load` | 启动阶段 | 日志 | 无 |

### 1.2 agent 侧的能力缺口

agent 侧不是零：`lisp-eval`、`lisp-compile`、`lisp-load-file`、`lisp-load-system`、
`lisp-describe`、`lisp-arglist`、`lisp-callers`、`lisp-class`、`lisp-system`、
`lisp-build`、`lisp-generation` 都在（[harness-tool-registration.lisp](../../code/chat/harness/harness-tool-registration.lisp#L457-L520)）。
问题是它们对 **AI 的循环**不够：

| 能力 | 现状 | 对 AI 的实际影响 |
| :--- | :--- | :--- |
| eval | 一个 form 字符串，live image，结果拼成 `"form → value"` 文本 | 没有 package、timeout、output、condition、restarts；模型要解析 prose |
| compile | 只接受一个定义 form，结果文本 | 没有文件/行号/warning；编译器诊断被压成一行 |
| load | 装进 live image，结果文本 | 没有 stale / source hash；可能测到旧代；buffer 未保存时 child 会测旧盘上代码 |
| test | **没有**；只能 shell + 解析 `@@@` | 慢、脆、吃 context；失败名与 checks 数都不结构化 |
| inspect | `lisp-describe` 只到符号级 | 不能按 path 看对象/槽/数组/缓冲区 |
| debug | 没有 | 失败就是字符串；拿不到 condition 对象、backtrace、restart |
| image | 只有 generation 计数 | 没有 core id、source hash、是否 stale；agent 不知道测的是哪版 |
| batch | 一次一个 form | 每个 form 一次工具往返；启动/审批成本被放大 |

结论：**agent 有「半个 REPL」，但没有「AI 的闭环」。** 本任务补的是后半句：结构化、
隔离、可复现、可回放。

## 2. 范围

**做：**

- `eval-request` / `eval-result` 两个类型与访问器；
- `:worker` / `:frame` / `:child` 三层线程矩阵与按调用者的默认策略；
- 结构化结果：values/printed/output/condition/restarts/backtrace/warnings/image；
- agent 工具：`eval`、`eval-live`、`eval-batch`、`run-test`、`run-audit`、`inspect`、
  `backtrace`、`image-status`；
- 取消、超时、审批、child 隔离与 live 提升；
- API v15（v14 起演进）的导出清单与 `check-agent-eval` 的新任务。

**不做：**

- 不做 Swank/SLIME 兼容（[RP1](2026-11-RP1-repl-image.md) A5 只做本地 socket）；
- 不做远程/多用户鉴权；
- 不做完整的 debugger 协议（先做 condition/restarts/backtrace 的结构化数据）；
- 不做语言 parser（`eikonal.lisp-mode` 系统自己实现；它是核心自带，不是包）。

## 3. 类型

### 3.1 `eval-request`

| 槽 | 类型 | 默认 | 说明 |
| :--- | :--- | :--- | :--- |
| `form` | t | — | 已读出的 Lisp 对象；`eval-form` 的输入 |
| `source` | keyword | `:tool` | `:tool` / `:repl` / `:command` / `:page` / `:config` / `:test` |
| `caller` | keyword | `:agent` | `:agent` / `:human` / `:page` / `:config`；决定默认 thread 与审批 |
| `package` | package | `*package*` | 求值时绑定的包 |
| `readtable` | readtable | `*readtable*` | 读 form 用的 readtable（只有 `eval-string` 用） |
| `buffer` | buffer / nil | nil | 来源缓冲区，用于 source location 与呈现 |
| `mode` | mode / nil | nil | 决定 `mode-evaluate` / `mode-defun-bounds` |
| `thread` | `:worker` / `:frame` / `:child` | 按 `caller` | 见 §4 |
| `profile` | `:core` / `:workspace` / `:user` | `:core` | child 加载什么；`:workspace` 含同级包，`:user` 含 config（显式） |
| `policy` | `:isolated` / `:live` / `:read-only` | `:isolated` | `:isolated` 强制 child；`:live` 才允许 live image |
| `timeout` | real / nil | 5 | 秒；nil = 不超时（只给可信入口） |
| `approval` | `:none` / `:ask` / `:deny` | 按 `caller` | agent 的 `:live` 用 `:ask`；child 用 `:none` |
| `restart` | keyword / nil | nil | 预选的 restart 名（agent 重试） |
| `generation` | integer / nil | nil | 调用方看到的 image 代际；与当前不符时在结果里标记 |
| `source-hash` | string / nil | nil | 调用方认为的源码版本；与 image 的 source hash 比对 |
| `save-first` | boolean | nil | child/test 前是否先保存来源 buffer；nil 且 buffer 有未保存修改时拒绝或警告 |

### 3.2 `eval-result`

| 槽 | 类型 | 说明 |
| :--- | :--- | :--- |
| `status` | `:ok` / `:failed` / `:cancelled` / `:timeout` | 与 `command-outcome` 对齐 |
| `values` | list | 实际值（进程内调用者）；可能不可序列化 |
| `printed` | string | `prin1` 截断后的展示；agent / socket 用这个 |
| `output` | string | 求值期间捕获的标准输出 |
| `condition` | condition / nil | 原始条件对象（进程内）；plist 投影见 §6 |
| `restarts` | list | `(:name :label :description)`，条件还活着时捕获 |
| `backtrace` | list / nil | 结构化帧（`:index :function :source :line`）；child 里从 stderr 解析 |
| `warnings` | list | 编译/加载警告：`(:file :line :message :severity)` |
| `image` | plist | `(:generation :core-id :source-hash :stale :loaded-systems)` |
| `duration` | real | 毫秒 |
| `batch` | list / nil | `eval-batch` 的逐 form 结果 |
| `source` | keyword | 回显请求来源 |
| `form` | t | 读出的 form（`eval-string` 时非 nil） |

`eval-result` 是值对象，不是条件；失败也正常返回（agent 不需要 `handler-case`）。

### 3.3 条件

- `incomplete-form`：读到一个不完整的 form（REPL 多行输入用）；`:text` 槽带已读部分。
- `eval-denied`：审批拒绝、部署闸关闭、socket 未授权。
- `eval-timeout` / `eval-cancelled`：取消/超时；`eval-result` 的 status 已经表达，
  条件只给需要 `handler-case` 的内部调用者。

## 4. 线程矩阵与默认策略

| 层 | 跑在哪 | 能碰什么 | 出口 |
| :--- | :--- | :--- | :--- |
| `:worker` | 工作线程 | 纯 Lisp、文件、数据 | 不碰 buffer/sheet；结果回 frame 呈现 |
| `:frame` | frame 线程 | buffer、CLIM、重画 | 走 [`editor-call-on-frame`](../../code/gui/clim-esa/editor-tools.lisp#L308) |
| `:child` | 子进程 + core | 独立 image | 输出 plist，不共享内存 |

**默认按调用者：**

| 调用者 | 默认 thread | 默认 policy | 理由 |
| :--- | :--- | :--- | :--- |
| agent | `:child` | `:isolated` | 失败只死子进程；不审批也能试 |
| agent（显式 `:live`） | `:worker` / `:frame` | `:live` | 装进 live image 才要审批 |
| 人的 REPL | `:worker` | `:live` | 快速、可中断；坏了冷启动 |
| `.eikon` 页面 | `:frame` | `:live` | 打开文件即信任 |
| `config.lisp` | `:frame` | `:live` | 启动阶段 |

铁律：**只有 frame 线程能碰 CLIM/sheet/buffer**。`editor-call-on-frame` 是唯一门；
RP1 A0 加 `*frame-thread*` 绑定与入口断言。

「读—算—呈现」：

```text
frame:   从 buffer 取文本 / 找 defun 边界
   ↓
child:   read + eval（agent 默认；失败只死子进程）
   ↓
frame:   人的客户端才呈现；agent 只拿 eval-result
```

`:frame` 只给「求值本身就要改编辑器」的形式（`eval-defun` 改 buffer、`M-x` 命令），
并且必须短；长形式一律 `:child` / `:worker`，否则 UI 冻结。

## 5. 求值协议与工具

```lisp
(eval-form form &key source caller package buffer mode thread policy timeout approval restart)
;; => eval-result

(eval-string string &key ...)
;; 读一个 form；读不完整 => incomplete-form；读不完 => failed

(eval-batch forms &key ...)
;; 逐 form 求值，结果在 eval-result-batch；默认遇错停
```

模式协议（core 只定义泛型，包实现）：

| 泛型 | 回答 | 谁实现 |
| :--- | :--- | :--- |
| `mode-evaluate` | `(mode text package) -> (values values printed)`；不完整时 signal `incomplete-form` | `eikonal.lisp-mode`、未来的语言包 |
| `mode-defun-bounds` | `(mode buffer point) -> (start end)` | `eikonal.lisp-mode` |
| `mode-form-at-point` | 可选：`(mode buffer point) -> form` | `eikonal.lisp-mode` |
| `buffer-package` / `(setf buffer-package)` | buffer 的默认包 | core 默认 `cl-user`；`eikonal.lisp-mode` 扫 `in-package` |
| `mode-eval-thread` | 默认 `:worker` / `:frame` | 模式可覆盖 |

这些泛型放 **`eikonal.base`**，不放 `eikonal.editor.base`：`eikonal.lisp-mode` 只依赖
base，不能为了一个泛型反向依赖 GUI。`eval-form` 的 `:frame` 分派留在 editor 层，通过
hook 接。

`mode-evaluate` **不构造** `eval-result`：它只返回值和打印串，或 signal 条件；
status、condition、restart、duration、generation、image 由 core 的 `eval-form` 填。
这样包不需要知道线程、image 代际和结果协议。

### 5.1 agent 工具面（第一优先级）

| 工具 | 做什么 | 档 | 返回 |
| :--- | :--- | :--- | :--- |
| `eval` | 在 child image 求值一个 form / 一组 form；`package`、`profile`、`timeout`、`output` 可带 | `runtime-dev` | `eval-result` plist |
| `eval-live` | 在 live image 求值；`approval :ask`；`policy :live` | `runtime-dev` | 同上 + `:generation` |
| `run-test` | 在 child image 跑一个测试/审计入口，`profile` 可带，返回 `:checks/:failures/:failed-names/:duration-ms/:log-path` | `runtime-dev` | 结构化测试结果 |
| `run-audit` | 跑 `dev/audits/` 的一个审计；支持 `:changed t` / `:paths`（复用 `dev/audits/manifest.sexp` 的映射），返回 `:checks/:failures/:failed-names/:log-path` | `runtime-dev` | 结构化审计结果 |
| `inspect` | 按 path 看对象/槽/数组/缓冲区/装饰；`(:path ...)` | `runtime-read` | `:type/:slots/:elements/:doc` |
| `backtrace` | 失败时的结构化帧 + restarts | `runtime-read` | `:frames/:restarts` |
| `image-status` | core / generation / source hash / loaded systems / stale | `runtime-read` | plist |

`lisp-eval` 在 RP1 A1 拆成 `eval`（child 默认）/ `eval-live`（live 审批）；旧名留一个
版本的别名，工具表与 `check-agent-eval` 同步改。

`run-test` / `run-audit` 是 **AI 收益最大**的两个工具：agent 现在只能用 shell 跑
`sbcl --load ...` 再解析 `@@@` 行；结构化之后，失败名、checks 数、耗时、日志路径都
直接可用，而且可以在 child image 里跑，不污染 live image。

## 6. 结果形状

进程内用 `eval-result`；工具/线协议用 plist。\*\*工具结果先给人一行摘要，再给一个
稳定的 sexp 块\*\*，不返回整段散文：

```lisp
(:status :ok
 :values ("42")
 :printed "42"
 :output ""
 :condition nil
 :restarts nil
 :warnings nil
 :image (:generation 0 :core-id "eikonal-2026-11-12" :source-hash "abc123"
         :profile :core :stale nil :loaded-systems ("eikonal.editor"))
 :duration-ms 1.2
 :source :tool)
```

失败：

```lisp
(:status :failed
 :condition (:class "DIVISION-BY-ZERO" :message "..." :code "EVAL_FAILED")
 :restarts ((:name :retry :label "Retry" :description "...")
            (:name :use-value :label "Use a value" :description "..."))
 :backtrace ((:index 0 :function "EVAL" :source "..." :line 12) ...)
 :image (:generation 3 ...))
```

- `:restarts` 与 `command-outcome` 的 `:recoveries` 同形（`(:name :label ...)`），
  不另造词汇（[command-outcome.lisp](../../code/gui/clim-esa/command-outcome.lisp#L95-L115)）。
- `:values` 给进程内调用者；`:printed` 给 agent/socket，受 `*print-length*` /
  `*print-level*` 限制；默认 4KB 截断，`:truncated-p` 标记。
- 条件的 `:code` 用 `command-condition-code` 的同一套；没有 code 时 `"EVAL_FAILED"`。
- **工具 handler 不做字符串解析**：`lisp-eval` 现在的 `"form → value"` 文本要删掉，
  改成 `eval-result-plist` 的稳定输出。

## 7. 审批与信任

| 入口 | policy | approval | 说明 |
| :--- | :--- | :--- | :--- |
| agent（child） | `:isolated` | `:none` | 一次性 image，失败只死子进程；**默认路径** |
| agent（live） | `:live` | `:ask` | 装进 live image；部署闸 + 逐次审批 |
| 人的 REPL | `:live` | `:none` | 本地可信用户；坏了冷启动 |
| socket | `:isolated` / `:live` | `:ask` | 默认 child；live 要 token + 审批 |
| `.eikon` 页面 | `:live` | `:none` | 打开即信任 |
| `config.lisp` | `:live` | `:none` | 启动阶段 |

一句话：**child 是 AI 的沙箱，live 是人的工作台。** 不要把 agent 的日常实验都变成
审批弹窗；也不要把 live image 的写权限默认交给 agent。

**child 只隔离 image，不隔离操作系统。** 文件、网络、子进程仍和 agent 的 shell 工具
同一套信任模型；它不是安全沙箱。child eval 默认仍跑
[`platform-write-check-form`](../../code/gui/clim-esa/platform-write.lisp) 的符号闸
（`run-program` / `make-thread` 等），只有显式 `:unsafe t` 才关；live eval 仍要
`EIKONAL_AGENT_RUNTIME_WRITE` + 审批。

- 审批复用 [`platform-write-check-form`](../../code/gui/clim-esa/platform-write.lisp) 的符号闸；
  `eval-denied` 只带原因，不执行。
- `C-g` / 工具取消：worker 用 `interrupt-thread`；child 直接杀进程。
- 不保证被 `interrupt-thread` 打断的代码一定释放锁；最终兜底是冷启动。这一条写进文档，
  不假装安全。

## 8. 版本与导出

- `+runtime-api-version+` 13 → **14**（现 15；`code/package/manifest.lisp`）。
- `eikonal.api` 新增 stable：
  - `eval-form`、`eval-string`、`eval-batch`、`eval-region`；
  - `eval-result` + 访问器（`eval-result-status` / `-values` / `-printed` / `-condition` /
    `-restarts` / `-backtrace` / `-warnings` / `-image` / `-generation`）；
  - `eval-request` 的构造器/访问器（至少 `make-eval-request`）；
  - `mode-evaluate`、`mode-defun-bounds`、`buffer-package`（+ setf）；
  - `eval-result-plist`（线协议投影）；
  - `image-status` / `source-hash`（agent 判断 stale 用）；
  - `inspect-object`（按 path 的结构化 inspect）；
  - REPL 集成面：`repl-insert-output`、`repl-prompt`（单包使用，但它是包接入 REPL 的
    唯一入口，放 `:stable` 比放 `:internal` 更诚实）。
- `eval-defun` / `compile-defun` / `load-file` 是命令，按
  [command-layer.md](../command-layer.md) 定义；它们可以调用 API 函数，但**不**进
  `eikonal.api` 的导出表（api-stability §2.7：命令可用性由命令层保证）。
- 同步：`code/api/api-manifest.sexp` → `tools/api-manifest.py --write`；
  `code/api/surface.lisp` 分层；`check-api-surface`、`check-package-runtime`、
  `check-package-api-boundary` 全绿。
- 九个同级包的 `:api-version` 仍是 13；`eikonal.lisp-mode` 是核心系统，不走包清单与
  版本闸；不要求旧包升级。

## 9. AI-first 验收

1. **闭环**：agent 通过工具完成「改一个文件 → 在 child image 编译/加载 → 跑一个测试 →
   拿到失败名与 condition/backtrace → 选 restart/重试 → 通过」，全程不需要人。
2. **结构化**：`eval` / `run-test` / `run-audit` / `inspect` / `image-status` 的返回是
   稳定 plist；工具 handler 里没有 `"→"` 之类的 prose 解析。
3. **隔离**：agent 默认 `:child`；live 需要显式 `:live` + 审批；child 崩了不影响编辑器。
4. **可复现**：每个结果带 `:image (:generation :core-id :source-hash :stale)`；source hash
   与 image 不符时，结果里必须 `:stale t`，agent 不应把它当成「已验证」。
5. **可回放**：每次 agent eval / compile / load / test 记一条 eval log（form、package、
   image、result、approval）；agent 能引用，人能查。
6. **测试工具**：`run-test` 能跑一个命名测试并返回 `:checks/:failures/:failed-names`，
   不再让 agent 用 shell 解析 `@@@`。
7. **buffer/disk 一致**：来源 buffer 有未保存修改时，`run-test` 默认拒绝或要求
   `:save-first`；结果里标明用的是 buffer 文本还是盘上文件，不能悄悄测旧代码。
8. **人的第二客户端**（后置，不阻塞 AI 验收）：`M-:` 能 eval；`*Lisp*` REPL 能多行；
   `*Debugger*` 能选 restart。这些在 RP1 A4 验收，不在 EP1 的 AI 验收里。
9. **API**：`make check` 绿；`check-api-surface` / `check-package-api-boundary` 绿；
   `check-agent-eval` 的 `runtime-read` / `runtime-dev` 工具表更新并通过。

## 10. 人的第二客户端（后置）

人侧不是不做，是排在 AI 闭环之后：

- A0 可以先带一个最小 `M-:`（dogfood：人也能验证协议）；
- 完整的 `*Lisp*` REPL、`*Debugger*`、`M-x inspect` 放 RP1 A4；
- font-lock、缩进这类「人看得舒服」的能力放 [LM1](2026-11-LM1-lisp-mode.md) 最后，
  不影响 agent 的 eval/test。

## 11. 开放问题

- `:values` 给 agent 时，是否只给 `printed`？当前选择：agent 只拿 `printed`，避免把
  不可序列化对象塞进线协议。
- `eval-result` 的 `condition` 在 unwind 后还能不能 `invoke-restart`？不能；所以
  「选 restart 继续」必须走 RP1 A2 的 live debugger，v1 的 `:restart` 只支持
  `:retry`（重新求值）与 `:abort`。
- child 的 backtrace 从 stderr 解析还是让子进程用 `prin1` 输出结构化帧？倾向后者：
  `dev/eval-child.lisp` 输出 `(:frames ...)`。
- `run-audit` 在 child image 里跑，审计脚本假设冷启动；要先确认哪些审计可重入，
  不可重入的标 `:cold-only`，不在 live/child 里跑。
- socket 的 token 放 `~/.eikonal.d/repl.token` 还是只靠 0600？先 0600 + 可选 token。

## 12. 结果

> 以下结果节的工具数/审计数是当时快照；当前动作空间 33（四档 11/15/21/33）、门禁 140/140、`check-eval-protocol` 31。

### 2026-11-12 — A0 第一片（已落地）

- `code/gui/clim-esa/eval.lisp`：`eval-request` / `eval-result`、`eval-form` /
  `eval-string` / `eval-batch`；`:worker` 与 `:frame`（`editor-call-on-frame`）；
  `:child` 明确拒绝（RP1 A1）；条件、restart、输出、耗时、image 身份；
  `eval-result-plist` 稳定线格式。
- `platform-lisp-eval` / `:eval` 查询返回结构化 plist；agent 的 `lisp-eval` 工具
  改成「一行状态 + sexp 块」，不再拼 `form → value` 散文。
- `dev/audits/check-eval-protocol.lisp`：15 项全绿（含 package 绑定、stdout 分离、
  incomplete/trailing、child/frame 拒绝、平台 plist）；已进 `check-all.sh`、
  `manifest.sexp`、`dev/audits/README.md`。
- 验证：`check-eval-protocol` 15/15、`check-agent-eval` 20/20、
  `check-action-space` 195/195、`check-audit-contract` 12/12；
  `EIKONAL_RUN=0 EIKONAL_CHAT=0 ./run.sh` 构建通过。

### 2026-11-12 — A1 child eval 第一片（已落地）

- `eval-in-child` + `dev/eval-child.lisp`：`:child` 真的起一个 SBCL 子进程；
  request/response 都走文件 plist，父进程等待/超时/杀进程；`child-bootstrap.lisp`
  只注册 eikonal + eikonal.clim 的 asd，避免全工作区扫描（全量 bootstrap 在本机约 80s）。
- `:core` 是裸 CL 子进程；`:workspace` 先 quickload `eikonal.editor`；结果带回父进程的
  `eval-result`，`image.profile` 标成请求的 profile。
- `run-audit`：在 child SBCL 里跑 `dev/audits/check-<name>.lisp`，把 `@@@` 行解析成
  `:checks/:failures/:failed-names/:duration-ms/:log-path/:exit`；agent 工具
  `run-audit` 进 `runtime-dev`。本机实测 `run-audit "eval-protocol"` → 18/0。
- `run-test`：在 child 里加载 FiveAM 测试系统、跑 suite，返回
  `:tests/:failures/:failed-names/:results/:duration-ms`；agent 工具进
  `runtime-dev`。实测 `run-test "eikonal.document/tests" :suite "DOCUMENT"` → 25/0。
- `eval` agent 工具：默认在 child 里跑（`core`/`workspace` profile），不审批；
  支持 `package` 参数（child 加载完 workspace 后再解析包名）。`lisp-eval` 仍是
  live + 审批。动作空间 31，四档 11/15/19/31。
- `check-eval-protocol` 扩到 21 项；`check-action-space` 222/222、
  `check-agent-eval` 20/20。
- A3 core 第一片：`dev/make-core.lisp` dump `eikonal.core`（103MB）；`run.sh --core`
  跳过全量 bootstrap，实测无包启动 **2.5s**（源加载约 80s）；`:workspace` child 默认
  用 `--core`，单次 child eval 约 **1.6s**；core 比 `eval.lisp` 旧时拒绝使用。
- core 也接进了 `run-test` / `run-audit`：bootstrap 在 `EIKONAL_CORE` 下跳过全量
  workspace 扫描；实测 `run-audit "eval-protocol"` 子进程 **5.1s**（源加载约 90s），
  `run-test` 约 **1.1s**。`:workspace` child / `run-test` / `run-audit` 现在用
  `image-status` 的完整 source hash 拒绝 stale core；IMAGE 未加载时才退回 mtime。
- worker 错误结果现在带 `:backtrace`（SBCL `print-backtrace` 前 20 帧）；
  `M-x lisp-show-last-error` 可展开。
- `image-status`：core metadata（built-at / git head / dirty / source hash）与当前
  worktree 对比，返回 `:stale`；agent 工具进 `runtime-read`，动作空间 31。
- 最小 `M-:`（eval-expression）、`C-M-x`（eval-defun）、`C-x C-e`
  （eval-last-sexp）已接，`C-c C-z` 显示 `*Lisp*`、`M-x clear-lisp-results` 清空：
  以及 `M-x lisp-repl` 的最小 REPL 都走 `eval-string`，
  结果进 `*Lisp*` 结果 buffer（分屏）并显示一行 summary；命令不开 agent 旁路。
- API **v15**：在 v14 的 eval 面之上，`buffer-character-offset` /
  `mode-symbol-at-point` 进 stable；导出 361（121/82/158），签名基线更新；
  九个包仍要求 13。
- `run-test` 支持省略 `suite`：child 扫描目标包与 `KEYWORD` 包的 FiveAM
  suite 符号；`package` 也省略时扫描全部包；返回 `:suites` 名字列表。
  实测文档测试 25/0。
