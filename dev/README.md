# dev — 调试与审计用的外围工具

把 Second Climacs（climacs-2）在本地 CLIM fork 上跑起来时用的审计脚本、探针和演示。
它们**不是编辑器源码**（编辑器在 `../code/`），但和它一起版本控制，因为它们记录了
「怎么验证」和「怎么踩坑」，是这套东西能继续改下去的前提。

```
audits/          自动审计：只加载、不开窗，结论打成 @@@ 行，配同名 .log
tools/           一次性工具：生成符号表/度量、跑引擎自己的测试、把公式画成图
snapshots/       仓库根 README 引用的那张截图（panel-real.png）；其余抓图不入库
README.md        这份文件：目录、**约定与坑**、怎么跑
```

评测脚本 `dev/eval/` 已于 2026-11-10 归档到
[documentation/history/2026-11-eval.tar.gz](../documentation/history/2026-11-eval.tar.gz)
（Tier B 自省问答，当前不在门禁）。

### 开发环路（DL1，2026-11-19 起）

**改完先 repl，不重启。** 2026-11-21 起 `./run.sh` 默认就带自开发回路（= `--dev` +
`runtime-dev` 档），之后改函数体/命令实现都在活镜像里验证：

```sh
./run.sh                           # 默认：开窗 + 自开发回路（socket / live / 运行时写）
./run.sh --no-dev                  # 关掉自开发回路（档回 editor-act）
./dev/repl.sh '(+ 1 2)'            # 在正在跑的 frame 线程里求值 -> 3
./dev/repl.sh --snap /tmp/a.png    # 活窗口截图（服务端写 PPM，客户端转 PNG）
./dev/repl.sh --trace 20           # 最近输入事件 / 焦点迁移
./dev/repl.sh --load path/to/file.lisp  # 在活 frame 里 load 多定义文件
./dev/repl.sh --compile path/to/file.lisp  # 编译：warning + 定义 + 可选 --compile-load
./dev/repl.sh --describe 'frame-chat-anchor'  # 问镜像要文档/类型
./dev/repl.sh --macroexpand '(when t 1)'      # 宏展开
./dev/repl.sh --find-definition 'eval-string' # 源文件/偏移
./dev/repl.sh --history --json                # session 历史 / 机器可读
./dev/repl.sh --child '(sleep 2)'  # 超过一秒的活交给子镜像，别冻 UI
```

- 自开发回路由 `run.sh` 默认打开（`EIKONAL_REPL_SOCKET=1`、`EIKONAL_REPL_LIVE=1`、
  `EIKONAL_AGENT_RUNTIME_WRITE=1`、`EIKONAL_CHAT_MODE=runtime-dev`）；`--no-dev` /
  `EIKONAL_DEV=0` 整体关掉，也可以单独设某一项为 0（例如只想关 socket：
  `EIKONAL_REPL_SOCKET=0 ./run.sh`）；
- 只改函数体：repl 一次即可；改宏/包/`eikonal.editor.asd`/类或槽：重启；
- `:eval-frame` 在 frame 线程跑，只做秒级探针；忙时客户端原样收到「编辑器正忙」，
  结果里的 `:condition` 带 `EVAL_FRAME_ERROR` 和原始 `:cause`；
- 改整个文件用 `--load`（默认 60 秒）：它在 frame 线程 `load`，多 defun 不用粘
  progn；`--compile` 在连接线程编译，回 warning/定义，`--compile-load` 才加载；
- **主环路在镜像内**：agent 工具 `lisp-eval` / `lisp-compile-file` / `lisp-apropos` /
  `lisp-find-definition` / `lisp-disassemble` 直接走 `platform-query`，不经过 socket；
  `dev/repl.sh` 只用于外部 shell、审计、镜像半坏时；
- `--session` 默认 `default`，服务端记住上次 package 与 eval 历史（`--history`）；
  `--json` 输出结构化响应，`--restart NAME` 在 form 报错时调用 restart；
- 不确定符号/宏/定义时先 `--describe` / `--apropos` / `--macroexpand` /
  `--find-definition` / `--disassemble`，不要靠读源码猜；
- 事件环只存内存、不记按键内容；截图路径由客户端给。
- `dev/reload.sh` 与 `dev/self-dev/`（热加载通道、人机结对自修改循环）已于
  2026-11-04 删除；现在的「热」是**同一个进程里的 eval**，不是重载源码。

审计和演示都自己做 ASDF 输出重定向（fasl 进本 checkout 的 `_eikonal-fasl/`），
不会写 `~/.cache/common-lisp`。

多个窗口并行构建时，各自指定独立的缓存目录，避免抢 `_eikonal-fasl/`：

```sh
EIKONAL_FASL_DIR=/tmp/eikonal-fasl-T3 make check
EIKONAL_FASL_DIR=/tmp/eikonal-fasl-T3 EIKONAL_RUN=0 ./run.sh
```

`EIKONAL_FASL_DIR` 非空时同时作为 ASDF 输出目录与 `user-cache` 根；不设时仍用
`_eikonal-fasl/`。

> **2026-11-20 起的开发期规则**：一个连贯改动做完跑 `make check`（`--quick`，约 65s）；
> `--full` 是周检，不随手动。`--quick` 的 21 个审计在 `dev/audits/quick-core.txt`：
> 只收最近 30 天失败过的 + 保护当前改动面的。记账类（style/棘轮/trailer/doc-facts）
> 在 quick 里只警告，周检才当红。规则原文见 [`../AGENTS.md`](../AGENTS.md) §0。

门禁分三层，按需选择：

```sh
make check                      # 日常回归门：style + typesetting + 闭包/构建 + 21 个核心审计
make audit-weekly               # 周检/发版：--full 全量（146 项），记账类算红
make docs                       # 只跑文档事实/链接/退役术语对账
make workspace                  # 另跑 harness 全量伞（跨仓集成）
```

等价的脚本入口是 `./dev/check-all.sh`、`--quick`、`--full`、`--workspace`；
`--advisory` 让结构/记账类只警告（排查用）。

`./dev/check-all.sh --core` 让 `dev/audits/core-safe.txt` 里列出的审计从
`_eikonal-fasl/eikonal.core` 启动（`sbcl --core ...`，`bootstrap-body` 跳过
Quicklisp 与 workspace 扫描）；core 缺失或 stale 时打印 `CORE-OFF` 并全部回退
源码。白名单是逐审计对拍得到的（源码/core 的 `@@@ 通过` 数一致），不是自动推断；
改审计或重建 core 后用 `dev/probe-core-safe.py` 重新生成。默认仍走源码。
2026-11-16 warm、`--jobs 4`：源码 377s，0 失败；默认 `--jobs 8` 在本机两个
raster/window 审计上卡过，同批审计 `--jobs 4` 与单跑均绿。`--core` 命中 120/151、
**170–173s**（2026-11-14 数，未重跑）。
`--fast` 再跳过 `dev/audits/slow-edge.txt` 里的 11 个慢/边缘审计（长 GUI、
看门狗、fuzz、恢复脚本），保留 140/151，约 **131s**；`--full` 与显式 `--only`
仍然跑全部，文件不删。

小改动不必跑全量：`./dev/check-all.sh --only 'chat-*,layout-*'` 只跑匹配的审计
（自动带 `--full`），`./dev/check-all.sh --list` 先列出审计名。
`./dev/check-all.sh --changed` 用 `dev/audits/manifest.sexp` 按 `git diff` 选审计；
没映射的改动会打印文件并回落 `--full`。每次门禁把逐审计的
`name/exit/duration/checks/failures` 写进 `dev/gate-report.sexp`（gitignore）；跑完的
成功 `--full` 另存一份稳定的 `dev/gate-report-full.sexp`，`check-doc-facts` 用它和
文档里的审计计数对账（`--changed` / `--only` 不会覆盖这份）。

**跑门禁不要接 `| tail`**：那会把输出全缓冲，跑到一半什么都看不到。门禁自己会
把整条输出追加进 `dev/.gate.log`，进度用 `./dev/gate-status.sh` 看（锁、i/N 进度、
日志尾巴、编译活跃度）。撞上别的门禁时默认最多等 300s（`EIKONAL_GATE_LOCK_TIMEOUT`
可调），不会盲等半小时。细节见仓库根的 `AGENTS.md`。

像素级的 bug（气泡撑起来、光标画到行首、代码被切成两张空卡）在审计里只能变成
「数某种颜色的像素」这种间接断言，断言绿不等于用户看到的现象没了。用
`./dev/repro-shot` 直接出图：

```sh
./dev/repro-shot                        # 所有场景 -> dev/.repro/*.png
./dev/repro-shot caret live-block       # 只跑名字匹配的场景
./dev/repro-shot --list                 # 列场景
./dev/repro-shot -o /tmp/before         # 修之前存一份，修完再跑一次，两图并排看
EIKONAL_REPRO_DUMP=1 ./dev/repro-shot fence   # 附带每行的 y/高度/首节点/文本
```

场景定义在 `dev/repro-shot.lisp` 的 `*SCENARIOS*`：一个函数返回 document 和绘制
参数（`caret-mode` 为 `:USER-START` 时会画出光标位置）。加一个场景就是加一个函数。

`--workspace` 加载整个 `eikonal.harness`，不属于编辑器的依赖闭包；它失败先看 harness。

---

## 一、约定与坑

> 2026-11-04 起 `dev/repl/` 已整体删除（`eikonal-tools.lisp`、`eikonal-init.lisp`、
> `repl-eval.sh`、`eikonal-repl-up.sh`、`close-stray-windows.py`、`x-test-input.py`
> 都在里面）。下面提到这些名字，是在讲当时的排查过程，不是现在的操作步骤；现行入口是
> `./run.sh`（默认开 eval socket）与 `./dev/repl.sh`（DL1，2026-11-19 起），
> 旧的逐行 FIFO 目录 `dev/repl/` 仍然已删。


这些都是真踩过的，按「违反后会看到什么症状」排。

### 1. 窗口的生命周期

- **关窗口走 `(stop-eikonal)`，然后 `(uiop:quit)`**。`stop-eikonal` 往顶层 sheet 送
  `clim:window-manager-delete-event`，等于用户点了关闭按钮，frame 在自己的线程里
  `signal frame-exit`、disown、销毁窗口。
- **这条路成立的条件**（2026-09-24 查过）：一个 frame 的**所有 pane 共用同一个事件队列**
  （`frame-managers.lisp`：顶层 sheet 的队列以 `:%event-queue` 传给每个 pane），而把这个
  队列读出来并调 `handle-event` 的**只有命令循环**里 minibuffer 的 `stream-input-wait`
  （`toolkits/clim/extended-input/stream-input.lisp`；backtrace 已验证那条链是
  `handle-event ← stream-input-wait ← read-gesture ← process-gestures-or-command ← …`）。
  也就是说**只有命令循环正停在那处等输入时**，关窗事件才会被处理。循环不在那里（正跑着
  命令、卡在某个嵌套输入里、SDL 那侧的同步镜像拆除挂住）时，事件永远躺在队列里：frame
  停在 `:ENABLED`、窗口关不掉，**重复送事件也没用**。为此 `stop-eikonal` 等 5 秒后会
  **兜底**直接从调用线程 `disown-frame`（实测安全：不踩 SDL2 线程断言、端口之后还能再开
  窗口；frame 自己收尾时因 frame-manager 已被置成 NIL，会跳过二次 disown）。
- **别用 `(clim:frame-exit frame)`**：对 `standard-application-frame` 它只是
  `(signal 'frame-exit)`，而这个 condition 只有 frame 自己的顶层循环接；在 REPL 线程里
  signal 等于什么都没做——frame 还是 `:ENABLED`，窗口留在屏幕上。
- **不要直接 `kill` / `job_kill` REPL 进程**：客户端被强杀时 mutter 的边框有可能不回收，
  留下**点关闭没反应**的僵尸窗口（边框窗口没有客户端可以接收关闭请求）。真遇到了：
  用 X 工具直接销毁死掉的客户区、取消映射边框（原来的
  `dev/repl/close-stray-windows.py` 已删）。
- 关掉的 frame 是 `:DISOWNED` 的**僵尸对象**，不要再复用，重开一个。

### 1.5 真实输入：先确认它到底到不到得了

- **创建 frame 的那个 process 必须就地运行它的命令循环**。CLIM 的 SDL2 后端要求
  「初始化 SDL2 的进程」＝「跑事件循环的进程」（`backends/sdl2/utilities.lisp`：
  SDL2 is expected to run in the main thread；`assert-sdl2-thread`）。`eikonal-init.lisp`
  的 `MAKE-EIKONAL-FRAME` 原来是「一个 process 创建、另一个 process 跑命令循环」，
  结果窗口画得很好、**真实键盘和鼠标事件一个都到不了**。也不能图省事搬到 REPL 的主
  线程：那样 SDL2 的事件循环挂在 REPL 上，REPL 一掉进调试器窗口就冻住（画面完全不动，
  很好认）。
- **合成事件分两层，别混**：
  * `clim:distribute-event`（`eikonal-tools.lisp` 的 `push-key`/`push-button`）把事件
    直接塞给某个 sheet，**绕过后端**——它能证明「这段代码收到事件会怎样」，证明不了
    「真实输入能不能到达」；
  * **XTEST**（`x-test-input.py`，服务器层合成）才是真人敲键/点击的等价物：SDL2 分辨
    不出真假。有窗口管理器时要用 `_NET_ACTIVE_WINDOW` 请 WM 激活窗口，
    `XSetInputFocus` 会被 WM 覆盖。
- **抓图要确认管线是活的**：`import -window` 抓的是窗口的当前内容，可僵尸窗口（客户端
  已死）会永远返回最后一帧——三张 md5 一样的图，说明抓到的是死的窗口，不是「输入没
  反应」。判据：让 app 重绘一次（合成 `push-key` 就够），图必须变。

### 2. 每个 bash 调用是一个独立沙箱

- 沙箱用 `bwrap --unshare-pid`：**在这里 `pgrep`/`pkill` 看不到别的 REPL 进程**。所以
  「用 pkill 收掉旧 REPL」是不成立的，窗口要按第 1 条关。
- `/tmp` 每次调用都是新的（`--tmpfs /tmp`），别把临时文件放那儿指望下次还在。

### 3. 在 frame 线程里画，在 frame 上下文里问

- **重绘要让它自己在事件线程里做**：往窗格送一个按键（`push-key`）。在别的线程里直接
  `redisplay-frame-pane`/画图，轻则快照是空屏，重则撞上 SDL2 后端的并发问题
  （`Unsafe concurrent operations on #<HASH-TABLE>` / Mirror Lock）。
- **改完布局要整帧重画**：`(clim:redisplay-frame-panes frame :force-p t)`。只重画某一个
  窗格不够——窗格的增删是在 LAYOUT 里做的手术，分界处各自那条 gutter 也要重画，画面才
  会真的分成几块。分区一开始"成功"了却看着还是一块，就是这个原因（加上别的线程画图
  会被丢掉）。
- **不要在 REPL 线程里 `INSERT-TEXT`**：它走 `EXECUTE-FRAME-COMMAND`，会把 redisplay
  拉到 REPL 线程。安全做法：直接 `(eikonal.text.editing:insert-item (eikonal.text.editing:point buffer) item)`
  改缓冲区，再 `push-key` 触发重绘。
- **换掉一个孩子时要保住它在父里的位置**：`SHEET-ADOPT-CHILD` 把新孩子放到孩子列表的
  **一端**（`SHEET-MULTIPLE-CHILD-MIXIN` 是 `PUSH`），而 frame 的 `:LAYOUTS`（`VERTICALLY`）
  是**按孩子顺序**摆的 ✗ —— 换方向分区时新造的外层 rack 于是排到最后 ✗，整块文本区被摆到
  info / minibuffer **下面**（实测 rel y=150 而不是 54，正好多 96 像素 ✗）。换完要用
  `REORDER-SHEETS` 把顺序摆回去 ✓（`WINDOWS.LISP` 的 `REPLACE-CHILD` 就是这么做的）。
- **命令体里的 frame 不一定是 `clim:*application-frame*`**：`execute-frame-command` 从没有
  frame 上下文的地方调用时，命令体拿到的那个变量可能是 **NIL**（症状：
  `PRESENT-WINDOW` 收到 NIL、`NO-APPLICABLE-METHOD`）。要操作哪个 frame 就显式传，
  或者从窗格问：`(clim:pane-frame pane)`。
- 只有 `INSERT-TEXT` / `ON-FRAME-RESULT` 里才有 frame 的动态上下文
  （`ESCLADOS-FRAME:*ESCLADOS-INSTANCE*`）。在 REPL 顶层直接调 `BUFFER-SUMMARY` 一类
  需要 `current-window` 的函数会报 `present-window NIL`。

### 4. 包名：那些缩写是「包内局部昵称」

`frame:` `base:` `utils:` `clim-base:` `tex:` 这些只在 `eikonal.editor.base`
（以及各扩展自己的包）里有效——它们是 `:local-nicknames`，**CL-USER 里没有**。
在 REPL / 脚本里要用真名：

| 缩写 | 真名 |
|---|---|
| `frame:` | `eikonal.esclados.frame` |
| `base:` | `eikonal.base` |
| `utils:` | `eikonal.esclados.utilities` |
| `clim-base:` | `eikonal.editor.base` |
| `tex:` | `eikonal.math.typesetting` |

反过来 `CLIM` 的符号在哪儿都能用。症状是读到一个就 `Package FRAME does not exist`
掉进调试器（而且**调试器会把后续送入的表达式也吃掉**，看起来像「卡住」）。

### 4.5 两个 `current-buffer`（名字撞车，藏过一个 bug）

| 写法 | 读的是 |
|---|---|
| `(current-buffer)` / `(current-buffer frame)` —— 原 `dev/repl/eikonal-tools.lisp` 里那个（已删），以及 `eikonal.editor.base` 包内那个（`base/with-current-cursor.lisp`） | **窗格上的视图**（`stream-default-view`）→ 一般就是「正在编辑的那个」✓ |
| `frame:current-buffer` —— `eikonal.esclados.frame:current-buffer`，**零参数** | 走 `present-buffer`。ESCLADOS 默认实现是 `(FIRST (BUFFERS FRAME))` = **视图表里第一个视图**的缓冲区 ✗ |

**零参数这一点要记住**：`(frame:current-buffer frame)` 报 `invalid number of arguments: 1`
（实测），而这个错会把 REPL 打进调试器。

前者对、后者错（错到 2026-09-25 才修），而测试里查的一直是前者 ——「空白视图/模式行的
高亮认错缓冲区」这个 bug 就住在两者的缝里。现在 `frame:present-buffer` 有方法按
**当前窗格上显示的那个**答（`buffer-switch.lisp`），但「当前缓冲区」这个词仍然有两个意思：
问的时候先明确要的是**窗格上那个**还是 `frame:buffers` 里那个。

### 5. 找窗格要按类型，不要按名字

`clim:find-pane-named` 是**符号同一性**匹配：窗格建的时候用的是建它那个包里的符号
（比如 frame 的 `status`），测试里写 `'status` 是 CL-USER 的同名符号，找不到。按类型在
sheet 树里找（`clim:map-over-sheets` + `typep`）；GUI 审计里的 `push-key` 就是这么
找窗格的（如 `dev/audits/check-window-switch.lisp`）。

### 6. 合成输入

- **按键**：`push-key`（GUI 审计脚本各自实现，如 `check-window-switch.lisp`）——送一个
  `key-press-event` 到窗格，
  这是让编辑器重画、也是测试按键绑定的正规路子。**推重绘必须用不会报错的键**：命令报错会
  中断这次重绘（其它窗格停在旧图），一开始用 C-b 当推手，光标在第 0 列时它报
  「beyond the beginning of the buffer」，结果标签栏一直显示旧内容、看起来像「点击没反应」。
  现在统一用 C-l（编辑器里没有绑定）。
- **指针**：`push-button`。四个前提，缺一个都不生效：
  1. 事件的 `:sheet` 要是**点击落到的那个窗格**（点聊天面板的思考框就要传对话区窗格，
     不是文本窗格）；
  2. `:pointer` 要是 **port 自己的 pointer 对象**（NIL / `0` 都会在 `POINTER-SHEET` 上炸）；
  3. 要先送一个 `pointer-motion`，CLIM 靠它决定「指针下现在是哪个 presentation」；
  4. **坐标的约定**：`PUSH-BUTTON` 的 `:x/:y` 会被 `INITIALIZE-INSTANCE :AFTER
     DEVICE-EVENT` 用**窗格的原生变换**反算一次（`sheet-x` = `untransform(
     native-transformation, x, y)`），所以想「按窗格坐标点」必须给 `native-p t`。
     不给的话它把你的窗格坐标当原生坐标，再减掉窗格在窗口里的原点 —— 坐标一旦不巧落在
     窗格外面，点击就丢 ✗。症状是「点了完全没反应」，而事件、命中测试、分发其实全是通的 ✗。
- **指针事件怎么到窗格的**（2026-09-24 重新核实，早先那条结论**作废**）：
  `DISTRIBUTE-EVENT` 会把指针事件投给指针下**最内层**的窗格
  （`COMPUTE-POINTER-EVENT-SHEET` 兜底命中测试，`SYNTHESIZE-BOUNDARY-EVENTS` 也按事件
  自己的坐标维护 `POINTER-SHEET`），`DISPATCH-EVENT-COPY` 顺便把坐标换算到那个窗格；
  窗格是 `STANDARD-SHEET-INPUT-MIXIN`，事件因此进**所有窗格共用**的那个队列，由命令
  循环里 minibuffer 的 `STREAM-INPUT-WAIT` 读出来并 `(HANDLE-EVENT (EVENT-SHEET EVENT))`
  ——`EVENT-SHEET` 已经是那个最内层窗格了。**所以任何窗格都能收到点击**，只要
  （a）它在布局里，（b）它自己处理 `pointer-button-press-event`。聊天面板的思考框就是
  这么做的（`chat.lisp`）。
- **早先那条「真鼠标点击进不了别的窗格」是错的** ✗：它写于 CLIM 修
  `DISTRIBUTE-EVENT` 之前——当时 `POINTER-SHEET` 是 NIL，方法末尾那句
  `(WHEN POINTER-SHEET …)` 把每个指针事件都丢掉了 ✗，而菜单栏走的是另一条路
  （frame manager 自己处理），所以看起来像「只有菜单栏能点」✗。
- **合成事件能测指针，但只测得了「事件到了窗格之后会怎样」**：它绕不过后端，也测不出
  真实输入能不能到达。要确认后者只能请人用真鼠标点（见第 7.4 条）。
- **顶部的浏览器式标签栏已去掉**（2026-10）：缓冲区名改由底部 info 那条 mode line 承担，
  切缓冲区走 `C-x b` / `C-M-N` / `C-M-W` / `C-x C-f` / `C-M-O`。
- **菜单栏也不在了**：2026-10-22 换成 AI 状态栏（`GUI.LISP` 的 `(:menu-bar nil)`）；
  2026-10-25 删掉 `buffer-switch.lisp` 里残留的 `buffers-table` / `buffer-menu` /
  `clear-menu` / `refresh-buffer-menu` 和 0.2 秒菜单初始化定时器，文件由 `tab-bar.lisp`
  改名为 `buffer-switch.lisp`。写探针时不要再找 `FRAME-MENU-BAR-PANE` 或调用
  `refresh-buffer-menu`。

### 7. 抓图

`snapshot-frame` 先试 `sheet-direct-mirror`，**它经常是 NIL**；这时退回用 X 抓窗口
（`import -window`），而且**必须套 `timeout`**，否则 `import` 会一直等下去把测试挂住。
`audits/` 里的像素断言不需要窗口：它们把公式/行直接画进 `eikonal.clim.raster-image` 的离屏画布。
PPM 是中间产物（一张 6MB），不入库；`snapshots/` 只留**文档真正引用**的 PNG
（目前只有根 README 的 `panel-real.png`）。一次性抓图直接丢 `/tmp`，别往仓库里堆。

**2026-09-25 补：活窗口这两个通道都不可信** ✗。要判断「画面变没变」（比如切缓冲区之后正文
有没有重画），实测 `mirror-image` 读出来的镜像里正文区**只有一条 2 像素宽的竖线**（文字
根本不在里面），而 `import -window` 抓下来的是**撕裂的半张图**。所以那条 bug 最后是靠
① 用户的眼睛、② 直接断言**绘制记录**（当时那三条：视图挂到窗格上时必须
`forget-painted-state`，否则重放会以为「屏幕上已经画过了」而一个像素都不画）定下来的。
详见 [history/2026-11-history-logs.tar.gz](../documentation/history/2026-11-history-logs.tar.gz) §8 2026-09-25。

### 7.4 测真实输入时，屏幕上只留**一个**窗口

两个实例同时开着（脚手架一个、官方启动一个 ✗）时，**只有官方启动的那个能收到真实键鼠**
✗ —— 脚手架实例的窗口拿不到 X 输入 ✗（它的键盘也不通 ✗，实测过 ✗）。请人测鼠标/键盘之前
先确认 `xwininfo -root -tree | grep '("sbcl" "sbcl")'` **只有一个** ✓，否则他点的很可能是
那个收不到输入的窗口 ✗，得出的结论就是错的 ✗（这一轮就踩了 ✗）。

### 7.5 REPL 通道（`dev/repl/`，2026-11-04 已删除）

原来的逐行 FIFO 通道（`repl-eval.sh` / `eikonal-repl-up.sh` / `eikonal-tools.lisp`）
已随 `dev/repl/` 删除；2026-11-19 起的新环路是「改完先 `./dev/repl.sh`，结构改动才
重启」（见 AGENTS.md 的开发环路）。这一节不再给操作步骤；两条仍然通用的
教训留在 git 历史里：

- 逐行 FIFO 会**静默截断**长表达式：reader 卡在半个 form 上，看起来像「REPL 没反应」。
  要跑长式子就写成文件再 `(load ...)`。
- 掉进 `ldb>` 时输入会被当成 LDB 命令；先 `quit` 回 REPL，别把探针喂进去。

### 8. 审计约定

- 每个审计是 `sbcl --non-interactive --load <脚本>`；**只加载、不开窗**；
- 结论打成 `@@@ 通过 <名字>` / `@@@ 失败 <名字>`，最后一行
  `@@@ 失败数 = N`（有的写 `@@@ 通过 N，失败数 = M`）；
- 原始输出存同名 `.log`（**它不进仓库**：`.gitignore` 第 12 行有 `*.log`，`dev/audits/` 下
  只有 `.lisp` 是跟踪的；`.log` 里出现的旧路径是历史记录，不用改）；
- 断言要能**真的失败**：加像素/度量断言时，先确认在旧行为下它会红（这一路上有三条
  断言因为「怎么写都过」被重写过）。

### 9. 隐性约定（20 条，Q1-B5）

这些以前只在作者脑子里，或者散在 `AGENTS.md` / `STYLE.md` / 各审计文件头里。一条一句
「不做会怎样」；新窗口照这个做，能少撞一半的墙。

| # | 约定 | 不做会怎样 |
|---|---|---|
| 1 | 新审计必须打 `@@@` 行，失败时非零退出 | `check-audit-contract` 直接红；更糟的是审计红了门禁还绿 |
| 2 | 新审计文件头写「回答什么问题、哪条断言曾在哪个 bug 上红过」 | 半年后没人知道这个审计在防什么，删也不敢删 |
| 3 | 跑门禁不要接 `\| tail`，后台跑 + `dev/gate-status.sh` 轮询 | 输出全被缓冲，几分钟的门禁看起来像卡死 |
| 4 | 同一工作区同一时间只跑一个门禁（flock） | 两个门禁互相盲等，谁也跑不完 |
| 5 | 多窗口并行构建时各自设 `EIKONAL_FASL_DIR` | 抢同一个 `_eikonal-fasl/`，fasl 互相覆盖 |
| 6 | 大文件只减不增：改完跑 `tools/check-file-size.py` | LF1 ratchet 失败；文件继续长，没人再敢拆 |
| 7 | 一个文件里的注释语言要统一（`check-style.py` 结构类现在计入退出码） | 结构类欠账回潮，`--tracked` 一夜变红 |
| 8 | 新增可安装包必须带 `eikonal-package.sexp` 和 `:api-version` | `check-doc-facts` / `package-index` 红，包也装不上 |
| 9 | `eikonal.api` 的共享面只增不删；单包私有面在 `internal`，不承诺 | 两个包共用一个 internal 时审计会红；真删导出先确认没有第二个使用者 |
| 10 | 新导出的符号必须进 `code/api/surface.lisp` 的分层表 | `check-api-surface` 红，而且导出面会悄悄变宽 |
| 11 | 加 `ignore-errors` 先想清楚能不能不吞：门禁的 per-file 棘轮只减不增 | `tools/check-error-swallowing.py` 红；真要吞就 `--write --allow-new` 并在提交信息写理由 |
| 12 | 改纯层（`eikonal.document` / `eikonal.typesetting`）先跑 `make test-fast` | 等到 `--full` 才发现，反馈从 2 秒变 7 分钟 |
| 13 | 承重提交在信息里写 `Invariant:` / `Verified:` 两行，按 `dev/review-invariants.md` 过一遍 | `make hooks` 装的 commit-msg 会当场拒绝；门禁里的 `check-commit-trailers` 只统计历史缺口（只告警） |
| 14 | 同名的宏与函数/泛型不能共存；`defvar`/`defparameter` 不能重复定义（`tools/check-name-collisions.py`） | 后加载的定义会覆盖先前的；2026-11-11 的 `platform-query` 事故与 `+package-manifest-name+` 重复 |
| 11 | 审计里的随机要用固定 seed，不用 `*random-state*` 默认态 | flake 无法复现，最后只能 skip —— 等于没写 |
| 12 | 时序/帧测试用 `wait-until` 轮询，不 sleep 固定时长 | 慢机器上偶发红，快机器上装死 |
| 13 | 离屏审计在 `check-all.sh` 里写 `env SDL_VIDEODRIVER=offscreen` | 无 DISPLAY 的机器上整个审计红，跟被测代码无关 |
| 14 | 写盘只走 `write-buffer-to-path`（临时文件 + rename） | 中途出错把旧文件截断（2026-10-31 真的写没过一个 208 字节的 `.eik`） |
| 15 | 打开着的 document 事务里不许撤销 | `document-undo` 直接报错：撤销会破坏正在记录的历史 |
| 16 | 在别的 document 事务开着时改派生文档，必须 `call-with-document-transaction-suspended` | 触发「事务不能跨 document 嵌套」，字留在输入框、屏幕没反应（2026-11-01） |
| 17 | 文档里的数字（审计数、API 版本、包版本）由 `tools/check-doc-facts.py` 校验，改代码顺手跑它 | 门禁红；或者数字悄悄过期，读到的人按错的数做判断 |
| 18 | 文档里的相对链接与 `./dev/...` / `make ...` 必须存在（`tools/check-doc-links.py`） | 新窗口照文档跑第一条命令就断在那里 |
| 19 | 提交只 `git add` 自己改的文件，禁止 `git add -A` | 把别人的半成品一起提交，回滚时牵连一片 |
| 20 | 修 bug 前先写一个能红的断言（审计断言或 `dev/audits/mutation-seeds.sexp` 的种子） | 回归没人拦，同一个坑踩第二次 |

---

## 二、怎么跑

### 启动（run.sh）

```sh
./run.sh                      # 开窗：一律源码（约 9–10s）；core 与 SDL frame 不安全
EIKONAL_RUN=0 ./run.sh        # 只构建/加载检查：core 新鲜时用 core（约 5s）
./run.sh --core               # 仅 headless 有意义；开窗会回退源码并提示
./run.sh --source             # 强制源码
./dev/startup-matrix.sh       # warm 矩阵；--cold 另测一次冷编译
```

`--core` 的预检是 0.2s 的 `sbcl --core ... image-status`：core 能恢复、git 内容一致、
`../eikonal.clim` 不比 core 新，才真正用它。`EIKONAL_CORE=0` 关 core；
`EIKONAL_CORE=/path` 换路径。**改了 `code/` 或 clim 后要重跑
`sbcl --non-interactive --load dev/make-core.lisp`**，否则会回退源码。冷启动的
1m30 是重新编译 fasl 的一次性成本，core 也要先编译才能 dump；它不是 warm 常态。

### 审计（不开窗，几十秒到一两分钟）

```sh
cd dev/audits
for f in check-rich-text-framework check-rich-text \
         check-decoration-editing check-soft-wrap check-variable-text-layout \
         check-cursor check-rich-text-objects \
         check-chat check-file-io; do
  printf '%-30s ' "$f"
  sbcl --non-interactive --load $f.lisp > $f.log 2>&1
  grep -E '^@@@ (失败数|通过 [0-9]+，)' $f.log | tail -1
done
```

### 分组审计（Cut 3b，`--full` 默认）

```sh
./dev/check-all.sh --full                       # 全量，能进组的进组（默认）
./dev/check-all.sh --full --no-grouped          # 全量，一审计一进程（排查污染用）
./dev/check-all.sh --grouped --only 'document-*' # 只跑选中集合（组员全选中才成组）
```

`dev/grouped-audits.lisp` 在一个镜像里顺序 load 组内审计，省掉每个审计一次的
SBCL 启动与 quickload；`dev/audits/groups.sexp` 是**人工策展**的成员表
（`dev/grouped-audits.py` 供 shell 读取）。2026-11-13：5 组 50 个审计
（document-core 14、typesetting 4、chat-model 6、eval-core 10、
editor-core 16，含 `check-lisp-mode`），每组都用 `--no-grouped` 对拍过，
逐项 checks 一致、0 失败。

2026-11-13 起 `dev/bootstrap.lisp` 幂等：第一次 load 走
`dev/bootstrap-body.lisp`，之后同一镜像里的审计脚本再 load 只做 no-op。分组
runner 只付费一次 bootstrap；`editor-core` 16 个审计实测 **1m50s**（热 fasl，
0 失败），此前每个审计各自 bootstrap 约 80s。全量 127/127、14m53s 的旧数字是
幂等 bootstrap 之前的数据，不再代表当前门禁。

进组条件：只依赖同一个基座系统、不断言「某系统没有加载」、不需要窗口或特殊
环境变量。带窗口（SDL/CLIM）的审计不进组——一次 teardown 崩溃会带走整组。

### 并行审计（`--jobs`，默认 min(nproc,8)）

组之间也并行（每组仍是独立镜像）；组外单审计用同一个 worker 池并发：

```sh
./dev/check-all.sh --full --jobs 8    # 默认（min(nproc,8)）
./dev/check-all.sh --full --jobs 1    # 退回串行（排查并发问题）
```

- 每个 worker 有自己的 `EIKONAL_STATE_DIR`，审计之间不共享落盘状态；
- 并行前先预热审计会用到的包（`eikonal.api` / `chat.harness` / markdown /
  eikon / image / link / math / pdf / smex）的 fasl，避免多个 worker 同时编译
  同一个系统、输的一方 load 到半成品（`COMMAND-ALREADY-PRESENT`）；
- 串行名单：`self-hosting`、`runtime-recovery`、`perf-budget`、`layout-perf`、
  `file-io`、`text-mode`、`package-runtime`、`runtime-registry`、`agent-eval`、
  `platform-self`。跑到它们时先排干队列：`self-hosting` 会重编译 fasl，perf
  审计怕 CPU 争抢；
- 退出码失败仍重跑一次；第一次的输出留在
  `dev/audits/_failure-<name>.first.log`，重跑成功也不丢现场。

2026-11-10 实测：`--full`（8 路）**127/127 CHECK-ALL-OK**，
21:52:58→21:59:23（**6m25s**，热缓存，0 次重跑；另一次 8 路 6m19s）；4 路 6m57s；分组串行基线 14m53s。

组内审计的 `sb-ext:exit` / `uiop:quit` 在 runner 里被换成组内 throw；某个成员
失败只结束它自己。组进程崩掉时，没有留下 `@@@ GROUP-RESULT` 的成员按失败记，
不会静默漏审计。新增组：在 `groups.sexp` 加 `:name` / `:audits`，先手工跑一遍
确认逐项数字与单独跑一致。

---

## 三、audits/ — 审计清单

每个脚本的文件头写明它回答的问题与断言数；全量列表就是 `ls audits/check-*`
（数量以它为准）。分组、是否进门禁、最近验证日期见
[`audits/README.md`](audits/README.md)。`--full` 跑全部门禁审计（以 `--list` 为准）；
（数字由 `python3 tools/check-doc-facts.py` 校验，改完审计顺手跑它。）
`audits/audit-support.lisp` 是共用的 `check` 与汇总，`audits/audit-gui.lisp` 是
GUI 审计共用的 `wait-until`，`audits/audit-tools.lisp` 负责命令表按键 dump。
跑单个：`sbcl --non-interactive --load check-undo.lisp`。

## 四、tools/ — 生成与探针

生成符号表要一份 TeXmacs 源码：`--mogan /path/to/TeXmacs` 或 `MOGAN_SOURCE=...`；
它不入库。

- `generate-symbols.py` → `../eikonal.math/symbols.lisp`：名字 → 原子类/字体/码位。
  数据来自 TeX Live 的 `fontmath.ltx`、`unicode-math-table.tex`，以及墨干（Mogan）源码里的
  TeXmacs 编码表（主表 + 别名表）。函数名（`sin`/`lim`…）也按 TeXmacs 的
  `Unary-operator-textual-symbol` / `Binary-operator-symbol` / `N-ary-operator-symbol`
  分类生成。
- `generate-cm-metrics.py` → `../eikonal.math/cm-metrics.lisp`：真 TFM
  （`tftopl` 读 cmr/cmmi/cmsy/cmex 的 10/7/5pt）里全部字形的度量，外加两张「引擎按什么
  **挑**字符」的表：`*cm-larger-variants*`（`NEXTLARGER` 链 —— 同一个定界符的各个尺寸）
  与 `*cm-extensible*`（可扩展定界符由哪几块拼）。引擎自带的字体表只覆盖它测试用到的
  字形（cmsy10 只有 0–18、49、112、126），`≤`(20)、`→`(33)、`∈`(50) 取不到度量就是
  **空盒**——符号会静默消失；变体链也只手写了圆括号 `0→16→18`，别的括号因此长不高。
  **读 `tftopl` 的坑**：它的 `O` 是八进制，`NEXTLARGER O 150` 是十进制 104。
- `generate-symbols-unicode.py` → `../eikonal.math/symbols-unicode.lisp`：CM 没有
  字形、但显示字体画得出来的符号（DejaVu Serif 与 FreeSerif 两张 cmap 都读；FreeSerif
  由 CLIM 以可选家族 `:free-serif` 提供）。同一个脚本还量出「自带尺寸」字形
  （定界符/根号/大运算符等 48 个码位）的**墨迹盒**，`formula.lisp` 用它把字形映射到
  TeX 度量盒。
- `../eikonal.math/typesetting/tools/gen-glyph-paths.py` → `../eikonal.math/typesetting/glyph-paths.lisp`：从
  本机的 `latinmodern-math.otf` 抽出「没有 Unicode 码位」的轮廓（MATH 表的各档尺寸 +
  可扩展件的拼块），`formula.lisp` 用它把**定界符**画成 CM 自己的设计（`M L H V C Z`
  的绝对路径，采样展平后交给 `draw-polygon*`）。`BASES` 决定抽哪些基码 ——
  漏一个定界符，那一档括号就只能拿文字字体凑。
- `bench-chat-layout.lisp`：长会话聊天布局基准（首帧 / 二次重画 / 追加一条），
  `EIKONAL_BENCH_MESSAGES` 改消息数；不是审计，不进 `make check`。
- `run-typesetting-tests.lisp`：跑 `typesetting` 自己的测试（改引擎时的回归；项数以输出为准）。
- `probe-objects.lisp`：对象 API 的冒烟探针。
- `repro-flaky.sh`：反复跑指定审计（默认 `chat-document` + `document-unification`），
  记失败率；失败日志留档到 `dev/audits/_flaky/`（已 gitignore）。Q2-B3 的判据是
  `repro-flaky.sh -n 10 -j 4` 零重跑；别用它跑全量（十分钟以上）。
- `nightly-gate.py`：夜间跑一次 `--full`，`gate-report` 按日期存到 `dev/reports/`，
  红了自动写 `<date>.note.md`；`--status` 看连续绿天数（Q2-B4 判据 7 天）。
  `install-nightly.sh` 把它交给 systemd user timer 或 crontab（默认 03:30）。
- 字形/字体渲染用 `dev/audits/check-glyph-dump.lisp`。
