# 包拆分与遗留工作规划

> 状态：design；最后核对：2026-10-27。
> 范围：rich-text / markdown / math / image / link 出树成普通包，以及原目标 1/3/4
> 的收尾顺序。能力与缺口仍以 [status.md](status.md) 为准；包机制见
> [package-system.md](package-system.md)，链接行为见 [link-system.md](link-system.md)。

## 0. 结论

1. **五个包出树**：四个内置包移到同级 `eikonal.rich-text/`、`eikonal.markdown/`、
   `eikonal.math/`、`eikonal.image/`；链接的数据与行为整体移到 `eikonal.link/`。
   `eikonal` 里不保留第二份源码。
2. **link 全量进包**：`link-object` / `make-link` / `make-link-node`、行内对象方法、
   打开/编辑/导航/外部打开器都归 `eikonal.link`。核心只留 `open-link` 分派入口、
   text-run `:link` 支持和旧 `.eik` 的兼容入口。
3. **缺包不报错，落占位对象**：任何包不存在的 `.eik` 构造形式变成核心的
   `foreign-object`（`:foreign`），页面照常打开；保存时**逐字**写回原始形式。
   这条对 link / image / math / rich-text / latex / pdf 一视同仁。
4. **核心不依赖包**：构建闭包不加载五个包；包专属测试回各自仓库，核心只留集成审计，
   包缺席时显式 skip；新增 `make packages` 汇总入口。
5. **默认体验靠包系统**：推荐包集 + `selected` + 启动自动加载；不再有 builtin 特权，
   主题仍留在内置归档。
6. **先结算再搬家**：先拆当前工作树的混合作业、跑门禁、打基线、收尾目标 4；
   目标 1B/1C 先于 link P1；目标 3 在 markdown 仓里做。

## 1. 基线

### 1.1 仓库与源码位置

五个新仓库已建、有 `origin`，目前都是空仓（只有 `.git`）：

```text
../eikonal.rich-text/   ../eikonal.markdown/   ../eikonal.math/
../eikonal.image/       ../eikonal.link/
```

源码现状：

| 包 | 现在在哪 | 迁移后 |
| --- | --- | --- |
| rich-text | `eikonal/code/builtin-packages/rich-text/` | `../eikonal.rich-text/` |
| image | `eikonal/code/builtin-packages/image/` | `../eikonal.image/` |
| math | `eikonal/code/builtin-packages/math/` | `../eikonal.math/` |
| markdown | `eikonal/code/builtin-packages/markdown/` | `../eikonal.markdown/` |
| link | 散在 `document`、inline-object、chat、API、`.eik` | `../eikonal.link/` |

四个内置包只依赖 `eikonal.api`；math/image/rich-text 另外依赖 `eikonal.clim`，
math 依赖 `eikonal.typesetting`，rich-text 依赖 `eikonal.cluffer`。核心 `.asd`
不依赖这四个系统，拆分风险主要不在构建，而在 `.eik` 数据与包系统假设。

link 目前的核心落点：

- `code/document/objects.lisp`：`link-object` / `make-link` / `make-link-node` /
  `:link` kind / `node-plain-text` 分支；
- `code/gui/clim-esa/base/inline-object.lisp`：链接的度量、绘制、插入、presentation；
- `code/chat/message-node.lisp`：聊天把无样式链接造成 `link-object`；
- `code/api/packages.lisp`：公共 API 导出 link 符号；
- `.eik` 的 `make-load-form` 写成 `eikonal.document:make-link`。

### 1.2 还绑在“内置”上的假设

| 位置 | 现在 | 拆分后 |
| --- | --- | --- |
| `eikonal.package/archive.lisp` | 内置归档扫描代码包 + 主题 | 只保留 `code/themes/` |
| `eikonal.package/manifest.lisp` | `builtin-package-directory` 指向代码包目录 | 从默认发现目录移除 |
| `eikonal/run.lisp` | 把四个包列为“内置系统” | 改为外部包；保留“核心不加载”断言 |
| `dev/check-structure.lisp` | 断言核心不加载四个包 | 保留，并补 `eikonal.link` |
| `dev/check-all.sh` | 部分审计直接加载内置包 | 包专属审计迁走；核心集成审计按包存在跳过 |
| `dev/audits/check-packages.lisp` | 把 markdown 当内置包验证“不复制” | 改用合成 fixture；真实包另做集成审计 |
| `code/document/objects.lisp` + API | link 是核心对象 | 搬到 `eikonal.link`；API 升 v5 |
| `code/chat/message-node.lisp` | 直接造 `link-object` | 运行时查 link 包；没有就退回 text-run |
| `code/base/file-io.lisp` | 直接读 `eikonal.document:make-link` | 缺包时走通用占位读取 |
| 文档 | 多处写 `code/builtin-packages/` | 改为“同级 checkout + 归档安装” |

### 1.3 现成的普通包模板

`eikonal.latex`、`eikonal.ebib`、`eikonal.pdf` 已经是普通包，直接复用其约定：

- 仓库根放 `eikonal-package.sexp` 与 `eikonal.*.asd`；
- 开发时设 `EIKONAL_PACKAGE_PATH=<checkout>`，再 `M-x load-package <name>`；
- 安装时归档里是 `<name>-<version>/`；
- 测试放各自 `tests/`，用 `eikonal/dev/bootstrap.lisp` 拿工作区注册表。

### 1.4 当前工作树

`eikonal` 目前仍有未提交改动：

- `code/gui/clim-esa/chat/chat.lisp`：自动切 surface 小段 + composer 圆角重构大段；
- `code/gui/clim-esa/chat/chat-transcript-caret.lisp`：自动切 surface 钩子；
- 规划文档本身也有未提交整理。

拆包前必须先结算，否则“搬家”和“行为改动”会混在同一个 diff 里。

## 2. 目标形态

### 2.1 普通包的验收定义

一个包算普通包，必须同时满足：

- 源码只在独立仓库，`eikonal` 里没有副本；
- 仓库根有清单、`.asd`、README、测试入口；
- `package-install` 从目录归档复制到 `~/.eikonal.d/packages/<name>-<version>/`；
- `package-load` 按 `:systems` 加载，模式/命令/钩子可用；
- `package-unload` 按 `:commands` / `:hooks` 摘干净；
- 启动 `:selected` 能加载；无依赖者时 `package-delete` 能删；
- 不设 `EIKONAL_PACKAGE_PATH`、只靠安装目录也能加载；
- `.eik` 的对象字段与构造语义不变。

### 2.2 不变量

1. **核心语言中立**：`eikonal.editor` / `eikonal.base` / `eikonal.chat` 不 `require`
   五个包，也不在编译期引用其符号。
2. **一份源码**：迁移完成后删除 `eikonal/code/builtin-packages/`，历史留在 git。
3. **数据契约稳定**：核心 kind 为 `:plain-text` / `:rich-text` / `:math-formula` /
   `:image` / `:foreign`；`:link` 由 link 包注册。旧 `.eik` 的
   `eikonal.document:make-link` 仍可读，新文件写 `eikonal.link:make-link`。
4. **联动走 API/钩子**：包与包之间不引用 `eikonal.math::` 这类内部符号。
5. **测试归属清楚**：包内部测试回包仓库；核心集成测试留 `eikonal`，缺包可 skip。

### 2.3 依赖矩阵

| 包 | ASDF 系统 | ASDF 依赖 | 包级 `:requires` | 提供 |
| --- | --- | --- | --- | --- |
| rich-text | `eikonal.rich-text` | api、clim、cluffer | 无 | 对象 + 属性命令 |
| image | `eikonal.image` | api、clim | 无 | 图片对象 + 占位/缓存 |
| math | `eikonal.math` | api、clim、typesetting | 无 | 公式对象 + 结构编辑 |
| markdown | `eikonal.markdown` | api | 无 | `markdown-mode`、`md` 等 |
| link | `eikonal.link` | api、clim | 无 | link 数据、打开/编辑/导航 |
| latex | `eikonal.latex` | api、clim、base、ebib | `ebib >=0.1` | `latex-mode`、`.tex` |
| ebib | `eikonal.ebib`、`.ui` | uiop / api | 无 | 数据库与 UI |
| pdf | `eikonal.pdf` | api、clim、editor | 无 | `pdf-mode` |

五个包不写 `:requires`：它们依赖的 `eikonal.api`、`eikonal.typesetting`、
`eikonal.cluffer` 是发行版自带系统，不是可安装包。`latex → ebib` 是唯一的包级依赖。

版本：四个对象/模式包用 `:api-version 4`；link 因为搬走 v4 的 link 导出，用 **5**。

### 2.4 link 全量进包

`eikonal.link` 拥有：

- `link-object` / `make-link` / `make-link-node` / `link-object-label` /
  `link-object-url` / `link-object-title`；
- `print-object`、`make-load-form`、`document-object-kind :link`；
- 行内对象 metrics / draw / insert / presentation / 点击；
- `open-link` 方法、`open-link-at-point`、`next-link` / `previous-link`、
  `.eik` 插入/编辑、外部打开器、`link` face 接线。

核心保留：

- `open-link` 分派入口与字符串的“复制到 kill ring”默认方法；
- text-run `:link` 的读取、渲染与命中基础设施；
- `eikonal.document:make-link` 兼容入口：link 包在就转发，不在就返回
  `foreign-object`；
- 旧 `.eik` 形式在缺包时也走区间扫描，保证逐字保存。

行为差异：

| 场景 | 有 link 包 | 没有 link 包 |
| --- | --- | --- |
| `.eik` 链接构造 | 真实 `link-object` | `:foreign` 占位，页面照常打开 |
| 保存占位 `.eik` | 正常写对象 | 逐字写回原始形式 |
| 聊天无样式链接 | 造成 `link-object` | 退回 text-run + `:link`，不可打开 |
| text-run `:link` | 正常读写 | 正常读写，样式仍在 |
| kill ring 链接对象 | 可复制/粘贴 | 没有对象；属性与占位照旧 |
| 帮助链接 | 不受影响 | 不受影响 |

API v5 是 breaking change：`eikonal.api` 移除 link 导出；`eikonal.document` 只保留
`make-link` 兼容入口，不再导出 `link-object` / `link-object-*` / `make-link-node`。
声明 v4 的旧包仍可加载。

### 2.5 包间联动

| 联动 | 机制 | 归属 |
| --- | --- | --- |
| Markdown 链接打开 | text-run `:link` → `open-link-at-point` | link + 核心 surface |
| 聊天链接对象 | `*link-node-maker*` + 运行时查 `EIKONAL.LINK` | chat + link |
| Markdown 图片 | `*markdown-image-resolver*` | image 加载时设置 |
| Markdown/聊天公式 | `*markdown-math-resolver*` | math 加载时设置 |
| `.eik` 链接 | `link-object` + `make-load-form` | link；核心只留兼容入口 |
| LaTeX → 公式 | 以后可选 `latex` → `math` | P6 之后再定 |
| PDF 页作为图片 | `pdf-image` 引用对象 | pdf；不与 image 硬依赖 |
| 引用/`.bbl` | `latex :requires ebib` | 已有 |

## 3. 缺包占位对象

### 3.1 对象

`.eik` 是可执行 Lisp；`(eikonal.link:make-link ...)` 在包缺失时会在**读阶段**报错，
所以不能只靠 eval 的 handler。核心新增通用占位：

```lisp
(defclass foreign-object ()
  ((name :initarg :name :reader foreign-object-name)        ; "eikonal.link:make-link"
   (source :initarg :source :reader foreign-object-source)  ; 原始区间文本
   (arguments :initarg :arguments :reader foreign-object-arguments)))
```

- `document-object-kind` 返回 `:foreign`，加入核心 kind；
- `source` 是原始区间文本，保留空白、换行、注释与参数顺序；
- `name` 只用于显示/解析，不参与保存；
- 行内对象：metrics 按标签量，draw 画 `[missing: eikonal.link:make-link]`；
- `node-plain-text` 返回占位标签或空串，复制时保留可读信息；
- 不是真实类的子类；装包后需要显式解析才会变回真实对象。

### 3.2 读取

按**顶层形式**处理，不整文件预扫描；这样 `.eik` 开头若先
`(asdf:load-system "eikonal.link")`，后面的形式能看到真实包。

1. 正常 `read` + `eval` 当前形式。
2. 只有 package-not-exist（或旧构造名的所属包缺失）才回退：用括号/字符串/注释/
   字符字面量/`|...|` 转义感知的扫描器截取该形式原文，并记录每个缺包符号的区间。
3. 缺包符号在调用位置时，取所在列表 `(` 到匹配 `)` 的整段原文作为 `source`；
   在值位置时，`source` 就是符号本身。每个调用/符号分配唯一 id；嵌套调用各有 id，
   外层 `source` 始终取原文，不受内层改写影响。
4. 把缺包 token 替换成 `eikonal.foreign::|ph-<id>|`，只替换 token，不重排参数、
   不动空白；为每个 id 设置构造函数（调用位置）或占位值（值位置）。
5. 读并求值改写后的形式；已有包的调用不变，缺包调用变成 `foreign-object`。
6. 下一个形式继续；非缺包错误（包存在但符号不存在、参数错、宏展开错）仍按原错误报。
7. 旧 `eikonal.document:make-link` 登记为“搬迁构造名”：link 包不在时也走
   同一套区间扫描，保证旧文件同样逐字保真。

不临时创建同名包：那会让 `find-package` 谎报包已存在，并可能与真实 `defpackage`
冲突。改写 token 不碰包注册表。

### 3.3 保存

- `document-value-form` 遇到 `foreign-object` 时返回 `literal-form`；
- `literal-form` 的 `print-object` 直接把 `source` 写到流里；
- 文件里仍是原始形式（如 `(eikonal.link:make-link "label" "url")`），不是
  `make-foreign-object` 包装；
- 装包后再打开同一文件，会正常构造真实对象；
- 删除占位对象，保存时自然去掉该形式。

“保真”的范围：

- 保证**占位对象本身**逐字不变：内部换行、缩进、行尾/块注释、参数空白与顺序；
- 不承诺整个 `.eik` 文件字节级 round-trip；其余区域仍走现有 document 序列化；
- 验收：载入 → 不编辑直接保存 → 截取该对象形式，与原文比较要求字节级相等。

### 3.4 解析与显示

- `M-x resolve-foreign-objects`：装包后重新读取每个 `source`，成功就替换；
- `M-x list-foreign-objects`：列出本文档的缺包对象；
- 状态行可显示“N 个缺包对象”；
- 保存不因占位对象被拒绝。

### 3.5 边界

- 只处理“包不存在”的限定符号；包存在但符号/版本不对，仍是普通错误。
- 主要处理页面元素/行内对象位置；顶层非页面代码即使落成占位，也会在页面校验阶段
  报错，不保证可运行。
- `#'pkg:sym` 这类函数指示符位置第一版按值占位，后续再补规则。
- 占位机制不执行缺包函数，只把调用变成数据。

## 4. 仓库模板

### 4.1 目录

```text
eikonal.<name>/
  eikonal-package.sexp
  eikonal.<name>.asd
  packages.lisp
  <源码>.lisp
  tests/
    run-tests.lisp
    check-<name>.lisp
  README.md
  LICENSE
  .gitignore
  Makefile
```

### 4.2 清单

```lisp
(:name "markdown"
 :version "0.1.0"
 :api-version 4
 :kind :runtime
 :summary "Markdown major mode for eikonal"
 :description "Markdown 主模式：标题、引用、列表、围栏、表格与链接"
 :systems ("eikonal.markdown")
 :entry-system "eikonal.markdown"
 :requires ()
 :provides (:modes ("markdown-mode")
            :file-types ("md" "markdown" "mdown" "mkd"))
 :commands (markdown-preview normalize-markdown-buffer markdown-toggle-task-at-point)
 :hooks (markdown-mode-hook))
```

要点：

- `:api-version`：四个对象/模式包用 4；link 用 5；
- `:commands` / `:hooks` 必须列全，卸载才能摘干净；
- `define-runtime-package` 的 version/api/commands 与清单保持一致。

### 4.3 测试

```sh
cd ../eikonal.markdown
make test
# 或 sbcl --non-interactive --load tests/check-markdown.lisp
```

测试通过 `../../eikonal/dev/bootstrap.lisp` 拿工作区注册表，再加载自己的系统。
只有真窗口用例用 `SDL_VIDEODRIVER=offscreen`。

测试可以跨包（markdown 测 image/math resolver、rich-text 与公式混排），但这些依赖
只出现在 `tests/`，不写进运行系统的 `:depends-on`。

## 5. 阶段计划

### 5.0 总表与关键路径

| 阶段 | 内容 | 归属 | 估计 | 退出条件 |
| --- | --- | --- | --- | --- |
| P0 | 结算工作树、门禁、基线、目标 4 | `eikonal` | 0.5–1 轮 | 工作树干净；门禁全绿；基线标签 |
| P1 | 五仓骨架、workspace helper、`make packages`、归档 | 五仓 + `eikonal/dev` | 1 轮 | 骨架提交；归档索引可生成 |
| P2 | 四包迁移 | 四个新仓 | 3–5 轮 | 每包测试/安装/加载/卸载；内置副本删除 |
| P2.5 | link 数据层、API v5、占位机制 | link + 核心 | 1.5–2 轮 | 核心不加载 link；新旧 `.eik` 都可测 |
| P3 | 包系统与推荐包集 | `eikonal` | 1–2 轮 | 无 builtin 代码依赖；安装/自动加载/卸载全通 |
| P4 | link 行为 P0–P4 | link + 核心钩子 | 3–4 轮 | 点击/跟随/外部打开/编辑/主题 |
| P5 | 遗留作业：目标 1、3 + image | 核心 / markdown / image | 4.5–6.5 轮 | 旧目标完成；旧聊天层删除 |
| P6 | 与 latex / ebib / pdf 联动 | 各自仓库 | 1–2 轮 | 跨包 `.eik`；依赖生命周期 |
| P7 | 收尾与发布 | 全部 | 1 轮 | 五仓测试/标签；全部门禁 |

粗估 **17–25 轮**，不含“严格任意乱序 undo”的可选 3–5 轮。

关键路径：

```text
P0 -> P1 -> P2 四包迁移 -> P2.5 link 数据层 -> P3 -> P6 -> P7
P2.4 -> P5.2（Markdown 表格边界）
P2.2 -> P5.3（image P0/P1）
P0 -> 目标 4
P2.5 -> P4.P0/P2
P2.5 + P5.1B/C -> P4.P1
```

硬依赖：

1. 目标 1B（聊天只剩 surface）必须先于 link P1，否则要维护两套链接命中。
2. P2.5 的 API v5 必须先于 P3/P4，否则 link 符号和清单会反复改。

### P0 — 结算当前工作树（0.5–1 轮）

- [ ] 把 `chat.lisp` 的自动切 surface 小段与 composer 圆角重构拆成两个 commit；
      composer 若没有对应审计，单独分支/stash。
- [ ] 文档改动单独提交。
- [ ] 跑 `make check` / `make audit` / `make workspace`，修到全绿。
- [ ] 打 `pre-package-split` 标签，记录内置包与 link 相关文件的 HEAD。
- [ ] 目标 4 按“每窗独立栈 + 栈顶保护”收尾，补真实分窗回归。

**退出条件**：工作树干净；三条门禁全绿；基线标签存在。

### P1 — 基础设施（1 轮）

- [ ] 五仓骨架：README、LICENSE、`.gitignore`、`Makefile`、清单、`.asd`、
      `tests/run-tests.lisp`，先提交空骨架。
- [ ] `eikonal/dev/package-workspace.lisp`：发现同级 checkout，绑定
      `*package-directories*` / `*package-archives*`。
- [ ] `dev/check-package-repos.sh` + `make packages`：逐仓测试，缺席明确 skip。
- [ ] `dev/build-package-archive.sh`：`dist/<name>-<version>/` → 汇总归档 +
      `archive-contents.sexp`；临时目录 install/load/unload 冒烟。
- [ ] `extending.md` / `README.md` 写清 `EIKONAL_PACKAGE_PATH` 与
      `EIKONAL_PACKAGE_ARCHIVE_PATH` 两条路径。

### P2 — 四包迁移（3–5 轮，可并行）

顺序：**rich-text → image → math → markdown**。前三个是对象包；markdown 与模式/
文件类型/审计耦合最多，放最后。

每个包的固定动作：

1. `git mv` 源码到新仓库根，提交里写来源 commit。
2. `.asd` 放仓库根，补测试系统与 `:in-order-to`。
3. 清单补 `:api-version`、`:commands`、`:hooks`、`:summary`，与
   `define-runtime-package` 对齐。
4. 包专属审计迁到 `tests/`，改 bootstrap 路径；加 `tests/run-tests.lisp`。
5. 删除 `eikonal/code/builtin-packages/<name>/`；更新 `run.lisp`、
   `check-structure`、`check-all.sh` 和文档路径。
6. 验收：新仓 `make test`；`EIKONAL_PACKAGE_PATH` 下 `load-package`；归档安装；
   `package-unload` 干净；核心 `make check` 不回归。

细分：

- **rich-text**：迁 `check-rich-text-objects`；核心保留 `check-rich-text` /
  `check-rich-text-framework`；命令 `edit-rich-text-at-point` /
  `edit-rich-text-attributes`。
- **image**：迁 `check-image-object`；清单不声明 `:file-types`；P5.3 再做 P0/P1。
- **math**：10 个文件，`symbols.lisp` / `symbols-unicode.lisp` / `cm-metrics.lisp`
  是生成文件；迁 5 个 math/formula 审计；更新三个生成器输出路径并重跑 diff。
- **markdown**：迁 `check-markdown` / `check-markdown-structure`；核心保留
  `check-document-capabilities` / `check-main-surface` 的集成用例；目标 3 在 P5.2。

### P2.5 — link 数据层迁移（1.5–2 轮）

五包里唯一动核心 API 的迁移，单独排。

1. **搬数据**：从 `document/objects.lisp` 移走 link 类、构造函数、print/load-form、
   `:link` kind；从 `inline-object.lisp` 移走 link 的 metrics/draw/insert/
   presentation。新仓库按 `objects.lisp` + `render.lisp` + `commands.lisp` 分层。
2. **核心收口**：核心 kind 保留四类并加 `:foreign`；新增
   `document-object-plain-text` 泛函（link 包为 link-object 返回 label）；
   `eikonal.document:make-link` 只留兼容入口；`eikonal.api` 移除 link 导出；
   `+runtime-api-version+` 升 5。
3. **聊天**：`eikonal.chat` 加 `*link-node-maker*`；`message-node.lisp` 优先用 maker，
   否则运行时查 `EIKONAL.LINK:MAKE-LINK-NODE`，再否则退回 text-run + `:link`。
4. **`.eik`**：实现第 3 节的 `foreign-object` 读取/保存；新旧链接形式都覆盖；
   旧形式也登记为“搬迁构造名”，缺包时逐字保真。
5. **测试**：迁移 `check-document-model` / `check-document-eik` / `check-eik-mode`
   的 link 段到 link 仓；chat 审计覆盖有/无 link 两条路径；新增
   `check-foreign-objects`（缺 link/image/math，字节级保存）；门禁断言核心不加载
   `eikonal.link`。

**验收**：核心不加载 link 且能构建；有 link 时新旧 `.eik` 链接往返；无 link 时
链接占位、保存逐字不变；聊天两种路径都可测。

### P3 — 包系统与推荐包集（1–2 轮）

- [ ] 内置归档只留 `code/themes/`；默认发现目录去掉 `builtin-packages/`。
- [ ] `package-install` 复制目录时跳过 `.git`、`_eikonal-fasl/`、`dist/`。
- [ ] 启动 `:selected` 加载 selected 包时，把运行时依赖一起加载（`latex` → `ebib`）。
- [ ] `package-unload` 检查依赖者，被依赖时拒绝或要求 `:force`。
- [ ] 推荐包集：`("rich-text" "image" "math" "markdown" "link")` +
      `M-x install-recommended-packages`。
- [ ] `check-packages` / `check-package-runtime` / `check-runtime-registry` 改用
      合成 fixture；新增 `check-package-workspace` 覆盖真实五包。

### P4 — link 行为与交互（3–4 轮）

数据层已在 P2.5 完成，按 [link-system.md](link-system.md) 的 P0–P4：

- **P0（0.5 轮）**：核心 `open-link` 泛函 + 字符串默认复制；link 包为
  `link-object` / `kill-ring-origin` 加方法；`document-window-open-link` 改为包装。
- **P1（1–1.5 轮，依赖目标 1B）**：布局命中、surface/聊天点击、
  `open-link-at-point`（`C-c C-o`）、document 窗口对象框；只读点击打开，
  可编辑点击放光标。
- **P2（0.5 轮）**：`open-link-externally`（xdg-open/open/start），scheme 白名单。
- **P3（1 轮）**：`.eik` 插入/编辑链接对象；Markdown 源码链接编辑放 markdown 包。
- **P4（可选）**：`link` face、只读 next/previous、后退/前进历史。

### P5 — 遗留作业（4.5–6.5 轮，穿插）

- **P5.1 目标 1**（2–3 轮）：1A 收尾；1B 选区/复制/折叠/搜索/焦点/点击/跟底/
  状态行；1C 删除旧 `chat-transcript-buffer-pane` 与“切回旧窗格”分支；回归截图/基准。
- **P5.2 目标 3**（0.5–1 轮，`eikonal.markdown`）：`\|` 转义、分隔行、空单元格、
  单元格内 `|`、跨行移动、列宽稳定、取消不产生空撤销；扩到 40+ 项。
- **P5.3 image P0/P1**（1–2 轮）：bitmaps 自动加载、显式 `:format` + 魔数、占位原因；
  8-bit RGBA、大小/像素上限、共享缓存。
- **P5.4 math / rich-text**：只迁移，不扩功能。

### P6 — latex / ebib / pdf 联动（1–2 轮）

- [ ] `eikonal.latex` 从归档安装并加载，验证 `latex-mode`、导入/导出、`.bbl`；
      确认 `:selected` 自动加载带出 `ebib`。
- [ ] `eikonal.pdf` 增加 `pdf-image` 引用对象（见 [image.md](image.md) §7），
      与 image 同装同测，`.eik` 往返。
- [ ] `eikonal.ebib` citation backend 回归。
- [ ] 新增跨包审计：五包 + latex/ebib/pdf，构造含五种对象的 `.eik`，
      保存/重开/复制粘贴/撤销。
- [ ] 可选联动不做硬依赖：latex 不因没装 math 失败；pdf 不因没装 image 失败。

### P7 — 收尾与发布（1 轮）

- [ ] 五仓测试、初始提交、`v0.1.0` 标签。
- [ ] `make check` / `make audit` / `make workspace` / `make packages` 全绿。
- [ ] 真实窗口检查：Markdown 表格、公式、图片、链接、聊天 surface、包菜单。
- [ ] 更新 status / CHANGELOG / README / architecture / extending /
      package-system / document-model / COMPATIBILITY。
- [ ] `grep -rn "code/builtin-packages"` 只剩历史记录；目录不存在。

## 6. 遗留作业

| 项 | 当前状态 | 新归属 | 阶段 |
| --- | --- | --- | --- |
| 目标 1A 自动切 surface | 改动未提交 | `eikonal` 核心 | P0 |
| 目标 1B 聊天命令迁移 | 未做 | `eikonal` 核心 | P5.1，link P1 前 |
| 目标 1C 删除旧过渡层 | 未做 | `eikonal` 核心 | P5.1，link P1 前 |
| 目标 3 Markdown 表格边界 | 主路径已完成 | `eikonal.markdown` | P2.4 后 P5.2 |
| 目标 4 每窗 undo | 栈顶保护已完成 | `eikonal` 核心 | P0 |
| link 数据层 | 散在核心 | `eikonal.link` + 核心兼容 | P2.5 |
| link 行为 P0–P4 | 只有设计 | `eikonal.link` + 核心钩子 | P4 |
| image P0–P4 | 只有设计 | `eikonal.image` | P5.3（先 P0/P1） |
| math / rich-text 后续 | 无明确阶段 | 各自仓库 | 只迁移 |
| latex/ebib/pdf 联动 | 已有普通包 | 各自仓库 | P6 |

补充：

- **目标 1**：surface 桥、`chat-surface-table`、Tab 折叠、`C-c C-f` 跟底已有；
  1A 只差提交与真实 frame 审计；1B/1C 是主要工作量。
- **目标 3**：`6420bcd` 已完成表格识别与单元格编辑，剩下边界与体验。
- **目标 4**：每 session 独立栈 + 全局栈顶保护已完成；严格任意乱序撤销单独立项
  （OT/rebase，3–5 轮，风险高），不混进拆包。

## 7. 验证

### 7.1 每次迁移

```sh
cd ../eikonal.<name> && make test
cd ../eikonal && make check && make audit
```

### 7.2 包生命周期

```sh
# 开发：按路径发现
EIKONAL_PACKAGE_PATH=$PWD/../eikonal.markdown \
  sbcl --non-interactive --load dev/audits/check-package-workspace.lisp

# 归档：安装到临时目录
EIKONAL_PACKAGE_ARCHIVE_PATH=$PWD/dist/archive \
  sbcl --non-interactive --load dev/audits/check-package-workspace.lisp
```

覆盖：五包 install/load/unload；模式/文件类型/命令出现与消失；`latex` 带出 `ebib`；
卸载被依赖的包时拒绝。

### 7.3 占位保真

- fixture 含新旧链接形式，调用内部故意放多行、缩进、行尾/块注释；
- 不装 link 打开 → 占位、页面其余内容正常；
- 不编辑保存 → 截取该对象形式与原文比较，**字节级相等**；
- 装 link 后重开同一文件 → 构造真实 `link-object`；
- 缺 image / math 也跑同一套用例。

### 7.4 最终门禁

- 核心 `make check` / `make audit` / `make workspace`；
- `make packages`；
- 五仓测试与标签；
- `code/builtin-packages/` 已删除；
- 真实窗口手验。

## 8. 风险

| 风险 | 影响 | 缓解 |
| --- | --- | --- |
| 拆包与未提交改动混在一起 | 无法回滚、基线漂移 | P0 先拆 commit、打标签 |
| `.eik` 链接构造名迁移 | 旧文件/缺包打不开 | 兼容入口 + `foreign-object` + 新旧 fixture |
| 占位区间扫描 | 误改字符串/注释，或吞掉真实错误 | 只改完整 token；只处理缺包；扫描器专项测试 |
| 占位逐字保存 | 区间错位/嵌套串位 | 先记原文区间再改写；外层 source 用原文；字节级回归 |
| API v5 移除 link 导出 | 第三方 v4 插件用 link 符号会断 | CHANGELOG/MIGRATION 标注；改从 link 包取 |
| 无 link 时聊天退化为 text-run | 能点/不能点差异 | `*link-node-maker*` + 回落；两条路径都测 |
| 核心偷偷依赖包 | 镜像不再语言中立 | `check-structure` + ASDF 闭包检查 |
| 包审计迁走 | 核心覆盖下降 | 每包测试 + `make packages`；集成审计 skip |
| 默认体验变差 | 打开 `.md` 没模式 | 推荐包集 + selected 自动加载 |
| 安装器复制 `.git` | 用户目录脏 | 忽略规则 + `dist` 归档 |
| 清单与自注册漂移 | 版本/命令/钩子不一致 | 审计比较两者 |
| link P1 同时改两套聊天视图 | 复杂度翻倍 | 先完成目标 1B/1C |
| math 生成文件路径写死 | 下次生成写回旧目录 | 更新三个生成器并 diff |
| `latex` 自动加载不带 `ebib` | UI/模式缺失 | P3 修 selected 传递依赖 |

## 9. 待定

1. **link 完整度**：先 P0/P1/P2，还是本轮连 P3/P4 一起？建议先前三个。
2. **版本**：第一版保持 `0.1.0`，功能变化再升；不拆包即跳 `0.2.0`。
3. **推荐包集**：默认只含五个核心包；latex/pdf 由用户按需安装。
4. **历史保留**：可用 `git subtree split` 带历史；不做则用 commit message 记来源。
5. **API v5 范围**：P2.5 先加 link 收口所需；P4.P1 的布局/命中入口可同版或 v5.1。

占位保存已定：对象本身逐字保真；整文件不承诺字节级 round-trip。

## 10. 下一步

先做 **P0 + P1**：

1. 拆当前工作树的混合 commit，跑三条门禁，打 `pre-package-split`；
2. 目标 4 收尾；
3. 建五仓骨架、`make packages`、归档脚本。

之后按 **rich-text → image → math → markdown → link 数据层（P2.5）** 迁移；
link 行为与目标 1 收口并行设计，但 link P1 必须等目标 1B 完成。
