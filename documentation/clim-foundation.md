# CLIM 作为 GUI 根基：所有权与切片

> 状态：current；最后核对：2026-12-14（2026-12-14 并入原 clim-fork.md 的锁点/本地改动/冒烟；
> 2026-12-08 起 CG1）。这是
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

## 4. fork 锁点与本地改动（F5，原 clim-fork.md，2026-12-14 并入）

> 状态：current；最后核对：2026-12-11（CG4.0/CG4.6 收口）。`eikonal.clim` 是编辑器依赖的 CLIM fork；本文记录
> **锁在哪个 commit、本地改了什么、最小冒烟怎么跑、跟不跟上游**。基线事实以
> `COMPATIBILITY.md` 的「三份 checkout」表为准，本文不复制 commit 号以外的数字。

### 0. 一句话

`eikonal.clim` 是 **McCLIM 的单后端裁剪 fork**，改名/精简后**不打算合回上游**；
上游变更只在「明确收益 + 冒烟通过」时手动 cherry-pick，不跟分支。

### 1. 锁点

- 人工核对基线：`93766bc`（2026-12-03；`COMPATIBILITY.md` 同一行）。
- 当前开发树 HEAD 以 `git -C ../eikonal.clim rev-parse --short HEAD` 为准（2026-12-11 时
  `23ad686`；2026-12-10 的能力矩阵/测试计数提交 `f6a578d` 之下含
  `ab01c6b` 的 CG2.1 accept/focus 与 pointer dispatch 修复、`cd05178`、CG1.6
  manual rack、CG1.5 event queue/pointer context）。
  `dev/deps.sexp` 的 pin 在 CG4.0/CG4.6 已从 `7ba3cac` 前进到 `f6a578d`，2026-12-11
  又随 `make pin` 前进；HEAD 与 pin 是否相等读 `check-compatibility.py`，本文不再抄。
- 核对方式（只报告，不判定）：

  ```sh
  python3 dev/probes/check-compatibility.py
  # eikonal.clim 行会显示 baseline 与 HEAD 的差；不相等是信息，先决定是否重跑探针
  ```

- 换锁点（cherry-pick、手动修、重新裁剪）之后必须：更新
  `COMPATIBILITY.md` 的 `eikonal.clim` 行 → 跑上面的探针确认 `same` → 跑
  §3 的最小冒烟 → 在本文 §2 记一行改了什么。

### 2. 本地改了什么（按类分组）

从 fork 快照（`7ee8af1 Standalone McCLIM fork`）以来的提交数与内容用
`git -C ../eikonal.clim rev-list --count 7ee8af1..HEAD` / `git log` 读（2026-12-11
时为 121 个），主要五类：

| 类别 | 代表提交 | 内容 |
| --- | --- | --- |
| 改名 / 裁剪 | `de678a2`、`7905ad5`、`3e95bca` | 系统/包统一 `eikonal.clim*`；删无消费者的后端与兼容 alias |
| 收编 cl-sdl2 | `7c94e48` | SDL2 绑定并入 `sdl2/`（系统 `eikonal.sdl2`），不再有独立 checkout |
| SDL2 后端 / 事件 / graft | `320c25f`、`049e365`、`56a2de1`、`59303d9` | teardown 竞态、事件循环、修饰键逻辑字符、ungraft 后重画放弃 |
| 字体 | `76124b2`、`d60261d`、`e2632fb`、`b1b99a1` | FreeType（CFF/OpenType CJK）与 zpb-ttf 兜底、`:bold-italic` 别名、位图通道归一化 |
| 输入法 / 文档 | `72d4c0b`、`b4d41af`、`8da783a` 等 | 把 caret 位置交给输入法、应用自绘 composition；上游文档打包进 archive |
| accept / 输入编辑 | 2026-12-08 CG1.0 | 迷你缓冲的自研副本曾调用已不存在的 `CLIMI::HANDLE-EMPTY-INPUT`（被误诊成“CLIM accept 不可用”）；改用同文件里的本地宏，并用 16 项探针验证 `accept 'integer` 在扩展输入流上可用、公共封装已导出。见 [clim-foundation.md](clim-foundation.md)。 |
| 帧几何（2026-12-11） | 2026-12-11 工作树 | `LAYOUT-FRAME` 不给尺寸时，对已 graft 的 frame 按窗口现有尺寸排，不再把顶层 sheet resize 成 `compose-space` 的首选尺寸（旧行为让 sheet 比窗口高，SDL2 后端整帧缩到窗口，1px 弧/光标被重采样吃掉）；`COPY-TEXTURE-TO-OUTPUT` 检测到 texture > window 时 warn 一次，不静默吞掉。见 bug ledger `documentation/archive/2026-12-archive-batch16.tar.gz` 包内 `2026-12-11-gui-frame-geometry.md`。 |
| accept / 焦点 / 布局 | `90f79b1`、`cd05178`、`44a064f`、`a576a20` | CG2.1：`stream-input-wait` 把 pointer press 先交给 input context、`stream-read-char` 不再丢 pointer handler；`with-input-focus` 在 input context 活动时锁键盘焦点。`44a064f` 收尾 accept/focus 与 pointer 分派；`ab01c6b` 只更新 README 测试计数，`f6a578d` 更新能力矩阵与计数。CG1.6：`manual-hrack/vrack-pane` 作为 split 的 placement adapter。 |

更细的逐条提交用 `git -C ../eikonal.clim log --oneline` 读，不在这里复制。

### 2.1 ESA 收编（CG1.7）

原 `eikonal/esclados/` 的 12 个模块（utilities、info-pane、pane、buffer、
command-table-manipulation、minibuffer、command-parser、command-processing、
keyboard-macros、frame、standard-key-bindings、top-level）已搬到本仓的
`esa/`，包名统一为 `eikonal.clim.esa.*`；`eikonal` 仓不再有 `esclados/`。
`esa/eikonal.clim.esa.asd` 是**一个**系统，按原顺序装入 12 个模块的 30 个文件
（不再有模块级 `.asd`），并带 `eikonal.clim.esa/tests`；ESA 只依赖
`eikonal.clim`，eikonal 侧只依赖 `eikonal.clim.esa`。

### 3. 最小冒烟

**窗口栈冒烟（离屏，5 项）**：

```sh
make smoke     # SDL_VIDEODRIVER=offscreen；frame 起、开/插入/撤销/存回盘上
# @@@ SMOKE-OK，5 项 0 失败
```

2026-12-03 实测：`SMOKE-OK`（5/5）。这是唯一需要窗口栈的检查，不进 `make test`。

**纯加载冒烟**（没有 SDL 的机器）：

```sh
sbcl --non-interactive --load dev/bootstrap.lisp \
  --eval '(ql:quickload "eikonal.clim" :silent t)'
```

### 4. 决定：冻结，不跟上游

- 树已改名/裁剪，与上游 McCLIM 的分支差异是**结构性的**，合并回上游或定期 rebase
  都会把改名/删模块重新翻出来；收益是零（没有第二个消费者）。
- 上游修 bug 时按「明确收益 + §3 冒烟」手动 cherry-pick；cherry-pick 的提交在 §2
  表里补一行，不引入上游分支。
- `sdl2/` 是 vendored fork，同样不单独立 checkout；换绑定版本等同于换锁点。

### 5. 相关

- 基线表：[../COMPATIBILITY.md](../COMPATIBILITY.md)
- 当前能力矩阵：`../eikonal.clim/documentation/clim-capabilities.md`
- 架构取舍：[architecture.md](architecture.md) §1.4

## 5. 相关

- 任务文件：[batch5 归档](archive/2026-12-archive-batch5.tar.gz) 内的
  `2026-12-CG1-clim-foundation.md`
- CLIM 能力清单：`eikonal.clim/documentation/clim-capabilities.md`
- 文档/交互模型：[document-model.md](document-model.md)、
  [interaction-state.md](interaction-state.md)
