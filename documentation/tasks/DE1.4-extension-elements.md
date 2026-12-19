# DE1.4 扩展元素：主题索引、术语表、定理环境

> 状态：completed（待作者效果确认；设计草案 + EX1 前六片 + EX2 定理、EX3 主题索引、EX4 术语表 provider 样例与实框样张，2026-12-19；页面语法/计数/排序/链接/LaTeX 形态等作者决策仍待确认）。
> 相关：[DE1 generic 文档元素集](DE1-document-elements.md) §3.6、
> [扩展协议](../extension-protocol.md)、[DE2 展示槽](DE2-preamble-display-functions.md)。

## 0. 结论

DE1.4 不往 generic 元素集里加索引、术语表或定理环境。三者在各自 provider 中登记
自己的页面操作符、block/object 类与 kind、展示槽、样式默认、编号/引用策略和导出；
core 只增加扩展协议所需的通用登记/分派点。未加载它们的文档仍按现有占位/只读规则
打开，不能把未知元素静默当普通文本。

## 1. 边界

- 页面操作符、block kind 与行内对象 kind 由 extension provider 定义并注册；
  core 不出现 `eikonal.theorem`、索引或术语表的符号。
- 现存 generic 元素的含义不变：标题、题注、列表、段落、脚注仍是 generic。
- 扩展 provider 的新 block/object 在缺 provider 时进入只读占位，保留原页面形式。
- 生成内容（索引、术语表汇总、定理编号）不写回页面；页面只保存声明与作者内容。
- 每个扩展元素独立成项目/系统，不要求三个元素一起实现。

## 2. 现有可复用基础设施

- 页面操作符登记：`eikonal.page:define-page-operator`；缺 provider 已有占位机制。
- block 是开放词汇，页面/form 可以是 provider 自己的类；CLOS 可承担
  `typeset-node`、`typeset-block-prefix` 等行为分派。
- 行内对象协议：`inline-object-*` 泛型；对象自身拥有度量、盒、绘制、命中与编辑。
- 展示槽：`eikonal.display` 注册表、上下文 schema/输出校验和 style/页面函数覆盖。
- 交叉引用：已支持 `:section/:equation/:table/:code/:figure/:include/:block`；标签、
  重复检测、未解析提示和 anchor 跳转已有。
- 导出：LaTeX 已有标题/题注/图/表/代码/文献等专用路径；但当前按 block kind 的
  `case` 分派，尚不允许 provider 登记新 kind 的专用导出。
- 样式：`:cross-references` 的 `:format/:caption-format/:scope` 已有；未知 kind 的
  题注前缀/编号尚无通用接入点。

## 3. 建议新增的 core 协议（均待作者确认）

### 3.1 block 扩展登记

provider 在加载时登记自己的 block kind，至少能查询：

- block 类/kind 与显示 kind（DE2 的 display block-kind 已有展示校验侧）；
- 引用 kind 与编号规则（格式、scope、独立/共享计数器）；
- 标题/题注前缀的生成来源（展示槽或 provider 函数）；
- LaTeX/HTML 导出的 provider 函数（见 3.2）。

最小实现可以是 `register-block-extension` 注册表 + 几个通用查询函数；不需要让
core 知道某个 provider 的名字。编号必须由 index/style 的同一来源计算，不能在导出
时再数一遍，以免正文引用和目录不一致。

### 3.2 导出与生成块分派

- 把按 kind `case` 的 LaTeX block 导出改为按扩展登记分派的通用入口，未知 kind
  仍走现有占位/降级路径；HTML/SVG 若以后需要也要同一边界。
- 主题索引/术语表需要生成块：provider 登记生成器，core 在
  `eikon-update-generated-blocks` 的生成阶段调用；只写声明，不写生成正文。
- 生成的只读块沿用现有行内节点、`generated-block-content` 一类的展示槽和只读标记。

### 3.3 展示槽

扩展可注册自己的槽（例如 `:theorem-title`、`:index-entry`）；上下文由 provider
的调用点构造，仍走 display runtime 的 schema/输出校验、快照和缓存规则。
索引/术语表条目排序等结构规则由 provider 拥有，切面前缀/编号可由样式覆盖。

## 4. 定理、引理、证明、定义

- provider 定义 page operator（暂名 `theorem`）和 block kind（暂名 `:theorem`），
  属性至少包含 variant/title/label；正文是 block children。
- variant（theorem/lemma/proposition/definition/proof）如何共享或分开计数器、
  proof 是否计数、QED 符号和标题分隔，是样式/作者选择，不写死在 block 数据里。
- 编号和标题与交叉引用、TOC 之外的引用共享同一 index；正文 xref 仍走现有
  `xref` 对象，不引入第二套引用文本。
- LaTeX 导出由 provider 生成 theorem 环境声明和环境体；需确定是否输出
  `\newtheorem`、如何处理共享计数器及证明结尾。
- 先做无索引/术语表的最小定理 provider 作为切片，再决定其他环境。

## 5. 主题索引

- 行内索引项（暂名 `index-entry`）作为 provider 对象，带显示词/排序键/可选 see
  或 see-also 数据；页面写对象形式，不落地生成索引正文。
- 生成 `:index` 块按 provider 的排序/分组规则生成；排序键和显示词分开，不能依赖
  渲染后的文字来排序。
- 索引项是否支持多文档合并、跨 include、大小写/Unicode 排序和重复项合并，需作者
  决定；先不做后端搜索/链接，或先只做同页 anchor。
- LaTeX 侧先决定导出 `\index{...}` 加外部 `\printindex`，还是由 eikonal 自己排索引
  环境；未决定前不写死格式。

## 6. 术语表

- 两个候选设计：语义块（`glossary`/`glossary-entry`）或行内术语项 + 生成的汇总；
  二者数据所有权、编号、交叉引用和导出不同，先由作者选一个。
- 建议把术语、缩写、释义做成有稳定 label 的语义条目；汇总块只写生成声明。若需要
  “首次出现自动链接”或自动排序，必须明确缓存和编辑后重算边界。
- 与 DE2 的 generated-block-content 和 list-of-entry 槽共用只读生成/展示规则，
  不新增第二套只读块协议。

## 7. 建议切片

1. **EX1 core 扩展点**：block 扩展登记、引用编号/标题来源、导出分派、生成块入口；
   加核心测试，不实现具体元素。
2. **EX2 定理 provider**：页面读写、编号/标题、引用、排版、LaTeX 导出和缺 provider
   占位；作为第一个完整样例。
3. **EX3 主题索引 provider**：行内项、生成索引、排序、页面往返与 LaTeX。
4. **EX4 术语表 provider**：按作者选定的语义模型实现生成/导出。

在 EX1 的接口和第一个 provider 验收前，不并行写三套互相独立的扩展机制。

## 8. 待作者决定

1. 先做哪个元素（建议先定理），以及是否维持三个独立项目。
2. 定理/引理/定义/证明的计数器共享规则、QED/证明标题和 LaTeX 形态。
3. 主题索引的源码语法、排序/合并规则、是否跨 include，以及 LaTeX 索引实现。
4. 术语表采用语义块还是行内项汇总；是否需要首次出现链接/自动排序。
5. 扩展包是否作为独立 ASDF 系统自动加载，及缺 provider 的只读提示文案。
6. block 扩展登记与导出分派的具体 API 名称/契约；本文件只提出最小能力，未冻结。

## 9. 实施记录（2026-12-19）：EX1 首片——自定义 block kind 的引用/编号

- `%cross-reference-block-kind`：未知 block kind 在 style 的 `:cross-references`
  中有 spec 时保留自身 kind（`:theorem` 等），否则仍归 `:block`；
  `%cross-reference-block-number` 的通用分支用同一 style spec 分配计数器。
  标题/引用显示与 `:caption-format` 继续走现有 style 路径。
- `cross-reference-display-label` 的未知 kind 默认值改为先取 number、再取 label。
- 这样 provider 可以定义自己的 block kind 并用 style 的 cross-references 声明其
  `:format`/`:caption-format`/`:scope`，无需修改 generic 元素含义或给 core 增加
  provider 名称。
- 验证：`check-eikon-cross-reference.lisp` 增至 **26/0**。测试注册临时 style
  `theorem-kind-test`，页面含两个 `:theorem` block（label `thm/a`、`thm/b`），
  检查索引 kind、`Theorem 1/2` 编号、xref 显示 `Theorem 1` 与题注前缀
  `Theorem 1.`；其余 `make test` 388/0、typesetting 6424/0、eikon 各检查与 GUI
  探针通过（既有 `check-eikon-mode` 96/1）。
- 尚未实现：block 扩展登记/导出分派/生成块入口、定理/索引/术语表 provider、
  作者对计数器与导出形态的决定。

## 10. 实施记录（2026-12-19）：EX1 第二片——block 导出的 provider 分派

- `code/eikon/export-hooks.lisp` 增加按 `(backend . block-kind)` 登记的导出器
  注册表：`register-eikon-block-exporter`、`unregister-eikon-block-exporter`、
  `find-eikon-block-exporter`；LaTeX 导出器函数签名为 `(out node book-p)`，可用
  `eikon-latex-blocks` 递归其子节点。
- `eikon-latex-block` 的未知 kind 分支先查 `:latex` 导出器；有则调用，无则保留
  原有 `%% [block ...]` 占位输出。generic 及其它内置 kind 的分派不变。
- 注册表在 `eikonal.eikon` 中定义并导出；provider 只需依赖 `eikonal.eikon`，
  不要求 core 知道 provider 名称。
- 验证：`code/export/latex-tests/latex.lisp` **15/0**。新增三项检查：临时登记
  `:latex :theorem` 导出器，确认自定义 block 输出 `\begin{customtheorem}`/正文/
  `\end{customtheorem}`；注销后登记消失；未登记时仍输出
  `%% [block THEOREM]` 占位。eikon `make test` 388/0、typesetting 6424/0、各
  eikon 检查与 GUI 探针通过（既有 `check-eikon-mode` 96/1）。
- 尚待：生成块生成器分派、具体定理/索引/术语表 provider、作者对导出形态及扩展
  登记 API 的确认。

## 11. 实施记录（2026-12-19）：EX1 第三片——生成块 provider 登记

- 新增 `code/eikon/generated-hooks.lisp`：
  `register-eikon-generated-block` / `unregister-eikon-generated-block` /
  `find-eikon-generated-block`，生成器签名为 `(document block) -> children`。
  `eikon-generated-block-kind-p` 同时识别内置与 provider 登记的 kind；
  `eikon-generated-block-p` 和保存时的 children 剥离都改用这个判断。
- `eikon-generated-block-children` 的内置 case 之后查 provider 生成器；未登记
  未知 kind 仍返回 NIL。页面写盘对任何生成块 kind 只写声明，不再写 children。
- 验证：`check-eikon-include.lisp` 增至 **52/0**。测试临时登记
  `:test-generated` 生成器，确认页面载入时生成器被调用，保存文件不含生成正文，
  注销后 kind 不再被认作生成块。`make test` 388/0、typesetting 6424/0、eikon
  各检查与 GUI 探针、export/latex tests 15/0 通过（既有 `check-eikon-mode`
  96/1）。
- 尚待：具体定理/索引/术语表 provider 实现，以及作者对生成块 schema、导出形态和
  扩展登记 API 的确认。

## 12. 实施记录（2026-12-19）：EX1 第四片——provider 默认 crossref 规格

- 新增 `code/eikon/cross-reference-hooks.lisp`：
  `register-eikon-cross-reference-kind` / `unregister-...` /
  `find-eikon-cross-reference-kind`，以及
  `eikon-effective-cross-reference-spec` / `eikon-effective-cross-reference-specs`。
  provider 可为自己的 block kind 登记默认的 `:format`/`:caption-format`/`:scope`/
  `:chapter-level`；style 中显式同 kind 规格仍优先。
- index 构建、equation 显示、`cross-reference-caption-label` 与
  display 的 object-name/number/caption-prefix 默认值统一走有效规格；内置 kind
  的 style 路径不变。
- 验证：`check-eikon-cross-reference.lisp` 增至 **29/0**。新增默认规格测试：不写
  临时 style，generic 页面中的 `:theorem` block 通过 provider 默认规格获得
  `Theorem 1/2`、显示 `Theorem 1` 与题注前缀 `Theorem 1.`；既有临时 style 覆盖
  测试继续通过。make test 388/0、typesetting 6424/0、eikon 各检查、export/latex
  tests 15/0 与 GUI 探针通过（既有 `check-eikon-mode` 96/1）。
- 尚待：具体定理/索引/术语表 provider、作者对计数规则和导出形态的确认。

## 13. 实施记录（2026-12-19）：EX1 第五片——自定义 block 的页面形式写出

- `eikonal.page` 新增 `register-block-page-form-writer` /
  `unregister-block-page-form-writer` / `find-block-page-form-writer`（按 block
  kind 键控）。provider writer 收到 block-page element，返回一个页面形式；
  `element-form` 在该 kind 有 writer 时调用它，否则保持 generic `(block ...)`。
- `collect-page-providers` 对带 writer 的块改为从 writer 返回的 form 收集 provider；
  这样写出的 `:requires` 含 provider、保存页在重新载入时能走回 provider 页面
  操作符，缺 provider 时进入占位规则。
- 验证：`check-eikon-format.lisp` 增至 **61/0**。新增临时 provider 包
  `eikonal.format-test` 与页面操作符 `theorem`、block kind
  `:format-test-theorem`、以及对应 page-form writer；检查保存页使用 provider
  形式、`:requires` 含 provider、重新载入后 block kind/body 保留。
  make test 388/0、typesetting 6424/0、eikon 各检查、export/latex tests 15/0、
  GUI 探针通过（既有 `check-eikon-mode` 96/1）。
- 尚待：具体定理/索引/术语表 provider、作者对页面语法、计数器与导出形态的确认。

## 14. 实施记录（2026-12-19）：EX2 第一个 provider——定理环境样例

- 新增独立系统 `eikonal.theorem`（`code/eikon/eikonal.theorem.asd`，源码
  `code/eikon/theorem/`），作为 provider 样例，不并入 generic；页面需要
  `:requires ("eikonal.theorem")` 且系统需由用户/包加载（不自动进默认启动）。
- 页面操作符：`theorem`、`lemma`、`definition-block`、`proof`。core 已占用
  `definition`（definitions 段），所以定义 block 的页面操作符用
  `definition-block`，避免页面命名空间冲突。四个 block kind 为
  `:theorem`、`:lemma`、`:definition`、`:proof`；属性支持 `:title` 与 `:label`。
- 默认编号（provider 登记）：定理/引理/定义各自独立计数器
  （`Theorem ~d`/`Lemma ~d`/`Definition ~d`），`:proof` 无编号；前缀由
  provider 的 `typeset-block-prefix :around` 生成（`Theorem 1.`，可附标题），
  正文仍走 generic block 排版。编号/交叉引用/题注统一走 EX1 注册表。
- 页面形式 writer 与 LaTeX 导出器都由 provider 注册：保存写出
  `(theorem ...)`/`(lemma ...)`/`(definition-block ...)`/`(proof ...)` 并让
  requires 含 `eikonal.theorem`；LaTeX 暂以粗体标签 + 子块正文输出（不假装
  已支持 `\newtheorem` 环境，作者可后续决定）。
- 验证：新增 `code/eikon/tests/check-eikon-theorem.lisp` **7/0**：页面操作符
  构造 5 个 block、独立计数、布局前缀/标题、无编号 proof 的 `Proof.`、页面
  形式保存与 requires、重新载入保留属性、LaTeX 导出标签与正文。
  其余既有 `make test` 388/0、typesetting 6424/0、各 eikon 检查、export/latex
  tests 15/0 和 GUI 探针保持不变（既有 `check-eikon-mode` 96/1）。
- 仍待作者确认：定理/引理/定义计数是否共享、proof/QED 形态、页面语法与
  `definition-block` 命名、LaTeX 是否改用 theorem 环境、索引/术语表 provider
  的模型。

## 15. 实施记录（2026-12-19）：EX1 第六片 + EX3 主题索引 provider 样例

- EX1 新增 inline object 导出器注册表（`register/unregister/find-eikon-inline-object-exporter`，
  键 `(backend . object-kind)`）；LaTeX inline 导出在未知对象上先查该表，再退回
  `%% [object ...]`。这使得 provider 可以让自己的不可见 inline 标记在 LaTeX 中不产生
  占位注释。
- 新增独立系统 `eikonal.thematic-index`（`code/eikon/eikonal.thematic-index.asd`，
  源码 `code/eikon/thematic-index/`），仍是 opt-in provider：
  - `index-term` page operator 造不可见的 `index-entry` inline 对象（`:index-entry`，
    空 metrics/draw、空纯文本投影）；`thematic-index` page operator 造
    `:thematic-index` 生成块。
  - 生成器扫描文档中的 index-entry，按 sort-key/term 去重排序，生成段落 children；
    注册为 generated block 并让保存只写声明。
  - 页面形式 writer 输出 `(thematic-index)`，inline 对象的 make-load-form 输出
    `(index-term ...)`，requires 包含 `eikonal.thematic-index`；LaTeX block exporter
    输出 itemize，inline exporter 对 `:index-entry` 返回空串。
- 验证：新增 `code/eikon/tests/check-eikon-thematic-index.lisp` **6/0**：三个标记
  对象、排序去重 `("Alpha" "Beta")`、空纯文本投影、保存 provider 形式/requires、
  重新载入再生成、LaTeX 列表且无 index-entry 占位；另 `check-eikon-theorem` 7/0、
  make test 388/0、typesetting 6424/0、eikon 各检查、export/latex tests 15/0、
  GUI 探针通过（既有 `check-eikon-mode` 96/1）。
- 仍待作者确认：索引源码语法、排序/大小写/合并规则、跨 include、页码/锚点、是否
  走外部 LaTeX index、术语表模型；当前样例不含页码链接，术语表 provider 未做。

## 16. 实施记录（2026-12-19）：EX4 术语表 provider 样例

- 新增独立系统 `eikonal.glossary`（`code/eikon/eikonal.glossary.asd`，源码
  `code/eikon/glossary/`）：采用“语义块/定义列表”候选模型，而不是行内项汇总。
  - 页面操作符 `glossary`（包含条目 children）与 `glossary-entry`（`term` 参数 +
    释义 children）；block kind `:glossary` / `:glossary-entry`，条目保存 `:term`
    属性。
  - provider 的 `typeset-block-prefix :around` 在条目第一段前加 term；页面形式
    writer 输出 `(glossary (list (glossary-entry ...)))`，让 requires 包含
    `eikonal.glossary`。
  - LaTeX block exporter：`:glossary` 输出 `description` 环境，`:glossary-entry`
    输出 `\item[term]` 与释义。
- 验证：新增 `code/eikon/tests/check-eikon-glossary.lisp` **6/0**：页面操作符
  构造语义块/条目、term 属性、版面 term 与释义、保存 provider 形式/requires、
  重新载入保留 term、LaTeX description 与条目。另既有 theorem 7/0、thematic-index
  6/0、make test 388/0、typesetting 6424/0、各 eikon 检查、export/latex tests
  15/0、GUI 探针通过（既有 `check-eikon-mode` 96/1）。
- 仍待作者确认：术语表采用语义块还是行内术语汇总、term/释义排序与首次出现链接、
  跨 include 与 LaTeX 形态；当前样例不排序、不自动链接。

## 17. 实施记录（2026-12-19）：EX1 补记——crossref 共享计数器

- `register-eikon-cross-reference-kind` 增加可选 `:counter`：provider 可让多个
  kind 共享一个计数序列而各自保留 `:format`/`:caption-format`。
  `cross-reference-next-number` 以 spec 的 counter key 增量；
  `cross-reference-new-chapter` 也按该 key 重置 `:scope :chapter` 的计数器。
- 验证：`check-eikon-cross-reference.lisp` 增至 **30/0**：临时 theorem/lemma
  共享 `:shared-theorem` 计数器，按页面顺序得到 `Theorem 1`、`Lemma 2`、
  `Theorem 3`。其余 make test 388/0、typesetting 6424/0、三个 provider 样例、
  export/latex tests 15/0 与 GUI 探针通过（既有 `check-eikon-mode` 96/1）。
- 仍待作者决定定理/引理/定义是否在正式 provider 中使用共享计数器；当前
  `eikonal.theorem` 样例仍用各自独立计数，核心已具备两种配置能力。

## 18. 实施记录（2026-12-19）：provider 实框样张与载入事务修复

- 新增 `dev/probes/check-de1.4-provider-visual.lisp`，在离屏 editor frame 打开
  同时包含 theorem/lemma/definition/proof、主题索引标记与生成块、术语表条目的
  页面。检查顶层 7 个节点的 kind 顺序 `(:theorem :lemma :definition :proof
  :paragraph :thematic-index :glossary)`、生成的索引条目 `("Alpha" "Zeta")`（源
  页面为 Zeta/Alpha）、无缺字，检查定理/证明/术语表前缀进入实框版面，并写出
  `.scratch/de1.4-provider-visual.ppm`；probe **7/0**（前缀冲突修复见 §19）。
- 实框打开发现并修复：在命令事务（例如当前聊天/文本缓冲区）中打开另一个
  `.eikon` 页时，`eikon-document-load` 的生成块更新会在新文档上开启事务，被
  document 层的跨文档事务防嵌套拒绝。`eikon-document.lisp` 新增
  `%call-with-load-transaction`：外层事务属于别的文档时用
  `call-with-document-transaction-suspended` 挂起，再让新文档更新/提交自己的
  生成块；外层不存在或属于本文档时照常运行。
- 回归：`check-eikon-thematic-index.lisp` 增至 **7/0**，在另一个文档的外层事务
  中加载含生成索引块的页面，不再触发跨文档事务错误。
- 现有基线：make test 388/0、typesetting 6424/0、theorem 7/0、thematic-index
  7/0、glossary 6/0、eikon 各检查、export/latex tests 15/0、GUI 与 MF1 探针通过
  （既有 `check-eikon-mode` 96/1）。
- 仍待作者确认：provider 的页面语法、计数/排序/链接策略、LaTeX 形态与实框样张
  的视觉验收。

## 19. 实施记录（2026-12-19）：block 前缀 provider 注册表

- 实框样张发现：theorem 与 glossary 两个 provider 都对
  `eikonal.document:block` 定义了 `typeset-block-prefix :around`；后加载的
  provider 会替换前一个同 specializer/qualifier 的方法，结果同时加载两者时
  theorem/lemma/definition/proof 前缀消失（只保留 glossary 前缀）。
- 新增 `code/eikon/prefix-hooks.lisp`：`register-eikon-block-prefix` /
  `unregister-eikon-block-prefix` / `find-eikon-block-prefix` 按 block kind 登记
  前缀函数 `(node context)`。core 的 `typeset-block-prefix` 主方法处理完 caption/
  front-matter 后，对未知 kind 再查注册表；provider 不再共用 block 类上的
  :around 方法。
- `eikonal.theorem` / `eikonal.glossary` 改为注册前缀函数；定理前缀在标题/编号后
  补两个空格，使实框里前缀与正文有间隔。theorem 测试增加
  `Theorem 1.  Title A  Body A`、`Proof.  Body P` 断言。
- 新增 `code/eikon/tests/check-eikon-provider-prefixes.lisp`：同时加载三个
  provider，检查 theorem 与 glossary 前缀同时在 fixed-metrics 版面、注册表条目、
  组合页面保存重开与组合页面 LaTeX 导出；**4/0**。实框 provider visual 增至
  **7/0**，截图更新。
- 基线：make test 388/0、typesetting 6424/0、math 678/0、eikon 各检查、
  export/latex tests 15/0、GUI/MF1 探针通过（既有 `check-eikon-mode` 96/1）。
