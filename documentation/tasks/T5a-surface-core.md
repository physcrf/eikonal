# T5a typeset 只读 surface 与 metrics/paint（P3a）

> 任务号：T5a；阶段：P3a；依赖：T3（投影）+ T4（typeset 内核）；估计：2 轮；
> 波次：W3。
> 设计来源：[document-first-plan.md](../document-first-plan.md) §4 P3 / §5。
> 目标：先把 **只读** document surface 切到 typeset，建立可回退的开关；暂不碰
> 可编辑主编辑区、旧聊天窗格和主 surface 删除。

## 目标

1. CLIM 度量后端与 paint 协议：`measure-run` / `style-ascent` / `style-descent` /
   `style-height` / `paint-box`。
2. 只读 surface（帮助、包列表、document window、聊天 document 视图）走
   `typeset-document`；用临时开关 `*document-surface-typeset-p*` 控制，默认 NIL，
   测试/审计可显式打开。
3. 链接命中从盒属性读，替代 `document-layout-link-at` 的旧路径；只读点击文本与链接。
4. 新审计 `check-typeset-surface`：只读 surface 的 link/caret/scroll/布局缓存；
   旧路径仍能工作（开关关闭）。
5. 不删除 `layout-document` / `draw-document`；T5b 才删。

## 前置条件

- T3、T4 已合入；typeset 测试与 parity 审计通过。
- 读过 [document-first-plan.md](../document-first-plan.md) §3.6 与 §5。
- D1 不阻塞本任务；本任务不改 line view。

## 你拥有的文件（独占，可改）

- `code/gui/clim-esa/document-surface.lisp`（只改只读分支与开关，不动编辑语义）
- `code/gui/clim-esa/base/typeset-metrics.lisp`（新建）
- `code/gui/clim-esa/base/typeset-paint.lisp`（新建）
- `code/gui/clim-esa/base/packages.lisp`（只加新导出）
- `code/gui/clim-esa/document-window.lisp`（只读窗口切 typeset）
- `dev/audits/check-typeset-surface.lisp`（新建）
- `dev/audits/check-document-window.lisp`、`check-document-surface.lisp`（加只读分支用例）

## 只读（不要改）

- `code/typesetting/`（T4 的产物）
- `code/gui/clim-esa/main-surface.lisp`、`windows.lisp`（T5b/T6）
- `code/gui/clim-esa/chat/`（T5c/T5b）
- `code/base/document-session.lisp`、`undo.lisp`（T7）
- `documentation/`（集成者）

## 步骤

### 1. 度量后端

- 字符宽度按 `(style, char)` 缓存；整段宽度按字符求和，保持与旧实现一致。
- `advances` 给每字符宽度；样式键用 CLIM text-style 对象。
- 不要在 typeset 引擎里调 CLIM。

### 2. paint

- `text-box` 一次 `render-text`；`hbox`/`vbox` 递归；`kern`/`rule`；`glue` 不画。
- `inline-object` 盒走现有 `render-inline-object`。
- 光标/选区/IME 仍由 surface 用查询结果画，不走 paint。

### 3. 只读 surface 接线

- `document-surface-layout` 在开关打开且 session 只读时走 typeset；否则仍走旧
  `layout-document`。
- 绘制/命中用 typeset layout；只读点击文本不崩、链接命中正确。
- 布局缓存键包含 document 身份、revision、宽度、样式上下文版本；注解数不再每次
  `length` 重建整表（用 T3 注解缓存）。

### 4. 审计

`check-typeset-surface`：

- 只读文本点击、链接点击、无链接点击都返回预期且不报错；
- 滚动不重排；布局缓存命中；
- 开关关闭时旧路径仍通过现有 `check-document-window` / `check-document-surface`；
- 只读 surface 的 caret/selection 与旧实现几何差在 1px 内（打印数字）。

## 验收

```sh
python3 tools/check-style.py --tracked
EIKONAL_FASL_DIR=/tmp/eikonal-fasl-t5a make check

cd dev/audits
sbcl --non-interactive --load check-typeset-surface.lisp
SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load check-document-window.lisp
SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load check-document-surface.lisp
```

退出条件：只读 surface 在开关打开时全走 typeset；旧路径保留；审计通过；不删旧实现。

## 交付物

- metrics/paint 两个文件；
- 只读 surface 接线与开关；
- `check-typeset-surface`；
- 本文件「结果」（含开关用法、几何差、给 T5b/T5c 的接缝）。

## 已知坑

- 逐字宽度之和与整段 `stream-string-width` 可能差 1–2 px；T5a 先保持一致。
- 绘制必须带已知几何，否则每帧重新度量。
- 不要在 T5a 改主编辑区/聊天窗格；这两个在 T5b/T5c。

## 结果

> 2026-10-29 完成。

### 改动

- 新增 `code/gui/clim-esa/base/typeset-metrics.lisp`：
  `clim-metrics` 按 `(text-style, char)` 记忆宽度，`measure-run` 返回逐字符
  advances；ascent/descent 走 CLIM text-style。
- 新增 `code/gui/clim-esa/base/typeset-paint.lisp`：`paint-box` 的 text/hbox/vbox/
  行内对象方法，`paint-typeset-layout` 按行 baseline 绘制；绘制不度量。
- `document-surface.lisp`：`*document-surface-typeset-p*`（默认 NIL）；只读 session
  且开关打开时 `document-surface-layout` 走 `typeset-document`，否则旧
  `layout-document`。caret、链接命中、文本命中、选区、滚动/贴底都按 layout 类型分派。
- `document-window.lisp`：同一开关下只读窗口走 typeset + `paint-typeset-layout`；
  链接命中从 typeset 盒读。旧路径保留。
- 新审计 `check-typeset-surface`（10 项），登记进 `--full`；审计计数更新为
  80 个脚本、77 个进 `--full`。

### 开关用法

```lisp
(setf eikonal.editor.base:*document-surface-typeset-p* t)
```

只对只读 session 生效；可编辑 session 仍走旧路径。document-window 在独立进程里
运行，所以要用全局 `setf`（动态 `let` 不会跨线程）。

### 验证

- `check-typeset-surface`：10 项、0 失败，`@@@ TYPESETTING-SURFACE-OK`。
  - 只读 surface 用 `eikonal.typesetting:layout`；连续取 layout EQ；
  - 链接命中 "audit-target"；文本点击落到节点 1；
  - 滚动后 layout 对象不变；开关关闭回到旧 `document-layout`；
  - document-window 同样走 typeset 并命中链接；
  - caret 几何：新 `(61.0,0.0)` vs 旧 `(61,0.0)`，x/y 差 **0px**。
- `check-document-surface` 旧路径：57 项、0 失败。
- `check-document-window` 旧路径：34 项、0 失败。
- 全量 `make audit`：77 个审计、0 失败，`CHECK-ALL-OK`。
- `make check`：PASS，55 项 typesetting、21 项结构/闭包、style 0。
- `make packages`：六包 + 三个跨包审计全过；math 测试同步改为区分“核心
  `eikonal.typesetting`”与“`eikonal.math.typesetting` 私有引擎”。

### 提交

- `53fe69f`（metrics/paint、surface/window 开关、审计、typeset 盒顺序修复）；
- `eikonal.math` `976c025`（math 私有包断言）；
- 文档随本次提交。

### 遗留

- 只读 surface 的行内对象点击仍返回 nil（typeset 盒没有 node-index 映射）；
  T5c/T9a 再接。
- 链接“点击打开”只验到命中；打开动作仍走现有 `open-link`。
- `document-window` 的帮助链接游标仍按旧 `text-boxes` 列表；typeset 下链接命中
  可用，但游标导航留给 T5b。
- 旧 `layout-document`/`draw-document` 未删，T5b 才删。

### 给 T5b/T5c

- T5b 可把默认切到 typeset，再删 `document-layout`/`draw-document`；删前用
  `check-typeset-surface` 的 10 项加编辑用例。
- `paint-box` 已按盒几何画，不要再在 GUI 里 `stream-string-width` 逐帧量。
- 聊天 surface 走 typeset 时，`inline-object` 盒由 T9a 的公式/图片方法补；
  现在 GUI 的 `typeset-node` 方法只覆盖 CLIM 行内对象。
- document-window 的链接游标、对象命中需要 node-index 映射；建议 T5b 在
  `typeset-object-box` 加 `node-index` 槽。
