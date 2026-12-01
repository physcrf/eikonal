# PJ1 · eikonal.project：ASDF 项目索引与查询

> 状态：**design**（2026-12-01；规划完成，未开工）。
> 来源：讨论「把仓库的 ASDF 树维护成一份文件信息发给 AI 能不能省 token」。
> 结论是：不要发全量索引；做一个 **ASDF 图 + 文件元数据** 的活查询工具，按需返回
> path/签名/用途/反向依赖。定位是个人工作室的内部工具面，不是对外 API。
> 任务窗口规则见 [README.md](README.md)；能力事实以
> [../status.md](../status.md) 为准。**本窗口不新增日常门禁**；`make index` 与
> `make docs` 里的漂移检查都是可选手动目标。
>
> 拥有文件（开工时）：本文、`code/project/**`、`dev/tools/gen-project-index.lisp`、
> `documentation/project-index.sexp`、`Makefile`、`documentation/systems.md`
> 的生成入口、`code/gui/clim-esa/platform-runtime.lisp`（只加 `:project` 查询）、
> `dev/checks/` 里与 project 相关的检查（如有）、文档入口
> （`../README.md`、`../tasks/README.md`、`../../AGENTS.md`）。

## 0. 一句话

给 AI 和作者一个**活的 ASDF 查询面**：按系统、文件、符号问「它在哪、归谁、依赖谁、
改它会影响谁」，每次只返回十几行；不做一棵平行的 ASDF 树，也不把 421 个文件的说明
塞进 prompt。

## 1. 现状与缺口

### 1.1 已经有的

- ASDF 3.3.1 的图原语：`map-systems`、`system-depends-on`、
  `component-depends-on`、`required-components`、`component-children`、
  `component-pathname`、`system-source-file`。
- `system-description` / `component-description`（后者在 `asdf/component` 包，
  顶层 `asdf` 不导出）；eikonal 的 `.asd` 目前都没填。
- [systems.md](../systems.md)：`gen-systems.py` 从 32 个 `.asd` 生成的系统级地图。
- `lisp-apropos` / `lisp-find-definition` / `lisp-methods` / `lisp-who-references`
  / `lisp-describe`：运行时语义查询。
- `platform-lisp-system`：只列已加载系统名，没有图。

### 1.2 缺口

- 没有**反向依赖**：ASDF 只有 `:depends-on` 正向；Quicklisp 的 `who-depends-on`
  只覆盖发行版系统，不覆盖本地 `eikonal.*`。
- 没有「文件用途 / 包 / 顶层定义」的 join：ASDF component 只有名字、类型、路径。
- 没有「改这个文件会影响谁」的入口；现在只能 grep + 读 `.asd`。
- `system-depends-on` 会漏掉 `defpackage :import-from` 的直接依赖（2026-12-01
  已抓到 `eikonal.editor.base` → `eikonal.document`、`eikonal.rich-text` →
  base/document/text.editing 两处漏写）。只信 ASDF 会误判影响面。
- `gen-systems.py` 用正则解析 `.asd`，曾经把主系统与测试系统的 `:depends-on`
  串在一起；再加 per-file 描述会更脆。

## 2. 非目标

- **不**在 `.asd` 里逐文件写 `:description`（421 行 prose 会压垮构建文件，且与
  文件头重复）。`component-description` 只作为可选覆盖：有就优先，没就从文件头读。
- **不**建第二棵 ASDF 树或第二份内容真相；ASDF 永远是构建真相。
- **不**把全量索引/签名表常驻进 prompt；只做查询，结果有 `:limit`。
- **不**索引 `esclados/`、`text-editing/`、`utilities/print-items/` 的内部语义；
  它们标 `:external`，只用于「谁依赖谁」的边界判断。
- **不**索引同级 checkout（`eikonal.clim` / `eikonal.harness` / 八个包）；跨仓
  的关系只记录系统名，不读它们的源码树。
- **不**做成向量库 / RAG / 语言服务器；这是构建图查询，不是语义搜索。

## 3. 设计

### 3.1 系统与文件

```
code/project/
  eikonal.project.asd
  packages.lisp      ; eikonal.project，仅 :use CL，不依赖 editor
  model.lisp         ; system/file 记录、路径规范化、layer 表
  index.lisp         ; ASDF 遍历 + 文件头/defpackage/顶层定义抽取
  query.lisp         ; project-systems/-system/-file/-find-definition/-dependents
  check.lisp         ; project-check：未声明 import、描述漂移、外部边界
  render.lisp        ; sexp / markdown / 一行摘要
  tests.lisp         ; 纯层断言，不加载 editor/CLIM
```

- 系统名 `eikonal.project`，依赖只有 `eikonal.conditions` + ASDF/UIOP。
- **不进** `eikonal.base` / `eikonal.editor` 的启动依赖；平台查询第一次用到时
  `asdf:load-system` 按需加载。
- 不放 `eikonal.api`：这是内部工具面，不是八个包的稳定契约。
- 不放 `dev/tools/` 作为唯一实现：`dev/` 只留生成入口脚本。

### 3.2 元数据来源与优先级

一个文件记录由四处 join：

1. **ASDF**：system / component 路径 / 直接依赖 / component 的 `:description`。
2. **文件头**：第一行 `;;;`（没有就 `:purpose nil`，不猜）。
3. **`defpackage`**：home package、`:use`、`:import-from`、`:export` 计数。
4. **顶层定义**：`defun` / `defmacro` / `defgeneric` / `defmethod` / `defclass` /
   `define-*-command` 的**名字与行号**（不含 body）。

优先级：

- 用途：`component-description`（若作者写了）> 文件头首行 > NIL。
- 系统/层：ASDF system > `code/` 目录映射表（`model.lisp` 里的显式表，不靠猜）。
- 依赖：ASDF `system-depends-on` 为正向；`defpackage :import-from` 为**补充**
  边，单独标 `:declared-p`，不混进 ASDF 图。

### 3.3 查询 API

所有查询返回 plist，默认 `:limit 20`，超了带 `:total`/`:truncated`；不返回文件正文。

```lisp
(project-systems &key layer loaded)
;; => ((:name "eikonal.base" :layer "编辑内核" :files 16 :deps (...)
;;      :dependents (...) :loaded-p t) ...)

(project-system "eikonal.base")
;; => (:name ... :source-file ... :component-count ... :deps ...
;;     :dependents ... :files ((:name "transaction" :path ... :purpose ...) ...))

(project-file "code/document/transaction.lisp")
;; => (:path ... :system "eikonal.document" :layer "document" :lines 473
;;     :purpose "Document transactions: the unit of change every edit goes through."
;;     :packages ("EIKONAL.DOCUMENT")
;;     :definitions ((:kind :macro :name "WITH-DOCUMENT-TRANSACTION" :line 444) ...)
;;     :imports ("EIKONAL.DOCUMENT") :imported-by (...))

(project-find-definition "with-document-transaction")
;; => (:name ... :kind :macro :path ... :line 444 :system "eikonal.document"
;;     :signature "(document &body body)")

(project-dependents "eikonal.base")
;; => (:systems (...) :files ((:path ... :declared-p t) ...))

(project-closure "eikonal.editor" &key (operation 'asdf:load-op))
;; => 传递加载闭包（系统/组件），标出本次是 compile 还是 load

(project-check)
;; => (:undeclared-imports (...) :description-drift (...) :external-touched (...))
```

### 3.4 快照与缓存

- **快照**：`documentation/project-index.sexp`，提交进仓库，给看不到 Lisp 镜像的
  外部 AI / 评审读；格式 `(:format 1 :generated ... :commit ... :files (...))`，
  一行一个文件。
- **生成**：`dev/tools/gen-project-index.lisp` 用 ASDF API 写快照，**不用 Python
  正则解析 `.asd`**；`make index` 调用。
- **校验**：`make docs` 里跑生成器的 `--check`（与 `systems.md` 同款漂移检查）。
- **缓存**：`_eikonal-fasl/project-index.sexp`（gitignore），按 git commit + 文件
  mtime 失效；只给进程内查询加速，不是真相。
- 人读地图继续用 [systems.md](../systems.md)，不另造一份 human doc。

### 3.5 加载与 agent 集成

- 平台查询新增 `:project`（参数 `:query` / `:system` / `:path` / `:symbol`），
  **第一次调用时** `asdf:load-system "eikonal.project"`；失败返回结构化错误，不影响
  编辑器。
- harness 工具 `lisp-project`：薄封装，输出上限固定，禁止把 `project-index.sexp`
  整份返回。
- 与现有 `lisp-*` 的分工：`lisp-*` 回答“运行时是什么”（定义/方法/调用者），
  `project-*` 回答“构建上在哪/归谁/影响谁”；`project-find-definition` 可以复用
  `help-symbol-source-info` 的 path/line，不重复造。
- 人类入口：`M-x project-describe-file`（迷你缓冲一行：system/layer/purpose）；
  不做完整 UI，等查询稳定再说。

### 3.6 层表

`model.lisp` 里维护一张**显式**的 `目录前缀 -> 层` 表（与 architecture §2 的层名
一致：条件 / document / 存储与协议 / 编辑内核 / GUI 工具箱 / 应用 / 排版 / 聊天 /
折叠 / 主题 / 内容样式 / presentation / 宿主 Lisp / 包系统 / 公共 API）。
只按路径前缀匹配，不从内容猜；表变化必须同步 `documentation/systems.md` 的层名。
vendored 路径（`esclados/` 等）一律返回 `:external`，不参与层表。

## 4. 阶段

### PJ1.0 协议与骨架（0.5 天）

- `eikonal.project.asd` / `packages.lisp` / `model.lisp`；记录类型用 `defstruct`
  （`project-system` / `project-file` / `project-edge`），不引入 CLOS 层次。
- 固定 plist 键与错误条件（`project-error` 继承 `eikonal.conditions:eikonal.error`）。
- `tests.lisp`：路径规范化、层映射、`:limit` 截断的纯层断言。

**验收：** `asdf:load-system "eikonal.project"` 在无 editor/CLIM 的镜像里通过；
测试 10+ 条。

### PJ1.1 ASDF 遍历（0.5 天）

- `project-systems` / `project-system`：`map-systems` + `system-depends-on`，
  正向依赖；`component-children` 递归出文件列表。
- `project-closure`：用 `required-components`，明确 `operation` 默认 `load-op`；
  输出标注 operation，避免“compile/load 混着看”。
- 处理版本化依赖 `(:version "foo" "1.0")`、符号/字符串混用、`/` 子系统名。

**验收：** 32 个系统全部可列出；`eikonal.base` 的直接依赖与
[systems.md](../systems.md) 一致；`eikonal.editor/*` 子系统的父子关系正确。

### PJ1.2 文件元数据（1 天）

- 文件头首行、`defpackage`（home/import/export）、顶层定义名+行号；只读源码，
  不编译、不加载被索引的文件。
- `project-file` / `project-find-definition` / `project-search`（按名字/路径 glob，
  返回 path:line，不返回 body）。
- 缓存：同一次生成的索引缓存按 `(truename, mtime, size)` 失效；不跨进程假设。

**验收：** `transaction.lisp` 的 purpose/包/宏定义行号正确；10 次随机
`project-find-definition` 与 `lisp-find-definition` 的 path/line 一致；
单次查询 ≤ 50ms（421 文件，热缓存）。

### PJ1.3 反向依赖与 check（1 天）

- `project-dependents`：`map-systems` 反算系统级；文件级用 `defpackage
  :import-from` 反算，标 `:declared-p`。
- `project-check`：
  - `:undeclared-imports`：`packages.lisp` 的 `:import-from` 不在对应 `.asd`
    `:depends-on` 里（用 PJ1 的目标复现 2026-12-01 的两处漏写）；
  - `:description-drift`：若 `.asd` 写了 `:description`，与文件头首行不一致；
  - `:external-touched`：索引命中了 vendored 路径；
  - `:missing-header`：`code/` 下没有 `;;;` 文件头的 `.lisp`（只报告，不红）。
- 不自动修；只给 path:line 与建议。

**验收：** 人为把 `eikonal.editor.base` 的 `:depends-on` 里删掉
`eikonal.document`，`project-check` 报出 `platform-runtime`/`base/packages` 的
import；恢复后干净。

### PJ1.4 快照与 make 目标（0.5 天）

- `dev/tools/gen-project-index.lisp`：`--write` / `--check`；用 ASDF API 和
  PJ1.2 的抽取器，不重新解析 `.asd`。
- `documentation/project-index.sexp` 首次入库；`make index` 写，`make docs` 的
  `--check` 查漂移；`release-check` 带上。
- 快照不写绝对路径；写 repo 相对路径 + `:commit`。

**验收：** 连续两次 `make index` 除 `:generated` 外逐字节一致；改一个文件头后
`make docs` 红并指出文件；恢复后绿。

### PJ1.5 agent 集成与文档（0.5 天）

- `platform-runtime` 的 `:project` 查询 + harness `lisp-project` 工具；参数/输出
  写进 `documentation/help-system.md` 或 `debugging.md` 的一节。
- 人类 `M-x project-describe-file`（一行）。
- 在 `AGENTS.md` 的验证段加一句：改 `.asd`/系统边界后跑 `make index`。

**验收：** 在活镜像里问三个问题（`project-file` / `project-dependents` /
`project-check`），输出都 ≤ 20 行；不触发编辑器的重画/事务。

## 5. 验收与度量

- `make test` 不新增日常门禁；`eikonal.project/tests` 通过 `asdf:test-system
  "eikonal.project"` 或 `make project-test` 手动跑。
- 正确性：32 个系统、421 个文件全部可枚举；抽查 20 个文件，system/layer/purpose
  与人工判断一致。
- 性能：冷启动（首次建索引）≤ 1s；热查询 p95 ≤ 50ms；快照 ≤ 100KB。
- Token：用 10 个真实导航问题对比「grep + 读文件」与「project 查询」的
  输入 token 与耗时；查询路径应至少省 50%，且不把快照整份进 prompt。
- 已知边界：ASDF 的 `:depends-on` 可能漏（check 只报不修）；文件头缺失只报告；
  外部仓不索引；`.asd` 的 `:description` 可选。

## 6. 风险与取舍

| 风险 | 处理 |
| :--- | :--- |
| ASDF `:depends-on` 漏写，查询给出错误影响面 | `project-check` 用 `defpackage` 补边，标 `:declared-p`；不把补充边混进 ASDF 图 |
| 静态快照漂移 | `make docs --check`；快照只给外部 AI，进程内优先 live 查询 |
| 描述两份真相（`.asd` + 文件头） | 默认只读文件头；`.asd` 的 `:description` 仅作可选覆盖，并查漂移 |
| `.asd` 是代码，不是数据 | 用 ASDF API 而非正则；`gen-systems.py` 保持现状，不扩展到 per-file |
| 加载 `eikonal.project` 拖慢启动 | 不进核心依赖，平台 `:project` 首次调用才 load |
| 查询结果太长 | 默认 `:limit 20`，返回 `:truncated`；不返回 body |
| 层表与 architecture 漂移 | 层表在 `model.lisp` 显式写；`make docs` 对 `systems.md` 的层名做一致性检查 |

## 7. 开工顺序与依赖

1. PJ1.0（骨架）→ PJ1.1（ASDF 图）→ PJ1.2（文件元数据）→ PJ1.3（反向/check）
   → PJ1.4（快照）→ PJ1.5（agent）。
2. PJ1.4 依赖 PJ1.1–PJ1.3；PJ1.5 依赖 PJ1.1–PJ1.3，可与 PJ1.4 并行。
3. 不与 LR/CR/RD 类渲染窗口并行改 `Makefile`；开工前确认没有别的窗口在改
   `documentation/README.md` / `tasks/README.md`。

## 8. 结果（2026-12-01，已完成并归档）

### 8.1 改了什么

- **新系统** `eikonal.project`（`code/project/`）：`packages.lisp` / `model.lisp` /
  `index.lisp` / `query.lisp` / `check.lisp` / `render.lisp` / `tests.lisp`。
  依赖只有 `eikonal.conditions` + ASDF/UIOP；不进 `eikonal.base` /
  `eikonal.editor` 的启动依赖。
- **查询**：`project-systems` / `project-system` / `project-file` /
  `project-find-definition` / `project-search` / `project-dependents` /
  `project-closure` / `project-check` / `project-query`，统一返回 plist；复数查询
  带 `:total` / `:truncated`，默认 `:limit 20`，不返回文件正文。
- **快照与缓存**：`documentation/project-index.sexp`（`make index` 写，
  `make docs` / `make release-check` 跑 `--check`）；进程缓存
  `_eikonal-fasl/project-index.sexp` 按 commit + `(path mtime size)` 失效，已由
  `.gitignore` 覆盖。生成器 `dev/tools/gen-project-index.lisp` 用同一份 Lisp 代码，
  不用 Python 正则解析 `.asd`。
- **入口**：平台查询 `:project`（`platform-runtime.lisp` + `platform-command.lisp`
  分派，第一次调用才 `asdf:load-system`，失败返回结构化错误）；harness 工具
  `lisp-project`（`harness-tool-registration-inspect.lisp`，加入 `:runtime-read`，
  文档计数同步到 32/46）；人用 `M-x project-describe-file`
  （`code/gui/clim-esa/project-command.lisp`，一行 system/layer/行数/用途）。
- **文档**：`help-system.md` §11、`architecture.md` §2/§2.1、`systems.md`（生成）、
  `chat.md` 工具数、`status.md` §1、`AGENTS.md` 验证段、`CHANGELOG.md`。
- **顺带修复**：`project-check` 在实现后扫出 `eikonal.editor.api` 对
  `eikonal.page` 与 `eikonal.editor.base` 的两处历史漏写 `:depends-on`，已补；
  `make systems` 已重生成。

### 8.2 验证

| 命令 | 结果 |
| :--- | :--- |
| `make project-test` | 83/83 通过（解析/路径/层/截断 + transaction.lisp 抽查） |
| `make test` | 377 条核心检查 + 28/197 纯层套件，全绿；加载+运行 6.2s |
| `make smoke` | 5/5 通过（offscreen 开/编辑/撤销/存盘） |
| `make index` ×2 | 除 `:generated` 外逐字节一致 |
| `make project-index-check` | 与快照一致 |
| 快照漂移 | 临时改 `transaction.lisp` 文件头 → `变更 文件 code/document/transaction.lisp`，恢复后绿 |
| 漏写依赖复现 | 临时删 `eikonal.editor.base` 的 `"eikonal.document"` → 报 `code/gui/clim-esa/base/packages.lisp` 的 `EIKONAL.DOCUMENT` import（line 5）；恢复后 `:ok-p T` |
| 平台查询 | `:project` 的 system/file/check 均返回；未知 query 返回 `:status :error`，不抛到编辑器 |
| 定义行一致性 | 10 个函数：`project-find-definition` 与 `help-symbol-source-info` 的 path/line 10/10 一致（宏 `with-document-transaction` 因 SBCL 没记宏来源而不在样本内） |
| 风格 | `python3 tools/check-style.py` 对本窗口新增/改动的文件 0 问题 |

### 8.3 数字

- **系统/文件**：33 个自有系统（含 `eikonal.project`；另 14 个 vendored 系统只作
  依赖边界，共 47），412 个 ASDF 组件文件。`tests/` 与主题数据文件不是 ASDF
  component，不在组件索引里；`code/` 下 430 个 `.lisp` 中有 18 个这类文件。
- **快照**：`documentation/project-index.sexp` 96,511 字节（≤100KB 目标）；省略
  逐文件 `:layer` 与 `:definitions`（层可由系统/路径表恢复，定义按需重建），进程缓存
  仍保留完整定义。
- **性能**：冷建索引 0.82s（含加载 47 个 `.asd`、解析 412 个文件）；缓存命中首查
  0.30s；热查询 360 样本 p50 <1ms、p95 1ms、最大 1ms。
- **token 对比**：10 个真实导航问题（定义/文件/system/反向依赖/search），project
  输出合计 21,034 字节；grep+读文件基线 132,378 字节（基线按「grep 命中 + 答案所在
  文件整读」计，system 问题再算反向依赖 grep），节省约 84%（按 bytes/4 粗估约
  5.3k vs 33.1k tokens）。单项里 system 查询因为返回完整文件清单，字节数不一定最小，
  但仍在总量上明显占优。
- **project-check**：`:undeclared-imports` 0、`:description-drift` 0、
  `:external-touched` 0、`:missing-header` 0，`:ok-p T`。

### 8.4 边界与遗留

- 正向边只信 ASDF `:depends-on`；`defpackage :use` 不作为依赖边（只解析
  `:import-from`），`project-check` 只报不自动修。
- vendored 树（`esclados/`、`text-editing/`、`utilities/print-items/`）不索引文件
  元数据；同级 checkout 只记系统名。
- `M-x project-describe-file` 已编译、注册为用户命令（`fboundp`/`user-command-p`
  为 T），但没有在真实窗口里手工按一次；平台查询与 `make smoke` 已覆盖加载路径。
- 快照是给看不到 Lisp 镜像的读者的投影，不是运行时真相；查询优先进程内 live 索引。

归档位置：[../archive/2026-12-PJ1-project-index.md](../archive/2026-12-PJ1-project-index.md)。
