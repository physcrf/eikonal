# 剩余工作队列（拆包后）

> 状态：archive；归档于 2026-10-28（2026-10-29 合并 0.1.1 收尾的更新）。
> 归档原因：拆包后的任务队列已走完（含 0.1.1 收尾）；现行任务见 ../tasks/README.md。
> 本文不再随代码更新；当前状态见 [../status.md](../status.md)，现行规划见
> [../document-first-plan.md](2026-10-document-migration.md)，任务见
> [../tasks/README.md](../tasks/README.md)。
>
> 以下为归档原文。

> 最后更新：2026-10-28（0.1.1 收尾完成）
> 只做任务队列。能力见 [status.md](../status.md)，总览见
> [package-split-plan.md](package-split-plan.md)；子规划：
> [rich-text-core.md](rich-text-core.md)、[package-migration.md](package-migration.md)、
> [smex-packaging.md](smex-packaging.md)、[missing-object-placeholder.md](missing-object-placeholder.md)。

## 0. 当前事实

- 六个包仓库：`../eikonal.markdown/`、`../eikonal.math/`、`../eikonal.image/`、
  `../eikonal.link/`、`../eikonal.smex/`、`../eikonal.eikon/`。
  `../eikonal.rich-text/` 不再使用。
- 六个包都已迁移；`../eikonal.eikon/` 有真实格式/模式/命令与包测试。
- rich-text 已入核：`code/rich-text/`，由 `eikonal.editor` 依赖；不再是内置包。
- P2.4/P2.5 已落地：smex 抽包、link 数据层/API v5/`foreign-object` 占位。
- math/image/markdown 的旧源码已删除；聊天 Markdown 解析已迁入
  `eikonal.markdown`，chat 只留纯文本回落。
- 目标形态：rich-text 核心；markdown/math/image/link/smex/eikon 是可安装包；
  新文档写 `.eikon`，旧 `.eik` 只读 legacy。
- 0.1.0 之后的功能收尾已完成：核心包依赖锁文件第一版 + Markdown 表格结构编辑；
  验收记录见 [releases/0.1.1.md](../releases/0.1.1.md)。六个包清单仍标 `0.1.0`，
  是否打 `v0.1.1` 标签等最终确认。

## 1. 关键路径

```text
P0/P1/P2.0                      已完成
P2.4 smex / P2.5 link 数据      已完成
  P2.6 eikon（`.eikon` 模式/格式）      已完成
  -> rich-text 收口（help/chat/package list/completion）
  -> P3 包系统
  -> P4 link 行为
  -> P5 目标 1B/1C、目标 3、image
  -> P6 latex/ebib/pdf
  -> P7 发布
  -> 0.1.1 收尾（锁文件 + 表格结构）      已完成
```

硬依赖：

1. rich-text 收口与 P3 的最终门禁在 P4 前完成。
2. P4 的 link 行为依赖目标 1B（聊天只剩 surface）。
3. P2.6 的 eikon 依赖 link/math/image；P3 的推荐包集依赖六包清单与 API v5 稳定。

## 2. 阶段队列

| 阶段 | 内容 | 归属 | 估计 | 状态 |
| --- | --- | --- | --- | --- |
| P0 | 结算、门禁、基线、目标 4 | `eikonal` | 0.5–1 轮 | 已完成 |
| P1 | 五仓骨架、workspace helper、`make packages`、归档 | 五仓 + `eikonal/dev` | 1 轮 | 已完成 |
| P2.0 | rich-text 入核、document 内容样式 | 核心 | 3–4 轮 | 已完成 |
| P2.1–P2.3 | image/math/markdown 仓库迁移 | 三仓 | — | 已完成 |
| P2.4 | smex 抽包 + M-x 回落 | smex + 核心 | 1.5–2.5 轮 | 已完成 |
| P2.5 | link 数据层、API v5、占位 | link + 核心 | 1.5–2 轮 | 已完成 |
| P2.6 | eikon 包与 `.eikon` 全量文档 | eikon + 核心 | 10–15 轮 | 已完成 |
| 收口 | help/chat/package list/completion 文字样式 | 核心 | 约 1 轮 | 已完成 |
| P3 | 包系统与推荐包集 | `eikonal` | 1–2 轮 | 已完成 |
| P4 | link 行为 P0–P4 | link + 核心 | 3–4 轮 | 已完成 |
| P5 | 目标 1B/1C、目标 3、image | 核心 / markdown / image | 4.5–6.5 轮 | 已完成 |
| P6 | latex / ebib / pdf 联动 | 各自仓库 | 1–2 轮 | 已完成 |
| P7 | 收尾与发布 | 全部 | 1 轮 | 已完成 |
| 0.1.1 | 包锁文件 + Markdown 表格结构 | 核心 / markdown | 1 轮 | 已完成 |

0.1.0 的六包里程碑已收口；后续不再是“六包迁移”队列，而是 status 已知缺口里的
可选增强（锁文件恢复/同步、表格列宽/合并、surface 剩余命令等）。严格任意乱序
undo 仍单独立项，可选 3–5 轮。

## 3. 原目标 1/3/4 与新系统

| 项 | 当前状态 | 新归属 | 阶段 |
| --- | --- | --- | --- |
| 目标 1A 自动切 surface | 已提交，补 frame 审计 | `eikonal` 核心 | P0 完成 |
| 目标 1B 聊天命令迁移 | 已完成（surface 表/折叠/跟底） | `eikonal` 核心 | P5.1 |
| 目标 1C 删除旧过渡层 | 旧切换用户桥已删；旧自绘窗格仅占位 | `eikonal` 核心 | P5.1 |
| 目标 3 Markdown 表格边界 | 已完成（边界 48 项） | `eikonal.markdown` | P5 |
| 目标 3+ 表格结构编辑 | 已完成（插/删行列、对齐、117 项） | `eikonal.markdown` | 0.1.1 |
| 目标 4 每窗 undo | 栈顶保护已完成 | `eikonal` 核心 | P0 完成 |
| rich-text 入核 | 已完成 | 核心系统 | P2.0 |
| 聊天 Markdown 渲染 | 已迁入 markdown 包 | `eikonal.markdown` | 完成 |
| smex / M-x 增强 | 已迁移 | `eikonal.smex` | P2.4 |
| link 数据层 | 已迁移 | `eikonal.link` | P2.5 |
| link 行为 | 已完成（P0–P4） | `eikonal.link` + 核心 | P4 |
| eikon / `.eikon` | 已完成（v3/legacy/嵌入引用） | `eikonal.eikon` + 核心 | P2.6 |

说明：

- **rich-text**：核心系统；document 内容样式已统一；help/chat/package list/completion
  的直接绘制收口在 P2 收口。
- **目标 1**：1A 已有；1B/1C 已完成——主聊天转录取 document surface，旧切换桥删除。
- **目标 3**：`|` 转义、分隔行、空单元格、单元格内 `|`、跨行移动、列宽稳定、
  取消不产生空撤销（48 项）；0.1.1 追加表格结构编辑（插/删行列、对齐循环、
  单事务撤销、逐字保真，117 项）。
- **目标 4**：每窗独立栈 + 栈顶保护；真实分窗回归已补。严格任意乱序撤销单独立项。
- **eikon**：已完成 P2.6——`eikonal.eikon`、`eikon-mode`、`.eikon` v3、
  嵌入文档引用、`.eik` 只读 legacy。

## 4. P2 收尾（已完成）

- [x] 删除 `code/builtin-packages/{math,image,markdown}/`。
- [x] 把 `code/chat/markdown.lisp` 的解析/序列化迁入 `eikonal.markdown`。
- [x] chat 只留纯文本回落与块→节点转换；markdown 包提供解析/序列化。
- [x] 把 math/image/markdown 的核心重复审计移走，`check-all.sh` 只留核心/集成。
- [x] 更新 `run.lisp`、`check-structure`、`check-all.sh`、`make packages`。
- [x] 六包 install/load/unload 与归档安装冒烟。
- [x] 更新 README/status/package-split-plan。

## 5. 其他阶段入口

- **rich-text 收口**：已完成——`content-face-*` 统一 help/chat/包列表/补全/状态行；
  `check-rich-text-closure` 回归。
- **P3**：已完成——内置归档只留主题；推荐包集；递归 `:requires`；卸载保护；
  `check-package-workspace` 覆盖六包（由 `make packages` 调用）。
- **P4**：link P0 打开/命中 → P1 编辑/跟随 → P2 Markdown/聊天 → P3/P4 导航/主题。
- **P5**：已完成——1B/1C、目标 3（表格边界 48 项）、image P0/P1；表格结构编辑在
  0.1.1 追加（117 项）。
- **P6**：已完成——latex 默认 `.eikon`、pdf-image 引用对象、跨包审计。
- **P7**：已完成——六仓 `0.1.0`/标签、四套门禁、归档安装；见
  [releases/0.1.0.md](../releases/0.1.0.md)。
- **0.1.1 收尾**：已完成——核心包锁文件第一版、Markdown 表格结构编辑；四套门禁、
  归档构建与三条 `run.sh` 冒烟通过；见 [releases/0.1.1.md](../releases/0.1.1.md)。
  包版本/标签仍等最终确认。

## 6. 验证入口

- rich-text： [rich-text-core.md](rich-text-core.md) §6
- 包迁移/包系统： [package-migration.md](package-migration.md) §9
- smex： [smex-packaging.md](smex-packaging.md) §6
- 占位： [missing-object-placeholder.md](missing-object-placeholder.md) §7
- 每次迁移：新仓 `make test`；核心 `make check` / `make audit`。
- 最终：`make check` / `make audit` / `make workspace` / `make packages` 全绿，
  `code/builtin-packages/` 删除。
- 0.1.1：`make audit` 用前台跑，GUI 审计设 `EIKONAL_STATE_DIR` 指向仓内可写目录；
  归档用 `./dev/build-package-archive.sh`。

## 7. 下一轮

1. **发布确认**：0.1.1 文档/验收已就绪；确认是否把 markdown 清单/Makefile 升到
   `0.1.1` 并打 `v0.1.1`（核心无版本号，六个包其余不变）。
2. **锁文件第二版**（可选）：恢复/同步动作、与安装事务更强的一致性。
3. **表格结构边界**（可选）：列宽、合并单元格/跨行；不做也不算缺口。
4. 其他按 status 已知缺口排：surface 剩余命令、公式节点写路径、Info 阅读器等。
