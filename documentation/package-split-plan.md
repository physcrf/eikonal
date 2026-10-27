# 包拆分总览

> 状态：design；最后核对：2026-10-27。
> 本文只保留总目标、包清单、阶段和索引。各子规划独立成文：
> [rich-text-core.md](rich-text-core.md)、[package-migration.md](package-migration.md)、
> [smex-packaging.md](smex-packaging.md)、[missing-object-placeholder.md](missing-object-placeholder.md)、
> [eikon-mode.md](eikon-mode.md)。任务队列见 [remaining-work.md](remaining-work.md)。

## 0. 一页结论

1. **六个包出树**：`markdown`、`math`、`image`、`link`、`smex`、`eikon` 变成普通包，
   分别落到同级仓库。`eikonal.rich-text/` 仓库不再使用。
2. **rich-text 入核**：`eikonal.rich-text` 不再是包，作为核心 ASDF 系统由
   `eikonal.editor` 加载；所有带属性的文本只走这一套渲染管线。
3. **缺包落占位**：`.eik` / `.eikon` 里包不存在的对象变成核心 `foreign-object`
   （`:foreign`），保存时逐字写回原始形式；不静默丢数据。
4. **核心不依赖可安装包**：构建闭包不加载六个包；包测试回各自仓库，核心只留集成
   审计，新增 `make packages`。
5. **默认体验靠包系统**：推荐包集 + `selected` + 启动自动加载；主题仍留内置归档。
6. **先结算再搬家**：P0 先提交文档、跑门禁、打基线、收尾目标 4；目标 1B/1C 先于
   link P1；目标 3 在 markdown 仓里做。

## 1. 基线

### 1.1 仓库

```text
../eikonal.markdown/   ../eikonal.math/      ../eikonal.image/
../eikonal.link/       ../eikonal.smex/      ../eikonal.eikon/
```

六个仓库已建、有 `origin`，目前都是空仓（只有 `.git`）。`../eikonal.rich-text/`
不再使用，后续归档或删除。

### 1.2 源码位置

| 包/系统 | 现在在哪 | 迁移后 |
| --- | --- | --- |
| rich-text | `eikonal/code/builtin-packages/rich-text/` | 核心 `eikonal/code/rich-text/` |
| image | `eikonal/code/builtin-packages/image/` | `../eikonal.image/` |
| math | `eikonal/code/builtin-packages/math/` | `../eikonal.math/` |
| markdown | `eikonal/code/builtin-packages/markdown/` | `../eikonal.markdown/` |
| link | 散在 `document`、inline-object、chat、API、`.eik` | `../eikonal.link/` |
| smex | `code/gui/clim-esa/smex.lisp` + M-x 入口 | `../eikonal.smex/` |
| eikon | `code/base/eik-document.lisp` + `.eik` 文件分派 | `../eikonal.eikon/` |

### 1.3 当前工作树

chat 的自动切 surface 与 composer 圆角已分别提交（`eefe396`、`83d80b7`）；
当前只剩规划文档改动。拆包前仍需先提交文档、跑门禁、打基线。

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
2. **单一内容样式管线**：所有带属性的文本只经 `eikonal.rich-text`。
3. **核心不依赖可安装包**：不 `require` 六个包，也不在编译期引用其符号。
4. **一份源码**：迁移完成后删除 `eikonal/code/builtin-packages/`，历史留 git。
5. **数据契约稳定**：核心 kind 为 `:plain-text` / `:rich-text` / `:math-formula` /
   `:image` / `:foreign`；`:link` 由 link 包注册。
6. **测试归属清楚**：包测试回包仓库；rich-text/核心集成测试留 `eikonal`。

### 2.3 依赖矩阵

| 系统/包 | 类型 | ASDF 依赖 | 包级 `:requires` | 提供 |
| --- | --- | --- | --- | --- |
| rich-text | 核心系统 | editor.base、clim、cluffer | — | 属性、face、ink、rich-text 对象 |
| markdown | 包 | api、rich-text | 无 | `markdown-mode`、`md`、聊天渲染 |
| image | 包 | api、clim | 无 | 图片对象 + 占位/缓存 |
| math | 包 | api、clim、typesetting | 无 | 公式对象 + 结构编辑 |
| link | 包 | api、clim | 无 | link 数据、打开/编辑/导航 |
| smex | 包 | api、rich-text、clim | 无 | M-x 选择器、fuzzy/历史/浮层 |
| eikon | 包 | api、rich-text、link、math、image | `link`、`math`、`image` | `.eikon` 模式/格式/命令 |
| latex | 包 | api、clim、base、ebib | `ebib >=0.1` | `latex-mode`、`.tex` |
| ebib | 包 | uiop / api | 无 | 数据库与 UI |
| pdf | 包 | api、clim、editor | 无 | `pdf-mode` |

- 包级依赖：`eikon → link/math/image`、`latex → ebib`；其余靠 ASDF 系统依赖。
- API 版本：markdown/image/math 用 4；link/smex/eikon 用 5。
- `rich-text` 没有清单、没有版本、没有安装目录。

## 3. 阶段总览

| 阶段 | 内容 | 归属 | 估计 | 详见 |
| --- | --- | --- | --- | --- |
| P0 | 结算工作树、门禁、基线、目标 4 | `eikonal` | 0.5–1 轮 | 本文 §6 |
| P1 | 六仓骨架、workspace helper、`make packages`、归档 | 六仓 + `eikonal/dev` | 1 轮 | [mig] |
| P2 | rich-text 入核 + image/math/markdown/smex 迁移 | 核心 + 四仓 | 8.5–12.5 轮 | [rt]、[mig]、[smex] |
| P2.5 | link 数据层、API v5、缺包占位 | link + 核心 | 1.5–2 轮 | [mig]、[ph] |
| P2.6 | eikon 包与 `.eikon` 全量文档 | eikon + 核心 | 10–15 轮 | [eik] |
| P3 | 包系统与推荐包集 | `eikonal` | 1–2 轮 | [mig] |
| P4 | link 行为 P0–P4 | link + 核心钩子 | 3–4 轮 | [link] |
| P5 | 目标 1、3 + image | 核心 / markdown / image | 4.5–6.5 轮 | [rw] |
| P6 | latex / ebib / pdf 联动 | 各自仓库 | 1–2 轮 | [mig] |
| P7 | 收尾与发布 | 全部 | 1 轮 | 本文 §6 |

[rt]: rich-text-core.md
[mig]: package-migration.md
[smex]: smex-packaging.md
[ph]: missing-object-placeholder.md
[eik]: eikon-mode.md
[link]: link-system.md
[rw]: remaining-work.md

粗估 **32–47 轮**，不含严格任意乱序 undo 的可选 3–5 轮。

关键路径：

```text
P0 -> P1 -> P2.0 rich-text 入核 -> P2.1 image -> P2.2 math -> P2.3 markdown
   -> P2.4 smex -> P2.5 link 数据层 -> P2.6 eikon -> P3 -> P6 -> P7
P2.3 -> P5.2（Markdown 表格边界）
P2.1 -> P5.3（image P0/P1）
P0 -> 目标 4
P2.5 -> P4.P0/P2
P2.5 + P5.1B/C -> P4.P1
```

硬依赖：

1. rich-text 必须先入核，markdown 才能作为包依赖它。
2. 目标 1B（聊天只剩 surface）必须先于 link P1。
3. P2.5 的 API v5 必须先于 P3/P4；P2.6 的 eikon 在 link/math/image 之后。

## 4. 子规划索引

| 文档 | 内容 |
| --- | --- |
| [rich-text-core.md](rich-text-core.md) | rich-text 入核、统一内容样式管线、M-x/帮助/聊天/Markdown 接入 |
| [package-migration.md](package-migration.md) | image/math/markdown/link 迁移、包系统、推荐包集、归档 |
| [smex-packaging.md](smex-packaging.md) | smex 抽包、M-x provider 与核心回落 |
| [missing-object-placeholder.md](missing-object-placeholder.md) | `foreign-object`、缺包读取、逐字保存、解析 |
| [eikon-mode.md](eikon-mode.md) | `.eikon` 全量文档模式、格式 v3、嵌入文档、文件分派 |
| [link-system.md](link-system.md) | 链接打开/命中/编辑/导航行为 |
| [package-system.md](package-system.md) | 归档、版本、依赖事务、安装/升级/删除 |
| [remaining-work.md](remaining-work.md) | 任务队列与原目标 1/3/4 归属 |

## 5. 风险与待定

主要风险：

- rich-text 入核的层次/循环依赖；
- `.eik` 文件分派深耦合核心，eikon 抽包牵动 `files`/`main-surface`/`gui`；
- API v5 改动面大（link/smex/eikon）；
- 缺包占位区间扫描与逐字保存；
- 包审计迁走后核心覆盖下降。

待定：

1. link 完整度：先 P0/P1/P2，还是本轮连 P3/P4。
2. 包版本：第一版保持 `0.1.0`。
3. 推荐包集是否包含 latex/ebib/pdf。
4. 历史保留：`git subtree split` 或 commit message。
5. API v5 范围：link/smex/eikon 的导出是否一次到位。
6. eikon 依赖：硬依赖 link/math/image，还是 soft deps。
7. `.eik` legacy 保留周期；`.eikon` 是否立即启用 v3。

## 6. 下一步

先做 **P0 + P1**：

1. 提交规划文档，跑 `make check` / `make audit` / `make workspace`；
2. 打 `pre-package-split` 标签；
3. 目标 4 收尾；
4. 建六仓骨架、`make packages`、归档脚本。

之后按 **P2.0 rich-text 入核 → image → math → markdown → smex → P2.5 link →
P2.6 eikon** 推进。
