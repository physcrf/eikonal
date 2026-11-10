# DS1 — 单一存储（目标 D）：去掉 cluffer，document 成为唯一存储

> 状态：**完成**（2026-11-10；P0–P4 全部落地，门禁 127/127）。
> P4 删除了 cluffer、standard-buffer、adapter、document-edits、stealth-mixin
> 与 expression/case 死命令；text-editing 的 `c:` 归零；对象路径统一到
> text-document / text-buffer。
> 上位：[document-contract.md](../document-contract.md)（目标 A / §6 非目标、§6.1 G0 决策）、
> [document-model.md](../document-model.md)；
> 相关：[document-contract.md](../document-contract.md) §2 写路径、
> [status.md](../status.md) §3 缺口。
> **注意**：本任务重开了 `document-contract.md` §6 的「不把存储换成节点（目标 B）」；
> P0 的决策修订（G0）已于 2026-11-09 合并，见契约 §6.1 与本文 §12。

## 0. 一句话

用 document 节点树做**唯一存储**：纯文本是退化 document（行级节点），
删掉 cluffer、`stealth-mixin`、adapter 的 block 拒绝与两处 raw 写白名单，
把位置、光标、事务、撤销、布局、通知收成**一条路径**。

## 1. 为什么重开这个决定

2026-11-02 的目标 A 是「document 是唯一编辑契约，Cluffer 是私有存储」，§6 把
「不把存储换成节点（目标 B）」列为非目标。当时的隐含前提是：

- cluffer 可以装下所有 Lisp 对象（包括表格/图），复杂对象有自己的子编辑面，
  光标可以轻松进入。

实际实现不是这样：

- cluffer 只装扁平 item：字符、换行、`inline-object`；
- 表格/列表/代码块是 `simple-document` 的 **block 树**；
- `document-adapter` 只接受 text / line-break / inline-object，**block 直接拒绝**
  （这就是 buffer 里放不下表格的原因）；
- 光标进表格靠 **document 的 path 位置**，不是 cluffer item / 子编辑面。

也就是说：目标 A 的**写路径**成立，但“cluffer 统一对象序列 + 光标进任意容器”从未存在。
DS1 是把这个前提摆正后的一次重新选择：**与其保留双 backend，不如让 document 成为唯一存储。**

## 2. 现状（2026-11-09 P0 复核）

| 项 | 数字 / 事实 |
|---|---|
| `cluffer/` | **3,476 行**；活代码 `eikonal.cluffer:` **239 处**（`code/` 205 + `text-editing/` 34）；加 `dev/audits/` 68、`dist/archive/` 23，共 330 行 |
| `text-editing/` | **6,742 行**；`edit:point` **66 处**、`move-cursor-to-line` **58 行 / 46 个调用点**（不含定义；设计稿的 33 是开工前估数） |
| `code/base/document-adapter.lisp` | 575 行；buffer→document 投影；block 拒绝 |
| `stealth-mixin/` | 76 行，MOP hack：把 `buf:buffer-mixin` 混进 `base:buffer` |
| `buf:` | **26 处**，全部是文件元数据（`filepath` / `file-write-time` / `file-saved-p`），不是文本存储 |
| raw 写白名单 | `standard-buffer` 引导填充 1 处、`derived-buffer` 4 处；由 `check-document-write-paths` 钉住 |
| 门禁 | 127 个审计；`check-document-write-paths`、`check-document-bypass`、`check-buffer-switch` 等 |
| 双 backend | buffer（cluffer）与 tree（`simple-document`），共用 document 协议 |

盘点命令与完整调用点：`dev/bench/ds1-inventory.sh [--full]`（汇总见 §6.1）。

## 3. 目标架构

```text
node      := leaf | container
container := sequence<node>
position  := (container-path . offset)
cursor    := document cursor
layout    := inline | block（属性，不是类型）
caret     := atomic | editable（profile + 按 kind 覆盖）
```

必须成立的不变量：

1. **一个存储**：document 节点树；纯文本是只有 `text-run` / `line-break` 的退化 document。
2. **一个位置**：`(path . offset)`；`(line, column)` 由它派生，不再有第二套坐标。
3. **一个光标**：document cursor；`edit:point` 返回它，不再是 cluffer cursor。
4. **一个事务 / 撤销**：一次操作只多一条根撤销；不再有 cluffer 历史。
5. **一个布局入口**：`typeset-document`；软换行仍是行粒度（契约 §6 的永久边界不变）。
6. **一个通知/失效源**：document revision；analyzer/cache 只从它派生。

行级存储的设计（性能关键）：

- **不是** per-character node；每行一个 `text-line` 节点（字符串）或
  `text-run` + `line-break`，按实测选；
- 每次 revision 重建 **line-start 索引**（adapter 已有 `%buffer-line-node-starts` 的先例），
  让 `(line, column) ↔ position` 是 O(1)/O(log n)；
- 批量构建（`fill-buffer-from-stream` 一次建完），不要逐字符 append；
- 保留懒布局语义到 document。

## 4. 阶段

### P0 — 决策修订 + 基线（2–3 天）✅ 2026-11-09

- ✅ 契约修订（G0）：[document-contract.md](../document-contract.md) §6 / §6.1——§6
  非目标为什么不再成立、D 的收益/代价、回滚条件。
- ✅ 基线基准（`dev/bench/ds1-baseline.lisp` + `.sh`，只报告不判定）：
  1k / 10k / 100k 行的打开、滚到末尾、中间插入、删除区间、搜索、撤销、内存与启动；
  数字写入本文件 §5。
- ✅ 盘点（`dev/bench/ds1-inventory.sh [--full]`）：`cluffer:` / `buf:` / `edit:point`
  全部调用点，按 P2 / P3 / P4 归组；表进本文件 §6.1。
- **出口（已达成）**：决策修订合并；基线数字写入 §5；盘点表进 §6.1；门禁绿。
  证据与遗留见 §12。

### P1 — `text-document` backend + conformance（2–3 周）✅ 2026-11-09

- ✅ `code/base/text-document.lisp` + `text-document-edit.lisp`（按文件大小 ratchet 拆成
  两层：存储/行索引/位置换算；光标编辑/注解平移）：
  - 从字符串/流构建行级 document；序列化回文本；
  - 实现 document 协议：读、写、事务、位置、注解（interior 插入/删除/替换按行编辑，
    位置可落在 text-run 内部）；
  - revision/通知沿用 SIMPLE-DOCUMENT；line-start 索引增量维护（编辑后不重扫全篇）。
- ✅ conformance 套件：`dev/audits/check-document-conformance.lisp`，413 项，两个
  backend 逐项比较（节点/纯文本/行/位置/编辑/undo/redo/注解 + 100k 抽样）。
- **出口（已达成）**：conformance 全绿；基准优于 cluffer 基线（§5.1），无 fallback。
  证据与遗留见 §12。

### P2 — text-editing / 光标 / 命令（2–3 周）✅ 2026-11-09（四片；单位/perform 归 P3）

- ✅ **第一片（2026-11-09）**：后端中立访问器
  `text-editing/code/accessors.lisp`（`cursor-line-number` / `cursor-column` /
  `buffer-line-count` / `buffer-line-string` / `buffer-error-p`），把
  `base/completion*`、`gui/completion`、`gui/isearch`、`gui-commands` 的直接
  `cluffer:` 引用清到 0（32 处；`cluffer:` 总活代码 239 → 207）。`edit:point`
  本身仍是 cluffer cursor，这部分没动。
- ✅ **第二片（2026-11-09）**：访问器扩到 `cursor-buffer` /
  `cursor-at-end-of-buffer-p` / `buffer-line-width` / `buffer-line-items`；
  `with-current-cursor`、word-motion、help-document、help-buffer-commands、help、
  xref-data、insert/motion-table、main-surface、chat-commands/transcript-render、
  editor-tools/edit/edit-apply、base/document 全部改走访问器。
  `code/gui` 113 → **31**（只剩 delete-table），活代码 `cluffer:` 239 → **141**。
- ✅ **第三片（2026-11-09）**：delete-table（31）、rich-text（10）迁到访问器；
  新增 `cursor-before-p` / `cursor-same-p` / `buffer-line-item-at` /
  `buffer-boundary-error-p`；文件元数据（`buf:` 26 处）收进
  `buffer-filepath` / `buffer-file-write-time` / `buffer-file-saved-p` 访问器。
  **应用层直接 `cluffer:` / `buf:` = 0**（`buf:` 只剩 esa-buffer 的实现）。
- ✅ **第四片（2026-11-09）：document cursor 垂直切片**。text-editing 加
  `make-buffer-point` / `cursor-attached-p` / `detach-cursor`（generic + cluffer
  方法），`site` 初始化不再 `MAKE-INSTANCE` 具体 cursor 类；base 加
  `document-cursor` + `document-cursor-edit`，实现 insert-item(s)/insert-newline /
  delete-item-forward/backward / move-cursor-to-line / clone / mark / cursor 比较 /
  文末判断。`dev/audits/check-document-cursor.lisp` 131 项（含 1000 次确定性随机
  编辑）与 cluffer cursor 逐项对拍全绿。
- ✅ **收尾（2026-11-09）**：`buffer-mixins` 的 `(c:buffer (point …))` 断言改成
  `cursor-buffer`；`push-site-relative` 的 line/position 改访问器；`make-site`
  改成 clone + `move-cursor-to-line`（不再用只认 cluffer line 的 `attach-cursor`）。
  buffer-mixins 已无 cluffer 引用。
- **出口（已达成）**：应用层直接 `cluffer:` / `buf:` = 0；completion 56、isearch 21、
  kill-ring 78、word-motion 101、file-io / platform-* 全绿。**留给 P3**：
  `text-editing` 的 `c:` 昵称（493 处）与 `word`/`sentence`/`paragraph` 单位、
  `edit:perform` 的 document 方法——它们要等 standard-buffer 换成 text-document
  时一起做；`edit:point` 在 standard-buffer 上仍返回 cluffer cursor。

### P3 — 切换标准 buffer / 文件 I/O / 布局（2–3 周）in-progress（第一片 2026-11-09）

- ✅ **第一片（2026-11-09）**：`code/base/text-buffer.lisp`——正文存在
  `text-document` 里的 buffer（`text-document` + `buffer` 元数据 + `mode-mixin`），
  `make-empty-text-buffer` / `make-text-buffer-from-string` /
  `fill-text-buffer-from-stream` / `text-buffer-from-stream`；
  `buffer-text` / `write-buffer-to-stream` 改成 generic：Cluffer 走原实现，
  document 走纯文本/节点写出（对象节点按原规则报错）。`make-buffer-document-session`
  （`:buffer` backend）、`session-edit`、`session-undo/redo`、只读拒绝、改动标记、
  `document-of-buffer`/`document-form` 都已可用。
  `dev/audits/check-text-buffer.lisp` 32 项全绿（含 100k 行写回逐字节一致）。
- ✅ **文件 I/O**：`fill-buffer-from-stream` 加 document-cursor 方法（读盘 → 光标处
  一次插入）；`read-path-into-buffer` / `write-buffer-to-path` 在 text-buffer 上
  跑通（正文、filepath、file-format、modified、写回、再读回）。
  `check-file-io` 增加 text-buffer 一段（8 项）。
- ✅ **decorations ↔ annotations 统一（2026-11-09）**：text-buffer 的
  decorations 是 truth，`document-annotations` 是投影（与 adapter 同向）；
  `add-decoration`/`clear`/`replace` 原样可用，编辑时装饰与注解走同一组
  line/column 映射（`text-document-decoration-hooks` + `text-buffer-decorations`）。
  `document-add-annotation` 写回 decoration，事务快照/撤销恢复 decorations。
- ✅ **.txt 文件 buffer 切换（2026-11-09）**：`make-file-buffer` 对
  text-mode + `:TEXT` 格式建 `text-buffer`（Markdown/对象仍留 Cluffer）。
  后续收敛为**所有 `:TEXT` 文件**（含未知后缀/无模式）都用 text-buffer；
  Markdown/.eik 由 tree document 路径打开，不在 `make-file-buffer` 里。
  `check-text-mode` 57 项、`check-main-surface` 93 项、`check-file-io` 60 项全绿；
  `.txt` 在离屏窗口里走 document surface 已验证。
- ✅ **scratch / 聊天 / transcript 切到 text-buffer（2026-11-09）**：
  `make-new-buffer`、初始主窗格、autosave 恢复、目录锚点、坏页面源码都用
  text-buffer；聊天输入框、help、transcript 因此也走 document 存储。
  `insert-nodes-at-cursor` 加 document-cursor 分派；`with-undo-suppressed` 同时
  关掉 document 撤销（新增 `doc:*document-undo-recording*`）；
  `clear-buffer-text` / `truncate-buffer-at` 加 document 分支。
  `check-transcript-buffer` 21 项、`check-chat-input` 57 项、`check-isearch`
  21 项全绿。
- ✅ **text.editing 原语（2026-11-09）**：document cursor 实现行/项谓词与移动
  （`cursor-beginning-of-line-p` / `-end-of-line-p` / `-item-after/-before` /
  `-forward-item/-backward-item`），`move-item-forward/backward`、
  `back-to-indentation`、`comment`/`uncomment` 不再直接调 Cluffer；
  `.txt`/scratch 上 comment-line 可用（platform-command / command-contract 绿）。
- ✅ **命令事务跨文档修复（2026-11-09）**：命令边界在当前缓冲区开事务；打开文件、
  恢复 autosave 会写**另一块**新缓冲区，原来撞 `document-transaction-error`。
  `call-with-buffer-read-edits` 在目标不同时挂起外层事务，restarts 的
  `:open-source` 恢复路径恢复全绿。
- ✅ **help / package menu 切到 text-buffer（2026-11-09）**：`help-buffer` 改为
  `base:text-buffer` 子类，渲染仍走 document 层；包菜单缓冲区同样改 text-buffer。
  帮助渲染在**另一块**缓冲区上写正文，命令事务下需要挂起（复用
  `call-with-buffer-read-edits`）。位置换算改用 `document-line-column-position`。
  `check-help` 86 项、`check-package-document` 8 项、`check-packages` 54 项全绿。
- ✅ **切换收口（2026-11-10）**：`standard-buffer` 删除，默认空缓冲区走
  `make-empty-text-buffer`（`make-empty-standard-buffer` 只留兼容名）；界面层不再有
  `(typep … 'standard-buffer)`；`derived-buffer` 走 document 事务 + 显式关撤销；
  `edit:point` 是 document cursor；raw 写白名单只剩 derived-buffer 一处。
- ✅ 全量门禁 127/127、全量基准与 P1 conformance 记录见 §5/§12。
- **出口（已达成）**：全量审计全绿；text-buffer 与 tree document 满足同一套 document
  契约（双 backend conformance 审计随第二后端一起删除）；性能门槛通过。

### P4 — 删库（1 周）in-progress

- ✅ **derived-buffer 去 Cluffer（2026-11-09）**：`clear-buffer-text` /
  `truncate-buffer-at` 只接受 document 存储（text-buffer），一次 replace/delete；
  transcript 审计改为全程 text-buffer。raw 写白名单从 2 个文件 5 处降到
  **1 个文件 1 处**（只剩 standard-buffer 的引导填充）。
- 新增门禁 `storage-boundary`（131）：GUI 零 `cluffer:`；`code/base` 只允许
  6 个后端文件；`text-editing` 的 `c:` 引用 ≤486，P4 每清一块往下调。
- ✅ **yank / insert-fragment 走 document（2026-11-09）**：`insert-fragment`
  用 `edit:cursor-*` 取位置，节点经 `insert-nodes-at-cursor` 进 document；
  fragment 的注解按插入点换算成 decorations。**C-y 在 text-buffer 上可用**；
  带 inline object 的 fragment 仍只支持 Cluffer 目标（P4 对象路径）。
  `check-text-buffer` 67 项。
- ✅ **P4 完成（2026-11-10）**：全量门禁 **127/127**；`code/` 与
  `text-editing/` 不再有 `cluffer:`/`c:` 引用；`standard-buffer` 类、adapter、
  document-edits、`cluffer/`、`stealth-mixin/` 全部删除；默认缓冲区与所有
  文件缓冲区都是 text-buffer，legacy `:DOCUMENT` 读入时写成 document 节点；
  对象节点支持混合行编辑、对象 fragment 与 .eik 往返。
- ✅ **收尾槽清理（2026-11-10）**：`buffer` 上 adapter 时代的
  `%document-revision` / undo / redo / listeners / undo-open / change-generation
  槽与导出删除；`seal-undo-group` 变 no-op（document 事务自己合并）。
- ✅ **stealth-mixin 删除（2026-11-10）**：`stealth-mixin/` 目录与依赖删除；
  filepath / file-write-time / file-saved-p / name 变成 `base:buffer` 的普通槽，
  `buffer-metadata.lisp` 只把 esclados 的 `utils:name` / `buf:*` 协议显式转发；
  `esa-buffer.lisp` 删除，GUI 的 `buf:` 引用归零。
- ✅ **Cluffer 删除（2026-11-10）**：`cluffer/` 整个目录、`eikonal.cluffer*`
  系统依赖、`text-editing` 的 Cluffer 后端与测试全部删除；text-editing 的
  `c:` 引用 **0**（storage-boundary 上限归零）；`text-editing` 现在只用
  cursor-* / buffer-line-* 中立访问器，document cursor 提供实现。剩下
  `stealth-mixin`（文件元数据混入）等下一刀。
- ✅ **text-editing 开始去 Cluffer（2026-11-10）**：accessors 的 22 个
  c:cursor 方法、cursor-utilities 的 3 个删除；predicates / line-utilities /
  direction / types / delimiter-pairs / deletion 改为中立访问器，delete 方法
  特化到 document cursor。`text-editing` 的 `c:` 引用 **432 → 296**，
  storage-boundary 上限同步降。
- ✅ **删除 standard-buffer / adapter（2026-11-10）**：`standard-buffer`、
  `document-adapter`、`document-edits` 三个文件删除；`code/base` 的 `cluffer:`
  引用降为 **0**；`buffer-fragment` / `insert-nodes-at-cursor` 移到
  `buffer-document-neutral.lisp`；`with-undo-suppressed` / `seal-undo-group`
  保留为 document 语义；file-io 的 buffer/cluffer 方法删除；API 导出表同步。
- ✅ **editor-edit 跨节点 op（2026-11-09）**：text-document 的 op 允许跨节点
  （文档层一次 replace，区间里只允许 text/line-break），只读检查对
  `base:buffer` 生效；platform-edit 审计迁到 text-buffer 并全绿。
- ✅ **默认翻到 text-buffer（2026-11-09）**：`make-empty-standard-buffer` 现在
  返回 text-buffer，Cluffer 构造改名 `make-cluffer-buffer`（内部，仅对照/过渡用）。
  删掉纯对照审计：document-conformance / document-cursor / document-projection /
  document-write-paths（门禁 131 → 127）。其余审计全部迁到 text-buffer；
  editor-edit 补跨节点 op 后，platform-edit 也用 text-buffer。
  配套补的 document 能力：对象可在任意列插入（insert-item/insert-fragment）、
  `perform` 落到 site、region 的 compute-region-arguments/map-items、text-buffer
  的只读检查、annotation 变更不前进内容 revision。
- ✅ **审计迁移第二批（2026-11-09）**：main-surface / text-mode / modes 改用
  text-buffer；配套 text.editing 中立化：`call-with-cloned-cursor` 变 generic
  （document cursor 克隆自身位置）、document cursor 补 `items` 与
  `buffer-boundary` / `line-boundary` 的 move；text-document 的写方法检查
  `buffer-read-only-p`（session 先建好也能拒绝只读写）。
- ✅ **审计迁移第一批（2026-11-09）**：undo / session-undo / document-surface /
  annotation-authority / document-capabilities / document-bypass /
  command-contract / agent-eval 改用 text-buffer 并全绿；`buffer-line-items` /
  `buffer-line-item-at` 对 text-document 开始按节点返回（对象一个 item），
  editor-edit 的对象替换因此能正确拒绝跨对象替换。默认 make-empty 仍 Cluffer。
- ✅ **command 级合并撤销进 document（2026-11-09）**：`document-transaction`
  增加 `amalgamate-p`，`call-with-document-command-transaction` 记下它；
  simple-document 的提交在连续 typing 时把新编辑并进上一条（与 adapter 同义）。
  `check-undo` / `check-session-undo` 改用 text-buffer 且全绿（47 / 14 项）。
  默认已翻（见下一条）。
- ✅ **对象统一（2026-11-09）**：`text-document` 的混合节点编辑落地——
  含 `:inline-object` 的行插入/删除不再整行重建成纯文本，而是按列重建节点
  （对象保留/按区间删除）；`insert-nodes-at-cursor` 支持对象节点（节点边界）；
  带对象的 fragment 能插进 text-buffer。`make-file-buffer` 对 `:DOCUMENT` 也建
  text-buffer，页面元素经 `insert-document` 写成节点、保存走
  `document-of-buffer` 的 document 投影。**GUI 不再创建 standard-buffer**。
  `check-text-buffer` 73 项，file-io/document-eik 全绿。
- ✅ **删死命令（2026-11-09）**：`text-editing/code/expression` 整块删除
  （没有分析器，C-M-f/b/e/a、C-M-k/BS、C-M-Space、C-M-h 只会报错）；配套
  motion-table/delete-table 的 command specialization、`edit.exp` nickname 一并删。
  `change-case-document` 及其 `case-edit.lisp`（命令表已删、只有审计在调）也删除。
  `text-editing` 的 `c:` 引用 **442 → 431**。
- ✅ **删 legacy `EDIT.SEARCH`（2026-11-09）**：GUI 的 isearch 本来就在
  `BUFFER-TEXT` 上扫描，这套 Cluffer 游标的增量搜索引擎没有用户；整块删除
  （`text-editing/code/search` 与 test/search、`search-state-mixin` 从
  standard-buffer 的组合里去掉、两个 `edit.search` nickname、bench 的旧
  `search` 指标）。`text-editing` 的 `c:` 引用 **486 → 442**，审计上限同步下调。
- ✅ **单位移动（2026-11-09）**：document cursor 补 `item` / `line` / `semi-line`
  的 `move`（新文件 `document-cursor-move.lisp`），GUI 用 WB1 的词边界补
  `word` 的 `move`；delete-table 的位置换算全部改中立后，**C-k / M-d / M-BS
  在 text-buffer 上可用**。
- ✅ **句/段/整缓冲区单位（2026-11-09）**：`document-unit-motion.lisp` 用整篇
  纯文本扫描补 `sentence` / `paragraph` / `buffer` / `semi-buffer` 的 `move`
  （段落空行分界；句子 `. ! ?` 含中文标点、跳过收尾引号）。M-e/M-a、C-up/C-down、
  删句/删段/整缓冲区删除在 text-buffer 上可用。`change-case-document` 仍没有
  命令入口。

### P4 — 删库（1 周）

- 删除 `cluffer/` 系统与全部 `eikonal.cluffer:` 引用；
- 删除 `stealth-mixin/`（没有 cluffer buffer 协议就没有这个 MOP hack）；
- 删除/缩小 `document-adapter.lisp`；
- 更新 `document-contract.md` §6、`document-model.md` §2.1、`status.md`、
  相关审计与白名单。
- **出口**：`grep -r eikonal.cluffer` = 0；127 审计全绿；最终基准入档。

## 5. 性能门槛（P0 定基线，P1/P3 判定）

**cluffer 基线（2026-11-09，SBCL 2.6.0，`--dynamic-space-size 4096`，
`dev/bench/ds1-baseline.sh`；单位 ms）：**

| 场景（1k / 10k / 100k 行） | 1k | 10k | 100k |
|---|---:|---:|---:|
| 打开（读文件 + 填 buffer） | 61.0 | 391.0 | **3,740.2** |
| 首次排版 `typeset-document` | 18.0 | 154.0 | **1,414.1** |
| 滚到末尾（末行 caret + 末屏 boxes，缓存命中） | 0.002 | 0.002 | 0.002 |
| 中间插入一个字符（`document-insert`） | 0.15 | 1.21 | **14.8** |
| 删除中间 50 行（`document-delete`） | 3.85 | 4.55 | **14.5** |
| 搜索（单次命中末行，整篇扫描） | 53.0 | 342.0 | **3,264.2** |
| 撤销 50 行删除（`document-undo`） | 1.15 | 1.55 | 1.50 |
| 内存：全 GC 后 RSS（MB） | 100.2 | 144.1 | **585.5** |
| 启动：load + open + layout | 1,889 | 2,353 | **6,977** |

读法：`open` 是 char-by-char 填 cluffer（3.7s/100k 是当前最大单点）；`layout` 与
`search` 是超线性；`startup` 含 quickload（约 1.8s，各档相同）。100k 行 isearch 在
SBCL 默认 1GB 动态空间里**堆耗尽**，所以 runner 固定 4GB；内存看 `rss-after-gc`
（VmHWM 受 GC 触发点影响，换堆会变，P1/P3 必须同脚本同堆比较）。内存大约是
5 KB/行，**大头还没拆**（layout/view cache vs 节点/存储）；P1 先拆账，再谈 1.5×。
完整原始记录：`dev/bench/ds1-baseline.sexp`。

**D 的门槛（相对上表）：**

| 条件 | 门槛 |
|---|---|
| 1k / 10k 行：打开、滚动、编辑、搜索、撤销 | ≤ 1.2× 基线 |
| 100k 行：打开、滚到末尾、中间插入、搜索 | ≤ 1.5×（p95） |
| 内存（100k 行，全 GC 后） | ≤ 1.5× |
| 启动（加载 100k 行） | ≤ 1.2× |

不过关时的 fallback（仍是 D，不退回 cluffer）：

1. 行级节点改成 `text-line`（一行一个字符串节点，隐式换行）；
2. 用 rope / line-vector 做内部存储，document 协议不变；
3. 懒索引 + 分块。

**不要**用 per-character node 换性能。

### 5.1 P1 的 text-document（D 的 backend）

`code/base/text-document.lisp` + `text-document-edit.lisp`，同一脚本、同一 4GB 堆：

| 场景（1k / 10k / 100k 行） | 1k | 10k | 100k | 100k / cluffer |
|---|---:|---:|---:|---:|
| 打开 | 3.0 | 4.0 | 24.0 | 0.006× |
| 首次排版 | 11.0 | 81.0 | 1,105.1 | 0.78× |
| 滚到末尾 | 0.002 | 0.002 | 0.001 | 同量级 |
| 中间插入一个字符 | 0.12 | 0.98 | 10.6 | 0.72× |
| 删除中间 50 行 | 0.13 | 1.06 | 10.2 | 0.70× |
| 撤销 50 行删除 | 0.02 | 0.17 | 1.8 | 1.2×（绝对值 1.5→1.8ms） |
| 内存：全 GC 后 RSS（MB） | 100.1 | 135.4 | 499.7 | 0.85× |
| 启动：load + open + layout | 1,842 | 1,888 | 2,939 | 0.42× |

结论（G1）：所有可比场景都在 §5 门槛内；打开/插入/删除/内存/启动都优于 cluffer。
两处要记住的口径：

- 插入/删除走「改行 → 换节点 → 增量更新行索引」，100k 行一次约 10ms；其中整段
  50 行删除仍是一次事务、一条撤销。
- `search` 仍 n/a：isearch 接线是 P2 的工作（P0 基线里 100k 行 isearch 3.3s 且默认
  1GB 堆耗尽，是 P2 必须重新面对的硬点）。
- 基准是单次/自适应用例的均值，不是 p95；p95 与连续输入在 P3 的门槛里补。

### 5.2 参考：现有 tree document（不是 D 的 backend）

同一脚本对 `make-text-document`（行级 text-run + line-break，向量存储）跑同样场景；
它证明「行级节点」本身不是性能瓶颈，也暴露 D 要补的缺口：

| 场景（1k / 10k / 100k 行） | 1k | 10k | 100k |
|---|---:|---:|---:|
| 打开 | 3.0 | 5.0 | 22.0 |
| 首次排版 | 11.0 | 81.0 | 1,103.1 |
| 中间插入 | 0.01 | 0.10 | 0.88 |
| 删除 50 行 | 0.02 | 0.10 | 0.52 |
| 撤销 50 行删除 | 0.01 | 0.08 | 0.39 |
| 内存：全 GC 后 RSS（MB） | 99.1 | 136.0 | 499.7 |
| 启动：load + open + layout | 1,832 | 1,904 | 2,951 |

注意：它**没有** isearch/搜索实现（P2 才接）、没有 buffer 语义（read-only/modified/
file-format）、没有命令/模式集成；这些正是 P2/P3 的工作量所在。插入/删除是整向量
复制（O(n)），100k 行 0.5–0.9ms 可接受，但 P1 要核对 `p95` 与连续输入。

### 5.3 P3 实测：text-buffer（实际用户路径）

`dev/bench/ds1-baseline.sh "100000" "text-document text-buffer"`，2026-11-09，
4GB 动态空间；数据在 `dev/bench/ds1-baseline-p3.sexp`。

| 场景（100k 行） | cluffer 基线 | text-document | text-buffer | 门槛（P0） |
|---|---:|---:|---:|---:|
| 打开 | 3,875 | 25.0 | 27.0 | ≤1.5× |
| 首次排版 | 1,454 | 1,133.1 | 1,417.1 | ≤1.5× |
| 中间插入 | 15.0 | 10.6 | 11.2 | ≤1.5× |
| 删除 50 行 | 15.0 | 10.4 | 10.8 | ≤1.5× |
| 撤销删除 | 1.5 | 1.4 | 1.8 | ≤1.5× |
| 搜索：GUI isearch 扫描 | 54.0 | 54.0 | 54.0 | ≤1.5× |
| 全 GC 后 RSS（MB） | 586.3 | 500.1 | 500.4 | ≤1.5× |
| 启动（load+open+layout） | 7,171 | 3,357 | 3,288 | ≤1.5× |

结论：text-buffer 的可比场景都在 §5 门槛内；打开/插入/删除/内存/启动都优于 cluffer。

**搜索口径的更正**：GUI isearch 本身是「`BUFFER-TEXT` 上扫描偏移 + 行/列换算 +
decorations」，不依赖 Cluffer 游标，所以 text-buffer 上本来就能用（`check-isearch`
的聊天输入框就是 text-buffer）。基准新增 `search-ui` 测这条真实路径：三个后端
都是 54ms。旧指标 `search` 测的是 `EDIT.SEARCH:SEARCH`（Cluffer 游标的增量引擎），
GUI 不使用它；该引擎仍没有 document-cursor 方法，留到 P4 清理或按需移植。

## 6. 盘点与 Conformance 矩阵

### 6.1 调用点盘点（P0，2026-11-09）

命令：`dev/bench/ds1-inventory.sh`（`--full` 打印每一处 `file:line`）。口径：`*.lisp`
/ `*.asd` 里**出现该前缀的行数**。

| 组 | 位置 | `cluffer:` | `buf:` | `edit:point` | `move-cursor-to-line` |
|---|---|---:|---:|---:|---:|
| P2 应用层 | `code/gui/`（19 个文件） | 113 | 26 | 57 | 35 |
| P2 应用层 | `text-editing/`（5 个文件） | 34 | 0 | 0 | 20 |
| P2 应用层 | `code/rich-text/` | 10 | 0 | 0 | 0 |
| P2 应用层 | `code/base/completion*`（2 个文件） | 16 | 0 | 2 | 0 |
| P3 后端/IO | `code/base/` 8 个文件 | 66 | 0 | 7 | 3 |
| 门禁/测试 | `dev/audits/` | 68 | 0 | 0 | 27 |
| 旧发布归档 | `dist/archive/` | 23 | 0 | 0 | 6 |

单文件最多的：

| `cluffer:` | 数量 | 归属 |
|---|---:|---|
| `code/gui/clim-esa/base/delete-table.lisp` | 31 | P2 |
| `code/base/document-adapter.lisp` | 23 | P3（P4 缩小/删除） |
| `code/base/derived-buffer.lisp` | 17 | P3 |
| `text-editing/code/expression/utilities.lisp` | 13 | P2 |
| `code/base/document-edits.lisp` | 13 | P3（原语记录） |
| `code/gui/clim-esa/help-document.lisp` | 12 | P2 |
| `code/gui/clim-esa/word-motion.lisp` | 11 | P2 |
| `code/gui/clim-esa/completion.lisp` | 11 | P2 |
| `code/base/completion-sources.lisp` | 10 | P2 |
| `code/rich-text/rich-text.lisp` | 10 | P2 |

| `buf:` | 数量 | 说明 |
|---|---:|---|
| `code/gui/clim-esa/files.lisp` | 14 | 文件元数据 |
| `platform-command.lisp` / `gui.lisp` / `gui-frame.lisp` / `base/esa-buffer.lisp` | 各 2 | 文件元数据 / stealth mixin 挂载点 |
| `platform.lisp` / `dired-actions.lisp` / `base/delete-table.lisp` | 各 1 | 文件元数据 |

归组结论：

- **P2 要清零**：`code/gui/` 113 + `text-editing/` 34 + `rich-text/` 10 +
  `base/completion*` 16 = **173 处**（adapter/backend 除外）。其中 `buf:` 26 处是
  文件元数据，并入 P3 的 buffer 语义迁移，不是文本存储。
- **P3 迁移 66 处**：adapter 23、derived-buffer 17、document-edits 13、fragment-buffer 4、
  file-io 4、file-io-write 4、standard-buffer 1。
- **P4 删除**：`cluffer/` 3,476 行 + `stealth-mixin/` 76 行 + adapter（P4 缩小到
  没有 buffer backend 后删除）；同步改 68 处审计引用。
- **`dist/archive/` 23 处不动**：旧发布归档，不是活代码。

### 6.2 Conformance 矩阵（P1 起）

**套件已落地**：`dev/audits/check-document-conformance.lisp`（413 项，2026-11-09
两个 backend 全绿；100k 行只比节点数/纯文本/抽样位置）。覆盖下面「文件/编辑/光标/
选区/事务/注解」几组；isearch/补全（P2）、嵌套块（P3）、只读/文件格式（P3）尚未接。

同一组用例，cluffer backend 与 text-document 各跑一遍，结果必须一致：

| 组 | 用例 |
|---|---|
| 文件 | 空文件、单行、无尾换行、CRLF、100k 行、只读 |
| 编辑 | 行首/行尾/中间插入；删除字符/整行/区间；split/join line |
| 光标 | 左右、行首/行尾、上下行（列保持）、跨行选择 |
| 选区 | 单行、多行、跨块（tree）、反向选择 |
| 事务 | 一次命令一条撤销；连续输入合并；redo |
| 注解 | 插入/删除后 span 平移；跨行 annotation |
| 搜索/补全 | 大小写、正则、从光标向前/后、预览 |
| 嵌套 | 表格里套列表/代码块的光标进出（tree） |

## 7. 收益 / 删除清单

- `cluffer` 3,476 行 + `stealth-mixin` 76 行（MOP hack）+ adapter 的 block 拒绝；
- 两处 raw 写白名单（`standard-buffer` / `derived-buffer`）与对应守卫；
- “两套坐标”的长期维护成本（completion/isearch/platform 的特判）；
- `document-contract` 从“一个编辑契约 + 双存储”变成“一个存储”；
- 嵌套容器天然支持，不再有“buffer 装不下表格”。

## 8. 风险与缓解

| 风险 | 缓解 |
|---|---|
| 大文本性能回退 | P0 基线 + P1/P3 门槛；fallback 到行级/rope，不退回 cluffer |
| `text-editing` 的 point 重写 | 先实现 `site` 适配层；不动 6.7k 的其余部分；必要时只换 buffer-mixins |
| 按行命令（C-a/C-e/↑/↓/isearch） | 用 document 位置 + 视觉行映射；软换行边界不破 |
| buffer 语义迁移（read-only/modified/format/properties） | 逐项建 conformance 用例，先测后切 |
| codec/raw span | 纯文本是退化 document；Markdown 源码保真仍由 codec raw span 承担 |
| 测试面大 | 分阶段跑 `--only`；P3 前不动 cluffer，可随时回滚 |
| 与现行契约冲突 | P0 先修订 §6；未修订前不开工 |

## 9. 不做

- 不做 per-character node；不做 CRDT / 协同编辑；不做跨缓冲区原子编辑；
- 不把软换行做成语义节点（行粒度是永久边界）；
- 不整体删除 `text-editing`（只换它的 cluffer backend）；
- 不做“没有 conformance、没有基准”的大爆炸切换。

## 10. 文件所有权（每阶段一个窗口）

- P0：`documentation/`、`dev/bench/`；
- P1：`code/base/text-document.lisp`（新）、`code/base/eikonal.base.asd`、
  `dev/audits/check-document-*`、conformance 测试；
- P2：`text-editing/code/buffer-mixins.lisp`、`code/base/completion*.lisp`、
  `code/gui/clim-esa/{isearch,platform,files,gui-commands}.lisp`；
- P3：`code/base/{standard-buffer,derived-buffer,document-adapter,document-session*}.lisp`、
  `code/gui/clim-esa` 的 buffer 消费点；
- P4：`cluffer/`、`stealth-mixin/`、asd、审计/文档。
- `document-position` 同一时间只允许一个窗口改（沿用 UD1 约束）。

## 11. 决策门槛

1. **G0** ✅ 2026-11-09：§6 非目标修订合并（[document-contract.md](../document-contract.md) §6.1）；
2. **G1** ✅ 2026-11-09：conformance 双 backend 一致（413 项，0 失败）+ 基准全部
   在门槛内（[§5.1](#51-p1-的-text-documentd-的-backend)），未启用 fallback；
3. **G2**：新 backend 上 127 审计全绿；
4. **G3**：G2 之后才允许删 cluffer。
5. G1 失败且 fallback 也失败 → 回到目标 A，记录原因；不硬推。

## 12. 结果

### P0（2026-11-09）

**改了哪些文件**

- `documentation/document-contract.md`：标题/§1/§2/§4/§5 的目标 A→D 说明；§6 重写
  （撤销「不把存储换成节点」，保留 per-character / 软换行 / CRDT / 跨缓冲区非目标）；
  新增 §6.1 G0 决策（为什么、收益、代价、回滚条件）。
- `documentation/tasks/DS1-single-storage.md`：状态 design→in-progress；§2 数字按
  实测复核；§4 P0 标完成；§5 填 cluffer 基线 + tree document 参考；§6.1 盘点表；
  §11 G0 标完成；本节。
- `documentation/tasks/README.md`、`documentation/README.md`、`documentation/status.md`、
  `documentation/document-model.md`：DS1 状态、缺口与「下一步 P1」；文档索引改目标 D。
- `dev/bench/ds1-baseline.lisp` + `dev/bench/ds1-baseline.sh`：1k/10k/100k 的
  buffer（cluffer）与 tree document 同场景基准；只报告不判定；结果写
  `dev/bench/ds1-baseline.sexp`。
- `dev/bench/ds1-inventory.sh`：`cluffer:` / `buf:` / `edit:point` /
  `move-cursor-to-line` 的可复现盘点。

**跑过哪些命令**

- `dev/bench/ds1-inventory.sh`（汇总见 §6.1）
- `dev/bench/ds1-baseline.sh "1000 10000 100000" "buffer document"`（~1 分钟；
  `=== DS1-BASELINE-OK ===`）
- 门禁：`./dev/check-all.sh --changed`——实际跑满 127 个审计，
  `=== CHECK-ALL-OK ===`（2026-11-09 00:22）。

**基准数字（摘要；全表与读法见 §5）**

- cluffer：100k 行打开 3,740 ms、首次排版 1,414 ms、中间插入 14.8 ms、删 50 行
  14.5 ms、搜索 3,264 ms、撤销 1.5 ms；全 GC 后 RSS 586 MB；启动（load+open+layout）
  6,977 ms。
- 默认 1GB 堆上 100k 行 isearch **堆耗尽**（P0 新发现）；runner 固定 4GB。
- tree document 参考：100k 行打开 22 ms、排版 1,103 ms、插入 0.88 ms、删 50 行
  0.52 ms、RSS 500 MB——行级节点本身不慢，缺的是搜索/buffer 语义/命令集成。

**遗留 / 下一步**

- P1：新增 `text-document` backend（行级存储 + line-start 索引 + revision/通知）+
  conformance 套件；P1 要接进本文件的 §6.2 矩阵，并用同一 `ds1-baseline.sh` 复测
  100k（同 4GB 堆）。
- 基准脚本只在 Linux（读 `/proc/self/status`）上报内存；非 Linux 只报时间，不红。
- `dist/archive/` 的 23 处 `cluffer:` 不动；P4 删库时同步清 `dev/audits/` 的 68 处。

### P1（2026-11-09）

**改了哪些文件**

- `code/base/text-document.lisp`（存储/行索引/`(行,列) ↔ position`/序列化）+
  `code/base/text-document-edit.lisp`（interior 插入/删除/替换 + 注解平移）；按
  `check-file-size` 的 25 defs 上限拆成两层。
- `code/base/eikonal.base.asd`、`code/base/packages.lisp`：接进系统与导出。
- `dev/audits/check-document-conformance.lisp`：413 项双 backend conformance
  （门禁注册见下一提交；`--only 'document-conformance'` 可单跑）。
- `dev/bench/ds1-baseline.lisp`：新增 `text-document` backend；数据
  `dev/bench/ds1-baseline-p1.sexp`。
- `documentation/document-contract.md` §4：写原语的位置粒度按 P1 实测校正
  （buffer/text backend 接受 text-run 内部位置；SIMPLE-DOCUMENT 只接受节点边界）。

**跑过哪些命令**

- `sbcl --non-interactive --load check-document-conformance.lisp` →
  `413 项，失败 0`，`=== CONFORMANCE-OK ===`。
- `DS1_BENCH_OUT=dev/bench/ds1-baseline-p1.sexp dev/bench/ds1-baseline.sh
  "1000 10000 100000" "text-document"` → `=== DS1-BASELINE-OK ===`。
- 门禁：`./dev/check-all.sh --only 'document-*'`（结构 + 构建 + document 审计）。

**基准数字（摘要；全表见 §5.1）**

- 100k 行：打开 24 ms、排版 1,105 ms、中间插入 10.6 ms、删 50 行 10.2 ms、撤销
  1.8 ms、全 GC 后 RSS 500 MB、启动 2,939 ms——全部在 §5 门槛内，打开/插入/删除/
  内存/启动都优于 cluffer。
- 1k/10k 的插入也快于 cluffer（0.12/0.98 ms vs 0.15/1.21 ms）。
- conformance 覆盖：文件形状（空/单行/无尾换行/空行/CRLF）、行首/行尾/行中/拆行/
  合行/跨行删除/替换、位置双向换算、一次编辑一条撤销、undo/redo、注解 span 平移。

**遗留 / 下一步**

- P2：isearch/补全/命令层不再直接读 `cluffer:`；100k 行 isearch 的 1GB 堆耗尽与
  3.3s 是 P2 的硬点。
- text-document 目前拒绝含行内对象的行的文本编辑（`DS1 P3`）；对象/块节点的写
  路径、buffer 语义（read-only/modified/file-format）、p95 与连续输入留到 P3。
- 行索引不按 revision 缓存，靠编辑路径显式维护；新增写路径必须记得失效（文件头
  与 `%line-starts` 的 docstring 已写明）。

### P2（进行中，2026-11-09 第一片）

**改了哪些文件**

- `text-editing/code/accessors.lisp`（新）+ `eikonal.text.editing.asd` +
  `package.lisp`：后端中立访问器。现在只有 cluffer 方法；text-document 的
  document cursor 接进来时加方法即可，调用点不用改。
- `code/base/completion.lisp`、`code/base/completion-sources.lisp`、
  `code/gui/clim-esa/completion.lisp`、`code/gui/clim-esa/isearch.lisp`：
  `cluffer:line-number` / `cursor-position` / `line-count` / `find-line+items`
  → `edit:` 访问器（0 处直接引用）。
- `code/gui/clim-esa/gui-commands.lisp`：命令循环兜底从
  `(or cluffer-error editing-condition eikonal.error)` 改成
  `error` 捕获 + `edit:buffer-error-p` / `typep` 判断；行为不变，应用层不再写
  Cluffer 条件类型。

**跑过哪些命令**

- `./dev/check-all.sh --only 'completion,isearch,document-*'` → 18/18，
  `=== CHECK-ALL-OK ===`（completion 16:49:00、isearch 16:49:02 全绿）。
- `check-style` / `check-file-size` / `check-doc-facts` 绿。

**数字 / 遗留**

- 活代码 `cluffer:` 前缀 239 → **100**：`code/gui` 113 → 0、`code/base` 应用侧
  16 → 0、`rich-text` 10 → 0；只剩 `text-editing` 34 与 `code/base` 后端 66（P3）。
  **口径注意**：text-editing 内部大量用 `c:` 本地昵称，另有 **493 处**，不计入
  `cluffer:` 前缀这一列；它是编辑引擎，P4 随 cluffer 一起清。
- `buf:` 26 → 9，且 9 处全在 `esa-buffer.lisp` 的实现里（mixin + 访问器方法）；
  files/platform/autosave/dired 的调用点已全部改用 `buffer-filepath` 等。
- 第三片新增的访问器：`cursor-before-p`、`cursor-same-p`、`buffer-line-item-at`、
  `buffer-boundary-error-p`，以及文件元数据三组（含 setf）。
- P2 收尾（2026-11-09）：document cursor 垂直切片 + buffer-mixins 中立化；P2 出口
  判据达成。剩给 P3：`text-editing` 的 `c:` 昵称（493 处）、word/单位/perform 的
  document 方法、`edit:point` 的 backend 化——都与 standard-buffer 切换一起做。
- 访问器覆盖「读行/列/行文本/行 item/光标比较/文件元数据」，跨行移动仍走
  `edit:move-cursor-to-line`。

**第二片的验证**

- `./dev/check-all.sh --only 'word-motion,help,main-surface,editor-tools,chat-*,document-*,completion,isearch'`
  → **50/50，`=== CHECK-ALL-OK ===`**（document-surface 125、document-unification 56 等全绿）。
- `check-style` / `check-file-size` / `check-doc-facts` 绿。

**第四片（document cursor）**

- 新增 `code/base/document-cursor.lisp`（cursor 类/条件/位置换算/移动/clone，
  25 defs）+ `document-cursor-edit.lisp`（插入/删除/边界，11 defs），按 file-size
  ratchet 拆开。
- text-editing：`make-buffer-point` / `cursor-attached-p` / `detach-cursor`，
  `site.lisp` 的初始化、detach、preferred-column、print-items 全部改走 generic /
  访问器（site.lisp 已无 cluffer 引用）。
- `dev/audits/check-document-cursor.lisp`：cluffer site 与 text-document site 对拍，
  131 项，含 1000 次确定性随机编辑（插入/前后删除/移动）；文本、光标 (行,列)、
  文末判断、边界失败、clone/mark 全一致。
- 踩到的坑：删除把两行合并后，原来保存的「行尾缺口」节点位置会指到新行的行尾
  （列偏大）；cursor 必须在删除后按 (行, 列) 重算，不能复用旧 position。

**第三片的验证**

- `./dev/check-all.sh --only 'file-io,platform-*,dired,kill-ring,runtime-recovery,buffer-switch,init-file'`
  → **14/14，`=== CHECK-ALL-OK ===`**（kill-ring 78 项等全绿）。
- `check-style` / `check-file-size` / `check-doc-facts` 绿。

### P3（进行中，2026-11-09 第一片）

**改了哪些文件**

- `code/base/text-buffer.lisp`（新）：`text-buffer` 类与建/填函数。
- `code/base/file-io.lisp`、`file-io-write.lisp`：`buffer-text` /
  `write-buffer-to-stream` 改 generic；Cluffer 方法保持原行为，document 方法按节点
  写纯文本（非 text/line-break 报错）。
- `code/base/eikonal.base.asd`、`packages.lisp`：接进系统与导出。
- `dev/audits/check-text-buffer.lisp`：44 项（建/填/写、改动标记、session 编辑/
  undo/redo、只读、元数据、对象报错、text.editing point/insert/delete/mark、
  position→(行,列) 对拍、100k 行）。

**跑过哪些命令**

- `check-text-buffer.lisp` → 44 项，0 失败，`=== TEXT-BUFFER-OK ===`。
- 门禁：`./dev/check-all.sh --only 'file-io,document-*,tree-*,block-edit-fuzz,markdown-*,kill-ring,isearch,completion,editor-tools,chat-*'`；
  全量 `./dev/check-all.sh --full` → **130/130，`=== CHECK-ALL-OK ===`**
  （2026-11-09 02:29）。

- 文件 I/O：`check-file-io.lisp` 增加 text-buffer 段（8 项：读盘正文、file-format、
  modified、编辑、写回 filepath、再读回），全部通过。
- 装饰/`.txt` 切换后跑全量：`./dev/check-all.sh --full` → **130/130，
  `=== CHECK-ALL-OK ===`**（2026-11-09 08:40），`.txt` 在离屏窗口里走 document
  surface 由 `check-main-surface` 93 项覆盖。

**踩到的坑**

- text.editing：`item-after-cursor*`/`move-item-*`/`back-to-indentation` 原来直接
  `c:`；改成中立访问器后 document cursor 也有行/项语义，`comment`/`uncomment`
  因此可用（`check-text-buffer` 62 项含注释与跨行移动）。
- 命令事务：跨文档守卫是对的，**打开文件/渲染帮助**要挂起外层事务（目标缓冲区不是
  当前文档）；否则恢复/打开/帮助命令会静默失败成 NIL。
- 帮助/包菜单/大小写替换/`insert-node-at-point` 里的 `buffer-document-position` 是
  adapter 专属；换成 `document-line-column-position` 后，text-buffer 的链接跳转、
  当前包名、大小写替换才走得通。
- 聊天上下文 `buffer-object-bearing-p` 对 text-buffer 直接 `(some … document)` 会拿
  document 对象当列表遍历；改用 `text-document-has-objects-p` / 节点遍历，
  `buffer-ai-text` 才能给纯文本原文。
  审计助手同样不能直接 `cluffer:line-number` / `cursor-position`。
- scratch/聊天：`make-new-buffer` 换成 text-buffer 后，聊天输入框/help/transcript
  跟着迁移；`insert-nodes-at-cursor` 原来直接读 cluffer 行号，加 document-cursor
  分派后 INSERT-CHARACTERS 可用；审计里 `caret-matches-buffer-point-p` 之类
  也要用 `edit:cursor-line-number`/`cursor-column`，不能直接 `cluffer:`。
- 派生刷新：`with-undo-suppressed` 原来只关 Cluffer 原始写；document 事务提交
  改看 `doc:*document-undo-recording*`（revision/通知照常），transcript 重建
  才不会往撤销栈里塞条目。
- 装饰：text-buffer 按 decorations=truth 实现，`document-annotations` 投影；
  `check-text-buffer` 扩到 56 项（add/clear、编辑平移、拆行、undo 恢复、
  annotation 写回）。
- `simple-document` 的 `map-document-annotations` 原来走 `document-annotations`
  访问器；text-buffer 把它改成投影后，节点替换**中途**调用会拿过期行索引
  （实测 boundary error、缓冲区被清空）。内部映射改用 `%ANNOTATIONS` 槽。
- `text-buffer` 的 superclass 顺序：`mode-mixin` 必须在 `buffer` 前面，否则
  `buffer` 上 `buffer-mode` 等返回 NIL 的默认方法会盖掉 slot accessor（setf 后
  读回 NIL，`.txt` 打开不设模式）。
- `main-surface` 的 view-state 快照直接用 `buffer-document-position`（adapter
  专属）；改走 `document-line-column-position`，text-buffer 也能用。
- 读盘设置的是 write-time/saved/format，**不设 filepath**（那是 make-file-buffer 的
  事）；审计里别在 read 后断言 filepath。
- `text-document-edit.lisp` 里的 `%nodes-text` 与 `document-session-tree.lisp` 的
  同名函数冲突（同一包、后加载的覆盖前者），只有传入真正 `line-break` 节点时才
  炸出来；已改名 `%text-document-nodes-text`。这类同包私有函数重名应在新增时
  先 grep。

## 13. P2 主体：document cursor（2026-11-09，垂直切片已落地）

**依赖方向。** `eikonal.base` 依赖 `eikonal.text.editing`，反向不行；所以
`document-cursor` 类与它针对 `text-document` 的方法放 **base**，text-editing 只加
「造点/解绑」这类 generic 和 cluffer 方法：

- text-editing 新增：`make-buffer-point (buffer &key line column)`、`detach-cursor`
  （或复用现有 `detach`）、`cursor-attached-p`；cluffer 方法保持现状。
- base 新增：`document-cursor`（slots：document、position）+ 上述 generic 的
  text-document 方法 + `cursor-line-number`/`cursor-column`/`clone-cursor`/
  `insert-items`/`delete-item-forward/backward`/`move-cursor-to-line`/`move`
  （item/line 两个单位）/`detach` 方法。

**text-editing 里要改的接缝**（就这几处，不要碰别的）：

- `site.lisp` 的 `shared-initialize`：`:buffer` 分支改为
  `(make-buffer-point buffer)`，`(assert (c:cursor-attached-p point))` 改为
  `cursor-attached-p`；
- `buffer-mixins.lisp` 的 `site-mixin` 初始化：同上；
- `preferred-column` 的 setf/after：`c:cursor-position` → `cursor-column`；
- `site` 的 `print-items`/`detach`：走访问器。

**验收（已落地）**：`dev/audits/check-document-cursor.lisp` 131 项全绿——
`move-cursor-to-line`、`insert-items`（字符串/列表/单字符/换行）、
`delete-item-forward/backward`、clone、mark、行首/行尾、跨行拆合，逐项比较纯文本 /
`(行,列)` / 文末判断 / 边界失败；1000 次确定性随机编辑后文本逐字节一致。
先只接 `text-document`，没有改 `standard-buffer`（那是 P3）。

**还没做**：`word` / `sentence` / `paragraph` 单位与 `edit:perform` 的 document
方法；`edit:point` 在 `standard-buffer` 上仍返回 cluffer cursor。P3 把
standard-buffer 换成 text-document 时再补这些单位，不一次重写 text-editing。
