# RD8 公式编辑刷新性能

> 状态：`design`（未开工）（2026-12-25 立案；2026-12-25 审查后修订；规划完成，待从 RD8.0 开始）。
> 来源：作者 2026-12-25 在确认完整论文规模/公式密集型文档使用场景后，追问当前交互效率，并要求把优化规划写进 tasks。
> 范围：公式编辑的交互刷新：字符键入/删除、公式结构/变体命令，以及公式密集型完整论文的窗口回归。优先复用现有局部行带重画与 RD1.0 连击合并；不改公式模型、排版结果、文档/页面格式。
> 不做：重开 RD7 的框架层页面/slab 纹理与 scroll-aware present；重写数学排版/公式绘制管线；拆论文或减少公式；用降低绘制质量、关闭 scene/选区/焦点 overlay 来凑数字；换渲染后端作为主方案。
> 历史：旧 RD1「渲染/重画」任务已归档；其 RD1.3 曾记为 done/p95 14ms，但当前公式探针不复现。本任务按当前代码重新立案，不继承旧验收数字。
> 相关：[公式键入探针](../../dev/probes/check-rd1-formula.lisp)、[RD1.0 合并探针](../../dev/probes/check-rd1-refresh.lisp)、[公式账本](bugs/2026-12-21-formula-open-delay.md)、[连续删除账本](bugs/2026-12-25-caret-lag-after-delete.md)、[调试指标](../debugging.md)、[路线图](../roadmap.md)。

## 0. 一句话

把公式内容编辑从「每次改公式都整窗 clear/record/replay/upload」接回「只画变了的行带」，在保留 RD1.0 连击合并、presentation/点击正确的前提下，把 display/inline 公式键入和删除的 refresh/repaint p95 压到 30ms 内；再处理强制整窗的公式结构命令，并对公式密集型完整论文做整窗回归。

## 1. 现状与证据（2026-12-25）

### 1.1 当前测量

- RD1.3 门禁仍是公式键入/删除 refresh **p95 ≤ 30ms**（`check-rd1-formula.lisp`）。
- 当前源码离屏复跑：
  - display 公式连打 30 字：layout p50/p95 = **1ms/1ms**；refresh p50/p95 = **55ms/68ms**。
  - display 公式连删 15 字：layout p50/p95 = 1ms/1ms；refresh p50/p95 = **58ms/155ms**。
  - 同一探针把公式样式设为 `:inline` 的临时复跑：键入 refresh p50/p95 = **58ms/73ms**；删除 p50/p95 = **59ms/65ms**。RD8.0 应把这个变体固化。
  - 结论：p50 已超过 30ms 门禁，p95 达 2–5 倍；这不是偶发 GC 尖刺，也不是只在公式特别大时出现。
- 2026-12-25 审查复跑（同机离屏 `check-rd1-formula.lisp`）：display 键入 **55/67ms**、删除 **61/166ms**，门禁仍红。两次样本的 p95 有波动（原记录 55/68、58/155）；RD8.0 需要固定预热和重复轮次，记录多轮结果，不只报单轮。
- 旧 RD1 归档页记录过 RD1.3「200 段页连打/连删 p95 14ms」，当前探针无法复现。2026-12-21 公式账本在修视觉错位时已注明同一个 RD1.3 性能探针仍红（当时约 77/146ms）。本任务以当前可复现结果为准。
- 最近完成的号编缓存/命令边界重画只改善了正文路径（退格稳态 6–14ms/键；见[连续删除账本](bugs/2026-12-25-caret-lag-after-delete.md)），没有覆盖公式键入/结构命令的刷新。

### 1.2 代码路径

- `com-document-editor-insert` 调 `document-surface-try-inline-object-insert`。字符被行内对象吃掉后，命令处理器直接返回，不再执行 `%document-editor-after-edit`。
- 对象路径自己 `document-surface-invalidate-layout :keep-metrics t`，再调 `document-surface-request-refresh`；输入队列空时，请求落到整窗 `document-surface-refresh`。
- 普通文本编辑走 `%document-editor-after-edit` → `document-surface-repaint-edit`：比较旧/新版面行签名，只重画变了的行带（从版面直接画、不重录整页）。这条路径的稳态退格实测 6–14ms/键。
- `document-surface-repaint-edit` 已经处理行数/行高变化，注释也明确考虑行内对象（公式/图片）编辑和 caret 行；当前对象内容编辑没有接它。
- **连打尾帧的关键交互**：RD1.0 的欠帧标志（`document-surface-refresh-pending-p`）会让 `document-surface-repaint-edit` 直接返回 NIL；而 `%document-editor-after-edit` 在判断队列前就调用 `document-surface-ensure-caret-visible`，后者会重算版面并更新 `*document-surface-previous-layout*`。对象路径若照抄这条收尾，真实连打时中间键会把行带基准从「屏幕最后落帧的版面」覆盖成「最后一键之前」，尾帧又会因 pending 被迫整窗刷新。RD8.1 不能依赖这条默认路径。
- 只改焦点/结构光标（不改变文档内容）的路径走 `document-surface-repaint-inline-object`；注释记录整窗重画在 475 节点页约 70ms。
- 数学层的整窗刷新有两条：`formula-refresh-session-pane` 对公式插入、空公式删除、变体/Tab 直接 `redisplay-frame-pane :force-p t`；更常用的是 `api:refresh-current-pane`（`base/document.lisp`），它对 frame 的**每个 current pane** 强制重画。`structure-refresh` 只是后者的包装，`code/math` 里有 21 处结构命令用它；`code/math` 里共有 22 处直接调用 `refresh-current-pane`（含模板/符号/矩阵、剪贴/退出、编号/重排等）。原文只列 `formula-refresh-session-pane`，P1 会漏掉结构命令真正走的入口。

### 1.3 规模不是这条路径的根因

作者完整论文约 **7,398 节点 / 2,552 个公式对象 / 142 个编号 display 公式 / 170,098 字符纯文本**，`.eikon` 约 0.5MiB；仍远低于 eikonal 的打开/元素上限，也没有触发惰性盒的文本门槛。公式键入慢是单条公式每次改动的刷新机制，公式多只会放大首次排版和结构编辑成本，不会让单条公式键入更慢；完整论文的整窗 p95 尚未测（见 RD8.4）。

### 1.4 测量注意

`check-rd1-formula.lisp` 直接调用 surface 函数，不含真实键盘队列。RD1.0 在真实 SDL 连打时会合并到队列空后的最后一帧，因此「每键都 55ms」并不完全等于真实打字体感；但落帧的那一帧仍要付整窗刷新的钱，单键/停顿也会。RD8.0 必须补真实 SDL 键盘 burst，量按键到落帧的 p50/p95 和队列积压，不能只拿直接调用数字下结论。

## 2. 目标与非目标

### 2.1 目标

- display/inline 公式的字符键入、删除：对现有直接探针和真实 SDL burst 都测；先满足 refresh/重画 **p95 ≤ 30ms**（旧 RD1.3 门禁）。若要把公式编辑作为高频操作，再评估 16–20ms 的长期舒适目标。
- 公式结构/变体命令（分数、根号、上下标、矩阵、变体循环、删除等）不再为一次局部公式变化强制整窗重画；真正改变页面/主题/session 的仍保留 full refresh。
- 不牺牲公式焦点、选区、子式点击、undo/redo、折行、滚动、底部信息栏、presentation/accept 的正确性。
- 对公式密集的完整论文建立首次布局、含公式正文段键入、display 公式编辑、结构编辑的可重复基准；有证据后再决定缓存/惰性盒。
- 失败时明确回退整窗刷新；不引入双刷新、不吞掉最后一帧。

### 2.2 非目标 / 不做

- 不改 eikonal.math 公式模型、TeX 间距、数学布局语义、文档/页面格式。
- 不重开号编缓存、正文删除、滚动 blit（已另行处理/另案）；不把 RD7 的页面/slab 纹理、scroll-aware present 拉进本任务。
- 不拆论文、不减少公式、不调整文档规模阈值来绕过；不在没有 profile 前降低惰性盒阈值或改类型系统。
- 不降低公式绘制质量、不关闭 scene/选区/焦点 overlay、不用「只画 caret 不画正文」这类牺牲交互的捷径。
- 不把绘制搬到非 frame 线程；保持 CLIM 绘制/线程规则。
- 不在 RD8.1/8.2 之前先做公式 glyph/AA 缓存；先接线局部重画，有必要再 profile 和缓存。

### 2.3 预期改动面（建议边界）

预计只碰 GUI surface 和命令收尾，以及 math 层的刷新调用方式：`document-surface-object-input.lisp`、`document-surface-repaint.lisp`、`document-surface-paint.lisp`（仅 presentation/绘制口径需要时）、`document-surface-motion.lisp`、`document-editor-commands.lisp`、`document-surface-inline-object.lisp`（仅焦点/回归对照）、`code/gui/clim-esa/base/document.lisp`（公开刷新入口）、`code/math/structure.lisp`、`code/math/input-mode.lisp`、`code/math/typed-input.lisp`、现有公式探针。默认不改 `code/typesetting`、`code/document`、公式模型或页面格式；开工前核对当前工作树和最近提交。

## 3. 设计与实现口径

### 3.1 关键原则

- 一次公式内容编辑只发生一次重画请求：保留 RD1.0「输入队列非空只置 pending、队列空才落帧」；队列空时优先 `document-surface-repaint-edit`，失败/无 retained content 回退 `document-surface-request-refresh`。**队列空时不能仅因 `refresh-pending-p` 为真就一律回退整窗**：连续键入的尾帧是用户唯一看到的一帧，必须能对「屏幕上最后落帧的版面」做行带重画，不能拿被中间键覆盖掉的版面当基准。
- 仅焦点/结构光标变化仍走对象局部重画；内容变化（宽度/高度/折行可能变）走行带重画，不用 `document-surface-repaint-inline-object` 处理内容变化。
- 保持 `:keep-metrics t`，让段落缓存只重排被改的段落；不要把整页 layout 失效扩展成全篇重算。
- 命令收尾统一：invalidate layout 之后的 ensure-caret-visible、mark 清理、编辑器底栏/状态、聊天 caret activity 等不能因为「对象吃掉键」而漏掉；也不能每次多刷一个 pane 而形成新瓶颈。
- **presentation/输出历史是硬约束**：当前 `document-surface-repaint-edit` 的行带重画不收集 presentation segments（band 模式下 `*presentation-document*` 为 NIL；只有整帧才 `note-pane-presentation-segments`）。主点击路径很多是走 layout 命中，但块折叠指示、CLIM presentation/accept、审计可能读到旧段。旧 RD1 已记录「把整窗 REFRESH 换成 REPAINT-RECT 会让后续行/presentation handle 过期」。这条警告不一定阻塞方案，但 RD8.1 必须专门验证；若 segment/accept 会过期，要先补 band segments 更新/失效，或保留更保守的回退，不能静默接受 stale presentations。

### 3.2 内容编辑接入局部重画（P0）

- 把「对象内容编辑后的收尾」抽成与文本编辑共用的内部 helper；`document-surface-try-inline-object-insert` / `-delete` / `-kill`（以及会改变公式尺寸/折行的其他对象内容命令）调用它，不再各自发起 `request-refresh`。
- 范围核对：buffer 前端 `eikonal.editor.base:com-insert-item` / `com-delete` 也直接调用 inline-object 编辑后 `refresh-current-pane`，不经 document surface 的 helper。RD8.1 开工前确认 `.eikon` 公式编辑是否会走到它们；会就走同一 helper，不会就在本页写明排除并留探针证明。
- helper 的尾段与 `%document-editor-after-edit` 对齐：先判断输入队列；队列非空只置 pending；队列空先试 `document-surface-repaint-edit`，返回 NIL 再回退 full refresh。不要同时在对象函数和命令处理器里重复刷新。
- 先解决尾帧基准：要么在整窗/行带落帧时保存最后一次画到屏幕的版面（或等价的版本身份和行签名）作为 band 依据，要么证明对象路径在队列 pending 时不重算/覆盖旧版面。无论哪种，RD8.0 或 8.1 必须用虚拟 pending 的单测和真实 SDL burst 证明尾帧是行带重画而不是整窗刷新；尾帧失败回退 full 也要计数并暴露，不能静默算绿。
- 先只改 `insert` 做 A/B；确认 display/inline 的 p50/p95 改善且没有 presentation/状态栏/点击回归后，再统一 `delete`、`kill`、`newline` 等路径。
- 行带来自旧/新版面的行签名比较（`document-surface-edit-band`），必须覆盖：display 公式由 inline 变高（分数/矩阵）、行数增减、软换行、滚动夹紧、公式在视口边缘；band 过大、无 retained content、旧版面缺失时回退整窗。
- 验收重点：display/inline 键入删除；公式焦点子格/选区、点击公式/链接、块折叠标记、底栏行号/%/修改标记、undo/redo、RD1.0 连击合并。公式 focus/hint 若在正文带之外，也要确认仍刷新。

### 3.3 强制整窗入口收口（P1）

- `formula-refresh-session-pane` 的 `redisplay-frame-pane :force-p t` 是安全但重的兜底。把「只改变某一个公式/段落」的调用点改走 surface 的增量入口（优先复用 3.2 的 helper/request-refresh）；真正需要重绘整页的（换 session、主题/字体/宽度变化、页面级状态）保留 force。
- `structure-refresh` 和 `api:refresh-current-pane` 是结构命令真正走的整窗入口：前者只是后者的包装，后者会重画 frame 的所有 current pane，比单文档窗格还重。优先改 `structure-refresh` 或增加一个 surface 增量入口，让 21 处结构命令调用点统一受益，不要逐条改；不要改全局 `refresh-current-pane` 的默认语义（其他调用点仍需要所有 current pane）。先给每个调用点实测，区分公式局部变化和页面级变化。
- 边界：math 层不应直接依赖 GUI 私有函数；如需新 hook，放在 editor surface 的公开入口或已有回调协议上，保持包依赖方向，避免循环加载。
- 范围候选：公式插入/删除、结构编辑（分式/根号/上下标/矩阵等）、变体循环、Tab 变体切换。先测每个命令的当前耗时与「是否真的需要整页」，不要全部一刀切。
- 入口清单：`formula-refresh-session-pane` 当前调用点是公式插入（`insert-formula-at-caret`）、空公式删除（`formula-editor-delete-formula`）和变体循环/Tab（`formula-refresh-after-variant`）；结构命令主要走 `structure-refresh` → `refresh-current-pane`。RD8.2 先逐点列出实测和保留 force 的理由，不能只按「结构/变体」统称。
- 真实 SDL burst：新增/扩展手动探针，在公式编辑态经真实 key-down/key-up 连打/连删，记录按键→落帧 p50/p95、自动重复和队列积压；与直接调 surface 的 RD1.3 数量并列，不用一个代替另一个。

### 3.4 绘制/记录缓存（P2，按 profile）

- 只有在 RD8.1/8.2 后仍 >30ms 才做。先拆分 refresh 的 clear、record、replay/upload、公式绘制/AA、GC；layout 目前约 1ms，不是首要嫌疑。
- 有证据后再做：缓存 glyph outline/AA mask、子表达式度量/盒、未改公式的绘制结果；避免公式密集段落为改一个公式重画/重录整段的所有公式。减少每键分配和 GC；缓存 key 要含字体/主题/scale 等失效条件。
- 若局部重画本身 band 很大（公式高度变化跨很多行），优先验证 band 范围/裁剪/回退策略，而不是先加绘制缓存。
- 不打开「编辑时降质预览」，除非普通路径无法达标且用户明确接受；本任务默认保持渲染质量。

### 3.5 公式密集整篇与测量口径

- 指标至少包含：layout ms、full refresh ms、局部重画 ms、按键→落帧 ms、刷新/合并次数、p50/p95、alloc/key、GC 次数。现有 `*document-surface-last-layout-ms*` / `*document-surface-last-refresh-ms*` 只在完整刷新时更新；改走局部重画后需新增/明确指标，否则探针会读到旧值。
- `check-rd1-formula.lisp` 的 `%measure` 现在只读 `*document-surface-last-refresh-ms*`。RD8.0 必须让探针同时记录 full refresh 次数、band 重画次数和耗时；接受路径出现整窗 fallback 或读到旧指标时判红，不能只比较一个可能来自上一次整窗刷新的毫秒数。
- 完整论文（约 2,552 公式）的基准：首次打开/可交互时间、含公式正文段键入、display 公式编辑、结构编辑。图片/资产路径要能解析（手边的 `.eikon` 副本可能缺 `figs/`）；不把论文或图片资产加进仓库。
- 只有当完整论文的首次/结构布局仍慢时，才评估每公式度量/盒缓存、按公式/对象密度触发惰性段/盒、标题/公式 label map 缓存等；每个都要有 profile 证据和规模上限，不直接改全局阈值。
- 固定本机环境、字体、theme、scale 才能比较 p50/p95；不同机器/缩放不直接比数字。GUI 变化要有真实窗口或离屏 frame 证据，纯层 layout 通过不等于交互完成。

## 4. 切片与出口

按顺序推进，一次一个切片；无并行切片。RD8.1 先只做字符插入 A/B，再推广；每个切片完成后把结果写进 §5。

| 阶段 | 内容 | 依赖 | 出口 |
| :--- | :--- | :--- | :--- |
| RD8.0 基线/测量 | 补 inline 变体、局部重画 vs full refresh 计时、真实 SDL 公式键入 burst；用虚拟 pending 和真实队列记录 full/band 次数与按帧耗时；确定尾帧 band 基准方案与 A/B 口径；不改产品行为（除探针/计时）。 | — | 可重复基线；明确先满足 30ms 门禁；能对比局部重画与整窗；能复现 pending 尾帧问题。 |
| RD8.1 内容编辑局域重画 | 按 3.2 把对象内容编辑收尾统一到局部行带重画；先解决尾帧基准；处理 presentation/状态栏/caret；保留 RD1.0 合并与 full 回退；先 insert 后 delete/kill。 | RD8.0 | display/inline 键入/删除 p95 ≤30ms（直接探针）；真实 SDL burst 的落帧 band 重画 p95 ≤30ms、连续键入尾帧不落回整窗、按键→落帧另记；点击/presentation/折叠/选区/undo/底栏无回归。 |
| RD8.2 公式结构命令 | 按 3.3 逐点收掉局部命令的强制整窗 force（`structure-refresh`/`refresh-current-pane` 的结构命令、变体/Tab、公式插入/删除，先列入口清单）；math 层走 surface 增量入口；保留真正整页的 force。 | RD8.1 | 范围内每个命令不再强制整窗，有前后 p95/alloc/GC 记录；目标 ≤30ms，超门禁需给出分解和下一步；视觉/accept 无回归。 |
| RD8.3 绘制/缓存（条件） | 若 8.1/8.2 后仍 >30ms：profile 并按证据缓公式绘制/盒/AA；减少 alloc/GC。 | RD8.1/RD8.2 | refresh/绘制 p95 ≤30ms 且 alloc/key、GC 记录；若无必要，记录「未启用」的理由。 |
| RD8.4 公式密集整窗回归 | 完整论文的首次布局、含公式正文段键入、公式编辑、结构编辑；必要时做每公式缓存/惰性段/盒（先 profile）。 | RD8.1–8.3（至少 8.1） | 基准与目标记录；公式键入 p95 ≤30ms；无规模回归；如需后续优化则另立切片，不在本任务暗扩。 |

**总体验收**：display/inline 公式键入/删除直接探针 p95 ≤30ms；真实 SDL burst 的落帧 band 重画 p95 ≤30ms、连续键入尾帧不落回整窗，按键→落帧 p50/p95 记录且不劣化；结构命令不再付强制整窗的钱；完整论文整窗基准记录；`make test`、`make test-fast`、相关手动探针通过；无点击/presentation/折叠/选区/undo/底栏回归。

## 5. 实现记录

（未开工；待从 RD8.0 开始按切片填写。）

- 每个切片写：改了哪些文件、跑过哪些命令/探针、p50/p95/alloc/GC 数字、前后对比、未解决风险。
- 结果写回本节，不把结果只写在任务索引里。

## 6. 风险与未决问题

- **Presentation/输出历史**：行带重画不收集 presentation segments；旧 RD1 明确警告过替换整窗刷新会让 presentation handle 过期。RD8.1 必须先验证主点击、CLIM accept、块折叠/审计；若会 stale，需补 band segments 更新/失效或保留保守回退。不能靠「主点击走 layout」就默认所有消费者安全。
- **连续键入的尾帧基准（关键）**：`refresh-pending-p` 让 `repaint-edit` 拒绝；`%document-editor-after-edit` 的 ensure-caret-visible 又会覆盖上一版面。照抄它的 helper 会让真实连打尾帧回退整窗，且 band 只差最后一键。RD8.1 前必须定下「屏幕最后落帧版面」的基准和指标，不能只用直接探针的孤立按键验收。
- **高度/折行**：display 公式变高、行数增减时 band 可能很大；滚动夹紧、后续行移动、视口裁剪需验证；band 过大或无 retained content 的 fallback 要可复现。
- **命令收尾**：对象吃掉键后不走 `%document-editor-after-edit`；漏 ensure-caret-visible/底栏/聊天活动会出错，每键多刷一个 pane 又会造成新慢点，需要测。
- **跨包边界**：math 层强制刷新与 GUI helper 的调用方向；避免 math→GUI 私有依赖/循环加载；保留已有公开刷新协议。
- **漏掉的整窗入口**：`refresh-current-pane` 会重画 frame 的所有 current pane；`structure-refresh` 和 21 处结构命令都走它。P1 只盯 `formula-refresh-session-pane` 会误判「结构命令不再强制整窗」。已把入口和公开 API 边界写入 §1.2、§3.3、RD8.2。
- **测量失真**：直接 surface 探针不同于真实键盘（RD1.0 合并）；`last-refresh-ms` 在局部重画后不更新；真实窗口的字体/theme/scale/GC 影响数字。需要两套指标、同机同设置比较。
- **完整论文**：首次布局/结构编辑预算尚未量；论文资产不在仓库里；图片加载/系统字体可能影响，先基线后改阈值。
- **目标取舍**：30ms 是现有门禁，不是舒适线；若用户把公式编辑作为高频操作，可讨论把长期目标提高到 16–20ms，但先达标再收紧。
- **历史**：旧 RD1.3 的 14ms 与当前 55–73ms 不一致；不要用旧数字验收。本任务不追责历史，只以当前可复现结果为准。

## 7. 证据与入口

- 当前公式探针：[check-rd1-formula.lisp](../../dev/probes/check-rd1-formula.lisp)（display；目标 p95 ≤30ms）。inline 变体目前是本次排查的临时复跑，RD8.0 应固化。
- RD1.0 合并探针：[check-rd1-refresh.lisp](../../dev/probes/check-rd1-refresh.lisp)。
- 完整论文核对：2026-12-25 的本地副本是 eikonal 仓库外的 `../main_v2.eikon`（528,477 bytes，SHA-256 `bfb4361be94dd14e93e934667d632042b88ab51d16308e226fcc21f47e73151b`）。仍需确认 `figs/` 等资产路径和 7,398 节点/2,552 公式的计数口径；论文和资产不入库。
- 正确性回归候选：[check-formula-retained-translation.lisp](../../dev/probes/check-formula-retained-translation.lisp)、[check-formula-surface-move.lisp](../../dev/probes/check-formula-surface-move.lisp)、[check-formula-key-path.lisp](../../dev/probes/check-formula-key-path.lisp)、[check-inline-formula-caret.lisp](../../dev/probes/check-inline-formula-caret.lisp)、[check-caret-display-formula-up.lisp](../../dev/probes/check-caret-display-formula-up.lisp)、[check-display-formula-script-cells.lisp](../../dev/probes/check-display-formula-script-cells.lisp)、[check-formula-focus-script.lisp](../../dev/probes/check-formula-focus-script.lisp)。
- 相关源码：[document-surface-object-input.lisp](../../code/gui/clim-esa/document-surface-object-input.lisp)、[document-surface-repaint.lisp](../../code/gui/clim-esa/document-surface-repaint.lisp)、[document-surface-paint.lisp](../../code/gui/clim-esa/document-surface-paint.lisp)、[document-surface-motion.lisp](../../code/gui/clim-esa/document-surface-motion.lisp)、[document-editor-commands.lisp](../../code/gui/clim-esa/document-editor-commands.lisp)、[document-surface-inline-object.lisp](../../code/gui/clim-esa/document-surface-inline-object.lisp)、[structure.lisp](../../code/math/structure.lisp)、[input-mode.lisp](../../code/math/input-mode.lisp)。
- 指标口径：[debugging.md](../debugging.md)。公式账本：[2026-12-21-formula-open-delay.md](bugs/2026-12-21-formula-open-delay.md)（视觉错位已修，文末记录 RD1.3 性能探针仍红）。
- 旧 RD1 已归档，历史查 git：RD1.3 曾记 done、200 段页 p95 14ms；当前源码不能复现。

## 8. 审查（2026-12-25）

**结论**：方向成立，基线确认仍红；但 §3.2 按现写法把对象路径接到 `%document-editor-after-edit` 的收尾，不能解决真实连打尾帧。RD8.0 必须先补足探针，RD8.1 开工前定下尾帧 band 基准。状态仍为 `design`。

- 复跑：`make test` 388 项 0 失败；`make doc-refs` 通过；NB1 模型 39、Loom 模型 16、NB1 frame 23、NB3 UI 10 全通过。`check-rd1-formula.lisp` 仍红（55/67ms、61/166ms）。这些验证的是当前离屏页面，不替代真实键盘。
- 尾帧：欠帧标志会让 `repaint-edit` 返回 NIL，且中间键的 `ensure-caret-visible` 会覆盖上一版面；照抄收尾会把尾帧打回整窗。已写入 §1.2、§3.1、§3.2、§6 与 RD8.0/8.1 出口。
- 测量：`check-rd1-formula.lisp` 现在只读 `*document-surface-last-refresh-ms*`；已要求 RD8.0 记录 full/band 次数、band 耗时，并对整窗 fallback 判红。
- 范围：补上 buffer 前端 `com-insert-item`/`com-delete` 的排除核对，以及公式插入/删除、Tab/变体这些真实 force 入口；另发现结构命令的主入口是 `structure-refresh` → `refresh-current-pane`（会强制重画所有 current pane），原文只列 `formula-refresh-session-pane`。这两条整窗路径都写入了 RD8.2，要逐点列清单。
- 证据：完整论文本地副本的路径/大小/哈希已记入 §7；p95 单轮波动已记入 §1.1，RD8.0 需多轮。
- 本次只改任务页与索引，未改生产代码。
