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
  [archive/2026-11-CR1-caret-repaint-followup.md](archive/2026-11-CR1-caret-repaint-followup.md)。

## 1.1 框架级问题审查（2026-11-30）

这次不是单点补丁，检查下来卡顿来自几个互相放大的设计选择：

| # | 问题 | 代码/证据 | 影响 |
| :--- | :--- | :--- | :--- |
| F1 | document surface 是**非增量**显示 | `document-surface-pane` 没有 `:incremental-redisplay`；`REDISPLAY-FRAME-PANE` 走 `window-clear` + 整页 record/replay；局部重画是另写的一条 `REPAINT-PANE-RECTS` | 每次整块刷新 60–80ms；局部重画和整块重画是两套语义 |
| F2 | presentation 与 paint 强耦合 | `PRESENT-NODE-SEGMENT` 每次绘制都 `MAKE-PRESENTATION-HANDLE` + `WITH-OUTPUT-AS-PRESENTATION`，同时维护 `PANE-PRESENTATION-SEGMENTS`（pane 坐标） | 真实页段收集约 25ms；滚动/键入必须重记；accept 依赖 pane 坐标 |
| F3 | 编辑刷新同步且不合并 | `%DOCUMENT-EDITOR-AFTER-EDIT`、`DOCUMENT-SURFACE-TRY-INLINE-OBJECT-INSERT/DELETE` 立即 `DOCUMENT-SURFACE-REFRESH`；只有光标移动看键盘队列 | 连打/连删每键都等整块刷新，frame 线程被占满 |
| F4 | 滚动不是 viewport/blit | 内容用 `draw-y` 偏移绘制；没有 `MEDIUM-COPY-AREA`/scroll 变换；段缓存不随滚动平移 | 每滚一行整页重画 60–80ms |
| F5 | 单 frame 线程 + 让路启发式 | 布局、绘制、聊天流式刷新同一线程；`CHAT-LIVE-REFRESH-YIELD-P`、`DOCUMENT-SURFACE-INPUT-PENDING-P` 是补偿控制 | 长刷新会饿死输入；让路规则越加越复杂 |
| F6 | 刷新入口分散 | `DOCUMENT-SURFACE-REFRESH`、`REDISPLAY-FRAME-PANE :force`、`REFRESH-CURRENT-PANE`、`REFRESH-DOCUMENT-PANES`、`FORMULA-REFRESH-SESSION-PANE` 各自选 pane/路径 | 很容易在某个入口重新引入整块刷新；性能行为不可预测 |
| F7 | 后端不是首要瓶颈 | live port 是 `SDL2.SW.PORT`（`:sdl2` → software）；150 行页 software/hardware 都是约 26ms/刷新 | 换 `:sdl2-hw` 不会解决主问题；内容/段/记录成本占主导 |
| F8 | 布局失效粒度大 | `DOCUMENT-SURFACE-INVALIDATE-LAYOUT` 丢整页 layout；`TYPESET-DOCUMENT` 只有段落缓存；聊天整段重排 20–300ms | 编辑一个公式/一段流式正文会重建整页行表 |

**设计判断**：当前同时存在两套“真相”——CLIM 的 output record 历史，和
document surface 自己的 `PANE-PRESENTATION-SEGMENTS` 缓存。两套都在整块
刷新里重建，局部重画只更新后者、不更新前者。继续在 GUI 层加局部矩形，只会
让两套真相更容易分叉。

RD1.0 必须先选一条：

1. **采用 CLIM 的增量 output record**：用 `updating-output`/增量 redisplay 表达
   节点与区域，presentation 从记录派生，不再维护第二份 segment 缓存；或
2. **保留自定义绘制，但改成显式的 retained display list**（节点/盒/段 + 脏区），
   output record 只作为可选回放缓存，不再参与 accept。

不建议继续现在的“整页 record/replay + 另一套 segment/pane 坐标”混合模型。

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

### RD1.4 输入优先：脏区队列与刷新合并

F3/F5/F6 的共同出口：

- 所有刷新入口收进 `DOCUMENT-SURFACE-REQUEST-REFRESH`：标记脏区/脏窗格，
  由命令边界或 frame 空闲统一落帧；光标/选区/拖选继续走立即局部重画；
- 连打 N 个字符只允许 ≤2 次整块刷新（首帧 + 队列空后最终帧），中间帧只更新模型；
- 流式聊天与编辑刷新共用同一队列，按“输入优先”排序；长刷新拆到
  可见行/时间片，或移到 worker（不在 frame 线程做整段重排）；
- 出口：连打/连删 p95 不因长会话恶化；没有“按键排队后滑行”。

**不要**把这一项做成更多 `INPUT-PENDING-P`/`CARET-BUSY` 条件；那是当前
问题的症状，不是解决方案。

## 3. 判据与依赖

| 阶段 | 依赖 | 主要风险 | 出口 |
| :--- | :--- | :--- | :--- |
| RD1.0 | `eikonal.clim` output record / presentation | 平移后 replay/accept 仍错位 | 设计 + 离屏原型 |
| RD1.1 | RD1.0、`medium-copy-area` | 自拷贝纹理、clip/scale 回退 | p95 ≤25ms，像素 0 差异，点击正确 |
| RD1.2 | RD1.0、incremental layout | 折行变化漏画、段缓存过期 | p95 ≤30ms，子式点击正确 |
| RD1.3 | RD1.1/1.2 | 局部条件继续分叉 | 单一 API + 回归 |
| RD1.4 | F3/F5/F6 的收口 | 合并刷新丢帧/延迟可见更新 | 连打 N 字符 ≤2 次整块刷新，输入不排队 |

## 4. 不做 / 非目标

- 不重写 typesetting，不改 document 模型，不为性能放宽 `make check`。
- 不在 GUI 层直接把 `REFRESH` 换成 `REPAINT-RECT`：已证明会让后续行/
  presentation handle 过期。
- 不为了 60ms 牺牲 presentation accept、窗口 expose 或 undo 行为。
- 不在没有 RD1.0 原型的情况下开 RD1.1/1.2 的实现窗口。

## 5. 证据与入口

- CR1 任务与实测：
  [archive/2026-11-CR1-caret-repaint-followup.md](archive/2026-11-CR1-caret-repaint-followup.md) §0/§5/§6
- 回归：`dev/audits/check-caret-repaint.lisp`（6 项，手动）
- 相关实现：
  `code/gui/clim-esa/document-surface-repaint.lisp`、
  `code/gui/clim-esa/document-surface-paint.lisp`、
  `code/gui/clim-esa/base/presentation.lisp`、
  `eikonal.clim` 的 `extensions/render/backend/{mirror,pixmap}.lisp`
- 状态/门禁：[status.md](status.md) §1/§4、[dev/audits/README.md](../dev/audits/README.md)
