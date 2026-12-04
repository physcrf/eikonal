# I · 去重与单一事实源（P1）

> 状态：**done**（2026-12-04；I1–I12 全部落地）。
> 来源：[../roadmap.md](../roadmap.md)「收敛路线图：一步到位（2026-12）」§I
> （2026-12-03 审计）。
> 本文是该线的现状、决策、任务与出口；路线图只保留验收场景、原则、波次与依赖。
> 队列与窗口规则见 [README.md](README.md)；验证口径见 [../no-gates.md](../no-gates.md)
> （不设门禁，检查是探针，不是关卡）。
> 拥有文件：`eikonal.conditions`（`util.lisp`）、editor-side 各层、`tools/`、
> 九个包的 `Makefile` 与 `test-support`、harness `util.workspace-path` /
> `util.atomic-write`、`svg/tools/check-tex-sync.py`；开工时按条目补。

## 1. 现状与证据

2026-12-03 审计确认，重复不在运行时协议层，而在小算法和
「每仓自带」的开发工具：FNV-1a 8 处（64 位里 2 处多乘一次）、Markdown ATX
解析 4 处（wiki/RAG 不设 6 个 `#` 上限）、文档链接检查器 7 个包仓各一份
字节相同的 51 行副本、`make test` 9 个 Makefile 至少 4 种写法、
`check`/`test-support` 约 29 个文件各自定义、eikon 复制 math 的
`latex-escape`、eikon 自己探 `pdfinfo`、harness 5 份
`%strip-trailing-slashes` / 6 份 `%dirname`，以及 `svg/src/tex` 对
`eikonal.math/typesetting` 的 17 文件、约 3,500 行 vendored port。

## 2. 目标

同类工具只有一个可执行来源；确实必须独立的边界（knowledge 的
wiki/RAG 只依赖 UIOP、pdf 是可选包、svg 要能单独发布）保留副本，但必须有
同步检查或一致性 fixture，不能再靠「记得两边一起改」。

## 3. 决策（先定再做）

- **不新增 ASDF 系统。** 通用小工具 `eikonal.util` 作为零依赖包挂在
  `eikonal.conditions` 系统内（该系统本来就是系统图最底层）；editor-side
  各层直接用它，避开 H1 的「不加新系统」。
- **ATX 统一为 CommonMark：** 只认 1–6 个 `#`；7 个及以上不是标题。wiki、
  RAG、markdown 包、编辑器 anchor 全部按这一条。
- **slug 按用途保留两种 profile：** heading anchor 与 page id 的字符集要求
  不同（前者可保留 CJK 标点，后者要文件系统友好）；但两种 profile 共用
  一个实现，由 `:profile` 选择，不再各写一份循环。
- **knowledge 继续只依赖 UIOP：** wiki/RAG 不 import editor-side 系统；
  它们的文本 helper 保留，但用同一组 fixture 与 core 对拍，CI/探针可选。
- **pdf 页数走 provider：** `eikonal.pdf` 注册 `:pdf-page-count`，eikon.image
  通过平台 provider 调用；pdf 缺席时保留一个显式、带注释的 `pdfinfo`
  回退，不再算第二套实现。
- **harness 路径 helper 收进 `util.workspace-path`：** 语义按「绝对路径、
  保留根 `/`」定死；需要不同边界的模块在调用点显式处理，不再复制函数。
- **svg 的 TeX 引擎不强行合并：** svg 要能单独发布，继续 vendored；但加
  `tools/check-tex-sync.py`，把「与 eikonal.math/typesetting 的差异」变成
  可执行的同步检查，而不是 README 里一句「re-sync by copying」。

## 4. 任务

- [x] I1 `eikonal.conditions` 内新增 `eikonal.util`：`fnv1a-32`、
      `fnv1a-64`（标准 xor-then-multiply）、`markdown-atx-heading`、
      `slugify`（`:profile :anchor|:page`）。
- [x] I2 替换 8 处 FNV：core 的 eval/autosave/workspace/eval-agent、eikon.image、
      pdf.document、两个 dev 脚本；删除本地实现，向量见
      `dev/probes/check-util.lisp`（9 项）。
- [x] I3 替换 editor-side 的 ATX/slug：markdown 包、eikon anchor；wiki/RAG
      改为 1–6 上限；wiki 的 `%heading-line` 删除，改调 `%markdown-heading`；
      wiki/RAG 的 slug 仍各自一份，但加了逐字符串对拍。
- [x] I4 文档链接检查器：`eikonal/tools/check-doc-links.py` 加 `--root`；
      7 个包仓的 `make docs` 调它，各自的 `tools/check-doc-links.py` 已删。
- [x] I5 测试入口：新增 `eikonal/dev/run-package-tests.sh`（`files`/`runner`/
      `asdf`），9 个包 Makefile 改调它，各自的 shell 循环已删。
- [x] I6 测试支撑：eikon/pdf/markdown/latex 的 `test-support.lisp` 改为加载
      `eikonal/dev/checks/support.lisp`；包测试里重复的 `check` 已删；
      eikon 的 `write-document-text`/`load-text` 收进 test-support。
- [x] I7 `eikonal.math` 导出 `latex-escape`；eikon 的 `eikon-latex-escape`
      只留一行委托。
- [x] I8 `eikonal.pdf` 注册 `:pdf-page-count` provider；eikon.image 改走
      provider，pdfinfo 只留显式回退。
- [x] I9 harness：`util.workspace-path` 导出 `strip-trailing-slashes`/`dirname`，
      `util.atomic-write` 导出 `ensure-directory-tree`；8 个 native 模块的副本
      已改为薄委托。
- [x] I10 `_tools`：`check-doc-links.py`、`docdrift.py`、`pathdrift.py` 合并为
      `audit_docs.py`（`--mode links|paths|all`），旧三份已删。
- [x] I11 svg：`tools/check-tex-sync.py` 已加；2026-12-04 从上游 re-sync 8 个
      文件，`--strict` 0 unexpected / 6 expected，svg 测试通过。
- [x] I12 一致性探针：`dev/probes/check-util.lisp` 固定 util 向量；wiki
      测试新增 `wiki-slug` 与 RAG `%slug` 对拍（wiki 测试依赖 rag bridge）。

## 5. 完成判据

`grep` 同类实现只剩一个可执行来源，或只剩带同步检查/一致性
fixture 的明确边界；删除的副本在 CHANGELOG/路线图有记录；core、六个包、
harness 相关测试与 `make docs` 全绿。

## 6. 结果（2026-12-04，I11 svg re-sync）

从 `eikonal.math/typesetting` 刷新 8 个 vendored 文件：`glyph-paths`、
`math-font`、`math-mode`、`math-tree`、`mock-font`、`node`、`pack`、`package`。

- 保留 svg 的 `svg-tex` 包名/头，以及真实的 svg 扩展：**n-index 根指数**
  （node 的 slot、math-mode/math-tree 的写入）、render/mlist 的字体回退与矩阵扩展；
- `tools/check-tex-sync.py --strict`：**0 unexpected / 6 expected**（render、
  mlist、package 头、node/math-mode/math-tree 的 n-index）；
- svg 测试：`test-math-tree` 8/8、`test-latex` OK、`test-latex-star` 4/4、
  `test-latex-symbols` 196/0；`test-latex-compare` 64 卡片、1 个 geometry
  mismatch（比较器输出，非失败）；
- 提交在 svg 仓：`233158e`。

**边界**：仍是 vendored 副本，靠 `check-tex-sync.py` 保同步；expected 从 2 增至 6，
新增的 4 个都是 svg 的真实扩展（package 头 + n-index 三处），不是漂移。
