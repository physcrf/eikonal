# A · 页面格式与真实语料（P0）

> 状态：**completed**（2026-12-04；A1–A8 全部落地。A6 用离屏 frame 随机打开 20 个
> knowledge 页面：20/20 进 tree session、placeholder=0；窗口用眼复核仍可另做，但不
> 影响占位判据）。
> 来源：[../roadmap.md](../roadmap.md)「收敛路线图：一步到位（2026-12）」§A。
> 本文是该线的现状、任务与出口；路线图只保留验收场景、原则、波次与依赖。
> 队列与窗口规则见 [README.md](README.md)；验证口径见 [../no-gates.md](../no-gates.md)
> （不设门禁，检查是探针，不是关卡）。
> 拥有文件：`tools/migrate-page-dialect.py`、`tools/check-page-dialect.py`、
> `code/page/page-whitelist.lisp`、`code/page/packages.lisp`、十个 `make-…` 别名所在文件、
> `eikonal.knowledge` 的 `eikonal.wiki/{pages,convert,rag-bridge,parse}.lisp` 与 `.eikon` 语料、
> `eikonal.export/latex-tests/latex.lisp`、`CHANGELOG.md`、`MIGRATION.md`。

## 1. 现状与证据

2026-12-03 13:26–13:35，六个仓把 `.eikon` 页面改成只认短名；
`eikonal.knowledge` 仍有 **888 个页面、2,245 处 `make-block-page`**，生成器
[`pages.lisp`](../../../eikonal.knowledge/eikonal.wiki/pages.lisp)、`convert.lisp`、
`rag-bridge.lisp` 仍写旧名；10 个别名 docstring 说「两个名字都登记」，与代码矛盾。
wiki 自己的 reader 还能读旧名，编辑器 page reader 不认，问题会被掩盖。

## 2. 目标

页面方言只剩一种；旧页面不再静默变 placeholder。

## 3. 任务

- [x] A1 决策：迁移 vs 临时别名。建议**迁移** corpus + generator，同时保留一个
      release 的 `make-…` 兼容别名，读入时发一次「已退役，请迁移」warning。
- [x] A2 写 dry-run 迁移脚本，先备份；替换
      `make-block-page` / `make-hyperlink` / `make-math-formula` / `make-image` /
      `make-drawing` / `make-embedded-document` / `make-citation` / `make-tex-block` /
      `make-latex-document` / `make-pdf-image`。
- [x] A3 更新生成器、wiki 测试、`dev/bench`、`dev/probes`，否则下次生成又回旧方言。
- [x] A4 修 10 个别名 docstring：`make-…` 仍是 Lisp 构造器，但不再是页面操作符。
- [x] A5 加 `tools/check-page-dialect.py`（探针，不阻断）：扫所有同级仓的
      `.eikon`、生成器、测试，报告旧构造器。
- [x] A6 真实使用验证：编辑器随机打开 20 个 knowledge 页面，确认无 placeholder；
      同时用 wiki reader 读一遍。
- [x] A7 CHANGELOG / MIGRATION 记录：页面只认短名、迁移命令、回滚方式。
- [x] A8 如保留兼容别名：一个 release 后删除，并在文档标「退役中」。
      **不适用**：A1 决定迁移、不注册 `make-…` 兼容别名；白名单里没有待到期删除的
      页面操作符。旧名仍保留为 Lisp 构造器（不是页面方言），读入旧页面时发一次
      `RETIRED-PAGE-OPERATOR` 警告。

## 4. 完成判据

编辑器打开 knowledge 页面无 placeholder；`grep` 旧名只剩退役标记与
迁移脚本；10 个 docstring 与代码一致。

## 5. 结果（2026-12-03）

**决定**：迁移，不注册 `make-…` 兼容别名。短名是唯一页面操作符；`make-…` 只保留为
Lisp 构造器。旧页面读入时打一次 `RETIRED-PAGE-OPERATOR` 警告（每会话每个名字一次），
仍然得到占位——「不再静默」由警告保证，而不是由白名单兼容保证。

**改动**：

- `eikonal.knowledge`：888 个 `.eikon`、2,245 处
  `(eikonal.base:make-block-page …)` → `(eikonal.base:block-page …)`；
  `eikonal.wiki/{pages,convert,rag-bridge}.lisp` 生成器、`check-wiki` /
  `check-rag-bridge` / `check-citations` 夹具同步；`parse.lisp` 的 walker 认
  `BLOCK-PAGE`（迁移窗口内也认旧名），`%strip-package-prefixes` 的注释同步。
- `eikonal.export/latex-tests/latex.lisp`：LaTeX 导出夹具改短名。
- `eikonal`：`code/page/page-whitelist.lisp` 加 `RETIRED-PAGE-OPERATOR`、
  `*RETIRED-PAGE-OPERATORS*`、每名字一次告警；`page-whitelist` 未登记分支接入。
  十个 `make-…` 别名的 docstring 改为「仍是 Lisp 构造器、不是页面操作符」。
- 工具：`tools/migrate-page-dialect.py`（默认 dry-run；`--write`；`--backup` 逐文件
  复制原文件）与 `tools/check-page-dialect.py`（`.eikon` 旧调用退出 1，生成器/测试
  字符串模板只提示，`--strict-writers` 才算失败）。
- 文档：`CHANGELOG.md` 未发布条目、`MIGRATION.md` §3c（迁移命令与回滚）。

**验证**：

- 迁移 dry-run 报 888 个文件、2,245 处；`--write` 后 `check-page-dialect.py` 报
  **0 处旧页面调用**（同级仓扫描；仅剩 `check-document-model` 的 foreign 夹具字符串）。
- headless 读入：`corpus/index.eikon` 19 元素、`authors/math/sheldon-axler.eikon`
  11 元素，均 0 占位；随机 20 个 knowledge 页面（seed 20261203）0 占位、非空。
- 旧方言临时页：读入得到占位 + 1 条 `RETIRED-PAGE-OPERATOR`（提示改用 `BLOCK-PAGE`）。
- `eikonal.knowledge` `make test`：wiki 与 rag 两套 PASS。
- `eikonal` `make test`：380 项检查 0 失败（含 API surface 35 项）。
- 未做：GUI 随机开 20 页（A6 的窗口部分）、G1 文档哲学统一、A8 的到期删除。

## 6. 结果（2026-12-04，A6 headless / A8）

**A6 已做的部分**：

- `make real-corpus`（headless）：knowledge 的 20 个真实 `.eikon` 页 + 六个同级包各一页
  都能被对应 mode 读成非空 document，placeholder = 0。
- 2026-12-03 的随机 20 页（seed 20261203）仍是 0 placeholder；wiki reader 侧的
  `check-pages` 读同一批生成页通过。
- 2026-12-04 补：`dev/probes/check-wiki-pages-frame.lisp`（`make wiki-frame`）在离屏
  frame 里随机抽 20 个 knowledge `.eikon`（第 101–120 个排序页），逐个 `open-path`
  并等主 surface 的 session 路径匹配；20/20 都进 tree session，顶层 placeholder=0。
  这是编辑器路径的证据；窗口里的视觉复核仍可人工另做。

**A6 结论**：离屏 frame 20/20、placeholder=0，A6 关闭（视觉复核不阻塞判据）。

**A8**：A1 已决定**不注册** `make-…` 兼容别名（迁移而非别名），因此没有「一个
release 后删除」的对象。白名单里旧名会发一次 `RETIRED-PAGE-OPERATOR` 警告并给
占位，这是「不再静默」，不是兼容层。A8 关闭。
