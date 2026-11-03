# dev — 调试与审计用的外围工具

把 Second Climacs（climacs-2）在本地 CLIM fork 上跑起来时用的审计脚本、探针、演示
和常驻 REPL 的调试通道。它们**不是编辑器源码**（编辑器在 `../code/`），但和它一起
版本控制，因为它们记录了「怎么验证」和「怎么踩坑」，是这套东西能继续改下去的前提。

```
audits/          自动审计：只加载、不开窗，结论打成 @@@ 行，配同名 .log
tools/           一次性工具：生成符号表/度量、跑引擎自己的测试、把公式画成图
repl/            常驻 SBCL REPL + 窗口：演示、多窗口/标签测试、诊断探针
snapshots/       真实窗口的截图（PPM 是中间产物，不入库，见 .gitignore）
self-dev/        人机结对自修改：一进程一回合 + 门禁 + 失败回滚（见 self-dev/README.md）
eval/            评测：tier-b 自省问答
README.md        这份文件：目录、**约定与坑**、怎么跑
```

审计和演示都自己做 ASDF 输出重定向（fasl 进本 checkout 的 `_eikonal-fasl/`），
不会写 `~/.cache/common-lisp`。

多个窗口并行构建时，各自指定独立的缓存目录，避免抢 `_eikonal-fasl/`：

```sh
EIKONAL_FASL_DIR=/tmp/eikonal-fasl-T3 make check
EIKONAL_FASL_DIR=/tmp/eikonal-fasl-T3 EIKONAL_RUN=0 ./run.sh
```

`EIKONAL_FASL_DIR` 非空时同时作为 ASDF 输出目录与 `user-cache` 根；不设时仍用
`_eikonal-fasl/`。

门禁有三个 scope，按需选择：

```sh
make check                      # style + eikonal 闭包：结构（15 项）+ 无窗构建
make audit                      # 另跑全部 headless 审计（数量见 --list 末行）
make workspace                  # 另跑 harness 全量伞（跨仓集成）
```

等价的脚本入口是 `./dev/check-all.sh`、`--full`、`--workspace`。

小改动不必跑全量：`./dev/check-all.sh --only 'chat-*,layout-*'` 只跑匹配的审计
（自动带 `--full`），`./dev/check-all.sh --list` 先列出审计名。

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
  `python3 repl/close-stray-windows.py --close`（直接用 X：销毁死掉的客户区、
  取消映射边框）。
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
  拉到 REPL 线程。安全做法：直接 `cluffer:insert-item` 改缓冲区，再 `push-key` 触发重绘。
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
- `BASE:BUFFER` 的参数是 **analyzer**，不是 view。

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
| `(current-buffer)` / `(current-buffer frame)` —— `repl/eikonal-tools.lisp` 里那个，以及 `eikonal.editor.base` 包内那个（`base/with-current-cursor.lisp`） | **窗格上的视图**（`stream-default-view`）→ 一般就是「正在编辑的那个」✓ |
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
sheet 树里找（`clim:map-over-sheets` + `typep`），见 `repl/eikonal-tools.lisp` 的
`find-text-pane`。

### 6. 合成输入

- **按键**：`push-key`（`repl/eikonal-tools.lisp`）——送一个 `key-press-event` 到窗格，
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
PPM 是中间产物（一张 6MB），只把 PNG 留在 `snapshots/`。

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

### 7.5 REPL 通道是**逐行**的，长的表达式会被截断

`repl-eval.sh` 做的是 `cat <file> >> _eikonal-repl.fifo` ✓（外加括号配平检查 ✓）。所以：

- **长表达式不要直接 `printf` 进 FIFO** ✗ —— 会被**静默截断** ✗（reader 卡在一个没读完的
  form 上 ✗，看起来像「REPL 没反应」✗）。实测过一次：1.5KB 的表达式整段没执行 ✗、
  也没有报错 ✗。
- **测试写成文件** ✓（`repl-eval.sh test-xxx.lisp` ✓），需要时再 `(load "…")` ✓。
- 判断 REPL 还活着：送一条 `(format t "~&@@@ALIVE~%")` ✓ 看输出文件有没有长 ✓。
- **新起的 REPL 要先把 `eikonal-tools.lisp` 装上** ✓（`ON-FRAME-RESULT` / `PUSH-KEY` 都在那里 ✗）。忘了的话症状是 `ON-FRAME-RESULT is undefined` ✗。
- **调试器的 restart 编号因错误而异** ✗：同一个 `0` 在一种错误下是 `CONTINUE`、在另一种下
  是 `ABORT` ✓ —— 先看提示符上方的 restart 列表再送数字 ✓。还有可能掉进**底层调试器**：
  提示符是 `ldb>` ✓，那时送进去的 Lisp 表达式会被当成 LDB 命令、一个个回
  `unknown command: ...` ✗，看起来像「REPL 卡死」✗（这一轮就被吃掉了好几次探针 ✗）。
  在 `ldb>` 里要 `quit`（再确认 `y`）才能退出 ✓；实在乱了就重开一个（`eikonal-repl-up.sh`
  会 `rm -f` 掉旧的 fifo 和 out ✓，**并且要免沙箱跑** ✗ —— 否则写 fasl 会被拦 ✗）。

### 8. 审计约定

- 每个审计是 `sbcl --non-interactive --load <脚本>`；**只加载、不开窗**；
- 结论打成 `@@@ 通过 <名字>` / `@@@ 失败 <名字>`，最后一行
  `@@@ 失败数 = N`（有的写 `@@@ 通过 N，失败数 = M`）；
- 原始输出存同名 `.log`（**它不进仓库**：`.gitignore` 第 12 行有 `*.log`，`dev/audits/` 下
  只有 `.lisp` 是跟踪的；`.log` 里出现的旧路径是历史记录，不用改）；
- 断言要能**真的失败**：加像素/度量断言时，先确认在旧行为下它会红（这一路上有三条
  断言因为「怎么写都过」被重写过）。

---

## 二、怎么跑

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

### 真实窗口（常驻 REPL）

```sh
cd dev/repl
./eikonal-repl-up.sh                       # 后台起一个常驻 SBCL（首次会编译）
./repl-eval.sh eikonal-tools.lisp          # 装上调试工具
./repl-eval.sh demo-objects.lisp           # 演示：对象文档（公式 + 富文本 + 文本）
./repl-eval.sh demo-formulas.lisp          # 演示：55 行十节 —— 数字/算术关系/上下标根号/十个重音/
                                           #       每种括号套矩阵/大运算符（上下限叠放 vs 在右边）/
                                           #       矩阵与方程组/函数名与 lim/希腊字母与符号表/真式子
                                           #       （看一眼用：括号要包住矩阵、大根号要细、lim 里有箭头）
./repl-eval.sh test-multi-window.lisp      # 多窗口：两个 frame、互不干扰、逐个关闭
./repl-eval.sh test-split-layout.lisp      # 分区：分/合的落点，含上下分与混合场景（18/18）
./repl-eval.sh test-modes.lisp             # 模式：命令表/编辑器变量/视图工厂、切模式换视图、隔离（66/66）
./repl-eval.sh probe-split.lisp            # 分区：左右分/上下分/收成一块各块的落点
./repl-eval.sh probe-split-tree.lisp       # 分区前后整棵 sheet 树（类型 + rel/native 坐标）
./repl-eval.sh probe-scroll.lisp           # 滚动：可视行范围与重放行集在顶部/滚后/回顶三态一致
./repl-eval.sh probe-region-repaint.lisp   # 小区域 repaint 只重画与该区域相交的那几行（数 DRAWL-LINE）
./repl-eval.sh probe-scroll-blit.lisp      # 滚动搬运：连滚两方向不白屏 + 一次滚动只画窄条 + 与整画同画面
./repl-eval.sh probe-threads.lisp          # 别的线程里报错时，打断它拿 backtrace
# 聊天面板那条路**不走常驻 REPL**（它自己开窗口、测完自己退出）：
#   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load probe-chat-transcript-pane.lisp
#       唯一的聊天窗格（document 视图）：焦点、方向键、C-SPC / Shift+方向键、鼠标点击、
#       C-c C-w、C-x h、Tab 翻折叠、Escape、C-c C-u/n/e 翻页、C-x e 窄面板不溢出（21 项）。
#   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load probe-question-box.lisp
#       问人选择框：document 视图底部画出题目与全部选项（抓图 snapshots/chat-question-box.ppm）。
#   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load probe-running-status.lisp
#       运行状态行：蓝色鲸鱼 + 「深度求索中，用时 N 秒」（3 项）。
#   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load probe-status-stats.lisp
#       回合结束统计行：步数 / 速度 / token / 缓存命中 / 上下文 / 结束时间（2 项）。
#   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load probe-chat-whale.lisp
#       状态行鲸鱼逐帧（9 项）。
# 看图： python3 repl/ppm-tools.py convert <x.ppm> <x.png>
# 关窗： echo '(stop-eikonal)' | ./repl-send.sh _eikonal-repl.fifo _eikonal-repl.out
#       echo '(uiop:quit)'  | ./repl-send.sh _eikonal-repl.fifo _eikonal-repl.out
```

---

## 三、audits/ — 审计清单

每个脚本的文件头写明它回答的问题与断言数；全量列表就是 `ls audits/check-*.lisp`
（当前 83 个）。分组、是否进门禁、最近验证日期见
[`audits/README.md`](audits/README.md)。`--full` 跑全部 80 个；
`audits/audit-support.lisp` 是共用的 `check` 与汇总，`audits/audit-tools.lisp` 负责
命令表按键 dump。跑单个：`sbcl --non-interactive --load check-undo.lisp`。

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
- `probe-objects.lisp` / `probe-render.lisp`：对象 API 的冒烟探针、把公式放大画成 PPM。
