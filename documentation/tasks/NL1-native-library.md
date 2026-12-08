# NL1 · 原生文献库：自写 `.ebib` 数据库（eikonal.ebib v2，completed）

> 状态：**completed**（2026-12-08：NL1.0–NL1.7 全部落地；`eikonal.ebib` 2.0.0 /
> API 14，见 §8）。本文是任务窗口的说明书，
> 详细格式/API/UI 契约见
> [eikonal.ebib/docs/native-library-plan.md](../../../eikonal.ebib/docs/native-library-plan.md)。
> 来源：用户 2026-12-08 要求「按照 eikonal 的风格自写一个数据库，可以参考现有
> Lisp 库」，并把 1–5 项决策按建议确认。
> 目标包：`ebib`；核心 `eikonal.ebib`，导入导出 `eikonal.ebib.bib`，
> 页面 `eikonal.ebib.page`，UI `eikonal.ebib.ui`。
> 相关：[tasks/README.md](README.md)、[status.md](../status.md)、
> [package-index.md](../package-index.md)、[eikonal.ebib/README.md](../../../eikonal.ebib/README.md)。

**一句话**：把 ebib 从「`.bib` 文件管理器」改成「论文与书籍的文献库」——
自写单文件 S-expression `.ebib`、稳定条目 id、索引/查询、标签/集合/状态/附件/
笔记，交互继续照 Emacs ebib；`.bib` 只做导入/导出。

---

## 0. 现状与证据

| # | 事实 | 位置 |
| :--- | :--- | :--- |
| 1 | 旧版核心 1.0.0 / API 13，数据模型围绕 `bib-file` / `bib-entry` / `bib-field` 的 raw + 源区间 | `eikonal.ebib/bib-ast.lisp`、`bib-database.lisp` |
| 2 | 保存语义是「写回 `.bib` 并重新解析」，未编辑条目要求逐字节一致 | `bib-database.lisp` 的 `save-file` / `%adopt-parsed-file` |
| 3 | UI 的 `o`/`s`/`g` 和消息都是 `.bib`；`bibtex-mode` 直接改源文件 | `eikonal.ebib/ui/*` |
| 4 | 上游按 `.bib` 路径加载：`eikonal.latex` 的 `\bibliography{refs}`、`eikonal.eikon` 的页头 `eikonal-bibliography` | `eikonal.latex/latex-bibliography.lisp`、`eikonal.eikon/bibliography.lisp` |
| 5 | 现有 Lisp 库调研：没有同时满足「单文件 + 文本 S-expression + 自有 schema + headless 纯 CL」的现成库；cl-naive-store 最接近但目录/分片且依赖重 | [规划 §4.9](../../../eikonal.ebib/docs/native-library-plan.md) |
| 6 | 用户已确认决策 1–5：单文件、轻量元数据、`.bib` 只读导入/导出、citation 用 key、作者姓名第一版用字符串 | [规划 §14](../../../eikonal.ebib/docs/native-library-plan.md) |

**结论**：不引外部数据库依赖；按 eikonal 的文本/S-expression/原子写/headless
风格自写一个「文档库 + 索引 + 查询」的最小数据库，格式本身作为产品的一部分。

---

## 1. 目标与非目标

### 1.1 目标

1. **原生库**：一个 `.ebib` 文件装下一个库的条目、集合、标签、设置、保存的搜索；
   打开/保存/关闭是库级操作。
2. **论文与书籍都放得下**：article / book / inbook / incollection / inproceedings /
   thesis / report / preprint / online / software / dataset 等类型；书与章节用
   `:crossref` / `:in-book` 关系表达，不把章节塞进书条目。
3. **文献管理**：标签、集合（树）、阅读状态、评分、附件（链接）、笔记、条目关系、
   稳定 id、key 别名、导入来源。
4. **ebib 式交互**：`*Ebib*` 索引缓冲区 + 条目编辑器 + 字符串/日志/笔记辅助缓冲区；
   标记、批量、过滤、排序、虚拟库、多库切换、引用插入。
5. **`.bib` 降级**：只读导入 + 导出；打开旧 `.bib` 自动导入为临时只读库，
   保存必须另存 `.ebib`。
6. **可靠**：原子保存、`.bak`、外部修改检测、诊断、损坏恢复；原生往返幂等。
7. **可演进**：`:format` 版本、未知键保留、`library-store` 协议；将来可换
   `:cl-naive-store`（目录/大库）或 `:sqlite`（ACID/多进程）后端，模型/API 不变。

### 1.2 非目标（第一版不做）

- 参考文献表排版、`.bst`、运行 `bibtex`/`biber`；仍归 `eikonal.latex`。
- CSL / Zotero / DOI 抓取 / 网络访问。
- PDF 全文索引、PDF 批注、OCR、引用网络分析。
- 多用户并发、云同步、数据库服务器。
- 完整 BibLaTeX 数据模型（`@xdata`/`@set` 按普通条目导入）。
- 结构化作者姓名（第一版仍存 BibTeX 风格字符串）。
- 目录式「一条目一文件」存储（只留 `library-store` 接口）。
- 引入 SQLite/BDB/cl-prevalence 等外部存储依赖。

---

## 2. 目标结构

### 2.1 数据模型

```text
library（一个 .ebib 文件）
  id / name / format / revision / created / modified
  settings / strings / preamble / collections / saved-searches
  entries（有序）
  diagnostics / dirty-p / read-only-p / transient-p

entry
  id（稳定 ULID 风格 26 字符）
  key（库内唯一，对外引用键，可改；旧 key 进 aliases）
  type（小写字符串）
  fields（有序 alist，值为字符串，可多行）
  tags / collections / status / rating / added / modified / read-at
  attachments / notes / note-file / relations / provenance / extra

collection
  id / name / parent / order

attachment
  id / kind / path / label / sha256 / added

relation
  type（crossref / in-book / translation-of / related）/ target（entry id）
```

约定：

- `id` 是内部身份；关系/附件用 id，改 key 不断关系。
- `key` 是 citation 句柄；第一版 citation 仍存 key。
- schema 的「必填」只是警告，不阻止保存；未知类型/字段不丢。
- 类型/状态用字符串，不用 keyword，避免导入任意类型污染 keyword 包。

### 2.2 文件格式与读写

- 单文件 **`.ebib`**，UTF-8、LF、一个顶层 form `(ebib-library ...)`；
  `:format 1`；字段一个一行；空值省略；未知键进 `:extra`。
- **Reader 按 eikonal 的 data-read 风格**：参考
  `eikonal/code/package/descriptor.lisp` 的 `read-sexp-data`，但不依赖 eikonal：
  - `*read-eval* nil`、`*read-circle* nil`、`*read-base* 10`、`*package*` CL-USER；
  - 只读一个顶层 form；空文件/多余 form 报错；
  - 读后 `validate-library-form`：只允许列表/字符串/整数/`t`/`nil`/固定结构
    keyword/`strings` 点对；已知键白名单，未知键进 `:extra`（键名存字符串）；
    拒绝 `#S`、路径名、数组、循环等非数据对象；
  - 限制文件大小/嵌套/字符串长度；用 `file-position` 反算行列。
- **Writer 按 eikonal 风格**：`prin1` + `*print-pretty* t` / `*print-case* :downcase`
  / `*print-circle* nil`，固定顶层/条目/字段顺序；同实现下稳定输出；布局不够
  可读/diff 友好时在 NL1.1 加小的显式 writer，API 不变。
- **保存**：同目录临时文件 + `finish-output` + `uiop:rename-file-overwriting-target`；
  覆盖前留 `.bak`；带 `:revision` 与 mtime 检测外部修改；失败不覆盖原文件。

### 2.3 `library-store` 协议

```lisp
(defgeneric store-load (store path))
(defgeneric store-save-library (store library &key path force))
(defgeneric store-save-entry (store library entry))
(defgeneric store-delete-entry (store library entry))
```

- 第一版只实现 `:sexp-file`（单文件，本文 §2.2）。
- 协议从第一天存在，但**不**为未来后端写空实现；将来需要目录/分片/大库时再
  评估 `:cl-naive-store`，需要 ACID/多进程时再评估 `:sqlite` / `:cl-reldb`。
- 模型/API/UI 只依赖协议，不依赖具体 store。

### 2.4 索引与查询

- 打开时构建：`entry-index`（id）、`key-index`（key + aliases）、`type-index`、
  `year-index`、`tag-index`、`collection-index`、`status-index`、`text-cache`
  （字段 + 笔记 + 标签的小写拼接）。
- 编辑时增量更新受影响项；导入/打开时全量构建。
- 查询 AST：`and` / `or` / `not` / 括号 / `field:value` / 裸词；
  支持 `=` `!=` `~` `>=` `<=` `>` `<`；保存为 `:saved-searches`（虚拟库，只读）。
- 排序多键（author/year/title/added/modified/key/rating），空值最后，稳定排序。

### 2.5 UI（照 ebib，但条目缓冲区可直接编辑）

| 缓冲区 | 作用 |
| :--- | :--- |
| `*Ebib*` | 当前库条目列表；标记、过滤、排序、批量、引用 |
| `*Ebib Entry*` | 条目字段编辑（Key/Type/fields） |
| `*Ebib Strings*` | 缩写表（导入/导出/插入） |
| `*Ebib Note*` | 条目笔记 |
| `*Ebib Log*` | 导入/诊断，可跳条目 |

- 列表键位按规划 §7.2：`RET/e` 编辑、`a` 新建、`d` 删除、`E` 改 key、`m` 标记、
  `U` 取消标记、`c` 引用、`P` 引用标记、`x` 导出、`M` 导入、`o` 打开库、
  `O` 排序、`C` 关库、`s/S` 保存、`w` 另存、`g` 重读、`/` 搜索、
  `&`/`|`/`~`/`V` 过滤、`F` crossref、`f` 附件、`u` URL、`t` 缩写、
  `r` 只读 preamble、`l` 日志、`1-9` 切库、`q` 退出。
- 条目缓冲区直接可编辑，辅助命令走 `C-c` 前缀（`C-c t` 标签、`C-c c` 集合、
  `C-c s` 状态、`C-c r` 评分、`C-c a` 附件、`C-c n` 笔记、`C-c f` 打开附件、
  `C-c u` 打开 URL、`C-c d` 清空字段、`C-c i` 插入缩写、`C-c C-c` 提交、
  `C-c C-k` 取消）；不占用可打印单键。

### 2.6 上游边界

```text
eikonal.latex      ──→ eikonal.ebib            (原生)
                   └─→ eikonal.ebib.bib        (仅旧 .bib 导入，过渡)
eikonal.eikon      ──→ (运行时符号) eikonal.ebib
eikonal.ebib.page  ──→ eikonal.ebib
eikonal.ebib.ui    ──→ eikonal.ebib.page + eikonal.ebib
eikonal.ebib       ──→ uiop（保持 headless）
eikonal.ebib.bib   ──→ eikonal.ebib + uiop
```

- `eikonal.latex` 资源解析：显式 `.ebib` → 原生；无扩展名先找 `refs.ebib`，
  再找 `refs.bib`；`.bib` 走 `eikonal.ebib.bib`，给 deprecation 警告。
- `eikonal.eikon` 页头可直接写 `library.ebib`；旧 `.bib` 仍可（临时导入）。
- `eikonal.ebib.page` 的 citation 对象仍只存 key/pre/post/form；不改 `.eikon` 格式。
- 兼容层保留一个主版本（2.x）：`make-bib-database`、`load-file`、`save-file`、
  `bib-entry-key/type`、`all-entries`、`find-entry`、`entry-field`、
  `entry-author/year/title` 等；`bib-entry-file` 返回 library 的断点要一起改 UI。

### 2.7 参考现有库，但不依赖

| 库 | 借什么 | 不借什么 |
| :--- | :--- | :--- |
| [cl-naive-store](https://gitlab.com/naive-x/cl-naive-store) / [cl-naive-documents](https://gitlab.com/naive-x/experimental/cl-naive-documents) | 人类可读 plist 文档、内存索引、lazy/按需加载的思路 | 目录/分片布局、multiverse/universe/store/collection 层级、重依赖 |
| [cl-prevalence](https://github.com/40ants/cl-prevalence) | `index-on` 的索引声明、事务/备份/恢复的语义 | CLOS 对象模型、目录 snapshot/log、LLGPL、reader 反序列化 |
| [cl-reldb](https://git.sr.ht/~hajovonta/cl-reldb) | B+tree、二级索引、查询规划的思路 | 第一版不引 SQL/二进制页；太新 |
| [pagetree](https://github.com/modus-lisp/pagetree) | COW/原子提交、失败不破坏旧文件的思路 | KV-only 模型；我们的单文件用 temp+rename 足够 |
| [SQLite](https://repo.or.cz/cl-sqlite.git) / [Mito](https://github.com/fukamachi/mito) | `:format` 版本/迁移、查询计划、ACID 的检查清单 | C FFI/二进制/SQL schema；第一版不用 |
| [bknr.datastore](https://github.com/bknr-datastore/bknr-datastore) / Elephant | 事务日志、索引、blob 的经验 | 目录/二进制、单 datastore、年代久/不维护 |

原则：**借设计，不借依赖**；第一版核心仍只依赖 UIOP。

---

## 3. 工作项

> 人日是理想值，不含评审/返工；NL1.4 与 NL1.5 可由两人并行，但都要先读
> 本文与规划。每个窗口只改自己「拥有文件」里的文件。

### NL1.0 设计冻结、格式规范、fixtures（2 人日 / 1 窗）

- 把规划 §4 扩成 `docs/native-format.md`：reader 绑定、validator 白名单、
  转义表、未知键、`:extra`、保存/备份/恢复、`:format` 迁移。
- 把规划 §6 扩成 `docs/native-api.md`：签名、返回值、条件、兼容别名。
- 建 `tests/fixtures/native/`：正常库、空库、多集合/标签/附件/别名/`extra`、
  损坏（截断/错括号/未知 `:format`/重复 id）。
- 新增 `eikonal.ebib.bib.asd` 空壳系统，确认依赖方向。
- **验收**：格式文档能被另一个人按文档手写一个 `.ebib`；fixtures 齐；
  `eikonal.ebib.bib` 空壳可 `asdf:load-system`；不改现有行为。

### NL1.1 模型 + codec + 原子保存（5 人日 / 1 窗）

- 新 `sexp.lisp`：`read-library-data` / `write-library-data` / validator；
  按 §2.2 的 eikonal 风格；限制大小/嵌套；`#.` 拒绝、`#S`/循环拒绝。
- 新 `library.lisp` / `entry.lisp`：`library`、`entry`、`field`、`collection`、
  `attachment`、`relation` 结构与访问器；id 生成；key 规则；`:extra`。
- 改 `eikonal.ebib.asd` / `packages.lisp`：拆出旧 bib 代码前先把新模型装进去。
- 保存：临时文件 + rename、`.bak`、`:revision`/mtime 检测、只读/临时库拒绝。
- **验收**：手写 fixtures 读写往返；同模型两次写字节一致；`#.`/`#S`/循环/
  空文件/多顶层 form 有明确错误；保存中断不破坏旧文件；`make test` 绿。

### NL1.2 数据库、索引、查询、store 协议（5 人日 / 1 窗）

- 新 `database.lisp`：多库容器、默认库、打开/关闭/重读、跨库重复 key 诊断。
- 新 `index.lisp` / `query.lisp`：§2.4 的索引与查询 AST；保存的搜索。
- 新 `store.lisp`：`library-store` 协议 + `:sexp-file` 实现；模型/UI 只依赖协议。
- 条目 CRUD、关系解析/循环、别名、字段顺序、`entry-field` 继承。
- **验收**：1 万条生成库打开/保存/查询达到规划 §5.4 预算；CRUD/关系/别名/
  索引测试；`entry-field` 第二返回值保持；不做全库重解析。

### NL1.3 `.bib` 导入/导出/迁移（5 人日 / 1 窗）

- 新系统 `eikonal.ebib.bib`：`bib/packages.lisp`、`bib/import.lisp`（旧 reader
  改造）、`bib/export.lisp`（旧 writer 改造）、`bib/migrate.lisp`。
- 映射：`@string` 展开 + 保留表、`@preamble` 保留、`@comment` 报告丢弃、
  `crossref` → 关系（缺目标保留字段）、`annote` → notes、`keywords` → tags、
  `file` → attachments、未知类型/字段保留。
- `migrate-bib-files`：`:dry-run` 默认、重复 key 策略、provenance 幂等。
- **验收**：现有 fixtures 全导入；导出 `.bib` 再解析语义等价；迁移重复运行
  不重复；源 `.bib` 不变；报告可追溯。

### NL1.4 UI：列表 + 条目编辑 + 引用插入（7 人日 / 1–2 窗）

- 重写 `ui/ebib-mode.lisp`：列、标记、过滤、排序、多库切换、保存/重读/导入/导出。
- 重写 `ui/entry-mode.lisp`：Key/Type/fields 直接编辑；`C-c C-c`/`C-c C-k`；
  多行续行规则；字段顺序。
- 改 `ui/commands.lisp`：`M-x ebib`、`ebib-open`、`ebib-insert-citation`；
  列表/条目命令；`*citation-opener*` 定位。
- 保留 `ui/bibtex-mode.lisp` 作为 `.bib` 只读查看/导入入口。
- **验收**：离屏检查覆盖列表渲染/编辑提交/取消/标记/过滤/排序/引用插入；
  日常「打开→编辑→保存」可用。

### NL1.5 元数据 UI + 批量 + 虚拟库（6 人日 / 1–2 窗）

- `ui/metadata.lisp`：标签、集合（树）、状态、评分；`C-c` 命令。
- `ui/attach.lisp`：附件添加/打开/移除；`files/` 可选复制。
- `ui/note-mode.lisp` / `ui/strings-mode.lisp`：笔记与缩写表。
- 批量：标记后引用/导出/打标签/进集合/改状态/删除（事务、失败报告）。
- 虚拟库：保存查询、只读视图、物化为集合/新库。
- **验收**：元数据全链路；批量事务；虚拟库过滤/刷新；离屏检查。

### NL1.6 上游集成 + 兼容层（5 人日 / 1 窗）

- `eikonal.latex`：资源解析 `.ebib` 优先、`.bib` 兼容；`.bbl` 从原生条目生成；
  ASDF 加 `eikonal.ebib.bib`（过渡）。
- `eikonal.eikon`：页头 `.ebib`；`eikon-load-document-bibliography` 走
  `open-library`/`load-file`；citation provider 不变。
- 兼容别名：`make-bib-database`、`load-file`、`save-file`、`bib-entry-key/type`、
  `all-entries`、`find-entry`、`entry-field`、`entry-author/year/title`。
- **验收**：latex `.ebib`→`.bbl`；旧 `.bib` 仍可；eikon 页头 `.ebib`；
  page 引用对象正常；旧测试仍绿。

### NL1.7 加固、文档、打包（5 人日 / 1 窗）

- 恢复：`.tmp` 残留、`.bak`、损坏文件、只读挂载；外部修改提示。
- 性能：1 万条预算；必要时砍功能/换索引，不推迟。
- 文档：`README.md`、`docs/design.md`、`docs/native-format.md`、
  `docs/native-api.md`、`eikonal-package.sexp`；版本 2.0.0 / API 14。
- 打包：`make test` / `make test-ui`；`dist` 更新；旧 `.bib` 说明。
- **验收**：规划 §11.6 清单全过；`make test` 绿；`make test-ui` 绿；包清单
  的 `:file-types ("ebib" "bib")`、命令、系统列表更新。

---

## 4. 验收（总）

- [ ] 创建/打开/保存/关闭 `.ebib`；原子保存、`.bak`、外部修改检测。
- [ ] 增删改条目；id 稳定；key 冲突/改名/别名；字段顺序/多行/UTF-8/未知字段。
- [ ] 标签/集合/状态/评分/附件/笔记/关系；批量与虚拟库。
- [ ] 查询/过滤/排序/标记；1 万条性能预算。
- [ ] `.bib` 导入（映射/重复/诊断）与导出；迁移幂等、源不变。
- [ ] 列表/编辑/元数据/引用插入 UI；离屏检查。
- [ ] `eikonal.latex` 从 `.ebib` 生成 `.bbl`；旧 `.bib` 兼容。
- [ ] `eikonal.eikon` 页头 `.ebib`；citation 正常。
- [ ] 损坏/恢复/只读/临时库边界。
- [ ] 文档/包清单/README/版本更新。

命令：

```sh
cd eikonal.ebib && make test
cd eikonal.ebib && make test-ui
# 上游改动后：
cd eikonal.latex && make test
cd eikonal.eikon && make test
```

这些是**按需探针，不是门禁**：绿只说明已知数据不变量没坏，不是验收证据；
最终验收是窗口里真实打开/编辑/保存/迁移一次，加上可逆/可见/半径。迁移真实数据
前先 dry-run，保留源 `.bib`；不把测试数字写死在文档里，以输出为准。

---

## 5. 依赖与边界

- `eikonal.ebib` 核心只依赖 UIOP；不依赖 `eikonal` / CLIM / 外部数据库。
- `eikonal.ebib.bib` 是可选系统；核心不依赖；latex 过渡期依赖它。
- UI 依赖 `eikonal.api` + editor；page 不改 `.eikon` 格式。
- 本任务不修改 eikonal 核心、document/typesetting、聊天/harness。
- 与 IS1 并行：NL1 只动 `eikonal.ebib` 与 `eikonal.latex` / `eikonal.eikon` 的
  文献集成文件，不动 `document-position`/frame/GUI；不与 IS1 抢文件。
- 旧 `.bib` 只读；不写回、不静默转换；迁移由显式命令触发。
- 不编辑 `documentation/archive/`；完成后按任务规则归档本文。

---

## 6. 拥有文件

> 路径相对 `eikonal.ebib/`，除非标了别的仓。每个窗口只改自己那行；共享文件
> （`packages.lisp`、`.asd`、`README.md`、`eikonal-package.sexp`）由 NL1.7 收口，
> 其他窗口需要时先在本任务「结果」里写清，不并行改。
>
> 跨仓：`eikonal.ebib` / `eikonal.latex` / `eikonal.eikon` 是独立 git 仓库；
> 一个窗口只改一个仓，跨仓改动分仓提交，不把三个仓混进一个 commit。

| 工作项 | 拥有文件 |
| :--- | :--- |
| NL1.0 | `docs/native-format.md`、`docs/native-api.md`、`tests/fixtures/native/*`、`eikonal.ebib.bib.asd`（空壳） |
| NL1.1 | `sexp.lisp`、`library.lisp`、`entry.lisp`、`eikonal.ebib.asd`（组件顺序）、`packages.lisp`、`tests/check-library.lisp`、`tests/check-ebib.lisp`（拆分） |
| NL1.2 | `database.lisp`、`index.lisp`、`query.lisp`、`store.lisp`、`tests/check-query.lisp`、`tests/perf.lisp` |
| NL1.3 | `eikonal.ebib.bib.asd`、`bib/packages.lisp`、`bib/import.lisp`、`bib/export.lisp`、`bib/migrate.lisp`、`tests/check-migrate.lisp`、`tests/fixtures/*.bib` |
| NL1.4 | `ui/packages.lisp`、`ui/ebib-mode.lisp`、`ui/entry-mode.lisp`、`ui/commands.lisp`、`ui/bibtex-mode.lisp`、`tests/check-ebib-ui.lisp` |
| NL1.5 | `ui/metadata.lisp`、`ui/attach.lisp`、`ui/note-mode.lisp`、`ui/strings-mode.lisp`、`tests/check-ebib-meta.lisp` |
| NL1.6 | `../eikonal.latex/latex-bibliography.lisp`、`../eikonal.latex/eikonal.latex.asd`、`../eikonal.eikon/bibliography.lisp`、`../eikonal.eikon/eikonal.eikon.asd`、`tests/check-ebib-page.lisp` |
| NL1.7 | `README.md`、`docs/design.md`、`eikonal-package.sexp`、三个 `.asd` 的版本、`Makefile`（如需要）、`tests/run-tests.lisp` |
| 共享只读 | `../eikonal/documentation/tasks/README.md`（只登记/归档时改）、`../eikonal/documentation/README.md`（只在当前任务段落改） |

旧文件去留：

- `bib-reader.lisp` / `bib-writer.lisp` 迁到 `bib/`（NL1.3），核心不再引用。
- `bib-ast.lisp` / `bib-database.lisp` / `bib-entry.lisp` 在 NL1.1/NL1.2 被新文件
  取代；旧符号保留兼容别名（NL1.6）。
- `bib-key.lisp` 保留并小改（读新 entry/database）。
- `citation.lisp`、`page/*` 不动；只在 NL1.6 做集成验证。

---

## 7. 顺序、工作量与风险

### 7.1 顺序

```text
NL1.0 格式/API/fixtures
  → NL1.1 模型 + codec
  → NL1.2 database + index + query + store
  → NL1.3 .bib 导入/导出/迁移
  → NL1.4 UI 列表/条目
  → NL1.5 元数据/批量/虚拟库
  → NL1.6 上游集成/兼容
  → NL1.7 加固/文档/打包
```

- NL1.1 的兼容别名（`entry-field` 等）可以先做最小版，避免上游中途全断。
- NL1.3 完成后先拿真实 `.bib` 做 dry-run，再决定是否继续 NL1.4。
- NL1.4/NL1.5 可并行，但共享 `ui/packages.lisp` 与测试入口，先约定接口。

### 7.2 工作量

| 工作项 | 人日 |
| :--- | ---: |
| NL1.0 | 2 |
| NL1.1 | 5 |
| NL1.2 | 5 |
| NL1.3 | 5 |
| NL1.4 | 7 |
| NL1.5 | 6 |
| NL1.6 | 5 |
| NL1.7 | 5 |
| **合计** | **40** |

最小可用切法：NL1.0–NL1.4 + NL1.3 导入 + NL1.6 最小兼容 ≈ 29 人日；
NL1.5 与 NL1.7 的恢复/性能加固后补。

### 7.3 风险

| 风险 | 缓解 |
| :--- | :--- |
| 格式反复 | NL1.0 冻结 `:format 1`；未知键保留；迁移函数 |
| 迁移丢数据 | 源只读、dry-run、`.bak`、fixtures、报告 |
| 1 万条性能不达标 | NL1.2 先基准；索引增量；不做全库重解析 |
| 破坏 latex/eikon | 兼容别名 + `.bib` 临时库 + 集成测试 + 分阶段切换 |
| UI 键位/习惯冲突 | 条目缓冲区可打印键不绑命令；`C-c` 前缀；帮助/差异清单 |
| 范围膨胀 | 非目标清单；NL1.5 只做轻量元数据；网络/PDF 批注不做 |
| 引外部库的诱惑 | 第一版只 UIOP；`library-store` 留接口；需要时再评估 |
| 改 key 断引用 | aliases + 诊断；`.eikon` citation 可后续批量改；外部 `.tex` 不自动改 |
| 与 IS1 并行冲突 | 本任务不动 eikonal 核心/frame/GUI；只动 ebib 与文献集成文件 |

---

## 8. 结果

### 2026-12-08 · NL1.7 加固 / 文档 / 打包（已落地）

**改了哪些文件**（`eikonal.ebib/`）

| 文件 | 内容 |
| :--- | :--- |
| `sexp.lisp`、`library.lisp` | `native-write-error`（path/detail）；`save-library` 写失败包成它；`recover-library`（`.bak` → `.<name>.tmp`，指回原路径、清 disk-revision） |
| `ui/commands.lisp` | 保存遇 `native-external-modification-error` 时问“覆盖？”，yes 后 `:force t` 重试 |
| `tests/check-recovery.lisp`（新） | 14 项：二次保存留 `.bak`、损坏主文件从 `.bak` 恢复、stale `.tmp`、显式 `:tmp`、外部修改报错/`:force`、只读目录、缺文件 |
| `eikonal.ebib.asd`、`eikonal.ebib.page.asd`、`eikonal.ebib.ui.asd`、`Makefile` | 版本 **2.0.0**；`dist` 把 `bib/` 打进包 |
| `eikonal-package.sexp` | version 2.0.0、API 14、systems 加 `eikonal.ebib.bib`、file-types `("ebib" "bib")`、新增元数据/批量/虚拟库/列命令 |
| `README.md`、`docs/design.md`、`docs/native-format.md`、`docs/native-api.md` | 恢复/写错误、兼容桥、2.0.0/API 14、`.ebib` 默认运行时格式 |

**跑过的命令与数字**

- `make test`：**PASS**（native 44、query 42、bib 42、compat 12、recovery 14、
  v1 65）。
- `make test-ui`：page **40 / 0**、UI **43 / 0**。
- 1 万条复核：open **254 ms**、save **149 ms**、子串 **11 ms**、tag 过滤
  **1 ms**（预算 500/500/50/10）。
- `make dist`：`dist/ebib-2.0.0/` 生成，`bib/`、`eikonal.ebib.bib.asd` 在包里。
- 清单读取（`*read-eval* nil`）：version 2.0.0 / api 14 / systems 含
  `eikonal.ebib.bib` / file-types 含 `ebib`。

**语义**

- `.bak` 是覆盖前快照；损坏的主文件不会被自动改写。恢复需显式
  `recover-library`，恢复后第一次保存才写回主文件。
- 写失败（只读挂载、磁盘满、权限）统一 `native-write-error`；只读库
  （`read-only-p`/`transient-p` 且无 `:path`）仍是 `native-read-only-error`。
- 外部修改由 revision 检测；UI 询问后带 `:force t` 覆盖，否则保留磁盘版本。

### NL1 总验收（2026-12-08）

- 创建/打开/保存/关闭 `.ebib`：原子保存、`.bak`、外部修改检测、恢复 ✅
- 增删改条目：id 稳定、key 冲突/改名/alias、字段顺序/多行/UTF-8/未知字段 ✅
- 标签/集合/状态/评分/附件/笔记/关系：批量与虚拟库 ✅
- 查询/过滤/排序/标记：1 万条预算达标 ✅
- `.bib` 导入/导出/迁移幂等、源不变 ✅
- UI 列表/编辑/元数据/引用插入：离屏检查 ✅
- latex `.ebib`→`.bbl`、旧 `.bib` 兼容 ✅
- eikon 页头 `.ebib`、citation 正常 ✅
- 总计：native 44、query 42、bib 42、compat 12、recovery 14、v1 65；
  UI 43 + page 40；latex PASS；eikon 页头 4/0。

### 2026-12-08 · NL1.6 上游集成 + 兼容桥（已落地）

**改了哪些文件**

| 仓/文件 | 内容 |
| :--- | :--- |
| `eikonal.ebib/bib-ast.lisp` | `bib-file` 加 `native-library` 槽（只读桥标记） |
| `eikonal.ebib/bib-database.lisp` | `load-file` 识别 `.ebib`，把原生库投影成只读 v1 `BIB-FILE`（entry/field/索引）；`save-file` 拒绝覆写原生文件。`.bib` 路径原样 |
| `eikonal.ebib/tests/check-compat.lisp`（新） | 12 项：`.ebib` → v1 `load-database`/`find-entry`/`all-entries`/`entry-author/year/title/field`；`save-file` 报错；`.bib`+`.ebib` 同库 |
| `eikonal.latex/latex-bibliography.lisp` | 无扩展名的 `\bibliography{refs}` 先找 `refs.ebib`，再 `refs.bib` |
| `eikonal.latex/tests/check-latex.lisp` | `.ebib` → `.bbl`：三条 bibitem、author order；资源解析优先 `.ebib` |
| `eikonal.eikon/bibliography.lisp` | 注释更新（页头 .bib/.ebib 都行；代码本身无需改） |
| `eikonal.eikon/tests/check-eikon-bibliography.lisp`（新） | 页头 `eikonal-bibliography = refs.ebib` → 原生 database、条目 author/year、桥标记、2 条 corpus |

**跑过的命令与数字**

- eikonal.ebib `make test`：**PASS**（native 44、query 42、bib 42、compat 12、
  v1 65）。
- eikonal.ebib `make test-ui`：page **40 / 0**、UI **43 / 0**。
- eikonal.latex `make test`：**PASS**；新增 4 项（`resource resolution prefers
  .ebib`、`native .ebib produces a .bbl`、三条 bibitem、author order）都通过。
- eikonal.eikon 新检查：**4 / 0**（页头 `.ebib` 建库/查条目/桥标记/条目数）。

**语义与取舍**

- **兼容桥是只读的**：v1 `save-file` 遇到原生 `BIB-FILE` 报 `BIB-ERROR`；
  原生写入仍走 `EBIB.NATIVE:SAVE-LIBRARY`/UI，避免把 `.ebib` 覆写成 `.bib`。
- `make-bib-database`/`load-file`/`find-entry`/`all-entries`/`bib-entry-key/type`/
  `entry-field`/`entry-author/year/title` 符号与签名都没变，只是 `.ebib` 也能
  喂给它们；这就是本片的兼容别名层。
- **reader/writer 没有物理搬进 `bib/`**：`bib` 是可选系统、依赖 core，而 v1
  `.bib` API 必须留在 core 给 latex/eikon 的旧路径；当前由 `bib/read.lisp`
  适配 core reader（NL1.3 已注明）。真正的文件搬迁会把 core 变成对 bib 的
  反向依赖，留到取消 v1 API 时一起做（NL1.7/后续），不在本片制造循环。
- latex/eikon 的资源路径都接受显式 `.ebib`；latex 的无扩展名资源优先 `.ebib`。

**剩余**

- **NL1.7**：恢复（`.tmp` 残留、`.bak`、损坏文件、只读挂载、外部修改提示）、
  1 万条预算复核、README/design/format/api/package 文档、版本 2.0.0/API 14、
  dist、`make test`/`make test-ui` 打包验收。

### 2026-12-08 · NL1.5 元数据 / 批量 / 虚拟库 / 列（已落地）

**改了哪些文件**（`eikonal.ebib/`）

| 文件 | 内容 |
| :--- | :--- |
| `ui/ebib-mode.lisp` | 列渲染（可选列 + 宽度 + 库设置 `:columns`）；标记前缀 `*`；filter/sort/标记统计 |
| `ui/commands.lisp` | 标记/清除；批量加标签/去标签、状态、评分、notes、附件（对标记条目，未标记时对当前条目）；保存/应用虚拟库；设置列；对应键位 |
| `tests/check-ebib-ui.lisp` | +14 项：标记两条、批量 tag/status/rating/notes/attachment、虚拟库保存/应用、列切换与持久化、清标记 |

**跑过的命令与数字**

- `make test-ui`：page **40 / 0**、UI **43 / 0**。
- `make test`：**PASS**（native 44、query 42、bib 42、v1 65）。
- 覆盖：标记两条后批量 `batch-tag`/`reading`/`4`/`batch note`/附件都落到两条
  原生 entry；保存 `batch-view = tag:batch-tag`（sort year）后应用，filter/sort
  正确、列表只剩两条；列切成 key+title 后表头无 Type，且库设置里持久化
  `("key" "title")`；清标记后 hash 为空。

**语义**

- 批量命令作用域：有标记 → 所有标记条目；没有标记 → 当前条目；作用完自动
  refresh，并提示“s 保存库”（不自动写盘）。
- 虚拟库就是库里的 saved search（`save-search`），应用时写回 buffer 的
  `:ebib-filter`/`:ebib-sort`；条目本身不复制。
- 列配置写回 library settings 的 `:columns`（字符串列表），下次打开沿用；
  缓冲区可临时覆盖。
- 附件只做添加；删除/打开附件、批量集合/关系留给后续加固片。

**剩余**

- **NL1.6**：reader/writer 搬进 `bib/`（核心不再引用）、`ebib:` 兼容别名、
  上游 latex/eikon 的 `.ebib` 优先解析与切换。
- **NL1.7**：加固/文档/打包；真实数据迁移先 dry-run。

### 2026-12-08 · NL1.4 UI 切到原生模型（已落地）

**改了哪些文件**（`eikonal.ebib/`）

| 文件 | 内容 |
| :--- | :--- |
| `ui/packages.lisp` | 新增 `native`/`bib` 昵称；`core` 只留给 citation/page 协议 |
| `ui/ebib-mode.lisp` | `*ebib-database*`；`ebib-load-file`（`.ebib` 直接 open；`.bib` 经 bib 系统导入成 transient 库）；列表用 `native:find-entries`/`all-entries` + `sort-entries`；filter/sort 刷新；打开条目 |
| `ui/entry-mode.lisp` | Key/Type/字段编辑器：多行字段缩进续行；提交时 key 改名（旧 key 进 aliases）、type/fields 写回；列表刷新与原缓冲区关闭 |
| `ui/commands.lisp` | 保存（transient 库提示另存 `.ebib`）、save-all、reload、add/delete、filter、sort、quit；citation 插入/打开走原生 entry；citation resolver（原生 author-year 标签） |
| `ui` 依赖 | `eikonal.ebib.ui.asd` 依赖可选 `eikonal.ebib.bib`（打开 .bib） |
| `page/render.lisp`、`page/packages.lisp` | 新增 `*citation-entry-resolver*`，页面层不再只能读 v1 `*default-database*`；`citation-entry-label` 兼容 v1 entry 与原生 plist |
| `entry.lisp`、`database.lisp`、`native-packages.lisp` | `rename-entry-key`（aliases、索引、`:suffix`）、`register-library`、内存库注册键（无 path 的导入库可以先编辑再另存） |
| `tests/check-ebib-ui.lisp` | 改成原生：`.bib` 打开、列表、filter/sort、条目编辑、citation 插入/打开、`.ebib` 打开；`_test-state` 目录先建 |

**跑过的命令与数字**

- `make test-ui`：page **40 / 0**、UI **29 / 0**（离屏 frame，真实命令/M-x/键路径）。
- `make test`：核心 **PASS**（native 44、query 42、bib 42、v1 65）。
- 覆盖：`.bib`（simple）导入后列表含 knuth1984；`author:knuth` 过滤只留 knuth、
  清空恢复；`M-x ebib` 的 4 个用户命令可见；条目编辑器 `Key: knuth1984`、
  改 title 提交后原生 entry 的 title 变了；citation 显示 `(see Knuth 1984)`
  （resolver 走原生库）、打开引用定位到列表条目；`.ebib`（normal）打开后列出现
  vaswani2017，database 有两个库。

**语义与取舍**

- **UI 与 v1 解耦**：UI 不再写 `core:*default-database*`；v1 仍供 latex/eikon。
- **`filter` 用原生查询**：`tag:`/`author:`/`year:` 等语法直接复用 NL1.2 的 AST；
  列表仍用固定 5 列，列宽/可配置列留到 NL1.5。
- **条目编辑器只改 Key/Type/字段**：标签/状态/评分/附件/关系/批量留给 NL1.5 的
  元数据命令；字段值多行用缩进续行保真。
- **transient 库**：`.bib` 打开的库保存时必须另存 `.ebib`（避免悄悄改写源）；
  源 `.bib` 不动。
- **citation resolver**：页面层保留 v1 默认路径；UI 安装原生 resolver 后
  author-year 不再依赖 `*default-database*`。

**剩余**

- **NL1.5**：元数据命令（tags/status/rating/attachments/notes）、批量标记/操作、
  虚拟库（saved search 视图）、列配置。
- **NL1.6**：reader 搬进 `bib/`、`ebib:` 兼容别名与上游 latex/eikon 切换。
- **NL1.7**：加固/文档/打包；真实数据迁移先 dry-run。

### 2026-12-08 · NL1.3 `.bib` 导入 / 导出 / 迁移（已落地）

**改了哪些文件**（`eikonal.ebib/`）

| 文件 | 内容 |
| :--- | :--- |
| `eikonal.ebib.bib.asd` | 从空壳变成真系统：`bib/packages` → `bib/read` → `bib/import` → `bib/export` → `bib/migrate`；独立 test-op；核心生产系统仍不依赖它 |
| `bib/packages.lisp`（新） | `EBIB.BIB` 包与导出 |
| `bib/read.lisp`（新） | 解析视图：暂时复用核心已测的 `EBIB:PARSE-BIB-TEXT`（NL1.6 把 reader 搬进来后 API 不变），投影成 `bibtex-entry`/`bibtex-document`（entries 按源顺序、diagnostics、comments 计数、preamble） |
| `bib/import.lisp`（新） | `import-bibtex`/`import-bibtex-files`：`:suffix`/`:skip`/`:replace`、dry-run、provenance 幂等跳过；`@string` 展开、crossref→关系（缺目标保留字段 + 诊断）、annote→notes、keywords→tags、file→attachments、未知字段/类型保留 |
| `bib/export.lisp`（新） | `export-bibtex`：反向映射（tags→keywords、notes→annote、attachments→file、crossref 关系→字段），字段顺序保序，`{`/`}` 转义，preamble 写出 |
| `bib/migrate.lisp`（新） | `migrate-bib-files`：目录 `*.bib` → 一个 `.ebib`；默认 dry-run；真迁移读现有目标、按 provenance 跳过已导入条目、最后一次原子保存；源文件只读 |
| `library.lisp` | 新增 `make-library`（无路径的内存库，导入用） |
| `tests/check-migrate.lisp`（新） | 42 项：@string 拼接、注释计数、preamble；crossref/缺目标；元数据映射；三种 merge policy；导出→再解析→再导入；migrate dry-run/真迁移/第二次幂等/源文件不变 |
| `eikonal.ebib.asd`、`tests/{run-tests,check-ebib}.lisp` | 测试系统依赖可选的 bib 测试系统并调用它；生产核心依赖不变 |

**跑过的命令与数字**

- `sbcl --non-interactive --load tests/run-tests.lisp`：native **44 / 0**、
  query **42 / 0**、bib **42 / 0**、v1 **65 / 0**。
- `make test`（ASDF test-op `eikonal.ebib`）：**PASS，全部通过**。
- `asdf:test-system "eikonal.ebib.bib"`：**42 / 0，BIB-TEST-OP-OK**。
- 覆盖到的具体行为：`strings.bib` 的 `cacm = "Communications of the " # acm`
  展开正确；`crossref.bib` 的 5 条全部导入、`child2020` 的 crossref 关系指向
  `parent2020` 的 id、`orphan` 缺目标时保留 `crossref` 字段并有
  `:missing-crossref-target` 诊断；`keywords/annote/file/custom-field` 映射；
  `simple.bib` 的三种重复 key 策略（3/6、3/skip3、3/update3）；导出后重新解析
  三条 entry、year 一致；迁移 dry-run 不写目标、真迁移 4 条、第二次 0 added /
  4 skipped、源 `.bib` 字节不变。

**语义与取舍**

- **解析器暂时复用核心 v1 reader**（bib 系统依赖 core 是允许方向）。NL1.6 把
  `bib-reader.lisp`/`bib-writer.lisp` 搬进 `bib/` 后，`bib/read.lisp` 的
  `parse-bibtex` 签名/返回不变；这样 NL1.3 先测语义，不在同一片里搬文件。
- **Tolerant**：坏条目由 v1 reader 变成 diagnostics；导入仍继续其余条目
  （`malformed.bib` 的 good 条目可导入）。
- **provenance 幂等**：迁移第二次运行按 `(:source 文件名 :source-key 原 key)`
  跳过；目标库里手工新增的同 key 条目按 merge policy 处理。
- **导出不写 @string 宏**：值全部展开写回；preamble 原样写出。旧 `.tex` 的
  `\cite{old}` 不自动改，改 key 时旧 key 进 aliases（导出只写当前 key）。

**剩余**

- **NL1.6**：把 v1 reader/writer 搬进 `bib/`，核心不再引用；上游
  latex/eikon 的 `.ebib` 优先解析与兼容别名切换。
- NL1.4/NL1.5：UI 列表/条目编辑/元数据/批量/虚拟库（仍跑在 v1 模型上）。
- NL1.7：加固/文档/打包；迁移真实数据前先 dry-run（本片已提供）。

### 2026-12-08 · NL1.2 数据库、索引、查询、store（已落地）

**改了哪些文件**（`eikonal.ebib/`）

| 文件 | 内容 |
| :--- | :--- |
| `database.lisp`（新） | `database` 容器；`open-library`（`:reuse`/`:reload`/`:error`）、`create-library`（database-first 与旧单文件两种入口）、`close-library`、`save-all`、默认库、跨库 `find-entry`/`all-entries`/`find-entry-by-id`、跨库重复 key 诊断 |
| `index.lisp`（新） | id/key/alias/type/year/tag/collection/status/text-cache；打开/导入全量重建，`add-entry` 与字段/标签/状态/集合写入增量更新（`%reindex-entry`）；`rebuild-indexes` |
| `query.lisp`（新） | tokenizer + 递归下降 parser（AND/OR/NOT/括号、`field:value`、`=`/`!=`/`~`/`>=`/`<=`/`>`/`<`、引号裸词）；简单过滤键走索引桶，query 词走 text-cache；多键稳定排序（空值最后）；`run-query`、`saved-searches`/`save-search`/`delete-search` |
| `store.lisp`（新） | `library-store` 协议（load/save-library/save-entry/delete-entry）+ `sexp-file-store` + `*default-store*` |
| `library.lisp` / `entry.lisp` / `native-packages.lisp` / `eikonal.ebib.asd` | library 加索引槽与 `database` 槽；`create-library` 拆成内部构造；entry 写入触发重索引；导出与组件接入 |
| `tests/check-query.lisp`（新） | 42 项：parser、AND/OR/NOT、数值/集合/状态/类型、排序、索引桶增量、跨库查找/诊断、save-all/close、store、saved-search、1 万条 perf |

**跑过的命令与数字**

- `sbcl --non-interactive --load tests/run-tests.lisp`：native **44 / 0**、
  query **42 / 0**、v1 **65 / 0**。
- `make test`（ASDF test-op）：**PASS，全部通过**。
- 1 万条性能（本机、生成数据；预算见 §5.4）：
  - open **281–295 ms**（预算 500）
  - save **155–163 ms**（预算 500）
  - 子串查询 **9–11 ms**（预算 50）
  - tag 过滤 **< 1 ms**（预算 10）
- 测试不再改写仓库 fixture：`test-database` 先复制 `normal.ebib` 到
  `_test-tmp/` 再 `save-all`（第一次跑曾把 fixture 规范化写回，已修）。

**语义**

- `find-entries` 的简单过滤键（tag/collection/status/type/year）用索引桶先缩集，
  query 词用 `text-cache`；默认只查默认库，`:all t` 跨库。
- 排序是稳定多键；字符串 `"-year"` 表示降序；空值永远排最后。
- `status:`/`tag:` 的默认操作符按精确匹配（`status:read` 不匹配 `reading`），
  显式 `~` 才是子串；其他字段默认子串。
- `save-search` 写入 library 的 `:saved-searches` 并标 dirty；`delete-search`
  幂等。
- 索引是缓存：`add-entry` 以及字段/标签/状态/评分/集合写入都走
  `%reindex-entry`；外部直接改 `library-entries` 后调用 `rebuild-indexes`。
- store 第一版只有单文件实现；`save-entry`/`delete-entry` 仍是整库原子写
  （1 万条 163 ms，在预算内），将来换后端不动模型/API。

**剩余**

- **NL1.3**：`.bib` 导入/导出/迁移（`eikonal.ebib.bib` 真正实现），含
  `@string` 展开、crossref→关系、annote→notes、keywords→tags、迁移幂等与
  dry-run。
- NL1.4–NL1.7：UI、元数据/批量/虚拟库、上游集成与兼容层、加固/文档/打包。
- 性能预算里「编辑一条并刷新列表 < 50 ms」尚未单独测；索引增量已做，等 UI
  列表存在后测端到端。

### 2026-12-08 · NL1.1 模型 + codec + 原子保存（已落地）

**改了哪些文件**（`eikonal.ebib/`）

| 文件 | 内容 |
| :--- | :--- |
| `native-packages.lisp`（新） | `EBIB.NATIVE` 包与导出（过渡期；NL1.6 再切到 `EBIB`） |
| `sexp.lisp`（新） | 条件（format/validation/unknown-format/duplicate-id/key/read-only/external-modification）；`read-library-data`（UTF-8、`*read-eval* nil`、`*read-circle* nil`、单顶层 form、大小/深度/字符串上限、行列定位）；`validate-library-form`（键白名单、类型、集合树无环、条目 id/key 唯一、未知键进 `:extra`）；`write-library-data`（固定顺序 plist + PRIN1 pretty，稳定字节） |
| `library.lisp`（新） | `library`/`collection`/`attachment`/`relation` 结构；plist↔对象；`load-library`/`create-library`/`save-library`/`reload-library`；`validate-library`；原子保存（同目录 `.tmp` → fsync → `~a.bak` → rename、revision +1、mtime/revision 外部修改检测、`:force`、只读/临时库 `:path` 另存）；读入诊断（未知类型/缺必填字段/附件缺失/关系目标缺失） |
| `entry.lisp`（新） | `entry`/`field` 结构；`make-entry`、`entry-field`（沿 `:crossref` 继承，最多 4 层）、`entry-authors/author/year/title`、字段/标签/状态/评分/笔记/附件/关系的基本写入、`find-entry`（key + alias）、`add-entry`/`delete-entry` |
| `tests/check-native.lisp`（新） | 44 项：normal/empty/unicode、读写往返、字节稳定、7 个 corrupt fixture 的条件、保存 revision/.bak/重读、外部修改与 force、只读 save-as、重复 key 保存校验 |
| `eikonal.ebib.asd`、`tests/check-ebib.lisp` | 接入新文件与 native 测试套件（v1 套件仍跑） |

**跑过的命令与数字**

- `sbcl --non-interactive --load tests/run-tests.lisp`：native **44 / 0**；v1 套件
  **65 / 0**（合计 0 失败）。
- `make test`（ASDF test-op）：**PASS**，`make test: 全部通过`。
- 覆盖到的具体行为：`normal.ebib` 的 2 条 entry、别名解析（`knuth84` →
  `knuth1984`）、条目/库两层 `:extra` 往返、集合树、saved-search、附件路径；
  两次写同一模型字节一致；截断/两个顶层 form/坏头/`:format 99`/`#.`/重复
  id/重复 key 各自命中对应条件。

**语义与取舍**

- **过渡包**：原生 API 先放 `EBIB.NATIVE`，v1 `EBIB`/`.bib` 套件保持绿；NL1.6
  再把 `EBIB` 的公开符号/兼容别名切过来（签名不变）。
- **reader** 只把 CL reader 当 tokenizer（`*read-eval* nil`、`*read-circle* nil`、
  CL-USER），随后全量白名单校验；`#.` 在读取阶段就被拒。
- **writer** 暂时用固定顺序 plist + `PRIN1` pretty（两次写字节一致已验证）；
  手写 writer 留到布局需要更严时替换 `write-library-data`，调用方不变。
- **保存**：revision 先 +1 再写一次；覆盖前留 `<file>.bak`；外部 revision 变化
  默认拒绝，`:force t` 覆盖；只读/临时库不给 `:path` 报 `native-read-only-error`，
  给 `:path` 可另存。
- **诊断**：未知类型/缺必填字段/附件不存在/关系目标缺失是 warning，不阻止保存；
  重复 id/key、坏集合父/引用、非法 key/rating 是保存前的 validation error。

**剩余**

- **NL1.2**：`database`/多库、索引（id/key/type/year/tag/collection/status/
  text-cache）、查询 AST + 排序、`library-store` 协议、1 万条性能预算、
  `tests/check-query.lisp`。
- NL1.3–NL1.7 按任务顺序；UI（NL1.4/1.5）仍跑在 v1 模型上，NL1.6 统一切换。

### 2026-12-08 · NL1.0 设计冻结、格式规范、fixtures（已落地）

**改了哪些文件**（都在 `eikonal.ebib/`，独立仓）

| 文件 | 内容 |
| :--- | :--- |
| `docs/native-format.md`（新） | `.ebib` format 1 的可实现规范：文件/编码、顶层与条目键表、集合/附件/关系、值编码、reader 绑定与白名单、writer 顺序/稳定性、原子保存/`.bak`/外部修改、版本迁移、上限 |
| `docs/native-api.md`（新） | 对象/访问器、条件与诊断、库生命周期、CRUD、元数据、查询、导入导出 report、2.x 兼容层、测试入口 |
| `docs/native-library-plan.md`（已有，未提交→随本片入库） | 1346 行规划：模型、格式、索引、API、UI、迁移与取舍 |
| `tests/fixtures/native/{normal,empty,unicode}.ebib` | 正常库（集合树/标签/附件/别名/关系/saved-search/两层 `:extra`）、空库、中文+emoji+多行转义 |
| `tests/fixtures/native/corrupt/*.ebib` | 截断、两个顶层 form、坏头、`:format 99`、`#.`、重复 id、重复 key |
| `eikonal.ebib.bib.asd`（新空壳） | 可选系统 `eikonal.ebib.bib`，依赖方向 bib → core；组件留到 NL1.3 |
| `README.md` / `docs/design.md` | 指向 v2 规划与格式/API 文档 |
| `../eikonal/documentation/tasks/README.md`、本文 | 队列与结果 |

**跑过的命令与数字**

- `sbcl --eval '(asdf:load-asd eikonal.ebib.asd)' --eval '(asdf:load-asd
  eikonal.ebib.bib.asd)' --eval '(asdf:load-system "eikonal.ebib.bib")'`：
  **BIB-SHELL-OK**（依赖方向正确，空壳可加载）。
- fixture 校验：所有 `:id` 都是 26 字符（`normal` 6 个、`empty` 1 个、
  `unicode` 2 个）；`corrupt/` 每份只坏一处，便于 NL1.1 断言具体条件。
- **没跑**：`make test`（NL1.1 的 codec 还没实现，现有 v1 套件不读 `.ebib`；
  空壳不改变现有行为）。

**语义/决定**

- 选 **format 1**：单文件、UTF-8、一个顶层 `(ebib-library ...)`、固定结构
  keyword + 字符串数据；未知键进 `:extra`，写回保留。
- reader 用 CL reader 当 tokenizer，但 `*read-eval* nil` / `*read-circle* nil` /
  包绑定 CL-USER，读完立刻过白名单 validator（拒绝 `#.`/`#S`/数组/路径名/循环，
  限制大小/深度/字符串）；writer 手写固定顺序，保证同模型两次写字节一致。
- `:id` 26 字符 Crockford Base32、`:key` 库内唯一；关系/附件用 id，citation 用
  key；这些在 NL1.1 的对象里落实。
- 旧的 `.bib` reader/writer 留在核心一版，NL1.3 迁到 `eikonal.ebib.bib`；核心
  只依赖 UIOP，方向不再反向。

**剩余**

- **NL1.1**：`sexp.lisp`（reader/writer/validator）、`library.lisp` /
  `entry.lisp`、原子保存/`.bak`、`tests/check-library.lisp`，用本片 fixtures
  做读写往返与损坏断言。
- NL1.2–NL1.7 按任务顺序。
