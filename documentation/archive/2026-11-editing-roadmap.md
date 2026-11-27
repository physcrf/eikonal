# 编辑面路线（Q3，Genera 线）

> 状态：**已清空（2026-11-26）**：没有未完成的路线图项。G1/G2a/G2b/G3s/G4/G5
> 已完成，G6 已归档；G3 按 decisions 取消，不再作为待办。以下保留完成记录、决定与
> 止损理由。
> 2026-11-10 从 [2026-11-engineering-roadmap.md](2026-11-engineering-roadmap.md) 拆出（原 §6）。
> Q3 是编辑面本身；Q2（验证可信、失败可见、面积机制）在
> [2026-11-engineering-roadmap.md](2026-11-engineering-roadmap.md)，两者共用一条并发预算：一条承重线 +
> 一个并行位。本文只写候选、判据、依赖与止损；能力事实仍归 [status.md](../status.md)。
> 
> Genera 值得偷的不是「再做一个 Lisp OS」，而是三个赌注：**presentation 是通用接口、
> 镜像是可检查的活对象、用户是程序员**。Q3 把它们兑现成编辑面上的四件事：类型化参数、
> 块 presentation、按 path 的增量重画、agent 用同一套 handle 指对象。

## 1. 排序与依赖

| 序 | 项 | 规模 | 判据 |
| :--- | :--- | :--- | :--- |
| G1（✅ 2026-11-26） | 类型化参数读取（`accept`） | 1 周 | 声明类型不再退化成字符串；至少 6 类可指认 |
| G2a（✅ 2026-11-26） | 命令接受块路径参数 | 1–2 天 | 至少 3 个命令接受块参数，非法 path 有诊断 |
| G2b（✅ 2026-11-26） | 块/单元格成为 presentation | 1 周 | 表格/单元格/标题有类型、命令菜单、`C-h` |
| G3s（✅ 2026-11-11） | 增量重画先摸 CLIM（spike） | 2–3 天 | 一页记录：改了哪些调用点、耗时对比、CLIM 做不了什么 |
| G3（⏸ 2026-11-11） | displayer/identity 的增量重画 | 2–3 周（spike 后定） | 按 path 失效；不再新增 revision/几何缓存键 |
| G4（✅ 2026-11-26） | documentation 作为对象槽 | 3–5 天 | 稳定命令/模式/face/kind 100% 可 `C-h` |
| G5（🟡 第一片 2026-11-11） | agent 作为 presentation 客户端（跨仓） | 1 周 | agent 能用 path 选中块；同一命令三端同参 |
| G6 | 格式 profile 与 source/document 双模式（Markdown 第一例） | ✅ 2026-11-25 | 已归档；见 [archive/2026-11-G6-format-profile.md](2026-11-G6-format-profile.md) |

**依赖**：G1 → G2a → G2b；G3s 等 Q2-A2 的缓存分类；G3 的规模由 G3s 定；G4 独立；
G5 等 G1 与 G2a。G6 已归档（2026-11-25）。
更省冲突。

**出口**（这条线做完是什么样）：

1. 新增用户可见功能都必须过 §4 的四问，或写明为什么不过；
2. 命令参数不再静默退化成字符串；
3. 表格/代码块能按 path 增量重画，且没有新增 revision/几何缓存键；
4. agent 与鼠标对同一命令给同一参数类型。

**止损**：G3s 若证明自建 displayer 只是把 CLIM 的 output record 重写一遍，砍掉 G3；
G1 若 6 类里有 3 类做不出来，先收回四类（integer / mode / member / completion），不硬推。

## 2. 各项

### G1 把 `accept` 做通，参数读取只有一条路

**问题**：`read-command-arguments` 从 `climi::*command-parser-table*` 拿到呈现类型，
却用 `parse-command-argument` 手写 `string` / `integer` / `mode` / `member` /
`completion` 分支，其余退化成字符串；0.4.1 还有 8 处 `CLIM ACCEPT` 换成了
`read-minibuffer-line`（dired 6、rich-text 2）。类型是声明式的，读取器是 switch。

**动作**：迷你缓冲支持一小撮 presentation 类型（buffer、path、command、mode、integer、
document-position/block）；`read-command-arguments` 改为走 `accept`；dired/rich-text
换回。**判据**：声明类型不再静默退化成字符串（有检查）；至少这 6 类能指向活对象；
M-x 与鼠标对同一命令给出同一参数类型。

**第一片（✅ 2026-11-11）**：参数解析不再有「读不出就当字符串」的兜底。实际声明的
类型先收齐——7 条带参命令：integer / member / or / mode / minor-mode / keyword 都能
解析；三个 presentation 类（`rich-text-run` / `chat-message-presentation` /
`help-link`）列为 `+PRESENTATION-ONLY-ARGUMENT-TYPES+`，M-x/agent 输入直接报
「只能从界面上的对象取得」而不是硬塞字符串。顺手修了 `split-window` 的
`direction`：原来声明 `keyword`，M-x 输入 "vertical" 得到字符串，函数里
`(eq direction :vertical)` 永远假；改成 `(member :horizontal :vertical)`。
审计 `check-command-argument-types` 枚举所有声明并断言「可解析或 presentation-only」，
未知类型（如 `pathname`）必须报错。buffer / path / command / document-position /
当时 block 还没有命令在用，等 G2a 接块参数时一起加。

**第二片（✅ 2026-11-11）**：类型派发改成**按符号名**比较（`string` / `integer` /
`mode` / `minor-mode` / `keyword` / `path` / `command` / `buffer` / `block`），不再要求
声明符号恰好属于 `eikonal.editor.base` 包；新增三类解析：

- `path`：`UIOP:PARSE-NATIVE-NAMESTRING`；
- `command`：按名字在用户命令表里找，找不到报错；
- `buffer`：需要 frame，按名字在 `FRAME:BUFFERS` 里找；没有 frame 时明确报错
  （而不是静默字符串）。

`document-position` 与 `document-table-cell` 暂缓，理由：前者需要「行列 → 路径」的
映射，tree 文档没有统一行列（只对 text 文档成立）；后者在树文档里不是节点——markdown
表格是 codec 的 `:table` 块（header/rows 存在属性里），没有可寻址的 cell path。
等 G2b 的 presentation 提供对象句柄后再接，不硬做假类型。

**第三片（✅ 2026-11-26，验收固化）**：从历史取回并更新手动审计
`dev/audits/check-command-argument-types.lisp`。当前 28 条参数声明全部有归属：
6 条文本可解析（string / integer / keyword / member / or / completion）、19 条节点
presentation 类型走 `accept`（block / heading / list-item / code-block / link /
table-cell 等由 handle 解析回节点）、3 条 presentation-only；未知类型 0。审计同时
断言 integer / mode / minor-mode / path / command / buffer 解析成**活对象**（不是
字符串），未知类型与 presentation-only 都明确报错。`document-position` 仍按
[decisions.md](decisions.md) 暂缓（tree 文档没有统一行列），不假装支持。
另修 `(or ...)` 参数解析在失败分支上误记一条错误日志的噪音。

### G2a 命令接受块路径参数

**问题**：命中测试已经返回块 path，但命令参数没有块/单元格类型，「删这一行 / 复制
这个单元格」只能靠光标位置或字符串；这是 G2b 的前置，不依赖 printer。

**动作**：加 `document-block` / `document-table-cell` 参数类型（读 path，解析成块
对象），先给 3 个命令接上。**判据**：至少 3 个命令接受块参数；非法 path 有诊断；
键盘与 M-x 同参。

**第一片（✅ 2026-11-11）**：`block` 参数类型——`PARSE-COMMAND-ARGUMENT` 收
`:DOCUMENT` 上下文，把 "1" / "1.0" 这样的路径解析成块节点（越界/非数字/负数/空串/
不是块都有诊断，没有 document 上下文也明确报错）。`read-command-arguments` 从当前
surface 取 document，agent 路径从 frame 取。三个命令接上：`copy-block`
（复制块文本）、`describe-block`（报 kind/子节点/首行）、`mark-block`（把选区设成
整个块，只支持顶层）。审计 `check-block-arguments` 11 项。`document-table-cell`
按 [decisions.md](decisions.md) 暂缓（树模型没有可寻址的 cell path）；键盘/鼠标
同参已由 G2b 的 presentation 兑现。

**验证（✅ 2026-11-26）**：手动审计 `dev/audits/check-block-arguments.lisp` 取回并按
统一 presentation 脊柱更新后 19/19 通过：路径解析回同一个块、越界/非数字/负数/空串/
非块都有诊断、agent 路径同参、三个命令 `:agent-callable`、非 recording 流不记 presentation、
悬停高亮策略与 `C-h .` 命令绑定。`document-table-cell` 仍按 decisions 暂缓。

### G2b 块/单元格成为 presentation

**问题**：`present-inline-object` 只覆盖公式/图片/链接；表格、单元格、标题、代码块
有 `block-box`、有路径、有命中，但不是 presentation type，所以「删这一行 / 复制这个
单元格 / 转成 CSV」没有统一的命令入口。

**动作**：`define-document-presentation`（类型、printer、命令、describe、face），
把 G2a 已经接上的 path 接过来；先做 `:table` / `:table-cell` / `:heading` /
`:code-block`。**判据**：指着表格右键/`C-h`/M-x 解析到同一个 presentation；至少 3 个
命令接受块参数；键盘、鼠标、agent 用同一个 handle。

**勘查（2026-11-11）**：排版层的块只有 `block-box`（`path` / `block-kind` /
`language` / 几何），**没有节点对象**；`paint-block-frame` 也只拿得到 box。所以
presentation 的 handle 有两个选法：

1. **path 作 handle**（倾向）：`(with-output-as-presentation ... path 'document-block-path)`，
   translator 用当前 document `DOCUMENT-NODE-AT-PATH` 解析成节点再调 G2a 的命令；
   与键盘/M-x 的路径参数是同一个指称。
2. 给 `block-box` 加 node 槽（或让 surface 在绘制前把节点塞进 box）：更直接，但把
   「几何」和「文档」两层的耦合再加一层。

下一片从 1 开始，先给 `:code-block` 记录 presentation + 一个 `describe-block` 的
translator，再铺到表格/标题。

**第一片（✅ 2026-11-11，path 作 handle）**：

- `document-block-path` presentation type 定义在 `base/block-presentation.lisp`；
- `PAINT-BLOCK-FRAME` 画框前先 `PRESENT-BLOCK-PATH`（对象是路径 vector）；
  只在 recording stream 上记，raster 输出流不记（`STREAM-RECORDING-P` 为 NIL，
  与 `PRESENT-INLINE-OBJECT` 的约定一致）；
- 右键块 → `document-block->describe-block` translator：translator 用当前会话的
  document 把路径解析成节点再交给 `describe-block`，与 M-x 的路径参数同指称。

**补充（同日）**：`BLOCK-NODE-FOR-PATH` 把「路径 → 块节点」的解析抽成一个函数，
M-x 的 `(block 'block ...)`、右键 translator 与 `mark-block` 共用它；审计
`check-block-arguments` 直接断言它解析回同一个块、越界/非块都有诊断（14 项）。

**记录守卫（✅ 2026-11-11）**：`check-block-arguments` 在 raster 流上调用
`PRESENT-BLOCK-PATH`，断言「非 recording 流不记也不报错」（15 项）。这覆盖了
`PAINT-BLOCK-FRAME` 里记录调用的守卫分支；**直接**断言「记录下来的 presentation
能指回块」仍需离屏 frame + 遍历 output history——两次尝试（`/tmp` 与工作区脚本）
都卡在 frame 启动/teardown，暂时不做，靠 `document-surface` / `chat-surface` 的
真实 frame 审计覆盖「记录时不出错」。

**C-h 与 kind 铺开（✅ 2026-11-11，2026-11-16 改成命令）**：`C-h .` 报**光标所在块**
（`com-describe-block-at-caret`；与右键、M-x 同一个 `describe-block` 语义）。它**不再**是
presentation translator：这套 CLIM 的 translator 只接受**一个**手势，`((#\h :control) (#\.))`
这种序列会被原样存下来，之后被 `EVENT-MATCHES-GESTURE-NAME-P` /
`GESTURES-FOR-POINTER-DOCUMENTATION` 当成手势名去查——鼠标划过块就在迷你缓冲里报
「... is not a valid gesture name」（2026-11-11 加的那条从没生效过，2026-11-16 改掉）。
记录仍发生在 `PAINT-BLOCK-FRAME`，所以 `:code` / `:table` / `:quote` / 标题等所有块 kind
都自动有 presentation——不需要逐 kind 铺。`:table-cell` 仍不可寻址（markdown 表格是 codec 的 `:table` 块，不是
节点），等树模型给单元格路径后再接。

**记录夹具的第三次尝试（2026-11-11）**：学会了收尾——`sb-ext:exit :code 0 :abort t`
绕开 SDL teardown（platform-same-source 也这么做）；`with-output-to-output-record` +
`standard-sequence-output-record` 能捕获文本输出记录，但块 presentation 没有出现在
记录树里，直接调 `present-block-path` 反而卡住。结论：**不在此环境里做记录夹具**，
`PAINT-BLOCK-FRAME → PRESENT-BLOCK-PATH` 的守卫已有 raster 断言，真实 frame 的绘制
由 document-surface/chat-surface 审计覆盖。

**暂缓**：`document-block-path` 的 `accept`（把 presentation 当作命令参数交回）——
  迷你缓冲上的 CLIM `ACCEPT` 路径不可用，等 G1 的 accept 路线；理由与触发条件记在
  [archive/decisions.md](decisions.md)。

**表格单元格（✅ 2026-11-26）**：`document-table-cell` 不再暂缓。CP2/UD2 之后
Markdown 表格的单元格是真正的 `:table-cell` 块节点（路径如 `0.0.0`），
`node-presentation-kind` 给出 `:table-cell` presentation，`parse-command-argument`
现在也认识 presentation 类型：M-x 点选、文本/agent 给路径都解析回同一个节点
（`table-insert-row` 等命令已验证）。`check-block-arguments` 24 项覆盖该路径，
`heading` 等其它 presentation 类型同理；`document-position` 仍按 decisions 暂缓。

### G3s 先摸 CLIM 的增量重画（spike）

**问题**：现在几乎全是 `redisplay-frame-pane :force-p t`（`windows-ops`、
`document-surface-paint`、`completion`、`dired` 都是），只有 `ai-status-bar` 用了
`:incremental-redisplay t`。CLIM 的 output record + `display` 函数 + 唯一 id 本来
就是干这个的；不先量就自建 displayer，等于在 CLIM 之上再养一套失效系统——正好重演
G3 要治的「缓存键越堆越多」。

**动作**：拿表格块做切片：给它稳定的 output record id，改成 CLIM 增量重画，量
「整屏重画 vs 增量」的时间与改动面。**判据**：一页记录（改了哪些调用点、耗时对比、
哪些情况 CLIM 做不了）；并据此决定 G3 是「用 CLIM」还是「自建 displayer」。

**切片记录（✅ 2026-11-11）**：
[archive/2026-11-archive-batch2.tar.gz](2026-11-archive-batch2.tar.gz)。
现状：45 处 `redisplay-frame-pane` 里 42 处 `:force-p t`，只有 info/ai-status 用
增量；document surface 靠 clip band + 矩形裁剪，20k 行只画视口 61ms、缓存命中 0ms。
结论：版面已经很便宜，贵的是「画」；只对表格块做一次切片，**每步降不到 30% 就
止损砍掉 G3**；文本行不拆 record。开放问题（presentation 记录在增量重画下的行为、
路径 id 失效语义、多窗格）写在记录里。

### G3 displayer/identity 的增量重画（已取消，2026-11-26 清空路线图）

> 2026-11-11 按 decisions 暂停；2026-11-26 清空路线图时正式取消，不再等待真实窗口
> 测量。以下保留问题/动作/判据作为历史记录，需要时再单独立项。

**问题**：这两天的两个 bug 是同一个病——框架在猜「什么变了、什么可见」：输入框按
`document-revision` 缓存，但 revision 到事务提交才动；表格按行高猜「放不放得下」，
而整张表就是一行。缓存键于是越堆越多（revision、epoch、annotation-key、width、
clip-band、whole-lines）。

**动作**：按 G3s 的结论二选一——用 CLIM 的 output record + 稳定 id 收掉 `force-p t`
调用点，或自建 `display-node` / `update-displayer` 按 path 失效。两者都先切
block-box（表格/代码卡）。**判据**：表格/输入框的重画由 path 失效覆盖；不新增
revision 或几何缓存键；A2 的分类表是这项的输入。

### G4 documentation 作为对象槽

**问题**：`describe` / `xref` / `help-data` 能查运行时，但叙述文档在
`documentation/*.md`，和对象是两套；cluffer 删除与 API 数字那两次对账、退役术语
grep，本质都是「文档不在对象上」的税。

**动作**：命令、模式、face、node kind、document format 加 `documentation` 协议；
`C-h` 优先读它，markdown 只放叙述与设计。**判据**：stable 命令/模式/face/kind
（用户命令、模式、face、node kind）100% 有可查文档；`C-h` 在任意 presentation
上能显示（块已有 `C-h .`）；退役术语检查查注册表（`RETIRED` 表是唯一真源）。

**第一片（✅ 2026-11-11）**：模式对象补了 `%documentation` 槽与
`MODE-DOCUMENTATION`（`DEFINE-MODE` / `DEFINE-MINOR-MODE` 收 `:DOCUMENTATION`，
类上也写 `(:documentation ...)`），8 个模式全部补了说明；`platform-modes` 的 `:doc`
改为读它（以前读 `(documentation (mode-name m) 'function)`，8 个模式全是 NIL）。
新增审计 `check-documentation-coverage`：命令 96/96、模式 8/8、face 29/29 都有文档，
缺一个就红；当时 object kind 只有 3 个且还没有文档槽，审计里只报数量，列为第二片。

**第二片（✅ 2026-11-11）**：object kind 加文档槽——`REGISTER-DOCUMENT-OBJECT-KIND`
收 `:documentation`，新增 `DOCUMENT-OBJECT-KIND-DOCUMENTATION`（内置 kind 与扩展都读
它）；document format 本来就有 `:DESCRIPTION`。审计同时加载 codec 包（markdown/
eikon）后覆盖到：命令 **143/143**、模式 **10/10**、face **38/38**、object kind
**7/7**、文档格式 **3/3**。补齐的缺口：15 个 `FORMULA-STRUCTURE-*` 命令没有
docstring（eikonal.math），4 个 kind（`:link` / `:image` / `:math-formula` /
`:embedded-document`）登记时没给文档（link/image/math/eikon 四个包仓各一个提交）。

**验证（✅ 2026-11-26）**：门禁收缩时被删的
`dev/audits/check-documentation-coverage.lisp` 取回为手动审计并跑通 7/7：
命令 **253/253**、模式 **16/16**、face **41/41**、object kind **8/8**、文档格式
**2/2**（当前加载 markdown/eikon 两个 codec）。块 presentation 的 `C-h .` 与
`describe-block` 仍是同一条描述路径；命令/模式/face 的 `C-h` 读同一批文档槽。

### G5 agent 作为 presentation 客户端

**问题**：Genera 的用户用鼠标/键盘指着对象；eikonal 的 agent 拿到的是文本和函数调用，
工具结果是 buffer 文本/路径/命令名，不是 UI 的 presentation handle。于是「把那张表
第三行删掉」在 agent 侧是字符串解析，在 UI 侧是点击，两边对不上。

**动作**：`editor-bridge` 加 `present` 动作；工具结果携带 node path / command symbol /
buffer id；聊天结果节点渲染成可点的 presentation。**判据**：agent 能按 path 选中一个
块；同一条命令从键盘、鼠标、agent 调用时参数类型一致；`present` 有审计。

**第一片（✅ 2026-11-11，块路径三端同参）**：块命令的 handle 已经是**路径**
（G2a 的 `block` 参数、G2b 的 presentation 对象、agent 的 `platform-convert-command-args`
都解析到同一节点）。`copy-block` / `describe-block` / `mark-block` 声明
`:agent-callable :yes`；`check-block-arguments` 断言 agent 传路径字符串时解析回
**同一个块**（17 项）。鼠标右键、`C-h .`、M-x、agent 四条入口对同一个块给出同一
参数类型——判据里的「三端同参」在块这一层已成立。表格 cell 在 CP2/UD2 后也有
`:table-cell` 路径与 presentation，`parse-command-argument` 按路径解析后 agent 与
点选同参（2026-11-26 验证）。

**第二片（✅ 2026-11-26，editor 侧）**：M-x `present-block`（agent 可按 block 路径
调用）把一个顶层块登记成进程内 handle，并往聊天追加一条
`[标签](eikonal-block:<id>)`；点链接执行登记的选择闭包（选中该块并刷新窗格）。
`open-link` 新增 `eikonal-block:` scheme；审计 `check-present-block` 5 项（执行、
重复点、失效 id、命令存在、普通链接不回归）。

**第三片（✅ 2026-11-26，harness 侧）**：harness 编辑器工具新增 `editor-present`
（显式 `present` 动作，参数是块路径）：调用 `present-block` 并返回
`presented (:block path :handle id)`。审计 `check-harness-present` 2 项（工具在
组里、有 path 参数）。

**第四片（✅ 2026-11-26，跨进程）**：有文件路径的页面把链接写成
`eikonal-block:<percent-encoded-path>#<block-index>`，重启后点链接会打开该文件
并选中块；未保存页面退回 `eikonal-block:local:<id>`（进程内 handle）。审计
`check-present-block` 扩到 8 项（编码/解码、scheme、兼容裸 id）。G5 的判据
（agent 按 path 选中块、三端同参、present 有审计）到此成立；边界只剩未保存页面的
进程内链接。**G5 收口（✅ 2026-11-26）**。

**跨仓**：`editor-bridge` 与工具结果在 `eikonal.harness` 一侧，本项是跨仓任务；
G1 的类型表会进 `eikonal.api`，计划升 v14。契约写进
[COMPATIBILITY.md](../../COMPATIBILITY.md)，不只写在本文。

## 3. 不要抄的

Genera 是带专有硬件、网络命名空间和大团队的操作系统；eikonal 是一个人、一个进程、
一个镜像的个人工作室。网络透明、完整窗口系统、站点级 namespace、flavor 兼容层都
不抄；也不抄 flavor 时代的 MI 复杂度——`text-buffer` 的「MODE-MIXIN 必须排在
BUFFER 前面（实测）」是警告，能组合就组合。UI 密度/组合键同理：个人工作流不需要
一千条命令。

## 4. Genera 测试（新功能准入）

任何新功能，问四句：**有 presentation type 吗？命令能把它当参数吗？`C-h` 能描述它吗？
agent 能用同一个 handle 指它吗？** 四个都否，它大概率是一条旁路。这四条并入 Q2-C3 的
`dev/review-invariants.md`；存储、性能、门禁这类不直接面向用户的功能可以只答第 4 问
（agent 能否共用），不必硬凑 presentation。

## 5. 与 Q2 的顺序

G1、G2a 在 Q2-A 之后可并行（并进 Q2 的并行位）；G3s 必须等 A2；G4 独立，可与 B1
并行；G5 等 G1 与 G2a。G3 的规模由 G3s 决定。Q3 不阻塞 Q2-B 的 `ignore-errors` 棘轮
与 nightly 门禁。G6 已归档（2026-11-25），不依赖 G1–G5。

## 6. 相关

- 工程健康度 Q2：[2026-11-engineering-roadmap.md](2026-11-engineering-roadmap.md)
- 编辑面骨架：[2026-11-roadmap.md](2026-11-roadmap.md)
- document 模型与缓存键：[document-model.md](../document-model.md)
- 能力与缺口：[status.md](../status.md)
