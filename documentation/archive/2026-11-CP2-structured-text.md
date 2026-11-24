# CP2 · 结构化文本的 presentation + 编辑命令

> 状态：**completed（P0–P2）**，2026-11-23 归档。接续
> [CP1](../archive/2026-11-CP1-clim-presentation.md) 的 P2；P3 折叠拆到后续 CP2b。
> 
> 依据：CP1 已把节点 → presentation 的 handle/kind/record 与 accept 路径做完；
> 本任务给 heading/list-item/code-block/quote/link 类型化，并把结构编辑命令接到
> M-x、键位与 translator。P3 公式（CP3）不在本任务。

## 1. 问题

CP1 的类型只到 `block` / `heading` / `table-cell` / `inline-object`。结构化文本仍靠
`describe-block` 与手写路径；没有任何「把光标所在标题降一级」「列表缩进」「代码块设
语言」的 M-x 命令，也没有 list-item/code/quote/link 的 presentation 类型。表格只有
`table-insert-row` 一个命令。

另外发现一个真实回归：表格插入**空**行时纯文本不变，Markdown 的
`markdown-tree-sync-edited-blocks` 只比 `:PLAIN`，`:EDITED` 被忽略；命令改了 document
但保存回原文时被静默丢掉。CP2 必须先修这个，否则所有属性类结构命令都会“改了但存不进去”。

## 2. 目标（本窗口的出口判据）

### P0 类型与记录

1. 新增 kind：`list-item` / `code-block` / `quote` / `link`；`node-presentation-kind`
   按 block-kind 与 text-run/inline-object 的 link 属性分派。
2. 绘制时 text-run link 记 `link` 而不是 `text-run`；inline-object link 记 `link`；
   其余 object 仍是 `inline-object`。
3. 既有 `document-node->describe-block` translator 对 heading/list/code/quote 仍适用
   （它们都是 block 的子类型）；新增 link translator 调 `link-open`。
4. `check-presentation` 补 kind 映射与 link 记录断言。

### P1 编辑命令（M-x 可调，translator/key 调同一条）

1. `heading-promote` / `heading-demote`（level 1–6）；`heading-set-level`。
2. `list-indent` / `list-outdent`（`:indent` 列数，最小 0）。
3. `block-move-up` / `block-move-down`（顶层块与相邻顶层块交换，保留中间空行）。
4. `code-set-language`（`:language`；空串表示清除）；`code-clear-language`。
5. 表格：`table-insert-column` / `table-delete-row` / `table-delete-column` /
   `table-sort-rows`；与已有 `table-insert-row` 共用定位/重建代码。
6. `link-open`：handle → 文本 `:link` 或对象 target → `open-link`。
7. 键位：`M-<up>`/`M-<down>` 移动块；`M-<left>`/`M-<right>` 标题升降/列表缩出缩进；
   命令在光标所在块上工作，translator/M-x 用 accept 的 handle 调同一个命令函数。
8. 所有文档修改进 document 事务；失败/不适用时只在迷你缓冲报消息，不写错节点。

### P2 序列化

1. Markdown `sync-block` 识别 `:EDITED` 与 `:ATTRIBUTES-EDITED`，纯文本不变的
   结构/属性编辑也要重写对应块。
2. `code-set-language` 需要 fenced code 的抬头上写回；缩进代码块不动。
3. 新增 `tests/check-markdown-rewrite.lisp`：插空行、改标题级别、列表缩进、
   代码语言四类保存回原文的断言。

### P3 折叠（不在本窗口）

heading/list-item 的 fold 需要 editor view state + layout 跳过子块；另开窗口，避免
把 presentation/编辑命令与排版模型混在一起。

## 3. 不做

- 不改 document 模型；块仍是节点，属性仍是 plist。
- 不做完整的 Markdown 语法树编辑器；只做本文件列出的命令。
- 不做公式 presentation（CP3）。
- 不引入新的全局键位前缀；只用 `M-<方向键>` 与既有命令表。

## 4. 文件所有权（预估）

- 新建：`code/gui/clim-esa/document-structure-actions.lisp`；
  `dev/audits/check-structured-presentation.lisp`。
- 修改：`code/presentation/types`/`node-presentation.lisp`、
  `code/gui/clim-esa/base/presentation.lisp`、`document-block-actions.lisp`、
  `document-table-actions.lisp`、`document-surface-paint.lisp` / `typeset-paint.lisp`、
  `eikonal.editor.asd`、`document-block-actions`、`document-table-actions`；
  `eikonal.markdown/tree.lisp` 与 `tests/check-markdown-rewrite.lisp`。
- 文档：本文件、`tasks/README.md`、`documentation/README.md`；收口时归档。

## 5. 结果

（2026-11-23，P0–P2。）

### 5.1 落地

- **类型**：`eikonal.presentation.types` 新增 `list-item` / `code-block` / `quote` /
  `link`；`node-presentation-kind` 按 block-kind 分派，text-run 的 `:LINK` 与
  inline-object 的 `:link` 对象都记 `link`。`block-presentation-kind` 同步细分。
- **记录**：`typeset-paint` 的文本盒按 `:LINK` 上下文选 link，对象盒按 object-kind
  选 link；block-box 记录 list-item/code-block/quote。CLIM 类型在 base glue 定义，
  层级 `list-item/code-block/quote <: block`、`link <: document-node`。
- **命令**（`code/gui/clim-esa/document-structure-actions.lisp`）：
  `heading-promote` / `heading-demote` / `heading-set-level`、`list-indent` /
  `list-outdent`、`block-move-up` / `block-move-down`、`code-set-language` /
  `code-clear-language`、`link-open`。全部是全局用户命令，带写事务/undo 元数据。
- **表格**：`table-insert-column` / `table-delete-row` / `table-delete-column` /
  `table-sort-rows`，与 `table-insert-row` 共用定位/重建；列增删同步 `:aligns`，
  行操作保留表头。
- **键位**：`M-<left>` 标题升/列表缩出，`M-<right>` 标题降/列表缩进，
  `M-<up>` / `M-<down>` 顶层块上下移动；都先在光标所在块上取节点再调同一条命令。
- **translator**：link 右键 → `link-open`；块右键 → `describe-block`（CP1 已有）
  对 heading/list-item/code-block/quote 继续适用。
- **Markdown 写回**（`../eikonal.markdown/tree.lisp`、`markdown.lisp`）：
  - `sync-block` 识别 `:EDITED` 与 `:ATTRIBUTES-EDITED`；纯文本不变的属性编辑/空行
    插入不再被静默丢掉。
  - 围栏代码块解析时记录 `:FENCE-CHARACTER` / `:FENCE-RUN` /
    `:FENCE-SOURCE-START/END`；代码块源码区间含围栏，旧 `SOURCE-START/END` 仍是内容
    区间。重建按 `:LANGUAGE` 写 info 串，内容里出现长围栏时自动加长。
  - 显式 `markdown-tree-rewrite-block` 的代码块参数仍按“内容”解释，自动套回原围栏。
- **修复**：`document-surface-display` 的 `*PRESENTATION-DOCUMENT*` 绑定原来写成
  `(and ... document (null painter))`，AND 返回 `T`，所有记录里的 handle document
  成了 `T`；现在最后一项是 document。M-x/键盘 accept 与候选缓存恢复正常。

### 5.2 验证

- `make check`：`=== CHECK-ALL-OK ===`。
- `./dev/check-all.sh --full`：8/8，`=== CHECK-ALL-OK ===`。
- `check-presentation`（CP1 回归）：48/48，`@@@ PRESENTATION-OK`。
- `check-structured-presentation`（新）：31/31，`@@@ STRUCTURED-PRESENTATION-OK`；
  覆盖类型/层级、link 目标、标题/列表/块移动/代码语言/表格行列/排序的节点结果与
  Markdown 写回、stale link handle。
- `eikonal.markdown` 测试：
  - `check-markdown-tree` 67/67；`check-markdown-spans` 176/176；
  - `check-markdown-rewrite` 49/49（新增插空行、标题级别、列表缩进、代码语言四类
    写回断言）；`check-markdown-table-edges` 42/42；`check-markdown` 49/49。
- 真实窗口（`run.sh`，writable `EIKONAL_STATE_DIR`）：
  - 在 Markdown 文档上 `M-<right>` 把标题 1→2；列表缩进 0→2；代码语言
    lisp→python；表格插列 2→3；link-open 显示 `链接: https://example.com`；
    `(document-serialize :markdown)` 得到预期源码；截图确认代码卡 “python”、三列表格、
    缩进列表、蓝色 link。
  - `M-x heading-demote` + 键盘路径 `0` 走 accept，标题级别 2；`M-x link-open` 路径
    `10` 打开 link。

### 5.3 遗留

- **P3 折叠**：heading/list-item 的 fold 已由 CP2b 落地（view-state 状态、layout 跳过
  隐藏节点、光标自动展开、`C-c TAB`），见
  [2026-11-CP2b-block-fold.md](2026-11-CP2b-block-fold.md)。
- **P4 文档收口（2026-11-23 补）**：`status.md` §0 与 `CHANGELOG.md`「未发布」已补
  CP1/CP2 条目。
- `check-structured-presentation` 按现行政策手动跑，未进 8 条核心名单。
