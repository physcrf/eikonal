# A · 页面格式与真实语料（P0）

> 状态：**design**（2026-12-03；未开工）。
> 来源：[../roadmap.md](../roadmap.md)「收敛路线图：一步到位（2026-12）」§A。
> 本文是该线的现状、任务与出口；路线图只保留验收场景、原则、波次与依赖。
> 队列与窗口规则见 [README.md](README.md)；验证口径见 [../no-gates.md](../no-gates.md)
> （不设门禁，检查是探针，不是关卡）。
> 拥有文件：尚未拆窗口，开工时补。

## 1. 现状与证据

2026-12-03 13:26–13:35，六个仓把 `.eikon` 页面改成只认短名；
`eikonal.knowledge` 仍有 **888 个页面、2,245 处 `make-block-page`**，生成器
[`pages.lisp`](../../../eikonal.knowledge/eikonal.wiki/pages.lisp)、`convert.lisp`、
`rag-bridge.lisp` 仍写旧名；10 个别名 docstring 说「两个名字都登记」，与代码矛盾。
wiki 自己的 reader 还能读旧名，编辑器 page reader 不认，问题会被掩盖。

## 2. 目标

页面方言只剩一种；旧页面不再静默变 placeholder。

## 3. 任务

- [ ] A1 决策：迁移 vs 临时别名。建议**迁移** corpus + generator，同时保留一个
      release 的 `make-…` 兼容别名，读入时发一次「已退役，请迁移」warning。
- [ ] A2 写 dry-run 迁移脚本，先备份；替换
      `make-block-page` / `make-hyperlink` / `make-math-formula` / `make-image` /
      `make-drawing` / `make-embedded-document` / `make-citation` / `make-tex-block` /
      `make-latex-document` / `make-pdf-image`。
- [ ] A3 更新生成器、wiki 测试、`dev/bench`、`dev/probes`，否则下次生成又回旧方言。
- [ ] A4 修 10 个别名 docstring：`make-…` 仍是 Lisp 构造器，但不再是页面操作符。
- [ ] A5 加 `tools/check-page-dialect.py`（探针，不阻断）：扫所有同级仓的
      `.eikon`、生成器、测试，报告旧构造器。
- [ ] A6 真实使用验证：编辑器随机打开 20 个 knowledge 页面，确认无 placeholder；
      同时用 wiki reader 读一遍。
- [ ] A7 CHANGELOG / MIGRATION 记录：页面只认短名、迁移命令、回滚方式。
- [ ] A8 如保留兼容别名：一个 release 后删除，并在文档标「退役中」。

## 4. 完成判据

编辑器打开 knowledge 页面无 placeholder；`grep` 旧名只剩退役标记与
迁移脚本；10 个 docstring 与代码一致。
