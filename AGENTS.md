# AGENTS.md

给在这个仓库里干活的 agent 的约定。人类向的排查手册在 `dev/README.md`，
这里只写「会浪费时间的坑」和对应的正确姿势。

## 0. 设计口径（改模型/文档前先对齐）

- 删部件、改存储或换 API 时，在文档/注释里给旧名字加「已删/不再/旧/历史」这类
  退役标记（人工核对；2026-12-07 起没有退役术语扫描器）。归档、`CHANGELOG.md`、
  `MIGRATION.md` 不查（历史记录）。

- `.md` / `.eikon` 是**同一套 document 模型**的两种 mode/codec，不是两套模型；
  块是一等节点、格式只是序列化、块内位置是路径。
- 不要把 buffer 文本、`markdown-document` 的 `blocks`、聊天摊平属性写成第二份内容
  真相；`.md` 的字节保真由 source 模式承担（文本即真相），document 模式以模型为
  真相、规范写回（G6）。
- 详见 `documentation/document-model.md` §1.1、`documentation/architecture.md` §2.2、
  `documentation/archive/2026-11-UD1-unified-document.md`。

## 0.1 验证口径：不要门禁（2026-12-03）

**本仓不设门禁。** 不接 CI、不装提交钩子、不要求「绿灯才能提交」；
`make test` / `make smoke` / `make test-fast` 都是**按需探针**，不是关卡。
探针绿只说明「已知数据不变量没坏」，不说明功能对；红是信息，不是判决。
验收靠活窗口真实使用与可逆/可见/半径。

2026-12-07：风格/文档/错误策略/发布事实等**文本扫描器已全部删除**（连同
`make style` / `make docs` / `make error-policy` / `make release-check` 目标）。
留下的自动入口只有 `make test`（4 条数据不变量 + 两个纯层套件）、
`make test-fast`、`make smoke`，以及 `dev/probes/` 的一次性探针。

- 改完先在 `./run.sh` 里用一次；数据层改动再按需跑 `make test`。
- 提交信息写实际动作（编译/加载/窗口试用/未跑），不能只写「make test 绿」。
- 不新增门禁；不把探针升级成门禁；不设覆盖率/检查数目标；不为绿灯放宽断言。
- 详见 [`documentation/no-gates.md`](documentation/no-gates.md)。

## 0.2 范围冻结与消费者扫描（2026-12-03，H1/G2；冻结 2026-12-06 解除）

- **范围冻结（2026-12-06 已解除）**：收敛 release 不再是硬门槛；新功能、新包、新系统
  可以开，但仍先走 `documentation/tasks/README.md` 队列——建任务文件、登记、按切片
  开窗，不要跳过规划直接改代码。冻结期定的「先修破的、再修慢的、再修丑的」仍是默认
  排序（`documentation/archive/2026-12-archive-batch14.tar.gz` §1/§4）。
- **消费者扫描**（格式/API/页面方言变更后做，不是门禁；也不是提交关卡）：
  - 页面方言/旧符号：`grep -rn '<旧名>' ../eikonal.*`，命中分「语料 / 生成器 /
    测试 / 文档」处理；语料用
    `python3 tools/migrate-page-dialect.py --root <checkout> --write`；
  - 文档里的相对链接与 `make <目标>`：人工过一遍（没有链接检查器）；
  - 变更写进 `CHANGELOG.md` / `MIGRATION.md`，消费者清单同步到本节。
- **归档引用**：任务文件归档进 `documentation/archive/<batch>.tar.gz` 后，当前文档与
  代码注释里的旧 `tasks/...md` 路径要同步改指包（包内文件名带日期前缀）；历史记录
  （`CHANGELOG.md`、archive 内文）不改；当前文档/注释不要留已不存在的路径。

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

## 状态目录边界（2026-12-14）

- **开发和 debug 文件不放进 `~/.eikonal.d/`**（用户 2026-12-14 口径）。用户状态
  目录只放用户真用的会话/配置/主题/包；工单、crash log、startup 采样、eval 会话、
  截图、合成提问、测试状态都属于开发产物。
- 开发/复现一律显式隔离状态目录：
  `EIKONAL_STATE_DIR="$PWD/.scratch/state-<用途>" ./run.sh`（探针命令前同样设
  `EIKONAL_STATE_DIR`）；用完清掉。不要用默认状态目录启动测试窗口，也不要把
  `lisp-eval` 的会话/工单落到用户的 `~/.eikonal.d/` 里。
- 目前程序自身仍按状态目录写 `bugs/`、`crash-*.log`、`startup-frame.txt`、
  `agent-eval-sessions/` 等；要迁出这些是单独改动。在那之前，开发和调试不要触发
  或依赖默认状态目录里的这些文件。

## 开发环路（DL1，2026-11-19 起）

**改完先在 image 里生效，不重启。** 只有结构改动才值得重启。

```sh
./run.sh                           # 默认：自开发回路 = --dev + runtime-dev（24 个平台工具）
./run.sh --lite                    # 自开发回路 + runtime-dev-lite（7 个常用工具）
./run.sh --dev                     # 显式要求（默认已开，幂等）
./run.sh --no-dev                  # 关掉：socket / live 提升 / 运行时写；档回 editor-act
```

主环路在对话里直接调平台工具，不经 socket：

- 改一个顶层 form：先 `lisp-inspect {op:"source-outline"}`（读 name/kind/区间/revision），
  再 `lisp-source {op:"replace-form", save:true, load:true}`；一次完成 document 事务、
  落盘、只装回这个 form（不是整文件重跑）。`dry-run t` 只预览；结构改动返回
  `:restart-required`。要重装整文件用 `lisp-load {op:"load-file" / "compile-load"}`。
- 跑探针：`lisp-eval {op:"eval", form:"..."}`（worker，纯 Lisp）；
  碰 buffer/CLIM 用 `lisp-eval {op:"eval", thread:"frame"}`，只做秒级探针：
  frame 有 10 秒硬上限；超时只打断 `%EVAL-FORM-NOW` 自己（`SB-EXT:WITH-TIMEOUT`），
  不再 `INTERRUPT-THREAD` 整个 frame 线程 —— 那会把正在等人的审批一起打断（2026-12-10）。
- 分题型：静态事实（定义在哪、源码/文档/表里写了什么、列表有几个名字）先
  `grep` / `read`；只有运行时状态（已注册/可见工具、当前值、类/实例状态、
  buffer/document 内容、行为）才用 `lisp-inspect` / `lisp-eval`。工具面直接
  `lisp-inspect {op:"tool-surface"}` 一次拿全（mode/allow/deny/visible），不要用
  `lisp-eval` 的 `do-symbols` 翻包找 API；多个独立查询用
  `lisp-eval {op:"batch"}`。源码搜索仍用 `grep` / `glob`。
- 看窗口：`editor-act {op:"snapshot"}` 拿 PNG（只能写 state 目录或会话工作区），再
  `read_image`；不要为截图去 shell `repl.sh`。
- 看**当前界面**：`editor {op:"state"}` 一次给窗口/分栏、焦点、当前页、每个窗格的
  caret（文档位置 + 屏幕坐标）/选区/滚动/跟底、输入框内容、浮层、聊天状态和最近
  input trace。判断任何 UI/交互问题之前先调它；`editor-selection` 只读编辑区，别拿
  它当「焦点窗格的光标」。
- 看**显示结构**：`editor {op:"records", pane:"transcript"|"input"|"editor"|"all"}`
  列出窗格 output history 的记录数、深度、类型计数，以及每条光标/选区高亮记录的
  位置、深度、父级。重影先看它，再决定要不要像素。
- 复现输入：`editor-act {op:"input", keys:"up up C-a", text:"…", click:{x,y,button},
  pane:"transcript", steps:true|false, dry_run:true|false, restore:true|false}` 推真实
  SDL 事件、等队列排空，返回 before/after（caret/滚动/记录数/revision）。pane 会先切焦点；
  `steps:true` 每按一个键 settle 后记录 caret 的**屏幕矩形/scroll**，文本里用
  `SAME-SCREEN` 标出「模型位置动了但屏幕没动」——判表格/块内上下循环必须用它，不要用
  文档位置或亲和。dry_run 只解析。它不绘制、不碰 document-surface，长扫描仍然走离屏 frame。
- 读文件：`editor {op:"read-file"}` 打开中的 buffer 优先（带 modified/revision/disk-stale），
  未打开的磁盘文件只允许 eikonal 仓库或会话工作区，单次上限 8 MiB。
- 跑纯层套件：`run-test {mode:"image"}`（`eikonal.test` 走记录过的 load-system，
  返回计数/失败名/有界输出）；只有结构改动、隔离实验和冷回归才
  `make test` / `make smoke` / `lisp-build`。
- 多定义文件：`lisp-load {op:"load-file"}`；先编译看 warning 用
  `lisp-load {op:"compile-file"}`，编译+装载一步用 `lisp-load {op:"compile-load"}`。
- 跑探针：`run-probe {name:"check-xxx.lisp", env:"OLD_MOTION=1"}`（离屏、带超时，
  只回 `@@@` 行 + exit）优先于手写 sbcl；收口时 `./dev/finish-check.sh` 一次打印
  HEAD/工作树/锁/探针数/test-fast。
- `dev/repl.sh` 只在外部 shell、镜像半坏、需要 `--trace`/`--ping` 时用；
  它不是主环路。

其余边界：

- 改了 `../eikonal.harness` / `../eikonal.clim` 就 `make pin` 同步
  `dev/deps.sexp` 并重启：pin 是运行组合的唯一记录，fresh-checkout 按它复现。
- 改宏、包、`eikonal.editor.asd`、类/槽/加载顺序：重启（活镜像里旧定义不会自动换）；
- `:eval-frame` 跑在 frame 线程，只做**秒级**探针，硬上限 10 秒；超过 1 秒的活走
  `lisp-eval {op:"eval", thread:"worker"}` 的长任务或 `dev/repl.sh --child`；
- 改完一个文件先 `lisp-load {op:"compile-file"}` 看 warning/定义，再
  `lisp-load {op:"load-file"}`；别把 warning 当噪音；
- 不确定符号/宏/定义位置时先问镜像：`lisp-inspect {op:"describe" / "apropos" /
  "macroexpand" / "find-definition" / "disassemble"}`；
- `--session`（默认 `default`）会记住上次的 package 与 eval 历史；`--json` 给脚本
  消费，`--restart NAME` 在 form 报错时调用指定 restart；
- **主环路在镜像内**：agent 的 `lisp-eval` / `lisp-load` / `lisp-inspect` /
  `lisp-source` 直接走 `platform-query`，不经过 socket；`dev/repl.sh` 只服务
  外部 shell、探针和镜像半坏时的抢救。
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
- 2026-11-21 起 `run.sh` **默认开自开发回路**（2026-12-05 起默认 `runtime-dev`（合并后 24 个平台工具），
  `--lite` 切回 `runtime-dev-lite` 7 个）。关掉用 `--no-dev` /
  `EIKONAL_DEV=0`。**代码里的** `eval-socket-enabled-p` 与运行时写闸
  仍然默认关：开关只属于 `run.sh`，别把默认值改到代码里。

## 按需探针（不是门禁；2026-11-30 GT1 / 2026-12-03）

**怀疑数据层坏了时跑 `make test`；改 UI/输入/版面直接开窗用一次，或按需跑
`make smoke`。** 探针绿只说明「已知数据不变量没坏」，不是验收证据。

- `make test` = `dev/checks/run.lisp`，一个 SBCL 进程里跑：
  - `eikonal.document/tests` 与 `eikonal.typesetting/tests`；
  - 4 条核心数据完整性检查：`dev/checks/check-document-{model,transaction,paths}.lisp`
    与 `check-api-surface.lisp`。
  - **条数以 `make test` 的实际输出为准**，本文不手抄数字。
  没有锁、没有 fresh-process 编排、没有报告文件；失败时直接打印
  `@@@ 失败 [检查文件名] 检查名`，退出码非 0。
- 只改纯层：`make test-fast`（秒级，只跑 document + typesetting）。
- 只跑一条检查：`sbcl --non-interactive --load dev/checks/check-document-paths.lisp`
  （每条都能独立跑，失败同样非零退出）。
- `asdf:test-system "eikonal.test"` 跑同一套；`asdf:test-system "eikonal.editor"`
  只跑 4 条检查（editor 已在镜像里）。
- 手动/可选：`make smoke`、`make systems`、`make index`、`make project-test`、
  `dev/probes/`。这些不阻断。
- 改系统名/`:depends-on` 后跑 `make systems` 重生成 `documentation/systems.md`；
  改 `.asd`、系统边界或文件头后再跑 `make index` 重生成 `project-index.sexp`。
  两者都只写、不核对漂移（2026-12-07 起没有对应检查器）。
  `make project-test` 跑 `eikonal.project` 纯层断言。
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
- **查光标/重影先看两层显示结构，不要先对像素**：`editor {op:"records"}` 现在
  同时列出 content history 的 highlights（`:layer :history`）和 CLIM decoration
  层的角色（`:layer :decoration`）；eikonal caret/selection 已在 decoration 层，
  history 里应当是 0 条 caret/selection。像素差只会看到结果。两个会话同时改仓时，
  更要先看记录/层数（对方的改动会让你的像素基线在你脚下变绿）。
- **显示真相是 content history + decoration layer（CG6.3，2026-12-12）**：
  `eikonal.clim:decoration-record` / `set-pane-decorations` / `pane-decorations`
  是不进内容 history 的 role 层；selection 是 under 层（正文下），caret/preedit
  是 over 层（正文上）。新写的 CLIM 代码不要把 caret/selection/position 塞进 history。
- **先用现成的界面工具**：结构/状态用 `editor {op:"records"/"state"}`，按键用
  `editor-act {op:"input"}`（真实 SDL，调用线程推、frame 线程读）；截图/墨量/PIL
  只用来量化「屏上到底有没有」，不要一上来就手写 SDL push 或对像素。
- **探针必须能红**：修光标/重绘的探针要在旧实现（或旧源码）上先跑出失败，再修到绿；
  提交信息/CHANGELOG 引用的数字必须能由**提交的探针**复现。一次性的 `lisp-eval`
  只能当线索，不能当回归证据。
- **别对正在流式输出自己的窗格做像素对比**：你每说一句，那个窗格的截图就差几万
  像素（2026-12-11 实测 90k）。要像素就开离屏/停流的 frame，或者只比窗格外的一
  小块；能看记录数就不要看像素。
- **CLIM 绘制默认只在 frame 线程；流式刷新是例外，但必须持 pane 的 paint lock**：
  2026-12-11 起 worker 的 `document-surface-refresh` / `repaint-rect` 改成**不直接画**；
  2026-12-12 CG6.1/CG6.6 起它们只把 pane 局部 region 交给 CLIM 的唯一 damage 队列
  （`queue-repaint`/`damage-sheet`），由 frame 线程 `flush-damage` 重画；旧的
  `SURFACE-REFRESH-EVENT` 已删。直接重画仍要锁。
  查「谁擦了这块」用 `editor {op:"paint-trace"}`（线程/入口/脏区），不要先读代码猜。
  `document-surface-move-caret` / `refresh` / 任何会走到 `MEDIUM-DRAW-TEXT*` 的调用
  默认在 frame 线程（`lisp-eval thread:"frame"`）。聊天流式刷新在聊天线程画同一块
  surface 时，整段必须持 `DOCUMENT-SURFACE-WITH-PAINT-LOCK`（`document-surface-redraw`
  和 `document-surface-repaint-rect` 已经包好）；**不在锁里的 worker 绘制仍然禁止**。
  锁是每块 surface 一把递归锁，**不要跨 pane 嵌套**（两把 pane 锁会互相等死）。
  2026-12-11 的「dead spot scan」在 worker 上移动光标重画，和 frame 线程同时写
  TrueType 的 `LINE-METRICS` 缓存，SBCL 直接 `Unsafe concurrent operations` 把进程
  崩了；同一天的空白/残影是流式刷新和 frame 重画撞进 `WINDOW-CLEAR` 后的空 history
  窗口，用同一把锁串行化才修好。frame 的 10 秒上限不是改用 worker 的理由：长扫描走
  离屏 frame，或者只调只读的 layout/记录查询。

### 修复环路：先复现，再宣称（2026-12-11）

- **热装载 ≠ 冷启动。** 用户说「重启之后」就先重启再复现。启动 / 布局 / 重绘类的
  「修好了」只认冷启动活窗 + 真实按键 + 截图（L3）；只有离屏探针（L1）就写「未在
  真实窗口验证」，不要写「修好了」。
- **探针必须在旧代码上红。** 父提交（或 `OLD_*` 旧路径）上失败、新代码上通过；两边
  都绿的是不变量，不是红前绿后。报告的状态复现不到，就不提交「修复」。
- **两次假设不中就停手。** 连续两个修法都不能在报告的状态里让探针红，不要再提第三个
  猜测；先找最后落笔者（哪层窗格、什么裁剪区、哪个矩形、哪次重绘）。多轮 bug 在
  `documentation/tasks/bugs/<日期>-<短名>.md` 记假设表，下一次会话不要重来。
  **停的是猜测，不是工作**：换仪表/离屏探针/活窗读数接着做，不要以一段解释结束回合
  （2026-12-14 之前 prompt 里写着「40 次调用复现不到就停下汇报」，问题没解决就停）。
- **重绘问题优先减路径。** 一个区域一个所有者（子窗格裁到内轮廓 / 固定顺序的合成层）；
  加 `:after` 钩子的补丁要在提交信息里证明为什么不能收所有权。
- **场景先钉住，再用证据门。** UI / 重绘类先 `editor {op:"scene"}` 记下 image
  mode/hot、window、focus、composer ring/region；修完用 `editor {op:"finish"}` 过
  证据字段，再用 `editor {op:"verify"}` 生成 verifier prompt，或
  `editor-act {op:"verify-run"}` 直接跑一个 fresh-context 子代理（verifier persona +
  tool-filter）复验；父代理仍要读它的 `VERDICT`，不能盲信。
- 详见 [`documentation/debugging.md`](documentation/debugging.md) §4.1。

### 长任务的正确姿势

`make test` 只有几秒，直接跑即可。`EIKONAL_RUN=0 ./run.sh` 构建、批量重编译、批量
抓图等长任务一律后台跑 + 落日志文件；不要把输出接 `| tail`（会整段缓冲），也不要用
长 `job_output(wait=true)` 阻塞（≤60s 轮询）。

## 并发

- 多个会话同时改这个仓库时，改 `_eikonal-fasl` 的构建会互相影响：一个会话在
  批量重编译/构建时，另一个只做不碰 `_eikonal-fasl` 的事。
- 长任务（构建、批量重编译、批量抓图）一律后台跑 + 落日志文件，不要用管道喂
  `tail`，也不要用长 `job_output` 阻塞等待。
- **改多文件前先拿弱锁**：`./dev/agent-lock.sh acquire "一句话说明"`，提交/放弃后
  `./dev/agent-lock.sh release`。锁是 `.git/agent-worktree.lock` 里的租约（30 分钟
  过期），只对愿意遵守的会话有效；`status` 看谁拿着。至少做到：动手前看一眼，
  别把别人正在复现的工作树改绿。
- 两个会话同时给同一个症状写修复时，先在对侧会话问一句/看 `git status`，不要各自
  闷头改同一个函数；2026-12-11 的双光标就是「一个会话把另一个会话的复现修绿了」。
- **跑完 = 提交或回退 + 报告验证**：不要把多个未提交文件留在工作树里说「跑完了」。
  实验性打点/临时宏要么落成探针，要么撤掉；从工作树里消失之前不要说「源码没改」。
- **改共享开关/谓词先做消费者扫描**：`grep` 所有调用方，确认 `:follow t` 这类改动
  不会把「显式回到最新」和「流式跟底」混成一个语义；2026-12-11 的 `:force-follow`
  就是补这个洞。
