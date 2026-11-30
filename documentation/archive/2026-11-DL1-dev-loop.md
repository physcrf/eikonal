# DL1 — 把 image/eval 接回开发环路

> 状态：**completed / 归档**；2026-11-19 开工，D0–D5 已落地；2026-11-21 归档。
> 原 §5 的四个现象回放判据已被 `c2a8e2cf` / `cc233a1d` 修掉，无法原样回放；验收改为
> `check-eval-frame` 22、`check-eval-agent` 25 与 `dev/repl.sh` 端到端（见文末结果）。
> 最后核对：2026-11-21。
> 上位：RP1（已归档，[2026-11-RP1-repl-image.md](../archive/2026-11-archive-batch3.tar.gz)）；
> [architecture.md](../architecture.md) §1.0（个人工作室）、§1.4（验收靠试用）。
> 相关：[status.md](../status.md) §3、[tasks/README.md](../tasks/README.md)、
> [dev/README.md](../../dev/README.md)。

## 0. 一句话

RP1 已经把 eval 面做进产品（`*Lisp*`、debugger、inspector、socket、core），但开发环路
仍在用「冷启动 + 三十分钟级审计」验证。本任务补上最后一段接线，并给 GUI bug 补两样真正
缺的现场：**事件序列**与**失败快照**。

## 1. 现状（2026-11-19 核对）

| 事实 | 依据 |
| :--- | :--- |
| `eval-form` 已支持 `:thread :frame`，经 `editor-call-on-frame` 进 frame 线程 | `code/gui/clim-esa/eval.lisp` 的 `:frame` 分支 |
| socket 的 op 只有 ping / image-status / eval(child) / cancel / eval-log / eval-live(worker) / inspect，**没有 frame 线程 eval** | `code/gui/clim-esa/eval-socket.lisp` 的 `handle-eval-socket-request` |
| socket 默认关；`run.sh` 不设 `EIKONAL_REPL_SOCKET`；除两个审计外没有客户端 | `eval-socket-enabled-p`、`dev/audits/check-eval-socket.lisp` |
| socket 线程读 `eikonal.clim:*application-frame*` 得到 NIL，`:inspect` 在活实例里找不到 frame | eikonal.clim 的 `(defvar *application-frame* nil)` |
| 没有事件环、「最近 N 次输入」或状态迁移史可查 | 全仓 grep `last-events` / `event-ring` 为空 |
| 审计失败只打印 `@@@ 失败`，不落现场 | `dev/audits/audit-support.lisp` |
| 审计串在一个 job 里、每个 `timeout 1800`；11-19 的 `check-main-surface` 挂到超时才退出 | `dev/.gate.log`、`.check-main-surface.log` |

结论：能力在，断在「frame 注册 + frame eval op + 客户端」；定位难在「没有事件现场」。

## 2. 目标与非目标

**目标**

- D0：在用户正在跑的实例里 eval，读/调 UI 状态，端到端 < 200ms；
- D1：一条命令拿到活窗口截图；
- D2：最近 N 次输入事件 + 关键状态迁移可查询；
- D3：审计失败/超时时自动留下状态与截图；
- D4：审计超时与进度治理，挂起最坏 3 分钟；
- D5：把「改完重启」的默认改成「改完 repl，结构改动才重启」。

**非目标**

- 不重做 RP1；不复活旧的 `dev/repl/` FIFO 旁路（已删）或 `reload.sh`（已删）；
- socket 不在日用默认开，只走 `run.sh --dev`；
- 不做 Swank/SLIME、不做远程、不做多用户；
- 不改 document / 事务 / 渲染主路径。

## 3. 阶段

### D0 — frame 注册 + `:eval-frame`（0.5 天）

- `eval-socket.lisp`：`*eval-frames*` + 锁；`register-eval-frame` / `eval-target-frame`；
  新 op `:eval-frame`，在 socket 线程绑 `eikonal.clim:*application-frame*` 后调用
  `eval-string … :thread :frame`；
- `gui-commands.lisp`：造 frame 后注册，退出时移除；
- `eval.lisp`：`:frame` 分支写死的 15 秒改用 `:timeout` 入参。

出口：`./run.sh --dev` 起窗后 `dev/repl.sh '(+ 1 2)'` → `3`，< 200ms；
`dev/repl.sh '(eikonal.editor.base::frame-chat-anchor …)'` 拿到活值；无 frame 时明确失败。

### D1 — 截图（0.5 天）

- `:screenshot`：在 frame 线程拷 mirror 像素，frame 外写 PPM；客户端调 `convert` 转 PNG。
- 复用审计里的取像素写法（`dev/audits/check-chat-surface.lisp`）与 `write-ppm`
  （`dev/audits/check-visual-baseline.lisp`）。

出口：`dev/repl.sh --snap /tmp/a.png` 落图，不阻塞 UI。

### D2 — 事件环（1–2 天）

- 新增 `code/gui/clim-esa/input-trace.lisp`：ring buffer（默认 256 条），记录
  time / 类型 / 坐标 / 焦点 owner / 关键迁移（回合中、composer 收起、surface 切换）；
- 接在 frame 输入入口与几个命名迁移函数上，一处写入、多处读；
- `:trace` op + `dev/repl.sh --trace 20`。

出口：hover 类 bug 能在活窗口回看「坐标 → 命中记录 → 对象」，不再靠读源码猜变换。

### D3 — 失败即现场（0.5–1 天）

- 断言失败 / 审计超时：dump 当前 buffer、pane、焦点、队列 + 截图 + 最近 50 条 trace 到
  `dev/audits/_failure-<name>/`；
- 失败日志带 `:dump <dir>`。

出口：任一失败可离线复盘，不用重跑。

### D4 — 审计治理（0.5 天）

- `timeout` 1800 → 120–180（`EIKONAL_AUDIT_TIMEOUT` 可调）；
- 一个 job 只跑一个审计，或至少一行一个 start/end/duration；
- 每审计输出一行进度。

出口：单审计挂起最坏 3 分钟；job 输出能看出在跑哪个。

### D5 — 文档（0.5 天）

- `AGENTS.md` 与 `dev/README.md`：改完先 repl；宏 / 包 / ASDF / 结构改动才重启；
- `CHANGELOG.md` 记一条。

出口：新窗口按文档能跑通 D0。

## 4. 文件所有权

| 文件 | 动作 |
| :--- | :--- |
| `code/gui/clim-esa/eval-socket.lisp` | 加 frame 注册、`:eval-frame`、`:screenshot`、`:trace` |
| `code/gui/clim-esa/gui-commands.lisp` | 注册 / 注销 frame |
| `code/gui/clim-esa/eval.lisp` | `:frame` 超时走参数 |
| `code/gui/clim-esa/input-trace.lisp` | 新增 |
| `dev/repl.sh`、`dev/tools/repl-client.py` | 新增（客户端） |
| `run.sh` | 加 `--dev` |
| `dev/audits/check-eval-socket.lisp`、`dev/audits/check-eval-frame.lisp` | 扩 / 新增 |
| `dev/audits/audit-support.lisp` | 失败 dump |
| `dev/README.md`、`AGENTS.md` | 开发环路一节 |

## 5. 验收

回放 2026-11-19 的四个现象：hover 黑框描错行、Esc 叫回输入框、`new-chat` 静默失效、
scratch 默认格式。每个记录「看到现象 → 定位到行」的耗时：

- 中位数 ≤ 5 分钟（当前约 40 分钟）；
- 至少两个全程不重启；
- `make style`、`python3 tools/check-doc-facts.py` 绿；`check-eval-socket` 增加
  「无 frame 失败 / 有 frame 成功 / 截图落文件」三类断言。

## 6. 风险与边界

- frame 线程 eval 会冻界面：只做秒级探针；超过 1 秒的活走 `:eval-live`（worker）或
  `:eval`（child）；
- `editor-call-on-frame` 忙时返回「编辑器正忙」；客户端原样透出，不排队；
- 多窗口 v1 取最后注册的 enabled frame，后续再加 `:frame` id；
- 事件环只存内存、不落盘；只记坐标与类型，不记按键内容。

## 7. 已知前置（不属于本任务）

- `check-main-surface` 在 2026-11-19 下午挂起（只走到十几个检查就停住），是独立回归，
  另开修复；D3 落地后这类失败会自带现场。
- 当天四个 bug 的改动仍在工作区未提交，不要与本任务的提交混在一起。

## 结果

2026-11-19 开工，D0–D5 全部落地；代码与单审计证据如下。

**改了哪些文件**

- `code/gui/clim-esa/eval-socket.lisp`：`*eval-frames*` + 锁、`register-eval-frame` /
  `unregister-eval-frame` / `eval-target-frame`；`:eval-frame`、`:load-file`、
  `:screenshot`、`:trace` 四个 op；注销 frame 时清空事件环；响应打印恢复
  `*print-readably*`（客户端 reader 负责 SBCL 的 `#A`/`#P` 形式）。
- `code/gui/clim-esa/gui-commands.lisp`：造 frame 后登记，退出时注销。
- `code/gui/clim-esa/eval.lisp`：`:frame` 的 15 秒写死改成 `:timeout` 入参；
  新增 `eval-load-file`，交接失败用 `EVAL_FRAME_ERROR` 保留原始 condition
  （wire 带 `:cause`）。
- `code/gui/clim-esa/input-trace.lisp`（新增）：每 frame 默认 256 条的固定向量环，
  条目是 `input-trace-entry` struct，记时间/类型/坐标/焦点/文档命中；指针 motion
  按 2px/100ms 节流；按键只记类型。
- `code/gui/clim-esa/focus-target.lisp`：焦点迁移记一条 `:transition`。
- `code/gui/clim-esa/chat/chat-composer-state.lisp`、`chat/chat-commands.lisp`、
  `windows-tree.lisp`：composer 收起/展开、切会话、聊天列/编辑区开合各记一条
  `:transition`。
- `code/gui/clim-esa/eikonal.editor.asd`：注册 `input-trace`。
- `run.sh`：`--dev`（socket + live 提升只在这个开关下开）。
- `dev/repl.sh`、`dev/tools/repl-client.py`（新增）：默认 `:eval-frame`，`--snap`、
  `--trace`、`--load`、`--ping`、`--image-status`、`--child`、`--live`；客户端
  reader 支持 `#A`/`#P`，PPM→PNG 也在客户端。
- `dev/audits/check-eval-frame.lisp`（新增）、`check-eval-socket.lisp`（扩）、
  `manifest.sexp`、`README.md`：活窗口/无 frame/截图/事件环断言。
- `dev/audits/audit-support.lisp`：失败 dump（state.sexp / trace.sexp / buffer.txt /
  screenshot.\*），看门狗在 `EIKONAL_AUDIT_TIMEOUT` 前 15 秒 dump。
- `dev/check-all.sh`：单审计默认超时 300→180（`EIKONAL_AUDIT_TIMEOUT` 可调；
  self-hosting / runtime-recovery 仍 900），逐审计 start/end/duration 行，并把
  timeout 与名字传给子进程供 dump 用。
- `AGENTS.md`、`dev/README.md`、`CHANGELOG.md`：开发环路一节。

**2026-11-20 后续：AI 开发面**

- `code/gui/clim-esa/eval-agent.lisp`（新增）：`:compile-file` 结构化诊断（warning /
  定义 / 可选 load）、`describe` / `apropos` / `macroexpand` / `find-definition` /
  `disassemble`、按 session 保存 package 与 eval 历史。
- `eval-socket.lisp` 增加对应 op，并把 `:eval-frame` / `:load-file` / `:eval-live` /
  `:eval` 的结果记进 session；客户端增加 `--compile`、`--compile-load`、
  `--describe`、`--apropos`、`--macroexpand`、`--find-definition`、`--disassemble`、
  `--history`、`--show-session`、`--session`、`--restart`、`--json`。
- 同一套核心回流到镜像内：`platform-agent-query` 暴露 `:lisp-compile-file` /
  `:lisp-apropos` / `:lisp-find-definition` / `:lisp-disassemble`；harness 注册
  `lisp-compile-file` / `lisp-apropos` / `lisp-find-definition` / `lisp-disassemble`
  四个工具；`lisp-eval` 加 `package` 参数。主 AI 环路因此不经过 socket。
- `eval-compile-file` 的 `:package` 在编译/加载时绑定 `*package*`（文件没有
  `in-package` 时按调用方给的包读）；`:compile-file` 与镜像内 `lisp-compile-file` 都使用它。
- `check-eval-agent`（headless）：23 项全绿，含编译警告/定义/加载、五类内省、
  session 跨调用 package、镜像内 platform 查询、客户端 `--compile --json` /
  `--describe` / `--macroexpand` / `--find-definition` / `--history` / `--json`。

**跑过哪些命令 / 数字**

- `check-eval-frame`（离屏 SDL，真 frame，**手动跑**）：19 项全绿；10 次 `:eval-frame`
  往返中位 5–43ms（多次运行，要求 < 200ms）；`:screenshot` PPM 头/尺寸、`:trace`
  坐标/焦点/迁移、无 frame 失败、注销清空事件环、交接失败带原始 condition 均覆盖。
  该审计还实跑 `dev/repl.sh '(+ 40 2)'` → `42`、`--snap` 出 1120×910 PNG、
  `--trace 3` 出事件行、`--load` 后 eval 到 `:LOADED`。
- `check-eval-socket`：24 项全绿（原 21 项 + 无 frame 的 eval-frame/screenshot/trace）；
  `check-eval-agent`：23 项全绿；`check-eval-protocol` 31、`check-eval-log` 10 项全绿；
  `check-editor-tools` 38、`check-action-space` 266、`check-chat-harness` 68 项全绿。
- `check-audit-contract`：12 项全绿；`make style`、`check-doc-facts.py` 绿。
- 失败 dump 用临时 frame 实测：`_failure-<name>/` 有 state.sexp、trace.sexp、
  buffer.txt、screenshot.png。
- 当时（11-19/20）**没跑** `./dev/check-all.sh` 的任何 scope，所以两个新审计还没
  注册进 `check-all.sh`。2026-11-20 已把「文档要求当前注册数的 N/N」那条去掉
  （改为对账显式的「最近一次 full」），加审计不再需要先伪造一次全绿；但注册仍要等
  一次真实的 `--full` 连同 `run_audit` 行、`manifest.sexp` 映射一起加。

**遗留 / 待验收**

- §5 的四个现象回放（hover 描错行、Esc 叫回输入框、new-chat 静默失效、scratch
  默认格式）已不可原样执行：前三个在 11-19 当天被 `c2a8e2cf` / `cc233a1d` 修掉，
  工具（D0–D2）到 `f68f622a` 才落地。判据需要改成合成 bug 或回退某 commit 再测；
  2026-11-21 不再等这条回放，直接归档。`new-chat` 的 tree 页面回归已拆到
  `check-chat-composer-tree-page`（4 项，进 quick）。
- 事件环只在内存、按 frame 索引；多窗口 v1 取最后注册的 frame，未加 `:frame` id。
- `check-main-surface` 的独立回归不在本任务内（见 §7）。


## 归档说明（2026-11-21）

D0–D5 已全部落地并进门禁：`check-eval-frame`（22 项，`--full`）、`check-eval-agent`
（25 项，`--quick`），`dev/repl.sh` 的 eval/截图/trace/load 在 `check-eval-frame` 里端到端
跑通。原 §5 的四个现象回放无法原样执行（当天已修），不再作为阻塞判据。
