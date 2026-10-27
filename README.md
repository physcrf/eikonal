# eikonal.markdown

`eikonal.markdown` 是 [eikonal](https://github.com/physcrf/eikonal) 的 Markdown
主模式，按普通包（`eikonal-package.sexp` + ASDF）发布。源码来自核心的旧内置
markdown 包，聊天侧的 Markdown 解析/序列化也已迁入本仓。

状态：P5.2 表格边界已扩到 48 项（转义竖线、空单元格、首尾竖线、对齐、序列化转义、
结构编辑区间）；测试见 `tests/check-markdown-table-edges.lisp`。

## 内容

| 文件 | 作用 |
| --- | --- |
| `packages.lisp` | 定义 `eikonal.markdown` 包与导出 |
| `markdown.lisp` | Markdown 块/行内解析与序列化 |
| `markdown-nodes.lisp` | 块 → document 节点、`markdown-document`、`:markdown` codec |
| `view.lisp` | 行分类与行 text style |
| `mode.lisp` | `markdown-mode`、文件类型、document 能力、预览/规范化/任务命令 |
| `structure.lisp` | 结构编辑命令（粗体/斜体/代码/标题/列表/引用/围栏/链接/表格） |
| `eikonal.markdown.asd` | ASDF 系统定义 |
| `eikonal-package.sexp` | 包清单 |
| `tests/` | 可独立运行的检查脚本 |
| `Makefile` | `make test`（另有 `make dist`） |

## 构建与测试

依赖：64 位 SBCL + Quicklisp，以及与本仓并列的 `../eikonal`（核心）、
`../eikonal.clim`、`../eikonal.image`、`../eikonal.math`。

```sh
make test
```

`make test` 逐个运行 `tests/check-*.lisp`；测试从自身位置计算仓库根，经
`../eikonal/dev/bootstrap.lisp` 设置源码树，再显式 `load-asd` 本仓与同级
image/math 系统。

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
- `:api-version`：4

聊天通过运行时 provider 使用本包：

```lisp
eikonal.markdown:markdown-blocks
eikonal.markdown:markdown-serialize-blocks
eikonal.markdown:markdown-block-nodes
```

没装本包时，chat 退回纯文本；装了本包，链接/图片/公式按 provider 解析。

## 许可

BSD，见 [LICENSE](LICENSE)。
