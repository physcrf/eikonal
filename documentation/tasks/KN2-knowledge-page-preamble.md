# KN2 knowledge 语料页头迁移与 real-corpus

> 状态：`completed`（待效果确认）（2026-12-30 立案并完成实现与自动化验证）。
> 来源：全工作区文档审计（2026-12-30）确认 `eikonal.knowledge` 的 896 个 `.eikon`
> 仍是旧 `;;;` 页头，`make real-corpus` 在第一个页面上就报 `PAGE-PREAMBLE-MISSING`。
> 范围：把 knowledge 里的 `.eikon` 页面迁到 v1 `(preamble …)`，并同步 wiki
> 读端、导航/转换/RAG 生成器、rename 工具与相关测试；不改变页面正文、链接图、
> 标题、id 或检索语义。
> 不做：不重新生成 888 个导航页的正文/链接；不改 OCR evidence 源、不改页面格式版本、
> 不把 `sources/` 加进仓库；不处理 `.archive/` 归档快照。
> 相关：[eikon-mode.md](../eikon-mode.md)、[迁移工具](../../tools/migrate-page-preamble.py)、
> [real-corpus 探针](../../dev/probes/check-real-corpus.lisp)、
> [wiki 页面解析](../../../eikonal.knowledge/eikonal.wiki/parse.lisp)。

## 0. 一句话

把 knowledge 语料的旧 `;;;` 页头迁成 eikonal v1 的 `(preamble …)`，让页面生成器不再
写出旧格式，让 wiki 的读取、rename 与测试跟着新格式走，最终让 `make real-corpus`
能读通全部真实页面。

## 1. 现状

- `eikonal.knowledge` 的 898 个 `.eikon` 里，894 个受版本控制的页面（888 个
  `corpus/` 导航页 + 6 个 `tests/fixtures/` 证据页）仍以
  `;;; eikonal-version: 1` 开头；另 2 个是测试临时状态，不是语料。
- eikonal 的 PF1.5 已经移除旧 `;;;` 头读取；`make real-corpus` 在
  `authors/math/a-i-kostrikin.eikon` 处抛 `PAGE-PREAMBLE-MISSING`。
- knowledge 侧不只是写端旧：
  - `eikonal.wiki/parse.lisp` 的 `read-page-header` 只认 `;;;` 行；
  - `pages.lisp`、`convert.lisp`、`rag-bridge.lisp` 直接 `format` 旧头；
  - `rename.lisp` 只重写 `;;;` 头；
  - 测试夹具和若干测试仍以旧头构造页面。
- 迁移工具已经存在并支持 `--dry-run`/`--backup`；试运行 894 页全部可迁移，0 失败。

## 2. 目标

- 894 个受版本控制的 knowledge `.eikon` 页面都有合法 v1 导言；正文字节保持不变。
- `eikonal.wiki` 能读取新导言里的 `title`/`id`/`alias`/`wiki-links` 等字段；
  旧 `;;;` 页头可继续被宽容读取，但生成器不再写出它。
- `wiki-rename-page` 对导言页面重写 `:id`/`:alias`，旧头页面在 rename 时转成新导言。
- `make real-corpus` 通过；knowledge 的 wiki 测试、corpus-check 与根 `make test` 通过。

## 3. 实现口径

- 读取：新导言经 `eikonal.page:read-page-preamble` 校验并取得字段；字段名统一成
  `title`/`id`/`alias`/`wiki-links` 等不带 `eikonal-` 前缀的名字；旧 `;;;` 头也按
  同一规则归一。
- 写入：生成器与 rename 共用 `eikonal.page:write-page-preamble`，不再手写 `;;;` 行。
- 迁移：用 `tools/migrate-page-preamble.py` 批量迁移 `corpus/` 和
  `tests/fixtures/`；不迁移测试临时目录。
- 验证：先跑带旧头的 wiki 测试确认读取兼容，再迁移并复跑；最后跑
  `make real-corpus`。

## 4. 验收

- `eikonal` 的 `make real-corpus` 通过。
- `eikonal.knowledge` 的 `make test`（wiki/rag/ebib）通过。
- knowledge 里受版本控制的 `.eikon` 不再有旧 `;;;` 页头（测试临时目录除外）。
- `make -C eikonal.knowledge/eikonal.wiki corpus-check` 无意外漂移。

## 5. 实现记录

### 5.1 改动文件

- `eikonal.knowledge/eikonal.wiki/parse.lisp`：`read-page-header` 读 v1
  `(preamble …)`（经 `eikonal.page:read-page-preamble` 校验），旧 `;;;` 头仍可读；
  字段名统一为 `title`/`id`/`alias`/`wiki-links` 等；页面正文读取继续用宽容的
  reader 包，不执行页面代码。
- `eikonal.knowledge/eikonal.wiki/pages.lisp`、`convert.lisp`、`rag-bridge.lisp`：
  三个生成器改用 `eikonal.page:write-page-preamble`，不再手写 `;;;` 头；`:id`、
  `:wiki-links`、`:wiki-pages`、`:wiki-source`、`:wiki-trust`、`:wiki-generated`
  等字段迁入导言。
- `eikonal.knowledge/eikonal.wiki/rename.lisp`：`wiki-rename-page` 重写导言里的
  `:id`/`:alias`；旧 `;;;` 头页面在 rename 时转成新导言，保留 requires/read-only
  与其它字段。
- `eikonal.knowledge/eikonal.wiki/eikonal.wiki.asd`：显式声明 `eikonal.page` 依赖
  （此前已由 `eikonal.markdown` 间接加载）。
- `eikonal.knowledge/eikonal.wiki/tests/`：夹具改为新导言；conversion、navigation、
  answer page、rename、backlink 等测试增加“生成/改写后是新导言、旧头可迁移”的
  断言。
- `eikonal.knowledge/eikonal.wiki/README.md`、根 `README.md`、`model.lisp`、
  `ui.lisp`、`convert.lisp` 的说明同步到 preamble `:id` 与新增依赖。
- 语料：用 `eikonal/tools/migrate-page-preamble.py --write --backup` 迁移 894 个
  受版本控制的页面（888 个 `corpus/` 导航页 + 6 个 `tests/fixtures/` 证据页）；
  迁移工具的备份在 `eikonal/.scratch/kn2-preamble-backup/`（未入库）。

### 5.2 验证

- 迁移工具 dry-run：迁移 894，跳过 0，失败 0。
- `make -C eikonal.knowledge test-wiki`：通过。
- `make -C eikonal.knowledge test`（wiki/rag/ebib）：通过。
- `make -C eikonal.knowledge/eikonal.wiki corpus-check`：
  `EIKON-WIKI-CORPUS-DRIFT none`；`pages=888 link-occurrences=3434 resolved=3038
  unresolved=396 unresolved-sources=396 missing-anchors=0 anchors=2245 orphans=1
  truncated-pages=0`，与 baseline 一致。
- `make real-corpus`（eikonal）：`G3-REAL-CORPUS-OK`；前 20 个 knowledge 页面均
  `mode=eikon-mode` 且 `placeholders=0`。
- 全部受版本控制的 894 个 knowledge `.eikon` 已是 v1 导言，旧 `;;;` 头为 0。

### 5.3 遗留 / 说明

- 未重跑 `make rag-index`：RAG 快照只保存 chunks，不保存页面字段；标题、锚点、
  正文与链接在本次迁移中未变。
- 旧 `;;;` 读取保留为兼容路径，生成器不再写出；rename 会把旧页转成新导言。
- 本次未触碰 `eikonal.knowledge/eikonal.ebib/_test-state/` 与测试临时目录。
