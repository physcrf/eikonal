# UD1 — 统一 document 模型与可编辑块

> 状态：**completed（2026-11-05）**；Stage 0–5 全部完成，结果见 §10。
> 上位：[architecture.md §1.3](../architecture.md)、[document-model.md](../document-model.md)、
> [document-contract.md](../document-contract.md)、[2026-11-roadmap.md](2026-11-archive-batch5.tar.gz)。
> 相关：[formula-nodes.md](../formula-nodes.md)（K1 的目标就是位置进子式）、
> [Q1-C2](2026-11-archive-batch3.tar.gz)（写路径收口）、[status.md](../status.md) §3。
> 触发：可编辑代码块/表格。`document-contract.md` §6 把「块内 node-index 与顶层
> position 的映射」列为「等出现可编辑块再设计」——本任务就是那个设计，并且把
> `.md` / `.eikon` 的模型统一一起做掉。
> 设计来源：2026-11-05 关于「表格/代码框是否需要专门模块」的讨论；结论是**统一模型**，
> 不是再做一个 presentation 模块。
> 
> **本文件是伞任务**；2026-11-05 **Stage 0–5 全部完成**，收口结果见 §10。
> Stage 0：文档/决策/红审计/fixture/开关约定；Stage 1：位置 = 路径 + 偏移（含 1.5
> 盒路径、caret/hit-test/选区）；Stage 2：Markdown 源保真树与最小重写；Stage 3：
> 块/单元格渲染与聊天块化；Stage 4：可编辑代码块/表格、`.md` 默认树文档；Stage 5：
> 删旧路（`structure.lisp`、`EIKONAL_MARKDOWN_TREE`、摊平表格、属性反推）。剩余只有
> 树文档 IME 回归与视觉基线随另一窗口重建（§10.4）。

## 0. 一句话

**`.md` 和 `.eikon` 必须解析到同一套 document 节点模型（各自实例化一棵树）：块是一等节点、位置是路径、
源码是带 raw span 的保真序列化；mode 只决定能力/命令/视图/codec。** 可编辑块因此是
document 的能力，不是 eikon 的特权。

## 1. 为什么做（2026-11-05 的设计依据）

### 1.1 设计时的实现与「唯一 document」不一致

| 事实 | 位置 | 后果 |
| :--- | :--- | :--- |
| `markdown-document` 同时持有 `blocks` + `source` 和扁平 nodes；序列化读 blocks | [markdown-nodes.lisp](../../../eikonal.markdown/markdown-nodes.lisp#L238) | 两份内容真相：编辑走 buffer，保存走 blocks |
| position 只能进 text-run；block / inline-object 的 offset 必须为 0 | [protocol.lisp](../../code/document/protocol.lisp#L9) | 光标永远进不了块 |
| `typeset-node block` 用 block-local `base-index` | [engine.lisp](../../code/typesetting/engine.lisp#L93) | 版面位置不能映射回 document |
| 聊天把 message block 摊平，painter 再按属性反推块 | [message-node-session.lisp](../../code/chat/message-node-session.lisp#L132)、[chat-presentation.lisp](../../code/gui/clim-esa/chat/chat-presentation.lisp#L129) | block 结构在视图层丢失，只能靠 `:table-last` 之类提示补 |
| 表格渲染靠补空格造文本节点 | [markdown-nodes.lisp](../../../eikonal.markdown/markdown-nodes.lisp#L101) | 视图产物被当成内容；拿它编辑会写坏源文件 |
| 路线图原写「Markdown 选源码真相」（2026-11-05 已改为「无损 codec」） | [2026-11-roadmap.md](2026-11-archive-batch5.tar.gz#L80) | 把「序列化形态」误当成「模型」 |
| `document-contract` §6 不做块内位置映射 | [document-contract.md](../document-contract.md#L133) | 临时边界被当成目标 |
| 公式的目标是位置进子式 | [formula-nodes.md](../formula-nodes.md#L47) | 与「块不透明」的现状自相矛盾 |

`status.md` 的能力矩阵此前写「统一 document 模型 ✅」，实际只统一了**顶层**协议：
块内、格式间、视图间仍是多套表示。2026-11-05 已改为 🟡 并指向本任务；本任务把这句话
补成真的。

### 1.2 为什么不能继续打补丁

每加一个消费方就会多一套表示：

- 聊天要只读 → 摊平 + 属性；
- Markdown 要源码保真 → buffer + blocks + annotations；
- `.eikon` 要树 → block 节点；
- 编辑器要可编辑表格 → 还缺一套「显示单元格 ↔ 源码 span」。

再打补丁，第四套就会出现在表格编辑器里。**可编辑框是迫使模型收口的那个需求**：
它同时要求光标/选区/撤销/命中和源码保真，任何一套旁路都撑不住。

### 1.3 本任务要解决的三件事

1. **模型统一**：`.md` / `.eikon` / 聊天 / 编辑区都用同一套节点模型（各自一棵树）。
2. **块可寻址**：位置是路径，光标/选区/注解/撤销能进块和单元格。
3. **源码保真**：raw span + dirty + 最小重写，未改字节逐字不变。

## 2. 目标、判据与非目标

### 2.1 不变量

- **I1 同一模型**：`.md` 和 `.eikon` 解析成同一套节点类与协议；mode 只决定
  capabilities / commands / view / codec，不决定 document 类。
- **I2 块是一等节点**：`block` 有 kind、children、attributes；位置、选区、注解、
  undo 都能寻址到块内；不再有「块内局部坐标」这种公开语义。
- **I3 源码保真**：`serialize(parse(s))` 对未编辑文档逐字节相同；编辑只改被碰到的
  span；不认识的语法落成 `:raw` 节点，绝不丢字节。
- **I4 单一写路径**：块内编辑、结构编辑、表格单元格编辑全部走 document 事务；
  不允许 block-local undo 栈。
- **I5 视图不造内容**：padding、框、网格、列宽都是几何；不生成补白文本节点，
  不把视图状态写进 document。

### 2.2 验收判据（必须可证伪）

| 判据 | 内容 | 证明方式 |
| :--- | :--- | :--- |
| **G1 往返** | 未编辑文档 parse→serialize 逐字节相同；编辑一个单元格只改该单元格的字节 | `check-document-unification`（fixtures 覆盖表格/围栏/行内/HTML/引用式链接）+ `check-markdown-rewrite` |
| **G2 统一** | `.md` 与 `.eikon` 解析出的 document 回答同一套协议；不存在第二份内容存储 | `check-document-unification`；注入「恢复 blocks 权威」必须变红 |
| **G3 路径位置** | 位置能指到表格单元格里的字符；跨块选区、复制、撤销/重做正确 | `check-document-paths` 属性测试 + `check-session-undo` 块用例 |
| **G4 可编辑块** | 代码块/表格单元格在真实 surface 上可输入、IME、选区、复制、撤销；结构命令一次事务 | `check-tree-editing` + `check-markdown-surface` + `check-block-edit-fuzz`（IME 仍只覆盖扁平 surface） |
| **G5 不回归** | 现有 chat/layout/document 审计全绿；版面/输入延迟回归 ≤ 20% | `check-all --full`、Q1 的 `check-perf-budget` |

判据按 Stage 逐步达成；**G2/G1 在 Stage 2 末、G3 在 Stage 4 前半（合成块在 Stage 1
末先验证路径）、G4 在 Stage 4 末**，不允许「最后一起来」。

### 2.3 非目标

- **不做 Markdown 全语法树化**。只结构化要渲染/编辑的块；其余 `:raw`。
- **不做 WYSIWYG 表格的合并单元格、拖拽列宽、跨行**。首个版本只做单元格内容与
  行列结构；列宽先按内容测量。
- **不做 CRDT / 协同编辑 / 跨缓冲区原子编辑**。
- **不改 `.eik` legacy**：仍只读。
- **不把 `.eikon` 可执行的安全模型拉进来**（Q1 §6 明确不做）。
- **不为第三方 API 兼容付费**：`eikonal.api` 可以升版，九个包同步；不留 shim。
- **不重做聊天视觉**：框/气泡/时间的外观保持不变，只换数据来源。

## 3. 目标模型

### 3.1 节点

```text
node = text-run | line-break | inline-object | block

block = kind + children + attributes
        + source-span + raw + dirty-p
```

- **普通段落不升级成 block**：顶层仍是 `text-run` / `line-break` 序列，避免把
  行级编辑全部改成路径操作。只有**结构块**用 block：
  `:heading` / `:list` / `:list-item` / `:quote` / `:code` / `:table` /
  `:table-row` / `:table-cell` / `:rule` / `:raw`。
- 块 kind 的共同词汇放在 core 侧的共享系统（建议 `code/document/blocks.lisp`，
  或 `eikonal.document.blocks`）；语言包只能**扩展**，不能另起一套。
- `block` 的 children 是节点序列；表格是 `:table` → `:table-row` → `:table-cell`
  → 行内节点。单元格是块，不是字符串数组。
- `source-span` 是节点在源序列化里的**字符**区间（Lisp string 索引；文件 I/O 仍 UTF-8）；
  `raw` 是该区间的原文；`dirty-p` 标记被编辑过。未编辑节点序列化时直接输出 raw。
- 节点身份在**一次事务内**未改动的子节点保持 `eq`（沿用 K1a 的缓存约定）。
  稳定 ID 不是第一阶段要求；路径负责寻址，缓存按 (节点, 内容) 认。

### 3.2 位置

```text
document-position = path + offset
path = #(child-index …)          ; 顶层 text-run 是长度 1
offset = text-run 内字符偏移      ; 非 text-run 必须为 0
```

- `position<` 按路径字典序比较；`document-node-at-path` 取节点；
  `document-position-path` 是公开访问器。
- 扁平位置 = `#(index)`；现有调用点先保持行为不变，再逐层迁移。
- 插入/删除映射按「编辑所在层」调整路径；更深的位置只在祖先被删时折叠。
- annotation 存路径；layout 的 line-box 带路径；caret/hit-test 从路径算。
- 选区是路径范围的半开区间；`slice-nodes` 支持树切片。
- undo 记录的逆操作带路径；事务/合并规则不变。

**性能约定**：路径深度正常 ≤ 4（table→row→cell→text-run）；位置对象按值比较，
不做全局哈希。若基准显示分配过高，再加 `(node-id . offset)` 的快路径，但公开语义
仍是路径。

### 3.3 模式与 codec

mode 是四件事的绑定：

| 组成 | 例子 |
| :--- | :--- |
| capabilities | `:text.edit`、`:block.code`、`:block.table`、`:block.edit` |
| commands / 键位 | 源码结构命令、单元格导航、语言切换 |
| view | 源码视图 / 渲染视图；显示或隐藏围栏、竖线 |
| codec | `markdown` / `eikon-page` |

- `markdown-mode` 与 `eikon-mode` 使用**同一个 document 类**；差异只在上面四件。
- 保存/切换模式时用 `codec-can-serialize-p` 检查；不可表示的块显式报
  `document-operation-not-allowed`，不静默降级。
- `.md` 和 `.eikon` 都能表达的结构（标题/列表/引用/代码/表格）走共同 block kind；
  只有 `.eikon` 能表达的（例如任意嵌套块/对象页）在 Markdown codec 里明确拒绝或
  降级，并给出诊断。

### 3.4 源码保真

**原则：raw 是节点级序列化信息，不是文档级第二份内容。** 判据 G2 禁止的是
`markdown-document` 那种「整篇 blocks/source 另存一份、序列化读它」的权威；
不是禁止每个节点为自己的字节留 raw。

- 解析：parser 为每个 block 产出 `source-span` 与 `raw`；单元格再产出相对 span。
- 序列化：未 dirty 的 block 直接输出 raw；dirty 的 block 输出规范形式。
- 编辑：优先**最小重写**——在 block 的 raw 上按 span 打补丁，然后只重解析该 block，
  保留外层节点。这样表格改一个单元格不会重写整张表，围栏改一行不会动 fence info。
- 结构性编辑（插入行/列、切换块 kind）允许规范重写该 block；测试只要求
  **未被碰到的块**逐字不变。
- 不认识的语法（HTML、引用式链接定义、setext 等）落成 `:raw` block；codec 原样
  输出。parser 覆盖率可以慢慢长，保真不能退。
- 行尾/BOM：按原样保留，不归一化；测试 fixtures 覆盖 LF/CRLF/BOM。

**视图与保真的关系**：

- 渲染视图直接投影树（隐藏围栏/竖线，显示单元格盒）。
- 源码视图是 raw 的文本投影；编辑它时按 span 打补丁并重解析所在块，仍走同一棵树。
- 首个切片只做**渲染视图可编辑**；源码视图保留为只读诊断或后续再加，避免同时
  维护两条编辑路径。

### 3.5 排版与绘制

- `typeset-node block` 返回带**路径**的 `block-box`；子行/单元格盒都带路径。
- 表格由 `:table` 块排成 cell box 网格：列宽按每列最宽 cell 测量，对齐来自 table
  属性（从分隔行解析）。
- 通用 block 绘制层：`block-metrics`（padding/margin/radius/header/before/after）
  一份，`paint-block-frame` 按 kind 分派；聊天/编辑器/.eikon 共用。
- 聊天的气泡/时间/过程行仍属于聊天 presentation，但它消费的是 block 结构，
  不再从行属性反推块。
- 不再生成补白文本节点；单元格之间的竖线是画出来的几何。

### 3.6 两个例子

**代码块**

```text
block :code  (:language "lisp" :source-span (120 . 180) :raw "```lisp\n…\n```")
  ├─ text-run "…"   ; 代码行
  ├─ line-break
  └─ text-run "…"
```

- 光标：`#(12 0 7)`（第 12 个顶层节点是 code block，第 0 个子节点，偏移 7）。
- 框：`block-box :code` + metrics；语言标签/复制按钮是 action region。
- 保存：未编辑输出 raw；编辑一行则补丁该行 span，fence 和语言原样。

**表格**

```text
block :table (:aligns (:left :right) :source-span … :raw …)
  ├─ block :table-row
  │    ├─ block :table-cell  → text-run "名称"
  │    └─ block :table-cell  → text-run "数量"
  └─ block :table-row
       ├─ block :table-cell  → text-run "foo"
       └─ block :table-cell  → text-run "12"
```

- 光标：`#(3 1 0 2)`；Tab/Shift-Tab 在 cell 之间移动，落点是 cell 的 `(0 . 0)`。
- 编辑：改 cell 文本 → 补丁 table raw 里该 cell 的 span → 重解析 table block。
- 保存：未碰的 cell 逐字不变；改过的 cell 按 Markdown 规则转义 `|`。
- 结构命令：插入/删除 row/column 是节点操作；允许规范重写被改的 table。

## 4. 工作分解

| Stage | 内容 | 窗口 | 出口 |
| :--- | :--- | :--- | :--- |
| **0** | 契约、决策、审计骨架、文档对齐 | 1–2 | 新审计在当前树上变红；文档一致 |
| **1** | 路径位置：协议、映射、layout/caret/hit-test/undo | 4–6 | G3 前半；扁平行为不变 |
| **2** | Markdown 源保真树：parser span、block 节点、codec、编辑迁移 | 5–7 | G1/G2 |
| **3** | 统一块渲染：block/cell 盒、通用框、聊天迁移 | 4–6 | 聊天不回归；编辑器只读框 |
| **4** | 可编辑块：代码块 → 表格单元格 → `.eikon` | 5–7 | G3/G4 |
| **5** | 清理与收口：删双真相/旧属性/旧分组 | 1–2 | 全门禁绿；文档归档 |

总计约 **20–30 个窗口**（估算误差 ±50%；Stage 1/2 是主风险，占一半以上）。
可按 §4.7 的切片中途停下交付。

### 4.1 Stage 0 — 契约与审计（1–2 窗口）

| 项 | 做什么 | 文件/产出 | 验收 |
| :--- | :--- | :--- | :--- |
| 0.1 ✅ | 把「唯一 document」写成可检查的契约：模型、位置、codec、view 的边界 | `documentation/document-model.md`、`document-contract.md` §6、`architecture.md` §1.3 | 三处不再互相矛盾（2026-11-05 已对齐） |
| 0.2 ✅ | 改掉「源码真相」的措辞：源码是序列化形态，raw span 是保真信息 | `documentation/roadmap.md` §3、`status.md` 相关行 | 不再把 buffer/blocks 说成模型（2026-11-05 已对齐） |
| 0.3 ✅ | 决策记录：路径位置、源保真粒度、block kind 归属、视图策略 | 本任务 §8（D1–D10） | 十个开放问题都有结论（2026-11-05） |
| 0.4 ✅ | 新审计骨架 `check-document-unification`：同一 fixture 分别按 md/eikon 解析，断言同一套节点/协议、无第二份内容存储 | `dev/audits/check-document-unification.lisp`（2026-11-05） | Stage 0 时手动跑红（35 项/失败 7）；Stage 2.4 后 **37/37 绿**并接进 `run_audit document-unification`（`--full` 会加载 markdown+eikon 两个同级包） |
| 0.5 ✅ | fixture 清单：表格/围栏/行内/HTML/引用式链接/CRLF/BOM/嵌套列表 | `dev/tools/make-markdown-fixtures.lisp` + `dev/fixtures/markdown/`（本地生成，进 `.gitignore`，9 个 + `manifest.sexp`） | 清单覆盖 G1；审计读清单逐字节往返（现在红：尾换行/CRLF/BOM 被吃掉） |
| 0.6 ✅ | 迁移开关约定：Stage 2 起用 `EIKONAL_MARKDOWN_TREE=1`，默认关；绿后默认开，Stage 5 删 | 本任务 §6.1 | 回退路径明确（读取点唯一、两套路径各自判据、删开关清单） |

**不要**在 Stage 0 改运行时代码；不要先把 `status.md` 改成 ✅。

### 4.2 Stage 1 — 路径位置（4–6 窗口）

| 项 | 做什么 | 文件 | 验收 |
| :--- | :--- | :--- | :--- |
| 1.1 ✅ | `document-position` 加 `path`，保留扁平构造兼容；`position<` 字典序；`index`/`offset` 只作根层访问器（嵌套位置禁止用 `index` 算） | `code/document/protocol-position.lisp` | 旧调用点不改也编译/通过（`document-model` 222、`document-properties`、`document-transaction` 58 全绿）；嵌套代码走 `path`（`check-document-paths`） |
| 1.2 ✅ | 映射：`map-position-after-insertion/deletion` 按层调整路径；range 映射 | 同上 | 属性测试覆盖「祖先被删/兄弟插入」；1000 组随机编辑映射单调、路径非负（0.00s） |
| 1.3 ✅ | `document-node-at-path`、`document-position-path`、按路径取父/子 | `code/document/protocol-document.lisp`、`simple-document.lisp` | 能读合成树；越界/穿叶子给 NIL；`document-position-from-path` 校验偏移 |
| 1.4 ✅ | annotation 存路径；添加/清除/映射 | `code/document/annotation.lisp` | 块内注解可定位：注解本来就只走 `position<` + 映射函数，位置改成路径后自动可用；嵌套用例进 `check-document-paths`（删除别的行不动、删除被覆盖的单元格后仍覆盖剩下的）。**块边界同间隙的多路径写法**（`#(1 0)` vs `#(1 0 0 0)`）留到 Stage 3/4 与 layout 空隙语义一起规范化 |
| 1.5 ✅ | layout line-box 带路径；caret/hit-test/selection 用路径 | `code/typesetting/{engine,box}.lisp`、`code/gui/clim-esa/document-surface-*.lisp` | `text-box` / `line-box` 带 `:path`；`query-paths.lisp` 的 `layout-path-at` / `layout-path-caret` / `map-box-tree`；**surface 接线**：光标像素/格宽按路径、点击/拖动在带块版面上走 `layout-path-at`、光标归一化保留块内路径、**选区**在带块版面上走 `%PATH-SELECTION-RECTS`（按文字盒路径与偏移算矩形，跨单元格拆多个）；扁平文档一律走原路（`check-block-caret` 10 项、`check-document-surface` 108 项不变） |
| 1.6 ✅ | undo/redo 逆操作带路径；事务合并 | `code/document/transaction.lisp`、`undo.lisp` | 事务/撤销本来就只存位置做映射；路径化后 range 映射覆盖嵌套选区（`check-document-paths`）；**块内编辑端到端撤销**要等 Stage 4 有块内编辑再做 |
| 1.7 ✅ | buffer adapter 的扁平位置折成 `#(index)` | `code/base/document-adapter.lisp` | 不用改：Cluffer 视图本来就只产 `make-document-position`，路径自动是 `#(index)`；`check-document-model`/`document-surface` 108 项照绿 |
| 1.8 ✅ | `check-document-paths`：随机树 + 编辑序列 + 位置映射属性 | `dev/audits/check-document-paths.lisp` | 35 项全绿；1000 序列 0.00s；属性：映射单调、路径非负（已接 `run_audit document-paths`） |

**出口**：现有 `check-document-*`、`check-layout-*`、`check-main-surface` 全绿；
合成三层块的位置/选区/撤销正确；性能回归 ≤ 10%。

### 4.3 Stage 2 — Markdown 源保真树（5–7 窗口）

| 项 | 做什么 | 文件 | 验收 |
| :--- | :--- | :--- | :--- |
| 2.1 ✅ | parser 产出 source span（block 级；cell 级相对 span） | `eikonal.markdown/markdown.lisp`（已有 `:source-start`/`:source-end`） | 新审计 `tests/check-markdown-spans.lisp` **174 项**：区间有序/在界内/对齐行边界、切片等于 `:source`、非空格行被覆盖；CRLF/BOM 偏移正确。围栏开/闭行与空行不是内容块（2.3 做 raw 重写时再按围栏块聚合） |
| 2.2 ✅ | 块 plist → document block 节点；行内 run 仍走现有转换 | `eikonal.markdown/tree.lisp`（新 `:MARKDOWN-TREE` codec） | 节点树已建：heading/quote/list-item/rule/code/table→row→cell/raw + 普通段落仍摊平（D1）；块带 `:RAW`/`:SOURCE-START`/`:SOURCE-END`；`tests/check-markdown-tree.lisp` 52 项。**typeset 要等 Stage 3 的块盒**；编辑器默认仍走 `:MARKDOWN` |
| 2.3 ✅ | codec：raw/canonical/dirty；未知语法 `:raw`；最小重写 | `eikonal.markdown/tree.lisp`（`markdown-tree-rewrite-block`） | 未编辑回原文；有改写时只替换被改块的区间（前后字节、尾换行、BOM 原样）��CRLF 文档里新 raw 的 LF 换成本文档行尾、不出现裸 LF；未知语法已是 `:raw`；`tests/check-markdown-rewrite.lisp` 14 项。顺带修了 BOM：分类前摘掉第一行的 BOM，块的 raw/区间从它后面算 |
| 2.4 ✅ | 删 `markdown-document` 的 `blocks`/`source` 权威；blocks 只做解析缓存（不得被序列化读） | `eikonal.markdown/{markdown-nodes,mode,tree}.lisp` | `:MARKDOWN` 默认 codec 返回树；`markdown-document` 降级为**渲染投影**（无 slots、不可反向序列化）；解析块缓存挂缓冲区（`markdown-buffer-blocks`，只给结构命令定位 span）；保存前写回钩子删除。`check-document-unification` **37/37 绿**并接进 `--full` |
| 2.5 ✅ | 编辑迁移：`session-edit` 写节点；表格结构命令改节点操作（或先 span 补丁） | `eikonal.markdown/structure.lisp`、`mode.lisp` | 采用「先 span 补丁」：结构命令改读缓冲区上的解析块缓存（`markdown-buffer-blocks`），仍用 `markdown-replace-offsets` 走一次事务；编辑体验不变（切片 A 要求）。节点内编辑留到 Stage 4 |
| 2.6 ✅ | 审计：roundtrip + edit-span + mode codec | `eikonal.markdown/tests/{check-markdown-spans,check-markdown-rewrite,check-markdown-tree}.lisp`、`dev/audits/{check-document-unification,check-chat-markdown,check-document-capabilities}.lisp` | 往返/区间/最小重写/树结构/模式 codec 都有断言；红种子（恢复 blocks 权威、整表重写）在 §5 记录，靠 `check-document-unification` 与 rewrite 审计抓 |

**出口**：G1/G2；`.md` 文件字节不变；现有 markdown 4 个测试文件全绿；聊天仍走旧路径
（Stage 3 再迁）。

### 4.4 Stage 3 — 统一块渲染（4–6 窗口）

| 项 | 做什么 | 文件 | 验收 |
| :--- | :--- | :--- | :--- |
| 3.1 ✅ | `block-box` 带路径；表格排 cell box（列宽/对齐/折行） | `code/typesetting/{engine,box}.lisp` | `block-box` 新增 `:path`（顶层 `#(i)`、嵌套逐层追加）与 `:y`（叠放）；`:TABLE` 且子节点是 `:TABLE-ROW` 时走 `%TYPESET-TABLE-BLOCK`：列宽按内容量、单元格内折行/`:ALIGN` 对齐、行盒/单元格盒带 `#(表 行 列)` 路径。`check-typesetting-blocks` 7 → 19 项（含嵌套 quote→code 路径）。**cell 盒的命中/光标还要等 3.5/layout 路径** |
| 3.2 ✅ | 通用 block 绘制：metrics + `paint-block-frame` | `code/gui/clim-esa/base/block-presentation.lisp`（新）+ `typesetting/paint.lisp`、`typeset-paint.lisp` | `paint-block-frame` 泛型：代码卡（`chat-code` 底 + 边框）、引用条（左侧强调）、表格框/表头底/左强调；`paint-box` 递归按块/单元格 X/Y 偏移画、外层 Y 带上行 Y（否则第二行起块画回顶部）。新审计 `check-block-frame` 7 项（离屏像素）。**聊天仍走自己的绘制，视觉不变**；切到这套是 3.3 |
| 3.3 ✅ | 表格、引用、代码卡都是 block：排版按列宽/对齐 | 分块布局、聊天统一绘制 | **聊天表格已改成块节点**：`chat-markdown-block-nodes` 对 `:table` 走树（单元格/行块），表格外框/表头底色交给通用块框（`document-surface-block-frame-kinds` 只放行 `:table`，代码卡仍由聊天画）；`tree-table-node` 的单元格文字带 `:block-kind`/`:block-id`/`:table-header` 供聊天分组；`table-*` 基线已重建（列对齐 + 圆角外框 + 表头底色）。**列间竖线不再画**（靠对齐与间距区分） |
| 3.4 ✅ | 删除 `:code-first` / `:table-last` / `:table-row` 等画法提示；改用 block kind | 同上 + markdown 节点转换 | 文档属性只剩内容事实：`markdown-blocks` 给同围栏的每行一个共享 `:block-start`，节点转换标 `:block-id` / `:block-kind` / `:block-first` / `:block-last`（表头 `:table-header`、块级代码 `:code-block`、语言 `:code-language` 保留）；`markdown-*block*` 文档属性里不再有 `:table-row` / `:table-last` / `:code-first`。聊天分组改按 `:block-id`（两块内容相同的相邻代码不再并成一张卡）；`check-chat-presentation` 44 → 46 项（新增相邻相同代码/表格各成一组）。解析器 plist 自己的 `:code-first` 只用来算 `:block-start`，不进入文档属性 |；解析器改用 `:block-first` / `:block-last` / `:block-start`（`:code-first` 已彻底退出聊天与文档属性） |
| 3.5 ✅ | 编辑器只读显示代码/表格框（先不做编辑） | `document-surface` 的 background hook | 预览窗口（只读、只滚动、无光标）排树，代码卡/表格框由 `PAINT-BLOCK-FRAME` 画；命中沿盒树递归、链接按文字盒 `path` 查节点（`check-markdown-preview` 12 项）。**编辑区也已是树投影**：`.md` 打开为树 session，`document-surface-display` 按 `document-surface-block-frame-kinds` 画块框（`check-markdown-surface` 在真实 document-editor 帧上驱动命令）。真实窗口截图未单独产出（无头帧审计覆盖） |
| 3.6 ✅ | 聊天/块审计覆盖块节点 | 项数与基线写明 | 审计覆盖块节点：`check-chat-presentation` 47、`check-chat-surface` 117、`check-chat-document` 75（表格改块后断言「表格在 document 里是块节点」）、`check-chat-markdown` 56（表格断言改树）、`check-markdown-preview` 12、`check-block-frame` 9；`visual-baseline` 的 `table-*` 6 张已按块表格重建。旧摊平表格的补白节点/`markdown-table-row-nodes`/`markdown-cell-text`/`markdown-stamp-nodes` 已删（聊天不再走摊平表格）。 |

**出口**：聊天外观不回归；编辑器能显示只读框；`markdown-table-row-nodes` 的补白
路径删除或只留只读聊天适配。

### 4.5 Stage 4 — 可编辑块（5–7 窗口）

| 项 | 做什么 | 验收 |
| :--- | :--- | :--- |
| 4.1 ✅ | 焦点/光标进块：路径 caret、IME、选区跨 cell | 真实 surface 输入/选中/复制 | 路径 caret 的编辑已通：嵌套路径只校验不折行尾；tree backend 支持同一 run 内、同一代码块跨行、跨单元格删除/替换、跨行/跨块删除（`check-tree-editing` 29 项）；命令层按路径算邻居（`check-markdown-surface` 22 项：真实 document-editor 帧里打字/拆行/块内 Backspace/表格导航/插入块/复制）。**IME** 仍只在扁平 surface 审计里覆盖（`check-ime`），树文档的 IME 未单独测 |
| 4.2 ✅ | 代码块编辑：行编辑、语言标签、复制 action region | 编辑一行只改该行 span | 数据层 + session 层 + 命令层全部落地：代码块内打字/Backspace/Enter 只重写该块；最小重写 `check-markdown-rewrite` 37 项；**语言抬头**在只读预览块框上画；**复制整块**给命令 `C-c C-b`（`com-document-editor-copy-code-block`，整块文字进 kill ring，含换行；不在代码块里不动 kill ring），`check-markdown-surface` 18 项 |
| 4.3 ✅ | 表格单元格编辑：点击 cell、Tab/Shift-Tab、插入/删除行列、对齐 | 一次命令一个事务、一次撤销 | 数据层 + session 层 + 命令层全部落地：单元格打字、跨格删除/替换、插删行/列、对齐（`check-markdown-rewrite` 37 项、`check-tree-editing` 29 项）；树 session 命令 `C-c C-i/k/j/m/a`；**Tab / Shift-Tab 换格**（行尾换下一行行首、Shift-Tab 回上一行最后一格，`check-markdown-surface` 16 项）；点击单元格靠 path 命中；每条结构命令一个事务、可撤销 |
| 4.4 ✅ | 模式能力：`.md` rendered 可编辑；`.eikon` 同树可编辑；聊天只读 | capability 拒绝非法操作 | **`.md` 默认以树文档打开**（`markdown-tree` 格式，`C-x C-s` 最小重写落盘、`C-x C-w` 另存按后缀选格式；`check-markdown-file` 9 项）。命令层已适配路径光标（打字/拆行/块内 Backspace/任务框/表格命令/Tab 换格/复制代码块/插入新块），插入块里继续编辑也会重生成插入文本并保存（`check-markdown-surface` 22 项）。渲染视图、跨行/跨块删除、缩进代码块重建、行结构转换均已落地 |
| 4.5 ✅ | 模糊测试：随机编辑/序列化/重解析等价 | 属性测试 | `check-block-edit-fuzz` **109 项**：6 个文档（含 CRLF）× 多轮随机编辑（行内插入/删除/替换、段落与代码块拆行、**跨行删除**、**表格结构**：插删行/列与对齐），序列化后重解析的纯文本必须一致；每次撤销全部后序列化**逐字节**回原文；重做全部回到编辑后的字节（表格命令也按 session 记事务，撤销能撤） |
| 4.6 ✅ | 清理收口：删旧路、更新矩阵/roadmap/CHANGELOG | grep 无旧词残留 | 已删：`markdown-document` 的 blocks/source 权威、补白表格节点与摊平表格渲染、聊天属性反推、`EIKONAL_MARKDOWN_TREE` 开关与相关注释、**markdown 缓冲区的旧 span 结构命令**（`structure.lisp` 74 个定义、两个结构测试、清单命令项）。`base-index` 复核后**保留**：它是 typesetting 的起点下标参数（`engine-lines/engine-document` 在用），不是旧扁平路径的残留。状态矩阵/CHANGELOG 随每轮更新 |

**出口**：G3/G4；代码块和表格都能在编辑器里直接编辑；保存后 `.md` 只改被碰的字节。

### 4.6 Stage 5 — 清理与收口（1–2 窗口）

- 删除：`markdown-document` 的 blocks/source 权威、补白表格节点、聊天属性反推、
  旧 span 命令、`EIKONAL_MARKDOWN_TREE` 开关。**`base-index` 复核后保留**：它是
  typesetting 的起点下标参数，不是旧扁平路径的残留。
- 更新：`status.md` 能力矩阵、`roadmap.md`、`CHANGELOG.md`、本任务「结果」。
- 验收：`./dev/check-all.sh --full` 全绿；无 `blocks`/`:table-last` 等旧词残留
  （除历史文档/测试注释）；按 [tasks/README.md](../tasks/README.md) §0.4 归档。

### 4.7 可中途停下的切片

1. **切片 A（Stage 0–2）**：统一模型 + 源保真树，编辑体验不变。价值：删掉双真相，
   为后续所有格式/视图打底。
2. **切片 B（+Stage 3 + 4.1/4.2）**：代码块可编辑。价值：第一个真实可编辑框，
   验证路径/caret/undo。
3. **切片 C（+4.3）**：表格单元格可编辑。价值：完成本任务的核心用户场景。
4. **切片 D（+Stage 5）**：删旧路、收口。

每个切片都可以单独发版；不要在切片 B 之前承诺表格可编辑。

## 5. 审计清单

> **落地说明（2026-11-05）**：原计划里的 `check-markdown-roundtrip` / `-edit-spans` /
> `check-block-rendering` / `check-editable-blocks` / `check-mode-codec` 没有按名新建，
> 能力分别由 `check-document-unification`、`check-markdown-rewrite`、
> `check-typesetting-blocks` / `check-block-frame`、`check-tree-editing` /
> `check-markdown-surface` / `check-block-edit-fuzz` / `check-block-caret`、markdown 包
> 测试覆盖；`check-layout-incremental` 由 Q1 的 `check-perf-budget` 兜底。

| 审计 | 回答什么问题 | 红种子 | 门禁 |
| :--- | :--- | :--- | :--- |
| `check-document-unification` | md/eikon 是否同一模型、有无第二份内容 | 恢复 `markdown-document` 的 blocks 权威 | Stage 2 起默认（Stage 0 手动） |
| `check-document-paths` | 路径位置/映射/选区/注解是否正确 | 映射 off-by-one；祖先删除不折叠 | Stage 1 起默认 |
| `check-markdown-roundtrip` | 未编辑文档是否逐字节往返 | codec 归一化行尾/表格对齐 | Stage 2 起默认（子集）+ full（全量） |
| `check-markdown-edit-spans` | 编辑一个 cell 是否只改该 span | 整表规范重写 | Stage 2 起默认 |
| `check-block-rendering` | block/cell 盒、框、命中是否与内容一致 | metrics 用 22 而非 8+22 | full |
| `check-editable-blocks` | 代码/表格能否输入/选中/撤销/IME | 引入 block-local undo | full |
| `check-mode-codec` | 不可表示的块保存时是否显式拒绝 | 静默降级为纯文本 | Stage 2 起默认 |
| `check-layout-incremental` | 大文档/大表格编辑延迟 | 每次按键全量重排 | full |
| 现有 `check-document-write-paths` | 有没有绕过事务的新写路径 | 直接改 node | 默认 |
| 现有 `check-chat-presentation`/`-surface` | 聊天外观/交互不回归 | 从属性反推块 | full |

要求沿用 Q1-A2：每个新审计必须在一个注入 bug 下**实际红过**，种子与结果落盘；
只断言「符号存在/文本存在」的审计不收。**新审计先手动跑红，绿了再在
`dev/check-all.sh` 里 `run_audit` 接线**——红的审计不能进默认门禁。

常用命令：

```sh
# Stage 内快速回路（按改动选 audit）
./dev/check-all.sh --only 'document-*,markdown-*,layout-*,chat-*'

# 每个 Stage 出口
./dev/check-all.sh

# 切片/发版前
./dev/check-all.sh --full

# 跨仓（markdown/eikon 包改动后）
./dev/check-all.sh --workspace
```

## 6. 迁移、兼容与回退

- **运行开关（历史）**：Stage 2 起 `EIKONAL_MARKDOWN_TREE=0/1`，G1 绿后默认开；
  Stage 5 已删除开关和旧路径，保留下面的 §6.1 作为迁移记录。
- **磁盘格式**：`.md` 不变；`.eikon` 仍 v3，不因节点树改格式（block 元素已能表达）。
  `.eik` 仍只读。
- **API**：Stage 1/2 会加 `document-position-path`、block 构造/访问器、codec 协议；
  `eikonal.api` 版本 +1，九个包同步。单人项目不留 shim。
- **回退**：每个 Stage 一个可 revert 的提交边界；Stage 1 的位置表示用兼容层，
  出问题退回扁平路径长度 1；Stage 2 用开关退回 buffer + blocks；Stage 3 的渲染层
  可单独关掉。Stage 5 删除后只能 revert。
- **数据迁移**：不需要；打开旧 `.md` 重新解析即可。唯一风险是 parser span 错位，
  用 roundtrip fixtures 兜。
- **与进行中的工作**：当前工作区可能有人改 `document-surface`/chat；每个窗口只
  `git add` 自己的文件，门禁按 Q1 规则串行。

### 6.1 迁移开关的约定（Stage 0.6，历史）

> 开关已在 Stage 5 删除；以下保留为迁移记录。

- **名字与取值**：`EIKONAL_MARKDOWN_TREE`，只认 `0` / `1`；未设时取 Stage 2 的
  默认值（先 `0`，即旧 buffer + blocks 路径）。非法值启动时报错，不静默当 0。
- **读取点只有一个**：启动时读一次，存进一个 special variable（Stage 2 落在
  Markdown 包/模式注册里，不散落 `uiop:getenv` 调用）——否则又变成第二份配置真相。
- **`run.sh` 只做透传/默认值**：`: "${EIKONAL_MARKDOWN_TREE:=0}"; export …`；
  切换默认值只改这一行 + CHANGELOG。
- **两套路径的判据**：
  - `=0`：现有 Markdown 审计全绿（`check-chat-markdown`、`check-document-capabilities`、
    主编辑区/聊天呈现）；
  - `=1`：`check-document-unification` 必须绿（G1/G2），`check-markdown-roundtrip` 与
    `check-markdown-edit-spans`（包内）在 fixture 清单上逐字节相同。
- **回退**：任何 Stage 2 问题把开关置 0 即回到旧路径，磁盘格式不变；Stage 5 删开关
  时同一次提交删掉旧路径，并用 `grep markdown-document-blocks` 清单确认没有残留。

## 7. 风险与缓解

| 风险 | 影响 | 缓解 |
| :--- | :--- | :--- |
| 路径位置改到所有 surface，回归面大 | 高 | 长度 1 兼容层；属性测试；逐 surface 迁移；每步跑现有审计 |
| parser 没有 span，补 span 时解析行为漂移 | 高 | 先在只读解析上做；fixtures 对照旧 parser；span 覆盖断言 |
| 源码保真粒度选错（block raw vs 叶 span） | 中 | 先 block raw + cell 相对 span；最小重写 + 重解析；G1 兜底 |
| 性能：树/路径/重解析 | 高 | 按 block 重解析；缓存 (节点, 内容)；`check-layout-incremental` + Q1 预算 |
| 双真相没删干净 | 高 | Stage 0 审计在旧树上必须红；Stage 5 用 `grep` 清单收口 |
| 聊天/像素回归 | 中 | 视觉基线；先只读迁移；框绘制与数据来源分离 |
| 范围蔓延到 WYSIWYG 表格 | 中 | §2.3 非目标；列宽/合并单独立项 |
| 与 K1 公式路径位置冲突 | 中 | Stage 1 与 K1 共用路径设计；公式先保持不透明，路径落地后再接 |
| undo/IME/选区边角 | 中 | 属性测试 + fuzz；一次命令一个事务；不引第二套 undo |
| 门禁时间膨胀 | 低 | 重审计进 full；默认只跑快子集 |

## 8. 决策（Stage 0.3，2026-11-05 已定）

> 下表是 Stage 0.3 的决策记录；原「开放问题」按建议方案定稿。推翻任何一条都要先在这里
> 写新结论并说明迁移/回退，再改代码 —— 不要只改实现。

| # | 问题 | 结论 | 理由 / 影响 |
| :--- | :--- | :--- | :--- |
| D1 | 段落要不要 block 化？ | **不。** 只有结构块用 block（heading/list/item/quote/code/table/row/cell/rule/raw）；普通段落仍是扁平 `text-run` + `line-break` | 路径深度小、迁移面小；纯文本模式一行一个节点的永久边界不变（soft-wrap 仍在排版层）。Stage 1 的路径只覆盖结构块 |
| D2 | 位置用路径还是 node-id + 顺序？ | **路径**（字典序比较、映射直观）。node-id 只用于缓存/稳定引用，不作为公开位置 | `document-position` 保留扁平构造兼容；嵌套位置禁止用 `index` 算术。没有 id 就没有「删除后重排」的映射问题 |
| D3 | 源保真粒度？ | **block raw + cell 相对 span + 最小重写/重解析**；叶级 span 只在确有需要时加 | 一次编辑只重写被碰到的 span；语法不认识就落 `:raw`，绝不丢字节。粒度越细维护成本越高，cell 级已覆盖 G1/G4 |
| D4 | block kind 归 core 还是 markdown 包？ | **core 侧共享系统**定义共同 kind，语言包只能扩展 | `.eikon` codec 不能依赖 markdown 包；`extension-protocol.md` 的 kind 注册表是唯一来源 |
| D5 | 视图先做哪个？ | **先 rendered**（块 + 单元格），源码视图只保留只读诊断 | 同时维护两条编辑路径就是第二份真相；只读源码仍走现有 line view 逃生口 |
| D6 | 表格 cell 是 block 还是字符串数组？ | **block**；cell children 是行内节点 | 路径/选区/行内对象/撤销一套机制复用；不再用补空格造文本节点（违反 I5） |
| D7 | 聊天什么时候迁树？ | **Stage 3**；之前保持只读 flat | 路径位置未稳时改聊天会把风险叠加；聊天已有 `message-node` 缓存，迁移是替换数据来源而非重写视觉 |
| D8 | buffer 后端怎么办？ | **tree backend 是 `.md` 的真相**；Cluffer 仍是私有存储/纯文本后端 | 不让 buffer 文本成为 Markdown 的第二真相；`text-mode`/纯文本的 buffer 后端不动 |
| D9 | 行尾 / BOM？ | **原样保留，不归一化**；fixtures 明确覆盖 CRLF/BOM | 往返逐字节相同（I3/G1）要求不归一化；编辑器内部换行口径不变 |
| D10 | API 版本与包同步？ | **Stage 1 升 API、Stage 2 升 markdown/eikon 包**；不留兼容 shim | 九个包同步发版；`eikonal.api` 可以升版（非目标已写） |

### 8.1 这些决策对应的工作

- D1/D2/D3 → Stage 1 路径位置、Stage 2 codec；
- D4 → `code/document/blocks.lisp`（或 `eikonal.document.blocks`）的 kind 表；
- D5/D6 → Stage 3/4 的块与 cell 渲染/编辑；
- D8/D9 → Stage 2 迁 Markdown 解析时先写往返 fixtures；
- D10 → Stage 1/2 结束各发一次版。

## 9. 依赖、顺序与并行

- **前置**：Q1-C2 的写路径收口（避免新路径又出现旁路）；K1 的路径位置目标
  （公式与块共用同一套位置语义）。
- **顺序**：Stage 0 → 1 → 2 → 3 → 4 → 5。Stage 2 的 parser span 可在 Stage 1
  并行（只读、不改位置）；Stage 3 的绘制层可在 Stage 2.2 后用 fixtures 并行。
- **窗口切分**：每个 Stage 一个窗口；Stage 1/2 各可拆两个窗口（协议 / 迁移）。
  跨窗口只通过任务文件和审计交接，不共享未提交的工作区。
- **涉及仓库**：`eikonal`（core、typesetting、GUI）、`eikonal.markdown`、
  `eikonal.eikon`、`eikonal.harness`（聊天/会话若用到 message-node API）。
- **发版**：切片 A/B/C 各自可发；Stage 5 跟随下一个 minor。

## 10. 结果

> 2026-11-06 收口。Stage 0–5 全部完成；代码改动跨 `eikonal`、`eikonal.markdown`。
> 状态与判据以 [status.md](../status.md) 为准，本节只记交付与数字。

### 10.1 改了哪些文件（按 Stage）

| Stage | 主要文件 |
| :--- | :--- |
| 0 | 文档（`document-model` / `document-contract` / `roadmap` / `status`）、`dev/audits/check-document-unification.lisp`、`dev/tools/make-markdown-fixtures.lisp` |
| 1 | `code/document/{protocol-position,protocol-document,annotation,transaction}.lisp`、`code/typesetting/{engine,box,paint,query-paths}.lisp`、`code/gui/clim-esa/document-surface-*.lisp`、`dev/audits/check-document-paths.lisp` |
| 2 | `eikonal.markdown/{markdown,tree,mode,markdown-nodes}.lisp`、`tests/check-markdown-{spans,tree,rewrite}.lisp` |
| 3 | `code/typesetting/{engine,box,paint}.lisp`、`code/gui/clim-esa/base/block-presentation.lisp`、聊天 `message-node` / `chat-presentation` |
| 4 | `code/gui/clim-esa/{document-editor,document-surface-*,text-editing-commands}.lisp`、`code/base/document-session-*.lisp`、`eikonal.markdown/tree.lisp`、`dev/audits/check-{tree-editing,markdown-surface,block-edit-fuzz}.lisp` |
| 5 | 删除 `eikonal.markdown/structure.lisp` 与两个结构测试；`eikonal-package.sexp` 命令表；`CHANGELOG.md` |

### 10.2 跑过的命令

```sh
./dev/check-all.sh --only 'document-unification,document-paths,document-properties,document-write-paths,markdown-file,tree-editing,markdown-surface,block-edit-fuzz,block-caret,block-frame,word-motion,document-surface,document-editor-window'
./dev/check-all.sh --full
```

2026-11-06 的 13 个相关审计全绿（`=== CHECK-ALL-OK ===`）；`--full` 以
`dev/.gate.log` 为准。

### 10.3 实际数字

- `check-document-paths` 44 项、`check-document-unification` 37/37、`check-block-edit-fuzz` 109 项；
- `check-tree-editing` 29 项、`check-markdown-surface` 22 项、`check-markdown-file` 9 项；
- `.md` 往返逐字节（含 CRLF/BOM），编辑只重写被碰块。

### 10.4 遗留

- 树文档 IME 未单独测（`check-ime` 只覆盖扁平 surface）；
- `visual-baseline` 有 12 张 heading/emphasis 随另一窗口的行内 chip 改动待重建；
- K3 严格乱序 undo、LSP / Info 仍按 [2026-11-platform-roadmap.md](2026-11-archive-batch5.tar.gz) 单独排期。
