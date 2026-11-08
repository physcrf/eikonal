# W2 — Cut 1d：树 surface 的 IME / 搜索回归

> 状态：completed（2026-11-06）；2026-11-08 归档。出口判据见 §3，结果见 §4。
> 上位：[refoundation-roadmap.md](../refoundation-roadmap.md) Cut 1d、
> [roadmap.md](../roadmap.md) 不变量 3；
> 缺口：[status.md](../status.md) §3.1（树文档 IME 未单独测；主编辑区残余）。

## 0. 一句话

Cut 1 的 1a/1b/1c 已随 UD1 收口；1d 的**结构**部分（line view = 同一块 surface 换
只读 session）在 T8b-2a 就已落地。这一窗只补 1d 的**出口判据**：树文档上的 IME 提交、
搜索映射、分窗/回 line view 必须全绿，并把「树文档还有第二条编辑路径」的错觉清掉。

## 1. 开工前的核对（2026-11-06）

| 事实 | 依据 |
| --- | --- |
| 主编辑区 line view = 同一块 surface 换只读 session | `code/gui/clim-esa/main-surface.lisp` 的 `RETURN-MAIN-DOCUMENT-SURFACE`；`check-main-surface` 断言命令表是只读表 |
| 树文档编辑只走 tree session | `check-markdown-surface`、`check-tree-editing`、`check-block-edit-fuzz` |
| 树文档 IME 没有单测 | `check-ime` 全文只有扁平 surface；UD1 §10.4 |
| 树文档搜索命中不对 | `isearch-document-position` 只按顶层节点折位置，块内命中落到别的顶层节点或 `#(块)` 偏移 |

`document-surface-*` 的光标绘制已经走路径（`LAYOUT-PATH-CARET`），所以这两处仍是扁平
假设的函数就是 1d 剩下的真实缺口，不是补测。

## 2. 改动

- `dev/audits/check-document-surface.lisp`：新增树文档 IME 一节（preedit 不进 document、
  提交走 tree session、段落/代码块/表格单元格只重写被碰 span、撤销逐字节回原文、
  line view 只读 session 丢弃提交）；新增树文档搜索一节（偏移 ↔ 路径位置、块内命中）。
- `code/gui/clim-esa/document-surface-motion.lisp`：
  - `DOCUMENT-SURFACE-FLAT-POSITION` 按路径累加同块里排在前面的兄弟；表格第二行第一格
    不再被当成块起点。
  - `DOCUMENT-SURFACE-POSITION-FROM-FLAT` 改按路径递归走块，与上一条互为逆运算；
    `ISEARCH-DOCUMENT-POSITION` 已并入它（`ISEARCH.LISP` 不再自己走一遍顶层节点，
    文件也因此没顶破 `file-size-allowlist` 的 813 行上限）。
- `code/gui/clim-esa/isearch.lisp`：`ISEARCH-DOCUMENT-SURFACE` 的起点改用
  `DOCUMENT-SURFACE-FLAT-POSITION`，不再把节点下标当行号。

## 3. 出口判据

- IME 提交进 tree session，只重写被碰的块/单元格，可撤销回原文；
- line view（只读 session）丢掉提交，正文不变；
- 搜索偏移 ↔ 路径位置往返一致（段落 / 代码块 / 表格单元格）；
- 相关审计全绿：`document-surface`、`main-surface`、`word-motion`、`tree-editing`、
  `block-edit-fuzz`、`markdown-surface`、`document-paths`。

## 4. 结果

- 改动：`dev/audits/check-document-surface.lisp`（+17 项：树文档 IME 12、搜索 5）、
  `dev/audits/check-main-surface.lisp`（搜索映射改用合并后的函数）、
  `code/gui/clim-esa/isearch.lisp`、`code/gui/clim-esa/document-surface-motion.lisp`；
  文档：`status.md` / `roadmap.md` / `tasks/README.md` / `CHANGELOG.md` 与本文件。
- 跑过的命令：

  ```sh
  ./dev/check-all.sh --only 'document-surface,main-surface,word-motion,tree-editing,block-edit-fuzz,markdown-surface,document-paths,isearch'
  ./dev/check-all.sh --full
  ```

- 数字：`check-document-surface` 108 → **125**；`main-surface` 93、`word-motion` 101、
  `tree-editing` 29、`block-edit-fuzz` 109、`markdown-surface` 22、`document-paths` 44、
  `isearch` 21 全绿；全量 `--full` 124 个审计 **CHECK-ALL-OK**（12m32s）。
- 遗留：真实窗口的 IME 手工回归仍在人这边（离屏审计只覆盖合成事件）；表格/块内的
  C-a/C-e 视觉行边界仍走 layout（本次只修了“偏移 → 路径位置”和起点，没有改视觉行）。

## 5. 归档

已归档（2026-11-08）：本文件在 `documentation/archive/`，索引见 [README.md](README.md)。
