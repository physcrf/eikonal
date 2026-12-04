# N · knowledge 根基加固与可复现性（P0/P1）

> 状态：**completed**（2026-12-04；N0–N6、N8 落地；N7 记录 888 页导航层与
> 1,296 页含 sources 的基线，183k 条件项未做，见 §9）。
> 来源：2026-12-04 对 `eikonal.knowledge` 的根基评估。本文只写现状、决定、
> 任务与判据；不复制 wiki/rag 的 API 细节。
> 队列与窗口规则见 [README.md](README.md)；验证口径见 [../no-gates.md](../no-gates.md)
> （不设门禁，检查是探针，不是关卡）。
> 拥有文件（开窗时补）：
> `eikonal.knowledge/eikonal.wiki/{model,parse,index,scan,store,ui,tests,tools,Makefile,README.md,docs/knowledge-base-roadmap.md}`、
> `eikonal.knowledge/eikonal.rag/{store.lisp,README.md}`、
> `eikonal.knowledge/README.md`；
> 若动 UI/API 边界，才触及 `eikonal/code/api/editor/packages.lisp`、
> `eikonal/code/gui/clim-esa/base/packages.lisp`、`eikonal/documentation/tasks/N-…`。
> **不要**碰 `eikonal.math`、page codec 等并发改动。

## 1. 一句话

**导航/图/反链这一层已经可用；本线只补“全量证据层可复现、检索开箱可查、长期身份
稳定、跨仓边界干净”四件事。** 不开 note 模块，不预先承诺 183k 页。

## 2. 现状与证据（2026-12-04）

**已经扎实的**：

- wiki/rag 两个 headless 核心（UIOP-only）+ 可选 `eikonal.wiki/ui`；页面是真相，
  link graph 是派生缓存，可随时从 pages 重建。
- K 线已落地：anchor `start/end`、forward/reverse/reverse-anchor/unresolved、
  每 occurrence 一条 backlink、missing-anchor、reindex/save hook。
- 当前 checkout：**888 页 / 3,434 link occurrences**；scan+建图 **208ms**，
  `wiki-backlinks` p95 **0ms**；`wiki` 套件 **216/0**，`rag` **39/0**。
- 快照、图重建、`clean-wiki` 不碰手写 notes；`eikonal-id` 是稳定身份入口。
- 2026-12-04 修过快照丢 `anchor start/end` 与 `text-truncated-p` 的 bug
  （`eikonal.knowledge` `e94a5f0`），并加了往返断言。

**还不够夯实的**（本线要处理）：

1. **证据层不在本仓**：`eikonal.wiki/corpus/sources/` 约 500MB、gitignored；
   当前 checkout 只有 888 页导航，没有 408 本证据页。导航页指向 `sources/...`
   的 **396 条链接因此是真实 unresolved**，不是解析 bug。`make test` 的 OCR
   夹具是 mock，不覆盖真实 OCR 语料。
2. **RAG 索引不在库**：`corpus/rag-index.sexp` 当前不存在；`M-x rag-ask-page`
   会提示先跑 `rag-index` 目标。roadmap 里的 **11,634 chunks / 18MB**（小索引）与
   408 本全量（约 41 万 chunks）在当前 checkout 不可复现。
3. **身份仍以路径为主**：有 `eikonal-id` 时 rename 不断；没有 id 的页面改名会断
   backlink；slug 冲突静默加 `-2`，没有 warning/redirect 表。
4. **anchor 文档/实现不一致**：`wiki-anchor` 文档说 kind 有 `:explicit`，但解析器
   只产 heading 与 page-split anchor；非 heading 对象上的 `:id` 不进 anchor 表。
5. **UI/API 边界渗透**：`eikonal.wiki/ui.lisp` 直接用
   `eikonal.base:tree-document-path`（`editor.api` 其实已导出）与
   `eikonal.base:after-save-hook`（未公开）；没有真实 frame 的 UI 测试。
6. **缓存/外部改动**：索引失效靠 corpus 目录 mtime + 编辑器保存 hook；外部编辑
   要 `wiki-link-index :force t` 或重扫。没有文件监听，文档有写但无自动化。
7. **规模只证明了 888 页**：183k 页、持久化 edge table、分片、graph 快照都没做；
   当前是内存 hash table，快照带整页文本。
8. **真实语料无自动化回归**：888 页 corpus 只靠手工探针跑过；生成器/解析器改动
   后没有常驻的“页数/link 数/关键反链”检查。

## 3. 目标与非目标

### 目标

- 说清“knowledge 完成”指哪一层：导航层 / 证据层 / 全量检索层，各有可复现判据。
- 888 页导航层有常驻真实语料 smoke；396 unresolved 有基线，不静默漂移。
- 证据层要么可复现（manifest/checksum/本地生成命令），要么明确“外部依赖”，
  不再用 mock 绿掩盖。
- `rag-ask-page` 在索引缺失/范围不对时给明确前置消息；索引范围（导航 vs sources）
  有文档和数字。
- 长期页面：无 `eikonal-id` 的 rename 有 redirect/alias 或明确 warning；
  slug 冲突有报告。
- UI 只走 `editor.api`/`eikonal.api` 公共面；`wiki-show-backlinks` 有离屏 frame 探针。
- 外部改动有手动 reindex 命令 + 明确文档；不假装实时。

### 非目标

- 不在本线新开 note 模块：个人笔记用 `corpus/notes/` 的普通页面 + 模板 +
  链接/反链（见 2026-12-04 的笔记工作流讨论）。
- 不重写 parser 为完整 Markdown/`.eikon` 解析器；保持 tolerant scanner。
- 不承诺 183k 页常驻/秒开；B9 条件阶段仍归 K 线。
- 不做生成式 backlinks 块（K B8）；不做向量模型上线（外部 GPU 栈）。
- 不引入门禁/CI；检查仍是探针。

## 4. 关键决定（开窗第一步）

| 编号 | 决定 | 理由 |
| :--- | :--- | :--- |
| N-D1 | 证据层默认**外部生成 + 显式检查**；仓库提交一个小样本 fixture，不提交 500MB | 既让 `make test` 接触真实形状，又不把 500MB 塞进 git |
| N-D2 | RAG 索引是缓存；`rag-ask-page` 缺索引/范围不符时**明确报错**，不静默空结果 | 现在缺 `corpus/rag-index.sexp`，用户只看到“索引不存在” |
| N-D3 | 长期页必须写 `eikonal-id`；rename 工具保留旧路径 alias/redirect，冲突要 warning | 路径-only rename 会断 backlink，不能再默认 |
| N-D4 | `:explicit` anchor 二选一：补非 heading `:id` 索引，或改文档删掉该 kind | 文档说支持、实际没有，是“说真话”问题 |
| N-D5 | `eikonal.wiki/ui` 只用 `editor.api`/`eikonal.api`；需要的新入口先补公共面 | 现在直接摸 `eikonal.base` 内部，编辑器一改就断 |
| N-D6 | 183k/edge table/分片只在有真实规模需求时开；当前基线 888/1,296 | 不预先承诺；(K B9 已记录) |

## 5. 任务拆解

### N0 · 决策与基线（P0）

- [x] 定 N-D1：小样本 source pages 放哪、manifest 格式（path/sha256/page count）。
- [x] 定“完成”口径：导航层（888）/证据层（1,296）/全量检索（408 本）分别要什么。
- [x] 记录当前基线：888 页、3,434 link、396 unresolved、scan 208ms、
      `wiki` 216/0、`rag` 39/0；写进本文件 §7。
- [x] 不碰 `eikonal.math`/page codec；开窗前先确认工作树干净。

### N1 · 真实语料 smoke 与证据层（P0）

- [x] `tools/check-corpus.lisp` + `corpus-check` 探针：扫提交的 `corpus/`，
      输出页数/链接数/unresolved/缺失 target 分类；对照 `documentation/corpus-baseline.sexp`
      （或 `tools/corpus-baseline.sexp`），差超过阈值只报告，不阻断。
- [x] 把 888 页扫描 + 关键反链（例如 `books/math/index`、一个 topic、一个 author）
      做成常驻 headless 检查；不依赖 mock。
- [x] 小样本证据页 fixture（5–10 页，含 heading/page-split/公式文本/`[[...]]`），
      让 `check-corpus-real` 走真实 `sources/` 形状。
- [x] `corpus-check` 报告 408 本里缺多少 `sources/...`；README/roadmap 写清
      “当前 checkout 缺证据层，396 unresolved 是预期基线”。
- [x] 若本地有 OCR 树：记录重新生成 `corpus/sources/` 的完整命令与耗时；
      不把生成物提交。

### N2 · RAG 开箱可用（P0）

- [x] `eikonal.wiki/ui` 的 `rag-ask-page` 先检查 `corpus/rag-index.sexp` 是否存在；
      缺失时提示先跑 `rag-index`，并说明默认索引范围（当前 888 导航页）。
- [x] 测 888 页 `rag-index` 的 chunks/体积/耗时；与 roadmap 的 11,634 对比，
      写清“导航层索引”和“408 本全量索引”的差别。
- [x] `EIKONAL_RAG_CORPUS`/`EIKONAL_RAG_INDEX` 的用法写进 README；不覆盖主索引。
- [x] 可选：把 index mtime/页数与 index 对不上时的提示做成一条命令消息。

### N3 · 身份与重命名（P1）

- [x] `eikonal-id` 作为长期页必填（notes/生成页/证据页）；生成器写稳定 id。
- [x] rename/move 工具：保留旧路径 slug 为 alias 或 redirect；旧链接仍可解析，
      或明确 warning + `wiki-broken-links` 报告。
- [x] slug 冲突不再静默 `-2`：`wiki-index-add-page` 记 warning/issue，
      `wiki-resolve-link` 返回候选。
- [x] 测试：rename + reindex、旧路径链接、alias 解析、冲突报告。

### N4 · anchor `:explicit`（P1）

- [x] 先按 N-D4 决定：补非 heading 对象 `:id` 的 anchor 索引，或删文档中的
      `:explicit` 说法。
- [x] 若补：`%walk-form` 识别 block-page/对象 attributes 的 `:id`，
      kind `:explicit`，`start/end` 指向对象范围；测试 heading 外的 `:id` 链接。
- [x] 若删：`wiki-anchor` docstring/README 同步，测试只覆盖 heading/page split。

### N5 · UI/API 边界与 prove（P1）

- [x] `ui.lisp` 的 `eikonal.base:tree-document-path` → `editor.api:tree-document-path`。
- [x] `after-save-hook` 经 `editor.api` 暴露（或提供 `session-after-save` 注册入口），
      ui 不再直接绑 internal hook。
- [x] `wiki-show-backlinks` 离屏 frame 探针：打开 corpus 页 → 面板 → 列表非空/
      空列表消息；不要求用眼。
- [x] `backlink-nodes`/`wiki-backlink-summary` 的 headless 断言保留。

### N6 · 缓存与外部改动（P1）

- [x] `wiki-link-index` 的失效从目录 mtime 扩到每页 mtime/大小，或提供
      `M-x wiki-reindex`/`wiki-reindex` 命令；外部改动不再只能 `:force t`。
- [x] 文档写清“编辑器保存走 hook；外部改动走 reindex；不假装实时”。
- [x] 测试：外部改一页后 reindex 能更新；未 reindex 时保持旧图（明确、不半更新）。

### N7 · 规模（P2，条件阶段）

- [x] 以 888 页（导航）/1,296 页（含 sources）为基线，记录内存、建图、查询 p95。
- [ ] 183k 页只在有真实需求时设计：edge table 持久化/分片、graph 快照、
      不全量常驻；不预先承诺。
- [ ] 若做 `store.lisp` graph 快照：读回必须能从 pages 重建，快照只加速。

### N8 · 文档与消费者（P1）

- [x] `knowledge-base-roadmap.md`：1,296 页/0 broken/11,634 chunks 的数字加
      “含 `corpus/sources/`”前提；当前 checkout 的 888/396 另写一行。
- [x] `eikonal.knowledge/README.md`、`eikonal.wiki/README.md`、
      `eikonal.rag/README.md` 的测试数/页数/索引前提对齐（当前 216/39）。
- [x] `check-doc-links.py` 通过；跨仓命令用同级仓前缀写清。

## 6. 完成判据

- `corpus-check` 能回答：888 页导航是否完整、396 unresolved 是否还是基线、
  408 本 sources 缺多少；换机器能复现结论。
- `make test` 里至少有一条真实 corpus 形状的检查（不只 mock）。
- `rag-ask-page` 在无索引/索引范围不符时给明确消息；888 页索引有 chunks/耗时数字。
- rename 不再静默断 backlink：有 id/alias/redirect 或 warning + broken 报告。
- `:explicit` 要么能用，要么文档不再声称。
- `ui.lisp` 不再直接引用 `eikonal.base` 内部符号；`wiki-show-backlinks` 有离屏探针。
- 外部改动有 reindex 路径和文档；不假装实时。
- 183k/向量模型等条件项仍明确“未做”。

## 7. 风险与待定

- **证据层数据量**：小样本 fixture 不能代替 408 本真实 OCR；只能证明形状，不证明
  全量质量。全量复现仍依赖外部 OCR 树。
- **小样本提交**：`corpus/sources/` 是 gitignored 生成数据；加小样本目录要与
  `.gitignore`/生成器路径区分，避免 `wiki` 生成器覆盖。
- **rename redirect**：没有稳定 id 的旧页仍无法自动保留；只能 warning + broken。
- **RAG 范围**：导航页索引与全量索引的 chunk 数/质量差别大；不要把 888 页索引
  当成 408 本能力。
- **UI/API 导出**：给 `editor.api` 加 `after-save-hook` 入口会动 eikonal 公共面，
  需 API surface 基线/CHANGELOG 同步（PB1 规则）。
- **并发**：`eikonal.math`/page codec 可能同时在改；本线开窗前先隔离。

## 8. 不做

- 不开 note 模块；笔记走 `corpus/notes/` 页面。
- 不做完整 Markdown/`.eikon` 重写解析器。
- 不做 183k 常驻/秒开承诺；不把 B9 条件项提前。
- 不做生成式 `:backlinks` 块/LaTeX「Referenced by」（K B8）。
- 不加门禁；探针红只报告。

## 9. 结果（2026-12-04）

**N0 / 基线**：888 页 / 3,434 link occurrences / 3,038 解析 / 396 unresolved（全部
指向 `corpus/sources/`）/ 2,245 anchors / 1 孤儿；扫描+建图 196–201ms，RSS 101MB，
888 次 backlink 查询 p95 <1µs。`wiki` 304/0、`rag` 39/0（N0 开工前 216/39，新增
真实语料/夹具/rename/RAG 状态检查后 304）。数字落在
`eikonal.wiki/tools/corpus-baseline.sexp`，不写死在本文件。

**带证据层的复现**（N1/N7）：本地 OCR 树存在
（`~/Nutstore/{Math,Physics}/OCR/README.md`，441 个 `.md`）。用
`EIKONAL_WIKI_CONVERT_SOURCES=1 make wiki` 在 scratch 重建：**408 本 / 504MB / 33s**，
生成页有稳定 `eikonal-id: sources/<library>/<path-slug>`。全量扫描
**1,296 页 / 3,434 link / 0 unresolved / 0 missing-anchor / 13 孤儿
（12 alias 源页 + index）/ 289,624 anchors**，41.8s、RSS 314MB（408 页正文按 20k
截断，标 `truncated`）。证据页 `eikonal-wiki-links: none`，只当目标、不出链，所以
link 总数仍是 3,434。这证明 roadmap 的 1,296/0 broken/13 orphan 是“含 sources”前提，
不是当前 checkout 能直接看到的数。

**改动文件**：

- **N1**：新增 `eikonal.wiki/tools/check-corpus.lisp` +
  `eikonal.wiki/{tools/corpus-baseline.sexp, Makefile}`（`corpus-check` /
  `corpus-baseline` 目标；`EIKONAL_WIKI_CORPUS_ROOT` 可指 scratch 全量树，
  `EIKONAL_CORPUS_STRICT=1` 才在漂移时非零退出，默认只报告）；
  新增 `tests/check-corpus-real.lisp` + `tests/fixtures/sources-sample/`（7 页：
  `.eikon` p-N heading/公式/`[[...]]`/`:id`/alias、Markdown `<--- Page Split --->`
  与 OCR artifact、`eikonal-wiki-links: none`），并进 `eikonal.wiki.asd`。
  README/roadmap 写清“396 unresolved 是当前 checkout 的预期基线、sources 缺失”，
  也写清重建命令/数字。
- **N2**：`eikonal.wiki/rag-bridge.lisp` 新增 `default-rag-index-path` /
  `rag-index-status`（:exists-p/:size/:chunks/:source-chunks/:scope
  :navigation/:sources/:mixed/:stale-p/:index，缺索引不返回空 hits）；
  `ui.lisp` 的 `load-default-index` 缺索引时给出“先跑 rag-index + 默认范围 888 导航
  页 + 证据层要 EIKONAL_RAG_SOURCES=1”的消息，过期/只含导航层时额外提示；
  `tests/check-rag-bridge.lisp` 加 3 条状态检查（导航/证据/缺失）。
  实测：888 页导航索引 **910 chunks / 918KB / <1s**；scratch 里 408 本证据层
  **10,993 chunks / 18.3MB / 46s**（4GB 堆，dedupe + 20k 截断；roadmap 早先的
  11,634 是上一轮语料）。README 列了 `EIKONAL_RAG_CORPUS` / `_SOURCES` /
  `_FULL` / `_INDEX` / `_INVERTED` 的用法，并说明用 `_INDEX` 另存以免覆盖主索引。
- **N3**：`convert.lisp` 生成页写 `eikonal-id`（含 library 段；直接调用
  `convert-markdown-page` 可传 `:id`）；新增 `eikonal.wiki/rename.lisp`
  `wiki-rename-page`（移动文件 + 保 `eikonal-id` + 旧/新 path slug 进
  `eikonal-alias`，拒绝覆盖/非 `.eikon`）；`wiki-index` 加 `issues` 槽 +
  `wiki-index-issues` 导出，`wiki-index-add-page` 的 slug 冲突不再静默，记
  `:slug-collision`（requested/assigned/path）。`tests/check-rename.lisp`（5 组）+
  `check-convert` 的 id 断言覆盖 rename、旧链接、alias、冲突、ambiguous alias。
- **N4**：`parse.lisp` 的 `%walk-form` 对非 heading `block-page` 的 `:id` 产
  `kind :explicit` anchor（start/end 覆盖块文字）；fixture 的 `fig-1` 与其入链
  有断言。不再有“文档说支持、解析器不产”。
- **N5**：`ui.lisp` 改走 `eikonal.editor.api:tree-document-path` 与
  `editor.api:after-save-hook`（`code/api/editor/packages.lisp` 从 base 导入并
  导出 `after-save-hook`）；新增
  `eikonal/dev/probes/check-wiki-backlinks-frame.lisp` + `make wiki-backlinks-frame`
  （离屏：有入链 topic 面板有标题/条数/hyperlink；`wiki-reindex-corpus` 重扫
  888 页/3,434 link；无入链 index 显示“没有入链。”），实测 7/7。`backlink-nodes`/`wiki-backlink-summary` 的 headless 断言保留。
- **N6**：`ui.lisp` 新增 `wiki-reindex-corpus` + `M-x wiki-reindex`（强制重扫、
  报告页数/链接/unresolved/耗时）；`wiki-link-index` 文档写清“编辑器保存走 hook、
  外部改动走 reindex、不假装实时”。核心 reindex 语义已有 `check-backlinks`
  的 `wiki-note-page-saved` 覆盖；离屏 probe 也调 `wiki-reindex-corpus` 得到
  888 页/3,434 link（见验证）。
- **N7**：导航层 888 页基线见上（199ms/101MB/p95<1µs）；含 sources 的 1,296 页
  基线也已测（41.8s/314MB/0 broken/13 orphans）；183k 页、edge table、分片、
  graph 快照**明确未做**。
- **N8**：`docs/knowledge-base-roadmap.md`、`eikonal.wiki/README.md`、
  `eikonal.knowledge/README.md`、`eikonal.rag/README.md`、eikonal
  `status.md`/`tasks/README.md` 的页数/link/索引/测试数与“含 sources”前提对齐；
  跨仓 make 命令改成 `cd <repo> && make ...` 形式；`make docs` 两边都过。

**验证**（实际跑过的命令）：

- `cd eikonal.knowledge && make test`：`eikonal.wiki 304/0`、`eikonal.rag 39/0`。
- `cd eikonal.wiki && make corpus-check`：888/3,434/396/0 missing-anchor，
  drift none（196–201ms）。
- `EIKONAL_WIKI_CORPUS_ROOT=<scratch>/wiki-full/
  EIKONAL_WIKI_CORPUS=... tools/check-corpus.lisp`：1,296/0/13 orphans/41.8s。
- `cd eikonal.wiki && make rag-index`（导航）：910 chunks/918KB；scratch 408 本：
  10,993/18.3MB/46s。
- eikonal `make test` 382/0；`make wiki-backlinks-frame` 7/7；
  `make docs` 两边通过。
- **未跑**：183k 页规模；真实 GPU 向量/重排；Tesseract 覆盖率 OCR。

**遗留/边界**：

- 1,296 页全量扫描 41.8s、RSS 314MB，仍按“每页 20k 正文”截断；不是 183k 常驻
  方案。13 孤儿里有 12 个 alias 源页，属于预期。
- 证据层 504MB 不提交；小样本 fixture 只证明形状，不证明 408 本 OCR 质量。
- `wiki-rename-page` 只支持带 `;;;` 头的 `.eikon`；Markdown 证据页改名仍靠重新生成。
- `M-x wiki-reindex` 在 `eikonal.wiki/ui`，需要 editor checkout；本线用离屏 frame
  probe 覆盖 backlinks 面板，reindex 命令本身没有真实窗口按键验收。
- `rag-index-status` 的 stale 只比 corpus 目录 mtime；单页外部编辑仍要显式 reindex
  （文档已写，不假装实时）。
