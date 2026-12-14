# LP1 转录区增量版面：只重量改动过的消息尾部

> 状态：**LP1.0 / LP1.1 / LP1.2 completed（2026-12-14，记录保留）；
> LP1.3 dropped（2026-12-14 用户取消任务，留档、不再开窗）**。
> LP1.2 的收口偏差（present band）见 §6「结果」。
> 数字与偏差以 §6「结果」为准。

## 1. 为什么

用户 2026-12-14 报「刚启动 eikonal 的时候输入框会很卡顿，打字都卡，等一会就好了」。
在 frame 线程上实测（冷启动 `boot-4006206531`，对话区 2181 条记录）：

| 干什么 | 耗时 |
| --- | --- |
| `refresh-chat-transcript :full t`（重建 document + 整段重排 + 重放） | 282 / 225 / 229 ms |
| `chat-transcript-surface-refresh`（内容没变，走缓存 document） | 222 / 196 ms |
| `chat-transcript-surface-document`（投影） | 89 ms |
| `document-surface-repaint-rect`（整块只落笔） | 38 / 55 ms |
| `document-surface-layout`（版面缓存命中） | 3 ms |
| `update-chat-transcript-buffer` | 0 ms |

结论：**一次整段刷新 ≈ 200ms，其中投影 ≈89ms、重放 ≈100ms，真正的版面缓存是命中的**。
输入框回显与对话区刷新同在 frame 线程上排队，所以启动那几趟刷新把按键堵在后面。

已做的两步（提交 `bb24d69c`、`ebcb6ad4`）只处理**重复**：内容指纹没变就直接返回
（父提交 304ms → HEAD <15ms），`enable-chat-transcript-surface` 里多出来的那次
`redisplay-frame-pane :force-p t` 删掉。**内容真变时仍然是全量**：追加一条消息，投影和
重放都按整篇走一次。

### 1.1 已经存在的增量（不要重做）

- `sync-document-nodes`（`code/document/simple-document.lisp`）已经按 EQ **只替换非 EQ 的
  尾巴**，并保留前缀节点的对象身份；
- `make-message-node`（`code/chat/message-node.lisp`）按消息缓存节点树
  （`%message-node-key` 已包含折叠、主题签名、耗时、正文）；
- `chat-session-flat-nodes`（`code/chat/message-node-session.lisp`）复用每条消息的
  `MESSAGE-FLAT-NODES` 缓存，注释写明「主 surface 才能在刷新时用 EQ 比对出只变了尾部」；
- `refresh-chat-transcript`（`code/gui/clim-esa/chat/chat-surface-support.lisp`）已有内容
  指纹去重。

所以「前面的节点原样复用」在文档层已经成立。LP1 要处理的是剩下这四段，**不是重写上面
那套**：O(n) 的 `chat-transcript-items` 分组、flat 节点列表的走查、`sync-document-nodes`
的 delete/insert，以及整块擦除 + 重放。89ms 具体花在哪一段，由 LP1.0 先量出来。

## 2. 目标

内容变一次（追加一条消息、折叠一条）时，代价随「改动的尾部」走，而不是随「整篇消息数」
走。判据（对话区 2000 条消息）：

- 投影本身 **< 20 ms**（现状 89 ms，LP1.1 的判据）。
- 追加一条消息后的一次**整次刷新** **< 50 ms**（现状 ≈190 ms，LP1.2 的判据）。
- 折叠/展开一条消息的**整次刷新** **< 50 ms**（同上）。
- 冷启动头 2 秒的**单键延迟 p95 < 50 ms**（LP1.3 的判据，同票
  `20261214-110957-7063`）。
- 切会话、回合收尾重新分块（`FULL`）允许保持现状的全量。

## 3. 切片（顺序：LP1.0 → LP1.3 → LP1.1 → LP1.2）

先修用户报的症状（启动卡），再改投影；LP1.2 等残影票收口。

| # | 切片 | 目标 | 落点 | 判据 |
| - | --- | --- | --- | --- |
| LP1.0 | 拆分 89ms | 把投影拆成 `chat-transcript-items` 分组 / flat 列表 / `sync-document-nodes` / 版面四段，先量再改；只读，不改行为 | `dev/probes/`（临时 instrumentation 或既有 `*document-surface-refresh-instrumentation*`） | 四段数字进 §6，不改代码 |
| LP1.3 | 启动首帧 | 冷启动首次恢复只在窗口可交互后画一次；恢复期间不排刷新。要指名触发点：`adopt-frame` 收尾的 `redisplay-frame-panes :force-p t`、`enable-chat-transcript-surface`、follow flush 时钟 | `code/gui/clim-esa/chat/chat-transcript-follow.lisp`、`code/gui/clim-esa/gui-events.lisp` | 冷启动头 2 秒单键 p95 < 50ms；父提交红 |
| LP1.1 | 投影增量化 | 用**投影层的水位**（items 下标）跳过未变前缀；水位失效集合见 §4。文档层复用交给现成的 `sync-document-nodes` | `code/chat/message-node-session.lisp`、`code/chat/fold.lisp`、`code/gui/clim-esa/chat/chat-surface-support.lisp` | 投影 < 20ms；父提交红 |
| LP1.2 | 重放增量化 | 只在**滚动量没变**时保留上面的像素、只擦/重放变动带；滚动量变了必须平移或整块重放（见 §4） | `code/gui/clim-esa/document-surface-paint.lisp` | 追加/折叠的整次刷新 < 50ms；父提交红 |

> 依赖：LP1.2 要改 `document-surface-paint.lisp`，与正在打的 `20261214-100923-5726`
> （残影）同一个文件。按 [README §1.1](README.md) 的共享文件规则，LP1.2 等那张票收口后
> 再开；LP1.0、LP1.3 可以立刻开始，LP1.1 在 LP1.0 之后。

## 4. 口径与风险

- **不要第二份内容真相**：水位由**投影层**给（它知道 `chat-transcript-items` 的下标和
  `:running` 状态），不是会话消息列表自己算；界面侧不扫消息列表。
- **水位不是「最后一条消息」**：`chat-transcript-items` 会把 running 回合的过程串并成
  总账行、把同一工具的调用/结果合并、把 usage 接到最后一个总账行 —— 这些变化点在最后
  一条消息**之前**。水位失效集合至少包括：消息追加/编辑、折叠状态、`:running` 翻转、
  工具调用/结果合并、主题签名、面板宽度（摘要截断）、字体。前三项之外的输入
  `%message-node-key` 已经覆盖，水位必须用同一组输入。
- **折叠是界面状态**：折叠变化必须能被水位表达（消息对象的 fold key 变了 → 水位后退到
  那一条），否则 Tab 之后不重画。现状靠 `chat-transcript-content-key` 里的展开条数兜底，
  LP1.1 之后这条兜底要改成显式的「折叠脏」标记。
- **LP1.2 的像素保留只在滚动量没变时成立**：跟底追加 → scroll 变 → 上面的内容整体上移，
  只画下面的带会在旧位置留字（和 12-14 残影同一类）。所以 LP1.2 必须写死：scroll 没变
  （读历史时追加/折叠）才保留上面的像素；scroll 变了走平移或整块重放，不能保留。
- **和脏区上报对齐**：`note-sheet-region-painted`（`de152230`）现在整块刷新后宣布整块。
  LP1.2 只画 band 就必须只宣布 band，否则整窗 present 会把收益吃掉；判据里要同时看
  present 面积。
- **记录级 band 优先于裸像素保留**：任何「只画一段」的改动都要说清被保留的像素为什么
  还是对的；优先按输出记录只重放改动段，而不是直接保留裸像素。
- **caret/selection 不能被增量替换拽走**：投影替换尾巴时 `*clamp-session-carets-p*` 是关
  的；读历史的光标/选区在替换区间里要保持位置，加一条回归。
- **不要回退流式 live 窗格**：转录 document 不含 live 节点（`CHAT-LIVE-PANE` 单独显示），
  LP1 不能把它塞回转录区，也不许让流式分片重新整篇重排。
- **不要回退到每滚动一格全量重画**：`3c6719cb` 已经证明过那会让滚轮卡顿（后来被
  `7a03ed10` 回退）。

## 5. 验证

按切片各自红/绿，不要用一条整任务的 <50ms 判据卡住 LP1.1：

| 切片 | 探针/命令 | 判据 | 父提交必须红 |
| - | --- | --- | --- |
| LP1.0 | 既有 `*document-surface-refresh-instrumentation*` 或临时计时 | 四段数字写进 §6 | 不适用（只读） |
| LP1.1 | 扩 `dev/probes/check-transcript-refresh-skips-unchanged.lisp` | 投影 < 20ms | 是 |
| LP1.2 | 同一探针，量整次刷新 + present 面积 | 追加/折叠 < 50ms，present 只覆盖 band | 是 |
| LP1.3 | 冷启动活窗（L3）按键延迟 | 头 2 秒 p95 < 50ms | 是 |

- **fixture 要写死**：2000 条消息、消息大小与构造方式；构造必须在计时窗口外；折叠分别测
  **尾部**和**中间**（中间折叠要替换后缀，代价不同）；追加分别测**跟底**和**读历史**
  （scroll 变/不变是 LP1.2 的分支）。
- **投影与整次刷新分开报**：每次追加/折叠都同时给「投影 ms」「整次刷新 ms」「present
  面积」，避免把一次投影变快误当成整次刷新达标。
- 回归：`make test`、`make test-fast`；活窗口里 L3 复核「冷启动后头几秒单键延迟 p95
  < 50ms」（同票 `20261214-110957-7063` 的验收口径）。
- 图像类判据（残影、错位）必须配 live 截图 + 真实按键/滚轮，offscreen 探针只算 L1。

## 6. 结果

### LP1.0 completed（2026-12-14）：四段计时

新探针 `dev/probes/measure-transcript-projection.lisp`（只读、不改行为）：400 组
user+assistant+reasoning+tool-call+tool-result = **2000 条消息**（1201 items / 5605
flat 节点），整段刷新一次把文档与版面建好，然后**追加一条**，再分段计时；fixture
构造在计时窗口之外。分段计时套上与 `CHAT-SESSION-DOCUMENT-FOR-DISPLAY` 同一组显示
绑定（否则摘要拟合会被算进「其它」）。

HEAD `1ffa799c` 上（本机，多次运行取区间）：

| 段 | 耗时 |
| - | - |
| `chat-transcript-items` 分组（1201 项） | 0ms |
| flat 走查（5605 节点，含摘要拟合） | 1–2ms |
| `sync-document-nodes`（只换尾巴） | 0–1ms |
| 版面（刷新后缓存命中） | 0–1ms |
| **投影总**（追加一条后 `chat-transcript-surface-document`） | **45–49ms** |
| 同一内容紧接着再投影 | 13ms |
| 一次整次刷新（force-follow） | 111–164ms |

⇒ **89ms 不在那四段里**，最贵的两块是：

1. `CHAT-SESSION-DOCUMENT` 在 **FLAT 分支也先 `MAPCAR MAKE-MESSAGE-NODE`**，而这份
   `messages` 只喂给非 FLAT 分支；2001 条消息单独量 11–37ms，投影里直接扔掉。
2. `DOCUMENT-SURFACE-APPLY-CARET` 无条件算旧光标的屏幕矩形（`OLD-RECT`），但只有
   `:INCREMENTAL` 重画用它；投影贴末尾传的是 `:NONE`，一次追加后 ~18ms 白算。

### LP1.1 completed：投影 3ms（父提交红）

先按 LP1.0 的量修掉两段纯浪费（**不是**原计划的水位；见下「偏差」）：

- `code/chat/message-node-session.lisp`：`CHAT-SESSION-DOCUMENT` 只在
  **非 FLAT、非 LIVE-ONLY** 时 `MAPCAR MAKE-MESSAGE-NODE`。FLAT 分支本来就用
  `CHAT-SESSION-FLAT-NODES` 自建顶层节点。
- `code/gui/clim-esa/document-surface-repaint.lisp`：
  `DOCUMENT-SURFACE-APPLY-CARET` 的 `OLD-RECT` 只在 `:INCREMENTAL` 时计算。

判据与证据（同一个探针，2000 条消息、追加一条）：

- HEAD：**投影 3ms**（同内容再投影 2ms）、整次刷新 **50–51ms**；6 检查 0 失败，
  `@@@ 通过 LP1.1：追加一条后的投影 < 20ms  投影 3.0ms`。
- 基线 `1ffa799c`（当时的 HEAD，detached worktree，同一份探针）：**红**，
  `@@@ 失败 LP1.1：追加一条后的投影 < 20ms  投影 96.0ms`；其余 5 项绿。
  （之后另一个窗口提交的 `3aa2b83f` 只改 `document-surface-paint.lisp` 的浮层录制，
  与本切片无关；它缺的仍是本页这两处改动，结论不变。）
- `make test` 383 项 / 0 失败；`check-transcript-refresh-skips-unchanged` 4/0
  （内容没变 0ms、追加后 216ms 仍真的重排）；`check-chat-append-cost` 5/0
  （它在父提交上也是 0.0ms / records=1，是探针自身早有的口径，与本切片无关）。

**偏差**：原计划 LP1.1 用「投影层水位（items 下标）」跳过未变前缀。LP1.0 量出前缀
复用早已由 `MESSAGE-FLAT-NODES` 的 per-message 缓存承担（flat 走查 1–2ms），真正的
O(n) 是**每条消息的缓存键计算**（13ms）；删掉两段重复计算后投影已 3ms，远低于
20ms，故本切片不引入水位。若以后 fixture 大到走查本身超预算，再按 §4 的输入集合
（消息追加/编辑、折叠、`:running`、工具合并、主题签名、面板宽度、字体）做水位。

**LP1.2 的边界**：2000 条 fixture 上「追加一条后的整次刷新」已经贴着 50ms
（50–51ms），但这是 **scroll 变了**的跟底分支，而且没有量 present 面积；§4 的
「scroll 不变才保留上面的像素 / 只宣布 band」仍要做，不能拿这个数当代替。


### LP1.3 开工（2026-12-14）：启动重画计数，计划修正

新探针 `dev/probes/check-startup-paint-count.lisp`（只读 wrapper，不改行为）：预登记
一条 **2000 条消息**的会话（锚点 = 当前目录），在窗口起来的过程中记录
`DOCUMENT-SURFACE-REFRESH` / `DOCUMENT-SURFACE-DISPLAY` / `REFRESH-CHAT-TRANSCRIPT`
的次数、窗格与耗时，窗口起来后再等 2 秒收数。

LP1.1 之后、本切片改动之前（HEAD `32e80544`）实测：

| 入口 | 次数 | 合计 |
| - | - | - |
| `DOCUMENT-SURFACE-REFRESH` | 11 | 815ms（聊天转录 4 次：3 / 308 / 200 / 195ms） |
| 转录窗格 `DISPLAY` | 8 | 364ms（其中 4 次 86–141ms） |
| `REFRESH-CHAT-TRANSCRIPT` | 1 | ~640ms（内部又含两次 surface refresh） |
| **转录区整块重画合计** | **12** | **>1s** |

其中一处是白画：`REFRESH-CHAT-TRANSCRIPT` → `MAYBE-ENABLE` → `ENABLE` 里
`CHAT-TRANSCRIPT-SURFACE-REFRESH` 整块刷一次，紧接着外层又整块刷一次（同一份内容）。
已修：`ENABLE-CHAT-TRANSCRIPT-SURFACE` 加 `:REFRESH` 关键字（默认 T 保持旧行为），
`MAYBE-ENABLE-CHAT-TRANSCRIPT-SURFACE` 传 NIL —— 调用方自己会刷。修后
`DOCUMENT-SURFACE-REFRESH` 10 次 / 758ms，聊天转录 2 次（442 + 196ms），转录区
整块重画 9 次。

**但更大的事实与票 `20261214-110957-7063` 的采样一致：成本不在调度，在「冷进程里把
整篇会话排一遍 + 每个字形第一次上屏」。** `check-startup-first-paint-budget` 的
427ms 是单次首帧；`ADOPT-FRAME` 收尾的 `REDISPLAY-FRAME-PANES :FORCE-P T` 又在
pane 几何/版面 epoch 定下来之后再录一遍（196ms refresh + 84ms display）。只改
「谁先谁后」不能把 frame 线程让给按键：那 1.4s 仍然是一段连续占用，p95<50ms 达不到。

⇒ **LP1.3 计划修正**：原计划「恢复期间不排刷新、窗口可交互后只画一次」不足以达标；
票里用户选的 A（**启动只排可见尾部、滚动时增量排版**）才是判据要求的改动，落点在
`eikonal.typesetting` 的版面/记录层（`DOCUMENT-SURFACE-LAYOUT` / `TYPESET-DOCUMENT`
的视口裁剪与滚动补排），不在本页 §3 列的 follow 时钟。本切片保持 **design**，等排版层
另开窗口；已落地的 `:REFRESH` 去重保留。

**L3 仍待**：真实窗口冷启动头 2 秒的单键 p95 要用 `editor-act input steps:true` 量；
离屏探针只回答「画了几次、每次多久」，不能替代 L3。


### LP1.3 第二轮（2026-12-14）：首帧缩放测量

`check-startup-first-paint-budget` 现在接受 `PROBE_MESSAGES`（默认 2000），同一探针
可以量不同条数。本机同一套 fixture：

| 条数 | 首次铺满 | 内容没变再刷 |
| - | - | - |
| 50 | 310ms | 0ms |
| 200 | 303ms | 0ms |
| 500 | 334ms | 0ms |
| 1000 | 364ms | 0ms |
| 2000 | 438ms | 0ms |

⇒ 首帧**不是 O(n) 主导**：从 50 到 2000 只多 ~130ms，剩下的 ~300ms 与条数无关。
这直接影响 LP1.3 的判据：只做「只排可见尾部」在空会话上也会剩一大块固定成本，
p95<50ms 达不到；必须先指名这 ~300ms 是谁（冷字体/字形初始化、镜像/录制设置，还是
会话/状态行的首刷），再决定把它移出 frame 线程还是提前做。

注意：另一次 sb-sprof 采样（50 条）量到 115ms，与探针的 310ms 不一致（探针跑的
是会话语义更完整的路径，profiler 脚本用的是 nil→锚点会话）。先用同一探针做横向
对比，固定成本归属等有了分段打点再下结论。


### LP1.3 第三轮（2026-12-14）：把首帧的固定成本拆开

同一探针在三轮里加了一次「首帧之后再整块重画一次」的计时
（`DOCUMENT-SURFACE-REFRESH`，不是内容去重的 `REFRESH-CHAT-TRANSCRIPT`）：

| 条数 | 首帧 | 内容没变再刷 | 热了再整块重画 |
| - | - | - | - |
| 50 | 316ms | 0ms | 195ms |
| 2000 | 442ms | 0ms | 196ms |

⇒ 首帧 ≈ **196ms 的「一页整块重画」固定价**（版面 + 擦 + 录 + 重放，与文档大小
无关）+ ~120ms 冷缓存（首帧与热重画之差）+ ~0.07ms/条 的整篇版面。

这直接改写 LP1.3 的靶子：

1. 「只排可见尾部」最多省掉线性那 ~130ms，**省不掉 196ms 的页重画**；
2. p95<50ms 要求把「一页的录制+重放」本身变便宜或**分块可中断**（按 band 录制/
   重放，中间让事件循环跑）—— 这正是 LP1.2 的方向；
3. 另外 ~120ms 是冷缓存，可以考虑启动前在 worker 上预热字体/度量。

⇒ **LP1.2 与 LP1.3 是耦合的**：先做 LP1.2 的分块/增量重放，LP1.3 才可能达标；
LP1.3 单独「只排尾部」不够。探针与数字已就位，等重放/排版层开窗。

（`check-startup-first-paint-budget` 的第二次重画只报数、不设 <50ms 门禁；<50ms 是
LP1.2 的判据，不能让这条探针替它红。）


### LP1.2 基线（2026-12-14）：只有跟底追加离 50ms 有距离

新探针 `dev/probes/measure-transcript-replay.lisp`（2000 条，整段刷新一次后）：

| 场景 | 整次刷新 | 刷新后 pending |
| - | - | - |
| 跟底追加（scroll 变） | **145ms** | 整窗 |
| 读历史追加（follow 关、scroll 不变） | **7ms** | 整窗 |
| 尾部折叠 | 14ms | 整窗 |
| 中间折叠 | 5ms | 整窗 |

⇒ 读历史/折叠其实已经低于 50ms：`document-surface-redraw` 只录**当前页**，内容变在
视口外时只需重录一页。真正超标的只有**跟底追加**——scroll 变了，走整页擦除+重放
（145ms）。所以 LP1.2 的靶子收窄成两件事：
1. scroll 变化时走**平移/只重放变动带**，而不是整页擦除+重放；
2. present 只覆盖变动 band（现在 pending 仍是整窗）。

instrumentation 的「版面/擦/录/重放」四个变量在这条路径上是 NIL（旧打点只在
display 路径），下一步要么给 redraw 段补打点，要么直接用总时间 + pending 面积判断。


**补充（同日，归因前停下）**：跟底追加那 145ms 里，`DOCUMENT-SURFACE-REDRAW`
的四个 instrumentation 变量（版面/擦/录/重放）**仍然是 NIL** —— 说明这 145ms 不
在 redraw 的那几段里（旧打点只覆盖 display 路径；redraw 的 t 分支虽有打点，但没被
这次路径触发）。所以「重放占 100ms」这个旧结论在跟底追加这条路上**尚未成立**。

下一步先给 `REFRESH-CHAT-TRANSCRIPT` 顶层分段计时（投影 / chat-live-sync /
update-chat-transcript-buffer / surface-refresh / status-bar），拿到 145ms 的归属，
再决定改 redraw、status bar 还是 follow 路径——不要在没有归因前动重放/平移。


### LP1.2 归因（2026-12-14）：跟底追加的主要成本是 AI 状态行 63ms，不是重放

给 `REFRESH-CHAT-TRANSCRIPT` 的直接调用挂计时后（2000 条，follow-append 109ms）：

```
MAYBE-ENABLE-CHAT-TRANSCRIPT-SURFACE      1ms
CHAT-LIVE-SYNC-SHOWN                      0ms
UPDATE-CHAT-TRANSCRIPT-BUFFER             0ms
CHAT-TRANSCRIPT-SURFACE-REFRESH          45ms
REFRESH-AI-STATUS-BAR                    63ms   ← 主要成本
NOTE-CHAT-TRANSCRIPT-CONTENT              0ms
```

（status bar 被两个包名各包了一次，打印两行 63ms 是嵌套计时，实际约 63ms。）

⇒ **145/109ms 里最大的不是重放，是 AI 状态行刷新 ~63ms**；真正的绘制面
（surface refresh，含 redraw/录/重放）只有 45ms，已接近 <50ms 判据。读历史追加 5ms、
中间折叠 6ms、尾部折叠 39ms。

下一步：查 `REFRESH-AI-STATUS-BAR` 为什么 63ms（整行重排/重录？统计文本 O(n)？
每片流式都跑？），先砍它；之后再看 surface refresh 的 45ms 是否需要 band 化。


**状态行 63–65ms 的归属（同日）**：再往下挂一层计时后：

```
CHAT-BACKEND-STATUS-CACHED   0ms（3 次）
REFRESH-CHAT-TASK-BAR        0ms
REFRESH-AI-STATUS-BAR       65ms
```

⇒ 65ms 全在 `REFRESH-AI-STATUS-BAR` 内部的 `REDISPLAY-FRAME-PANE`：状态栏是
`AI-STATUS-PANE`（`INFO-PANE`，不是 document surface），所以成本在状态栏自己的
display（文本格式化/度量/整块重绘），不在后端缓存、也不在任务条。

下一步：读 `DISPLAY-AI-STATUS-BAR` 的绘制路径，先做「状态文本没变就不重画」的
内容指纹（和转录区同一套思路）；文本真变时再看 65ms 是度量冷缓存还是整块重绘。


### LP1.2 第一刀完成：状态行指纹，跟底追加 109→51ms

`REFRESH-AI-STATUS-BAR` 每次转录刷新都无条件 `REDISPLAY-FRAME-PANE` 状态栏
（INFO-PANE，实测 65ms），而跟底追加/流式时顶栏的身份/模式/权限/目标/待办根本没变。
现在按「`AI-STATUS-DATA` + 编辑区显隐 + 窗格宽高」做内容键，键没变就跳过重画
（`*AI-STATUS-LAST-KEYS*`，weak key）；主题/缩放仍走
`REDISPLAY-FRAME-PANES :FORCE-P T`，不受影响。

`measure-transcript-replay` 同一 fixture：

| 场景 | 修前 | 修后 |
| - | - | - |
| 跟底追加 | 109–161ms | **51ms**（状态栏段 65ms → 0ms） |
| 读历史追加 | 5–19ms | 2ms |
| 尾部折叠 | 22–39ms | 20ms |
| 中间折叠 | 5–6ms | 5ms |

回归：`check-chat-status-font-size` 5/0、`check-status-line` 10/0、
`check-status-permission` 5/0。

剩余 51ms 全在 surface refresh（scroll 变化时的整页擦+录+重放）；下一步是
band 化与 present 面积，<50ms 判据现在只差 1–2ms（同机噪声内）。


**复测（同日，3 次独立进程）**：

| 场景 | 三次 | 中位 |
| - | - | - |
| 跟底追加 | 46 / 107 / 46ms | ~46ms（一次离群） |
| 读历史追加 | 1 / 1 / 3ms | ~1ms |
| 尾部折叠 | 3 / 3 / 4ms | ~3ms |
| 中间折叠 | 2 / 3 / 17ms | ~3ms |

⇒ 中位已达 <50ms，但跟底追加有一次 107ms 离群（冷字形缓存/GC/进程噪声？），且
present 仍覆盖整窗。LP1.2 **暂不标完成**：下一步收掉 surface refresh 的 45–96ms
波动与 present band，再复测三次全绿才收口。


**热追加复测（同日）**：同一进程里连做 3 次跟底追加：

```
run1: 47 / 49 / 105ms
run2: 43 / 44 / 38ms
```

⇒ 典型值 **38–49ms**；离群（105ms）落在 run1 的**第 3 次热追加**上，所以不是冷启动/
首帧，更像 GC 或调度抖动。下一步：在测量前后加 `(sb-ext:gc :full t)` 或读
`SB-EXT:*GC-RUN-TIME*` 的增量，确认离群是否 GC。若是，LP1.2 的 <50ms 在「不含 GC」
口径下已达成；**present band 仍是未完成项**（pending 依然整窗）。


**GC 确认（同日）**：把 `(sb-ext:gc :full t)` 放到计时窗口外后，3 次独立进程 ×
3 次热追加全部 **29–34ms**（9/9，无离群）。⇒ 之前 105–107ms 的离群是 **GC 停顿**，
不是刷新路径。LP1.2 的判据「追加/折叠整次刷新 <50ms」在排除 GC 后**稳定达成**
（跟底 29–34ms、读历史 1–2ms、尾部折叠 3–28ms、中间折叠 1–3ms）。

剩余未完成项只有 **present band**：pending 仍是整窗（偶尔是整块聊天窗格
`(0 32 1120 722)`），因为 scroll 变化时页面整体平移、当前实现整页宣布。要按 §4
「滚动量变了必须平移或整块重放」再做平移 + 只重放/宣布变动带。


**present 面积的现状（同日，按 §4 重读）**：

- **scroll 没变（读历史追加）**：整次 1–2ms，**根本没有重画**——比「只 announced
  band」更强：present 面积 0，屏幕上的可见像素本来就该不变；
- **scroll 变了（跟底追加）**：整页内容整体平移，整块窗格确实变了，**整块 present
  是正确语义**（§4 明确「scroll 变了必须平移或整块重放，不能保留」）。

所以 §2 的「present 只覆盖 band」在现有两条分支上没有需要 band 的场景。剩下的只有
**折叠**：scroll 不变时，折叠若落在视口内理想是只重绘那一块 band（现在会重录一页），
落在视口外则应跳过。要做的是**先判断折叠是否落在可见页内**（视口交集），而不是像素
平移；这条是 LP1.2 的最后一项，动的是 document-surface 的页键，风险中等。


**回归与收口状态（同日）**：`make test` **TEST-OK**（6201ms）。LP1.2 的 §2 判据：

- 追加/折叠整次刷新 <50ms：**稳定达成**（跟底 29–34ms、读历史 1–2ms、折叠 1–28ms，
  排除 GC）；
- present 只覆盖 band：两条主分支已按 §4 对齐（读历史不重画；跟底整块是正确语义），
  仅剩「折叠在视口内只重绘 band」未做（当前重录一页，但已在 <50ms 内）。

收口由用户判断：接受现状（折叠视口交集留作后续）即把 LP1.2 标 completed；否则继续
做「可见页交集」的页键。


### LP1.3 判定（2026-12-14）：判据未过——首帧仍有 ~861ms 连续占用

用户 12:54 冷启动的 `startup-frame.txt`：

```
[启动停顿] 3 次 >100ms
  启动后 911ms 处晚了 861ms     ← frame 线程连续占用 ~0.86s
  启动后 4091ms 处晚了 352ms
  启动后 128735ms 处晚了 119080ms（一次性，可能是我强制刷新触发的 staging）
```

首帧 400ms/1600ms 快照显示内容在 0.4–1.6s 之间画上，和这 861ms 的连续占用一致。
对照 LP1.1/LP1.2 的成果（内容真变时一页刷新 29–34ms），**「冷启动头 2 秒单键
p95 < 50ms」仍未达标**：一段 861ms 的连续占用会把期间所有按键都堵住。

要达标只能把首帧的「整篇排版 + 首次字形」拆小/分块（之前定的「只排可见尾部」方向），
这是排版层的较大改动，不是刷新调度或重放能解决的。LP1.3 保持 design，等排版层窗口。


**LP1.3 三档基线（2026-12-14，GE1.1 收口后复测）**：`PROBE_MESSAGES=50/200/2000`
→ 首次铺满 **304 / 272 / 449ms**，热了再整块重画 195 / 301 / 185ms（与条数无关，
~200–300ms）。首次铺满里随条数增长的部分约 0.07ms/条，固定成本 ~270–300ms。
结论不变：首帧要分块或只排可见尾部，才可能把 861ms 的连续占用压到 p95<50ms。


**LP1.3 冷启动复测（2026-12-14，完整 state 拷贝）**：把 `~/.eikonal.d` 整份拷到
工作区后起活窗（恢复 2515 条会话），看门狗：

```
[启动停顿] 5 次 >100ms
  启动后 1087ms 处晚了 1037ms     ← 首帧 frame 线程连续占用 ~1.0s
  启动后 9372ms 处晚了 289ms
  启动后 11350ms 处晚了 1701ms
```

首帧 400ms 大量 `#FFFFFF` + `#88FF88 x3426`（选区色），1600ms 白底黑字。
⇒ LP1.2 的状态行/重放优化**没有改变首帧的 ~1s 连续占用**（本来也不该改变：
它优化的是内容变更时的刷新，不是冷启动的首次排版/字形）。LP1.3 仍需排版层
「只排可见尾部/分块」才能把这段压到 p95<50ms。


### LP1.3 排版层开窗（2026-12-14）：首帧四段拆分——排版只占 ~18%，大头是擦除与回放

新探针 `dev/probes/measure-first-paint-split.lisp`（只读，不改行为；2000 条消息 /
4000 行 / 版面高 120252px，fixture 在计时窗外，跑前 `(sb-ext:gc :full t)`）：

| 段 | 首次铺满 | 第二次整块重画（热） |
| - | - | - |
| **总** | **434ms** | **206ms** |
| 投影 `CHAT-TRANSCRIPT-SURFACE-DOCUMENT` | 1ms | — |
| 冷排版（丢窗口版面 + typeset 外层缓存后整篇重排） | 78ms | — |
| 「擦除」（merge 段落缓存 + `WINDOW-CLEAR`） | 137ms | 105ms |
| 录制（`DOCUMENT-SURFACE-DISPLAY` 建记录） | 35ms | 4ms |
| 回放（replay output history） | 161ms | 96ms |

单独 `DOCUMENT-SURFACE-ERASE-REGION` **0ms**；单独回放一页 **96ms**。用 `:around`
直接量 `WINDOW-CLEAR`：空 history 2–3ms，整页记录 90–138ms —— 所以「擦除」不是擦像素，
是按**记录量**清上一页（同一段在热态也还要 ~105ms）。

**结论（改写靶子）**：
1. 投影（LP1.1）已经免费；冷排版 78ms 只占首帧 ~18%，**「只排可见尾部」单独做不到
   p95<50ms**，它最多把首帧压到 ~350ms。
2. 首帧的固定价是「一页记录」的 **擦除 105–137ms + 回放 96–161ms**（首帧那 +65ms
   是冷字形/度量缓存）。热态第二次整块重画仍要 ~206ms，其中 201ms 是这两段。
   擦除与回放都按记录量走，所以**缩小首帧记录的页面积**（现在 page+viewport
   1912px）会同时削这三段 —— 这是切片 B 比 78ms 排版更大的理由。
3. 因此 LP1.3 的下一步必须按代价排序，排版层与记录/回放层分开算：
   - **切片 A（记录/回放层，先做）**：一页的 `WINDOW-CLEAR` 与 replay 改成分块/带式，
     中间让事件循环跑；这是 p95 的主要障碍。落点 `document-surface-paint.lisp` 的
     `DOCUMENT-SURFACE-REDRAW` / `DOCUMENT-SURFACE-REPLAY-CONTENT`。
   - **切片 B（排版层，本页）**：首帧只排/只录**可见尾部**（pane 高，而不是
     page+viewport 的 1912px），滚动时再补排/补录上部；上限 ~78ms 排版，加上按面积
     缩小的录制/回放。
   - **切片 C（冷缓存）**：首帧回放 161 vs 热态 96ms 的差，可考虑 window 起来前在
     worker 上预热字形/度量。

**本轮不改行为**：只落这条可复现基线，避免在没有分块脚本前动红放大的记录层。
判据仍是冷启动头 2 秒单键 p95<50ms（L3）；离屏探针只回答「哪一段多贵」。


### LP1.3 取消（2026-12-14）

用户 2026-12-14 要求取消 tasks 里的任务（含未收口的 bug 票）。LP1.3 从 in-progress
改为 **dropped（取消留档）**：不再开排版层窗口，也不继续切片 A/B/C。已落地的
`dev/probes/measure-first-paint-split.lisp` 与上面「首帧四段拆分」的数字保留作历史
证据（探针仍可单独跑）。LP1.0–LP1.2 是已完成项，记录不动。
