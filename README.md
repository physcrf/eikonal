# eikonal.markdown

`eikonal.markdown` 是 [eikonal](https://github.com/physcrf/eikonal) 的 Markdown
主模式，按普通包（`eikonal-package.sexp` + ASDF）发布。源码从核心的
`eikonal/code/builtin-packages/markdown/` 原样迁出，行为与旧内置包一致。

## 内容

| 文件 | 作用 |
| --- | --- |
| `packages.lisp` | 定义 `eikonal.markdown` 包与导出 |
| `view.lisp` | 行分类（标题/引用/列表/围栏/分隔线）与行 text style |
| `mode.lisp` | `markdown-mode`、文件类型、document 能力、预览/规范化/任务命令、行内 decoration |
| `structure.lisp` | 结构编辑命令（粗体/斜体/代码/标题/列表/引用/围栏/链接/表格单元格） |
| `eikonal.markdown.asd` | ASDF 系统定义 |
| `eikonal-package.sexp` | 包清单 |
| `tests/` | 可独立运行的检查脚本 |
| `Makefile` | `make test`（另有 `make dist` 打本地目录） |

## 构建与测试

依赖：64 位 SBCL + Quicklisp，且与本仓并列的 `../eikonal`（提供
`eikonal.api`、`eikonal.rich-text` 与测试用的核心）以及
`../eikonal.clim` 等工作区 checkout。

```sh
make test
```

`make test` 逐个运行 `tests/check-*.lisp`，任一失败即返回非零。测试脚本从自身位置
计算仓库根，经 `../eikonal/dev/bootstrap.lisp` 设置源码树与 fasl 目录，然后显式：

```lisp
(asdf:load-asd <本仓>/eikonal.markdown.asd)
(asdf:load-system "eikonal.markdown")
```

image / math 的 resolver 仍由旧 checkout 的系统提供，测试里也显式
`load-asd` 它们的 `.asd`；同时把同级迁移仓库的同名系统从源码树搜索里排除，
保证加载到的是旧内置实现。测试不使用 `eikonal.package:load-package`。

也可以手工加载：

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
- 包级 `:requires`：空；rich-text 是 **ASDF 系统依赖**，不是包依赖
- `:api-version`：4

清单里的 `:commands` 列出全部 21 个 `define-user-command` 入口（预览、规范化、
任务切换、行内标记、标题级别、列表/引用/围栏、链接、表格单元格）以及对应的
21 个 `COM-` 内部入口，共 42 条，卸载时两类命令都能从命令表摘掉。命令表与按键
绑定随源码加载。包源码不引用 `eikonal.editor.base::` 内部符号。

## 仍未迁移：聊天 Markdown 解析

**聊天侧的 Markdown 解析尚未迁移到本包。** `eikonal/code/chat/markdown.lisp`
（以及 `message-node.lisp` 里的 `document-parse` / `document-serialize`
`:markdown` 方法）仍留在核心，`markdown-mode` 的 `document-parse ... :markdown`
目前依赖核心的 `eikonal.chat` 提供这些方法。把聊天解析/序列化搬进本包、让 chat
只留纯文本回落，属于后续集成任务；本轮不做，也不假装已完成。

同样，`eikonal.rich-text` 目前仍是旧系统
（`eikonal/code/builtin-packages/rich-text/`），本包先按系统名
`eikonal.rich-text` 依赖它；rich-text 入核后系统名不变。

## 许可

BSD，见 [LICENSE](LICENSE)。
