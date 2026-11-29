# LR13 · 聊天列宽只留 frame 槽

> 状态：completed（2026-11-30 开窗并完成）。
> 来源：LR2 遗留的真相副本——`*chat-column-width*` 与
> `frame-chat-column-width` 互为副本，读的地方（退出写 config）只看全局。

## 0. 目标

frame 槽是唯一真相；退出时从当前 frame 读宽度写进位置行，不再维护全局副本。

## 1. 改动

- `code/gui/clim-esa/gui.lisp`：删 `*chat-column-width*` defvar。
- `code/gui/clim-esa/gui-commands.lisp`：启动只设 frame 槽。
- `code/gui/clim-esa/windows-layout.lisp`：resize 只设 frame 槽。
- `code/gui/clim-esa/window-position.lisp`：`write-window-position` 收
  `chat-column-width` 参数；`save-window-position` 从
  `eikonal.clim:*application-frame*` 读 frame 槽，frame 不在时只写位置不写宽度。

## 2. 出口判据

- 全仓不再有 `*chat-column-width*`（只保留 `frame-chat-column-width*` 函数）。
- 加载 `eikonal.editor` 无错；`EIKONAL_RUN=0 ./run.sh` 仍 `BUILD-OK`。

## 3. 结果

改了上述四个文件 + 文档。

跑过：

- `grep` 确认全局名消失；`write-window-position` 只有新的两参调用。
- 加载 `eikonal.editor`：无编译错误。
- `EIKONAL_RUN=0 ./run.sh`：见提交记录。

遗留：退出时若 `*application-frame*` 已不在（极端 teardown 顺序），位置仍写、
`:chat-width` 会省略；下次启动沿用默认/上次值。真实退出路径未演练。
