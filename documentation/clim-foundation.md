# CLIM 作为 GUI 根基：所有权与切片

> 状态：current；2026-12-08 起（CG1）。这是
> [batch5 归档里的 CG1 任务文件](archive/2026-12-archive-batch5.tar.gz)
> 的面向读者摘要；切片细节、拥有文件与逐条证据只在任务文件里维护。

## 0. 一句话

`eikonal.clim` 是个人 fork，不追上游；**CLIM 是 GUI 的根基**。应用不再另起一套
显示/交互/输入/布局机制：能用 CLIM 的关注点就回 CLIM，`eikonal` 只留 domain
（document 模型、排版、编辑语义、聊天协议）。

## 1. 判据

旧判据是“有没有第二个消费者”，它让很多 GUI 机制留在应用里（只有一个消费者
也得自己维护）。CG1 改成：

- **是不是 GUI 机制？** presentation / output record / `redisplay` / `accept` /
  input context / `accepting-values` / `menu-choose` / `notify` / layout protocol /
  gadget / minibuffer —— 是就归 `eikonal.clim`（或 `eikonal.clim.esa`）。
- **是不是 domain？** document 节点、断行/段距、编辑命令语义、聊天协议 —— 留在
  `eikonal`。

## 2. 每个关注点一个可写真相

| 关注点 | 可写真相 | 允许的只读派生 | 禁止的第二真相 |
| :--- | :--- | :--- | :--- |
| 文档内容 | document 节点树 / buffer | 排版、导出模型 | 第二份正文 |
| 版面 | typeset layout | line index / box / 段落缓存 | 手写 pane 坐标 |
| 显示 | CLIM output record tree | 屏幕像素、line index / box | 第二棵记录树 / 段矩形表；旧 scene 路径已于 CG3.2 删除 |
| 交互 | presentation record | 候选高亮 | 自研段命中 / pending kind（块点击的 caret 仍按事件坐标定位，见 CG1.5） |
| 焦点 | input context + focused sheet | 命令表选择 | 全局 focus 标志 / 按帧切表 |
| 窗格几何 | pane tree + space requirement | frame layout | 手动 `sheet-region`（CG4.4 正式例外：`%PLACE-WINDOWS` + manual rack） |
| 光标 | `view-state-caret` | buffer point / caret rect | GUI 直写 point |

缓存只能由 owner 的变更事件失效；不导出 writer；跨层不反向写。

## 2.1 投影运行时所有权（CG6，2026-12-12）

CG6 的前提：`eikonal.clim` 是**懂 projection 生命周期**的 GUI 库，不是懂 document 的
GUI 库。CLIM 只认 opaque position / region / revision / role；document/cursor 的语义
留在 `eikonal.document` / `eikonal.focus`。三份任务页（CG6/UC1/FM4）的 ownership 表
必须一致，改边界时三份一起改。

| 机制 | 唯一 owner | CLIM 入口 | eikonal adapter |
| --- | --- | --- | --- |
| damage 队列 / repaint / paint lock | **CG6** | `damage-sheet`、`queue-repaint`、`repaint-sheet-region`、`repaint-region`、`flush-damage`、`with-pane-paint-lock` | CG6.1：`document-surface-repaint.lisp` 只入队/消费 |
| projection 生命周期 | **CG6** | `projection-pane-mixin` + `projection-*` 泛型 | 泛型 CG6.2；document 几何由 UC1.6 的 `document-focus-view` 接上 |
| decoration 层（caret/selection/preedit） | **CG6** | `decoration-record`、`note-decoration`、`clear-decoration`、`invalidate-decoration`、`pane-decorations` | 机制 CG6.3；eikonal caret 迁移在 UC1.6 后 |
| interaction target | **CG6** | `interaction-target`、`dispatch-target-gesture`、`dispatch-interaction-target` | 分派 CG6.4；命中几何归 UC1.5/UC1.6 |
| sheet/input focus API | **CG6.5** | `activate-sheet-input-focus`、`deactivate-sheet-input-focus`、`current-input-focus` | 调用点迁移归 FM4 F4.4/F4.6 |
| document 节点/内容、cursor/selection/goal | **UC1** | 不进入 CLIM | `eikonal.document` / `eikonal.focus` |
| focus-context 树、binding、active-path | **FM4** | 不进入 CLIM | `eikonal.focus` |

**一个机制一个写者**：damage 只有一个队列（`queue-repaint`/`damage-sheet` 都进
`%queue-damage`）、repaint 只有 `repaint-sheet-region`、decoration 只有一层、
focus 只有三个公共 API。CLIM 不新增 document/focus 类型；`eikonal.focus` 仍
`:depends-on ()`。

## 3. 切片状态

| 切片 | 内容 | 状态 |
| :--- | :--- | :--- |
| CG1.0 | 解除 accept 误诊 + 公共面（internals → 公共封装） | **完成（2026-12-08）** |
| CG1.1 | 迷你缓冲 = `accept` / input editing / 补全 / 历史 | 完成（accept/补全/initial/历史/删副本/M-x 回落 + smex 补全/浮层） |
| CG1.2 | 对话框 = `accepting-values` / `menu-choose` / `notify` | 完成（ASK-PANE、字段/校验/timeout/chooser、notify/menu、dired/themes/restart/questions/packages 迁移） |
| CG1.3 | document = output record / presentation / `redisplay` | 完成（带偏差）：块/高亮记录、record 树与 `updating-output`、小文档默认 record；大文档曾走 scene（CG3.2 已删除该分支）。2026-12-09 起 scene 全帧也记 block 与 text presentation（只记盒子不重放）；坐标对照 record：block 完全一致，text 多出的是代码块行且都落在块盒内（check-scene-presentation-coords 5/0） |
| CG1.4 | 聊天 = record / 增量 `redisplay`（依赖 CG1.3） | 完成（带偏差）：转录 record path、块级 updating-output；消息级 cache/持久 history 未做 |
| CG1.5 | input context / 命令循环（依赖 CG1.1+1.3） | 完成（CG2.1 补齐）：共享 event queue、pointer-only context、真实 SDL 左键块/文本 translator 与右键块边框 `describe-block`；surface CLIM `accept`、C-g 取消/焦点锁、M-x 节点参数已验收，自研 `presentation-accept` 已删除。点击 translator 用同一次事件的坐标定位 caret，presentation 身份用于 accept/describe；大文档的块 accept 也成立（`check-surface-accept` 10/0）。拖拽 translator 仍未单独验证 |
| CG1.6 | 布局 / pane / gadget | 完成（带偏差）：split/close/rotate/分隔条/滚动条/任务按钮探针通过；`%place-windows` 保留为 manual rack 的 placement adapter |
| CG1.7 | `esclados` 收编为 `eikonal.clim.esa` | 完成（单系统 + `/tests`、包名统一；清理项归其他切片） |
| CG6.0 | 边界/基线/探针台账/fake list view | 完成（2026-12-12）：ownership 表、`check-clim-boundary.py`、fake list view（`check-clim-projection`） |
| CG6.1 | 唯一 damage 队列 + paint lock | 完成（2026-12-12）：`queue-repaint` 实现、`damage-sheet`/`repaint-sheet-region`/`flush-damage`、eikonal 局域重画迁到 CLIM；`check-clim-damage` 12/0、`check-clim-repaint-contract` 11/0 |
| CG6.2 | projection-pane 泛型/生命周期 | 完成（2026-12-12）：`check-clim-projection` 18/0；UC1.6 的 `document-focus-view` 已接上，`check-projection-total` 7/0 |
| CG6.3 | decoration 层 | 完成（2026-12-12）：`check-clim-decoration` 10/0；eikonal caret/selection 已迁 decoration（content history 0 条），`check-caret-records` 16/0、`check-caret-roles` 13/0 |
| CG6.4 | interaction target | 完成（2026-12-12）：`check-clim-interaction` 11/0；eikonal `projection-hit-test` 返回 target，指针分派走 `dispatch-interaction-target`，`check-interaction-target` 9/0 |
| CG6.5 | focus routing API | 完成（2026-12-12，CLIM API）：`check-clim-focus-api` 8/0；eikonal 调用点归 FM4 |
| CG4.0–4.6 | retained content / 增量 / 浮层 / 布局 / 设备字体收口 | **完成（带偏差，2026-12-10）**：页窗口 retained content（735KB scroll p95 61→11ms warm）、光标/选区记录独立、overlay adapter 记录泄漏修复、manual rack 正式例外、字体多级链；偏差：50 字 ≤2 块未达成、overlay 非独立 pane、图片仿射/device recording/拖拽未做。见 [batch8](archive/2026-12-archive-batch8.tar.gz) |
| CG3.0–3.5 | 单一显示真相：document surface 只留 output record | 完成（带偏差，2026-12-10）：装饰盒类型化、record-only、scene/cutoff/变量删除；retained record 原型回退，跨帧增量与独立 overlay pane 未做。见 [2026-12-CG3-clim-single-truth.md](archive/2026-12-archive-batch10.tar.gz) §9 |

CG4.4（2026-12-10）决定：**不修 CLIM hrack，把 manual rack 写成正式例外**。
`manual-hrack-pane`/`manual-vrack-pane` + `%PLACE-WINDOWS` 是 editor split 的唯一
placement adapter；只有这一处写 `sheet-region`，其它代码不得再手摆窗格。现有
split/close/rotate/分隔条探针（CG1.6）继续覆盖行为；CG4.4 没有新增专门的
`check-hrack-space` 探针（离屏 frame 里 pane 的 region 在首帧前是 0×0，直接量
不可靠），改用「文档声明 + 代码唯一入口」约束。

CG1.6 的 `%PLACE-WINDOWS` 2026-12-09 复测：CLIM 自己的 `hrack-pane` 在 editor
frame 里只把两个 child 放到 (100,0)/(0,0)，region 仍是 100×100，不按可用宽/高分配；
`manual-hrack-pane`/`manual-vrack-pane` + `%PLACE-WINDOWS` 因此仍是必要的
placement adapter，删除它需要先重做 split pane 的 space requirement 与顺序，
不是删一行。

CG1.0 的验收：`dev/probes/check-minibuffer-accept.lisp` 16/0；eikonal 源码里的
`eikonal.clim.internals::` 从 18 处降到 0（CG1.6 收进 clipping-slot-pane，
2026-12-08 又用公共命令元数据包装清掉最后几处 `climi::`）；
`CLIMI::HANDLE-EMPTY-INPUT` 的失效调用已随 accept 副本一起删除。

## 4. 相关

- 任务文件：[batch5 归档](archive/2026-12-archive-batch5.tar.gz) 内的
  `2026-12-CG1-clim-foundation.md`
- fork 锁点与本地上游差异：[clim-fork.md](clim-fork.md)
- CLIM 能力清单：`eikonal.clim/documentation/clim-capabilities.md`
- 文档/交互模型：[document-model.md](document-model.md)、
  [interaction-state.md](interaction-state.md)
