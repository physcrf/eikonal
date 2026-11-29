# LR16 · 其余重排调用点收进 relayout-frame

> 状态：completed（2026-11-30 开窗并完成）。
> 来源：LR14 只收了可见性切换；`resize-chat-column` 与 `dired-info-relayout`
> 仍各自拼 `SYNC-PANE-WIDTHS + LAYOUT-FRAME + PLACE-WINDOWS`。

## 0. 目标

这两个调用点也走 `relayout-frame :refresh-panes nil`，顺序由入口统一；它们各自的
额外刷新（底栏/聊天状态/强制重画）保留在入口之后。`windows-events` 的 resize 仍
保持“只 sync + place”的便宜路径（要避开整帧 refresh），不强行套。

## 1. 改动

- `code/gui/clim-esa/windows-layout.lisp`：`resize-chat-column` 用 `relayout-frame`。
- `code/gui/clim-esa/dired-info.lisp`：`dired-info-relayout` 用 `relayout-frame`。

## 2. 出口判据

- 两处不再出现 `SYNC-PANE-WIDTHS` + `LAYOUT-FRAME-WITH-CURRENT-SIZE` +
  `PLACE-WINDOWS` 的三连。
- `eikonal.editor` 编译加载无错；`EIKONAL_RUN=0 ./run.sh` 仍 `BUILD-OK`。

## 3. 结果

改了上述两个文件 + 文档。

跑过：

- 加载 `eikonal.editor`：无编译错误。
- `EIKONAL_RUN=0 ./run.sh`：见提交记录。

遗留：`windows-events` 的 resize 仍走 sync+place（故意省整帧），未套
`relayout-frame`；三套内部实现仍未合并。
