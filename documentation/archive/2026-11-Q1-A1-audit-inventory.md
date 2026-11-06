# Q1-A1 审计盘点：20 个代表性 `check-*.lisp`

> 2026-11-04。只读盘点：没改代码、没跑门禁、没跑变异脚本、没做 git 操作。
> 对应 [Q1-engineering-health.md](2026-11-Q1-engineering-health.md) §2 Q1-A1，产出 §7 所需清单。
> 文中审计路径均相对 `dev/audits/`；行号以当前工作树源码为准。

## 这份清单怎么用

这是一份**减法清单**，不是审计目录的替代品。它的用途是回答三个问题：

1. **哪些审计的信息量其实很低**——只证明「符号在」「字符串在」「表里有一项」，
   实现换个名字或换条路径就抓不到；
2. **哪些审计已经很强、但缺的是一类具体的行为**——例如有 218 条断言的
   `document-model` 仍缺随机序列，有 86 条断言的 `chat-surface` 仍缺窄宽/DPI；
3. **升级时先做哪几个**——优先「弱断言比例高 + 没有变异种子」的，其次
   「有种子但种子只覆盖静态检查」的；有行为级种子兜底的可以往后排。

读表约定：

- **断言条数**是源码里 `(check ...)` / `(signals-error ...)` 的**调用点**数，不是
  运行条数。`dolist` 里的一处会对每个数据项各跑一次（如 `command-layer` 的批量
  命令检查），所以真实执行数通常更多；反之 `keybindings` 有几个块被复制了两遍，
  数字也包含重复。用它比较量级，不要当精确覆盖率。
- **弱断言**只算这四类：`find-package` / `fboundp` / `find-class` 之类的符号或
  定义存在性；`search` 一个固定字符串在文件/缓冲区里出现；`defparameter`/字面量
  等于预期；命令表里某一项等于某个符号（只证明配置，不证明按下后发生什么）。
  **不**把「渲染输出的完整字符串等于预期」算弱——那是行为断言。
- **主标签**按任务定义取一个，括号里是次要标签：
  - **不变量**：跨路径/跨模块的恒等关系（一条命令 = 一个撤销条目、plain-text =
    节点拼接、分层表 = 导出集）；
  - **投影**：派生表示与源一致（Cluffer 行→节点、decoration→annotation、
    message→message-node、message→fold summary）；
  - **像素**：具体像素/几何/字体度量；
  - **行为回放**：一段脚本化的用户/命令序列的最终状态或历史。
- **已有变异种子**只认 `dev/audits/mutation-seeds.sexp` 里 `:audit` 字段与审计名
  完全一致的；`fold` 不算 `chat-fold` 的种子。

抽样不是随机的：20/113，按覆盖面各取 1–3 个，偏向「真实断言多」的，同时刻意
保留 4 个弱断言典型（`layout-authority`、`document-write-paths`、
`keybindings`、`help`）作为升级样本。

覆盖面对照：

| 领域 | 抽到的审计 |
| --- | --- |
| document / 事务 | `document-transaction`、`document-model`、`document-projection`、`document-write-paths` |
| 布局 / 排版 | `layout-authority`、`typesetting-parity` |
| 聊天 | `chat-fold`、`chat-document`、`chat-surface` |
| 命令层 / API | `command-layer`、`api-surface` |
| 包系统 | `package-runtime`、`package-lock` |
| 编辑行为 | `kill-ring`、`undo` |
| 键位 | `keybindings` |
| 文件 IO | `file-io` |
| 模式能力 | `modes` |
| 像素 | `caret-repaint`（另有 `typesetting-parity`、`chat-surface` 含像素断言） |

---

## 第一部分：20 个审计清单

| 审计 | 主标签（次标签） | 断言条数 | 它回答什么问题 | 弱断言比例 / 例子 |
| --- | --- | ---: | --- | --- |
| `document-transaction` | 不变量（行为回放） | 53 | 一次编辑/一条命令是否原子地对应一次 revision、一次通知、一个撤销步；出错（含 `throw`）能否把正文、注解、历史完整回滚。 | 0/53。断言全是具体值：`revision=1`（`:65`）、通知次数（`:67`）、回滚后注解属性（`:159`）、上限外撤不回来（`:308`）。 |
| `document-model` | 投影（不变量） | 218 | document 节点模型与缓冲区投影是否自洽：节点语义、位置平移、片段裁剪、Cluffer 装饰↔注解、(行,列)↔位置往返、`.eik` 元素→节点。 | <1%（1/218）。只有 `:1000` 用 `search "[missing:"` 验缺包标签文本；其余是节点数/文本/位置/注解的等值断言。 |
| `document-projection` | 投影 | 18 | Cluffer 文档视图的缓存是否守约：未改行复用节点对象、改第 k 行只换第 k 行、`node-at` 足够快、坐标往返、注解缓存复用。 | 0/18。断言 `eq` 节点身份（`:49`）、行节点数（`:71`）、往返（`:112`）、20000 行单次 <10 µs（`:182`）。 |
| `document-write-paths` | 不变量（静态） | 8（运行约 12） | 源码里还有没有绕过 document adapter 直接写 Cluffer 的地方；白名单处数是否只减不增；命令边界是否包了事务。 | 约 8/12（67%）：`:117` 只查文件里出现 `RAW-WRITE` 字样，`:126` 只查 `(defmethod doc:document-insert` 文本，`:133` 只查 `execute-frame-command :around` 字符串。真正计数的是 `:104`/`:120`。 |
| `layout-authority` | 不变量（静态） | 7 | 排版是否只从 document 节点取内容；typesetting 是否不再依赖 cluffer；代码里是否还有旧 `layout-document`/`draw-document` 调用。 | 7/7（100%）。全部是 `file-contains-p`：`:51` 查 asd 里有 `eikonal.document`，`:53` 查没有 `cluffer`，`:64` 查 `make-read-only-session` 字符串。 |
| `typesetting-parity` | 像素 | 11 | 固定度量下，断行行数、每行 y、每个 text-box 的 (text x width)、hbox/vbox 几何是否与冻结 fixture 一致。 | 0/11。断言 `equal` 整个几何 fixture（`:36`）、总高 56.0（`:39`）、CJK 每行 ≤24px（`:62`）。 |
| `chat-fold` | 投影（行为回放） | 64 | 哪些消息折、相邻过程串怎么并、摘要文本是什么；跑着时（`:running`）不并串但工具调用与结果配对；摘要跟最后一行。 | 0/64。摘要用完整字符串比较（`:147`、`:403`），并串用列表结构比较（`:247`），不是子串存在。 |
| `chat-document` | 投影（像素） | 71 | 会话→message-node→simple-document→摊平投影：角色行、正文行、`:bold`/`:code`/`:link` 属性、折叠摘要、live 节点、消息下标反查。 | 约 2/71（3%）：`:143` 用 `fboundp`/`find-class` 判旧窗格已删；`:750` 按名字查旧命令不存在。其余是节点属性与文本等值。 |
| `command-layer` | 不变量（分类） | 36 | 每个命令是「用户命令」还是「内部命令」；M-x、帮助、用户键绑定是否只暴露用户命令；命令层是否还有白名单外的 Cluffer 写。 | 约 2/3：大量 `user-command-p` 批量存在性检查（`:23`、`:76`、`:87`、`:108`、`:140`），只证明分类标志。真行为只有 `:202`/`:211` 绑定拒绝、`:268` 只读 session 拒绝、`:261` 静态写扫描。 |
| `api-surface` | 不变量 | 14 | `eikonal.api` 的导出集与分层表是否一一对应、有无重复/漏项；稳定面是否有文档字符串；九个同级包与 `extending.md` 是否只引用 `:stable`。 | 3/14（21%）：`:95` 只判 docstring 非空，`:185` 查 `api-stability.md` 里出现「冻结」，`:194` 查 asd 里出现 `"surface"`。分区等值（`:56`–`:66`）是强断言。 |
| `package-runtime` | 行为回放 | 56 | 运行时包能否被发现/登记/加载/卸载；生命周期钩子、命令清理、状态文件、API 版本拒绝、失败状态是否正确。 | 约 10/56（18%）：`:401` 只查 `eikonal.api` 导出名字，`:421` 只查 M-x 名字在列表里，`:452`/`:456` 只查 `fboundp`。生命周期/钩子/命令清理是行为断言。 |
| `package-lock` | 行为回放 | 37 | `package-lock.sexp` 的格式、排序、原子写、漂移检测（版本/依赖/系统）、缺包/缺记录/禁用包、安装/升级/删除自动刷新。 | 2/37（5%）：`:381`、`:384` 只查 M-x 命令 `fboundp`。其余是读写 round-trip、`verify` 状态、报告 issue。 |
| `keybindings` | 投影（配置→分派） | 60 | 方向键、C-a/C-e、M-方向、Escape、键盘宏、面板继承键是否绑到预期命令；真实键盘事件形状（`:escape` 无字符、Shift 全角括号）能否匹配。 | 约 37/60（约 6 成）：`:63`–`:83` 只比「表里这一项 = 某个命令符号」，`:394` 之后同理。另有 4 处 C-g 结果只 `format` 不 `check`（`:200`、`:234`、`:320`、`:354`），打印「失败」也不影响退出码。 |
| `file-io` | 行为回放（不变量） | 52 | 缓冲区文本/元素/`.eik` 形式是否往返一致；modified 状态；`.eik` 作为可执行 Lisp 的载入；原子保存是否保留 0600 权限、符号链接与失败时旧文件。 | 约 1/52（2%）：`:212` 查文件头出现「eikonal 文档」；但它和 `:215` 的 `load` 行为断言配对。其余是文本/权限/链接等值。 |
| `modes` | 不变量（行为回放） | 54 | `define-mode` 是否生成类、`:parent` 是否即超类、priority/lighter 排序、模式状态 enter/leave、摘要、注释前缀、`:keys` 落表。 | 4/54（7%）：`:126` 只查 `com-describe-mode` 已定义，`:143`/`:147` 只查类名，`:244` 查宏展开报错。排序/状态/注释是行为断言。 |
| `kill-ring` | 行为回放（不变量） | 78 | C-w/M-w/C-y/M-y 的环语义：全局环跨缓冲区、连续 kill 合并、普通删除不进环、来源（缓冲区/行列）、与撤销配合、上限。 | 2/78（3%）：`:708` 查来源描述文本含 `origin-source`，`:724` 查查看器正文含同一字符串；都另有链接类型/box 断言配对。 |
| `undo` | 不变量（行为回放） | 47 | 一条命令里的多次编辑是否 = 一个 document 撤销条目；`:amalgamate` 合并规则；装饰回退；modified 状态；原始编辑是否没有第二套 Cluffer 历史。 | 0/47。断言撤销深度（`:77`）、文本（`:95`）、redo 栈（`:188`）、非事务原始编辑（`:199`）。 |
| `caret-repaint` | 像素 | 3 | 光标从 A 局部重绘到 B 后，旧格子里是否还有「光标蓝」像素；新格子是否画上；连移几次后是否比整块重画更暗（残影）。 | 0/3。三条都是像素计数：旧格蓝 = 0（`:198`）、新格蓝 > 0（`:201`）、更暗像素 = 0（`:210`）。 |
| `help` | 行为回放（文本存在） | 65 | C-h f/v/k/b/m/a/o/w/l/c/? 是否打开正确主题、内容是否含应显示的名字、TAB 链接、后退/前进、q 恢复布局；显式 document 视图是否只读。 | 约 24/65（37%）：`:308` 只查正文含 `Find file`，`:361` 查含 `按键：C-x C-f`，`:379` 查含 `按键绑定`/`Describe function`。真实按键序列占多数，但仍以文本子串为判据。 |
| `chat-surface` | 行为回放（像素） | 86 | 聊天面板 surface 的端到端：默认创建/激活、跟底、时钟、无变化刷新复用 document/session/layout、流式增量、焦点与选区、点击命中、问答框高亮、像素一致、输入框圆角、100 条流式压力。 | 约 2/86（2%）：`:143` 用 `fboundp`/`find-class` 判旧窗格已删。其余是对象身份、像素 diff、几何、焦点状态。 |

### 一眼结论

- **真正只靠符号/文本存在的**：`layout-authority`（100%）、`document-write-paths`
  （约 67%）、`keybindings`（约 6 成）、`help`（约 37%）。这四个是 A1 要挑出来的
  典型；其中 `layout-authority` 和 `document-write-paths` 是**架构不变量**，不是
  没用，而是**只有静态证据、没有行为证据**。
- **断言很多但仍有明确空档的**：`document-model`（缺随机序列）、
  `document-transaction`（缺监听者异常/重入）、`chat-surface`（缺窄宽/DPI）、
  `typesetting-parity`（缺 inline object/边界宽度）。
- **性价比最高的升级**：给静态审计加一条运行时反例，比给强审计再加 20 条同类
  样例更能撞出未知问题。

---

## 第二部分：升级候选（12 个）

优先级建议：**P0** = 弱断言且无行为兜底（1、2、3、4）；**P1** = 有种子但只覆盖
静态/单点（5、9、10）；**P2** = 强审计补一类具体未知（6、7、8、11、12）。

| # | 审计 | 升级方向 | 成本 | 已有 `:audit` 种子 |
| ---: | --- | --- | --- | --- |
| 1 | `layout-authority` | 静态字符串 → 动态 block/inline-object 布局 | 中 | 有（只覆盖静态调用） |
| 2 | `document-write-paths` | 静态扫描 → 每条命令的 revision/undo/通知一致性 | 中 | 有（只覆盖静态白名单） |
| 3 | `keybindings` | 表项查找 → 真按键后的编辑效果 | 中 | 无 |
| 4 | `command-layer` | 分类标志 → M-x/帮助/绑定的一致性 | 中 | 有（只覆盖 M-x 列表） |
| 5 | `api-surface` | 分区/文档 → 稳定面签名与行为 fixture | 大 | 有（只覆盖版本号） |
| 6 | `help` | 子串存在 → 链接跳转与文档刷新 | 中 | 无 |
| 7 | `chat-fold` | 纯消息规则 → document 属性/展开/live 摘要 | 中 | 无（`fold` 种子对不上） |
| 8 | `document-model` | 手挑样例 → 固定 seed 的属性测试 | 大 | 有（单点 ADVANCE） |
| 9 | `document-transaction` | 正常路径 → 监听者异常/重入/真实命令边界 | 中 | 有（3 颗，均为提交/回滚） |
| 10 | `typesetting-parity` | 单一 fixture → inline object/CJK/宽度边界/caret | 中 | 有（只覆盖字宽 8→9） |
| 11 | `package-lock` | 顺序读写 → 崩溃/并发/半文件 | 中 | 无 |
| 12 | `chat-surface` | 默认尺寸 → 窄宽/resize/主题切换 | 大 | 无 |

### 1. `layout-authority`：给「布局只从 document 来」补行为证据

**当前缺什么。** 7 条全是 `file-contains-p`（`:51`–`:65`）。它能证明「源码里没写
`(layout-document `」，抓不到：经别名/`apply`/宏间接调旧路径；排版拿到 document
却仍按 Cluffer 行粒度取内容；document 里有 block / inline-object 时排版悄悄丢掉。
最近的真实缺陷（软换行、行内对象定位）都属于这一类，静态扫描一条也抓不到。

**行为级替代方案。**

1. 输入：`(make-simple-document :nodes (list (make-text-run "a")
   (make-inline-object 42) (make-line-break) (make-text-run "b")
   (make-block :quote (list (make-text-run "q")))))`；用 `make-fixed-metrics`、
   width 200 调 `typeset-document`。
2. 断言：layout 的 box 树里有且仅有一个 inline-object 对应的 box；block-box
   存在且其子行文本 = `"q"`；text-box 的字符串拼接不含对象占位字符。
3. 输入：buffer 文本 `"abc"`，先 `typeset-document`，再通过
   `document-insert` 在行尾插 `"XY"`，重新 typeset。
4. 期望：两次 layout 的行数相同、第二行文本从 `"abc"` 变 `"abcXY"`、总宽增加
   2×char-width；若实现仍从 Cluffer 行取数（看到的是未同步的 buffer），第二行
   不会变。
5. 反例（可选，作为 A2 种子）：把 `layout-document` 用 `flet` 定义成
   `(error "legacy")` 包住调用，期望审计红而不是编译失败。

**成本。** 中：需要构造 block/inline-object fixture，确认 `typeset-document` 对
块节点的 box 形状；现有 `make-fixed-metrics` 可直接复用。

**种子。** 有：`legacy-layout-call-returns`（`:audit "layout-authority"`）。它只
把 `(layout-document document)` 插进 `metrics.lisp` 让静态扫描抓到，**不覆盖**
运行期取数路径，所以升级后这颗种子仍然有用但不能代替新断言。

### 2. `document-write-paths`：从「源码里没有」到「命令跑完账对得上」

**当前缺什么。** 8 个源码调用点里 8 个是文件文本检查（`:117`、`:126`、
`:133`）；扫描只认 11 个硬编码符号名（`:19`–`:24`），别名、`apply`、宏展开、
`dev/` 下的脚本、扩展包里的写都绕过。更重要的是：**扫描通过不等于命令真的在
事务里**——命令可以调一个白名单内的 helper，helper 内部却绕过 revision。

**行为级替代方案。**

1. 输入：标准 buffer `"abc"`，注册一个计数监听者；快照
   `(buffer-document-revision buffer)` 与 `(length (buffer-document-undo-stack buffer))`。
2. 表驱动 5 条命令：`document-insert "X"`、`document-delete` 一个区间、
   `com-kill-line`、`com-yank`、`document-undo`；每条在
   `call-with-document-command-transaction` 里跑。
3. 断言（每条写命令）：文本按预期变化；revision 恰好 +1；undo 深度恰好 +1；
   监听者恰好 +1；`buffer-modified-p` 为真。
4. 反向断言：跑一条**只读**命令（移动光标），断言 revision/undo/通知都不变。
5. 期望：把 `com-kill-line` 的实现改成直接 `eikonal.cluffer:delete-item` 时，
   第 3 条立刻红——这是现有静态扫描抓不到的。
6. 保留现有白名单计数作为「只减不增」的第二道闸，但把它降为辅助。

**成本。** 中：需要把 `com-kill-line` 等命令从 GUI 命令循环里拆出来直接调，
`kill-ring` 审计（`:77`–`:135`）已经有 `run-command` 包装可复用。

**种子。** 有：`raw-cluffer-write-outside-allowlist`（`:audit
"document-write-paths"`）。它只在 `file-io.lisp` 里插一行 raw 写让静态扫描红；
新断言要能抓住「白名单文件内部绕过」才有增量。

### 3. `keybindings`：把「表里有这一项」变成「按下去真的发生」

**当前缺什么。** 60 个调用点里约 37 个只比较表项等于命令符号（`:63`–`:83`、
`:138`–`:145`、`:394`–`:405`），不执行命令；4 处 C-g 结果只 `format` 不
`check`（`:200`、`:234`、`:320`、`:354`），所以「C-g 取消选区坏了」时审计仍
exit 0。真实事件只覆盖 `:escape` 和 M+Shift+. 的匹配（`:172`–`:196`），没有一次
按键落到 buffer 上。

**行为级替代方案。**

1. 输入：离屏 frame（照 `check-help` 的 `push-key`，`:30`–`:42`），编辑器 buffer
   `"abc\ndef"`，光标 `(0,1)`。
2. 发 `(:left)` → 断言光标列 0；`(:right)` → 列 1；`C-e` → 列 3；`C-a` → 列 0；
   `(:down)` → 第 1 行；`M->`（M+Shift+.）→ 文档末尾。
3. 宏：`C-x (` → 输入 `x` → `C-x )` → `C-x C-k`，断言 buffer 文本 `"abcx"`。
4. C-g：先 Shift 选一段，再发 C-g，断言 `(mark-active-p site)` 为 NIL、
   selection 为空；把 `:200` 的 `format` 改成 `check`，让它影响退出码。
5. 期望：任一绑定被改错、或命令实现不生效（绑定对了但函数是空操作）都红。

**成本。** 中：需要复用 `check-help` 的离屏事件循环与 `check-chat-surface` 的
`wait-until`；不需要新窗口类型。

**种子。** 无。

### 4. `command-layer`：从「分类标志」到「入口行为一致」

**当前缺什么。** 约 2/3 的断言是 `user-command-p` / `internal-command-p`
批量检查（`:23`、`:76`、`:87`、`:108`、`:140`、`:153`），只证明一个布尔标志；
抓不到：M-x 实际执行了另一个同名命令、显示名重复时留下内部命令、绑定内部命令
失败后表被改了一半、`help-all-commands` 与 M-x 列表不一致、用户命令没有可读名。

**行为级替代方案。**

1. 断言 `(find-command-by-name "find-file" table)` = `find-file`，
   `(find-command-by-name "com-find-file" table)` = NIL。
2. 断言 `command-line-entries-of-table` 里 `"Find file"` 恰好 1 条，且 cdr =
   `find-file`（现有 `:29`–`:33` 只查 member，不查唯一性）。
3. 对 5 个代表命令（`find-file`、`undo`、`list-packages`、`chat-toggle-folded`、
   `describe-mode`）断言 `help-command-user-name` 非空且不以 `com-` 开头
   （该函数在 `check-help:145` 已被用作同一判据）。
4. `bind-user-key` 绑内部命令前后，用 `lookup-keystroke-command-item` 取该键的
   命令，断言两次结果相同（现在只断言「报错」，不检查表没变）。
5. 断言 `(help-all-commands)` 的集合与 `(remove-if-not #'user-command-p ...)`
   相等（双向差集为空）。
6. 期望：把 `internal-command-p` 的默认值改反、或让内部命令混进 M-x，至少 2 条红。

**成本。** 中：大部分是纯数据断言，不需要开窗；唯一麻烦是拿 `command-line-name`
的公开入口（现在审计里用的是内部符号）。

**种子。** 有：`internal-commands-visible-in-mx`（`:audit "command-layer"`），
只把 `command-source.lisp` 的过滤去掉，覆盖 M-x 列表这一条；不覆盖绑定回滚与
帮助列表一致性。

### 5. `api-surface`：稳定面不只要「在」，还要「签名/行为没变」

**当前缺什么。** 分区表与导出集一一对应（`:56`–`:66`）是强断言，但：
docstring 只判非空（`:95`），`api-stability.md` 只查出现「冻结」（`:185`），
asd 只查出现 `"surface"`（`:194`）。抓不到：stable 符号的 lambda-list 改了、
返回值/异常行为改了、docstring 还在但描述的是旧语义、导出符号 `fboundp` 却
调用即错（`package-runtime:448` 只判有定义）。

**行为级替代方案。**

1. 新增 `dev/audits/fixtures/api-client.lisp`，只 `:depends-on ("eikonal.api")`，
   不引用任何内部包；调用 7 组代表 API：document parse/serialize、define-mode、
   define-runtime-package + load/unload、define-command、hbox/vbox 宽度、
   platform-query、kill-ring 构造。
2. 在审计里 `load` 该 fixture，断言每组返回值/副作用：例如
   `document-serialize (document-parse "**bold**" :markdown) :markdown` 仍等于
   `"**bold**"`；`hbox` 宽 = 子盒宽之和；unload 后 mode 不再登记。
3. 用 `sb-introspect:function-lambda-list` 取每个 stable `fboundp` 符号的签名，
   与冻结的 sexp fixture 比较（只比较参数名与 `&optional`/`&key`/`&rest` 结构，
   允许实现加默认值）。
4. 断言每个 stable 符号的 docstring 首行等于冻结文本；改一个字就红（现在是只判
   非空）。
5. 期望：改 stable 函数签名、改返回值、删首行，三类都至少红一条。

**成本。** 大：需要冻结一份签名/首行 fixture，且每次有意改 API 都要同步更新，
否则维护成本会反噬；建议只对「已承诺稳定」的 100+ 个符号做首行，签名全量做。

**种子。** 有：`api-surface-version-zero`（`:audit "api-surface"`），只把
`+api-surface-version+` 改成 0，覆盖 `:74` 的正整数检查；不覆盖签名/行为。

### 6. `help`：从「正文里有这个词」到「链接真的能到、文档真的刷新」

**当前缺什么。** 约 24/65 是 `search` 子串（`:308`、`:361`、`:379`、`:405`、
`:436`、`:468`、`:487`、`:504`、`:521`、`:547`）。抓不到：帮助正文提到
`Find file` 但描述的是另一个符号；链接的 target 错了；TAB 选中了链接但 RET
打不开；docstring 改了帮助页仍显示旧文本（缓存）；C-h k 对运行时改绑的键仍报
旧命令。

**行为级替代方案。**

1. C-h f `find-file` → 取第一个 `help-link` 装饰（现有 `:322` 只判存在）→
   TAB 选中 → RET，断言 `help-topic` 等于该链接 target 的 topic，且正文第一行
   等于 target 的 docstring 首行。
2. 运行时 `(setf (documentation 'find-file 'function) "AUDIT-MARKER ...")`，
   重新 `help-show-topic`，断言正文出现 `AUDIT-MARKER`；恢复原 docstring。
   这能抓「帮助缓冲区缓存了旧文本」。
3. C-h w 的输出按 `键 -> 命令` 解析成表，与
   `help-table-bindings` 的实际绑定逐项比较，而不是只查出现 `C-x C-f`。
4. C-h k 前把某个键运行时改绑到另一命令，再按该键，断言描述的是新命令。
5. 期望：链接 target 错、文档缓存旧值、where-is 漏键，三类都红。

**成本。** 中：链接跳转要驱动离屏 frame（`check-help` 已有 `push-key`），
docstring 刷新是纯函数级。

**种子。** 无。

### 7. `chat-fold`：规则对了，document 层可能还是错的

**当前缺什么。** 64 条都在消息列表/纯函数层：`chat-transcript-items` 的分组
（`:247`）、摘要字符串（`:403`）、`chat-message-default-fold-p`（`:112`）。
抓不到：分组对了但投影到 document 时丢了 `:group` / `:group-member` /
`:message-first` / `:after-summary`；展开后成员节点不出现；实时思考的摘要不跟
最后一行；折叠行的图标不吃消息间距。

**行为级替代方案。**

1. 输入：6 条消息的 session —— reasoning、tool-call、tool-result、narration
   （`:text` + `final-p nil`）、error、final；`chat-session-document :flat t`。
2. 断言节点属性：恰好一个 `:group` 头且带 `:message-first`；每个成员带
   `:group-member`；narration 与 error 不带 group；纯文本拼接 = 6 条消息的
   期望文本（对象/角色行按现有投影规则）。
3. 绑定 `eikonal.chat::*group-expanded-p*` 为真，重投影：断言成员节点出现、
   header 仍在、成员文本缩进属性正确；再绑 NIL，断言成员消失。
4. 追加 live reasoning 两行，投影后断言折叠摘要行 = `· 第二行` 且不含
   `· 第一行`（这是 `chat-document:591` 已覆盖的同一类，但应在 fold 审计里也
   钉住，防止只改 document 不改 fold）。
5. 期望：把 `chat-process-group-summary` 的计数改错、或删掉 `:group-member`，
   至少一条红。

**成本。** 中：要加载 `eikonal.editor`/`eikonal.markdown` 才能建 document，
比现在的「只加载 `eikonal.chat`」重，但仍是离屏纯数据。

**种子。** 无。`fold-group-wraps-single-item` 的 `:audit` 是 `fold`，对不上
`chat-fold`；它只覆盖底层 `fold-group-adjacent` 的单元素形状，不覆盖 document
属性。

### 8. `document-model`：218 条样例之后，缺的是「任意序列」

**当前缺什么。** 所有断言都是手挑的节点/位置/片段样例（节点语义 `:88`–`:132`、
位置平移 `:166`–`:197`、片段 `:378`–`:454`、缓冲区 `:465`–`:664`）。抓不到：
两个正确操作组合后的 off-by-one；undo/redo 交错后的节点身份；跨行删除 + 注解
+ 片段同时发生时的不变量。这正是 Q1-A3 要补的属性测试，但 `document-model`
自己也需要一条随机序列，否则 A3 只覆盖 `simple-document`，不覆盖缓冲区投影。

**行为级替代方案。**

1. 固定 seed 的 LCG，1000 条序列 × 20 次操作；操作集：插入文本、插入
   line-break、插入 inline-object、删除随机区间、替换随机区间。
2. 维护一个字符串参考模型（inline-object 不贡献字符）；每步断言
   `document-plain-text` = 参考，节点数 = 参考的“段数 + 换行数”，
   `document-revision` = 步数（无空操作时）。
3. 每 10 步 `document-undo` 到底、`document-redo` 到底，断言文本回到参考；
   对每个 `(node, offset)` 边界做 `line-column → position → line-column`
   往返。
4. 失败时打印最小复现序列（seed + 操作下标 + 前后文本），直接作为 A2 种子。
5. 期望：故意把 `protocol-position.lisp` 的 `<=` 改成 `<`（已有种子）时，
   随机序列应在 ≤20 步内红；1000 序列 < 60s（A3 指标）。

**成本。** 大：需要写参考模型、随机操作生成器、最小化；但可复用 A3 的骨架，
长期收益最高。

**种子。** 有：`position-map-insertion-at-point-stays`（`:audit
"document-model"`），只覆盖「插入点默认后移」这一个固定场景。

### 9. `document-transaction`：提交期的异常与重入没有定义

**当前缺什么。** 53 条覆盖了正常提交、嵌套、回滚、`throw`、撤销上限、跨
document。没覆盖：**提交通知期间监听者报错**、**监听者在通知里再编辑**、
**真实命令边界**（现在用 `call-with-document-command-transaction` 直接调，
不是 GUI 的 `execute-frame-command`）。

读 `code/document/undo.lisp:114`–`:130`：commit 先把事务压入 undo 栈，再
`note-document-change` 递增 revision 并逐个调监听者。于是：

- 监听者 A 抛错 → B 不会被调用，错误向调用方泄漏，但事务已经提交、revision
  已经 +1、undo 栈已经增长。这是「半提交」，比回滚或全提交都难排查。
- 监听者 A 在通知里 `document-insert` → 当前 `*document-transaction*` 仍绑定
  已提交的 transaction，新编辑会被塞进同一个 transaction，revision +2 但
  undo 仍只有一个条目；撤销会把「监听者追加的编辑」和「外层编辑」一起撤掉
  （分组是错的），重做也只重放一次。

**行为级替代方案。**

1. 输入：document `"a"`，监听者 A 在通知时 `(error "listener boom")`，监听者 B
   只计数；执行 `document-insert "b"`。
2. 先定契约（二选一，写进 `document-model.md`）：
   - **隔离**：A 的错误被捕获并报告（`*mode-error-reporter*`/warning），B 仍被
     调用，事务保持提交，revision +1、undo 1 条；
   - **回滚**：A 的错误让整个事务回滚，revision 不变、undo 0 条、B 未被调用。
3. 无论选哪个，断言四件事一致：正文、revision、undo 深度、通知次数。当前实现
   在两种契约下都不满足。
4. 输入：监听者 A 在通知里 `document-insert "c"`；断言要么产生第二个事务
   （revision +2、undo 2 条），要么明确报错且文档仍是 `"ab"`；当前是
   revision +2、undo 1 条，一次撤销把 `"b"` 和监听者追加的 `"c"` 一起撤掉
   （错误地并进同一条历史）。
5. 输入：离屏 frame 里对编辑器 buffer 发 `com-insert-item` 的真实按键，断言
   一个撤销条目、一次通知（把 `call-with-document-command-transaction` 的
   单测替换成命令循环路径）。
6. 期望：上述任一实现回归都红；这条审计会从「协议单测」变成「命令边界契约」。

**成本。** 中：监听者异常/重入是纯 document 级；真实命令边界要离屏 frame，
可复用 `check-help` 的事件循环。

**种子。** 有 3 颗：`document-revision-not-bumped`、
`document-transaction-not-committed`、`document-transaction-not-rolled-back`
（均 `:audit "document-transaction"`）。它们覆盖正常提交/回滚，不覆盖监听者
异常与重入。

### 10. `typesetting-parity`：fixture 只有一种字体、四段纯文本

**当前缺什么。** 11 条断言围绕 `make-fixed-metrics` 的 8px 字宽、4 行英文、
2 行显式换行、CJK 宽度上限（`:36`–`:65`），加上 hbox/vbox（`:76`–`:91`）。
抓不到：inline-object 在行内的 box 与 caret 位置；CJK 与 ASCII 混排的断行点；
width 69/70/71 的边界差一；字号变化时 line-height/baseline 的比例；block 节点
的嵌套几何。

**行为级替代方案。**

1. 输入：`(document-from-elements (list "a" 42 :line "中文ab" "tail"))`，
   `make-fixed-metrics`，width 24/70/1000 三档。
2. 断言：每行 text-box 字符串拼接 = 原文（对象不算字符）；inline-object 恰好
   占一个 box 且 `box-width` > 0；`layout-caret` 在每个字符 offset 的 x/y 落在
   对应 box 的左/右边界（容差 0.01）；总高 = 行数 × 14。
3. 对 width 69/70/71 断言断行位置只在阈值处变化（以当前 fixture 的实际断点
   为准，先录一次再冻结）；这是最容易出 off-by-one 的地方。
4. 用 3 组 metrics（char-width 8/10/14）断言 `line-box-y` 间距与
   `box-height` 成比例，caret ascent/descent 跟着变。
5. 期望：改 `char-width`、改 CJK 双宽判定、改 inline-object 宽度，至少两类红。

**成本。** 中：fixture 要重新算期望值；`layout-caret` 已存在，不需要新 API。

**种子。** 有：`typesetting-char-width-drifts`（`:audit
"typesetting-parity"`），只把 8.0 改成 9.0，覆盖整段几何 fixture；不覆盖
inline-object/CJK 边界。

### 11. `package-lock`：顺序读写都对，崩溃与并发没测

**当前缺什么。** 37 条覆盖 round-trip、排序、漂移、缺包、禁用、安装联动
（`:162`–`:375`），但所有写都是单进程顺序写。抓不到：临时文件写完、rename
之前崩溃 → 旧锁是否原样、临时文件是否残留；两个进程同时写 → 读者是否看到半截
sexp；锁文件里有未知字段/重复包名时 `read-lock-form` 是否仍能解析。

**行为级替代方案。**

1. 崩溃注入：在 `%write-sexp-data-atomically` 的 rename 前用
   `handler-bind`/只读目录让 rename 失败，断言旧锁字节不变、目录里没有
   `.*.save-*.tmp`（现有 `:242` 只测「写函数自己报错」，没测 rename 失败）。
2. 并发读者：子进程循环写锁 100 次（版本在 1.0/2.0 之间切），父进程循环
   `package-read-lock` 100 次，断言每次都能解析、`:packages` 非空、没有
   `end-of-file`；失败时保存半截文件内容。
3. 并发写者：两个子进程同时写不同版本，最后锁可解析且版本是其中之一；不要求
   last-wins，只要求「不是两个快照的混合」。
4. 未知字段/重复包名：手工写一个含 `:future-field` 与重复 `:name` 的锁，断言
   `verify` 报 `:invalid` 或忽略未知字段但保留已知字段，且不崩。
5. 期望：把 `%write-sexp-data-atomically` 改成直接 `write`（非原子）时，
   第 1/2 条红。

**成本。** 中：子进程可用 `uiop:run-program` 起同一 SBCL 脚本；崩溃注入可用
只读目录，不需要真的 kill。

**种子。** 无。

### 12. `chat-surface`：默认 1046 行只测了一种窗口尺寸

**当前缺什么。** 86 条覆盖了默认尺寸下的焦点、选区、滚动、像素一致、问答框、
输入框圆角、100 条流式压力（`:130`–`:1038`），但没有：窄宽（320px）下
composer 边框与正文是否重叠、resize 后局部重绘是否残留、主题切换后背景/文字
像素是否更新、折叠摘要截断是否溢出右边界。用户报的「蓝色填满」「和蓝色框
重叠」都属于宽度/选区类，默认尺寸抓不到。

**行为级替代方案。**

1. 把 frame 宽度依次设为 320/480/800；每档等布局稳定后，取 composer 边框
   矩形与最后一条消息的 text-box 矩形，断言不相交、宽度为正、右边界 ≤ 窗格
   右边界。
2. 每档 resize 后做一次「局部重绘 vs 整块重画」逐像素 diff，断言 0 差异
   （现有 `:708` 只在默认尺寸做）。
3. 切换主题（`load-theme :eikonal-chat-dsh` → 另一内置主题），断言背景像素
   变了、text-box 数量不变、文字仍可读（暗色主题下前景/背景亮度差 > 阈值）。
4. 窄宽下构造一条超长折叠摘要，断言输出以 `…` 结尾且 `box-x + box-width` 不
   超过窗格右边界。
5. 期望：把 composer 的圆角/内边距改大、或让 `chat-surface` 在窄宽下不裁剪，
   至少一条红。

**成本。** 大：要驱动真实 frame 的 resize 并等待重布局，容易 flake；建议固定
尺寸序列 + `wait-until` 超时，失败落最小尺寸/主题。

**种子。** 无。

---

## 本轮不做的

- **不跑门禁、不跑审计、不跑 `dev/mutation-check.sh`**：本任务只读源码；也避免
  与其它窗口正在跑的门禁抢 `.eikonal-gate.lock`。
- **不修改任何现有审计**，不新增 `check-*.lisp`；只新建本文件。
- **不做 113 个的全量打标**：只抽 20 个；其余审计的弱断言比例未统计，不能拿本
  表推断全仓。
- **不实现第二部分的任何方案**：候选里的 API 名来自源码阅读，落地前要先跑一次
  确认签名/行为；尤其第 9 条需要先定「监听者异常」的契约。
- **不做像素基线**（3 主题 × 2 DPI 的 golden PNG）：那是 Q1-A7 的范围。
- **不做 git 操作**：没有 `git status`/`diff`/`log`，也没有在 worktree 副本里
  注入变异。
