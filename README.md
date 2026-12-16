# eikonal.markdown

`eikonal.markdown` 是 eikonal 的 Markdown 主模式，按普通包发布；解析/序列化、行内
resolver 接线和聊天侧的 Markdown provider 都在本包。UD3 起 `.md` 的文档对象就是
core 的 `eikonal.eikon:eikon-document`，不再有 markdown 专属文档类。

## 当前状态

- source / document 两种模式共用同一 document 模型；source 模式字节保真，预览用临时
  `eikonal.document:simple-document`。
- 行内 `<sup>…</sup>` / `<sub>…</sub>` 解析为 text-run `:script :super` / `:sub`，
  其余 HTML 仍按普通文本处理（见 `markdown.lisp` 头部规则）。
- 表格结构操作统一走 core 的 `table-insert-row` / `table-insert-column` /
  `table-delete-row` / `table-delete-column` / `table-sort-rows`，操作标准
  `:table` / `:table-row` / `:table-cell` 块；本包不再保留树表格命令。
- markdown 专属的标题/引用/列表/代码块插入命令和旧列对齐循环命令已删除，结构编辑
  走 core 的通用块操作。
- 聊天通过运行时 provider 使用本包：
  `markdown-blocks`、`markdown-serialize-blocks`、`markdown-block-nodes`、
  `markdown-blocks-document-nodes`；缺 markdown 时 chat 退回纯文本。

## 包契约

- 系统：`eikonal.markdown`；入口系统 `eikonal.markdown`
- 模式：`markdown-mode`（lighter `MD`）
- 文件类型：`md`、`markdown`、`mdown`、`mkd`
- 命令表：`markdown-table`
- 钩子：`markdown-mode-hook`
- 包级 `:requires`：空；rich-text 通过 ASDF 依赖
- face：`markdown-*` 由 `faces.lisp` 加载时 `defface`，主题可覆盖
- resolver：图片/公式/链接通过 `eikonal.document:register-inline-resolver` 注册；
  本包只产出语法 payload

## 文件

- `markdown.lisp`：块/行内解析与序列化
- `tree.lisp`：`:markdown` / `:markdown-tree` codec、块树投影与文档节点转换
- `markdown-nodes.lisp`：块 → 节点的预览投影
- `mode.lisp`：模式、文件类型、document 能力、预览/规范化/任务命令
- `faces.lisp`、`view.lisp`、`packages.lisp`
- `eikonal.markdown.asd`、`eikonal-package.sexp`、`tests/`、`Makefile`

## 构建与测试

依赖 64 位 SBCL + Quicklisp、同级 `../eikonal`（核心已含 eikonal.eikon/math/image/
sketch）与 `../eikonal.clim`。

```sh
make test
```

测试逐个运行 `tests/check-*.lisp`。本仓库只保留本 README 一页简报；旧设计/归档
文档已清理。
