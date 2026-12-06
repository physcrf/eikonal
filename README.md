# eikonal.markdown

`eikonal.markdown` 是 [eikonal](../eikonal/) 的 Markdown
主模式，按普通包（`eikonal-package.sexp` + ASDF）发布。源码来自核心的旧内置
markdown 包，聊天侧的 Markdown 解析/序列化也已迁入本仓。

> 状态：current（P5.2 表格边界 42 项、结构编辑 45 项已落地；2026-12-01 与
> eikonal 包索引对齐）。七个可安装包之一，版本/API/系统见
> [../eikonal/documentation/package-index.md](../eikonal/documentation/package-index.md)。
> 表格边界见 `tests/check-markdown-table-edges.lisp`，表格结构编辑（插/删行、
> 插/删列、对齐循环）见 `tests/check-markdown-rewrite.lisp`。

## 内容

| 文件 | 作用 |
| :--- | :--- |
| `packages.lisp` | 定义 `eikonal.markdown` 包与导出 |
| `faces.lisp` | Markdown face 默认值（加载时 `defface`） |
| `markdown.lisp` | Markdown 块/行内解析与序列化 |
| `markdown-nodes.lisp` | 块 → **渲染投影**节点（`markdown-document`，无内容存储、不可反向序列化） |
| `tree.lisp` | UD1 Stage 2：`:markdown` / `:markdown-tree` codec —— block 节点树（源保真、最小重写） |
| `view.lisp` | 行分类与行 text style |
| `mode.lisp` | `markdown-mode`、文件类型、document 能力、预览/规范化/任务命令、树表格命令 |
| `eikonal.markdown.asd` | ASDF 系统定义 |
| `eikonal-package.sexp` | 包清单 |
| `tests/` | 可独立运行的检查脚本 |
| `Makefile` | `make test`（另有 `make dist`） |

## 构建与测试

依赖：64 位 SBCL + Quicklisp，以及与本仓并列的 `../eikonal`（核心）、
`../eikonal.clim`、`../eikonal.eikon`（提供 `eikonal.image` 系统，MG1 起）、
`../eikonal.math`。

```sh
make test
```

`make test` 逐个运行 `tests/check-*.lisp`；测试从自身位置计算仓库根，经
`../eikonal/dev/bootstrap.lisp` 设置源码树，再显式 `load-asd` 本仓、eikonal.eikon
里的 image 系统与 math 系统。

手工加载：

```lisp
(asdf:load-asd #P"/path/to/eikonal.markdown/eikonal.markdown.asd")
(asdf:load-system "eikonal.markdown")
```

## 包契约

- 系统：`eikonal.markdown`
- 模式：`markdown-mode`（lighter `MD`）
- 文件类型：`md`、`markdown`、`mdown`、`mkd`
- 命令表：`markdown-table`
- 树表格命令（`document-editor` 表）：`com-markdown-tree-insert-row`（`C-c C-i`）、
  `com-markdown-tree-delete-row`（`C-c C-k`）、`com-markdown-tree-insert-column`
  （`C-c C-j`）、`com-markdown-tree-delete-column`（`C-c C-m`）、
  `com-markdown-tree-cycle-align`（`C-c C-a`）
- 钩子：`markdown-mode-hook`
- 包级 `:requires`：空；rich-text 是 **ASDF 系统依赖**
- face：`markdown-*` 由本包 `faces.lisp` 在加载时 `defface`，主题仍可覆盖
- resolver：图片/公式/链接通过 `eikonal.document:register-inline-resolver` 注册；
  本包只产出语法 payload，不依赖 math/image/link 包
- `:api-version`：13

聊天通过运行时 provider 使用本包：

```lisp
eikonal.markdown:markdown-blocks
eikonal.markdown:markdown-serialize-blocks
eikonal.markdown:markdown-block-nodes
```

没装本包时，chat 退回纯文本；装了本包，链接/图片/公式按 provider 解析。

## 表格结构编辑

命令都在光标所在表格上工作，只改必要的源码 span；未碰到的字节逐字不变。每个命令
是一次 document 事务，一次撤销即可恢复；失败（光标不在表格、删表头/分隔行、删唯一
一列等）不改源码，也不留下空撤销步。

- 行：上方/下方插入空行；删除当前数据行。表头/分隔行不能删除，也不能在它们上方
  插数据行；表头/分隔行的“下方”落在分隔行之后。
- 列：左侧/右侧插入空列；删除当前列。插入列会同时改表头、分隔行和所有数据行，
  新分隔格默认 `---`（左对齐）；第一行/列、最后一行/列、无首尾竖线的表格同样支持。
- 对齐：当前列按 `:left → :center → :right → :left` 循环，只重写分隔行对应格。
- 单元格编辑、单元格间移动、转义竖线和空单元格的行为保持不变。

tests:

```sh
sbcl --non-interactive --load tests/check-markdown-rewrite.lisp
```

## 许可

BSD，见 [LICENSE](LICENSE)。

## Markdown → `.eikon`（Q1）

`eikonal.markdown:markdown->eikon` 把 Markdown 文本转成 `.eikon` 页面正文源文本
（不含页头与 `(eikonal.base:document ...)` 外壳）；块映射 heading/list/quote/code/
table/rule/paragraph，公式经可注入的 `:math-formatter` 变公式对象，坏公式保留原文
并返回 `:formula-error` diagnostic。测试见 `tests/check-eikon-convert.lisp`。
