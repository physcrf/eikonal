# 包索引（五个同级 checkout）

> 状态：current；最后核对：2026-12-21。表**由清单驱动**，数据来自
> `../eikonal.<名字>/eikonal-package.sexp`；与清单手工对账——改清单记得改表。
> 新包写法见 [extending.md](extending.md)，安装/运行时/归档见
> [package-system.md](package-system.md)。

**核心组件不在本表**：`eikonal.lisp-mode`、`eikonal.eikon` / `eikonal.math` /
`eikonal.image` / `eikonal.sketch`、`eikonal.rich-text`、`eikonal.fold`、
`eikonal.smex`、`eikonal.export` 都是核心自带系统；`eikonal.hyperlink` 是
`eikonal.editor.base` 里的包（不是独立 ASDF 系统）。它们都没有 `eikonal-package.sexp`、
不走安装/加载/API 版本闸；见各 `.asd` 与 `code/package/manifest.lisp`。

| 包 | 目录 | 版本 | API | 系统 | 入口系统 | 模式 | 文件类型 | 说明 |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| markdown | eikonal.markdown | 1.0.0 | 13 | eikonal.markdown | eikonal.markdown | markdown-mode | md, markdown, mdown, mkd | Markdown 主模式：源保真树、块内编辑与渲染（`.md` 以树文档打开） |
| pdf | eikonal.pdf | 1.0.0 | 13 | eikonal.pdf | eikonal.pdf | pdf-mode | – | PDF 查看器与原生 PDF 导出（`write-pdf` / `pdf-export`） |
| ebib | eikonal.ebib | 2.0.0 | 14 | eikonal.ebib + .ebib.bib + .ebib.page + .ebib.ui | eikonal.ebib.ui | ebib-mode, ebib-entry-mode, bibtex-mode | ebib, bib | BibTeX/BibLaTeX 数据库管理（核心 + bib + 页面 + UI 四个系统） |
| latex | eikonal.latex | 1.0.0 | 13 | eikonal.latex | eikonal.latex | latex-mode | tex, ltx, latex | LaTeX → `.eikon` 语义导入，导出复用 core 结构导出 |
| loom | eikonal.loom | 0.1.0 | 15 | eikonal.loom | eikonal.loom | – | – | loom 符号计算接入：公式桥、运算命令与每文档假设（需独立 ASDF 系统 `loom`） |

**版本**是包自己的版本（清单 `:version`），与 API 版本是两件事；**API** 是包要求的
最小运行时 API（清单 `:api-version`），运行时 API 当前 15（[architecture.md](architecture.md)
§4），比运行时大的清单被拒绝加载。**系统/入口系统**：`ebib` 是多系统，入口见清单；
其余包一个系统。五包都以 `eikonal.api` 为入口；测试里仍有 1 处 `eikonal.editor.base::`
（`eikonal.ebib/tests/check-ebib-ui.lisp`）作为已知债。document 节点协议直接用
`eikonal.document`（协议层，不算内部边界），
`.asd` 只依赖允许的层。

## 检查与安装

```sh
dev/probes/check-package-repos.sh   # 逐个跑同级包的 make test（手动探针）
```

同级 checkout 默认**不加载**；包管理器安装到 `~/.eikonal.d/packages/<名字>-<版本>/`，
`EIKONAL_PACKAGE_PATH` 可追加目录。
