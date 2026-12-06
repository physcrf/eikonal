# AGENTS.md

给在这个仓库里干活的 agent 的约定。人类向的排查手册在 `dev/README.md`，
这里只写「会浪费时间的坑」和对应的正确姿势。

## 0. 设计口径（改模型/文档前先对齐）

- 删部件、改存储或换 API 时，把旧术语加进 `tools/check-retired-terms.py` 的
  `RETIRED` 表：正文和 `code/` 注释里，旧名字必须带「已删/不再/旧/历史」这类
  退役标记，否则 `make docs` 红（它只是可选手动检查，不进 `make test`）。归档、
  `CHANGELOG.md`、`MIGRATION.md` 不查（历史记录）。

- `.md` / `.eikon` 是**同一套 document 模型**的两种 mode/codec，不是两套模型；
  块是一等节点、格式只是序列化、块内位置是路径。
- 不要把 buffer 文本、`markdown-document` 的 `blocks`、聊天摊平属性写成第二份内容
  真相；`.md` 的字节保真由 source 模式承担（文本即真相），document 模式以模型为
  真相、规范写回（G6）。
- 详见 `documentation/document-model.md` §1.1、`documentation/architecture.md` §2.2、
  `documentation/archive/2026-11-UD1-unified-document.md`。

## 0.1 验证口径：不要门禁（2026-12-03）

**本仓不设门禁。** 不接 CI、不装 pre-commit、不要求「绿灯才能提交」；
`make test` / `make smoke` / `make docs` / `make style` / `make systems` 都是
**按需探针**，不是关卡。探针绿只说明「已知数据不变量没坏」，不说明功能对；
红是信息，不是判决。验收靠活窗口真实使用与可逆/可见/半径。

- 改完先在 `./run.sh` 里用一次；数据层改动再按需跑 `make test`。
- 提交信息写实际动作（编译/加载/窗口试用/未跑），不能只写「make test 绿」。
- 不新增门禁；不把探针升级成门禁；不设覆盖率/检查数目标；不为绿灯放宽断言。
- 详见 [`documentation/no-gates.md`](documentation/no-gates.md)。

## 0.2 范围冻结与消费者扫描（2026-12-03，H1/G2；冻结 2026-12-06 解除）

- **范围冻结（2026-12-06 已解除）**：收敛 release 不再是硬门槛；新功能、新包、新系统
  可以开，但仍先走 `documentation/tasks/README.md` 队列——建任务文件、登记、按切片
  开窗，不要跳过规划直接改代码。冻结期定的「先修破的、再修慢的、再修丑的」仍是默认
  排序（`documentation/roadmap.md` §1/§4）。
- **消费者扫描**（格式/API/页面方言变更后做，不是门禁；也不是提交关卡）：
  - 页面方言：`python3 tools/check-page-dialect.py`（目标是 0 处旧页面调用）；
  - 跨仓文档与命令：`python3 tools/check-doc-links.py --root ..`；
  - 旧符号：`grep -rn '<旧名>' ../eikonal.*`，命中分「语料 / 生成器 / 测试 /
    文档」处理；语料用 `python3 tools/migrate-page-dialect.py --root <checkout> --write`；
  - 变更写进 `CHANGELOG.md` / `MIGRATION.md`，消费者清单同步到本节。

## 提交与验收（2026-11-06 起；2026-12-03 改为按需探针）

- 一个连贯改动做完，先在活窗口里用一次，再 `git commit`；**不等人看 diff**。
  人用真实窗口验收；不接受就继续改或 `git revert`。
- 提交信息写实际动作：编译了哪个文件、加载了什么、在窗口里试了什么、哪些没跑。
  可以写探针结果，但「make test 绿」不是验收证据；**虚报验证绿比不跑更糟**。
- 探针红不阻塞提交：修、记账、或删掉那条探针；不要把它藏起来，也不要叫它绿。
- 改检查（`dev/checks/`、`code/test/`、`Makefile`）的提交与功能改动分开，并写明理由；
  不要为了让当前改动变绿而放宽断言。
- 提交后工作树要能起：至少 `EIKONAL_RUN=0 ./run.sh` 能构建；窗口栈的改动
  在 `./run.sh` 里按一次。

## 开发环路（DL1，2026-11-19 起）

**改完先 repl，不重启。** 只有结构改动才值得重启：

```sh
./run.sh                           # 默认：自开发回路 = --dev + runtime-dev（21 个平台工具）
./run.sh --lite                    # 自开发回路 + runtime-dev-lite（7 个常用工具）
./run.sh --dev                     # 显式要求（默认已开，幂等）
./run.sh --no-dev                  # 关掉：socket / live 提升 / 运行时写；档回 editor-act
./dev/repl.sh '(+ 1 2)'            # 在正在跑的 frame 线程里 eval
./dev/repl.sh --snap /tmp/a.png    # 活窗口截图
./dev/repl.sh --trace 20           # 最近输入事件 + 焦点迁移
./dev/repl.sh --load path/to/file.lisp  # 在活 frame 里 load 多定义文件
./dev/repl.sh --compile path/to/file.lisp  # 编译诊断：warning/定义/可选 --compile-load
./dev/repl.sh --describe 'frame-chat-anchor'  # 问镜像要文档/类型
./dev/repl.sh --macroexpand '(when t 1)'      # 看宏展开
./dev/repl.sh --history                       # 本 session 的 eval 记录
```

- 只改函数体 / 命令实现：`./dev/repl.sh` 之后接着改，不用重开窗口；
- 改宏、包、`eikonal.editor.asd`、类/槽/加载顺序：重启（活镜像里旧定义不会自动换）；
- `:eval-frame` 跑在 frame 线程，只做**秒级**探针；超过 1 秒的活走
  `./dev/repl.sh --child '...'` 或 `:eval-live`；改整个文件用 `--load`（默认 60 秒）；
- 改完一个文件先 `--compile` 看 warning/定义，再 `--load`；别把 warning 当噪音。
- 不确定符号/宏/定义位置时先问镜像：`--describe` / `--apropos` / `--macroexpand` /
  `--find-definition` / `--disassemble`；
- 改源码的一个顶层 form：先 `lisp-inspect {op:"source-outline"}`（path/缓冲区，读 name/kind/
  区间/revision），再 `lisp-source {op:"replace-form"}`；必须带 outline 的 revision，
  `dry-run t` 只预览。替换走一个 document 事务、一个 undo 组；未打开的文件先打开，
  不直接写盘。
- `--session`（默认 `default`）会记住上次的 package 与 eval 历史；`--json` 给脚本
  消费，`--restart NAME` 在 form 报错时调用指定 restart；
- **主环路在镜像内**：agent 的 `lisp-eval` / `lisp-load` / `lisp-inspect` /
  `lisp-disassemble` 直接走 `platform-query`，不经过 socket；
  `dev/repl.sh` 只服务外部 shell、探针和镜像半坏时的抢救。
- agent 的 `lisp-eval`（eval/batch op）默认走**当前对话的 eval session**：
  `(in-package ...)` 保留到同对话的下一次调用；`lisp-session` / `lisp-transcript`
  可查，`lisp-source {op:"session-reset"}` 清 package/history（不是 image 回滚：定义、已加载系统、
  全局变量都还在，要干净 image 就重启）。另一个对话有自己的 session。
- session 的 package/transcript 会按会话快照到状态目录（0600），重启后**懒读回**；
  要把旧定义带回新 image 用 `lisp-source {op:"session-replay"}`（显式、过写闸，先 `dry-run` 看一眼）。
  重放不恢复 history，也不自动执行。
- image 被改坏/类重定义：**重启**（`./run.sh` 或 `--core`），再用 `lisp-checkpoint`
  的配方逐条 `lisp-load {op:"load-system" / "load-file"}`；不要在坏 image 里继续，也没有
  in-image 回滚。配方只恢复加载顺序，不恢复全局变量/缓冲区。
- 2026-11-21 起 `run.sh` **默认开自开发回路**（2026-12-05 起默认 `runtime-dev`（合并后 21 个平台工具），
  `--lite` 切回 `runtime-dev-lite` 7 个）。关掉用 `--no-dev` /
  `EIKONAL_DEV=0`。**代码里的** `eval-socket-enabled-p` 与运行时写闸
  仍然默认关：开关只属于 `run.sh`，别把默认值改到代码里。

## 按需探针（不是门禁；2026-11-30 GT1 / 2026-12-03）

**怀疑数据层坏了时跑 `make test`；改 UI/输入/版面直接开窗用一次，或按需跑
`make smoke`。** 探针绿只说明「已知数据不变量没坏」，不是验收证据。

- `make test` = `dev/checks/run.lisp`，一个 SBCL 进程里跑：
  - `eikonal.document/tests`（28 项）与 `eikonal.typesetting/tests`（185 项）；
  - 4 条核心数据完整性检查：`dev/checks/check-document-{model,transaction,paths}.lisp`
    与 `check-api-surface.lisp`（合计 377 条检查）。
  没有锁、没有 fresh-process 编排、没有报告文件；失败时直接打印
  `@@@ 失败 [检查文件名] 检查名`，退出码非 0。
- 只改纯层：`make test-fast`（秒级，只跑 document + typesetting）。
- 只跑一条检查：`sbcl --non-interactive --load dev/checks/check-document-paths.lisp`
  （每条都能独立跑，失败同样非零退出）。
- `asdf:test-system "eikonal.test"` 跑同一套；`asdf:test-system "eikonal.editor"`
  只跑 4 条检查（editor 已在镜像里）。
- 手动/可选：`make smoke`、`make style`、`make docs`、`make systems`、
  `make index`、`make project-test`、`make error-policy`、`dev/probes/`。这些不阻断。
- 改系统名/`:depends-on` 后跑 `make systems`；`make docs` 会检查
  `documentation/systems.md` 与 `.asd` 是否一致。改 `.asd`、系统边界或文件头后
  再跑 `make index`（`make docs` 的 `--check` 会指出漂移的文件）；`make
  project-test` 跑 `eikonal.project` 纯层断言。改错误捕获策略后跑
  `make error-policy`（模型层禁止 `with-noted-errors`，GUI 只减不增）。
- 断言不替代真窗口：改 UI/输入/版面之后，按「开发环路」在活镜像里试，或跑
  `make smoke`；`make test` 只回答「数据会不会坏 / 契约会不会断」。
- 汇报要写实际动作与数字（编译/加载/窗口试用/探针结果/未跑）；没跑就直说。
  虚报验证绿比不跑更糟。

### 调试/打磨（LD1，2026-11-30 起）

- 失败先取现场：agent 用 `lisp-debug-report`，Lisp 用 `debug-report`；读
  condition / restarts / backtrace / document / input-trace，不要先猜。
- 修 bug 先写 `dev/repro/YYYY-MM-DD-slug.lisp`（`scenario.lisp` DSL），确认修前红；
  `make repro FILE=名字`。场景不是门禁，`make test` 不跑。
- strict 只在显式 `./run.sh --strict`（或 `EIKONAL_STRICT=1`）时开：document 不变量、
  严格事务、`with-noted-errors` 的 `:continue/:abort`。默认全关。
- 命令失败后补丁重试：`execute-command :recovery :retry`；人可用 M-x
  `lisp-command-restart-toggle` 打开迷你缓冲 restart 提示。
- 活镜像改完必须同步回源码；`--history` 是复核证据，不允许“只在 image 里”的定义。
- 打磨要有 before/after 数字（`make metrics` / `profile` / `cover` / `snap-diff`），
  至少一项改善且无 >10% 回归；详见 `documentation/debugging.md`。

### 长任务的正确姿势

`make test` 只有几秒，直接跑即可。`EIKONAL_RUN=0 ./run.sh` 构建、批量重编译、批量
抓图等长任务一律后台跑 + 落日志文件；不要把输出接 `| tail`（会整段缓冲），也不要用
长 `job_output(wait=true)` 阻塞（≤60s 轮询）。

## 并发

- 多个会话同时改这个仓库时，改 `_eikonal-fasl` 的构建会互相影响：一个会话在
  批量重编译/构建时，另一个只做不碰 `_eikonal-fasl` 的事。
- 长任务（构建、批量重编译、批量抓图）一律后台跑 + 落日志文件，不要用管道喂
  `tail`，也不要用长 `job_output` 阻塞等待。
