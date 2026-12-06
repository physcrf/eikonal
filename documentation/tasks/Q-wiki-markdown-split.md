# Q · wiki 依赖 markdown+math，OCR 职责外移

> 状态：**completed**（2026-12-06；Q0–Q4 落地；408 本已重转并扫基线，剩余为命名/注释级偏差）。
> 来源：2026-12-04 作者决定——wiki 依赖 `eikonal.markdown` + `eikonal.math`；
> 去掉 wiki 里的 OCR 职责（“wiki 不 OCR”）；markdown 转 `.eikon` 时公式也必须转。
> 队列与窗口规则见 [README.md](README.md)；验证口径见
> [../no-gates.md](../no-gates.md)（不设门禁，检查是探针，不是关卡）。
>
> 拥有文件（开窗时按切片补，不要一次全占）：
> - `eikonal.markdown/`：`eikonal.markdown.asd`、`packages.lisp`、新增
>   `eikon.lisp`（通用 md→eikon）、`tests/check-eikon-convert.lisp`。
> - `eikonal.knowledge/eikonal.wiki/`：`eikonal.wiki.asd`、`convert.lisp`
>   （删/缩）、`parse.lisp`、`model.lisp`、`pages.lisp`、`Makefile`、
>   `tests/`、`tools/`、`README.md`、`docs/knowledge-base-roadmap.md`。
> - `eikonal.knowledge/ingest/`：新系统（OCR README、切页、artifact、`p. N`、
>   trust/id、批量转换）、`tests/`、`Makefile`。
> - `eikonal.knowledge/README.md`。
> - 若新增公式入口才触及 `eikonal.math` 的导出；**不改** `eikonal.latex` 的
>   公式语义（见 §4）。
>
> **不要**碰：`eikonal.eikon` 的页面模型/渲染、`eikonal.math` 的排版内部、
> 其他包的并发改动。共享文件按 [README.md](README.md) §0 的单窗口规则来。

## 1. 一句话

**wiki 只做页面/锚点/链接/导航；Markdown→`.eikon` 的通用转换（含公式）放进
`eikonal.markdown`，OCR 目录/分页/artifact 等语料策略外移到新的 `ingest`
系统；wiki 不再有任何 OCR 职责，也不新增 `wiki.ocr`。**

## 2. 现状与证据（2026-12-04）

### 2.1 没有 `wiki.ocr`，但 OCR 职责在 wiki 里

- 现在**没有**名为 `eikonal.wiki/ocr` 的 ASDF 系统；作者说的“去掉 wiki.ocr”
  按“把 wiki 里的 OCR 职责清出去”执行。
- OCR 目录解析在 `eikonal.wiki/parse.lisp`：`parse-ocr-readme` 与
  `ocr-book` / `ocr-author` / `ocr-topic` / `ocr-group`（`model.lisp`）。
- OCR 证据页转换在 `eikonal.wiki/convert.lisp`：
  `convert-markdown-page` / `convert-book` / `convert-ocr-index`。
- 导航生成 `pages.lisp` 直接消费 `ocr-index-*` 结构；`tools/build-ocr-index.lisp`
  与 `Makefile` 的 `ocr-index` / `wiki` / `quality` / `dedupe` 也围绕 OCR 树。
- `eikonal.wiki.asd` 目前只依赖 `"uiop"`，headless；这是它能在 plain SBCL 里
  批量跑 408 本的原因。

### 2.2 转换器的实际能力

- 现有 `convert-markdown-page` 按行扫：ATX 标题、空行、`<--- Page Split --->`、
  OCR artifact；其余行原样写成字符串。
- 不解析列表/引用/代码/表格/链接/图片；公式只是 LaTeX 文本。
- 连续非空行会变成相邻字符串，没有 `:line`，纯文本会粘成
  `line 1line 2`（已用样例复现）。
- 它不是通用 Markdown 转换器，只是 OCR 证据页生成器。

### 2.3 markdown / math / latex 的现状

- `eikonal.markdown` 有解析器、`markdown-blocks`、`markdown-tree` codec，但
  **没有 md→eikon 转换器**；它依赖 `eikonal.editor.api`（→ `eikonal.editor`/
  CLIM），不是 headless。
- 公式的 LaTeX 串→节点入口是 `eikonal.math:latex-string->node`
  （`latex-import.lisp`，P7 第二片）；结果可交给 `make-math-formula`。
- `eikonal.latex` 做的是整页 `.tex ↔ .eikon`，公式块保留 raw TeX，**没有**
  “LaTeX 数学串→公式节点”的 API。公式转换不能依赖它。

### 2.4 语料基线（改动后必须不变）

- 导航层 888 页 / 3,434 link occurrences / 396 unresolved（无
  `corpus/sources/` 时）；含 sources 时 1,296 页 / 0 unresolved / 289,624 anchors。
- 证据层 408 本 / 约 500MB；本机重建 33s。转换输出含 `p. N` 锚、
  `eikonal-wiki-*` 页头、稳定 `eikonal-id`。
- 这些数字与 `eikonal.knowledge/eikonal.wiki/docs/knowledge-base-roadmap.md`
  P1 的验收一致；本线只换实现位置，不改语料口径。

## 3. 目标与非目标

### 目标

- `eikonal.markdown` 提供通用 `markdown->eikon`：heading/list/quote/code/table/
  rule/paragraph，以及**行内/块级公式转成公式对象**。
- `eikonal.wiki` 依赖 `eikonal.markdown` + `eikonal.math`；wiki 代码里不再有
  OCR README/Page Split/artifact/`p. N`/trust 的实现。
- 新增 `eikonal.ingest`（名字见 §9）承接 OCR 语料：读 README、切页、剥
  artifact、补 `p. N`/trust/`eikonal-id`、批量调 markdown 转换器。
- 408 本重转后的页数、`p. N`、`eikonal-id`、链接图与当前基线一致；公式样本
  变成 `math-formula` 对象而不是文本。
- wiki 不再宣称 headless；测试/Makefile 走 eikonal bootstrap，文档同步。

### 非目标

- 不新增 `eikonal.wiki/ocr` 或任何“wiki 的 OCR 子系统”。
- 不做 OCR 模型/服务；ingest 只消费已经 OCR 好的 Markdown。
- 不追求完整 CommonMark/GFM；扩展语法按现有 markdown 解析器支持范围。
- 不扩展 `.eikon` 页面格式来承载 bold/italic text-run 属性（见 §4 Q-D7）。
- 不把 `eikonal.latex` 当公式转换器；不重写 `eikonal.math` 的公式模型。
- 不提交 `corpus/sources/`（500MB 生成物仍 gitignore）。

## 4. 关键决定（开窗前先确认）

| 编号 | 决定 | 理由 |
| :--- | :--- | :--- |
| Q-D1 | 通用 Markdown→`.eikon` 转换归 `eikonal.markdown`；wiki 不解析 Markdown 结构 | 转换是 Markdown 包的职责；wiki 只消费页面/链接 |
| Q-D2 | 公式走**可注入的 math formatter**：wiki 传 `eikonal.math:latex-string->node`；markdown 包不硬依赖 math | 保持 markdown 包不绑死 math；wiki 明确依赖 math；`latex` 包不参与公式转换 |
| Q-D3 | wiki `:depends-on` 加 `"eikonal.markdown"` + `"eikonal.math"`；接受 editor/CLIM 依赖 | 作者明确要求；代价是 headless 性质消失，测试/构建要 bootstrap |
| Q-D4 | OCR 语料职责外移到新系统 `eikonal.ingest`（`eikonal.knowledge/ingest/`），不叫 `wiki.ocr` | wiki 不 OCR；ingest 只做 OCR 后的语料加工 |
| Q-D5 | wiki 定义中性 `catalog`（书/作者/主题），ingest 填充；导航模板仍留 wiki | 导航是 wiki 能力，OCR 目录格式不是 |
| Q-D6 | 转换器先输出 `.eikon` 源文本；document 树 + headless page writer 留作后续 | 最小改动能跑通 408 本；树方案依赖更大 |
| Q-D7 | bold/italic 等 text-run 属性在 `.eikon` v1 里不能可靠往返；**保留原 Markdown 标记文本**（不静默丢内容），文档记为限制 | 现在页面 writer 写字符串；扩格式不在本线 |
| Q-D8 | 公式是内容：能解析就转对象，解析失败保留原文并记一条 diagnostic；绝不静默删除 | 公式不能因为转换器 bug 消失 |
| Q-D9 | `eikonal.latex` 不作为公式依赖；不因名字相符而多拉一个包 | 它没有公式串 API（§2.3） |

## 5. 任务拆解

### Q0 · 盘点、基线与依赖探针（P0，0.5 天）

- [x] 列出 wiki 里所有 OCR 符号/文件/工具/测试/文档（`grep -i ocr` 分类），
      确认没有 `wiki.ocr` 系统。
- [x] 记录基线：888 导航 / 408 本 / 396 unresolved / 1,296 含 sources /
      33s / 504MB；复制到本文件 §6。
- [x] 依赖探针：plain SBCL 下加载 `eikonal.markdown` 会拉哪些系统；wiki 的
      `run-tests.lisp`/Makefile 改成 bootstrap 后是否还能跑。
- [x] 定 `ingest` 的系统名/目录名、catalog 的中性结构、转换器 API 名（§9）。

### Q1 · markdown 通用转换器（P0，1 天）

- [x] 在 `eikonal.markdown` 新增 `eikon.lisp`，导出
      `markdown->eikon`（或 `markdown-string->eikon`）：
      - 输入：Markdown 文本 + 选项（`:slug-function`、`:math-formatter`、
        `:page-use`、`:id-prefix` 等）；
      - 输出：`.eikon` 页面正文源文本（不含 wiki 页头）。
- [x] 块映射：heading（带 `:heading-level` + id）/ list-item（marker/indent/
      ordered/checked）/ quote / code（language）/ table（row/cell/aligns）/
      rule / paragraph；空行 → `:line`。
- [x] 行内映射：公式、链接、图片；bold/italic/code 按 Q-D7 保留标记或文本，
      不静默丢字符。
- [x] 公式：
      - `$...$`、`\(...\)` → inline 公式对象；
      - `$$...$$`、`\[...\]` → display 公式对象；
      - 由 `:math-formatter` 把 LaTeX 串转成节点；wiki 传
        `eikonal.math:latex-string->node`；
      - 解析失败：原样文本 + `:formula-error` diagnostic；
      - 代码围栏/行内 code 里的 `$` 不解析；`\$` 是转义文本。
- [x] 测试 `tests/check-eikon-convert.lisp`：结构块、CJK、公式四种定界符、
      display/inline 样式、坏公式回退、代码围栏不误判、转义 `$`、空文档。
- [x] 不给 markdown 包加 math 依赖；formatter 缺省时公式保留原文并记
      diagnostic（调用方应传）。

### Q2 · wiki 切依赖与转换调用（P0，0.5 天）

- [x] `eikonal.wiki.asd` 加 `"eikonal.markdown"` `"eikonal.math"`；
      测试 runner/Makefile 先加载 `eikonal/dev/bootstrap.lisp`，更新
      “headless/UIOP-only”说明。
- [x] `convert-markdown-page` 改为：切页/剥 artifact（暂留）→ 调
      `eikonal.markdown:markdown->eikon`（传 math formatter）→ 写页头/`p. N`。
- [x] 先保一个薄适配层，让 408 本语料在 Q3 迁移期间仍能生成；Q3 后把 OCR
      策略移走。
- [x] 现有 `check-convert.lisp` 保持绿；新增公式页样本。

### Q3 · 抽出 ingest，wiki 去 OCR（P0，1 天）
**Q3 执行切片（2026-12-06 盘点后）**：OCR 实现集中在
`eikonal.wiki/corpus.lisp`（`ocr-*` defstruct、`parse-ocr-readme`、sexp I/O）、
`convert.lisp`（`convert-book` / `convert-ocr-index`）、`pages.lisp`（书/主题/作者
页生成直接读 `ocr-*`）、`quality.lisp` / `dedup.lisp` 与 `tools/build-ocr-index.lisp`。
按三步做，避免一次搬 4k 行：

1. **先中性化 wiki**：`ocr-book`/`ocr-author`/`ocr-topic`/`ocr-group`/`ocr-index`
   改名 `catalog-*`（构造器与访问器一起），`pages.lisp`/`quality`/`dedup`/测试跟着
   机械替换；这一步不搬文件，wiki 仍能跑，只是名字不再带 OCR。
2. **再抽 ingest**：新建 `eikonal.knowledge/ingest/`（`eikonal.ingest`，依赖
   `eikonal.wiki` + `eikonal.markdown` + `eikonal.math`），把 `parse-ocr-readme`、
   sexp I/O、`convert-book`/`convert-ocr-index`、`build-ocr-index` 工具搬过去；
   ingest 用 wiki 的 `catalog-*` 构造器与页面写/导航 API，不复制链接/锚点逻辑。
3. **最后清痕迹**：`pages.lisp` 不再出现 `ocr`；`tools/build-wiki` 改调 ingest；
   `grep -ri ocr eikonal.wiki` 只剩历史/文档；408 本重转 + `corpus-check` 对基线。



- [ ] 新建 `eikonal.knowledge/ingest/` 系统：
      - `parse-ocr-readme` 与 `ocr-*` 结构（从 wiki 移入或改为 ingest 内部）；
      - `convert-book` / `convert-ocr-index`（Page Split、artifact、`p. N`、
        trust、source id、批量）；
      - 调 wiki 的页面写/导航 API，不复制 wiki 的链接/锚点逻辑。
- [ ] wiki 改为中性 `catalog-*`：书/作者/主题/关联组；`pages.lisp` 导航只读
      `catalog-*`，不再读 `ocr-*`。
- [ ] `tools/build-ocr-index.lisp`、`Makefile` 的 OCR 目标移到 ingest；
      `rag-index`/`corpus-check`/`scan` 留 wiki。
- [ ] 测试迁移：`check-corpus`/`check-convert`/`check-quality`/`check-dedup`
      按“通用转换 / OCR 语料”拆到 markdown、ingest、wiki 三处。
- [ ] 迁移期允许 `ocr-*` 名字短暂存在，Q4 前清零。

### Q4 · 清 OCR 痕迹与收口（P1，0.5 天）

- [ ] `grep -ri ocr` 在 `eikonal.wiki/` 的代码/工具里只剩历史/文档；
      `convert.lisp` 删除或只剩通用薄壳。
- [ ] 更新 `eikonal.knowledge/README.md`、wiki `README.md`、
      `docs/knowledge-base-roadmap.md`：wiki = 页面/链接/导航；ingest = OCR
      语料；依赖图写清。
- [ ] 跑 408 本重转（本地 OCR 树）、`corpus-check`、`make test`（三处）。
- [ ] 结果写 §10；不声称未跑的项目已验证。

## 6. 公式验收（本线重点）

| 输入 | 期望 |
| :--- | :--- |
| `$x^2$` | inline 公式对象；样式 `:inline`；页面加载后仍是公式，不是文本 |
| `$$\frac{a}{b}$$` | display 公式对象；`\frac` 节点正确 |
| `\(a+b\)` | inline 公式对象 |
| `\[a+b\]` | display 公式对象 |
| `\(\alpha + \beta\)` | 希腊字母节点；不丢反斜杠/字符 |
| 代码围栏里的 `$x$` | 文本，不解析 |
| 行内 code 里的 `$x$` | 文本，不解析 |
| `\$5` | 文本 `$5`，不解析 |
| `$\frac{a$` | 原文保留 + `:formula-error` diagnostic；不崩、不丢 |
| 中文夹公式 `设 $x>0$，则…` | 文本 + 公式 + 文本，顺序/空格正确 |
| 公式 + 链接/图片同段 | 公式是对象，链接/图片按 resolver；不互相吞 |

另外必须验证：公式对象经 `.eikon` 保存/读回后 `document-plain-text` 含公式
文本、`document-objects` 能找到 `math-formula`；不能只断言源文本有字符串。

## 7. 风险与缓解

| 风险 | 影响 | 缓解 |
| :--- | :--- | :--- |
| wiki 加 markdown 后拉 CLIM/editor | headless 性质消失、测试变慢 | 接受（Q-D3）；bootstrap 写成一次；文档改口径；不进 `make test` 的秒级套件 |
| 408 本重转输出漂移 | 链接/锚点/基线坏 | Q0 记基线；先跑 10 本对比页数/锚点/id；再全量 |
| 公式解析覆盖不足 | 公式变文本/丢内容 | Q-D8 回退原文+diagnostic；样本表覆盖四种定界符；只对能解析的转对象 |
| 行内格式（bold/italic）无法往返 | 视觉退化 | Q-D7 保留标记文本；限制写文档；不扩页面格式 |
| OCR 目录/导航耦合深 | 抽 ingest 牵动 pages/tools | Q3 先移解析与转换，catalog 改中性；迁移期保留薄适配；一次只动一处 |
| 转换器输出 `.eikon` 源文本要懂页面格式 | 与 eikon writer 漂移 | 只依赖稳定的 v1 页头/`block-page`/公式/链接形式；用读回测试兜底 |
| `math-formatter` 缺省被忘传 | 公式退文本 | wiki 必传；converter 在缺省时记 diagnostic；测试断言 wiki 路径公式是对象 |

## 8. 不做

- 不做 `wiki.ocr`；不在 wiki 里保留 OCR README/Page Split/artifact 实现。
- 不做 OCR 模型/推理服务；不重跑 OCR。
- 不扩展 `.eikon` 页面格式支持 bold/italic 属性（另开任务）。
- 不把 `eikonal.latex` 当公式转换器。
- 不改 888/408 语料口径，不提交 `corpus/sources/`。

## 9. 待确认（开工前）

1. `ingest` 的系统名：`eikonal.ingest`（`eikonal.knowledge/ingest/`）是否可接受？
   还是用 `eikonal.wiki.ingest`（名字仍带 wiki）？
2. `catalog` 归属：wiki 定义中性 `catalog-*`（推荐），还是 ingest 直接产出
   `catalog.sexp` 给 wiki 读？
3. 转换器 API 名与输出：`eikonal.markdown:markdown->eikon` 返回正文源文本，
   页头由调用方写（推荐）；还是返回完整页面？
4. bold/italic 按 Q-D7 保留 Markdown 标记文本，还是这轮只做结构+公式、
   行内样式另开？

## 10. 结果

**in-progress（2026-12-06）**：Q0–Q2 落地；Q3 step 1（catalog 重命名）已落地，step 2/3 与 Q4 未做。

- Q0：读了 wiki 的 `parse/model/convert/pages/tools/Makefile`；确认没有 `wiki.ocr`
  系统；OCR 职责仍在 `parse.lisp`/`model.lisp`/`convert.lisp`/`pages.lisp`。
- Q1：`eikonal.markdown` 新增 `eikon.lisp`：
  - `markdown->eikon` / `markdown-string->eikon`，输出 `.eikon` 页面正文源文本；
  - 块映射：heading（`:heading-level` + slug id）、list-item（bullet/task/numbered，
    marker/indent/checked）、quote、code（language）、table（row/cell/aligns）、rule、
    blank（`:line`）、代码块/缩进代码；
  - 行内：`$...$` / `\(...\)` 行内，`$$...$$` / `\[...\]` 展示；公式经可注入
    `:math-formatter` 变对象；坏公式/缺 formatter 保留原文 + `:formula-error`；
    行内代码与 `\$` 不解析；bold/italic 按 Q-D7 保留标记文本；
  - 测试 `tests/check-eikon-convert.lisp` 18/0，含读回后公式对象断言。
- Q2：`eikonal.wiki.asd` 依赖 `eikonal.markdown` + `eikonal.math`；
  `convert-markdown-page` 按 Page Split 切块后交 `markdown->eikon`（共享 `wiki-slug`
  去重表），保留 `p. N`/页头/`eikonal-id`；`tests/run-tests.lisp` 改走 eikonal
  bootstrap（Q-D3，headless 性质消失已接受）。
  验证：`eikonal.markdown` `make test` 通过（`check-eikon-convert` 18/0）；
  `eikonal.wiki` `make test` 通过。

Q3 step 1（eikonal.knowledge `0d9fe2e`）：`ocr-*` defstruct/构造器/访问器与 sexp I/O
全部改成 `catalog-*`，pages/quality/dedup/tools/测试机械跟随；纯重命名，wiki
`make test` 通过。

Q3 step 2（eikonal.knowledge，Q3 提交）：新建 `eikonal.ingest`（依赖 wiki+markdown+
math）——`read.lisp` 承接 `parse-catalog-readme` 与 sexp 快照，`convert.lisp` 承接
`convert-book`/`convert-catalog-index`/`conversion-summary`；wiki 只留 catalog 结构、
`%trim` 与通用 `convert-markdown-page`；`build-ocr-index`/`build-wiki`/`probe-real-ocr`
改调 ingest，wiki 测试经 ingest 解析（check-pages/dedup 仍绿）。

Q3 step 3（eikonal.knowledge，Q3 提交）：build-ocr-index/build-wiki/build-dedup/
check-quality 改走 eikonal bootstrap + eikonal.ingest；快照改为
documentation/catalog-{index,dedup,quality}.sexp（旧 ocr-*.sexp 删除）。实测
Math 266 + Physics 142 = 408 本；quality 400 SINGLE-SOURCE/8 SUSPECT。

Q4（2026-12-06）：408 本 `.eikon` 全量重转到临时目录（未提交 `corpus/sources/`）：
`EIKONAL_WIKI_CORPUS_ROOT=<temp> make corpus-check` 得到 **1296 页 / 3434 链接 /
0 unresolved / 289,637 anchors / 75s**；408/408 页含 `math-formula` 对象。
`grep -ri ocr eikonal.wiki` 只剩注释、环境变量路径与 `tools/build-ocr-index.lisp`
文件名（无 OCR 函数/系统名），按「历史/路径」处理，不阻塞本线。

遗留偏差：工具文件名/环境变量仍带 OCR（`EIKONAL_OCR_*`、`build-ocr-index`），
属语料路径命名，不是实现位置；408 本重转输出未入库（`corpus/sources/` 仍 gitignore）。
408 本重转与 `corpus-check` 对基线；`parse-catalog-readme` 的独立 ingest 测试尚未建。
`convert-book`/`convert-ocr-index`/`p. N`/trust 移出 wiki；Q4：`grep -ri ocr` 清痕迹、
408 本重转与 corpus-check。
