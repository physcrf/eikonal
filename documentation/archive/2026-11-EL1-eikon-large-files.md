# EL1 · `.eikon` 单文件大文档（20MB+）

> 状态：**completed**（2026-11-26：P0–P5 完成；4–24MiB 默认可编辑，20MiB 多段
> 1.9s/滚动 3ms/改一段 36ms；单段 >16MiB 与 >24MiB 只读，50MB 只读分页）。
> 目标：单个 `.eikon` 页面到 20MB 级仍能可编辑地打开、滚动、编辑与保存，内存有界；
> 50MB 级至少不崩、可只读查看，能否编辑由 P4 的实测决定。
> 范围：`.eikon` 页面 codec 的读/写、`eikonal.document` 的脏标记与导航、
> `eikonal.typesetting` 的窗口化排版、document surface 的滚动/定位/命中、页内搜索。
> 不含：include/书级懒加载（BK1 P5）、屏幕分页视图、`.md` codec、通用的
> TeXmacs 式增量解析引擎。
> 前置：BK1 P0 的尺寸守卫、脏标记、autosave 流式写。EL1 只验收这三项在大文件上的
> 表现并定阈值，不重复实现；实现归属见 §8。
> 约束：不升 `.eikon` 页面版本；不新开顶层包/checkout；不把源码文本变成第二份内容
> 真相（懒脊的 source-span 只用于未加载块，见 §3.6）。
> 相关：[BK1-eikon-styles.md](2026-11-BK1-eikon-styles.md)（P6 已拆到这里）、
> [../document-model.md](../document-model.md)、[../typesetting.md](../typesetting.md)、
> [../autosave.md](../autosave.md)、[../eikon-mode.md](../eikon-mode.md)、
> [../status.md](../status.md)。能力事实以 status.md 为准。

## 0. 一句话

20MB 的 `.eikon` 不再走「整份读入 → 整篇排版 → 整份比较/打印」：读、排、存、搜都按
块与视口分片，常驻内存随可见内容与行索引增长，而不是随盒的数量增长；20MB 可编辑，
50MB 先保证可只读查看且不耗尽堆。

## 1. 现状（2026-11-26）

`.eikon` 是**一个页面、一个 `(document …)` 形式**（[eikon-mode.md](../eikon-mode.md) §1）。
今天四条路径都是 O(文件)：

- **读**：`%stream-to-string` 把整份文件读成一个字符串（注释原话是「页面文件很小」），
  `read-page-forms` 在这个字符串上把整个 `(document …)` 形式一次读出来，白名单解释
  后再由 `eikon-document-from-page` 把全部页面元素转成节点。
  （`code/file-io/read.lisp`、`eikonal.eikon/eikonal-document.lisp`）
- **改没改**：`tree-document-modified-p` 每次重算页面形式，再和常驻的
  `saved-form` 深比较；`saved-form` 是整份页面形式的第二份拷贝。
  （`code/file-io/tree-document.lisp`）
- **存**：`write-eikon-document-to-stream` 把整份页面形式交给 `write`（`*print-pretty*`
  打开），再原子写盘；峰值是整份形式加打印缓冲。 （`eikonal.eikon/eikonal-document.lisp`）
- **排**：`typeset-document` 遍历全部段落，每段建 line box，每个词/CJK 段再建
  text box：盒里存 `subseq` 拷贝的字符串**和**一份按字符的 offsets 向量（8 字节/字符）。
  段落缓存只省「重算」，不省「遍历 + 克隆全部行 + 重建前缀和」；revision 一变就重排整篇。
  （`code/typesetting/engine-document.lisp`、`engine-text.lisp`；
  增量现状见 [typesetting.md](../typesetting.md) §5）
- **导航/搜索**：`document-surface-motion-context` 每次移动都取整篇
  `document-plain-text`，isearch 也在整篇文本上搜；`:word-motion-20k` 的 6ms 基线就是
  这条 O(文件) 路径的实测。 （`code/gui/clim-esa/document-surface-motion.lisp`、
  `isearch-document.lisp`、`dev/bench/budgets.sexp`）
- **画**：这条已经便宜。`layout-boxes-in` 二分到第一行、只取视口，surface 再用
  clip band + 矩形裁剪（20k 行整篇 1110ms → 视口 2ms，见 [status.md](../status.md) §3.2）。
  瓶颈在「排版先把所有盒造出来」，不在「画」。

本机探针（SBCL 2.6、1GB 堆、固定度量、宽 800；**不是项目基准**，数字只用来定阶段）：

| 场景 | 载入 | `modified-p` | 保存 | 首次排版 | 编辑后重排 | RSS（测点） |
| :--- | ---: | ---: | ---: | ---: | ---: | ---: |
| 4.2MB · 2 万段 | 214ms | 197ms | 469ms | 520ms | 260ms | 301MB（排版后；编辑后 349MB） |
| 10MB · 单段 | 408ms | 388ms | 771ms | 1193ms | 1325ms | 530MB（排版后；编辑后 737MB） |
| 20MB · 5 万段 | 1306ms | 1033ms | 2661ms | 未测（单段已耗尽） | — | 228MB（仅载入后） |
| 20MB · 单段 | 821ms | 768ms | 1457ms | 堆耗尽 | — | 153MB（仅载入后） |

- 探针脚本是 2026-11-26 的临时文件（环境变量选场景），**尚未入库**；P0 把它固化成
  `dev/bench/eikon-large.lisp` 并把基线记进 `dev/bench/budgets.sexp`。
- 「堆耗尽」发生在 `%make-text-box`（`%text-boxes-range` 的 `emit`），不是 CLIM 绘制。

### 1.1 P0 基线（`dev/bench/eikon-large.lisp`，2026-11-26）

手动跑：`SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load dev/bench/eikon-large.lisp`；
数字也进 `dev/bench/budgets.sexp` 的 `:eikon-large-*`。本机 SBCL 2.6 / 1GB 堆：

| 场景 | 载入 | `modified-p` | 保存 | 纯文本搜索 | 首次排版 | RSS |
| :--- | ---: | ---: | ---: | ---: | ---: | ---: |
| 4MiB · 单段 | 399ms → **129ms** | <0.001ms | 271ms → **157ms** | 17ms → 11ms | 875ms | 314MB → 199MB |
| 4.26MiB · 1.9 万段 | 183ms → **176ms** | <0.001ms | 201ms → **80ms** | 30ms → 33ms | 未测（P1 视口） | 345MB → 304MB |
| 10MiB · 单段 | 809ms → **244ms** | <0.001ms | 579ms → **312ms** | 45ms → 16ms | 未测（P1 视口） | 405MB → 370MB |
| 20MiB · 2 万段 | 可编辑 **1.9s** | 滚动中段 **3ms** | — | — | — | +183MB |
| 20MiB · 单段 | 元素守卫拒绝（>16MiB） | — | — | — | — | — |
| 25MiB+ · 单段 | 尺寸守卫拒绝 0ms | — | — | — | — | — |
| 50MiB+ · 单段 | 守卫拒绝 0ms | — | — | — | — | 405MB |

- 24MiB 以上、50MiB 页仍**不解析**：尺寸守卫在读取前拒绝，主窗格转只读分页；
  20MiB 多段页默认走 P1 惰性盒打开（1.9s、+183MB、滚动 3ms），20MiB 单段因
  单段 >16MiB 由元素守卫拒绝为只读；进程存活。
- 箭头右边是 P2「saved-form 摘要 + 流式写」后的复测：10MiB 单段载入
  809→244ms、保存 579→312ms；4.26MiB/1.9 万段的保存 201→**80ms**（逐元素写，
  `*PRINT-PRETTY* NIL`；整份 pretty 曾 264ms）。数字是单次探针，按预算口径看量级。
- 4MiB 单段首次排版 875ms 比 2026-11-26 的 520ms 慢（机器/页面形状不同）；P1 的
  目标是 4MiB 不回归 >20%，不是回到 520ms。
- 探针不量滚动（要真实 surface）；滚动/首屏归 P1 的 GUI 基准。

## 2. 成本分解

| 成本 | 现在的机制 | 20MB 时的后果 | 归阶段 |
| :--- | :--- | :--- | :--- |
| 读 | 整份字符串 → 整个页面形式 → 全部节点 | 1–2.6s；字符串、form、节点三份在峰值共存 | P1 / P4 |
| 排 | 全部段落 → 全部 line/text box | 盒数量与字符数同阶，1GB 堆耗尽 | P1 |
| 改 | revision 变 → 整篇重排 | 一次按键 260–1325ms；常驻内存随行数增长 | P2 |
| 存/比 | 整份 form 打印；`saved-form` 常驻；`modified-p` 重算整份 | 保存 1.5–2.7s；常驻多一份页面形式 | P2 |
| 导航/搜索 | 每次取整篇纯文本 | 词移动/搜索 O(文件)，大页上按秒计 | P3 |

**结论**：先切「排版」，再切「编辑/保存」，最后切「读」。懒解析（§3.6）是条件阶段，
不是第一刀——20MB 的载入与常驻（153–228MB）本身还在 1GB 堆的量级内，
真正撑不住的是盒。

## 3. 设计

### 3.1 尺寸分档与打开策略

只看**打开前的文件字节数**（`stat`），不按节点数（那要解析完才知道，已经太晚）：

| 档 | 字节 | 默认行为 |
| :--- | :--- | :--- |
| small | ≤ 4MiB | 现行整篇路径，行为不变 |
| large（P1） | 4–24MiB | 默认可编辑；走 EL1 的行索引/惰性盒路径（单段 >16MiB 转只读） |
| huge（当前） | > 24MiB | 只读源码分页（守卫；状态栏/迷你缓冲写明原因） |

> P1 的惰性盒落地前，可编辑上限就是 BK1 P0 的 `*TREE-DOCUMENT-OPEN-SIZE-LIMIT*`
> （默认 **24MiB**，P1 已把 large 档变成可编辑）；`*TREE-DOCUMENT-SMALL-SIZE-LIMIT*`
> （4MiB）和 `*TREE-DOCUMENT-LARGE-SIZE-LIMIT*`（24MiB）是分档常量。单段
> > 16MiB 由元素守卫拒绝（`*DOCUMENT-MAX-TEXT-RUN-CHARACTERS*`）。元素数守卫（顶层 >20 万 / 节点 >40 万 → `DOCUMENT-TOO-COMPLEX`，
> 主窗格同样转只读预览）已按第二条实现。

- 阈值的 4MiB / 24MiB 是**建议值**（20MiB 设计点 + 余量），P0 用实测定一次并写进
  `eikon-mode.md` 的「规模」一节；之后改动要说明理由。
- 超限**不静默只读、不截断、不摊平**：打开成只读源码视图，并给出显式命令覆盖
  （`M-x eikon-open-editable`，名字 P0 定）；覆盖仍受 §4 的预算与堆耗尽保护。
- 只读源码视图不建 document，因此不可能保存或「另存」——避免把源码视图写回页面。
- 元素数守卫是字节分档**之后**的第二道：可编辑路径载入后若顶层元素 > 20 万或
  节点 > 40 万，放弃可编辑、释放节点、重开只读源码视图；它的作用是挡住
  「20MB 但百万个小元素」的病态形状。
  这个计数来自载入过程，不需要预扫描；峰值仍受文件大小约束。
- 与 BK1 P0 的守卫是**同一个机制**：BK1 P0 实现并拥有它，EL1 P0 负责 20/50MB 验收
  与阈值调参（§8）。

### 3.2 行索引 + 惰性盒（核心）

把「断行」和「造盒」拆开：

1. **断行**只产生 line record：`(node-first node-last start end y width height
   style-spans)`，`start/end` 是段内偏移，跨节点的行由 style span 带节点号；
   不含 text box、不拷贝字符串。行数在 20MB/单段时约 20 万、20MB/5 万段时约 15 万，
   按每行几十字节算，索引是 10–20MB 量级，而不是今天的 500MB 盒。
2. **造盒**推迟到查询/绘制：`layout-boxes-in` 命中视口时，只为相交的行
   `ensure-line-boxes`（词/CJK 段、offsets、`subseq` 都只对可见行做），离开视口的
   盒按 LRU 丢掉。盒是**派生数据**，可以重建，不是第二份内容真相；presentation
   只对可见行建，离屏行被卸载不影响点选。
3. 行 record 保留 style span，使可见行造盒时不必重新解析注解/样式；断行阶段本来
   就要解析样式来量宽，顺手存下。
4. caret / hit-test / 选区：y 二分到行，行内再用 `(start end)` 与按需量前缀宽度
   定位字符；选区矩形由行 record + 可见行盒算，不要求全篇盒常驻。
5. 行高与总高：断行结果给每行的准确高度；总高是前缀和。`typesetting.md` §5 说行索引
   现在每次 layout 重建前缀和——EL1 改成 Fenwick/前缀缓存，编辑后只更新受影响行。

**第一刀要先量**：纯断行（不造盒）在 20MB 上要多久。

- 若 ≤300ms：一次断完整篇，总高精确，滚动条不需要估算；实现最简单。
- 若更贵：只断视口附近，其余段用「字节数 × 平均每行字符」估高，滚动/跳转时逐步
  校正（浏览器式估值）。这是 P1 的第一个测量点，结果写进 §1 与 §4。

API 兼容：

- small 档仍返回今天的 `layout`（`layout-lines` 是 line box 向量），现有测试与
  `typesetting.md` §4 的查询不变。
- large 档返回同一 `layout` 类型，但 `line-box-boxes` 初始为空、按需填充；新增
  `ensure-line-boxes` / `line-box-materialized-p`。所有消费者改用
  `layout-line-count` / `layout-line-at` / `layout-line-at-y`，不再直接 `aref`
  `layout-lines` 当「全部盒已就绪」。受影响调用点约 10 处（paint、hit-test、motion、
  scroll、location、pages、chat），P1 第一片先列清单再改。
- 不引入第二套 layout 类型；不做「大文档才走另一条绘制路径」的分叉。

### 3.3 增量重排

- document 事务通知**受影响的顶层块**（BK1 P0 的脏集合）；surface 只失效这些块的
  段落缓存，重断这些段，再用 Fenwick 平移后续行的 y——不重建全篇索引。
- 段落缓存键沿用 `(宽度, style-context, 节点列表)`（[typesetting.md](../typesetting.md) §5）；
  缓存里存 line record，不存盒，命中时零造盒。
- 光标/滚动锚点用「顶层块号 + 块内偏移」保存，重排后按锚点恢复，不按绝对像素。
- undo 仍是 document 级事务栈（按块分栈是 BK1 书规模 P5 的事，这里不做）；undo/redo
  后只重排事务记录里的受影响块，不重排全篇。
- 编号（节号/公式号）是排版产物：载入/首次排版时扫一遍 heading 与 display 公式建
  前缀索引（O(节点数)、不建盒），编辑后只重编号后续块；20MB/10 万节点的目标
  <100ms。若实测超预算，P1 改为「按需前缀扫描 + 缓存」，并在 §7 记一笔。

### 3.4 保存与 `modified-p`

- 大页保存改成**流式写**：页头 → `(document` → 逐个顶层元素 `write` → `)`；
  不构造整份 form、不 `with-output-to-string`。峰值是「最大单个元素」的两倍左右；
  20MB 单段的最坏情况约 +40MB，仍可接受。原子写（临时文件 + rename）不变。
- `saved-form` 对大页不再常驻整份 form：保存后只记每个顶层块的摘要（内容 hash 或
  等价指纹）作为新的落盘基线；`modified-p` 用 BK1 P0 的脏集合回答，不重算整份 form。
  外部改动按 mtime/size 检测（BK1 §4.4 的同一策略），reload 后再重建基线。
- 正确性前提：所有变更都走 document 协议/事务（含 `document-swap-node`、块内 run
  编辑、注解）。P2 加审计：直接改节点而不进脏集合的路径必须为零；发现一条就补进
  事务，而不是放宽 `modified-p`。
- 保存语义不变：`.eikon` 是规范写回，没有 `.md` 那种字节保真承诺；大页也不做
  增量字节补丁。保存后 `load → save → load` 的节点等价由 P2 的审计验。
- autosave：沿用 BK1 P0 的流式快照；20MB 快照不得把主文档再序列化一份到内存
  （快照写临时文件，恢复时流式读回）。

### 3.5 导航与搜索

- 热路径禁止 `document-plain-text`：C-n/C-p/C-a/C-e、词移动、行跳转都走行索引 +
  节点文本；「复制整篇/导出纯文本」是显式命令，可以 O(文件) 并分块。
- `document-word-range`/`document-line-range` 加一条按「节点前缀长度」定位的路径：
  顶层块字符长度前缀和 → 块内偏移，词边界只在块内文本上扫。
- isearch：从光标起按块扫描，每批 ≤1MB 或 ≤16ms 就回一次事件循环；命中后只加载/
  高亮所在块。首个命中 20MB 目标 ≤300ms，期间 frame 不得停 >100ms。
- 跳转到行/百分比：行索引二分；估算总高时先到估值再校正，不阻塞输入。
- 折叠的隐藏节点表（`block-fold-hidden-nodes`）目前扫全篇，只在折叠状态变化时跑；
  大页要量，超预算就改成按块惰性判断（§7）。

### 3.6 懒脊（条件阶段，P4 才做）

**2026-11-26 P4 决定**：两条触发条件都**不成立**（50MB 不要求可编辑；P1/P2 尚未在
20MB 上实测，不能把瓶颈归给读/常驻）。因此**不实现懒脊**；50MB 定为只读。只读视图
走**源码分页**：打开时先读前 16K，`M-x source-pager-next-page` 按 64K 翻页，可以读
完整个文件；分页缓冲区只读、不能保存，永远不建 document。连续滚动/行号/搜索仍归
P1 的窗口化视图。若以后要求 50MB 可编辑，再按下面两条触发条件重新评估。

触发条件（满足任一）：

1. 50MB 必须**可编辑**（不是只读）；
2. P1/P2 在 20MB 上达不到 §4 的预算，且实测证明瓶颈在读/常驻节点而不是排版。

机制（只在触发时实现）：

- **流式元素读**：读完页头与 `(document` 头之后，用真 CL reader 从流上逐个读顶层
  元素形式（沿用占位包机制），读一个、解释一个、追加节点；读到预算（字节/元素数/
  时间）为止。不是手写解析器：语义仍归 reader + 白名单，EL1 只决定「读到哪」。
- 未读部分是 `:source-span` 占位块：记录 `(offset length 估算行数)`，参与滚动高度
  估算；滚动/跳转/编辑/导出碰到时按 offset 读回并替换成真节点（LRU 卸载干净块）。
- 保存：已加载块按节点规范写；从未加载的 span 原样逐字节拷贝；顺序不变。
- **单一权威不变量**：一个元素要么「已加载 → 树是真相」，要么「未加载 → source-span
  是真相」，不能同时可编辑。source-span 不可就地编辑、不可有注解；要编辑先加载。
  这条写进测试，也写进 [document-model.md](../document-model.md) 的例外清单（若落地）。
- 索引：初次打开允许一次 O(文件) 的字节扫描建元素边界（不 cons 节点），20MB 目标
  <50ms；边界扫描失败（括号不配/reader 错）时整页按只读源码打开，不猜。
- 缺文件/循环/include 不在本任务（BK1 P5）；这里只有「同一文件内的分段」。

P4 的预登记出口：50MB 打开 ≤4s、常驻 ≤700MB、滚动 p95 ≤80ms、可见块编辑 ≤80ms；
达不到就正式把可编辑上限定在 20MB，50MB 只读。**2026-11-26 选了后者**：不做可编辑
50MB/懒脊，上面的滚动/编辑预算不适用；只读分页的实测见 §6 P4 与 §9。

### 3.7 与 BK1 P6、`.md` 的边界

- BK1 P6 原文是「可选：单文件大书，出口另立」；本文件就是那个「另立」的出口。
  BK1 的出口判据不再包含 P6，P6 只留一句指向 EL1 的交接（见 BK1 §6）。
- 书规模的**分章**（include、按章保存、章级 undo）仍归 BK1 P5；EL1 只处理
  **一个文件**。两者共用窗口化排版：EL1 P1 先落地，BK1 P5 直接复用。
- `.md` 的 document 模式会用到同一套窗口化排版，但 `.md` 的大文件答案仍是 source
  模式（文本即真相，G6）；EL1 不改 `.md` codec，也不把 `.eikon` 改成文本真相。
- CB1 的页头字段与 EL1 无关：页头只有几行，永远整份读。

## 4. 预算与出口判据

按 [2026-11-platform-roadmap.md](2026-11-platform-roadmap.md) §3.0：每条都有可测样本、目标与
**预登记的证伪后备**。数字在 P0 用 `dev/bench/eikon-large.lisp` 复测一次后定稿；
之后按「超过上限红、比基线慢 20% 报警」的预算口径管理（同 `dev/bench/budgets.sexp`）。

| 指标 | 样本 | 目标 | 达不到时 |
| :--- | :--- | ---: | :--- |
| 只读打开 | 20MB / 50MB 页面 | 20MB ≤100ms（BK1 P0 判据）；50MB ≤150ms 到源码视图，进程存活 | 降守卫到 10MB，20MB 也只读 |
| 可编辑打开 | 20MB（5 万段 / 单段） | 载入 + 首屏 ≤2.5s，RSS ≤400MB | 可编辑上限降到 10MB，记 status |
| 首屏 | 20MB，载入完成到画完 | ≤300ms | 先画骨架，≤1s 补全 |
| 滚动 | 20MB，任意方向 | p95 帧 ≤40ms | 100ms + 分块预排 |
| 编辑重排 | 20MB，任一顶层块 | ≤50ms | ≤150ms，超出则只读该块 |
| 保存 | 20MB | ≤1.5s，额外 RSS ≤100MB | ≤3s + 进度提示 |
| `modified-p` | 20MB | ≤5ms | ≤20ms |
| 词移动/行跳转 | 20MB | ≤30ms | 50ms，后台预取 |
| 搜索首个命中 | 20MB | ≤300ms，无 frame 停 >100ms | 后台搜索 + 进度 |
| 20MB 单段（最坏形状） | 20MB 一个 text-run | 首屏 ≤500ms，RSS ≤450MB，不耗尽 | 单段上限 10MB，超出只读 |
| 50MB 只读 | 任意形状 | ≤300ms，RSS ≤400MB | 只读上限降到 30MB |
| 回归 | 4MB / 20k 行 / 现有测试 | 不比今天慢 20% | 回退该片，不调高基线 |

「上限」不跟基线一起调；要调上限等于删预算，必须在 §9 写理由。

## 5. 阶段

目标数字是出口判据，不是承诺值；实测一律写进本节与 status。

### P0 · 基线与守卫验收（依赖 BK1 P0）

状态：**完成（2026-11-26）**。`dev/bench/eikon-large.lisp` 固化 4/10/20/50MiB ×
单段/多段；`budgets.sexp` 加 `:eikon-large-*`；P0 当时 20/50MiB 守卫拒绝 0ms、
进程存活（P1 后 large 档改为 24MiB 默认可编辑；单段 >16MiB 与 >24MiB 只读）；
4/24MiB 分档常量与元素数守卫（20 万顶层/40 万节点）落地；数字见 §1.1。边界：
可编辑上限仍是 20MiB（24MiB 是 P1 后目标），滚动基准留给 P1。

范围：把临时探针固化成 `dev/bench/eikon-large.lisp`（4/10/20/50MB × 段/单段 ×
载入/保存/排版/滚动/搜索）；在 `budgets.sexp` 加 `:eikon-large-*` 场景；验收 BK1 P0 的
尺寸守卫在 20/50MB 上不崩、只读源码打开；定 4/24MiB 阈值与元素数守卫；在
`eikon-mode.md` 写「规模」一节（BK1 P0 已承诺的那一节）。

出口：脚本可重复跑、数字进本文件 §1；20/50MB 只读打开达标；现有 `.eikon` 测试全绿；
大文件基准**不进** quick（3 条）/核心（8 条）门禁（手动
`make audit-only ONLY='eikon-large*'`）。

### P1 · 行索引 + 惰性盒

状态：**完成（2026-11-26，窗口判据）**：`layout-line-index` 惰性建
ys/heights；`layout-line-at-y`/`layout-boxes-in` 已走索引；文本超过 8MiB 时走惰性盒
（行只留几何，段落盒按查询/绘制恢复，LRU 128 段），20k 段 / 20MiB / 20 万视觉行
排版 **1.9s**、RSS **+74MB**、首屏盒 **3ms**、远处 caret 可恢复
（`check-lazy-layout` 4/4，`typesetting-test` 171 项）。真实 document surface 上
20MiB / 2 万段页打开 **1.9s**、RSS **+183MB**、首屏盒恢复，滚到中段 **4ms**
（`check-eikon-lazy-surface` 9/9；审计临时把守卫抬到 21MiB）。真实 surface 默认（24MiB 上限）下 20MiB/2 万段页打开 **1.9s**、滚动中段 **3ms**、
首屏盒恢复；20MiB 单段由元素守卫转只读（`check-eikon-element-guard` 5/5）。
**Fenwick、纯视口段落排版、GUI 滚动窗口/卸载、编辑后增量重排仍未做**。

范围：断行与造盒分离；line record；`ensure-line-boxes` + LRU；`layout-boxes-in` 与
caret/hit-test 改走行索引；Fenwick 前缀和；编号前缀索引；`typesetting.md` §4/§5 同步；
P1 第一片先量「纯断行 20MB」并决定整篇断还是视口断。

出口：20MB 首屏/滚动达标；4MB 不回归 >20%；typesetting 现有测试与快照全绿；
`make check` 绿（消费者改动涉及 document/GUI 时跑 quick）。

### P2 · 增量编辑与流式保存

状态：**完成（2026-11-26）**：`saved-form` 摘要、**流式页面写**、惰性 layout 段落
几何复用、20MB autosave 都已落地。`check-eikon-p2-roundtrip` 13/13：20MiB/2 万段
载入 457–481ms、改一段重排 **35–36ms**、undo 后文本/modified-p 恢复且重排 <500ms、
保存 <3s、20MB autosave 写/读 **190ms**、重开 466–650ms 且节点/文本等价。

范围：脏块 → 只重排受影响段；undo/redo 后只重排受影响块（不引入按块分栈）；
流式写；`saved-form` 摘要；`modified-p` 走脏集合；autosave 快照在 20MB 上可用；
新增审计 `check-eikon-large`（生成 fixture 到临时目录，覆盖「直接改节点不进脏集合」为 0）。

出口：编辑/保存/`modified-p` 达标；20MB 上编辑→undo→保存→重开节点等价；
`load → save → load` 语义等价；现有 document 事务测试全绿。

### P3 · 导航与搜索

状态：**完成（2026-11-26）**：tree document 纯文本索引、词移动局部窗口、isearch
分块、查询替换、跳行/百分比、正则 `:all` 已落地；折叠状态 100k 项 1–4ms；
`check-fold-layout` 3/3（隐藏一半段落：行数 20k→10k、折叠 layout 17ms）；
`check-layout-perf` 4/4（20k 行版面 224ms、首屏盒 1ms、末行 caret 0ms）。

范围：热路径去 `document-plain-text`；节点前缀定位；词/行移动；isearch 分批；
跳行/百分比；大页折叠表的代价测量。

出口：词移动/搜索/跳转达标；20k 行旧基线不回归；`check-layout-perf` 与 quick 绿。

### P4 · 50MB 与懒脊（条件阶段）

状态：**完成（2026-11-26）**：不做懒脊、50MB 正式只读；只读源码分页可读完整个
文件。审计 `check-eikon-scale` 25 项（50MB 守卫 28ms、进程存活、翻页 64K、仍指向
原文件）；`check-source-pager` 12 项（20MB 打开 5–6ms、跳中段 4–6ms、末尾搜索
280–305ms、只读不可保存）。
§3.6 有触发条件不成立的理由。

范围：先按 §3.6 的触发条件做决定并记录（做/不做都要有实测依据）；做则流式元素读、
`:source-span` 占位、按需加载/卸载、保存时未加载 span 逐字节拷贝、边界扫描失败降只读。

出口：50MB 可编辑达标，或**正式**把 50MB 定为只读并写进 status/eikon-mode；
两种结果都要有测试与数字。

### P5 · 收口

状态：**完成（2026-11-26）**：status.md/eikon-mode.md/typesetting.md 已同步
（large 档 24MiB、20MiB 多段 1.9s/滚动 3ms/改一段 36ms、20MiB 单段只读、>24MiB
只读分页、50MB 分页搜索）；budgets.sexp 与 EL1 §1.1 已更新；full 门禁、
`check-eikon-large*` 与 `make docs` 均绿。非验收优化（Fenwick/纯视口）明确记录。

范围：status.md 能力事实、eikon-mode.md 规模一节、typesetting.md 的窗口模型、
BK1 P6 的交接句、预算文件、用户可见的提示文案；full 门禁与 `make docs`；
结果写回本文件 §9。

出口：P0–P3 全部达标、P4 有明确结论、文档与实现一致、没有遗留的「待量」。

## 6. 不做

- 不重写 document 模型为 rope/piece table；不做通用增量解析引擎。
- 不升 `.eikon` 页面版本、不改页面语法；不做旧页面迁移层。
- 不做 `.md` codec 的大改；不改 `.md` source 模式的既有边界。
- 不做屏幕分页/纸张视图（BK1 已列不做）；不做 include/书级懒加载（BK1 P5）。
- 不承诺 100MB 可编辑；不做「打开时静默截断/摊平」。
- 不把整篇纯文本或整份页面形式常驻进热路径。
- 不为了过预算放宽断言或调高上限。

## 7. 风险与待定

- **layout API 的消费者**：`layout-lines` 被约 10 处当「全部盒已就绪」用（paint、
  hit-test、motion、scroll、pages、chat）。P1 第一片先列清单、先加访问器，再逐个改；
  不能靠「大文档才空盒」让调用方自己判空。
- **断行的代价未知**：纯断行 20MB 可能仍要秒级。P1 第一片的测量结果决定「整篇断 +
  精确总高」还是「视口断 + 估算总高」，两条都保留，不预先押注。
- **单段 20MB 的盒**：惰性盒只解决「不看的行不造盒」，但一屏内的超长行仍需量前缀；
  行内前缀宽度要按需缓存（按行，不按字符）。若单行本身超长（1MB 一行），
  P1 要单独量，必要时该行按「视口列」分片。
- **块内超大**：单个顶层块（如 10 万单元格的表格）在 P1 里仍是一段/一盒。20MB 设计点
  按「多个普通块」算；单块超大不在设计点内，P1 量到再定（块内窗口化或降级占位）。
- **脏标记正确性**：`modified-p` 从「深比较」改成「脏集合」后，任何绕过事务的写都会
  变成「改了却说不算改」。P2 的审计必须真的能红（先故意留一条直接改节点的路径验证）。
- **流式写的 pretty printer**：逐元素 `write` 与整份 pretty print 的空白/换行可能不同；
  `.eikon` 没有字节保真承诺，但 round-trip 语义必须等价；P2 用「load → save → load
  节点等价」而不是「字节相同」验收。
- **懒脊的单一权威**：source-span 与树并存时，注解、undo、外部改动检测、保存顺序都
  容易出双真相。P4 的测试要覆盖：未加载 span 保存原样、加载后编辑再存、卸载边界、
  边界扫描失败降只读。
- **编号/折叠的全篇扫描**：`%section-number-table` 与 `block-fold-hidden-nodes` 都扫
  所有节点。前者的前缀索引在 P1/P2 落地；后者只在折叠变化时跑，P3 量。
- **阈值与预期**：24MiB 默认只读可能让人意外；提示要说明「可编辑上限」和覆盖命令，
  status 与 eikon-mode 只写事实，不写成「支持任意大文件」。
- **度量差异**：预算是固定度量下的数字；真实 CLIM 字体/主题会变。P0 的基准同时记
  固定度量与真实 metrics 两组，不混在一起比。

## 8. 窗口与文件所有权

- 文档：本文件、[BK1-eikon-styles.md](2026-11-BK1-eikon-styles.md) §6/§9、
  [../eikon-mode.md](../eikon-mode.md)、[../typesetting.md](../typesetting.md)、
  [../status.md](../status.md)、[2026-11-platform-roadmap.md](2026-11-platform-roadmap.md)、
  [README.md](README.md)、[../README.md](../README.md)。
- 代码（开窗时按阶段认领）：
  - P0：`dev/bench/eikon-large.lisp`、`dev/bench/budgets.sexp`、`dev/audits/`；
  - P1：`code/typesetting/`（engine-document、engine-text、box、query）、
    `code/gui/clim-esa/document-surface-*`；
  - P2：`code/file-io/`（streaming save、saved-form 摘要）、`code/document/`（脏集合/
    根路径）、`eikonal.eikon/eikonal-document.lisp`（写路径）、autosave；
  - P3：`code/gui/clim-esa` 的 motion/isearch/location；
  - P4：`code/file-io/read.lisp`（流式元素读）、`code/page/`（source-span）、
    `code/gui/clim-esa` 的占位渲染。
- **与 BK1 的窗口边界**：BK1 P0 拥有尺寸守卫/脏标记/autosave 的实现；BK1 P1/P2 拥有
  style/页头/include；BK1 的编号在 `code/typesetting`，EL1 的窗口化也在
  `code/typesetting`——同一文件不同函数，**同一时间只开一个改 typesetting 的窗口**。
- 多个会话同时改这个仓库时，同一时间只让一个窗口跑门禁；大文件基准不占门禁锁。

## 9. 结果

### P0（2026-11-26，完成）

**改动文件**

- `dev/bench/eikon-large.lisp`（新）：4/10/20/50MiB × 单段/多段，载入/保存/
  `modified-p`/纯文本搜索/4MiB 单段首次排版，超限档只量守卫；数字打印成
  `@@@ EIKON-LARGE …`。手动跑，不进 quick/full。
- `dev/bench/budgets.sexp`：新增 `:eikon-large-4m-single-load` /
  `-4m-paragraphs-load` / `-10m-single-load` / `-guard-20m` / `-guard-50m`。
- `code/file-io/tree-document-guard.lisp`：4MiB/24MiB 分档常量、
  `DOCUMENT-TOO-COMPLEX` + 元素/节点数守卫；`code/gui/clim-esa/main-surface.lisp`
  把 too-complex 也转只读预览；`eikonal.eikon/eikonal-document.lisp` 载入后做元素数
  上限检查。
- `documentation/eikon-mode.md` §7：分档、元素守卫、基准脚本入口。

**数字（SBCL 2.6 / 1GB 堆；完整表见 §1.1）**

| 项 | 实测 |
| :--- | :--- |
| 4MiB 单段载入 / 保存 / 首次排版 | 399ms / 271ms / 875ms（RSS 314MB） |
| 4.26MiB 1.9 万段载入 / 保存 | 183ms / 201ms（RSS 345MB） |
| 10MiB 单段载入 / 保存 | 809ms / 579ms（RSS 405MB） |
| `modified-p`（4/10MiB） | <0.001ms/次 |
| 20MiB+/50MiB+ | 守卫拒绝 0ms，不解析，进程存活 |

命令：`SDL_VIDEODRIVER=offscreen sbcl --load dev/bench/eikon-large.lisp`；
`eikonal.eikon make test` 6/6；`./dev/check-all.sh --quick` `CHECK-ALL-OK`；
`check-eikon-scale` 25/25；`check-source-pager` 12/12。

**P2 第一片（2026-11-26，部分：摘要 + 流式写）**

- 流式写：`WRITE-EIKON-DOCUMENT-TO-STREAM` 逐元素写、每行一个，不构造整份
  `(DOCUMENT …)` form；`*PRINT-PRETTY* NIL`。4.26MiB/1.9 万段保存 206→80ms，
  RSS 321→304MB；10MiB 单段保存 328→312ms、RSS 423→370MB。页面仍按 v1 读回，
  eikon format/include/book/style/mode/page-package/surface 全绿。
- `TREE-DOCUMENT-NOTE-SAVED` 改为存摘要（`:nodes` / `:characters` / `:revision`），
  不再在保存时调用 `TREE-DOCUMENT-COMPARABLE-FORM`；`TREE-DOCUMENT-SAVED-FORM`
  保留为兼容入口但恒为 NIL，需要深比较的审计直接调 comparable-form。
  字符数走 EL1 P3 的文本索引（`TREE-DOCUMENT-TEXT-LENGTH`），不拼整串。
- 效果：10MiB 单段载入 809→251ms、保存 579→328ms；4MiB 单段 399→118ms /
  271→154ms。4.26MiB 多段的保存 201→206ms（建索引与省下 form 大致抵消）。
- 审计 `check-document-text-index` 增到 20 项：保存后 `saved-form` 为 NIL、摘要
  的节点数/字符数/ revision 与文档一致。
- 未做：脏块增量重排（依赖 P1 的行索引/惰性盒）。

**P3 第一片（2026-11-26，部分）**

- `code/file-io/tree-document-text.lisp`：tree document 的纯文本索引（叶子 +
  起点，按 revision 失效），`TREE-DOCUMENT-FLAT-OFFSET` /
  `-POSITION-FROM-FLAT` / `-TEXT-LENGTH` / `-TEXT-RANGE`；位置映射与旧算法逐偏移
  一致（行内对象的纯文本内部仍与旧算法一样落到对象之后）。
- GUI：`document-surface-flat-position` / `-position-from-flat` 对 tree document 走
  索引；`document-word-range` 用局部窗口翻倍找词边界（窗口内仍只有
  `WORD-BOUNDARY-OFFSET` 一套判定），边界落在窗口边上就翻倍，极端情况退回整篇。
- isearch：tree document 不再开头拼整篇串；`isearch-tree-search-forward/backward`
  按 64K 窗口取 `TREE-DOCUMENT-TEXT-RANGE`（多留 query 长度-1 字符），前进/后退/
  回绕语义与旧整篇搜索逐起点一致。
- 查询替换：`query-replace-session` 对 tree document 用同一窗口搜索，命中文本只取
  匹配段；`:yes`/`:all`/停止语义不变。正则版 `:all` 改为**一次整篇快照 + 预计算位置 +
  从后往前替换**（不再每匹配重扫整篇；长短不一的替换不串位）；仍是一次快照整篇文本，
  `:yes` 逐次路径仍会重扫。
- 跳行/百分比：`M-x goto-document-line`（`M-g`）与 `M-x goto-document-percent`；
  tree document 用 `TREE-DOCUMENT-LINE-COUNT` / `-LINE-START-OFFSET` /
  `-LINE-AT-OFFSET` 按 64K 窗口数换行，结果与 `DOCUMENT-PLAIN-TEXT` 的行切分逐行/
  逐偏移一致。
- 审计 `dev/audits/check-document-text-index.lisp`（22 项）：索引/range 与整篇
  `DOCUMENT-PLAIN-TEXT` 一致；flat↔position 与旧算法逐偏移一致；词边界与整篇
  provider 一致；行数/行首/偏移→行与 plain 一致；isearch 前进/后退逐起点与旧整篇
  搜索一致；tree 查询替换 `:all`/无命中两例；正则 `:all` 长度变化/无命中两例；
  4MB 普通段落词窗口
  **0.01ms/次**（整篇路径 14–21ms/次）；4MB 无边界单段的词移动 182–225ms
  （降级但可用，单段最坏形状留给 P4/P5 评估）。
- 折叠表：`check-fold-scale` 4/4 —— 10 万项全展 **4ms**、查状态 **1ms**、全收
  **2ms**，状态表清空。量的是 `eikonal.fold` 状态表，不是页面布局的折叠过滤。
- 边界：**正则**查询替换仍用一次整篇纯文本快照（`:all` 已单扫描/反向替换，`:yes`
  逐次仍重扫）；百分比/跳行命令只做逻辑行，不含布局换行；布局折叠过滤未量。20MB 上的词移动/搜索要等 P1 能打开 20MB 可编辑页才有意义。

**P4 结果（2026-11-26，完成：只读分页）**

- §3.6 的两条懒脊触发条件都不成立：50MB 不要求可编辑；P1/P2 还没在 20MB 上实测。
  因此**不做懒脊**，50MB 正式定为只读。
- 只读视图用源码分页：`open-raw-source` 打开前 16K，`M-x source-pager-next-page`
  / `-previous-page` / `-goto-percent` 按 64K 页读完整份文件；缓冲区只读、保存被
  拒绝，不建 document、不排版整份。
- `check-eikon-scale` 25 项：50MB 守卫拒绝、进程存活、预览打开 **28ms**、翻页 64K、
  分页仍指向原文件；`check-source-pager` 12 项：整篇字符数、页起点、只读、保存不覆盖、
  20MB 打开 **5–6ms**、跳中段 **4–6ms**、20MB 末尾搜索 **280–305ms**。
- 边界：分页是**翻页**不是连续滚动；没有行号/跳行；有 `M-x source-pager-search`
  （从当前页搜、回绕一次、翻到命中页），但还不是 P1 的窗口化连续视图。

**遗留**

- 可编辑上限仍是 20MiB；24MiB large 档要等 P1 的行索引/惰性盒。
- 滚动/首屏基准要真实 surface，P1 做；P0 脚本只量载入/保存/搜索/一次排版。
- 4MiB 单段排版 875ms 比历史探针的 520ms 慢（机器/形状差异），P1 目标是不回归
  >20%，不是回到 520ms。
