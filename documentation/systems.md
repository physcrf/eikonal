# 系统图（自动生成）

> 由 `make systems` 从 `eikonal.project` 的 ASDF 投影生成，**不要手改**。
> `make index` 会跑 `--check`：新加/删系统或改依赖后不同步，这一页会红。
> 概念分层见 [architecture.md](architecture.md) §2；这里是逐系统的构建事实。

| 层 | 系统 | 目录 | 直接依赖（本仓） |
| :--- | :--- | :--- | :--- |
| 条件 | `eikonal.conditions` | `code/conditions/` | — |
| document | `eikonal.document` | `code/document/` | `eikonal.conditions` |
| 存储与编辑协议 | `eikonal.buffer` | `code/buffer/` | `eikonal.conditions`, `eikonal.document` |
| 存储与编辑协议 | `eikonal.buffer-storage` | `code/buffer/storage/` | `eikonal.buffer`, `eikonal.document`, `eikonal.focus`, `eikonal.mode` |
| 存储与编辑协议 | `eikonal.file-io` | `code/file-io/` | `eikonal.buffer`, `eikonal.conditions`, `eikonal.document`, `eikonal.mode`, `eikonal.page` |
| 存储与编辑协议 | `eikonal.mode` | `code/mode/` | `eikonal.buffer`, `eikonal.document` |
| 存储与编辑协议 | `eikonal.page` | `code/page/` | `eikonal.conditions`, `eikonal.document` |
| 编辑内核 | `eikonal.base` | `code/base/` | `eikonal.buffer`, `eikonal.buffer-storage`, `eikonal.conditions`, `eikonal.document`, `eikonal.file-io`, `eikonal.focus`, `eikonal.mode`, `eikonal.page` |
| GUI 工具箱 | `eikonal.editor.base` | `code/gui/clim-esa/base/` | `eikonal.appearance`, `eikonal.base`, `eikonal.conditions`, `eikonal.document`, `eikonal.fold`, `eikonal.mode`, `eikonal.presentation`, `eikonal.theme`, `eikonal.typesetting`, `eikonal.typesetting.clim` |
| 应用 | `eikonal.editor` | `code/gui/clim-esa/` | `eikonal.editor/chat`, `eikonal.editor/commands`, `eikonal.editor/editing`, `eikonal.editor/files`, `eikonal.editor/finish`, `eikonal.editor/help`, `eikonal.editor/packages`, `eikonal.editor/runtime`, `eikonal.editor/surface`, `eikonal.editor/windows`, `eikonal.smex` |
| 应用 | `eikonal.editor/chat` | `code/gui/clim-esa/` | `eikonal.base`, `eikonal.editor.base`, `eikonal.editor/surface`, `eikonal.editor/windows` |
| 应用 | `eikonal.editor/commands` | `code/gui/clim-esa/` | `eikonal.editor/files` |
| 应用 | `eikonal.editor/editing` | `code/gui/clim-esa/` | `eikonal.editor/surface` |
| 应用 | `eikonal.editor/files` | `code/gui/clim-esa/` | `eikonal.editor/chat` |
| 应用 | `eikonal.editor/finish` | `code/gui/clim-esa/` | `eikonal.editor/packages` |
| 应用 | `eikonal.editor/help` | `code/gui/clim-esa/` | `eikonal.editor/commands` |
| 应用 | `eikonal.editor/packages` | `code/gui/clim-esa/` | `eikonal.editor/runtime` |
| 应用 | `eikonal.editor/runtime` | `code/gui/clim-esa/` | `eikonal.editor/help` |
| 应用 | `eikonal.editor/surface` | `code/gui/clim-esa/` | `eikonal.buffer`, `eikonal.chat`, `eikonal.conditions`, `eikonal.document`, `eikonal.editor.base`, `eikonal.focus`, `eikonal.fold`, `eikonal.lisp-mode`, `eikonal.rich-text`, `eikonal.typesetting.clim` |
| 应用 | `eikonal.editor/windows` | `code/gui/clim-esa/` | `eikonal.editor/editing` |
| 应用 | `eikonal.smex` | `code/smex/` | `eikonal.document`, `eikonal.editor.base`, `eikonal.editor/commands`, `eikonal.focus`, `eikonal.rich-text`, `eikonal.theme`, `eikonal.typesetting.clim` |
| 排版绘制 | `eikonal.typesetting.clim` | `code/typesetting/clim/` | `eikonal.base`, `eikonal.conditions`, `eikonal.document`, `eikonal.theme`, `eikonal.typesetting` |
| 排版 | `eikonal.typesetting` | `code/typesetting/` | `eikonal.document` |
| 聊天 | `eikonal.chat` | `code/chat/` | `eikonal.base`, `eikonal.document`, `eikonal.fold` |
| 聊天 | `eikonal.chat.harness` | `code/chat/harness/` | `eikonal.base`, `eikonal.chat`, `eikonal.conditions`, `eikonal.editor.base`, `eikonal.file-io`, `eikonal.mode`, `eikonal.project` |
| 折叠 | `eikonal.fold` | `code/fold/` | — |
| 主题 | `eikonal.theme` | `code/theme/` | — |
| 内容样式 | `eikonal.rich-text` | `code/rich-text/` | `eikonal.base`, `eikonal.document`, `eikonal.editor.base` |
| presentation | `eikonal.presentation` | `code/presentation/` | `eikonal.document` |
| 宿主 Lisp 模式 | `eikonal.lisp-mode` | `code/lisp-mode/` | `eikonal.base`, `eikonal.document`, `eikonal.theme` |
| 包系统 | `eikonal.package` | `code/package/` | `eikonal.base` |
| 公共 API | `eikonal.api` | `code/api/` | `eikonal.base`, `eikonal.document`, `eikonal.package`, `eikonal.theme` |
| 公共 API | `eikonal.editor.api` | `code/api/editor/` | `eikonal.base`, `eikonal.chat`, `eikonal.document`, `eikonal.editor`, `eikonal.editor.base`, `eikonal.editor/surface`, `eikonal.package`, `eikonal.page`, `eikonal.theme`, `eikonal.typesetting` |
| 工具 | `eikonal.project` | `code/project/` | `eikonal.conditions` |
| 其他 | `eikonal.appearance` | `code/appearance/` | `eikonal.conditions` |
| 其他 | `eikonal.eikon` | `code/eikon/` | `eikonal.api`, `eikonal.document`, `eikonal.editor.api` |
| 其他 | `eikonal.eikon.book` | `code/eikon/` | `eikonal.eikon`, `eikonal.eikon.generic` |
| 其他 | `eikonal.eikon.generic` | `code/eikon/` | `eikonal.eikon` |
| 其他 | `eikonal.export` | `code/export/` | `eikonal.base`, `eikonal.document`, `eikonal.theme`, `eikonal.typesetting`, `eikonal.typesetting.clim` |
| 其他 | `eikonal.export/latex` | `code/export/` | `eikonal.document`, `eikonal.eikon`, `eikonal.export`, `eikonal.image`, `eikonal.math` |
| 其他 | `eikonal.focus` | `code/focus/` | — |
| 其他 | `eikonal.image` | `code/eikon/` | `eikonal.api`, `eikonal.editor.api`, `eikonal.eikon`, `eikonal.page`, `eikonal.sketch`, `eikonal.typesetting` |
| 其他 | `eikonal.math` | `code/math/` | `eikonal.api`, `eikonal.document`, `eikonal.editor.api`, `eikonal.eikon`, `eikonal.focus`, `eikonal.presentation` |
| 其他 | `eikonal.math.base` | `code/math/base/` | `eikonal.math` |
| 其他 | `eikonal.math.physics` | `code/math/physics/` | `eikonal.math.base`, `eikonal.page` |
| 其他 | `eikonal.math/typesetting-tests` | `code/math/` | `eikonal.math` |
| 其他 | `eikonal.sketch` | `code/eikon/` | `eikonal.eikon` |

## 不在这张表里的

- **渲染层**：`eikonal.clim` / `eikonal.sdl2` 在隔壁 `../eikonal.clim/`，本仓只依赖。
- **聊天后端**：`eikonal.harness` 在隔壁 `../eikonal.harness/`，`eikonal.chat.harness` 是同进程桥。
- **四个可安装包**：`eikonal.markdown` / `pdf` / `ebib` / `latex`（eikon、math、image、sketch 已在 core 仓内），见 [package-index.md](package-index.md)。
- **收编部件**：`text-editing/`、`utilities/print-items/` 各有自己的 `.asd`，按 vendored 依赖处理。
- **测试系统**：`eikonal.test`、`eikonal.checks`、`eikonal.*/tests` 只服务 `make test`，不参与运行时分层。

## 怎么改

1. 改 `.asd` 的 `:depends-on`（不要靠传递依赖；`packages.lisp` 里 `:import-from` 的每个系统都要写全）。
2. `make systems` 重生成这一页。
3. 移动目录时改 `code/project/model.lisp` 的 `+PROJECT-LAYERS+`；这一页与 `project-index.sexp` 由同一投影生成，`make index` 会核对。
4. `make index` 确认没有漂移；`make test` 确认加载顺序仍然成立。
