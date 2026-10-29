# T5 document surface 统一到 typeset（P3）

> 任务号：T5；阶段：P3；依赖：T3（投影）+ T4（typeset 内核）；估计：2–3 轮；
> 波次：W3。
> 设计来源：[document-first-plan.md](../document-first-plan.md) §4 P3 / §5 对照表。
> 目标：**只剩一条版面/绘制路径**——typeset 出 layout，surface 从 layout 画与命中。

## 目标

1. `document-surface` 改用 `typeset-document`，删除 `layout-document` 与
   `draw-document` 的重排实现。
2. CLIM 度量后端与 paint 协议落地（在 GUI 侧，不进 typeset 引擎）。
3. 块内软换行（现在块按子节点整行堆叠，不折行）。
4. 现有 `text-boxes` 消费者（聊天光标/选区、isearch、折叠、document 窗口）迁到
   layout 盒，删除 `*document-layout-texts*` 侧信道。
5. 新审计 `check-layout-incremental`：改一条消息只重排一条，滚动不重排。
6. 修主聊天 surface 的 viewport/尺寸/跟底，重新默认打开（从 T1 移过来）。

## 前置条件

- T3、T4 已合入；`eikonal.typesetting` 能独立跑通测试与对照审计。
- 读过规划 §3.6（API）与 §5（发现→落点）。

## 你拥有的文件（独占，可改）

- `code/gui/clim-esa/document-surface.lisp`
- `code/gui/clim-esa/base/renderer.lisp`（删重排；保留绘制原语）
- `code/gui/clim-esa/base/document-layout.lisp`（迁完删除）
- `code/gui/clim-esa/base/packages.lisp`（导出清理）
- `code/gui/clim-esa/base/typeset-metrics.lisp`、`base/typeset-paint.lisp`（新建）
- `code/gui/clim-esa/chat/chat-transcript-caret.lisp`
- `code/gui/clim-esa/chat/chat.lisp`（只改 surface 的版面/命中接线）
- `code/gui/clim-esa/isearch.lisp`
- `code/gui/clim-esa/document-window.lisp`
- `code/gui/clim-esa/document-editor.lisp`（只改 layout 调用点，不改编辑语义）
- `dev/audits/check-layout-incremental.lisp`（新建）
- `dev/audits/check-document-layout.lisp`、`check-soft-wrap.lisp`、
  `check-variable-text-layout.lisp`（改成走新 API）

## 只读（不要改）

- `code/typesetting/`（T4 的内核；缺 API 就写进结果，不要绕过）
- `code/base/document-session.lisp`、`code/base/undo.lisp`（T7）
- `code/gui/clim-esa/main-surface.lisp`（T6）
- `documentation/`（集成者）

## 步骤

### 1. CLIM 度量后端

`base/typeset-metrics.lisp`：实现 `measure-run` / `style-ascent` / `style-descent` /
`style-height`。

- 每个 `(style, char)` 的宽度缓存（现状逐字符 `with-drawing-options +
  stream-string-width` 约 3.2 µs/字符）。
- 整段宽度 = 逐字符宽度之和（与旧实现一致，保证 caret/折行对照）；`advances` 给
  每字符宽度。
- 样式键：用 CLIM text-style 对象本身（interned），进缓存前 `equal` 比较即可。

### 2. paint 协议

`base/typeset-paint.lisp`：`paint-box` 的 CLIM 实现。

- `text-box`：一次 `render-text`（带已知 width/ascent/descent），不要逐字画。
- `hbox` / `vbox`：递归；`kern` / `rule`；`glue` 已折进几何，不画。
- `inline-object` 盒：走现有 `render-inline-object`。
- 光标/选区/IME 由 surface 用查询结果画，不经过 paint。

### 3. document surface 重接

- `document-surface-layout`：键 = `(document 身份, revision, 宽度, 样式上下文版本)`；
  产物换成 `layout`。注解数不要再每次 `length` 重建整表：用 T3 文档视图的注解缓存
  或单独的变更序号。
- 绘制：`layout-boxes-in` 取视口内盒，逐个 `paint-box`；滚动只改绘制原点。
- 注意主编辑区、聊天、document 窗口共用**同一个** `document-surface-pane`；这里换掉
  绘制/命中路径后，主编辑区自动跟着升级，T6 只剩验证与门禁。
- 光标：`layout-caret`；命中：`layout-position-at`；选区：`layout-selection-rects`。
- 链接命中：从盒属性（`link`）读，替代 `document-layout-link-at`。

### 4. 块内折行

块节点用 typeset 的 block 排版，按可用宽度折行；块间距/缩进用 `:spacing` 回调给。
聊天消息、引用、列表因此得到一致的换行。

### 4.5 主聊天 surface 重新打开

T1 只把 `*chat-transcript-surface-enabled*` 默认关掉，完整修复在本任务：

- 在旧窗格的 parent（viewport）里换孩子，而不是再往 scroller 上接一块；
- 给 `chat-transcript-surface-pane` 加 `compose-space` / `resize-sheet`，钉住 viewport
  尺寸（现在会跟着内容长到几十万像素，滚动量被夹成 0）；
- 首次打开与新消息跟底；用户向上翻后停跟，`C-c C-f` 恢复；
- 修好后把开关默认打开，并跑 `check-chat-transcript-pane` / `check-main-surface`。

### 5. 迁消费者

- 聊天：`document-text-boxes` / `document-boxes` / 折叠项改读 layout；光标方块按
  layout 盒的 offsets 算宽度（不再用 `stream-character-width` 猜）。
- isearch：命中高亮用 layout 盒。
- document 窗口：删 `draw-document`，改用 surface 的绘制路径。
- `document-editor`：光标/点击/IME 的 layout 调用改新 API。

### 6. 删除重复实现

删 `base/document-layout.lisp`；删 `renderer.lisp` 里 `draw-document`、
`%flush-document-line`、`%run-breakpoints`、`%render-context-at`、
`*document-layout-texts*` / `*document-layout-record-text-p*` /
`*document-layout-message*`。保留 `render-text` / `render-inline-object` /
`node-metrics`（若块仍需要）或一并迁进 typeset 的 `typeset-node`。

### 7. 审计

`check-layout-incremental`：

- 120 条消息的 document，改最后一条的文字 → 只有它的段落被重排（用计数或缓存命中
  观测），首屏时间不随消息数增长；
- 滚动 100 px 不触发任何 `typeset` 调用（只查 layout）；
- `layout-boxes-in` 返回的盒数只与视口高度相关；
- 同一 document 连续两帧，layout 对象是同一个（缓存命中）。

## 验收

```sh
python3 tools/check-style.py --tracked
EIKONAL_FASL_DIR=/tmp/eikonal-fasl-t5 make check

cd dev/audits
sbcl --non-interactive --load check-layout-incremental.lisp
sbcl --non-interactive --load check-document-layout.lisp
sbcl --non-interactive --load check-soft-wrap.lisp
sbcl --non-interactive --load check-variable-text-layout.lisp
SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load check-document-surface.lisp
SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load check-document-window.lisp
sbcl --non-interactive --load check-chat-document.lisp
```

性能门禁（同机、与 T1 基线比）：

- 120 条聊天消息一帧 < 10 ms（T1 基线约 350 ms）；
- 1000 行、每行 3 条注解的 layout < 20 ms（基线约 248 ms）；
- 滚动/方向键不触发整篇重排。

退出条件：上述审计全绿；门禁达标；`grep -rn "draw-document\|layout-document"
code/` 只剩注释或为空；document / 聊天 / 窗口 / 帮助只剩一条绘制路径。

## 交付物

- CLIM 度量后端与 paint；
- 重接后的 surface 与消费者迁移；
- 删除重复实现；
- `check-layout-incremental`（脚本，登记由集成者做）；
- 本文件「结果」（含门禁数字）。

## 已知坑

- 逐字宽度之和与整段 `stream-string-width` 可能差 1–2 px（kerning/hinting）。旧实现
  是按字符求和的，先保持一致，别在迁移时同时改测量语义。
- 绘制必须带已知几何（`render-text :width/:ascent/:descent`），否则每帧重新度量。
- `document-layout-box-context` 这类"layout 里塞 render-context"的耦合要顺手拆掉：
  盒里只放绘制需要的样式/ink/链接/区间。
- 聊天光标/选区依赖 `(节点, run 内偏移)`；迁移时先跑 `check-chat-caret` 类回归
  （若没有，用现有 `check-document-surface` 的光标用例扩一条）。
- `document-window` 现在每帧 `draw-document`，迁移后也应拿到缓存布局，别只换函数名。

## 结果

> 完成后由本窗口填写：新文件、删除清单、门禁数字、消费者迁移情况、遗留/阻塞。
