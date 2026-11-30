# RD1 · 渲染/重画后续路线图

> 状态：design（2026-11-30 立项；未开工）。
> 来源：CR1 完成后的两项接受项——CR1.1 滚动仍整块重画（60–80ms）、CR1.6
> 公式键入/删除仍是布局失效 + 整块刷新（150 行页 37ms；475 节点/359 行页实测
> 约 77ms）。用户 2026-11-30 决定先接受现状，把后续规划从任务窗口移到本文。
> 定位：这是**未来表示层**路线，不是当前任务窗口；能力事实与门禁仍以
> [status.md](status.md) 为准，任务窗口规则见 [tasks/README.md](tasks/README.md)。

## 0. 一句话

document surface 的局部重画只有在 CLIM 的 **output record / presentation
segments 能同步平移或局部更新**之后才能继续推进；在那之前保持整块重画，
不要用“把 REFRESH 换成 REPAINT-RECT”制造 click/rollback 的错位。

## 1. 已接受的现状

- CR1.1 滚动：`DOCUMENT-SURFACE-REFRESH` 约 60–80ms；`document-surface-display`
  直接画 21–52ms，其余是 CLIM output history 的记录/回放与光栅化。滚轮事件
  已有 `DOCUMENT-SURFACE-SCROLL-PENDING-P` 让路；明显的是光标到视口边缘后
  每按一次方向键都滚一行。
- CR1.6 公式键入/删除：`INLINE-OBJECT-INSERT/DELETE` 先
  `INVALIDATE-LAYOUT :keep-metrics t` 再 `REFRESH`。150 行临时页
  insert 4ms + refresh 33ms = 37ms；真实 475 节点/359 行页约 77ms。
- 试过“整页直接 raster 重画、不记录 output history、重收 presentation
  segments”：150 行页降到 20–25ms，但真实页 direct display 52ms + 段收集
  25ms ≈ 77ms，无收益；实验已回退。
- CR1.2/1.3/1.4/1.5/1.7 已完成（回归探针、路径索引、选区剪枝、刷新分解、
  拖选差量重画），细节见
  [tasks/2026-11-CR1-caret-repaint-followup.md](tasks/2026-11-CR1-caret-repaint-followup.md)。

## 2. 目标与顺序

### RD1.0 设计：输出记录/presentation 的平移与局部更新

先做**设计切片**，不改产品行为：

- 盘点 CLIM `output-record`、`stream-output-history`、`medium-copy-area`、
  `repaint-sheet` 与 `present-node-segment` 的所有权；
- 定义“平移一段可见区域”时，output record 与 `pane-presentation-segments`
  如何同步；段缓存是 pane 坐标，必须整体平移；
- 最小原型：在一个离屏 pane 上平移 N 条记录/段，验证 expose、replay、
  accept 点击仍正确；
- 出口：设计文档 + 原型测试；**不修改真实窗口行为**。如果原型证明没有
  安全路径，RD1 直接关闭，接受整块重画。

### RD1.1 滚动 blit（依赖 RD1.0）

- 滚动一行/滚轮/边缘方向键：优先 `medium-copy-area` 搬像素，只补露出的一行；
- output record 与 presentation segments 按同一 delta 平移；
- 出口（同一 475 节点/359 行页）：
  - 滚轮一行、底部/顶部连续方向键 p95 ≤ 25ms；
  - 与整块刷新逐像素比对 0 差异（100% 缩放）；
  - 滚动后点击公式/链接/标题仍命中；窗口 expose 不回放旧坐标；
  - 不支持的 clip/scale 场景自动退回整块刷新并记 noted error。

### RD1.2 公式键入/删除（依赖 RD1.0）

- 布局仍按对象失效重排，但只重画公式带及其后受影响的可见行；
- presentation segments 只替换受影响的 path/行，不整页重建；
- 出口（475 节点/359 行页）：
  - 公式内连打/连删 p95 ≤ 30ms；
  - 键入后立即点击公式子式/算子仍命中；undo/redo 行为不变；
  - 换行/折行位置变化时自动退回整块刷新。

### RD1.3 收口：通用局部重画 API

- 把光标、选区、拖选、公式移动已经使用的局部重画收进同一 API；
- 统一“哪些情况必须整块刷新”的判据（滚动、换 session、布局失效、
  presentation 无法安全更新）；
- 出口：`check-caret-repaint` 扩展为包含滚动/键入的回归；不再有各写一套的
  局部矩形条件。

## 3. 判据与依赖

| 阶段 | 依赖 | 主要风险 | 出口 |
| :--- | :--- | :--- | :--- |
| RD1.0 | `eikonal.clim` output record / presentation | 平移后 replay/accept 仍错位 | 设计 + 离屏原型 |
| RD1.1 | RD1.0、`medium-copy-area` | 自拷贝纹理、clip/scale 回退 | p95 ≤25ms，像素 0 差异，点击正确 |
| RD1.2 | RD1.0、incremental layout | 折行变化漏画、段缓存过期 | p95 ≤30ms，子式点击正确 |
| RD1.3 | RD1.1/1.2 | 局部条件继续分叉 | 单一 API + 回归 |

## 4. 不做 / 非目标

- 不重写 typesetting，不改 document 模型，不为性能放宽 `make check`。
- 不在 GUI 层直接把 `REFRESH` 换成 `REPAINT-RECT`：已证明会让后续行/
  presentation handle 过期。
- 不为了 60ms 牺牲 presentation accept、窗口 expose 或 undo 行为。
- 不在没有 RD1.0 原型的情况下开 RD1.1/1.2 的实现窗口。

## 5. 证据与入口

- CR1 任务与实测：
  [tasks/2026-11-CR1-caret-repaint-followup.md](tasks/2026-11-CR1-caret-repaint-followup.md) §0/§5/§6
- 回归：`dev/audits/check-caret-repaint.lisp`（6 项，手动）
- 相关实现：
  `code/gui/clim-esa/document-surface-repaint.lisp`、
  `code/gui/clim-esa/document-surface-paint.lisp`、
  `code/gui/clim-esa/base/presentation.lisp`、
  `eikonal.clim` 的 `extensions/render/backend/{mirror,pixmap}.lisp`
- 状态/门禁：[status.md](status.md) §1/§4、[dev/audits/README.md](../dev/audits/README.md)
