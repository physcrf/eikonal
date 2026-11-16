# 包索引（九个同级 checkout）

> 状态：current；最后核对：2026-11-16（文档对齐；清单数据仍以 2026-11-14 核对为准）。这张表**由清单驱动**：数据来自 `../eikonal.<名字>/eikonal-package.sexp`，
> `tools/check-doc-facts.py` 会核对包名、目录、版本、API、系统与入口系统——改清单忘了
> 改表会红。怎么写一个新包见 [extending.md](extending.md)；安装/运行时/归档见
> [package-system.md](package-system.md)。

**宿主 Lisp 模式不在本表**：`eikonal.lisp-mode` 是核心自带的系统（`code/lisp-mode/`），
没有 `eikonal-package.sexp`、不走安装/加载/API 版本闸；见
[archive/2026-11-LM1-lisp-mode.md](archive/2026-11-LM1-lisp-mode.md)。

| 包 | 目录 | 版本 | API | 系统 | 入口系统 | 模式 | 文件类型 | 说明 |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| markdown | eikonal.markdown | 0.4.0 | 13 | eikonal.markdown | eikonal.markdown | markdown-mode | md, markdown, mdown, mkd | Markdown 主模式：标题、引用、列表、围栏、表格结构编辑与链接 |
| math | eikonal.math | 0.4.0 | 13 | eikonal.math | eikonal.math | – | – | TeX 数学排版：公式对象与结构编辑 |
| image | eikonal.image | 0.4.0 | 13 | eikonal.image | eikonal.image | – | – | 图片对象：按路径延迟解码，缺图占位，SVG/APNG |
| link | eikonal.link | 0.4.0 | 13 | eikonal.link | eikonal.link | – | – | 链接对象：纯数据、聊天节点与每窗命中状态 |
| smex | eikonal.smex | 0.4.0 | 13 | eikonal.smex | eikonal.smex | – | – | M-x 增强选择器（fuzzy/历史排序/浮层） |
| eikon | eikonal.eikon | 0.4.0 | 13 | eikonal.eikon | eikonal.eikon | eikon-mode | eikon | `.eikon` 页面、`eikon-mode`、嵌入文档引用；旧 `.eik` 已退役 |
| pdf | eikonal.pdf | 0.4.0 | 13 | eikonal.pdf | eikonal.pdf | pdf-mode | – | 只读 PDF 页面查看器（`editor-page` 产物观察） |
| ebib | eikonal.ebib | 0.4.0 | 13 | eikonal.ebib + eikonal.ebib.ui | eikonal.ebib.ui | ebib-mode, ebib-entry-mode, bibtex-mode | bib | BibTeX/BibLaTeX 数据库管理（核心 + UI 两个系统） |
| latex | eikonal.latex | 0.4.0 | 13 | eikonal.latex | eikonal.latex | latex-mode | tex, ltx, latex | LaTeX ↔ `.eikon` 无损往返、physics.sty、`.bbl` 生成 |

## 怎么读

- **版本**：包自己的版本（清单 `:version`），与 API 版本是两件事。
- **API**：包要求的最小运行时 API（清单 `:api-version`）。运行时 API 当前是 15
  （[status.md](status.md) §3.3）。比运行时大的清单会被拒绝加载。
- **系统 / 入口系统**：`ebib` 是两个系统（核心 + UI），入口是 UI；其余包一个系统。
- 九个包都以 `eikonal.api` 为入口；`eikonal.base::` / `eikonal.editor.base::`
  双冒号为 0，单冒号只余 2 处放行的 `eikonal.base:document`（同名例外）；
  `check-package-api-boundary` 全绿；document 节点协议直接
  使用 `eikonal.document`（协议层，不算内部边界）；`.asd` 不再依赖
  `eikonal.base` / `eikonal.editor.base`。

## 门禁与安装

```sh
make packages          # 九个包的测试 + check-package-api-boundary + 跨仓审计
```

安装位置：同级 checkout 默认**不加载**；包管理器安装到
`~/.eikonal.d/packages/<名字>-<版本>/`，`EIKONAL_PACKAGE_PATH` 可追加目录。
