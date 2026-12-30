# 包索引（含 eikonal.knowledge 子包）

> 状态：current；最后核对：2026-12-30。表**由清单驱动**，数据来自
> `../eikonal.<名字>/eikonal-package.sexp` 与
> `../eikonal.knowledge/eikonal.<名字>/eikonal-package.sexp`；与清单手工对账——
> 改清单记得改表。版本/API/系统等字段以清单为准，需要时直接读清单，或运行
> `make packages`（六个运行时包，含 knowledge 子包）与
> `make -C ../eikonal.knowledge test`（knowledge 子包）复核。新包写法见
> [extending.md](extending.md)，安装/运行时/归档见
> [package-system.md](package-system.md)。

**核心组件不在本表**：`eikonal.lisp-mode`、`eikonal.eikon` / `eikonal.markdown` /
`eikonal.math` / `eikonal.image` / `eikonal.sketch`、`eikonal.rich-text`、`eikonal.fold`、
`eikonal.smex`、`eikonal.export` 都是核心自带系统；`eikonal.hyperlink` 是
`eikonal.editor.base` 里的包（不是独立 ASDF 系统）。它们都没有 `eikonal-package.sexp`、
不走安装/加载/API 版本闸；见各 `.asd` 与 `code/package/manifest.lisp`。

**运行时包**是下表所有带 `eikonal-package.sexp`、会被包系统发现的包。`eikonal.knowledge`
是一个 monorepo：`ebib` / `wiki` / `rag` 的清单在 checkout 根下一层，`run.sh` 会把
`../eikonal.knowledge` 加进 `EIKONAL_PACKAGE_PATH` 让它们被正常发现（见
[package-system.md](package-system.md) §5）。

| 包 | 目录 | README | 版本 | API | 系统 | 入口系统 | 模式 | 文件类型 | 说明 |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| pdf | `eikonal.pdf` | [README](../../eikonal.pdf/README.md) | 1.0.0 | 13 | eikonal.pdf | eikonal.pdf | pdf-mode | – | PDF 查看器与原生 PDF 导出（`write-pdf` / `pdf-export`） |
| ebib | `eikonal.knowledge/eikonal.ebib` | [README](../../eikonal.knowledge/eikonal.ebib/README.md) | 1.0.0 | 14 | eikonal.ebib + .ebib.bib + .ebib.page + .ebib.ui | eikonal.ebib.ui | ebib-mode, ebib-entry-mode, bibtex-mode | ebib, bib | BibTeX/BibLaTeX 数据库管理（核心 + bib + 页面 + UI 四个系统） |
| latex | `eikonal.latex` | [README](../../eikonal.latex/README.md) | 1.0.0 | 13 | eikonal.latex | eikonal.latex | latex-mode | tex, ltx, latex | LaTeX → `.eikon` 语义导入，导出复用 core 结构导出 |
| loom | `eikonal.loom` | [README](../../eikonal.loom/README.md) | 0.1.0 | 15 | eikonal.loom | eikonal.loom | – | – | loom 符号计算接入：公式桥、运算命令与每文档假设（需独立 ASDF 系统 `loom`） |
| wiki | `eikonal.knowledge/eikonal.wiki` | [README](../../eikonal.knowledge/eikonal.wiki/README.md) | 1.0.0 | 15 | eikonal.wiki | eikonal.wiki | – | eikon, md, markdown | 页面身份、链接图、反链与导航快照；不引入新文档格式 |
| rag | `eikonal.knowledge/eikonal.rag` | [README](../../eikonal.knowledge/eikonal.rag/README.md) | 1.0.0 | 15 | eikonal.rag | eikonal.rag | – | – | 分块、BM25、可选向量检索与引用上下文装配；不拥有语料模型 |

**版本**是包自己的版本（清单 `:version`），与 API 版本是两件事；版本号随包改动而
更新，不冻结在公共发布号上，包之间也可以不同步。**API** 是包要求的最小运行时 API
（清单 `:api-version`），运行时 API 当前 15（[architecture.md](architecture.md)
§4），比运行时大的清单被拒绝加载。**系统/入口系统**：`ebib` 是多系统，入口见清单；
其余包一个系统。不能把「都以 `eikonal.api` 为入口」当通则：多数包依赖 `eikonal.api`，
但 `rag` 的系统只依赖 `uiop`（见其 `.asd`）。测试里仍有 `eikonal.editor.base::`
（[`../eikonal.knowledge/eikonal.ebib/tests/check-ebib-ui.lisp`](../../eikonal.knowledge/eikonal.ebib/tests/check-ebib-ui.lisp)）
作为已知债。document 节点协议直接用 `eikonal.document`（协议层，不算内部边界），
`.asd` 只依赖允许的层。

**运行时包 ≠ 归档包**：`wiki` / `rag` 目前只有各自的 `test` 目标（由
`../eikonal.knowledge/Makefile` 转发），没有 `dist` 目标；它们是否进入归档/可安装集合
尚未决定。本表只记录当前运行时包，不替维护者定归档策略。归档脚本
`dev/build-package-archive.sh` 按 `dev/package-locations.tsv` 的 `archive` 行只归档
`pdf/ebib/latex/loom`（`ebib` 从 `eikonal.knowledge` 子目录取），不覆盖 `wiki` / `rag`。
包位置映射只维护这一份，shell/python 与 dev 下的 Lisp 工具共用；help xref 的生产
代码另有同级路径表（见 [help-system.md](help-system.md)）。

## 检查与安装

```sh
dev/probes/check-package-repos.sh          # 六个运行时包的 make test（含 knowledge 子包）
make -C ../eikonal.knowledge test          # wiki / rag / ebib 的 headless 测试入口
make -C ../eikonal.knowledge test-ebib-ui  # ebib 的 UI 检查（需要同级 eikonal 与 SDL3）
```

同级 checkout 与 `eikonal.knowledge` 子包默认**不加载**；包管理器安装到
`~/.eikonal.d/packages/<名字>-<版本>/`，`EIKONAL_PACKAGE_PATH` 可追加目录。
