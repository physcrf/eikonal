# eikonal 文档索引

> 状态：current；最后核对：2026-12-30。当前有效的设计/使用文档；归档、历史、变更记录、
> 迁移说明与旧状态页不再保留，需要时查 git 提交历史。易变事实（API 数、检查数、导出
> 面、工具数）以源码、`eikonal-package.sexp`、`code/api/api-manifest.sexp` 与
> `make test` 的实际输出为准，本文不抄写数字。

## 我该读哪篇

| 你是 | 先读 | 再读 |
| :--- | :--- | :--- |
| 用户 / 想跑起来 | [`../README.md`](../README.md) | [trial.md](trial.md)、[runbook.md](runbook.md) |
| 想写模式或包 | [extending.md](extending.md) | [mode-system.md](mode-system.md)、[package-system.md](package-system.md)、[command-layer.md](command-layer.md)、[api-stability.md](api-stability.md)、[extension-protocol.md](extension-protocol.md) |
| 想查当前运行时包清单 / 包目录 | [package-index.md](package-index.md) | [package-system.md](package-system.md)、[extending.md](extending.md) |
| 想改工作台核心 | [architecture.md](architecture.md) | [document-model.md](document-model.md)、[document-contract.md](document-contract.md) |
| 想改错误处理 / restart / 吞错边界 | [error-policy.md](error-policy.md) | [error-surface.md](error-surface.md)、[command-layer.md](command-layer.md) |
| 想改自修改/自扩展边界 | [self-modification.md](self-modification.md) | [no-gates.md](no-gates.md)、[extending.md](extending.md) |
| 想改 document / 光标 / 交互 | [document-model.md](document-model.md) | [model-and-interaction.md](model-and-interaction.md)、[caret.md](caret.md)、[interaction-state.md](interaction-state.md)、[focus-model.md](focus-model.md) |
| 想改公式 / 表格 / 排版 | [math-mode.md](math-mode.md)、[typesetting.md](typesetting.md) | [tables.md](tables.md)、[eikon-mode.md](eikon-mode.md)、[rich-text.md](rich-text.md)、[hyperlink-system.md](hyperlink-system.md) |
| 想改链接 / 跟随协议 | [hyperlink-system.md](hyperlink-system.md) | [rich-text.md](rich-text.md)、[math-mode.md](math-mode.md) |
| 想改导言展示函数 / 展示槽 | [display-functions.md](display-functions.md) | — |
| 想改列表下方的详情宿主 / 选择协议 | [detail-pane.md](detail-pane.md) | [dired.md](dired.md)、[chat.md](chat.md) |
| 想改聊天 / agent | [chat.md](chat.md) | [help-system.md](help-system.md)、[debugging.md](debugging.md) |
| 想加跨会话记忆 / 检索 | [knowledge-memory.md](knowledge-memory.md) | [chat.md](chat.md)、[HA1](tasks/HA1-harness-ai-engineering.md) |
| 想改 GUI / 主题 / 图片 | [clim-foundation.md](clim-foundation.md)、[theme.md](theme.md) | [gui-packages.md](gui-packages.md)、[image.md](image.md)、[hidpi.md](hidpi.md) |
| 想调试 / 跑检查 | [debugging.md](debugging.md) | [no-gates.md](no-gates.md)、[runbook.md](runbook.md)、`Makefile` |
| 想查非日常的手动/内部 Make 目标 | [make-targets.md](make-targets.md) | [runbook.md](runbook.md)、`Makefile` |
| 想改自动保存 / 崩溃恢复 | [autosave.md](autosave.md) | [runbook.md](runbook.md) §5、[restart-recipe.md](restart-recipe.md) |
| 想改授权 / 自修改边界 | [permissions.md](permissions.md) | [self-modification.md](self-modification.md)、[no-gates.md](no-gates.md) |
| 想换 harness / 升级重启流程 | [restart-recipe.md](restart-recipe.md) | [runbook.md](runbook.md)、[self-modification.md](self-modification.md) |
| 想查 SBCL 扩展依赖边界（生成物） | [sbcl-boundaries.md](sbcl-boundaries.md) | 运行 `python3 dev/tools/sbcl-boundary-inventory.py --write` 重新生成 |
| 想查聊天工具面（生成物） | [generated/tool-surface.md](generated/tool-surface.md) | 运行 `make tool-surface` 重新生成，`make tool-surface-check` 检查 |
| 想查当前任务 / 设计工作记忆 | [tasks/README.md](tasks/README.md) | 任务页与 [tasks/bugs/README.md](tasks/bugs/README.md) |
| 想查远期方向（暂不执行） | [roadmap.md](roadmap.md) | [tasks/README.md](tasks/README.md) |

## 文档政策

- 这里只保留**当前有效**的设计/使用文档；归档包、发布日志与已结束任务的变更摘要不再
  入库，需要时读 git 提交历史。
- 当前任务的设计工作记忆在 `tasks/README.md`，bug 工作记忆在 `tasks/bugs/README.md`
  （一个 bug 一个 ledger）；任务完成后按规则删除任务页，历史查 git 提交历史。
- 明确暂不执行、未排期的远期方向记在 [roadmap.md](roadmap.md)，不建任务页；
  只有确定开工时才按 tasks 规则转任务。
- 生成物（[sbcl-boundaries.md](sbcl-boundaries.md)、
  [generated/tool-surface.md](generated/tool-surface.md)）不带“最后核对”，以表里的
  生成/检查命令为准；[knowledge-memory.md](knowledge-memory.md) 是
  `状态：方案记录`，不是 current 规范。
- 文档中的路径引用由 `make doc-refs` 检查；发现指向已删文件的旧路径时直接修正。
- 说过时事实时先查源码：系统图看各 `.asd` 与 [architecture.md](architecture.md)，API 面
  看 `code/api/api-manifest.sexp`，当前状态看仓库根 README 与 `make test` 输出。
