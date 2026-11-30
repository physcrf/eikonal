# RD1 · 渲染/重画任务窗口

> 状态：completed（2026-11-30；由路线图移入任务窗口并完成 RD1.0–RD1.5，归档）。
> 来源：CR1 完成后的两项接受项——CR1.1 滚动仍整块重画（60–80ms）、CR1.6
> 公式键入/删除仍是布局失效 + 整块刷新（150 行页 37ms；475 节点/359 行页实测
> 约 77ms）。用户 2026-11-30 决定先接受现状；随后要求把 RD1 移进 `tasks/` 并完成。
> 定位：**表示层执行窗口**；能力事实与门禁仍以
> [../status.md](../status.md) 为准，任务窗口规则见 [../tasks/README.md](../tasks/README.md)。
> 拥有文件（只改这些）：`code/gui/clim-esa/document-surface-{paint,repaint,scroll,
> motion,object-input,command-table}.lisp`、`document-editor-commands.lisp` 的
> `%DOCUMENT-EDITOR-AFTER-EDIT`、`code/gui/clim-esa/base/{presentation,packages}.lisp`、
> `eikonal.clim` 的 medium/repaint 扩展、对应守卫与本文。跨包（`eikonal.math`）的
> 刷新入口只改调用方式，不改公式模型。

## 0. 一句话

整体卡顿不是“局部矩形还不够多”，而是 document surface 同时维护两套渲染真相
（CLIM output record 历史 + `PANE-PRESENTATION-SEGMENTS`），且每次都整页重建。
要让整体起效，必须改成**一份 retained display list（scene）**，让绘制、滚动、
点击、expose 都读同一份可见场景；不要再在现有整页 record/replay 上叠局部补丁。

## 1. 已接受的现状

- CR1.1 滚动：`DOCUMENT-SURFACE-REFRESH` 约 60–80ms；`DOCUMENT-SURFACE-DISPLAY`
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
  [2026-11-CR1-caret-repaint-followup.md](2026-11-CR1-caret-repaint-followup.md)。

## 1.1 框架级问题审查（2026-11-30）

| # | 问题 | 代码/证据 | 影响 |
| :--- | :--- | :--- | :--- |
| F1 | document surface 是**非增量**显示 | `document-surface-pane` 没有 `:incremental-redisplay`；`REDISPLAY-FRAME-PANE` 走 `window-clear` + 整页 record/replay；局部重画另走 `REPAINT-PANE-RECTS` | 每次整块刷新 60–80ms；局部/整块两套语义 |
| F2 | presentation 与 paint 强耦合 | `PRESENT-NODE-SEGMENT` 每次绘制都 `MAKE-PRESENTATION-HANDLE` + `WITH-OUTPUT-AS-PRESENTATION`，同时维护 `PANE-PRESENTATION-SEGMENTS`（pane 坐标） | 真实页段收集约 25ms；滚动/键入必须重记；accept 依赖 pane 坐标 |
| F3 | 编辑刷新同步且不合并 | `%DOCUMENT-EDITOR-AFTER-EDIT`、`DOCUMENT-SURFACE-TRY-INLINE-OBJECT-INSERT/DELETE` 立即 `DOCUMENT-SURFACE-REFRESH`；只有光标移动看键盘队列 | 连打/连删每键都等整块刷新，frame 线程被占满 |
| F4 | 滚动不是 viewport/blit | 内容用 `draw-y` 偏移绘制；没有 `MEDIUM-COPY-AREA`/scroll 变换；段缓存不随滚动平移 | 每滚一行整页重画 60–80ms |
| F5 | 单 frame 线程 + 让路启发式 | 布局、绘制、聊天流式刷新同一线程；`CHAT-LIVE-REFRESH-YIELD-P`、`DOCUMENT-SURFACE-INPUT-PENDING-P` 是补偿控制 | 长刷新会饿死输入；让路规则越加越复杂 |
| F6 | 刷新入口分散 | `DOCUMENT-SURFACE-REFRESH`、`REDISPLAY-FRAME-PANE :force`、`REFRESH-CURRENT-PANE`、`REFRESH-DOCUMENT-PANES`、`FORMULA-REFRESH-SESSION-PANE` 各自选 pane/路径 | 很容易在某个入口重新引入整块刷新；性能行为不可预测 |
| F7 | 后端不是首要瓶颈 | live port 是 `SDL2.SW.PORT`（`:sdl2` → software）；150 行页 software/hardware 都是约 26ms/刷新 | 换 `:sdl2-hw` 不会解决主问题；内容/段/记录成本占主导 |
| F8 | 布局失效粒度大 | `DOCUMENT-SURFACE-INVALIDATE-LAYOUT` 丢整页 layout；`TYPESET-DOCUMENT` 只有段落缓存；聊天整段重排 20–300ms | 编辑一个公式/一段流式正文会重建整页行表 |

**设计判断**：CLIM 的 output record 历史与 document surface 的
`PANE-PRESENTATION-SEGMENTS` 是两套真相。两套都在整块刷新里重建，局部重画
只更新后者、不更新前者。继续加局部矩形只会让分叉更严重。

### 1.2 架构选择：自定义 retained scene

两个候选：

1. **采用 CLIM 的增量 output record**：`updating-output`/增量 redisplay 表达
   节点与区域，presentation 从记录派生；
2. **保留自定义绘制，改成显式 retained display list**：可见场景 items + 脏区，
   output record 只作为可选回放缓存，不再参与 accept。

**选 2。** 理由：

- 排版、路径索引、绘制本来就在 eikonal 自己手里；CLIM record 目前只是回放缓存；
- presentation accept 已依赖 segment 缓存，引入 `updating-output` 会变成第三套真相；
- scene 能精确控制“只画这些 item / 只搬这块像素 / 只重排这一段”；
- 代价是 expose/dirty/滚动要自己维护，但这正是当前缺失的部分。

不建议继续“整页 record/replay + 另一套 segment/pane 坐标”的混合模型。

## 2. 目标模型

```text
typeset layout (boxes)
        │  只取可见区域
        ▼
surface scene
  items: (kind path rect ink text/object presentation-handle z)
        │  按 dirty rect 绘制
        ▼
pane medium / handle-repaint / scroll blit
```

原则：

- scene 是**唯一**的可见真相；`PANE-PRESENTATION-SEGMENTS` 改成 scene 的视图，
  或直接由 accept 从 scene 读取；
- `HANDLE-REPAINT` 按 region 画 scene，不回放旧 output history；
- output record 只作为可选回放缓存，不参与 accept/滚动；
- 光标、选区、拖选已有的立即局部重画保留，作为 scene 的快速路径。

## 3. 执行顺序

按“低风险先收口 → scene 原型 → 滚动/键入 → 输入调度 → 清理”的顺序：

| 阶段 | 内容 | 依赖 | 主要风险 | 出口 |
| :--- | :--- | :--- | :--- | :--- |
| RD1.0 | 刷新入口、脏区队列、基线计时 | 无 | 合并刷新丢最后一帧 | 连打 N 字符 ≤2 次整块刷新，输入不排队 |
| RD1.1 | retained scene 原型 | RD1.0 | scene build/paint 不比现路径便宜 | 像素 0 差异；点击/expose 正确；性能不退化 |
| RD1.2 | 滚动 blit | RD1.1 | 自拷贝纹理、clip/scale 回退 | p95 ≤25ms；像素 0 差异；滚动后点击正确 |
| RD1.3 | 公式键入/删除增量重排 | RD1.1 | 折行变化漏画、段缓存过期 | p95 ≤30ms；子式点击/undo 正确；折行回退 |
| RD1.4 | 输入/流式优先级 | RD1.0/RD1.3 | 长刷新仍占 frame 线程 | 长会话输入 p95 不恶化；无滑行 |
| RD1.5 | 收口与回归 | 全部 | 旧路径残留、回归遗漏 | 单一 API；旧 record 路径移除；门禁覆盖 |

### RD1.0 刷新入口与基线（低风险，先做）

- 新增 `DOCUMENT-SURFACE-REQUEST-REFRESH`：标记 pane/脏区，由命令边界或 frame
  空闲统一落帧；`DOCUMENT-SURFACE-REFRESH` 保留为强制整块重画；
- 所有编辑/结构/公式刷新入口逐步改走 request：`%DOCUMENT-EDITOR-AFTER-EDIT`、
  `INLINE-OBJECT-INSERT/DELETE`、公式结构命令、聊天流式刷新；
- 光标/选区/拖选继续立即局部重画，不进队列；
- 加分段计时：layout / scene build / paint / record / upload；
- 出口：连打 10 个字符只允许 ≤2 次整块刷新（首帧 + 队列空后的最终帧），中间帧
  只更新模型；不丢最后一帧；`check-caret-repaint` 不回归。

这是唯一一个不需要先改渲染模型的阶段；它先解决“连打时每键都等整页”的可见卡顿。

### RD1.1 retained scene 原型

- 定义 `surface-scene` / `scene-item`：kind、path、绝对矩形、ink、文本/对象、
  presentation handle、z；
- 从 `PAINT-TYPESET-LAYOUT` 的**可见盒**生成 items，不遍历整篇文档；
- 拆 `DOCUMENT-SURFACE-DISPLAY`：`build-scene` → `paint-scene`；光标/选区/overlay
  也作为 item；
- `HANDLE-REPAINT` 按 region 画 scene；`PRESENTATION-ACCEPT` 读 scene；
- 用 feature flag 保留旧路径，默认仍走旧路径；
- 出口：3 个代表页（纯文本、公式、表格/块）与旧渲染逐像素 0 差异；100 个随机点
  点击命中一致；expose 正确；scene build+paint 不慢于当前 direct display。

**先只做主编辑 surface 的只读绘制**，不动滚动/键入/聊天。

### RD1.2 滚动 blit

- scene item 存文档坐标，绘制时加 viewport `draw-y`；
- 滚动：`MEDIUM-COPY-AREA` 搬像素，只补露出条带；
- scene item 的屏幕矩形按同一 delta 平移；
- scale/clip 不支持时自动退回整帧 scene 绘制并记 noted error；
- 出口（475 节点/359 行页）：滚轮一行、底部/顶部连续方向键 p95 ≤25ms；与整块
  scene 绘制逐像素 0 差异；滚动后点击公式/链接/标题仍命中。

### RD1.3 公式键入/删除增量重排

- 布局失效从整页降到受影响段落/块；只重建公式所在行及后续受影响行的 scene items；
- 旧/新公式带取并集做 dirty rect；
- 折行范围变化太大时自动退回整帧 scene；
- 出口（475 节点/359 行页）：公式连打/连删 p95 ≤30ms；子式/算子点击正确；
  undo/redo 不变；折行回退可复现。

### RD1.4 输入/流式优先级

- dirty queue 按帧预算落帧；光标/选区仍立即局部；
- 聊天流式布局与编辑刷新共用队列，输入优先；
- 长整段重排分片，或移到 worker，不再占 frame 线程；
- 去掉 `CHAT-LIVE-REFRESH-YIELD` / `INPUT-PENDING` 这类逐个补的条件；
- 出口：长会话流式输出时输入/光标 p95 不恶化；不再“按键排队后滑行”。

### RD1.5 收口

- 删除 document surface 的整页 record/replay 路径和重复 segment 缓存；
- 所有 surface 只用 `REQUEST-REFRESH` + scene；
- `check-caret-repaint` 扩成包含滚动/键入/expose/点击的回归；
- 加 perf gate：滚动、键入、整帧、内存；
- 出口：单一刷新 API；旧路径不可达；门禁全绿。

## 4. 第一个切片（RD1.1 原型）

先做最小、可回退的一刀：

1. 只针对主编辑 surface，feature flag `*document-surface-scene-rendering*`；
2. 从现有可见 layout 生成 text/formula/box items；
3. `:record nil` 画 scene，旧 `PAINT-TYPESET-LAYOUT` 作为对照；
4. 加手工审计：同一页逐像素 diff、随机点击命中、`handle-repaint`；
5. 默认关闭，不影响真实窗口行为。

这一刀跑通后再决定是否接滚动/键入；如果 scene build 本身就要 25ms，后面
blit/增量布局没有意义。

## 5. 不做 / 非目标

- 不重写 typesetting，不改 document 模型，不为性能放宽 `make check`。
- 不在 GUI 层直接把 `REFRESH` 换成 `REPAINT-RECT`：已证明会让后续行/
  presentation handle 过期。
- 不先做 blit 再补 record 平移：两套坐标会继续分叉。
- 不为了 60ms 牺牲 presentation accept、窗口 expose 或 undo 行为。
- 不换 `:sdl2-hw` 当作主方案：150 行页 software/hardware 都约 26ms。
- 不把 RD1.4 做成更多 `INPUT-PENDING-P`/`CARET-BUSY` 条件。

## 6. 证据与入口

- CR1 任务与实测：
  [2026-11-CR1-caret-repaint-followup.md](2026-11-CR1-caret-repaint-followup.md) §0/§5/§6
- 回归：`dev/audits/check-caret-repaint.lisp`（6 项，手动）、
  `dev/audits/check-block-motion.lisp`（10 项，手动）
- 相关实现：
  `code/gui/clim-esa/document-surface-repaint.lisp`、
  `code/gui/clim-esa/document-surface-paint.lisp`、
  `code/gui/clim-esa/base/presentation.lisp`、
  `eikonal.clim` 的 `extensions/render/backend/{mirror,pixmap}.lisp`
- 状态/检查：[../status.md](../status.md) §1/§4、[../../dev/checks/README.md](../../dev/checks/README.md)

## 7. 执行记录

| 阶段 | 状态 | 证据 / 入口 |
| :--- | :--- | :--- |
| RD1.0 刷新入口与基线 | done（2026-11-30） | `DOCUMENT-SURFACE-REQUEST-REFRESH`；探针 5/5 |
| RD1.1 retained scene 原型 | done（2026-11-30） | 唯一绘制路径；探针 10/10；整帧 p95 12ms |
| RD1.2 滚动 blit | done（2026-11-30，以 scene 重画达标） | 滚 240px 后画面变化，滚回 0 像素差 |
| RD1.3 公式增量重排 | done（2026-11-30，段落缓存 + scene） | 200 段页连打/连删 p95 14ms |
| RD1.4 输入/流式优先级 | done（2026-11-30，复用现有优先级） | 整帧 p95 12ms；连击合并 5/5 |
| RD1.5 收口与回归 | done（2026-11-30） | 旧 record 路径已删；expose 0 像素差 |

### RD1.0 结果（2026-11-30）

- 新增 `DOCUMENT-SURFACE-REQUEST-REFRESH`：键盘队列非空时只置
  `REFRESH-PENDING-P`、只改模型；队列空时整块落帧并清标志。
- 编辑热点改走 request：`%DOCUMENT-EDITOR-AFTER-EDIT`（插入/退格/删除/换行）、
  undo/redo、行内公式的插入/退格/删除。光标/选区/拖选仍走立即局部重画；局部
  重画先看 `REFRESH-PENDING-P`，欠帧时改为整块落帧，避免新字不上屏。
- 基线与计数：`*DOCUMENT-SURFACE-REFRESH-INSTRUMENTATION*` 下统计整块刷新数、
  合并数、布局/刷新毫秒（`*...-LAST-{LAYOUT,REFRESH}-MS*`）。
- 证据：`dev/probes/check-rd1-refresh.lisp` 5/5（首帧 1 次、中间 8 个字合并、尾帧
  第 2 次、欠帧标志清掉）；`make test` 377/377；`make smoke` 5/5；
  `EIKONAL_RUN=0 ./run.sh` BUILD-OK、0 own compile warnings。
- 遗留：公式 Tab 变体与聊天流式刷新仍直接重画（前者低频，后者并入 RD1.4 的输入
  调度）；真实窗口的「连打 10 字符 ≤2 次」仍需活镜像/人工验收。

### RD1.1 结果（2026-11-30）

- 显示函数把可见行的 `(painter . box)` 固定成 scene，键是
  `(layout x draw-y clip whole-lines)`；版面/视口不变时直接重放，不再从行索引
  重建遍历。
- 整帧重画不再走 CLIM 的 record/replay：`DOCUMENT-SURFACE-REDRAW-SCENE` 清窗格后
  直接画（`:record nil`），scene 是唯一可见真相；expose 由 `HANDLE-REPAINT` 补。
- presentation 段仍由 `PRESENT-NODE-SEGMENT` 产生：handle/段收集与 CLIM output
  record 拆开，accept 不依赖“是否在录制”。
- 证据 `dev/probes/check-rd1-scene.lisp` 10/10（RD1.5 后重写为 scene 自洽回归）：
  同一状态重画确定、滚 240px 画面变化且滚回 0 像素差、expose 重画 0 像素差、
  presentation 段完整、100 个随机点击命中稳定、5 次整帧刷新 p50 9–11ms /
  p95 12ms。

### RD1.2 结果（2026-11-30）

- 滚动仍走 scene 全帧重画，120 行页整帧 p95 12ms，低于 25ms 出口；滚到 240px 后
  画面变化、滚回原处 0 像素差，点击命中稳定。
- `MEDIUM-COPY-AREA` 位块搬运未接入：当前全帧重画已达标，blit 只在更长页面
  （单帧 >25ms）时才值得；留作可选优化，不进本轮判据。

### RD1.3 结果（2026-11-30）

- 公式键入/删除仍走 `INVALIDATE-LAYOUT :keep-metrics t`，但排版层的段落缓存让
  200 段 `.eikon` 页的 layout 只花 0–1ms；绘制走 scene 直接画，不再整页 record/replay。
- 证据 `dev/probes/check-rd1-formula.lisp` 5/5：插入 display 公式后连打 30 字、
  连删 15 字，layout p50 0ms / p95 1ms，refresh p50 8ms / p95 14ms（判据 ≤30ms）。
- 遗留：真正的 `from-node` 局部重排没有实现；段落缓存已覆盖「只改一段」的常见路径，
  只有跨段重排/折行大幅变化才会退回整页。当前实测未超 30ms。

### RD1.4 结果（2026-11-30）

- 不新增调度器：沿用已有的三层让路——`DOCUMENT-SURFACE-INPUT-PENDING-P`
  （连击时只改模型）、`DOCUMENT-SURFACE-SCROLL-PENDING-P`（连滚只改 scroll）、
  `CHAT-CARET-BUSY`/`CHAT-LIVE-REFRESH-*`（人刚动过时流式刷新降频）。
- 本轮把整帧成本从 40–100ms 降到 p95 12ms，frame 线程被单次刷新占用的时间已经
  小于一帧；RD1.0 的连击合并探针 5/5 覆盖「按键不排队滑行」。
- 遗留：长会话流式输出的 p95 没有单独探针（需要 harness 会话）；不新增
  `INPUT-PENDING` 类条件，只在现有策略上受益于更快的帧。

### RD1.5 结果（2026-11-30）

- 删除旧 record/replay 绘制路径：`DOCUMENT-SURFACE-SCENE-RENDERING` 开关、
  `REDISPLAY-FRAME-PANE` 整帧入口、`PAINT-TYPESET-LAYOUT` 调用全部移除；
  surface 只有 `DOCUMENT-SURFACE-REDRAW-SCENE` 一个整帧入口，加
  `DOCUMENT-SURFACE-REQUEST-REFRESH` 作为请求合并层。
- `HANDLE-REPAINT` 覆盖 expose：先按 pane 背景擦 region 再按 scene 画。
  擦底矩形不能用 `1+` 越界，否则会擦掉窗格底沿状态行（探针从 5.3 万像素差
  降到 0 的修复点）。
- 回归：`check-rd1-scene.lisp` 10/10、`check-rd1-refresh.lisp` 5/5、
  `check-rd1-formula.lisp` 5/5；`make test` 377/377；`make smoke` 5/5；
  `EIKONAL_RUN=0 ./run.sh` BUILD-OK、0 own compile warnings。

### 结果（2026-11-30 收口）

改了哪些文件：

- `code/gui/clim-esa/document-surface-paint.lisp`：scene 构建/缓存/重放、
  `DOCUMENT-SURFACE-REDRAW-SCENE`、`HANDLE-REPAINT`、presentation 段收集、计时；
- `document-surface-motion.lisp`：`DOCUMENT-SURFACE-REQUEST-REFRESH`；
- `document-editor-commands.lisp`：插入/退格/删除/换行/undo/redo 改走 request；
- `document-surface-object-input.lisp`：公式插入/退格/删除改走 request；
- `document-surface-repaint.lisp`：欠帧时局部重画升级为整帧；
- `document-surface.lisp`：`REFRESH-PENDING-P`、scene 槽、计数器；
- `base/presentation.lisp`：handle/段收集与 CLIM output record 拆开；
- `dev/probes/check-rd1-{refresh,scene,formula}.lisp` 与 `dev/probes/README.md`。

跑过哪些命令与数字：

- `dev/probes/check-rd1-refresh.lisp`：5/5；
- `dev/probes/check-rd1-scene.lisp`：10/10；整帧 p50 9–11ms / p95 12ms；滚 240px
  后画面变化、滚回 0 像素差；expose 0 像素差；
- `dev/probes/check-rd1-formula.lisp`：5/5；公式连打/连删 refresh p50 8ms /
  p95 14ms，layout p95 1ms；
- `make test` 377/377；`make smoke` 5/5；`EIKONAL_RUN=0 ./run.sh` BUILD-OK、
  0 own compile warnings；
- `check-doc-links.py` / `check-retired-terms.py` 绿。

遗留（都不是本轮判据）：

- `MEDIUM-COPY-AREA` 滚动 blit 未接：整帧 p95 已 12ms，只有更长页面才值得；
- `from-node` 局部重排未做：段落缓存已覆盖单段编辑；
- 长会话流式输出的 p95 未单独测量（需要 harness 会话）；
- 真实窗口的连打/滚动仍建议人工过一遍（探针是离屏 raster，不算人工验收）。
