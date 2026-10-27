# 包拆分与遗留工作规划：rich-text / markdown / math / image / link

> 状态：design；最后核对：2026-10-27。
> 本文只回答「怎么拆、按什么顺序拆、和前面没做完的作业怎么排」。
> 当前能力与缺口仍以 [status.md](status.md) 为准；包系统机制见
> [package-system.md](package-system.md)；链接行为见 [link-system.md](link-system.md)。

## 0. 结论

1. **四个内置包全部变成普通包**：`rich-text`、`markdown`、`math`、`image`
   从 `eikonal/code/builtin-packages/` 移出，分别落到同级的
   `eikonal.rich-text/`、`eikonal.markdown/`、`eikonal.math/`、`eikonal.image/`。
   仓库里不再保留第二份源码。
2. **链接系统整体成包**：`eikonal.link` 承载 `link-object` / `make-link` /
   `make-link-node`、打开/跟随/编辑/导航与外部打开器。核心只保留一个
   `open-link` 分派入口与“复制到 kill ring”的回落。
   **没有加载 link 包时，`.eik` 不处理链接**：含 `eikonal.link:make-link` 的页面
   报明确的“需要 link 包”错误，不静默丢对象。
3. **名字基本不变**：包名、ASDF 系统名、对象/类名都不改
   （`eikonal.math:make-math-formula`、`eikonal.image:make-image`、
   `eikonal.rich-text:make-rich-text`、`eikonal.link:link-object` …）。
   `.eik` 旧文件里的 `eikonal.document:make-link` 由核心兼容转发接住；
   新文件写 `eikonal.link:make-link`。旧文件在有 link 包时继续能读。
4. **核心门禁不依赖包**：`eikonal` 的 `make check` / 构建闭包不加载这五个包；
   依赖包的审计在没有包时显式跳过，有包时照常跑。包自己的测试回到各自仓库，
   另加一个 `make packages` 汇总入口。
5. **先收尾再搬家**：当前工作树的自动切 surface 改动、composer 圆角改动、
   目标 4（每窗 undo）先结算；目标 1（聊天 surface 收口）在 link P1 之前完成；
   目标 3（Markdown 表格边界）在 markdown 仓里做。
6. **默认可用性靠“推荐包 + selected + 自动加载”**，不再靠 builtin 特权：
   首次安装推荐包，`package-install` 真正复制到 `~/.eikonal.d/packages/`，
   `package-load` / 启动自动加载负责激活。

## 1. 现状核对（2026-10-27）

### 1.1 新仓库

五个仓库都已建好、有 `origin`，但**都还没有提交**：

```text
../eikonal.rich-text/   空仓
../eikonal.markdown/    空仓
../eikonal.math/        空仓
../eikonal.image/       空仓
../eikonal.link/        空仓
```

### 1.2 现在的内置包

```text
eikonal/code/builtin-packages/
  rich-text/   packages.lisp  rich-text.lisp
  image/       packages.lisp  image.lisp
  math/        packages.lisp  symbols.lisp  symbols-unicode.lisp  unicode.lisp
               cm-metrics.lisp  metrics.lisp  noads.lisp  formula.lisp
               math-objects.lisp  structure.lisp
  markdown/    packages.lisp  view.lisp  mode.lisp  structure.lisp
```

每个目录已有 `eikonal-package.sexp` 与 `.asd`；包本身只依赖 `eikonal.api`
（math/image/rich-text 另外依赖 `eikonal.clim`，math 依赖 `eikonal.typesetting`，
rich-text 依赖 `eikonal.cluffer`）。**核心的 `.asd` 不依赖这四个内置包的系统**，这是这次
拆分能低风险落地的前提。

链接现在**还不是内置包**，而是散在核心里：

- `code/document/objects.lisp`：`link-object` / `make-link` / `make-link-node` /
  `:link` kind / `node-plain-text` 的链接分支；
- `code/gui/clim-esa/base/inline-object.lisp`：链接的度量、绘制、插入方法；
- `code/chat/message-node.lisp`：聊天把无样式链接直接造成 `link-object`；
- `code/api/packages.lisp`：公共 API 导出这些符号；
- `.eik` 的 `make-load-form` 写成 `eikonal.document:make-link`。

因此 link 的迁移不只是“加一个空仓库”，还要动 API、聊天和 `.eik` 读取路径。

### 1.3 还绑在“内置”上的地方

| 位置 | 现在 | 拆分后 |
| --- | --- | --- |
| `eikonal.package/archive.lisp` | `builtin-package-roots` 返回代码包 + 主题两个根 | 只保留 `themes/`；内置归档只服务主题 |
| `eikonal.package/manifest.lisp` | `builtin-package-directory` 指向 `builtin-packages/` | 从默认发现目录移除 |
| `eikonal/run.lisp` | 打印/断言这四个是“内置系统” | 改成“外部包，按需加载”；断言核心不加载仍然有效 |
| `dev/check-structure.lisp` | 断言核心镜像不加载四个包 | 保留，并补 link 包不加载的断言（拆分后更要保证） |
| `dev/check-all.sh` | 79 个审计里有一批直接 `quickload` 包或 `load-package` 内置包 | 包专属审计迁走；核心集成审计按“包存在才跑”处理 |
| `dev/audits/check-packages.lisp` | 把 markdown 当内置包，断言“不复制到用户目录” | 改用合成 fixture；真实包的安装/加载另做集成审计 |
| `code/document/objects.lisp` + API | link 数据是核心对象 | 搬到 `eikonal.link`；API 升 v5，核心只留四类 kind |
| `code/chat/message-node.lisp` | 直接 `make-link-node` | 改成可空的 link 节点工厂；没有 link 包时退回带 `:link` 属性的 text-run |
| `code/base/file-io.lisp` | `.eik` 直接读 `eikonal.document:make-link` | 含 link 形式但包未加载时给明确错误；有 link 包时照旧 |
| 文档 | README / architecture / extending 等多处写 `code/builtin-packages/` | 改写成“同级 checkout + 归档安装” |

### 1.4 现成的普通包模板

`eikonal.latex`、`eikonal.ebib`、`eikonal.pdf` 已经是普通包，做法可以直接复用：

- 仓库根放 `eikonal-package.sexp` 与 `eikonal.*.asd`；
- 开发时 `EIKONAL_PACKAGE_PATH=<checkout>`，然后 `M-x load-package <name>`；
- 安装时要求归档目录里是 `<name>-<version>/`；
- 测试在仓库自己的 `tests/` 下，用 `eikonal/dev/bootstrap.lisp` 拿工作区注册表。

这次五个仓库按同一模板落地，不再发明第二套。

### 1.5 当前工作树

`eikonal` 有未提交改动：

- `code/gui/clim-esa/chat/chat.lisp`：**两种改动混在一起** —— 自动切 surface 的小段，
  和 composer 圆角重构的大段；
- `code/gui/clim-esa/chat/chat-transcript-caret.lisp`：自动切 surface 的钩子；
- `documentation/image.md`、`documentation/link-system.md` 未跟踪；
- `documentation/status.md` 等有本轮文档改动。

拆包前必须先把这些结算掉，否则“搬家”与“行为改动”会混在同一个 diff 里，回滚困难。

## 2. 目标与不变量

### 2.1 “普通包”的验收定义

一个包算普通包，必须同时满足：

- 源码只在独立仓库，`eikonal` 里没有副本；
- 仓库根有 `eikonal-package.sexp`、`.asd`、README、测试入口；
- `package-install` 从本地目录归档复制到 `~/.eikonal.d/packages/<name>-<version>/`，
  不再走“内置包直接返回描述符”的分支；
- `package-load` 通过清单里的 `:systems` 加载，加载后自注册的模式/命令/钩子可用；
- `package-unload` 能按清单的 `:commands` / `:hooks` 摘干净；
- 启动 `:selected` 能加载它；`package-delete` 在无依赖者时能删掉它；
- 不设置 `EIKONAL_PACKAGE_PATH`、只靠安装目录也能加载；
- `.eik` 里的构造函数名、对象类、`document-object-kind` 不变。

### 2.2 五条不变量

1. **核心语言中立**：`eikonal.editor` / `eikonal.base` / `eikonal.chat` 不 `require`
   这五个包，也不在编译期引用它们的符号。
2. **一个包一份源码**：迁移完成后 `eikonal/code/builtin-packages/` 删除；
   历史留在 git，不在新仓库复制两份。
3. **数据契约稳定**：document 核心仍认 `:plain-text` / `:rich-text` /
   `:math-formula` / `:image` 四类；`:link` 由 `eikonal.link` 用
   `document-object-kind` 方法注册。`.eik` 里链接对象的字段（label/url/title）
   和构造语义不变：新文件写 `eikonal.link:make-link`，旧文件里的
   `eikonal.document:make-link` 由核心留一个**只做动态转发的兼容函数**接住；
   没有 link 包时两者都给“需要 link 包”的明确错误。
4. **包间联动走 API/钩子，不走内部符号**：包与包之间不 `eikonal.math::` 这种引用；
   需要跨包行为时，由核心或先加载的包提供公开钩子。
5. **测试归属清楚**：只测包内部的放包仓库；测核心集成的留在 `eikonal`。
   核心门禁在没有包 checkout 时仍能通过。

## 3. 包边界与依赖

### 3.1 依赖矩阵

| 包 | ASDF 系统 | ASDF 依赖 | 包级 `:requires` | 提供的模式/文件类型 | 备注 |
| --- | --- | --- | --- | --- | --- |
| rich-text | `eikonal.rich-text` | api、clim、cluffer | 无 | 无 | 对象 + 属性编辑命令 |
| image | `eikonal.image` | api、clim | 无 | 无 | 对象 + 占位/缓存；PDF 不进来 |
| math | `eikonal.math` | api、clim、typesetting | 无 | 无 | 公式对象 + 结构编辑 |
| markdown | `eikonal.markdown` | api | 无 | `markdown-mode`、`md`/`markdown`/… | 源码 span 编辑 |
| link | `eikonal.link` | api、clim | 无 | 无 | 打开/跟随/编辑/导航 |
| latex | `eikonal.latex` | api、clim、base、ebib | `ebib >=0.1` | `latex-mode`、`tex`… | 已有普通包 |
| ebib | `eikonal.ebib`、`.ui` | uiop / api | 无 | `ebib-mode` 等 | 已有普通包 |
| pdf | `eikonal.pdf` | api、clim、editor | 无 | `pdf-mode` | 已有普通包 |

**为什么五个包都不写 `:requires`**：它们依赖的 `eikonal.api`、`eikonal.typesetting`、
`eikonal.cluffer` 是编辑器发行版自带的 ASDF 系统，不是可安装包；写进 `:requires`
会让包管理器去找不存在的包。等核心自己也有包清单时再补。

版本上，四个对象/模式包先用 `:api-version 4`；link 因为搬走了 API v4 的 link 导出，
清单写 `:api-version 5`。

### 3.2 link 全量进包

按你的决定，`eikonal.link` 拥有链接的**数据和行为**：

- `link-object` / `make-link` / `make-link-node` / `link-object-label` /
  `link-object-url` / `link-object-title`；
- `print-object`、`make-load-form`、`document-object-kind :link`；
- 行内对象的 metrics / draw / insert / presentation / 点击；
- `open-link` 的方法、`open-link-at-point`、`next-link`/`previous-link`、
  `.eik` 的插入/编辑链接对象、外部打开器、主题接线。

核心只保留：

- `open-link` 的**分派入口**与“复制到 kill ring”的默认方法（参数是字符串时）；
  没有 link 包也能处理 text-run `:link`；
- `.eik` 读取器、`document` 协议、渲染器对 text-run `:link` 属性的支持；
- `eikonal.document:make-link` 的兼容转发函数（只为旧 `.eik` 的 load form 存活，
  内部动态查找 `eikonal.link:make-link`，找不到就报明确错误）。它仍从
  `eikonal.document` 导出，但 `link-object` 类/reader/`make-link-node` 不再导出。

拆开后的行为：

| 场景 | 有 link 包 | 没有 link 包 |
| --- | --- | --- |
| `.eik` 含新旧链接构造形式 | 正常构造 `link-object` | 报 `eik-link-package-required`，不静默丢对象 |
| `.eik` 只有 text-run `:link` 属性 | 正常读写 | 正常读写（属性是纯数据） |
| 聊天里的无样式链接 | 调用时查到 link 包就落成 `link-object` | 退回带 `:link` 属性的 text-run，仍显示为链接样式，但不可打开 |
| 新写入的 `.eik` 链接对象 | `eikonal.link:make-link` | 无法产生链接对象，也就不会写 |
| kill ring 复制/粘贴链接对象 | 可用 | 链接对象不存在；text-run 链接属性照旧 |
| 帮助链接 | 不受影响 | 不受影响（帮助有自己的 `help-link`） |

**兼容性代价**：`eikonal.api` 要移除 link 相关导出并升到 **v5**；声明 v4 的旧包仍可加载
（`runtime-api-compatible-p` 允许低版本）。没有 link 包时打开含链接的 `.eik` 会失败，
这是“不处理链接”的明确表现；不会把链接静默降级成文字再存回去。

**核心改动点**：

1. `code/document/objects.lisp` 删掉 link 类/方法/`:link` kind；`*builtin-document-object-kinds*`
   只留四类。
2. `code/document` 增加 `document-object-plain-text` 泛函（默认空串），让 link 包为
   `link-object` 返回 label；不再在核心里 `typep` link。
3. `code/gui/clim-esa/base/inline-object.lisp` 删掉 link 的 metrics/draw/insert 方法。
4. `code/chat/message-node.lisp` 改用 `*link-node-maker*`；nil 时退回 text-run + `:link`。
5. `code/base/file-io.lisp` 捕获 reader 的 package-not-exist，转成
   `eik-link-package-required`，并在错误里给出“安装/加载 link 包”的提示。
6. `code/api/packages.lisp` 移除 link 导出；`+runtime-api-version+` 升 5。

### 3.3 包间联动点

| 联动 | 机制 | 谁提供 |
| --- | --- | --- |
| Markdown 链接可打开 | text-run `:link` → `open-link-at-point` | link 包命令 + 核心 surface 钩子 |
| 聊天的 `link-object` | `*link-node-maker*` + 运行时查找 `EIKONAL.LINK` | link 包不存在时退回 text-run |
| Markdown 图片对象化 | `*markdown-image-resolver*` | image 包加载时设置 |
| Markdown/聊天公式 | `*markdown-math-resolver*` | math 包加载时设置 |
| `.eik` 链接对象 | `link-object` + `make-load-form` | link 包；核心只留兼容转发 |
| LaTeX → 公式对象 | 以后可选 `latex` → `math` | 两个包都稳定后再做 |
| PDF 页作为图片 | `pdf-image` 引用对象 | pdf 包；不与 image 硬依赖 |
| 引用/`.bbl` | `latex` `:requires ("ebib")` | 已有 |

## 4. 每个仓库的样子

### 4.1 统一目录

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

### 4.2 清单模板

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

- `:api-version`：四个对象/模式包用 **4**（math/image/rich-text 现在还是 3，
  要升到 4）；link 用 **5**（它搬走了 v4 的 link 导出）；
- `:commands` 把包注册进命令表的命令都列上，卸载才能摘干净；
- `:hooks` 列包自己 `define-hook` 的钩子；
- `define-runtime-package` 里的 version/api/commands 必须与清单一致（见 §7 风险）。

### 4.3 测试

每个包至少一个 headless 测试入口：

```sh
cd ../eikonal.markdown
make test
# 或 sbcl --non-interactive --load tests/check-markdown.lisp
```

测试通过 `../../eikonal/dev/bootstrap.lisp`（从 `tests/` 算）拿到工作区源码注册表，
再 `asdf:load-system` 自己的系统。只有确实要真窗口的用例才用
`SDL_VIDEODRIVER=offscreen`。

**测试可以跨包，运行期依赖不行**：比如 markdown 的测试要验证 image/math 注册的
resolver、rich-text 的测试要和公式混排，这些跨包依赖只出现在 `tests/`，
不写进运行系统的 `:depends-on`。这样“包能独立装”与“工作区能集成测”不冲突。

## 5. 分阶段计划

> 轮数是量级估计，不是承诺；同一阶段内的包迁移可以并行。

关键路径：

```text
P0 → P1 → P2 四包迁移 ─┬→ P2.5 link 数据层 ─┬→ P4.P0/P2
                        │                     └→（与 P5.1B/C 会合）→ P4.P1
                        ├→ P5.2 Markdown 表格边界
                        └→ P5.4 image P0/P1

P5.1B/C 可与 P2/P2.5 并行；P3 在 P2 后；P6 在 P3/P4 后。
```

### P0 — 结算当前工作树（0.5–1 轮）

- [ ] 把 `chat.lisp` 的自动切 surface 小段与 composer 圆角重构拆成两个 commit；
      composer 改动若没有对应审计，先单独分支/stash，不混进拆包基线。
- [ ] 提交 `image.md`、`link-system.md` 与 `status.md` 的本轮文档改动。
- [ ] 跑 `make check` / `make audit` / `make workspace`，修到全绿。
- [ ] 打基线标签（例如 `pre-package-split`），记录四个内置包目录与 link 相关核心文件的
      `git rev-parse HEAD`，方便迁移提交里写来源。
- [ ] 目标 4（每窗独立 undo）按“每窗独立栈 + 栈顶保护”收尾：补真实分窗回归，
      在文档里明确不宣称任意乱序撤销。预计 0.5 轮。

**退出条件**：工作树干净；三条门禁全绿；基线标签存在。

### P1 — 拆分基础设施（1 轮）

- [ ] 五个新仓库各建骨架：README、LICENSE、`.gitignore`、`Makefile`、
      `eikonal-package.sexp`、`.asd`、`tests/run-tests.lisp`，先提交空骨架。
- [ ] 在 `eikonal/dev/` 加 `package-workspace.lisp`：
      - 发现同级的五个 checkout；
      - 提供 `workspace-package-directories` / `workspace-package-archive`；
      - 绑定 `eikonal.package:*package-directories*` 与 `*package-archives*` 的辅助函数。
- [ ] 加 `dev/check-package-repos.sh` 与 `Makefile` 的 `make packages`：
      逐个跑五个仓库的 `make test`；仓库缺席时明确 skip，不当作失败。
- [ ] 加 `dev/build-package-archive.sh`：
      - 每个仓库产出 `dist/<name>-<version>/`；
      - 汇总成 `dist/archive/` + `archive-contents.sexp`；
      - 用临时 `*package-directory*` 做一次 install/load/unload 冒烟。
- [ ] 在 `extending.md` / `README.md` 写清两条开发路径：
      `EIKONAL_PACKAGE_PATH=<checkout>` 直接 `load-package`；
      或 `EIKONAL_PACKAGE_ARCHIVE_PATH=<archive>` 走 `package-install`。

**退出条件**：骨架提交完成；`make packages` 能跑（此时测试是占位）；归档脚本能生成索引。

### P2 — 四包迁移（3–5 轮，可并行）

顺序建议：**rich-text → image → math → markdown**。前三个是对象包，markdown 与
模式/文件类型/审计耦合最多，放最后。

每个包的固定动作：

1. `git mv` 源码到新仓库根（或先复制、验证后再删；提交里写来源 commit）。
2. `.asd` 放仓库根，补 `:in-order-to ((test-op (test-op ".../tests")))` 与测试系统。
3. 清单：`:api-version` 4、`:commands`、`:hooks`、`:summary`，与 `define-runtime-package` 对齐。
4. 迁移包专属审计到 `tests/`，改文件头的 bootstrap 路径；加 `tests/run-tests.lisp`。
5. 删除 `eikonal/code/builtin-packages/<name>/`，更新 `run.lisp`、`check-structure`、
   `check-all.sh`、`README`、`architecture`、`extending`、`package-system`、
   `document-model`、`status` 的路径。
6. 验收：
   - 新仓库 `make test` 全绿；
   - `EIKONAL_PACKAGE_PATH=<repo>` 下 `M-x load-package <name>` 可用；
   - 从 `dist/archive` 安装到临时目录后 `package-load` 可用；
   - `package-unload` 后命令/模式/文件类型消失；
   - `eikonal` 核心 `make check` 不因包移走而失败。

#### P2.1 rich-text（0.5–1 轮）

- 源码：`packages.lisp`、`rich-text.lisp`。
- 迁移审计：`check-rich-text-objects`。
- 核心保留：`check-rich-text`、`check-rich-text-framework`（测 decorations/行内对象
  框架，不需要包）。
- 命令：`edit-rich-text-at-point`、`edit-rich-text-attributes`。

#### P2.2 image（0.5–1 轮）

- 源码：`packages.lisp`、`image.lisp`。
- 迁移审计：`check-image-object`。
- 清单不声明 `:file-types`（图片不是文本文件，当前 `C-x C-f` 会按 UTF-8 读）。
- 这个包顺带承接 [image.md](image.md) 的 P0/P1（见 P5）。

#### P2.3 math（1–1.5 轮）

- 源码 10 个文件，注意 `symbols.lisp`、`symbols-unicode.lisp`、`cm-metrics.lisp`
  是生成文件。
- 迁移审计：`check-math-objects`、`check-math-forms`、`check-formula-inline`、
  `check-formula-structure`、`check-formula-click`。
- 更新 `dev/tools/generate-symbols.py`、`generate-symbols-unicode.py`、
  `generate-cm-metrics.py` 的输出路径到 `../eikonal.math/`；迁移后重跑生成器，
  确认生成内容与迁移文件 diff 为空（或只有预期差异）。
- `eikonal.typesetting` 仍是核心发行版的 ASDF 系统，不变成包。

#### P2.4 markdown（1–1.5 轮）

- 源码：`packages.lisp`、`view.lisp`、`mode.lisp`、`structure.lisp`。
- 迁移审计：`check-markdown`、`check-markdown-structure`。
- 核心保留的集成审计：`check-document-capabilities`、`check-main-surface`
  （它们用 markdown-mode 验证核心能力，包不在时跳过）。
- 清单 `:provides` 与 `mode.lisp` 的 `define-file-type` 必须一致。
- 目标 3（表格边界）在这个仓库里做（见 P5）。

### P2.5 — link 数据层迁移（1–1.5 轮）

这是五包里唯一**动核心 API** 的迁移，单独排，不和学习/对象包混在一起。

1. **搬数据**
   - 从 `code/document/objects.lisp` 移走 `link-object`、`make-link`、
     `link-object-*`、`make-link-node`、`print-object`、`make-load-form`、
     `document-object-kind :link`；
   - 从 `code/gui/clim-esa/base/inline-object.lisp` 移走 link 的
     `inline-object-p` / `-metrics` / `draw-*` / `insert-document-object` / presentation；
   - 新仓库 `eikonal.link` 按 `objects.lisp` + `render.lisp` + `commands.lisp` 分层。
2. **核心收口**
   - `*builtin-document-object-kinds*` 只留 `:plain-text` / `:rich-text` /
     `:math-formula` / `:image`；
   - 加 `document-object-plain-text` 泛函（默认 `""`），link 包为
     `link-object` 返回 label；核心里不再 `typep 'link-object`；v5 把它导出；
   - `eikonal.document:make-link` 留一个兼容转发函数，动态查
     `eikonal.link:make-link`；找不到就报 `eik-link-package-required`。
     该符号仍从 `eikonal.document` 导出，但 `link-object` /
     `link-object-*` / `make-link-node` 不再从这里导出。
3. **聊天**
   - `eikonal.chat` 加 `*link-node-maker*`（默认 nil，供测试/覆盖）；
   - `message-node.lisp` 优先用 maker；没有就**在调用时**查找
     `EIKONAL.LINK:MAKE-LINK-NODE`；两者都没有才退回带 `:link` 属性的 text-run。
     运行时查找是为了不依赖加载顺序（link 包可能先于或后于 chat 加载）；
   - 链接仍显示蓝色/下划线，但没有 link 包时不能打开。
4. **`.eik`**
   - 新文件写 `eikonal.link:make-link`；
   - 旧文件的 `eikonal.document:make-link` 走兼容转发；
   - reader 捕获 package-not-exist，转成 `eik-link-package-required`，
     错误里写清“安装或 `M-x load-package link`”；
   - 只有 text-run `:link` 属性的 `.eik` 不受影响。
5. **API 版本**
   - `eikonal.api` 移除 link 导出，`+runtime-api-version+` 升 **5**；
   - `eikonal.link` 清单 `:api-version 5`；其它包保持 v4（允许低版本）。
6. **测试**
   - 迁移 `check-document-model` 里的 link 段、`check-document-eik` 的 link 段、
     `check-eik-mode` 的 link 段到 `eikonal.link/tests`；
   - `check-document-capabilities` / `check-main-surface` 的 link 用例改成
     “有 link 包才跑”，或用 text-run `:link` 属性测同一层能力；
   - `check-chat-markdown` / `check-chat-document` 分别覆盖“有 link 包 =
     link-object”“无 link 包 = text-run + `:link`”；
   - 新增无 link 包打开含链接 `.eik` 的错误用例。
7. **门禁**
   - `run.lisp` / `dev/check-structure.lisp` 把 `eikonal.link` 加进“核心镜像不加载”
     断言；
   - `check-all.sh` 里依赖 link 的审计按“包存在才跑”处理。

**验收**：核心镜像不加载 link 包且能构建；无 link 包时聊天/纯文本/无链接 `.eik` 正常；
有 link 包时旧、新两种 `.eik` 链接形式都能往返；无 link 包打开含链接 `.eik` 给出
可读错误，不产生半截文档。

### P3 — 包系统与默认包集（1–2 轮）

- [ ] `builtin-package-roots` 只保留 `code/themes/`；`default-package-directories`
      去掉 `builtin-packages/`；相关注释/审计同步。
- [ ] `package-install` 的目录复制跳过 `.git`、`_eikonal-fasl/`、`dist/`，
      避免把 checkout 的开发产物装进用户目录。
- [ ] 启动 `:selected` 加载 selected 包时，把它们的运行时依赖也加载
      （例如 `latex` → `ebib`）；否则 `latex` 的系统会由 ASDF 拉进来，
      但 `ebib` 的 UI/模式生命周期不会跑。加审计。
- [ ] `package-unload` 检查依赖者：被别的已加载包 `:requires` 时拒绝，或明确要求
      `:force`，与 `package-delete` 的策略一致。
- [ ] 增加推荐包集：
      `*recommended-packages*` = `("rich-text" "image" "math" "markdown" "link")`，
      `M-x install-recommended-packages` 一次安装；不强制 selected，用户仍可挑选。
- [ ] 更新 `check-packages` / `check-package-runtime` / `check-runtime-registry`：
      内置归档只用主题 fixture；真实五包改由 `check-package-workspace` 覆盖。
- [ ] 新增 `check-package-workspace`：从 `dist/archive` 安装五包到临时目录，
      `package-load`，验证模式/命令/对象，再 `package-unload`。

**退出条件**：没有任何包依赖 `builtin-packages/`；真实包可以从归档安装、加载、卸载；
启动自动加载包含依赖。

### P4 — link 行为与交互（3–4 轮）

数据层已在 P2.5 落地；这里只做行为，按 [link-system.md](link-system.md) 的 P0–P4：

- **P0（0.5 轮）**：核心 `open-link` 泛函 + 字符串的“复制到 kill ring”默认方法；
  `eikonal.link` 为 `link-object` / `kill-ring-origin` 加方法；`document-window-open-link`
  改成包装。核心没有 link 包时，text-run 链接仍走默认复制。
- **P1（1–1.5 轮，依赖目标 1B）**：布局命中 `document-layout-link-at`、
  surface/聊天的点击、`open-link-at-point`（`C-c C-o`）、document 窗口对象框；
  只读视图点击打开，可编辑视图点击放光标。
- **P2（0.5 轮）**：`open-link-externally`（xdg-open/open/start，参数列表，不拼 shell），
  scheme 白名单（http/https/mailto），默认仍只复制。
- **P3（1 轮）**：`.eik` 的 `insert-link` / `edit-link-at-point`（走 document 事务）；
  Markdown 的源码链接编辑放 markdown 包，不塞进 link 包。
- **P4（可选）**：`link` face 接线、只读 document 的 next/previous、后退/前进历史。

**依赖**：P1 开始前目标 1B 必须完成（聊天只剩 surface 一条视图），否则要同时维护
旧 transcript 和新 surface 两套链接命中。

### P5 — 遗留作业（5–7 轮，穿插）

#### P5.1 目标 1：主聊天面板进 surface（2–3 轮）

- 1A 自动切 surface：P0 已提交；补真实 frame 审计，确认手动切回后不被刷新强行切走。
- 1B 命令迁移：消息级选区/复制、折叠摘要行、`C-s`/`C-r` 搜索、焦点返回、点击与链接、
  流式跟底、状态行同步。
- 1C 删除旧层：清点 `chat-transcript-buffer-pane` / scroller / buffer / 旧命令表，
  抽出仍复用的纯逻辑（会话投影、折叠状态、消息查找），删除旧窗格与“切回旧窗格”分支。
- 更新 `check-chat-transcript-pane`（改 surface 版或退役）、`check-chat-document`；
  跑全量审计、真实窗口截图、长会话首帧/追加基准。

#### P5.2 目标 3：Markdown 表格边界（0.5–1 轮，在 `eikonal.markdown`）

- `\|` 转义；分隔行不可编辑或明确提示；空单元格/空白单元格；
- 单元格内写 `|` 的策略（拒绝或自动转义）；上/下跨行移动；
- 列宽/对齐不被替换内容重排；minibuffer 取消不产生空撤销条目；
- 扩 `check-markdown-structure` 到 40+ 项。

#### P5.3 目标 4：每窗独立 undo（0.5 轮）

- 按 P0 收尾；补真实分窗离屏回归；文档明确“栈顶保护”语义。
- 严格任意乱序撤销单独立项，不混进拆包。

#### P5.4 image P0/P1（1–2 轮，在 `eikonal.image`）

- P0：首次解码尝试加载 `eikonal.clim.bitmaps`；按扩展名显式 `:format` + 魔数兜底；
  占位框写原因；`.pnm`/`.xpm` 回归。
- P1：8-bit RGBA 归一化；文件大小/像素上限；共享缓存与 `reload` 失效。
- 这正好补上“变成普通包后默认不可用”的体验缺口。

#### P5.5 math / rich-text

- 本轮只搬家、不扩功能；迁移后跑各自的全部审计与 `.eik` 往返。
- 公式结构编辑、富文本属性编辑的后续需求另列，不阻塞拆包。

### P6 — 与 latex / ebib / pdf 联动（1–2 轮）

- [ ] `eikonal.latex` 从归档安装（依赖 `ebib`）并加载，验证 `latex-mode`、导入/导出、
      `.bbl`；确认 `:selected` 自动加载会带上 `ebib`。
- [ ] `eikonal.pdf` 增加 `pdf-image` 引用对象（见 [image.md](image.md) §7），
      与 image 包同装同测；`.eik` 往返。
- [ ] `eikonal.ebib` 与 latex 的 citation backend 回归。
- [ ] 新增跨包集成审计：安装/加载五包 + latex/ebib/pdf，构造一个含
      text/rich-text/image/formula/link 的 `.eik`，保存/重开/复制粘贴/撤销。
- [ ] 明确“可选联动”不做硬依赖：latex 不因没装 math 而失败；pdf 不因没装 image 而失败。

### P7 — 收尾与发布（1 轮）

- [ ] 五仓库各自 `make test`、初始提交、版本 tag（`v0.1.0`）。
- [ ] `eikonal`：`make check` / `make audit` / `make workspace` / `make packages` 全绿。
- [ ] 真实窗口：Markdown 表格、公式、图片、链接、聊天 surface、包菜单安装/卸载。
- [ ] 更新 `status.md`、`CHANGELOG.md`、`README.md`、`architecture.md`、
      `extending.md`、`package-system.md`、`document-model.md`、`COMPATIBILITY.md`。
- [ ] 确认 `grep -rn "code/builtin-packages"` 只剩历史文档/CHANGELOG；
      `eikonal/code/builtin-packages/` 不存在。

## 6. 遗留作业对照表

| 遗留项 | 原状态 | 新归属 | 计划 |
| --- | --- | --- | --- |
| 目标 1A 自动切 surface | 改动未提交 | `eikonal` 核心 | P0 提交 + 补 frame 审计 |
| 目标 1B 聊天命令迁移 | 未做 | `eikonal` 核心 | P5.1，link P1 前 |
| 目标 1C 删除旧过渡层 | 未做 | `eikonal` 核心 | P5.1，link P1 前 |
| 目标 3 Markdown 表格边界 | 主路径已完成 | `eikonal.markdown` | P2.4 后 P5.2 |
| 目标 4 每窗 undo | 栈顶保护已完成 | `eikonal` 核心 | P0 收尾 |
| link 数据层（link-object/API/chat/.eik） | 散在核心 | `eikonal.link` + 核心兼容层 | P2.5 |
| link P0–P4 行为 | 只有设计 | `eikonal.link` + 核心钩子 | P4 |
| image P0–P4 | 只有设计 | `eikonal.image` | P2.2 后 P5.4（先 P0/P1） |
| math / rich-text 后续 | 无明确阶段 | 各自仓库 | 只迁移，不扩功能 |
| latex/ebib/pdf 联动 | 已有普通包 | 各自仓库 | P6 |

## 7. 验证矩阵与门禁

### 7.1 每次迁移提交

```sh
# 新仓库
cd ../eikonal.<name> && make test

# 核心
cd ../eikonal
make check
make audit          # 没有包时允许 skip，不能失败
```

### 7.2 包生命周期

```sh
# 开发：不安装，直接按路径发现
EIKONAL_PACKAGE_PATH=$PWD/../eikonal.markdown \
  sbcl --non-interactive --load dev/audits/check-package-workspace.lisp

# 归档：安装到临时目录
EIKONAL_PACKAGE_ARCHIVE_PATH=$PWD/dist/archive \
  sbcl --non-interactive --load dev/audits/check-package-workspace.lisp
```

`check-package-workspace` 至少覆盖：

- 五个包都能 `package-install` 到临时 `*package-directory*`；
- `package-load` 后模式/文件类型/命令出现；
- `package-unload` 后命令从命令表消失、模式不再自动选；
- `latex` 的 `:selected` 自动加载带出 `ebib`；
- 卸载 `link` 时若 `markdown` 声明依赖则拒绝（当前两者无硬依赖，此条按实际策略）。

### 7.3 `.eik` 兼容

- 旧 fixture：含 `eikonal.rich-text:make-rich-text`、`eikonal.math:make-math-formula`、
  `eikonal.image:make-image`、`eikonal.document:make-link` 的页面；
- 装齐包后：旧链接形式（`eikonal.document:make-link`）与新形式
  （`eikonal.link:make-link`）都要能读回成 `eikonal.link:link-object`；
- 只装其中一部分包时，缺包对象要给出明确错误或占位，不静默丢对象；
  没有 link 包时含链接的 `.eik` 必须报 `eik-link-package-required`；
- 不含链接对象的 `.eik`（含 text-run `:link` 属性）在没有 link 包时照常往返；
- 装齐后 round-trip 逐字保留未编辑区域。

## 8. 风险与缓解

| 风险 | 影响 | 缓解 |
| --- | --- | --- |
| 拆包与未提交改动混在一起 | 无法回滚、审计基线漂移 | P0 先拆 commit、打基线标签 |
| `.eik` 链接构造名从 `eikonal.document` 改到 `eikonal.link` | 旧文件/缺包时打不开 | 核心兼容转发 + `eik-link-package-required` + 新旧 fixture |
| API v5 移除 link 导出 | 第三方 v4 插件若用了 link 符号会断 | CHANGELOG/MIGRATION 标注；link 符号改从 `eikonal.link` 取 |
| 无 link 包时聊天链接退化成 text-run | 用户看到“能点/不能点”差异 | `*link-node-maker*` + 回落；审计分别覆盖有/无 link 包 |
| 核心偷偷依赖包 | 核心镜像不再语言中立 | `check-structure` 保留断言；新增 `grep`/ASDF 闭包检查 |
| 包专属审计迁走后核心覆盖下降 | 回归漏网 | 每包 `make test` + `make packages` 汇总；核心集成审计按需 skip |
| 默认体验变差（打开 `.md` 没模式） | 用户认为拆坏了 | 推荐包集 + `install-recommended-packages` + selected 自动加载 |
| `package-install` 把 `.git` 装进用户目录 | 目录脏、升级慢 | 安装器忽略规则 + `dist` 归档 |
| 清单与 `define-runtime-package` 漂移 | 版本/命令/钩子不一致 | 审计比较两者；清单为安装期事实源 |
| link P1 同时改两套聊天视图 | 复杂度翻倍 | 先完成目标 1B/1C 再做 P1 |
| 生成文件（math symbols/cm-metrics）路径写死 | 下次生成写回旧目录 | 更新三个生成器并跑一次 diff |
| `latex` 依赖 `ebib` 但自动加载不跑依赖生命周期 | UI/模式缺失 | P3 修 selected 传递依赖 |

## 9. 开放问题

1. **link 的完整度**：P0/P1/P2 先做，还是连 P3/P4 一起排进本轮？
   建议先 P0/P1，P2 顺带，P3/P4 另开一轮。
2. **普通包版本**：第一版保持 `0.1.0`（与现清单一致），还是拆包即 `0.2.0`？
   建议先 `0.1.0`，功能变化再升。
3. **推荐包集是否包含 latex/ebib/pdf**：本文默认只含五个核心包，
   latex/pdf 由用户按需安装；若要“开箱全装”，加进 `*recommended-packages*` 即可。
4. **历史保留**：是否用 `git subtree split` 把 `code/builtin-packages/<name>`
   的历史带进新仓库？不做也能用 commit message 记录来源；做则首次提交更重。
5. **API v5 的范围**：P2.5 为了搬 link 已经要升 v5；P4.P1 还需要布局命中/链接激活的
   公开入口，是塞进同一个 v5，还是等 P1 时再加 v5.1？建议一次规划、分两次加导出。
6. **无 link 包时含链接 `.eik` 的行为**：本文选择“报 `eik-link-package-required`”，
   不静默丢对象；如果你更希望“跳过链接、其余照开”，需要引入占位对象并明确保存时
   会丢链接。两者只能选一个，建议前者。

## 10. 建议的下一步

先做 **P0 + P1**：

1. 把当前工作树拆成“自动切 surface”“composer 圆角”“文档”三个提交；
2. 跑三条门禁并打 `pre-package-split`；
3. 目标 4 按栈顶保护收尾；
4. 建五个仓库骨架与 `make packages` / 归档脚本。

之后再按 **rich-text → image → math → markdown → link 数据层（P2.5）** 迁移；
link 行为与目标 1 的收口并行设计，但 link P1 必须等目标 1B 完成。
