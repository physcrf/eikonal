# LP1 转录区增量版面：只重量改动过的消息尾部

> 状态：design；登记 2026-12-14。未开工，本文只登记目标、口径与验收方式，不当成已实现。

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

未开工。LP1.0 开工时把四段耗时先记在这里。
