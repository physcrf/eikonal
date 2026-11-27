# G6 · 格式 profile 与 source/document 双模式

> 状态：completed（2026-11-25；已归档为
> [2026-11-G6-format-profile.md](2026-11-G6-format-profile.md)）。
> 来源：[2026-11-editing-roadmap.md](2026-11-editing-roadmap.md) §G6；`.md` 的字节保真不再由
> document 承担，改由 source 模式承担，document 模式以模型为真相、规范写回。
> 规则：一次只改本窗口拥有的文件；先有替代品（G6a/G6b/G6c）再拆 raw span（G6d）。

## 1. 出口判据

1. `.md` 的字节保真不再由 document 承担：raw span 机制删除，serialize 只做规范输出。
2. 任意 md 语料 parse→serialize→parse 的 `DOCUMENT-SHAPE` 相等；serialize 是固定点。
3. 未知构造零静默丢失（保留为 `:unknown` 或拒绝并报告）。
4. source/document 可显式切换；非规范文件默认 source，canonical 文件直接 document。
5. document 模式里命令、粘贴、agent 都造不出不可表达节点，失败有诊断。
6. 文档不再承诺 `.md` 字节保真；`.eikon` 的耐久性靠格式版本 + 迁移。

## 2. 分片

| 片 | 动作 | 出口 |
| :--- | :--- | :--- |
| G6a | 影子规范 writer：整文档 canonical 序列化入口 + 全仓语料 diff 分类，不切换写路径 | diff 逐条归类「预期归一化 / writer bug」；语义变化为零 |
| G6b | `check-markdown-canonical`：shape 往返 + 固定点 + fuzz；替换字节断言 | 语料 + fuzz 绿；`check-markdown-rewrite` / `check-markdown-spans` 退役 |
| G6c | `:unknown` 块 + profile 表 + 三层执行 | 未知构造零静默丢失；document 模式造不出不可表达节点 |
| G6d | 切换写路径，删 raw span 机制 | 构建绿；结构编辑命令全过；tree.lisp 明显变短 |
| G6e | 双模式落地：`source-mode` / `document-mode` / `profile`，转换命令 + canonical 检测 | 非规范 `.md` 默认 source；canonical `.md` 直接 document |
| G6f | 一次性归一化 + 文档收口 + 跨仓版本 | 文档不再承诺 md 字节保真 |

## 3. 现状（2026-11-25）

- `eikonal.markdown/tree.lisp` 1401 行；`markdown.lisp` 1050 行。
- 已有 `:markdown-canonical`（buffer 侧 `markdown-serialize-blocks :prefer-source nil`），
  但 tree 侧没有整文档 canonical 入口：`markdown-tree-serialize` 永远走
  source + 最小重写。
- tree 侧 `tree-block-rebuilt-raw` 已覆盖 heading/quote/list-item（含 `:indent`）/
  table/code/raw；`tree-inline-markdown` 只覆盖 text/code/link/strike/bold/italic，
  **不覆盖** `:image` / `:math` / `:link-ref`，canonical 会丢这些行内对象。
- 语料：`documentation/` + 兄弟仓共 95 个 `.md`、19.6k 行；嵌套列表 205 行、
  引用式链接 3 处、硬换行 0、表格 1917 行。

## 4. 所有权

`../eikonal.markdown/tree.lisp`、`markdown.lisp`、`tests/`；eikonal 侧的
`documentation/`（editing-roadmap、document-model、architecture、status）与
`AGENTS.md` 在 G6f 再改。不改 `code/gui/`、`code/chat/`。

## 5. 结果

### 5.1 G6a · 影子 canonical writer（完成）

- 新增 `eikonal.markdown/canonical.lisp`：
  - `markdown-canonical-serialize`：源码 → blocks → canonical Markdown（影子路径，
    不切换 `markdown-tree-serialize`）；
  - `markdown-block-shape`：语义 shape，忽略源码偏移/原文切片、末尾空块、
    bullet 标记与末尾空代码行；
  - `markdown-canonical-fixed-point-p`。
- 修了 canonical 内联样式的两个 writer bug：
  - 相邻同 bold/italic 的 run 会拼成 `**a****b**`；改为按样式状态开合
    （`**a** and **b**`、`**a _b_ c**`、`**a `code` b**`）；
  - 嵌套列表 canonical 丢缩进；bullet/numbered/task 现在写回 `:indent`。

### 5.2 G6b · canonical 语料审计（完成）

- 新增 `tests/check-markdown-canonical.lisp`，扫描 113 个 `.md`（本仓 +
  eikonal/documentation + 兄弟仓 docs）：
  - SHAPE 往返 **113/113**；
  - canonical 固定点 **113/113**；
  - 嵌套列表/引用/表格小样本通过。
- `make test`：6 个测试文件全过，markdown 检查 49/49。

### 5.3 G6c · unknown + profile（完成）

- 解析器把文档开头的 YAML frontmatter 识别成 `:unknown` 块（\`:syntax
  :yaml-frontmatter\`），源码原样保留；canonical 写回原文。
- `*markdown-block-profile*` 给每个块 kind 标 `:supported` / `:preserve` /
  `:reject`；`:html`、`:link-definition`、`:unknown` 是 `:preserve`。
- 三层执行：parser 打标；canonical/tree 写回保留（tree 映射成 `:raw` +
  `:syntax :unknown`）；`markdown-block-tree-nodes` 与
  `markdown-tree-insert-block` 走 `markdown-check-block-representable` /
  `markdown-block-editable-p`，document 模式不能新建不可表达块。
- 审计：frontmatter 的 shape/fixed point、profile 值、unknown 保留检查通过；
  `make test` 49/49。

### 5.4 G6d · 节点 canonical writer 靠拢（进行中）

- `tree-inline-markdown` 的 canonical 路径复用 `markdown-md-serialize-runs` 的
  样式状态机，修掉连续 bold/italic + code 的 `**a****b**` 分裂。
- `tree-block-rebuilt-raw` / `tree-block-standalone-markdown` 增加
  `:canonical` 并传到 heading/quote/list/table 单元格；缩进代码在 canonical
  下保持缩进而不是改成围栏。
- 节点 canonical 的 80 篇语料形状差异从 45/80 降到 **5/80**；`canonical-shape`
  现在把表格单元格的 `\*`/`*` 视为同义，缩进代码保持缩进。剩余是一个
  `:BLOCK` 未支持 + 少量 HTML/表格边缘；还没切换默认写路径、raw span 仍在。
- `make test` 6 个测试文件、49/49 通过（旧写路径不变）。

### 5.5 G6d · 切换写路径、删 raw span（完成）

- 节点 canonical 语料 **0/80**；表格/HTML 的转义按语义比较，无法从节点重建的
  块保留当前 `:raw` 作为 fallback，不静默丢。
- `markdown-tree-serialize` 统一走 canonical；文件 writer / serializer /
  form-function 均为 canonical。`document-serialize :markdown-tree` 也返回
  canonical。
- **删除**：rewrite / node-rewrite / deleted-span / insertion 表，
  `markdown-tree-rewrite-block`、`markdown-tree-sync-edited-blocks`、
  `markdown-tree-live-insertions`、`markdown-tree-live-deleted-spans`、
  delete/replace 的 around 记录。tree.lisp 从 ~1500 行缩到 ~1320 行。
- 退役 `check-markdown-rewrite` / `check-markdown-spans` 的字节断言；
  `check-markdown-tree` 改比 canonical shape；canonical 审计覆盖 113 篇语料。
- 仍保留 `:raw` / `:source-start` 作为块元数据（canonical fallback 与围栏
  重建），但不再是序列化真相。

### 5.6 G6e · source/document 双模式（完成）

- document-format 增加 `:source-mode` / `:document-mode` / `:mode-function` /
  `:source-text-function` / `:profile`；按内容选 mode。
- `markdown-document-mode`（`MD·结构`）与 `markdown-source-mode`（`MD·源`）。
- 非 canonical `.md` 由 `open-path` **直接打开成可写 text buffer**（文本即
  真相，字节无损）；canonical `.md` / `.eikon` 继续走 tree document。
- 显式切换 `markdown-enhance-document` / `markdown-source-document`；
  `check-markdown-modes` 11/11。

### 5.7 G6f · 一次性归一化与文档收口（完成）

- `M-x markdown-format-buffer` 注册。
- `tools/normalize-markdown.lisp`：默认 dry-run，`--write` 写回。
- 已执行一次性归一化：
  - eikonal `documentation/` 66 篇（commit `b690da68`）；
  - eikonal.markdown `README.md`（commit `8402e84`）。
  - 两个仓的 `.git-blame-ignore-revs` 记录归一化 commit。
- 文档口径已改：`document-model.md`、`architecture.md`、`status.md`、
  `editing-roadmap.md` 不再承诺 `.md` 默认字节保真。
- 跨仓版本号 / `make packages` 未在本窗口动：不是 G6 的语义出口，留给打包线。

### 5.8 验证

- `eikonal.markdown make test`：5 个测试文件，50/50；canonical 13/13；
  modes 11/11；tree 67/67。
- `check-all --full` → `CHECK-ALL-OK`；`make docs`、`make internals` 绿。
- canonical 语料：文本 113/113，节点 tree 0/80 差异。
