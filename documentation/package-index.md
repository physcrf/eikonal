# 包索引（六个同级 checkout）

> 状态：current；最后核对：2026-12-03（MG1：image 并入 eikonal.eikon；SM1：smex 并入
> core；HX1：link 并入 core；2026-11-27 起清单与 ASDF 版本统一为 **1.0.0**，最近发布
> tag/说明仍是 0.8.0）。这张表**由清单驱动**：数据来自
> `../eikonal.<名字>/eikonal-package.sexp`。
> 2026-11-23 起 `check-doc-facts` 退役，表与清单手工对账——改清单记得改表。怎么写一个新包见 [extending.md](extending.md)；安装/运行时/归档见
> [package-system.md](package-system.md)。

**核心组件不在本表**：`eikonal.lisp-mode`（`code/lisp-mode/`）、`eikonal.rich-text`
（`code/rich-text/`）、`eikonal.fold`（`code/fold/`）、`eikonal.hyperlink`
（`code/gui/clim-esa/base/hyperlink-*.lisp`）、`eikonal.smex`（`code/smex/`）、
`eikonal.export`（`code/export/`，输出层；不是可安装包、不参与包 API 闸）都是
核心自带的系统，没有 `eikonal-package.sexp`、不走安装/加载/API 版本闸。见
[archive/2026-11-LM1-lisp-mode.md](archive/2026-11-LM1-lisp-mode.md) 与
[archive/2026-12-SM1-smex-merge.md](archive/2026-12-archive-batch.tar.gz)。

| 包 | 目录 | 版本 | API | 系统 | 入口系统 | 模式 | 文件类型 | 说明 |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| markdown | eikonal.markdown | 1.0.0 | 13 | eikonal.markdown | eikonal.markdown | markdown-mode | md, markdown, mdown, mkd | Markdown 主模式：标题、引用、列表、围栏、表格结构编辑与链接 |
| math | eikonal.math | 1.0.0 | 13 | eikonal.math + eikonal.math.base | eikonal.math | – | – | TeX 数学排版：公式对象与结构编辑 |
| eikon | eikonal.eikon | 1.0.0 | 13 | eikonal.eikon + .generic + .book + eikonal.sketch + eikonal.image | eikonal.eikon | eikon-mode | eikon | `.eikon` 页面、`eikon-mode`、嵌入文档引用、图片与 sketch 演示（MG1 起 image 子系统随包分发；SK2 起 sketch 也在 image 子系统）；旧 `.eik` 已退役 |
| pdf | eikonal.pdf | 1.0.0 | 13 | eikonal.pdf | eikonal.pdf | pdf-mode | – | 只读 PDF 页面查看器（`editor-page` 产物观察） |
| ebib | eikonal.ebib | 2.0.0 | 14 | eikonal.ebib + .ebib.page + .ebib.ui | eikonal.ebib.ui | ebib-mode, ebib-entry-mode, bibtex-mode | bib | BibTeX/BibLaTeX 数据库管理（核心 + 页面 + UI 三个系统） |
| latex | eikonal.latex | 1.0.0 | 13 | eikonal.latex | eikonal.latex | latex-mode | tex, ltx, latex | LaTeX ↔ `.eikon` 无损往返、physics.sty、`.bbl` 生成 |

## 怎么读

- **版本**：包自己的版本（清单 `:version`），与 API 版本是两件事。
- **API**：包要求的最小运行时 API（清单 `:api-version`）。运行时 API 当前是 15
  （[status.md](status.md) §3.3）。比运行时大的清单会被拒绝加载。
- **系统 / 入口系统**：`math`（核心 + `.base`）、`eikon`（核心 + `.generic` + `.book` +
  `eikonal.image`）、`ebib`（核心 + `.page` + `.ui`）是多系统，入口见清单；其余包一个系统。
- 六个包都以 `eikonal.api` 为入口。跨仓 `check-package-api-boundary` 已退役
  （2026-11-23）；测试里仍有 7 处 `eikonal.*.base::` 作为已知债保留。document 节点
  协议直接使用 `eikonal.document`（协议层，不算内部边界）；`.asd` 不再依赖
  `eikonal.base` / `eikonal.editor.base`。

## 检查与安装

```sh
dev/probes/check-package-repos.sh   # 逐个跑同级包的 make test（手动探针）
```

安装位置：同级 checkout 默认**不加载**；包管理器安装到
`~/.eikonal.d/packages/<名字>-<版本>/`，`EIKONAL_PACKAGE_PATH` 可追加目录。
