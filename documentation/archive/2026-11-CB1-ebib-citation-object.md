# CB1 · `.eikon` 文档与 ebib 的引用联动（citation 对象）

> 状态：**completed**（2026-11-26 P1/P2 闭环落地；P3 仅有查询基础，P4 未开工；
> P4 的引用系统部分已转 [XR1](../tasks/XR1-document-references.md) X4）。
> 目标：`.eikon` 页面里能插入、显示、打开、汇总 ebib 文献引用，**不经过 LaTeX**。
> 范围：`eikonal.eikon` 的 `.eikon` 文档 + `eikonal.ebib`；不含
> `eikonal.latex` 的 `\cite` / `.bbl` / citation backend 路径。
> 规则：按 [tasks/README.md](../tasks/README.md) §0；同一时间只开一个改共享文件的窗口。

## 0. 现状（2026-11-26）

- `eikonal.eikon` 里没有任何 citation / bibliography / ebib 代码；`.eikon` 节点只有
  text / 公式 / 图片 / 链接 / 嵌入文档 / block（见 [eikon-mode.md](../eikon-mode.md)）。
- ebib 列表的引用插入（`ebib-insert-citation` → `*Ebib*` 按 `c`）最终走
  `insert-characters`，插的是普通文本；对 tree document 只能得到字面字符串，拿不到
  结构化引用（[eikonal.ebib/ui/commands.lisp](../../../eikonal.ebib/ui/commands.lisp)）。
- `code/gui/clim-esa/document-surface-hit-test.lisp` 的 `%typeset-link-at` 只把
  `:link` 当可打开对象；其它实现了 `document-object-link-target` 的对象不参与
  hover / 链接查询（`C-c C-o` 仍能工作，因为它按光标取任意行内对象后调 `open-link`）。
- 页面头打开时只保留 `eikonal-use`；`insert-document` 展开页面元素后页面对象被丢弃
  （`code/gui/clim-esa/files.lisp`），所以**页级元数据活不过一次编辑/保存**。这是
  v1 把文献来源放在 `:bibliography` 块 attributes、而不是页头的原因。

## 1. 目标与非目标

**目标**

- `.eikon` 里插入 citation 行内对象，只存 key；保存/重开无损；
- 显示 author-year（单/多 key、pre/post），缺库/缺 key 明确降级；
- 三条入口都接通 ebib：文档里插入、ebib 列表按 `c` 插入、`C-c C-o`/点击打开条目；
- 能列文档引用、生成参考文献视图、从条目反查引用位置。

**非目标（本任务不做）**

- LaTeX `\cite` / `.bbl` / `:latex` backend（`eikonal.latex` 的事）；
- 执行 `bibtex` / `biber` / `.bst`；
- numeric 编号风格（P4；author-year 先落地）；
- Markdown `[@key]` 语法（P4 以后，走 inline resolver）；
- 把完整文献条目复制进 `.eikon`（只存 key，显示时查 ebib）。

## 2. 架构与依赖

新增独立系统 `eikonal.ebib.page`（ebib 仓库），照 `eikonal.link` / `eikonal.image`
的对象插件模式：

```text
eikonal.eikon ──(页面构造器由 provider 注册)──▶ eikonal.ebib.page ──▶ eikonal.ebib (core)
        ▲                                              │
        └──────── eikonal.api / editor.api / clim ◀─────┘
eikonal.ebib.ui（列表/条目编辑，入口系统）──依赖──▶ eikonal.ebib.page
```

- `eikonal.ebib.page`：对象数据、度量/绘制/presentation、页面构造器、文档命令；
  依赖 `eikonal.ebib` + `eikonal.api` + `eikonal.editor.api` + `eikonal.clim`
  + `eikonal.document`（与 `eikonal.link` 的 asd 同型）；
- `eikonal.ebib.ui`：依赖 page，负责「列表按 `c` 插入结构化引用」「点引用打开条目」
  这些需要列表/条目 UI 的动作；page 不反向依赖 ui；
- `eikonal.eikon` **不改依赖**，只通过已有的 page operator / document object 机制
  认识新对象；`eikonal.latex` 不受影响；
- 清单 `eikonal-package.sexp` 的 `:systems` 增加 `"eikonal.ebib.page"`，入口仍是
  `eikonal.ebib.ui`。

## 3. 数据模型

```lisp
(eikonal.ebib.page:make-citation
 :keys '("knuth1984")          ; 一个或多个 key
 :pre  nil                     ; "see" 之类的前置文字
 :post nil                     ; "p. 3" 之类的后置文字
 :form :parenthetical)         ; :parenthetical "(Knuth 1984)" / :textual "Knuth (1984)"
```

- 一个对象承载多 key（`\citep{a,b}` 的语义）；不做「一 key 一对象」；
- 只存 key / pre / post / form；**不存** author/year/title 或任何解析结果；
- `make-load-form` 写 `(eikonal.ebib.page:make-citation :keys ("knuth1984") ...)`；
- `eikonal.page:define-page-operator 'make-citation :provider :eikonal.ebib.page`；
  `eikonal-requires` 自动推导；没装 page 系统的编辑器读到未知构造器 → 现有
  `placeholder-object`，源码保留、只读打开；
- `register-document-object-kind :citation "eikonal.ebib.page"`
  `:capability :inline.object`（eikon-mode 现有 capability 就够，不改 eikon）。

**拒绝的替代**：用 `link-object` + `ebib:key` URL（label 会过期、多 key/pre-post/
风格都塞不下）；用 text-run 的 `:link` 属性（无法整体点击/编辑、无对象身份）。

## 4. 显示与解析

渲染规则（先写进实现与测试，词条格式不再临时改）：

- 默认 author-year：`Knuth 1984`；多 key 用 `; ` 分隔；
- `:parenthetical` → `(Knuth 1984)`；`:textual` → `Knuth (1984)`；
- `:pre` / `:post` 按固定规则放括号内外（例：`(see Knuth 1984, p. 3)`）；
- 解析顺序：`ebib:*default-database*` 的 `find-entry`（hash 查找，draw 时现查）→
  未命中显示 `[knuth1984?]`（warning face），对象保留；
- 纯文本投影 `document-object-plain-text` 返回同一可读文本，复制/搜索/聊天可见；
- author 取 family name（逗号前 / `and` 分隔 / 多人先 `et al.`），先放 page 层做
  启发式，稳定后再考虑下沉到 ebib core 的 `entry-author-year-label`。

**数据库绑定（v1 决策）**：引用只解析当前 ebib 会话的 `*default-database*`。
文档不自动读 `.bib`；`bibliography-load` 按 `:bibliography` 块的 `:sources` 把文件装进
会话。可移植性（页级声明、打开即加载）留到后续版本，理由见 §0 的页头限制。

## 5. 插入

**两条路径，共用同一个对象构造函数。**

1. 文档侧：`M-x citation-insert` 在光标处读 key（逗号分隔，TAB 用
   `ebib:all-entries` 的 key 补全），构造对象并 `insert-document-object`。
2. ebib 列表侧：`M-x ebib-insert-citation` 从文档发起 → 列表按 `c`：
   - 目标是 tree document 且 `:citation` kind 已注册 → 调用 page 的
     `insert-citation-into-buffer`，插对象，**跳过 backend 提示**；
   - 否则维持现有 `:plain`/`:latex` 文本插入（`.tex`、纯文本缓冲不受影响）。
   - 如有需要，照 `eikonal.link` 的 `*link-node-maker*` 加
     `*citation-inserter*` 钩子；v1 由 ui 直接调用 page 函数即可。

记目标时建议同时记 `:ebib-return-point`，列表里按 `c` 回到原光标插入；多选条目留到
P3（先用 `citation-edit` 改多 key）。

## 6. 打开与编辑

- `citation-object` 实现 `document-object-link-target`；page/ui 给 `open-link` 加方法：
  单 key 打开条目编辑器，多 key 打开 `*Ebib*` 并定位第一条；
- `C-c C-o` 走现有 `document-surface-open-link-at-point`，只要 `open-link` 方法存在
  就通；只读页面 `inline-object-click` 直接打开，可编辑页面照 link 习惯点击只放光标；
- `M-x citation-edit`：迷你缓冲改 keys/pre/post/form，**替换整个 inline-object 节点**
  （`document-replace` / 等价事务），保证 undo/redo 与 dirty；
- P2 把 `%typeset-link-at` 的 `(eq kind :link)` 改成「对象有
  `document-object-link-target` 即可打开」，让 hover/链接查询也认引用（核心一行，
  通用扩展点，不做 ebib 特判）。

## 7. 参考文献视图与块

- P3：`M-x bibliography-show` 扫描文档引用，生成只读 `*Bibliography*` 文档
  （按首次引用顺序或 author-year），可复制/打印，不污染正文；
- P4：`M-x bibliography-insert` 插入普通 `:bibliography` 块，children 为生成文本，
  attributes 记 `(:generated t :sources ("refs.bib") :style :author-year)`；
  `M-x bibliography-update` 原地重建 children。块活得过保存/重开，`sources` 是
  `bibliography-load` 的依据；
- 不把块做成动态渲染：现有排版面按普通节点流处理块，动态内容要么加布局特化（贵），
  要么每次 draw 遍历整篇（慢且无文档上下文）。生成块 + 显式 update 是当前架构里
  最省的做法。

## 8. 反查

- `citations-in-document`：纯查询，返回 `(:index :keys :object)`，与 link 的
  `links-in-document` 同构；
- `M-x ebib-citations-in-open-documents`（P4）：扫当前打开文档，列出引用该 key 的
  文档与位置，跳过去选中对象；
- `bibliography-load`（P3）：把 `:sources` 装进当前会话，`[key?]` 立刻变 Author Year。

## 9. 失败与兼容

- 缺 provider：placeholder，页面只读，保存逐字保留；
- 缺 key：`[key?]` + warning face，不删对象；
- 缺 `.bib`：引用显示 key，`bibliography-load/show` 明确报错；
- 多库重 key：`find-entry` 按加载顺序取第一个（与 ebib 列表一致），后续可加诊断；
- 老编辑器：未知构造器 → placeholder，不崩；
- 保存：页面写回构造名，requires 自动带 `eikonal.ebib.page`。

## 10. 分阶段与出口判据

| 阶段 | 内容 | 出口判据 | 状态 |
| :--- | :--- | :--- | :--- |
| P1 | 对象数据 + page 构造器 + author-year 渲染 + plain text + missing | headless 对象/格式化测试；页面写读往返；缺 page 系统时 placeholder 且保存字节不变 | **完成**（`check-ebib-page` 40 项） |
| P2 | `citation-insert` / `citation-edit`、列表按 `c` 结构化插入、`C-c C-o`/点击打开、hit-test 一行泛化 | offscreen：文档插入→保存→重开→打开条目；undo/redo；`.tex` 文本插入路径回归不变 | **完成**（`check-ebib-ui` 23 项，含 13 项既有检查） |
| P3 | `citations-in-document`、`bibliography-show`、`bibliography-load` | 扫描顺序正确；只列被引条目；load 后 key 解析成功 | **部分**：`citations-in-document`（含块内路径）+ key 补全已落地；`bibliography-show`/`bibliography-load` 未做 |
| P4 | 文档内 `:bibliography` 生成块 + update；numeric；反查；Markdown resolver | 生成块重建保位置；编号稳定；反查可跳转 | 未开工 |

> 2026-11-26：P4 的**引用系统部分**（numeric 编号、`:bibliography` 生成块、反查、
> 导出投影）已并入 [XR1-document-references.md](../tasks/XR1-document-references.md) 的 X4
> （文献引用与参考文献块）。ebib 仍拥有 citation 对象、条目、数据库、插入/编辑/
> 打开与 author-year 标签；P3 的 `bibliography-show`/`bibliography-load` 仍归 ebib
> 的后续窗口，Markdown resolver 仍不在 XR1 范围。

## 11. 文件所有权（预计）

- ebib 仓库：`eikonal.ebib.page.asd`、`page/*.lisp`、`eikonal.ebib.ui.asd`、
  `ui/commands.lisp`（结构化插入）、`ui/packages.lisp`（如需）、
  `eikonal-package.sexp`、`tests/check-ebib-page.lisp`、`tests/check-ebib-ui.lisp`；
- eikonal 仓库：`code/gui/clim-esa/document-surface-hit-test.lisp`（P2 一行）、
  本任务文件、`documentation/README.md` 与 `documentation/tasks/README.md`；
- **不动**：`eikonal.eikon/*`、`eikonal.latex/*`、`eikonal.ebib` 核心的 API 语义
  （core 只被依赖，不加 CLIM）。

## 12. 待定（默认值）

1. 数据库绑定：v1 用会话库（默认）；页级声明/打开即加载留到后续（需核心通用页属性）。
2. 风格：author-year 默认；numeric 放 P4。
3. 多 key：一个对象承载多 key（默认）；ebib 列表多选留到 P3。

## 13. 验证清单

- headless：对象构造/`make-load-form`、author-year 单/多/缺 key、plain text、
  页面写读往返、placeholder 保存不变；
- offscreen frame：`citation-insert`、列表 `c` 插入、`C-c C-o`/点击、`citation-edit`
  undo/redo、保存重开；
- 回归：ebib core 65、ebib UI 现有 10 项、eikonal quick 门禁；`.tex` 的
  `ebib-insert-citation` 仍走文本 backend；
- 文档：`make docs`（eikonal）与 ebib 的 `make test` 全绿。

## 14. 结果

P1/P2 闭环（2026-11-26）。README 表里的出口判据「插入→显示→打开→保存重开」已达到；
P3/P4 未做。

**改动文件**

- `eikonal.ebib`：新增 `eikonal.ebib.page.asd`、`page/{packages,objects,render,commands}.lisp`；
  `eikonal.ebib.ui.asd` 依赖 page；`ui/commands.lisp`（结构化插入、返回页面、
  `*citation-opener*`、`ebib-reveal-entry`）；`ui/ebib-mode.lisp`（列表目标记
  buffer 或 document session）；`eikonal-package.sexp`；`tests/check-ebib-page.lisp`；
  `tests/check-ebib-ui.lisp`；`README.md`、`docs/design.md`。
- `eikonal`：`code/gui/clim-esa/document-surface-hit-test.lisp` 一行（对象有
  `document-object-link-target` 就算可打开）；本任务文件与任务索引。
- **没有动** `eikonal.eikon/*`、`eikonal.latex/*`、ebib 核心语义。

**实现要点**

- `citation-object` 只存 keys/pre/post/form；`make-load-form` 写
  `(eikonal.ebib.page:make-citation :keys (list …) …)`，页面写端自动把
  `eikonal.ebib.page` 写进 `eikonal-requires`；未加载 page 系统的编辑器读到它仍是
  placeholder，保存逐字保留。
- author-year 复用了 ebib 核心公开的 `entry-summary`（没有按设计稿在 page 层再写一份
  family-name 启发式）：显示规则与 ebib 列表/导出同源。叙述式 `Knuth (1984)` 由
  summary 拆 author/year 得到；全部 key 都缺时显示 `[key?]` 不套括号。
- 插入统一走 `SESSION-EDIT :INSERT-OBJECT`（tree document）或
  `INSERT-NODES-AT-CURSOR`（buffer 变体），插入进事务、undo/redo/dirty 照常。
- `citation-edit` 按 link 的对象编辑协议原地改字段并 `NOTE-DOCUMENT-OBJECT-EDIT`
  记撤销，而不是替换整个节点：效果相同（一个 undo 步、dirty、重排版），少一次
  对象身份变更。设计稿 §6 的「替换节点」是本条的实现替代。
- 打开：page 只提供 `*CITATION-OPENER*` 钩子 + `open-link` 方法；ui 装钩子，
  单 key 打开 `*Ebib*` 并定位条目（多 key 定位第一个）。列表按 `c` 插入后自动回到
  原页面/光标；`q` 同样按 buffer 或 session 返回。
- `citations-in-document` 按文档顺序扫描（含块内引用，带 `:path`）。

**验证（命令与数字）**

| 命令 | 结果 |
| :--- | :--- |
| `sbcl --non-interactive --load tests/run-tests.lisp`（ebib core） | 65 checks, 0 failures |
| `sbcl --non-interactive --load tests/check-ebib-page.lisp`（SDL offscreen） | 40 项，0 失败 |
| `sbcl --non-interactive --load tests/check-ebib-ui.lisp`（SDL offscreen） | 23 checks, 0 failures |
| `./dev/check-all.sh --quick`（eikonal） | `=== CHECK-ALL-OK ===` |
| `cd eikonal.eikon && make test` | 4 个脚本全 PASS（39/95/16/28） |

`.tex`/纯文本的 `ebib-insert-citation` 路径：代码仍走 `ebib-insert-text-citation`
（citation backend 提示与文本插入未改）；本轮没有可自动化的 `.tex` 窗口脚本，
由读代码确认分支未变。

**遗留 / 未做**

- P3 的 `bibliography-show`（只读 `*Bibliography*` 视图）与 `bibliography-load`
  （按 `:sources` 装库）未做；P4（生成块、numeric、反查、Markdown resolver）未开工。
- 多 key 在 ui 里只定位第一个 key；多选插入留到后续。
- 移动列表光标现在同时同步 buffer point 与 surface session caret
  （`EBIB-MOVE-LIST-CURSOR`），`n`/`p`/打开条目都走它。
