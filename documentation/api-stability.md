# eikonal.api 的稳定 / 实验 / 内部三层

> 状态：current；最后核对：2026-11-03（LM1-D）。分层**已执行**，不再只是计划。权威表是
> [code/api/surface.lisp](../code/api/surface.lisp)，审计是
> [dev/audits/check-api-surface.lisp](../dev/audits/check-api-surface.lisp)。
> 包作者入口仍是 [extending.md](extending.md)。
>
> 2026-11-02：当前开发模型是**作者 = 唯一用户 = 唯一维护者**
> （[architecture.md §1.4](architecture.md)）。分层是为第三方包作者准备的契约；
> 没有第三方时它仍然有用：写包的人（未来的自己）不用猜哪些能依赖。
>
> 2026-11-01。`eikonal.api` 当时导出 439 个符号；对本地 9 个同级包 + 文档统计，
> 约 155 个没有外部引用。没有按引用数盲删：其中很多是给插件的公共面。
>
> 2026-11-02（v12）。新增 15 个导出：12 个窗口/缓冲区原语
> （`editor-window`、`show-buffer`、`close-buffer`、`save-buffer`、
> `unique-buffer-name`、`split-window-in-frame`、`frame-editor-visible-p`、
> `set-editor-visible`、`frame-main-surface-pane`、
> `frame-main-surface-extra-panes`、`return-main-document-surface`、
> `open-main-document-surface`），加 `make-editor-frame`、
> `extended-command-history`、`run-hook-for-buffer`。**这一组归稳定面**：
> pdf 包的生产代码就靠它开/切/存/关窗格，九个包的测试也真实用到，不是实验
> 接口；包对它的需求早已存在，v12 只是把入口补到契约上。
>
> C 类符号仍然不导出（实现细节，不是契约）：frame 类名 `eikonal`、`com-*`
> 命令符号、`*extended-command-history*`、原始槽访问器 `decorations`、
> `tree-document-session-read-only-p`。包要用就走替代入口：`make-editor-frame`
> 造 frame、命令名执行 `com-*`、`extended-command-history` 读历史副本、
> `document-read-only-p` / `tree-document-read-only-p` 判只读、
> `buffer-decorations` 读装饰。
>
> 2026-11-02（v13）。新增 23 个导出，把包侧剩下的单冒号引用收进契约面：
> 模式/钩子（`find-mode`、`find-mode-for-pathname`、`find-hook`、`buffer-mode`、
> `buffer-read-only-p`、`enable-minor-mode`、`read-only-mode`、`mode-lighter`、
> `buffer-closed-hook`、`add-hook`、`document-file-p`、`file-format-for-path`）与
> surface/typeset 协议（`set-buffer-mode`、`document-surface-pane` /
> `-session` / `-table`、`make-clim-metrics`、`paint-typeset-layout`、
> `typeset-object-box`、`typeset-object-box-children`、`present-inline-object`、
> `animated-inline-object-p` / `-frame-token` / `-next-delay`）。**这一组归稳定面**：
> 包的生产代码/测试已经在用（pdf 的只读切换、link 的命令表继承、math/image 的
> typeset 盒），v13 只是把入口补到契约上；九个包的清单同步要求 13。

## 0. 一句话

`eikonal.api` 的导出分三层：**:stable 冻结**、**:experimental 可改**、
**:internal 不承诺**。分层表就是契约本身；包只能读稳定面。

## 1. 为什么不能“没用就删”

`eikonal.api` 是**给插件用的稳定入口**，不是 core 的内部导出集合。一个符号在当前
同级包里没有引用，可能只是还没有包用到它；删掉会让第三方包在升级时直接断掉。
LM1-D 因此**只分类、不删符号**；收缩（真正删导出）另立任务。

## 2. 三层（表驱动）

| 层 | 含义 | 兼容承诺 | 谁能用 |
| --- | --- | --- | --- |
| `:stable` | 九个包与 `extending.md` 已经在用的面，以及写包必需的核心原语 | **v13 起冻结**：不删、不改语义；只做加法（并升 API 版本） | 所有包 |
| `:experimental` | typeset 盒协议、主题、平台 provider/自省细节、为未来插件留的面 | 可以改，改前在 CHANGELOG 说明 | 包要用必须在清单里显式声明 |
| `:internal` | 仍从 `eikonal.api` 导出，但只是历史出口 | 不承诺；随时可能删/改 | 新代码不要依赖 |

规则：

1. `code/api/surface.lisp` 的 `*api-surface*` 必须与 `EIKONAL.API` 的实际导出
   **一一对应**：多一个、少一个、重复归类都红。
1b. 导出表本身不再是手写的：`code/api/api-manifest.sexp` 是唯一手写来源，
   `packages.lisp` 的 `:export` 由 `tools/api-manifest.py --write` 生成；
   `--check` 进结构门禁，`check-api-surface` 在加载镜像里再对一次
   manifest ↔ 导出 ↔ 分层表。
2. **0 个未分类**。新增导出必须同时进表（默认 `:internal` 也要写明），否则
   `check-api-surface` 失败。
3. **稳定面每个符号必须有文档字符串**。缺文档 = 没写清承诺，不能冻结。
4. **九个同级包与 `extending.md` 只许引用 `:stable`**。审计扫源码里的
   `api:name` / `eikonal.api:name`，引用 `:experimental` / `:internal` 直接红。
5. 分层变化（重新归类、增删条目）要升 `+API-SURFACE-VERSION+`（surface.lisp）。
6. `:condition` / `:agent-callable` 这类命令元数据**不在本表**：那是命令契约，
   见 [command-layer.md](command-layer.md) §6。

## 3. 当前检查

- `check-api-surface`（LM1-D）：表↔导出多/少/重复、0 未分类、稳定面文档、
  九个包与 `extending.md` 只引用 `:stable`、`api-stability.md` 与 asd 加载、
  `api-manifest.sexp` ↔ 导出 ↔ 分层表（Cut 3c）；
- `tools/api-manifest.py --check`（结构门禁，秒级）：manifest 与 `packages.lisp`
  的 `:export` 子句、`surface.lisp` 的分层表逐符号一致；
- `check-package-api-boundary`（v13）：九个同级包的 `.lisp`/`.asd` 里
  `eikonal.base::` / `eikonal.editor.base::` **与单冒号形式**都必须为 0（唯一例外：
  `eikonal.base:document`——它是 base 文档类，与 `eikonal.api:document` 同名不同义），
  asd 不许 `:depends-on` 这两个内部系统；
- `check-package-runtime`：遍历 `eikonal.api` 外部符号，要求每个都有函数/变量/类定义
  （`GLOBAL-TABLE` / `FUNDAMENTAL-TABLE` 命令表指称除外）。

## 4. 怎么改

- **给包加一个入口**：先在 `code/api/packages.lisp` 的 `:import-from` 加来源，
  把符号加进 `code/api/api-manifest.sexp` 并跑
  `python3 tools/api-manifest.py --write` 重写 `:export`；再在
  `code/api/surface.lisp` 里归到 `:stable`（并在
  `documentation/extending.md` 写用法），最后升 `+api-surface-version+`；只有在
  包清单也要跟着升时才动 `code/package/manifest.lisp` 的 `+runtime-api-version+`。
  漏了 manifest 那一步，结构门禁会直接红。
- **改实验协议**：直接改，符号留在 `:experimental`；CHANGELOG 写清楚。
- **不确定**：先归 `:internal`。归错了不会破坏别人（只是不能依赖），比反过来安全。

## 5. 当前数字

以 `check-api-surface` 的输出为准（表是权威）：493 个导出，稳定面 200、
实验面 85、内部面 208（2026-11-05 把 `define-minor-mode`、
`define-global-minor-mode`、`user-command-p` 从内部面升到稳定面）。本文不复制会漂移的清单；需要逐符号时：

```lisp
(eikonal.api:api-stability 'eikonal.api:buffer-mode)  ; => :STABLE
(eikonal.api:api-symbols :experimental)               ; => (...)
```

## 6. 与包清单的关系

九个包的 `eikonal-package.sexp` 声明 `:api-version`，由
`+runtime-api-version+` 校验。分层表不替代 API 版本：**版本号说「能不能装」，
分层说「装了以后能依赖哪些符号」**。升版本与重新分类是两件事，可以分开做。
