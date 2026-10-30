# 包拆分总览

> 状态：archive；归档于 2026-10-28。
> 归档原因：包拆分已完成：六个包仓均已发布 0.1.0，核心不再内置它们。
> 本文不再随代码更新；当前状态见 [../status.md](../status.md)，现行规划见
> [../document-first-plan.md](2026-10-document-migration.md)，任务见
> [../tasks/README.md](../tasks/README.md)。
>
> 以下为归档原文。

> 状态：P0/P1/P2.0/P2.1–P2.5/P2 收尾/P2.6 已落地；下一阶段是 rich-text 收口与 P3。
> 本文保留六个包的拆分目标、当前进度、阶段和索引。子规划：
> [rich-text-core.md](rich-text-core.md)、[package-migration.md](package-migration.md)、
> [smex-packaging.md](smex-packaging.md)、[missing-object-placeholder.md](missing-object-placeholder.md)、
> [eikon-mode.md](../eikon-mode.md)。
> 任务队列见 [remaining-work.md](remaining-work.md)。

## 0. 一页结论

1. **六个包出树**：`markdown`、`math`、`image`、`link`、`smex`、`eikon` 变成普通包，
   分别落到同级仓库。六个包都已迁移。
2. **rich-text 入核**：`eikonal.rich-text` 不再是包，作为核心 ASDF 系统由
   `eikonal.editor` 加载；document 内容样式只走这一套。
3. **缺包落占位**：`.eik` / `.eikon` 里包不存在的对象变成核心 `foreign-object`
   （`:foreign`），保存时逐字写回原始形式；不静默丢数据。
4. **核心不依赖可安装包**：构建闭包不加载六个包；包测试回各自仓库，核心只留集成
   审计，新增 `make packages`。
5. **默认体验靠包系统**：推荐包集 + `selected` + 启动自动加载；主题仍留内置归档。
6. **eikon 启用 `.eikon`**：P2.6 已新增 `eikonal.eikon` 包、`eikon-mode` 和 `.eikon`
   后缀；旧 `.eik` 只读 legacy，不静默改名。

## 1. 当前状态

### 1.1 仓库

```text
../eikonal.markdown/   ../eikonal.math/      ../eikonal.image/
../eikonal.link/       ../eikonal.smex/      ../eikonal.eikon/
```

六个仓库都有真实代码；`../eikonal.rich-text/` 不再使用。

### 1.2 源码位置

| 包/系统 | 原位置 | 现在 |
| --- | --- | --- |
| rich-text | `code/builtin-packages/rich-text/` | 核心 `code/rich-text/`（已完成） |
| image | `code/builtin-packages/image/` | `../eikonal.image/`（已完成） |
| math | `code/builtin-packages/math/` | `../eikonal.math/`（已完成） |
| markdown | `code/builtin-packages/markdown/` | `../eikonal.markdown/`（已完成） |
| link | `document`、inline-object、chat、API、`.eik` | `../eikonal.link/`（P2.5 完成） |
| smex | `code/gui/clim-esa/smex.lisp` + M-x 入口 | `../eikonal.smex/`（P2.4 完成） |
| eikon | `code/base/eik-document.lisp` + `.eik` 分派 | `../eikonal.eikon/`（P2.6 完成） |

### 1.3 已完成

- P0：文档基线、门禁、`pre-package-split` 标签、目标 4 分窗回归。
- P1：六仓骨架、`dev/package-workspace.lisp`、`make packages`、目录归档与安装冒烟。
- P2.0：rich-text 入核；`content-text-style` / `content-ink` 统一 document 内容样式。
- P2.1–P2.3：image/math/markdown 仓库迁移、旧内置副本删除。
- P2.4：smex 抽包；核心保留 M-x minibuffer 回落。
- P2.5：link 数据层/API v5/`foreign-object` 占位落地。
- P2 收尾：聊天 Markdown 解析迁入 markdown 包；核心重复审计清理。
- P2.6：核心通用 tree document/格式注册表；`eikonal.eikon` 包、`eikon-mode`、
  `.eikon` v3 页面、嵌入文档引用、`.eik` 只读 legacy；eikon 仓 3 个包测试。

### 1.4 仍待做

- rich-text 收口：help/chat/package list/completion 的直接文字样式。
- P3 包系统、P4 link 行为、P5 原目标、P6 联调、P7 发布。

## 2. 目标形态

### 2.1 普通包的验收定义

- 源码只在独立仓库，`eikonal` 里没有副本；
- 仓库根有清单、`.asd`、README、测试入口；
- `package-install` 从目录归档复制到 `~/.eikonal.d/packages/<name>-<version>/`；
- `package-load` 按 `:systems` 加载；`package-unload` 按 `:commands` / `:hooks` 摘干净；
- 启动 `:selected` 能加载；无依赖者时 `package-delete` 能删；
- 不设 `EIKONAL_PACKAGE_PATH`、只靠安装目录也能加载；
- `.eik` / `.eikon` 的对象字段与构造语义不变。

### 2.2 不变量

1. **rich-text 是核心系统**：由 editor 依赖加载，不参与包生命周期。
2. **单一内容样式管线**：所有 document 内容属性只经 `eikonal.rich-text`。
3. **核心不依赖可安装包**：不 `require` 六个包，也不在编译期引用其符号。
4. **一份源码**：迁移完成后删除 `code/builtin-packages/`，历史留 git。
5. **数据契约稳定**：核心 kind 为 `:plain-text` / `:rich-text` / `:math-formula` /
   `:image` / `:foreign`；`:link` 由 link 包注册。
6. **eikon 文件契约**：P2.6 后新文件写 `.eikon`，旧 `.eik` 只读 legacy；
   格式版本只由 page codec 决定。
7. **测试归属清楚**：包测试回包仓库；rich-text/核心集成测试留 `eikonal`。

### 2.3 依赖矩阵

| 系统/包 | 类型 | ASDF 依赖 | 包级 `:requires` | 提供 |
| --- | --- | --- | --- | --- |
| rich-text | 核心系统 | editor.base、clim、cluffer | — | 属性、face、ink、rich-text 对象 |
| markdown | 包 | api、rich-text | 无 | `markdown-mode`、`md`、聊天渲染 |
| image | 包 | api、clim | 无 | 图片对象 + 占位/缓存 |
| math | 包 | api、clim、自带 typesetting | 无 | 公式对象 + 结构编辑 |
| link | 包 | api、clim | 无 | link 数据、打开/编辑/导航 |
| smex | 包 | api、rich-text、clim | 无 | M-x 选择器、fuzzy/历史/浮层 |
| eikon | 包 | api、rich-text、link、math、image | `link`、`math`、`image` | `.eikon` 模式/格式/命令（已落地） |
| latex | 包 | api、clim、base、ebib | `ebib >=0.1` | `latex-mode`、`.tex` |
| ebib | 包 | uiop / api | 无 | 数据库与 UI |
| pdf | 包 | api、clim、editor | 无 | `pdf-mode` |

- 包级依赖：`eikon → link/math/image`、`latex → ebib`；其余靠 ASDF 系统依赖。
- API 版本：markdown/image/math 用 4；link/smex/eikon 用 5。
- `rich-text` 没有清单、没有版本、没有安装目录。

## 3. 阶段与进度

| 阶段 | 内容 | 状态 | 估计 |
| --- | --- | --- | --- |
| P0 | 结算工作树、门禁、基线、目标 4 | 已完成 | 0.5–1 轮 |
| P1 | 六仓骨架、workspace helper、`make packages`、归档 | 已完成 | 1 轮 |
| P2.0 | rich-text 入核、document 内容样式 | 已完成 | 3–4 轮 |
| P2.1–P2.3 | image/math/markdown 仓库迁移 | 已完成 | — |
| P2.4 | smex 抽包 + M-x 回落 | 已完成 | 1.5–2.5 轮 |
| P2.5 | link 数据层、API v5、缺包占位 | 已完成 | 1.5–2 轮 |
| P2.6 | eikon 包与 `.eikon` 全量文档 | 已完成 | 10–15 轮 |
| 收口 | help/chat/package list 等文字样式统一 | 未开始 | 约 1 轮 |
| P3 | 包系统与推荐包集 | 未开始 | 1–2 轮 |
| P4 | link 行为 P0–P4 | 未开始 | 3–4 轮 |
| P5 | 目标 1B/1C、目标 3、image P0/P1 | 未开始 | 4.5–6.5 轮 |
| P6 | latex / ebib / pdf 联动 | 未开始 | 1–2 轮 |
| P7 | 收尾与发布 | 未开始 | 1 轮 |

当前六包剩余约 **22–32 轮**；从零算约 **32–47 轮**，不含严格任意乱序 undo 的
可选 3–5 轮。

关键路径：

```text
P0 -> P1 -> P2.0 -> image/math/markdown -> smex -> link 数据
   -> P2.6 eikon -> P3 -> P4 -> P5 -> P6 -> P7
```

硬依赖：

1. P2 收尾已完成；rich-text 收口与 P3 的最终门禁在 P4 前完成。
2. link 数据/API v5 先于 P3/P4；P4 行为要等目标 1B/1C。
3. P2.6 的 eikon 在 link/math/image 之后、P3 之前。
4. P3 的推荐包集依赖六包清单与 API v5 稳定。
5. P6 依赖 P3/P4 的包生命周期与 link 行为。

## 4. 子规划索引

| 文档 | 内容 |
| --- | --- |
| [rich-text-core.md](rich-text-core.md) | rich-text 入核、document 内容样式、剩余收口 |
| [package-migration.md](package-migration.md) | image/math/markdown/link 迁移、包系统、推荐包集 |
| [smex-packaging.md](smex-packaging.md) | smex 抽包、M-x provider 与核心回落 |
| [missing-object-placeholder.md](missing-object-placeholder.md) | `foreign-object`、缺包读取、逐字保存 |
| [eikon-mode.md](../eikon-mode.md) | `.eikon` 全量文档模式、格式 v3、嵌入文档、文件分派 |
| [link-system.md](../link-system.md) | 链接打开/命中/编辑/导航行为 |
| [package-system.md](../package-system.md) | 归档、版本、依赖事务、安装/升级/删除 |
| [remaining-work.md](remaining-work.md) | 任务队列与原目标 1/3/4 归属 |

## 5. 风险与待定

主要风险：

- P2 收尾已删除旧副本，后续 P3 还要清理 builtin 归档假设；
- 聊天 Markdown 已迁入 markdown 包，chat 纯文本回落要持续回归；
- API v5 改动面大（link/smex/eikon）；
- `.eik` 文件分派深耦合核心，eikon 抽包牵动 `files`/`main-surface`/`gui`；
- eikon 的硬依赖与包安装顺序。

待定：

1. eikon 硬依赖 link/math/image，还是 soft deps。
2. `.eik` legacy 只读保留周期。
3. 嵌入文档引用 vs inline snapshot。
4. `.eikon` 格式 v3 与旧 `.eik` 的兼容边界。
5. 推荐包集是否包含 latex/ebib/pdf。
6. API v5 范围：link/smex/eikon 的导出是否一次到位。

## 6. 下一步

1. **rich-text 收口**：help/chat/package list/completion 的文字样式走同一套。
2. **P3**：包系统/推荐包集/依赖事务。
3. **P4**：link 行为。
4. 之后 P5、P6、P7。
