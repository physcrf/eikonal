# LR18 · 合并布局宽度权威：一个 frame-layout 模型

> 状态：completed（2026-11-30 开窗并完成）。
> 来源：LR14/LR16 只统一了调用顺序；`sync-pane-widths` 与 `place-windows` 仍各自
> 调 `window-column-widths`，同一帧要算两遍，且两次调用之间 flag 变化时可能不一致。

## 0. 目标

把“宽度/可见性/help-full”收进一个纯数据模型 `frame-layout`：
`compute-frame-layout` 算一次；`sync-pane-widths` 与 `place-windows` 接受它并消费。
阶段仍是两个函数（一个设 CLIM space requirement，一个摆 sheet），但宽度只有一份。

## 1. 改动

- `code/gui/clim-esa/frame-layout.lisp`：`frame-layout` struct +
  `compute-frame-layout`（无 CLIM 副作用，只读 frame flag 与
  `window-column-widths`）。
- `code/gui/clim-esa/eikonal.editor.asd`：组件排在 `gui-events` 之后。
- `code/gui/clim-esa/windows-layout.lisp`：
  `sync-pane-widths (frame width &optional layout)`、
  `place-windows (frame &optional layout)`；有 layout 就不重算。
- `code/gui/clim-esa/windows-tree.lisp`：
  `layout-after-change` 收 `:layout` 并传给 `place-windows`；
  `relayout-frame` 算一次 layout，同时传给 sync 与 layout-after-change。

## 2. 出口判据

- `relayout-frame` 只调一次 `compute-frame-layout`；sync/place 在收到 layout 时不再
  调 `window-column-widths`。
- 没有 layout 的旧调用点仍按原路径自己算，行为不变。
- `eikonal.editor` 编译加载无错；`EIKONAL_RUN=0 ./run.sh` 仍 `BUILD-OK`。

## 3. 结果

改了上述四个文件 + 文档。

跑过：

- 加载 `eikonal.editor`：无编译错误。
- `SDL_VIDEODRIVER=offscreen` 建一个 offscreen eikonal frame，对四种状态比较
  `compute-frame-layout` 与直接调 `window-column-widths`：
  - 默认（chat 可见/editor 隐藏）：model 1120/0/0，direct 1120/0/0
  - editor 可见：392/6/722，direct 392/6/722
  - chat 隐藏：0/0/1120，direct 0/0/1120
  - editor 隐藏：1120/0/0，direct 1120/0/0
- `EIKONAL_RUN=0 ./run.sh`：见提交记录。

遗留：offscreen 只验证了模型/宽度一致，没有真实窗口的像素与拖动验收。
`sync-pane-widths` / `place-windows` 仍是两个阶段函数，没有删；它们的旧调用点
（无 layout）仍会自己算，属于兼容路径。真正的单函数 apply 需要真实窗口验收后再做。
