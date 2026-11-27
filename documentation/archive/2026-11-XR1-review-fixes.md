# XR1 审查修复（2026-11-27）

> 状态：**completed**（2026-11-27 审查、修复、测试并归档）。
> 对象：已归档的 [XR1 文档对象与文献引用](2026-11-XR1-document-references.md)
> 在 2026-11-26/27 落地后的第一轮代码审查与修复。
> 范围：`eikonal`、`eikonal.eikon`、`eikonal.ebib`、`eikonal.math` 四个仓。
> 本文只记录审查发现、修复、证据与边界；能力事实以 [../status.md](../status.md)
> 为准，设计以 XR1 归档文与现行 [../eikon-mode.md](../eikon-mode.md) 为准。

## 0. 一句话

XR1 的架构方向（identity + 文档图、编号派生、label 只是句柄）保留；修掉的是
**identity 命名空间、include 编号、生成块时序、numeric 显示、导出可编译性**这五类
会让真实书稿指错对象或产不出 PDF 的实现问题。

## 1. 审查发现（P0/P1）

| # | 发现 | 影响 |
| :--- | :--- | :--- |
| P0-1 | 公式 `formula-identity` 与弱表对象 identity 各用一套从 1 开始的计数器 | 标题与公式都可能是 identity 1，`by-identity` 覆盖后引用标题显示成公式 |
| P0-2 | `document-numbering` 只遍历顶层节点，不进已加载 `:include` | 30 章书 TOC 全部“第 1 章”；include 内标题引用没有号 |
| P0-3 | 公式编号用 `typeset-display-object-p` 判定 | figure 也是 display 对象，吃掉公式号并把后续公式整体后移 |
| P1-1 | 页面 bibliography 在生成块/relink 之后才加载，索引缓存键不含 database | 打开书后引用索引停在 `:no-database`，书目块退化成 `key key` |
| P1-2 | `eikon-citation-title` 在 `eikonal.eikon` 包找 `ENTRY-TITLE` | 永远 NIL，书目/导出只有 key，没有标题 |
| P1-3 | numeric citation 的 body 已带 `[]`，外层又套 `()`；缺 key 也编号；切 style 不清缓存 | 显示 `([1])`、缺 key 得号、numeric→author-year 残留 `[1]` |
| P1-4 | 导出只加载 hyperref/graphicx，display 公式写 `equation*`/`\tag` | 含公式的 PDF 直接编译失败；中文引用在 pdflatex 下也失败 |
| P1-5 | book 代码块声明 `:scope :document`，但换章 `clrhash` 所有计数器 | 每章代码都从“代码 1”重新开始 |
| P1-6 | citation 用 `\hyperref[bib:key]`，书目只有 `\hypertarget` | PDF 链接 undefined |
| P2 | label 只物化 formula；insert-reference 只列有 label 的目标；生成块/图表目录没有导出分支；外置章丢标题 label；图/表号交给 LaTeX 计数器；`::` 访问内部 accessor；caption 查找线性扫 | 未命名 figure/块存盘报错、导出丢目录/重复 bibliography、PDF 号漂移 |

完整审查输出（含命令与探针）见当轮对话；本文只留可复核的结论与提交。

## 2. 修复与提交

### `eikonal.math` — `02a3c2a`

- `next-formula-identity` 改为调用
  `eikonal.document:next-document-object-identity`，和标题/图/块共享一个 id 空间。
- 新增 `typeset-numbered-equation-p` 的 formula 方法：只有 `:display` 公式消耗公式号。

### `eikonal` — `217f3fbb`、`eeb2ea1a`

- `%numbering-from-nodes` 穿过 `:include` 块遍历子页顶层；普通块仍不递归，块内公式
  不消耗公式号。
- 公式编号改用 `typeset-numbered-equation-p`，figure 保持 display 但不进公式表。
- 导出 `typeset-context-document` / `typeset-context-numbering`，去掉 eikon 侧新的
  `::` 访问。
- 新增 `typeset-document-prepare`：layout 算缓存键之前给生成块一次刷新机会，默认空操作。
- 审计更新：object identity 加跨类型 id 不碰撞回归；citation/export/PDF 审计跟着
  新投影断言；PDF 审计加 display 公式 + 中文引用。

### `eikonal.eikon` — `341ea0f`、`8b5bfc9`、`3c72a16`

- identity/索引：缓存键加 database 与 style 对象；node→entry 哈希表；citation
  缺 key 不编号；`reference-sites` 落点。
- 加载顺序：bibliography 先于生成块与 relink；`M-x eikon-load-bibliography` 清缓存、
  relink、重算生成块。
- 引用/标签：figure 与块目标也能物化 label；同一目标的所有引用共享 label；
  insert-reference 可选所有索引目标；块 rename 的 undo 恢复引用 identity/label。
- 生成块：内容为空也替换（不再留旧行）；`typeset-document-prepare` 里只在文本
  变化时重算，避免无谓 revision。
- citation：`ENTRY-TITLE` 到 `EBIB` 包查并传页级 database；numeric 不再套圆括号；
  缺 key 保留 `[key?]`；provider 返回 NIL 时清缓存；切 style 清 citation 缓存。
- 导出：`amsmath` + `caption` + XeLaTeX/ctex；`\caption*` 字面号；citation 用
  `\hyperlink`；外置章 `\chapter` 带 label；生成块（bibliography / 图目录 / 表目录 /
  label-index）从索引投影；label ASCII 化。

### `eikonal.ebib` — `ff46271`

- citation 对象增加 `%display-numeric-p`；numeric 显示走独立分支；切 style 可清
  display body。
- `citation-edit` 修正 `:pre-p`/`:post-p`/`:form-p` 未知关键字与 handler-case 错位。
- 插入/编辑 citation 后通过运行时符号刷新 eikon 的生成块；page 层仍不静态依赖
  eikonal。

## 3. 验证

- `make check`：quick 3/3，`CHECK-ALL-OK`。
- `make audit-weekly`：full 8/8，`CHECK-ALL-OK`。
- `eikonal.eikon make test`：9 脚本全绿（book 54、figure 20、reference 23、format 39、
  include 48、mode 95、page-package 16、style 26、surface 28）。
- `eikonal.ebib`：core 65、page 40、ui 23。
- `eikonal.math make test`：665/665 checks（39 脚本）。
- XR1 审计：object identity 24、document numbering 16、reference index 26、
  citation reference 18、bibliography 8、export refs 11、PDF 5。
- 端到端：公式 + 中文引用的 PDF 11258 字节；figure PDF 8240 字节；citation
  bibliography PDF 无 undefined reference；layout 探针在编辑 citation 后把书目块从
  Knuth 更新到 Lamport，内容不变时 revision 不推进。

## 4. 已知边界（本轮未改）

- `M-x eikon-goto-bibliography-entry` 仍跳到 `:bibliography` 块首，不定位到具体条目；
  条目内没有稳定 key 文本可匹配。
- `insert-reference` 覆盖引用索引里的目标（公式/图/表/代码/节/include/块）；裸图片、
  link、PDF、嵌入文档等“无编号行内对象”仍不建索引条目，不能用该命令选。
- XR1 的跨仓审计仍未加入日常 8 条门禁（按 2026-11-23 的收缩策略）；回归已进
  `eikonal.eikon` 包测试与 `dev/audits` 手动审计。
- `make packages` 在 `eikonal.pdf/tests/check-pdf.lisp` 上因既有的
  `EIKONAL.BASE:READ-ONLY-MODE` unbound 失败，与 XR1 改动无关；改动涉及的包已分别跑绿。

## 5. 相关

- [XR1 归档文](2026-11-XR1-document-references.md)
- [../status.md](../status.md) §2 的 XR1 行
- [../eikon-mode.md](../eikon-mode.md) §12
- [../typesetting.md](../typesetting.md) §16
- [../../CHANGELOG.md](../../CHANGELOG.md) 未发布条目
