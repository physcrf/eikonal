# T6 主编辑区换用 typeset 路径（P4）

> 任务号：T6；阶段：P4；依赖：T5b；估计：1–2 轮；波次：W5（与 T9b 并行）。
> 设计来源：[document-first-plan.md](../document-first-plan.md) §4 P4。
> 目标：主编辑区**已经**默认 surface（Phase F/G，0.1.1 完成）；T5b 已把绘制/命中
> 换到 typeset；本任务负责验证并补齐分窗/IME/搜索/逃生口/性能门禁。

## 目标

1. 确认 txt / md / eikon 三种 mode 在主编辑区与分窗都走 T5b 的 typeset surface，
   没有回落到 `layout-document` / `draw-document`。
2. IME、isearch、kill-ring、补全、窗口位置、滚动在新路径上不回归。
3. `C-c C-r` 的 line view 逃生口按 D1 的决策工作（只读源码视图或保留可编辑）。
4. 键入/滚动不慢于 T1 基线。

## 前置条件

- T5b 已合入：document surface（主编辑区、聊天、document 窗口共用）已用 typeset
  绘制与命中，旧的两套实现在 T5b 删除。
- 读过 [status.md](../status.md) 里 Phase F/G 的现状与 [tasks/README.md](README.md) §7.5。
- T1 的基准脚本可用（`dev/bench/layout-bench.lisp`）。

## 现状（2026-10-29 复核）

- txt/md 打开时已经自动把主窗格换成 `document-surface-pane`
  （[buffer-switch.lisp:221](../../code/gui/clim-esa/buffer-switch.lisp#L221)）；
  `.eikon` 在同一个 surface 上用 tree session。
- 分窗已经是每窗独立 session / view state / undo 栈（`windows.lisp` 的
  `make-document-session`）。
- IME 的 preedit/候选框、`C-s`/`C-r` surface 搜索、`C-x C-v` 切换与
  `Esc`/`C-c C-r` 回 line view 都已接。
- **所以这里不是"切到 surface"，而是"验证并补齐 surface 换 typeset 后的行为"**。

## 你拥有的文件（独占，可改）

- `code/gui/clim-esa/main-surface.lisp`
- `code/gui/clim-esa/gui.lisp`
- `code/gui/clim-esa/windows.lisp`
- `code/gui/clim-esa/base/text-pane.lisp`（只做聊天输入/迷你缓冲需要的兼容）
- `dev/audits/check-main-surface.lisp`、`check-ime.lisp`、`check-isearch.lisp`、
  `check-window-switch.lisp`、`check-document-editor.lisp`、
  `check-document-editor-window.lisp`（扩展/改走新路径）

## 只读（不要改）

- `code/typesetting/`、`code/gui/clim-esa/document-surface.lisp`（T5b 的产物）
- `code/base/document-session.lisp`、`code/base/undo.lisp`（T7）
- `code/gui/clim-esa/view/fundamental/`（逃生口兼容可读，删除留给 T8）
- `documentation/`（集成者）

## 步骤

### 1. 验证默认路径

- 打开 txt/md/eikon：确认主窗格是 surface、`main-surface-auto-p` 行为正确、
  `C-x C-v` 与 `C-c C-r` 往返不丢光标/选区/滚动。
- 分窗（`C-M-2`/`C-M-3`）：每窗独立 session，关窗/提升（`C-M-0`/`C-M-1`）不泄漏。
- 关闭 buffer / 切换 buffer：surface 销毁与重建不把旧 session 留在 frame 上。

### 2. 交互回归

- **IME**：preedit、候选框位置、非 ASCII 提交字符走 `session-edit`。
- **isearch**：`C-s`/`C-r` 的命中高亮与光标移动走 layout 盒；不要退回
  `view-position-pixels` 的行视图路径。
- **kill-ring / 补全 / 窗口位置**：确认不受 T5b 的绘制路径影响；有问题就只改
  `main-surface.lisp` 一侧的接线。
- **line view 逃生口**：按 D1 的决策保持现状（只读源码或可编辑）；本任务不要顺手
  改它的编辑语义。

### 3. 性能门禁

用 T1 的基准脚本（同机）比较：1000 / 5000 / 20000 行文件的行首、行尾键入与半屏滚动；
聊天面板打开/流式不退化。把数字写进结果。

### 4. 审计

- `check-main-surface`：默认 surface、`C-c C-r` 往返、光标/选区/滚动。
- `check-ime`、`check-isearch`、`check-window-switch`：三条交互在新路径上。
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
SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load check-document-editor-window.lisp
sbcl --non-interactive --load check-document-editor.lisp
```

退出条件：`make audit` 全绿；三种 mode 在主编辑区与分窗都能打开、编辑、保存；
IME/搜索/分窗/逃生口回归通过；性能不慢于 T1 基线；`grep` 确认主编辑区路径不再
引用 `layout-document` / `draw-document`。

## 交付物

- 主编辑区/分窗在 typeset 路径上的验证与补齐；
- 扩展后的审计；
- 本文件「结果」（含性能数字、发现的缺口、D1 line view 的实际工作状态）。

## 已知坑

- 主编辑区、聊天、document 窗口共用 `document-surface-pane`；不要在 `main-surface.lisp`
  里复制绘制/命中逻辑，缺 API 就记到结果里退回 T5b。
- 分窗的 session 已经存在；不要为了"独立光标"再复制一份 document。
- `C-x C-v` 的历史语义是"切到 document surface"；现在表面默认就是 surface，若保留
  这个键位，要重新定义它（例如切回 line view），并在结果里说明。
- 本任务不改 line view 的编辑语义；那是 T7 的前置决策。

## 结果

> 完成后由本窗口填写：验证结论、补齐的接线、审计与性能数字、line view 的现状、
> 给 T7/T8 的说明。
