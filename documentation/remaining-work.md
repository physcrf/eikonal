# 剩余工作队列（拆包后）

> 最后更新：2026-10-27
> 本文件只做**任务队列**。能力与缺口以 [status.md](status.md) 为准；
> 总览见 [package-split-plan.md](package-split-plan.md)；
> 子规划： [rich-text-core.md](rich-text-core.md)、[package-migration.md](package-migration.md)、
> [smex-packaging.md](smex-packaging.md)、[missing-object-placeholder.md](missing-object-placeholder.md)、
> [eikon-mode.md](eikon-mode.md)。

## 0. 当前事实

- 六个目标仓库已建，仍是空仓：
  `../eikonal.markdown/`、`../eikonal.math/`、`../eikonal.image/`、
  `../eikonal.link/`、`../eikonal.smex/`、`../eikonal.eikon/`。
  `../eikonal.rich-text/` 不再使用，后续归档/删除。
- 四个内置包源码仍在 `eikonal/code/builtin-packages/`；link 仍散在核心；
  smex 仍在 `code/gui/clim-esa/smex.lisp`；eikon 的 tree backend/模式仍在
  `code/base/eik-document.lisp`；聊天 Markdown 解析仍在 `code/chat/markdown.lisp`。
- 目标形态：rich-text 收编为核心系统，所有带属性的文本走同一套 rich-text；
  markdown/math/image/link/smex/eikon 才是可安装包。
- 核心最近基线是 79 个审计；chat/composer 已提交，当前工作树只剩本轮规划文档改动。
- 规划文档主干已提交；本轮“rich-text 入核”设计改动未提交。

## 1. 关键路径

```text
P0 结算工作树/基线
  ├─→ 目标 4 收尾
  └─→ P1 基础设施
        ├─→ P2.0 rich-text 入核
        │     ├─→ image → math → markdown
        │     │      ├─→ P2.3 后 P5.2（Markdown 表格边界）
        │     │      └─→ P2.1 后 P5.3（image P0/P1）
        │     └─→ P2.4 smex（M-x 回落/provider）
        └─→ P2.5 link 数据层 / API v5
              ├─→ P2.6 eikon 包
              ├─→ P3 包系统与推荐包集
              ├─→ P4.P0/P2
              └─→ P5.1 目标 1 → P4.P1
```

硬依赖：

1. rich-text 必须先入核，markdown 才能作为包依赖它。
2. 目标 1B（聊天只剩 surface）必须先于 link P1。
3. P2.5 的 API v5 必须先于 P3/P4。

## 2. 阶段队列

| 阶段 | 内容 | 归属 | 估计 | 状态 |
| --- | --- | --- | --- | --- |
| P0 | 结算工作树、门禁、基线、目标 4 | `eikonal` | 0.5–1 轮 | 未开始 |
| P1 | 六仓骨架、workspace helper、`make packages`、归档 | 六仓 + `eikonal/dev` | 1 轮 | 未开始 |
| P2 | rich-text 入核 + image/math/markdown/smex 迁移 | 核心 + 四个新仓 | 8.5–12.5 轮 | 未开始 |
| P2.5 | link 数据层、API v5、缺包占位 | link + 核心 | 1.5–2 轮 | 未开始 |
| P2.6 | eikon 包与 `.eikon` 全量文档 | eikon + 核心 | 10–15 轮 | 未开始 |
| P3 | 包系统与推荐包集 | `eikonal` | 1–2 轮 | 未开始 |
| P4 | link 行为 P0–P4 | link + 核心钩子 | 3–4 轮 | 未开始 |
| P5 | 目标 1、3 + image | 核心 / markdown / image | 4.5–6.5 轮 | 未开始 |
| P6 | latex / ebib / pdf 联动 | 各自仓库 | 1–2 轮 | 未开始 |
| P7 | 收尾与发布 | 全部 | 1 轮 | 未开始 |

粗估 **32–47 轮**，不含严格任意乱序 undo 的可选 3–5 轮。

## 3. 原目标 1/3/4 与新系统

| 项 | 当前状态 | 新归属 | 阶段 |
| --- | --- | --- | --- |
| 目标 1A 自动切 surface | 已提交，补 frame 审计 | `eikonal` 核心 | P0 |
| 目标 1B 聊天命令迁移 | 未做 | `eikonal` 核心 | P5.1，link P1 前 |
| 目标 1C 删除旧过渡层 | 未做 | `eikonal` 核心 | P5.1，link P1 前 |
| 目标 3 Markdown 表格边界 | 主路径已完成 | `eikonal.markdown` | P2.3 后 P5.2 |
| 目标 4 每窗 undo | 栈顶保护已完成 | `eikonal` 核心 | P0 |
| rich-text 入核 | 仍是内置包 | 核心系统 | P2.0 |
| 聊天 Markdown 渲染 | 核心自带解析 | `eikonal.markdown` | P2.3 |
| smex / M-x 增强 | 核心 UI | `eikonal.smex` + 核心回落 | P2.4 |
| link 数据层 | 散在核心 | `eikonal.link` + 核心兼容 | P2.5 |
| eikon 模式 | 核心 `eik-mode`/文件分派 | `eikonal.eikon` | P2.6 |

说明：

- **rich-text**：不再是包；由 editor 依赖加载，M-x/帮助/聊天/Markdown/包列表/补全
  都走同一套 rich-text 样式；删除清单与包生命周期。
- **目标 1**：surface 桥、`chat-surface-table`、Tab 折叠、`C-c C-f` 跟底已有；
  1A 收尾，1B/1C 是主要工作量。
- **目标 3**：`\|` 转义、分隔行、空单元格、单元格内 `|`、跨行移动、列宽稳定、
  取消不产生空撤销；扩到 40+ 项。
- **目标 4**：当前语义是“每窗独立栈 + 栈顶保护”；补真实分窗回归并写清文档。
  严格任意乱序撤销单独立项，不混进拆包。

## 4. P0 立刻要做

当前 `git status` 只剩本轮规划文档的重新设计改动；chat 的自动切 surface 与
composer 圆角已分别提交（`eefe396`、`83d80b7`）。

动作：

- [ ] 提交本轮规划文档（总览 + 五个子规划 + `remaining-work`）。
- [ ] 重跑 `make check` / `make audit` / `make workspace`，修到全绿。
- [ ] 打 `pre-package-split` 标签，记录核心与包相关文件的 HEAD。
- [ ] 目标 4 补分窗回归、文档收尾。

**P0 不完成，不做任何 `git mv`。**

## 5. P1 验收

- [ ] 六仓：README、LICENSE、`.gitignore`、`Makefile`、清单、`.asd`、
      `tests/run-tests.lisp`。
- [ ] `eikonal/dev/package-workspace.lisp`：发现同级 checkout，绑定包目录/归档。
- [ ] `make packages`：逐仓测试，仓库缺席明确 skip。
- [ ] `dev/build-package-archive.sh`：`dist/<name>-<version>/` → 归档 +
      `archive-contents.sexp`，临时目录 install/load/unload 冒烟。
- [ ] `extending.md` / `README.md` 写清 `EIKONAL_PACKAGE_PATH` 和
      `EIKONAL_PACKAGE_ARCHIVE_PATH`。

## 6. 验证入口

- rich-text： [rich-text-core.md](rich-text-core.md) §6
- 包迁移/包系统： [package-migration.md](package-migration.md) §9
- smex： [smex-packaging.md](smex-packaging.md) §6
- 占位： [missing-object-placeholder.md](missing-object-placeholder.md) §7
- eikon： [eikon-mode.md](eikon-mode.md) §8

- 每次迁移：新仓 `make test`；核心 `make check` / `make audit`。
- 包生命周期：六包 install/load/unload；`eikon → link/math/image`、`latex → ebib`；
  卸载被依赖包时拒绝。
- 占位保真：缺 link/image/math 时打开 `.eik`/`.eikon`，保存后对象形式字节级相等。
- 聊天渲染：不装 markdown 时纯文本；装 markdown 时样式恢复，统一由 rich-text 画。
- rich-text：editor 必带；M-x（smex）/帮助/聊天/Markdown/eikon 只有一套样式管线。
- 最终：`make check` / `make audit` / `make workspace` / `make packages` 全绿，
  `code/builtin-packages/` 删除。

## 7. 下一轮

1. 做 **P0**：提交文档、跑门禁、打基线、目标 4 收尾。
2. 做 **P1**：六仓骨架 + `make packages` + 归档脚本。
3. 从 **P2.0 rich-text 入核** 开始，再迁 image → math → markdown → smex，
   然后 P2.5 link、P2.6 eikon。
