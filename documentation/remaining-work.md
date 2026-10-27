# 剩余工作队列（拆包后）

> 最后更新：2026-10-27
> 只做任务队列。能力见 [status.md](status.md)，总览见
> [package-split-plan.md](package-split-plan.md)；子规划：
> [rich-text-core.md](rich-text-core.md)、[package-migration.md](package-migration.md)、
> [smex-packaging.md](smex-packaging.md)、[missing-object-placeholder.md](missing-object-placeholder.md)。

## 0. 当前事实

- 五个当前包仓库：`../eikonal.markdown/`、`../eikonal.math/`、`../eikonal.image/`、
  `../eikonal.link/`、`../eikonal.smex/`。`../eikonal.rich-text/` 不再使用；
  `../eikonal.eikon/` 保留为 **deferred** 骨架，以后再做。
- rich-text 已入核：`code/rich-text/`，由 `eikonal.editor` 依赖；不再是内置包。
- P2.4/P2.5 已落地：smex 抽包、link 数据层/API v5/`foreign-object` 占位。
- math/image/markdown 的旧源码仍在 `code/builtin-packages/`（待 P2 收尾删除）；
  聊天 Markdown 解析仍在 `code/chat/markdown.lisp`。
- 目标形态：rich-text 核心；markdown/math/image/link/smex 是可安装包；
  当前 `.eik` 不变；`.eikon`/eikon 模式以后再做。

## 1. 关键路径

```text
P0/P1/P2.0                      已完成
P2.4 smex / P2.5 link 数据      已完成
  -> P2 收尾（删旧副本、迁聊天 Markdown、门禁）
  -> rich-text 收口（help/chat/package list/completion）
  -> P3 包系统
  -> P4 link 行为
  -> P5 目标 1B/1C、目标 3、image
  -> P6 latex/ebib/pdf
  -> P7 发布
```

硬依赖：

1. P2 收尾先于 P3/P4 的最终门禁。
2. P4 的 link 行为依赖目标 1B（聊天只剩 surface）。
3. P3 的推荐包集依赖五包清单与 API v5 稳定。

## 2. 阶段队列

| 阶段 | 内容 | 归属 | 估计 | 状态 |
| --- | --- | --- | --- | --- |
| P0 | 结算、门禁、基线、目标 4 | `eikonal` | 0.5–1 轮 | 已完成 |
| P1 | 五仓骨架、workspace helper、`make packages`、归档 | 五仓 + `eikonal/dev` | 1 轮 | 已完成 |
| P2.0 | rich-text 入核、document 内容样式 | 核心 | 3–4 轮 | 已完成 |
| P2.1–P2.3 | image/math/markdown 仓库迁移 | 三仓 | 收尾 1–2 轮 | 仓库完成，旧副本待删 |
| P2.4 | smex 抽包 + M-x 回落 | smex + 核心 | 1.5–2.5 轮 | 已完成 |
| P2.5 | link 数据层、API v5、占位 | link + 核心 | 1.5–2 轮 | 已完成 |
| 收口 | help/chat/package list/completion 文字样式 | 核心 | 约 1 轮 | 未开始 |
| P3 | 包系统与推荐包集 | `eikonal` | 1–2 轮 | 未开始 |
| P4 | link 行为 P0–P4 | link + 核心 | 3–4 轮 | 未开始 |
| P5 | 目标 1B/1C、目标 3、image | 核心 / markdown / image | 4.5–6.5 轮 | 未开始 |
| P6 | latex / ebib / pdf 联动 | 各自仓库 | 1–2 轮 | 未开始 |
| P7 | 收尾与发布 | 全部 | 1 轮 | 未开始 |
| Eikon | `.eikon` 全量文档 | eikon + 核心 | 10–15 轮 | deferred，以后再做 |

当前五包剩余约 **13–20 轮**；从零算约 **22–32 轮**。
eikon 恢复时再加 **10–15 轮**（总计约 32–47 轮）。
均不含严格任意乱序 undo 的可选 3–5 轮。

## 3. 原目标 1/3/4 与新系统

| 项 | 当前状态 | 新归属 | 阶段 |
| --- | --- | --- | --- |
| 目标 1A 自动切 surface | 已提交，补 frame 审计 | `eikonal` 核心 | P0 完成 |
| 目标 1B 聊天命令迁移 | 未做 | `eikonal` 核心 | P5，link P1 前 |
| 目标 1C 删除旧过渡层 | 未做 | `eikonal` 核心 | P5，link P1 前 |
| 目标 3 Markdown 表格边界 | 主路径已完成 | `eikonal.markdown` | P5 |
| 目标 4 每窗 undo | 栈顶保护已完成 | `eikonal` 核心 | P0 完成 |
| rich-text 入核 | 已完成 | 核心系统 | P2.0 |
| 聊天 Markdown 渲染 | 核心自带解析 | `eikonal.markdown` | P2 收尾 |
| smex / M-x 增强 | 已迁移 | `eikonal.smex` | P2.4 |
| link 数据层 | 已迁移 | `eikonal.link` | P2.5 |
| link 行为 | 未做 | `eikonal.link` + 核心 | P4 |
| eikon / `.eikon` | **deferred** | 以后再做 | Eikon |

说明：

- **rich-text**：核心系统；document 内容样式已统一；help/chat/package list/completion
  的直接绘制收口在 P2 收口。
- **目标 1**：1A 已有；1B/1C 是 P5 的主要工作量，且先于 link P1。
- **目标 3**：`|` 转义、分隔行、空单元格、单元格内 `|`、跨行移动、列宽稳定、
  取消不产生空撤销；扩到 40+ 项。
- **目标 4**：每窗独立栈 + 栈顶保护；真实分窗回归已补。严格任意乱序撤销单独立项。
- **eikon**：暂缓，不是取消；设计保留在 [eikon-mode.md](eikon-mode.md)，
  以后单独恢复。当前核心 `.eik` 保持不变。

## 4. P2 收尾

- [ ] 删除 `code/builtin-packages/{math,image,markdown}/`。
- [ ] 把 `code/chat/markdown.lisp` 的解析/序列化迁入 `eikonal.markdown`。
- [ ] chat 只留纯文本回落与块→节点转换；markdown 包注册 provider。
- [ ] 把 math/image/markdown 的核心重复审计移走，`check-all.sh` 只留核心/集成。
- [ ] 更新 `run.lisp`、`check-structure`、`check-all.sh`、`make packages`。
- [ ] 五包 install/load/unload 与归档安装冒烟。
- [ ] 更新 README/status/package-split-plan。

## 5. 其他阶段入口

- **rich-text 收口**：help/chat/package list/completion 不再直接设内容 ink/text-style；
  没有第二套内容样式表。
- **P3**：内置归档只留主题；推荐包集；`latex → ebib` 依赖；卸载保护；
  `check-package-workspace` 覆盖五包。
- **P4**：link P0 打开/命中 → P1 编辑/跟随 → P2 Markdown/聊天 → P3/P4 导航/主题。
- **P5**：目标 1B/1C、目标 3、image P0/P1。
- **P6**：latex/ebib/pdf 联调，`.eik` 对象往返。
- **P7**：五仓测试/标签、四套门禁、归档发布。

## 6. 验证入口

- rich-text： [rich-text-core.md](rich-text-core.md) §6
- 包迁移/包系统： [package-migration.md](package-migration.md) §9
- smex： [smex-packaging.md](smex-packaging.md) §6
- 占位： [missing-object-placeholder.md](missing-object-placeholder.md) §7
- 每次迁移：新仓 `make test`；核心 `make check` / `make audit`。
- 最终：`make check` / `make audit` / `make workspace` / `make packages` 全绿，
  `code/builtin-packages/` 删除。

## 7. 下一轮

1. **P2 收尾**：删三包旧副本、迁聊天 Markdown、更新门禁/文档。
2. **rich-text 收口**：help/chat/package list/completion。
3. **P3**：包系统与推荐包集。
4. 再 **P4** link 行为，最后 P5/P6/P7。
5. eikon 等五包稳定后再评估是否恢复。
