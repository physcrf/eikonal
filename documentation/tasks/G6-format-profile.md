# G6 · 格式 profile 与 source/document 双模式

> 状态：in-progress（2026-11-25 开窗，GB1 已归档）。
> 来源：[editing-roadmap.md](../editing-roadmap.md) §G6；`.md` 的字节保真不再由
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

### 5.5 G6d · 切换文件写路径（完成一半）

- 节点 canonical 语料 **0/80**：表格 header/rows 的反斜杠转义按语义比较，
  不能从节点重建的块保留 `:raw` 而不是丢内容。
- `markdown-tree-write`、format 的 `:serializer`/`:form-function` 已切到
  `markdown-tree-serialize-canonical`；list-item 在 canonical 下把 `*`/`+`
  统一成 `-`。
- `document-serialize :markdown-tree` / `:markdown` 仍是源保真 codec（旧测试
  与 G6e source 模式还要用）。
- 新增“文件写路径用 canonical”测试；`make test` 13/13 canonical、49/49 总检查。
- **raw span 机制还在**：tree 的 source/rewrite/insertion/deleted-span 表尚未
  删除，等 source 模式用普通文本缓冲区替代后再删。

### 5.6 G6e · source/document 双模式（主体完成）

- document-format 增加 `:source-mode` / `:document-mode` / `:mode-function` /
  `:profile`；`document-format-mode-for-document` 按文档内容选 mode。
- Markdown 注册两个 major mode：`markdown-document-mode`（状态行 `MD·结构`，
  markdown 命令表）与 `markdown-source-mode`（`MD·源`，global 表）。
- 打开 `.md` 时按内容检测：canonical（允许一个结尾换行）→ document；否则
  source。文档上有 `source-mode-p`，写回按模式分派：
  - source：`markdown-tree-serialize`（源保真）
  - document：`markdown-tree-serialize-canonical`
- 显式转换入口 `markdown-enhance-document` / `markdown-source-document`。
- 新增 `tests/check-markdown-modes.lisp`：自动检测、mode 选择、两向切换与
  对应写回，9/9。

### 5.7 G6f · 归一化入口与文档口径（部分完成）

- `M-x markdown-format-buffer`（= `com-markdown-normalize-buffer`）已注册；
  测试覆盖命令存在。
- 文档口径已改：
  - `document-model.md` §1.1：`.md` source/document 两模式，默认不承诺字节保真；
  - `architecture.md`：`.md` 不再默认源保真；
  - `status.md`：G6 双模式状态；
  - `editing-roadmap.md` 状态行：G6a–G6c 完成、G6d 写路径、G6e 双模式。
- **source 现在是纯文本缓冲区**：document-format 增加
  `:source-text-function`；`.md` 非 canonical 时 `open-path` 直接造可写 text
  buffer、装 `markdown-source-mode`，不再进入 tree。文本编辑字节无损，结构
  命令不在表里。
- 新增 [tools/normalize-markdown.lisp](../../../eikonal.markdown/tools/normalize-markdown.lisp)：
  默认只报告会改多少文件，`--write` 才写回；在 `eikonal/documentation` 上跑
  79 篇全部会变（预期的一次性归一化），未实际写回。
- 未做：`.git-blame-ignore-revs`、跨仓版本/`make packages` 与实际批量归一化。

### 5.8 遗留
- G6d：还没切换写路径、删 raw span；`tree.lisp` 仍是源保真树。
- G6e/G6f：source/document 双模式、canonical 检测、一次性归一化与文档收口
  未开始。
