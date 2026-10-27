# 包拆分总览

> 状态：P0/P1/P2.0/P2.4/P2.5 已落地；eikon 暂缓（以后再做）。
> 本文只保留五个包的拆分目标、当前进度、阶段和索引。子规划：
> [rich-text-core.md](rich-text-core.md)、[package-migration.md](package-migration.md)、
> [smex-packaging.md](smex-packaging.md)、[missing-object-placeholder.md](missing-object-placeholder.md)。
> 任务队列见 [remaining-work.md](remaining-work.md)。

## 0. 一页结论

1. **五个包先出树**：`markdown`、`math`、`image`、`link`、`smex` 变成普通包，
   分别落到同级仓库。`eikon` 是以后的第六个包，暂不进入当前收尾。
2. **rich-text 入核**：`eikonal.rich-text` 不再是包，作为核心 ASDF 系统由
   `eikonal.editor` 加载；document 内容样式只走这一套。
3. **缺包落占位**：`.eik` 里包不存在的对象变成核心 `foreign-object`
   （`:foreign`），保存时逐字写回原始形式；不静默丢数据。
4. **核心不依赖可安装包**：构建闭包不加载五个当前包；包测试回各自仓库，核心只留集成
   审计，新增 `make packages`。
5. **默认体验靠包系统**：推荐包集 + `selected` + 启动自动加载；主题仍留内置归档。
6. **`.eikon` 以后再做**：当前继续用 `.eik`；eikon 模式/包/新后缀暂缓。
   `eikonal.eikon` 仓库保留为待续骨架，不进入当前构建、包集和测试。

## 1. 当前状态

### 1.1 仓库

```text
../eikonal.markdown/   ../eikonal.math/      ../eikonal.image/
../eikonal.link/       ../eikonal.smex/      ../eikonal.eikon/
```

五个当前仓库已迁移或有真实代码；`../eikonal.rich-text/` 不再使用；
`../eikonal.eikon/` 保留为 **deferred** 骨架，等以后恢复 eikon 时再用。

### 1.2 源码位置

| 包/系统 | 原位置 | 现在 |
| --- | --- | --- |
| rich-text | `code/builtin-packages/rich-text/` | 核心 `code/rich-text/`（已完成） |
| image | `code/builtin-packages/image/` | `../eikonal.image/`（仓库完成，旧副本待删） |
| math | `code/builtin-packages/math/` | `../eikonal.math/`（仓库完成，旧副本待删） |
| markdown | `code/builtin-packages/markdown/` | `../eikonal.markdown/`（仓库完成，旧副本待删） |
| link | `document`、inline-object、chat、API、`.eik` | `../eikonal.link/`（P2.5 完成） |
| smex | `code/gui/clim-esa/smex.lisp` + M-x 入口 | `../eikonal.smex/`（P2.4 完成） |
| eikon | `code/base/eik-document.lisp` + `.eik` 分派 | **deferred**；`../eikonal.eikon/` 待续骨架 |

### 1.3 已完成

- P0：文档基线、门禁、`pre-package-split` 标签、目标 4 分窗回归。
- P1：五个包仓库骨架、`dev/package-workspace.lisp`、`make packages`、
  目录归档与安装冒烟。
- P2.0：rich-text 入核；`content-text-style` / `content-ink` 统一 document 内容样式。
- P2.4：smex 抽包；核心保留 M-x minibuffer 回落。
- P2.5：link 数据层/API v5/`foreign-object` 占位落地。

### 1.4 仍待做

- P2 收尾：删除 math/image/markdown 旧副本、迁移聊天 Markdown 解析、更新门禁/文档。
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
- `.eik` 的对象字段与构造语义不变。

### 2.2 不变量

1. **rich-text 是核心系统**：由 editor 依赖加载，不参与包生命周期。
2. **单一内容样式管线**：所有 document 内容属性只经 `eikonal.rich-text`。
3. **核心不依赖可安装包**：不 `require` 五个包，也不在编译期引用其符号。
4. **一份源码**：迁移完成后删除 `code/builtin-packages/`，历史留 git。
5. **数据契约稳定**：核心 kind 为 `:plain-text` / `:rich-text` / `:math-formula` /
   `:image` / `:foreign`；`:link` 由 link 包注册。
6. **当前扩展名不变**：继续用 `.eik`；`.eikon`/eikon 模式以后再做。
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
| eikon（deferred） | 包 | api、rich-text、link、math、image | `link`、`math`、`image` | `.eikon` 模式/格式/命令 |
| latex | 包 | api、clim、base、ebib | `ebib >=0.1` | `latex-mode`、`.tex` |
| ebib | 包 | uiop / api | 无 | 数据库与 UI |
| pdf | 包 | api、clim、editor | 无 | `pdf-mode` |

- 当前包级依赖只有 `latex → ebib`；eikon 恢复后再加 `eikon → link/math/image`。
- API 版本：markdown/image/math 用 4；link/smex 用 5；eikon 恢复时用 5。
- `rich-text` 没有清单、没有版本、没有安装目录。

## 3. 阶段与进度

| 阶段 | 内容 | 状态 | 估计 |
| --- | --- | --- | --- |
| P0 | 结算工作树、门禁、基线、目标 4 | 已完成 | 0.5–1 轮 |
| P1 | 五仓骨架、workspace helper、`make packages`、归档 | 已完成 | 1 轮 |
| P2.0 | rich-text 入核、document 内容样式 | 已完成 | 3–4 轮 |
| P2.1–P2.3 | image/math/markdown 仓库迁移 | 仓库完成；旧副本待删 | 收尾 1–2 轮 |
| P2.4 | smex 抽包 + M-x 回落 | 已完成 | 1.5–2.5 轮 |
| P2.5 | link 数据层、API v5、缺包占位 | 已完成 | 1.5–2 轮 |
| 收口 | help/chat/package list 等文字样式统一 | 未开始 | 约 1 轮 |
| P3 | 包系统与推荐包集 | 未开始 | 1–2 轮 |
| P4 | link 行为 P0–P4 | 未开始 | 3–4 轮 |
| P5 | 目标 1B/1C、目标 3、image P0/P1 | 未开始 | 4.5–6.5 轮 |
| P6 | latex / ebib / pdf 联动 | 未开始 | 1–2 轮 |
| P7 | 收尾与发布 | 未开始 | 1 轮 |
| Eikon | `.eikon` 全量文档（以后再做） | deferred | 10–15 轮 |

当前五包剩余约 **13–20 轮**；从零算约 **22–32 轮**。
eikon 以后恢复时再加 **10–15 轮**（届时总计约 32–47 轮）。
均不含严格任意乱序 undo 的可选 3–5 轮。

关键路径：

```text
P0 -> P1 -> P2.0 -> image/math/markdown 收尾 -> smex -> link 数据
   -> P2 收口 -> P3 -> P4 -> P5 -> P6 -> P7
（eikon 不在当前关键路径；以后单独恢复）
```

硬依赖：

1. P2 收尾（删旧副本、迁聊天 Markdown）先于 P3/P4 的最终门禁。
2. link 数据/API v5 先于 P3/P4；P4 行为要等目标 1B/1C。
3. P3 的推荐包集依赖五包清单与 API v5 稳定。
4. P6 依赖 P3/P4 的包生命周期与 link 行为。
5. eikon 不在当前路径；恢复时先做文件格式注册表和通用 session 槽。

## 4. 子规划索引

| 文档 | 内容 |
| --- | --- |
| [rich-text-core.md](rich-text-core.md) | rich-text 入核、document 内容样式、剩余收口 |
| [package-migration.md](package-migration.md) | image/math/markdown/link 迁移、包系统、推荐包集 |
| [smex-packaging.md](smex-packaging.md) | smex 抽包、M-x provider 与核心回落 |
| [missing-object-placeholder.md](missing-object-placeholder.md) | `foreign-object`、缺包读取、逐字保存 |
| [link-system.md](link-system.md) | 链接打开/命中/编辑/导航行为 |
| [package-system.md](package-system.md) | 归档、版本、依赖事务、安装/升级/删除 |
| [eikon-mode.md](eikon-mode.md) | `.eikon` 全量文档（deferred，以后再做） |
| [remaining-work.md](remaining-work.md) | 任务队列与原目标 1/3/4 归属 |

## 5. 风险与待定

主要风险：

- P2 收尾删除旧副本时，核心审计/文档还有路径/系统名假设；
- 聊天 Markdown 解析迁入 markdown 包后，chat 的纯文本回落与缓存要重测；
- API v5 改动面大（link/smex）；
- 包审计迁走后核心覆盖下降；
- link 行为与聊天 surface（目标 1B/1C）耦合。

待定：

1. link 行为做到 P2 还是 P4。
2. 推荐包集是否包含 latex/ebib/pdf。
3. 历史保留：`git subtree split` 或 commit message。
4. API v5 的导出是否一次到位。
5. 删除旧内置副本的提交粒度（按包还是统一）。
6. eikon 恢复时间：五包收尾完成后再评估。

## 6. 下一步

1. **P2 收尾**：删除 math/image/markdown 旧副本；迁聊天 Markdown；更新门禁/文档。
2. **rich-text 收口**：help/chat/package list/completion 的文字样式走同一套。
3. **P3**：包系统/推荐包集/依赖事务。
4. **P4**：link 行为。
5. 之后 P5、P6、P7；eikon 等五包稳定后再恢复。
