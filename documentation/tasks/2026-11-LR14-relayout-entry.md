# LR14 · 可见性切换的单一重排入口

> 状态：completed（2026-11-30 开窗并完成）。
> 来源：LR2 遗留的布局三套权威——`sync-pane-widths` / `layout-after-change` /
> `place-windows` 的顺序在每个调用点各写一遍。

## 0. 目标

先收口**调用点**：新增 `relayout-frame`，按固定顺序“按当前窗口宽同步尺寸 →
布局 → 摆位 → 可选刷新内容”。`set-chat-visible` / `set-editor-visible` 不再自己
拼 `SYNC-PANE-WIDTHS + LAYOUT-AFTER-CHANGE`。

不重写三套内部实现；更深的合并需要真实窗口验收。

## 1. 改动

- `code/gui/clim-esa/windows-tree.lisp`：新增 `relayout-frame`；两个可见性函数改用它。

## 2. 出口判据

- `set-chat-visible` / `set-editor-visible` 里不再出现
  `SYNC-PANE-WIDTHS` + `LAYOUT-AFTER-CHANGE` 的组合。
- `eikonal.editor` 编译加载无错误/新警告。
- `EIKONAL_RUN=0 ./run.sh` 仍 `BUILD-OK`。

## 3. 结果

改了 `code/gui/clim-esa/windows-tree.lisp` + 文档。

跑过：

- 加载 `eikonal.editor`：无编译错误、无新 warning。
- `EIKONAL_RUN=0 ./run.sh`：见提交记录。

遗留：`resize-chat-column`、`dired-info-relayout`、`windows-events` 的 resize 路径
仍有自己的顺序（它们要省掉整帧刷新或走 debounce），未强行套 `relayout-frame`。
真正的三套权威合并仍留待真实窗口的下一个布局窗口。
