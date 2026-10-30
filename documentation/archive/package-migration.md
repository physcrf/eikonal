# 包迁移与包系统收口

> 状态：archive；归档于 2026-10-28。
> 归档原因：P2.1–P2.5 的包迁移已完成；现行能力见 status.md。
> 本文不再随代码更新；当前状态见 [../status.md](../status.md)，现行规划见
> [../document-first-plan.md](2026-10-document-migration.md)，任务见
> [../tasks/README.md](../tasks/README.md)。
>
> 以下为归档原文。

> 状态：design；最后核对：2026-10-27。
> 本文是 [package-split-plan.md](package-split-plan.md) 的 P1/P2/P2.5/P3/P6 子规划。
> 范围：image、math、markdown、link 数据层；smex 见 [smex-packaging.md](smex-packaging.md)，
> 占位见 [missing-object-placeholder.md](missing-object-placeholder.md)。
> eikon 见 [eikon-mode.md](../eikon-mode.md)，是 P2.6 的第六个包。

## 0. 一句话

四个包按同一模板出树；link 单独做数据层/API v5；包系统去掉代码内置归档，补上
安装/依赖/推荐包集；最后用 latex/ebib/pdf 做跨包联调。

## 1. 包模板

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

- 仓库根放清单与 `.asd`；
- 开发时 `EIKONAL_PACKAGE_PATH=<checkout>`，再 `M-x load-package <name>`；
- 安装时归档里是 `<name>-<version>/`；
- 测试用 `../../eikonal/dev/bootstrap.lisp` 拿工作区注册表。

## 2. 清单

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

- markdown 的 rich-text 是 **ASDF 系统依赖**，不写 `:requires`；
- 包级依赖：`eikon → link/math/image`、`latex → ebib`；
- `:api-version`：markdown/image/math 4；link/smex/eikon 5；
- `:commands` / `:hooks` 必须列全，卸载才能摘干净；
- `define-runtime-package` 的 version/api/commands 与清单一致。

## 3. image

- 源码：`packages.lisp`、`image.lisp`；
- 迁 `check-image-object`；
- 清单不声明 `:file-types`（图片不是文本文件）；
- P5.3 再做 image P0/P1（bitmaps 自动加载、格式分派、缓存/上限）。
- 验收：对象/`.eik` 往返、缺图占位、install/load/unload。

## 4. math

- 源码 10 个文件；`symbols.lisp` / `symbols-unicode.lisp` / `cm-metrics.lisp`
  是生成文件；
- 迁 `check-math-objects`、`check-math-forms`、`check-formula-inline`、
  `check-formula-structure`、`check-formula-click`；
- 更新 `dev/tools/generate-symbols.py`、`generate-symbols-unicode.py`、
  `generate-cm-metrics.py` 的输出路径到 `../eikonal.math/`；迁移后重跑 diff；
- `eikonal.typesetting` 仍是核心发行版的 ASDF 系统。

## 5. markdown

- 源码：`packages.lisp`、`view.lisp`、`mode.lisp`、`structure.lisp`；
- ASDF 依赖核心 `eikonal.rich-text`；清单 `:requires ()`；
- 把 `code/chat/markdown.lisp` 的解析/序列化迁入 markdown 包；chat 只留纯文本
  回落与块→节点转换；
- `check-chat-markdown` 迁到 markdown 仓；核心新增“不装 markdown = 纯文本”审计；
  `check-chat-render-cache` 改测 provider/回落缓存；
- 核心保留 `check-document-capabilities` / `check-main-surface` 的集成用例；
- 目标 3（表格边界）在 P5.2；
- 聊天 provider 接口 `(text &key image-resolver math-resolver)`，markdown 不反向
  依赖 chat。

## 6. link 数据层（P2.5）

> 状态：数据层已落地（W5，2026-10-27）。源码在 `../eikonal.link/`；核心保留
> `eikonal.document:make-link` 兼容入口和 `:FOREIGN` 缺包占位；API 升 v5 并移除
> link 导出。行为 P0–P4 未做（见 [link-system.md](../link-system.md)）；smex/M-x 的
> v5 部分已随 W4 合入。缺包读取/保存的验收见
> [missing-object-placeholder.md](missing-object-placeholder.md)。

link 的数据与行为整体进 `eikonal.link`；行为设计见
[link-system.md](../link-system.md)，这里只列迁移。

1. **搬数据**：从 `document/objects.lisp` 移走 `link-object`、构造函数、
   print/load-form、`:link` kind；从 `inline-object.lisp` 移走 metrics/draw/insert/
   presentation。新仓库按 `objects.lisp` + `render.lisp` + `commands.lisp` 分层。
2. **核心收口**：核心 kind 保留 `:plain-text` / `:rich-text` / `:math-formula` /
   `:image` 并加 `:foreign`；新增 `document-object-plain-text` 泛函；保留
   `eikonal.document:make-link` 兼容入口；`eikonal.api` 移除 link 导出；
   `+runtime-api-version+` 升 5。
3. **聊天**：`eikonal.chat` 加 `*link-node-maker*`；`message-node.lisp` 优先用 maker，
   否则运行时查 `EIKONAL.LINK:MAKE-LINK-NODE`，再否则退回 text-run + `:link`。
4. **`.eik`**：旧 `make-link` 形式登记“搬迁构造名”，缺包时走
   [missing-object-placeholder.md](missing-object-placeholder.md)，逐字保真。
5. **测试**：迁移 link 段到 link 仓（`tests/check-link-objects|link-state|chat-link|
   foreign-link`）；chat 有/无 link 两条路径；新增 `check-foreign-objects`（80 个审计
   之一）；门禁断言核心不加载 `eikonal.link`。

## 6b. eikon 落地（P2.6，2026-10-27）

- 核心：`code/base/tree-document.lisp`（`TREE-DOCUMENT` + `REGISTER-DOCUMENT-FORMAT`）；
  删除 `code/base/eik-document.lisp`；`files.lisp` / `main-surface.lisp` /
  `document-editor.lisp` / `windows.lisp` 不再引用 `eik-document` 或 `.eik`；
  主编辑区用通用 `frame-main-surface-tree-document` 槽。
- eikon：`../eikonal.eikon/` 的 `eikonal.eikon.asd`、`node.lisp`、
  `eikonal-document.lisp`、`eikonal-mode.lisp`、`commands.lisp`、`tests/`。
- 格式：`.eikon` 默认、v3 页面；`.eik` 只读 legacy；`eikonal.api` 扩了页面 codec /
  格式注册表 / `current-document-session` 的公共面。
- 验收：eikon 仓 3 个测试；核心 `make check` / `make audit`；`make packages` 覆盖六包；
  无 eikon 包时核心构建通过（`check-structure` 断言）。

## 7. 包系统收口（P3）

- 内置归档只留 `code/themes/`；默认发现目录去掉 `builtin-packages/`；
- `package-install` 复制目录时跳过 `.git`、`_eikonal-fasl/`、`dist/`；
- `package-load` 与启动 `:selected` 先递归加载 `:requires`：
  `eikon → link/math/image`、`latex → ebib`；ASDF 负责 markdown/smex → rich-text；
- `package-unload` 检查依赖者，被依赖时拒绝或要求 `:force`；
- 推荐包集：`("markdown" "math" "image" "link" "smex" "eikon")` +
  `M-x install-recommended-packages`；
- `check-packages` / `check-package-runtime` / `check-runtime-registry` 改用合成
  fixture；新增 `check-package-workspace` 覆盖真实六包。

## 8. 跨包联调（P6）

- `eikonal.latex` 从归档安装并加载，验证 `latex-mode`、导入/导出、`.bbl`；
  `:selected` 自动加载带出 `ebib`；
- `eikonal.pdf` 增加 `pdf-image` 引用对象（见 [image.md](../image.md) §7），与 image
  同装同测，`.eik`/`.eikon` 往返；
- `eikonal.ebib` citation backend 回归；
- 跨包审计：六包 + latex/ebib/pdf，构造含五种对象的 `.eikon`，保存/重开/复制/撤销；
- 可选联动不做硬依赖：latex 不因没装 math 失败；pdf 不因没装 image 失败。

## 9. 顺序与验收

顺序：**image → math → markdown**（P2.1–P2.3），**smex**（P2.4），**link 数据层**
（P2.5），**eikon**（P2.6）。

每个包迁移提交：

```sh
cd ../eikonal.<name> && make test
cd ../eikonal && make check && make audit
```

验收：

- 新仓测试全绿；
- `EIKONAL_PACKAGE_PATH` 下 `load-package` 可用；
- 从 `dist/archive` 安装到临时目录后 `package-load` 可用；
- `package-unload` 后命令/模式/文件类型消失；
- 核心 `make check` 不因包移走而失败。
