# dev — 调试与审计用的外围工具

把 Second Climacs（climacs-2）在本地 McCLIM fork 上跑起来时用的审计脚本、探针、演示
和常驻 REPL 的调试通道。它们**不是编辑器源码**（编辑器在 `../code/`），但和它一起
版本控制，因为它们记录了「怎么验证」和「怎么踩坑」，是这套东西能继续改下去的前提。

```
audits/          自动审计：只加载、不开窗，结论打成 @@@ 行，配同名 .log
tools/           一次性工具：生成符号表/度量、跑引擎自己的测试、把公式画成图
repl/            常驻 SBCL REPL + 窗口：演示、多窗口/标签测试、诊断探针
snapshots/       真实窗口的截图（PPM 是中间产物，不入库，见 .gitignore）
README.md        这份文件：目录、**约定与坑**、怎么跑
```

审计和演示都自己做 ASDF 输出重定向（fasl 进本 checkout 的 `_eikonal-fasl/`），
不会写 `~/.cache/common-lisp`。

---

## 一、约定与坑

这些都是真踩过的，按「违反后会看到什么症状」排。

### 1. 窗口的生命周期

- **关窗口走 `(stop-climacs)`，然后 `(uiop:quit)`**。`stop-climacs` 往顶层 sheet 送
  `clim:window-manager-delete-event`，等于用户点了关闭按钮，frame 在自己的线程里
  `signal frame-exit`、disown、销毁窗口。
- **这条路成立的条件**（2026-09-24 查过）：一个 frame 的**所有 pane 共用同一个事件队列**
  （`frame-managers.lisp`：顶层 sheet 的队列以 `:%event-queue` 传给每个 pane），而把这个
  队列读出来并调 `handle-event` 的**只有命令循环**里 minibuffer 的 `stream-input-wait`
  （`toolkits/clim/extended-input/stream-input.lisp`；backtrace 已验证那条链是
  `handle-event ← stream-input-wait ← read-gesture ← process-gestures-or-command ← …`）。
  也就是说**只有命令循环正停在那处等输入时**，关窗事件才会被处理。循环不在那里（正跑着
  命令、卡在某个嵌套输入里、SDL 那侧的同步镜像拆除挂住）时，事件永远躺在队列里：frame
  停在 `:ENABLED`、窗口关不掉，**重复送事件也没用**。为此 `stop-climacs` 等 5 秒后会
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

- **创建 frame 的那个 process 必须就地运行它的命令循环**。McCLIM 的 SDL2 后端要求
  「初始化 SDL2 的进程」＝「跑事件循环的进程」（`backends/sdl2/utilities.lisp`：
  SDL2 is expected to run in the main thread；`assert-sdl2-thread`）。`climacs-init.lisp`
  的 `MAKE-CLIMACS-FRAME` 原来是「一个 process 创建、另一个 process 跑命令循环」，
  结果窗口画得很好、**真实键盘和鼠标事件一个都到不了**。也不能图省事搬到 REPL 的主
  线程：那样 SDL2 的事件循环挂在 REPL 上，REPL 一掉进调试器窗口就冻住（画面完全不动，
  很好认）。
- **合成事件分两层，别混**：
  * `clim:distribute-event`（`climacs-tools.lisp` 的 `push-key`/`push-button`）把事件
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

`frame:` `base:` `utils:` `clim-base:` `tex:` 这些只在 `eikonal.clim.base`
（以及各扩展自己的包）里有效——它们是 `:local-nicknames`，**CL-USER 里没有**。
在 REPL / 脚本里要用真名：

| 缩写 | 真名 |
|---|---|
| `frame:` | `eikonal.esclados.frame` |
| `base:` | `eikonal.base` |
| `utils:` | `eikonal.esclados.utilities` |
| `clim-base:` | `eikonal.clim.base` |
| `tex:` | `eikonal.typesetting` |

反过来 `CLIM` 的符号在哪儿都能用。症状是读到一个就 `Package FRAME does not exist`
掉进调试器（而且**调试器会把后续送入的表达式也吃掉**，看起来像「卡住」）。

### 4.5 两个 `current-buffer`（名字撞车，藏过一个 bug）

| 写法 | 读的是 |
|---|---|
| `(current-buffer)` / `(current-buffer frame)` —— `repl/climacs-tools.lisp` 里那个，以及 `eikonal.clim.base` 包内那个（`base/with-current-cursor.lisp`） | **窗格上的视图**（`stream-default-view`）→ 一般就是「正在编辑的那个」✓ |
| `frame:current-buffer` —— `eikonal.esclados.frame:current-buffer`，**零参数** | 走 `present-buffer`。ESCLADOS 默认实现是 `(FIRST (BUFFERS FRAME))` = **视图表里第一个视图**的缓冲区 ✗ |

**零参数这一点要记住**：`(frame:current-buffer frame)` 报 `invalid number of arguments: 1`
（实测），而这个错会把 REPL 打进调试器。

前者对、后者错（错到 2026-09-25 才修），而测试里查的一直是前者 ——「白标签/模式行的
高亮认错缓冲区」这个 bug 就住在两者的缝里。现在 `frame:present-buffer` 有方法按
**当前窗格上显示的那个**答（`tab-bar.lisp`），但「当前缓冲区」这个词仍然有两个意思：
问的时候先明确要的是**窗格上那个**还是**标签表里那个**。

### 5. 找窗格要按类型，不要按名字

`clim:find-pane-named` 是**符号同一性**匹配：窗格建的时候用的是建它那个包里的符号
（比如 frame 的 `status`），测试里写 `'status` 是 CL-USER 的同名符号，找不到。按类型在
sheet 树里找（`clim:map-over-sheets` + `typep`），见 `repl/climacs-tools.lisp` 的
`find-text-pane`。

### 6. 合成输入

- **按键**：`push-key`（`repl/climacs-tools.lisp`）——送一个 `key-press-event` 到窗格，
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
- **早先那条「真鼠标点击进不了别的窗格」是错的** ✗：它写于 McCLIM 修
  `DISTRIBUTE-EVENT` 之前——当时 `POINTER-SHEET` 是 NIL，方法末尾那句
  `(WHEN POINTER-SHEET …)` 把每个指针事件都丢掉了 ✗，而菜单栏走的是另一条路
  （frame manager 自己处理），所以看起来像「只有菜单栏能点」✗。
- **合成事件能测指针，但只测得了「事件到了窗格之后会怎样」**：它绕不过后端，也测不出
  真实输入能不能到达。要确认后者只能请人用真鼠标点（见第 7.4 条）。
- **顶部的浏览器式标签栏已去掉**（2026-10）：缓冲区名改由底部 info 那条 mode line 承担，
  切缓冲区走 `C-x b` / `C-M-N` / `C-M-W` / `C-x C-f` / `C-M-O`。
  **但「菜单栏已去掉」这句话目前不成立** ⚠：2026-10-07 只删掉了 frame 的
  `(:menu-bar buffer-menu)` 一项，而 `DEFINE-APPLICATION-FRAME` 里 `:menu-bar` 的默认值
  是 **T**，McCLIM 于是照默认又造了一条 HMENU-PANE —— 实测顶部有一条 **1600×29** 的菜单
  栏，`refresh-buffer-menu` 把「Buffers」那一套填进去（8 条），`FRAME-MENU-BAR-PANE`
  因此拿得到窗格（不会「找不到就跳过」）。它还让文本区在第一次命令之后往下让 29 像素
  （`test-split-layout.lisp` 的基线差异就是它）。真正去掉要给 `(:menu-bar nil)`；实测那样
  左右分会两块完全重叠（布局引擎重画时又摆了一遍分组），要连布局一起处理，还没做。
  标签列表曾经同时做成「Buffers」**子菜单**（`:action` 项闭包住 buffer 和 frame，因为
  菜单项不能带命令参数），那张菜单表仍由 `refresh-buffer-menu` 填着（见 `tab-bar.lisp`）。
  刷新菜单要**整表清空再铺** ✓，不能只删「当前缓冲区」那些名字 ✗ —— 那样关掉的缓冲区
  名字会永远留在菜单里 ✗（实测子菜单里积着 `*scratch*` / `three` / `two` ✗）。

### 7. 抓图

`snapshot-frame` 先试 `sheet-direct-mirror`，**它经常是 NIL**；这时退回用 X 抓窗口
（`import -window`），而且**必须套 `timeout`**，否则 `import` 会一直等下去把测试挂住。
`audits/` 里的像素断言不需要窗口：它们把公式/行直接画进 `mcclim-raster-image` 的离屏画布。
PPM 是中间产物（一张 6MB），只把 PNG 留在 `snapshots/`。

**2026-09-25 补：活窗口这两个通道都不可信** ✗。要判断「画面变没变」（比如切缓冲区之后正文
有没有重画），实测 `mirror-image` 读出来的镜像里正文区**只有一条 2 像素宽的竖线**（文字
根本不在里面），而 `import -window` 抓下来的是**撕裂的半张图**。所以那条 bug 最后是靠
① 用户的眼睛、② 直接断言**绘制记录**（当时那三条：视图挂到窗格上时必须
`forget-painted-state`，否则重放会以为「屏幕上已经画过了」而一个像素都不画）定下来的。
详见 `local-progress.md` §8 2026-09-25。

### 7.4 测真实输入时，屏幕上只留**一个**窗口

两个实例同时开着（脚手架一个、官方启动一个 ✗）时，**只有官方启动的那个能收到真实键鼠**
✗ —— 脚手架实例的窗口拿不到 X 输入 ✗（它的键盘也不通 ✗，实测过 ✗）。请人测鼠标/键盘之前
先确认 `xwininfo -root -tree | grep '("sbcl" "sbcl")'` **只有一个** ✓，否则他点的很可能是
那个收不到输入的窗口 ✗，得出的结论就是错的 ✗（这一轮就踩了 ✗）。

### 7.5 REPL 通道是**逐行**的，长的表达式会被截断

`repl-eval.sh` 做的是 `cat <file> >> _climacs-repl.fifo` ✓（外加括号配平检查 ✓）。所以：

- **长表达式不要直接 `printf` 进 FIFO** ✗ —— 会被**静默截断** ✗（reader 卡在一个没读完的
  form 上 ✗，看起来像「REPL 没反应」✗）。实测过一次：1.5KB 的表达式整段没执行 ✗、
  也没有报错 ✗。
- **测试写成文件** ✓（`repl-eval.sh test-xxx.lisp` ✓），需要时再 `(load "…")` ✓。
- 菜单栏的窗格类（`HMENU-PANE`、`MENU-BUTTON-LEAF-PANE`）在 **`CLIM-INTERNALS`** 里 ✗，
  `CLIM` 包**没有导出** ✗ —— 写测试时要用 `clim-internals::hmenu-pane` ✓（写成
  `clim:hmenu-pane` 会让 reader 直接报错 ✗、把 REPL 打进调试器 ✗）。
- 判断 REPL 还活着：送一条 `(format t "~&@@@ALIVE~%")` ✓ 看输出文件有没有长 ✓。
- **新起的 REPL 要先把 `climacs-tools.lisp` 装上** ✓（`ON-FRAME-RESULT` / `PUSH-KEY` /
  `FIND-TAB-BAR` 都在那里 ✗）。忘了的话症状是 `ON-FRAME-RESULT is undefined` ✗。
- **调试器的 restart 编号因错误而异** ✗：同一个 `0` 在一种错误下是 `CONTINUE`、在另一种下
  是 `ABORT` ✓ —— 先看提示符上方的 restart 列表再送数字 ✓。还有可能掉进**底层调试器**：
  提示符是 `ldb>` ✓，那时送进去的 Lisp 表达式会被当成 LDB 命令、一个个回
  `unknown command: ...` ✗，看起来像「REPL 卡死」✗（这一轮就被吃掉了好几次探针 ✗）。
  在 `ldb>` 里要 `quit`（再确认 `y`）才能退出 ✓；实在乱了就重开一个（`climacs-repl-up.sh`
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
for f in check-formula-inline check-rich-text-framework check-rich-text \
         check-decoration-editing check-soft-wrap check-variable-text-layout \
         check-cursor \
         check-math-objects check-math-forms check-rich-text-objects \
         check-chat check-file-io; do
  printf '%-30s ' "$f"
  sbcl --non-interactive --load $f.lisp > $f.log 2>&1
  grep -E '^@@@ (失败数|通过 [0-9]+，)' $f.log | tail -1
done
```

### 真实窗口（常驻 REPL）

```sh
cd dev/repl
./climacs-repl-up.sh                       # 后台起一个常驻 SBCL（首次会编译）
./repl-eval.sh climacs-tools.lisp          # 装上调试工具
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
# 聊天面板那条路**不走常驻 REPL**（它自己开窗口、测完自己退出，走 REPL 会把 REPL 杀掉）：
#   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load probe-chat-icons.lisp   # 图标样张：九条工具行（每档一行）+ 一条思考真画在面板上，留一张 PPM 给人看（像不像最终要眼睛判）
#   sbcl --non-interactive --load probe-chat-panel.lisp    # 面板布局/跟着标签页/输入行/开路径/存盘/汉字/正式回答与中间叙述都整段铺开、**中间叙述不折也不进折叠框**、过程噪音（思考/工具结果）折、过程行的**画上去的**图标（照 dsh web 的线稿）+标题+一句总结、**折叠行不画边框也不画箭头**、过程串的**行级展开**（点整串展开、点某条成员只翻那一条）、**你发的那条靠右画、发送时间只写 `HH:MM` 跟在正文下面（不写「你」）、整块浅蓝填充、无边框**（靠右与时间按输出记录矩形量右沿与 y、填充另按镜像数像素，填充是另画的、不在文本记录树里）、**折叠行与助手正文（中间叙述/正式回答）之间空一行**（按矩形量那道缝 ≥ 半个行高，且只补折叠→正文这一侧）、**对话显示区域四边各留一档（左右 16、右边再加墨余量 8；上下也 16）**（按记录矩形量最左 x1 就在边距上、**可见的**最右 x2 不顶窗格右沿；第 15 节真塞带行内代码/链接的长正式回答，断言多段 run 的墨不探出可见边距）、助手写的正文（正式回答与中间叙述）都不带 `dsh：` 前缀、开新对话/C-c C-c 打断命令（**138 项全过**）
#   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load probe-chat-transcript-cursor.lisp  # **输出面板上的光标**：点面板 / C-c C-p / 输入框里 Shift-Tab 把焦点交过去（命令表换成 CHAT-TRANSCRIPT-TABLE、输入框光标灭、面板里数到深蓝**方块**且落在正文的字上、方块宽 = 字宽、块里的字反白）、↑/↓ 按行移动、←/→ 行内按字移动、点行中间落在点中的字上、Tab 撞折叠框展开 / 再按收回、Escape 回输入框；每走一步之后量像素，确认**旧方块没有残留**（35 项）
#   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load probe-chat-cursor-speed.lisp  # **面板光标的速度**：160 条回答的会话里，整段重放一次 ~36ms，而走一步只 ~3ms（阈值 < 30ms）；顺带断言命令循环不会再自动整段重放（5 项）
#   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load probe-chat-input-height.lisp  # **输入框高度不随窗口拉伸**：窗口 1800 / 900 高来回拉伸，卡片始终 126、输入区始终 108，多出/少掉的高度全算在对话区上（12 项）
#   sbcl --non-interactive --load probe-question-box.lisp  # 模型问人时那个选择框：真画出来、框顶上就是问题本身、↑/↓ 挪高亮、回车交答案；走真 ANSWER-USER-QUESTIONS 时等人记号立/放（14 项；不用模型/网络）
#   sbcl --non-interactive --load probe-question-choice-redraw.lisp  # 选择框 ↑/↓ 只局部重画那条记录、不整段重放对话面板（17 项）
#   sbcl --non-interactive --load probe-live-reasoning.lisp          # 实时思考行：**不画框、只占一行**（「⚛ 思考（实时） · 最新那一行」，标题与内容同一行、记录树里没有边框记录）、刷新 0 次整段重放、槽清空后收掉；回合跑着时过程各占一行（先不并串；行上是本机预览一句总结）、收尾才并成一条；那口钟自己驱动（16 项）
#   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load probe-panel-look.lisp  # 面板的默认状态标准像 + 上下留白回归：页区上/下各 16、页区从 y=16 到「窗格高 − 16」、第一项不裁、最上面 8 行白底、空输入框有灰色占位提示「发消息…」、输入卡片圆角 16 + 左右 16 / 24、上下 8px 留白 + 1px 0.76 灰边框 + 底部三道 0.90/0.92/0.94 阴影线（卡片总高 126，input rack 也按 126 分），留一张 dev/snapshots/panel-look.png（11 项）
#   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load probe-chat-scroll.lisp  # 滚动归属：翻到 5000 之后整段重放/增量续画都保持 5000，在底部时跟到新 MAX-Y，提交自己那条恢复跟随；翻上去时状态行出现 `↓`、点一下回到底部（12 项）
#   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load probe-code-block.lisp  # 围栏代码块：一整张浅灰卡片（语言标签 + 小一档代码字），卡片是输出记录、代码文本在卡片里、后续正文在卡片下面；留一张 dev/snapshots/panel-code-block.png（4 项）
#   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load probe-markdown-indent.lisp  # 列表 / 引用的悬挂缩进：长列表续行在行首标记右边、引用整块左边一条连续竖线；留一张 dev/snapshots/panel-markdown-indent.png（6 项）
#   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load probe-running-status.lisp  # 运行状态行：左边蓝色鲸鱼图标 + 蓝色「深度求索中，用时 N 秒」；留一张 dev/snapshots/panel-running.png（3 项）
#   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load probe-heading-spacing.lisp  # Markdown 标题上下留白：没写空行时标题与相邻段落之间也有一档 gap（43 px）；留一张 dev/snapshots/panel-heading.png（3 项）
#   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load probe-error-marker.lisp  # 处理失败行前面的红点 + 「处理失败：」/「已停止：」文案：输出历史里有 `●`、同一行、红色像素；留一张 dev/snapshots/panel-error.png（4 项）
#   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load probe-status-stats.lisp  # 回合结束统计行：步数/速度/总 token/缓存命中/上下文占用/结束时间；含行首空格在 560 像素里不折行（2 项）
#   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load probe-table.lisp  # Markdown 表格：表头加粗 + 浅灰底、竖线、表头横线、圆角 8 外框、单元格内边距 8、按像素对齐、单元格行内 run（粗体/代码/链接）；留一张 dev/snapshots/panel-table.png（9 项）
#   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load probe-chat-tail.lisp  # **只续画尾巴**：合成一条长会话，回合跑着时新来的消息 / 你自己那条 / **折叠行下面接着的正文**各自续画之后，屏与整段重放**逐像素一致**、且比整段重放快（6 项；你那条的浅蓝框按**光标 y** 量，增量路比整段路少画框顶约 2% 的抗锯齿淡边 —— 局部重画按脏区裁剪，容差 8 后可见像素一致；见 §8 2026-10-15「回车之后卡顿」与 §8 2026-10-16「折叠行与正文之间空一行」）
#   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load probe-blue-box-scroll.lisp  # **长会话里你那条的浅蓝框真在可视区**：合成 541 条消息、框落在 y≈9500 附近，增量续画与整段重放都数得到那一圈浅蓝像素（4 项；防的是 2026-10-17 那个坑 —— 按「输出历史里第几条子记录」量框的 y，而那个顺序不是绘制顺序，短会话碰巧对、长会话把框画到几百像素以上的旧消息那儿，用户报「长会话里我的输入没有蓝框」）
#   sbcl --non-interactive --load probe-heading-bold.lisp            # 标题字体：真面板流上标题只出现一遍（粗来自 Bold 字重，不叠画）、后面正文回左边距；:HEI 在 FreeType 表上指 Noto Sans CJK SC Bold（5 项）
#   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load probe-fold-margin.lisp  # 折叠框右沿留白：扫 12~72 各档、量带边框记录的外接矩形（只打印几何、不做断言；定 +CHAT-FOLD-RIGHT-MARGIN+ 用的）
# 看图： python3 repl/ppm-tools.py convert <x.ppm> <x.png>
# 关窗： echo '(stop-climacs)' | ./repl-send.sh _climacs-repl.fifo _climacs-repl.out
#       echo '(uiop:quit)'  | ./repl-send.sh _climacs-repl.fifo _climacs-repl.out
```

---

## 三、audits/ — 审计清单

| 脚本 | 回答的问题 |
|---|---|
| `check-formula-inline.lisp` | 公式作为行内对象：TeX 盒度量、布局/命中、墨迹（10 项） |
| `check-rich-text-framework.lisp` | 框架：核心不依赖具体实现、外部行内对象可用、decorations 公开 API（16 项） |
| `check-rich-text.lisp` | 一行多段样式、行内对象、非字符 item、像素证据（11 项） |
| `check-decoration-editing.lisp` | 属性随编辑移动：插入/删除、切开/合并、删换行（21 项） |
| `check-soft-wrap.lisp` | 软换行：折行范围/宽度、不切词、caret 跨行、命中、逐行墨迹（12 项） |
| `check-variable-text-layout.lisp` | 不等宽/不等高布局：行高/行顶/列→x/命中/bounding/墨迹（8 项） |
| `check-cursor.lisp` | 光标是 Emacs 那种**实心方块**：宽=字符格、块高=行高上下各收进一小档（上 10% / 下 5%）、左沿=inset+前文、行尾空格宽；压在字上时反白（块里有近白字迹）；块色是淡一档的蓝（71,119,255），不是 `+BLUE+` 的 0,0,255；旧的 3px 竖条不够宽（10 项） |
| `check-math-objects.lisp` | **对象 API**：公式用 Lisp 表达式写、present 成 presentation、表语法、原子间距、符号表与度量、字形墨迹盒映射、颜色、`insert-document`、写进 `.eik` 再读回来（写的是表达式，不是排好版的盒子）（59 项） |
| `check-math-forms.lisp` | **形式表与几何不变量**：文件头那张表里 43 种写法逐个排得出（式子拿得回来）、上下标/关系/横线/重音的几何差别、嵌套只会更高更宽、**墨迹不越出盒**（25 个形式在离屏画布上量像素）、**重音的记号不是空框**（.notdef 也有度量也在盒内，所以单有一条）、**括号**（名字两种拼法同一个括号、字形是图形字符而不是空框/字母、跟着内容长高、长大了画 CM 自己的轮廓 —— 轮廓名只对 cmex 生效、轮廓表与轮廓数据一致、墨迹正好落在盒里）、度量是纯函数、`:scale` 线性、重音出错路径（153 项） |
| `check-rich-text-objects.lisp` | **富文本对象**：属性、插入成「字符 + 装饰」、装饰里的 `:presentation`、画一行时被 present、红墨、`(clim:present …)`、写进 `.eik` 再载入回来（文本样式与颜色写成各自的构造形式）（26 项） |
| `check-chat.lisp` | **对象与聊天**：对象按路径去重、锚点继承规则、消息/回合/假后端、随回合带给后端的「当前页面正文」与去重、**开新对话（同一个锚点换一条新的当前会话、旧的留着、跑着时拒绝、释放旧后端）**（71 项） |
| `check-chat-store.lisp` | **会话落盘**：状态目录（`EIKONAL_STATE_DIR`）、消息/锚点/用量 round-trip 一字不差（含 `*PRINT-LENGTH*` 截断陷阱）、**每条正文落盘截到 16K 字符并带明确标记（内存里一个字不截）**、没登记的会话不写、空登记表不覆盖已有文件、`:running` 恢复成「被打断」、**坏记录被跳过会出声（warning 说清第几条/哪个锚点）**、读取幂等、**每条消息自己的耗时 round-trip（有则写、无则读回 NIL）**、**`FINAL-P` round-trip（中间叙述读回来不会变回正式回答；旧记录缺键按角色+种类回退）**、**每条消息的发送时间 round-trip（旧记录缺键读回 NIL、不会按「现在」填回去）**、**同一个锚点的多条会话（开新对话）都落盘、读回当前是最新的那条**、**一次回车只写一次盘（CHAT-BEGIN-TURN 挡掉追加那次节流保存）**（45 项） |
| `check-chat-icons.lisp` | **过程行/工具行的行首图标**：十档（思考/搜索/地球/文档/终端/铅笔/井号/清单/问号/四角星）逐个离屏渲染成点阵，要求**每一档都真有墨**（几何写错、包名写错、图元参数不吃都会在这里现形）。图标 2026-10-17 起是照 dsh web 的 SVG **画**的（见 `code/gui/mcclim-esa/chat-icons.lisp`），不是字，所以字形那道审计管不到它（10 项） |
| `check-chat-fold.lisp` | **折的只有过程噪音、助手正文（含中间叙述）整段铺开（语言中立判断）**：正式回答 = 助手那步没有工具调用的 `:text`（`FINAL-P`，默认如此），但 **`FINAL-P` 不再决定折不折** —— 正式回答与中间叙述都不折、也不进折叠框（用户 2026-10-15 明确要「中间叙述不折叠，也不放进折叠框」）；你的消息与模型提问不折；要折的只有思考/工具调用/工具结果；报错/打断/系统消息也不折（DSH 默认把 turn-error 当独立节点）；摘要按种类认得出且数法一致；**消息自己的耗时（默认 NIL、能造能补、不进摘要字符串）**；**两个正式回答之间相邻的要折项并成一个折叠块**（`CHAT-TRANSCRIPT-ITEMS`：相邻合并 / 单独一条不包列表 / 助手正文（含中间叙述）与报错把串截断；`CHAT-PROCESS-GROUP-SUMMARY` 报总账）；**一条过程行怎么露面**（照 dsh web 的工具行）：工具名从 `%TOOL-NAME` 或正文开头认、档位（图标）与标题按工具名分（搜索/读取/终端/编辑/代码/认不出）、总账里工具报错并进「工具结果」一档；**回合跑着时（`:RUNNING`）也折、只是先不并串**（**只限最后一回合**：最后一条你的消息之后每条过程各占一行，更早的回合照旧并串，收尾才把本回合并成最终那一条总账 —— 整段历史都拆开会让一次重画从 0.3 秒涨到 2 秒以上）（62 项） |
| `check-chat-summary.lisp` | **折叠行上那句总结的调度层（语言中立）**：本机预览（正文第一句、压空白、**不按字数截断** —— 长度交给面板按像素截）、没登记提供方时什么都不做也不起后台线程、有提供方时先返回 NIL 再由后台线程生成（生成好写缓存并回调 `(CONTEXT MESSAGE SUMMARY)`，回调在**别的线程**上）、同一条消息生成期间连问多次只排队一次、已有缓存不再调提供方、提供方返回 NIL / 抛错都只记一次失败并按 `+CHAT-SUMMARY-RETRY-SECONDS+` 节流、`CLEAR` 后恢复、多条消息按排队顺序串行生成（27 项） |
| `check-chat-live-reasoning.lisp` | **模型此刻正在生成的思考与回答（实时行的 dsh 那一半）**：流式分片 `REASONING-DELTA` 进实时思考槽、`TEXT-DELTA` 进实时回答槽（两个槽互不串；`:start` 都清空、`:end` 不清）、`TURN-TRANSCRIPT` 给 `:text` 行的 `:FINAL`（有工具调用=中间叙述、没有=正式回答）、`TRANSCRIPT-ROW-MESSAGE` 翻成消息的 `FINAL-P`、在真 agent 的 scope 上挂/摘监听并真送一条事件进去（14 项；要加载整棵 dsh） |
| `check-chat-resume.lisp` | **续聊与空闲回收**：第一次 open 记下 dsh 的会话 id；拆树（模拟进程退出）后重开按同一个 id 把模型会话读回来（请求里带着上一轮的用户与助手消息、面板不重记旧答复）；读不回来的 id 换成新 id 并落一条 `:error` 说明；关会话时拆解函数真的关掉写句柄（同一棵树上关掉再开仍能续）；没有 agent 的树按空闲时长回收、再开重新装树并按原 id 续上（18 项；要加载整棵 dsh） |
| `check-chat-empty-reply.lisp` | **模型最后一步没有正文时面板不能静悄悄收尾**（用户报的「思考完成之后没有动作」）：真跑 dsh（脚本化 adapter，不连网）—— 工具跑完 → 空回复（一个内容块都没有）→ 回合仍以 `:completed` 收尾、`TURN-TRANSCRIPT` 一行不产；此时面板要落一条 `:error` 说明（点得出 dsh 记的收尾原因、是收尾时补交的而不是实时那路重复交的）、只有思考的同样落、正常正文**不**多落（对照组）、整段空回复（`ROWS` 全空）落「没有产出任何内容」（实时那条路也得报，以前被 `(or ON-MESSAGE ROWS)` 挡掉）；**请求级失败（`turn/end` 为 `:error`）的两条路都要带 dsh 记的出错代码与消息**（有产出的那条、一行产出都没有那条）；**退化收尾（`EMPTY_RESPONSE`）被 dsh 自动重试**：面板最后拿到的是正式回答、整场没有出错说明、dsh 记下 `llm/retry` 与 `llm/retry-started`（33 项；要加载整棵 dsh） |
| `check-chat-markdown.lisp` | **助手回答的本机 Markdown**：行内加粗/斜体/代码/删除线/链接与嵌套、不误伤（snake_case、`a * b`、转义 `\*`、配不上的定界符）、块（1–6 级标题、无序/有序列表、引用、分隔线、空行、围栏代码的 info 串与闭合行）、空回答不崩（25 项） |
| `check-chat-render-cache.lisp` | **渲染缓存（Markdown 块与折叠行摘要）**：第二次取同一个对象的 Markdown 块是同一个对象、内容与直接解析一致、像绘制那条路一样先去掉尾部换行；摘要第二次是同一个字符串、内容与不缓存的计算一致、没有消息仍是空串、不同消息互不串（7 项）。缓存挂在消息对象上、不落盘，长会话重放不再重复解析（见 §6.4） |
| `check-body-font.lisp` | **正文字体中英文同一套：Noto Sans Mono CJK SC（黑体）**：`:FIX :ROMAN`/`:BOLD` 注册在 FreeType 表上（`NotoSansCJK-Regular`/`Bold.ttc` 脸 7）、缺字退回指到 `DejaVuSansMono.ttf`；逐像素证明正文的拉丁「A」与 Noto Mono 画的**一模一样**、与旧 DejaVu 画的**不同**；汉字与拉丁同族；半宽/全宽（34 号下 17/34、全角 = 两个半宽、'M'='i'）网格不破；Bold 是真字重；Noto 没有的图标（⚛ ⌕ ❯ ✎ ✦）由新的「FreeType 主字体缺字 → zpb-ttf 退回」交给 DejaVu（逐像素一致）；斜体仍走 DejaVu、其中汉字仍由 `*FREETYPE-FALLBACK-FONT-SOURCE*`（脸 2）补（30 项） |
| `check-chat-stall.lisp` | **回合停滞看门狗**：阈值绑到 1 秒、假后端睡 6 秒，说明消息（`:error`）到了面板那侧、线程栈 dump 下来、同一段停滞只 dump 一次、一直有进度就不报、回合结束守护线程退出；**界面收了但后端那边还开着时不被停掉、照旧留一份 dump、报过一次就自己退（不留孤儿线程）**；**正停在面板上等用户回答（`:waiting-p`）时计时往后推、答完从那一刻重新起算、之后的真停滞照旧报**（26 项） |
| `check-chat-history.lisp` | **输入框历史**：历史只挑用户消息、最旧在前；游标从 draft 按上到最新、到最旧停住、按下逐条回来、过了最新恢复 draft；翻之前改过的那行写回工作副本而**会话里真正的用户消息一字不动**；空历史与只有一条的边界；发送/换会话复位（43 项） |
| `check-chat-user-message.lisp` | **你自己发的那条（发送时间 + 靠右的判定）**：新消息缺省带「现在」的时间戳、显式值原样保留、显式 NIL 就真没有；时间写成 `HH:MM`（本机时区、个位补零）、没有时间戳不写；只有 `:USER` 的正文算「靠右画」，助手正文与用户的非正文都不算；面板宽度量不到时退回 600（10 项）。「时间只写 `HH:MM`、在正文**下面**、不带『你』」是画法，由真窗口的 `probe-chat-panel.lisp` 第 12 节按记录顺序与矩形验 |
| `check-file-io.lisp` | **文件读写**：正文的取法与「改没改」、页面与元素、写出去的形式（可运行的 Lisp）、载入就是跑它（`LOAD-DOCUMENT` 返回页面、CL 的 `LOAD` 也能跑、跑完不是页面就报错）、纯文本写不出行内对象、真文件上的按后缀分派与 filepath（41 项） |
| `check-keybindings.lisp` / `check-font-metrics.lisp` / `check-glyph-dump.lisp` / `check-buffer-items.lisp` | 更早期的一批：按键绑定（含左右方向键 `(:left)`/`(:right)` 真的有主两条断言）、字体栈实测、字形点阵、缓冲区 item（同批里测 CL 分析器、缩进、扩展解耦的那几个随语言支持一起删了） |
| `check-extended-command.lisp` | **M-x**：M-x 在 `global-table` / `fundamental-table` / `chat-input-table` 三处都解析到本树的 `com-execute-extended-command`（不是 ESA 那条走 ACCEPT、报 undefined 的）、命令名从命令表来（有序去重）、按显示名/符号名都找得到、必填参数个数、`mode`/`member`/`or`/`integer`/`string` 与默认值的解析、`mode` 与 `member` 的补全、**开新对话那条命令（"Start a new chat" / 符号名 `new-chat`）在表里且没有必填参数**（26 项） |
| `check-chat-interrupt.lisp` | **C-c C-c 打断回合**：后端协议默认 NIL、空闲时不打扰后端、跑着且后端接了才把「已请求打断」的记号立起来、下一个回合开始时清掉、状态行跑着时写「打断中……」、**C-c C-c 在 `global-table` / 编辑区 `fundamental-table` / 输入框 `chat-input-table` 三处都解析到 `com-chat-interrupt`**、M-x 命令名与必填参数（18 项） |

`repl/check-live-*.lisp` 是同一批事在真实窗口里的版本。

## 四、tools/ — 生成与探针

- `generate-symbols.py` → `../code/extensions/math/symbols.lisp`：名字 → 原子类/字体/码位。
  数据来自 TeX Live 的 `fontmath.ltx`、`unicode-math-table.tex`，以及墨干（Mogan）源码里的
  TeXmacs 编码表（主表 + 别名表）。函数名（`sin`/`lim`…）也按 TeXmacs 的
  `Unary-operator-textual-symbol` / `Binary-operator-symbol` / `N-ary-operator-symbol`
  分类生成。
- `generate-cm-metrics.py` → `../code/extensions/math/cm-metrics.lisp`：真 TFM
  （`tftopl` 读 cmr/cmmi/cmsy/cmex 的 10/7/5pt）里全部字形的度量，外加两张「引擎按什么
  **挑**字符」的表：`*cm-larger-variants*`（`NEXTLARGER` 链 —— 同一个定界符的各个尺寸）
  与 `*cm-extensible*`（可扩展定界符由哪几块拼）。引擎自带的字体表只覆盖它测试用到的
  字形（cmsy10 只有 0–18、49、112、126），`≤`(20)、`→`(33)、`∈`(50) 取不到度量就是
  **空盒**——符号会静默消失；变体链也只手写了圆括号 `0→16→18`，别的括号因此长不高。
  **读 `tftopl` 的坑**：它的 `O` 是八进制，`NEXTLARGER O 150` 是十进制 104。
- `generate-symbols-unicode.py` → `../code/extensions/math/symbols-unicode.lisp`：CM 没有
  字形、但显示字体画得出来的符号（DejaVu Serif 与 FreeSerif 两张 cmap 都读；FreeSerif
  由 McCLIM 以可选家族 `:free-serif` 提供）。同一个脚本还量出「自带尺寸」字形
  （定界符/根号/大运算符等 48 个码位）的**墨迹盒**，`formula.lisp` 用它把字形映射到
  TeX 度量盒。
- `../typesetting/tools/gen-glyph-paths.py` → `../typesetting/src/glyph-paths.lisp`：从
  本机的 `latinmodern-math.otf` 抽出「没有 Unicode 码位」的轮廓（MATH 表的各档尺寸 +
  可扩展件的拼块），`formula.lisp` 用它把**定界符**画成 CM 自己的设计（`M L H V C Z`
  的绝对路径，采样展平后交给 `draw-polygon*`）。`BASES` 决定抽哪些基码 ——
  漏一个定界符，那一档括号就只能拿文字字体凑。
- `run-typesetting-tests.lisp`：跑 `typesetting` 自己的 639 项测试（改引擎时的回归）。
- `probe-objects.lisp` / `probe-render.lisp`：对象 API 的冒烟探针、把公式放大画成 PPM。

## 五、现状（2026-09-28）

- **九套审计全绿**：10 + 16 + 11 + 21 + 12 + 8 + 51 + 153 + 15 = 297 项断言。
  （外加 `typesetting` 自己的 639 项，`dev/tools/run-typesetting-tests.lisp` 可跑。）
- **用户看窗口后报的问题**（2026-09-28，都修了，`check-math-forms` 从 126 涨到 **153**）：
  ① **`sum_i^n` 的 n 不在 Σ 上面** —— 引擎的叠放一直是对的（`(big sum i n B)` 的盒子把
  n 放在 Σ 正上方），demo 把上限写漏了（`(big sum i 1 n B)` 里 1 是上限、n 掉进了 body）；
  demo 已按 `\sum_{i=1}^{n}` 改成 `(big sum (= i 1) n B)`。
  ② **根号比较大时比较粗** —— 长大的根号用的是 cmex 的设计（12/18/24/30pt），而轮廓表
  `*cmex-fence-glyph-names*` 只列了括号，回退成把 U+221A 缩进 24pt 的盒里。现在长大的
  **根号也走轮廓**（`radical.v1..v4` 与可扩展件），表与函数改名 `*cmex-outline-glyph-names*` /
  `cmex-outline-name`；10pt 根号（cmsy 112）不动。
  ③ **`lim_{x\to0}` 的 to 没显示** —— 墨迹盒表按**码位**索引，而 U+2192 既是 `\to` 又是
  `\vec`：重音要缩进小盒（上一轮塞进 `*ink-boxes*` 的 `(250 -750)`）把关系箭头也缩到了
  5px。现在 `\vec` 的数值挪到按 (字体 . 槽位) 的 `*ink-boxes-by-code*`（cmr 23），
  `\to`（cmsy 33）按自己的大小画。**反证过**：恢复旧行为，`to` 那两条与根号四条都红。
  ④ **第 5、6 节乱码**：`(delim Vert …)` 这类**大写括号名**被 `name-key`
  按普通符号小写化了（`Vert` → `vert`），要用 `:Vert`；更主要的是**大运算符的显示器变体**
  槽位没映射 —— display style 会把 `\sum` 等换成 cmex 的另一档（`\sum` 80→88、`\bigcup`
  83→91），盒里带的是那一档，而它不在符号表里：cup(91) 画成了积分、cap(92) 画成了求和，
  `\oint`(73) `\odot`(75) `\oplus`(77) `\otimes`(79) `\coprod`(97) 干脆按码位当 ASCII
  画（'I' 'K' 'M' 'O' 'a'）。现在按 NEXTLARGER 链把**整条链答同一个字形**（`cmex-larger-chain`），
  排版引擎那张预览表 `*cmex-glyph-unicode*` 的 88..95 也一并改正（它原先把 91/92 当成积分/求和）。
  ⑤ **第 6 节空框**：字形答对了，但 ∪ ∩ ⊕ ⊗ ∐ ∮ 的码位（U+22C2/C3、U+2A00..、U+222E）
  DejaVu Serif 没有，而唯一有它们的第二字体是个 **CFF OpenType**，McCLIM 的 `zpb-ttf`
  只收 TrueType 轮廓（加载直接报 `UNSUPPORTED-FORMAT`）。改法：**也画 LM 轮廓** ——
  `gen-glyph-paths.py` 的 BASES 加上这些 n-ary 算子的码位（生成 169 → 191 个字形），
  `*cmex-outline-glyph-names*` 与排版引擎的 `*cmex-glyph-names*` 各加「基础档 + 显示器档」
  两条。∮ 的 LM 设计比 CM 的盒宽（665/999 units 对 ~4.7pt），所以 `draw-glyph-outline`
  多了一条**按前进宽度横向贴合盒宽**（括号的前进宽度本就等于盒宽，位移为 0，不受影响）。
  ⑥ **第 6 节最后两个是大黑圈**：⊕/⊗ 是「圆环 + 十字」的多轮廓字形（⊕/⊗ 各 5 条轮廓，
  ⊙ 3 条含「孔里一个点」），而轮廓代码原先把**每条轮廓各画一遍再填充** —— 圆环的外圈一填
  就是实心圆。**第一版修法**是把所有轮廓并成**一个**多边形填充，结果更糟：CLIM 对自交多边形
  用**奇偶规则**（`specification/regions.tex`），并的时候产生的**跨接边**被算成穿越，整片区域
  被涂黑（用户报的「黑色地带」）。**第二版**逐扫描线按奇偶规则填（`fill-contours-even-odd`），
  孔对了，但逐行 `draw-rectangle*` 是**整数行上的硬边**，圆环看着还是锯齿（用户报的「圆圈
  有点锯齿」）。**现在**改用**区域代数**：对每条轮廓造一个多边形区域，求它们的**对称差**
  （`region-xor` = `union(diff a b, diff b a)`，几何包里的 `region-exclusive-or` 没导出，
  这里自己拼；对称差正是偶奇的语义 —— 被奇数条轮廓包住的点才涂），再交给光栅器
  `draw-design :filled t` 填充。于是既保住孔（含 ⊙ 那种点在孔里的嵌套），边缘又拿到
  **抗锯齿**（`fill-contours-even-odd` 已删）。两条判据：墨迹覆盖率证明孔还在（实心圆约
  0.78，⊕/⊗ 是 0.28/0.24），**部分覆盖像素**证明边缘抗锯齿（⊕/⊗ 各约 270 个；老的逐行
  填充实测 **0** 个 —— 这条断言在旧行为下会红）。「墨迹落在盒里」抓不到它 —— 实心圆也在盒里。
  **已知缺口**：只有可扩展件、没有整档设计的冷门括号（双竖线、上下箭头、`lgroup`、
  `lmoustache`、`bracevert`）的**件字形还没做**，画出来是 ASCII，所以先从 demo 里摘掉并
  在行内注明；普通括号/方括号/花括号/取整/尖括号用的是整档设计，不受影响。
  细节见 `local-progress.md` §8 2026-09-28 又续。
- **公式的括号**（2026-09-28 两轮：「更多数学公式」语料 82 条逼出来的）：
  ① `(delim lbrace x rbrace)` 这类**具名括号根本没画出来** —— `fence` 拿被 reader 大写过的
  `(string name)` 去查小写的括号表，查不到就按空括号处理（只有 `|(|` 这种竖线引用写法能用）；
  ② 画出来是**空框或字母** —— cmex 的 `[`/`⌊`/`{`/`⟨`/`|` 与 cmsy 的 98–110 在「槽位 → Unicode」
  表里都没有条目，退化成「码位就是字符」（`2` 是控制符 → 空框，`102` 是 ASCII `f`）；
  ③ **长不高** —— 引擎的变体链只有圆括号 `0→16→18`，套两行矩阵时别的括号停在 12pt
  （内容 18.9pt）；现在变体链与可扩展配方由 `generate-cm-metrics.py` 从真 TFM 的
  `NEXTLARGER`/`VARCHAR` 生成；
  ④ **形状不对** —— 哪怕长上去了，画的还是把文字字体的字形按盒高缩放出来的一砣，而 CM 的
  高括号只长高不长胖（24pt 花括号宽 7.5pt）。现在长大那一档（cmex 的 12/18/24/30pt）
  **画 CM 自己的轮廓**（LM Math 的 `.v2/.v4/.v6/.v7`，见 `typesetting/tools/gen-glyph-paths.py`），
  与 SVG 渲染器同一套映射；竖线 `|` 与斜杠不走轮廓（LM 的台阶与 CM 对不上）。
  **已知未修**：竖线括号是断的（6pt 小段叠成的可扩展件，段间有空隙），见 §8 末尾。
  想看一眼：`dev/repl/demo-formulas.lisp`（第 5 节：每一种括号各套一个两行矩阵，都该包住它）。
  细节见 `local-progress.md` §8 2026-09-28 续 / 再续。
- **公式的形式表、几何不变量与重音**（2026-09-28 新审计 `check-math-forms.lisp`，现在是 **135/135**，
  见上面那条的新增 9 条）：
  43 种写法逐个排得出、嵌套只会更高更宽、**墨迹不越出盒**（25 个形式）、**重音的记号不是
  空框**、**括号**（见上一条）、度量是纯函数、`:scale` 线性。这一轮顺手修掉三个真问题：`(accent NAME x)` 补上
  （十个重音名）；`<=`/`>=`/`!=` 这些 ASCII 拼法映到规范名 leq/geq/neq（原先单独写会退化成
  直立文本）；**重音曾画成空框** —— 画那一侧把 cmr 的 18..23 按码位当字符去问显示字体，
  补了 Unicode 映射（`vec` 用 U+2192 →，TeX 那个 U+20D7 两张显示字体都没有；再给箭头补了
  一对墨迹盒数值，让它缩放着浮在字母上方；借来度量的字形（`≠` 之类）在 DRAW-CHAR 里按实测字宽居中，两侧间隙不再一边宽一边窄；`neq`/`!=` 的类别也补成 Rel —— 它只走 Unicode 退化表，那条路一度把类别写成 :ord，`a≠b` 两侧因此没有间距）。
  想看一眼：`dev/repl/demo-formulas.lisp`（55 行十节，覆盖形式表里的每一种写法）。
  细节见 `local-progress.md` §8 2026-09-28。
- **模式（mode）**（2026-09-24 会话 10）：模式 = **命令表** + 每缓冲区状态 + **编辑器变量**
  （缓冲区 → 模式沿父链 → 全局表 → 默认值）+ **视图工厂**；`M-x Set mode` 切模式，换掉显示
  该缓冲区的每个窗格上的视图、命令表跟着换，标签表不动。`test-modes.lisp` **66/66**，
  含真按键（模式自己表里绑的键敲得出来）与隔离（分区里两块显示不同缓冲区时，各按
  **自己缓冲区**的模式查表，切一个不动另一个）。没设模式时行为逐字节不变（`buffer-mode`
  为 NIL 即 fundamental）。**没做**：minor mode、按文件类型自动选模式、模式 hook。加一门语言
  的三步见 `documentation/local-progress.md` §4。
- **多窗口**（多个独立 frame）：实现且验证过（`test-multi-window.lisp` 11/11，含两张
  内容不同的窗口快照）。
- **浏览器式标签栏**（2026-09-24 接到窗口顶部，**2026-10-09 去掉**）：曾经是窗口顶部
  一行可点标签（`tab-bar-pane` 在 `:PANES` 里，当前那个白底凸起），当时 `test-tabs.lisp`
  **20/20**（点标签切、关标签、最后一个不让关、新建的缓冲区名字不重、换视图要重画）。
  点击走窗格自己的 `HANDLE-EVENT`。**现在标签栏没有了**：缓冲区名由底部 info 那条
  mode line 承担，切缓冲区走 `C-x b` / `C-M-N` / `C-M-W` / `C-x C-f` / `C-M-O`；
  `tab-bar-pane` / `display-tab-bar` / `tab-regions` / 点击 `handle-event` 与只测标签栏的
  探针一并删了，见 `local-progress.md` §8 2026-10-09。下面几条 bug 记录是**当时**的
  历史，其中的命令与不变量（`frame:present-buffer`、缓冲区名唯一、换视图要重画）至今有效。
  **2026-09-25 修掉「点标签没反应」** ✓：点击一直是通的，没反应的是**高亮** ——
  白标签与模式行原先都取 `(FRAME:CURRENT-BUFFER)`，而它走 `(FIRST (BUFFERS FRAME))`
  （视图表里第一个视图的缓冲区），点谁都不动。现在按**当前窗格上显示的那个**答
  （`frame:present-buffer` 的方法，`tab-bar.lisp`）；顺带把 `COM-CLOSE-BUFFER`、
  `COM-NEXT-BUFFER`、`COM-SET-MODE` 都拉回正轨。测到的现象与旧行为下的红字记在
  `local-progress.md` §8 2026-09-25。
  **同一天还修掉「新建缓冲区重名」** ✓：ESCLADOS 给每个新缓冲区的默认名字都是
  `*scratch*`，而菜单栏是**按名字**建条的 —— 连点两次「New buffer」会让
  `ADD-MENU-ITEM-TO-COMMAND-TABLE` 抛 `COMMAND-ALREADY-PRESENT`（实测 REPL 掉进调试器；
  从命令里撞上很可能冻住窗口）。现在 `MAKE-NEW-BUFFER` 给的名字是 `*scratch*`、
  `*scratch*<2>`…。**写新代码时的规矩**：往 `buffers-table` 加条目要按名字，所以
  **缓冲区名字必须唯一**。
  **同一天还修掉「视图换了、画面没重画」** ✓（用户真鼠标验出来的）：白底与模式行都跟着换了、
  **正文没变**。视图是长期存在的（每个缓冲区一个），它记的「屏幕上已经画过哪些行」说的是
  **上一次**那块屏幕；复用它时重放的两道判断全落空、一个像素都不画。现在 `ATTACH-VIEW` 挂上
  视图时调 `FORGET-PAINTED-STATE`（并把它导出）。**写新代码时的规矩**：把视图挂到窗格上
  就一定要清掉它的绘制记录。
  **待用户确认**：修完这一条之后**再点一遍**标签（白底、模式行、正文应该**三者一致**地跟着
  换）。第一次真鼠标点击已经验过「白底与模式行跟着走」和「`New buffer` 两次不出错」。
- **窗口分区**（`code/gui/mcclim-esa/windows.lisp`；`C-M-3` 左右分、`C-M-2` 上下分、
  `C-M-0` 关一块、`C-M-1` 只留一块）：分/合、窗格数都验证过；改完布局要整帧重画
  （见「约定与坑」第 3 条）。**回归测试：`test-split-layout.lisp`**（18 项，含上下分与
  「上下分再左右分」的混合场景）。
  **2026-09-24 修掉「上下分摆错」之后重量的数字**（当时窗口 1600×1354、菜单栏 29、
  标签栏 54，所以文本窗格从 y=83 起、底到 1246。**2026-10-09 去掉标签栏后**窗口是
  1600×1300、y 整体上移一条标签栏的高度，下面这组数字留作当时的历史记录）：
  * **单块** `(12 83 1576 1163)` ✓、**左右分** `(12 83 776 1163)` + `(812 83 776 1163)` ✓、
    **上下分** `(12 83 1576 574)` + `(12 672 1576 574)` ✓（两块都在 x=12、宽 1576、上边 83、
    下边正好 1246）、**收成一块** 回到 `(12 83 1576 1163)` ✓ —— 四种情形都对了 ✓。
  * **上下分原来错在两处** ✗→✓：
    1. **换掉一个孩子会丢掉它在父里的位置**：`SHEET-ADOPT-CHILD` 把新孩子放到孩子列表
       一端，而 frame 的 `:LAYOUTS`（`VERTICALLY`）是**按孩子顺序**摆的 ✗ —— 换方向分区时
       新造的外层 rack 排到了最后 ✗，整块文本区被摆到 info / minibuffer **下面**（实测
       rel y=150 而不是 54，正好多 96 像素 ✗，下面那块还盖住了 info ✗）。收成一块之后
       同样错 ✗（`(0 183 1588 1159)`）。修法：`REPLACE-CHILD` 换完用 `REORDER-SHEETS`
       把顺序摆回去 ✓。
    2. **上下分那块没有自己的左 gutter** ✗：原来只给了「横分界 + scroller」✗，于是下面
       那块文本的左边缘落在 **x=0**、还宽 14 像素 ✗（上面那块在 x=12）。现在上下分的分组
       也是「分界 + gutter + scroller」✓。
  * **顺带修掉两条关窗的真 bug** ✓（混合场景抓出来的，见 `test-split-layout.lisp`）：
    * `WINDOW-GROUP-OF` 只找「split rack 直接孩子里包含该窗格的那一个」✗ —— 分区是嵌套的，
      那个直接孩子可能是**一层装着分组的 rack** ✗，于是 `DELETE-WINDOW` 把**整层连同里面
      的其它窗格**一起摘掉 ✗（实测：树里只剩一块窗格，而 `frame:windows` 还认到两块 ——
      那些视图的 `window` 槽指着已经不在树里的窗格 ✗，下一次关窗就报 `(SHEET-PARENT NIL)` ✗）。
      现在会一路走到分组那一层 ✓。
    * 换方向分区会留下**一层空的「旧 rack」壳** ✗，而原来的折叠循环只处理「只剩一个孩子」✗，
      空壳卡在中间 → 上一层的分组没被收拾（那条 4 像素的横分界留着）✗，收成一块之后文本区
      停在 y=87 ✗。现在由 `TIDY-AFTER-REMOVAL` 一路往上收拾 ✓（空壳摘掉、单孩子层折掉、
      最后把独自待着的分组摘掉分界并折成那一横排 ✓）。
  * **已知的小毛病**（与本轮无关，改动前就有）：frame 的**逻辑**宽度会漂 2 像素
    （1600 → 1602），于是上下分之后窗格宽 1578 而不是 1576。来源是
    `LAYOUT-FRAME-WITH-CURRENT-SIZE` 里「先按 `(1+ 宽)` 排一次逼它重排」那个手法
    （改动前的 sheet 树 dump 里就已经是 1602 了）。
  **更早那些「分区为什么一开始不成」的记录**（坐标系量错、父级必须是 scroller、
  `INSERT-DOCUMENT` 绕过分析器、modeline 占位、`distribute-event` 修鼠标）见下面第
  8 / 10–20 轮 ✓。

  **第 8 轮的结构性修正** ✓：
  * **`ABS-REGION` 量错了坐标系** ✗→✅：它原来只用 `SHEET-TRANSFORMATION`，那是**相对父
    窗格**的，对嵌套窗格没有意义——「新窗格的变换没算出来」是量错得出的假象（改用
    `SHEET-NATIVE-TRANSFORMATION` 后两块的位置都对）。
  * **文本窗格的父级必须是 scroller** ✓：渲染代码（`REPLAY-OUTPUT-RECORD`）用
    `(CLIM:PANE-VIEWPORT-REGION (CLIM:SHEET-PARENT stream))` 找可视区 ✗ —— 分区后父级是
    rack，viewport 就取错了。现在**每块文本窗格自带一个 scroller**（`MAKE-SCROLLED-WINDOW`），
    父级永远是 `VIEWPORT-PANE` ✓（已核实两块都是 ✓），几何也对 ✓（两块各 776 宽）。
  * **测试里的 `INSERT-DOCUMENT` 会绕过分析器** ✗：它直接改缓冲区，分析器的**度量布局
    不会更新** ✗ → 那块窗格的 `METRIC-COUNT` 停在旧值，重放自然画不出东西 ✗。真实编辑
    （`COM-INSERT-ITEM`，或者用 `PUSH-KEY` 真敲键）才会更新 ✓。这一路上好几次「某块窗格
    不绘制」其实是这个假象 ✗。
  * **第 11 轮又找到并修掉一个真 bug** ✓：`GUI.LISP` 里
    `(defmethod clim:note-sheet-transformation-changed :after ((pane hrack-pane)) ...)`
    直接用 `(frame:current-window)` ✗ —— 布局早期它是 **NIL** ✗，于是
    `MOVE-CURSOR-TO-VIEWPORT` 报「PRESENT-WINDOW NIL」✗，**把整次布局打断** ✗。
    加了保护 ✓（实测：活镜像里「重新 adopt 一个分组再重排」原来就是被这个错误打断的 ✗）。
    同时把**第一块分组**的挂载从 `:PANES` 里挪到 `ADOPT-FRAME` 之后 ✗→✓（那里 rack 和
    分组都还没接进 frame ✗），并在重排时给**目标尺寸** ✓（`:PANES` 里 rack 是空的 ✓，
    frame 的首选尺寸会缩到 modeline 那么高 ✗ —— 实测 36 像素 ✓）。
    现在窗格尺寸正常了 ✓（1186 高 ✓、窗口 1600×1300 ✓），但**第一块分组的 y 仍是 29** ✗
    （rack 在 66 ✗）。
  * **第 12 轮：整棵布局树打出来了** ✓，症状非常具体：
    ```
    VRACK (0 29 1600 1235)          ← :PANES 里的 VERTICALLY，孩子是 [rack, info] ✓（源码顺序 ✓）
      HRACK (0 66 1600 1198)        ← split rack
      INFO-PANE (0 29 1600 37)      ← modeline 被摆在 rack **上面**
    ```
    也就是说 **modeline 占了内容区的顶部 37 像素** ✗，而分区出来的窗格排在它下面 ✗；
    第一块分组（和它的行）留在 y=29 ✗ —— 正好压在 modeline 底下 ✗。
    同一个 bug 的**第二个入口**也找到了并修掉 ✓：info pane 的显示函数
    `DISPLAY-INFO` 直接用 `(frame:present-window frame)` ✗ —— 布局早期/重排时它是 NIL ✗ →
    报「PRESENT-WINDOW NIL」✗，而 info pane 是 `:INCREMENTAL-REDISPLAY T` 会被重画 ✓，
    那个错误**同样打断重画/布局链** ✗。
  * **第 20 轮：鼠标修好了** ✓✓ —— 根因是 **McCLIM 的 `distribute-event`** ✗：
    `POINTER-SHEET`（指针"最后进入"的 sheet ✗）只在 **`pointer-enter-event`** 时更新 ✗，
    而这个 SDL2 后端在新窗口上从没合成过 enter ✗ → 它是 **NIL** ✗（实测打印确认 ✓），
    于是该方法最后那句 `(WHEN POINTER-SHEET …)` 把**每一个**按键/释放/移动事件都丢掉了 ✗。
    键盘走的是 ESA top-level 自己读手势那条路 ✓，所以窗口看着是活的 ✓ 而窗格一个都收不到
    点击 ✗ —— 「键鼠只有一个有反应」就是这么来的 ✓。
    修法（在 McCLIM 里 ✓）：指针没有 sheet 时，**用事件自己的 sheet + 坐标向下命中测试** ✓
    （`COMPUTE-POINTER-EVENT-SHEET` ✓），并在这个方法里所有问「指针在哪个 sheet 上」的地方
    都用这个兜底 ✓；X11 后端本来就维护指针 sheet ✓，兜底不会被用到 ✓，行为不变 ✓。
    **验证** ✓：按后端方式驱动菜单栏（事件 sheet = 顶层 sheet ✓、条目绝对坐标 ✓、
    先 motion ✓、每项点两次 ✓）—— 点击现在**会改变应用状态** ✓✓（点 `New buffer` 之后
    当前缓冲区变成新的那个 ✓，之前是点遍所有条目都毫无反应 ✗）。
  * **第 21 轮（下半场）：鼠标链路已被日志逐段证明是通的** ✓✓ ——
    两层日志（`SDL2_POINTER_LOG` / `CLIM_POINTER_LOG` ✓）下用户点了真实鼠标 ✓：
    * **后端** ✓：`POINTER-BUTTON-PRESS/RELEASE-EVENT … x=376 y=10 sheet=TOP-LEVEL-SHEET-PANE` ✓
      （真实点击到达 ✓）；
    * **分发** ✓：`pointer-sheet=MENU-BUTTON-LEAF-PANE target=MENU-BUTTON-LEAF-PANE` ✓
      （命中测试正确 ✓、指针的 sheet 也早被 motion 维护好了 ✓）；
    * **投递** ✓：press 与 release 都发给那个菜单条目窗格 ✓。
    * 菜单栏条目坐标（同一份日志/几何 ✓）：`Buffers 0..81` / `New buffer 81..208` /
      `Close buffer 198..325` / `*scratch* 325..426` ✓ —— 而用户点的 `x=376` 与 `x=252`
      分别是 **`*scratch*` 自己的标签**（切到当前缓冲区 = 无操作 ✓）和 **`Close buffer`**
      （**最后一个缓冲区拒绝关闭** ✗，错误只写进 minibuffer ✓）；**`New buffer`（81..208）
      从未被点到** ✗。
    → **鼠标是通的** ✓；之前「没反应」是**点到了本来就不该有可见变化的条目** ✗。
      剩下要做的只有一件事 ✓：把诊断日志**默认关掉** ✓（已经是默认关 ✓），
      以及把 `place-windows` 那类 SDL2 专属兜底整理成文档 ✓。
  * **第 21 轮：去查第二段，结果发现它可能一直就是通的** ✓ ——
    * `synthesize-boundary-events`（`silex/windowing/ports.lisp` ✓）对 **motion / 按钮事件
      也会更新指针的 sheet** ✓：`(compute-pointer-event-sheet event)` ✓，而它用的是
      **事件自己的坐标** ✓（`pointer-event-x/y` ✓ 经 `event-sheet` 换算成屏幕再换算到目标 ✓）。
      也就是说**端口自己会合成 enter/exit** ✓ —— 后端只要照常发 motion/按钮（事件的
      `:sheet` 是窗口顶层 sheet ✓）就够了 ✓，**并没有缺这一块** ✓。
    * **回看用户那三次真实点击的坐标** ✓（后端日志 ✓）：`(256,29)`/`(252,15)` 落在
      **`Close buffer`** ✓ —— 而**最后一个缓冲区是关不掉的** ✗，它把错误写进 **minibuffer**
      ✗（这个我一直没看 ✗）；`(340,6)` 落在 **`*scratch*` 自己的条目** ✓ —— 切到已经在显示的
      缓冲区 ✓，**本来就不该有可见变化** ✓。
      → **鼠标很可能一直是通的** ✗→✓，我被「菜单栏没变」那张截图误导了 ✗。
    * 结论待最后确认 ✓：请用户点**唯一会明显改变界面的**那个条目 ✓（`New buffer` ✓，
      大约 x≈140 y≈15 ✓），并在两层日志（`SDL2_POINTER_LOG` / `CLIM_POINTER_LOG` ✓）下
      看事件投给了谁 ✓。
  * **第 20 轮：找到了鼠标真正的根因，并修掉了其中一半** ✓✓
    * **根因** ✓：McCLIM 的 `distribute-event`（`silex/windowing/ports.lisp` ✓）用
      `POINTER-SHEET`（指针「最后进入」的 sheet ✗）作为投递目标 ✗，而它**只在
      `pointer-enter-event` 时更新** ✗；这个 SDL2 后端在新窗口上从没合成过 enter ✗ →
      它是 **NIL** ✗（实测打印确认 ✓）→ 方法最后那句 `(WHEN POINTER-SHEET …)` 把
      **每一个** press/release/motion **都丢掉** ✗。键盘走 ESA top-level 自己读手势那条路 ✓，
      所以窗口看着活着 ✓ 而窗格一个都收不到点击 ✗ —— 「键鼠只有一个有反应」正是这么来的 ✓。
    * **修复** ✓（McCLIM `a3b69ef` ✓）：指针没有 sheet 时，用**事件自己的 sheet + 坐标**
      向下命中测试（`COMPUTE-POINTER-EVENT-SHEET` ✓），并在这个方法里所有问「指针在哪个
      sheet 上」的地方都用它 ✓；X11 后端本来就维护这个槽 ✓，兜底用不到 ✓，行为不变 ✓。
      **验证** ✓：按后端方式注入点击（事件 sheet = 顶层 sheet ✓、条目绝对坐标 ✓、先 motion ✓、
      每项两次 ✓）现在**会改变应用状态** ✓✓（点 `New buffer` 后当前缓冲区变成新的 ✓，
      而修之前点遍所有条目都毫无反应 ✗）。
    * **还剩一半** ✗：加了临时日志（McCLIM，`SDL2_POINTER_LOG` ✓）之后看到**真实点击确实
      到达了这个后端** ✓（3 对 press/release ✓，坐标 `(256,29)`/`(252,15)`/`(340,6)` ✓ 就在
      菜单栏那条上 ✓，事件 sheet = `TOP-LEVEL-SHEET-PANE` ✓），但**应用仍然没动** ✗
      （`Close buffer` 点过之后菜单栏上的 `*scratch*` 条目还在 ✗）。
      → 说明「后端 → 端口 → 分发」这条链上还有第二个缺口 ✗，而注入路径（同形状 ✗）是通的 ✓。
      下一步：在 `distribute-event` 里把 `target-sheet` / 最终 dispatch 的目标打出来 ✓，
      对比真实事件与注入事件在这条路上的差别 ✓（最可疑的是 motion：注入时我显式发了一次 ✓，
      而真实路径里菜单高亮/命中是否依赖它 ✗）。
  * **第 19 轮：鼠标这条**定性**了** ✗ —— **不是后端的问题，是整个 app 的指针路径不通** ✗。
    两路证据 ✓：
    * **用户实测** ✓（屏幕上只留了官方那一个窗口之后 ✗）：点菜单栏 `New buffer`/`Buffers`
      很多下都没反应 ✗ —— 而同一个窗口里**键盘完全正常** ✓（打字能进缓冲区 ✓），
      所以窗口是活的 ✓、问题只在指针 ✗。
    * **我自己按后端的方式注入** ✓（`test-menu-clicks.lisp` ✓：事件的 `:sheet` 设成顶层
      sheet ✓、用每个菜单条目的绝对坐标 ✓、先 `pointer-motion` ✓、再每项点两次 ✓）：
      菜单栏 4 个条目（3 个 leaf + `Buffers` 子菜单 ✓）**逐个点过，当前缓冲区一直是 TWO** ✗,
      **连 `New buffer` 都没反应** ✗。也就是说即使事件形状和后端完全一样 ✗，应用侧也不会
      响应 ✗。
    → 结论：**这套 frame 里指针事件到不了任何窗格** ✗（键盘走的是 ESA top-level 自己读
      手势那条路 ✓，所以它没事 ✓）。剩下的排查方向 ✓：McCLIM 的 `distribute-event` 对
      指针事件最终投给谁 ✗（加临时打印最快 ✗）、以及 ESA 的 top-level 是否把指针事件
      从端口队列里**吃掉**了 ✗（它在 `process-gestures-or-command` 里从**文本窗格**读手势 ✗）。
    （顺带两条工具教训 ✓：长表达式**不要**直接 `printf` 进 FIFO ✗，要写成文件 ✓；
    屏幕上只留**一个**窗口再请人测输入 ✓。）
  * **第 18 轮：把鼠标链路读了一遍** ✓ ——
    * McCLIM 的 `distribute-event`（`silex/windowing/ports.lisp` ✓）对指针事件**会做命中
      测试** ✓：注释写着「Events are delivered to the **innermost child** of the sheet」✗
      → **「顶层不向下分发」这条嫌疑不成立** ✗（原文档里那条作废 ✓）。
    * ESA 的 `top-level`（`esclados/top-level/top-level.lisp` ✓）是**自己读手势**的 ✗
      （`cmd:process-gestures-or-command` ✓，`*standard-input*` = 文本窗格 ✓）—— 键盘因此
      必通 ✓，而其它窗格（菜单栏 ✓）要走 McCLIM 自己的分发 ✓。
    * 于是剩下的最可能原因就是后端里那条 **FIXME** ✗：SDL2 刚获得焦点时会**吞掉第一次
      MOUSEBUTTONDOWN** ✗（源码注释：`requires to press the button again` ✓）。
      → 下一步就是请用户**点两下**试试 ✓（区分这条 ✗ 与别的原因 ✗）。
  * **第 17 轮结论（用户实测 + 程序验证）**：
    * **键盘完全可用** ✓✓ —— 用户在官方实例里打字，字确实进了缓冲区 ✓（截图存档 ✓）。
      这一条同时证明**窗口是活的** ✓（有客户端在处理输入 ✓），也证明上面那个「启动即崩」
      的修复是对的 ✓。
    * **`C-TAB` 切标签可用** ✓✓ —— 程序化注入按键后，当前缓冲区**换成了另一个对象** ✓。
      真实按键可达（上一条 ✓）+ 绑定与命令正确（这一条 ✓）⇒ **标签在键盘上可用** ✓。
    * **鼠标仍未验证** ✗：用户在菜单栏上点没有反应 ✓。两个嫌疑 ✗：SDL2 后端的指针事件发到
      **顶层 sheet** ✗，而本 app 的顶层是 ESA 自己的 `top:top-level` ✗（未必向下分发给
      窗格 ✗）；后端里还留着一条 FIXME ✗（刚获得焦点时**第一次 MOUSEBUTTONDOWN 会被吞** ✗）。
      下一步：在 ESA 的 top-level / `NOTE-SHEET-TRANSFORMATION-CHANGED` 那条路上探指针
      事件到底走到哪里 ✗，或者让菜单栏的点击改由**文本窗格**代收 ✗。
  * **第 17 轮（下半场）找到了真正的元凶** ✓✓：**官方启动的 app 在启动阶段就崩了** ✗，
    于是屏幕上留下一个**僵尸窗口** ✗（画面还在、但已经没有客户端处理输入 ✗）——
    「键鼠完全没反应」就是这么来的 ✗✗。
    错误是 `NO-APPLICABLE-METHOD (TEXT-PANE SYNTAX-VIEW)` ✗：我调 `UPDATE-VIEW` 时
    **多解了一层** ✗ —— 它的方法特化在 **climacs 的 clim-view**（也就是那个包里叫
    `fundamental-view` 的类 ✓）上 ✗，不是语法 view ✗，所以 `(climacs-view view)` 是错的 ✗。
    脚手架里它被 `IGNORE-ERRORS` **吞掉**了 ✗（所以「能跑」是假象 ✗），官方启动没有兜底 ✓
    就崩在 `ADOPT-FRAME` 里 ✓。现在两处都传 clim-view 本身 ✓。
    修完之后：官方启动 **零个 UNHANDLED** ✓、SDL2 循环存活 ✓、窗口是真的活着 ✓。
  * **浏览器式标签也确认可用了** ✓✓：菜单栏上是
    `Buffers | New buffer | Close buffer | *scratch*` ✓ —— **每个缓冲区一个可点条目** ✓
    （`:function` 条目**是**会摆到菜单栏顶层的 ✓ —— 第 17 轮上半场那句「上不了栏」✗
    是在**复用的旧 frame** 上看的 ✗，作废 ✓）。菜单栏是这套 frame 里唯一可靠的鼠标通道 ✓，
    所以这一行就是浏览器式标签 ✓。**待用户点击确认** ✓（XTEST 进不去 ✗，真实输入只能由人验 ✓）。
  * **第 17 轮：XTEST 这条路排除了** ✗。`x-test-input.py` 合成的是 X 服务器层的真事件 ✓，
    但它**到不了这个 app** ✗ —— 对**两个**实例都试过 ✓：REPL 脚手架里的 frame ✗，以及
    **官方启动**（`run.lisp`，主线程 + SDL2 事件循环 ✓，那次日志里窗口事件确实到达 ✓）
    ✗，缓冲区都是空的 ✓。所以这是 **XTEST 与 SDL2 输入后端之间的问题** ✗（SDL2 走
    XInput2 ✗，核心协议的合成事件它不认 ✗），不是脚手架的问题 ✗。
    → **真实鼠标/键盘只能由人验证** ✓，这是这条路上唯一可靠的判据 ✓。
  * **第 17 轮也试了「把缓冲区做成菜单栏顶层的条目」**（浏览器标签的样子 ✓）：菜单栏是这套
    frame 里唯一可靠的鼠标通道 ✓，而 `New buffer`/`Close buffer`（`:command` 类型 ✓）
    确实作为**叶子按钮**排在栏上 ✓。但给每个缓冲区加的是 **`:function` 类型** ✗
    （菜单项不能带命令参数 ✗，所以用闭包 ✗）—— **`:function` 条目不会被摆到菜单栏顶层**
    ✗（刷新后栏上仍然只有那三项 ✗，截图对得上 ✓）。下一步：给每个缓冲区**动态注册一个
    `:command` 条目** ✗（或者让 `Buffers ▾` 二级菜单里的 `:function` 条目生效并验证 ✓ ——
    那个才是今天真正能点到的路径 ✓）。
  * **第 16 轮：换方向分支修好了** ✓。根因 ✓：`PLACE-WINDOWS` 原来只摆 split rack 的
    **直接**孩子 ✗，而换方向分区会把**整个旧 rack** 当作新外层 rack 的一个孩子 ✗ ——
    旧 rack 内部的分组仍是布局引擎摆的 ✗，于是得到重叠、不绘制的两块 ✗。现在
    **递归**摆放 ✓（只在「装着一堆分组」的 rack 上递归 ✓，不摆进「gutter + scroller」
    那个分组 ✓，否则 12 像素的 gutter 会被等分抢掉一半 ✗）。
    实测（同一个 frame 连续操作 ✓）：
    ```
    上下分        (12 102 1576 585)   (0 703 1588 585)            ← 等高 ✓
    收成后再左右分 (0 106 782 1182)    (806 102 782 1186)          ← 并排、满高 ✓
    再上下分      (0 106 782 583)  (806 102 782 587)  (0 705 1588 583)  ← 混合 ✓
    ```
    竖分截图：`dev/snapshots/split-vertical.png` ✓（面板是空的 ✓ —— 那个 frame 的
    scratch 缓冲区本来就没内容 ✓；上下分界是 4 像素灰条 ✓，像素扫描确认在 y=101..104 ✓）。
  * **第 15 轮：上下分与关窗也验过了** ✓。顺带修掉一个真 bug ✓：`DELETE-WINDOW` 收尾时
    那个「把只剩一个孩子的嵌套 rack 折掉」的循环**会折过头** ✗ —— 折到 split rack
    **以上**（frame 布局自己的 VERTICALLY 等 ✗），于是整个 split rack 被摘出树外 ✗，
    之后换方向分区时 `(SHEET-PARENT RACK)` 是 NIL ✗、`SHEET-DISOWN-CHILD` 报
    NO-PRIMARY-METHOD ✗。现在循环在 split rack 处停下 ✓。
    实测（同一 frame 连续操作 ✓）：上下分 → 两块**等高** 585 ✓；再左右分 → 混合布局
    （左列上下两块 ✓、右列整高一块 ✓）；关一个 → 回到两块 ✓。
    **遗留**：在一个「刚 `delete-other-windows` 收成一」之后紧接着上下分 ✗，量到两块
    重叠、且都不绘制 ✗（`(0 106 1588 1182)` 与 `(0 703 1588 585)` ✗）—— 说明
    `PLACE-WINDOWS` 在「换方向」那条分支（把整个 rack 包进新的外层 rack ✗）里没生效 ✓，
    下一轮查这里 ✓。新开 frame 单独做上下分时 `import` 抓图挂住了 ✗，那张图待补 ✓。
  * **第 14 轮：分区可用了** ✓✓ —— 两块并排、各显示同一缓冲区、各有光标、中间有灰色
    分界（截图 `dev/snapshots/split-two-panes.png` ✓）。做法是**不再依赖布局引擎**：
    `WINDOWS.LISP` 的 `PLACE-WINDOWS` 在布局之后按方向算等分矩形，直接设每个分组的
    `SHEET-REGION` 与 `SHEET-TRANSFORMATION`（重放用的就是绝对变换，设对了就画对了）✓。
    同时把 **modeline 从窗格那个 VERTICALLY 里挪出去** ✓（`esclados` 的 `INFO-PANE` 的
    `:MASTER-PANE` 因此改成可选 ✓），让它作为独立的 frame pane 排在 `:LAYOUTS` 里 ✓。
    实测：分区前 `(12 29 1576 1186)` ✓，分区后 **`(12 102 776 1186)` 与
    `(812 102 776 1186)`** ✓（y 相同 ✓、并排 ✓），两块各自都有内容 ✓、都在绘制 ✓。
    这是**兜底**：布局引擎在这个 frame 上摆放不一致 ✗（同一个 rack 里有的分组被摆对、
    有的停在默认位置 ✗），而 `vertically` 的宏展开、`vrack` 的顺序、info pane 的自定位
    都查过没问题 ✗，所以先绕开 ✓。
    **待办**：查清那个不一致并去掉兜底 ✓，以及验证上下分（`C-M-2`）和关窗
    （`C-M-0`/`C-M-1`）在新摆放逻辑下也正确 ✓（那次合成按键没对上 ✗，没测到 ✓）。
  * **第 13 轮否掉了一条路** ✗：把 `:PANES` 里那个 `vertically` 的两个操作数**对调**
    （先 info、后 rack ✗）→ **frame 缩成 1600×101** ✗（窗格只剩 `(0 0 100 100)` ✗）——
    是明确的回归 ✓，已回退 ✓。所以 **`vertically` 的顺序行为是正常的** ✗，第 12 轮
    「它把孩子摆反了」的推断**不成立** ✗。那个 `vertically` 里 rack 在前、info 在后 ✓，
    而量出来 info 在 y=29、rack 在 y=66 ✗ —— 既然不是顺序问题 ✓，下一步就该去看
    **info pane 自己** ✓：它是 ESA 的 `INFO-PANE`（带 `:MASTER-PANE` ✗），很可能自己
    覆盖了 `NOTE-SHEET-TRANSFORMATION-CHANGED`/`HANDLE-REPAINT` 来把自己钉在某个位置 ✗。
    它在依赖 `esclados` 里（`local-projects/esclados/` ✓），直接看那个类最省事 ✓。
  * **下一步**：查 `esclados` 的 info pane 是否自己定位 ✓；若是 ✗，就让它在分区布局下
    也钉对位置 ✓（或者干脆把它从 `vertically` 里挪出去、交给 `:LAYOUTS` 显式安排 ✓）。
  * **第 10 轮查到的形状**：分区后两块窗格落在**不同的 y** ✗
    （实测左 `(12 29 776 1215)`、右 `(812 66 776 1215)`，正好差一个 modeline 的高度 ✓）
    → **左块的行被画在 modeline 底下** ✗（追踪证明两块都真的画了：`@@@DRAW pane-dx=12`
    和 `pane-dx=812` 都在，坐标也正常 ✓）。所以这不是「不绘制」✗，而是**布局把两块摆错
    了高度** ✗。下一步：查那个 hrack 为什么把两个孩子放在不同的 y（是不是被 `vertically`
    或 info pane 的 `:master-pane` 影响 ✓）。
  * 第 9 轮排除掉的可能（供参考）：
    - 两块窗格的**分析器状态完全一致** ✓（同一个缓冲区、同样内容、连
      `BOUNDING-RECTANGLE*` 都是 `(0 0 80 30.265625)` ✓）——所以差异**不在分析器里**；
    - 直接调那块窗格的 `HANDLE-REPAINT` **不报错** ✓ 但屏幕上什么都没变 ✓；
    - 用框架自己的 `UPDATE-VIEW`（它按可视区宽度更新 wrap、并进缓冲区改动、再重放 ✓）
      也一样 ✗。
    → 差异在**窗格/sheet 这一层** ✓：那块窗格的重放没有落到屏幕上（或者落上即被擦掉）。
    下一步该用 McCLIM 的 sheet 级追踪（在 `note-sheet-region-changed`/`handle-repaint`
    上临时打印）看它到底有没有被重画 ✗。
  * `LAYOUT-AFTER-CHANGE` 现在对每块窗格调用框架自己的 **`UPDATE-VIEW`** ✓（而不是只
    派发 `REPAINT-SHEET` ✗）：它是框架为这类 `:DISPLAY-TIME NIL` 窗格准备的路 ✓，
    会先更新分析器再重放 ✓。
  **布局已经对了**（窗格的首选尺寸改成 `clim:+fill+`，由 rack 平分空间；两块并排
  `(0 0 700 1215)` / `(700 0 876 1215)`）。**还差两件**：
  1. **分界已经修好** ✅：分出来的每块窗格连同自己的分界装成一组（左右分是
     `hrack(gutter, 窗格)`，上下分是 `vrack(灰横条, 窗格)`——gutter 是竖的，上下分用它
     当分界不对）。像素扫描确认两块之间有 12px 灰条（x=722..733）。
  2. **被搬进嵌套 rack 的那块窗格不绘制** ✗：证据链——两块都有 view 和 buffer；
     同一个缓冲区时画面上只看到**一份**文字（说明两块**画在同一个位置**，不是只画一块）；
     直接调 `CLIM:HANDLE-REPAINT` 也没用（所以不是派发没到）；而 `ABS-REGION` 报出来的
     两块位置（`(0 0 710 1215)` / `(12 0 854 1215)`）和文字实际落点（x≈722）对不上。
     → **第 7 轮的关键进展** ✓：改成「**只添兄弟**」——现有窗格一律不搬动 ✓
     （同方向就往现有 rack 里加一块；换方向就把*整个 rack* 搬进新的外层 rack，窗格自己
     从没被 adopt 过 ✓）。结果：**原来那块窗格开始绘制了** ✓✓（左半 1439 个暗像素 ✓，
     截图里内容 + 光标都在 ✓，白区后面跟着灰分界 ✓）。剩下的是**新 adopt 进来的那块** ✗：
     它的 sheet 变换是旧的（区域报出来还是 `(12 0 710 1215)`），画不出来 ✓。
     → 规律很清楚 ✓：**在布局变更中 adopt 进来的 sheet 拿不到有效变换** ✗
     （之前「搬动窗格」是同一回事 ✓）。下一步试：同方向分区时把「分界 + 窗格」直接挂到
     已有 rack 上（尽量扁平 ✓，不要新分组 ✗），或者布局后显式给新 sheet 设变换 ✓。
     → 更早的一轮把范围缩了一步 ✓：给两块窗格**各显示一个不同的缓冲区** ✗ → 只有一块的
     内容出现 ✓，另一块的内容**完全不出现** ✗（所以不是「叠在一起」✗，是那块窗格根本
     没画 ✓）。而且**新造的**窗格一定画得出来 ✓ —— 只有**被搬动过**的那块不行 ✗
     （它在 sheet 树里 ✓、view 和 buffer 都在 ✓、历史是各自独立的对象 ✓，就是不再 draw ✗）。
     试过「分区时不搬旧窗格、直接造两块新的」✗：会先把旧窗格摘掉、新的没装上 ✓ →
     窗格数变 0 ✗，是回归 ✓，已回退 ✓（`windows.lisp` 回到已提交的版本 ✓）。
     下一步：查 McCLIM 在 `SHEET-ADOPT-CHILD` 之后对**被移动的** sheet 做了什么
     （变换/重绘状态），或者分区只在「刚造出来的窗格」之间进行（例如一开始就造两块，
     隐藏其中一块）。
  2.5 **装饰变化通知是「消费式」的** ✗→✅（框架级）：`CONSUME-DECORATION-CHANGE` 原来
     读一次就把通知清掉 ✗，而它是每个缓冲区一个标志 ✗ —— 两个 view 共享一个缓冲区时
     （分区就是这样 ✓）**只有一个 view 能看到变化** ✗，另一个的布局永远不失效 ✗。
     现在通知带一个单调递增的**版本号** ✓，每个 view 各自记着自己看过的版本 ✓
     （`BASE:CONSUME-DECORATION-CHANGE` 的 SEEN 参数 ✓，分析器上加
     `DECORATION-CHANGE-SEEN` 槽 ✓）。
  3. **多窗格时 `SHOW-BUFFER` 会把别的窗格拆掉** ✗→✅：它原来先把该缓冲区的 view
     全摘掉，而一个缓冲区可以在多个窗格里各有一个 view——于是另一个窗格变白、还被从
     `frame:windows` 里摘掉。现在只换**当前窗格**的 view（验证：分区后切缓冲区，
     窗格数仍是 2、两块都还有缓冲区）。
- **代码侧**：`Second-Climacs`（编辑器 + `code/extensions/{math,rich-text}` + 框架的行内
  对象/presentation/文档协议）与本地 `McCLIM`（唯一一处改动：`extensions/fonts/
  fontconfig.lisp` 增加可选的 `:free-serif` 家族）两个仓库都是干净的。
