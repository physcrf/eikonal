# RP1 — REPL 与 image：把活系统接回编辑器

> 状态：**design**；2026-11-12 建立，未开工。
> 上位：[EP1](EP1-eval-protocol.md)（协议）、[architecture.md](../architecture.md) §1.0
> （同一命令三个调用者）、[platform-roadmap.md](../platform-roadmap.md)（agent 自省，
> 2026-11-07 起为历史参考）。
> 跨仓：[LS1](LS1-eikonal-lisp-package.md) 只改 `../eikonal.lisp/`；本任务只改 eikonal
> core，按 EP1 加 API，不碰 document/事务写路径。
> 相关：[api-stability.md](../api-stability.md)、[command-layer.md](../command-layer.md)、
> [status.md](../status.md)。

## 0. 一句话

先给「人」一个和 agent 同源的 eval 面（eval-expression / REPL / debugger / inspector），
再给 image 三种时间尺度（core / generation / child），让编辑器从「改文件—重启」变成
「边用边改」。

## 1. 现状（2026-11-12 核对）

| 事实 | 依据 |
| --- | --- |
| 启动是 `sbcl --non-interactive`，没有 listener | [run.sh](../../run.sh#L51) |
| 没有 `*debugger-hook*` / backtrace 面 | `grep debugger-hook` = 0；`trivial-backtrace` 只在 chat watchdog 用 |
| 没有 `save-lisp-and-die` / core | `grep save-lisp-and-die` = 0 |
| `.lisp` 没有 file-type，回落 text-mode | [text-mode.lisp](../../code/base/text-mode.lisp#L82) |
| agent 已有 `lisp-eval` / `describe` / `callers` / `load-system` | [platform-write.lisp](../../code/gui/clim-esa/platform-write.lisp)、[platform-runtime.lisp](../../code/gui/clim-esa/platform-runtime.lisp) |
| image 代际计数已有 | [platform-self.lisp](../../code/gui/clim-esa/platform-self.lisp#L12-L30) |
| frame 线程交接已有，但只有一个 pending 槽 | [editor-tools.lisp](../../code/gui/clim-esa/editor-tools.lisp#L308)、`frame-editor-read` |
| 命令结果已有 `:recoveries` | [command-outcome.lisp](../../code/gui/clim-esa/command-outcome.lisp#L95-L115) |

结论：**agent 侧半个 REPL 已经在了；人侧零个；image 只有「代际」一个概念，没有 core、
没有 fork。** 本任务补这三块。

## 2. 目标与非目标

**目标：**

- 人在编辑器里 eval form、开 REPL、看 condition/restart/backtrace、inspect 对象；
- 启动走 core，image 变化可追溯，风险形式可进 child image；
- agent 的 `lisp-eval` 与人的 REPL 走同一个 `eval-form`（EP1）。

**非目标：**

- 不做 Swank/SLIME 兼容（R5 只做本地 socket）；
- 不做「dump 活窗口」；
- 不做多用户/远程；
- 不改 document 写路径、事务、layout。

## 3. 组件

```text
code/gui/clim-esa/eval.lisp          eval-form / eval-string / 线程调度 / 结果 buffer
code/gui/clim-esa/repl.lisp          *Lisp* buffer、history、prompt、C-j/C-RET
code/gui/clim-esa/debugger.lisp      *Debugger*：condition/restarts/backtrace
code/gui/clim-esa/inspector.lisp     M-x inspect：slots/entries/path
code/gui/clim-esa/image.lisp         core metadata / generation / image-status
code/gui/clim-esa/eval-socket.lisp   本地 socket（R5）
dev/make-core.lisp                   core 构建
dev/eval-child.lisp                  child image 求值
```

## 4. 阶段

### R0 — 协议与核心 eval（3–5 天）

- `eval.lisp`：`eval-form` / `eval-string`、`:worker` / `:frame` / `:child` 分派、
  timeout、取消句柄、`*frame-thread*` 断言。
- `frame-editor-read` 单槽 → 队列。现在一次只能一个 pending，REPL 和聊天工具会抢；
  同一 frame 线程重入仍直接调用（`editor-call-on-frame` 已有这条短路），队列只处理
  跨线程请求。
- `*Lisp*` 结果 buffer：`prin1` 截断、错误着色、`q` 关闭。
- 命令：`eval-expression`（`M-:`）、`eval-last-sexp`（`C-x C-e`）、`eval-buffer`
  （`M-x`）。
- 审计：`check-eval-protocol`（静态白名单 + 线程断言 + 结果形状）。
- 出口：`M-:` 能 eval `(+ 1 2)`；`(error "x")` 进 `*Lisp*` 并带 condition；
  `(loop)` 可 `C-g`；`EIKONAL_RUN=0 ./run.sh` 构建。

### R1 — 模式与 eval-defun（3–5 天）

- `mode-evaluate` / `mode-defun-bounds` / `buffer-package` 的 core 泛型与默认方法。
- `eval-defun`（`C-M-x`）、`eval-region`（`C-c C-r`）、`compile-defun`（`C-c C-c`）、
  `load-file`（`C-c C-k`）——core 命令，边界由 mode 给；Lisp 实现留给 LS1。命令不进
  `eikonal.api` 导出表（[EP1](EP1-eval-protocol.md) §8），API 只出 `eval-form` 等函数。
- `in-package` 求值后更新 buffer package。
- 出口：在 `.lisp` buffer（LS1 未装时用 text-mode + 默认 CL-USER）能 eval-defun；
  `check-eval-protocol` 加 defun/region 用例。

### R2 — REPL buffer（5 天）

- `*Lisp*` 改为真正的 REPL：prompt + 可编辑输入 + 只读输出；`C-j` / `C-RET` 提交；
  `C-c C-k` load；`C-c C-z` 从 lisp buffer 切回。
- history（`M-p`/`M-n`）、TAB 补全（符号/包/命令，复用 `completion`）、多行 incomplete。
- `C-g` 取消、`C-c C-c` 打断、`q` 退出。
- 出口：REPL 里能 `(in-package :eikonal)`、多行 `defun`、错误后继续；
  `check-repl` 覆盖 20+ 项。

### R3 — debugger + inspector（5–7 天）

- `*Debugger*`：`handler-bind` 捕获 condition/restarts/backtrace；worker 线程阻塞等
  frame 选择；数字选 restart；`q` abort；`R` retry。
- 关键取舍：`handler-case` 一旦 unwind，restart 就没了，所以必须在 `handler-bind` 里
  停住 worker，让 frame 线程读选择。v1 只支持 `:retry` / `:abort`；R3 再加任意 restart。
- `M-x inspect`：presentation 对象 → slots/entries；`TAB` 展开、`C-c C-s` set-slot
  （带确认）、`q` 退出。
- 出口：`(error "x")` 打开 debugger，选 `:retry` 重跑；inspect 一个 buffer/decoration/
  chat message；`check-debugger` / `check-inspector` 绿。

### R4 — image（5 天）

- `dev/make-core.lisp`：load 系统（无 frame、无 SDL、无 config）→
  `save-lisp-and-die` → `_eikonal-fasl/eikonal.core`。
- `run.sh --core` / `EIKONAL_CORE=1`：core 存在且不 stale 就用；否则回源并打印原因。
- `image.lisp`：core metadata（`git HEAD` / dirty / `dev/versions.sexp` / built-at）、
  `image-status`、modeline 的 `gen N` / `stale` 标记。
- 出口：冷启动比源加载快一个数量级（目标 < 0.5s，实测为准）；`image-status` 能说清
  core/代际/漂移；`check-image` 覆盖元数据与 stale 判定。

### R5 — child + socket + agent 统一（5–7 天）

- `dev/eval-child.lisp` + `eval-in-child`：`--core` 子进程、stdin form、stdout plist、
  timeout/kill。
- `eval-socket.lisp`：Unix domain socket（`EIKONAL_STATE_DIR` 下，0600），
  `:eval` / `:describe` / `:inspect` / `:generation` / `:cancel`；默认关，
  `EIKONAL_REPL_SOCKET=1` 开。
- `platform-lisp-eval` 改走 `eval-form`（`source :tool`、`approval :ask`、
  `thread :worker`），保留 `EIKONAL_AGENT_RUNTIME_WRITE` 与逐次审批。
- 新工具：`eval` / `inspect` / `restarts` / `image`（harness 侧注册）；返回 EP1 的 plist。
- 出口：agent 通过工具 eval、拿 condition/restarts、重试；socket 客户端能 eval；
  `check-eval-protocol` 的「一条路径」断言绿。

## 5. 文件所有权

| 文件 | 动作 |
| --- | --- |
| `code/gui/clim-esa/eval.lisp` | 新增 |
| `code/gui/clim-esa/repl.lisp` | 新增 |
| `code/gui/clim-esa/debugger.lisp` | 新增 |
| `code/gui/clim-esa/inspector.lisp` | 新增 |
| `code/gui/clim-esa/image.lisp` | 新增 |
| `code/gui/clim-esa/eval-socket.lisp` | 新增（R5） |
| `code/gui/clim-esa/eikonal.editor.asd` | 加组件（顺序见下） |
| `code/gui/clim-esa/editor-tools.lisp` | 单槽 → 队列、线程断言（只改这一处共享文件） |
| `code/gui/clim-esa/base/eikonal.editor.base.asd` | 若 `eval` 放 base 才动；默认不动 |
| `code/gui/clim-esa/packages.lisp` | 导出新增符号（若需要） |
| `code/api/api-manifest.sexp`、`code/api/packages.lisp`、`code/api/surface.lisp` | EP1 共管，v14 |
| `code/package/manifest.lisp` | `+runtime-api-version+` 14 |
| `run.sh` | `--core` / 回退 |
| `dev/bootstrap.lisp` | core 恢复后的源码注册 |
| `dev/make-core.lisp`、`dev/eval-child.lisp` | 新增 |
| `dev/audits/check-eval-protocol.lisp`、`check-repl.lisp`、`check-image.lisp`、`check-debugger.lisp` | 新增 |
| `dev/audits/manifest.sexp`、`dev/audits/groups.sexp` | 登记审计 |
| `documentation/*.md` | 按阶段更新 |

**不碰**：`code/document/`、`code/base/` 的写路径、`code/gui/clim-esa/base/` 的
document surface（除导出）；这些是别的窗口的地盘。

组件顺序（`eikonal.editor.asd`）：

- `eval` 放在 `editor-tools` 之后（用 `editor-call-on-frame`）；
- `repl` 放在 `document-editor` 之后（用 document-surface）；
- `debugger` / `inspector` 放在 `help` 之后；
- `image` 放在 `gui` 之后；
- `eval-socket` 放最后。

具体行由窗口按 asd 现状插，注释写清「为什么排在这里」。

## 6. 验收

- `EIKONAL_RUN=0 ./run.sh` 构建。
- `./dev/check-all.sh --only 'eval-*,repl-*,image-*,debugger-*'` 绿；`make check` 绿。
- 手工：
  1. `M-:` `(+ 1 2)` → `3`；`(error "x")` → `*Lisp*` 带 condition。
  2. `*Lisp*` REPL 多行 defun、`in-package`、`C-g`。
  3. `*Debugger*` 选 restart；`M-x inspect` 一个 buffer。
  4. `--core` 冷启动计时；`image-status`。
  5. agent tool `lisp-eval` 走同一结果形状（审批仍生效）。
- 审计：`check-eval-protocol`（一条路径/线程/结果）、`check-repl`、`check-image`、
  `check-debugger`；全部进 `manifest.sexp`，`groups.sexp` 按基座分组。

## 7. 风险与回退

- **线程**：`editor-call-on-frame` 目前只允许一个 pending；REPL + 聊天会抢。先改队列，
  再加 REPL。回退：REPL 的 `:frame` 形式暂时拒绝并提示。
- **image 损坏**：人 REPL 可以 `defclass`/`load-system`；文档写明「坏了冷启动」；
  agent 仍走 `:child` 或审批。回退：core 只是启动优化，删掉不影响源加载。
- **core 与 SDL/CLIM**：只能在开 frame 前 dump；若 restore 后 SDL 初始化失败，
  `--core` 回退源加载，core 标记 `:unsupported`。
- **取消**：`interrupt-thread` 可能留锁；文档写明，不保证；`:child` 是干净路径。
- **安全**：socket 默认关；0600；agent eval 的部署闸不动。

## 8. 结果

（未开工。）

## 附录 A：键位

| 键 | 命令 | 阶段 |
| --- | --- | --- |
| `M-:` | eval-expression | R0 |
| `C-x C-e` | eval-last-sexp | R0 |
| `C-M-x` | eval-defun | R1 |
| `C-c C-r` | eval-region | R1 |
| `C-c C-c` | compile-defun | R1 |
| `C-c C-k` | load-file | R1 |
| `C-j` / `C-RET` | repl-submit | R2 |
| `C-c C-z` | switch-to-repl | R2 |
| `C-g` | eval-cancel | R2 |
| `M-x inspect` | inspect | R3 |

> `C-c C-c` / `C-c C-k` 在 R1 先绑 core 命令；LS1 装上后由 `lisp-mode` 覆盖成
> 「编译当前 defun / load 当前文件」的语义。

## 附录 B：审计草案

- `check-eval-protocol`：静态扫 `code/` 里的裸 `eval`，白名单只许减；运行时跑
  `eval-form` 的四种 source、线程断言、`incomplete-form`、`(error "x")` 的
  condition/restarts。
- `check-repl`：headless 建 frame，跑 `*Lisp*` 的 submit/history/多行/取消。
- `check-image`：core metadata 的 sexp 形状、stale 判定、`image-status` 输出。
- `check-debugger`：`handler-bind` 捕获、restart 列表、`q` 后 worker 退出。
