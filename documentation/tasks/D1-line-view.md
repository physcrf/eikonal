# D1 line view 去留（决策，P-1）

> 决策号：D1；依赖：无；最晚在 W4（T5b）前完成；估计：0.5 轮。
> 决策会改 T5b/T7/T8 的范围与估计，必须先落纸，不能边写边定。

## 问题

现行 line view 是 `C-c C-r` / `Esc` 的逃生口，用 `fundamental-view` 的
`display-lines` 绘制，并带一套可直接写 Cluffer 的命令表（缩进、大小写、transpose、
删表等）。T6 要求逃生口仍可用，T7 要求“命令层无 Cluffer 直写”，T8 又要删
`fundamental-view`。三者不能同时按现状成立。

## 选项

### A. 只读源码视图（推荐）

- line view 只显示当前 document 的源码/序列化结果，不允许编辑；`C-c C-r` 变成
  “看源码”而不是“换一套编辑器”。
- T5b 用一个 **read-only document session** 或最小只读 text pane 提供源码视图；
  不再依赖 `fundamental-view` 的编辑命令表。
- T7 可以删掉 line-view 命令表（delete/transform/indent），“命令层无直写”成立。
- T8 删 `fundamental-view` 与 `fundamental-syntax` 不再留逃生口负担。
- 代价：用户不能在 line view 里改内容；需要回到 surface。

### B. 保留可编辑 line view

- line view 仍是可编辑逃生口，但所有命令必须走 `session-edit`；需要给 buffer 后端
  补按 `(line, column)` 的 range 操作。
- T7 多 2 轮左右；T8 不能删 `fundamental-view` 的编辑命令表，只能删显示/重排部分。
- 风险：两套编辑面继续存在，和“Document 是编辑面”的目标冲突。

## 当前代码证据

- line view 的编辑表：`code/gui/clim-esa/base/delete-table.lisp`、
  `transform-table.lisp`、`code/base/mode.lisp` 的 `mode-indent-line`。
- 旧聊天转录另有直写（`chat-commands.lisp`），随 T8 删除。
- `fundamental-view` 约 2000 行（`code/gui/clim-esa/view/fundamental/view.lisp`）。

## 决策

- [x] A（只读源码视图）
- [ ] B
- [ ] 其他：______

决策人/日期：用户确认 / 2026-10-29

**决策：A。** line view 改为只读源码视图；T5b 提供只读视图，T7 删除 line-view
命令表，T8 删除 `fundamental-view`/`fundamental-syntax`。T7 按 2–3 轮、T8 按 2–3
轮执行；B 的 4–5 轮路径不启用。

## 决策后的动作

选 A：

1. T5b 增加“只读源码视图”实现与 `C-c C-r` 语义，T5b 估计 2–3 轮。
2. T7 删除 line-view 命令表，估计 2–3 轮。
3. T8 可删 `fundamental-view`/`fundamental-syntax`，估计 2–3 轮。

选 B：

1. T5b 保留 line view 编辑语义，补 range 操作。
2. T7 估计 4–5 轮。
3. T8 保留 fundamental-view 的编辑命令表，只删显示/重排；删除清单要改写。

## 验收

- 决策写进本文件并同步 `documentation/tasks/README.md` §2/§6。
- T5b/T7/T8 的“依赖/估计/删除清单”按决策更新。
- 不允许在 T7 开工时仍没有决策。
