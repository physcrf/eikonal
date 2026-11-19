# DL1 — 把 image/eval 接回开发环路

> 状态：**design**；2026-11-19 建立，未开工。
> 最后核对：2026-11-19。
> 上位：RP1（已归档，[2026-11-RP1-repl-image.md](../archive/2026-11-RP1-repl-image.md)）；
> [architecture.md](../architecture.md) §1.0（个人工作室）、§1.4（验收靠试用）。
> 相关：[status.md](../status.md) §3、[tasks/README.md](README.md)、
> [dev/README.md](../../dev/README.md)。

## 0. 一句话

RP1 已经把 eval 面做进产品（`*Lisp*`、debugger、inspector、socket、core），但开发环路
仍在用「冷启动 + 三十分钟级审计」验证。本任务补上最后一段接线，并给 GUI bug 补两样真正
缺的现场：**事件序列**与**失败快照**。

## 1. 现状（2026-11-19 核对）

| 事实 | 依据 |
| --- | --- |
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
| --- | --- |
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

（完成后填：改了哪些文件、跑过哪些命令、数字、遗留。）
