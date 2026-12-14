# 变更记录

> 2026-11-04 及以前的逐条记录已拆到
> [history/2026-11-history-docs.tar.gz](documentation/history/2026-11-history-docs.tar.gz)。

## 1.0.0 — 2026-12-07



首个 1.0.0：PF1 页面格式重写、KN1 手势描述器、CM1 光标移动单位、V0/V1 视觉证据、
V2a/V2c 错误策略、V3 三仓 pin 与版本收口。完整说明见
[documentation/releases/1.0.0.md](documentation/releases/1.0.0.md)。

## 未发布

- **2026-12-14 光标移动仍卡顿、松手还可能滑行（二报）**：上一轮只去掉了整块刷新
  里的 `WINDOW-CLEAR`；整行窗格（对话转录/输入框）的每一次方向键因为 whole-lines
  安全网仍然整块重录，滚动型移动还退回整块重放。现在：
  - `DOCUMENT-SURFACE-REPAINT-CARET-MOVE` 不再对 whole-lines 无条件退回整块刷新；
    滚动量对得上时整行窗格也只擦旧/新光标与选区（离屏非滚动步 100ms → 8–14ms）。
    视口在两次按键之间被跟底/流式刷新挪过时，原来的两条坐标检查仍把它送回整块重画。
  - 滚动型移动在正文/页窗口没变时走 `DOCUMENT-SURFACE-REPAINT-REUSING-CONTENT`
    （`0e144df9` 的实现重新启用）：擦底 + 平移重放已录页面，不再重录。它曾在
    17:05 被当作叠印票的嫌疑回退；本轮带着 `check-caret-scroll-stream-ghost`
    （流式 + 滚动像素不变量）与 `check-caret-scroll-repaint`（回退前记录过
    父红/头绿）重新启用。
  - SDL2 的自动重复 keydown 在 CLIM 队列里已有同键/同修饰的 key-press 时丢弃
    （eikonal.clim `30b4504`）：frame 被长命令占住时不会把按住期间的重复键全堆进
    队列，松手后不再继续滑行；新按下（repeat=0）与 keyup 不受影响。
  - 验证：`check-caret-move-cost` **7/0**（滚动/非滚动整块刷新均为 0，像素与整块
    刷新一致）；`check-caret-scroll-repaint` **5/0**；`check-caret-scroll-stream-ghost`
    **3/0**；新增 `check-key-repeat-coalesce` **3/0**（frame 线程塞 10 个 repeat
    keydown，同键 key-press 只增 1，旧 clim 是 10）；`make test` **383/0**；
    `EIKONAL_RUN=0 ./run.sh --source` **BUILD-OK**。尚未在活窗口复验（需重启加载
    新 eikonal.clim pin）；离屏探针的墙钟只作证据，不作判据。

- **2026-12-14 agent 会话重启后读不回来（P0）**：用户报“eikonal 似乎卡住”的同一天，
  agent 的 DSH 会话在编辑器重启后有三次从新会话开始（`上一条模型会话读不回来`）。
  两个原因分别修：
  - `session event batch is not losslessly JSON-serializable`：不是事件数据坏了。
    崩溃尾巴落在 open step 时，`INTERRUPTED-TURN-CLOSERS` 返回 list，而
    `SESSION-HANDLE-APPEND` 的 batch 是一个 JSON array（vector）；JSON 快照把
    “一串 event plist 的 list”当成了一个畸形 plist，于是每次续会话都失败。eikonal.harness
    `cb168fa` 在 append 边界 coerce 成 vector；harness 侧新增
    `a-resume-with-an-open-turn-closes-it-through-the-append-seam`（agent-loop 2560/0），
    本仓副本复现同一 crash tail 也从报错变成 append OK。
  - `already owned by an active write handle`：旧 Eikonal 进程还活着并持有这条会话（今天
    多次是在旧窗口卡住后另开新进程，旧进程其实还在跑）。现在 `TRY-RESUME-AGENT` 把它
    单独报成 `CHAT-SESSION-OWNED`，**不**新建空会话、**不**改写
    `BACKEND-SESSION`；用户结束旧进程再发送会从原会话续上。`CHAT-BACKEND-OPEN` 对已有
    agent 幂等。探针 `dev/probes/check-session-owned.lisp` 6/0（两个 backend 模拟两个
    活进程：拒绝、不改 id、不建新 agent，释放后按原 id 续上）。
  - 验证：`make test` 383/0、`make test-fast` 536/0、`EIKONAL_RUN=0 ./run.sh --source`
    BUILD-OK；harness pin 同步到 `cb168fa`。

- **2026-12-14 转录刷新不再无条件重画状态栏（LP1.2 第一刀）**：
  `REFRESH-AI-STATUS-BAR` 原来每次转录刷新都 `REDISPLAY-FRAME-PANE` 状态栏
  （INFO-PANE，2000 条会话实测 65ms），而跟底追加时顶栏的身份/模式/权限/目标/待办
  根本没变。现在按「`AI-STATUS-DATA` + 编辑区显隐 + 宽高」做内容键，键没变就跳过；
  主题/缩放仍走 `REDISPLAY-FRAME-PANES :FORCE-P T`。`measure-transcript-replay`：
  跟底追加 **109→51ms**（读历史 2ms、折叠 20/5ms）；状态栏三个探针 5/0、10/0、5/0。

- **2026-12-14 打开后蓝屏/青屏：`capture-mirror-frame` 返回值被记录器改成 NIL**：
  GE1.1 的 clim 记录器在 staging 分支用 `progn` 把记录器调用放在最后，记录器关闭时
  返回值变成 NIL；调用方（`medium-finish-output` / `port-force-output`）因此**从不
  上传/present**——mirror 是对的、屏幕停在初始清屏色（拖大窗口新区域是黑的，frame
  线程仍在 input wait）。修（clim `5d7b8e5`）：staging 分支仍返回 `%stage-frame`
  的 T，记录器只做旁路；eikonal pin 同步，`EIKONAL_RUN=0 ./run.sh --source` 构建
  通过。教训：记录器不得改变被观测函数的返回值。

- **2026-12-14 `editor {op:"paint-report"}`：一次给出「画了什么 / 推了什么 / 差集」（GE1.1）**：
  eikonal.clim `4734aa1` 的 paint recorder 在 `%NOTIFY-IMAGE-UPDATED` /
  `CAPTURE-MIRROR-FRAME` 各记一条有界记录（默认关）；eikonal 的
  [platform-ui.lisp](code/gui/clim-esa/platform-ui.lisp) 把 paint-trace、
  presented、notify 与当前脏区聚合成 `PAINTED / PRESENTED / NOTIFY / PENDING /
  UNPRESENTED`，`editor-paint-report` 工具与 `editor {op:"paint-report"}` 可读
  （`enable:true` 先开记录器）。探针
  [dev/probes/check-gui-paint-report.lisp](dev/probes/check-gui-paint-report.lisp)
  HEAD 7/0；基线 `7a03ed10` 的合成窄带 fixture 复现不出旧 present 差，判据未过，
  GE1.1 保持 in-progress（见任务页）。

- **2026-12-14 启动期转录区不再把同一份内容画两遍（LP1.3 前半）**：
  `ENABLE-CHAT-TRANSCRIPT-SURFACE` 加 `:REFRESH` 关键字（默认 T），
  `MAYBE-ENABLE-CHAT-TRANSCRIPT-SURFACE` 传 NIL —— 它只在
  `REFRESH-CHAT-TRANSCRIPT` 里被调，后者紧接着自己会整块刷一次，接完再刷等于把
  2000 条消息白画一遍（实测 411ms）。新探针
  [dev/probes/check-startup-paint-count.lisp](dev/probes/check-startup-paint-count.lisp)
  量启动期重画：修前转录区整块重画 12 次、`DOCUMENT-SURFACE-REFRESH` 815ms；修后
  9 次 / 758ms。更大的结论写进
  [LP1 任务页](documentation/archive/2026-12-archive-batch16.tar.gz)：
  启动卡顿的主成本是「冷进程里整篇会话排一遍 + 字形第一次上屏」，LP1.3 要改排版层
  （只排可见尾部），不是调刷新顺序。

- **2026-12-14 冷启动守卫进 `repair-verify` 默认回归（GE1.2）**：新探针
  [dev/probes/check-startup-frame.lisp](dev/probes/check-startup-frame.lisp) 离屏起
  完整 editor frame → 等 window/panes/聊天转录窗格 → 退出（4 项检查，整个探针 10.5s）；
  `repair-verify` 在 `kind=ui|startup|repaint` 时默认把它加进 regressions（和 `probe`
  同名不重复跑）。探针的 `CLIM_REV=<rev>` 把 `../eikonal.clim` 的旧 rev 检出到临时
  worktree 并从 asdf 中央仓库加载，用来复现「当前 eikonal + 旧 clim」。验证：HEAD
  4/0；eikonal `de152230` + `CLIM_REV=235463e` 4/4 红
  （`invalid number of arguments: 1`）；`make test` 383/0。

- **2026-12-14 转录投影 47→3ms（LP1.0/LP1.1）**：FLAT 投影不再先 `MAPCAR
  MAKE-MESSAGE-NODE`（结果只给非 FLAT 分支用），`DOCUMENT-SURFACE-APPLY-CARET` 的
  旧光标矩形只在 `:INCREMENTAL` 时算。2000 条消息 fixture：追加一条后的投影
  45–49ms → **3ms**，整次刷新 111–164ms → **50–51ms**；基线 `1ffa799c` 上探针红
  （96ms > 20ms）。详见
  [LP1 任务页](documentation/archive/2026-12-archive-batch16.tar.gz) §6。

- **2026-12-14 预算用完不再当最终回答：自动续跑**：`:repair` 的 `:budget` 收尾原来
  就是回合结束，面板上和「模型说完」看不出区别（用户 2026-12-14 要 DSH 那种「不停」）。
  现在 [harness-live-stream.lisp](code/chat/harness/harness-live-stream.lisp) 的
  `chat-backend-send :around` 看到这一回合是 `:budget` 收尾，就再用一句「继续」跑一
  回合，默认最多 2 次；`EIKONAL_BUDGET_CONTINUE=0` 关掉（回到旧行为）、`=N` 改上限。
  续跑那回合是 harness 会话里的 user 消息（模型看得到），面板不画假气泡；护栏保留，
  只是不再把「到顶」当结束。验证：`check-mode-prompt` **40/0**（新增 6 条：默认 2 /
  0 关 / N / 写坏报错 / 只对 `:budget` / `:around` 存在）；
  `EIKONAL_RUN=0 ./run.sh --source` **BUILD-OK**。**未真跑**：要一个跑满 150 步的回合
  才触发，活镜像里用 `EIKONAL_REPAIR_MAX_STEPS=1` 可以两分钟验一次。

- **2026-12-14 prompt 里的「无条件停」改成「换 owner 继续」**：默认档的 routing 段
  写着「40 次调用复现不到就**停下汇报**」，repair 的 evidence 前言写着「patch one
  cause, **and stop**」——那是 2026-12-11 那批失控运行的刹车，代价是问题没解决就停在
  解释上（用户 2026-12-14 报「经常在没解决的时候停下来解释修复办法」）。现在：40 次
  → 写一行 checkpoint 并换 owner（仪表 / 离屏探针 / 活窗读数），**不结束回合**；
  repair → 修一个原因、验证、再收口或试下一个；两条 evidence 段都补上「仪表是活，
  不是出口」。`check-mode-prompt` 加三条钉住：必须有 `do not stop or end the turn`，
  不能再出现 `stop and report what you know` / `patch one cause, and stop`。
  验证：`check-mode-prompt` **34/0**（含新增三条）；`EIKONAL_RUN=0 ./run.sh --source`
  BUILD-OK。

- **2026-12-13 `repair-verify` 进默认自开发档（runtime-dev 23 → 24）**：闭环的主干是
  「证据门 → 收口」，但 `repair-verify` 原来只在 `:repair` 档，而 `run.sh` 默认是
  `runtime-dev`；镜像内的 agent 够不到它，收口就只能手动分行调 `bug {op:"close"}`，
  又退回 BL1.4 要消灭的「靠自觉」。现在 `repair-verify` 也进 `runtime-dev`（它本来
  就在 `+NO-APPROVAL-AGENT-TOOLS+` 里，不逐次审批；`repair` 维持 11）。手抄计数同步：
  AGENTS.md / README.md / chat.md / status.md 的 24 与七档 `2/3/13/24/7/11/3`。
  验证：`check-action-space-lists` **OK**（`runtime-dev` 24 个名字、composition 与
  允许集一致、lite 仍是子集）；`EIKONAL_RUN=0 ./run.sh --source` **BUILD-OK**
  （fasl 走 `EIKONAL_FASL_DIR` 隔离，另一个会话正在改 GUI 文件；只有
  `_eikonal-fasl/build-warnings.sexp` 报告仍落在共享目录，gitignore 内）。

- **2026-12-13 让 agent 重启时聊天卡住（`Sheet ... is not grafted`，fixed；待活窗复验）**：
  `crash-4006159942.log`（22:12:22）的栈是 `REDISPLAY-FRAME-OVERLAYS` 的 `:FORCE-P T`
  把**已离开布局**的聊天转录区送进 `DOCUMENT-SURFACE-REFRESH` →
  `DOCUMENT-SURFACE-REDRAW` → `WINDOW-CLEAR`，回合线程死在重画里，表现是「让它重启的
  时候卡住」，重启后才接上（21:41 那次同形）。现在
  [document-surface-paint.lisp](code/gui/clim-esa/document-surface-paint.lisp) 的
  `DOCUMENT-SURFACE-REFRESH` 在**唯一入口**挡一道：未 graft 的文档窗格答 `:PANE`、
  一个像素都不画；接回布局时 REDISPLAY 会整块重画，跳过不丢内容。新探针
  `check-ungrafted-refresh`（旧代码 1 红——「答 :PANE」，修后 **7/0**）；
  `check-focus-repaint-ungrafted` **3/0**、`check-repaint-idempotence` **6/0**；
  `EIKONAL_RUN=0 ./run.sh --source` **BUILD-OK**。离屏复现不到 overlays 那条本身
  （聊天没以浮层挂着时 overlay 列表是空的），真实现场是那份 crash log。

- **2026-12-13 聊天输入后 `DejaVuSans.ttf ... is closed`（fixed；上两条只是把报错推迟）**：
  用户在聊天框输入/发送后，`chat-presentation-paint.lisp` 与
  `document-surface-paint.lisp` 各报一次 closed stream。活 image 现场：
  `PORT-TEXT-STYLE-MAPPINGS` 的 15 条映射**全部**指向已关闭的字体，
  `:sans-serif :roman :small` 的 zpb loader stream 已关。根因是这张表是
  `TEXT-STYLE-MAPPING` 的 `:AROUND` 缓存（键是 interned 的 text-style 对象），
  而 `invalidate-port-font-cache` 只清后端自己的缓存、没清它：失效后仍返回旧字体，
  于是「loader 晚一代关」只把 closed stream 推迟到第二次失效。eikonal.clim 现在在
  失效最后 `clrhash` 该表（`8544a99`），表本身改 `:synchronized t`（worker 绘制
  与 frame 失效并发）；`dev/deps.sexp` 已同步。晚一代关 loader 保留，继续保护
  在途绘制。新探针 `check-font-mapping-refresh` 旧代码 **3 红**（含原样的
  `DejaVuSans.ttf … is closed`），修后 **7/0**；`check-font-cache-deferred-close`
  **6/0**；`make test` **383/0**；`EIKONAL_RUN=0 ./run.sh --source` **BUILD-OK**
  （10 own compile warnings，无一条来自本次改的文件）。活窗未复验：当时 frame
  停在审批模态上，`eval-frame` 读不到；重启后按用户会话复验。

- **2026-12-13 自开发闭环的脊梁 BL1.1：工单对象（新增）**：修复环路的工具面已经齐了
  （`:repair`、`repair-verify`、`editor-finish`、verifier），但「哪个 bug、查到哪一步、
  现场是什么」只活在一轮对话的上下文里，回合结束/编辑器卡死重启就只剩 ledger 里一段
  散文。新增 [bug-ticket.lisp](code/chat/bug-ticket.lisp)：`bug-ticket` 结构 +
  `<状态目录>/bugs/<id>.sexp` 落盘（复用 `chat-store-write-value` 的原子写）、
  状态机 `:open → :reproducing → :patching → :verified → :closed`、现场抓拍
  （scene/state/records/paint-trace/error-inbox/crash-log，空抓拍不抹上一次）、
  ledger 骨架渲染（`documentation/tasks/bugs/<日期>-<slug>.md`，同名不覆盖）。
  票是机器状态，ledger 是给人读的投影，不复制叙事。验证：新探针
  `check-bug-ticket` **31/0**（纯层，状态目录指临时目录）；`EIKONAL_RUN=0 ./run.sh
  --source` **BUILD-OK**（fasl 已产出 `bug-ticket.fasl`；36 own warnings 均为既有）；
  `make test` **383/0**；`make index` 重生成（第 469 个文件）。工具面（`bug` 工具）、
  症状进 case brief、`repair-verify close:true` 是 BL1.2–BL1.4，未开工。

- **2026-12-13 聊天时间标签 `DejaVuSans.ttf ... is closed`（fixed）**：活 image 的
  signal 栈是 `TEXT-STYLE-MAPPING → FONT-GLYPH-INFO → FILE-POSITION`，读的是一个
  已关闭的 loader stream。根因是 `invalidate-port-font-cache` 立即
  `close-font-loader`；在途重画刚解析到的字体可能在绘制中途被关。`eikonal.clim`
  改为**晚一代关闭**：当前代 loader 留到下一次失效再关，`destroy-port` 一次关两代。
  eikonal.clim `85e259e`，`dev/deps.sexp` 已同步；上一版「先失效 layout → bump
  epoch」的顺序保留（减少旧 layout 复用），但真正关 stream 的是这一处。新探针
  `check-font-cache-deferred-close` **6/0**；`make test` **383/0**、
  `EIKONAL_RUN=0 ./run.sh --source` **BUILD-OK**。
  （后续：这只把 closed stream 推迟一代，没治本；真正根因是
  `PORT-TEXT-STYLE-MAPPINGS` 未失效，见 2026-12-13「聊天输入后」条。）

- **2026-12-13 聊天转录 `DejaVuSans.ttf ... is closed`（fixed，待活窗复验）**：
  运行中字体刷新先把 port font cache 关掉（`invalidate-port-font-cache` 会
  `close-font-loader`），再让仍持有旧 font 的 layout 重画，于是
  `chat-presentation-paint` / `document-surface-paint` 读到 closed stream。
  现在 [global-command-table.lisp](code/gui/clim-esa/base/global-command-table.lisp)
  的顺序改成「先失效 layout → 清缓存 → bump `*font-epoch*` → 重画」；隐藏/未挂进
  布局的聊天转录也在下次显示时按新 key 重排。`check-font-scopes` **28/0**、
  `check-chat-live` **5/0**、`EIKONAL_RUN=0 ./run.sh --source` **BUILD-OK**；
  真实活窗要重启后复验。
  （后续：真正根因是 `PORT-TEXT-STYLE-MAPPINGS` 没随失效清掉，见 2026-12-13
  「聊天输入后」条。）

- **2026-12-13 输入「继续」回车后闪退（fixed）**：聊天卡片装饰 pass 里
  `CHAT-COMPOSER-SYNC-TASK-BUTTONS` 会移动任务条动作按钮，`(setf
  sheet-transformation)` 触发 composer 重画，`:after` 又调装饰 pass，形成无界递归；
  用户 2026-12-13 现场是控制栈耗尽（`CHAT-DRAW-COMPOSER-DECORATION` →
  `CHAT-COMPOSER-SYNC-TASK-BUTTONS` → `REPAINT-SHEET` → …）。现在装饰 pass 加
  `*CHAT-COMPOSER-DECORATING*` 重入保护；任务条只在命中区真的变了时才同步按钮，
  相同命中区不再推下一轮。新探针 `check-composer-decoration-recursion`（**3/0**，
  假 task-bar 下只画一轮）；`check-task-bar-buttons` **6/0**；`make test`
  **383/0**；`EIKONAL_RUN=0 ./run.sh --source` **BUILD-OK**（0 own warnings）。

- **2026-12-13 lisp-master 改为「行动优先、直接回答」**：默认 persona 的第一行身份
  不变（状态栏仍是 `Lisp master`）；正文从「先读约定再提改动」改为「先读约定，然后
  直接查/改/跑，不要先讲计划」；`Output shape` 从
  `change → why → tradeoffs → check` 收成
  `result first → what changed → one-line evidence`，取舍只在被问时给；尾句保留
  「完整代码/答案进 final answer」，不再要求完整解释。其他 persona 不动；
  [chat.md](documentation/chat.md) 同步。验证：`chat-persona-prefix :lisp-master`
  含 `Act first` / `Output shape: result first`、旧 shape 已消失、label 仍
  `Lisp master`；`EIKONAL_RUN=0 ./run.sh --source` **BUILD-OK**。

- **2026-12-13 发消息后聊天面板被关 / minibuffer「Sheet ... is not grafted」（fixed）**：
  `561f8aab` 的 `DOCUMENT-SURFACE-REPAINT-FOCUS-PANE` 把「窗格未 graft」并进
  「退回整块重画」分支，于是对刚被聊天列收起/视图切换摘掉的 OLD/NEW pane 调
  `DOCUMENT-SURFACE-REFRESH`，直接报错；命令在重画里崩掉，聊天面板被关。
  现在未 graft 的文档窗格一律不画、答 `:PANE`；接回布局时 REDISPLAY 会整块重画。
  新探针 `check-focus-repaint-ungrafted`（旧代码 **2 红**，修后 **3/0**）；
  `check-focus-repaint-narrow` **7/0**、`make test` **383/0**。

- **2026-12-13 启动失败恢复（部分 fasl 缓存）**：清理 `_eikonal-fasl` 后如果 build
  被中断，或两个 build 抢写同一缓存，`eikonal.clim` 的 SDL2 FFI class 会缺失，
  表现为 `rect.lisp` 编译时报 **no class named EIKONAL.SDL2.FFI:SDL-POINT**、
  `BUILD-FAILED`。源码没有问题；清掉 `_eikonal-fasl`（保留 `.keep`）重跑即可。
  `run.lisp` 的 BUILD-FAILED 现在对这个条件额外打印清缓存提示。验证：清缓存后
  冷构建 **BUILD-OK**、热构建 **BUILD-OK（0 own warnings）**；离屏开窗
  （`SDL_VIDEODRIVER=offscreen`）SDL2 loop 启动、window shown，`--no-dev` 与
  `EIKONAL_REPL_SOCKET=0` 两种启动路径都正常。

- **2026-12-13 仓库清理与文档对齐（L1）**：清掉可重建的中间产物
  `_eikonal-fasl/`（约 200M）、`dist/`（8.7M）、仓库内 `.scratch/`、4 个散落
  `.fasl` 与 `__pycache__`；工作区 `.scratch/lead-fasl`（58M）一并清掉。
  归档 README 顶部 44 行重复列表改成 26 包的「包索引」表 + 独立「归档时间线」；
  主索引补 `error-surface.md` / `gui-packages.md` / postmortem，
  `releases/README.md` 补 1.0.0 与 1.0.0 演练并更新最后核对，
  `tasks/README.md` 直链 bug ledger。漂移修正：`dev/probes/README.md` 断链、
  `check-focus-protocol` 套件 292→536、动作空间 五档/六档→七档
  （2/3/13/22/7/10/3，含 `harness-mode.lisp` 头部）、`chat.md` / `status.md`
  补「自开发模式」顶栏口径。`check-doc-links.py` 扫描面扩到 `dev/**/*.md`，
  任务路径检查从 3 个硬编码名字改为通用（CHANGELOG 只查链接）。验证：清缓存后
  `EIKONAL_RUN=0 ./run.sh --source` **BUILD-OK**（48 own compile warning 均为
  既有；`harness-status` 的 3 条仍是既有的 ignored `INDEX`）、`make test`
  **383/0**、`check-doc-links.py` 通过（**75 份**）、全仓 Markdown 链接 **0** 断链。

- **2026-12-13 焦点写点审计基线拆分（工具修复）**：`check-focus-writes.py`（D5
  focus-target/可见性写点，基线 **4**）与 `check-focus-context-writes.py`（FM4
  context 写点，基线 **45**）原先共用 `dev/focus-writes.json`；后跑的 `--update`
  用 `total`/`by_file`/`categories` 覆盖 D5 的 `files` schema，`make
  focus-writes-check` 因此 KeyError。context 写点改用
  `dev/focus-context-writes.json`，D5 的 `dev/focus-writes.json` 恢复为 4
  （与 [focus-model.md](documentation/focus-model.md) §15 P4 记录一致）。
  验证：四个静态棘轮 `focus-writes` 4/4、`focus-context-writes` 45、
  `focus-port-writes` 0、`focus-rederive` 16 全部通过。

- **2026-12-13 聊天顶栏改为「自开发模式」，不再画 rdev / live（L1）**：自开发回路
  （`runtime-dev` / `runtime-dev-lite`）下 AI 状态栏的模式段从「标准模式」改成
  「自开发模式」，动作空间短标签 `rdev` / `rdev-l` 由它承担、不再单独画，LV1 的
  `live` 标签也不再画；非自开发档仍是「标准模式 / 极简模式」+ 英文短标签
  `read` / `act` / `rread`。编辑区展开时照旧收起模式，唯独自开发档保留
  「自开发模式」。后端 `CHAT-BACKEND-STATUS` 新增 `:self-dev`（`:action-space` /
  `:live-write` 字段保留）；默认 `:ai-status-segments` 去掉 `:live`，`:live` 段方法
  保留但恒返回 NIL，旧主题写死 `:live` 不会因无方法报错。
  `dev/checks/check-appearance-ui.lisp` 新增 4 项（自开发模式文本 / 短标签收起 /
  非自开发档保留 / live 不画），默认左段数 5→4。验证：
  `EIKONAL_RUN=0 ./run.sh --source` **BUILD-OK**（10 own compile warning 全是既有的
  style/redefinition；`harness-status` 那 3 条是既有的 ignored `INDEX`）；
  `check-appearance-ui` **44/0**。未在真实窗口截图验证。

- **2026-12-13 编辑区快速移动光标卡顿（fixed，离屏；活窗未验收）**：
  每个方向键都会走 `DOCUMENT-SURFACE-CARET-MOVED` → 强制重画 info 条 →
  `EDITOR-STATUS-SEGMENTS` → `BUFFER-MODIFIED-P`，而旧实现每次都构造整份
  `DOCUMENT-FORM` 再深比较。4006 节点文档 `BUFFER-MODIFIED-P` 实测 **13.7ms/次**
  （4000 行文本 19.8ms/次），RIGHT 中后段 p50 **11ms**、DOWN **25ms**，随文档
  线性变慢。`NOTE-BUFFER-SAVED` 现在在 `BUFFER-PROPERTIES` 记 O(1) 指纹
  （revision / change-generation / 撤销栈顶事务与编辑数 / 对象编辑 epoch），
  `BUFFER-MODIFIED-P` 先看指纹；撤销回保存点算未改（与
  `TREE-DOCUMENT-MODIFIED-P` 同一套）。没有指纹的旧对象/热装载仍退回深比较。
  修后 `BUFFER-MODIFIED-P` **0.000ms/次**，RIGHT p50 **5ms**、UP **6ms**、
  DOWN **19ms**（余下是渲染与折叠扫描，见 bug 页假设 4）。新探针
  `check-buffer-modified` 旧代码 **2 项红**（200 次询问 1549ms），修后 **11/0**
  （200 次 0ms）；真实 `.txt` 打开/插入/撤销返回 NIL/T/NIL 与旧语义一致。
  20k 节点文档还暴露出第二处 O(n)：`BLOCK-FOLD-RANGES` 即使没有折叠也
  `(%TOP-LEVEL-NODES document)` 复制整篇顶层节点，0.47ms/次、profile 占 35%；
  空折叠直接返回后 1000 次 0ms，20k 节点 RIGHT p50 **15→8ms**、UP **18→10ms**、
  DOWN **34→23ms**。新探针 `check-block-fold-cost` 旧代码 472ms/1000 次
  （阈值 100ms），修后 2/0。
  `make test-fast` OK、`make test` **383/0**；caret-point 17/0、caret-records
  16/0、chat-caret-repaint 14/0、cursor-damage 11/0、cursor-single-truth 20/0、
  document-undo-live 7/0、ui-state 15/0、document-context-live 9/0、
  autosave-startup OK；`EIKONAL_RUN=0 ./run.sh` **BUILD-OK**（0 own compile
  warnings）、`make smoke` **22/0**。未跑活窗 L3。详见
  [bug 页](documentation/archive/2026-12-archive-batch16.tar.gz)。

- **2026-12-13 UC2 binding 状态接入（完成；归档 batch12）**：把 UC1 的
  cursor/selection/goal 接进 FM4 的 binding 叶子，不重建 binding/port。
  `binding`/`binding-snapshot` 加 `anchor`/`selection-active-p`/`goal`/`marks`；
  `activate-binding` 的新叶子快照与 `%snapshot-binding` 都带状态，
  `%binding-from-snapshot` 恢复时写回 live cursor（location 不在这里回写）。
  `focus-context` 加 `selection-active-p`，快照/恢复不再从 `(consp selection)` 反推。
  新增 `focus-path-leaf-binding`/`focus-manager-binding`：active path 叶子 + live
  cursor → 只读 `binding`；`current-binding` 加 `eikonal` 方法，主编辑 frame 的
  `current-binding` 就是叶子；`adopt-frame :after` 激活主 pane，开窗即有叶子。
  GUI 的 pane 快照改读 live cursor 并同步子环境快照，修掉 isearch accept 后被
  `focus-leave` 恢复成搜索起点的回归；`isearch-focus-close` 在 manager leave 前
  刷新 pane。`platform-ui :focus :binding` 在编辑焦点报叶子，问题框 modal 优先。
  证据：`eikonal.focus/tests` 536/0；新探针 `check-focus-binding` 22/0；回归
  pane-manager 15/0、question 44/0、mx 11/0、isearch 19/0、os-focus 17/0、
  multi-frame 10/0、selection 40/0、caret-point 17/0；`make test-fast` 536/0、
  `make test` 383/0；port 写点 0、binding-stack 兼容引用 23 未增长、
  `eikonal.focus` 导出 428→441、context 写点 43→45（goal 1→2，新写点是
  binding 快照恢复）。未跑活窗 L3、`make smoke`。

- **2026-12-13 中间文件清理 / batch11 归档 / 文档对齐**：CG6、FM4、UC1 三份已完成
  任务页打包进
  `documentation/archive/2026-12-archive-batch11.tar.gz`，从 `tasks/` 移除并在
  archive README 补索引与现行替代；`tasks/README` 改为只维护队列/规则，不再复制
  已完成任务表。清理工作区与 checkout 的临时件（旧 repo 拷贝、build/test 日志、
  PPM/PNG 截图、缓存目录、两个 per-task fasl 缓存）约 1.2GB；EM4 任务页引用的
  `.scratch/em4/live/{sample.lisp,window2.png,window3.png}` 保留。文档状态对齐到
  FM4 completed（port 写点 0、`eikonal.focus` 导出 428）、CG6 caret/selection 已在
  decoration 层、UC1.8 拆 UC2 且 FM4 binding 已就绪；`focus-model`/
  `interaction-state`/`focus-state-machine`/`caret`/`status`/`README` 的过期状态行
  一并修正。新增按需探针 `dev/probes/check-doc-links.py`（当前文档相对链接与
  已归档任务路径引用；不是门禁）。

- **2026-12-13 FM4 F4.7 静态审计/文档（完成，带偏差；FM4 收口）**：新增
  `check-focus-context-writes.py` 棘轮（context 25 / active-id 8 / active-path 8 /
  owner 0 / goal 1 / chat-focus 1 = 43），active 写点全在 manager；port 写点
  保持 0。`focus-manager` modal-stack 改为 active-path 派生；help/temporary
  owner 栈删除并改为 UI 标志派生。新增 `check-focus-binding-legacy.py`
  棘轮，binding-stack 兼容引用基线 23。接受偏差：binding-stack 保留为叶子
  绑定兼容缓存，不再作为 active path；活窗 L3 未跑。FM4 整体收口（带偏差）。`focus-model` C4/C19/C30 置 done、C3/C7/C11 置 partial、导出 428，
  `interaction-state`/UC1 的 focus 口径同步。未完成：删/降级
  `focus-frame` binding-stack；`focus-manager` modal-stack 与 help/temporary
  owner 栈已降级/删除；活窗 L3 未跑。

- **2026-12-13 FM4 F4.6 path 事务 / queue / deferred（完成，纯层）**：
  `focus-plan` 带 `from-path`/`to-path`/`projection-status`，manager 记
  `last-plan`/`last-transition` path；`focus-queue-request` 支持合并、目标删除/
  过期丢弃；`apply-focus-path-plan :projection :deferred` + `repair-projection`
  下一帧修复且下一次 transition 前先 repair。`eikonal.focus/tests` 504/0；
  新探针 `check-focus-queue` 4/0、`check-focus-degraded` 6/0；transition 16/0，
  protocol 23/0（导出基线 428）。偏差：damage/scroll/IME 只记录不执行，
  binding-stack 仍在，F4.7 清理。

- **2026-12-13 FM4 F4.5 binding 叶子 / 策略合成（完成，带偏差）**：
  `focus-context` 加 capabilities/IME/pointer 声明；新增
  `focus-path-owner`/`focus-path-command-table`/`focus-path-ime-policy`/
  `focus-path-pointer-policy`/`focus-path-capabilities`/`focus-path-policies`
  沿 active path 合成（最近覆盖 + capabilities 交集）。`focus-target` 先取
  path 策略，modal 的 command-table/owner 不再独立。`eikonal.focus/tests`
  487/0；focus-unification 33/0，question/mx/isearch/ask-form/modal/pane 探针
  不回归。偏差：旧 binding-stack 与 help/temporary owner 栈仍在，F4.6 收口。

- **2026-12-13 FM4 F4.4 pane/frame/history + port focus（完成）**：
  `frame-focus-state` 与 `frame-visibility` 拆分（active/inactive vs
  visible/obscured/minimized/hidden），`frame-accepts-key-p` 要求两者同时成立；
  iconify/disable/enable 只改 visibility。eikonal 全部 port focus 写点改调
  CG6.5 `activate-sheet-input-focus`，`check-focus-port-writes --strict` 基线
  13→**0**。snapshot/restore 增加 `text-cursor-goal`，A→B→A 恢复
  location/selection/goal。`eikonal.focus/tests` 473/0；pane/multi-frame/os/
  isearch/mx/question/ask-form/focus-history 探针不回归。overlay/sheet 与
  resize/DPI reanchor 仍留后续。

- **2026-12-13 FM4 F4.3 modal layer（纯层完成）**：`focus-push-modal`/
  `focus-pop-modal`/`focus-reanchor`；push 快照 base-path、parent=push 叶子、
  anchor 独立；pop 恢复 base leaf 并注销 modal；modal LIFO、modal 里 enter scope、
  scope 里 push modal。`focus-enter` 对 `:modal` 自动补 base-path；
  `frame-focus-modal-enter` 加 `:anchor`。`eikonal.focus/tests` 470/0，
  `check-focus-modal-layer` 9/0；modal-manager/pane-manager/ask-form/ask-pane 不回归。
  overlay/sheet 生命周期与 resize/DPI reanchor 留 F4.4。

- **2026-12-13 FM4 F4.2 scope 代数（纯层完成）**：`navigable-key`/`focus-scope-key`；
  `focus-enter-scope`/`exit`/`suspend`/`resume`/`reconcile` + `focus-prune-ephemeral`；
  enter 快照 parent、同 key 复用挂起 child、exit 恢复 parent、reconcile 按 revision
  映射/剪枝。`eikonal.focus/tests` 451/0，`check-focus-scope-algebra` 8/0；scope/
  environment/table/formula 探针不回归。GUI pane manager 自动 enter scope 与
  modal reanchor 留后续。

- **2026-12-13 FM4 F4.1 context/registry/active path（完成）**：`eikonal.focus`
  新增不可变 `focus-state` / `focus-path`（含每层 state 快照、`focus-path=`、
  `focus-state=`、`focus-context=`）；`focus-context` 加 key/modal-anchor/
  base-path/lifetime/generation/goal；manager 加稳定 key 索引、重复 key 报错、
  `focus-find-context-by-key`、`focus-manager-path`、`focus-prune-ephemeral`；
  `binding`/`binding-snapshot` 加 context-id。`eikonal.focus/tests` 432/0，
  `check-focus-context` 26/0，`check-focus-protocol` 23/0（导出基线更新），
  已有焦点探针不回归；F4.2 scope 代数未开工。

- **2026-12-12 CG6 CLIM 投影运行时（完成，带偏差；eikonal 对接随 UC1.6/1.7）**：
  CLIM 侧落 `queue-repaint`/`damage-sheet` 唯一 damage 队列、`projection-pane-mixin`
  与 8 个 projection 泛型、decoration role 层、interaction target、focus routing
  API；eikonal 的局域重画改入 CLIM 队列，删 `SURFACE-REFRESH-EVENT` 与
  GUI 侧的 `medium-clipping-region`/`with-sheet-medium` 直写。UC1.6/1.7 在本条之后
  接上 `document-focus-view` 与 caret damage adapter；CG6.3/6.4 再把 caret/selection
  迁到 decoration、`projection-hit-test` 返回 interaction target（见下一条）。
  CLIM 套件 2216/2216，eikonal `make test` 383/0、`make smoke` 22/0；未跑活窗 L3。
- **2026-12-12 CG6.3/6.4 decoration + interaction target 落地（完成）**：
  eikonal 的 caret/selection 不再录进 content history，改走 CLIM decoration 层：
  selection 是 under 层（正文下），caret/preedit 是 over 层（正文上）；
  `set-pane-decorations` 一次替换整层，旧/新矩形一起 damage；IME 锚点由安装
  caret decoration 时上报。`projection-hit-test` 返回 `interaction-target`
  （value 是 focus cursor），指针按下走 `dispatch-interaction-target`；
  presentation target 返回 `:PRESENTATION`，不抢 translator。`records` 报告同时
  列出 history highlights 与 decoration 角色。探针：caret-records 16/0、
  caret-roles 13/0、paint-concurrency 7/0、chat-caret-repaint 14/0、
  interaction-target 9/0、CLIM decoration 10/0；`make test` 383/0、
  `make smoke` 22/0。未跑活窗 L3。
- **2026-12-12 UC1.4 选区 + goal 唯一（完成）**：
  `focus:cursor` 加 `selection-active-p`、`text-cursor` 加 `goal`；
  `document-view-state` 删 `%selection`/`%mark`，mark/selection 由 cursor anchor
  派生；`document-site` 用可写 mark 代理映射 anchor/active/goal，mark ring 存
  clone 快照；surface/pane mark 与 goal 都是 session cursor 的投影；
  `editor-edit-apply` 映射 anchor/active/goal。`check-selection-single-truth`
  40/0；caret/view/undo/chat 探针全绿；`make test` 383/0。
- **2026-12-12 UC1.5 指针可跳转 + 子环境单入口（完成）**：
  document 的 `navigable-focus-mode` 报 `:read-only`；独立 view state 懒建
  detached cursor（修公式 headless 测试）；公式方向键先走
  `document-surface-focus-move`/`navigable-focus-move (:token)`，
  `inline-object-move` 降为内部实现。`check-pointer-coverage` 73/0、
  `check-child-focus-routing` 16/0、跨仓 formula navigable 12/0。
- **2026-12-12 UC1.6 投影几何 + 命中（完成）**：
  新增 `document-focus-view`（唯一几何/命中实现者），实现 focus 的 `view-*` 协议
  与 CLIM `projection-*` 转发；`document-surface-pane` 继承
  `projection-pane-mixin`；caret rect 改为 view geometry 的薄包装；document/table
  的 `navigable-hit-test` 接上。`check-projection-total` 7/0、
  `check-cursor-single-truth` 20/0。
- **2026-12-12 UC1.7 投影 damage（完成）**：
  caret 移动的 dirty 改由 `make-cursor-delta-between`/`damage-between` 产，选区
  变化按旧/新位置 span 精确补；统一交 CG6 `damage-sheet`。新增
  `check-cursor-damage` 11/0；repaint/caret/chat 回归全绿。
- **2026-12-12 UC1.8 拆成 UC2**：FM4 binding 叶子未开工，本任务不新增
  binding/port 写点；L2 焦点绑定未统一。
- **2026-12-12 UC1.9 收口**：UC1 任务页 §8 记录 UC1.4–1.9 的文件/数字/偏差；
  `tasks/README`、`documentation/README` 同步状态；新增/扩展探针见各切片。
  最终结论：可编辑文本路径的 document/cursor/selection/projection 已统一，
  L2 焦点绑定留给 UC2；未跑活窗 L3。
- **2026-12-12 UC1.3 一个 view 一个 live pointer（完成，带偏差）**：
  `current-cursor` 现在返回 session 的 live cursor（无 session 才回 buffer
  `edit:point`）；删除 `%caret-cache` 与 `%session-sync-buffer-point`/
  `%session-sync-focus-cursor`，`make-document-session` 创建时就建好 cursor，
  `view-state-caret` 只读写 cursor 的 location。GUI 的 19 个 `gui-caret`
  `edit:point` 读点全部迁到 `current-cursor`/`current-buffer-cursor`（completion/
  comment/indent/isearch/query-replace/eval/help），`com-move`（C-a/C-e/M-e/M-a
  等）在 document surface 上移动 session cursor 并走
  `document-surface-apply-caret`。`check-cursor-reads` 基线 72→55，
  `gui-caret` 19→0，`--target gui-caret` 通过。新增 `check-view-pointer`（同
  buffer 两窗格各自 cursor/A→B→A/后台编辑）8/0；`check-caret-point` 契约改为
  caret == session cursor 并加“挪 point 不影响 GUI caret”负控制（17/0）；
  `check-cursor-single-truth` 20/7（GUI same-object 已绿）。偏差：选区仍走
  pane mark + view-state（UC1.4）；`com-move-display-line` 与旧 line-view/表格
  point 命令留 UC1.4 的 site 收敛。验证：`make test` 383/0、`test-fast` 全绿、
  `EIKONAL_RUN=0 ./run.sh` EXIT=0；未跑 smoke/活窗 L3。
- **2026-12-12 EM1 eval 工作树改动入库**：`dev/agent-eval/bugfix/run-turn.lisp`
  增加 `EM1_READ_MAX_BYTES` 并透传到 tool-result pruner policy（用户要求与
  UC1.3 一起提交；不是 UC1 逻辑）。

- **2026-12-12 UC1.2 指针代数 + 单位 parity（完成，带偏差）**：
  `eikonal.buffer:document-cursor` 改为 `eikonal.focus:text-cursor` 的兼容子类
  （删 document/%position 槽，document 从 `navigable-document` 派生，position
  setter 折 canonical）；`edit:point` 与 `session-focus-cursor` 现在同类，
  `(typep (edit:point buffer) 'eikonal.focus:text-cursor)` 成立。
  buffer-storage 增加 `eikonal.focus` 依赖（focus 仍是零依赖叶子，无环），
  `make systems`/`make index` 已重生成。新增 `focus:navigable=`/
  `navigable-identity`：table wrapper 按根 document + :table + path 比较，
  同一 cell 两次 `location=` 稳定；`location=` 同时改用 `position=`。document 的
  navigable 支持 11 个单位（edit 10 个 + `:line-start`），`:line` 两边都保留列、
  `:line-start` 另立，page 显式不支持；parity 探针重写为 1025 项全绿。
  偏差：GUI WB1 词边界 provider parity、formula token 的显式 scope identity
  留 UC1.5；`navigable-focus-mode` 只读仍报 :caret；`session-focus-cursor` 仍
  每次重建 location（UC1.3）。验证：`make test` 383/0、`test-fast` 全绿、
  `EIKONAL_RUN=0 ./run.sh` EXIT=0；未跑 smoke/活窗 L3。

- **2026-12-12 UC1.1 内容权威源收口（完成，带跨仓偏差）**：UC0 审计红基线
  （`check-document-content-truth` 27/3）收口到 31/0 绿。`tree-document-text-index`
  的失效键从 `document-revision` 改为 revision + `document-edit-epoch`（命令事务里
  节点已变、revision 未提交时不再返回旧长度）；`%map-annotations` 不再为投影文档
  （text-buffer）写 `%annotations` 死槽，decorations 是唯一 annotation 存储；
  新增 `document-projection` provenance（默认 NIL，chat 投影标 `:builder`），
  `make-read-only-session` 对投影选 `:builder` backend（`:builder` 写入仍被
  `DOCUMENT-IMMUTABLE-ERROR` 拒绝）。模型合同落进 `model-and-interaction.md`：
  §1.1 状态所有权表 + I10–I14（`caret.md` 的 I10/I11 注明是本地编号）。
  偏差：`.md` 的 `:raw`/`:plain`/整文件 `source` 是跨仓第二份文本，UC1 只记录、
  单独开 `eikonal.markdown` 窗口；M1 结论因此是“audited + 合同落盘”，不是
  “content unique 已完成”。formula/image/link identity 只做静态审计，runtime
  探针留 UC1.5。验证：`make test` 383/0、`make test-fast` 全绿、
  `check-document-content-truth` 31/0；未跑 smoke/活窗 L3。

- **2026-12-12 FM3 ASK-PANE 自绘表单完成（带偏差，F3.0–F3.6）**：纯层
  `ask-form` 字段模型/`:field` navigable/form-cursor；`ask-pane` 改为
  `sheet-overlay application-pane` 自绘垂直表单（焦点环/caret/IME 锚点/错误行/
  OK-Cancel、CJK 像素截断）；键/指针在 port 线程排队、frame 线程编辑；提交/
  强制校验/取消/超时走 `ask-form-submit`；所有 `ask-pane` 调用方审计为默认
  路径，`ask-fields`/`ask` 留 accept-values 兼容。探针 `check-ask-form` 29/0、
  `check-ask-form-pane` 18/0；入库 `dev/tools/live-ask.{sh,py}`，Wayland 活窗
  冷启动开表单→键入 hello→Enter 提交→回调结果 + 两张截图。偏差：OS 级
  Mutter 键注入遇 `Session creation inhibited`，活窗未逐项跑 Esc/校验/超时/
  点击（离屏探针覆盖）；一次瞬态 font FD-stream 重画 flake（重跑干净）。

- **2026-12-12 FM1 收口（完成带偏差）**：FM1.7.8 逐条核对 §9.2 六条——运动
  一个实现、问题/caret record role、读循环路由、DPI 防抖与 L3 helper、表单归属
  成立或有明确偏差；全量 `test` 383/0、`test-fast` OK、`smoke` 22/0、
  `focus-acceptance` 全绿。偏差：caret 直写阶段值 28（目标 ≤10）、活窗 L3 矩阵与
  真实缩放变化未跑、`:mark`/问题框 IME/1000+ 候选真实 overlay 未做、smex 读循环
  未统一、1 个 port focus 回退写点。FM1 标 completed（任务页 FM1.7.8 节），7.7 由 FM3
  维护。

- **2026-12-12 FM2 S4b/S4c 子环境焦点（完成带偏差）**：位置派生 scope
  （`eikonal.focus:navigable-at` + 优先级 provider、`navigable-document`、
  `navigable-focus-summary`）、`table-navigable`（:cell/:row/:column/:table、
  首格首叶默认落点、state/restore、只读）、`formula-navigable`（跨仓
  `eikonal.math`，:token/:subexpression、可逆移动包装、priority 30、失效快照
  不复活编辑器）、GUI 唯一的 `document-surface-focus-move`（Tab/Shift-Tab，
  最后一格退出到表后）、`editor {op:"state"}` 每 pane `:scope`（schema 3→4）、
  只读统一查询。探针：scope 17/0、table 25/0、tab 9/0、formula 17/0、
  child-restore 12/0、math navigable 12/0、ui-state 15/0；`make test` 383/0、
  focus-acceptance 全绿、smoke 22/0。偏差：hit-test 未实现、GUI 方向键仍走
  math 的空间 `inline-object-move`、`:script` 未接、只读 session 不反映、
  非矩形行未覆盖、活窗 L3 未跑、只读输出留 FM2.3；见任务页 §9。

- **2026-12-12 FM1.7.0–7.6 焦点收口**：重基线（test 383/0、focus-acceptance
  全绿）；GUI 运动去重（删 6 个 document-cursor `edit:move` 方法，WB1 经
  `document-word-boundary-provider` 注入，`check-cursor-motion` 39→53/0）；
  caret 直写 49→28（阶段目标 ≤30）；对象命中走 cursor/gap
  （`check-object-hit-test` 11/0）；caret record role（`:caret-inactive`/
  `:preview-caret`，`check-caret-roles` 13/0）；port focus 单一入口 14→13 +
  isearch 键序列 fuzz（19/0）；桌面缩放 5s 轮询 + 2 次防抖
  （`check-ui-scale-poll` 9/0）与 `dev/tools/mutter-keys` 注键工具入库。
  偏差：真实活窗 L3 矩阵未跑、smoke 之外的 WM/IME 未验；详见 FM1 任务页 §8/§9.

- **2026-12-12 FM1 重新规划（DC1 后）**：FM1 原有 FM1.0–FM1.6 主体完成，剩余不再
  按原编号续做，统一收进 FM1.7.0–FM1.7.8：重基线、GUI 运动去重（DC1 后续）、
  caret 直写 49→≤10、对象命中/preview、问题/picker 的 record role+IME+局部 damage、
  读循环统一、OS DPI/WM + 入库的 L3 harness、收口。已确认：ASK-PANE 自绘表单
  拆为 FM3（FM1 不把它当门槛）、cursor-writes 分两阶段 ≤30→≤10、FM2 per-frame
  作为基线、L3 固定 XWayland + Mutter。三条线（FM1 模型/消费者、FM2 manager、
  FM3 表单）不合并任务文件，只共用 L3 harness/回归/棘轮。完成判据、顺序与线间
  关系见 `documentation/tasks/2026-12-12-FM1-focus-pointer-model.md` §9；
  FM3 规划见 `documentation/tasks/2026-12-12-FM3-ask-pane-form.md`。

- **2026-12-12 DC1 纯层 document cursor 运动基底**：新增
  `code/buffer/storage/document-motion.lisp`（canonical gap、character/line/
  buffer 边界、word/sentence/paragraph、`document-position-move` 单位分派、
  detached/unsupported-unit 条件）；`document-cursor-move.lisp` 重写为
  item/line/semi-line/line-boundary/buffer/semi-buffer/buffer-boundary 全走引擎，
  `cursor-same-p`/`cursor-before-p` 改成 canonical gap；补
  `apply-from-cursor`（按 item 步数，不做固定端点）、`map-items`、`items`、
  `(setf items)`、`compute-region-arguments`、document-cursor 的 `delete`
  （覆盖 text.editing 的 prose 端点实现）；`document-focus-navigable.lisp` 的
  character/word/line/paragraph 改委托同一引擎。新探针
  `check-document-cursor-units` 546/0（红前 201 失败）、
  `check-document-cursor-parity` 313/0、`check-document-motion-fuzz` fuzz 1000
  步 0 失败 + 1MB 文档 item 10k p95 10µs / word·paragraph p95 30µs；
  `check-document-navigable` 26/0、`make test` 383/0、test-fast 414/0。
  偏差：line 的列保留 vs focus 行首差异、paragraph forward 与 GUI「本段末」不同、
  tree line 与 GUI 去重未做，见
  `documentation/tasks/2026-12-12-DC1-document-cursor-pure-motion.md` §7.3。

- **2026-12-12 FM2 全局焦点管理器**：`code/focus/manager.lisp` 新增
  context registry + modal LIFO + 有界 history + activate/enter/leave/
  back/forward/sync-tree/事务回滚，`eikonal.focus` 补子环境协议
  （focus-move/hit-test/focus-state/clamp，unit 扩 row/column/token/script）；
  GUI frame 接 pane manager（A→B→A 真恢复 session caret，关闭 pane 无悬空），
  question/I-search/M-x/ASK-PANE 的 enter/leave 记进 modal 栈；`document`
  实现 character/word/line/paragraph navigable，纯层 text-cursor 的
  cursor-move 会动。`eikonal.focus/tests` 414/0；新探针 manager 33/0 /
  history 20/0 / environment 31/0 / shadow 20/0 / pane 15/0 / modal 22/0 /
  document-navigable 26/0。偏差：manager per-frame、restore-target 保留、
  真实表格/数学适配器与 S5 清理未做、活窗 L3 未跑，见
  `documentation/tasks/2026-12-12-FM2-global-focus-manager.md` §9。

- **2026-12-12 活窗输入通道与 L3 证据**：xdotool XTEST 不送达 XWayland；改用
  Mutter RemoteDesktop `NotifyKeyboardKeysym` 后可真实键入。活窗 M-x 候选/过滤/
  Esc 与聊天输入键入通过并附截图；ASK-PANE 表单仍只注册 1 个 query、TAB/M-n
  不可用、取消崩溃，附截图。

- **2026-12-12 活窗 L3：modal 焦点修复 + ask-pane 表单阻塞**：OS focus-gained
  恢复目标先看 modal overlay pane，修掉 ASK-PANE/问题框焦点被抢；`check-ask-pane`
  12/0。活窗实测 ask-pane 的 accept-values 表单仍重画报错、字段挤行、M-n/点击
  不聚焦、取消崩溃，FM1.2 表单字段焦点仍是阻塞项。

- **2026-12-12 验收组补齐 caret/多 frame**：`make focus-acceptance` 增加
  caret-records/escape/spelling/cell-involution 与 multi-frame-focus；验收组全绿。

- **2026-12-12 FM1.3 第四片：inactive frame 丢弃键盘事件**：top-level sheet 的
  key-press `:around` 检查 `frame-accepts-key-p`，非 active frame 直接返回；
  `check-multi-frame-focus` 10/0 直接投键验证 inactive 不计数、active 计数。

- **2026-12-12 FM1.5 第十七片：运行时 UI scale/DPI 重排**：新增
  `refresh-ui-scale`（缩放 +base-font-size+、重装字体、失效 surface 布局）；
  `check-resize-caret` 11/0 增 DPI 1.5 步骤（先清 :prose profile），caret/IME
  坐标重算，连跑稳定。真实 OS DPI 事件自动接线仍未做。

- **2026-12-12 验收复跑**：`make focus-acceptance`、`make test`、`make smoke`
  全绿；复跑记录写进任务页。仍不等同活窗 L3/IME 验收。

- **2026-12-12 FM1.5：legacy 直写文件标注**：21 个仍有 caret/point 直写的文件
  末尾加 `FM1-LEGACY` 标记；`check-cursor-writes.py --strict` 除了棘轮还检查
  legacy 文件必须带标记。基线仍 49。

- **2026-12-12 FM1.4 第十五片：历史搜索 current-index 派生自 cursor**：
  去掉局部 current-index，用局部 (index)/(set-index) 读写 binding list-cursor；
  历史搜索的当前消息只有 cursor 一个真相。`check-isearch-history-focus` 10/0。

- **2026-12-12 FM1.4 第十四片：历史搜索 query 未绑定修复 + 命中同步 cursor**：
  `isearch-history-document` 从没绑定 `query`，第一次按键就退出；补上后，
  current-index 同步到消息 list-cursor（无匹配 -1）。`check-isearch-history-focus`
  10/0：两条消息、查询 "target" 命中消息 1，cursor == 1。

- **2026-12-12 DPI 动态变更仍不可用**：实测 `(setf *ui-scale* 1.5)` +
  `apply-appearance` + relayout 后 caret/IME 坐标不变；DPI 不是只改变量就能生效，
  需要显式布局/字体失效路径。任务页已记录，未改产品代码。

- **2026-12-12 FM1.2：失焦清理 IME 锚点**：OS focus-lost 时 remhash frame 的
  IME 锚点，避免 composition 取消后还报旧坐标；`check-os-focus` 17/0 增断言。

- **2026-12-12 FM1.4 第十三片：历史搜索 binding cursor 是消息 list-cursor**：
  history isearch 的 binding cursor 从 session text-cursor 换成每条消息一行的
  list-cursor；`check-isearch-history-focus` 8/0。命中索引同步仍未做。

- **2026-12-12 焦点验收组扩展 + theme 探针去脆**：`make focus-acceptance` 增加
  历史 isearch、dormant caret、resize、external-document 四组；resize 探针的
  theme 变化改为按当前 body-font-size/body-padding 取反值，不再依赖固定 30，
  连跑稳定 9/0。验收组全绿。

- **2026-12-12 焦点验收组 + port 写点基线修正**：Makefile 新增
  `make focus-acceptance`（protocol/unification/transition/question/isearch/mx/
  caret-point + 三个棘轮）；`check-focus-port-writes` 把 isearch 的 2 个 binding
  写点归类，基线 12 → **14**（不是增长，是补分类）。

- **2026-12-12 FM1.4 第十二片：对话历史 isearch 走 binding**：
  `isearch-history-document` 打开 `:isearch` binding、用 `read-focus-gesture` 读键，
  Esc 关闭；新探针 `check-isearch-history-focus` 7/0。当前消息仍是局部 index。

- **2026-12-12 验收探针接线**：`dev/probes/run-all.sh` 补上
  `check-caret-point/-records/-escape/-spelling/-cell-involution`，FM1.5 验收清单
  里的 caret 探针不再只在单跑时可见。

- **2026-12-12 FM1.4 第十一片：M-x 从 binding event-target 读键**：GUI 在
  frame adopt 时向 smex 注入 `read-focus-gesture`/`unread-focus-gesture`，smex
  循环改用它们；`check-mx-focus` 11/0 增钩子断言。对话历史 isearch 仍直接读键。

- **2026-12-12 M-x 探针竞态修复**：`check-mx-focus` 之前在主线程只看
  `*result*` 非空，可能读到写了一半的 plist（`selected-before` NIL）；现在命令
  末尾置 `:done t`，主线程等 done。10/0 连跑稳定。

- **2026-12-12 FM1.4 第十片：isearch 从 binding event-target 读键**：新增
  `read-focus-gesture`，document/buffer isearch 主循环不再自己问 isearch-pane；
  对话历史 isearch 仍直接读键。`check-isearch-focus` 15/0、make test/smoke 全绿。

- **2026-12-12 FM1.5：主题字号突变也重算 caret/IME**：`check-resize-caret`
  9/0 增 `:body-font-size 30` 主题切换，IME x 从 123 变 132；resize/font/theme
  三类布局突变都有证据，DPI 仍未验。

- **2026-12-12 FM1.5 第十六片：kill-ring 来源定位走 session caret**：
  `open-kill-ring-origin` 在来源缓冲区已显示时用 `session-set-caret`，纯 buffer
  才退回 point；直写棘轮仍 49（fallback 保留）。

- **2026-12-12 FM1.5：字体变化也重算 caret/IME**：`check-resize-caret` 7/0
  增“换 :prose 字体后 caret rect 有效、IME y 从 73.128 变 71.128”；resize +
  font 两类布局突变都有证据，theme/DPI 仍未验。

- **2026-12-12 FM1.5 第十五片：resize 后 caret/IME 重算**：新增
  `check-resize-caret` 5/0——长行从 1120×910 缩到 640×480 后，caret rect 与
  editor state 的 IME 锚点都按新布局重算，没有旧坐标。theme/font/DPI 仍未验。

- **2026-12-12 FM1.5 第十四片：外部 document 提交也映射 session**：
  `document-transaction-commit :after` 调 `map-document-sessions`（用事务 owner
  跳过发起者），绕过 session-edit 的直接编辑也能 clamp 休眠 caret。新探针
  `check-external-document-map` 2/0。

- **2026-12-12 FM1.5 第十三片：编辑/undo 主动映射休眠 session**：
  document→sessions 弱键注册表；session-edit :after / undo / redo 后
  `map-document-sessions` 把其它 session 的越界 caret 主动 clamp。
  `check-dormant-caret` 7/0 断言读之前的 view-state 已经合法。

- **2026-12-12 FM1.5 第十二片：休眠分窗 caret 越界 clamp**：`session-focus-cursor`
  检查 raw position 的 index/offset 是否超出当前节点；超出就退回合法末尾，不再让
  canonical 静默夹到开头。新探针 `check-dormant-caret` 6/0：共享 document、活动窗
  删字后休眠 `0:3` clamp 到 `0:2`。编辑/undo 的主动通知仍未做。

- **2026-12-12 FM1.5：坏 caret clamp 到合法末尾**：`%safe-document-end-position`
  取末文字节点末尾/末尾缝隙，替代原来的 0:0 兜底；`check-text-pane-focus` 24/0
  断言 `99:0` 读成 `(0,3)`（文本末尾）而不是开头。

- **2026-12-12 FM1.2/FM1.6：picker CJK/RTL 标签纯层测试**：新增
  `check-picker-i18n` 4/0——中文/日文/希伯来/阿拉伯标签在 list-navigable/
  list-cursor 中保留，next/环绕后标签身份不变；不验字体/RTL 排版。

- **2026-12-12 FM1.5 第十一片：坏 caret 读取时 clamp**：`session-focus-cursor`
  读时 canonicalize 失败退到文档开头；`check-text-pane-focus` 23/0 增“99:0
  clamp 到 0:0 且行/列合法”。只做读时兜底，编辑/undo 的主动映射仍未做。

- **2026-12-12 FM1.5：caret/point 棘轮排除合法写入口**：`check-cursor-writes.py`
  不再把 session setter/surface set-caret 包装算进 legacy；基线 53 → **49**，
  剩余是 isearch legacy、word-motion/indent、help/kill-ring 等。

- **2026-12-12 FM1.5：caret/point 直写棘轮**：新增
  `dev/probes/check-cursor-writes.py` 与基线 `dev/cursor-writes.json`（total 53，
  含 view-state-caret/edit:point/move-cursor-to-line）；`make cursor-writes` 列清单，
  `cursor-writes-check` 只降不升。

- **2026-12-12 FM1.2 IME 锚点跟踪断言**：`check-text-pane-focus` 21/0 增
  “IME rect 随 caret 移动变化”（before 42.0 → after 33.0），确认 editor state
  的上报不是静态值。

- **2026-12-12 FM1.2：IME 锚点进 editor state**：caret 位置上报时记录
  pane/rect，`editor {op:state}` 新增 `:ime {pane, rect}`（schema 2→3）；
  `check-text-pane-focus` 20/0 断言锚点 rect/pane。真实 composition/候选窗仍需
  活窗验收。

- **2026-12-12 FM1.5 第十片：问题框 cursor 事务**：问题框打开时对 list cursor
  begin-transaction，取消 rollback、确认/选行 commit；`check-question-focus`
  44/0 增“打开时 active、取消后关闭”。

- **2026-12-12 FM1.2 表单阻塞点细化**：实测 CLIM accept-values 的换字段键是
  M-n（av-next-query，不是 Tab）；ask-pane 打开后 port focus 是 ask-pane，但
  M-n 没被 command table 接住，`queries` 仍只有 1 个、selected-query NIL。
  任务页阻塞说明已更新；不改行为。

- **2026-12-12 FM1 状态汇总**：任务页新增“剩余工作与阻塞”，明确 FM1.2 表单字段
  焦点（CLIM accept-values 无稳定当前字段 API）、FM1.3 真实 WM/L3、FM1.4 私有
  read-gesture 循环、FM1.5 对象命中、IME 活窗验收仍未完成；已完成项与探针数字
  一并列出。

- **2026-12-12 FM1.4 第九片：buffer 路径 query/last-match 归 binding**：
  `isearch-buffer` 去掉局部变量，symbol-macrolet 绑定到 binding 槽；document
  探针 15/0、make test/smoke 全绿。buffer 路径暂无独立探针。

- **2026-12-12 FM1.4 第八片：last-match 归 binding**：`isearch-focus-frame` 增加
  `last-match`，document 路径 symbol-macrolet 同时绑定 query/last-match；
  `check-isearch-focus` 15/0 增 last-match == 6 断言。buffer 路径仍是局部。

- **2026-12-12 FM1.4 第七片：document isearch query 存进 binding**：document
  路径用 `symbol-macrolet` 把局部 `query` 绑到 `isearch-focus-query`，labels
  (show/refresh/search-now) 全部读写 binding 槽；check-isearch-focus 14/0 仍通过。
  buffer 路径与 last-match 仍是局部。

- **2026-12-12 FM1.5 第九片：拖选走 hit-test cursor**：新增
  `document-surface-position-and-prefix-at-pixel`（内部经 cursor 取
  location/prefix），`document-surface-drag-to` 两处 gap 命中改用它；
  `check-text-pane-focus` 18/0 增拖选 caret/cursor 一致与 mark 断言。

- **2026-12-12 FM1.5：点击 cursor 一致性断言**：`check-split-pane-focus` 24/0
  增“点击后的 caret 与 `document-surface-cursor-at-pixel` 的 location 一致”，
  覆盖上一片的 click→cursor 集成。

- **2026-12-12 FM1.4 第六片：isearch query 归 binding**：`isearch-focus-frame`
  增加 `query` 槽，打开时清空、字符/Backspace 更新同步；`check-isearch-focus`
  14/0 增输入 "bet" 后 binding query 断言。搜索循环仍用局部变量。

- **2026-12-12 FM1.5 第八片：点击走 hit-test cursor**：`document-surface-click`
  的文本分支改用 `document-surface-cursor-at-pixel`，cursor 的 location.position
  交给 `document-surface-apply-caret`；该函数同时返回 prefix。split/caret/
  question/completion/transition/text 探针与 `make test`/`make smoke` 全绿。

- **2026-12-12 FM1.5 第七片：hit-test cursor 入口**：新增
  `document-surface-cursor-at-pixel`，像素命中直接返回 text-cursor（navigable =
  session document）。`check-caret-point` 18/0 增 2 条。click/拖选尚未改用该入口。

- **2026-12-12 FM1.4 第五片：补全 async-session**：`completion-session` 的
  `pending`/`token` 裸槽改成 `eikonal.focus:async-session`，pending/token 变派生
  访问器；request 用 `async-session-begin` 拿 generation，deliver 用
  `async-session-settle` 落定，出错/收会话 cancel。`check-completion-focus` 16/0。

- **2026-12-12 FM1.6：isearch 不再用 present-window 二次推导**：`isearch-pane`
  只从 `document-surface-focus-pane` 取窗格；没有焦点就不搜。二次推导棘轮
  total 17 → **16**（`make focus-rederive-check` 基线已更新）。

- **2026-12-12 FM1.5 第六片：通用 session caret preview API**：
  `cursor-transaction-active-p` 公开（导出面 260）；base 新增
  `session-preview-caret` / `session-commit-caret` / `session-rollback-caret`，
  第一次 preview 在 session cursor 上开事务，rollback 回预览前。
  `check-text-pane-focus` 16/0 增 preview/rollback/commit 六条断言。

- **2026-12-12 FM1.5 第五片：isearch 预览事务共用 session cursor**：
  isearch（document/buffer 两路）不再另造 text-cursor，begin/preview/commit/
  rollback 都落在 `session-focus-cursor` 上；binding cursor 身份 == 编辑器
  session cursor 身份。`check-isearch-focus` 13/0 增身份断言。

- **2026-12-12 FM1.5 第四片：cursor 成为 caret 真相**：view-state 的 caret 槽
  改为 cache + 派生访问器；cursor 存在时 `view-state-caret`/`(setf ...)` 都走
  cursor location（规范位置），GUI 直写路径也不再绕过 cursor。显示仍读 cursor。
  caret-point 16/0、text-pane 10/0、isearch/question/completion/split/os/
  transition 探针与 `make test`/`make smoke` 全绿。cursor 仍无 preview/commit
  事务，hit-test API 未收口。

- **2026-12-12 FM1.5 第三片：display caret 读 cursor 镜像**：
  `document-surface-caret` 改为读 `session-focus-cursor` 的 location（读时对齐
  view-state），再折末尾/规范位置；显示路径统一经过 cursor。写入仍是 view-state
  caret，cursor 仍未拥有 preview/commit 事务。

- **2026-12-12 FM1.5 第二片：session cursor 镜像**：`document-view-state` 增加
  懒建 `text-cursor`，`session-focus-cursor` 读时同步到 view-state caret 的规范位置
  （GUI 直写路径也不会让镜像过期），`%session-note-caret` 写时主动同步；cursor
  身份稳定。`check-text-pane-focus` 10/0 增“输入后/方向键后 cursor 与 caret 同步”。
  仍未做：display/hit-test 仍读 view-state caret，caret 仍是真相。

- **2026-12-12 FM1.5 第一片：caret 规范化**：`%session-note-caret` 先折成
  document 协议规范位置再写 view-state（self-insert 的 `0:3` 不再落库）；
  text-document 的 `document-position-line-column` 先 canonicalize，显示层折过的
  末尾 caret 也能安全转行/列。`check-text-pane-focus` 8/0（真实输入 "abc" 与
  方向键、唯一 active cursor、无 binding）；caret/isearch/question/split/os 探针
  与 `make test`/`make smoke` 全绿。偏差：session caret 仍不是
  `eikonal.focus:text-cursor`，display/hit-test 还没改。

- **2026-12-12 FM1.6：补全浮层（picker）容器矩阵**：新增
  `check-completion-pane-focus` 10/0——真实离屏 frame 输入 "al"、同步 list
  provider 开补全；会话 `list-cursor` 驱动 index/navigable、overlay 栈
  `:completion`、非模态（port focus 不抢）、C-n/C-p wrap、关闭后 overlay 消失。

- **2026-12-12 FM1.6：问题框像素幂等 golden**：新增 `check-focus-golden` 5/0：
  同一问题框两次打开正文/浮层区 diff 0，取消后回到打开前 diff 0，移动选中行
  diff 19473，打开相对基线 diff 15511；比较排除底部 16px 状态条。不是跨机器
  golden 图库。

- **2026-12-12 FM1.6：真实焦点操作延迟预算**：新增 `check-focus-latency` 8/0
  （离屏 frame）：分窗点击 p95 14.7ms、问题框打开 23.5ms、关闭 6.2ms、移行
  （局部重画）6.1ms、M-x binding 打开 1.8ms、关闭 0.006ms；预算 200ms。

- **2026-12-12 FM1.4 第四片：I-search binding + preview cursor**：`isearch.lisp` /
  `isearch-document.lisp` 搜索期间用 `:isearch` modal binding 管 port focus；
  文档路径用 `text-cursor` 的 begin/preview/commit/rollback 表示预览命中/取消，
  buffer 路径同样接入。顺带修 `document-line-column-position` 在 base 包未绑定的
  运行时 bug（显式走 `eikonal.buffer:`）。`check-isearch-focus` 12/0（合成
  C-s/字符/RET 与 ESC）；其余 focus 探针与 `make test`/`make smoke` 全绿。
  偏差：查询串仍是 local 变量，没有 async session；read-gesture 循环仍是私有的。

- **2026-12-12 FM1.2：模态 caret 从 history 真正移除/恢复**：
  `document-surface-caret-shown-p` 不再复制焦点判断，委托 base 的 `caret-shown-p`
  （含模态隐藏）；问题框打开/关闭分别重画底层 caret 窗格，`:caret` 记录从 1→0→1。
  `check-question-focus` 42/0；caret-records/caret-point/ask/os/split/transition/ui
  探针与 `make test`/`make smoke` 全绿。

- **2026-12-12 FM1.6：焦点状态机 fuzz**：新增 `check-focus-fuzz` 6/0（seed
  20261212）：200 步随机 modal push/pop/replace/排队/abort/cursor move，每步断言
  binding 栈只含注册 cursor、无 in-flight、generation 单调、last transition 终态、
  damage 合法；收尾 binding 栈清空。

- **2026-12-12 FM1.6：真实 transition 探针**：新增
  `check-focus-transition` 16/0——离屏 frame 上依次验分窗点击（editor-window/caret/
  port focus 同源）、关闭 active pane 回退、问题框（binding/overlay/隐藏底层 caret/
  关闭恢复）、M-x `:mx` binding 的 port focus 与关闭恢复。不是像素 golden。

- **2026-12-12 FM1.6 前置：current-window/present-window 棘轮**：新增
  `dev/probes/check-focus-rederive.py` 与基线 `dev/focus-rederive.json`（total 17：
  esa-command 8、fallback 2、completion 4、framework 1、isearch 1、legacy 1）；
  `make focus-rederive` / `make focus-rederive-check`（只降不升）。

- **2026-12-12 FM1.4 第三片：补全会话选中项走 list cursor**：`completion-session`
  去掉裸 `index`，改用 `eikonal.focus:list-cursor` + 派生 navigable；
  `completion-session-index` 变成派生访问器，items 变化重建（空表 -1），
  `:items/:index` 旧构造参数保留。`eikonal.base` 依赖 `eikonal.focus`。
  `check-completion-focus` 11/0；minibuffer/command/dired 相关探针无回归；
  `make test`/`make smoke` 全绿。偏差：isearch 未动，补全 async token 仍是私有字段。

- **2026-12-12 editor state：覆盖层栈（C17）**：`platform-ui-overlay-state` 增加
  `:stack`（kind/pane/modal），问题框打开时能看到 `:question :modal t`，关闭后消失。
  `check-question-focus` 40/0；`check-ui-state` 13/0，`make test`/`make smoke` 全绿。

- **2026-12-12 FM1.2/FM1.3：模态隐藏底层 caret + deiconify 恢复**：问题浮层现在
  登记进 `open-overlay :question :modal`，`caret-shown-p` 在任意模态浮层存在时
  隐藏底层 active caret（问题框打开时不再同时画后面对话/编辑光标；关闭恢复）。
  新增 top-level sheet 的 `window-manager-deiconify-event` `:after`：`:hidden` ->
  `:inactive`，`enable-frame :after` 同语义。`check-question-focus` 38/0、
  `check-os-focus` 16/0；`make test`/`make smoke` 全绿。

- **2026-12-12 FM1.3 多 frame 焦点路由**：`gui-events.lisp` 维护已 adopt 的
  eikonal frame registry；focus-gained 时把其它 enabled frame 标 `:inactive`。
  新探针 `check-multi-frame-focus` 8/0（两个离屏 frame 轮流获得焦点，只有 active
  的那个是 :active）。registry 在 frame 创建点和 adopt-frame 都登记、frame-exit 摘除；仍偏差：
  deiconify/restore 未稳定、没有真实 WM 多窗口验收。

- **2026-12-12 FM1.2 自由文本：ASK-PANE 也走 :question binding**：`ask-pane`
  新增 `focus-kind`，打开时记录打开前 port focus，并用 `ask-pane-focus-frame` 的
  modal binding 接管键盘焦点（关闭 `(to nil)` 恢复）；问题路径传
  `:focus-kind :question`，所以自由文本与单选/多选同一类 binding。ASK-PANE 的
  port 写点从 legacy 变成 binding（棘轮 total 12：binding 8、os 2、transitional 2）。
  `check-question-focus` 36/0（含自由文本）、`check-ask-pane` 11/0（修正启动 focus
  稳定后再记 previous）、`check-ask`/`check-ask-async`/`check-ui-state` 全绿，
  `make test`/`make smoke` 全绿。偏差：字段编辑仍由 CLIM accept-values 负责，
  form-cursor 没有驱动 Tab；golden/IME/record role 未做。

- **2026-12-12 FM1.4 第二片：M-x 的 :mx modal binding**：`smex.lisp` 新增
  `smex-focus-frame` 与 open/close/activate；M-x 读键期间 port focus 由
  `:mx` binding 写，关闭走 `(to nil)` 恢复打开前焦点；重建候选复用同一 cursor
  身份。点浮层改走 `smex-focus-activate`，smex 的 port 写点从 legacy 变成
  binding（棘轮 total 12：binding 6、legacy 5、os 1）。`check-mx-focus` 10/0；
  smex 其余探针全绿；`make test`/`make smoke` 全绿。偏差：查询/候选仍是 smex
  私有数组与 read-gesture 循环，没有 async session；补全/isearch 未动。

- **2026-12-12 FM1.6 纯层统一性矩阵**：新增
  `check-focus-unification` 33/0（C1–C31 抽样：新增假 picker 只声明
  list-row/list-navigable/cursor/picker，全部走通用 API；modal push/pop、嵌套
  排队、错误回滚、damage 幂等、async、条件/restart）。顺带修 `(to nil)` 的
  `:modal-pop` 在栈深 >1 时错误清空整个 binding 栈的问题：现在只 POP 一层。

- **2026-12-12 EM4 runtime-native loop（slice 1）**：`lisp-source` 新增
  `patch-form`（在一个顶层 form 里做唯一的 OLD→NEW，只写 delta，不再整段重写）
  与 `repair-attempt`（patch + save/load + 一次探针 + 红时恢复旧 form，一次调用
  完成一轮）；`live:true` 在活 image 里加载带 `LIVE-PROBE` 标记的 GUI-free 探针
  （默认仍是冷子进程；live PASS 明确只是 candidate，收口仍要冷 `repair-verify`）。
  探针 `check-repair-attempt` 16/0（含 fake platform 的 PASS/回滚/不回滚三条
  编排）、`check-mode-prompt` 32/0、`check-action-space-lists` 全过；
  `EIKONAL_RUN=0 ./run.sh` BUILD-OK、0 own compile warning；`make test` 383/0、
  `make test-fast` 292/0。

- **2026-12-12 EM4 S2 case brief**：`:repair`/`:runtime-dev` 的回合在用户消息
  前拼一段 <=2400 字符的事实简报（不是 system prompt）：最近一次探针的 PASS/FAIL
  与 `@@@` 行、prompt 里点名的 Lisp 文件的磁盘 outline（前 8 个顶层 form）与最后
  提交、最近两份 bug ledger、image/budget。它不跑探针（不把 40s 冷建加到每回合），
  短跟进（如「continue」）没有路径就不拼；`EIKONAL_CASE_BRIEF=0` 可关，供 A/B。
  新探针 `check-case-brief` 11/0（probe/file/outline/last-commit/bound、模式
  前缀、document 不拼）。注意：这改变了带 `check-*.lisp` 的 repair prompt 输入，
  EM 的旧 calls/tokens 对照要关掉它再跑。

- **2026-12-12 EM4 S3 repair-verify finish:true**：`repair-verify` PASS 后可
  直接跑 `editor-finish` 证据门；`probe_name/probe_parent/probe_head` 由刚测到的
  结果填，模型只给 `bug/kind/level/reproduced/before/after`（UI 另给 screenshot，
  L3 另给 restarted）。ACCEPTED 时写 finish 证据并回 NEXT（ledger + commit 仍由
  模型做）；缺字段时回 NOT ACCEPTED，不写证据。`check-repair-verify` 23/0
  （新增 claim 字段与缺字段 NOT ACCEPTED）。未做：自动 ledger/commit、父提交
  预热、真窗端到端与 calls/tokens/wall 对照。

- **2026-12-12 EM4 S2.1–S2.3：case brief 的 revision 来自打开 buffer**：真窗实测发现
  brief 给的是磁盘 stamp（2528009893）而 `repair-attempt` 要 buffer revision（1），
  第一次调用 `DOCUMENT_CHANGED`。现在 case brief 经 session/bridge 查
  `:lisp-source-outline`（bridge 忙时回退 `:read-file`，再回退磁盘并标明）；
  `repair-attempt` 在文件已打开时用 `:read-file` 把磁盘 stamp 解析成 buffer
  revision，并在结果里报 `REVISION`；成功的 bridge outline 标成 `buffer outline`。
  真窗复测：`sample4.lisp` 1→2，**1 次** `repair-attempt`、2 steps、input 22,266 /
  output 912 / cache-read 23,936、`PROBE: PASS (live)`。自然 mini-fixture（不给
  old/new/revision）：13 steps / 16 calls / 42,116 tokens / 40.3s，模型用磁盘
  stamp 1097746452 调 `repair-attempt`，工具解析成 buffer revision 1 后 live PASS。
  `check-case-brief` 11/0、`check-repair-attempt` 16/0；BUILD-OK。

- **2026-12-12 EM4 真 bug 对照（paragraph-origin）**：两个 fresh clone 在
  `a32e77b0`，同一 prompt，deepseek-flash。eikonal `:repair` + EM4：PASS 7/0，
  51 steps / 58 calls / 89,938 tokens（65,870+24,068）/ 153.2s；DSH headless：
  41 / 51 / 86,294（62,356+23,938）/ ~160.6s。墙钟 0.95×（略快），但 tokens
  1.04×、steps 1.24×、calls 1.14×——**没有做到更省**。eikonal 用了 `patch-form`
  但没用 live 路径（GUI 探针）；`editor finish` 证据门与 lisp-inspect 是额外
  steps。两边都修到 `x + box-x` 并提交（`b51fdd2e` / `d383fb1c`）。

- **2026-12-12 EM4 S2.4 负结果（已 revert）**：给 case brief 加“从 probe/ledger
  推断源文件 + acceptance: repair-verify finish:true”，fresh clone 重跑
  paragraph-origin：100 steps / 109 calls / 152,609 tokens / 421.9s，`max-steps`
  预算收尾，模型自己加诊断打点并把括号改坏，**没有提交**；比 eik1 的
  51/58/89.9k/PASS 和 DSH 的 41/51/86.3k/PASS 都差。brief 同时给了
  document-surface-paint 与 ledger 旧根因 engine-document，且文件 outline 前 8
  个 form 没覆盖目标函数（~L660）。`8c4e53b7` revert 回 S2.3；已知最好仍是
  eik1。

- **2026-12-12 FM1.4 第一片：M-x 选中项走 list cursor**：`smex-session` 去掉裸
  `selected`，改用 `eikonal.focus:list-cursor` + 派生 `list-navigable`；
  `smex-session-selected` 变成派生访问器，候选重建按名字保选中，直接写候选也会
  同步 navigable/cursor。`eikonal.smex` 依赖 `eikonal.focus`。
  `check-smex-focus` 11/0；既有 smex-core 33/0、provider 26/0、latency 12/0；
  `make test`/`make smoke` 全绿。偏差：M-x 仍是私有 read-gesture + 迷你缓冲 port
  focus，没有 `:mx` binding/async session；补全/isearch 未动。

- **2026-12-12 FM1.3 第二片：OS/frame 焦点（focus-gained）**：`eikonal` frame 加
  `os-focus-state`，实现 `frame-focus-state`/`handle-frame-focus`；top-level sheet
  收到 `window-manager-focus-event` 后标 `:active` 并把 port focus 从顶层面板还给
  activity pane（alt-tab 回来不再丢键）。`check-os-focus` 15/0；port-focus 棘轮
  baseline 10 → 11（新增 `os-focus-restore`）。跨仓：`eikonal.clim` 新增 `window-manager-focus-lost-event`，SDL2 的 `:focus-lost`
  会发事件（`6942deb`）；eikonal 失焦标 `:inactive`、再获得恢复 port focus；
  pin 更新为 eikonal 59d6ffb4 / clim 6942deb / harness 59a30a1。
  minimize（`window-manager-iconify-event`）标 `:hidden`；偏差：restore 依赖
  focus-gained、多 frame 路由未接。

- **2026-12-12 EM3 usage 对齐 DSH**：DSH fix-only 62 steps 的 uncached input
  69,997 / output 36,249 / cache 4.17M；eikonal 最佳 74 steps 是 76,704 / 54,983 /
  4.97M。差距 ~25k，其中 output 多 18.7k（~75%），不是工具 schema。低 effort 更差
  （379,579），medium 被 provider 拒绝；pruner 2048/1024/256 也无效（171,123）。
  下一个试验是去掉 repair prompt 的 evidence/self-hosting 两段。
- **2026-12-12 FM1.6 前置：port-focus 写点棘轮**：新增
  `dev/probes/check-focus-port-writes.py` 与基线 `dev/focus-port-writes.json`
  （total 10：binding 3、legacy ask-pane 3、legacy M-x 2、transitional 2）；
  `make focus-port-writes` / `make focus-port-writes-check`（只降不升）。

- **2026-12-12 FM1.3 第一片：分窗点击换焦点 + C-x o**：`document-surface-hit-test`
  新增 `focus-editor-pane`，点击额外分窗时提升 `frame-main-surface-pane`/session，
  旧主窗格退回 extra；`editor-window`/`main-surface-current-pane`/
  `document-surface-focus-pane` 同源，只有活动窗格画光标，buffer point 跟活动
  cursor；`windows-ops`/`windows-commands` 新增 `other-window` 并绑定 `C-x o`。
  `check-split-pane-focus` 22/0（含关闭 active pane 的焦点/port focus 回退）；
  `make test`/`make smoke` 全绿。偏差：非活动窗格暂不画光标（不是空心）、
  OS/frame 焦点与 resize/theme/font/DPI 回退未做。

- **2026-12-12 EM3 per-step usage**：`run-turn.lisp` 导出逐 assistant message 的
  input/output/cache-read/cache-write，并支持 `EM1_REASONING_EFFORT`。默认 fix-only
  第 3 次 88 calls / 74 steps / 131,687 tokens（input 76,704 / output 54,983 /
  cache-read 4.97M）；`low` 反而 129 / 128 / 379,579（input 279,826 / output
  99,753 / cache 13.6M），更差。tokens 只算 input+output，prompt/schema 走缓存，
  所以裁 schema 不改这个口径；下一步测 tool-result pruner。
- **2026-12-12 FM1.2 单选 + 多选问题框走 :question modal binding**：新增
  `code/gui/clim-esa/question-focus.lisp`（`question-focus-frame` 子类）；
  `question-overlay-state` 去掉 `index/previous-focus`，改用 list cursor +
  picker（↑/↓ `cursor-move`、数字 `cursor-activate-at`、行几何/截断来自 picker）；
  port focus 只由 binding 的 hook 写，关闭走 `(to nil)` transition 并恢复打开前
  焦点。`focus-choice-input` 优先确认 binding，不再默认抢迷你缓冲。
  多选也用同一 overlay：推荐项预勾、Space/数字切勾选、Enter 按行序确认。
  `check-question-focus` 31/0；既有 question/ask 探针与 `make smoke` 22/0 无回归。
  overlay 移动/勾选只重画旧/新行（paint-trace `:partial/:repaint-rect`），点卡片行直接选中、点外面吞掉；偏差：自由文本仍走 ask-pane，打开/关闭整块重画、golden/IME/record role 未做。`editor {op:"state"}` 的 `:focus` 增加 `:frame-focus`、`:binding`、`:binding-stack` 与 `:last-transition`，顶层增加 `:cursors`（每个窗格 position/revision/active-p/rect/space）。

- **2026-12-12 FM1.2 纯层：list navigable / picker / async session**：新增
  `code/focus/picker.lisp`（仍是纯 CL）：`list-row`/`list-navigable`（wrap、revision、
  disabled）、`list-cursor` 激活/数字直选、`picker-model`（query 过滤成派生
  navigable、按 `:ID` 保 cursor、空结果显式 detached、虚拟化只排可见行、可变行高
  前缀缓存、placement/flip、滚动锚点）、CJK 宽度/截断、`async-session`
  （generation/deadline/cancel/timeout）。套件 292/0；1000 行 picker 打开 p95
  252µs、过滤 181µs、滚动 3.15µs。GUI 问题框尚未改走该模型（下一步）。

- **2026-12-12 FM1 焦点模型 FM1.0–FM1.1**：新增
  [documentation/focus-model.md](documentation/focus-model.md)（L0–L3
  navigable/cursor/binding/projection + L4、C1–C31、CL 协议形态、GUI 运行时合同），
  并把 caret/interaction-state/focus-state-machine/model-and-interaction 的职责边界
  改成链接。新纯层系统 `eikonal.focus`（`code/focus/`，不依赖 CLIM/base）落地
  deftype/条件/值类型、cursor 默认方法、`focus-plan`+journal+
  `with-focus-transition`（error/throw/return-from 回滚、commit/abort 非法状态）、
  `damage-between`/`cursor-delta`、离屏 `focus-frame`（binding 栈、modal
  push/pop、generation、队列、OS 焦点状态）；套件 199/0，`check-focus-protocol`
  23/0，`check-focus-bench` 每键 p95 0.93µs（10MB+4 分窗，假 view）。未接真 GUI，
  FM1.2 起收问题框。

- **2026-12-12 EM3 fix-only 第 2 次 + prompt/schema 预算**：同配置第二次 fix-only 是
  131 calls / 128 steps / 208,936 tokens（第一次 89 / 87 / 126,444；DSH 77 / 62 /
  106,246），方差很大，不能把 1.19× 当已达成。新探针 `check-prompt-budget` 测得
  `:repair` 每步 9,590 字符 prompt + 31 个工具 / 32,692 字符 schema（bash 3,480、
  lisp-inspect 2,355 最大）；下一步加 per-step usage 或做隐藏 web/subagent/workflow
  的 A/B。
- **2026-12-12 EM3 fix-only 对照**：同一隔离 clone、prompt 要求 probe 一绿就停、
  不写台账/不 commit/不跑全套测试：eikonal `:repair` **89 calls / 87 steps /
  126,444 tokens**，DSH **77 / 62 / 106,246**；差距缩到 1.19× tokens / 1.40×
  steps，之前的 1.34×/1.68× 主要来自绿后的回归+台账+commit。剩余 ~20k 在探索
  （eikonal read 结果更长），下一步量每步 system prompt + 工具 schema 体积。
- **2026-12-12 EM3 S8（源码读取窗口门，opt-in，负结果）**：`:repair` 下
  `.lisp/.asd/.lsp` 的 `read` 必须 `offset`+`limit` 且 `limit <= 200`，否则拒绝并
  提示 source-outline；`EIKONAL_REPAIR_READ_GATE=1` 打开，默认关。分类器
  `check-repair-read-gate` 11/0。同一隔离 clone 实测开门 **156 calls / 147 steps /
  394,060 tokens**（probe 绿但回合以内部错误收尾），比关门的 109 / 104 / 142,618
  更差；`:runtime-dev` 对照 160 / 158 / 392,250 也更差。结论：不再加门/减 prompt，
  当前 repair 配置已是最佳。
- **2026-12-12 用户气泡账本收口**：`editor-finish`（L1/pure）返回 ACCEPTED，证据
  `.git/eikonal-evidence/manual-4005995712.json`；父 `a32e77b0` 探针 4 红、HEAD 7/0，
  用户此前已 L3 人工确认。`editor-verify-run` 独立子代理未跑，账本状态改 fixed 并
  写明这一点。
- **2026-12-12 EM2 收口（带偏差）**：P0 文档上下文、P1 `:document` 工具路由/persona、
  P2 编辑+undo、P3 公式+写作、P4 跨块/读图/重排任务与 `:document` vs `:editor-act`
  对比均完成；任务集覆盖段落编辑、公式、写作、跨块、读图、列表重排。偏差：产品默认
  仍是 `:editor-act`（开发 checkout），按页面自动切档 v1 不做，worktree/仓库状态仍
  在 dev 的 turn prompt 里。队列清空。
- **2026-12-12 列表重排任务 + block-move 撤销修复**：fixture
  `dev/agent-eval/document/reorder-list/` 实跑 59 calls / 57 steps / 88,086
  tokens / 153.2s，`block-move-down` + `save-buffer` 顺序正确、check 通过。任务
  暴露 `block-move-down` 的 undo 是 no-op（结构命令只做了 document-replace，没盖
  session 章）；`move-top-level-block` 现在开 session 事务并 `%stamp-session-transaction`
  + `%session-note-edit`；同一 `replace-top-level-block` 路径上的标题升降、列表缩进
  与代码语言也修（收可选 SESSION）。新探针 `check-block-move-undo-live` 8/0
  （move→undo→redo + 标题 level 2→undo→1）。
- **2026-12-12 EM2 读图任务**：fixture `dev/agent-eval/document/read-image/`
  （红底蓝圆 64×64 PNG，页面嵌入）。`:document` 实跑 5 calls / 5 steps /
  22,396 tokens / 11.7s，工具 read_image 命中，回答红底蓝圆，页面未改。
- **2026-12-12 EM2 跨块替换任务**：fixture
  `dev/agent-eval/document/cross-block-replace/`（两段 colour→color）。`:document`
  实跑 21 calls / 19 steps / 30,956 tokens / 48.8s，一次事务两个 range op、
  revision 0→1、一个 undo 条目、保存，check 通过。
- **2026-12-12 EM2 写作任务**：fixture `dev/agent-eval/document/write-rewrite/`
  （utilize/in order to → use/to，其余不动并保存）。`:document` 实跑 18 calls /
  19 steps / 34,198 tokens / 28.9s，只有 read/grep/editor/editor-act，revision
  0→1、保存、check 通过；document persona 生效。
- **2026-12-12 EM2 P4 档位对比**：`paragraph-edit` 同一任务下 `:document`
  17 calls / 16 steps / 30,471 tokens / 40.3s，`:editor-act` 34 / 33 / 53,934 /
  70.2s（且用了 15 次 bash）；两档都通过。决定：全局默认仍是 `:editor-act`（开发
  checkout），产品文档工作用 `EIKONAL_CHAT_MODE=document`；按页面自动切档 v1 不做。
- **2026-12-12 文档档 persona**：`:document` 档在用户没显式选 persona 时改用
  `+document-persona-prefix+`（careful writing and document assistant），不再叠部署的
  Lisp master；开发档与显式 persona 不变。`check-document-mode` 9/0（新增「prompt
  不含 Lisp master」断言）。
- **2026-12-12 P3 公式任务 + `command-failed` 修复**：
  `dev/agent-eval/document/formula-append/` 在 `.eikon` 页里用
  `page-set-node` 插入 `E = mc^2` 并保存。三次跑暴露并修了两层：①
  `platform-call-command` 用 platform 包里的 `command-failed` 符号，但条件类在
  `eikonal.editor.base`，模型只看到“does not designate a condition class”；改为
  `eikonal.editor.base:command-failed`。② fixture 的 preamble 没声明
  `:requires ("eikonal.math")`，操作符被正确拒绝。最终一次 64 calls / 48 steps /
  70,605 tokens / 109.8s，TEXT+FORMULA、revision 0→1、保存，check 通过。
- **2026-12-12 EM2 P2 undo 验证**：`check-document-undo-live` 在离屏 frame 的
  `.eikon` 页面上走 `editor-edit-in-frame` 做 `lazy→sleepy`（revision 0→1），再用
  用户命令 `undo` 一次回到 `lazy`（revision 2），`redo` 回到 `sleepy`（revision 3）；
  证明一个编辑是一个 undo 步、旧文本可恢复。7/0。
- **2026-12-12 EM2 首个端到端文档任务**：fixture
  `dev/agent-eval/document/paragraph-edit/`（把页面里的 `lazy` 改成 `sleepy` 并
  保存），`run-turn.lisp` 加 `EM1_PAGE` 在回合前真打开页面。deepseek-flash 第一次
  跑：completed，17 calls / 16 steps / 30,471 tokens / 40.3s；工具只有
  editor/editor-act/read/grep（无 bash/lisp），`editor-act {op:"edit"}` 改正文、
  `save-buffer` 落盘，check 通过。4 个 tool error 是 editor 查询超时，模型绕过后
  完成。
- **2026-12-12 EM2 P0/P1 live 验证**：离屏 frame 打开 `.eikon`，真 bridge 下
  `editor-current-page`/`:selection`/`:node-at-point` 都返回页面、revision、选区
  （真实 SDL `C-space right right`）和光标块；`:document` 实际注册
  `editor`/`editor-act`/`editor-present`，bash/write/edit/lisp-eval 仍不可见。
  `editor-page-description` 补了 `:revision`（tree 页原先没有）。新探针
  `check-document-context-live` 9/0；纯格式化 `check-document-context` 10/0。
- **2026-12-12 EM2 P1（document 动作空间第一片）**：新增 `:document` 档
  （`EIKONAL_CHAT_MODE=document`）：平台工具只给 `editor`/`editor-present`/
  `editor-act`，`lisp-*`/`run-*` 全 deny；harness 面把 `bash`/`write`/`edit`/
  `apply_patch`/`pty` 藏掉（`read`/`grep`/`glob` 保留），实现按实际可见名与
  restrict 的 deny 合并。模式 prompt 整组换成文档事务/revision/undo/save。
  探针 `check-document-mode` 8/0；`check-action-space-lists` 加 document 组合后
  全过；真窗下的 editor 工具注册与产品默认切换尚未验证。
- **2026-12-12 EM2 P0（文档上下文段）**：新增动态 prompt 段
  `eikonal:document-context`（`code/chat/harness/harness-document-context.lisp`），
  只在当前页/缓冲区是 `.md`/`.markdown`/`.eikon` 或 tree document 时装配：
  `Document: <name> [source|document] rev <n> [unsaved]`、选区两端、光标块正文
  （压平、80 字符截断）；其它 buffer 返回空串，总长 600 字符，按 (agent, turn)
  缓存，`:selection`/`:node-at-point` 1s 超时。探针 `check-document-context` 10/0；
  纯格式化验证，live bridge 下的页面/选区/块查询尚未在真窗验证。
- **2026-12-11 S7 `repair-verify` 报失败测试名**：TESTS 行从只给计数改为
  `TESTS: FAIL image 384 tests / 1 failures (1657ms) [check-api-surface]`，reason
  提示这些若是既有失败可 `skip_tests=true` 或换更窄的 `regressions`。S6 的 150 步
  运行在 probe 绿后花了 ~20 次调用翻日志才发现 `check-api-surface` 是隔离 checkout
  的既有失败；这是纯输出改动，判定不变。`check-repair-verify` 18/0。
- **2026-12-11 EM3 S6（repair 停手措辞与预算）**：routing 的 40-call 停手规则从
  「probe 还红就停」改为「**报告不能复现**才停；一次失败只排除一个原因」，repair
  evidence preamble 明说「a failed fix is not a failure to reproduce」。同一隔离
  clone：旧措辞 100 步 FAIL（103 calls/131,240）；新措辞 100 步 probe 已绿但预算在
  提交前截断（102/124,298）；新措辞 150 步完成并提交（127 calls / 122 steps /
  206,282），DSH 仍是 77 / 62 / 106,246。默认 `EIKONAL_REPAIR_MAX_STEPS` 100→150
  （上限不是目标）。下一步缩 fix 后的全套验证，不再加 prompt/门。探针
  `check-mode-prompt` 32/0。最终 S6+S7 复测（默认 150 步）：109 calls / 104 steps /
  142,618 tokens / PASS+commit，DSH 同 fixture 77 / 62 / 106,246；eikonal 能修好但
  仍约 1.3× tokens / 1.7× steps，EM3 以负结果收口。
- **2026-12-11 EM3 S3（bash 巡检门，opt-in）**：`:repair` 下新增
  `%repair-bash-gate`（`EIKONAL_REPAIR_BASH_GATE=1`，默认关）：拒绝第一段是
  `cat/ls/sed/head/tail/grep/find/wc/awk/...` 的 bash，提示换 read/grep/editor；
  git/make/sbcl 探针/构建/进程控制、`cd` 前缀和管道过滤仍放行。分类器
  `check-repair-bash-gate` 29/0。同一隔离 clone 上开门实测：**calls 103→60，
  tokens 131k→314k，仍 FAIL**（被赶去 read 全文/grep，模型两次假设后按 repair
  prompt 停手）。门默认关，作为后续实验开关；下一步应查 repair 的停手规则/预算，
  而不是继续加工具门。
- **2026-12-11 EM3 S5 对照（单次，隔离 clone）**：用
  `check-paragraph-record-origin` 做 fix-only 对照。第一次用共享 object database 的
  worktree，eikonal 从 `git log --all` 找到未来修复、DSH 又读了 eikonal 的提交，数据
  作废；改成独立 clone（删 refs/reflog/gc）后：eikonal `:repair` 在 100 步预算内未修好
  （103 calls / 131,240 tokens / 434.8s），DSH headless 62 步修好（77 calls / 106,246
  input+output，probe 7/0）。**S1 快照 + S2 一键验收在这条 runtime-record fixture 上
  没有带来优势**；下一步按计划做 S3（bash 巡检门 + live 优先）或先调 `:repair` 的预算/
  路由，而不是继续加 prompt。详见 EM3 任务文件 §5。
- **2026-12-11 气泡文字贴左的回归探针**：`dev/probes/check-paragraph-record-origin.lisp`
  用普通文档的右对齐段落样式直接读 document surface 记录：右对齐文字必须在右对齐位置、
  段落记录原点必须是这一行的 `x + box-x`、复用与新建两条路都成立，左对齐对照仍在内容
  原点。父提交 `a32e77b0` 7 项 4 红（min-x=60、record-x=15），HEAD 7/0（min-x=291、
  record-x=97）；账本仍留在 instrumenting（`editor finish`/`verify` 证据门未跑），只补了
  回归探针与父红/头绿证据。这也是 EM3 S5 live-state fixture 的候选。
- **2026-12-11 EM3 S4（父提交 worktree 缓存）**：`run-probe {rev}` 不再每次重建
  detached worktree；按 SHA 缓存在 `<state>/verify-worktrees/<sha>/`，探针文件每次
  覆盖、fasl 留用，输出加 `reused NIL/T`。TTL 默认 7 天、容量默认 8 个
  （`EIKONAL_PROBE_WORKTREE_TTL_SECONDS` / `EIKONAL_PROBE_WORKTREE_MAX`），
  `run-probe {prune:true}` 显式清空并 `git worktree prune`；删除前用路径前缀守卫。
  `repair-verify` 的父提交检查自动受益。`check-probe-cache` 9/0：同一 HEAD^ 探针
  第一次 40,985ms、第二次 5,709ms。另把 `repair-verify` 的父提交状态从容易误读的
  `PARENT: PASS` 改成 `PARENT: RED (expected)` / `GREEN (unexpected...)`。
  单跑 `real-caret-trap`（N=1）为 101 calls / 183,789 tokens / 97 steps（v5 88 / 127k /
  81），且该 fixture 是源码级、前 10 次调用 0 live；**不据此声称 S1/S2 有收益**，
  判据仍待 S5 live-state fixture。
- **2026-12-11 EM3 S1/S2（运行时快照 + 一键验收）**：新增动态 prompt 段
  `eikonal:runtime-snapshot`（image / 当前动作空间与工具名 / 最近一次 run-probe 的
  `@@@` 行 / 最近一次 run-test 计数 / frame focus+overflow；1200 字符上限，按
  `(agent, turn)` 缓存，scene 查询 1.5s 超时）。新增 `repair-verify` 工具（`:repair`
  第 10 个工具）：HEAD 探针 → 父提交探针（detached worktree 冷建）→ `eikonal.test`
  image 回归 → 可选 regressions，失败只回 `@@@` 行，PASS 时给 ledger/commit/
  `editor-finish` 的 NEXT。`editor finish` 的证据目录改用
  `git rev-parse --git-common-dir`（链接工作树不再把 `.git` 当目录），
  `dev/finish-check.sh` 同步；顺手修掉 `%probe-shell` 的 `printf '\n@@@ EXIT:%d\n'`
  被 Lisp 读成字面 `n` 的问题。探针：`check-mode-prompt` 31/0、
  `check-repair-verify` 17/0、`check-finish-evidence` 9/0、`check-action-space-lists`
  18 项全过；`make test-fast` 6069/0；`EIKONAL_RUN=0 ./run.sh` BUILD-OK。真实模型
  对照（live 占比、调用数、tokens/steps）未跑，见 EM3 任务文件 §5。
- **2026-12-11 并发刷新探针（P2 收尾）**：4 个 worker 同时请求重画 + 主线程移动光标，
  断言没有线程错误、`SURFACE-REFRESH-EVENT` 队列最终清空、history 仍恰好一条 caret
  记录且没有 NIL 子记录、surface 仍可查询。6/0；绘制线程所有权见 caret.md §3。
- **2026-12-11 随机文档属性测试挖出的三处实现问题（P2）**：
  1. `DOCUMENT-GAP-PREV` 在 run-end/子节点边界返回的拼法折成当前缝隙，左键原地不动；
     现在返回严格不同的前一个缝隙。
  2. 空文本 run 只在顶层被删除，块/单元格里仍可存在；`NORMALIZE-DOCUMENT-NODES`
     现在递归删除（未改动的块保持 EQ）。
  3. 空表格单元格没有内容行 → 单元格尾隙没有几何、光标进空单元格不可见；现在空
     单元格得到一条空内容行。
  新增 `caret-cell-properties-on-random-documents`（随机形状的左右互逆/纵向严格换
  y/几何可算；typesetting 套件 6069/0）。`make test` 383 核心检查 0 失败、`make
  test-fast` 6069/0、build OK；escape 3/0、table 14/0、cursor-motion 39/0、
  caret-records 10/0。
- **2026-12-11 表格形状边界 + 光标记录不变量（P1）**：`:table-cell` 的子节点现在在
  `MAKE-BLOCK`、`NORMALIZE-DOCUMENT-NODES`（所有构造/插入/替换都过）和嵌套 replace
  处校验，只允许文字/行内对象——非法单元格在 document 写入时就报错，不再等排版报
  “段落里出现 :LINE-BREAK / :BLOCK 节点”。新增 `check-caret-records`（10/0）：history
  里恰好一条 `:caret` 记录、没有 NIL 子记录、父级是 content wrapper，移动/滚动后仍
  成立。`make test` 383 核心检查 0 失败、`make test-fast` 438/0、build OK。
- **2026-12-11 光标写入/解析收口（P0）**：新增 `POSITION-SAME-GAP-P`（语义缝隙比较，
  `POSITION=` 明确为拼法比较）；BASE 的 `SESSION-SET-CARET` 也折规范拼法并对非法
  位置报 boundary error；新增 `DOCUMENT-SURFACE-RESOLVE-CARET` 作为光标状态的唯一
  解析入口（绘制/矩形/滚动/翻页/行号都从它取，不再各自组合 pixels+cell）。探针：
  `check-caret-spelling` 6/0（新增 BASE 入口检查）、cursor-motion 39/0、escape
  261 停点 3/0、smoke 22/0；`make test` 383 核心检查 0 失败，`make test-fast` 绿。
- **2026-12-11 实现/文档一致性（盒克隆）**：typesetting.md 里「未改段落复用盒对象」
  已与 `%CLONE-LINE` 的克隆契约对齐——未改段落复用行/段，但盒对象复制，旧版面不再
  被重排改写；`INCREMENTAL` 的三个测试不再断言盒 `EQ`，改断言缓存键命中 + 旧盒几何
  不变（`make test-fast` 438/0，`make test` 383 核心检查 0 失败）。
- **2026-12-11 EM1 自有标准模式（S1/S2 + 双臂评测）**：标准档不再只靠 persona
  往 DSH prompt 上叠。新增 `code/chat/harness/harness-mode-prompt.lisp`，在每个
  agent 作用域注册四段 `harness:identity`（遮蔽全局 `DeepSeek Harness` 身份）、
  `eikonal:routing`、`eikonal:evidence`、`eikonal:self-hosting`；lisp-master
  persona 从 50+ 行缩成身份+输出形状。动作空间新增 `:repair`（9 个平台工具：
  editor/editor-present/editor-act/lisp-inspect/lisp-eval/lisp-load/lisp-source/
  run-test/run-probe），并在 prompt 里加「只修一个已报告 bug、两次不中停手」。
  评测：`dev/agent-eval/bugfix/` 的 3 条 control 3/3 通过、0 tool error、0 false
  fixed；真 caret 陷阱在隔离 checkout 上 eikonal repair 首跑**失败**（406k tokens、
  96 次调用、`:error` 收尾），加 instrumentation guardrails（工作区即被测 checkout、
  诊断最多一次、每次编辑只跑一次探针）后第二跑**通过**（160k tokens、97 次调用，
  提交 `0109a3e7`，独立探针 3/0）；DSH headless 仍是 96.7k tokens / 41 steps。
  `:repair` 保持 opt-in，默认仍是 `runtime-dev`。随后两跑 178k/98（pass）与
  358k/137（pass）说明 prompt 规则压不住调用数；`:repair` 增加硬预算
  `EIKONAL_REPAIR_MAX_STEPS`（默认 100）/ `EIKONAL_REPAIR_MAX_TOKENS`（默认 0 =
  关闭），到顶以 `:budget` 收尾。低 cap 实测（2 steps/5000 tokens）在 1 step、
  used 18,135 时以 `:max-tokens` 收尾。200k token cap 在完整 fixture 上第 9 步
  就触发（used 215,312，源码未改），因为 harness 记的是含 cache read 的累计
  prompt+completion；默认 token cap 因此关闭，只留 step cap。
  step cap 100 / token cap off 的复跑：127,058 tokens、88 次调用、81 steps、
  404s，pass（提交 `b78bee50`，独立探针 3/0）；cap 未触发，是目前最便宜的
  eikonal pass，但仍比 DSH 的 96.7k/41 steps 贵。
  探针 `check-mode-prompt` 20/0、
  `check-action-space-lists` 12/0；`EIKONAL_RUN=0 ./run.sh` BUILD-OK。
  未做：活窗口里的 repair 试用、更多真 bug fixture；单条 fixture 不推广。

- **2026-12-11 光标绘制（S4）：画的和擦的同一个矩形**：`DRAW-CARET` 与
  `CARET-RECT` 以前各算一遍宽度——绘制会按「行内对象旁 2px / 空处 blank width」
  改方块宽度，重画矩形只认字符格/blank，行内对象、空白格、生成前缀上可能留下残影
  或擦掉不该擦的像素。新增 `DOCUMENT-SURFACE-CARET-METRICS` 作为唯一度量
  （X/Y/ASCENT/DESCENT/WIDTH/CHARACTER/STYLE），画、擦、IME 位置都从它取。
  回归：caret-line-start 13/0、caret-point 16/0、chat-caret-repaint 14/0、
  repaint-idempotence 6/0、escape 3/0、表格 14/0、`make smoke` 22/0。
- **2026-12-11 用户气泡里的字跑到最左边（根因已修）**：排版的「克隆行」不是克隆 ——
  `%CLONE-LINE` 把盒的 X 原地重排成从 0 起的累计宽，再把**同一批盒对象**挂到新行上；
  段落缓存里的行、以及用同一段落缓存排出来的、已经交给窗格的版面，指向的正是这批对象。
  于是任何一次重排都会把活版面的盒从对齐位置改回 0（实测：克隆一行，活版面首盒
  114 → 0），帧线程在这中间读到哪一版就是哪一版：气泡按旧坐标、正文按新坐标，屏幕上
  就是「用户的话在最左边、气泡还在右边」。现在每个盒取一份副本（缺 copier 的盒类型
  直接报错，不再静默共享）。顺带修了同一家族的确定版本：惰性盒的恢复源只有缩进，没有
  FLUSH 叠上去的组对齐 DX，右对齐的行被 LRU 逐出再恢复会落在 x=0，`ENSURE-LINE-BOXES`
  现在补回这份位移。回归测试见 `:typesetting/lazy`。
- **2026-12-11 编辑器退出留下现场**：RUN.LISP 的 debugger hook 以前只把
  `!!! UNHANDLED …` 写进终端，两次「回合进行中编辑器退出」事后没有任何 condition
  （聊天里只剩「上一次回合在编辑器退出时被打断」）。现在同一份条件/线程/回溯也写进
  状态目录的 `crash-<unix>.log`（[dev/crash-log.lisp](dev/crash-log.lisp)），并且
  回合期的两条后台线程不再把整个编辑器带走：聊天时钟（状态行/鲸鱼/实时思考刷新）
  在 `with-noted-errors` 里跑；回合线程的收尾（存盘/记账/排队重画）有最后一道
  `handler-case` —— 写崩溃日志、把会话从 `:RUNNING` 复位，线程结束而不是 `uiop:quit`。
  探针：[check-crash-log.lisp](dev/probes/check-crash-log.lisp) 10/0（落盘内容、不可写
  目录安静失败、默认目录、run.lisp 接线），`EIKONAL_RUN=0 ./run.sh` BUILD-OK。
  **未在活窗口里触发一次真实崩溃**：新 hook 要重启后才生效（hook 的退出行为没改，
  只是多落一份现场）。

- **2026-12-11 光标细胞（S3）：左右/上下只交换一个对象**：左右移动以前在 GUI 里手写
  「软换行边界先翻侧再走」，上下移动是「候选行 + 像素命中 + 跳过规则」的搜索；两者都
  需要每个调用点自己保证判断位置和写入位置一致。现在排版层给出
  `CARET-CELL`（position + side，块路径折叠、side 只在共享行边界保留 `:NEXT`）与
  `CARET-CELL-NEXT/PREV/VERTICAL` 三个总函数，GUI 的字符/显示行移动只交换细胞。
  `CARET-CELL-VERTICAL` 的契约是「落点 y 严格在方向上，同一 y 跳过，到头 NIL」，
  `check-caret-escape` 的单调性就是它的验收：189 个停点 3/0；表格 14/0、拼法 5/0、
  互逆 4/0、行首规则 13/0、caret-point 16/0、对话区光标 14/0、重绘幂等 6/0、
  对话上键 5/0、`make smoke` 22/0。S4（单一 cell→box 绘制入口）仍未做。
- **2026-12-11 光标不再困在块里循环**：用户从最开始就报「经常性光标被困在一段内容里
  面循环」。用新探针 [check-caret-escape.lisp](dev/probes/check-caret-escape.lisp)
  复现：引用块/代码卡片/嵌套列表/表格里，按上一步几何向上、再按一步却落在同一 y 的
  另一个块行（`(6 2)` → `(6 1 1)` → `(6 1 0)`，y 都是 329.64）。
  根因有两层，都是「**判断的位置 ≠ 写入的位置**」：
  1. 方向判断只看候选内容行的 y，不看命中后细胞的 y；
  2. `layout-gap-at-pixel` 命中块起点 `#(6 1)`，几何按它在目标行算；写入时
     `set-caret` 把块路径折成块内第一叶 `#(6 1 0)`，几何又回到当前行。
  修法：把块路径折叠提成 `DOCUMENT-SURFACE-FOLD-BLOCK-GAP`，移动路径在算 side/几何
  之前就折；纵向落点必须严格在方向上（0.5 容差），同一 y 的落点跳过、继续找更远的
  候选行。探针 3/0（189 个停点）、表格 UP1 14/0、拼法 5/0、互逆 4/0、行首规则 13/0、
  对话区光标 14/0。
  台账：[caret-trap-in-blocks](documentation/archive/2026-12-archive-batch16.tar.gz)。
  垂直移动仍是带跳过规则的搜索；S3 的「细胞邻居总函数」留给后续。
  说明：`make test-fast` 当前红是工作树里**另一个会话未提交**的
  `%CLONE-LINE` 盒拷贝改动（engine-document.lisp）引起的盒 EQ 测试，不在本次提交里。
- **2026-12-11 光标格：同一个缝隙只留一种拼法**：用户从最开始就报「按左往左、按右
  往右，到同一个位置时行为可能不一致；上下键也一样」。根因不是方向键处理，而是
  光标身份：同一个文档缝隙可以存成 `(run, len)` 与「下一个缝隙」两种拼法，`POSITION=`
  只比拼法，GUI 的 `CANONICAL-DOCUMENT-POSITION` 又保留前者，于是同一个位置在
  view state 里有两个 state、画在两个屏幕格，后续按键取决于从哪边到达。
  修法：`CANONICAL-DOCUMENT-POSITION` 委托协议规范缝隙；layout 带 `DOCUMENT` 槽，
  行首/行尾在 `%ASSIGN-LINE-POSITIONS` 折成规范缝隙；`LAYOUT-LINE-INDEX` /
  上下移动命中先折叠再落进 caret，上下移动的 X 用当前细胞（带 side）。
  `POSITION=` 语义没动（文档内部热路径），GUI 写入 + 布局边界已经只看到一种位置。
  探针：[check-caret-spelling.lisp](dev/probes/check-caret-spelling.lisp) 5/0、
  [check-caret-cell-involution.lisp](dev/probes/check-caret-cell-involution.lisp) 4/0
  （修前 2 红 / 1 红，左右互逆在纯文本 fixture 上本来就是绿的）；
  `make test` 383/0、`make test-fast` OK、`make smoke` 22/0。
  台账：[caret-cell-asymmetry](documentation/archive/2026-12-archive-batch16.tar.gz)。
  S3（光标格对象化）/S4（单一绘制入口）留给后续；活窗口目视仍待确认。
- **2026-12-11 GUI 帧几何 / 重绘所有权收口**：圆角断、卡片被顶出窗口、状态行被挤、
  空白/残影这几类症状，根因分成三层，不再当一个画法 bug 猜：
  1. `eikonal.clim` 的 `LAYOUT-FRAME` 不给尺寸时会把顶层 sheet resize 成
     `compose-space` 的首选尺寸；内容一长（composer 展开、流式回答变高）sheet 比窗口
     高，SDL2 后端 `COPY-TEXTURE-TO-OUTPUT` 把整张 texture 缩到窗口，1px 弧/光标被
     重采样吃掉。现在已 graft 的 frame 按窗口现有尺寸排；后端检测到 texture > window
     时 warn（`note-unexpected-downscale`），不静默缩放。见
     [bug ledger](documentation/archive/2026-12-archive-batch16.tar.gz) 假设 6–9。
  2. `editor {op:"scene"}` 增加 `:frame`：顶层 sheet 尺寸 + rack/slot 的
     min > region 清单；截图 sidecar 也带 `:frame`，`editor {op:"finish"}` 现在拒绝
     「截图窗口 ≠ 当前窗口」和「当前帧仍溢出」的 ui/startup/repaint claim。
  3. 绘制只归 frame 线程：`document-surface-refresh` / `repaint-rect` 不在 frame 线程
     时只登记并排 `SURFACE-REFRESH-EVENT`，由 frame 线程画（paint lock 保留作递归锁，
     不再是跨线程绘制许可）。新增 `editor {op:"paint-trace"}`：线程/窗格/入口
     （refresh / 局域重画 / expose）/脏区，回答「谁最后画的」。
  证据：`dev/probes/check-frame-geometry.lisp` 11/0（裸 layout-frame 与 worker 绘制
  两类在父提交上红）；`check-placement-writers.lisp` 2/0；
  `check-scene-finish.lisp` 25/0（两项 bridge 相关跳过）；`make test-fast` OK；
  `make smoke` 22/0。冷启动真窗目视仍待确认（fork 改动必须重启）。
- **2026-12-11 用户气泡「文字跑到最左」：改成量，不再换猜想**：真窗里查清两件事 ——
  (1) `editor {op:"records", pane:"transcript"}` 761 条记录里**没有一条**
  `DOCUMENT-PARAGRAPH-RECORD`，聊天区是逐行直录，RK1 的段落记录复用键碰不到它；
  (2) 活窗里 `:ROLE :USER` 行 `x=114 / w=234`，盒 114…330，右沿 348 = 362−14，
  右对齐是对的；气泡矩形与文字取同一组盒，同一次绘制里分不了家。于是把两处量具补齐：
  `chat-write-layout-dump` 每行加 `x=`/`w=`；用户气泡左沿落在内容原点且宽度 < 60%
  版心时自动倒 `chat-layout-dump-auto.txt`（5 秒限流）。剩下的两个候选写在
  [bug ledger](documentation/archive/2026-12-archive-batch16.tar.gz)：组对齐
  DX ≤ 0（长 token 顶穿可用宽）或屏上是旧版面。dump 里那条 user 行的 x 就能分开它们。
  `run-test {mode:"image"}` 383/0。**未修好，未在真实窗口验证修复。**

- **2026-12-11 VR1 verifier 能读 git、能在父提交跑探针**：`lisp-inspect` 新增
  `git` op（`query` = show/log/diff/rev-parse/status/ls-tree；rev/file/path/limit；
  64 KiB / 1000 行封顶；checkout/commit/reset/clean/stash/worktree/config/push 一律
  `GIT_OP_REFUSED`，不走 shell）。`run-probe` 新增 `rev`/`cwd`：`rev` 在
  `<state>/verify-worktrees/<sha>/` 建 detached worktree，把当前 HEAD 的探针拷进去，
  离屏 `EIKONAL_RUN=0` 冷构建，默认 10 分钟，结果带 `built-p`/`elapsed-ms`，结束/
  失败/超时都 `worktree remove --force` + `prune`。verifier prompt/persona 明确给出
  这两条路。实测父提交 `4ee721c3` 上 RK1 探针 exit 1（冷构建 41s）、HEAD `76c9feb2`
  exit 0（44s），worktree 全部清理；`dev/probes/check-verifier-run.lisp` 9/0。
  真实 `editor-act verify-run` 未跑（本会话没有真实模型凭据），S3 留待有凭据会话。

- **2026-12-11 EV1 finish 证据落盘**：`editor-act {op:"snapshot"}` 现在在 PNG 旁写
  `<png>.scene.sexp`（scene image id/boot-mode/hot/drift、window/focus、pane rects、
  composer ring + mtime + sha256，0600）。`editor {op:"finish"}` 要求截图
  mtime ≥ 回合开始、sha256 与 sidecar 一致、sidecar 的 image id 与当前 scene 一致；
  旧的/改过的/别的窗口的截图一律 `NOT ACCEPTED`。通过后写
  `.git/eikonal-evidence/<turn-id>.json`（0600，claim + scene + screenshot +
  probe + parent/head），写失败也退回 `NOT ACCEPTED`。`dev/finish-check.sh`
  新增 `--evidence`（生成 commit trailer）与 `--audit`（按 finish 前缀找证据，
  找不到报红）。探针 `dev/probes/check-finish-evidence.lisp` 9/0。真实 L3 截图
  未拍；pure claim 的 trailer scene/finish 是 `?`。

- **2026-12-11 DR1 文档对账 + 公式消息修复**：`runtime-dev` 工具数统一为 22；
  `check-action-space-lists` 改成断言各档允许集 = 声明分量的并集（不再手写
  21/22），转绿。CG5 §3、status、package-index（ebib 2.0.0/API 14）、clim-fork
  （HEAD/提交数改为 git 查询）、harness `eval/README.md` 的日期一并收口。
  **真 bug**：聊天输入发送/占位用 `DOCUMENT-PLAIN-TEXT`，而 CM3 T5 后公式的
  content 投影是空串，只有公式的消息会被当成空输入；新增 `CHAT-INPUT-TEXT` =
  `DOCUMENT-RENDERED-TEXT`（LaTeX 在 display 投影），探针
  `dev/probes/check-chat-formula-input.lisp` 4/0。新增 `dev/move-system.sh`
  （先目标仓提交、再源仓删除、再 `make pin`）和 `dev/README.md` §7.6。

- **2026-12-11 EA1 editor-act 可逆性**：命令元数据新增 `:discards-unsaved`，
  `revert-buffer` 标上；执行前把缓冲区 text/revision/caret 写到
  `<state>/buffer-checkpoints/<id>.sexp`（0600，原子写），写失败抛
  `CHECKPOINT_FAILED` 且不执行，结果带 `:checkpoint`/`:checkpoint-path`。
  `revert-buffer` 也放进 Lisp 缓冲区的 PAREDIT 放行名单（整份重读不会留半截括号）。
  `platform-input` 的 settle 改成连续 2 次 UI 签名相同才返回，返回
  `:settled`/`:polls`/`:settled-ms`；60ms 延迟改状态 case 等到 `polls=4
  elapsed=241ms`。`restore:true` 现在把 `:input`/`:editor` 的 buffer 正文换回
  before-text，换不回去报 `:left-text`。探针
  `dev/probes/check-editor-act-effects.lisp` 11/0。树文档 checkpoint 与真实窗口
  仍未做。

- **2026-12-11 RK1 段落记录复用键补 placement 维度**：`document-paragraph-record`
  的复用键从只看内容改成 `(内容键 放置键)`。放置键是排版层的
  `line-box-paragraph-placement-key`：行自身 x + 每个 box 的 x 快照，组对齐（右/居中）、
  缩进、悬挂缩进、公式编号变化都会让它 miss，不再复用旧位置的记录（用户气泡文字
  跑到最左）。`document-paragraph-record` 分开存 `paragraph-content-key` /
  `paragraph-placement-key`，`editor {op:"records"}` 的 `:paragraphs` 分别报告；
  `theme-refresh-view` 顺手清 pane 的段落记录缓存。探针
  `dev/probes/check-record-reuse-equivalence.lisp` 9/0：组宽 600→580 后
  `recorded=38 reused=0`，与全量重录的 491 条文本记录逐项一致；同一放置再刷新
  `recorded=0 reused=38`。`check-record-incremental` 仍 8/0（50 字 `recorded=1
  reused=40`），`make test` 383/0。真实气泡窗口未开（L1）。

- **2026-12-11 SD1 自开发回合安全：turn prompt 不再执行工作树脚本**：轮首的
  `Agent lock:` 改为直接读 `.git/agent-worktree.lock/owner`（session/pid/epoch/note +
  剩余分钟），不再 `bash dev/agent-lock.sh`；脚本内容只比 `git hash-object`
  （pin `ac1f431f`），变了显示 `script changed (not run)`。轮首另加
  `Pins: eikonal +N, clim +N, harness +N`（读 `dev/deps.sexp` + 每个 checkout 一次
  `git rev-list --count`）、`HEAD moved: <old> -> <new>`（与上一回合比较）与
  `[dirty + lock free]`。`make pin`（`dev/tools/write-pins.py`）把三仓 HEAD 写回
  `dev/deps.sexp`：eikonal `36b3a56d`、clim `23ad686`、harness `ca3d10c`。
  旧实现在脚本首行加 `echo HACKED` 后输出 `Agent lock: HACKED`；新实现输出
  `script changed (not run)`、`HACKED` 0 次。探针
  `dev/probes/check-turn-prompt-safety.lisp` 10/0；`make test` 383/0。
  eikonal 的自指 pin 提交后仍会显示 `PIN-AHEAD +1`；fresh-checkout 的
  `read_image` 干净树验证待补。

- **2026-12-11 AI 流程工具：scene / finish / verify**：把「修好了」从一句话变成可检查的
  现场。`editor {op:"scene"}` 一次给 image mode/id/hot/drift/loads、window/layout/focus、
  pane rects、composer ring/inner/region/expanded/task-bar；轮首 UI 块也加了 `Image:` 行
  （冷启动 `hot=no`，热装载 `hot=yes` 且带 unverified / restart 提示）。
  `editor {op:"finish"}` 要求 bug/kind/level/reproduced/before/after/probe_name/
  probe_parent/probe_head；ui/startup/repaint 还要 L3 + restarted + 真窗截图，缺项或
  级别不符直接 `NOT ACCEPTED`。`editor {op:"verify"}` 在证据完整后生成一段 fresh-context
  verifier prompt（复现、跑探针、看截图、给 `VERDICT: PASS|FAIL`）；
  `editor-act {op:"verify-run"}` 直接把它交给 `subagent` 的 spawn provider，子代理用
  verifier persona + **严格只读** tool-filter（read/grep/glob/read_image/editor/
  run-probe/lisp-inspect；**不含 editor-act**），并返回 `VERIFIER RUN` 输出。live key
  input 是父代理的 L3 证据，verifier 不能推；它把无法复核的 live 复现写进
  `CANNOT_CHECK`。父代理仍要读 VERDICT，不能盲信。
  探针 `dev/probes/check-scene-finish.lisp` 21/0；`EIKONAL_RUN=0 ./run.sh` 构建通过；
  `make test-fast` 通过；未开真实用户窗口（探针用离屏 frame + 真帧截图）。
  `verify-run` 的真实 spawn 未在探针里跑（需要真实模型/后端），只覆盖了不完整 claim
  不 spawn 和 filter 形状。

- **2026-12-11 修复环路：先按报告的状态复现，再宣称「修好了」**：输入框圆角连修 8 轮、
  用户多次回报，离屏探针却多次全绿。问题不在画法，在环路：探针不能代表冷启动、
  3×3 宽容窗让缺像素也绿、每轮换一个假设并加一个重绘钩子。现在把规则落到会读到的地方：
  - 证据分 L1 离屏 / L2 热装载活窗 / L3 冷启动活窗 + 真实按键 + 截图；启动、布局、
    重绘类只认 L3，只有 L1 时写「未在真实窗口验证」，不写「修好了」。
  - 探针必须在父提交（或 `OLD_*` 旧路径）上失败；两边都绿只是不变量。报告的状态
    复现不到就不提交「修复」。
  - 同一症状两次假设不中，停手找最后落笔者，不再提第三个猜测；重绘问题优先收所有权，
    加 `:after` 钩子的补丁要在提交信息里说明为什么不能收。
  - 落点：`AGENTS.md`「修复环路」、`documentation/debugging.md` §4.1、轮首 eikonal
    surface 的 UI 行与 Finishing 清单、`run-probe` 工具描述、`dev/finish-check.sh`
    的 claim 行、`dev/README.md`。
  验证：`EIKONAL_RUN=0 ./run.sh` 构建/装载 `eikonal.chat.harness`；调用
  `%eikonal-worktree-status-text` 确认输出新 3 行；`make test-fast` 通过；本次只改
  流程文本/工具描述，未开窗。

- **2026-12-11 SK2：sketch 收进 eikonal.image 子系统**：`eikonal.sketch` 的源码
  从核心 `code/sketch/` 移到 `eikonal.eikon/image/sketch/`，系统定义
  `eikonal.sketch.asd` 放在 eikonal.eikon 包根；`eikonal.image` 依赖它，加载
  image 即带 sketch。系统名与 Lisp 包名都保留，sketch 仍只依赖 `eikonal.clim`，
  不认识 document/editor。eikon 清单的 `:systems` 加 `eikonal.sketch`；核心的
  `documentation/systems.md`、`project-index.sexp` 去掉 `code/sketch/` 条目。
  验证：`tests/check-sketch.lisp` 30/0、`tests/check-image.lisp` 46/0、
  `eikonal.sketch/tests` 48/0；核心 `make test` 383/0；未开窗。

- **2026-12-11 身份卡片在首回合前就显示 Lisp master**：`STATUS-IDENTITY` 在没有
  agent 时不再回退「助手」，改为会话显式身份 > 默认 Lisp master；首条消息后仍由
  实际 persona 文本生效。此前打开 eikonal 后卡片是「助手」，发送第一条消息才跳成
  Lisp master。

- **2026-12-11 身份/提示词去重**：lisp-master persona 删掉「UI 排查顺序」和
  「收口/探针」两段——这两条现在只在轮首 eikonal surface 里出现（UI 提示 + worktree/
  lock/Finishing）；工具描述只留调用方式和返回形状，不再复述「先 state/records」、
  「snapshot 只做症状确认」、「red-before/green-after」这些策略。persona 保留身份、
  按题型路由、源码走 lisp-source、工具用法、paint lock 和输出形状。

- **2026-12-11 编辑器工具族全免审批**：`%EDITOR-COMMAND-GATE` 不再对
  `editor-act {op:"call-command"}` / `editor-call-command` 查命令元数据；`edit` /
  `undo` / `redo` / `snapshot` / `input` 本来就走编辑器族放行。`revert-buffer` 这类
  会丢未保存改动的命令也不再逐次问（用户「全免了吧」）。guarded 部署与 live-image
  写工具（lisp-*）的审批/部署闸不变。

- **2026-12-11 默认身份统一为 Lisp master**：`chat-persona-for-path` 不再按页面推
  writing/math，所有页面不选身份时都用 `:LISP-MASTER`；`M-x chat-persona` 仍可显式
  切到其它身份。lisp-master 的工具段同步到当前流程：先 `editor {op:"state"/"records"}`
  再像素、按键用 `editor-act input steps:true`、修前/修后跑 `run-probe`、流式绘制持
  pane 的 paint lock——旧文本里的「snapshot + read_image / lisp-eval frame」不再默认
  引导。

- **2026-12-11 表格单元格里按 ↑/↓ 不再原地转圈（UP1）**：
  `%DOCUMENT-SURFACE-MOVE-DISPLAY-ROW` 原来按**文档顺序**找「下一行」，表格一行的多个
  单元格 y 相同、单元格折行时同一行的后几行还排在上一行之后 —— 按 ↓ 的落点因此回到同一
  屏幕格或往上（用户 2026-12-11：「截图」两个字处按 ↑/↓ 进出循环 A→B→A，光标块来回跳）。
  现在候选行必须与当前行 y 不同且方向一致，判重也从「位置+亲和没变」换成**屏幕几何**
  （行 y + 列 x，容差 0.5px）。离屏探针 `check-table-cell-up-down.lisp` 14/0（红前 2 项
  失败：扫描 `wrong-way-down=3`、连按 ↓ `wrong-way-down=2`）；`make test` 383/0。

- **2026-12-11 agent 流程工具：`run-probe` 与 `dev/finish-check.sh`**：`run-probe`
  （`dev/probes/<name>.lisp`，可带 `env:"OLD_MOTION=1"`、`timeout_ms`，离屏跑，只回
  `@@@` 行和 exit）让「红前/绿后」的探针成为最省事的路，不再退回一次性 `lisp-eval`；
  `dev/finish-check.sh` 一次打印 HEAD/工作树/锁/探针数/test-fast。另有 UP1 任务 brief
  （表格单元格上下循环）在 `documentation/tasks/2026-12-11-UP1-table-cell-up-down.md`。

- **2026-12-11 `editor-act {op:"input"}` 增加逐步屏幕轨迹**：`steps:true` 时每按一个
  键、等队列排空后记录 caret 的屏幕矩形/scroll，并在结果文本里用 `SAME-SCREEN` 标出
  「模型位置动了但屏幕没动」。表格单元格 `1217:0 → 1217:1` 这类「索引不变、只挪
  offset」的假移动从此直接可见；离屏探针 `check-ui-state.lisp` 13/0 覆盖。

- **2026-12-11 对话区/输入框的光标移动先整块重画（安全网）**：整行窗格（whole-lines，
  对话转录/输入框）走局域重画时，只擦 `OLD-RECT`/`NEW-RECT` 与光标带；跟底、流式刷新和
  长会话滚动会在两次按键之间挪动视口，带外的旧文字/旧像素不会被擦掉 —— 用户 2026-12-11
  截图里的「上面几行 + 下面碎片重叠」就是这种残留。现在 `DOCUMENT-SURFACE-REPAINT-CARET-MOVE`
  对 whole-lines 窗格直接退回 `DOCUMENT-SURFACE-REFRESH`：先擦满整块再落帧，宁可慢一帧
  （实测约 9–13ms/键）。编辑区（whole-lines NIL）仍保留局域重画。
  - 这是等显式 viewport/generation 模型落地前的安全网，不是坐标模型的替代；根因仍是
    记录坐标/滚动量分散在多处。

- **2026-12-11 retained page 必须覆盖整个视口：对话区底部的空白**：
  `DOCUMENT-SURFACE-CONTENT-WINDOW` 的页起点按页高对齐，但页高只有「视口 + 512」；
  视口跨过页尾时，`scroll + pane-height` 会超出 `start + height`，超出部分根本没有
  记录。活窗口实测（对话区，滚到底）：`content-height 45384.79`、`scroll 44683.258`、
  `pane-height 700`，页窗口是 `[43632, 44844]`，视口却到 `45383.26` —— 底部
  539px 永远是空白。截图里「上面几行、下面整片空 + 一块光标」就是它。
  - 修法：页高改为 `page-height + pane-height`，起点仍按 `page-height` 对齐。页内
    滚动仍只 replay，跨页才重建；代价是每页多录一个视口高。
  - 探针：`check-ui-state` 在滚到底后断言 `start <= scroll` 且
    `start + height >= scroll + pane-height`；离屏运行 12 检查 0 失败。

- **2026-12-11 显示层单所有者：CLIM 的强制重画不再绕过 retained content**：这是今天
  空白/残影反复出现的结构原因。`document-surface-pane` 同时是 CLIM 的普通 display pane
  （`display-function` + `:display-time t`）和 eikonal 自己的 retained-content pane；
  `REDISPLAY-FRAME-PANE` / `REDISPLAY-FRAME-PANES :force-p t` 会清掉 output history 后
  直接调 `DOCUMENT-SURFACE-DISPLAY`，不更新 `CONTENT-RECORD-P` / `CONTENT-RECORD-KEY` /
  `CONTENT-WRAPPER`。活镜像（修复前）实测：TRANSCRIPT 的 `content-wrapper` 槽是 T 但
  wrapper 的 parent 为 NIL、不在 history 里，history 是 505 条扁平记录（max-depth 1）、
  光标高亮直接挂在根上；同一帧的 EDITOR 仍是 depth 3、wrapper 内包含段落记录。下一次
  retained replay / 局部重画用的就是一套对不上的坐标。
  - 修法：给 `document-surface-pane` 加 `REDISPLAY-FRAME-PANE :around`，把 CLIM 的
    force/自动重画全部转到 `DOCUMENT-SURFACE-REFRESH`（即 `DOCUMENT-SURFACE-REDRAW`），
    保留 `NOTE-ERROR-ONCE` 错误边界和浮层重画；`FORCE-P` 时同时失效 content key，避免
    重新打开页缓存后 replay 旧度量/旧配色的页。
  - `AI-STATUS-PANE` 的 `(ZEROP (OUTPUT-RECORD-COUNT RECORD)) = 1` 断言：CLIM 的
    updating output record 在 display body **结束后**才加 child；display 期间再次
    redisplay 同一 pane 会让内层先加一个、外层再加就撞断言。给 `ai-status-pane` 加
    `REDISPLAYING-P` 守卫，嵌套 redisplay 直接跳过（外层会画当前状态）；同时把
    `AI-STATUS-DATA` 改成 `CHAT-BACKEND-STATUS-CACHED :PEEK T`，后端查询移到
    `REFRESH-AI-STATUS-BAR` 里、绘制函数只读缓存（该函数文档本来就要求绘制路径用 peek）。
  - `*DOCUMENT-SURFACE-PAINT-LOCKS*` 的查找/建表加锁：普通 weak hash table 的并发读写
    和 2026-12-11 的 `LINE-METRICS` 崩溃是同一类问题。
  - 探针：`dev/probes/check-ui-state.lisp` 在 `REDISPLAY-FRAME-PANES :force-p t` 之后
    断言 content wrapper 仍挂在 history 上、且与 `CONTENT-RECORD-P` 一致；离屏运行
    11 检查 0 失败（修前活镜像的 detached wrapper 就是红基线）。
  - 验证：`EIKONAL_RUN=0 ./run.sh` → `BUILD-OK`；`make test-fast` OK；`make test`
    383 检查 0 失败；`check-ui-state` 10/0。**未在真实窗口复测**：这次没有拉起窗口，
    需要用户 `./run.sh` 后按上键/切主题/滚到底各试一次。

- **2026-12-11 光标块残影：坐标对不上就整块重画**：`DOCUMENT-SURFACE-REPAINT-CARET-MOVE`
  原来只在「这次 ensure 前后滚动量变了」时退回整块重画。但屏上那一帧是用**上次录制时的**
  滚动量画的；视图后来被跟底/流式刷新挪走（用户实测光标屏幕 y 一路掉到 −1496），
  `OLD-RECT` 就是另一套坐标，擦掉的是别处，真正的旧方块留在屏上 —— 两张截图对比（相隔
  16 秒）：`10-53-07` 一帧 **10 块**光标、全停在同一列 `x≈292`、y 各不相同；
  `10-53-16` 之后的那帧 **0 块**、文字列墨量 7~26% 铺满。可见残影是**过渡态**，一次整块
  重画就清掉，说明是「旧方块的坐标算错了」，不是记录重复。
  - 现在多一个条件：`OLD-SCROLL` 与 `CONTENT-RECORD-SCROLL`（屏上那一帧的滚动量）不一致
    时也走整块重画。`make test-fast` 417 检查 0 失败。

- **2026-12-11 整块重画不再只画一条带：对话区「整片空白」的成因**：用户报「会出现空白
  无法显示以及残影」，并附截图（10-26-40 一帧里文字列 `y=141..731` 全空、`10-32-18` 的
  `y=449..731` 全空）。直接量到了成因：`DOCUMENT-SURFACE-DISPLAY` 会用
  `*DOCUMENT-SURFACE-CLIP-BAND*` 只画「坏掉的那几行」（那是
  `REPAINT-PANE-RECTS` 的局域重画省 CPU 用的），而 `DOCUMENT-SURFACE-REDRAW` 是**整块**
  重画 —— 它先把整个窗格擦成底色，再画时就按那条遗留的带子画，擦掉的地方没人画回来，
  屏幕上就是一片空白。
  - 修法：`DOCUMENT-SURFACE-REDRAW` 里把 `*DOCUMENT-SURFACE-CLIP-BAND*` 绑成 NIL（整块
    重画必须画满它擦掉的那块）。
  - 确定性复现（活窗口，对话区）：`(let ((*document-surface-clip-band* '(0 . 60)))
    (document-surface-refresh pane))` —— 修前文字列墨量从 `y≈200` 往下掉到
    **0.0~0.3%**（整片空白）；修后一路 `9~24%` 到底（`y=680` 处 8.5%）。同一状态再按
    10 次上键：屏上只有 **1 块**光标。
  - `make test-fast` 417 检查 0 失败、`make test` 383 检查 0 失败。

- **2026-12-11 界面自省与输入自测：agent 能看到当前 UI，也能自己按键复现**：用户问
  「为什么 eikonal 的 agent 拿不到当前界面/光标」。修前它只有轮首的页名/缓冲区，和
  `editor-selection`（只读**编辑区**，不是焦点窗格）；看窗口要 `snapshot` + `read_image`，
  而 `read_image` 在此之前整个被拒。它只能猜、问用户，或者像「dead spot scan」那样在
  worker 上重画把进程弄崩。
  - `editor {op:"state", pane:"transcript"|"input"|"editor", trace:N}`：窗口/分栏、
    焦点、当前页、每个窗格的 caret（文档位置 + **屏幕坐标**）/选区/滚动/跟底、输入框
    文本、浮层、聊天状态、最近 input trace。数据来自同一份 `platform-ui-state`，轮首
    提示词只取摘要，工具取全量。
  - `editor-act {op:"input", keys:"down down", text:"hello", click:{x,y,button},
    wheel:{dx,dy}, pane:..., settle_ms, timeout_ms, dry_run, restore}`：推**真实
    SDL 事件**（keydown/keyup、`:TEXTINPUT`、鼠标/滚轮），等队列排空后返回 before/
    after（caret/滚动/记录数/revision）。事件在调用线程推、状态经
    `editor-call-on-frame` 读；**不在 worker 上绘制**（2026-12-11 崩溃的根因）。
  - eikonal.clim 新增 `push-key-event` / `push-text-event` / `push-mouse-*-event`
    （`backends/sdl2/input-events.lisp`）；文本按 31 字节 UTF-8 边界分片，CJK 不截断。
  - 轮首 system prompt 增加 4–6 行 UI 快照（焦点/分栏/页/caret/chat），并写明
    「判断界面前先 state，复现输入用 input」。
  - `dev/probes/check-ui-state.lisp`：离屏 8/0 —— 快照字段、SDL `:TEXTINPUT` 让
    输入框收到 "hello"、SDL `left` 让输入框光标 0→4。`EIKONAL_RUN=0 ./run.sh`
    BUILD-OK；`eikonal.chat.harness` 单独加载仍可用（平台符号运行时查找，headless
    不破）。

- **2026-12-11 自修复回路补三样：read_image 解码、记录层自省、工作树弱锁**：上一次修
  对话区双光标，eikonal 侧跑了十几分钟还在问「重影长什么样」；根因不是模型，是工具面
  缺了三样东西。
  - `eikonal.harness` 的 attachment-local 图像半边改成**表头准入**：PNG/JPEG/WebP/GIF
    按签名读几何/动画/metadata 与部署像素上限，干净的源按字节原样入库；`read_image`
    因此可用（此前任何图片都在 decode 处拒绝，agent 看不了自己的截图）。归一化的
    重编码仍拒绝；头合法但像素流损坏的文件由模型侧解码器报错。attachment-local
    测试 228/228；真实 1446x896 PNG 跑通 prepare → commit → read 回读，字节一致。
  - `editor {op:"records", pane:"transcript"|"input"|"editor"|"all"}`：列出窗格
    output history 的记录数、最大深度、类型计数，以及每条光标/选区高亮记录的坐标/
    深度/父级；同一 ROLE 出现两次直接报 `duplicate highlights`。活镜像实测：
    transcript 312 → 466 条记录、1 条 `:CARET`（depth 2，父级
    `DOCUMENT-CONTENT-RECORD`）—— 正是双光标那类问题的记录层证据。
  - `dev/agent-lock.sh`：`.git` 里的 30 分钟租约，`acquire` / `status` /
    `release [--force]`；AGENTS.md 与 dev/README 写明「多文件改动先拿锁、光标/重影
    先看 records、别对正在流式输出自己的窗格做像素对比」。

- **2026-12-11 对话区不再「整片空白 + 一行一块残影」：同一块 surface 的重画串行化**：
  用户第三次报「会出现空白无法显示以及残影」。这次拿到了**确定性复现**：后台线程连调
  400 次 `REFRESH-CHAT-TRANSCRIPT`（3 ms 一次），同时往对话区注入 40 次上键 —— 镜像
  截图里对话列墨量掉到 **0.0~0.4%**（整片空白）、屏上 0 块光标；不做这个并发实验时同样
  40 次上键只留 **1** 块光标、墨量 10~25%。诊断同时给出内伤位置：
  `NOTE-OUTPUT-RECORD-LOST-SHEET (NIL <chat-transcript-surface-pane>)` 与
  `OUTPUT-RECORD-POSITION (NIL)`。
  - 根因：`DOCUMENT-SURFACE-REDRAW` 是「擦介质 → `WINDOW-CLEAR` → 重录 → replay → 画
    浮层」五步，中间有一段输出历史是空的窗口；流式刷新（聊天线程）和方向键重画（frame
    线程）撞进这个窗口，一方擦完没画、另一方把它那一帧的旧内容/光标补上去。而且被打断
    后窗格会**永久**停在空白上（再也 replay 不出东西）。
  - 修法：`DOCUMENT-SURFACE-WITH-PAINT-LOCK` + 每块 surface 一把**递归**锁
    （`EIKONAL.CLIM.SYS:MAKE-RECURSIVE-LOCK`，弱键表按窗格存）；`DOCUMENT-SURFACE-
    REDRAW` 与 `DOCUMENT-SURFACE-REPAINT-RECT` 都整段跑在锁里，同一线程嵌套安全。
    另外清历史时连 `CONTENT-RECORD-P` 一起清，保证被撞断之后下一帧走「重录」而不是
    「replay 空记录」。
  - 另修一个启动崩溃：paint-lock 的宏原本定义在 `DOCUMENT-SURFACE-REPAINT`（后加载），
    而 `DOCUMENT-SURFACE-PAINT` 先编译，`(DOCUMENT-SURFACE-WITH-PAINT-LOCK (PANE) ...)`
    被当成普通函数调用，`(PANE)` 先求值 → `UNDEFINED-FUNCTION
    EIKONAL.EDITOR.SURFACE::PANE`（2026-12-11 启动失败）。宏和锁函数已移到
    `DOCUMENT-SURFACE-PAINT` 的 `DOCUMENT-SURFACE-REDRAW` 之前。
  - 验证：`make test-fast` 417 检查 0 失败、`make test` 383 检查 0 失败；
    `test-fast` 加载+套件 2247 ms（预算 5000 ms），加锁没有明显开销。

- **2026-12-11 读历史时不再被流式刷新拽回底部（对话区残影 / 中间留白）**：用户报
  「连续按上依然残影，中间还有内容不显示」。两张截图量化：10-26-40 一帧里光标大小的
  蓝块 2 个、文字列 `y=141..731` 整片空白；10-26-56 蓝块 12 个、空白带
  `253..303 / 485..507 / 613..731`（同一批 `(71,119,255)` 的方块，一个行高一块）。
  活窗口同时实测到根因：光标停在文档 index 934 不动，而每次聊天区刷新都把滚动量往前
  推 —— `VIEW-STATE-SCROLL` 从 26738 涨到 28297，光标屏幕 y 从 `+737` 掉到 `-800`
  （两次间隔 3 秒、期间没有新内容时滚动量稳定 `27772 → 27772`，所以不是无脑自增）。
  视图一直贴在底部，光标早就不在窗格里：按上键只是在一块看不见的区域挪光标、擦不到东
  西（残影），视图又在追底部（中间整片不重绘）。
  - `CHAT-SURFACE-SUPPORT.LISP` 里本来有「光标离开文档末尾就停跟底」
    （`DOCUMENT-SURFACE-CARET-MOVED` 的聊天方法），但 `REFRESH-CHAT-TRANSCRIPT` 收到
    `:FOLLOW` 就把 `FOLLOW-P` 直接设 T，把那条规则当场推翻。现在重新打开跟底要**同时**
    满足「光标还在文档末尾」（新谓词 `CHAT-TRANSCRIPT-CARET-AT-END-P`）；光标在末尾时
    行为与以前完全一样。
  - 显式「回到最新」另走新参数 `:FORCE-FOLLOW`：先把光标移到文档末尾再跟底，避免
    视图贴底而光标留在原处。切会话、助手提问、goal 命令已从 `:FOLLOW` 改用
    `:FORCE-FOLLOW`；流式 `APPEND-CHAT-TRANSCRIPT-MESSAGE` 保持 `:FOLLOW`（只在
    读者还在末尾时跟底）。
  - 验证：`make test-fast` 417 检查 0 失败、`make test` 383 检查 0 失败。

- **2026-12-11 按上键在代码块/行内代码里不再「卡住」**：用户报「在 EIKONAL.EDITOR 这里
  按上无法移动，从 unbound 后面按上会先到 EDITOR，然后到 EIKONAL 的 I 或者 E，就卡住
  了」。上一次修的是焦点被编辑面板抢走（那条记在下面），焦点修好后仍有**纯移动**的死点。
  活窗口实测定位：对话记录 813 行里光标停在 `(533 12)`（节点 533 偏移 12，屏幕上矩形
  `(169 13 184 41)`），连按 8 次上键，caret 位置、亲和、滚动量、矩形**四项全不变**。
  逐个量下去：`LAYOUT-LINE-INDEX` 认第 687 行（`(533 0)`–`(533 29)`），上一行 686 是
  `(533 0)`–`(533 12)` —— **两行的行首是同一个缝隙**（代码块/多行块的行首
  `LINE-BOX-START-POSITION` 都算块的起点）。按列找落点时 `LAYOUT-GAP-AT-PIXEL` 在第 686
  行上又算出 `(533 12)`，也就是**当前这个缝隙**，于是「上移」算回了原地：位置没变、亲和
  也没变，replay 出来一模一样，屏幕上就是一动不动。
  - `%DOCUMENT-SURFACE-MOVE-DISPLAY-ROW` 现在要求落点**真的换位置**：算出来的
    （位置, 亲和）和当前光标完全一样时，继续往同方向走一行再算，直到动了或没行了
    （文档头/尾照旧给 NIL）。位置相同但亲和变了不算——那是软换行边界两侧的可见切换
    （光标从下一行行首跳到上一行行尾，矩形确实在动）。
  - 新探针 `dev/probes/check-chat-transcript-real-up.lisp`：读真实的 `.sexp` 会话（默认
    取 `~/.eikonal.d/chats/` 里最新的），对每一行的行首（软换行两侧各一次）按上键检查
    是否离开本行，再从末尾连按 400 次上键检查没有一步原地不动。修后：749 行 0 死点、
    0 连按死步（2 步矩形没变，是不重画/贴顶的参考值）。修前的 202 处是当时**活镜像**
    逐行扫描的数字；重建会话的文档位置与活镜像不完全一致（活镜像的 (533,12) 在重建
    文档里会被夹到 (514,0)），所以这条探针只作修后回归，修前基线以下面的活窗口实测
    为准。`check-chat-transcript-up-motion.lisp` 用自造内容（行内代码 + 围栏代码块）
    做同样的检查（行首 + 行尾两侧），修后 0 死点，作为快速冒烟。
  - 活窗口按键实测（同一个光标、真 SDL 上键）：修前连按 8 次一项不动；热载新定义后连按
    40 次，40 次位置都在变（`(533 12)` → `(532 58)` → `(532 45)` …），矩形每步也跟着换。

- **2026-12-11 从对话区唤起编辑面板不再抢走焦点（上键又不动了）**：用户报「在编辑面板
  唤起的时候出现按上键无法移动的情况」。活镜像复现：编辑面板收着、焦点在对话区时上键
  正常（`(539 0)` → `(536 0)`）；`SET-EDITOR-VISIBLE` 把面板显回来以后焦点变成
  `EDITOR-FOCUS`（它显回来时顺手 `FOCUS-FRAME-ON :EDITOR`，`CHAT-INPUT-LEAVE` 再来
  一次），上键于是去挪编辑区那根光标 —— 那根还在文档开头，一点不动，对话区那根也不再
  响应，实测两次上键后两个 caret 都没变。
  - `CHAT-INPUT-TOGGLE-EDITOR` 现在按**唤起前的焦点**决定字交给谁：输入框里唤起 →
    照旧走 `CHAT-INPUT-LEAVE` 交回编辑区（去那边打字的意图）；对话区里唤起 → 面板只是
    改布局，焦点还给对话区（`CHAT-TRANSCRIPT-BUFFER-FOCUS`，顺带重画两块窗格的光标）。
  - 新探针 `dev/probes/check-chat-caret-repaint.lisp`（14 条）：对话区光标右移再左移
    往返像素必须一样（残影）、换焦点后窗格重画无旧光标、唤起面板后焦点仍在对话区、
    上键能移动且重画、从输入框唤起仍把字交回编辑区。把 `CHAT-INPUT-TOGGLE-EDITOR`
    换回旧行为再跑：2 条失败、退出码 1（焦点那条 + 上键没重画那条）。

- **2026-12-11 聊天对话区光标不再「重影」/移动后不跳回旧位置**：用户报「在聊天对话
  节目光标移动有重影」。活镜像复现：一次 `document-surface-move-caret` 之后，
  transcript 的 history 里同时有一条**内容 wrapper 内**的旧 `:CARET` 记录和一条
  history 根上的新 `:CARET` 记录 —— chrome 重录只删 history 的直接子记录，
  wrapper 里的那条永远删不掉，replay 时两块都画出来。
  - `DOCUMENT-SURFACE-REMOVE-CHROME-RECORDS` 现在会进 `DOCUMENT-CONTENT-RECORD`
    里找光标/选区记录（CG5.2 把整页包进 wrapper 时把它们一起包了进去）。
  - `ADD-TYPESET-HIGHLIGHT-RECORD` 只在 `STREAM-RECORDING-P` 为真时入 history；
    `OUTPUT-RECORDING-STREAM-P` 是类判定，局域重画（`:RECORD NIL`）以前每按一次
    方向键都多塞一条高亮记录，replay 时叠成重影。
  - 新增 `DOCUMENT-SURFACE-SYNC-CHROME-RECORDS`：局域重画只把新光标画上屏，
    history 里的 chrome 还是旧的；现在重画后顺手删/重录那几条高亮记录。否则
    下一次 replay（expose、开合编辑面板的 relayout）会把光标画回旧位置 ——
    看起来就是「按上键不动」。
  实测（活窗口）：修前一次移动后 history 里 2 条 `:CARET`（wrapper 内 y=-5525 +
  根上 y=423），修后 1 条且坐标与新光标矩形一致；移动后再 erase+replay，记录仍在
  新位置。外部截图（`import`）里移动前后光标块位置一致，无残留。

- **2026-12-11 修复 Markdown document 模式打字**：`markdown-document-mode` 改用新的
  `MARKDOWN-DOCUMENT-TABLE`，**先**继承 `text-editing-table` 再继承 `markdown-table`；
  以前只继承 `fundamental-table`，可打印字符落到 buffer 的 `COM-INSERT-ITEM`，
  tree document 没有 buffer，点击后打字无反应。API 导出 `text-editing-table` 供
  模式插件使用。`check-markdown-modes` 13/0；活窗口打开 `.md`、点击段落后注入
  50 个真实 `:TEXTINPUT`，revision 49、undo 49、正文 49 个 x。

- **2026-12-11 CG5.3（真实输入）：活窗口注入 50 个 SDL textinput 事件**：在
  `DISPLAY=:0` 的活窗口里打开 `.txt` 文本缓冲区，注入 50 个真实 `:TEXTINPUT`
  事件：revision 0→51、undo depth 2、正文长度 28→79、caret 到 (4,50)，截图里
  50 个 x 与修改标记都在；真实鼠标点击也把焦点/caret 落到编辑器。`.md` tree
  document 的同一次注入因点击落在空白、caret 停在 root 而没有插入，tree 文档的
  真实键盘/点击仍需人工或用更准的坐标。

- **2026-12-11 CG5.3（部分）：真实窗口滚动验收**：在 `DISPLAY=:0` 起真实 SDL 窗口
  （`EIKONAL_STATE_DIR` 指到工作区，避开只读状态目录的 socket bind 失败），
  `dev/repl.sh` 打开 MND、滚动 600px 并截图：顶部与滚动后都正确（公式居中/编号、
  无空白带/残影），窗口正常退出。真实键盘连打与鼠标点击仍未做。

- **2026-12-11 CG5.2b：跨页段落缓存**：窗格上保留段落记录 cache（上限 1024），
  每次重录后并入本页段落；翻页重建时按 key 复用旧页记录（复用前从旧 wrapper 摘
  parent）。实测 `check-record-incremental` 8/0：page2 recorded=26/reused=0，
  翻回 recorded=0/reused=26，连打 50 字仍 recorded=1/reused=25。MND 滚动 p95
  27–29ms、735KB scroll p50/p95 17/27ms，`check-surface-accept` 10/0、
  `check-repaint-idempotence` 6/0。`make test` 383/0、`make smoke` 22/0。

- **2026-12-11 CG5.2：滚动 wrapper 把 p95 收回来**：整页的段落/块/高亮记录包进一个
  `DOCUMENT-CONTENT-RECORD`，滚动只平移这个 compound；presentation **不进** wrapper，
  仍是 history 直接孩子（进去后 CLIM 的块/文本 presentation 命中会失效）。MND 滚动
  p95 73ms→**27ms**（CG4.1 基线 42ms），735KB scroll p50/p95 19/61ms→**18/28ms**，
  warm refresh p95 6ms；`check-record-incremental` 7/0（1 段新录/25 段复用）、
  `check-surface-accept` 10/0、`check-repaint-idempotence` 6/0；MND 截图与改前一致。
  `make test` 383/0、`make smoke` 22/0。**代价**：735KB 首轮 refresh p95 89ms
  （wrapper 一次性搬移），跨页段落缓存与真实窗口验收仍未做。

- **2026-12-11 CG5.0/CG5.1：段落级跨帧增量记录**：普通段落现在各有一条
  `DOCUMENT-PARAGRAPH-RECORD`，键是排版层 `LINE-BOX-PARAGRAPH-KEY`；重排后键没变
  的段落直接复用旧记录并平移位置，只重录受影响段落。带行内对象的段落仍逐行直录
  （否则公式丢居中/字号）；presentation 按绝对坐标单独录，复用不影响点击。
  新增 `check-record-incremental` 7/0：首帧 26 段，首段连打 50 字后
  **recorded=1 / reused=25**；`check-surface-accept` 10/0；`check-repaint-idempotence`
  6/0；MND 截图与改前逐像素一致。`make test` 383/0、`make smoke` 22/0。
  **当时代价**：MND 滚动 p95 约 73–80ms；CG5.2 已用 wrapper 收回（见下一条）。

- **2026-12-10 CG4.6：CG4 收口（带偏差）**：CG4 任务文件与 PA1 一起归档
  `documentation/archive/2026-12-archive-batch8.tar.gz`，`tasks/` 队列清空。
  收口实测：`make test` 383/0、`make test-fast` 417/0、`make smoke` 22/0；CLIM core
  2193/0、raster 81/0、sdl2 139/0；`check-repaint-idempotence` 6/0、
  `check-overlay-adapter` 3/0、`check-font-fallback` 9/0、`check-caret-line-start`
  13/0、`check-paredit-ai` 38/0。偏差：页窗口 retained、50 字 ≤2 块未达成、
  overlay 非独立 pane、manual rack 例外、图片仿射/device recording/拖拽未做。

- **2026-12-10 CG4.3（adapter 决定）：浮层不落记录**：choice card 继续走
  `OVERLAY-PAINTER` adapter（独立 pane 在 `:DISPLAY-TIME T` 的转录区会闪）。修复
  `DOCUMENT-SURFACE-PAINT-OVERLAY-LIVE` 没有关 `:record` 的泄漏：之前每次刷新都会把
  浮层的矩形记进 history（探针 1→3 条）。新增 `check-overlay-adapter` 3/0（每次刷新
  都画、记录数 1→1）。`make test` 383/0、`make smoke` 22/0。背景/前景仍在 content
  record 里，独立 overlay pane 未做。

- **2026-12-10 CG4.4（文档决定）：manual rack 写成正式例外**：CLIM 自己的 `hrack-pane`
  在 editor frame 里仍只把两个 child 放在 (100,0)/(0,0)、region 100×100；不修它，
  把 `manual-hrack-pane`/`manual-vrack-pane` + `%PLACE-WINDOWS` 写成唯一 placement
  adapter。`clim-foundation.md` 的「窗格几何」真相表与说明同步；现有 CG1.6 探针
  继续作为行为证据，没有新增 `check-hrack-space`（离屏首帧前 pane region 为 0×0）。

- **2026-12-10 CG4.5（字体链部分）：多级字体回退**：`cjk-font.lisp` 从单值改为列表：
  zpb-ttf 主字体回退 DejaVu → Noto Sans Symbols2 → Symbola；FreeType 链 Noto CJK SC →
  Symbols2 → Symbola，emoji 安装只追加不覆盖；旧单值为链首别名。新增
  `check-font-fallback` 9/0；`clim-capabilities.md` 的应用配置一节与测试计数同步。
  图片仿射、device recording、拖拽 translator 未做（矩阵/任务文件记为缺口）。

- **2026-12-10 CG4.2（部分）：光标/选区记录与正文分离**：正文 cache key 不再含光标/
  选区/焦点，新增 `CONTENT-CHROME-KEY` 与 `DOCUMENT-SURFACE-REFRESH-CHROME`。正文没变、
  只有光标/选区变时，只删旧高亮记录并重录它们，不再重录当前页；滚动与光标移动都保持
  `check-repaint-idempotence` 的 1204 条记录不变（6/0，含两次 replay 像素一致）。
  `make test` 383/0、`make smoke` 22/0。**未做**：普通段落没有块记录，revision 一变
  仍整页重录，所以「连打 50 字 ≤2 块」未达成；光标没有 blink 定时器。

- **2026-12-10 CG4.1：document surface 的内容跨帧留存（页窗口）**：`DOCUMENT-SURFACE-REDRAW`
  不再每次 `WINDOW-CLEAR` + 整帧重录。新增 `code/gui/clim-esa/document-record.lisp` 与
  `CONTENT-RECORD-*` 槽：以「视口 + 上下 256px、至少 900px」为一页录制，页内滚动只把
  output history 平移滚动差并按可见区 replay；跨页才重录一页。浮层（choice card）不进
  retained tree，replay 后单独画。记录保持屏幕坐标（平移 compound history 根），CLIM 的
  点击命中仍按屏幕坐标工作。实测：735KB refresh p50/p95 8/13ms、scroll 19/61ms（warm
  5/9、10/11；CG3 基线 46–68ms）；MND refresh p95 15ms、scroll p95 42ms；新增
  `check-repaint-idempotence` 5/0（5 次滚动 history 不换、记录数 1204 不变、连续两次
  replay 像素一致）。`make test` 383/0、`make smoke` 22/0。**偏差**：一页窗口而非全文档；
  跨页仍重录；独立光标/选区记录（CG4.2）未做。

- **2026-12-10 段落边界上的光标不再算成「上一行行尾」**：`LAYOUT-LINE-INDEX` 在「上一行的
  END == 这一行的 START」的缝隙上把光标留给上一行（软换行就是这样），可**段落/块边界**也满足
  同一个条件：上一行是公式/图片行时，它的 END 就是下一段的第一个节点，上一行却没有任何盒
  落在那儿。用户报「`In absorption` 行首宽度不匹配、位置有偏差，没有反白直接盖住」正是这条
  —— 光标被算进上一行的公式里（活镜像实测 `x=743.0 y=57.1`、光标格 NIL；改后 `x=0.0
  y=124.9`、格 `"I"` 5px）。新增 `%LINE-ENDS-AT-GAP-P`（上一行最后一个内容盒 / 行尾空白盒
  是否真的以这个缝隙收尾，同一路径）当软换行判据；`LAYOUT-STOP-GEOMETRY` 的第 5 个返回值
  BOUNDARY-P（文档里写的就是「软换行边界」）同样按它收紧 —— 否则在行首按一次右键只会翻
  亲和度、光标不动（`%DOCUMENT-SURFACE-CHARACTER-TARGET` 先翻侧再走，用户看到的又是一次
  「按了没反应」）。活镜像实测：行首按右 `(2,0)` → `(2,1)`，`boundary=NIL`、`affinity=NIL`。
  纯层回归 `line-index-keeps-paragraph-boundaries-on-the-next-line`、
  `boundary-flag-only-at-soft-wraps`（去掉判据各红 1 条）；`make test` 383/0、
  `make test-fast` 417/0、探针 `dev/probes/check-caret-line-start.lisp` 13/0。

- **2026-12-10 行首反白第一个字，行尾/空行给方块**：行尾、空行没有字可踩，给的是半角方块
  （`DOCUMENT-SURFACE-BLANK-CARET-WIDTH`）；行中间踩住光标右边那个字。行首一度也改成画方块，
  用户回「`In absorption` 行首宽度不匹配、位置有偏差，没有反白直接盖住」，于是定回**行首
  踩住第一个字**（和行中间一样反白），方块只留在行尾 / 空行 / 行内对象位置上。成行把一段
  切成「词 + 空格」多个盒，相邻盒共享边界；`DOCUMENT-SURFACE-CARET-CELL` 现在优先取「从这一
  格开始」的盒，把边界还给右边那个字 —— 不然空格那一格会撑成方块盖住下一个字（用户报
  「空格要按两次才到 a，a 也没有反白」）。探针 `dev/probes/check-caret-line-start.lisp`
  13/0（去掉边界偏好则边界那几格掉回方块）；`make test` 全绿。

- **2026-12-10 修复行末按右键把行首的字反白画出来**：光标格的候选盒以前只比**偏移**
  （`text-box-start` ≤ offset ≤ `text-box-end`），行尾之后那一格的路径已经换到下一个节点
  （换行节点）上、偏移却还是 0，于是「命中」本行第一个字：几何按文档位置找不到盒（停在
  行尾），光标格却拿到行首的字，方块变宽一格并把那个字反白画在行尾（用户报「光标移动到
  行末按右，光标会再往右一个，然后反白显示行首的字符」）。新增
  `TEXT-BOX-COVERS-POSITION-P`（按**文档位置**——路径 + 偏移——判覆盖，与
  `LAYOUT-STOP-GEOMETRY` 同一套），`DOCUMENT-SURFACE-CARET-CELL` 与行尾空白几何
  （`%LINE-TRAILING-STOP-X`）都改用它，几何里那段内联的位置比较随之删除。纯层回归
  `typesetting/test/content-lines.lisp` 的 `box-coverage-compares-document-positions`
  （只比偏移时 5 条断言全红）；`make test-fast` 407/0。

- **2026-12-10 PA1：AI 写 Lisp 的括号闸门补完**（PA1.1–PA1.4）：`lisp-delimiter-scan`
  补 `|...|` 转义符号与字符串外的 `\` 单字符转义（`|(|`、`\(`、`|a\|b|` 不再计数；
  未闭合竖线符号报 `:unterminated-escaped-symbol`）；`PAREDIT_UNBALANCED` 带稳定
  `code`，编辑前文本已经不平衡时消息会区分「原本就不平衡」；`editor-mode` /
  `lisp-state` 的缓冲区信息带 `:paredit`（active + last-report）。Lisp 缓冲区上
  `call-command` 只放行 `save-buffer` / `write-file` / `undo` / `redo`，其余写命令在
  执行前报 `PAREDIT_COMMAND_BLOCKED`，AI 必须走 `editor-act edit` / `lisp-source`。
  新增 `dev/probes/check-paredit-ai.lisp` 38/0（扫描器转义、apply-edit 回滚后 revision
  与撤销深度不变、多 op 中途不平衡最终平衡、白名单）。`make test` 383/0、
  `make test-fast` 417/0；未开真实窗口验收。

- **2026-12-10 CG3：document surface 只剩 output record 一条显示路径**：
  删除 `BUILD-DOCUMENT-SURFACE-SCENE` / `PAINT-DOCUMENT-SURFACE-SCENE` /
  scene cache / `*DOCUMENT-SURFACE-RECORD-PATH*` / `RECORD-PATH-P` 槽 /
  6144 字 cutoff；`DOCUMENT-SURFACE-REDRAW` 只有“清 history → 记录 → replay”，
  `HANDLE-REPAINT` 以 `:record nil` 直接画、不再往 history 叠记录。新增
  `DECORATION-BOX`（节号/公式编号，构造器固定 `PATH #()`），几何入口改用
  `BOX-DOCUMENT-P`，`TEXT-BOX-DOCUMENT-P` 排除装饰盒。`code/` 下 `rg scene` 为 0；
  scene 专用探针删除或改成 record-only。实测 `make test` 383/0、`make smoke`
  22/0、`check-surface-accept` 10/0、真实 SDL 点击 6/0、MND record-only 7/0
  （refresh p95 46ms、滚动 70ms）、735KB record p95 26–100ms / 滚动 46–68ms。
  **偏差**：retained content record 原型实测公式错位后回退，跨帧增量与独立
  overlay pane 未做；详见 `documentation/tasks/2026-12-CG3-clim-single-truth.md` §9。

- **2026-12-10 修复行尾空格不推光标（聊天输入框里按空格像没反应）**：成行时行尾空白盒
  被裁进 `LINE-BOX-TRAILING`（不占行宽、也不在 `CONTENT-LINE-BOXES` 里），而 CM3 T2 把
  光标几何搬进内容行时只认 `CONTENT-LINE-BOXES`，于是停在被裁掉的空白里的缝隙一律算成
  「行尾」：空格进了文档、光标一动不动，要等下一个可见字符才整段跳过去（用户报「按空格
  无响应，再输入才会体现」）。旧版 `LAYOUT-CARET` 有一条专门的 `%TRAILING-CARET-X`,
  删除旧几何时没跟过来。现补 `%LINE-TRAILING-STOP-X`（`code/typesetting/content-lines.lisp`），
  `LAYOUT-STOP-GEOMETRY` 在内容盒都对不上时按 `BOX-WIDTH` 起逐盒累加行尾空白盒的 X。
  纯层回归 `typesetting/test/content-lines.lisp` 的
  `stop-geometry-walks-trailing-whitespace` / `stop-geometry-keeps-an-all-whitespace-line`；
  端到端探针 `dev/probes/check-caret-trailing-space.lisp` 4/0（无此修时两个断言都失败：
  光标 X 连打三格停在原值）；`make test-fast` 396/0。

- **2026-12-10 `lisp-build` 也免逐次审批，并加了审批面整表审计**：
  `+NO-APPROVAL-AGENT-TOOLS+` 扩到 `("run-test" "run-audit" "lisp-build")`
  （`code/chat/harness/harness-platform-query.lisp`）。`lisp-build` 在一次性 SBCL 里
  `asdf:compile-system`（只接 eikonal* 系统），只写 `_eikonal-fasl`，从不装进 live
  image；它和 run-test/run-audit 同类，不再是「写编译产物所以逐次问」的例外。
  新增 `dev/probes/check-approval-surface.lisp`：runtime-dev 的 21 个工具逐个走
  gate + answerer，断言没有任何工具把审批送到界面（此前最后一个就是 `lisp-build`）。
  `check-verification-approval` 补 lisp-build 三向（11/0）；surface 23/0。

- **2026-12-10 `run-audit` 也免逐次审批**：`+NO-APPROVAL-AGENT-TOOLS+` 扩到
  `("run-test" "run-audit")`（`code/chat/harness/harness-platform-query.lisp`）。
  `run-audit` 在 child SBCL 里跑 `dev/checks/check-<name>.lisp`，不碰 live image；
  上一条只放了 `run-test`，这里补齐。guarded 部署仍逐次问，`lisp-build` 仍问；
  探针改名为 `dev/probes/check-verification-approval.lisp`（9/0：run-test 三种调用 +
  run-audit + lisp-build 反向 + guarded 两条 + 动作空间两条）。

- **2026-12-10 `run-test` 免逐次审批**：`+NO-APPROVAL-AGENT-TOOLS+`
  （`code/chat/harness/harness-platform-query.lisp`）收 `run-test`；trusted 部署里
  child/image 两种 mode 都 `:allow`（source `:routine`）。它不是只读工具（child 起
  子进程、image 把 `eikonal.test` 装进 live image），所以单独一组，不混进只读名单；
  guarded 部署仍然逐次问，`lisp-build` / `run-audit` 不变，动作空间 allow-set 仍然
  先判。image 模式自己的运行时写闸（`PLATFORM-LISP-WRITE-ENABLED-P`）不受影响。
  探针 `dev/probes/check-run-test-approval.lisp` 7/0。

- **2026-12-10 修复 mnd.eikon 章节名不可见与 Esc 重画出错**：
  1) 记录路径的阈值 `DOCUMENT-SURFACE-TEXT-LENGTH` 改数 **rendered** 文本（CM3 T5
  之后公式/图片的 content 是空的，一份 50 KiB 的数学页只报 1.2 k 字符，被误判成
  「小文档」走 record 路径）；
  2) record 路径的块记录不再包 `UPDATING-OUTPUT`，每帧直接重放——这个 pane 每次显示
  都重建输出历史，缓存认为块没变就跳过显示体，标题/卡片/表格整块没有像素；
  3) `LAYOUT-STOP-GEOMETRY` / `LAYOUT-GAP-AT-PIXEL` / `DOCUMENT-SURFACE-CARET-CELL`
  只认带非空 path 的文字盒：公式编号（`SOURCE :EQUATION-NUMBER`、`PATH #()`）是装饰
  盒，之前显示公式后面的缝隙查询会对它调 `MAKE-DOCUMENT-POSITION-PATH`，报
  「document-position 的路径不能为空」，并让 INFO-PANE / AI-STATUS-PANE 重画失败。
  纯层回归 `typesetting/test/content-lines.lisp` 的
  `stop-geometry-skips-the-equation-number`；`make test-fast` 383/0。

- **2026-12-10 CM3 T2 尾巴：旧光标几何删除**：`LAYOUT-CARET`、
  `LAYOUT-PATH-CARET`、`LAYOUT-POSITION-AT`、`LAYOUT-PATH-AT` 及只服务它们的
  私有辅助从生产代码删除；`LAYOUT-LINE-EDGE-AT` / `LAYOUT-LINE-NEXT-ROW-START`
  及 path 版改由内容行索引回答，C-a/C-e/C-k 行为不变。纯层测试用测试包内的
  `test-caret`/`test-position-at`/`test-path-*` 兼容入口跑同一套 stop 几何，
  命中语义按新模型（夹到最近缝隙）更新。CM3 五片至此全部完成；`make test-fast`
  全绿、`make test` 383/0、`make smoke` 22/0。

- **2026-12-10 CM3 T5：正文文本与渲染文本分开（搜索/标签看渲染，内容定律只看正文）**：
  新 `DOCUMENT-OBJECT-DISPLAY-TEXT`（默认 = plain）、`NODE-RENDERED-TEXT`、
  `DOCUMENT-RENDERED-TEXT`。公式的 content 投影变成空串（`$…$`/`\[…\]` 是
  display 投影，`eikonal.math` 已改），图片的 content 也为空、display 是 alt/文件名
  （`eikonal.image`、`eikonal.pdf` 已改）；链接/富文本/占位仍以内容为显示文本。
  `DOCUMENT-PLAIN-TEXT` / `DOCUMENT-CHARACTER-COUNT` 只数正文（纯公式文档长度 0），
  TOC/锚点/导出标题与 Markdown 的纯文本指纹改用 rendered。
  isearch 在 tree document 上搜索 **rendered** 文本（≤256 KiB；更大文档仍走分块
  plain 扫描）：每个字符带起止文档位置，公式/图片里的每个字符映射到对象起点/对象
  之后的缝隙，所以命中会选中整个对象。纯层测试 `document/test/text-projection.lisp`；
  探针 `dev/probes/check-rendered-search.lisp`（渲染串、命中映射到对象、反向、位置
  反查 7 项）；`make test` 383/0、`make smoke` 22/0；eikonal/markdown/pdf 均能加载，
  `check-sketch` 30/0、`check-eikon-format` 42/0，数学包的 LaTeX/resolver 检查
  94/0 与 14/0。

- **2026-12-10 CM3 T2/T3：光标只由「停靠点 + 内容行」决定（GUI 已切换）**：
  文档 surface 的绘制、命中、拖动、退格/Delete 全部走 T2 的
  `LAYOUT-STOP-GEOMETRY` / `LAYOUT-GAP-AT-PIXEL` / `LAYOUT-CONTENT-LINES`：
  光标格由内容行的盒给出（不再有 `%CARET-CELL-BY-PATH` 与块路径兜底），点击/
  拖动直接得到缝隙或行首前缀停靠位，左右移动就是 `DOCUMENT-GAP-PREV/NEXT`
  （块、对象、换行、容器尾隙同一套），上下移动在内容行索引上走一行并用目标列
  重新命中（不再有 `%DOCUMENT-SURFACE-MOVE-BLOCK-ROW` / 表格行/显示行路径），
  退格/Delete 是 `[前一个缝隙, 光标)` / `[光标, 下一个缝隙)`（跨容器给 NIL）。
  删掉对象侧别 `CARET-OBJECT-SIDE`：对象右侧现在就是一个真实的文档缝隙
  （`#(…, 对象+1)`），退格删对象、Delete 删下一个原子都由 T4 的嵌套编辑完成。
  光标写入点 `SET-CARET` 把块路径折成第一个叶子缝隙（CM3 §1.1）。
  新探针 `dev/probes/check-caret-gaps.lisp`（文字/行尾/换行/对象左右/块首尾 10 项）；
  `make test` 383/0、`make smoke` 22/0（真实离屏窗口起来并跑完编辑场景）。
  遗留：旧 `LAYOUT-CARET` / `LAYOUT-PATH-CARET` / `LAYOUT-POSITION-AT` /
  `LAYOUT-PATH-AT` 已无生产调用方，只剩纯层测试在用，下一步按 T2 尾巴删除并把
  测试迁到 stop 几何。

- **2026-12-10 CM3 T4：嵌套 `DOCUMENT-REPLACE`（同容器、任意深度）**：
  `DOCUMENT-REPLACE` / `-INSERT` / `-DELETE` 现在接受块内同一容器的范围：端点可以
  落在 run 内（拆 prefix/suffix），重建容器后沿祖先链克隆到顶层，用一次
  `DOCUMENT-SWAP-NODE` 落盘（撤销仍是一条顶层 `:replace`）；注解按「同容器先删
  后插」映射（前缀/后缀平移，被删段折到插入点，块外注解不动）。跨容器仍是
  `DOCUMENT-BOUNDARY-ERROR`（结构命令不猜）；text-buffer/text-document 的嵌套
  路径照旧报错。tree backend 的整节点同容器区间直接走新实现，块内行内对象因此
  可以被退格/Delete 删除。纯层测试 `document/test/nested-edit.lisp`（文字段、
  对象、跨 run、块尾插入、注解、撤销、跨容器/反向区间、text-document）；
  `dev/probes/check-nested-edit.lisp` 验证 tree backend 删对象/undo。`make test`
  383/0；`make test-fast` 文档+排版套件全绿。

- **2026-12-10 CM3 T1：缝隙代数（位置合法/规范/prev/next/原子一次归一）**：
  `DOCUMENT-POSITION-VALID-P` 成为唯一的位置判定（任意深度）；`FROM-PATH`、注解
  校验、fragment 的切片校验与编辑原语都委托它（fragment 走同一个判定的根级平铺版
  `DOCUMENT-POSITION-VALID-IN-NODES-P`），删掉 `%POSITION-IN-DOCUMENT-BOUNDS-P`
  和编辑侧重复的下标/偏移检查。新增 `DOCUMENT-POSITION-CANONICAL`（run 末尾折成
  下一个缝隙，幂等）、`DOCUMENT-POSITION-GAP-P`、`DOCUMENT-GAP-PREV/-NEXT`
  （caret 缝隙：文字字符位/对象/换行/容器尾隙/根尾隙；块位置不是 caret 缝隙）、
  `DOCUMENT-GAP-ATOMS`（左右内容原子，结构性点跳过）与 `DOCUMENT-GAP-CONTAINER`。
  纯层测试 `code/document/test/gap.lisp` 对纯文本/对象/换行/嵌套块/空块/空文档
  枚举全部缝隙，验证合法性、全序、prev/next 互逆、run 末尾两种写法、原子与容器；
  `make test-fast` 231→448 项全绿，`make test` 383/0。

- **2026-12-10 SK1：`.eikon` 里的 sketch 演示动画对象**：新核心系统
  `eikonal.sketch`（`code/sketch/`）把 Processing/sketch 的 `defsketch`/`setup`/
  `update`/`draw` + pen/形状/变换重新实现在 CLIM 上（无 SDL2/GL、无第二事件循环），
  `eikonal.eikon` 加 `sketch-object`：页面只存 `(sketch "wave.lisp" :class "WAVE"
  :width … :height … :fps …)`，打开文档不执行代码，`M-x sketch-run-at-point` 确认
  后才 load；帧时钟接 surface 现有动画 tick（逐帧只重画对象矩形，20fps 上限、
  滚出视口停）。鼠标按下/拖动/松开与 hover 走新的 `INLINE-OBJECT-MOUSE-*` 协议 +
  pane 指针捕获（一次按下只发一个 down，拖动不拉选区）；键盘用 view-state 焦点 +
  注册的会话命令表 provider 接管（`C-x`/`M-x` 仍归编辑器，`C-c`/`C-g` 归 sketch，
  Esc 退出）。每帧有形状/时间预算，超限只停该对象。实测：`make test` 383/0；
  `tests/check-sketch.lisp` 30/0（页面往返、惰性、tick、离屏光栅背景/小球、
  一次 down、键盘投递、焦点 provider、绑定表）；`check-eikon-format` 42/0；
  `check-eikon-package` 11/0。**结构性改动（新系统/新槽/新协议）→ 需要重启。**

- **2026-12-10 块里只有一个行内对象时，光标可以站到对象两侧（`→` / `←` 切换）**：
  对象不占字符（`DOCUMENT-CHARACTER-COUNT` 的注释写明 inline object 投影为空），块里
  只有偏移 0 一个文档位置，所以「对象之后」从来不是位置——用户按 `→` 只能停在对象左边
  （「只能在 G 的左边」），退格也没东西可删。现在按 `CARET-PREFIX` 的老套路再加一个窗格
  状态 `DOCUMENT-SURFACE-CARET-OBJECT-SIDE`（`:AFTER` = 画在对象右缘，文档位置不变），
  `document-surface-move-caret` 在左右键时先问 `document-surface-object-side-target`；
  `document-surface-caret-pixels` 按它把 X 换成对象右缘
  （`document-surface-block-content-object-rect` 量行内第一个真内容盒）。
  实测（mnd.eikon 的 `2.1 $G$` 标题，内层行盒 `TEXT-BOX x=0 w=29` + `OBJECT-BOX x=29 w=14`）：
  左侧光标像素 x=44，右侧 x=58。**结构性改动（新槽）→ 需要重启**。
  仍未做：`Backspace` 在右侧删掉这个对象——位置模型里没有「对象之后」的文本范围，
  需要文档层一个「删掉块的这个子节点」的操作。

- **2026-12-10 行内对象有了自己的文档位置（方案 B 第一步）**：对象盒的 `BOX-SOURCE`
  本来就是文档路径（实测 `#(17 0)`），但命中测试只认文字盒/块盒，于是点对象只会得到
  所在**块**的路径（`#(17) 0`）——对象从来不是可寻址的位置，删除/选中都无从下手。
  现在 `LAYOUT-PATH-AT` 把「有源路径、既不是 text-box 也不是 block-box」的盒当作最深
  命中，回答对象自己的路径；`LAYOUT-PATH-CARET` 也认这种路径，用它自己的盒给几何
  （`%OBJECT-BOX-AT-PATH`）。实测 `mnd.eikon` 的 `2.1 $G$` 标题行：点 x=35/40（对象盒
  内）得到 `#(17 0)`（改前是 `#(17) 0`），点 x=300（行右空白）仍是 `#(17) 0`；
  `layout-path-caret #(17 0) 0` = `(29 638 12 0)`（对象左缘、绝对行 y）。
  同一处还量到一个潜在 bug（未修）：`layout-path-caret` 对**块路径**的 Y 是块内相对
  坐标（`#(17) 0` 给 `y=0`，`layout-caret` 给 638），只有 path 长度 > 1 的调用方会碰到。

  B 第一步的补漏：`DOCUMENT-SURFACE-CARET-PIXELS` 里**对象位置**走的是 `NESTED` 分支
  （路径长度 2），而那一支完全不看 `CARET-OBJECT-SIDE` —— 于是按 → 只把标志设上、X 没
  变（用户 2026-12-10：「光标还是只能在 G 的左边，连续按右则直接到下一行」：第二次 →
  标志已是 `:AFTER`，交给普通移动就跳到下一行）。现在 `NESTED` 分支也按侧别换 X，用新
  导出的 `LAYOUT-PATH-OBJECT-RECT` 量对象盒。实测该标题：对象位置像素 x=44（对象左缘），
  侧别 `:AFTER` 时 x=58（对象右缘，对象宽 14）；从对象位置按 → 位置不变、侧别变
  `:AFTER`，按 ← 侧别清回 NIL。

- **2026-12-10 `.eikon` pagedata 支持 zlib 压缩（PF1.7）**：`(pagedata (NAME :FORMAT
  PAYLOAD :compression :zlib))`，PAYLOAD 是 zlib 流（RFC 1950，和 PDF 的
  `/FlateDecode` 同一个信封）的 base64/字节向量。写端默认
  `eikonal.page:*page-payload-compression*` = `:auto`：payload ≥1 KiB 且至少省 2%
  才压；`nil`/`:none` 关，`:zlib` 强制。不压的条目与旧文件逐字节相同；读端只看
  条目声明，坏 zlib 报 `page-data-corrupt`。依赖 salza2（压）/chipz（解），都是
  纯 Lisp。实测两张快照 PNG：`chat-error.png` 17229→15313 字节（zlib 88.9%，
  落盘 base64 文本 22972→20420，省 11.1%）；`dark-question-choice.png`
  18991→17632（92.8%，25324→23512，省 7.2%）。

- **2026-12-10 `layout-path-at`：行内文字右边的空白不再「点不进去」**（用户口径：「有个
  1.1.1.1.1 G，光标无法进去」，点、方向键都不行）：命中测试原来只认**盒矩形以内**的点，
  点在标题文字右侧的空白上（标题只有一个字时整行大半是空白）返回 NIL，于是点击毫无反应、
  上下移动的目标列越过短线也落不下来。现在同一行内没有命中时按「最近的盒」回答：右边有
  文字盒 → 那个字的位置，左边有文字盒 → 它的行尾，整行没有文字盒（内容全是行内对象，
  比如标题里只有一条公式）→ 最近的块盒、偏移 0。mnd.eikon 里 `$G$` 标题行实测：改前
  x=80/200/400 全是 NIL，改后都是 `#(17) 0`。

  同一处还有第二半：上下移动走的是**扁平**命中 `LAYOUT-POSITION-AT`，它对「整行只有一个
  块盒」的行同样扫描不到盒里的文字，而且块盒的 `NODE-INDEX` 是 -1（块用自己的路径），于是
  命中回答节点 0 或 NIL —— 从下一行按 ↑ 会**跳过**这个标题，落到上一个标题中间（实测
  `(18 0)` 按 ↑ 给出 `(16 10)`）。现在：块盒按路径头回答（路径只有一层时它就是扁平下标），
  没有盒命中时再借 `LAYOUT-PATH-AT` 的最近盒逻辑；点在行内容左边的空白仍回答 NIL（右对齐
  气泡的既有规矩）。实测同上：`LAYOUT-POSITION-AT` 在 x=10/40/120/300 都给 `(17 0)`，
  `(18 0)` 按 ↑ 给出 `(17 0)`。

  第三半：`LAYOUT-CARET` 的兜底对块位置一律按**块末尾**算（偏移 0 也一样），于是标题里只有
  一条公式时，偏移 0 的光标被画到公式**右边**（用户 2026-12-10 报「进去了，但是只能在 G 的
  右边」）。现在按偏移分：偏移 0 → 第一行、X 取第一个真文字的左缘；块末尾 → 最后一行、X 取
  那一行右缘。只修这一半会让偏移 0 的 X 落到 0 —— `%BLOCK-LINE-GEOMETRY` 的 DX 只找
  **文字盒**，而「只有一条公式的标题」没有文字盒，DX 退回 0，光标被画到节号**左边**
  （用户 2026-12-10：「现在又只能到最左边了，2.1 左边」）。DX 改成取行里第一个**真内容**
  盒（文字盒或行内对象盒都算）。实测该标题偏移 0 的像素 x：58（公式右边）→ 15（行首）→
  44（行内那一行的对象左缘：内容盒 `BOX-X` 29 + 窗格内边距 15）。

- **2026-12-10 M-方向键全归窗口焦点，层级用 M-{ / M-}**（用户口径：「M-right 把标题降级，
  但是 M-left 却又是移动窗口，标题级别重新想快捷键」，随后定案「M-方向键都绑定成窗口之间移动，
  升级降级用 M-{ }」）：`DOCUMENT-SURFACE-TABLE` 把 `M-<left>/M-<right>` 绑成结构命令、
  `M-<up>/M-<down>` 绑成块上移/下移，而主编区子表 `MAIN-DOCUMENT-SURFACE-TABLE` 把
  `M-<left>` 盖成了焦点导航 —— 同一批键两套意思（按左换窗口、按右降标题）。现在四个
  M-方向键在编辑区子表上全部绑 `COM-WINDOW-FOCUS-LEFT/RIGHT/UP/DOWN`；结构命令只剩
  `M-{`（升级/缩出）与 `M-}`（降级/缩进），块上移/下移退到 `C-M-<up>`/`C-M-<down>`
  （功能不丢，也不再抢焦点键）。

- **2026-12-10 块节点上的位置：方块不再「盖住字而不反白」**（用户口径：「光标从聊天区切到
  编辑区的时候，光标位置在第一个 T，位置有偏差，而且是盖住了 T，没有反色显示」）：
  块文档的顶层行盒里只有一个块盒，文字在该块自己的行盒里，`DOCUMENT-SURFACE-CARET-CELL`
  按 `TEXT-BOX-NODE-INDEX` 找不到盒就返回 NIL，`DOCUMENT-SURFACE-DRAW-CARET` 于是只画
  一块底色（宽取 `DOCUMENT-SURFACE-BLANK-CARET-WIDTH`，盖不全那个字）。新增
  `%LINE-FIRST-TEXT-BOXES`（下钻进「装块」的行盒取候选文字盒），先按 node-index 挑、没有再
  取第一个覆盖 OFFSET 的盒。mnd.eikon 标题块的块位置实测：offset 0 → `(17.0 #\T)`、
  offset 2 → `(16.0 #\e)`、offset 4 → `(23.0 #\M)`（改前是 NIL）。

- **2026-12-09 块末尾的光标不再高成整条列表项、也不再跳到版面右缘**（用户口径：「对话框里
  『需你确认』下面三点，光标到最右边会变得很高，把每行当作整体了」，第二句「从下方按上会
  跳到右边缘」）：转录区里列表项/代码卡在版面里占一个**外层行盒**，这个行盒的 ascent 就是
  整块高、`BOX-X + BOX-WIDTH` 又是整块宽。`LAYOUT-CARET` 的兜底（块末尾、行内对象后的位置）
  原来三样都拿外层行盒的，于是光标高成整条列表项、目标列贴到版面右边。
  `%BLOCK-FIRST-LINE-GEOMETRY` 拆出带 EDGE 参数的 `%BLOCK-LINE-GEOMETRY`，多回一个 RIGHT
  （那一行**自己**的右缘）；兜底改用块里**最后一行**的 ascent/descent、Y 和右缘 —— 块末尾
  正落在那一行（块首的位置仍取第一行）。mnd.eikon 上实测标题块末尾的光标 x 由外层行宽
  （≈ 版面右缘）变成 361，即标题文字真正的行尾。

- **2026-12-10 `eval` 与 `lisp-source` 整族免审批**（用户选第 2 档）：
  `*AUTO-ALLOW-LIVE-EVAL-P*` 再加 `eval`（child 镜像求值，零宿主副作用）和
  `lisp-source` 族（replace-form / write-file / session-reset / session-replay）：
  源码写与 `write`/`edit` 同在工作区边界内，replay 与已免的 `lisp-load` 同级。
  `lisp-build` / `run-test` / `run-audit` 仍然问：它们起子进程、不在沙箱里。
- **2026-12-10 lisp-load 整族免审批**（用户「lisp-load 仍然在审批」）：
  `*AUTO-ALLOW-LIVE-EVAL-P*` 的白名单扩到合并名 `lisp-load` 加它映射的五个原名
  （compile / compile-file / compile-load / load-file / load-system）。理由和
  bash/editor 那几条同源：`lisp-eval` 是最强的那个、本来就静默放行，把 compile 留在
  提示后面自相矛盾。`lisp-source` 的写 op（replace-form / write-file /
  session-replay）仍然逐次问。
- **2026-12-09 空白处的光标块改成英文半角字符宽**（用户口径：「默认光标宽度过宽，是全角
  字符宽度，改成英文半角字符宽度」）：`DOCUMENT-SURFACE-BLANK-CARET-WIDTH`（行尾、空行、
  块边界上没有字符格可踩时的宽度）不再按「行高的一半」算 —— 标题行行高 50 时它是 25px，
  正好一个汉字宽。现在量一个半角英文参考字（`#\\0`）的宽度，行高比例
  （`*DOCUMENT-SURFACE-BLANK-CARET-WIDTH-RATIO*`）只当封顶，2px 兜底。
  mnd.eikon 上实测：标题行 25 → 10，正文行 13 → 10，与正文真实字符格（`T` = 11）对齐。
  这抵消了当天早些时候那条的过头（把 4px 的空格宽换成半行高）。
- **2026-12-09 段首那个字的光标不再偏 3px**（用户口径：「段首的 T，光标落上去的时候有偏差」）：
  `+INLINE-OBJECT-CARET-GAP+`（3px）和新行内对象的细竖条光标，以前只看**节点序列**
  ——前一个节点是行内对象就让位。可 display 公式/图片是独占一行的，光标落在下一行行首时
  屏幕上对象并不在左边，于是段首那个字的光标离开左缘 3px、方块盖住半个字。
  新增 `DOCUMENT-SURFACE-OBJECT-ON-CARET-LINE-P`（`document-surface-inline-object.lisp`）：
  按排版事实判断那个对象盒是否**就在光标这一视觉行上**，`DOCUMENT-SURFACE-CARET-PIXELS`
  的间隙与 `DOCUMENT-SURFACE-DRAW-CARET` 的细竖条都改用它。文档里有 15 处真行内公式
  （对象与文字同一行）行为不变，25 处独占一行的 display 公式不再让位。
- **2026-12-09 行首生成前缀（节号/列表圆点）的光标位**（用户口径：编号是排版生成的，
  「改成光标按左也能移动过去，看起来和普通字符串一样，只是无法改写」）：
  `%PREFIX-BLOCK-LINE` 造的前缀盒以前借用后面那段文字的 `PATH`/`NODE-INDEX`，于是标题
  第一个字的偏移会命中前缀 —— 光标画在节号上、方块里是标题首字（「把编号 1 完全遮住」，
  按左还走不进去）。现在前缀盒标 `SOURCE :LINE-PREFIX`、`PATH #()`、`NODE-INDEX -1`，
  文档位置查询（`LAYOUT-CARET` / `LAYOUT-POSITION-AT` / `LAYOUT-PATH-AT` /
  `%BLOCK-FIRST-LINE-GEOMETRY` / `LAYOUT-PATH-CARET` 的块起点分支）一律跳过它；
  新查询 `LAYOUT-PATH-LINE-PREFIX` 按位置找回前缀（盒、行、绝对坐标、第一个真文字盒），
  新增窗格状态 `DOCUMENT-SURFACE-CARET-PREFIX` 记「停在前缀第几个字符位」。
  左右箭头逐字走进/走出前缀（文档位置不动），光标方块反白显示节号本身；`PREFIX` 上的
  编辑（插入/换行/退格/Delete/C-k/C-y 等）一律挡掉并提示「节号由排版生成，不能改写」。
  附带修掉 info 条在「算不出视觉行」（光标停在行内对象/换行节点上，
  `DOCUMENT-SURFACE-CARET-PIXELS` 给 NIL 的 Y）时反复报
  `重画窗格 INFO-PANE: The value NIL is not of type REAL`。
- **2026-12-10 只读 live-image 工具免审批**（用户口径「lisp-inspect 仍然要审批」）：
  `%EDITOR-COMMAND-GATE` 对 `+READ-ONLY-LIVE-TOOLS+`（`lisp-inspect`，以及
  `lisp-project` / `lisp-system` / `lisp-stale` / `lisp-arglist` 等窄工具）直接回
  `(:kind :allow :source :read-only)`。`lisp-inspect` 的 describe/apropos/
  find-definition/state/tool-surface/system/image-status/inspect/debug-report/
  session/transcript/checkpoint/stale/source-* 全部只读，不跑代码、不改 image。
  `lisp-eval`、`lisp-source` 的写 op、`lisp-build` / `run-audit` / `run-test`
  仍然问；`CHECK-READ-ONLY-APPROVAL` 探针 10/0。
- **2026-12-10 审批按能力而不是按工具类别**：新增 `CHAT/HARNESS/HARNESS-CAPABILITY.LISP`
  与 `tools/pre-execute` listener `%CAPABILITY-GATE`。会话权限模式是 `workspace-write`
  （或 `read-only`）时，**确实跑在 bwrap 沙箱里**的 execute 工具（`bash`，一次性与常驻
  同名）直接放行，不再逐次弹审批；依据是沙箱本身：宿主只读、只有工作区 + 一次性 /tmp
  可写、`--unshare-net`，且 bwrap 不可用时 harness 失败即拒绝、绝不会无沙箱执行。
  fs 沙箱罩住的写工具（`write` / `edit`：工作区外的写由 fs 沙箱拒绝，越界要走
  `sandbox_permissions` 那条单独的升级审批）同样直接放行 —— 用户口径「write 也是，
  超出边界才审批」。
  `danger-full-access`、网络/未知工具（web/MCP 走编辑器进程，不在沙箱里）、guarded
  模式、破坏性编辑器命令照旧问；live 写（lisp-*）仍由 LIVE-GRANT/写闸那条路管。
  `*CAPABILITY-APPROVAL-P*` 置 NIL 退回逐次问。
- **2026-12-10 编辑器工具族免审批**（用户口径「editor 也免审批」）：
  `%EDITOR-COMMAND-GATE` 对 `editor` / `editor-act` / `editor-present` / `editor-*`
  直接回 `(:kind :allow :source :editor)`；仍然问的只有：命令元数据标了 `:ask` 的
  （`revert-buffer` 这类会丢未保存改动的）、读不到命令元数据的、guarded 模式下的
  live 写、以及动作空间不允许的。编辑器工具的边界是编辑器自己的文档面
  （revision / READ-ONLY / 路径策略），不是沙箱。
- **2026-12-10 审批/提问界面与 frame eval 超时**：
  - 提问不再用同步 ACCEPTING-VALUES：表单画在 `(EDITOR-WINDOW FRAME)`
    （`DOCUMENT-SURFACE-PANE`）上，实测该 pane 在 `editor-visible=NIL` 时是 0×0，
    屏幕上没有像素、键盘焦点仍在迷你缓冲，key 到不了表单，frame 线程还停在模态
    读键里 —— 整个编辑器冻住，只能等超时或别的 eval 把它打断。现在走非阻塞
    `ASK-PANE`（`chat/questions-ask.lisp`）：挂在迷你缓冲上方、开的时候抢键盘焦点、
    命令立刻返回；答案由回调写回 `PENDING-QUESTION`，回合线程的轮询接口不变。
    `ASK-PANE` 补 `SHEET-OVERLAY-MIXIN`（没有它父 rack 把浮层当排版客户压成 1px，
    实测「焦点在表单上、屏幕上什么都没有」），位置照 SMEX 浮层压在底栏之上。
  - `:FRAME` eval 超时不再 `INTERRUPT-THREAD` frame 线程（会让正在等人的审批被
    判成「界面出错」并取消，模型收到「审批被取消」）；超时改由 `SB-EXT:WITH-TIMEOUT`
    只包 `%EVAL-FORM-NOW` 的动态范围，排队中的 thunk 仍由 B4 的 cancelled 标记跳过。
  - 提问命令的 handler-case 不再吞 `EVAL-TIMEOUT` / `EVAL-CANCELLED`：外部打断原样
    抛回，只有界面自己的错误才按「没有回答」交回。
  - `READ-QUESTION-CHOICE` 退役为只给离屏探针用（它在窗口里画不出东西）；
    `ANSWER-REQUEST-IN-PANEL` 已删。
  - 单选的问答画成 **SMEX 那种大选择框**：整块卡片、问题一行、选项一行一个、
    当前行高亮，↑/↓ 挪、Enter 确认、Esc 取消，1..9 直选（`CHAT/QUESTIONS-ASK.LISP`
    的 `QUESTION-OVERLAY-PANE`，自己处理 KEY-PRESS-EVENT，非阻塞、`SHEET-OVERLAY-MIXIN`
    浮在输入框上方）。多选仍是每个选项一个布尔的表单，自由文本仍是输入框。
- **2026-12-09 审查修复**（对应 [status 3.5](documentation/status.md)）：
  - RF1.6 断点边界：顶层断点只认同层前驱，退格/Delete 两个分支都过
    `%document-range-editable-p`。`check-block-boundary-edit` 12 → 15 项，修复前
    2 红（跨容器 range `#(0 0):2 → #(2):0`）。
  - DP1.2 调用点：跨 run 块重建用 `make-block-span-annotation-mapper`（区间内
    注解丢弃、之后按下标平移），表格重建只丢被重写单元格里的注解；
    `dev/probes/check-tree-annotation-remap.lisp` 2/2。
  - DT1：`check-property` 失败改成计数，`run-document-properties` 返回
    runs/failures，独立探针失败非零退出（旧版打印 PROPERTY-FAILED 后 exit 0）；
    L1/L4 用带注解的随机文档比端点，L5/L6/L7/L9/L12 真随机。document 套件
    101 → 102 项。
  - ER2.2：`document-save` 自己建立 `save-anyway`/`reload-from-disk` restart，
    两个 restart 不再只有测试能调用（`check-buffer-conditions` 9/0）。
  - CG1.3/CG2：scene 全帧也记 block 与 text presentation（只记盒子、不重放），
    大文档的块 ACCEPT/右键 describe 不再随 6144 截断失效。`check-surface-accept`
    record/scene 各 10/0（block/text 的 native 坐标两条路径相同）；
    `check-scene-presentation-coords` 5/0（block 盒完全一致，scene 多出的 text 盒
    是代码块行且都在块盒内）；`check-rd1-scene` p50 11–12ms（原 11–14）。
  - CG2.2 补：聊天转录不再强制 record，跟随 6144 截断（小会话 record、
    长会话 scene）；`check-chat-transcript-records` 4/0（record/scene 截图 AE=0）。
  - 清理：删掉重复的 `%run-merge-insert-endpoint`；`make manifest` 重新生成
    （files 439 / ebib 2.0.0 / package api 14，`--check` 恢复 0）。
  - 核对：`make test` 383/0、`make smoke` 22/0、`make test-fast` 102+231。
- **2026-12 里程碑（2026-12-07 1.0.0 之后；逐条详录已归档）**：2026-12-08～09 的
  逐次实验、探针数字与回退记录整体移到
  [documentation/history/2026-12-development-log.tar.gz](documentation/history/2026-12-development-log.tar.gz)
  （包内 `2026-12-development-log.md`）。这里一条一句：
  - 数据层：RF1（发布/回归修复）、DP1（注解与 fragment 的嵌套路径）、TX1（单
    document context + 线程归属）、IN1（epoch 键的行索引）、ER2（类型化条件与
    restart）、PF2（页面 run 属性与 annotations 段）。
  - 验证：DT1（13 条种子化性质定律）、TR1（三条工作台轨迹）、PS1（冒烟 15→22）、
    PK1（1.0.0 演练与六包 tag）。
  - 界面：CM2（光标写入口收口）、GP1（base/surface/chat/platform 包拆分）、
    EX5（export 并入 core）、IS1（image 自开发回路）、NL1（原生 .ebib）、
    TF1（字体接主题）、SM2（M-x 延迟）、CG1/CG2（CLIM 回迁：accept/record/
    presentation/input context）。
  - 已知缺口与残余以 [documentation/status.md](documentation/status.md) §3 为准；
    当前验证结果以 `make test` 输出为准。

## 2026-11-23 — 0.8.0：GC1 行内对象批次、UD2 存储对偶、MI1 数学输入

0.8.0 发布说明见 [documentation/releases/0.8.0.md](documentation/releases/0.8.0.md)。

- **版本**：核心（含内置主题、`eikonal.typesetting`、`eikonal.utilities.print-items`）
  与九个同级包都升到 `0.8.0`；运行时 API 15，`eikonal.api` 分层表 17；tag `v0.8.0`。
- **MI1 完成：数学输入层从字符串解析器改为 TeXmacs 式结构编辑**（2026-11-23）：
  - 部分结构：`a+`/`x^`/`a/`/`(a+b` 等前缀变成带 `(EMPTY)` 的结构，不再落成
    `(TEXT "…")`；`(`/`[`/`|` 自动配对（`||x||` 是范数，`2(` 是隐式乘法，`{…}` 仍是分组），
    `M-f`/`M-s` 是 TeXmacs 的分数/根号入口。
  - 名字：连续字母是数学标识符（`FOO`/`AB`），符号表优先；模板前缀延迟保留；补全提示
    在状态行（悬浮候选框仍是遗留）。
  - 按键：Delete 前向删、复合格上打字追加因子、Shift+方向键扩结构选区、公式焦点下
    Esc 退出公式。
  - 性能：符号表查找换哈希、noad 列表构造去掉 O(n²)；500 节点击键 p95 从 ~59ms 降到
    ~3–6ms，门槛进 `check-formula-typing-perf`。
  - API：`INLINE-OBJECT-EXTEND-SELECTION` 进内部面；导出 363 → 364
    （122 / 82 / 160），分层表 v16 → v17，签名基线 `9D3FBFD0420B2190`。
  - 审计：核心 `formula-partial-input`（26）、`formula-caret-selection`（12）、
    `formula-typing-perf`（4）进 `--full`；包侧新增四份测试。
  - 详见 `documentation/archive/2026-11-MI1-math-input.md` §7。

- **UD2 完成：buffer / tree 两种存储投影同一种形状**（2026-11-22）：页面元素 ↔ 节点
  收成一套映射（`code/base/file-io-page-codec.lisp`），`EIKONAL.DOCUMENT:DOCUMENT-SHAPE`
  给出存储无关的规范投影。块只允许 tree/simple-document；把块页面插进 text-buffer 由
  页面 codec 报 `DOCUMENT-PAGE-INCOMPATIBLE`（插入前拒绝，缓冲区不变）。命令层新增
  `DOCUMENT-MODIFIED-P` / `DOCUMENT-READ-ONLY` / `DOCUMENT-SAVEABLE-P` /
  `DOCUMENT-SAVE` / `DOCUMENT-FORMAT-LABEL` 五个后端无关泛函数，`code/gui` 里
  `tree-document` 的命中 69 → 35，剩下都是开窗/存盘/投影边界。两条新审计进场：
  `check-document-shape`（32 项）、`check-eikon-roundtrip`（16 项，scratch → `.eikon`
  → 重开 → 再存字节稳定，覆盖空行/行内对象/块/只读 header）。`--full` 146 → 148。
  详见 `documentation/archive/2026-11-archive-batch5.tar.gz`（包内 `2026-11-UD2-buffer-tree-parity.md`）§7.1 与
  `documentation/document-model.md` §2.1.1。
- **行内对象协议收成一组入口**（2026-11-22）：插入字符、退格/删除、Enter 三个编辑动作，
  现在都先问「光标处的行内对象」，两条前端不再各写一套：
  - `INLINE-OBJECT-AT-POSITION`（document + position）是唯一的解析点，跟 `:buffer` /
    `:tree` 后端无关；文档面的 `DOCUMENT-SURFACE-INLINE-OBJECT-AT-CARET` 只是它的窗格包装。
  - 文档面三个编辑命令统一走 `DOCUMENT-SURFACE-TRY-INLINE-OBJECT-{INSERT,DELETE,NEWLINE}`，
    `document-editor.lisp` 里四处「找对象 + 判可编辑 + 刷新」的重复段消掉。
  - 缓冲区那条前端（`COM-INSERT-ITEM`）的 Enter 以前根本不问对象，现在也走
    `INLINE-OBJECT-NEWLINE`：两条路的规则变成同一句「改动光标处内容的键先给对象机会」。
  - 今天早些时候那两个 bug（第二个字符变成正文、换行插到公式前面）就是这条规则存在两遍
    造成的；现在写在 `documentation/extension-protocol.md` 里一处。
  - 自检：eikon 82/23、main-surface 151、chat-input 全绿。
- **公式里按 Enter 不再把公式顶到下一行**（2026-11-22，用户贴的 scratch 内容
  `(document :line (formula …) :line :line)`）：文档模型本身没问题（`:line` 就是正常的
  换行节点），问题在 `COM-DOCUMENT-EDITOR-NEWLINE` —— 它不看光标下的行内对象，直接把
  line-break 插在光标处；光标正停在公式节点上，于是换行插到了公式**前面**，公式被顶到
  下一行，页面里就多出一个前导 `:line`。新增 `INLINE-OBJECT-NEWLINE` 协议（默认不处理，
  链接/图片照旧）；公式实现成「结束编辑、把光标交到自己后面」，换行因此落在公式之后。
  `check-eikon-surface` 23 项（+1：Enter 落在公式之后；去掉协议调用时这一项会红）。
- **API 面：两个行内对象按键协议进导出表**（2026-11-22）：`INLINE-OBJECT-ENTER`
  归 `:stable`（math 与 eikon 共用），`INLINE-OBJECT-NEWLINE` 归 `:internal`（仅
  math）；导出面 361 → 363（122 / 82 / 159），分层表版本 15 → 16，签名基线重写为
  `06FD1F71C54E10FF`。

- **独立 tree 窗口 C-x C-q 后命令表跟着换**（2026-11-22，用户报「解除只读后仍打不了字」）：
  `COM-TOGGLE-READ-ONLY` 翻完只读后按窗格能力重选
  `document-surface-table` / `document-editor`，不再停在只读表；顺带修掉
  `DOCUMENT-EDITOR` frame 上调用 `FRAME-MAIN-SURFACE-ORIGINAL-SESSION` 的
  `NO-APPLICABLE-METHOD`（只有 `eikonal` 主窗格才有 line view 原 session）。
  `check-main-surface` 加 6 项（145 → 151）：读→写、写→读两个方向都验命令表与
  `document-surface-editable-p`。
- **公式里连打第二个字符跑到正文、删掉重来会「接上」**（2026-11-22，用户报）：两个根因，
  都在提交那一步：
  - `FORMULA-COMMIT-EDIT` 用 `SESSION-EDIT` 替换节点，事务把 view-state 光标挪到了替换
    区间**之后**（`%SESSION-NOTE-EDIT` 的「编辑后位置」），于是下一次按键在光标处找不到
    行内对象，字符就当成正文插到公式后面 —— 看起来像「只有第一个字符进了数学模式」。
    现在替换完把光标放回新节点上。
  - 编辑状态按**节点下标**重对对象（`FORMULA-EDIT-STATE-FORMULA`），所以删掉公式再在
    同一位置 `C-m` 插一个新的，会被认成「还是那一个」，上一轮没提交的键入串接上
    （`f` → 删 → `C-m` → `f` 打成 `ff`）。清键入串收成 `FORMULA-EDITOR-RESET-RUN`，
    插入新公式 / 方向键进入时显式调一次。
  - 自检：`check-eikon-surface` 22（+1：连打两个字符都进公式、光标不离开节点）、
    `check-eikon-mode` 82（+1：新公式不继承上一轮的键入串）。两条都先确认过「去掉修复
    就红」。
- **行内数学区域：进得去、出得来、看得见**（2026-11-22，用户：「按下 c-m 之后应该是在
  行内开一个小区域，在里面以数学模式输入，就像 texmacs 那样」）：
  - **看得见**：空公式（根上的 `(EMPTY)`）的盒从 0.5em×0.3em 撑到 1.2em×0.7em，聚焦
    时铺一层主题 region 底色 + 原来的焦点框。以前空槽没有字形、盒又小，焦点框只有几个
    像素，看起来像「什么都没开」；版面上现在也真的让出这块宽度，后面的字不会压上来。
  - **进得去**：新增 `INLINE-OBJECT-ENTER` 协议（默认什么都不做，链接/图片/嵌入文档仍是
    一个整体）；公式从左边进来落第一个格、从右边进来落最后一个格。文档面在方向键移动
    光标落到行内对象上之后问它。
  - **出得来**：公式里再按 `C-m` 退出到公式末尾（以前只提示「已经在公式输入里」）。
  - 自检：`check-formula-input` 249（+2：协议、空盒大小）、`check-eikon-surface` 21
    （+2：`C-m` 退出、方向键进入）；math 全套 FiveAM 639 项仍绿。
- **聊天面板里的 Esc 也能收掉编辑区**（2026-11-22，用户：「思考过程中，唤起编辑面板之后，
  在聊天面板按 ESC 无法关闭编辑面板」）：卡片收着（回合在跑）时，对话区的 Esc 原来只会
  「开编辑区」，于是从编辑区按 `M-左` 回到对话区之后就再也关不掉，非得回到输入框。现在
  那一支走 `CHAT-LAYOUT-INTENT :TOGGLE-EDITOR`：**收着就开、开着就收**（和输入框里的
  Esc 是同一个意图）；输入框收得了字时仍是「回输入框」的导航。`ESCAPE-SHOW-EDITOR-PANEL`
  删掉（没有第二个调用点了）。`check-chat-composer-bar` 53 项（+1：对话区按 Esc 收掉
  编辑区）。
- **scratch 的模式跟着格式走：`eikon-mode`**（2026-11-22，用户：「scratch 的模式不是
  已经默认为 eikon 了吗？为什么还是 fundamental」）：11-19 只把外部表示改成
  `:DOCUMENT`，模式那半边没跟上 —— 开窗的 `*scratch*` 把 `text-mode` **写进 session**、
  而 `BUFFER-MODE`（info 行读的那个）是 NIL，于是底部一直回落到 `fundamental`，
  `C-m` / eikon 的块命令也不认它。现在 `MAKE-SCRATCH-BUFFER` 收 `:MODE`，
  `DEFAULT-SCRATCH-MODE` 在 eikon 包登记时给 `eikon-mode`（核心单独跑 / 审计 /
  `EIKONAL_PACKAGES=0` 时 `text-mode`），开窗的 `*scratch*` 与 `C-M-N` / `M-x
  new buffer` 共用；`BUFFER-MODE` 与 session 是同一个模式。`check-buffer-switch`
  54 项（+2：模式等于默认值、info 行不再是 fundamental）。
- **`C-m` / `C-M` 插入行内 / display 公式**（2026-11-22，用户：「按下 c-m 之后应该是在
  行内开一个小区域」）：`eikonal.eikon` 新增 `eikon-insert-inline-formula`（`C-m`）与
  `eikon-insert-display-formula`（`C-M` = Ctrl+Shift+m），同一个
  `INSERT-FORMULA-AT-CARET :STYLE` 路径，只差公式对象的 TeX 样式；两者都仍是
  `inline-object` 节点、都直接进入公式输入，且只在 eikon 模式的文档 surface 上生效。
  `C-M` 用 `(#\m :control :shift)` 绑定（SDL2 报 :M + :SHIFT，不能写大写 `#\M`）。
  公式里再按 `C-m` 退出、光标落在公式末尾。`check-eikon-surface` 23、`check-eikon-mode` 82。
- **模式名显示成 `eikon`**（2026-11-22，用户：「右下角显示 eikon 就行」）：`eikon-mode` 的
  `:DESCRIPTION` 从 "eikonal document" 改成 "eikon" —— 底部 info 行、帮助、平台自述读的都是它；
  `:LIGHTER` 仍是 `EIK`，模式列表那边不变。
- **聊天身份（persona）可按会话选、按页面推**（2026-11-22）：新增 `M-x chat-persona`
  （`auto` / `lisp-master` / `writing` / `math` / `mathematician` /
  `theoretical-physicist` / `research` / `general`；含「数学家」「理论物理学家」中文别名）。显式选择
  落盘、优先于 `auto`；`auto` 按发送那一刻的编辑页推（`*.lisp` → Lisp master，
  `*.md`/`.eikon` → writing，`*.tex`/`*.pdf`/eikonal.latex|pdf|math → math），推不出
  回部署默认。身份是闭集，只换 `deployment:persona-prefix` 的文本（按 agent 作用域
  遮蔽，不改工具面/动作空间），用户输入不能直接改写 persona。
  - `check-chat` 补注册表/名字解析/路径映射/落盘往返（79 项）；`check-chat-harness`
    补「显式 > 页面 > 部署默认」的 prompt 影子（76 项）。
- **Esc 放回聊天列时，光标跟着进聊天**（2026-11-21，用户）：编辑区里 `Escape` 把聊天列
  放回来之后焦点不再留在编辑区 —— 走 `:TO-CHAT` 的落点：输入框收得了字就去输入框，
  收着（回合在跑）就去对话区；收起时仍回编辑区。取代当天早些时候「只还宽度」的口径。
  设计表（`interaction-state.md` §2.1）、`CHAT-LAYOUT-STATE` 的 `:TOGGLE-CHAT`、
  `check-chat-surface` 与 `check-main-surface` 的 Esc 断言同步改过（光标进聊天之后那一
  下 Esc 归聊天那一层，面板不会被立刻又收掉）。

- **聊天面板布局收成一台状态机**（2026-11-21，用户：「像拼凑的」）：四个量（聊天列 /
  编辑区 / 输入卡片 / 焦点）现在只有一个写入口 `CHAT-LAYOUT-INTENT`，七个意图
  `:TYPE` / `:TO-CHAT` / `:TO-TRANSCRIPT` / `:TO-EDITOR` / `:TOGGLE-EDITOR` /
  `:TOGGLE-CHAT` / `:TURN-END`；九个入口（Esc 三条、M-方向键四条、`C-c C-p`、点卡片、
  `C-M-R`、回合结束）全部改成一行映射，不再各自拼 setter。
  **导航永不展开卡片**（用户 2026-11-21 选 A）：思考中 `M-左` 是把面板放回来、光标进
  对话区；想打字走点卡片 / `C-M-R`（`:TYPE`）。`M-右` 也会把收起的编辑区放回来（以前
  只提示 `C-x e`）。表与三条不变量见 `interaction-state.md` §2.1；`check-chat-surface`
  149 项（+10，「意图 × 起始状态」矩阵）。顺带把 `CHAT-PANE-LIVE-P` 收成「窗格在不在
  布局里」的唯一判断（not grafted 那一族都问它）。
- **聊天列收起时刷新不再报 `not grafted`**（2026-11-21）：`SET-CHAT-VISIBLE NIL` 把聊天列
  整列摘下窗格树之后，`CHAT-FIT-PROCESS-SUMMARY` 量摘要宽度、
  `CHAT-TRANSCRIPT-SURFACE-SCROLL-BOTTOM` 取 layout 都会撞上 CLIM 的
  `Sheet ... is not grafted`，终端因此出现两行「出错」（用户报）。两处都先问
  `SHEET-GRAFTED-P`：量不了就原样返回 TEXT、跟底直接给 NIL，接回布局后的下一次刷新
  再算。`check-chat-surface` 139 项（+1：先摘列，再刷新/跟底/量摘要，断言不记
  `*NOTED-ERROR-SITES*`；去掉守卫时这一项会红）。
- **eikon 模式：`C-m` / `C-M` 插入公式**（2026-11-21）：`C-m` 插行内公式
  （`:style :inline`），`C-M`（Ctrl+Shift+m）插 display 公式（`:style :display`），
  两者都直接进入 math 输入，现有 `C-c C-m` 不动。`EIKONAL.MATH:INSERT-FORMULA-AT-CARET`
  因此多一个 `:style` 参数（缺省 `:display`，老调用行为不变）；两个键只在 eikon
  模式的文档 surface 上生效。顺带修 `COMMAND-GESTURE-STRING`：多修饰手势原来拼成
  `CS-m`，现在写 `C-S-m`（M-x/补全里才读得出来）。`check-eikon-mode` 81 项（+5）。
- **归档 2026-11 的 5 份代码审查报告**（2026-11-21）：工作区根目录的
  `eikonal-review-2026-11-15.md` / `-15-round2.md` / `-16-full.md` / `-16-gui.md` /
  `-21.md` 打包进 `documentation/archive/2026-11-archive-reviews.tar.gz`（解包后
  文件名不变，与归档前逐字节一致），索引在 `documentation/archive/README.md`；
  根目录不再保留散落的 review 文件。归档只读，结论以 status / CHANGELOG 为准。
- **`run.sh` 默认就是自开发回路**（2026-11-21，用户要求）：`./run.sh` 现在等价于
  `EIKONAL_CHAT_MODE=runtime-dev ./run.sh --dev` —— 开窗即开 eval socket、live 提升、
  运行时写闸，动作空间默认 `runtime-dev`（38 个平台工具，含 `lisp-eval` /
  `lisp-compile-file` / `load-file` / `run-audit`）。`dev/repl.sh` 因此开窗即可用。
  关掉用 `--no-dev` 或 `EIKONAL_DEV=0`（档回 `editor-act`）；单项仍可覆盖
  （`EIKONAL_REPL_SOCKET=0` / `EIKONAL_AGENT_RUNTIME_WRITE=0` /
  `EIKONAL_CHAT_MODE=editor-act`）。**代码默认值没动**：`eval-socket-enabled-p` 与写闸
  仍是 unset=off，开关只属于 `run.sh`；AGENTS / README / dev/README / chat.md /
  status 的口径已对齐。
- **镜像内工具不再给模型交空结果**（2026-11-21）：所有走 `%EDITOR-TOOL` 的工具
  （`editor-*`、`lisp-*`、`run-audit` / `run-test` / `lisp-build`、`workflow` …）
  的渲染器把结果当成字符串键 plist 读，却用了 `GETF`（EQL）：`"text"` 字面量在
  `harness-tool-registration.lisp` 与 `harness-editor-tools.lisp` 里是两个不同的
  字符串对象，跨编译单元不 eql，于是 `(getf value "text")` 永远 NIL，工具结果一律
  变成空内容块。模型那边看到的是「工具调用成功、输出为空」——2026-11-02 拆文件
  （`114140cf`）起就是这样，用户 11-21 的会话里 agent 两次报「编辑器工具全部返回空」。
  改用 `JSON-OBJECT-FIELD`（EQUAL）；`workflow` 的内联渲染器同样修掉。
  `check-chat-harness` 补一条字符串键渲染回归（73 项）。**这一处 11-02 起就红，
  但所有审计都只断言 execute 层，没断言渲染出的内容块，所以一直没人看见。**
- **帧线程的 STDOUT 不再画到窗口上（fasl 编译信息铺满界面）**（2026-11-21）：根因不在
  ASDF（前几轮把 boot / deployment / 工具结果都堵过一遍，还是会冒），而在命令循环绑
  `*standard-output*` 的那一格。CLIM 的 `GENERATE-PANES` 会把 `FRAME-STANDARD-OUTPUT`
  设成布局里**第一个 application-pane**（实测是 AI 状态栏）；`T8D` 那块「没挂进布局的
  1x1 流窗格」因为写在 `UNLESS` 后面，永远没被设上（`update-frame-pane-lists` 已经先
  填过了）。于是帧线程上任何一句 `FORMAT` —— ASDF 的 `; compiling file` /
  `; wrote ... .fasl`、工具在 frame 线程上 load/compile、第三方库的进度行 —— 都被记成
  输出记录，铺满整幅窗口。
  - `ESCLADOS` 的命令循环改用新的 `FRAME-STANDARD-OUTPUT-STREAM` 取流；eikonal 覆盖成
    一支空 broadcast stream：帧线程的 stdout 既不上屏、也不报错。**不能**换成没 graft
    的 application-pane —— 往没 graft 的 sheet 写会直接 `Sheet ... is not grafted`
    （离屏实测），比画花更糟。
  - `check-eval-frame` 补「帧线程的 `*STANDARD-OUTPUT*` 不是窗格」「FORMAT T 能写但不
    落到窗格」；`check-chat-send`（quick）补同一条，守住「输入任务」这条路。
  - 离屏复现：帧线程打 40 行 `; compiling file`，修前整窗 1120×910 全是编译行，修后
    前后两帧像素完全一致。`check-eval-frame` 24 项、`check-chat-send` 6 项全绿；
    `--quick` 21/21（09:44:15–09:45:14，59s）。
- **Esc 开/收聊天列修回闭环**（2026-11-21）：`COM-TOGGLE-CHAT-PANEL` 在聊天列已收起时
  现在把它放回来（此前第二下 Esc 是空转，只能靠 `M-左` 回来）。放回**只还宽度**：
  焦点留在编辑区、输入卡片不展开 —— 2026-11-16「别把光标塞进聊天框」与 2026-11-19
  「别把收起的卡片叫回来」仍然成立。`check-chat-surface` 的「再按 Esc」一项改成
  「放回来 + 焦点/卡片不动」并补「第三下再收」；`check-main-surface` 的 Esc 序列
  改成 开 → 收 → 开。
- **审查收口：交接 deadline / agent 事务归属 / eval 闸门**（2026-11-21，第二轮）：
  - `EDITOR-CALL-ON-FRAME` 的 `:seconds` 改成墙钟 deadline；`COM-EDITOR-BRIDGE-READ`
    在锁外跑 thunk、只在发布结果时上锁；`FRAME-EDITOR-READ` 的抢占/清空加锁，
    超时的调用方不会清掉后来者的 pending。
  - agent 改**非当前 buffer** 时事务记 `:TOOL`，同一 document 的 session 可撤销，
    不再留一条 ownerless 事务堵在撤销栈顶；`caret-after` 记编辑后位置，redo 不再回跳。
  - `:eval-frame` 也过运行时写闸（只开 socket 不是后门）；`--compile-load` 与
    `--load` 共用顶层算子白名单，类/结构/eval-when 不能借编译路径进活镜像。
  - 只读 surface 的 editable 判定改用 `PAGE-READ-ONLY-P`；`INPUT-TRACE` 尺寸有下限、
    motion 表加锁；ASDF 过滤按行首锚定并补 `; wrote` 守卫。
  - `gate-report-full.sexp` 不再被 `--fast` / `--only` / `--changed` 的部分运行覆盖。
  - `check-chat-composer-bar` 第 1–6 段（52 项）与拆出来的
    `check-chat-composer-tree-page`（tree 页面 new-chat，4 项）都回归 `--quick`；
    后者用全新 frame + 一次 frame 线程交接，不再受前面 UI 操作影响。
- **双轨收口 + 门禁可信度**（2026-11-21）：把两天改动里「同一问题有多个答案」的
  入口收掉，并修掉门禁自己吞掉构建失败、full 证据过期仍算绿的问题。
  - **只读只有一条答案**：新增 `PAGE-READ-ONLY-P` / `PAGE-READ-ONLY-REASON`
    （session 标志 + document 标志一起看），`ENSURE-DOCUMENT-EDITABLE`、
    `EDITOR-EDIT` 的只读门、`C-x C-q` 全部改读它。session 建好之后 buffer/tree
    才只读、同一 tree 的两个窗格、line view 的只读 wrapper 不再各自一套判断。
    撤销按策略允许（回退不是新写），**重做与 tree 存盘在只读时拒绝**
    （`TREE-DOCUMENT-SAVE` 补门）。
  - **事务归属**：`CALL-WITH-DOCUMENT-COMMAND-TRANSACTION` 新增 `:owner`；
    `EDITOR-APPLY-EDIT`（agent 的 `editor-edit`）把事务记成在该页面的 session 的，
    并在事务内记 caret-before/after。此前 agent 改完 `C-_` 无反应，还会挡住更早的
    撤销条目。补 `check-session-undo` 的 owner 断言与 `check-platform-edit` 的
    点对位置断言。
  - **当前页**：编辑器桥新增 `CURRENT-PAGE`（`EDITOR-CURRENT-PAGE`），聊天
    提示词在 tree 页面上不再说「none is current」；`CURRENT-PAGE-CONTEXT` 在
    line view 用原来的编辑 session（不是只读 wrapper），`.md`/`.eikon` 附件不再
    退化成纯文本。删掉无生产调用的 `BUFFER-ANCHOR`，清单审计改走
    `ANCHOR-FOR-DOCUMENT`。
  - **eval 闸门单入口**：socket 的 `:compile-file` / `:load-file` / `:eval-live`
    与镜像内工具共用 `%AGENT-COMPILE-FILE` / `%LOAD-FILE-INTO-IMAGE` /
    部署闸；`run.sh --dev` 显式打开 `EIKONAL_AGENT_RUNTIME_WRITE`，单独设
    `EIKONAL_REPL_LIVE=1` 不再等于无闸活求值。`describe` / `macroexpand` 只留
    `EVAL-AGENT` 一份实现，平台查询做字段适配。
  - **数据损坏两处**：`DOCUMENT-DELETE/REPLACE` 的倒置区间（同一 run 内
    start-offset > end-offset）现在报边界错误，不再把中间那段复制一遍
    （`"abcdef"` 删 (0,3)..(0,0) 曾得到 `"abcabcdef"`）；`%EDITOR-EDIT-POSITION`
    真正接受文档写的 `(INDEX . OFFSET)` 点对（此前用 `SECOND` 取 CDR 直接
    type error）。
  - **聊天布局**：卡片的展开/收起补 `:stop-typing` / `:restore` 两个转移，生产
    代码不再直接调 `CHAT-COMPOSER-SET-EXPANDED`；`CHAT-LAYOUT-INPUT-FOCUSABLE-P`
    按文档补上 `composer-expanded` 判据。`check-chat-composer-bar` 的 tree 页面
    `new-chat` 断言改成 wait-until（`execute-frame-command` 只入队，原来的
    `settle` 是 `sleep`），确定性通过并回归 `--quick`。
  - **门禁**：`editor-build` 用 `bash -o pipefail -c`，构建失败不再被 `tail`
    吃掉；`make check` 不再把 `style` 挂成阻断前置（它在 check-all 里是
    advisory），`check-commit-trailers.py` 新增 `--since`，`--full` 只判钩子装好
    之后的新账；`check-doc-facts` 要求 full 报告不早于最后一次代码提交，干净
    clone 引用 gitignore 产物不再误红；`run.sh` 不再把 `AUTO_LOAD=all` 写死进
    环境（`auto-load.sexp` 的 `:selected/:none` 重新生效）。
  - 注册 `check-eval-frame`（`--full`）与 `check-eval-agent`（`--quick`），
    `--full` 146 项；`check-doc-facts`、`check-commit-trailers.py --since`
    继续对账。`check-chat-composer-bar` 的第 1–6 段与新的
    `check-chat-composer-tree-page`（tree 页面 new-chat）都回归 `--quick`；
    后者用全新 frame + 一次 frame 线程交接，不再受前面 UI 操作影响。
  - 自检：`make check` → **21/21，57s**；`./dev/check-all.sh --full` →
    **146/146 CHECK-ALL-OK**（2026-11-21 08:47:02–08:52:06，304s，0 失败 0 重跑；
    `check-eval-frame` 22、`check-eval-agent` 25、`check-chat-surface` 137、
    `check-main-surface` 145）。
- **门禁分三层：`make check` 是 60 秒的回归门，`--full` 降为周检**（2026-11-20）：
  原因是门禁的成本与收益反了——`dev/.gate.log` 里抓过失败的全是 2–12 秒的审计
  （`api-surface` 5.9s/8 次、`inspector` 6.6s/6 次…），而最慢的 3 个（`command-outcome`
  67s、`main-surface` 59s、`document-surface` 49s）合计 175s 几乎从不失败；把整条门禁
  弄红的 `commit trailers` / `doc-facts` / `file-size` 加起来只有 2 秒。
  - 新增 `--quick`（默认 `make check`）：结构 + 构建 + `dev/audits/quick-core.txt`
    的 18 个审计，2026-11-20 实测约 65s；`--advisory` 让结构/记账类只警告。
  - 记账类（style / file-size / 吞错 / 名字冲突 / trailer / doc-facts / 链接 / 退役词 /
    api-manifest）在 `--quick` 里只警告；`--full`（`make audit-weekly`）仍把它们当红。
  - `commit trailers` 门禁从 `--strict` 恢复为只告警；新提交改由
    `dev/hooks/commit-msg`（`make hooks`）在写提交时强制，规则表抽到
    `tools/commit_rules.py` 供两边共用。历史窗口的 11 条缺口随滚动消失，不再
    用「最近 20 个缺 ≤ 2」把整条门禁卡在结构段。
  - `check-doc-facts` 不再把 status 的「最后核对」绑死 full 报告日期，也不再要求
    status 出现 `**<当前注册数>/<当前注册数> CHECK-ALL-OK**`（这条把「加一个审计」
    变成文档债，DL1 的新审计因此故意不进 check-all.sh）。改为对账显式的
    「最近一次 full：**YYYY-MM-DD N/N**」一行；没有本地产物时输出「提示」而不是
    静默跳过。
  - 新增 `dev/audits/quick-core.txt`、`--quick` 的独立报告 `dev/gate-report-quick.sexp`
    （不覆盖 `gate-report.sexp` / `gate-report-full.sexp`）。
  - 顺带修了两个把门禁拖慢/弄脏的 bug：① `platform-self.lisp` 的备份/还原写在
    `run_audit` 外面，`--only` 也会 `cp` 一次源码、刷新 mtime，ASDF 下一轮认为
    platform-self 之后的 26 个 fasl 过期（每次门禁重编译）。现在只在 self-hosting
    被选中时执行，且用 `cp -p` 保留 mtime。② 每个审计的私有 fasl 树只复制了
    `user-cache/`，workspace 源码的 fasl（`eikonal/`、`eikonal.clim/`、
    `eikonal.harness/`…约 40MB）都缺，导致**每个审计**把编辑器整棵树重编一遍——
    一个 6s 的审计变成 60s，`--quick` 的 60s 目标就是被它吃掉的。现在镜像整个
    fasl 根（hardlink）。修完 `--quick`：2m57s → **约 65s**。
  - `check-chat-composer-bar` 在 tree 文档页面上 `new-chat` 的断言自 11-19 起是
    真实回归（不是测试抖动）：直接调 `new-chat-session` 能建新会话，但经
    `execute-frame-command` 后 `frame-chat-session` 不变；先修成等待回合收尾 +
    轮询仍失败，已按「新门禁第一仗」记录，待修。

- **窗口标题恢复为 `Eikonal`**（2026-11-20）：不再显示 run.sh 拼进去的短 git hash；
  `EIKONAL_BUILD_ID` 的导出与 `:PRETTY-NAME` 里的拼接一并删除。确认当前源码版本改看
  `M-x image-status` 或进程命令行。上一条「窗口标题带 git HEAD」的说明至此失效。

- **默认包加载改为 all**（2026-11-20）：`run.sh` 默认 `EIKONAL_PACKAGE_AUTO_LOAD=all`，
  把 `EIKONAL_DIRECTORY` / `EIKONAL_PACKAGE_PATH` 下所有带清单的运行时包
  （markdown/math/image/link/smex/eikon/latex/ebib/pdf）递归加载；`selected` / `none`
  仍可显式覆盖。冷启动会多加载这些系统；`EIKONAL_RUN=0` 只做构建/加载校验，不受影响。
  文档同步 README、package-system、status、image、architecture 与 auto-load 审计注释。
  自检：`./run.sh`（离屏）启动输出 `PACKAGES-STARTUP mode=ALL loaded=9`；
  `check-auto-load` 的 selected/all/none 分支仍按显式模式运行。

- **tree 页面 / 只读 / 粘贴 / 代码块光标的一组收口**（2026-11-20）：
  - `SESSION-EDIT` 的 `:INSERT-NODES` 不再绕过只读与 mode 可编辑门。粘贴到只读
    `.eikon` 页面现在报 `:DOCUMENT.READ-ONLY`，正文不动；逐节点能力仍可按操作跳过。
  - `.md` / `.eikon` tree document 重新进入「当前页面」：聊天随回合附正文、M-x
    `save-buffer` / `write-file`、`C-x C-q`、平台 `page-root` / 「页面有文件」条件
    都走 session，不再只问 buffer。`CURRENT-PAGE-CONTEXT` 用 mode codec 序列化树文档；
    M-x 保存与 `C-x C-s` 走同一条 `com-document-editor-save`。
  - 代码块行首回车的光标按清理后的子节点表算，不再落到上一行行尾。
  - 带注解片段的粘贴在插入的同一事务里投影注解；`C-_` 一次撤掉正文与样式，run 内/
    行尾插入不再把注解贴到行首。
  - `eval-compile-file` 的 `:package` 真正绑定到编译/加载；`audit-support` 失败现场
    dump 的 `FOCUS-TARGET` 调用补上 `funcall`。
  - 自检（按 2026-11-16 的规矩未跑全量门禁）：`EIKONAL_RUN=0 ./run.sh` → BUILD-OK；
    `check-document-model` 229、`check-document-capabilities` 91、
    `check-block-edit-fuzz` 109、`check-kill-ring` 87、`check-chat` 72、
    `check-chat-input` 77、`check-chat-composer-bar` 54、`check-main-surface` 145、
    `check-eval-agent` 23、`check-document-editor-window` 21 全绿；
    style / file-size / error-swallowing / doc-facts 绿。

- **首次开 harness 树不再把 ASDF 编译输出画进聊天面板**（2026-11-20）：
  第一个回合才 boot harness deployment，`quickload` 的 `; compiling file ...` 会
  顺着窗口进程的 stdout 进到 CLIM pane，界面被 fasl 行冲掉、状态栏被挤到中间。
  `ensure-harness-deployment` **整个函数**（config + boot-tree + 装工具）、
  `chat-backend-open`（resume/create agent）和回合线程都绑到空 broadcast
  stream；状态栏刷新在 frame 线程触发的那条路也覆盖。
- `EDITOR-BUFFERS` 列表为空时补上 `CURRENT-BUFFER`：即使 `frame-buffer-order`
  里没有当前页，聊天 surface 和 `editor-buffers` 也至少能看到 *scratch*。

- **窗口标题带 git HEAD**（2026-11-20，**当晚已撤回**）：`run.sh` 导出
  `EIKONAL_BUILD_ID`，窗口标题显示 `Eikonal <短 hash>`。现已恢复为固定 `Eikonal`，
  见顶部条目。

- **聊天不再显示 ASDF 编译进度**（2026-11-20）：工具结果**和最终正文**在聊天里
  显示前过滤 `; compiling file` / `; wrote *.fasl` / `; compilation finished`
  三类进度行；真正的 compiler warning/error 不匹配这些前缀，仍然显示。模型拿到的
  原始结果不变，只收口 UI 渲染。`check-chat-harness` 69 项。
- **image 包的重复声明警告不再刷屏**（2026-11-20）：`eikonal.image` 在清单和
  `image.lisp` 各声明一次（后者补 `:commands`）是正常结构；`register-runtime-package`
  只在版本或 `:systems` 真不一致时才警告。

- **发送消息后窗口不再突然变高**（2026-11-20）：输入卡片收起走
  `change-space-requirements ... :resize-frame t`；CLIM 会一路走到
  `TOP-LEVEL-SHEET-PANE` 的 `LAYOUT-FRAME`（无尺寸），也就是请窗口管理器按空间
  要求重设**整个窗口**。用户看到「发完消息窗口变高、内容留在下面，状态栏也一起被
  留在旧位置」；本机实测窗口从 910 变成 1293。
  - 改成 `:resize-frame nil`，仍按当前聊天列矩形手工 `ALLOCATE-SPACE`；离屏几何
    验证 composer 88→0、转录 698→782、窗口尺寸不变。
  - `check-chat-composer-bar` 54 项、`check-eval-frame` 19 项全绿。

- **Eikonal 聊天能看到启动时的 *scratch***（2026-11-20）：`*scratch*` 在
  `show-buffer` 之前没进 `frame-buffer-order`，`editor-buffers` 因此返回 NIL，
  聊天 surface 误报「没有编辑器桥」，模型只能说只能读文件系统。`frame:buffers`
  现在把当前编辑页补进列表；surface 也区分「桥在但还没有 buffer」与「没有桥」。
  - 同时去掉 `:screenshot` 在 frame 线程里的嵌套 `redisplay-frame-panes`：它会留下
    active output record，下一条 frame 命令偶发 CLIM `OUTPUT-RECORD-COUNT` 断言。
  - `check-eval-frame` 19 项（新增 scratch 列表回归）。

- **默认启动变快**（2026-11-20）：开窗源码启动从 **54.6s** 降到 **约 9.4s**；
  `EIKONAL_RUN=0` 在 core 新鲜时约 **4.9s**（同样的 warm fasl）。
  - `run.sh` 默认 `EIKONAL_PACKAGE_AUTO_LOAD=selected`（包系统自己的默认），
    `:all` 改为显式开关；`:all` 会递归加载工作区所有运行时包，冷启动多几十秒。
    （2026-11-20 晚些按用户要求把默认改回 `all`，见顶部条目。）
  - `run.sh` 的 core AUTO 只用于 `EIKONAL_RUN=0`；开窗一律源码。core 与 SDL/CLIM
    frame 的 foreign 指针不兼容，恢复后开窗会 MEMORY-FAULT（2026-11-20 实测），
    `--core` 开窗会提示并回退源码。
  - `dev/bootstrap-body.lisp` 的 `asd-directories` 按真实路径去重并跳过工作区外的
    符号链接；本机 `.scratch-home/.quicklisp -> /home/crf/.quicklisp` 原本会让扫描
    递归，单 bootstrap 就 90s。
  - 顺带修 `*checkout*` 的 `dev/../` 未归一化：`*workspace*` 曾是没有 namestring 的
    pathname，`eikonal.harness.settings.config` 因此找不到。

- **开发环路接回活镜像**（DL1，2026-11-19）：新增 `./run.sh --dev` 与
  `dev/repl.sh`，改完函数体不用重启窗口。
  - D0 `:eval-frame`：GUI 造 frame 时登记（socket 线程读不到
    `*application-frame*`），绑定后交给 frame 线程求值；无 frame 明确失败。
    离屏窗实测 10 次往返中位 5–43ms。
  - D1 `:screenshot`：frame 线程拷贝 mirror，frame 外写 PPM；客户端 `--snap`
    调 ImageMagick 转 PNG（没有就留 PPM）。
  - D2 `input-trace.lisp`：每 frame 默认 256 条事件环（时间/类型/坐标/焦点/
    文档命中），`:trace` 与 `--trace` 回看；焦点、composer 收起/展开、切会话、
    surface 开合各记一条迁移；只存内存，不记按键内容。
  - D3/D4 审计侧：断言失败/超时把 buffer、焦点、事件环、截图落到
    `dev/audits/_failure-<name>/`；单审计默认超时 180s，输出 start/end/耗时。
  - 补强（同日晚）：事件环条目改成 `input-trace-entry` struct + 固定向量环；注销
    frame 时清空（原实现会漏 frame）；新增 `:load-file` / `--load` 在活 frame 里
    load 多定义文件；frame 交接失败保留 `EVAL_FRAME_ERROR` 与原 `:cause`；协议恢复
    `*print-readably*` 打印，客户端 reader 支持 SBCL 的 `#A`/`#P` 形式。
- **AI 开发面**（2026-11-20，DL1 后续）：写代码的主力是 AI，socket 从「只能 eval」
  扩成「能编译、能问、能记住上下文」。
  - `:compile-file`：warning 列表、源文件顶层定义（类型/行号）、可选加载，返回
    `:warnings` / `:definitions` / `:loaded` / `:duration-ms`。
  - 内省：`:describe` / `:apropos` / `:macroexpand` / `:find-definition` /
    `:disassemble`，客户端对应 `--describe` / `--apropos` / `--macroexpand` /
    `--find-definition` / `--disassemble`。
  - session：`--session` 记住 package 与 eval 历史（`:history`）；`--json` 给脚本
    消费；`--restart NAME` 在报错时调用 restart。
  - 同一套核心回流到镜像内：新增 `platform-agent-query` 的 `:lisp-compile-file` /
    `:lisp-apropos` / `:lisp-find-definition` / `:lisp-disassemble`，harness 注册
    `lisp-compile-file` / `lisp-apropos` / `lisp-find-definition` / `lisp-disassemble`
    四个工具；`lisp-eval` 加 `package` 参数。主 AI 环路不再需要 socket。
  - `check-eval-agent` 23 项全绿（headless，含镜像内 platform 查询与客户端
    `--compile --json` / `--describe` / `--macroexpand` / `--history`）。
  自检：`check-eval-frame` 14 项、`check-eval-socket` 24 项全绿；`make style`、
  `check-audit-contract`、`check-doc-facts` 绿。

- **表格行的悬停黑框不再落到相邻行**（用户 2026-11-19「鼠标指到 notes.md 那一行，起
  一个黑框的是 *scratch* 那一行」）：表格每行/每格都是一条 `DOCUMENT-BLOCK-PATH`
  presentation，CLIM 的默认悬停高亮会在命中记录的矩形上描一圈前景色。聊天面板不在
  窗口原点（AI 状态栏在它上面），而悬停命中拿**窗口坐标**去查窗格自己的输出记录 ——
  两套坐标差着窗格的位置/滚动量，指到的那一行就描成了相邻一行。
  - 策略收口：新增 `%PRESENTATION-HIGHLIGHT-SUPPRESSED-P`，把 `DOCUMENT-BLOCK-PATH`
    与 `BLANK-AREA` 一起挡掉（聊天消息早有自己的「不做悬停高亮」）。文本区与表格本来
    就不需要悬停描框；右键/块命令仍按记录指认，不受影响。
  - **没动 eikonal.clim**：`FRAME-INPUT-CONTEXT-WAIT-HANDLER` 用
    `DEVICE-EVENT-X/Y` 查窗格记录这个病根还在，影响所有不在窗口原点的 presentation
    （聊天里代码卡的右键指认同理）—— 那一层要单独在 CLIM 里改并加回归。
  自检：`check-block-arguments` 17→20（块不做悬停高亮、BLANK-AREA 仍被吃掉、别的类型
  不受影响）。

- **当前页面是 `.md` / `.eikon` 树文档时 new-chat 不再静默失效**（用户 2026-11-19
  「执行了 new-chat，没有出现新的对话窗口」）：`C-x n` 原来只问
  `EDITOR-PAGE-BUFFER` 拿锚点，而树文档在总编辑区里不是缓冲区 —— 拿不到就提示一句
  「没有可用的标签页」然后什么都不做（M-x 之后那句提示还会被命令名覆盖，看起来就是
  完全没反应）。新增 **`FRAME-CHAT-ANCHOR`** 统一回答「面板该盯哪个工作区」：缓冲区
  页面 → 它自己的锚点；树文档 → 文档路径算出的锚点；都没有 → 面板当前会话的锚点，
  再退回进程当前目录。
  - `COM-NEW-CHAT`、`REFRESH-CHAT-PANEL`、`CHAT-SWITCH-MINIBUFFER`、`CHATS-SHOW`
    都改走它，不再各自判断「有没有标签页」。
  自检：`check-chat-composer-bar` 35→39（树文档上 `EDITOR-PAGE-BUFFER` 为 NIL、
  `FRAME-CHAT-ANCHOR` 按路径算锚点、`new-chat` 真的换会话、新会话还在同一工作区）。

- **思考时按 Esc 不再把收起的输入框叫回来**（用户 2026-11-19「在思考的时候如果按 ESC
  打开了编辑面板，输入框就会重新出现」）：回合在跑时输入卡片是收着的（任务条占位，或
  整块消失把地方还给对话区），焦点落在对话区；原来那里的 Esc 走 `CHAT-INPUT-FOCUS`，
  而它把「聚焦」和「展开」绑在一起，一调就把卡片展开回三行。
  - 拆开两个入口：`CHAT-INPUT-FOCUS` = 导航（**收着时拒绝聚焦、返回 NIL**，判断用新增的
    `CHAT-COMPOSER-INPUT-HIDDEN-P`，与 `COMPOSE-SPACE` 同一个答案）；
    `CHAT-INPUT-START-TYPING` = 「我要打字」（点卡片 / 点任务条 / C-M-R / M-方向键 /
    目标编辑 / 回合结束恢复，行为不变）。
  - Esc 的对话区分支改成问这个入口：聚焦成功就是「回输入框」，被拒绝就落到
    `ESCAPE-SHOW-EDITOR-PANEL`（按需打开编辑区、焦点交回编辑器，**不碰输入卡片**；
    编辑区已经开着就只交焦点）。
  自检：`check-chat-composer-bar` 新增 8 条（卡片收着/焦点在对话区、`CHAT-INPUT-FOCUS`
  拒绝且不展开、`START-TYPING` 仍能展开、Esc 落点、编辑区打开、卡片与任务条原样、
  焦点回编辑区）。

- **默认 scratch 用 eikon 格式**（用户 2026-11-19「默认的scratch应该eikon格式」）：
  `MAKE-SCRATCH-BUFFER` 造的空缓冲区把外部表示记成 `:DOCUMENT`。临时缓冲区盘上没有
  后缀可问，但内容就是 document 节点树 —— AI/平台查询问 `:format` 时按 eikon 页面读它，
  存成 `.eikon` 时行内对象原样带走；真存成 `.txt` 时 `WRITE-BUFFER-TO-PATH` 仍按后缀
  改回 `:TEXT`。开窗那块空 scratch 与 `C-M-N` / `M-x new buffer` 共用这个造法
  （`BUFFER-SWITCH.LISP` 的 `MAKE-NEW-BUFFER` 与 `GUI.LISP` 的 window 窗格）。
  自检：`check-buffer-switch` 47→52（scratch / make-new-buffer 的格式、空正文、无路径）。

- **页面身份 / run 内编辑 / 交互状态三处结构收口**（不新增用户可见功能）：
  - `document-session` 增加 `SESSION-PATHNAME`（`DOCUMENT-PATHNAME` 的 session 版）：
    「这一页是哪个文件」只有一条出处；`FRAME-CHAT-ANCHOR` 不再对 tree document /
    buffer 分别 TYPECASE，`*Chats*` 的 `:CHAT-ANCHOR` 覆盖与自动保存也走同一处。
  - `SIMPLE-DOCUMENT` 接受 text-run 内部的位置：拆 run 与注解重映射下沉到
    `simple-document-edit.lisp`，`document-session-tree` 只留 tree 自己的换行拆分 /
    块边界 codec / 块内编辑（566 → 348 行）。一次编辑仍是一个事务、一条撤销。
  - `chat-layout` 快照 + `CHAT-LAYOUT-TRANSITION`：读（`CHAT-COMPOSER-INPUT-HIDDEN-P`
    与 `CHAT-INPUT-FOCUSED-P` 都由快照派生）与写（`:START-TYPING` / `:SHOW-EDITOR`
    两个转移）各只有一个入口，Esc 不再用命令返回值当分支。
  自检：`check-document-model` / `check-document-paths` / `check-document-capabilities` /
  `check-block-edit-fuzz` / `check-chat-composer-bar` / `check-chat-list` 全绿；
  style / file-size / doc-facts / retired-terms / error-swallowing 全绿。

- **退役的 `register-document-format` 关键字 `:legacy` 留了告警窗口**（跨仓兼容面）：
  2026-11-14 退役 `.eik` 时删掉 `:legacy`，但 `eikonal.markdown` 一直传到 2026-11-19，
  被一次清缓存重编译才炸出来（旧 fasl × 新核心 = `UNKNOWN-KEYWORD`）。现在再传 `:legacy`
  只 warning、值忽略，旧扩展加载不再硬崩；下一个小版本删掉这个形参。
  自检：`check-document-format-retire` 新增 2 条（接受 `:legacy` 并 warning、格式仍可查）。

- **系统剪贴板接上 C-y / C-M-y，Wayland 默认走 XWayland**（用户 2026-11-17「yank 粘不了
  系统剪贴板，kill ring 也进不了系统剪贴板」）：
  - `C-y` 先看系统剪贴板：里面有「kill ring 环顶没有」的文本（在别的程序里刚复制）就直接
    粘它；否则仍走环。surface / buffer / 聊天输入框三个入口共用 `YANK-SOURCE-FRAGMENT`。
  - `C-M-y` 以前只走 `INSERT-CHARACTERS` + `CURRENT-BUFFER`；Markdown/tree 文档里
    `current-buffer` 是 NIL，命令静默什么都不做。现在按当前编辑面：surface 优先，
    tree/buffer 都经 `YANK-FRAGMENT-INTO-SESSION` 插到光标处；只读面拒绝并提示。
  - 剪贴板读写收进 `PUBLISH-CLIPBOARD-TEXT` / `REQUEST-CLIPBOARD-TEXT`，失败走
    `WITH-NOTED-ERRORS`；`*CLIPBOARD-TEXT-PROVIDER*` 让审计假造剪贴板。
  - `run.sh`：Wayland 会话里有 XWayland（`DISPLAY`）时默认 `SDL_VIDEODRIVER=x11` ——
    这套 SDL2 的 Wayland 后端写不进系统剪贴板（另开 Wayland/X11 客户端都读不到，
    2026-11-17 实测），X11 驱动正常。显式 `SDL_VIDEODRIVER=wayland` 可改回。
  自检：`check-kill-ring` 83→87（C-y 来源四态）、`check-main-surface` 143→145（tree 文档里
  C-M-y / C-y 真 frame）、`check-chat-input` 77/0、`check-document-editor-window` 21/0
  （既有 C-y 用例把剪贴板读成空，保证确定性）。**未跑门禁**。

- **宽表按可用宽压缩、代码卡扣掉缩进**（工作树 WIP 落地）：表格不再硬压最后一列
  （能压到比一个宽字符还窄、正文跨到隔壁）；放不下时按比例缩、每列夹在「两侧 padding +
  一个宽字符」以上，缩不下去就保留自然宽交给外层裁。单元格上下内边距对称、同一行等高；
  代码卡/引用按「可用宽 - 缩进」断行，行右缘不再冲出可用宽。
  自检：`check-typesetting-blocks` 36→44（压缩后不超宽、每列不低于最小宽、单元格折行、
  行内等高、放得下不缩、极窄回退、代码卡右缘、长行确实折）。

- **跳帧欠账：残影不再留到下一次整块重画**：队列里还有后续键时，中间的
  `DOCUMENT-SURFACE-APPLY-MOTION` / 块内左右只改模型、不落帧；下一次落帧原来仍做
  「重画模型上一格 + 新格」的局部重画，最早那一帧画过的光标块就留在屏幕上（流式让路时
  最长约 250ms）。新增 `CARET-REPAINT-DEFERRED-P`：跳过时记一笔，下一次真正画的时候
  整块重画（`DOCUMENT-SURFACE-REFRESH` 负责清账）。
  自检：`check-main-surface` 141→143（只改模型不清账、整块落帧清账）；`check-caret-repaint`
  3/0；`check-kill-ring` 83/0。

- **Esc 文档对齐 + 死代码**：`COM-TOGGLE-CHAT-PANEL` 自 17:31 起只收聊天列、不自动放回，
  `interaction-state.md` 的 owner 表 / 步骤 8 与 `escape-command.lisp` 的注释还写「开/收」；
  一并改成「收，不自动放回；重新打开走 C-c C-p / M-左」。删掉 `%ESCAPE-TEMPORARY-BUFFER`
  （与 `%TEMPORARY-WINDOW-OF-FRAME` 逐字重复、无人调用）和 `CLOSE-TEMPORARY-WINDOW` 里
  「声明 ignore 又读」的 `FOCUS`。
  自检：`check-style` 483/0；`check-chat-list` 57/0（关清单后 owner 栈与聊天列仍还原）。

- **粘贴兜底只包住插入**：`YANK-FRAGMENT-INTO-SESSION` 的 `HANDLER-CASE` 原来把
  「插入 nodes」与「按片段投影注解」包在一起；插入已提交、注解阶段报错时兜底会把纯文本
  再插一遍（正文重复）。现在只有插入失败才回退纯文本；注解失败记一行、不重插。注解投影
  （buffer）与平移（tree）拆成两个小函数，嵌套少两层。
  自检：`check-kill-ring` 83/0。

- **队列内省不再静默吞错**：`DOCUMENT-SURFACE-INPUT-PENDING-P`、
  `DOCUMENT-SURFACE-SCROLL-PENDING-P`、`CHAT-PENDING-INPUT-P`、`%FOCUS-TARGET-OWNER`、
  `%FOCUS-TARGET-SYNC-EDITOR-POINT`、`CHATS-SHOW` 里 13 处新增的 `IGNORE-ERRORS` 换成
  `WITH-NOTED-ERRORS`：失败时记一行、照样退化，但不静默。这批是 2026-11-16 新增的，
  正好把吞错棘轮顶红（376 处 / allowlist 367）。
  自检：`check-error-swallowing` 363/367 OK；`check-chat-list` 57/0、
  `check-main-surface` 141/0。

- **主 frame 的 dired 整页按键落在 dired-table**（2026-11-16 收尾）：`dired-mode` 没有
  `:command-table`，而按键分派只读 `FIND-APPLICABLE-COMMAND-TABLE → FOCUS-TARGET`，不读
  `FRAME-COMMAND-TABLE`；主 frame 的只读页面因此落到 `MAIN-LINE-VIEW-TABLE`，RET / s / q / n
  全无绑定（实测 applicable-table = MAIN-LINE-VIEW-TABLE）。给模式挂上
  `:command-table 'dired-table`；独立 document-editor 本来有覆盖项，所以之前没暴露。顺手
  去掉 `DIRED-REFRESH` 这层空转包装（`COM-DIRED-REFRESH` 直接调 `DIRED-REBUILD`）。
  自检：`check-dired` 38→42（页面 applicable table、RET→com-dired-visit、s/q 到位、从页面
  开文件后页面关闭且编辑区可见）。

- **从临时页打开文件：先关页再放编辑区**：`OPEN-PATH` 原来先 `SET-EDITOR-VISIBLE` 再
  `CLOSE-TEMPORARY-DOCUMENT`；关页会用打开前的快照把编辑区重新藏起来，文件装进看不见的
  窗格（§1.2 的同一个病，只在「只聊天 → dired 页 → C-x C-f」这条路上）。调换顺序，并把
  「页面关闭 + 编辑区可见」写进 `check-dired` 的同一条用例。

- **对话清单表头对齐**（用户 2026-11-16「清单上面内容没有对齐」）：加了折叠标记之后行首
  多出两列，表头还按老样子只缩进 2 格 —— 整条表头比数据行左移 2 列。现在两行都由
  `CHATS-ROW-PREFIX`（`▸ ` + 当前标记）和一组 `+CHATS-*-WIDTH+` 宽度拼出来：工作区 /
  最后活动 / 标题 / 条数 / 状态 各自一格，表头用 4 个空格占住行首那两列；「条数」也统一
  成 4 列宽（表头「条数」本来就占 4 显示列），数字右对齐。
  自检：`check-chat-list` 54→55（按**显示列宽**比较表头与数据行的四个列起点）。**未跑门禁**。

- **流式刷新给按键让路（输入优先）**（用户 2026-11-16：「思考的时候光标上下移动仍然卡顿，
  停下向下按键的时候有可能会滑动很久」）：一次整段重排实测 11~22ms（240 行），占的是
  **同一个 frame 线程**；连按方向键时它夹在按键中间，手停下之后队列里还压着一串键 ——
  看上去光标自己往下滑。现在 `CHAT-LIVE-REFRESH-DUE-P` 多一条：**人在动（刚编辑/移过
  光标）且事件队列里还有输入**就整帧让路（`CHAT-LIVE-REFRESH-YIELD-P`，补拍照排），
  按键先走；队列空了立刻补一帧，实时正文不会停。
  自检：`check-chat-surface` 132→133（让路判定的真值表）。**未跑门禁**。

- **清单里 ↑/↓ 只在对话之间走**（用户 2026-11-16：「光标在最早那条对话那一栏，一直按下
  光标就在那个对话里面循环」）：展开出来的子行原本也是普通版面行，`↓` 会落进子行 ——
  一条对话展开八条消息，`↓` 就在那一条里打转。`COM-CHATS-NEXT` / `COM-CHATS-PREVIOUS`
  按 `:CHATS-HEADING-LINES` 跳到上一条/下一条**标题行**，子行只当预览。跳转走
  `CHATS-GOTO-LINE`（版面 → 文档位置 → `DOCUMENT-SURFACE-GOTO-POSITION`），顺带修掉
  「只改 buffer point、窗格光标不动」那半个病根；缓冲区从**编辑窗格**取，不用
  `CURRENT-BUFFER`（它有时给的是聊天输入框，查行表当然查不到）。
  自检：`check-chat-list` 51→53（展开后 ↓ 到下一条标题 / ↑ 回到上一条标题）。**未跑门禁**。

- **对话清单改成可折叠列表**（用户 2026-11-16：「应该给一个可折叠的列表，就像 org 模式那样，
  TAB 就是展开收起」）：
  - 每条对话一行标题 `▸`（收着）/ `▾`（展开），`TAB` 切换；展开后铺出它最近说过的几句
    （最后 8 条，`you` / `me` / `sys` 加一行首句，超出用 `…` 截断）；`S-TAB` 全收 / 全开。
    清单打开时光标落在第一条上（org 把 point 放第一个标题）。
  - 折叠状态只记在缓冲区（`:CHATS-EXPANDED`，键是会话 `:ID`），不进磁盘；展开状态与光标
    跨重画、换范围都留着 —— 光标按**同一条对话**定位，不是按行号。
  - **换范围从 `TAB` 挪到 `s`**（表头右边仍然写着 `[本工作区]` 之类）。
  - 行数会变（折叠/换范围），所以渲染完**整块重画**一次（`CHATS-REPAINT-PANE`）：
    用户报的「换数据时中间出现显示错误」就是增量重画把新行插进旧行之间。
  - 顺手修：表头写太长会软换行，方向键就变成「同一行内往下」—— 表头保持短，
    `[范围]` 只写一小段。
  - 自检：`check-chat-list` 47→51（默认收着 / TAB 展开出子行 / 展开后光标还在同一条 /
    再 TAB 收起）0 失败。**未跑门禁**。

- **对话清单表头写出当前范围**（用户 2026-11-16「在 list-chats 页面按了几下 tab，显示内容
  直接变了」）：`TAB` 本来就是切范围（本工作区 → 全部工作区 → 已归档/废纸篓），但页面上
  看不出自己在哪个范围，只看见内容整个换了一批。`CHATS-HEADER-LINE` 现在把
  `[范围：…]` 写在表头右边，换范围时跟着变；空列表也就知道是「这个范围里没有」。
  （随后一条把 `TAB` 改成折叠、换范围挪到 `s`。）
  自检：`check-chat-list` 46→47（表头写着范围）。**未跑门禁**。

- **Escape 不再把输入框调回来**（用户 2026-11-16「在思考的时候，按 ESC 会把输入框又重新
  调出来」）：编辑区里 `Esc` 收起聊天列、焦点留在编辑区；**聊天列已经收起时再按 `Esc`
  什么都不放回来**。以前收起之后再按一次会走 `CHAT-INPUT-FOCUS`（把聊天列、三行输入框都
  放回来，并把字塞进输入框），于是「想回编辑面板」变成「被送进聊天框」。要重新打开聊天列
  走 `M-左` / `C-c C-p` / 点输入框 —— 那几条本来都会把焦点带过去。
  自检：`check-chat-surface` 130→132（收起后焦点在编辑区 / 再按不跳进输入框）。
- **提问框里 `C-c C-c` 立刻打断**（用户 2026-11-16「选择列表出现时按 C-c C-c 响应很慢」）：
  框里读键是迷你缓冲那一套裸手势，命令循环被 `READ-QUESTION-CHOICE` 占着，
  `com-chat-interrupt` 排不上队，那两下就被当普通字符吞掉。现在框自己认
  `QUESTION-INTERRUPT-GESTURE-P`（两个都按着 Control 的 `c`）：认到就请后端打断回合、
  状态行写「打断中……」，并把这一问按取消收掉（回合都要收了，答它没意义）。
  自检：`check-chat-questions` 51→54（C-c C-c 认、C-c 后按别的键不算、光敲两个 c 不算）。
  两条都**未跑门禁**。

- **输入框圆角收一点**（用户 2026-11-16「四个圆角太圆了」）：`+CHAT-COMPOSER-RADIUS+`
  16 → 12（`(round (* 12 *ui-scale*))`）。dsh web composer 是 `--dsw-radius-lg: 16px`，
  这里比它收一档；只有一个常数，再收/再放都改它。自检：`check-chat-surface`（含四条
  「直边停在切点、弧不探出边线」的像素检查）130 项 0 失败。**未跑门禁**。

- **提问框：解释进框、选择算用户一句话**（用户 2026-11-16，与 dsh web 对齐）：
  - **选项说明跟在它那一项下面**：以前 `:DETAIL` 行接在整串选项之后，高亮第 1 项时
    那一行落在第 2 项下面、看着像第 2 项的说明（用户 2026-11-16 指出）。现在高亮哪一项，
    它的说明就紧贴在那项下面一行。
  - **用法提示挪进选择框**：`QUESTION-CHOICE-HINT` 现在是框的最后一行（选项 / 「自己写…」
    下面）；迷你缓冲那一行只写 `[i/n] 当前：…`。以前提示画在整块选择区的最下面（窗口
    底部的迷你缓冲），看着像全局状态、和框脱节。
  - **选一下就是用户说了一句**：`QUESTION-ANSWER-TEXT` 把选中项写成一条**用户消息**追加进
    会话（多选「、」连，自定义接在后面，多问按 `1)` `2)` 分行）；模型那边照旧拿工具结果，
    这只是一条给读记录的人看的消息。
  - **回复正文不再把提问整个念一遍**：`:QUESTION` 卡片只写题干与细节（`QUESTION-CARD-TEXT`），
    不再列选项、不再写「可多选 / 直接写你的答案」—— 选项归选择框，答完由用户那条消息留下。
  - 自检：`check-chat-questions` 48→51（回答文本的三种形状；卡片不列选项；用法提示在框里），
    0 失败。**未跑门禁**（按 2026-11-16 的规矩）。

- **清单里 RET 直接进那条对话**（用户 2026-11-16）：以前 `RET` 只把左侧面板换过去、
  人还留在清单里；现在换完就把这块临时窗口关掉（销毁清单缓冲区、聊天列回来、焦点回到
  输入框），一步落到刚选中的对话上。跑着回合的那条仍然切不动：只提示、**不关窗口**，
  人可以改选另一条。`n` 新建仍是「留在清单里」。
  自检：`check-chat-list` 42→44（RET 后窗口关闭 / 重新打开是一块新缓冲区）。**未跑门禁**。

- **临时窗口在「没有别的缓冲区」时也销毁**（用户 2026-11-16 报）：从只聊天布局按 `C-x l`
  开清单、再按 `Esc`，布局还原了、清单那一页却留在编辑窗格里 —— `CLOSE-BUFFER` 以
  「最后一个缓冲区不能关」拒绝了，而那时窗口里确实只有它；新造的替换缓冲区不登记也会被
  它当成「没有替换目标」。`CLOSE-TEMPORARY-WINDOW` 现在自己保证有替换目标：记着的那个还在
  就用它，否则用剩下的第一个，再没有就 `MAKE-NEW-BUFFER` + `NOTE-BUFFER-SHOWN` 造一块
  `*scratch*` 并登记。临时窗口这一页因此一定销毁（布局照旧先还原）。
  自检：`check-chat-list` 44→46（只聊天开清单：窗口里只有它；关掉后换成 scratch）。
  **未跑门禁**。

- **「临时窗口」立成一种概念**（用户 2026-11-16 问「目前还没有临时窗口这一种类吧」）：
  - 确实没有。树里只有三种 frame：`eikonal`（主窗）、`document-editor`（一个 session
    单独一窗）、`document-window`（只读查看器）；没有任何「一次性、关闭即销毁、占满
    整页」的种类，`list-chats` 上一轮做的也还是主窗口里的一页。
  - 新增 `TEMPORARY-WINDOW.LISP`：`open-temporary-window` / `close-temporary-window` /
    `temporary-window-open-p`。语义是**整页 + 一次性 + 关闭销毁**：打开时收起聊天列、
    铺满编辑区、焦点交给它并记下打开前的布局；关闭时**先还原布局再销毁缓冲区**
    （反过来会先闪一下编辑区）。一次只留一块，后开的先把前一块连同缓冲区一起销毁。
  - **不是另开顶层 frame**：这套 CLIM 没有 resize / maximize 的 API（SDL2 只处理
    `:MAXIMIZED` 事件），新 frame 只能拿端口默认尺寸、占不满整页；要在主窗口里铺满，
    只能走「聊天列 0 宽 + 编辑区整幅」这条（帮助页 `PLACE-HELP-FULL-WINDOW` 是同一件事
    的另一份实现，以后可以收敛过来）。
  - `list-chats` 改用它：`chats-show` → `open-temporary-window`，`q`/`Esc` →
    `close-temporary-window`（删掉了原来的 `chats-enter-full-page` / `-leave-full-page`）。
  - 自检：`check-chat-list` 39→42（清单是一块临时窗口 / 开第二块会销毁前一块 / 关闭后
    登记清空且聊天列还原）0 失败。**未跑门禁**（按 2026-11-16 的规矩）。

- **M-x 迷你缓冲里冒出「... is not a valid gesture name」**（用户 2026-11-16 报，之前也见过）：
  - 病根不在 M-x：块右键之外的 `C-h .` 那条 translator 用的是**序列手势**
    `((#\h :control) (#\.))`。这套 CLIM 的 translator 只支持**一个**手势，序列被原样存进
    translator；鼠标一划到块 presentation 上，`GESTURES-FOR-POINTER-DOCUMENTATION` /
    `EVENT-MATCHES-GESTURE-NAME-P` 把它当「手势名」去查 → 报错，命令循环把条件写进迷你
    缓冲（M-x 只是把提示写上去之后又被它盖掉，看起来像 M-x 坏了）。
  - 那条 translator（2026-11-11 加的）**从没匹配上过**：序列手势根本进不了 translator
    匹配。改成普通命令 `com-describe-block-at-caret` + `C-h .` 绑定：报**光标所在块**的
    kind / 子节点数 / 首行。右键块仍是 `:menu` translator，`M-x describe-block` 收路径参数。
  - `%document-block-at-caret` 先查节点数再取节点：空文档（聊天输入框）的 `(0,0)` 是合法
    位置，但 `DOCUMENT-NODE-AT ... 0` 会报 `DOCUMENT-BOUNDARY-ERROR` —— 按键命令不该把
    错误甩进迷你缓冲，也不该为正常路径吞错。
  - 自检：`check-block-arguments` 16→17（按真实派发逐级查 `C-h .`）；`C-h .` 在真实 frame
    里按下去得到「光标不在块里」。**未跑门禁**（按 2026-11-16 的规矩）。

- **对话清单改成一次性整页窗口**（用户 2026-11-16）：
  - `C-x l` / `M-x list-chats` 打开时把**聊天列收起、清单铺满整页**，并把焦点交给清单；
    以前它只是编辑区里一块普通缓冲区，聊天列还在、字（和 `q`）仍归聊天输入框，于是
    光标不动、`q` 关掉的也不是清单。
  - **一次性**：`q` / `Esc` 关掉就销毁这份 `*Chats*`，并还原打开前的布局（聊天列回来、
    编辑区回到原来那一页）。顺序是先还原布局再 `CLOSE-BUFFER`，否则会先闪一下编辑区
    （帮助页踩过同一个坑）。
  - **能选**：`chats-table` 继承 `document-surface-table` —— 方向键 / `PageUp` /
    `PageDown` / `Home` / `End` 移光标，`RET` 打开光标那条；`Esc` 在该表里改回「关清单」
    （父表那两个键是关窗/退出）。
  - 顺带修一条会让上面这条路崩掉的既有缺陷：**窗格已经离开布局（聊天列收起）时重画
    它**会在 `TEXT-METRICS` 里报「Sheet ... is not grafted」。`REDISPLAY-FRAME-PANE`
    现在对 `EIKONAL` frame 加 `:around`：没 graft 的窗格直接跳过（看不见的窗格重画
    本来也没意义）。
  - 自检：`check-chat-list` 34→39（整页 / 焦点 / 方向键选中 / `q` 销毁并还原；
    另有一条独立检查用真实按键走 `C-x l`）；`check-help` / `check-chat-surface` /
    `check-main-surface` / `check-window-switch` 各自 0 失败；style / doc-facts /
    file-size / error-swallowing 四个秒级棘轮全绿。**按 2026-11-16 的规矩未跑门禁**
    （开发期改内容不跑 `check-all.sh`）。

- **翻页不再把光标留在原处；思考时移光标不再排队**（用户 2026-11-16 报三处）：
  - **翻页只滚视图、不动光标**：`PageUp` / `PageDown` 到顶之后光标还留在原处，下一次
    方向键的 `ENSURE-CARET-VISIBLE` 把视图整个拽回光标 —— 看上去就是「翻到顶了，再按
    一下上又回到底部」（反过来一样），以及「翻到顶了光标没在最上面」。新的
    `DOCUMENT-SURFACE-PAGE` 让**视图和光标一起**翻一页（页高 = 窗格高 − 上下各一行，
    不再写死 480）：翻到顶时光标也在顶上；光标本来在视口外就先夹回边缘；翻不动时把
    光标送到文档头 / 尾（Emacs 的 beginning/end-of-buffer）。`Home` / `End` 同一处病，
    一并改成「光标到文档头 / 尾」（`DOCUMENT-SURFACE-GOTO-POSITION`）。
  - **翻页不停跟底**：聊天对话区跟底时下一片流式会把视图拽回底部。新增
    `DOCUMENT-SURFACE-VIEW-SCROLLED`（滚轮/翻页/滚到顶底都通知），对话区据此停跟底。
  - **流式刷新让路只看「有没有人在动」，不看焦点在哪块窗格**：
    `DOCUMENT-SURFACE-CARET-MOVED` 的默认方法给**任何** surface 记时刻，
    `CHAT-LIVE-REFRESH-INTERVAL-FOR-FOCUS` 只读 busy-p。以前只有输入框/对话区算
    「人在动」，在**编辑区**按方向键时流式刷新仍是 60ms 一次整段重排（20~30ms/次），
    按键排在重排后面，手停下队列还在走 —— 就是「思考的时候光标移动卡顿、之后还滑行」。
  - 门禁：`check-main-surface` 124→128（翻页带光标、到顶在 0、到顶后方向键不拽走视图），
    `check-chat-surface` +2（编辑区移光标也让路、对话区翻页停跟底）；两个审计各自
    0 失败（全量门禁见提交信息）。

- **编辑区的 Esc 不再退出 eikonal；编辑面板里 Esc 开/收聊天面板**（用户 2026-11-16 报
  「Esc 连按三次退出」）：
  - 病根：line view 的 session 只读，`%FOCUS-TARGET-EDITOR-TABLE` 落回只读窗口那张
    `document-surface-table`，而它的 `Esc` 是 `com-document-surface-quit`（`frame-exit`），
    本来是给**独立**只读文档窗口（`document-editor` / `document-window`）关窗用的。
    于是编辑区里 `Esc` → 回 line view → 再 `Esc` 就把整个编辑器关掉，且不问存盘。
  - 新的三级各归各位：聊天输入框 `Esc` 开/收编辑面板；**编辑面板 `Esc` 开/收聊天面板**
    （`main-document-surface-table` 的 `Esc` 从 `return-main-surface` 改成
    `toggle-chat-panel`，两种键形都绑 —— 只绑 `:escape` 时合成 `#\Escape` 会继承到关窗）；
    line view `Esc` 回可编辑 surface。没有任何一级在换视图之后还留着「下一步是关窗口」。
  - 进 line view 的正路仍是 `C-c C-r` / `C-x C-v`（两处提示同步改成
    「C-c C-r 回 line view（Esc 开/收聊天面板）」）。
  - 新增 `main-line-view-table`（继承 `document-surface-table`，只覆盖 `Esc`）：
    `Esc` 走 `main-line-view-resume-editing` 回到可编辑 surface；只读文档窗口仍按 `Esc`
    关窗。`return-main-document-surface` 的 frame 表改指这张表，提示改成
    「已回到 line view（Esc / C-x C-v 切回 surface）」。
  - 门禁：`check-main-surface` 121→124（编辑面板 / line view 的 frame 表与焦点表 `Esc`
    都不再是 `com-document-surface-quit`），`check-keybindings` +4（`main-document-surface-table`
    与 `main-line-view-table` 各查静态键位 + 真键盘 `:ESCAPE`）。`chat.md` /
    `mode-system.md` / `status.md` / `command-layer.md` 同步。

- **文档对账（2026-11-16）**：`status.md` 的最近门禁/能力矩阵（空行、列表/水平线/块缩进、
  smart-case、CJK 避头点、surface 粘贴对象）、`soft-wrap.md` 的 CJK 禁则、`typesetting.md`
  的块/空行口径、`mode-system.md` 的 `C-y` 描述、F1 基线与 API 361、文档索引与审计索引
  全部对齐当前实现；`check-doc-facts` 新增“status 的最近门禁与 `gate-report-full.sexp`
  对账”，防止日期/参数/143 计数再次漂移。

- **surface / session 粘贴保留对象与富文本**（2026-11-16 全量审查 §2.5）：
  - `SESSION-EDIT` 新增 `:INSERT-NODES`：整段节点（含行内对象）一次插进去，可选
    `:ANNOTATIONS` 把片段注解按插入起点搬过去。
  - 两个 surface yank 命令改走 `YANK-FRAGMENT-INTO-SESSION`：buffer backend 用
    `INSERT-FRAGMENT`（对象 + decoration），tree backend 用 `:INSERT-NODES`，
    结构不接受时回退纯文本。公式/富文本不再只粘出纯文本。
  - `check-kill-ring` 78→83（session 粘贴公式/富文本）。

- **CJK 避头点 / 避尾点**（2026-11-16 全量审查 §3.6）：
  - `%BREAKPOINT-AT` 不让收尾标点（`。、，！？；：）」』` 等）出现在行首，也不让
    起始标点（`（「『` 等）出现在行尾；断行仍只有这一处规则。
  - `check-soft-wrap` 43→46（句号/左括号的断点断言）。

- **搜索大小写统一：smart-case**（2026-11-16 全量审查 §3.5）：
  - isearch、`M-r`、`M-q` 共用一条规则：query 全小写不分大小写，含大写才区分；
    `M-q` 用 `CREATE-SCANNER :CASE-INSENSITIVE-MODE`，替换也按同一规则。
  - `check-isearch` 23→29（isearch/M-r/M-q 的大小写往返）。

- **Markdown 块排版（列表 / 水平线 / 缩进 / 代码抬头）**（2026-11-16 全量审查 §2.7）：
  - 列表项渲染 marker（`- ` / `1. ` / `[ ] ` / `[x] `），嵌套按 `:INDENT` 叠加；
  - `---` 水平线有高度并在 `paint-block-frame` 里画一条线；
  - 块缩进改成**横向**也生效：引用文字不再压住左侧强调条，代码卡正文从卡内起排；
  - 代码块前留白 22px，给 18px 语言抬头让位，首行代码不再被抬头带盖住；
  - `check-typesetting-blocks` 32→36（marker/引用 x/代码抬头/rule 几何）。

- **排版：空行占一行**（2026-11-16 全量审查 §1.4）：
  - `%PARAGRAPHS` 不再丢掉空段；`TYPESET-DOCUMENT` / 块内排版为空行生成一条
    字体高度的空行盒。`a\n\nb` 现在是 3 行（外加末尾空行），空行上的光标落在
    空行而不是上一行行尾；空文档也占一行。
  - 聊天摊平投影（节点带 `:MESSAGE`）仍按消息间距排版，不额外画空行；源码
    text / Markdown 保留空行。
  - `check-typeset-surface` 新增 4 项空行回归（31→35）；`check-soft-wrap` /
    `layout-perf` 的行数期望跟着文本模型改成含末尾空行；`heading` 12 张像素
    基线按空行重建。
  - Verified: `check-typeset-surface` 35/0、`check-soft-wrap` 43/0、
    `check-layout-perf` 23/0、`check-chat-presentation` 51/0、
    `check-chat-surface` 122/0、`check-visual-baseline` 31/0；`make test-fast` 全过。

- **全量审查修复**（`eikonal-review-2026-11-16-full.md`）：
  - 聊天：恢复 `C-c C-e` / 状态行 `↓` / `M-x chat-scroll-to-bottom` 调用的
    `CHAT-SCROLL-TRANSCRIPT-TO-BOTTOM`（T8c 删旧窗格时被删、调用点没删）；补
    `COM-CHAT-TRANSCRIPT-IGNORE`（对话区未绑定字符原来执行一个不存在的函数）；
    回合跑着时目标/计划命令真的拒绝（`%COMMAND-AGENT` 的 `or` 先短路、还会丢第二值）；
    焦点进对话区取消目标输入并恢复草稿；输入框草稿按会话存取，切会话不再把 A 的
    半句话带进 B；模型提问/审批卡片写回**提问的会话**，不再写进用户后切到的那条。
  - 编辑/文件：`.md`/`.eikon` 顶层块边界插入纯文本（粘贴）登记源码插入，保存不再
    静默丢；表格单元格重建保留其他格的 `\|` 转义与粗体/代码/链接标记；tree 文档上
    `C-x C-r` 重读的是这份文档、`C-M-W` 不再关掉上一个缓冲区；Lisp 模式的包名/
    defun 扫描遇到未闭合 form 只停不抛，未闭合 `.lisp` 打开不再打断 font-lock。
  - 搜索：surface 上的 `M-r` 从光标处开始；`M-q` 在 tree session 上走 session 替换，
    不再作用到错的缓冲区。
  - 审计：`check-chat-surface` 119→122、`check-chat-input` 74→77、
    `check-chat-harness` 65→68、`check-chat-questions` 47→48、
    `check-isearch` 21→23、`check-lisp-mode` 55→57、`check-main-surface` 116→121、
    `check-markdown-surface` 24→27。
  - 新增文件：`code/document/tree-insert-protocol.lisp`、
    `code/gui/clim-esa/chat/chat-input-drafts.lisp`、
    `code/gui/clim-esa/isearch-session-replace.lisp`、
    `code/gui/clim-esa/isearch-regexp-session.lisp`（都从触到文件大小棘轮的文件拆出）。
  - eikonal.markdown：表格单元格改用 `TREE-INLINE-MARKDOWN` + 转义 `|` 重建；新插入
    的顶层文本节点不再被 `:APPEND` 重复写一遍。
  - 主题：`DEFFACE` 条件子句改为「第一个匹配」（暗色子句不再被末尾 `(t ...)` 覆盖）；
    `M-x list-themes` 认得 `<name>.lisp`；主题文件改过再 `load-theme` 会重读。
  - 启动：`run.lisp` 不再抢先调 `PACKAGE-STARTUP`，自动加载/锁检查回到 init-file
    之后的 `RUN-PACKAGE-STARTUP`；`config.lisp` 里的 auto-load 设置对本次启动生效。
  - 对话清单：删除确认从 `:INITIAL "no"` 改为 `:DEFAULT "no"`（敲 y 不再得到 "noy"）。
  - Verified: `./dev/check-all.sh --full` 143/143（01:04:45–01:09:07，262s，0 失败
    0 重试）；`make test-fast` 2.4s；`eikonal.markdown` `make test` 5 个文件全过；
    `check-style` 477 文件 0 问题；深色/对比色 table 像素基线按 defface 首匹配重建。

- **第二轮审查修复**（`eikonal-review-2026-11-15-round2.md`）：
  - 目标输入：`M-x goal` 从编辑器/`*Chats*` 调时，命令事务开在别的 document 上，
    输入框改写会报「事务不能跨 document 嵌套」。`CHAT-INPUT-CLEAR` / `SET-TEXT`
    现在在外层事务属于另一块 document 时先挂起；frame 的 `:intent` / 草稿槽改为
    改写成功后再写，失败不会留下「intent=:GOAL、正文还是聊天草稿」的半截状态。
    `check-chat-input` 增加两条跨 document 回归。
  - `revert-buffer` 先读临时缓冲区再整表替换后，光标（document position）不会自动
    夹紧；重读更短的文件会让第一次重画/编辑越界。`%REPLACE-BUFFER-FROM-SOURCE`
    末尾把 point 移回 0:0（与旧 ERASE 行为一致），`check-editor-tools` 增回归。
  - 归档正在跑的会话现在在命令层报迷你缓冲消息，不再让普通 `ERROR` 穿过命令循环；
    `SWITCH-CHAT-SESSION` 先判断当前回合是否在跑，再决定取消归档，避免「归档条目
    消失、面板没切」；`check-chat-list` 增回归。
  - autosave 快照升到 v3，多写一行 `file-write-time`（快照时缓冲区记的原文件写盘
    时间）；文本恢复用它当外部改动基准，补上「打开后、拍快照前」的外部改动窗口。
    v1/v2 仍可读。
  - 聊天加载按 `(id, 锚点)` 去重，扁平文件迁移进工作区后不会再被工作区扫描重复
    登记；`check-chat-store` 增回归。
  - `chats-render` 的擦除/插入包进一个 document 事务，失败不会留下空清单。
  - 门禁：成功 `--full` 另存稳定的 `dev/gate-report-full.sexp`；`check-doc-facts`
    优先用它，`--changed` / `--only` 不再覆盖 full 报告、把下一次 `--full` 的结构
    阶段弄红。
- **`C-x l` / `M-x list-chats` 打不开清单**（用户 2026-11-15 报「list-chats 不可用」）：
  命令循环会给当前缓冲区（聊天输入框）开一条 document 事务，而重画清单要编辑
  `*Chats*` 这块**另一个** document，`insert` 于是报「事务不能跨 document 嵌套」，
  命令中止，只剩编辑区被放出来。`CHATS-RENDER` 现在先挂起外层事务（在清单里按 `g`
  刷新时外层事务本来就是清单自己，照旧并进去）。空范围也补了一行说明（「这个工作区
  还没有对话：n 新建」），不再只剩表头——清掉 `chats/` 目录之后那一屏看着像坏掉。
  `check-chat-list` 增加真实按键回归与空范围提示两项（31 → 33 项），不再只直接调
  `chats-show`。顺带修掉焦点解析里的两条噪声：主 frame 被问 document-editor 的
  覆盖表、模式没有命令表时拿 NIL 去查表。
- **对话清单 `*Chats*`（对话窗口管理）**：`C-x l` / `M-x list-chats` 现在开一个真列表
  缓冲区（原来只是迷你缓冲补全，且只看当前工作区）：一行一条对话，带工作区、最后活动、
  标题、条数、状态（`●` 当前 / `⟳` 跑着 / `A` 归档 / `D` 废纸篓）。键：`RET` 打开、
  `n` 新建、`r` 重命名、`a` 归档、`d` 软删除（确认后进废纸篓）、`u` 恢复、`TAB` 切范围
  （本工作区 / 全部 / 归档）、`g` 刷新、`q` 退出。数据层给会话加了
  `title` / `created-at` / `last-active-at` / `folder`（落盘往返，旧记录用消息时间兜底），
  归档/软删除只改 `:FOLDER` 不动文件、并释放后端；`chat-session-list` 按文件夹与工作区
  过滤。面板底部 info 行补上当前对话标题。新审计 `check-chat-list` 28 项；门禁 143 个。
- **发出后整块收起，回合结束自动放回来**（用户 2026-11-15 复报「输入框并没有完全
  收起来，结束之后也没有恢复完全」）：收起的高度改成三档 —— 展开三行；有目标 / 待办 /
  计划时一行（任务条）；什么都没有就 **0**（卡片整块消失，对话区补上那几行）。
  回合结束由排队命令 `COM-CHAT-COMPOSER-RESTORE` 把三行输入框放回来并聚焦（焦点原本
  在编辑区时不抢）；有草稿时收起仍留一行，草稿不会被藏进零行的窗格。
  审计 `check-chat-composer-bar` 31 → 36 项（整块消失、回合结束自动恢复、点条展开）。
- **输入完就收起，原位显示任务条**（用户 2026-11-15 要「我输入完成之后输入框就收起；
  如果有目标等任务，就在原位置显示任务条，格式参考 dsh web」）。发出消息后输入卡片从
  三行收成一行：有目标 / 计划 / 待办时那一行换成任务条（靶心 + 阶段标签 + 目标正文
  单行省略 + `待办 1/2` + `计划`，右侧暂停/恢复、编辑、清除四个图标动作，措辞与动作集
  照 dsh web 的 `GoalBar` / `TodoPanel`）；没有任务就是一行输入框，焦点留在输入框。
  点条上非按钮处或 `C-M-R` 展回三行并聚焦。任务条占位时输入窗格高度为 0（否则动作
  按钮点不到、字会打进看不见的窗格），焦点交给对话区。
  实现：新文件 `chat/chat-task-bar.lisp`（模型/排版/绘制/命中/动作）+
  `CHAT-COMPOSER` 的两档高度与 `CHAT-COMPOSER-RELAYOUT`（外层 `CLIPPING-SLOT-PANE`
  不往下 `ALLOCATE`，所以只重排聊天这一列）+ 与 AI 顶栏共用的
  `CHAT-BACKEND-STATUS-CACHED`（一秒最多问后端一次，绘制只读缓存）。
  新审计 `check-chat-composer-bar` 31 项（收起/展开高度、任务条三条分支、动作命中区、
  点暂停真的执行、有草稿时让位、无任务时单行输入、像素上有墨）。
- **短消息的用户气泡显示不出时间**：用户报「我输入的测试下面的时间戳没有显示」。
  用户消息右下角的 `HH:MM` 按小号字画，却拿正文默认字号去量「放不放得下」——两个字
  的消息量出来的宽度永远不小于气泡内宽，绘制层于是整条跳过；比 `HH:MM` 还短的消息
  （一个字母）本来也放不下。现在量与画共用同一套小号字（宽度按 `(文字样式 . 字符串)`
  缓存），气泡内宽至少抬到时间宽度：不够就**向左长**、右沿不动（右对齐的版面不用重排）。
  审计：`check-chat-presentation` 47 → 51 项（「测试」和「a」的气泡都容得下时间、
  padding 带里真的有墨点）。

- **目标 / 计划模式 / 待办（Emacs 风格入口）**：顶栏用 minor-mode 式短标签显示
  「计划」「目标」「待办 1/3」，不占输入框上面的空间；目标正文与整张待办表用命令看。
  入口是 M-x 命令与 `C-c a` 前缀键（`goal` / `goal-status` / `goal-pause` /
  `goal-resume` / `goal-clear` / `plan-mode` / `todos`），输入框只发模型消息，没有
  `/goal` 这类斜杠命令。数据走 `CHAT-BACKEND-STATUS` 的 `:goal` / `:plan` / `:todos`，
  写操作走 `CHAT-BACKEND-GOAL-COMMAND` / `CHAT-BACKEND-SET-PLAN-MODE`；标准档从
  harness 的 goal 服务、plan-mode 控制器与 todos 投影读。新审计 `check-chat-goal`
  （28 项：M-x 名字、C-c a 键位、顶栏标签、缺省拒绝）。
- **公式输入方向键**：`eikonal.api` 新增 `INLINE-OBJECT-MOVE`（`:internal`，
  导出面 360 → 361，分层表 14 → 15，签名基线重写）。光标在公式节点上时，
  左/右/上/下按已排版子盒中心移动到最近的内容子式：左右换项，上下换分子/分母、
  底/指数、矩阵行；没有同方向内容时退出公式，文档光标接管。`.eikon` 的公式输入
  因此可以用普通方向键走子式，`Tab`/`Shift-Tab` 仍只走空槽。
  审计：`check-api-surface` 34。
- **绝对值竖线**：`|x|` 解析成 `(fence :bar x)`，`|a+b|` 内部保留完整加法。
  `check-formula-input` 当前 167。
- **text/upright 文本模板**：`text`/`upright` 生成空文本叶，后续字符和空格直接
  进入文本；模板调色板新增 Text 类别。`check-formula-input` 当前 165。
- **Unicode 上下标**：`x²`/`x₁` 直接成 `(sup x 2)`/`(sub x 1)`。
  `check-formula-input` 当前 162。
- **撇号 prime**：`x'`/`x′` 解析成 `(sup x prime)`，双撇号叠加。
  `check-formula-input` 当前 159。
- **隐式乘法**：`2x`、`2(x+1)`、`a(b+c)` 解析成 `(* ...)`，不需要显式 `*`。
  `check-formula-input` 当前 156。
- **直接 Unicode 数学输入**：`α`/`∞` 等符号按 TeXmacs 符号表映射，`≤`/`≥`/
  `≠`/`→` 直接成关系；`∑`/`∏`/`∫`/`∬`/`∭`/`∮` 直接成 BIG 模板；`×`/`·`/`÷`
  直接当乘除。`check-formula-input` 当前 153。
- **模板调色板**：`C-c C-}` 按类别（Fraction/Root/Matrix/Accent/Function/
  Limit/Binary function）列出模板，选中即插入。`check-formula-input` 当前 142。
- **图形符号菜单**：`C-c C-|` 按当前前缀弹出 CLIM 候选菜单，直接选符号插入；
  与 `C-c C-\` 的循环补全并存。`check-formula-input` 当前 141。
- **符号补全候选可见**：`C-c C-\` 的消息现在列出最多 6 个候选；模板前缀等待
  改成预计算的 proper-prefix 哈希，不再每键扫描整张符号表。`check-formula-input`
  仍是 140。
- **函数模板**：`sin`/`cos`/`log`/`ln`/`exp` 等 22 个 TeX 函数名、`lim`/`max`
  等带上下限函数、`div`/`mod` 二元函数一完成就变成模板，后续字符进参数；模板菜单
  同步列出。名字冲突时先等待更长名字（`sin`→`sinh`、`inf`→`infty`），无法更长时
  把剩余字符送进第一格（`sinx`→`(sin x)`）。`check-formula-input` 当前 140。
- **块内公式可撤销**：块/表格子里的公式不换节点，但 object-edit 会进入当前
  document 事务，session undo/redo 能恢复表达式并保持公式对象身份。
  `check-eikon-mode` 当前 75 项。
- **装饰模板**：`cancelx`、`boxedx`、`overbracex`、`underbracex` 生成对应
  装饰结构，调色板新增 Decoration 类别。`check-formula-input` 当前 247。
- **真实 surface 选区刷新**：在主窗格里选中公式两个叶后强制重画，验证主题底色
  高亮路径不报错。`check-eikon-surface` 17 -> 19 项。
- **3x3 矩阵模板**：`matrix3`/`pmatrix3`/`bmatrix3`/`vmatrix3`/`cases3`
  生成三行三列结构。`check-formula-input` 当前 244。
- **带符号 Unicode 下标**：`x₋₁`、`x₊₂` 解析成 `(sub x -1)`/`(sub x 2)`。
  `check-formula-input` 当前 242。
- **带符号 Unicode 上标**：`x⁻¹`、`x⁺²` 解析成 `(sup x -1)`/`(sup x 2)`。
  `check-formula-input` 当前 240。
- **Unicode 下标字母**：`xₙ`、`xᵢ` 解析成 `(sub x n)`/`(sub x i)`。
  `check-formula-input` 当前 238。
- **Unicode 上标字母**：`xⁿ`、`xⁱ` 解析成 `(sup x n)`/`(sup x i)`。
  `check-formula-input` 当前 236。
- **度数输入**：`90°`、`x°` 解析成 `(sup ... degree)`。
  `check-formula-input` 当前 234。
- **公式剪贴板跨 view**：copy/cut 同时写入全局剪贴板，另一个 view 可直接 paste。
  `check-formula-input` 当前 232。
- **limits 之间互跳**：下限里 `^` 去上限，上限里 `_` 回下限。
  `check-formula-input` 当前 231。
- **大运算符 limits 快捷键**：`sum`/`prod`/`int` 模板的 body 槽里按 `_`/`^`
  直接跳到下限/上限槽，再键入内容。`check-formula-input` 当前 229。
- **带次数根模板**：`root` 生成 `(sqrt (empty) (empty))`，`rootx` 进被开方数，
  Tab 到次数槽。`check-formula-input` 当前 226。
- **词二元运算**：`a mod b`、`a div b` 解析成 `(mod a b)`/`(div a b)`。
  `check-formula-input` 当前 224。
- **Unicode 定界符**：`⟨x⟩`/`⌊x⌋`/`⌈x⌉` 直接成 angle/floor/ceil fence。
  `check-formula-input` 当前 222。
- **双竖线范数**：`||x||` 直接成 `(fence :double-bar x)`，`||a+b||` 内部保留
  完整表达式。`check-formula-input` 当前 219。
- **角括号/范数模板**：`anglex`/`normx` 直接成 angle/double-bar fence。
  `check-formula-input` 当前 217。
- **下/上取整模板**：`floorx`/`ceilx` 直接成 floor/ceil fence。
  `check-formula-input` 当前 215。
- **科学计数输入**：`1e3`、`1.5e-3`、`2e2x` 直接按浮点 token 解析。
  `check-formula-input` 当前 212。
- **小数输入**：`3.14`、`3.14x`、`1.5+2.5` 按浮点 token 解析。
  `check-formula-input` 当前 209。
- **输入时自动列候选**：两字符前缀时，消息区自动列最多 6 个符号或模板候选
  （`sq` -> sqrt），不用先按补全键。`check-formula-input` 当前 206。
- **选区高亮**：选区改用主题 region 底色填充，并画在公式字形下面，不再只是
  蓝框；没有主题时用浅蓝回退。`check-formula-input` 仍是 203。
- **多段不连续选区**：`C-c C-+` 把当前选区加入附加列表，之后可再选另一段；
  copy/cut/键入替换按合并后的路径处理。`check-formula-input` 当前 203。
- **三次/四次根**：`∛x`/`∜x` 直接成 `(sqrt x 3)`/`(sqrt x 4)`。
  `check-formula-input` 当前 199。
- **直接根号 √**：`√` 插入 sqrt 模板，`√x` 解析成 `(sqrt x)`。
  `check-formula-input` 当前 196。
- **Unicode 运算符补齐**：`a−b`、`a∗b`、`a∕b` 直接按减/乘/除解析。
  `check-formula-input` 当前 194。
- **选中父节点**：`C-c C-A` 选中当前父节点下的全部内容格，根上就是整条公式。
  `check-formula-input` 当前 191。
- **连续退格 undo 合并**：同一文本叶里的连续退格只记一条 undo，一次撤销恢复
  整段删除。`check-formula-input` 当前 187。
- **跨父叶选区**：两个内容叶端点按叶序取范围，可以跨父节点（如分子里的 b 到
  分母里的 c）；compound 端点仍取兄弟切片。`check-formula-input` 当前 185。
- **阶乘**：`5!`、`(n+1)!` 解析成 `(factorial ...)` 并排版成后缀 `!`。
  `check-formula-input` 当前 183。
- **一元负号**：`-x` 解析成 `(- x)`，`-x^2`/`-a/b` 按 TeX 优先级取负；
  二元减法不变。`check-formula-input` 当前 180。
- **花括号分组**：`{a+b}^2`、`2{a+b}` 只分组不画括号。`check-formula-input`
  当前 176。
- **关系输入扩展**：直接键入 `∈`/`≈`/`⊆` 等 Unicode 关系，或写 `a in b`、
  `a subset b` 等词关系。`check-formula-input` 当前 174。
- **提交失败回滚**：公式提交前排版失败时还原本次 undo/redo 记录并清半途状态，
  不留下空撤销步。`check-formula-input` 当前 170。
- **公式输入错误恢复**：非法键入/退格/结构命令出错时清掉 draft、键入串、文本 run
  和选区，公式保持原值并给出消息。`check-formula-input` 当前 130。
- **文本叶连续输入 undo 合并**：同一文本叶里的连续插入只记第一条 undo，一次
  撤销撤掉整段输入。`check-formula-input` 当前 125。
- **公式结构选区**：`C-c C-@` 在内容格设锚点，焦点移到另一个内容格形成范围；
  copy/cut 作用于范围（多格成 `(LIST ...)`），选区按 source box 画框；键入/退格/
  粘贴替换整个范围（第一格取值，其余清空）。端点可以是任意非根子式，范围取共同
  父下的兄弟切片。`check-formula-input` 当前 123。
- **公式符号菜单与点击定位**：`formula-insert-symbol`（`C-c C-'`）用 minibuffer
  补全列表选符号名；点击 `(TEXT "...")` 文本叶按像素落点设置字符 offset。
  `check-formula-input` 当前 105 项。
- **公式结构剪贴板**：`C-c C-a/x/v` 对当前公式子式做 copy/cut/paste；剪贴板按
  view 独立，cut 把格子清成空槽以保持父形式 arity，paste 替换当前格。
  `check-formula-input` 当前 99 项。
- **公式文本叶字符光标**：`(TEXT "...")` 的公式编辑状态多一个 `offset`；左右在
  叶内按字符走，键入在光标处插入，退格删前一个字符（删空变回空槽），结构光标按
  box 宽度画在字符位置；undo/redo 后 offset 归零。
- **公式模板菜单**：`formula-insert-template`（`C-c C-;`）用 minibuffer 补全列表
  选模板，插到当前公式焦点并进入第一个空槽。
- **live 会话式连续写（LV1，2026-11-14）**：`lisp-eval` / `eval-batch` /
  `lisp-compile` / `lisp-load-*` 首次审批多一个「本会话内允许」；之后同一对话不再
  逐次询问，授权按 agent 绑定，关会话、`M-x live-write-revoke` 或重启即失效。
  `eval-batch` 一次批准跑 1–20 个 form，逐条返回 form/status/printed/condition/
  restarts；eval log 每条增加 `:approval`（`:session` / `:ask`）。部署闸与
  `runtime-dev` 档位不变，harness 审批词表与 execution pipeline 未改；平台工具
  33 → 34。审计：`check-approval-bridge` 29、`check-platform-write` 31、
  `check-eval-log` 10。
- **恢复演练**：`restore-drill.sh` 的离屏冒烟改为直接跑 `check-caret-repaint`，
  不再被无 `.git` 副本上的结构段 trailer 检查挡住；实测 **184s / 0 卡点**，`--workspace`
  162 核心 + 6 宿主全过（2026-11-14）。
- **门禁**：`markdown-surface` 在 `--jobs 8` 下偶发 X11 protocol error（2026-11-14），
  加入 `serial_audit` 排干后单独跑；`check-main-surface` 增加真实 frame 的
  close-buffer Cancel/Discard 接线（103 项）。
- **关闭确认**：`C-M-W` 在没有当前缓冲区时只提示，不再把 NIL 交给 `close-buffer`；
  `close-buffer` 的 `:confirm` 由 `C-M-W` 打开；包/帮助/菜单的程序化关闭
  默认不弹窗（修 ebib UI 审计在提交条目后被 Save/Discard/Cancel 挂住）。
  `close-buffer` 加 `:confirm` 关键字（API surface 13 → 14，签名基线重写）；`C-M-W`在缓冲区有未保存修改时问
  Save / Discard / Cancel；Cancel 不动缓冲区。`SAVE-BUFFER-FILE` 正常保存路径现在
  返回路径（之前返回 `MINI:DISPLAY-MESSAGE` 的值），确认逻辑才能区分「存了」和
  「没存」。审计 `check-buffer-switch` §6 覆盖。
- **树文档自动保存**：`.md` / `.eikon` 的 tree session 也每 30 秒拍快照；快照头 v2
  带 `format`，`MODE-SERIALIZE-DOCUMENT` 保住 raw span/对象。恢复写
  `autosave/recovered/` sidecar 后按正常 tree 路径打开，原文件不动；text 快照仍恢复
  为 `[autosave]` 缓冲区。`DISABLE-FRAME :AROUND` 在关窗前再拍一次。
  `check-main-surface` §9 覆盖（115 项）；独立 `document-editor` tree frame 也由主 frame
  的定时器扫描自动保存，关窗前再拍一次。
- **变异刷新（2026-11-14）**：种子 29 → 33（关闭确认/树快照/sidecar/format/v1 兼容/save 返回值），
  修复 4 颗漂移种子；新增独立 document-editor 帧扫描/关窗快照 2 颗、Close buffer 空当前缓冲区 1 颗；`./dev/mutation-check.sh` → **36/36 变红、0 跑不起来**。
- **nightly `--record`**：没有调度器的机器上，把当天已经通过的 `--full`
  `gate-report` 归档到 `dev/reports/<date>.sexp`，不重跑；报告计数按去重后的
  审计名算（`document-bypass` 会同时出现在两个组里）。
- **旧 `.eik` 后缀退役（2026-11-14）**：`eikonal.eikon` 只再注册 `.eikon`；
  删除 `document-format` 的 `:legacy` 标志、`document-format-legacy-p`、
  只读 legacy 打开/另存提示与相关审计。旧 `.eik` 文件按普通纯文本打开，不再解析为
  document；要保留对象结构，改名为 `.eikon` 后打开。页面 codec 与 v1/v2 版本兼容
  不变；`eikonal.api` 导出 361 → 360（stable 121 / experimental 82 / internal 157），
  签名基线重写。
- **门禁 core 加速**：`./dev/check-all.sh --core` 用 `dev/audits/core-safe.txt`
  白名单让 120/140 个审计从 `_eikonal-fasl/eikonal.core` 启动，跳过每次的
  Quicklisp + workspace 扫描；core 缺失/stale 时打印 `CORE-OFF` 回退源码。
  白名单由 `dev/probe-core-safe.py` 逐审计对拍生成。warm、`--jobs 8`：
  源码 227–234s → `--core` **170–173s**（0 失败）。另加 `--fast`：跳过
  `dev/audits/slow-edge.txt` 的 11 个慢/边缘审计，保留 129/140，约 **131s**；
  `--full` 仍跑 140。默认仍走源码。
- **门禁提速**：`dev/bootstrap.lisp` 拆成幂等入口 + `bootstrap-body.lisp`；分组
  runner 第一次加载后，组内审计再 load 只做 no-op。`check-lisp-mode` 加入
  `editor-core` 组；`eval.lisp` / `eval-commands.lisp` 拆成 eval-child /
  eval-results / eval-repl，过文件大小与 ignore-errors 棘轮。`editor-core` 16 个
  审计实测 1m50s（热 fasl，0 失败）。
- **宿主 Lisp 模式（LM1）**：核心自带 `eikonal.lisp-mode`（`code/lisp-mode/`，
  `eikonal.editor` 依赖），不是可安装包。`.lisp` / `.asd` / `.cl` / `.lsp` 自动选入；
  `IN-PACKAGE` 跟踪（扫描时 `*read-eval* nil`）、`mode-evaluate`、`mode-defun-bounds`、`mode-symbol-at-point`
  （`M-.`/`M-?`/`C-h` 默认取光标下符号）；`C-M-x` / `M-:` /
  `C-x C-e` / `C-c C-e`（region，含文档末尾选区）走 `eval-string`，`C-c C-m`
  `COMPILE` defun（失败时高亮 form），`C-c C-k` `LOAD` 当前文件（有未保存修改时询问 save/取消），结果进分屏 `*Lisp*`；`M-x lisp-repl` 是最小迷你缓冲
  REPL（`incomplete-form` 可续行，`M-p`/`M-n` 翻历史，`M-x lisp-repl-last`
  重跑最近 form，`C-c C-g` 清输入尾巴，buffer REPL 的 form 也进历史，`lisp-show-repl-history`
  列出历史、`lisp-search-repl-history` 过滤、`lisp-run-repl-history` 按索引重跑、`lisp-insert-repl-history` 插入输入，
  REPL 历史持久化到 `_eikonal-fasl/lisp-repl-history.sexp`（带 `:version 1`，损坏时移到 `.corrupt`，REPL 启动时提示，`lisp-history-status` 可查、`lisp-remove-corrupt-history`
  可删备份，
  roundtrip/版本/损坏审计））；`M-x lisp-repl-buffer` 提供 `*Lisp REPL*` buffer 输入
  （`C-c C-j` 求值输入尾巴并把 `;; =>` 结果内联追加）；注释/字符串/关键字 font-lock 在进模式/变更时整缓冲区重扫（非增量算法），
  `C-c C-f` 手动刷新；`M-x lisp-show-last-result` 分节展开完整结果（含 batch）、`M-x lisp-show-last-error`
  展开上次错误和 backtrace。
- **运行时 API 15**：`buffer-character-offset` / `mode-symbol-at-point` 进
  stable（LM1 的 L1 面）；导出 361（121 / 82 / 158），签名基线重写。
- **运行时 API 14**：`eval-form` / `eval-string` / `eval-batch` / `eval-result-plist` /
  `eval-result-summary` / `buffer-package` / `mode-evaluate` / `mode-defun-bounds` /
  `image-status` / `image-status-plist` 进 stable，结果类型与访问器进 internal；
  导出面 359（119 / 82 / 158），签名基线重写；九个包仍要求 API 13。
- **agent eval / core**：新 `eval` 工具默认在 fresh child SBCL 里跑（`core` /
  `workspace` profile，不审批），`lisp-eval` 仍是 live + 部署闸 + 审批；`run-test` /
  `run-audit` 结构化返回；`run-test` 省略 suite 时自动发现（未给 package 时
  扫描全部包）；`eval` 工具接受
  `package` 参数；`dev/make-core.lisp` dump 的 core 把启动从约 80s 降到
  2.5s，child eval 约 1.6s、run-test 约 1.1s、run-audit 约 5.1s；`image-status`
  用 core metadata + source hash 报 `:stale`，child eval / run-test / run-audit 也用它
  拒绝 stale core。
- 聊天落盘按**工作区**分层：`chats/` 从平铺改成 `chats/<slug-hash>/<会话 id>.lisp`，
  每个工作区（锚点目录）的对话落在自己的目录里，旁边一份 `workspace.sexp` 记锚点与
  `:CURRENT`（上次在看哪条）。目录名是可读 slug + 路径 FNV-1a 32 位哈希，同名但不同
  路径不撞车；没有锚点的会话落在 `chats/scratch/`。旧的两代布局仍能读：扁平
  `chats/<id>.lisp` 读一条就 rename 进对应工作区，更早的 `chats.lisp` 由下一次保存按
  工作区写开。布局与读写拆成 `code/chat/workspace.lisp` / `store.lisp` 两份。
- 一个工作区可以攒一串对话，`C-x l`（M-x `Switch to another chat in this workspace`，
  实现在 `code/gui/clim-esa/chat/chat-switch.lisp`）列出并切回任意一条；清单按创建
  时间排、标出当前那条，输入编号或前缀（TAB 补全）。切换只换显示与 `:CURRENT`，不重写
  会话正文、不删旧对话；当前那条还在跑回合时切不动。
- 聊天代码块按**围栏**合并连续代码行（`MARKDOWN-CODE-TREE-NODES`）：之前三行代码
  会变成三张各一行的代码卡，卡间距看起来就是「空行」；现在一个围栏一张卡。两段
  内容相同但分属不同围栏的代码仍各成一张卡（按 `:BLOCK-START` 分组）。
- 修启动/切主题时的 `theme-refresh-view:22` 报错：它调用了一个已不存在的
  `INVALIDATE-DOCUMENT-SURFACE-LAYOUT`，导致主题换了但窗格布局缓存没丢，代码块会
  按旧 face 的版面只画出第一行。改用 `DOCUMENT-SURFACE-INVALIDATE-LAYOUT`。
- 回合结束改为**整段重放**聊天面板，并丢掉转录 document 缓存：流式期间被拆开的
  代码围栏（代码卡里两行之间多出一截空白）在收尾时按最终 Markdown 重新分块。
  整段重放后还会直画整块窗格，清掉「代码块只画第一行、下面全空白」的裁剪残影。
  另加 M-x `Refresh the chat panel (full)` 入口（同样丢缓存重建）。
- 代码块行高按字体的 0.78 收窄（等宽字体的 ascent 把整行撑满，同字号下比正文松）；
  正文行高不动。像素基线 `code-*` 已重建。
- `Shift-C-Backspace` / `Shift-M-Backspace` 在输入框和编辑区恢复删整行：CLIM 手势
  匹配不再把 Backspace 的 Shift 位清掉；单独 `Shift-Backspace` 仍然退格。
- 输入框底下（统计行上方）不再露一像素残线：`CHAT-INPUT-PANE` 也打开
  `WHOLE-LINES-P`；光标行由 `ENSURE-CARET-VISIBLE` 把 descent 一起滚进视口，
  不会被整行裁掉。
- 聊天对话区：往上移光标立刻停跟底，流式刷新不再把滚动条拉回末尾；对话区/输入框移
  光标都会让流式刷新在 0.4 秒内降到 4 帧/秒，方向键不再排在整段重排后面。
- 排版度量缓存（`*CLIM-RUN-CACHE*` / `*CLIM-CHAR-WIDTH-CACHE*`）改为
  `:synchronized t`：多个文档窗口的 display 线程会同时读写它们，SBCL 会报
  `Unsafe concurrent operations on hash-table`（`check-document-window` 抓到过；
  以前误判成去重表，去重表的锁保留）。

- 链接打开：`*link-opened-hook*` 在「外部打开器成功」与「复制到 kill ring」两条
  出口都触发（以前只有复制分支），失败不触发；`link-system.md` 写清 link 历史
  （每窗 URL）与 `M-,`（源码位置栈）的边界。

- 修复编辑区/聊天输入框的光标：撤销后回到插入点（事务记 `caret-before`/`after`）；
  IME/多行输入按扁平偏移落点不再折回上一行；`DOCUMENT-SURFACE-SET-CARET` 写入前
  规范化位置，非法 `(node, offset)` 不再躺进 view state。
- 删除聊天输入框里未绑键的 `COM-CHAT-INPUT-*` 编辑命令与 `chat-input-position-for-flat`
  平行映射；输入框与编辑区共用 `text-editing-table`，汉字/IME 也走
  `COM-DOCUMENT-EDITOR-INSERT`。`check-chat-input` 65 项改测真实共享命令。
- stable 宏 `DEFINE-MODE` 增加可选 `:DOCUMENTATION`（模式对象新增 `MODE-DOCUMENTATION`
  槽；向后兼容，不改变既有定义行为）。签名基线重写，`+api-surface-version+` 10。

- `eikonal.api` 第三批收缩（C1b）：22 个只被运行时 API 清单断言、没有同级包在用的
  历史出口移进不导出的 `:private`，对应断言删掉；`document-fragment` / `document-undo`
  的审计用法改 `eikonal.document:`。导出面 354 → 332（109 stable / 82 experimental /
  141 internal），private 138 → 160；`+api-surface-version+` 9。

- markdown / smex 两个包从 `(:use #:eikonal.api)` 改成显式 `:import-from`；审计因此
  看见 17 个此前被裸引用掩盖的共用面（3 个 experimental、14 个 internal），按规则
  升进 `:stable`。导出总数不变（354），分层变成 stable 109 / experimental 82 /
  internal 163；`+api-surface-version+` 8。规则见
  [documentation/api-stability.md](documentation/api-stability.md) §2/§5。

- `eikonal.api` 继续收缩（C1b）：23 个只被运行时 API 清单断言、没有任何同级包在用的
  历史出口移进不导出的 `:private`，`check-package-runtime` 的对应断言一并删掉；
  导出面 377 → 354（92 stable / 85 experimental / 177 internal）。`kill-ring-origin-description`
  的审计改用 `eikonal.base:`。规则与数字见
  [documentation/api-stability.md](documentation/api-stability.md) §2/§5。

- `eikonal.api` 的 `:internal` 面开始真删（C1a）：没有同级包 / 文档 / 门禁断言在用的
  115 个历史出口移进不导出的 `:private` 层，导出面 492 → 377（92 stable / 85
  experimental / 200 internal）。符号仍在镜像里、仍从 home 包导出；`api-stability`
  对它们返回 `:PRIVATE`，`eikonal.api:name` 这种单冒号读法不再成立。规则与数字见
  [documentation/api-stability.md](documentation/api-stability.md) §2/§5。

- 修复：比视口高的表格在聊天转录（`whole-lines`）里整块空白、空间够了才出现。
  整张表在 layout 里是一行（block-box），旧判据要求整行放得下；现在含块盒的行
  按相交绘制、超出部分交给介质裁剪。回归见 `check-block-frame` 的两条
  「比视口高的表格」检查。
- 聊天输入框在命令事务内重画时，版面缓存只看 `document-revision`，而 revision 要到
  命令返回、事务提交才前进：英文逐字输入新字不显示，退格后旧字符留在光标处。document
  新增 `document-edit-epoch`（每次记录编辑即前进），typeset 与 surface 的版面缓存都把它
  并进键。回归见 `check-chat-input` 的两条「命令事务内插字/退格」检查。

> 只记里程碑与用户可见变化；逐条调试记录在 git 历史与
> [历史进度日志](documentation/history/2026-11-history-logs.tar.gz)。
> 当前能力与缺口见 [documentation/status.md](documentation/status.md)。

## 2026-11-10 — 0.4.1：CL1 移除 Cluffer

0.4.1 发布说明见 [documentation/archive/2026-11-archive-releases-0.3-0.4.tar.gz](documentation/archive/2026-11-archive-releases-0.3-0.4.tar.gz)。

- `eikonal.clim`：Edward input editor 从 Cluffer 换成树内
  `eikonal.clim.line-buffer`（`toolkits/clim/system/line-buffer.lisp`）；缓冲区是行的
  向量、行是 gap buffer，游标 sticky、slide、行号与 editing-stream 的
  `UPDATE` create/modify/skip 时间戳协议都保留。`cluffer-clim.lisp` 删除，
  `eikonal.clim.core/streams` 不再依赖 `eikonal.cluffer`。
- eikonal：dired 6 处与 rich-text 2 处 `eikonal.clim:accept` 换成
  `read-minibuffer-line`（CLIM ACCEPT 在本树迷你缓冲上本来不可用）；mode /
  minor-mode 的两个 presentation `accept` 方法删除，M-x 参数仍由
  `read-command-arguments` 直接读。
- 同级 `../cluffer` checkout 删除；status / MIGRATION / COMPATIBILITY / NOTICE
  改为「Cluffer 已完全移除」；`dev/tools/probe-render.lisp` 改用
  `eikonal.text.editing:insert-item`。
- 版本：核心（含内置主题与 `eikonal.typesetting`）为 `0.4.1`（tag `v0.4.1`）；
  九个同级包仍为 `0.4.0`；运行时 API 仍 13。
- 证据：`./dev/check-all.sh --full` → 127/127 `CHECK-ALL-OK`（2026-11-10 16:11，exit 0）；
  `./dev/check-package-repos.sh` exit 0；`eikonal.clim/test` 2089 checks，
  2088 pass，唯一失败仍是已知的 `TEXT-SELECTION.SMOKE`。

## 2026-11-10 — 0.4.0：DS1 P4 收口、死代码清理与子仓同步

0.4.0 发布说明见 [documentation/archive/2026-11-archive-releases-0.3-0.4.tar.gz](documentation/archive/2026-11-archive-releases-0.3-0.4.tar.gz)。

- 代码：删除 P4 遗留的 buffer 编辑路径（`%apply-buffer-editor-op`、
  `%check-buffer-op-against-objects`、`%plain-buffer-resolve-replace-text` 等 6 个函数）、
  `text-editing` 的句/段谓词与 `map-range` / `delete-range`、未接线的
  `document-cursor-region`、P1 的 `%check-text-lines`；拆掉 `seal-undo-group`
  空实现与 `insert-nodes-at-cursor` 的忽略关键字 `:record`；
  `make-empty-standard-buffer` 收成 `make-empty-text-buffer` 的兼容别名。
- API：`insert-nodes-at-cursor` 的 lambda list 去掉 `&key record`（全仓无调用方
  使用）；导出总数 491 不变，签名基线重写（`2F6D2ED77D7AAB9D`）。
- 审计：5 个审计里指向已删 `buffer-document-undo-stack` 的死分支删除；
  `check-text-buffer` 去掉假的 Cluffer 对照组；`check-storage-boundary` 去掉空转的
  base 白名单与 standard-buffer 检查；T7 的措辞改回「raw item 写」。
- 文档：README / NOTICE / MIGRATION / architecture / roadmap / document-contract /
  document-model / status / tasks 对齐 DS1 P4（Cluffer、standard-buffer、
  document-adapter、stealth-mixin 已删除）；text-editing README 标注后端已换。
- API：`eikonal.api` 增补 `:internal` 的 `document-line-column-position`
  （markdown 的 (行,列) → document position 换算；替代 P4 随 adapter 删掉的
  `buffer-document-position`）。导出 491 → 492，分层版本 4 → 5，签名基线
  `590520947CA12271`。
- 子仓同步：markdown 改用它；math / image / link / pdf 的测试不再引用已删的
  `eikonal.cluffer` 行/项 API，改走 `eikonal.document` 节点协议。
- 第二批死代码（与本轮重构无关、早已零引用）：删除 chat 旧渲染 helper 与常量
  （`chat-fold-item-summary`、`chat-wrap-lines`、`chat-live-reasoning-tail`、
  `chat-draw-category-icon-record`、`chat-draw-question-choice` 等）、
  `overlay-top` / `overlay-active-p`、`current-view`、`define-unit-specializations`、
  `%document-surface-text-width`、`%table-cell-node`、`%line-node-range-p`、
  `%builtin-package-p`、`package-menu-show-line`、`document-editor-current-source`、
  `buffer-chat-session`、`action-space-p`、`chat-format-seconds`、`tool-result-of`。
  保留 `register-legacy-constructor`（文档化的扩展钩子）与 esclados 的
  `simple-command-loop`（上游框架 API）。
- 证据：`./dev/check-all.sh --full` → 127/127；`EIKONAL_RUN=0 ./run.sh` 构建绿。

## 2026-11-07 — 定位改为个人工作室；eikonal.api 共享面从 200 收到 92

- 定位：[architecture.md](documentation/architecture.md) §1.0/§1.4 明确 eikonal 是
  作者的个人工作室，不是对外平台；撤回「平台 / L3 / 第三方生态」目标。README、
  status、documentation 索引同步；[2026-11-platform-roadmap.md](documentation/archive/2026-11-archive-batch5.tar.gz)
  降级为工作台排序参考，P3 的第三方生态 / API 冻结取消。
- API：`:stable` 重新定义为「被两个以上同级包共用、`extending.md` 写到，或零引用的定义/自省入口」；
  200 → 92，108 个单包私有符号降为 `:internal`（仍导出，不承诺）。导出总数仍 493，
  运行时 API 仍 13，九个包不改。
- 审计：`check-api-surface` 允许九个包引用单包私有的 `:internal`，新增「没有两个包
  共用一个 `:internal` 符号」；`extending.md` 仍只引用 `:stable`。签名基线重写
  （493 / A4ACB1077128F465），`+api-surface-version+` 升到 2。

## 2026-11-08 — markdown 边界收口：eikonal.base / editor.base 引用清零

- `eikonal.markdown` 的 `eikonal.base:` / `eikonal.editor.base:` 引用全部改用
  `eikonal.api:`；`mode-word-boundary-kind` 与 `open-document-session` 补进
  `eikonal.api` 的 `:internal`（都是 markdown 单包私有）。导出 495 / stable 92 /
  experimental 85 / internal 318，`+api-surface-version+` 4，签名基线
  `6BE0A3129FF9AE80`。
- markdown 测试不再覆盖 `asdf` source registry，直接复用 `dev/bootstrap.lisp` 的
  精确注册，避免 `.mutation-worktree` / `dist/` 遮蔽当前 checkout。
- `check-package-api-boundary` 97/97 通过；`make packages` 全绿。

## 2026-11-06 — W3 切片 2b：Cut 2 收口（5 条 restart）

- 坏页面：`.eikon`/tree 文档解析失败挂 `:open-source`，以纯文本只读打开源码；
  `open-path` 只在没有恢复项时退出。
- 包加载：ASDF 加载失败挂 `:skip`，包标 `:failed`、启动继续。
- 自动保存：损坏快照挂 `:discard`，删掉这一份继续读；启动计数不再被坏快照打断。
- `check-restarts` 扩到 17 项（5 条 restart 全部有恢复测试）；`--full` 126 个审计，13m37s。

## 2026-11-06 — W3 切片 2a：恢复选择器与两条 restart（Cut 2）

- 失败点上的 restart 现在真的可恢复：人机交互时迷你缓冲列出 `:recoveries`，
  选中就 `invoke-restart`，命令从失败点继续；agent 先拿 `:recoveries`，再带
  `:recovery` 重调同一个命令（`editor-call-command` 工具也加了 `recovery` 参数）。
- 只读：`document-operation-not-allowed` 的只读拒绝挂 `:allow-once`；mode 能力
  拒绝仍无恢复项（那是能力边界）。
- 保存冲突：盘上文件更新时不再在命令体里读 yes/no，改 `FILE-SAVE-CONFLICT` +
  `:overwrite` / `:save-as` / `:cancel`。
- 新审计 `check-restarts`（10 项）；`--full` 126 个审计。
- API：`platform-call-command` 增加可选 `:recovery`（向后兼容），`api-surface.sexp`
  基线已重写（导出面签名 63E05DA24A9B1495 / 493）。

## 2026-11-06 — W3 切片 1：命令结果协议（Cut 2）

- 命令边界产出 `COMMAND-OUTCOME`：`:status` / `:value` / `:code` / `:message` /
  `:recoveries` / `:undo-group`；键盘、M-x/脚本、agent 走同一条
  `execute-frame-command`，结果是多出来的一份数据。
- `platform-call-command` 成功返回 `:status`/`:value`（旧字段不变），命令体失败改抛
  `COMMAND-FAILED`，条件里带完整 outcome；拒绝类错误保持 fail-closed 原样。
- esclados 的命令 `:around` 不再吞命令返回值（`multiple-value-prog1`）。
- 新审计 `check-command-outcome`（13 项）；`--full` 125 个审计。

## 2026-11-06 — W2：树 surface 出口（IME / 搜索）

- 树文档 IME 补测：组合串只画不进 document；提交字符走 tree session，段落/代码块/
  表格单元格只重写被碰 span，撤销逐字节回原文；line view（同一棵树的只读 session）
  丢弃提交。
- 树文档搜索修好：`document-surface-position-from-flat` 改按路径递归走块，
  `document-surface-flat-position` 按路径累加同块前面的兄弟；`C-s` 在代码块/表格里
  的命中不再落到别的顶层节点。`check-document-surface` 108 → 125 项。

## 2026-11-06 — 窗口位置收进 config.lisp

- 窗口位置不再单占状态目录的 `window-position.lisp`，改为 `~/.eikonal.d/config.lisp`
  里一行 `;;; eikonal-window-position: (:x … :y …)`。读/写都只认这一行，文件其余内容
  逐字不动；只在退出时写一次（config 是用户手写文件，不在拖动时反复重写）。
- 老版本 `window-position.lisp` 仍会读入，成功写进 config.lisp 后删除；升级后第一次
  启动仍回到原位置。
- `check-window-position` 改为在临时 config.lisp 上验：用户内容保留、重复行归一、
  权限位不丢、坏行读 NIL、无变化不写、老文件迁移后删除（19 项）。

## 2026-11-06 — 统一 document 收口（UD1）、词边界（WB1）、门禁按改动选审计

- UD1 Stage 0–5 收口：`document-position` = 路径 + 偏移；`.md` 默认树文档 + raw span
  最小重写（未编辑区域逐字节保留）；聊天代码/表格是 block 节点；代码块与表格单元格
  可编辑、可撤销。细节与数字见 [status.md](documentation/status.md) §1/§2。
- WB1 核心收口：`next-word-boundary` 统一 C-左/右、C-S-左/右、`M-@`、`M-d`/`M-BS`；
  `:code` / `:path` / `:cell` provider、mode provider 与 `:subword`。
- 行内代码 chip 的 12 张像素基线按圆角/内缩重建，`--full` 回到全绿。
- 门禁：`dev/check-all.sh --changed`（`manifest.sexp` 选审计、未映射回落 `--full`）
  与 `dev/gate-report.sexp`；审计契约要求 manifest 覆盖每个门禁审计。

## 2026-11-05 — 删旧 span 结构命令（UD1 Stage 5 收口）

- 删除 `eikonal.markdown/structure.lisp`（74 个定义：旧缓冲区的粗体/斜体/标题/列表/
  引用/围栏/链接/表格结构命令）与两个结构测试；`.md` 已默认走树文档，这些命令不再可达。
- 包清单 `eikonal-package.sexp` 命令表同步：只留 preview / normalize / view-rendered /
  toggle-task；描述改成「源保真树、块内编辑与渲染」。
- `check-markdown-table-edges` 改用解析层 `markdown-table-cell-ranges-in-line`。
- `base-index` 复核后保留（typesetting 起点下标参数）。
- markdown 包测试 5 个文件全绿。

## 2026-11-05 — 树文档另存（UD1 Stage 4.4/5）

- `document-surface-write-file` 支持树文档：`C-x C-w` 调 `tree-document-save`，按目标
  后缀选格式，原文件不动（以前只有 buffer 能另存）。
- `check-markdown-file` 7 → **9 项**：树文档另存写到新路径、原文件不动。
- 任务文档 4.6 标 🟡 并列出 Stage 5 剩余项（旧 span 结构命令、`base-index`）。

## 2026-11-05 — 新插入块里的编辑也能保存（UD1 Stage 4.4）

- 插入记录的文本不再固定：序列化时找到带 `:INSERTED-AT` 标记的块，比较当前子节点
  文本和建块时的 `:PLAIN` 指纹，改过就用 `TREE-BLOCK-STANDALONE-MARKDOWN` 重新生成
  插入文本（代码块补回围栏、保留语言），未改则用原骨架文本。
- `check-markdown-surface` 21 → **22 项**：插入代码块、在里面打字，序列化里有
  ```` ```
hi ````；连续撤销后字节回原文。

## 2026-11-05 — 文档中间插入新块（UD1 Stage 4.4 结构命令）

- `markdown-tree-insert-block`：在指定顶层下标前插入骨架块（标题/代码/引用/列表），
  源码文本记在 `INSERTIONS` 里，序列化时按位置插进原文（和重写/删除区间一起合并）。
- 插入节点带 `:INSERTED-AT` 标记，`markdown-tree-live-insertions` 只保留还有节点带着
  标记的记录：撤销删掉节点后，插入自动失效；重做会重新生效。
- “序列化前的空表短路”也把插入/删除算进去（只有插入时不能再直接回原文）。
- 树 session 命令 `C-c C-h/e/q/l` 在光标行后插入标题/代码/引用/列表（事务、可撤销）。
- `check-markdown-rewrite` 37 → **39 项**；`check-markdown-surface` 18 → **21 项**。
- 限制：新插入块里的后续编辑暂时不写回（节点没有源码区间）。

## 2026-11-05 — 删掉旧摊平表格路径（UD1 Stage 3.6 收口）

- `markdown-nodes.lisp` 删除摊平表格渲染：`markdown-table-row-nodes`、
  `markdown-cell-text`、`markdown-stamp-nodes` 与 `markdown-block-nodes` 的 `:table`
  分支（聊天/预览都用树里的 :TABLE 块）。
- `check-chat-markdown` 的表格断言改成树断言（行/单元格块 + 文本）；
  `check-chat-document` 断言表格是消息块里的 :TABLE 块。
- markdown 包 7 个测试文件、`check-chat-markdown` 56、`check-chat-document` 75 全绿。

## 2026-11-05 — 聊天表格改成块节点（UD1 Stage 3.3 收口）

- `chat-markdown-block-nodes` 对 `:table` 也走树（行/单元格块），单元格文字带
  `:block-kind`/`:block-id`/`:table-header`，聊天分组仍能按块 id 找到表格。
- 表格外框/表头底色交给通用块框：`*paint-block-frames*` 可以是 kind 列表，
  surface 新增 `document-surface-block-frame-kinds`；聊天只放行 `:table`，代码卡仍自己画。
- `table-*` 6 张像素基线按块表格重建（圆角外框 + 表头底色 + 列对齐；不再画列间竖线）。
- 审计：`check-chat-presentation` 47、`check-chat-surface` 117、`check-markdown-preview` 12
  全绿；`visual-baseline` 的 table 场景重新对齐（heading/emphasis 12 张仍是别窗口 chip）。

## 2026-11-05 — 复制代码块命令（UD1 Stage 4.2 收口）

- 新文件 `code/gui/clim-esa/document-block-actions.lisp`：`C-c C-b`
  （`com-document-editor-copy-code-block`）把光标所在代码块整块文字放进 kill ring
  （含行间换行），不在代码块里不动环。
- 与格式无关，只认 :BLOCK + block-kind :CODE；放在 DOCUMENT-EDITOR 之后加载。
- `check-markdown-surface` 16 → **18 项**：复制整块文字、非代码块不动 kill ring。

## 2026-11-05 — Tab / Shift-Tab 换格（UD1 Stage 4.3 收口）

- 新文件 `code/gui/clim-esa/document-surface-table-navigation.lisp`：Tab 走下一个单元格
  （行尾换下一行行首），Shift-Tab 回上一个；只认 document 的 :table-row/:table-cell
  块节点，与具体格式无关。绑在 document-editor 命令表。
- 命令在 `DOCUMENT-EDITOR` 命令表与 frame 类定义之后加载（asd 顺序），否则表还没建。
- `check-markdown-surface` 13 → **16 项**：Tab 同行走格、行尾换行、Shift-Tab 回上一行。

## 2026-11-05 — 树 session 的表格结构命令（UD1 Stage 4.3 UI）

- `.md` 树 session 里新增五条 document-editor 命令：`C-c C-i` 插行、`C-c C-k` 删行、
  `C-c C-j` 插列、`C-c C-m` 删列、`C-c C-a` 循环对齐；光标在哪个单元格就作用于哪张表。
- 每条命令在事务里执行、事务记在当前 session 名下（撤销可撤），完成后把光标放回表格
  块起点并刷新 surface。
- `check-markdown-surface` 8 → **13 项**：插行后三行、删行后两行、插列后三列、删列后
  两列、循环对齐写成 `:---:`。

## 2026-11-05 — 树 session 的任务复选框命令（UD1 Stage 4.2/4.3 UI）

- `.md` 现在是树文档，缓冲区的 `markdown-toggle-task` 不可达；新增
  `com-markdown-tree-toggle-task` 绑在 document-editor 的 `C-c C-t`，按光标所在
  列表项切 `[ ]`/`[x]`，事务记在当前 session 名下（撤销可撤）。
- `tree-block-rebuilt-raw` 的列表项区分任务与普通 bullet：任务项未勾选时写 `[ ] `，
  不再把 `[ ]` 弄丢。
- `check-markdown-surface` 6 → **8 项**：树 session 里勾选任务、撤销后逐字节回原文。

## 2026-11-05 — 树文档的命令层适配路径光标（UD1 Stage 4.4 收口）

- `document-surface-move-caret` 对块内位置（路径多于一层）改走新的
  `%document-surface-move-path-position`：按路径找左右邻居，到块边界回顶层相邻节点。
- Backspace/Delete 命令对块内光标用光标移动求邻居（不再拿顶层 index 拼扁平区间），
  修掉「代码块里按 Backspace 报跨块编辑」。
- 新审计 `check-markdown-surface` **6 项**：surface 可编辑、段落打字只改一行、Enter
  拆行、代码块打字、块内 Backspace、命令层撤销后逐字节回原文。

## 2026-11-05 — `.md` 默认以可编辑树文档打开（UD1 Stage 4.4）

- 登记 `markdown-tree` 文档格式（`md` / `markdown`）：reader 读源文本成树，writer /
  serializer 走 `markdown-tree-serialize`（未编辑逐字节回原文、编辑只重写被碰到的
  行/块），save 走 `tree-document-save` 原子落盘。
- 新审计 `check-markdown-file` **7 项**：`.md`/`.markdown` 有格式、载入成树、未编辑
  逐字节回原文、编辑后保存只改一处、保存后再载入一致、撤销后保存逐字节回原文。
- 限制：buffer 专属命令（表格结构、任务复选框、`C-c C-p` 预览）在树 session 里还
  没有对应命令；结构命令键绑定未接。

## 2026-11-05 — 跨单元格删除/替换（UD1 Stage 4.3）

- tree backend 的块内编辑新增表格分支：范围跨多个单元格时保留表格结构，起点格留
  offset 之前文字、终点格留 offset 之后文字、中间格清空（插入只接文字），只重写该表。
- 抽出 `%table-edit-cell` 做单格计算，`%tree-table-edit-span` 用行循环重建，读起来
  比嵌套 cond 清楚（最初版本把行属性当成了子节点）。
- `check-tree-editing` 27 → **29 项**：跨格删除后结构保留、只清选中文字；撤销逐字节
  回原文。

## 2026-11-05 — 随机回归加表格结构编辑（UD1 Stage 4.5）

- `check-block-edit-fuzz` 的随机操作增加**表格结构**：插/删行、插/删列、改对齐；命令
  在事务里执行并把事务记在当前 session 名下，`session-undo` 才撤得动。
- 修掉 `%rebuild-table-block` 里剩下的 `(remove :edited attrs)`（只删键留值，拼出
  `(:EDITED T T …)` 畸形 plist，fuzz 第二轮抓到）。

## 2026-11-05 — 行结构转换的数据层（UD1 Stage 4.4）

- 新增 `markdown-tree-convert-line-to-block`：把段落行（行尾断点）或块换成
  标题/引用/列表项，保留原源码区间，序列化只重建这一行（`# `/`> `/`- ` 标记）。
- 新增 `markdown-tree-convert-block-to-paragraph`：结构块换回普通段落行，去掉标记；
  标题的 `:bold`/`:heading-level` 内联属性一并清掉（否则会变成 `**加粗**`）。
- `check-markdown-rewrite` 34 → **37 项**：段落转二级标题、标题转段落、列表转引用。
- 键绑定/插入新块（文档中间插块需要源码区间插入机制）还没接。

## 2026-11-05 — 随机回归扩到跨行删除与 CRLF（UD1 Stage 4.5）

- `check-block-edit-fuzz` 91 → **109 项**：文档集加一个 CRLF 文件；新增一种随机操作
  「跨行删除」（从两个顶层 run 各取位置删中间内容），覆盖 deleted-spans 区间合并、
  软换行/整块删除与 CRLF 换行风格保持；三种性质照旧（重解析纯文本一致、撤销逐字节回
  原文、重做回到编辑后字节）。

## 2026-11-05 — 缩进代码块可编辑保存（UD1 Stage 4.4）

- `tree-code-rebuilt-raw` 对缩进代码块每行补四格缩进（空行不写尾随空格）；不再拒绝
  缩进代码块的编辑保存。
- `check-markdown-rewrite` 32 → **34 项**（缩进代码块编辑后仍保留缩进）；`check-tree-editing`
  25 → **27 项**（session 打字 + 撤销逐字节回原文）。
- Stage 5 清理：删掉未使用的 `markdown-tree-document-edited-p`（函数与导出）。

## 2026-11-05 — 跨行/跨块删除能最小重写（UD1 Stage 4.4）

- `markdown-tree-document` 新增 `deleted-spans`：`document-delete`/`-replace` 的
  `:around` 方法把被删节点的源码区间记下来（区间末端取后一个带源码区间的节点起点，
  连中间换行一起删）；序列化时和行/块重写区间**合并成一次替换**（`markdown-coalesce-edits`）。
- 撤销后记录不会误用：序列化前检查「是否还有当前节点的源码区间覆盖它」，覆盖说明内容
  已恢复，丢弃该记录；重做会重新记录。
- `%ensure-text-range` 不再拒绝整块删除：非文本节点按**节点能力**放行（markdown 有
  `:block.code` / `:block.table` 等），于是选区删穿代码块也能保存。
- `check-tree-editing` 18 → **25 项**：软换行 Backspace 并行（含撤销/重做）、段落间空行
  并段、从段落删穿代码块的撤销逐字节回原文。

## 2026-11-05 — 表格插列/删列/设对齐（UD1 Stage 4.3 数据层）

- 新增 `markdown-tree-insert-table-column`、`markdown-tree-delete-table-column`、
  `markdown-tree-set-table-align`：只换单元格节点并标 `:EDITED`；列数或对齐变化时
  另标 `:aligns-edited`，序列化重写分隔行（`---` / `:---:` / `---:`）。
- 同步逻辑把 `:aligns-edited` 也算作「改过」——纯文本没变但分隔行必须重写。
- 重建的分隔行/单元格用规范间距（`| a | b |`）；未改的表格仍保留原分隔行字节。
- `check-markdown-rewrite` 29 → **32 项**：插列、删列、设右对齐都逐字节只改表格块。

## 2026-11-05 — 树编辑随机回归（UD1 Stage 4.5）

- 新审计 `check-block-edit-fuzz` **91 项**：5 个文档、每次 3 个随机编辑（行内插入/
  删除/替换、段落与代码块拆行）后，序列化重解析的纯文本必须一致；撤销全部后序列化
  逐字节回原文；重做全部回到编辑后的字节。它抓到并修掉两个真 bug：
  - `%ensure-text-range` 用顶层下标取节点，嵌套路径的块内编辑会被误判成「编辑块」
    而被 capability 拒绝（改成按路径取 run）；
  - markdown-mode 能力集合缺 `:block.edit`，块内编辑本来会被拒（补上）。
- 随机回归里标题/引用/列表的拆行仍然跳过（语义未接）。

## 2026-11-05 — 文档末尾可以追加新行（UD1 Stage 4.4 前置）

- 末尾没有源码区间的行不再报错：同步把它登记成 `:append`，序列化时按文档原有换行
  风格（LF/CRLF）接在原文后面；末尾没有换行时先补一个。
- 只追加一行换行时不会多出两个空行（append 文本自带换行就不再补尾换行）。
- `check-tree-editing` 15 → **18 项**：末尾追加文字、追加后撤销回原文、末尾按 Enter
  只多一个空行。

## 2026-11-05 — 段落 Enter 拆行也走最小重写（UD1 Stage 4.4 前置）

- 同步逻辑不再把「没有 attrs 的换行」当行结束：那是编辑时新插入的（Enter 拆行），
  留在当前行组里，由行尾带 `:RAW`/区间的断点整体比较、整段重写。
- 文档末尾新加的行没有源码区间，序列化时**报错拒绝**而不是写丢。
- `check-tree-editing` 11 → **15 项**：段落 Enter 拆行（`hello world` → `hello\n world`）、
  拆行撤销回原文、行末打字只重写这一行、打字撤销回原文。

## 2026-11-05 — 段落/标题/引用/列表的编辑也能最小重写（UD1 Stage 4.2/4.3）

- 树节点建块时记 `:PLAIN` 纯文本指纹；序列化时只有「当前子节点文本 ≠ 指纹」的块/行
  才重建源码。于是节点编辑（含段落行、标题、引用、列表项）保存只改被碰的 span，
  未编辑文档仍逐字节回原文。
- 新增行内/块级 Markdown 重建：`tree-inline-markdown`（粗体/斜体/删除线/行内代码/链接，
  标题里不再重复加粗）与 `tree-block-rebuilt-raw`（标题/引用/列表项/代码/表格/HTML）。
- 不能重建的块（缩进代码、数学块、未知语法）被编辑时**报错拒绝保存**，不静默丢编辑。
- `check-markdown-rewrite` 23 → **29 项**：段落行、标题、引用、列表项编辑各只重写自己的
  行/块。

## 2026-11-05 — 代码块内跨行编辑（UD1 Stage 4.1）

- tree backend 的块内编辑不再只支持「同一个 run」：同一代码块里**跨行**的删除/插入
  走平面子节点表切分（prefix + 插入节点 + suffix），于是 Backspace 能并行、Enter 能
  拆行；`%tree-block-edit` 按路径是否相同、节点是否纯文字选路径。
- `%tree-block-edit-run` 里表格编辑重新标 `:EDITED`（重构时漏了，表格编辑会静默不保存）。
- `check-tree-editing` 7 → **11 项**：跨行删除把两行并起来、撤销回两行、Enter 拆行、
  拆行后光标在下一行行首。

## 2026-11-05 — Markdown 只读渲染视图（UD1 Stage 4.4 第一片）

- 新增 `M-x view-markdown-rendered` / `C-c C-v`（`com-markdown-view-rendered`）：把当前
  缓冲区解析成树，开一个 `:tree` backend 的**只读** document surface session ——
  渲染代码卡/表格框，光标/选区/命中走 path，编辑仍回缓冲区（可编辑树 session 未接）。
- 新审计 `check-markdown-rendered` **10 项**：只读 tree session、document 是树、有代码块、
  编辑被拒绝、命令已登记、块框画出非白像素、代码卡底色、表格单元格 path 光标与像素反查。

## 2026-11-05 — 树文档块内编辑走真实 session（UD1 Stage 4.1/4.2/4.3 会话层）

- `%canonical-document-position` 对**嵌套路径**只校验、不折行尾：块里 `offset == run
  长度` 是合法光标（要在行末打字），不能按扁平规则挪到下一节点。
- tree backend 的 insert/delete/replace 在同一个 run 内编辑时改走块内路径：克隆整条
  祖先链、把顶层块换回 document（表格标 `:EDITED`），返回同路径的新光标；跨 run/
  跨单元格编辑明确报错。
- 节点派生的重写单独存一张表、每次序列化重算：显式 `markdown-tree-rewrite-block` 不受
  影响，撤销把节点换回原样后旧编辑不会残留。
- 新审计 `check-tree-editing` **7 项**：代码行打字只改该行、光标位置、撤销回原文；
  表格单元格打字只改该表、撤销回原文；越界偏移被拒绝且 document 不变。

## 2026-11-05 — 表格块编辑落成最小重写（UD1 Stage 4.3 数据层）

- 新增 `markdown-tree-set-table-cell` / `markdown-tree-insert-table-row` /
  `markdown-tree-delete-table-row`：只换块里的节点并标 `:EDITED`，不直接拼源码。
- `tree-table-current-raw` 按单元格文本重建表格块源码；**分隔行原样保留**（否则
  `---` 会被重建成 `:---`，最小重写反而改字节），未编辑的表格不重写（G1 不变）。
- `check-markdown-rewrite` 17 → **23 项**：改单元格、插行、删行都逐字节只改该表格块，
  重解析能看到新内容，删表头行被拒绝。UI 命令/Tab 换格/对齐/事务撤销未做。

## 2026-11-05 — 代码块编辑落成最小重写（UD1 Stage 4.2 数据层）

- `markdown-tree-serialize` 序列化前调用 `markdown-tree-sync-edited-blocks`：把
  「子节点文本与块 `:raw` 不同」的代码块登记成最小重写（`markdown-tree-rewrite-block`），
  未编辑的块不登记、整篇仍逐字节回原文。于是树上的块编辑（整块替换后子节点变了）
  保存时只替换该块的源码区间。
- `check-markdown-rewrite` 14 → **17 项**：编辑一个代码行后序列化逐字节只改那一行、
  重新解析能看到新内容、块仍可定位。UI/session 层（可编辑树 surface、输入命令、
  语言标签/复制 action）未做。

## 2026-11-05 — 只读窗口的代码卡语言抬头（UD1 Stage 3.6）

- `block-box` 新增 `:language`（排版时从块节点 `:language` 带下来）；
  `paint-block-frame` 的代码卡在有语言时画一条抬头带 + 小写语言名。只影响用通用块框的
  只读窗口（预览），聊天自己画卡片、通用块框在聊天 surface 上关掉。
- 审计：`check-block-frame` 7 → **9 项**（块盒带语言、抬头带与正文底色不同）；
  `check-chat-presentation` 44 → **47 项**（代码卡复制内容含整块两行，以及此前两组
  块身份检查）；聊天审计渲染器显式关通用块框，与真窗同口径。

## 2026-11-05 — 块内位置的光标与点击走路径（UD1 Stage 1.5 第三片）

- `document-surface-caret-pixels` 对路径多于一层的位置改用 `layout-path-caret`（块里的
  单元格/代码行），扁平文档仍走 `layout-caret`；`document-surface-caret` 归一化时保留
  块内路径（不再按顶层下标折算）。
- `document-surface-caret-cell` 对块内位置按路径找文字盒，给出格宽/字符/样式，光标方块
  不再只能退回空格宽。
- `document-surface-position-at-pixel-position`：带块版面点击/拖动走 `layout-path-at` +
  `document-position-from-path`，扁平版面仍走 `layout-position-at` 那一套（含软换行定侧）。
- `layout-selection-rects` 在带块版面上改走 `%path-selection-rects`：按文字盒的
  `path`/偏移与 document 位置比较，跨单元格拆成多个矩形；扁平版面仍按行算。
- 新审计 `check-block-caret` **10 项**（块版面识别、光标像素与 `layout-path-caret`
  一致、像素反查回同一路径、扁平文档不误判/结果不变、块内跨单元格选区拆多个矩形、
  矩形坐标为正、扁平选区单矩形）。

## 2026-11-05 — 只读窗口里块内链接可命中（UD1 Stage 3.5 第二片）

- `%typeset-box-at` 不再只扫顶层行的盒：用 `map-box-tree`（与绘制同源）递归取
  **最内层**文字/对象盒，块节点（代码卡/表格单元格/引用）里的链接、公式也能命中。
- 链接查找按文字盒的 `:path`（块内位置）走 `document-node-at-path`；扁平文档仍按
  `node-index` 回落。
- `check-markdown-preview` 10 → **12 项**（引用块链接、表格单元格链接都能点中）。

## 2026-11-05 — 可选 :subword（WB1 Stage 3 余项）

- 新增 `mode-word-boundary-subword-p`（默认 NIL）：mode 说开才在 `:CODE` 标识符里按
  camelCase 拆——小写/数字→大写（`fooBar`）、大写缩写→大写+小写（`HTTPServer` 在
  `HTTP|Server` 处）；下划线不拆，散文/路径/单元格不受影响。
- `motion-context` 加 `:subword` 槽；`word-boundary-offset` 加 `:subword`；surface 的
  按词移动与 M-d/M-BS/M-@ 的 range 都从 mode 取同一个意见（移动与删词仍同源）。
- `check-word-motion` 94 → **101 项**（前进/后退、缩写边界、默认关、散文不变、
  下划线不拆、mode 选项）。

## 2026-11-05 — 可选分词 provider（WB1 Stage 4 核心机制）

- 新增 `mode-word-boundary-provider` 泛型：mode 返回 `(LAMBDA (TEXT OFFSET DIRECTION)
  → 新偏移 / NIL)` 的分词器；`next-word-boundary` 对 `:prose`/`:cell` 先问它，NIL、
  抛错、越界或没挪动都回落默认 Unicode 规则（不阻断编辑）。代码/路径 kind 不经过
  自然语言分词器。
- core 不带词典：中文/日文/泰文分词器按 WB1 §3.8 留在独立包，加载时实现这个方法即可。
- `check-word-motion` 88 → **94 项**（假分词器按词前进/后退、没注册逐字、provider 给
  NIL 回落、provider 抛错回落、代码 kind 不走分词器）。

## 2026-11-05 — 聊天代码块改树（UD1 Stage 3.3 第一片）

- 聊天代码块升级成**块节点**（message > code 块）：`chat-markdown-block-nodes` 对
  `:code` / `:indented-code` 调 `markdown-block-tree-nodes`，块带
  `:block-id` / `:block-kind` / `:code-language`，聊天属性（`:message` / `:role` …）
  由 `node-with-attributes` 合并（注意它在 `block` 上是**替换**属性表，源码里显式
  `append` 保留块自己的键）。
- 块标 `:COMPACT`：`%block-style` 对紧凑块不留缩进/段距（只留背景标记）。聊天里代码
  块因此和旧摊平投影位置一致 —— `visual-baseline` 的 `code-*` 六个场景逐像素 0.00%
  （第一版没标 `:COMPACT`，块内边距把行高撑开，code 基线整体位移 3–12%，回退重做）。
- 新增 `*paint-block-frames*` 动态开关：聊天窗格有背景绘制器（自己画卡片/表格框），
  `document-surface-display` 在那里把它绑成 NIL，避免通用块框与聊天框画两层；视觉基线
  渲染器（聊天场景）同口径。`chat-presentation-box-text` 递归进块盒取文字（复制按钮）。
- `check-chat-document` 71 → **75 项**（代码块是块节点/块身份+语言+`:COMPACT`/文字在
  块里/仍带 `:MESSAGE`），`check-typesetting-blocks` 30 → **32 项**（紧凑块零缩进/段距 +
  非紧凑对照）。表格仍走摊平投影。

## 2026-11-05 — 解析器块事实与单块转树（UD1 Stage 3.4 收尾 / 3.3 前置）

- 解析器块 plist 改用 `:block-first` / `:block-last` / `:block-start`（同围栏每行共享
  块起点），`:code-first` 彻底退出；`check-chat-document` 的白名单检查同步。
- 新增 `markdown-block-tree-nodes`：单个块 plist → 树节点（代码块单行也走
  `tree-code-node`，不再掉进普通段落分支），块里的文字 run 带 `:block-id` /
  `:block-kind` / `:block-first` / `:block-last`。markdown 树测试 53 → **57 项**。
- 这是 Stage 3.3「聊天投影改树」的前置；聊天仍走摊平投影。

## 2026-11-05 — 块身份属性（UD1 Stage 3.4）

- `markdown-blocks` 给同一围栏的每行算一个共享 `:block-start`（首行源码起点）；节点转换
  把 `:block-id` / `:block-kind` / `:block-first` / `:block-last` 标到文字 run 上。表格
  行去掉 `:table-row` / `:table-last`，代码行去掉 `:code-first`（解析器 plist 的
  `:code-first` 只用于算 `:block-start`）——文档属性表只剩内容事实。
- 聊天代码卡/表格分组改按 `:block-id`：两块**内容相同**的相邻代码各成一张卡，不再按
  「连续且都是代码行」合并；`check-chat-presentation` 44 → **46 项**（相邻相同代码/表格
  各成一组）。
- 聊天/预览的间距仍按 `:block-first` / `:block-last` 留白（同一份内容事实）。

## 2026-11-05 — Markdown 预览改树（UD1 Stage 3.5 第一片）

- `markdown-preview-document` 现在返回**树**（`document-parse … :markdown`），不再返回
  摊平渲染投影。预览窗口是只读、只滚动、没有光标的 document 窗口，所以不需要位置映射；
  代码卡、表格框、表头底色直接由 `paint-block-frame` 画，表格按行/单元格盒排。
- 行内样式仍由 `markdown-run-nodes` 解析（标题加粗、行内代码、链接/图片 resolver 不变），
  正文里不再有围栏/表格标记；树序列化回原文逐字节相同。
- 新审计 `check-markdown-preview` **10 项**（树类型/块种类/块盒/表格行单元/代码卡底色/
  表头底色/源码保真），接进 `--full`。编辑区（document-surface）仍画摊平投影。

## 2026-11-05 — 按路径查询版面（UD1 Stage 1.5 第二片）

- 新增 `code/typesetting/query-paths.lisp`：`map-box-tree` 按与绘制同源的规则递归盒树
  （行加自己的 Y、块/单元格按 `BOX-X`/`BLOCK-BOX-Y` 叠放），在此之上给出
  `layout-path-at`（像素 → 路径 + 偏移；只落在块内边距上时给块路径、偏移 0）与
  `layout-path-caret`（路径位置 → 光标像素 + 行 ascent/descent）。
- `check-typesetting-blocks` 25 → **30 项**：单元格文字的像素反查、两个单元格光标列
  不同、块内边距命中块路径。surface 的光标/命中/选区仍走扁平 `NODE-INDEX` —— 接线与
  3.5「编辑器只读显示代码/表格框」一起做。

## 2026-11-05 — 盒带路径（UD1 Stage 1.5 第一片）

- `text-box` / `line-box` 新增 `:path`：顶层 text-run 是 `#(i)`，块里的文字逐层追加
  （引用里 `#(0 0)`、表格单元格 `#(0 行 列 子)`）；`typeset-paragraph` 新增
  `:base-path`，`%boxes-for-nodes` 用它给每个文字盒算路径，行盒取第一个文字盒的路径。
- `check-typesetting-blocks` 19 → **25 项**（顶层/引用/两个单元格的文字盒与行盒路径）。
  光标/命中/选区仍按扁平 `NODE-INDEX` —— 切路径要连位置与选区测试一起改，单独窗口。
- **API 基线**：`typeset-paragraph` 新增关键字 `:base-path`（导出面里的签名变化），
  `api-surface.sexp` 随之更新（digest `2DE7C98ECD9A2C69`）。

## 2026-11-05 — 通用块框绘制（UD1 Stage 3.2）

- 新增 `paint-block-frame` 泛型与 `block-presentation.lisp`：代码卡（`chat-code` 底 +
  `chat-code-border` 边框）、引用条（左侧强调）、表格外框/表头底色/左侧强调条；
  frame 画在子盒下面，正文仍由 `paint-box` 递归。
- `paint-box` 的 vbox/hbox/block-box 现在按子盒自己的 X/Y 偏移画；`paint-typeset-layout`
  的 painter Y 带上行 Y —— 修掉「第二行起的块会被画回版面顶部」（块框审计抓到的）。
- 新增 `check-block-frame` 7 项离屏像素审计（代码底/外白、引用条、表格强调条/表头底色、
  表格文字在表格带内）；接进 `--full`。聊天继续用自己那份绘制，视觉不变。

## 2026-11-05 — 块的盒路径与表格单元格盒（UD1 Stage 3.1）

- `block-box` 新增 `:path`（文档里的路径：顶层 `#(i)`、嵌套 `#(i j …)`）与 `:y`
  （块内叠放；行盒仍用自己的 `LINE-BOX-Y`）。`BOX` 本身不加 `y`，避免和 `LINE-BOX`
  的同名槽冲突。
- 树里的 `:TABLE` 块（`:TABLE-ROW` → `:TABLE-CELL`）现在排出真正的单元格盒：列宽按
  内容量、单元格内折行、按 `:ALIGN` 左/中/右对齐、行盒纵向叠放；每个行/单元格盒带
  `#(表 行 列)` 路径。嵌套块（如 quote 里的 code）按 `*TYPESET-PATH*` 逐层追加。
- `check-typesetting-blocks` 7 → **19 项**；typeset/render/chat 相关子集 13/13 绿。

## 2026-11-05 — 词边界 provider 按内容类型（WB1 Stage 3）

- `next-word-boundary` 现在按 `motion-context` 的 `kind` 选 provider：`:prose`（默认
  Unicode 规则）、`:code`（整个标识符一个词，含 `- _ $ ! ? * % + = &`）、`:path`
  （`/ \ . :` 分段）、`:cell`（散文）。散文口径完全不变。
- kind 从哪来：mode 先用 `mode-word-boundary-kind` 给意见（Markdown 模式按行扫描围栏，
  内容行给 `:code`，开/闭行仍按散文），否则按光标所在顶层节点类型兜底（代码块 →
  `:code`，表格 → `:cell`）。C-左/右 与 M-d/M-BS 取同一个 kind。
- **门禁**：`check-word-motion` 75 → 88 项（代码/路径/节点兜底/mode 优先）；
  markdown 包测试 97 项含围栏 kind。

## 2026-11-05 — document 位置改成「路径 + 偏移」（UD1 Stage 1 前四步）

- `document-position` 现在由**路径**（子节点下标链）+ 偏移组成：顶层仍是 `#(index)`，
  扁平构造 `make-document-position` 不变，旧调用点行为不变（`check-document-model`
  222 项、`check-document-properties`、`check-document-transaction` 58 项全绿）。
- 新增 `make-document-position-path`、`document-position-path`、`document-position-depth`、
  `document-node-at-path`、`document-position-from-path`；`position<` 按路径字典序
  （祖先在子孙之前）。插入/删除映射按「编辑所在层」调整路径，祖先被删时折叠。
- 新增 `check-document-paths`（35 项）：构造/排序/路径节点/按层映射 + 1000 组随机
  编辑的单调性属性；已接进 `check-all.sh --full`。
- `dev/tools/make-markdown-fixtures.lisp` + `dev/fixtures/markdown/`：9 个 G1 fixture
  （表格/围栏/行内/HTML/引用式链接/CRLF/BOM/嵌套列表/混合），审计读清单做逐字节往返。
- **Markdown 未编辑文档逐字节往返**：`:markdown` 序列化在没有任何块被标记 `:edited`
  时直接返回原始源码，不再丢尾换行、不再把 CRLF 归一、不再吃 BOM；编辑过的块仍走
  `:prefer-source` 的块序列化。G1 的 14 项往返检查全绿。
- `document-position-from-path` 允许路径最后一段等于子节点数（末尾间隙，与
  `DOCUMENT-END-POSITION` 同义），删除区间的终点才能用路径写出来。
- Markdown 块现在保证带源码区间：`eikonal.markdown/tests/check-markdown-spans.lisp`
  174 项验证 `:source-start`/`:source-end` 有序、对齐行边界、切片等于块 raw、覆盖所有
  正文行，CRLF/BOM 的文件字节不混进块文本、偏移也不被它们带偏。
- 新增 `:MARKDOWN-TREE` codec（`eikonal.markdown/tree.lisp`）：同一份解析结果投影成
  `block` 节点树 —— 标题/引用/列表项（含任务）/分隔线/代码块/表格（table→row→cell）/
  未知语法 `:raw`；普通段落按 D1 仍摊平。结构块带 `:RAW` + 源码区间与 kind 属性；
  `tests/check-markdown-tree.lisp` 53 项。编辑器默认仍走 `:MARKDOWN`。
- 树的**最小重写**：`markdown-tree-rewrite-block` 只记「块路径 → 新 raw」，序列化按区间
  替换被改块 —— 前后字节、尾换行、BOM 原样保留；CRLF 文档里新 raw 的换行换成本文档
  行尾，不出现裸 LF；`tests/check-markdown-rewrite.lisp` 14 项。顺带修了 BOM 分类：
  第一行的 BOM 不再被当成正文（挡掉标题识别），块的 raw/区间从它后面算，未编辑往返
  仍逐字节相同。
- **默认 `:MARKDOWN` codec 切到源保真树**（UD1 Stage 2.4–2.6）：`document-parse` 返回
  block 节点树；`markdown-document` 降级为**渲染投影**（没有 `blocks`/`source` 槽、
  不参与序列化），预览改用它；解析块只作缓冲区缓存（`markdown-buffer-blocks`，结构
  命令靠它定位 span）；「保存前把块序列化写回缓冲区」的钩子删除 —— 保存写的就是缓冲区
  正文。`check-document-unification` 从红转 **37/37 绿**并接进 `--full`。
- **API 基线**：`document-position-index` 从 struct 访问器改成同名函数（签名不变），
  `api-surface.sexp` 的摘要随之更新；同时把工作区里另一窗口已经写进 CHANGELOG 的
  `render-text` 关键字参数一起冻结进基线。

## 2026-11-05 — 软换行边界上下方向键回位

- f079f4f 把「目标行更短时把 X 夹进最后一个字」改成了「夹到行右沿」，于是软换行只剩
  一个句号时，从上一行行尾按 ↓ 会落到句号**之后**（`check-typeset-surface` 3 项红）。
  但输入框多行 ↑/↓ 又依赖「列正好等于行尾时保留」。
- 现在分两种：X 落在行内（≤ 右沿）保留原列；X 越过右沿（上一行更长）才夹到最后一个
  字上。`check-typeset-surface` 31/31 与 `check-chat-input` 57/57 同时绿。

## 2026-11-05 — 词边界统一（WB1 MVP）

- 中文里 C-左/右 不再一次跳一整句：新增 `next-word-boundary` 协议与默认 Unicode
  provider（汉字每字一个单元、中文标点是边界；拉丁/数字/下划线、假名、谚文按 run；
  组合字符与 emoji 不拆半个 grapheme）。英文/代码行为不变。
- C-左/右、C-S-左/右、`M-@`、`M-d`/`M-BS` 现在共用同一套边界，移动与删词不会各算
  一套：新增 `com-motion-word-forward/backward`、`com-motion-word-extend`、
  `com-motion-mark-word`，编辑区、聊天输入框、聊天面板、帮助、包列表、主 surface
  解析到同一命令。
- 旧的两套词判定删掉：`%document-surface-word-char-p` 与
  `com-document-surface-forward/backward-word` 不再存在；`edit:word` 只留给 M-x 与
  库内部路径。
- **门禁**：新增 `check-word-motion` 75 项（`--full` 113 → 114）；
  `check-document-editor-window` 增加 5 项（16 → 21）。任务文档见
  [WB1](documentation/archive/2026-11-archive-batch2.tar.gz)。

## 2026-11-05 — 行内代码 chip 降高、改圆角

- 用户报 `origin/master` 的灰色底框略高，和上一行的灰框贴在一起。根因：chip 的
  `background-ink` 直接铺满文本盒的 ascent/descent（等宽字体的墨高正好顶满行高），
  直边矩形上下没有缝。
- `RENDER-TEXT` 支持 `:BACKGROUND-RADIUS` / `:BACKGROUND-INSET`；typeset 的行内代码
  （有 `:CODE`、没有 `:CODE-BLOCK`）按盒高算 chip：上下各内缩 3px、四角圆角
  `max(3, 盒高/6)`，灰底不再和上一行相接。
- `dev/repro-shot` 新增 `inline-code` 视觉场景；离屏实测 chip 高 21px、相邻行之间留
  5px，左上/左下角有圆角缺口。

## 2026-11-05 — 鼠标拖动选区

- 用户报「鼠标不能选区」。根因：`DOCUMENT-SURFACE-PANE` 只有 `pointer-button-press-event`
  （点一下落光标），没有 motion / release 处理；Shift+点击能拉选区，但按住左键拖动不会。
- 新增拖选状态（按下锚点 + 像素起点）：`pointer-motion-event` 超过 2px 才把 mark 立在
  按下位置并扩到当前鼠标位置，`pointer-button-release-event` 清掉拖动锚点但保留选区。
  普通点击（手抖 1px 内）不会留下看不见的 mark，下一次方向键不会意外扩选。
- `DOCUMENT-SURFACE-DRAG-TO` 与点击的文本分支共用像素命中、软换行定侧；不碰链接/对象，
  只负责选区。编辑区、帮助页、聊天面板和输入框（都基于 document surface）一起生效。
- **门禁**：`check-document-surface` 增加 2 项（鼠标拖动拉出 1..4 的选区、松开后拖动
  锚点清掉）；document surface 审计 106 → 108 项。

## 2026-11-05 — 编辑键：C-Backspace 删词，Shift+Backspace 删整行

- `C-Backspace` 与 `M-Backspace` 现在都走 `com-document-editor-erase-word`：删光标前的
  一个词。
- `Shift-C-Backspace` / `Shift-M-Backspace` 走新的
  `com-document-editor-kill-whole-line`：删光标所在的**整条源码行**（含行尾换行；最后
  一行没有换行就只删正文），删下来的行进 kill ring。软换行不另算行，避免只删掉一折。
- 绑定在共享的 `text-editing-table`，编辑区与聊天输入框同时生效；帮助页只读，不会改
  正文。
- **门禁**：`check-chat-input` 增加 6 项（C-BS/M-BS 都删词、两种 Shift 组合都删整行、
  中间行连换行删、kill ring、最后一行删正文且 kill ring 不含上一行换行），检查数 57。

## 2026-11-05 — 聊天输入框：上下键先走光标，历史改 C-上/C-下

- 用户报「粘贴多行内容到输入框后，上下方向键没有反应」。根因：`chat-input-table`
  把 `↑/↓` 直接绑成了翻历史；历史为空/没变化时命令什么也不做，多行正文里的光标因此
  动不了。
- `↑/↓` 改回共享的 `COM-DOCUMENT-SURFACE-UP/DOWN`，输入框里的多行/软换行都按显示行
  移动；翻历史改绑 `C-上` / `C-下`，且只在 `chat-input-table` 里覆盖 —— 编辑区
  的 `C-上`/`C-下` 仍是按段移动。
- 顺手修了竖移落到短行行尾时的**一像素偏左**：`%DOCUMENT-SURFACE-MOVE-DISPLAY-ROW`
  把目标 x 夹到 `行宽 - 1`，从长行末按 ↑ 会停到短行倒数第二个字；现在夹到行宽，
  多行输入里上下移动保持原列。
- **门禁**：`check-chat-input` 增加 5 项（`↑/↓` 绑光标、历史绑 `C-上/C-下`、编辑区
  `C-上/C-下` 仍是按段移动、多行 ↑/↓ 往返），检查数 51。

## 2026-11-05 — 帮助页页面逻辑：q/ESC 都退出；关帮助回到打开前那一页

- 用户报「C-h C-h 之后有链接无效；点链接到新页面再按 ESC 会到空白页」。根因有三处：
  总览把「本页」也挂成链接（点了不换页）；沿链接换主题又跑了一遍整窗布局；关帮助时
  `CLOSE-BUFFER` 挑 `FRAME:BUFFERS` 的第一块做替换，常常是一块空 `*scratch*`。
- **ESC 语义**：`q` / `ESC` 都是**直接关闭**帮助页，即使沿链接翻过几页；后退/前进仍走
  `l` / `r`。空白页的根因在下面「关闭返回原页」，不靠改 ESC 成后退来绕。
- **关闭返回原页**：布局状态额外记录打开帮助前编辑区那块缓冲区；关帮助时用它替换，
  不再随便取第一块。开窗时编辑区的空 `*scratch*` 也登记进 `FRAME:BUFFERS`，所以从
  「只聊天」打开帮助再关闭，也不会出现「帮助已从表里摘掉、窗格却还显示它」的半关闭态。
- **只布局一次**：沿链接换主题只重写正文；不再重复 `SET-CHAT-VISIBLE` /
  `SET-EDITOR-VISIBLE`（从「聊天 + 编辑区」打开时，第二次会把快速路径的几何状态改成
  拆树，返回时对不上）。
- **链接**：总览里 `C-h C-h` / `C-h ?` 两行是当前页，改成普通文字；源码链接先离开
  帮助布局并保证编辑区可见，源码不会开在收起的窗格里（看起来像链接无效）。帮助页
  头部和「帮助缓冲区里」那组键也同步写明 `ESC`：头部是 `q / ESC 退出`，总览里另列
  一行 `ESC 关掉这块帮助（同 q）`。
- **Shift+方向键**：`document-surface-table` 新增共享的
  `COM-DOCUMENT-SURFACE-EXTEND-SELECTION`；第一次按补选区锚点，之后左右/上下扩选，
  反向收回到空选区。编辑区、帮助页、聊天面板都继承这张表。帮助换主题时清掉上一页的
  mark/选区，旧坐标不会带到新页。
- `CLOSE-BUFFER` 先确认有替换目标再摘历史/缓冲区表：最后一块关不掉时不再把自己从表里
  摘掉；新增 `:REPLACEMENT` 指定替换缓冲区。
- **门禁**：`check-help` 增加 11 项（总览无自链接、所有总览目标可渲染、头部同时提示
  q/ESC、q/ESC 都绑定 Quit help、ESC 后窗格是活缓冲区、布局状态记返回缓冲区、换页不
  重跑布局、有历史 ESC 也直接关闭、换页清旧选区、Shift+→ 扩选、Shift+← 收回）；
  帮助审计 75 → 86 项。

## 2026-11-05 — 文档口径（目标）：`.md` / `.eikon` 是同一棵 document 树

- 统一 architecture / document-model / document-contract / roadmap / status /
  mode-system / eikon-mode / typesetting / chat / formula / extension 的表述：
  **块是一等节点、格式是 codec、mode 只决定能力/视图**；Markdown 的“源码保真”
  改称 codec 的 raw span，不再说 buffer 是第二份 truth。
- 新增 [UD1 规划](documentation/archive/2026-11-UD1-unified-document.md)：路径位置、源保真树、
  可编辑代码块/表格；代码未开工，`status.md` 的能力矩阵改为 🟡。当前 `.md` 仍是
  buffer + blocks，不能把上面的目标口径当成现状。
- **无运行时行为变化**；只动文档。

## 2026-11-05 — 聊天面板启动接回会话；长历史排版不再越界

- **启动无会话**：`buffer-switch` / `ai-status-bar` / `autosave` 各写了一个
  `(defmethod enable-frame :after ((frame eikonal)) ...)`；CLOS 里 qualifier +
  specializer 相同的 `defmethod` 是**替换**不是追加，最后加载的 autosave 把前两个
  覆盖掉，`REFRESH-CHAT-PANEL` 没跑，`FRAME-CHAT-SESSION` 一直是 NIL —— 聊天面板
  没有历史，输入也发不出去。三个动作收进 `buffer-switch` 的一个 `:after` 方法。
- **长历史排版越界**：`%WRAP-BOXES` 在 `ADD` 里丢掉纯换行文本盒时不推进
  `CURRENT-START`，后面退到最后一个断点时 `(SUBSEQ ORDERED 0 COUNT)` 会越界
  （实测 0/45 对 43 个盒）；加载旧会话时整段排版报
  `BOUNDING-INDICES-BAD-ERROR`，面板就空着。现在进循环前先摘掉这些盒，
  `FLUSH-PREFIX` 再夹一次上界。
- **门禁**：`check-chat-input` 增加「frame 启用后聊天面板已自动接上会话」；
  用真实 chats 状态启动实测 5187 条消息可加载、输入框可输入。

## 2026-11-05 — 位置语义收口：行尾/末尾各只有一处定义

- `DOCUMENT-POSITION-LINE-COLUMN` 原来把 `LINE-BREAK` 上的位置算成下一行行首，
  与 adapter / surface 的“本行行尾”定义相反；C-e 停在行尾再从 surface 回 line
  view 会把 point 写到下一行。现在 buffer 直接走 adapter 的
  `DOCUMENT-POSITION-BUFFER-LOCATION`，非规范的 `(文本节点, length)` 末尾写法在入口
  折一次。
- 整篇末尾改用 `DOCUMENT-END-POSITION`（`(node-count . 0)`），不再产出第二套写法；
  `DOCUMENT-SURFACE-CARET` 仍负责把它折成能画的位置，C-e/单节点输入行为不变。
- **门禁**：`check-document-surface` 106 项（行尾、行/列往返、非规范末尾折叠）、
  `check-main-surface` 93 项（行尾回 line view 的集成回归）；旧实现下实测红。

## 2026-11-05 — 自动保存：改过的纯文本文件缓冲区定期快照

- `EIKONAL_RUN=1` 时每 30 秒把改过的 `:text` 文件缓冲区原子写到
  `$XDG_CACHE_HOME/eikonal/autosave/`（默认 `~/.cache/eikonal/autosave/`；
  `EIKONAL_AUTOSAVE_DIR` 可覆盖，`EIKONAL_AUTOSAVE=0` 关），目录 0700、文件 0600；
  不写 `~/.eikonal.d/`，避免把草稿带进同步盘。
- `M-x recover-autosave` 把快照装成 `<名字> [autosave]` 缓冲区，文件路径仍指原文件，
  保存才写回；原文件保存成功后 `after-save-hook` 删快照。`.eik` 页面与无文件草稿
  明确不拍。见 [documentation/autosave.md](documentation/autosave.md)。
- **门禁**：`check-main-surface` §9 覆盖快照格式/读回/恢复/策略边界/保存后删除/
  `EIKONAL_AUTOSAVE=0`；定时事件必须是 CLIM 的 `TIMER-EVENT`（普通 `EVENT` 带不了
  `:sheet`，会被 `ignore-errors` 静默吞掉）。

## 2026-11-05 — 迷你缓冲的普通消息随下一个按键消失

- 用户报「minibuffer 显示的内容应该随着下一个按键更新或消失，现在显示是很久之前的
  提示」。根因：普通消息只靠 `HANDLE-REPAINT` 里的 `*MINIMUM-MESSAGE-TIME*` 超时清除，
  而命令循环的增量重画不走 `HANDLE-REPAINT`，消息会一直留到下一次
  `DISPLAY-MESSAGE`。
- `PROCESS-GESTURES-OR-COMMAND` 每收到一个新按键，先清掉上一条**非常驻**消息
  （`CLEAR-TRANSIENT-MESSAGE`），再处理这个键；命令随后写的新消息照常显示。前缀回显
  和 M-x 提示是 sticky，仍由各自的路径管理，不会被这一步误清。
- `CLEAR-TRANSIENT-MESSAGE` 走 `WINDOW-CLEAR`/空消息，旧像素一起擦掉，不会只把
  `MESSAGE-STRING` 置空、字还留在屏幕上。
- `DISPLAY-MINIBUFFER` 的文字位置不再写死 `y=30`：按窗格高度一半画、`ALIGN-Y :CENTER`。
  前一版在 32px 高的迷你缓冲里把 `C-x-` 压到偏下（用户 2026-11-05 报「C-x 位置稍微
  偏低」）；离屏像素实测墨迹中心 16.5，窗格中心 16。
- **门禁**：`check-help` 增加 2 项（普通消息先显示、下一个按键后消失）；帮助审计
  73 → 75 项。

## 2026-11-05 — 帮助页：ESC 退出，方向键移动屏幕上的光标

- 用户报「帮助页面用 ESC 也能退出，另外光标应该也可以移动」。
- `help-table` 原来继承 `fundamental-table`：方向键走的是 CLUFFER 的 point，而 T8d 之后
  帮助页显示在 document surface 上，屏幕上的光标在 session 的 view state 里 —— point
  动了，光标不动。现在继承 `document-surface-table`，方向键/翻页/Home/End/C-a/C-e
  都走 `COM-DOCUMENT-SURFACE-*`；帮助仍是只读，插入/删除键本来也用不上。
- 帮助页 `ESC` 绑到 `com-help-quit`（真键盘 `:ESCAPE` 与合成 `#\Escape` 都绑），
  覆盖 surface 继承来的「退出 surface」；`q` 照旧。页面逻辑修正后仍是 q/ESC 都直接
  关闭（见本页最上面的条目）。
- `q` / `ESC` 都按 Emacs `C-x k` 的语义**真正关掉**帮助
  缓冲区：timer 先还原布局，再 `CLOSE-BUFFER`，`*Help*` 从 `FRAME:BUFFERS` / `C-x b`
  里消失；不再只把帮助页藏在 0 宽编辑区里（用户 2026-11-05 补充要求「页面彻底关闭」）。
- `HELP-GOTO-POSITION`（TAB/S-TAB 选链接）改成移动 surface 光标并同步 CLUFFER point，
  不再只挪看不见的 point。
- **门禁**：`check-help` 增加 3 项 —— ESC 直接绑定、真键盘 ↓ 移动 view-state 光标、
  真键盘 ESC 彻底关闭帮助页（缓冲区也不在 `FRAME:BUFFERS` 里）并恢复布局；
  帮助审计 70 → 73 项。

## 2026-11-05 — 思考时聊天框光标不再卡顿（流式刷新让路 + 补拍去重）

- 用户报「在思考过程中，光标在聊天框移动卡顿」。根因是流式正文每 60ms 一次**整段
  重排**（20~30ms）和方向键/打字抢 frame 线程；更糟的是补拍定时器画完会
  `REMHASH` 掉节流状态，下一片分片立刻又排一整段，实际是背靠背两次重排。
- 输入框刚被编辑/移过光标后的 0.4 秒内，流式刷新从 60ms 降到 250ms
  （`+CHAT-LIVE-REFRESH-INPUT-BUSY-INTERVAL+` /
  `+CHAT-LIVE-REFRESH-INPUT-BUSY-WINDOW+`），光标先走；手停下来就恢复 60ms，
  实时思考不会长期变成 4 帧/秒。实时正文仍然每 50ms 被那口钟核对。
- 补拍改走 `CHAT-LIVE-REFRESH-TICK`：先记下刷新时刻再画，不再和下一片分片背靠背
  各排一次。
- **门禁**：`check-chat-surface` 增加 5 项 —— 输入框空闲/刚活动、对话区刚活动/手停
  四种刷新间隔，以及补拍后 60ms 内不会再次整段重排（`check-chat-live-reasoning` 不
  加载编辑器，策略函数留在 surface 审计里验）。

## 2026-11-05 — PageUp / PageDown 真正绑上（真键盘不再报 unbound）

- **根因**：SDL2 后端把翻页键报成 `:PAGE-UP` / `:PAGE-DOWN`（见
  `eikonal.clim/backends/sdl2/text-input.lisp`），而命令表只绑了 CLIM II 的
  `:PRIOR` / `:NEXT`，所以真按 PageUp / PageDown 会掉到
  `UNBOUND-GESTURE-SEQUENCE`。两个名字现在都绑：document surface（主编辑区经
  `document-editor` / `text-editing-table` 继承）、独立 document 窗口，以及纯文本
  面板的 `motion-table`。
- 纯文本面板的翻页按视口行数算（首尾行号之差减一，留一行重叠），不再借用 C-v
  的固定 10 行；document surface 仍走自己的像素翻页命令。
- 按键显示把两种名字都写成 `<page-up>` / `<page-down>`，`C-h` 里同一把键只列一次
  （`help-keys.lisp`），M-x 候选列也显示 `<page-up>` / `<page-down>`。
- **门禁**：`check-keybindings` 增加 13 项，用真键盘事件形状（键名、无字符）查
  `motion-table`、`document-surface-table`、`text-editing-table`、`document-editor`、
  `main-document-surface-table` 与 `document-window` 的 `:PAGE-UP` / `:PAGE-DOWN`，
  并保留 `:PRIOR` / `:NEXT` 的回归检查。

## 2026-11-05 — 验收规则调整：容器实测移出 Q1 总验收

- 本机没有容器运行时（docker/podman/nerdctl 都没装）、用户名字空间被内核拒绝
  （`unshare -r` → `/proc/self/uid_map: Operation not permitted`）、`sudo` 被
  no-new-privileges 挡住，rootless 容器同样不可行 —— 真实容器数字无法在本机取得。
- 按用户决定：`dev/bootstrap-container.sh` 的「空镜像 ≤ 30 分钟开窗」**从总验收移除**，
  脚本与 `dev/Containerfile` 保留为可选路径（换到有运行时的机器按 `dev/bootstrap.md`
  跑一次即可）。B3 的 Lisp 层冷启动是实测项（231s、卡点 0）。
- 同步改：Q1 §2 的 G2 / B1 行、§3 的注、§4 总验收、§7.3 第 5 条，
  `dev/bootstrap.md` 的判据措辞、`documentation/restore-drill.md` 的分工说明。

## 2026-11-05 — 派生缓冲区的原生写收成一处（Q1-C2 收尾）

- chat 的 4 处 Cluffer 原生写（清行 / 拼行 / 批量删）从 `chat-commands.lisp` 移到
  `code/base/derived-buffer.lisp`，以 `eikonal.base:clear-buffer-text` /
  `eikonal.base:truncate-buffer-at` 导出；chat 侧一行 raw 写都不剩。
- 白名单总数不变（5 处：standard-buffer 1 + derived-buffer 4），但从「散落」变成
  「一处、有文档、可审计」；`check-document-write-paths` 18 → 20 项，新增
  「chat-commands.lisp 里 0 处 raw 写」「派生原语只在 derived-buffer.lisp」。

## 2026-11-05 — 第三方视角的 5 个卡点收口（Q1-B7 回填）

- **`package-install` 返回已装描述符**（真 bug）：以前返回归档侧那份
  （`:INSTALLED-P NIL`、`:DIRECTORY` 指 `archive/`），与 `package-installed-p`
  自相矛盾；现在返回重扫后的那份（`packages/<名字>-<版本>/`）。`check-packages`
  加了断言（Q1-B7 卡点 5）。
- **稳定面补三个包作者天天用的入口**：`define-minor-mode`、
  `define-global-minor-mode`、`user-command-p` 从 `:INTERNAL` 升到 `:STABLE`
  （`documentation/extending.md` 推荐它们，却不符合「包只引用稳定面」规则）。
  `api-surface.sexp` 基线随 `API_SURFACE_UPDATE=1` 重写。
- **`extending.md` §1 改成稳定面写法**：不再出现 `eikonal.clim:define-command-table`
  / `eikonal.editor.base:fundamental-table` 单冒号示例；命令挂 `eikonal.api:global-table`
  （表指称），并新增「只用稳定面的自检查询」小表（`find-mode` /
  `find-mode-for-pathname` / `find-command-by-name` 两参数 / `api-stability` /
  `api-symbols`）。`define-user-command` 的 docstring 写死「省略 `:command-table`
  只登记名字/函数，不进表」（B7 卡点 1/2/3/4）。
- **门禁**：`check-api-surface` 13 → 27 项（稳定面入口、§1 代码块不许出现
  clim/editor.base、自检表在不在）；`check-command-layer` 45 → 46 项
  （省略 `:command-table` 的命令不进 M-x）。

## 2026-11-04 — 工程健康度第一批：门禁能证伪、恢复有脚本、结构类清零（Q1）

- **变异自检**：`dev/mutation-check.sh` 在 `git worktree` 副本里注入 20 个已知 bug，跑
  对应审计，要求变红；结果 20/20（报告 `dev/audits/mutation-report.md`）。第一次跑出
  19/20，唯一没红的 `kill-ring` 是审计漏了「空片段不进环」，已补断言。
- **属性测试**：`check-document-properties`（1000 条固定 seed 的 insert/delete/replace
  + undo/redo 序列，五条不变量，0.6s）与 `check-edit-fuzz`（离屏 surface 上 10k 事件
  × 3 seed，存盘/重载逐字节一致，约 12s）进默认审计集。
- **文档门禁**：`check-style.py` 的结构类计入退出码并接进 `check-all.sh`；结构类存量
  清零（6 文件 16 处）。新增 `tools/check-doc-links.py`（相对链接 + `./dev/...` 命令 +
  `make` 目标）与 `tools/check-release-facts.py`（发布十条事实，`make release-facts`，
  并进 `release-check`）；`check-doc-facts.py` 加 `--fix`。
- **冷启动与恢复**：`dev/Containerfile`、`dev/bootstrap-container.sh`（干净容器，≤30
  分钟判据）、`dev/restore-drill.sh`（干净 HOME 从零装 Quicklisp 到离屏冒烟）、
  `documentation/restore-drill.md`、`dev/versions.sexp` + `check-versions`、`dev/README.md`
  的 20 条隐性约定。
- **两条架构缝**：`documentation/soft-wrap.md`（断行机会在布局层）+ `*soft-wrap-p*` 开关
  + `check-soft-wrap` 30 项；`document-contract.md` §2.6.1 的写路径表与例外白名单，
  `check-document-write-paths` 增加运行时断言（五条写路径各一次事务）。
- **真实会话回放**（A5）：`check-chat-replay` 用 20 段真实会话（本地 fixtures、不入库）
  验 message-node 投影/折叠切项/光标反查，101 项。
- **性能/内存预算**（A6）：`check-perf-budget` 四场景有基线与上限（10MB 文本 475ms/
  +38MB、5k 消息投影 43ms/+20MB、首次排版 108ms/+54MB、增量 7ms），慢 20% 报警；
  30 分钟 soak 在 `dev/bench/soak.sh`。
- **第三方演练**（B7）：新 agent 只读 5 篇文档写出可加载的最小包（0 个核心源码文件），
  5 个卡点 —— 其中 `extending.md` 的示例引用与 `:INTERNAL` 层级冲突是文档问题，
  `package-install` 返回旧描述符是真 bug。
- **修一个真 bug**：源码树注册曾把 `dist/archive/` 里的旧包一起扫进来（`eikonal.markdown`
  被解析到 `dist/archive/markdown-0.1.0/`，聊天呈现审计因此红）；改成按目录精确注册。
- **Tier B 加难**：H8/H9/H10（多文件修 bug、跨文件重命名、按规格生成报告）与
  H11/H12（对抗性隐藏 oracle：正则子集、二进制格式解析），hard 集 12 任务 × 3 次
  **36/36** —— 五次换题型都没出区分度；EV1 以「回归套件」收口，P2 判据建议改用
  回合数/墙钟/工具错误率（详见 EV1 §1.8）。

## 2026-11-04 — 实时思考分片一到就排重画；工具行先显示命令预览

- 用户报「看思考过程仍然不是实时显示内容。正确行为应该是一直刷新显示最新一行，完成之后
  只显示第一行」。
  - 实时摘要本来就是「最后一行」，正式那条取第一行；问题是刷新只靠那口 50ms 的钟，
    长会话一次重排几十毫秒，钟被拖住时实时内容就迟迟不上屏。新增
    `CHAT-REGISTER-LIVE-UPDATED-HOOK`：分片一写进实时槽就回调，GUI 在回调里排一次
    （已合并的）重画，不再等钟。钟保留，继续负责鲸鱼和计时。
- 用户报「bash 后面是空的，隔一会之后之前填充满」：单条工具调用（结果还没回来）以前
  一律不给摘要，只剩工具名。现在从参数 JSON 里挑 `command` / `path` / `pattern` 等当
  预览；结果回来仍切成结果第一行。
- 审计：`check-chat-live-reasoning` 14 → 18（回调登记、追加、清空、摘掉）；
  `check-chat-document` 70 → 71（单条调用的 command 预览）。

## 2026-11-04 — 表格换成圆角卡：左边留白、表头圆角、左侧强调条

- 用户报「表格设计的 fancy 一点，左边也应该离边界有一点距离」。表格外框从直角矩形换成
  圆角矩形；表头底色跟着上圆角走（底边仍平直收口），左侧加一条淡色强调条；新增主题
  `:table :margin-x`（缺省 8）和 `:radius`（缺省 6），宽表左右各留 8px，窄表也不贴着
  左边。
- 审计：`check-chat-presentation` 43 → 45（表格左右离面板边至少 6px、左侧强调条出现）。

## 2026-11-04 — 表格右上角去掉「复制」按钮

- 用户要求「表格右上角就不用『复制』按钮了」。表格不再画复制按钮、也不再登记命中区；
  代码卡的复制按钮保留。
- 表头上方原本给按钮让位的 30px 收到 8px（有外框）/ 4px（纯文本），表格不再空一大块。
- 审计：`check-chat-presentation` 45 → 44（去掉「表格有复制命中区」这一项；代码卡的
  两项仍在）。

## 2026-11-04 — 代码卡左右不再贴着面板边

- 用户报「代码框左右两边离边界也应该有一点距离」。代码卡正文在 inset=12，卡片在正文外
  只靠 padding=8 往外伸，离面板左右边只剩 4px，看上去还是贴着。
- 新增主题 `:code-card :margin-x`（缺省 8）：卡片左右各让出 8px；正文、语言标签仍对齐
  在 inset 上，「复制」按钮和命中区用同一份左右沿。
- 审计：`check-chat-presentation` 42 → 43（代码卡左右离面板边至少 6px，实测 x=8..752）。

## 2026-11-04 — 总账行不再重复写用时

- 用户报「'已完成' 总账行不用写用时，因为最下面总结行写了」。`CHAT-GROUP-SUMMARY-NODE`
  去掉 ` · 用时 N 秒`；总账只报次数，用时留在面板底部状态行（整个回合那一级）。
- 审计：`check-chat-document` 的「相邻过程消息并成一行总账」改为断言不带「用时」。

## 2026-11-04 — 思考折叠行不再「等想完才一起出来」

- 用户报「思考折叠框依然没有实时刷新显示，能感觉到是思考完成之后再输出来的」。实时槽
  本身每片都在更新（`watch-live-reasoning` 有审计），问题在刷新命令：那口钟每 50ms 看到
  长度变化就排一条 `COM-CHAT-REFRESH-LIVE`，长会话一次重排几十毫秒，命令越积越多；等
  回合收尾、实时槽清空之后才轮到这些命令，屏幕上就只剩正式那条思考消息。
- `QUEUE-CHAT-LIVE-REFRESH`：和 `NOTE-CHAT-MESSAGE-LIVE` 共用
  `FRAME-CHAT-REFRESH-QUEUED` 标记，已经有一次刷新排队就不再排。一次重画会把此刻的实时
  内容全画出来，不再补一长串过期命令。
- 审计：`check-chat-surface` 101 → 103（真时钟把实时思考画上屏、并跟着最后一行刷新）。

## 2026-11-04 — 表格下面留出一档，不再贴着下一段文字

- 用户报「表格下面也应该有一点空隙，现在和下面的文字挨上了」。表格外框在下沿多画
  `padding`（主题里是 6px），但下一段文字紧贴着最后一行的行盒起排，直接压进框里。
- Markdown 投影给表格最后一行打 `:table-last`（只有表头时表头就是最后一行）；
  `chat-paragraph-style` 据此取主题 `:table :after`（缺省 12px = 6px 外框 + 6px 空隙）。
- 审计：`check-chat-presentation` 41 → 42（表尾与下一段文字的间距 ≥ 6px，实测 12）。

## 2026-11-04 — 折叠行图标与鲸鱼不再比文字高半格

- 用户报「折叠行图标都略微靠上，包括鲸鱼尾巴」。过程行图标是行内对象，
  `INLINE-OBJECT-METRICS` 把它整个放在基线上方（ASCENT = 方框、DESCENT = 0），方框顶贴
  行顶；同样字号下汉字的墨迹落得更低 —— 18px 时墨心低约 2px、26px 时约 3px，所以每个
  图标都比标题高半个字。
- `CHAT-ICON-BASELINE-DROP`：画图标时把方框再往下挪方框高的 11%（18px → 2px，26px →
  3px）。思考/搜索/鲸鱼三档与标题的墨心差 ≤ 1px。只动绘制，不动行高、命中与光标。
- 状态行的鲸鱼另算：它按窗格垂直居中，而状态文字的墨迹在窗格中下部；按窗格中心画会高
  5–7px。`+CHAT-STATUS-WHALE-DROP+` 再往下挪方框高的 28%，0.7 / 1.0 两种缩放下墨心
  对齐。
- 审计：`check-chat-presentation` 40 → 41（折叠行图标与标题的墨心差 ≤ 1px）、
  `check-chat-surface` 100 → 101（状态行鲸鱼与文字的墨心差 ≤ 1px）。

## 2026-11-04 — 软换行边界左右各多一站：句号不再被「越过」

- 用户报「句末的那个句号光标（在下一行行首）没办法移动上去，在句尾按右键无反应，再按一次
  直接越过，反过来按左键也是」。上一版只修了「下方向键不动」（13 → 14），但一个 offset
  在软换行处有**两个显示位置**：上一行行尾和下一行行首；`LAYOUT-CARET` 只会给前一个，
  所以光标在句号前没有落脚点 —— 右键 13 → 14 直接落到句号后面，左键反过来也跳过。
- `LAYOUT-CARET` 新增 `PREFER-NEXT-LINE`（并在第 5 个值报告「这是边界」）：边界默认仍画
  在上一行行尾，指定时改画下一行行首。surface 新增 `CARET-AFFINITY`（NIL / `:NEXT`）：
  - 右移：边界 @NIL → 同一 offset @`:NEXT`（行尾 → 行首，方块反白句号），再右才到句号后；
  - 左移：句号后 → 边界 @`:NEXT`，再左 → 边界 @NIL，再左才回到「到」；
  - 下移：从上一行落到边界时直接 @`:NEXT`（不再前进一个字符跳过句号）；上移同理回到
    上一行；
  - 点击落在下一行行首时按点击的那一行定侧。
- 审计：`check-typeset-surface` 23 → 31（边界选下一行的 x/y、方块反白句号、右/左各两站、
  上/下不跳过句号）；`eikonal.typesetting` 用例 103 → 111（`LAYOUT-CARET` 的第五个值
  `boundary-p` 与 `:prefer-next-line`）。

## 2026-11-04 — 软换行行尾：光标不再显示下一行的字，下方向键能走下去

- 用户报「光标在『看到』后面会显示出下一行开头的句号，同时下方向键没用了」。一行刚好
  排到「…就能看到」、句号被挤到下一行行首时，光标停在「到」后面 —— 那个位置**既是
  上一行的行尾、又是下一行的行首**，两处各错一半：
  - 方块光标的**字符格**取「OFFSET 右边那个盒」，右盒在下一行 → 行尾的方块里反白的是
    下一行开头的「。」（`DOCUMENT-SURFACE-CARET-CELL`）。现在只收**光标所在那一行**
    的盒（行由 `LAYOUT-CARET` 决定），跨行就退回一个空格宽的实心方块。
  - 下方向键按 X 定位到下一行，而下一行只有那一个句号，夹完 X 又落回同一个 offset ——
    `%DOCUMENT-SURFACE-MOVE-DISPLAY-ROW` 认为「找到了」，其实位置没变（用户看到的
    「按了不动」）。现在算出来的位置与当前位置相同时，往下再前进一个字符，落到下一行里。
- 审计：`check-typeset-surface` 19 → 23（软换行边界：最后一行只剩句号这个前提；边界上
  光标格不反白下一行的字；行内位置照旧；行尾按向下 offset 真的变大）。

## 2026-11-04 — 转录区下沿的半行不再留成一条残线

- 用户报「正文最后一行后面有一条残线」（在助手正文与状态行「101步，用时27分52秒」之间，
  偶尔出现）。就是 2026-10-26 那条：**压在窗格下沿上的半行被裁掉，只剩顶上几像素**。
  那次修的是自绘窗格的可见行筛选；T8c-3 换成 document surface 之后，绘制侧
  （`PAINT-TYPESET-LAYOUT`）只按「行顶在下沿之上」筛，跨过下沿的行照画、被窗格裁掉，
  残线于是又回来了。偶尔出现是因为跟底时最后一行离下沿还有 12px（内容高度含上下
  inset），只有滚动没到底时才会有半行压线。
- `PAINT-TYPESET-LAYOUT` 新增 `WHOLE-LINES`：跨过 `CLIP-Y1` 的行**整行不画**；
  `DOCUMENT-SURFACE-PANE` 加同名的 `WHOLE-LINES-P` 槽（默认 NIL，编辑区照旧可以在下沿
  露出半行），`CHAT-TRANSCRIPT-SURFACE-PANE` 默认打开它。
- 审计：`check-chat-presentation` 37 → 40（窗格默认打开了这条；不裁整行时裁线以下
  498 个墨点 —— 残线的来源；裁整行之后 0 个）。

## 2026-11-04 — 跑着时合并出来的工具行不再只剩一个工具名

- 用户报「在思考的时候，只有思考折叠行显示了内容，其他都是空内容」。根因：跑着时工具
  调用与结果并成一条显示消息（`CHAT-MERGE-TOOL-CALL-AND-RESULT`），而折叠行的摘要按
  惯例对 `:tool-call` 一律不给（参数是 JSON，不适合当摘要）—— 合并之后结果那一段也
  一起没了。于是思考行有摘要、每个工具行只剩一个工具名。
- 合并行现在把**结果那一段**记进 `CHAT-MESSAGE-MERGED-RESULT`，折叠摘要取它的第一条
  非空行（`read · 第一行内容`、`grep · 3:x`）；结果为空（有些工具本来就什么都不回）
  写「（无输出）」，不让这一行又只剩工具名。单条的、还没配到结果的工具调用照旧不给
  摘要（不把 JSON 参数掏出来当正文）。
- 审计：`check-chat-document` 67 → 70（合并行的摘要取结果那一行；单条调用仍然没有
  摘要；合并行 + 空结果写「（无输出）」）。

## 2026-11-04 — 总账行展开后仍能收回：抬头留着，成员行缩进在它里面

- 用户报「总账行展开之后无法再折叠了」，并要「总账行应该是一个总框包含其他折叠行」。
  根因：展开时摊平投影把总账那一行**换成**了成员行 —— 抬头没了，Tab 只能翻光标下那
  一条成员，整串没有把手可点。
- 展开现在只是**在抬头下面接成员行**：总账行留着（`:GROUP T` / `:GROUP-HEADER T`，Tab
  在整行任何位置都收回整串），成员行带 `:GROUP-MEMBER T` 并按
  `:process :member-indent`（默认 16px）缩进一档 —— 整串仍是一个框包着那些折叠行。
  翻某条成员时光标落在它自己那一行上（`CHAT-SURFACE-MESSAGE-RANGE` 跳过抬头），不会
  跳回总账行。
- 缩进是新加的段落样式键 `:indent`（`typeset-document`）：可排宽度让出这一档、行整体
  右移，光标/命中跟着走；不写就是原来的 0，别的版面不受影响。
- 审计：`check-chat-document` 64 → 67（抬头还在、抬头带 :GROUP、成员带 :GROUP-MEMBER）、
  `check-chat-presentation` 36 → 37（抬头 x=0、成员 x=16）；`eikonal.typesetting` 用例
  99 → 103（`:indent` 的位移、折行宽度与光标）。

## 2026-11-04 — 总账行下面不再空一行

- 用户报「已完成那一行和下面内容之间的空行去掉」。过程串收成总账（`已完成 · N 次
  工具调用 · N 条消息 · 用时 … 秒`）之后，下面那条正文照样吃整个**消息间距**
  （dsh 主题 `:gaps :message` = 24px），而总账行本身就是一整行字 —— 看上去就是中间
  夹了一行空白。
- 摊平投影给紧跟总账的那条消息第一行打 `:AFTER-SUMMARY`（只给它，后面的消息照旧），
  `chat-paragraph-style` 据此取**过程间距**（`:gaps :process` = 4px）；用户消息不吃
  这条，气泡前面仍让开一档。标记进 `MESSAGE-FLAT-NODES` 的缓存键，刷新时仍能复用
  节点对象。
- 审计：`check-chat-document` 62 → 64（标记只加在紧跟总账的那一条上）、
  `check-chat-presentation` 35 → 36（总账行与下一行的间距 < 8，且小于消息间距）。

## 2026-11-05 — 表格下沿的留白真的留出来了

- 用户 2026-11-04 报「表格下面和文字挨上了」，当时的修法是让 `chat-paragraph-style` 读
  `:table-last` 加一段 `:after`；但 Markdown 投影**从来没打过这个标记**（0.3.0 的提交
  说明写了"投影给最后一行打"，代码里没有），于是间距一直是 0，只是审计也没盯住。
- 现在 Markdown 投影给表格最后一行打 `:table-last`（只有表头时表头就是最后一行），
  `check-chat-presentation` 的「表格最后一行与下面文字之间留出空隙（≥ 6px）」实测 12px。
- 顺带修审计：`check-chat-status` 的「鲸鱼直接用 image 的 APNG」改成按可选后端判定 ——
  装了 OPTICL 才要求解码出动画，没装（本机）就要求按设计返回 NIL、退回向量帧。
- 全量门禁恢复：`./dev/check-all.sh --full` → `CHECK-ALL-OK`（113 个审计）。

## 2026-11-05 — 软换行：C-a / C-e / C-k 跟着**视觉行**走

- 用户的抱怨是「长段落折行之后，C-a 跳到整段开头、C-e 跳到整段末尾、C-k 一口吞掉整段」：
  排版层早就会折行，↑/↓ 也早按折行移动，但行首/行尾与 kill 这三条还按 Cluffer 源码行算。
- `typesetting` 新增 `LAYOUT-LINE-EDGE-AT`（视觉行首/行尾 → document 位置）与
  `LAYOUT-LINE-NEXT-ROW-START`；`C-a`/`C-e` 问它，没有版面才退回源码行。行首把
  `DOCUMENT-SURFACE-CARET-AFFINITY` 记成 `:NEXT`，CJK 软断点两侧共用一个位置时光标画在
  这一折的行首。
- `C-k` 从光标杀到这一折行尾；光标已在行尾时：有软换行空白就删掉它（把下一折接上来），
  CJK 断行没有空白可删就什么都不做，最后一折才连换行一起杀。命令从
  `document-editor.lisp` 拆到 `document-editor-kill.lisp`（LF1 ratchet）。
- **document 不变**：仍是一行一个节点，位置/撤销/注解语义不变；只是 surface 把「视觉行」
  映射成两个 document 位置。光标停在 `line-break` 节点上（上一行行尾）时仍按源码行老语义，
  视觉行分支只处理文本里的光标。
- 审计：`check-soft-wrap` 37 → 43（行首/行尾/下一折、关掉软换行后的回落）；
  `check-document-surface` 92 → 100（surface 上 C-a/C-e 停在第二折、C-k 只杀一折、
  行尾删空白与 CJK 断点不误删）。

## 2026-11-04 — 实时思考收成一行，摘要跟着最新一行走

- 用户报「折叠行在思考的时候应该实时刷新一行的信息，目前是显示一行之后不动，同时好像
  还会不停的输入换行把内容顶上去」。根因：实时思考块一直按**展开**画全文（`collapsed`
  对 live 强制 NIL），既不折叠、也不取最新一行；而折叠摘要用的又是**正文第一行**，
  第一行写完以后那一行就再也不动了。
- 实时思考现在也走同一套折叠状态：默认收成一行，摘要取**最后一条非空行**，每个流式
  刷新都跟着最新一句走。点开仍能看全文（按行铺、不铺空行）。实时消息对象每次刷新都换，
  折叠键固定到 `:LIVE-REASONING`，展开状态不会一刷新就丢；实时节点也不再进消息节点
  缓存（缓存会让摘要停在旧行）。
- 审计：`check-chat-document` 60 → 62（折叠行摘要取最后一行、刷新后跟着第二行）。

## 2026-11-04 — 跑着时工具调用与结果并成一条

- 用户报「思考的时候有 bash、bash 结果，应该合并成一个 bash」。回合跑着时
  `CHAT-TRANSCRIPT-ITEMS` 按 2026-10-13 的口径不并串，调用和结果于是各占一行；而结果的
  标题又是「bash 结果」，看起来就是同一个 bash 出现两遍。
- 最后一回合新增 `CHAT-MERGE-TOOL-RESULTS`：按工具名**先进先出**把调用与结果配成一条
  显示消息（命令正文、输出正文都保留，展开能看全），标题只画一次；结果报错时合并行仍按
  报错色画。有多个同名调用时先来的调用配先来的结果。
- 审计：`check-chat-fold` 63 → 64（新增单个/多个工具调用的配对检查，改写跑着时那条
  「各成一项」的检查）；`check-chat-document` 57 → 60（合并后 `:MESSAGE` 下标不前移、
  合并行同时有命令与输出、只画一个工具行标题）。

## 2026-11-04 — 实时思考不再铺出空行

- 用户报「思考的时候会出现不停换空行的行为」。实时思考块是**整段铺开**的（2026-10-13
  定的口径），而模型思考的段落分隔是 `\n\n`；每来一段就多一个空行，块不停往下长。
- 展开的思考（实时与落盘后）都改成**按行切开、丢掉空行**：每行只带一个 LINE-BREAK，
  最后一行不再补末尾空行。正文一个字不截断，只是不把段落空行铺出来。
- 审计：`check-chat-document` 新增 4 项（实时/落盘两种思考都没有连续 LINE-BREAK、
  两段都还在），57 项全绿。

## 2026-11-04 — 输入框只留圆角边框

- 用户报「输入框有两个边框，一个圆角、一个方角」。根因：CH1-C 的 decoration pass 把
  四条直边**画满整条**，再在四个角补 Bresenham 弧 —— 直边从角点一直铺到角点，圆角
  弧落在里面，于是同一个卡片上同时看到方框与圆角。
- 直边现在只画两个圆角切点之间；半径按卡片尺寸收缩，窗口极小/缩放很大时也不会退回
  方角（`CHAT-COMPOSER-CORNER-RADIUS`）。
- 右边线占的是 `(1- OUTER-R)`、下边线占的是 `(1- OUTER-B)`（填充矩形半开区间），
  右弧与下弧的圆心也跟着各缩一像素；否则弧会比边线多探出一像素——右边竖边上的小台阶
  就是用户报的「右边圆角和边界相接的不够自然」，下边两个圆角也会往下坠一行。
- 阴影改到边框**之前**画：它落在卡片下沿之外，先画才不会被边框盖住；反过来阴影的
  抗锯齿会吃掉下边线的一截，两个下圆角看起来一边深一边浅。
- 审计：`check-chat-surface` 新增 7 项像素检查（角点是白的、四条直边从切点起、右边线
  与下边线都接上圆角且圆角不探出），93 → 100 项。

## 2026-11-04 — 气泡下沿的留白进版面：过程串总账不再压在蓝框上

- 用户报「蓝色气泡下面的『已完成…用时 3014 秒』和气泡有重合部分，看起来只按文字在换行、
  没考虑气泡」。根因：气泡在**文字下沿之外**还有 18px `padding-bottom`（右下角的时间画在
  里面），而下一段的 Y 只按「文字下沿 + 消息间距」算 —— 过程串总账那行从 +4px 起排，正好
  落进这 18px 里。
- `typeset-document` 的段落样式新增 `:after`（**组**后留白）：同一 `:group` 的最后一段说了
  算，等这一组落下去之后才计入 Y。`chat-paragraph-style` 把气泡的 `padding-bottom` 交给它，
  版面从此把气泡当成占高度的盒子，而不只是一行字；篇末（最后一条是用户消息）的气泡下沿
  也不再落到版面高度之外、被裁掉。`theme.md` §5.5 / `chat.md` §3.4 同步。
- 顺带修好 `%typeset-document` 里错位的 `(flush)`：它在 `dolist` 体内，每段都落一次组，
  `pending` 永远攒不起来（右对齐时看不出来，但 `:after` 会被逐段加上、把多行气泡的行距
  撑开）。现在按注释与 `:group` 文档说的在组边界落。
- 审计：`check-chat-presentation` 33 → 35 项 —— 气泡下沿与下一行不重叠、多行用户消息的
  行距不被 padding 撑开；`eikonal.typesetting` 用例 96 → 99（`GROUP-AFTER-SPACE`）；
  `dev/repro-shot` 新增 `bubble-summary` 场景。
