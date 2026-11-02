# eikonal.api 的稳定/实验边界

> 2026-11-02：当前开发模型是**作者 = 唯一用户 = 唯一维护者**
> （[architecture.md §1.4](architecture.md)）。本文的「稳定面 / 实验面」是出现
> 第三方包作者之后的计划，**现在不执行**：`eikonal.api` 只对九个同级包负责，
> 破坏性改动直接改调用点、不做弃用周期。下面的分析与清单保留，作为届时的输入。
>
> 2026-11-01。`eikonal.api` 当前导出 439 个符号；对本地 9 个同级包 + 文档统计，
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

## 1. 为什么不能“没用就删”

`eikonal.api` 是**给插件用的稳定入口**，不是 core 的内部导出集合。一个符号在当前
同级包里没有引用，可能只是还没有包用到它；删掉会让第三方包在升级时直接断掉。

## 2. 两层定义

### 稳定面（stable）

升级 API 版本才允许破坏性变化。原则：

- 包运行时：`register-package-lifecycle`、`runtime-api-version`、清单/版本/依赖；
- 模式与文件类型：`define-mode`、`define-file-type`、`find-mode`、`:keys`；
- 命令/按键：`define-command`、`bind-key`、`command-table`、`global-table`；
- 缓冲区与 session：`standard-buffer`、`make-document-session`、`session-edit`、
  `session-undo`、`session-redo`；
- document 节点/位置/范围：`make-text-run`、`document-node-at`、
  `document-position`、`document-range`、annotation 基础操作；
- 主题与 face：`theme-face-ink`、`theme-face-text-style`、`define-theme`；
- 平台查询（v10）：`platform-query`、`platform-command` 等；
- 窗口与缓冲区（v12）：`editor-window`、`show-buffer`、`close-buffer`、
  `save-buffer`、`split-window-in-frame`、`make-editor-frame`；
  打开/切换/存盘/关闭窗格的公共路径。

### 实验面（experimental）

可以在 0.x 内调整签名/语义，包作者要用就得接受可能变。主要包括：

- typesetting 盒/行内部：`text-box-*`、`line-box-*`、`layout-*`、`render-context-*`、
  `block-box-*`；
- 低层 document 细节：`document-operation-not-allowed-*`、
  `document-transaction-*`、`document-fragment-*` 的部分访问器；
- kill-ring origin 的逐字段访问器；
- 仅供实现层接力的 `text-box-node-index` 等新加访问器。

这些符号先留在 `eikonal.api`，但新包应优先用稳定面；需要时再在 0.3 引入
`eikonal.api.experimental` 并保留一轮别名。

## 3. 当前检查

- `check-package-runtime`：遍历 `eikonal.api` 外部符号，要求每个都有函数/变量/类定义
  （`GLOBAL-TABLE` / `FUNDAMENTAL-TABLE` 命令表指称除外）。
- `check-package-runtime` 另查 math/image/markdown 三个内置包的 asd 依赖。
- `check-package-api-boundary`（v13）：九个同级包的 `.lisp`/`.asd` 里
  `eikonal.base::` / `eikonal.editor.base::` **与单冒号形式**都必须为 0（唯一例外：
  `eikonal.base:document`——它是 base 文档类，与 `eikonal.api:document` 同名不同义），
  asd 不许 `:depends-on` 这两个内部系统，v13 契约符号必须在 `eikonal.api` 外部且有定义；
  测试目录同样算失败（不是 warning）。
- 导出数量、无引用数量只作为**盘点数据**，不作为删除依据。

## 4. 迁移建议

1. 先给实验面加显式文档表（本文件）；
2. 0.3 引入 `eikonal.api.experimental`，把实验面重新导出到新包；
3. 稳定面留在 `eikonal.api`，并逐项补 API 版本说明；
4. 至少保留一个小版本的双导出，再删除旧入口。
