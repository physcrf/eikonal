# eikonal.markdown

`eikonal.markdown` 是 [eikonal](../eikonal/) 的 Markdown
主模式，按普通包（`eikonal-package.sexp` + ASDF）发布。源码来自核心的旧内置
markdown 包，聊天侧的 Markdown 解析/序列化也已迁入本仓。

> 状态：current（UD3 起文档统一到 core 的唯一 `eikonal-document`；P5.2 表格边界
> 42 项已落地）。四个可安装包之一，版本/API/系统见
> [../eikonal/documentation/package-index.md](../eikonal/documentation/package-index.md)。
> 表格边界见 `tests/check-markdown-table-edges.lisp`；表结构插删行/列由 core 的
> `table-*` 命令直接操作标准 `:table` 块。

## 内容

| 文件 | 作用 |
| :--- | :--- |
| `packages.lisp` | 定义 `eikonal.markdown` 包与导出 |
| `faces.lisp` | Markdown face 默认值（加载时 `defface`） |
| `markdown.lisp` | Markdown 块/行内解析与序列化 |
| `markdown-nodes.lisp` | 块 → 节点（预览投影用 `eikonal.document:simple-document`，无内容存储） |
| `tree.lisp` | UD1 Stage 2：`:markdown` / `:markdown-tree` codec —— block 节点树（源保真、最小重写） |
| `view.lisp` | 行分类与行 text style |
| `mode.lisp` | `markdown-mode`、文件类型、document 能力、预览/规范化/任务命令 |
| `eikonal.markdown.asd` | ASDF 系统定义 |
| `eikonal-package.sexp` | 包清单 |
| `tests/` | 可独立运行的检查脚本 |
| `Makefile` | `make test`（另有 `make dist`） |

## 构建与测试

依赖：64 位 SBCL + Quicklisp，以及与本仓并列的 `../eikonal`（核心，已含
eikonal.eikon、eikonal.math、image 与 sketch 系统）与 `../eikonal.clim`。

```sh
make test
```

`make test` 逐个运行 `tests/check-*.lisp`；测试从自身位置计算仓库根，经
`../eikonal/dev/bootstrap.lisp` 设置源码树，再显式 `load-asd` 本仓；image/math
从 core 仓加载。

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
eikonal.markdown:markdown-blocks-document-nodes
```

没装本包时，chat 退回纯文本；装了本包，链接/图片/公式按 provider 解析。

## 表格结构编辑

表结构使用 core 的通用命令：`table-insert-row`、`table-insert-column`、
`table-delete-row`、`table-delete-column`、`table-sort-rows`。它们操作标准
`:table` / `:table-row` / `:table-cell` 块，markdown 与 `.eikon` 共用；本包不再
保留独立的树表格命令。每个命令是一次 document 事务，一次撤销即可恢复；失败不改
文档，也不留下空撤销步。旧 markdown 专属的列对齐循环命令随本包命令一起删除；
需要时在 core 侧统一补，不再留第二套实现。

## 许可

BSD，见 [LICENSE](LICENSE)。

## Markdown → `.eikon`（Q1）

`eikonal.markdown:markdown->eikon` 把 Markdown 文本转成 `.eikon` 页面正文源文本
（不含页头与 `(eikonal.base:document ...)` 外壳）；块映射 heading/list/quote/code/
table/rule/paragraph，公式经可注入的 `:math-formatter` 变公式对象，坏公式保留原文
并返回 `:formula-error` diagnostic。测试见 `tests/check-eikon-convert.lisp`。
