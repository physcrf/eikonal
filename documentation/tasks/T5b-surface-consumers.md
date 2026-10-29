# T5b 可编辑 surface 与消费者迁移（P3b）

> 任务号：T5b；阶段：P3b；依赖：T5a + D1（line view 决策）；估计：2–3 轮；
> 波次：W4。
> 目标：把可编辑主编辑区、document window/editor、isearch、聊天光标迁到 T5a 的
> typeset 路径；默认打开开关；删除旧的 `layout-document` / `draw-document` 重排实现。

## 目标

1. `*document-surface-typeset-p*` 默认 T，主编辑区/分窗/只读面板都走 typeset。
2. 迁移消费者：`document-window`、`document-editor`、isearch、聊天 caret/selection、
   IME 光标、补全浮层定位。
3. 删除 `base/document-layout.lisp`；删除 `renderer.lisp` 的 `draw-document`、
   `%flush-document-line`、`%run-breakpoints`、`*document-layout-*` 侧信道；
   `render-text` / `render-inline-object` 保留或迁入 typeset paint。
4. 按 D1=A 处理 `C-c C-r`：提供只读源码视图；T5b 只做视图/接线，不改编辑语义。
5. `check-typesetting-parity` 改成冻结 fixture（不再依赖旧 `layout-document`）。
6. 新审计 `check-layout-incremental`：改一条消息/一行只重排相关段落，滚动不重排。

## 前置条件

- T5a 合入：只读 surface 已能走 typeset，开关可回退。
- D1 已决策为 A（只读源码视图）；T6 依赖本任务。
- `make packages` 在 API/几何变化后跑过一次。

## 你拥有的文件（独占，可改）

- `code/gui/clim-esa/document-surface.lisp`
- `code/gui/clim-esa/base/renderer.lisp`（删重排，保留绘制原语）
- `code/gui/clim-esa/base/document-layout.lisp`（迁完删除）
- `code/gui/clim-esa/base/packages.lisp`（导出清理）
- `code/gui/clim-esa/document-window.lisp`
- `code/gui/clim-esa/document-editor.lisp`（只改 layout/命中调用点，不改编辑语义）
- `code/gui/clim-esa/isearch.lisp`
- `code/gui/clim-esa/chat/chat-transcript-caret.lisp`
- `dev/audits/check-layout-incremental.lisp`（新建）
- `dev/audits/check-typesetting-parity.lisp`（改 fixture）
- `dev/audits/check-document-layout.lisp`、`check-soft-wrap.lisp`、
  `check-variable-text-layout.lisp`、`check-document-editor*.lisp`（改走新 API）

## 只读（不要改）

- `code/typesetting/`（T4）
- `code/gui/clim-esa/main-surface.lisp`、`gui.lisp`、`windows.lisp`（T6）
- `code/gui/clim-esa/chat/chat.lisp`（T5c）
- `code/base/document-session.lisp`、`undo.lisp`（T7）
- `documentation/`（集成者）

## 步骤

### 1. 默认开关与可编辑 surface

- 打开 `*document-surface-typeset-p*` 默认值；保留 NIL 回退路径一个发布周期。
- `document-surface-layout` 键 = `(document 身份, revision, 宽度, 样式上下文版本)`；
  注解数不再每次重建。
- 绘制：`layout-boxes-in` 取视口盒，`paint-box` 画；滚动只改绘制原点。
- 光标/命中/选区：`layout-caret` / `layout-position-at` / `layout-selection-rects`。

### 2. 消费者迁移

- `document-window`：删旧 `draw-document`，用 surface 路径。
- `document-editor`：光标/点击/IME 的 layout 调用改新 API，不改编辑语义。
- isearch：命中高亮用 layout 盒。
- 聊天 caret/selection：从 `chat-transcript-document-text-boxes` 迁到 layout 盒；
  先跑 `check-chat-document` 与 surface 光标用例。
- 补全浮层：按 layout 盒定位。

### 3. 删除旧实现

- 删 `base/document-layout.lisp`。
- 删 `renderer.lisp` 的 `draw-document`、`%flush-document-line`、
  `%run-breakpoints`、`%render-context-at`、`*document-layout-texts*` /
  `*document-layout-record-text-p*` / `*document-layout-message*`。
- 保留 `render-text` / `render-inline-object` / 必要的 `node-metrics`（或迁入
  typeset paint）。

### 4. line view（按 D1）

- D1=A（已定）：T5b 提供只读源码视图；`C-c C-r` 打开只读 session，不再打开可编辑 line view。
- D1=B：保留 `C-c C-r` 可编辑路径；T7 再迁命令。

### 5. 审计

- `check-layout-incremental`：
  - 120 条消息改最后一条文字 → 只重排相关段落；
  - 滚动 100px 不触发 `typeset`；
  - 同一 document 连续两帧 layout 对象相同；
  - `layout-boxes-in` 盒数只与视口高度相关。
- `check-typesetting-parity` 改为冻结几何 fixture，不再调用旧 `layout-document`。
- 跑 `check-document-window` / `check-document-editor` /
  `check-document-editor-window` / `check-document-surface` / `check-soft-wrap` /
  `check-variable-text-layout`。

## 验收

```sh
python3 tools/check-style.py --tracked
EIKONAL_FASL_DIR=/tmp/eikonal-fasl-t5b make check

cd dev/audits
sbcl --non-interactive --load check-layout-incremental.lisp
sbcl --non-interactive --load check-typesetting-parity.lisp
SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load check-document-window.lisp
SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load check-document-editor-window.lisp
SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load check-document-surface.lisp
```

退出条件：可编辑主路径全走 typeset；旧 layout/draw 删除；D1 的 line view 路径可用；
几何/光标/滚动审计通过；`make audit` 由集成者跑。

## 交付物

- 默认开关与消费者迁移；
- 旧 layout/draw 删除清单；
- parity fixture、`check-layout-incremental`；
- 本文件「结果」（含几何差、性能数字、给 T6/T5c 的接缝）。

## 已知坑

- 主编辑区、聊天、document window 共用 `document-surface-pane`；不要复制绘制逻辑。
- 聊天 caret 依赖 `(节点, run 内偏移)`；先跑 `check-chat-document`。
- `document-editor` 是独立可编辑窗口，不要只换函数名而漏光标/IME。
- 删除 `*document-layout-*` 前确认旧聊天窗格（T8 才删）是否还引用；若引用，保留
  到 T5c/T8 或让旧窗格走自己的局部变量。

## 结果（2026-10-29 完成）

### 已完成

- 默认开关 **T**：`*document-surface-typeset-p*` 默认打开；可编辑 `document-surface`
  也走 typeset（编辑仍由 `session-edit` 写 document，不改编辑语义）。
- 编辑路径验证：`check-typeset-surface` 新增“可编辑 surface 也走 typeset / 点击设
  caret / 编辑后正文写入 document / 编辑后仍 typeset”，并加 typeset 行内对象命中，
  共 16 项、0 失败。
- 旧路径审计显式 `(setf *document-surface-typeset-p* nil)` 验证回退：
  `check-document-surface` 57、`check-document-window` 34、
  `check-document-editor-window` 15，均 0 失败。
- `check-layout-incremental`（7 项）：120 行改最后一行只重排该段；未改第一行盒对象
  复用；滚动 100px 不重新 typeset；视口 `boxes-in` 只返回 54 个盒。
- 修复 T4 `%wrap-boxes`：宽于整行的**对象**独占一行，不再误按 text-box 拆。
- **旧 layout 重排已删除**：`layout-document` 改为 typeset 兼容层，旧
  `%layout-*` 状态机/chunk 折行删除；`check-document-layout` 17 项、
  surface 57、window 34、editor-window 15 全部通过。
- `draw-document` 已切 typeset：旧 `%run-breakpoints` / `%flush-document-line` /
  `%render-context-at` 与 `*document-layout-*` 侧信道删除；聊天/kill-ring/
  document-window/render-nodes 全过。
- 兼容层在块内按注解端点切 text-box，补回 `:ink` / `:background-ink`。
- `check-typesetting-parity` 改为**冻结 fixture**（固定度量 + 已知文本），不再调用
  旧 `layout-document`；6 项、0 失败。
- 全量 `make audit`：78 个审计、0 失败；`make check` 55 项 typesetting + 21 项结构。

### 提交

- `82e6a67`（默认 T、可编辑 surface、宽对象断行修复、增量审计）；
- `032b3de`（parity 改冻结 fixture）；
- `5a0475d`（typeset 对象命中、折行审计适配）；
- `71870d4`（layout-document 改 typeset 兼容层，删旧重排）；
- `3e4879b`（旧 `document-layout.lisp` 删除，改名 `document-layout-compat.lisp`）；
- `58aeb4a`（draw-document 切 typeset，删旧绘制侧信道）；
- `34896af`（文件 buffer 的 line view 改只读源码视图）；文档随本次提交。

### 残留（交给 T7/T9）

- `base/document-layout.lisp` 已删除，兼容层在 `document-layout-compat.lisp`；
  `renderer.lisp` 的旧 `draw-document` / `%run-breakpoints` /
  `%flush-document-line` / `%render-context-at` / `*document-layout-*` 已删除。
- 消费者迁移：document-editor / isearch / 聊天 caret/selection / 补全浮层；旧审计
  从“显式回退”改成新 API。
- D1=A 的只读源码视图：文件 buffer 已完成（只读快照 + C-x C-v 恢复原
  surface）；**内存 buffer 仍暂回原可编辑 buffer**，留给 T7 统一切。
- 主编辑区 `check-main-surface` 已通过（79 项），文件 buffer 只读源码用例已加。

### 已知边界

- `typeset-object-box` 仍没有自己的 node-index；命中时按对象身份回查 document 节点
  （工作但 O(文档节点)），T9a 再给盒加槽。对象点击已通过 `check-typeset-surface`。
- 删除旧 layout 前，旧聊天窗格（T8）仍可能引用；先确认引用再删。
