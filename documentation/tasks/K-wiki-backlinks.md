# K · knowledge 双向链接（forward hyperlink + derived backlinks，P2）

> 状态：**completed**（2026-12-04；B0–B7、B9 基线、B10 收口。B8 生成块与
> 183k 页/持久化是**条件阶段**，明确未开工；纯路径改名仍会断 backlink）。
> 来源：2026-12-04 knowledge 链接对象化讨论。本线是 `eikonal.knowledge` 的后续设计项，
> **不属于** [../roadmap.md](../roadmap.md) 的 A–I 收敛线；A/D 关闭、release 后再开窗口。
> 队列与窗口规则见 [README.md](README.md)；验证口径见 [../no-gates.md](../no-gates.md)
> （不设门禁，检查是探针，不是关卡）。
> 拥有文件（开窗时补，未开窗不要改）：
> `eikonal.knowledge/eikonal.wiki/{model,parse,index,scan,store,ui}.lisp`、
> `eikonal.knowledge/eikonal.wiki/tests/{check-wiki,check-pages,check-backlinks}.lisp`、
> `eikonal.knowledge/eikonal.wiki/{README.md,docs/knowledge-base-roadmap.md}`。
> 若后续需要 scheme 调整，才触及 `eikonal` 的
> `code/gui/clim-esa/base/link.lisp` 与 `documentation/hyperlink-system.md`。

## 1. 一句话

**页面只写正向 hyperlink；反向链接由 `eikonal.wiki` 的派生图维护。**
目标页不存反向链接、不因入链变化而变脏；backlinks 是 O(k) 查询和 UI 视图。

## 2. 现状与证据（2026-12-04）

- 页面对象：导航页已由生成器写成
  `(eikonal.hyperlink:hyperlink "label" "wiki:Page#anchor")`；扫描器能从对象读出
  target/anchor/label/offset。当前原型未提交，888 个导航页的 corpus diff 也暂不提交。
- 现有查询：`wiki-backlinks` 在 `index.lisp` 里每次扫所有页面、重新解析所有 link，
  且按 source 去重；没有 anchor 级反向边，没有 source section，没有 unresolved 状态。
- 现有 anchor：`wiki-anchor` 没有页面内 `start/end`，无法算「链接落在哪个 heading」。
- 现有 index：`wiki-index` 只有 pages/by-id/by-alias，没有 forward/reverse 邻接表。
- 已有 core：`eikonal.hyperlink` 提供对象、渲染、follow；`wiki:` scheme handler
  原型在 `eikonal.wiki/ui.lisp`。这些是复用面，不新增 `wiki-link-object`。
- 工作树里另有并发未提交改动（`eikonal.math`、`page-codec.lisp`、`file-io-write.lisp`
  等），K 线开窗前必须隔离，不能混进同一提交。

## 3. 目标与非目标

### 目标

- A→B 只写一条正向链接；B 能查到 A（以及 A 的 section、链接上下文）。
- 反向边保留**每一次 occurrence**，不按 source 去重成一条。
- 支持页面级与 anchor 级 backlinks。
- 查询从 O(P×L) 降到 O(k)；全量建图 O(P+L)。
- 保存一页只更新一页的边，不重扫全库。
- 目标页源码不变；UI 把 backlink 临时渲染成 hyperlink，复用 `open-link`。
- 缺失目标进入 unresolved/broken，不静默消失；目标出现后能恢复。

### 非目标

- 不自动在目标页写反向 hyperlink；不做「反向边 = 第二份内容真相」。
- 不新增 `wiki-link-object` 或第二个链接页面类；页面对象继续用 `eikonal.hyperlink`。
- 不做「自动互相链接」：A→B 不会自动生成 B→A；需要互链就两边各写一条 forward。
- 不把 backlinks 默认写进 `.eikon` 页面；生成块是后续可选项。
- UI 点击不走 fuzzy；fuzzy 只用于显式诊断/报告。
- 不承诺 183k 页全量常驻；大规模存储/分片归 B9。

## 4. 关键决定

| 编号 | 决定 | 理由 |
| :--- | :--- | :--- |
| K-D1 | 复用 `eikonal.hyperlink:hyperlink`，不新增对象类型 | 已有 HX1 对象、渲染、序列化、follow；页面不依赖 wiki UI 也能读 |
| K-D2 | forward 是 authored truth；backlink 是 derived index | 避免目标页被改脏、避免双写与合并冲突 |
| K-D3 | 图归 `eikonal.wiki` core；`eikonal.wiki.ui` 只做编辑器和展示 | core 不依赖 CLIM；editor core 不依赖 wiki |
| K-D4 | 页面级先落地；anchor 级数据/API 同步做，UI 后做 | 先把图做对，再决定面板粒度 |
| K-D5 | backlinks 按稳定 page id 存，不按路径 | 重命名/移动后边不能断；路径只作 fallback |
| K-D6 | 图是缓存，可丢弃重建；不做唯一存储 | 页面仍是真相，快照只加速 |

## 5. 数据模型

### 5.1 anchor 位置

```lisp
(defstruct wiki-anchor
  id title level kind
  start end)          ; 页面文本中的 offset；page-split/heading 都记录
```

- `start/end` 由 `%walk-form` 和 markdown parser 在 emit heading 时记录。
- `wiki-anchor-at-offset page offset` 返回 `start <= offset` 的最后一个 anchor。
- source anchor = 链接起点之前最近的 anchor（没有就是页面级 `:page`/`body`）。

### 5.2 backlink

```lisp
(defstruct wiki-backlink
  source-page        ; wiki-page
  source-anchor      ; wiki-anchor 或 NIL（页面级）
  target-page        ; wiki-page 或 NIL（unresolved）
  link)              ; 原 wiki-link（target/anchor/label/start/end）
```

- 一次 occurrence 一条；同一页多次链接同一目标保留多条。
- `link` 已有 `start/end`，UI 可据此显示上下文/高亮。
- `target-page` 在解析后填充；unresolved 时保留 raw target。

### 5.3 graph

```lisp
(defstruct wiki-link-graph
  forward          ; source-id -> vector/list of wiki-link
  reverse          ; target-id -> vector/list of wiki-backlink
  reverse-anchor   ; (target-id . target-anchor) -> vector/list of wiki-backlink
  unresolved)      ; raw-target -> vector/list of wiki-link
```

- 边身份：`(source-id source-anchor-start target-id target-anchor link-start)`。
- `forward` 用于「重新索引一页时删除旧边」；`reverse` / `reverse-anchor` 用于查询。
- 同一 source/target 的多个 link 不去重；页面级 UI 可按 source 分组显示 count。
- 自链接：按普通边处理；UI 可选隐藏，默认显示。
- 循环 A→B→C→A：照常建边，不做环检测（查询不会递归）。

### 5.4 index 集成

`wiki-index` 增加 `graph` 槽：

```lisp
(defstruct wiki-index pages by-id by-alias graph)
```

`make-index-from-pages` 在加完所有 page 后一次建图；`wiki-index-add-page` 增量补边。
快照（`store.lisp`）可以带 graph 作为加速，但 `wiki-read-index` 必须能只靠 pages
重建；graph 不可作为唯一数据。

## 6. API

### 建图/更新

```lisp
(make-wiki-link-graph pages)
(wiki-link-graph-reindex-page graph page)
(wiki-link-graph-remove-page graph page-id)
```

### 查询

```lisp
(wiki-outgoing-links index page)
(wiki-backlinks index page)                     ; 页面级，兼容入口
(wiki-backlink-entries index page &key anchor)  ; 新：保留 occurrence
(wiki-backlinks-at index page anchor)           ; anchor 级
(wiki-backlink-count index page &key anchor)
(wiki-unresolved-links index)
```

### 解析

```lisp
(wiki-resolve-reference index target &key fuzzy)
;; => page/status/candidates
;; :ok / :missing / :ambiguous / :fuzzy / :missing-anchor
```

- 建图/UI 点击默认 `:fuzzy nil`；fuzzy 只用于 `wiki-broken-links` 的诊断视图。
- anchor 不存在给 `:missing-anchor`，但 **page 存在** 时仍建页面级 reverse 边；
  anchor 级边只在 anchor 有效时建，或单独标记。
- 目标缺失：边进 `unresolved`；目标页后来出现时，`wiki-link-graph-reindex-page`
  或 rebuild 提升为 reverse 边。

### 上下文

```lisp
(wiki-backlink-snippet backlink &key (radius 80))
```

- 从 source page 的 `wiki-page-text` 截取 `link-start/end` 附近文本。
- 注意：`*wiki-page-text-limit*` 默认 20000；超出 limit 的链接没有 snippet。
  B1 时必须决定：链接超出 limit 时只存 anchor/title，还是按需读源文件补 snippet。
  建议先只存 anchor/title，snippet 可为 NIL；不偷偷截断成错误内容。

## 7. 生命周期

### 全量扫描

`scan-corpus` 已有 pages；`make-index-from-pages` 建 graph：

1. 清空 forward/reverse/unresolved；
2. 遍历 pages，解析每条 link 的 target；
3. target 存在：填 reverse/reverse-anchor；缺失：unresolved；
4. 记录 source-anchor（按 link start 与 anchor start）。

### 保存/编辑一页

`eikonal.wiki.ui` 在保存成功后调用：

```lisp
(wiki-link-graph-reindex-page graph page)
```

步骤：删除 forward[source-id] 的旧边 → 从 reverse/reverse-anchor 删除对应
backlink → 重新解析该页 → 加新边。  
如果保存发生在编辑器事务中，等 `document-save` 成功后再更新；失败不动图。

### 外部改动/删除/新增

- 外部编辑：文件监听（mtime）或下次 `wiki-link-index` 重建；不假设图实时。
- 页面删除：`wiki-link-graph-remove-page`；指向它的边回 unresolved。
- 页面新增：如果 raw target 在 unresolved，补 reverse 边。
- 页面重命名：先更新稳定 id/alias，再 reindex；不能只改路径。

### 稳定身份

路径 slug 作为 page id 只在不移动时稳定。K 线要求：

- 生成页/长期页写 `eikonal-id`；或
- 重命名工具保留旧 id 为 alias，并在 graph 里按 alias 解析；
- 没有稳定 id 时，文档明确「重命名会断 backlink」，不假装支持。

## 8. UI（先面板，后生成块）

### B5 UI 第一批：命令/面板

```text
M-x wiki-show-backlinks
  → 当前页的入链列表
     source title | source anchor | label | snippet
     RET → wiki:source#anchor
```

- 每条 backlink 临时构造 `(eikonal.hyperlink:hyperlink label "wiki:source#anchor")`，
  复用 `open-link` / `wiki:` scheme handler；
- 页面级默认；有 anchor 时可按 anchor 过滤；
- 不修改目标页，不产生 dirty；
- 空列表、unresolved、ambiguous 各有明确消息。

### 第二批：可选 `:backlinks` 生成块

只有在静态展示/LaTeX 导出需要时再做：

```lisp
(block-page :backlinks '() :attributes (:title "Backlinks"))
```

约束：

- 只存声明，children 由 graph 在内存计算；保存只写声明；
- 扫描器必须跳过该 generated block（或整块标 `eikonal-wiki-generated`），
  否则 B 的 backlink 块会成为 B→A 的 forward link，图自我膨胀；
- 生成块里的链接不计入 forward graph，不写回 source page；
- 该块不默认加进所有页面；先作为显式命令/导出选项。

## 9. 任务拆解

### B0 · 冻结与清理（开窗第一步）

- [x] 隔离当前链接原型（generator/scanner/scheme）与并发未提交改动
      （`eikonal.math`、`page-codec.lisp`、`file-io-write.lisp`）：分属不同 commit。
- [x] 决定原型哪些保留：`%link`/对象扫描/scheme registry 保留；888 页 corpus diff
      已在 2026-12-04 批次提交（生成器未再变，B2 后无需再重生成）。
- [x] 测试基线：`eikonal.wiki` 151→211 项、`eikonal.eikon` 17/17、`eikonal make test` 380/0。

### B1 · anchor offset

- [x] `wiki-anchor` 加 `start/end`；`%walk-form`、markdown parser 记录 heading/page split
      的 builder offset。
- [x] `wiki-anchor-at-offset` / `wiki-anchor-before`。
- [x] 测试：heading、连续 heading、page split、无 heading 页面、链接在 heading 前。

### B2 · graph 建图

- [x] `wiki-link-graph` 结构；`wiki-index` 加 graph 槽。
- [x] `make-index-from-pages` 建 forward/reverse/reverse-anchor/unresolved。
- [x] 目标解析用 exact/alias；fuzzy 不建边，由 `wiki-fuzzy-links` 单独报告。
- [x] `wiki-backlinks` 改为 graph 查询；保留旧签名/返回形状（source . link）做兼容。
- [x] 测试：A→B、A→B 三次、A→B→C→A、自链接、重复 link、缺失目标。

### B3 · occurrence 与 anchor 级查询

- [x] `wiki-backlink` 记录 source-anchor 与 occurrence；`wiki-backlink-entries`。
- [x] `wiki-backlinks-at`；`wiki-backlink-count`（页面级/锚点级）。
- [x] 测试：同一 source 多条、不同 anchor、同 anchor 多条、source anchor 归属。

### B4 · unresolved / 状态

- [x] 缺失 target 进 unresolved；目标出现后 `reindex-page` 补边。
- [x] `wiki-unresolved-links`；`wiki-broken-links` = unresolved + missing-anchor，
      fuzzy 单独由 `wiki-fuzzy-links` 报告。
- [x] 测试：先 A→Missing，再加 Missing 页，再 reindex；再删除目标页回 unresolved。
- [x] 明确 `:missing-anchor`：page 存在时仍建页面级 reverse 边，anchor 级边不建；
      `wiki-resolve-reference :anchor` 返回 `:missing-anchor`。

### B5 · 增量与保存钩子

- [x] `wiki-link-graph-reindex-page` 删除旧边、加新边。
- [x] `wiki-link-graph-remove-page`（入边转 unresolved，并从 index 移除）。
- [x] `eikonal.wiki.ui` 注册 `after-save-hook`；`wiki-note-page-saved` 只重扫这一页，
      解析/保存失败不动图。
- [x] 外部改动：`wiki-link-index :force t` / 重新 `scan-corpus` 才看到；
      编辑器保存走 hook。文档已写明。
- [x] 测试：改 A 的链接后 B 的 backlink 增/删；两页连续改；保存失败不更新。

### B6 · UI 命令/面板

- [x] `wiki-show-backlinks`（页面级）打开只读面板；列表字段、空列表、非 corpus 页消息。
- [x] 每条 backlink 临时构造 hyperlink，target `wiki:source#anchor`，复用 `open-link`。
- [x] `wiki-backlink-snippet`：truncated/越界给 NIL，不截出错误片段。
- [x] 测试：`wiki-backlink-summary` 数据结构；UI 命令加载/`backlink-nodes` 探针；
      真实窗口验收另记。

### B7 · 稳定身份/重命名

- [x] 采用 `eikonal-id`（页头显式 id）；graph 按 id 建；alias 仍按 title/path。
- [x] 有 `eikonal-id` 时 rename 后 backlink 仍可查；**路径-only 页面改名会断**，
      这一限制写进 §11 风险，不假装支持。
- [x] 测试：rename + rescan by id；alias 解析；旧路径链接的 broken 状态。

### B8 · 可选生成块/导出（条件阶段）

- [ ] 条件阶段未做（B8）：`:backlinks` 生成块/LaTeX「Referenced by」都不在本轮。
- [ ] 未做（随 B8）。
- [ ] 未做（随 B8）。

### B9 · 规模与快照（条件阶段）

- [x] 888 页 / 3,434 link：scan+index **208ms**；`wiki-backlinks` p50/p95 **0ms**；
      unresolved/broken **396**（证据页 `sources/...` 不在本 checkout，属真实缺失）。
- [ ] 183k 页未做；不承诺（B9 条件阶段）。
- [ ] graph 快照未做；当前 `wiki-read-index` 只读 pages，graph 在 `make-index-from-pages` 重建。

### B10 · 验证与文档

- [x] `eikonal.knowledge` 的 wiki 套件 **211/0**；新增 `tests/check-backlinks.lisp`
      （B1–B7/parser）。
- [x] `check-doc-links.py` 通过；README/roadmap/K 结果更新链接对象与 backlinks 口径。
- [x] 结果写 §12；B8/183k/graph 快照写成未做。

## 10. 验收矩阵

| 场景 | 期望 |
| :--- | :--- |
| A→B | B 的 backlinks 有 A；A 的 source 页未被写反向链接 |
| A 在同一 anchor 下链接 B 三次 | B 保留三条 occurrence，页面级显示 count=3 |
| A→B、B→A | 两边各一条 reverse；无重复边 |
| A→B#p-3 | B 页面级能看到；B#p-3 锚点级能看到 |
| A→B 后删除 B | 变 unresolved/broken；不静默消失；恢复 B 后可回来 |
| B 改名/移动 | 按稳定 id/alias 仍能查；路径-only 时明确失败 |
| 生成 backlinks 块 | 扫描器不把它算成 forward；backlink 数量不增长 |
| 1,296 页 / 3,434 link | 建图一次；`wiki-backlinks` 不触发全库重扫 |
| 保存 A 失败 | 图保持旧状态，不出现半更新 |

## 11. 风险与待定

- **路径 id 不稳定**：当前 page id 由路径 slug 生成；重命名会断 backlink。
  需要 `eikonal-id` 或重命名 alias 策略，不能只写「按 id 存」就假设稳定。
- **文本截断**：`*wiki-page-text-limit*` 20000；超出 limit 的链接有 start/end
  但无完整 snippet。B1 要明确取舍，不能截出错误上下文。
- **生成块反馈**：`:backlinks` 块的链接必须排除在 forward graph 之外；
  否则图会自我膨胀。
- **外部改动**：没有文件监听时图会旧；要写清「保存后更新、外部改动需 reindex」。
- **并发窗口**：`eikonal.math`/page codec 正在改；K 开窗前必须隔离。
- **fuzzy**：图/点击默认 exact；fuzzy 只做报告；否则「0 broken」仍不可信。
- **性能目标未定**：1.3k 页现在足够；183k 页需要 B9 再定，不预先承诺。

## 12. 结果（2026-12-04，B0–B7/B9/B10）

**B0 原型（先前提交 `1cae03a`）**：

- `eikonal` 核心：`register-link-scheme` / `unregister-link-scheme` /
  `link-scheme-handler`，`OPEN-LINK` 在通用外部打开器前按 scheme 分派；
  `eikonal.editor.api` 导出。
- `eikonal.wiki/ui.lisp`：注册 `wiki:` scheme（exact id/alias，缺失/歧义给消息）。
- `eikonal.wiki/pages.lisp`：导航页写 `eikonal.hyperlink` 对象，不再写 `[[...]]` 文本；
  `parse.lisp` 从对象抽 link（label 留纯文字，URL 不进正文）；corpus 897 文件重生成。

**B1 anchor offset**：`wiki-anchor` 加 `start/end`；`.eikon` heading 与 Markdown
heading/page-split 记录 builder offset；`wiki-anchor-at-offset` /
`wiki-anchor-before`。链接的 source anchor 由 `link start` 反查。

**B2 graph**：新增 `wiki-link-graph`（forward/reverse/reverse-anchor/unresolved），
`wiki-index` 加 `graph` 槽；`make-index-from-pages` 一次建图，`wiki-index-add-page`
在图存在时增量。目标解析 exact/alias；fuzzy **不建边**。`wiki-backlinks` 改为 graph
查询并保留 `(source . link)` 形状。

**B3 occurrence**：`wiki-backlink` 记录 `source-page/source-anchor/target-page/
target-anchor/link`；`wiki-backlink-entries` 保留每次 occurrence，
`wiki-backlinks-at`/`wiki-backlink-count` 支持 anchor 级；`wiki-backlink-snippet`
在 `*wiki-page-text-limit*` 截断或越界时返回 NIL。同一页链接 B 三次 = 3 条，
`wiki-backlinks` 仍按 source 去重给 1 条。

**B4 unresolved/状态**：`wiki-unresolved-links`、`wiki-resolve-reference`
（`:ok/:ambiguous/:fuzzy/:missing/:missing-anchor`）、`wiki-fuzzy-links`；
`wiki-broken-links` = unresolved + missing-anchor。页面存在但 anchor 缺失时保留
页面级 reverse 边，anchor 级边不建。目标页新增后 `reindex-page` 把 unresolved
提升为 reverse；删除目标页则反向转回 unresolved。

**B5 增量/保存**：`wiki-link-graph-reindex-page`（删旧边/加新边）、
`wiki-link-graph-remove-page`（入边转 unresolved + 从 index 移除）、
`wiki-index-replace-page`（保留入边、只重索引这一页）；
`eikonal.wiki.ui` 注册 `after-save-hook`，保存成功后 `wiki-note-page-saved`
重扫这一页，失败不更新。外部改动仍需 `wiki-link-index :force t` 或重扫。

**B6 UI**：M-x `wiki-show-backlinks` 打开只读 backlinks 面板；每条临时
hyperlink 指向 `wiki:source#anchor`，复用 `open-link`；空列表/非 corpus 页有
消息；`wiki-backlink-summary` 是 headless 数据行。

**B7 稳定身份**：页头 `eikonal-id` 优先作为 page id；rename 后按 id 仍能查
backlink。路径-only 页面改名会断（alias 只覆盖 title/filename），已写进 §11。

**Parser 修复（B4 前置）**：`[[wiki:Page]]` 只产一条 link；bracket label 里的
`wiki:` 不再抽成第二条；URI end 不再包含尾随标点；同页 `[[#intro]]` 以空 target
落到 source page；Markdown ``` / ~~~ 围栏里的 heading/link 不计图。

**B9 规模（本 checkout 实测）**：

- 888 页 / 3,434 link；`scan-corpus` + 建图 **208ms**；
- `wiki-backlinks` 200 页采样 p50/p95 **0ms**（graph 查询，不再全库重扫）；
- unresolved/broken **396**：都是 `sources/...` 证据页不在本 checkout 的真实缺失
  （`books/...` 卡片指向未随库提供的 OCR 源），不是解析误报；旧「0 broken」是
  fuzzy + 不看 anchor 的统计口径，现在拆开了。

**测试**：`eikonal.wiki` **211/0**（新增 `tests/check-backlinks.lisp`：anchor
offset、A→B 三次、anchor 级、missing-anchor、unresolved→恢复→删除、增量
reindex、保存 hook、显式 id rename、parser 边界）；`eikonal.knowledge` 的 `make test`
（wiki+rag）、`eikonal make test` 380/0、`eikonal.eikon` 17/17 全绿。

**未做（不冒充完成）**：

- B8 生成块/LaTeX「Referenced by」（条件阶段）；
- 183k 页持久化/分片与 `store.lisp` graph 快照（B9 条件阶段）；
- 真实窗口里逐条点 backlink 的人眼验收（UI 命令只做了加载/数据探针）；
- 无 `eikonal-id` 的纯路径改名仍会断 backlink。
