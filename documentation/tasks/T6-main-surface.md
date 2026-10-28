# T6 主编辑区默认 document surface（P4）

> 任务号：T6；阶段：P4；依赖：T5；估计：2–3 轮；波次：W4（与 T9 并行）。
> 设计来源：[document-first-plan.md](../document-first-plan.md) §4 P4。
> 目标：主编辑区默认显示 document surface，line view 退为逃生口；交互与性能不回退。

## 目标

1. 主编辑区（以及分窗）默认走 document surface；txt / md / eikon 三种 mode 都是。
2. 光标、选区、滚动（含像素滚动）、分窗、IME、isearch、kill-ring、补全接 surface。
3. line view 保留为 `C-c C-r` 逃生口，至少保留一个发布周期。
4. 键入/滚动不慢于 T1 基线。

## 前置条件

- T5 已合入：document surface 用 typeset 绘制与命中，聊天/窗口/帮助已统一。
- 读过规划 §4 P4 与 [status.md](../status.md) 里 IME/分窗的现状。

## 你拥有的文件（独占，可改）

- `code/gui/clim-esa/main-surface.lisp`
- `code/gui/clim-esa/gui.lisp`
- `code/gui/clim-esa/windows.lisp`
- `code/gui/clim-esa/base/text-pane.lisp`
- `code/gui/clim-esa/base/eikonal.clim.view.lisp`（只做 surface 需要的协议适配）
- `code/gui/clim-esa/view/fundamental/`（只做逃生口需要的兼容；删除留给 T8）
- `dev/audits/check-main-surface.lisp`、`check-ime.lisp`、`check-isearch.lisp`、
  `check-window-switch.lisp`（扩展/改走新路径）

## 只读（不要改）

- `code/typesetting/`、`code/base/document-session.lisp`（T7）、`code/base/undo.lisp`
- `documentation/`（集成者）

## 步骤

### 1. 默认视图

- `make-mode-view` / `make-view-for-buffer` 对有 document 能力的 mode 返回
  document surface；text-mode / markdown-mode / eikon-mode 全部如此。
- `C-x C-v` 不再需要；`C-c C-r` 切到 line view（只读源码或兼容编辑），再按切回。
- 命令表按 session 的 mode/能力选择，沿用 `document-surface-command-table-designator`。

### 2. 窗格与会话

- 主窗格的 `text-pane` 换成 `document-surface-pane`（仍在 scroller/viewport 里）。
- **每个窗格一个 session**：共享同一个 document，各有自己的 view-state（光标/选区/
  滚动/折叠）；undo 的全局栈仍由 document 事务持有，session 只记本地栈。
  分窗时不要共享 view-state，否则两个窗格的光标会互相拽。
- 窗格尺寸/滚动沿用现有 scroller 约束（viewport 钉死，内容自己滚）。

### 3. 交互迁移

- **IME**：`pane-text-editing` 的组合串、preedit 绘制、候选窗位置接 surface 的
  caret 几何（T5 已有画法）。
- **isearch**：把 `eikonal.editor.base:view-position-pixels` 等调用改成 surface 的
  layout 查询，或在 surface 的 view 适配器上实现同一协议；高亮用 layout 盒。
- **kill-ring 查看器、补全浮层**：确认不受影响；补全浮层若仍画在 fundamental view，
  只需保证它在 surface 上也有等价位置（可复用 T5 的 paint 查询）。
- **分窗**：`C-M-2` / `C-M-3` 建出的每块都是 surface + 自己的 session；`C-M-0` /
  `C-M-1` 关闭/合并时正确销毁 session。
- **滚动**：优先用 T5 的视口绘制 + 现有像素滚动思路；不要每帧重排。

### 4. 性能门禁

与 T1 基线比较（同机、同文件）：1000 / 5000 / 20000 行文件的行首键入、行尾键入、
半屏滚动；聊天面板打开/流式不退化。

### 5. 审计

- `check-main-surface`：默认是 surface、`C-c C-r` 往返、光标/选区/滚动。
- `check-ime`：composition 进入/退出、候选窗位置。
- `check-isearch`、`check-window-switch`：搜索与分窗在 surface 上。
- 现有 `check-cursor` / `check-soft-wrap` / `check-variable-text-layout` 不回归。

## 验收

```sh
python3 tools/check-style.py --tracked
EIKONAL_FASL_DIR=/tmp/eikonal-fasl-t6 make check
EIKONAL_FASL_DIR=/tmp/eikonal-fasl-t6 make audit

cd dev/audits
SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load check-main-surface.lisp
SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load check-ime.lisp
SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load check-isearch.lisp
SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load check-window-switch.lisp
```

退出条件：`make audit` 全绿；三种 mode 在主编辑区都能打开、编辑、保存；IME/搜索/
分窗回归通过；性能不慢于 T1 基线（把数字写进结果）；`C-c C-r` 能随时回到 line view。

## 交付物

- 默认 surface 的切换、每窗 session、交互迁移；
- 扩展后的审计；
- 本文件「结果」（含性能数字与已知差异）。

## 已知坑

- 一个缓冲区在多个窗格显示时，**不要**共用 view-state；但 document 与 undo 必须共用。
- scroller/viewport 的尺寸约束很脆（聊天 surface 踩过"长到 455200px、滚动被夹成 0"）；
  主编辑区沿用同样的 `compose-space` / `resize-sheet` 处理。
- `C-c C-r` 逃生口要保留命令表与键位，不要把它做成"只读源码"。
- 若某个交互（如补全浮层）仍依赖 fundamental view 的几何，先保留兼容方法，
  在结果里列出，不要硬改 T8 才处理的代码。

## 结果

> 完成后由本窗口填写：切换方式、每窗 session 的实现、审计与性能数字、遗留交互、
> 给 T7 的接缝说明。
