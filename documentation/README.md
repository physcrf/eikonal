# eikonal 文档索引

> 状态：current。2026-12-14 从清理前的版本恢复了当前有效的设计/使用文档；
> 归档、历史、变更记录、迁移说明与旧状态页不再保留，需要时查 git 提交历史。
> 易变事实（API 数、检查数、导出面、工具数）以源码、`eikonal-package.sexp`、
> `code/api/api-manifest.sexp` 与 `make test` 的实际输出为准，本文不抄写数字。

## 定位

eikonal 是一个用 Common Lisp 写的类 Emacs 编辑器：document 是连续的 Lisp 节点序列
（文本、富文本、图片、公式、链接、块），GUI 是 document 的投影；`.md` 与 `.eikon`
共用同一套 document 模型。运行方式与当前状态见仓库根 [`../README.md`](../README.md)。

## 我该读哪篇

| 你是 | 先读 | 再读 |
| :--- | :--- | :--- |
| 用户 / 想跑起来 | [`../README.md`](../README.md) | [trial.md](trial.md)、[runbook.md](runbook.md) |
| 想写模式或包 | [extending.md](extending.md) | [mode-system.md](mode-system.md)、[package-system.md](package-system.md)、[command-layer.md](command-layer.md) |
| 想改工作台核心 | [architecture.md](architecture.md) | [document-model.md](document-model.md)、[document-contract.md](document-contract.md) |
| 想改 document / 光标 / 交互 | [document-model.md](document-model.md) | [model-and-interaction.md](model-and-interaction.md)、[caret.md](caret.md)、[interaction-state.md](interaction-state.md)、[focus-model.md](focus-model.md) |
| 想改公式 / 表格 / 排版 | [math-mode.md](math-mode.md)、[typesetting.md](typesetting.md) | [tables.md](tables.md)、[eikon-mode.md](eikon-mode.md)、[rich-text.md](rich-text.md) |
| 想改聊天 / agent | [chat.md](chat.md) | [help-system.md](help-system.md)、[debugging.md](debugging.md) |
| 想改 GUI / 主题 / 图片 | [clim-foundation.md](clim-foundation.md)、[theme.md](theme.md) | [gui-packages.md](gui-packages.md)、[image.md](image.md)、[hidpi.md](hidpi.md) |
| 想调试 / 跑检查 | [debugging.md](debugging.md) | [no-gates.md](no-gates.md)、[runbook.md](runbook.md)、`Makefile` |

## 文档政策

- 这里只保留**当前有效**的设计/使用文档；历史计划、归档包、发布日志、任务台账与
  变更摘要不再入库，需要时读 git 提交历史。
- bug 工作记忆（本地、不入库）在 `tasks/bugs/README.md`。
- 文档中的路径引用由 `make doc-refs` 检查；发现指向已删文件的旧路径时直接修正，
  不要让它继续漂。
- 说过时事实时先查源码：系统图看各 `.asd` 与 [architecture.md](architecture.md)，
  API 面看 `code/api/api-manifest.sexp`，当前状态看仓库根 README 与 `make test` 输出。
