# 剩余工作队列（拆包后）

> 最后更新：2026-10-27
> 本文件只做**任务队列**。能力与缺口以 [status.md](status.md) 为准；
> 拆包设计、边界、验收与风险见 [package-split-plan.md](package-split-plan.md)。

## 0. 当前事实

- 五个新仓库已建，但仍是空仓（只有 `.git`）：
  `../eikonal.rich-text/`、`../eikonal.markdown/`、`../eikonal.math/`、
  `../eikonal.image/`、`../eikonal.link/`。
- 四个内置包源码仍在 `eikonal/code/builtin-packages/`；link 仍散在核心。
- 核心最近基线是 79 个审计；当前工作树有未提交的 chat/composer 改动，
  不能直接当干净基线。
- 规划文档已随 docs 提交；后续改动按普通文档处理。

所以现在是“目标形态 + 空仓库”，不是已完成迁移。

## 1. 关键路径

```text
P0 结算工作树/基线
  ├─→ 目标 4 收尾
  └─→ P1 基础设施
        ├─→ P2 rich-text → image → math → markdown
        │     ├─→ P2.4 后 P5.2（Markdown 表格边界）
        │     └─→ P2.2 后 P5.3（image P0/P1）
        └─→ P2.5 link 数据层 / API v5
              ├─→ P3 包系统与推荐包集
              ├─→ P4.P0/P2
              └─→ P5.1 目标 1 → P4.P1
```

两条硬依赖：

1. **目标 1B（聊天只剩 surface）必须先于 link P1**，否则要维护两套链接命中。
2. **P2.5 的 API v5 必须先于 P3/P4**，否则 link 符号和包清单会反复改。

## 2. 阶段队列

| 阶段 | 内容 | 归属 | 估计 | 状态 |
| --- | --- | --- | --- | --- |
| P0 | 结算工作树、门禁、基线、目标 4 | `eikonal` | 0.5–1 轮 | 未开始 |
| P1 | 五仓骨架、workspace helper、`make packages`、归档 | 五仓 + `eikonal/dev` | 1 轮 | 未开始 |
| P2 | 四包迁移 | 四个新仓 | 3–5 轮 | 未开始 |
| P2.5 | link 数据层、API v5、缺包占位 | link + 核心 | 1.5–2 轮 | 未开始 |
| P3 | 包系统与推荐包集 | `eikonal` | 1–2 轮 | 未开始 |
| P4 | link 行为 P0–P4 | link + 核心钩子 | 3–4 轮 | 未开始 |
| P5 | 目标 1、3 + image | 核心 / markdown / image | 4.5–6.5 轮 | 未开始 |
| P6 | latex / ebib / pdf 联动 | 各自仓库 | 1–2 轮 | 未开始 |
| P7 | 收尾与发布 | 全部 | 1 轮 | 未开始 |

粗估 **17–25 轮**，不含严格任意乱序 undo 的可选 3–5 轮。

## 3. 原目标 1/3/4

| 项 | 当前状态 | 新归属 | 阶段 |
| --- | --- | --- | --- |
| 目标 1A 自动切 surface | 改动未提交 | `eikonal` 核心 | P0 |
| 目标 1B 聊天命令迁移 | 未做 | `eikonal` 核心 | P5.1，link P1 前 |
| 目标 1C 删除旧过渡层 | 未做 | `eikonal` 核心 | P5.1，link P1 前 |
| 目标 3 Markdown 表格边界 | 主路径已完成 | `eikonal.markdown` | P2.4 后 P5.2 |
| 目标 4 每窗 undo | 栈顶保护已完成 | `eikonal` 核心 | P0 |

说明：

- **目标 1**：surface 桥、`chat-surface-table`、Tab 折叠、`C-c C-f` 跟底已有；
  1A 收尾，1B/1C 是主要工作量。1B 含选区/复制、折叠摘要、搜索、焦点、点击、
  跟底、状态行；1C 删除旧窗格、旧命令表和“切回旧窗格”分支。
- **目标 3**：`\|` 转义、分隔行、空单元格、单元格内 `|`、跨行移动、列宽稳定、
  取消不产生空撤销；扩到 40+ 项。
- **目标 4**：当前语义是“每窗独立栈 + 栈顶保护”；补真实分窗回归并写清文档。
  严格任意乱序撤销单独立项，不混进拆包。

## 4. P0 立刻要做

当前 `git status` 至少混着：

- `code/gui/clim-esa/chat/chat.lisp`：自动切 surface 小段 + composer 圆角大段；
- `code/gui/clim-esa/chat/chat-transcript-caret.lisp`：自动切 surface 钩子；
- 规划文档的整理改动。

动作：

- [ ] 自动切 surface 与 composer 圆角拆成两个 commit；composer 无审计则单独分支/stash。
- [ ] 文档改动单独提交。
- [ ] 重跑 `make check` / `make audit` / `make workspace`，修到全绿。
- [ ] 打 `pre-package-split` 标签，记录内置包与 link 核心文件的 HEAD。
- [ ] 目标 4 补分窗回归、文档收尾。

**P0 不完成，不做任何 `git mv`。**

## 5. P1 验收

- [ ] 五仓：README、LICENSE、`.gitignore`、`Makefile`、清单、`.asd`、
      `tests/run-tests.lisp`。
- [ ] `eikonal/dev/package-workspace.lisp`：发现同级 checkout，绑定包目录/归档。
- [ ] `make packages`：逐仓测试，仓库缺席明确 skip。
- [ ] `dev/build-package-archive.sh`：`dist/<name>-<version>/` → 归档 +
      `archive-contents.sexp`，临时目录 install/load/unload 冒烟。
- [ ] `extending.md` / `README.md` 写清 `EIKONAL_PACKAGE_PATH` 和
      `EIKONAL_PACKAGE_ARCHIVE_PATH`。

## 6. 验证入口

详细矩阵见 [package-split-plan.md](package-split-plan.md) §7。

- 每次迁移：新仓 `make test`；核心 `make check` / `make audit`。
- 包生命周期：`check-package-workspace` 覆盖 install/load/unload 与 `latex → ebib`。
- 占位保真：缺 link/image/math 时打开 `.eik`，保存后对象形式字节级相等。
- 最终：`make check` / `make audit` / `make workspace` / `make packages` 全绿，
  `code/builtin-packages/` 删除。

## 7. 下一轮

1. 做 **P0**：拆 commit、跑门禁、打基线、目标 4 收尾。
2. 做 **P1**：五仓骨架 + `make packages` + 归档脚本。
3. 从 **rich-text** 开始 P2，每迁一个包跑新仓测试 + 核心门禁。
