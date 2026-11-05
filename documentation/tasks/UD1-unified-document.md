# UD1 — 统一 document 模型与可编辑块

> 状态：**design（文档已对齐，代码未开工）**；2026-11-05 建立。
> 上位：[architecture.md §1.3](../architecture.md)、[document-model.md](../document-model.md)、
> [document-contract.md](../document-contract.md)、[roadmap.md](../roadmap.md)。
> 相关：[formula-nodes.md](../formula-nodes.md)（K1 的目标就是位置进子式）、
> [Q1-C2](Q1-engineering-health.md)（写路径收口）、[status.md](../status.md) §3。
> 触发：可编辑代码块/表格。`document-contract.md` §6 把「块内 node-index 与顶层
> position 的映射」列为「等出现可编辑块再设计」——本任务就是那个设计，并且把
> `.md` / `.eikon` 的模型统一一起做掉。
> 设计来源：2026-11-05 关于「表格/代码框是否需要专门模块」的讨论；结论是**统一模型**，
> 不是再做一个 presentation 模块。
>
> **本文件是伞任务**：按 Stage 拆窗口，每个窗口只改自己拥有的文件；Stage 0 只动
> 文档/审计，不碰运行时代码。2026-11-05 已完成跨文档对齐（Stage 0.1/0.2）：
> architecture / document-model / document-contract / roadmap / status / mode-system /
> eikon-mode / typesetting / chat / formula-nodes / extension-protocol / extending /
> soft-wrap / README / CHANGELOG。0.3–0.6 仍未做。

## 0. 一句话

**`.md` 和 `.eikon` 必须解析到同一套 document 节点模型（各自实例化一棵树）：块是一等节点、位置是路径、
源码是带 raw span 的保真序列化；mode 只决定能力/命令/视图/codec。** 可编辑块因此是
document 的能力，不是 eikon 的特权。

## 1. 为什么现在做

### 1.1 当前实现与「唯一 document」不一致

| 事实 | 位置 | 后果 |
| --- | --- | --- |
| `markdown-document` 同时持有 `blocks` + `source` 和扁平 nodes；序列化读 blocks | [markdown-nodes.lisp](../../../eikonal.markdown/markdown-nodes.lisp#L238) | 两份内容真相：编辑走 buffer，保存走 blocks |
| position 只能进 text-run；block / inline-object 的 offset 必须为 0 | [protocol.lisp](../../code/document/protocol.lisp#L9) | 光标永远进不了块 |
| `typeset-node block` 用 block-local `base-index` | [engine.lisp](../../code/typesetting/engine.lisp#L93) | 版面位置不能映射回 document |
| 聊天把 message block 摊平，painter 再按属性反推块 | [message-node-session.lisp](../../code/chat/message-node-session.lisp#L132)、[chat-presentation.lisp](../../code/gui/clim-esa/chat/chat-presentation.lisp#L129) | block 结构在视图层丢失，只能靠 `:table-last` 之类提示补 |
| 表格渲染靠补空格造文本节点 | [markdown-nodes.lisp](../../../eikonal.markdown/markdown-nodes.lisp#L101) | 视图产物被当成内容；拿它编辑会写坏源文件 |
| 路线图原写「Markdown 选源码真相」（2026-11-05 已改为「无损 codec」） | [roadmap.md](../roadmap.md#L80) | 把「序列化形态」误当成「模型」 |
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
| --- | --- | --- |
| **G1 往返** | 未编辑文档 parse→serialize 逐字节相同；编辑一个单元格只改该单元格的字节 | `check-markdown-roundtrip` + `check-markdown-edit-spans`；fixtures 覆盖表格/围栏/行内/HTML/引用式链接 |
| **G2 统一** | `.md` 与 `.eikon` 解析出的 document 回答同一套协议；不存在第二份内容存储 | `check-document-unification`；注入「恢复 blocks 权威」必须变红 |
| **G3 路径位置** | 位置能指到表格单元格里的字符；跨块选区、复制、撤销/重做正确 | `check-document-paths` 属性测试 + `check-session-undo` 块用例 |
| **G4 可编辑块** | 代码块/表格单元格在真实 surface 上可输入、IME、选区、复制、撤销；结构命令一次事务 | `check-editable-blocks` + `check-main-surface` + fuzz |
| **G5 不回归** | 现有 chat/layout/document 审计全绿；版面/输入延迟回归 ≤ 20% | `check-all --full`、`check-layout-incremental`、Q1 的性能预算 |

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
| --- | --- |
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
| --- | --- | --- | --- |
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
| --- | --- | --- | --- |
| 0.1 ✅ | 把「唯一 document」写成可检查的契约：模型、位置、codec、view 的边界 | `documentation/document-model.md`、`document-contract.md` §6、`architecture.md` §1.3 | 三处不再互相矛盾（2026-11-05 已对齐） |
| 0.2 ✅ | 改掉「源码真相」的措辞：源码是序列化形态，raw span 是保真信息 | `documentation/roadmap.md` §3、`status.md` 相关行 | 不再把 buffer/blocks 说成模型（2026-11-05 已对齐） |
| 0.3 | 决策记录：路径位置、源保真粒度、block kind 归属、视图策略 | 本任务 §8 + 必要时 `documentation/design/` 新文 | §8 的开放问题有结论 |
| 0.4 | 新审计骨架 `check-document-unification`：同一 fixture 分别按 md/eikon 解析，断言同一套节点/协议、无第二份内容存储 | `dev/audits/check-document-unification.lisp` | **手动跑必须红**（证明漂移存在）；**先不接 `run_audit`**，Stage 2 绿了再接 |
| 0.5 | fixture 清单：表格/围栏/行内/HTML/引用式链接/CRLF/BOM/嵌套列表 | `dev/fixtures/markdown/`（本地生成，进 `.gitignore`）+ 生成脚本 | 清单覆盖 G1 |
| 0.6 | 迁移开关约定：Stage 2 起用 `EIKONAL_MARKDOWN_TREE=1`，默认关；绿后默认开，Stage 5 删 | `run.sh`/文档 | 回退路径明确 |

**不要**在 Stage 0 改运行时代码；不要先把 `status.md` 改成 ✅。

### 4.2 Stage 1 — 路径位置（4–6 窗口）

| 项 | 做什么 | 文件 | 验收 |
| --- | --- | --- | --- |
| 1.1 | `document-position` 加 `path`，保留扁平构造兼容；`position<` 字典序；`index`/`offset` 只作根层访问器（嵌套位置禁止用 `index` 算） | `code/document/protocol-position.lisp` | 旧调用点不改也编译/通过；嵌套代码走 `path` |
| 1.2 | 映射：`map-position-after-insertion/deletion` 按层调整路径；range 映射 | 同上 | 属性测试覆盖「祖先被删/兄弟插入」 |
| 1.3 | `document-node-at-path`、`document-position-path`、按路径取父/子 | `code/document/protocol-document.lisp`、`simple-document.lisp` | 能读合成树 |
| 1.4 | annotation 存路径；添加/清除/映射 | `code/document/annotation.lisp` | 块内注解可定位 |
| 1.5 | layout line-box 带路径；caret/hit-test/selection 用路径 | `code/typesetting/{engine,box}.lisp`、`code/gui/clim-esa/document-surface-*.lisp` | 光标能画进合成块 |
| 1.6 | undo/redo 逆操作带路径；事务合并 | `code/document/transaction.lisp`、`undo.lisp` | 块内编辑可撤销 |
| 1.7 | buffer adapter 的扁平位置折成 `#(index)` | `code/base/document-adapter.lisp` | 纯文本行为不变 |
| 1.8 | `check-document-paths`：随机树 + 编辑序列 + 位置映射属性 | `dev/audits/check-document-paths.lisp` | 1000 序列 < 60s；注入 off-by-one 变红 |

**出口**：现有 `check-document-*`、`check-layout-*`、`check-main-surface` 全绿；
合成三层块的位置/选区/撤销正确；性能回归 ≤ 10%。

### 4.3 Stage 2 — Markdown 源保真树（5–7 窗口）

| 项 | 做什么 | 文件 | 验收 |
| --- | --- | --- | --- |
| 2.1 | parser 产出 source span（block 级；cell 级相对 span） | `eikonal.markdown/markdown.lisp`、`structure.lisp` | span 覆盖所有渲染块 |
| 2.2 | 块 plist → document block 节点；行内 run 仍走现有转换 | `eikonal.markdown/markdown-nodes.lisp`、core `blocks.lisp` | 节点可直接 typeset |
| 2.3 | codec：raw/canonical/dirty；未知语法 `:raw`；最小重写 | `eikonal.markdown/markdown-nodes.lisp`（新序列化器） | G1 fixtures 全过 |
| 2.4 | 删 `markdown-document` 的 `blocks`/`source` 权威；blocks 只做解析缓存（不得被序列化读） | 同上 | `check-document-unification` 绿 |
| 2.5 | 编辑迁移：`session-edit` 写节点；表格结构命令改节点操作（或先 span 补丁） | `eikonal.markdown/structure.lisp`、`code/base/document-session-edit.lisp` | 表格插/删/对齐仍一次事务 |
| 2.6 | 审计：roundtrip + edit-span + mode codec | `check-markdown-roundtrip.lisp`、`check-markdown-edit-spans.lisp`、`check-mode-codec.lisp` | 注入「整表重写」「丢空行」变红 |

**出口**：G1/G2；`.md` 文件字节不变；现有 markdown 4 个测试文件全绿；聊天仍走旧路径
（Stage 3 再迁）。

### 4.4 Stage 3 — 统一块渲染（4–6 窗口）

| 项 | 做什么 | 文件 | 验收 |
| --- | --- | --- | --- |
| 3.1 | `block-box` 带路径；表格排 cell box（列宽/对齐/折行） | `code/typesetting/{engine,box}.lisp` | cell 盒可命中 |
| 3.2 | 通用 block 绘制：metrics + `paint-block-frame` | `code/gui/clim-esa/base/block-presentation.lisp`（新） | 聊天视觉不变 |
| 3.3 | 聊天投影改树：message > code/table 块；摊平只为排版，位置可回映射 | `code/chat/message-node*.lisp`、`chat-presentation*.lisp` | 代码卡/表格分组来自结构 |
| 3.4 | 删除 `:code-first` / `:table-last` / `:table-row` 等画法提示；改用 block kind | 同上 + markdown 节点转换 | 属性表只剩内容事实 |
| 3.5 | 编辑器只读显示代码/表格框（先不做编辑） | `document-surface` 的 background hook | 真实窗口截图 |
| 3.6 | 像素/行为审计更新 | `check-chat-presentation`、`check-chat-surface`、视觉基线 | 不回归；无补白节点 |

**出口**：聊天外观不回归；编辑器能显示只读框；`markdown-table-row-nodes` 的补白
路径删除或只留只读聊天适配。

### 4.5 Stage 4 — 可编辑块（5–7 窗口）

| 项 | 做什么 | 验收 |
| --- | --- | --- |
| 4.1 | 焦点/光标进块：路径 caret、IME、选区跨 cell | 真实 surface 输入/选中/复制 |
| 4.2 | 代码块编辑：行编辑、语言标签、复制 action region | 编辑一行只改该行 span |
| 4.3 | 表格单元格编辑：点击 cell、Tab/Shift-Tab、插入/删除行列、对齐 | 一次命令一个事务、一次撤销 |
| 4.4 | 模式能力：`.md` rendered 可编辑；`.eikon` 同树可编辑；聊天只读 | capability 拒绝非法操作 |
| 4.5 | fuzz：随机键盘/命令流；undo/redo；保存-重载 | 10k 事件 × 3 seed 无未处理条件 |
| 4.6 | 审计 `check-editable-blocks` + 更新 `check-main-surface`/`check-session-undo` | 注入 block-local undo 变红 |

**出口**：G3/G4；代码块和表格都能在编辑器里直接编辑；保存后 `.md` 只改被碰的字节。

### 4.6 Stage 5 — 清理与收口（1–2 窗口）

- 删除：`markdown-document` 的 blocks/source 权威、补白表格节点、聊天属性反推、
  `base-index`、旧 span 命令、`EIKONAL_MARKDOWN_TREE` 开关。
- 更新：`status.md` 能力矩阵、`roadmap.md`、`CHANGELOG.md`、本任务「结果」。
- 验收：`./dev/check-all.sh --full` 全绿；无 `blocks`/`:table-last` 等旧词残留
  （除历史文档/测试注释）；按 [tasks/README.md](README.md) §0.4 归档。

### 4.7 可中途停下的切片

1. **切片 A（Stage 0–2）**：统一模型 + 源保真树，编辑体验不变。价值：删掉双真相，
   为后续所有格式/视图打底。
2. **切片 B（+Stage 3 + 4.1/4.2）**：代码块可编辑。价值：第一个真实可编辑框，
   验证路径/caret/undo。
3. **切片 C（+4.3）**：表格单元格可编辑。价值：完成本任务的核心用户场景。
4. **切片 D（+Stage 5）**：删旧路、收口。

每个切片都可以单独发版；不要在切片 B 之前承诺表格可编辑。

## 5. 审计清单

| 审计 | 回答什么问题 | 红种子 | 门禁 |
| --- | --- | --- | --- |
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

- **运行开关**：Stage 2 起 `EIKONAL_MARKDOWN_TREE=0/1`；默认关，G1 绿后默认开；
  Stage 5 删除开关和旧路径。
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

## 7. 风险与缓解

| 风险 | 影响 | 缓解 |
| --- | --- | --- |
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

## 8. 开放问题（Stage 0 前必须有结论）

1. **段落要不要 block 化？**
   建议不要。只有结构块用 block；普通段落仍是扁平 `text-run`/`line-break`。
   这样路径深度小、迁移面小，且不改变纯文本模式。
2. **位置用路径还是 node-id + 顺序？**
   建议路径（字典序、映射直观）。node-id 只用于缓存/稳定引用，不作为公开位置。
3. **源保真粒度？**
   建议 block raw + cell 相对 span + 最小重写/重解析。叶级 span 只在需要时加。
4. **block kind 归 core 还是 markdown 包？**
   建议 core 侧共享系统定义共同 kind（heading/list/quote/code/table/raw），
   语言包扩展。`.eikon` codec 才能不依赖 markdown 包。
5. **视图先做哪个？**
   建议先做 rendered（块 + 单元格），源码视图保留只读诊断；不要同时维护两条编辑路径。
6. **表格 cell 是 block 还是字符串数组？**
   建议 block（统一路径/选区/对象），cell children 是行内节点。
7. **聊天什么时候迁树？**
   建议 Stage 3；之前保持只读 flat，避免在路径位置未稳时改聊天。
8. **buffer 后端怎么办？**
   建议 tree backend 为 `.md` 的真相，Cluffer 仍是私有存储/纯文本后端；
   不再让 buffer 文本成为 Markdown 的第二真相。
9. **行尾/BOM？**
   建议原样保留，不归一化；fixtures 明确覆盖。
10. **API 版本与包同步？**
    建议 Stage 1 升 API、Stage 2 升 markdown/eikon 包；不留兼容 shim。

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

（完成后填：改了哪些文件、跑过哪些命令、各 Stage 的实际数字、遗留/阻塞。）
