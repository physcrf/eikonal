# eikonal.markdown

eikonal 内置的 Markdown 主模式/内容子系统，源码随 core 仓分发（`code/markdown/`），
仍以独立 ASDF 系统 `eikonal.markdown` 提供；解析/序列化、行内 resolver 接线与聊天侧
Markdown provider 都在这里。`.md` 的文档对象是 core 的
`eikonal.eikon:eikon-document`，没有 markdown 专属文档类。

它不再是可安装包：没有 `eikonal-package.sexp`，也不进入包归档。编辑器必载闭包不依赖
它；启动内容闭包默认加载，`EIKONAL_CONTENT=0` 的 headless/纯 core 组合可以不加载。

## 当前状态

- source/document 共用同一 document 模型；source 字节保真，预览用临时
  `eikonal.document:simple-document`。
- `<sup>…</sup>`/`<sub>…</sub>` 解析为 text-run `:script :super`/`:sub`；其余 HTML
  按普通文本。
- 表格结构操作统一走 core 的 `table-insert-row`/`table-insert-column`/
  `table-delete-row`/`table-delete-column`/`table-sort-rows`，操作 `:table`/
  `:table-row`/`:table-cell` 块；本子系统没有树表格命令、markdown 专属结构插入命令或
  旧列对齐循环命令，结构编辑走 core 通用块操作。
- 聊天通过运行时 provider 使用 `markdown-blocks`、`markdown-serialize-blocks`、
  `markdown-block-nodes`、`markdown-blocks-document-nodes`；缺 Markdown 子系统时 chat
  退回纯文本。

## 系统契约

- 系统 `eikonal.markdown`；模式 `markdown-mode`（lighter `MD`）；文件类型
  `md`、`markdown`、`mdown`、`mkd`；命令表 `markdown-table`；钩子
  `markdown-mode-hook`。
- 不再有包清单与 `:requires`；rich-text 走 ASDF 依赖；face `markdown-*` 由 `faces.lisp`
  加载时 `defface`，主题可覆盖。图片/公式/链接通过
  `eikonal.document:register-inline-resolver` 注册，本子系统只产出语法 payload。

## 构建与测试

依赖 64 位 SBCL + Quicklisp、core checkout 与同级 `../eikonal.clim`。在 core 根测试：

```sh
make test-markdown      # 逐个运行 code/markdown/tests/check-*.lisp
```
