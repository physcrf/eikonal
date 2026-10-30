# rich-text 入核与统一内容样式管线

> 状态：archive；归档于 2026-10-28。
> 归档原因：P2.0 的 rich-text 入核与内容样式收口已完成。
> 本文不再随代码更新；当前状态见 [../status.md](../status.md)，现行规划见
> [../document-first-plan.md](2026-10-document-migration.md)，任务见
> [../tasks/README.md](../tasks/README.md)。
>
> 以下为归档原文。

> 状态：P2.0 已落地；收口已完成（2026-10-27）；本文保留设计与验收。
> 本文是 [package-split-plan.md](package-split-plan.md) 的 P2.0 子规划。
> 目标：rich-text 不再作为包，而是核心系统；所有带属性的文本走同一套实现。
> 已落地：`code/rich-text/`、editor 依赖、`content-text-style` / `content-ink`
> 统一 document 内容样式；`content-face-*` 统一 help/chat/包列表/补全的 UI 内容样式，
> 不再有第二套 `:face` / `:ink` / `:text-style` 表。

## 0. 一句话

`eikonal.rich-text` 从 `code/builtin-packages/rich-text/` 搬到 `code/rich-text/`，
删除包清单，成为由 `eikonal.editor` 依赖的核心 ASDF 系统；document、M-x、帮助、
聊天、Markdown、smex、eikon 的属性/face/ink/text-style 都由它解析和绘制。

## 1. 迁移前状态

- 迁移前 `eikonal.rich-text` 是内置包：有 `eikonal-package.sexp`，依赖 `eikonal.api`；
- 核心 renderer、M-x、帮助、聊天各自直接使用 `:ink` / `:face` / `:text-style`；
- rich-text 对象的方法在包内，核心只在 `inline-object` 协议层面认识它；
- 没有统一入口判断“这段文本该用什么样式”。

## 2. 目标分层

```text
eikonal.editor.base   文档 / 行内对象 / 渲染泛型 / 命令表
        ▲
eikonal.rich-text     属性、face、ink、text-style、rich-text 对象
        ▲
eikonal.editor        M-x / 帮助 / 聊天视图 / document surface
        ▲
eikonal.api           给 markdown/math/image/link/smex/eikon 的公共面
```

- `eikonal.rich-text` 依赖 `eikonal.editor.base`、`eikonal.clim`、`eikonal.cluffer`；
- `eikonal.editor` 依赖 `eikonal.rich-text`；
- `eikonal.api` 依赖 editor，因此包可以使用 rich-text 的公共符号；
- rich-text 不再依赖 `eikonal.api`，避免 API ↔ editor 循环。

## 3. rich-text 拥有什么

- text-run 属性：`:bold` / `:italic` / `:code` / `:strikethrough` /
  `:face` / `:ink` / `:background-ink` / `:text-style`；
- face/ink 解析（含主题）；
- `rich-text-object` 的 metrics / draw / insert / presentation；
- 带属性文本的绘制原语，供 document renderer 与 UI 调用；
- `edit-rich-text-at-point` / `edit-rich-text-attributes` 命令，并入核心命令表。

核心只保留：

- text-run 节点与属性 plist（**不解释**，只保存/复制/往返）；
- 文档、session、layout、命令表、模式、文件类型；
- chrome（光标/选区/mode line）的最小默认色；
- 对 rich-text 公共函数的调用。

## 4. 所有消费者

| 位置 | 走什么 |
| --- | --- |
| document renderer / document surface | rich-text 的 text-run / rich-text 对象绘制 |
| M-x 浮层（smex） | rich-text 的普通/选中/按键/描述样式 |
| 帮助文档 | rich-text 的红字、链接、加粗、标题 |
| 包列表 / 补全 / 警告 | rich-text 的 face/ink |
| 聊天 | 消息 run、错误红、状态色、代码块、表格 |
| eikon（P2.6） | 全量文档的富文本与对象样式 |
| Markdown | 行内属性/标题/代码/链接 |
| 主题 | face 解析在 rich-text；核心只留 chrome 默认色 |

没有“没有 rich-text 就纯文本”的用户可见模式：rich-text 随 editor 一起加载。
`eikonal.editor.base` 单独构建时可以有内部纯文本默认方法，但那只服务最小构建，
不是 eikonal 的显示路径，也不作为测试目标。

## 5. 实施步骤

1. `code/builtin-packages/rich-text/` → `code/rich-text/`，删除清单；
   保留 `eikonal.rich-text.asd`。
2. `.asd` 依赖 `eikonal.editor.base` / `clim` / `cluffer`；包定义改为直接引用
   core 符号，去掉 `eikonal.api`。
3. `eikonal.editor` 的 `:depends-on` 加 `eikonal.rich-text`；
   `eikonal/run.lisp`、`dev/check-structure.lisp` 更新。
4. 统一内容样式入口：document renderer、help、package list、completion、chat；
   smex/markdown 在各自迁移时接入。
5. 删除核心/UI 里重复的 `:face` / `:ink` / `:text-style` 内容分支；
   chrome 保留最小默认色。
6. `eikonal.api` 在 v5 导出 rich-text 公共符号；包按系统依赖使用。
7. 测试：`check-rich-text*` 改为核心审计；新增静态检查，内容区不再直接设 ink。

## 6. 验收

- editor 构建必带 `eikonal.rich-text`；`check-structure` 断言它存在；
- M-x/帮助/聊天/document/Markdown 的样式都调用 rich-text 的同一组函数；
- 内容区没有第二套 `:face` / `:ink` / `:text-style` 分支；
- 主题切换只影响 rich-text 的 face 解析；
- `eikonal.rich-text` 没有清单、没有安装目录、没有 `package-load` 路径；
- `check-rich-text` / `check-rich-text-framework` / `check-rich-text-objects` 全过。

## 7. 风险

| 风险 | 缓解 |
| --- | --- |
| editor.base ↔ rich-text 循环 | rich-text 依赖 editor.base；editor 依赖 rich-text；api 在 editor 之上 |
| 统一样式管线改动面大 | 先 P2.0 单测 + 真实窗口截图；样式断言集中到 rich-text |
| 删除包生命周期 | MIGRATION/CHANGELOG 说明；不提供兼容包 |
| 主题/chrome 边界不清 | 内容样式归 rich-text；chrome 只留最小默认色 |

预计 **3–4 轮**，属于 package-split-plan 的 P2.0。
