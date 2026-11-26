# BK1 · eikon style 分层与书籍规模

> 状态：**completed**（2026-11-26，窗口判据 P0–P2 已达到：守卫/脏标记/autosave/
> 载入去重、style 基础设施 + generic、include/生成块/骨架/按块脏集合；P3–P5 是后续
> 工作，见 §6 与 §10 边界）。
> 目标：把 `.eikon` 从“单页小文档”扩到“书”，且能力是**文档内在**的：
> 机制进格式/文档模型，形态由 style 解释；`eikonal.eikon.generic` 与
> `eikonal.eikon.book` 是同一 checkout 下的两个 style 系统。
> 范围：`.eikon` 页面、`eikonal.document` 的块/位置、`eikonal.typesetting` 的编号、
> `eikonal.eikon` 的命令与 mode；不含屏幕分页视图与 20MB+ 单文件承载
> （已拆到 [EL1](EL1-eikon-large-files.md)）。
> 约束：不新开顶层包/checkout；不升 `.eikon` 页面版本；四条设计取舍已定（§2.6）。
> 相关：[eikon-mode.md](../eikon-mode.md)、[document-model.md](../document-model.md)、
> [roadmap.md](../roadmap.md)、[platform-roadmap.md](../platform-roadmap.md)、
> [typesetting.md](../typesetting.md)、[autosave.md](../autosave.md)、
> [CB1](CB1-ebib-citation-object.md)。能力事实以 [status.md](../status.md) 为准。

## 0. 一句话

`.eikon` 文档自带层级词表、include 块、生成块和页头字段；style 只决定这些层级怎么叫、
怎么编号、怎么排版。book style 因此既能“一章一文件”，也能“整本一个文件”。

## 1. 现状（2026-11-26）

- 一个 `.eikon` 页面一棵树；打开整份读入、整篇排版；没有 style 概念，标题层级写死在
  排版器里（1–6、`1` / `1.1`）。
- 大页成本是 O(文件)，且排版是内存大头（2026-11-26 本机探针，SBCL 2.6、1GB 堆、
  固定度量；不是项目基准）：
  - 4.2MB 页面：载入 214ms、`modified-p` 197ms、保存 469ms、首次排版 520ms；
  - 10MB 单段：首次排版 1193ms，编辑后进程 RSS 约 737MB；
  - 20MB 级（单段或 5 万段）：排版阶段 `Heap exhausted`，进程退出。
- `embedded-document` 只是行内只读引用；没有章节容器、跨章编号、TOC/标题页，
  也没有 include 的懒加载与按块保存。
- 页级元数据在编辑后会丢（[CB1](CB1-ebib-citation-object.md) §0 记录）：标题页/书信息
  没有可靠落脚处。

## 2. 设计

### 2.1 三层职责

| 层 | 拥有什么 | 不该知道什么 |
| :--- | :--- | :--- |
| **格式 + 文档模型**（`eikonal.eikon` 内核、`eikonal.document`） | `.eikon` 页面语法、页头字段注册表、层级词表、`:include` 块、生成块声明、稳定 id、include 路径解析、脏标记、编号原语、按块保存 | 不知道“book”“chapter”这些叫法 |
| **style**（`eikonal.eikon.generic`、`eikonal.eikon.book`…） | 层级→名称/标签的映射、编号格式、TOC 深度、标题页字段、版式、结构命令、导出映射、契约版本 | 不拥有存储格式，不改页面 codec |
| **mode**（`eikon-mode`） | 键位、编辑能力、光标语义；按 style 附加命令和能力 | 不定义文档结构 |

“章内容放其他路径 / 写在同一文件”是**格式机制**（`:include` 的两种存储），不是某个
style 的特权；“第 3 章 / 3.1 / 附录 A”是 **book style 的解释**。

### 2.2 结构词表

- **层级 = heading 的 level**（1–6）。generic 直接显示为标题；book 把 1 解释成章、
  2 解释成节、3 解释成小节。结构是同一份；切换 style 只换标签/编号/版式，不重写树。
- **`:role` 是可选语义标签**（如 `:part` / `:appendix` / `:front`），由 style 解释；
  level 仍是层级的唯一权威。第三方的 thesis/slides 可以只用 role 扩展，不新增块种类。
- **`:include` 块是唯一的内容容器**：`:path` 指向外部 `.eikon`，children 是加载后的
  正文；没有 `:path` 就不是 include——内联章节就是“heading + 后续节点”，不需要容器。
- **生成块**：`:toc`、`:title-page` 只存声明和字段引用，内容由 style 从大纲/页头算出，
  不落盘，也不参与“改没改”比较。
- **块种类是开放词表**：未知 kind/属性按普通块保留，读写不丢。但影响存储形态的
  `:include` 与生成块必须由核认识，否则旧版本保存会把 include 摊平、把 TOC 实体化。

### 2.3 章节内容的两种存法

| 存法 | 页面形态 | 行为 |
| :--- | :--- | :--- |
| 内联（像 PDF） | heading + 后续节点 | 整本一个文件；受页面预算约束 |
| 外置（像 `\include`） | `(make-block-page :include '() :attributes (:path "03.eikon" …))` | 打开时懒加载；保存写回各自文件；父页只写引用 |

- 路径相对**包含它的文件**解析（`*default-pathname-defaults*` 的既有绑定方式）。
- 允许循环检测：加载栈里已有同一路径 → 该块进 `:cycle` 占位，不阻断整本书打开。
- 缺文件 → 块级占位 + 原因；**不让整本书只读**（与页面级 placeholder 不同：一个丢章
  的书仍要能编辑其它章）。这与 §6 的“未知 style 只读”是两条不同策略，必须写进测试。
- include 粒度：book v1 只允许章级（见 §2.6 第 2 条）；核心允许嵌套，style 用命令层
  限制，读入保持宽容。

### 2.4 style 解释什么

- **编号**：level→计数器/格式/重置；TOC、正文、导出共用同一份编号结果，绝不各算各的。
- **大纲**：哪些 level 计入、TOC 深度、条目文字（章号 + 标题）。
- **标题页**：用哪些页头字段、字段缺省怎么降级。
- **版式**：纸张/边距/页眉页脚；先只服务导出，屏幕分页视图另行立项。
- **命令**：结构插入/升降级/上下章/大纲面板；同一键位在不同 style 下解析到不同命令。
- **能力**：mode 能力是基集，style 追加（例如 `:book.outline`、`:book.include`）。

### 2.5 页头与字段

页头继续用 `;;; eikonal-<名>:` 行，新增通用字段注册表：

```text
;;; eikonal-version: 1
;;; eikonal-style: book
;;; eikonal-style-version: 1
;;; eikonal-title: ...
;;; eikonal-author: ...
```

- 已知字段按注册类型读入；**未知 `eikonal-*` 字段原样保留**，旧编辑器保存新字段不丢。
- 字段由 document 持有并写回；这是 CB1 与 BK1 的共用前置（现在页级元数据活不过一次编辑）。
- 三个版本分开：页面格式 `eikonal-version`（仍为 1）、style 契约 `:contract`（整数）、
  style 包版本 `eikonal-style-version`（页面可声明期望范围）。

### 2.6 四条取舍（2026-11-26 定）

1. **层级模型**：统一 heading level + style 映射；不按 style 造专用块名。
2. **include 粒度**：book style 只允许章级；核心机制允许嵌套，但 book 的命令与校验
   只暴露章级。
3. **生成块**：只存声明；TOC/标题页内容不写进文档、不参与“改没改”比较。
4. **切换 style**：只换解释、不重写树；目标 style 表达不了当前内容时提示，不静默改文档。

## 3. Style 契约 v1

### 3.1 数据

| 字段 | 含义 | generic | book |
| :--- | :--- | :--- | :--- |
| `:name` / `:system` | 注册名与所属系统 | `"generic"` | `"book"` |
| `:contract` | 契约版本，核心声明支持区间 | 1 | 1 |
| `:extends` | 继承的 style | — | `"generic"` |
| `:levels` | level → `(:name :label :toc :numbered)` | 1–6 | 1=章 2=节 3=小节 |
| `:roles` | role → 覆盖的标签/编号行为 | 空 | 预留（part/appendix） |
| `:numbering` | 计数器、格式、重置、附录/罗马 | `1`、`1.1` | `第 3 章`、`3.1`、`A.1` |
| `:toc` | 深度、条目格式、是否带链接 | 关闭 | 2–3 层 |
| `:title-page` | 使用哪些页头字段 | 无 | title/author/date/edition |
| `:includes` | 允许的 level/粒度/路径基准/循环策略 | 关闭 | 章级，相对包含文件 |
| `:page` | 纸张/边距/页眉页脚 | 无 | A4 等 |
| `:exports` | 后端映射（LaTeX/PDF/HTML…） | article | `book` + `\include` |
| `:commands` | 结构命令与键位 | 插入标题 | 章/节/TOC/标题页/上下章 |
| `:capabilities` | 追加的 mode 能力 | 空 | 书级能力 |
| `:hooks` | 特殊编号、TOC 条目、标签渲染 | 默认 | 可选 |

### 3.2 注册、继承与加载

```lisp
(define-eikon-style "book"
  :contract 1
  :system "eikonal.eikon.book"
  :extends "generic"
  :levels '((1 :name "章" :label "第 ~d 章" :toc t)
            (2 :name "节" :label "~d.~d" :toc t)
            (3 :name "小节" :label "~d.~d.~d" :toc nil))
  :numbering '((1 "~d") (2 "~d.~d") (3 "~d.~d.~d"))
  :toc '(:depth 2)
  :includes '(:levels (1) :relative-to :document)
  :exports '((:latex :class "book" :include t)))
```

- style 是数据 + 少量 CLOS 钩子；契约版本由内核声明支持区间。
- 系统布局照 `eikonal.clim` 的多系统仓库惯例：
  `eikonal.eikon/generic/eikonal.eikon.generic.asd`、
  `eikonal.eikon/book/eikonal.eikon.book.asd`；`eikonal-package.sexp` 的 `:systems`
  增加两项，入口仍是 `eikonal.eikon`。
- 新 style = 新系统 + 包清单一项，核心零改动；`thesis → book → generic` 可以只做继承。
- 未加载但页头声明了的 style：**只读打开 + 明确提示**，保存原样保留 style 头；
  提供 `M-x eikon-load-style`（按 `eikonal.eikon.<name>` 约定）加载后重开。
- 没有任何 style 的旧页按 `generic` 解释并规范写入 `;;; eikonal-style: generic`。
- 内核保留一个最小 `plain` fallback（无编号、无结构命令），只在 generic 未注册时用于
  打开/编辑；它不写进页头，也不作为推荐配置。

### 3.3 编号与 TOC

- 编号算法进 `eikonal.typesetting`，由 style 规格驱动（现有 `%section-number-table`
  写死 1–6 的做法要泛化），数字→标签走 style 的格式化规则。
- 未加载的 include 用“只解析、不排版”的标题骨架参与 TOC/编号；加载后替换为真子树，
  同一份提取代码，不做第二套扫描器。
- TOC 是生成块；导出时由 style 决定是否带页码/链接。

## 4. 格式与文档机制

### 4.1 include 块

- 读：创建 `:block :include`，`children` 延迟；状态 `:unloaded/:loading/:loaded/:missing/:cycle`。
- 写：`(make-block-page :include '() :attributes …)`，绝不把正文摊进父页。
- 存：父页原子写引用；include 自己的文件原子写正文；只写脏块。
- 载入预算：默认只加载“当前可见/刚打开”的 include，其余保持骨架；超预算按 LRU 卸载
  干净块（有改动/有长历史的不卸载）。

### 4.2 生成块

- `:toc` 属性：`:depth`、`:title`；`:title-page` 属性：字段映射。
- 只读块：不能就地编辑内容，改字段走页头/属性。
- 保存只写声明；“改没改”只比较声明与字段，不比较生成内容。

### 4.3 脏标记与保存

- 事务记录受影响的顶层块；`document-modified-p` 看脏集合，而不是重算整页形式
  （P0 的脏标记改造）。
- 保存：脏 include → 各自文件；父页结构/生成块/内联内容变化 → 父页。
- 自动保存：include 与父页各自快照；恢复时按路径对账（[autosave.md](../autosave.md)）。

### 4.4 单一可写文档

- 同一路径在同一 frame 只允许一个可写文档；第二次打开 → 只读视图或切到已有书 +
  定位到该 include。
- 外部改动按 mtime/size 检测，保存前提示，不静默覆盖。

### 4.5 undo

- 按顶层块分栈（事务带根路径段）：章内 undo 不影响别的章；父页结构操作单独一栈。
- 卸载块只允许在无改动时进行，并连带清掉它的历史；有历史的块保持加载。

## 5. 推广能力

1. **加 style 不改核心**：注册表 + 包清单 + 继承；第三方只发一个 style 系统。
2. **加导出后端不改 style**：style 给 `:exports` 映射，后端从文档 + style 取数据。
3. **前向兼容**：未知 style → 只读 + 保留页头；未知字段/块种类/属性 → 保留；不静默降级。
4. **契约版本化**：`:contract` 区间 + style 自带版本与升级钩子。
5. **可验证**：`check-style-conformance` 对任意 style 跑层级/编号/TOC/标题页/include
   往返/未知字段保留；第三方可自测。
6. **可上手**：style 作者指南、generic 文章与 book 样例、模板新建（`eikon-new-book`）、
   样式切换命令。
7. **不绑死书**：generic 是默认且行为不变；book 只是第一个消费者；article/slides
   应只需要新 style。

## 6. 阶段

目标数字是出口判据，不是承诺值；实测一律写进本节与 status。

### P0 · 守卫（与 style 无关，先做）

范围：打开尺寸守卫（超限转只读源码）、`modified-p` 脏标记、autosave 流式写、
载入去重、`.eikon` 性能预算与 eikon-mode 文档的“规模”一节。

出口：20MB 页 100ms 内只读源码打开且进程不崩；4MB 页 `modified-p` <5ms；
5MB 页 autosave 可用；现有测试全绿。

状态：**完成（2026-11-26）**，两条降级见 §10：超限页是只读**预览**（前 16K）而非
完整源码；autosave 只提上限、仍整串序列化。`check-eikon-scale` 19 项、
`./dev/check-all.sh --quick` 与 `check-file-io` 全绿；实测表在
[eikon-mode.md §7](../eikon-mode.md)。

### P1 · style 基础设施 + generic 抽出

范围：注册表/继承/契约、document 的 style 槽、页头字段注册与持久化、编号规格化；
把今天的 generic 行为抽成 `eikonal.eikon.generic`；未知 style 只读策略。

出口：现有 `.eikon` 测试经 generic 全绿；页头字段 round-trip；未知 style 打开只读且
保存不改头；`check-style-conformance` 对 generic 全绿。

状态：**完成（2026-11-26，一条边界）**：注册表/继承/契约、document style 槽、
页头字段注册与持久化、`eikonal.eikon.generic`、未知 style 只读 + `M-x
eikon-load-style`、`check-style-conformance` 对 generic/plain 全绿；
`check-eikon-style` 26 项。边界：编号规格只进数据，typesetting 仍用现有 1–6 表
（P3 接）。

### P2 · 格式内置机制

范围：`:include` 读写/懒加载/按块保存/循环检测、生成块声明、标题骨架扫描、按块脏标记。

状态：**完成（2026-11-26，边界见 §10）**：include 声明往返、自动/显式加载、缺文件/
循环块级占位、只写脏章、生成块只存声明、标题骨架；`check-eikon-include` 35 项。

出口：内联+外置混合的书 round-trip 无损；只写脏章；缺文件/循环 → 块级占位 + 原因；
不含 include 的旧页行为不变。

### P3 · book style v1

状态：**部分（2026-11-26 第一片）**：`eikonal.eikon.book`（level 1–3 章/节/小节，
编号 1 / 1.1 / 1.1.1 沿用现有排版表）、TOC/标题页生成块（内存生成、不落盘）、
`M-x eikon-switch-style`（只换解释、目标表达不了就报错不改）、`M-x eikon-new-book`、
30 章 include 书打开 + TOC **39–45ms / 30 条**、章间跳转（`eikon-next-chapter` /
`eikon-previous-chapter` / `eikon-goto-chapter`，定位 **0.00ms/次**）。未做：大纲面板、
跨文件切章（只做书内跳转）、正文里的「第 N 章」标签（正文仍是数字编号）、TOC 样式/
页码、导出实现。

范围：level 映射、编号、TOC、标题页、版式（导出）、结构命令、上下章、大纲面板。

出口：30 章 × 100KB 混合书：打开 TOC <1s；切章 <100ms；`3.1` 编号正确；插章/换序后
自动重排；单文件内联书 2–5MB 正常；只写脏章（其余文件 mtime 不变）。

### P4 · 书级语义

状态：**部分（2026-11-26，搜索 + 锚点/跨章链接 + 结构导出切片）**：30 章 include
书的搜索走 EL1 P3 的窗口化纯文本搜索，命中最后一章标记 **42ms**（判据 <2s），不需要
后台线程也不会卡可见 stall；命中位置能映射回章。标题有稳定 slug id（显式 `:id` 优先，
重复加 `-2`），链接 `#intro` / `ch1.eikon#intro` 经 core OPEN-LINK 钩子落到目标标题。
`M-x eikon-export-book-latex` 导出 `book` 类主文件 + 每章 `.tex`（`\include` 结构）；
`M-x eikon-export-book-pdf` 跑两遍 pdflatex 生成 PDF（简单书 43KB，`%PDF` 头）。
`M-x eikon-citation-summary` 汇总全书引用 key/次数/缺失（走 CB1 的同一解析），
LaTeX 导出写 `\cite{…}` + `thebibliography`。页头 `eikonal-bibliography` 指向的
`.bib` 打开时建立**每书数据库**（citation 对象携带 database，不覆盖 ebib 全局默认
库；`M-x eikon-load-bibliography` 可重载），`eikon-new-book` 会询问；两本不同
`.bib` 的书可同时打开。复杂版式保真未做。

范围：稳定标题 id、跨章链接/引用（`03.eikon#sec-intro`）、全书搜索、按章 LaTeX/PDF 导出、
文献作用域与 CB1 对齐。

出口：跨章链接落到目标标题；30 章全书搜索 <2s 且不卡 frame 线程；导出得到
`book` 类 + `\include` 结构；引用汇总与 CB1 的 key 作用域一致。

### P5 · 规模

状态：**部分（2026-11-26，预算加载 + 卸载切片）**：`*EIKON-INCLUDE-LOAD-BUDGET*`
按字节限制一次加载，超预算的 include 变 `:budget` 占位（保留声明、不解析、可重试），
显式 `M-x eikon-load-include-blocks` 无预算补齐；`M-x eikon-unload-chapter` 把一章
退回未加载声明，文档有未保存改动时拒绝（`FORCE` 才丢弃）；`M-x
eikon-unload-all-chapters` 一次卸下所有已加载章（有改动先问 yes/no）。规模样本：100 章 /
50MB 在 5MB 预算下打开 **269ms**（加载 8 章、92 章 `:budget`，RSS 增量有界）。
未做：章级 undo 边界、跨章连续滚动、后台载入、全量加载 100 章。

范围：按预算懒加载/卸载、章级 undo 与卸载边界、跨章连续滚动（嵌套块布局）、后台载入。

出口：100 章/50MB 书打开 <2s；常驻内存 <250MB；切章 <200ms；卸载不影响其它章 undo。

### P6 · 单文件大书（已拆到 EL1）

「必须一个 20MB+ 文件」时的视口排版/增量解析不再作为 BK1 的可选阶段：规划见
[EL1-eikon-large-files.md](EL1-eikon-large-files.md)。BK1 的收口判据不含 P6；
P3 的「单文件内联书 2–5MB 正常」仍是 BK1 的功能出口，EL1 负责它在大文件上的性能。

## 7. 不做

- 不新开顶层包/checkout；不升 `.eikon` 页面版本；不做迁移层（项目口径：格式没有历史债务）。
- 不做屏幕分页/纸张视图（先导出；要做得另立）。
- 不做 TeXmacs 式可编程 style/宏系统；style 是数据 + 少量钩子，不执行页面代码。
- 不做跨格式 style 共享（`.md` 的 style 以后另议）。
- 不把 TOC/标题页实体化进文档。
- 不用“自动摊平 include”解决打包；合并导出由导出后端按章流式处理。

## 8. 风险与待定

- **页头字段持久化**是 CB1/BK1 共用前置；不先做，标题页与书信息没有可靠来源。
- **编号与导出的一致性**：正文、TOC、LaTeX/PDF 必须共用同一份编号结果；否则会出现
  “章 3 里写 3.1、导出写 2.1”。
- **懒加载与 undo**：按章分栈需要在 `document` 事务里带根路径段；要和 P5 的卸载策略
  一起定稿。
- **标题骨架扫描**必须与完整解析共用同一份提取代码，避免 TOC 与正文不一致。
- **多份文档打开同一文件**：单一可写策略要覆盖“书里打开 + 单独打开 + 自动保存恢复”。
- **性能预算**：P3 以前不承诺 30 章以上的打开时间；预算条目在 P0 落。

## 9. 窗口与文件所有权

- 文档：本文件、[eikon-mode.md](../eikon-mode.md)、[roadmap.md](../roadmap.md)、
  [platform-roadmap.md](../platform-roadmap.md) 的对应段。
- 代码（开窗时按阶段认领）：`eikonal.eikon`（格式/命令/generic/book 系统）、
  `code/file-io`（tree document、include、保存）、`code/page`（codec、生成块）、
  `code/document`（事务/undo 根路径）、`code/typesetting`（编号）、
  `code/gui/clim-esa`（autosave、surface 的 include 渲染）、`dev/audits` 与
  `dev/bench/budgets.sexp`。
- `code/typesetting` 里 BK1 只改编号；行索引/惰性盒归
  [EL1](EL1-eikon-large-files.md)。同一时间只开一个改该目录的窗口。
- 同一时间只开一个改 `.eikon` 页面 codec 的窗口；P0 与 CB1 可以并行，但页头字段
  持久化只有一个窗口做。

## 10. 结果

### P0（2026-11-26，完成；两条降级写明）

**改动文件**

- `code/file-io/tree-document-guard.lisp`（新）：20MiB 上限、`document-too-large`、
  `EIKONAL_OPEN_SIZE_LIMIT_MB`、动态 `*TREE-DOCUMENT-LOAD-FORCE*`；
- `code/file-io/tree-document.lisp`：`tree-document-load` 先过守卫（API 签名不变）；
  `tree-document-note-saved` / `tree-document-modified-p` 改 O(1) 历史标记；
- `code/file-io/eikonal.file-io.asd`、`code/file-io/packages.lisp`、
  `code/base/packages.lisp`（导出守卫符号）；
- `code/gui/clim-esa/main-surface.lisp`：超限转只读预览、同路径载入去重；
- `code/gui/clim-esa/files-open.lisp`：`open-raw-source` 有界读取（默认 2M 字符，
  超限页 16K）与截断提示；
- `code/gui/clim-esa/autosave.lisp`：快照上限 2M → 16M 字符；
- `documentation/eikon-mode.md` 新增 §7「规模」；
- `dev/audits/check-eikon-scale.lisp`（新，19 项）。

**数字（2026-11-26 本机，SBCL 2.6 / 离屏 frame / 1GB 堆）**

| 判据 | 实测 |
| :--- | :--- |
| 超限页发 `document-too-large`，不解析 | 通过 |
| 20MB 页只读源码打开、进程存活 | **41ms**（预热后；首次打开另付约 70ms 编辑区布局） |
| 4MB 页 `modified-p` | 未改 0.000ms、改后 0.005ms/次（O(1)） |
| 「改了再撤销」 | 不算改；重做又算改 |
| 5MB autosave | 写入/读回一致 |
| 同路径再打开 | 同 session、revision 不变、改动保留 |

命令：`./dev/check-all.sh --quick` → `CHECK-ALL-OK`；`check-file-io` 74 项 0 失败；
`SDL_VIDEODRIVER=offscreen sbcl --load dev/audits/check-eikon-scale.lisp` → 19/19。

**降级 / 遗留**

1. 超限页打开的是**只读预览**（前 16K 字符），不是完整源码：整份 20MB 进
   document surface 会 `Heap exhausted`（实测）。完整窗口化源码视图归 EL1 P1；
2. autosave 只是把上限提到 16M 字符，快照仍序列化成一个串；真正的流式快照归 EL1 P2；
3. 按顶层块的脏集合（P2「只写脏章」）尚未做：P0 的 `modified-p` 是历史位置标记，
   热路径 O(1)，但保存仍是整份写。

### P1（2026-11-26，完成；一条边界）

**改动文件**

- `eikonal.eikon` 仓库：新增 `style.lisp`（页头字段登记、style 数据/注册表/继承/
  契约/`check-style-conformance`、plain 回退）、`generic/generic.lisp`（generic
  style 数据）；`eikonal.eikon.asd`（新组件 + `eikonal.eikon.generic` 系统）、
  `eikonal-package.sexp`（`:systems`）、`packages.lisp`（导出）、
  `eikonal-document.lisp`（`%fields`/`%style` 槽、字段访问器、未知 style 只读、
  写回 style 头）、`commands.lisp`（`M-x eikon-load-style`）、`README.md`、
  `tests/check-eikon-style.lisp`（26 项）。
- `eikonal` 仓库：`code/page/page-header.lisp`（保留全部 `eikonal-*` 字段，写回
  未知字段）、`code/page/document.lisp`（页面带字段）、`code/page/packages.lisp`、
  `code/file-io/read.lisp`（字段进页面对象）。

**边界**

- 编号只是 style 数据（`eikon-style-numbering`），`eikonal.typesetting` 仍用写死的
  1–6 表；P3 book style 才接「编号由 style 规格驱动」。
- book style、TOC/标题页、`:include`、生成块未做（P2/P3）。

**验证**

| 命令 | 结果 |
| :--- | :--- |
| `eikonal.eikon make test` | 5 脚本全 PASS（39/95/16/28/26） |
| `eikonal ./dev/check-all.sh --quick` | `CHECK-ALL-OK` |
| `check-file-io` | 74 项 0 失败 |

### P2（2026-11-26，完成；边界见下）

**改动文件**

- `eikonal.eikon` 仓库：新增 `include.lisp`（include 查询/占位/加载/保存/元素清洗/
  骨架）；`eikonal-document.lisp`（读页面准备占位、打开自动加载、写盘只写声明、保存
  先写脏章）；`commands.lisp`（`M-x eikon-insert-include`、`M-x
  eikon-load-include-blocks`）；`eikonal.eikon.asd`、`packages.lisp`、
  `eikonal-package.sexp`、`README.md`；`tests/check-eikon-include.lisp`（35 项）。
- `eikonal` 仓库：`code/document/notify.lisp`（`DOCUMENT-NOTE-HISTORY-CHANGE` 钩子）、
  `code/document/undo.lisp`（提交/撤销/重做调用）、`code/file-io/tree-document.lisp`
  （脏集合槽、保存清空）、新增 `code/file-io/tree-document-dirty.lisp`（按顶层下标
  标脏 + 单下标清除）、packages/asd 导出。

**出口对照**

| 判据 | 证据 |
| :--- | :--- |
| 内联+外置混合书 round-trip 无损 | `check-eikon-include`：父页写 include 声明、不写子章正文、重开后正文不变 |
| 只写脏章 | 未修改保存时两章 mtime 不变；块内编辑后只重写该章，另一章 mtime 不变 |
| 缺文件/循环 → 块级占位 + 原因 | `:missing` / `:cycle` 块带 `:include-error`，父页仍可编辑并保存声明 |
| 不含 include 的旧页行为不变 | 既有 `check-eikon-format` / `check-eikon-mode` / `check-eikon-surface` 全绿 |

**边界**

- 打开默认自动加载全部 include；按预算懒加载/卸载、跨章连续滚动归 P5。
- include 里再套块（不只是顶层 include）的保存/骨架未覆盖；save-as 到新目录时
  include 相对路径不重定位。book style 的「只允许章级」在 P3 命令层限制。
- 生成块在 P2 只做到「只存声明 + 属性保留」；P3 第一片补了 TOC/标题页的内存生成。

**验证**

| 命令 | 结果 |
| :--- | :--- |
| `eikonal.eikon make test` | 6 脚本全 PASS（39/35/95/16/26/28） |
| `eikonal ./dev/check-all.sh --quick` | `CHECK-ALL-OK` |
| `check-file-io` | 74 项 0 失败 |
| `check-eikon-scale` | 19/19（P0 未回归） |

### P3（2026-11-26，部分：第一片）

**改动文件**

- `eikonal.eikon` 仓库：新增 `book/book.lisp`（book style + `eikonal.eikon.book`
  系统）、`generated.lisp`（TOC/标题页生成、style 切换、可表达性检查）；改
  `eikonal-document.lisp`（打开时算生成块）、`commands.lisp`（`eikon-switch-style` /
  `eikon-new-book` / `eikon-refresh-generated-blocks`）、`packages.lisp`、
  `eikonal.eikon.asd`、`eikonal-package.sexp`、`README.md`；新增 `navigation.lisp`
  （章列表/上下一章/按标题跳章）；`tests/check-eikon-book.lisp`（31 项）。
- `eikonal` 仓库：`code/file-io/tree-document.lisp` + `tree-document-dirty.lisp`
  （`TREE-DOCUMENT-MARK-MODIFIED`：页头/style 改动不算无改动）。

**出口对照（部分）**

| 判据 | 当前证据 |
| :--- | :--- |
| 30 章 × 100KB 混合书打开 TOC <1s | `check-eikon-book`：30 章 include 书 39–45ms、TOC 30 条 |
| `3.1` 编号正确 | 编号沿用现有 1/1.1/1.1.1 表；book style 的 numbering 数据与之一致 |
| 插章/换序后自动重排 | `M-x eikon-refresh-generated-blocks` 显式重算；未接自动 |
| 只写脏章 | P2 的 include 脏集合已验（未修改章 mtime 不变） |
| 切章 <100ms | `check-eikon-book`：上/下一章定位 0.00ms/次（书内跳转） |
| 大纲面板 / 跨文件切章 / 正文「第 N 章」/ 导出 | 未做 |

**边界**

- TOC/标题页是内存派生内容，不落盘；TOC 条目带 `#锚点` 可点击跳标题，层级用
  空格缩进（2 格/级），仍没有页码与真正的排版缩进/引导线样式。
- 章导航只认顶层 include 与 level-1 标题；没有大纲面板，也没有「打开另一章文件」的
  视图切换（书是同一棵树，跳章只移动 caret）。
- book 的 include 仅章级是 style 数据（`:includes :levels (1)`），命令层尚未强制；
  save-as 重定位 include 仍归 P2 边界。
- 单文件内联书 2–5MB 的排版/性能归 EL1；本片只验 30 章外置书打开+TOC。

**验证**

| 命令 | 结果 |
| :--- | :--- |
| `eikonal.eikon make test` | 7 脚本全 PASS（book 49 / include 48 / format 39 / mode 95 / page-package 16 / style 26 / surface 28） |
| `eikonal ./dev/check-all.sh --quick` | `CHECK-ALL-OK` |
| `check-file-io` / `check-eikon-scale` | 74/74；25/25 |
| `check-eikon-anchor-open` | 3/3（跨页 `ch1.eikon#intro`，caret 落标题） |
| LaTeX 结构导出 | `check-eikon-book`：31 个文件（主文件 + 30 章）、book 类、30 条 `\include`、章文件有 `\chapter{Chapter 30}`、转义/不改文档 |
| PDF 导出 | `check-eikon-pdf` 5/5：43KB PDF、`%PDF` 头、主 `.tex` 在、文档未改 |

### P4（2026-11-26，部分：全书搜索切片）

**当前证据**

- 30 章 include 书（每章 100KB）末尾放唯一标记，`check-eikon-book` 用
  `ISEARCH-TREE-SEARCH-FORWARD` 搜最后一章标记：**42ms**，命中在 ch30；
  搜索是同步的，42ms 不构成可见卡顿（判据 <2s）。
- 搜索走的是 EL1 P3 的分块纯文本索引，不拼整篇字符串；命中位置可经
  flat→position 回到章。
- 锚点：标题骨架带 `:id`（slug/显式 id/重复后缀）；`check-eikon-book` 验同页
  caret 落到目标标题、`#intro`/`ch1.eikon#intro` 解析、相对路径、URL 片段不误判。
  跨页打开复用 core 的 OPEN-LINK 钩子；非 eikon 文档的 `#fragment` 不走这条。
- 跨页端到端：`check-eikon-anchor-open` 3/3 —— 父页链接对象
  `ch1.eikon#intro` 经 `OPEN-LINK` 打开 ch1.eikon，caret 落在 Intro 标题（index 0）。

**边界**

- 导出做 **LaTeX 结构 + pdflatex PDF**：book/article 类、章/节、公式/链接/图片/
  代码/引用、基本表格（`tabular`）的映射；简单书能出 PDF。合并单元格/复杂列宽/
  嵌套结构仍是基本或注释，没有版式保真。
- CB1 引用作用域还没做；P4 仍缺这一条。
- 搜索没有结果列表/后台任务；30 章 3MB 样本足够快，100 章/50MB 需 P5 再量。
- 跨页锚点已由 `check-eikon-anchor-open` 端到端验证；批量/大纲式跳转仍没有。

### P4（2026-11-26，结构导出切片）

- `eikonal.eikon` 新增 `export-latex.lisp`；`M-x eikon-export-book-latex` 按 style 的
  `:exports :class` 写主文件，已加载 include 每章一个 `.tex` 并由主文件 `\include`。
- 文档顺序保持：内联节点与 `\include` 混排时按原顺序写，不会把内联内容挪到末尾。
- 30 章样本导出 31 个文件；主文件 `\documentclass{book}` + 30 条 `\include`；章文件
  有 `\chapter{Chapter 30}`；特殊字符 `& % #` 正确转义；导出不改文档。
- PDF：`check-eikon-pdf` 5/5（简单书 43KB、`%PDF` 头）；需系统有 pdflatex。
- 表格：基本网格导出为 `tabular`（`check-eikon-book` 48 项）；合并单元格/复杂
  列宽/嵌套结构未做。CB1 引用作用域未做。

### P5（2026-11-26，部分：预算加载）

- `include.lisp` 新增 `*EIKON-INCLUDE-LOAD-BUDGET*`（字节，NIL 不限）与
  `*EIKON-INCLUDE-LOADED-BYTES*`；递归加载共享计数。
- 超预算的 include 保留声明，块状态 `:budget`、原因写占位；不解析、不递归、不标脏。
- `:budget` 可重试：无预算的显式加载（`M-x eikon-load-include-blocks`）补齐。
- `check-eikon-include` 38 项：3 章 / 100KB 预算只加载第 1 章，其余 `:budget`；
  无预算加载后全部 `:loaded`。
- 卸载：`eikon-unload-include` / `M-x eikon-unload-chapter` 退回声明；有未保存改动
  默认拒绝（判据用文档 modified-p，章内编辑的顶层下标映射仍是已知边界），`FORCE`
  丢弃。`M-x eikon-unload-all-chapters` 全卸，有改动先问 yes/no。
  `check-eikon-include` 48 项含拒绝、干净卸载、全卸计数/重开恢复、父页声明保留。
- 规模：`check-eikon-book-scale` 3/3 —— 100 章 / 50MB、5MB 预算，打开 **269ms**，
  8 章加载 / 92 章 `:budget`，RSS 增量 <250MB（此次为负）。这是**预算打开**，
  不是 100 章全量可编辑。
- 未做：章级 undo 边界、连续滚动、100 章全量加载。
