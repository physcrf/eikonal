# document-first 全量迁移与 typesetting 子系统规划

> 状态：design；最后核对：2026-10-30（T1–T7、T9a/b 完成；T8 删了兼容层，剩聊天旧窗格
> 与 fundamental view/syntax）。
>
> 2026-10-29 修订：line view 去留提升为 D1 决策；T5 拆成只读 surface / 可编辑消费者 /
> 主聊天 surface 三个任务；T9 拆成 API/盒协议与分页/块盒两段；API v6 明确归 T9a；
> 波次集成门禁加入 `make packages` / `make workspace`。
> **D1 已决（2026-10-29）：A 只读源码视图。** T7 按 2–3 轮、T8 按 2–3 轮执行；
> B 的 4–5 轮路径不启用。
>
> 本文回答一个工程问题：**eikonal 如何把编辑面全量迁到 document，并在 core 里长出
> 一个自己的 typesetting 子系统。** 阶段、退出条件、审计和风险写在这里；能力状态仍
> 只在 [status.md](status.md) 维护，变更摘要只在 [../CHANGELOG.md](../CHANGELOG.md)
> 维护。
>
> 与 [roadmap.md](roadmap.md) 的关系：roadmap 保留不随时间变的目标骨架（§1）、
> 不变量（§2）、数据真相（§3）与 mode 能力模型（§4）；阶段与任务由本文与
> [tasks/README.md](tasks/README.md) 接替（旧 A–G 阶段在 2026-10-28 压缩掉，
> 需要时看 git 历史）。
>
> 相关：[document-model.md](document-model.md)、[architecture.md](architecture.md)、
> [roadmap.md](roadmap.md)、[mode-system.md](mode-system.md)、
> [tasks/README.md](tasks/README.md)。

## 0. 一句话

**document 是唯一编辑面；backend 只是存储；所有版面由一个不依赖 CLIM 的
typesetting 子系统算出来，surface 只负责画和命中。**

三条核心决策：

1. **document 是唯一编辑面。** 命令层只调 `session-edit`（已存在，
   [document-session.lisp](../code/base/document-session.lisp)）。`:tree` 后端的节点
   就是真相；`:buffer` 后端的 Cluffer 只保留"高效文本存储 + 逐行 diff"的职责，
   不再是第二套编辑 API，不再承载 analyzer、decorations 与行视图。
2. **投影必须增量、身份稳定。** 现在的 buffer→document 投影每次调用都重建整份节点
   表（[document-adapter.lisp](../code/base/document-adapter.lisp) 的
   `buffer-document-nodes`），`document-node-at` 又调它一次。这既让点击成本是
   O(全文)，也让任何按节点身份做的缓存拿不到稳定的键。投影层必须先改成"按行缓存节点
   对象、未改行复用"；实现形态是 Cluffer 的"文档视图"组件（§3.9.1 方案 B）。
3. **`eikonal.typesetting` 归 eikonal 自己（已定 2026-10-28）。** 新子系统负责通用
   排版：盒模型 + 度量 + 断行 + 流式排版 + 查询。现有 TeX 数学引擎整体并入
   `../eikonal.math/`（那里已有 `eikonal.math.typesetting` 的私有拷贝），核心目录
   删除；数学与文本的互操作走**盒协议**，不共享代码。具体迁移清单见 §3.8。

## 1. 目标形态

```text
                     ┌──────────────── eikonal.typesetting ────────────────┐
 eikonal.document    │  metrics backend（CLIM / 测试桩）                    │
 节点序列（唯一编辑面）│      ↓                                              │
   text-run          │  measure-run → item offsets → 断行 → flow → layout   │
   line-break        │      ↓                                              │
   inline-object ────►  typeset-node 扩展点（公式 / 图片 / 表格块）          │
   block             │  layout：盒树 + 索引（无 CLIM、无 buffer、无 analyzer）│
   annotations       └──────────────────────┬──────────────────────────────┘
                                           │ layout（盒 + 索引）
                     ┌─────────────────────▼─────────────────────────────┐
                     │ document surface（CLIM）                           │
                     │  paint-box / caret / selection / hit-test / scroll  │
                     └─────────────────────┬─────────────────────────────┘
                                           │ session-edit（事务）
                     ┌─────────────────────▼─────────────────────────────┐
                     │ backend：:tree（document 真相） / :buffer（存储）    │
                     └───────────────────────────────────────────────────┘
```

不变的四条（沿用 [roadmap.md](roadmap.md) §2.1）：document 是编辑面；view state 不进
document；所有编辑是事务；mode 是能力边界。本文只补充第五条：

5. **版面是 document 的纯函数。** `layout = f(节点序列, 注解, 宽度, 样式上下文, 度量版本)`，
   加一份可丢弃的增量状态；绘制、命中、光标都从 layout 读，不回头量字。

## 2. 为什么现在做：2026-10-28 的实测

审查（同日的文字排版审查）用无头光栅流量到的事实，是本规划的工程约束。测量方法：
在 `eikonal.clim.raster-image` 的流上按 `replay-output-record` 的 measure/draw 循环
逐项计时，并对 `invalidate-layout-tops` 做"运行时改实现再测"的对照；绝对毫秒随
机器与后端变化，看缩放关系即可。

| 场景 | 现状 |
| --- | --- |
| 20000 行文件里键入一个字符 | 约 2.7 s（每次按键把 prefix 扩到全文，`invalidate-layout-tops` 每次移动都全表扫 `metric-table`） |
| 5000 行文件里键入一个字符 | 约 175 ms |
| 5000 行底部跳回顶部 | 约 74 ms |
| 120 条聊天消息一帧（`draw-document`） | 约 350 ms；240 条约 700 ms |
| 120 条聊天消息一次版面（11 040 次文本度量） | 约 35–40 ms |
| 1000 行文档，每行 3 条注解读 | 约 248 ms（无注解 9 ms） |
| 4000 字符未折行文本框点右端 | 约 451 ms（逐前缀量宽，O(n²)） |

这些数字不是"调参能救"的量级：**根因是布局没有独立的增量模型**——每次按键为了求总高
把 prefix 扩到全文，绘制每帧重排全篇，注解每次全表扫描。把它们修好，靠的是一个有
缓存键、有脏区间、有累计索引的 typesetting 子系统，而不是继续在 view 里打补丁。

2026-10-29 复核：以上代码路径（`invalidate-layout-tops`、`document-surface-layout`、
`draw-document`、`layout-document`、`document-adapter`）在 rebase 到 `ff1677e` 后没有
变化，数字仍成立；行号与逐项证据见 [tasks/README.md](tasks/README.md) §7。

## 3. `eikonal.typesetting` 子系统

### 3.1 职责

只做排版：

- 把 document 节点序列量成盒树（行内盒、行、块、垂直流）；
- 断行、基线、间距；
- 用索引回答 caret / 命中 / 视口 / 选区几何；
- 增量失效与重排。

**不做**：绘制、CLIM、buffer、analyzer、命令、主题查找（样式由调用方解析好后传入）。

### 3.2 数据模型

```lisp
(defstruct box  width height depth)                  ; 所有可排版的原子
(defstruct text-box
  (string "") (style) (ink) (offsets #())            ; offsets：每个 item 的 x
  (node-index 0) (start 0) (end 0))
(defstruct hbox (children '()))                      ; 行内序列（含 glue / kern / rule）
(defstruct vbox (children '()))                      ; 垂直流（行、块、间距）
(defstruct glue width stretch shrink (stretch-order) (shrink-order))
(defstruct kern width)
(defstruct rule width height depth)
(defstruct line-box (boxes) (ascent) (descent) (node-first) (node-last))
(defstruct layout (lines #()) (flows #()) (index) (width) (height) (revision))
```

- 每个盒子都带 `(node-index, start, end)`：绘制与命中**永不回头问 document**。
- `text-box` 自带逐 item offsets（沿用 fundamental view 里已被验证的设计），
  caret / 命中二分，不再量前缀。
- `line-box` 自带 ascent/descent：行内混排公式或图片时基线对齐靠它，绘制不二次度量。
- hbox/vbox/glue/kern 与 TeX 引擎同名是刻意的：将来数学盒可以直接嵌进行内盒。

### 3.3 度量后端

```lisp
(defgeneric measure-run (metrics style string)
  ;; → (values width ascent descent advances)
  ;; ADVANCES 是每个 item 的步进向量；等宽/单字体后端可返回 NIL，由 offset 均分。
  )
(defgeneric style-ascent (metrics style))
(defgeneric style-descent (metrics style))
(defgeneric style-height (metrics style))
```

现状每字符一次 `with-drawing-options + stream-string-width`（实测约 3.2 µs/字符，
2000 字符行约 6.7 ms）。改成"一次量整段 + advances"，由后端内部按 `(style, char)`
记忆化；前端仍按段绘制，位置用 advances，**逐字符命中精度不变**。

后端实现：

- `clim-metrics`：包住 `stream-string-width` / `text-style-ascent` 等，供 GUI 用；
- `fixed-metrics`：测试桩，字符宽/行高查表，供几何快照与无头审计用。

### 3.4 排版流水线

```text
document 节点序列
  ├─ inline 段：text-run / inline-object / line-break
  │    → 逐节点 typeset-inline（text-box / object box）
  │    → 段落断行（贪心；CJK 逐字、拉丁按空白/连字符；可选 Knuth-Plass）
  │    → line-box（ascent / descent / 基线）
  └─ block：typeset-block（可递归；块内段落用同一套断行）
       → vbox + 块间距
  → layout + 索引（行顶前缀和、节点→行区间、viewport 二分）
```

断行策略第一版只做贪心，与现有 `wrap-segments` / `%layout-push-chunk` 的行为对齐；
Knuth-Plass 已以 `:line-break :optimal`（DP 最小化非末行余量平方和，空白/CJK/
对象断点）落地并带测试，默认仍贪心，等视觉验收后再决定是否切换；两端对齐、
连字符仍未做。

### 3.5 增量与缓存

- **测量缓存**：键 = 节点对象身份（节点不可变）+ 文本样式 + 宽度 + 度量版本。
  依赖 §4 P1 的身份稳定投影。
- **段落缓存**：键 = `(首个节点, 末个节点, 宽度, 样式)`；只重排受影响的段落。
- **累计几何**：行/块的 top 用前缀和 + Fenwick 树，高度变化后更新 O(log n)，
  不再"丢了 tops 就从该行累加到末尾"。
- **脏区间**：document 事务报告 `[first, last]` 变更节点，`layout-invalidate` 只丢
  这一段及其后的累计量。
- **追加式文档**（聊天 / 帮助）：新块独立排版，旧块缓存命中；每次流式 token 的成本
  从"整篇重排"降到"一条消息 + O(log n)"。

### 3.6 对外 API

```lisp
;; 纯函数（可无头测试）
(defun typeset-document (document metrics &key width style-context from-node)
  ;; → layout
  )
(defun layout-invalidate (layout from-node &optional to-node))
(defun layout-invalidate-all (layout))

;; 查询（O(log n)）
(defun layout-line-at-y (layout y))
(defun layout-boxes-in (layout y0 y1))          ; 视口绘制
(defun layout-caret (layout position))          ; → (values x y ascent descent)
(defun layout-position-at (layout x y))         ; → (values node-index offset)
(defun layout-selection-rects (layout range))

;; 扩展点：包给自定义节点提供盒（公式、图片、表格块）
(defgeneric typeset-node (node context))

;; 绘制：GUI 侧实现，子系统不认识 CLIM
(defgeneric paint-box (painter box))
```

不变量（写进审计）：

- 同一输入 + 同一度量版本 → 同一 layout（可重复）；
- 增量重排的结果与"从零重排"逐盒相等（属性测试）；
- 所有查询都在 `O(log n + 结果数)`，不含 O(全文) 的度量；
- `paint-box` 不得调用度量接口（盒子已带几何）。

### 3.7 测试与门禁

- **几何快照**：固定度量桩，逐值钉住行盒宽高、行内 offsets、基线（沿用 TeX 引擎
  snapshot 的做法）。
- **增量等价性**：随机编辑序列后，增量 layout 与全量 layout 逐盒比较
  （`cl-quickcheck` 已在 typesetting 测试里用过）。
- **shadow 对照**：P2/P3 期间同时跑旧实现（fundamental view 的 `line-layout-for` /
  `layout-document`）与新引擎，比较每个文本框的 `(x, y, width, ascent, descent)`，
  差异进审计、清零后才允许切换。
- **基准**：`dev/bench/typeset-bench.lisp`（手工）+ `dev/audits/check-layout-perf.lisp`
  （阈值进 `make audit`）
  （不进 `make check`，避免日常门禁变慢）。

### 3.8 命名与 TeX 引擎的去向（已定）

**决定（2026-10-28）**：TeX 数学引擎并入 `../eikonal.math/`；`eikonal.typesetting`
这个名字归核心的通用排版子系统。

迁出要做的事：

- **源码**：`eikonal/typesetting/src/` 与 `../eikonal.math/typesetting/` 合并成一个
  `eikonal.math.typesetting`，消除逐字节拷贝。
- **测试**：`eikonal/typesetting/test/` 与 `dev/tools/run-typesetting-tests.lisp`
  一起搬；给 `eikonal.math` 加 `:in-order-to ((test-op ...))` 和测试系统。
- **引用**：`README.md`、`MIGRATION.md`、`STYLE.md`、`documentation/architecture.md`、
  `documentation/rich-text.md`、`dev/README.md` 里"`eikonal.typesetting` = TeX 引擎"的
  说法全部改成 `eikonal.math.typesetting`。归档文档（`documentation/archive/`）不追改，
  靠归档横幅说明。
- **审计**：`check-rich-text-framework` 里两条"核心不加载 `eikonal.typesetting`"的
  断言要改成"核心不加载 `eikonal.math` / `eikonal.math.typesetting`"——新子系统一进
  核心，旧断言就会误报。
- 新子系统再启用 `eikonal.typesetting`（目录 `code/typesetting/`）。

数学与文本的互操作：短期用现有 `inline-object` 协议（`inline-object-metrics` 报
width/ascent/descent）；中期由 `eikonal.math` 提供 `typeset-node` 适配器，把 TeX
盒转成 `box`；远期若需要公式参与正文断行，再由本子系统定义共享盒协议。
依赖方向始终是 `eikonal.math → 协议`，不是 `eikonal.math → 引擎`。

### 3.9 Cluffer 的职责与去留边界

Cluffer 是 Robert Strandh（Bordeaux）的"编辑器缓冲区 CLOS 协议"库（论文 *A CLOS
Protocol for Editor Buffers*，FreeBSD 许可），**不是**排版库，也不是 UI。它提供两层
抽象、两套协议：

- **buffer 层**（行序列）与 **line 层**（单行）；行是 item 向量，没有换行符，
  只有行序列；
- **edit protocol**：`insert-item-at-position` / `delete-item-at-position` /
  `split-line-at-position` / `join-line`，设计目标是微秒级；
- **update protocol**：`cluffer:update` 带时间戳，把每行报告为
  sync / skip / modify / create，供 redisplay 增量更新。

eikonal 现在用它做五件事：

1. **文本存储**：`standard-buffer` 是行平衡树（`find-line` 为 O(log n)），行是
   gap buffer（open-line）或紧凑向量（closed-line）。
2. **光标模型**：`cluffer:cursor` 挂在某行上、带 item 下标；`edit:point` 就是它，
   `cursor-position` / `line-number` / attach / detach 是全编辑器共用的位置模型。
3. **编辑原语**：所有修改（打字、删除、粘贴、大小写、缩进）最终落到上述四个原语；
   undo 正是在这四个上挂 `:around` 记录的（见
   [undo.lisp](../code/base/undo.lisp) 文件头）。
4. **任意 item**：一行里的 item 不一定是字符；公式/图片作为"一个 item"放进行，
   光标按一个 item 移动。
5. **变更通知**：`cluffer:update` 是 `fundamental-syntax` analyzer 的唯一输入源，
   也就是当前增量重画的起点。

它**不**负责：版面、度量、断行、语法、命令、装饰（eikonal 自己实现）、document
模型、撤销策略（eikonal 自己实现）。

迁移后的边界：

- 保留为 `:buffer` 后端的实现细节——文本存储、编辑原语、行级变更通知、item 向量；
- 光标与 (line, column) 退到"文档视图"内部（§3.9.1），对外只暴露 document position；
- 装饰与 analyzer 由 document 注解与投影层取代，Cluffer 不再参与显示。

若要做到"零 Cluffer"，需要自己实现行树 + gap buffer + 行级变更通知 + 四个编辑原语
+ 光标，等价于重写 Cluffer，本文因此推荐保留。这个取舍见 §3.9.1。

#### 3.9.1 地基选项（决定 2026-10-28）

把 Cluffer 当地基，有三种做法：

| 方案 | 改什么 | 代价 | 结论 |
| --- | --- | --- | --- |
| A. 现状计划：Cluffer 不动，投影散在 `code/base` | 无 | 投影与 Cluffer 分离，坐标换算散在适配器 | 可行，不最内聚 |
| **B. Cluffer 作地基（采用）**：数据结构不动，投影作为它的"文档视图"组件 | 新系统 `eikonal.cluffer.document`；必要时 1–2 个只读钩子 | 比 A 多 0.5–1 轮 | **采用** |
| C. 把 Cluffer 改成文档树：行 → 节点树，gap buffer 挪到 text-run 叶子 | 行、光标、update、`text-editing` 全部重写 | 8–12 轮；丢掉已测试的编辑/更新代码；块嵌套另做 | 不做 |

不做 C 的四个理由：

1. **行是 Cluffer 的中心抽象，而 document 里没有"行"这个结构**：换行是节点，行是
   排版产物；把行拿掉之后，它已经不是 Cluffer 了。
2. **文档有嵌套块，Cluffer 是扁平的行序列**；把块拍平成带标记的行，正是 roadmap
   警告过的做法。
3. **高效编辑靠字符级 gap buffer**：item 换成 text-run 节点后，在 run 中间打一个字
   要切串、换整个 item，失去摊还 O(1)；要保持快，叶子仍是字符 gap buffer、节点是
   它上面的树——那是新结构，不是改 Cluffer。
4. **`cluffer:update` 正是增量投影最需要的输入**（行树按子树 `max-modify-time` 剪枝，
   O(改动数 · log n)），重写等于把它重新实现、重新测试。

B 的形态：

- Cluffer 的 upstream 文件**不动**（才能继续合并上游修复），保留文本存储、四个编辑
  原语、光标、行级变更通知；
- 新系统 `eikonal.cluffer.document` 持有"Cluffer 的文档视图"：

  ```lisp
  (defclass document-view ()
    ((buffer)        ; standard-buffer
     (%lines)        ; 每行：contents 快照 + 节点对象 + 版本
     (%index)        ; 行号 → 节点区间
     (%annotations))) ; 按行分桶的注解缓存
  (defun document-view-nodes (view))            ; 整份节点序列（按行拼接、缓存）
  (defun document-view-node-at (view index))    ; O(log n)
  (defun document-view-annotations (view))      ; 变更序号命中则复用
  (defun document-view-position->line-column (view position))
  (defun document-view-line-column->position (view line column))
  ```

- 视图消费 `cluffer:update` 的 sync / skip / modify / create，只重建改动行；未改行
  复用节点对象（节点不可变，身份稳定）；
- **(line, column) ↔ document position 的换算只在这里**；UI、命令、typesetting 只看
  document position；
- 给 Cluffer 加的钩子尽量为零：现有 `update` 回调已经够用；只有当"多个消费者各扫一遍"
  成为实测瓶颈时，才加 `map-changed-lines` 这类只读入口。

维护规则：对 Cluffer 的改动只放在新增文件（`cluffer/document/`），并记进
[MIGRATION.md](../MIGRATION.md)；不要改 `standard-buffer/`、`standard-line/` 的实现。
新系统 `eikonal.cluffer.document` 由 `eikonal.base` 依赖，**不要**挂到
`eikonal.cluffer.asd`——否则 vendored 的 Cluffer 反向依赖 `eikonal.document`，破坏
upstream 可合并边界。

## 4. 迁移阶段与任务

阶段仍是 P0–P7，但**执行单位是任务**：每个任务一个文件，写清文件所有权、步骤、
验收与并行规则，见 [tasks/README.md](tasks/README.md)。

| 波次 | 任务 | 阶段 | 内容 | 依赖 | 估计 |
| --- | --- | --- | --- | --- | --- |
| W0 | [T1](tasks/T1-stopgap.md) | P0 | 三个止血修复、基准、并行 FASL 缓存 | — | 1 轮 |
| W0 | [D1](tasks/D1-line-view.md) | P-1 | line view 去留决策 | — | 0.5 轮 |
| W1 | [T2](tasks/T2-tex-move.md) | P0b | TeX 引擎并入 `../eikonal.math/` | T1 | 1 轮 |
| W1 | [T3](tasks/T3-projection.md) | P1 | Cluffer 文档视图、节点/注解缓存 | T1 | 3–4 轮 |
| W2 | [T4](tasks/T4-typesetting-core.md) | P2 | typeset 内核：盒、度量、断行、索引、增量 | T2 | 3–4 轮 |
| W3 | [T5a](tasks/T5a-surface-core.md) | P3a | typeset 只读 surface、metrics/paint、开关 | T3, T4 | 2 轮 |
| W4 | [T5b](tasks/T5b-surface-consumers.md) | P3b | 可编辑 surface/消费者迁移，删旧 layout/draw | T5a, D1 | 2–3 轮 |
| W4 | [T5c](tasks/T5c-chat-surface.md) | P3c | 主聊天 surface viewport/跟底/默认开 | T5a | 1–2 轮 |
| W4 | [T9a](tasks/T9a-api-boxes.md) | P7a | typesetting.md、API v6、盒协议、math 适配 | T5a | 1–2 轮 |
| W5 | [T6](tasks/T6-main-surface.md) | P4 | 主编辑区/分窗/IME/搜索验收，性能门禁 | T5b | 1–2 轮 |
| W5 | [T9b](tasks/T9b-pagination-blocks.md) | P7b | 分页/打印、块盒子、pdf 示例 | T9a | 2–3 轮 |
| W6 | [T7](tasks/T7-truth.md) | P5 | 命令只走 document 事务、undo 统一 | T6, D1 | 2–3 轮（A） |
| W7 | [T8](tasks/T8-remove-legacy.md) | P6 | 删除旧栈 | T7, D1 | 2–3 轮 |

并行要点：

- W1 的 T2 与 T3 文件不相交，可同时开；T2 是跨仓任务。
- T4 只依赖 T2（名字）与 T1（基线），T2 合入即可开，不必等 T3。
- W4 的 T5b / T5c / T9a 文件不相交；T5c 只碰聊天，T9a 不碰 GUI。
- D1 必须在 W4 前完成；T5b/T7/T8 的范围按 D1 决定。
- 波次边界不只跑 `make audit`：W4/W5 改 API/typeset/packages 时加 `make packages`，
  W5 另跑 `make workspace`；清单见 [tasks/README.md](tasks/README.md) §5。

### 估计

D1 0.5 轮；W0 1 轮；W1–W2 约 4–5 轮（T2/T3/T4 有重叠）；W3–W5 约 6–9 轮
（T5a 2 + T5b 2–3 + T5c 1–2 + T6 1–2 + T9a 1–2 + T9b 2–3，部分并行）；
W6–W7 约 4–6 轮。合计约 **20–28 轮**（D1=A 只读源码），D1=B 再 +2 轮；按并行波次
日历约 16–22 轮。P0 的三个修复、P0b 的迁出、P1 的投影缓存都不依赖后续阶段，应尽先
落地。

### 阶段目标（设计意图）

| 阶段 | 目标 | 退出时应该成立 |
| --- | --- | --- |
| P0 | 让旧栈在迁移期间可用，并钉住性能基线 | 三个缺陷修复；基准可重复 |
| P0b | TeX 引擎交回 `eikonal.math`，腾出名字 | 核心不再有旧 `typesetting/` |
| P1 | 节点序列可缓存、可 O(1) 访问 | 节点身份稳定；点击/光标无 O(全文) |
| P2 | 独立排版引擎覆盖现有节点 | 几何快照 + 对照审计通过 |
| P3a | 只读 surface 先走 typeset | metrics/paint 可用；开关可回退 |
| P3b | 可编辑/消费者迁移 | 主编辑区/窗口/搜索/聊天共用一条路径；旧 layout/draw 删除 |
| P3c | 主聊天 surface 重开 | 无叠窗、滚动/跟底正确；旧窗格留 T8 |
| P4 | 主编辑区验 typeset | 交互与性能不回退 |
| P5 | 命令只走 document 事务 | 无 Cluffer 直写；undo 一致；D1 已决 |
| P6 | 删除旧栈 | 无重复实现；审计全绿 |
| P7a | API/文档/盒协议 | `typesetting.md`、API v6、math 适配 |
| P7b | 能力上探 | 分页/打印、块盒子、pdf 示例 |

## 5. 审查发现 → 落点

| 发现 | 解决任务 |
| --- | --- |
| 只读 surface 点击文本必崩（`getf` 结构体） | T1（P0） |
| 版面缓存键不含文档身份，流式时用旧几何 | T1 止血；T3/T5a 用节点版本取代 |
| 每次按键 O(N²)（`invalidate-layout-tops` 全表扫描） | T1 旧栈止血；T4 用 Fenwick + 脏区间 |
| 主聊天 surface 与旧窗格重叠、不跟底 | T1 止血；T5c 修 viewport/跟底；T8 删旧窗格 |
| 每帧重排全篇（`draw-document`） | T5b |
| 四份折行实现 | T5b 收敛；T8 删除旧栈 |
| 注解 O(N×A) + 每段 `reverse` 复制 | T4（按节点分桶） |
| 逐字符度量约 3.2 µs、`:face` 每字符查主题 | T4（`measure-run` + 按 span 解析样式） |
| `document-node-at` O(全文) | T3 |
| 投影每次重建、节点身份不稳定、坐标换算散在适配器 | T3（收进 `eikonal.cluffer.document` 文档视图，按行缓存） |

## 6. 风险与缓解

1. **迁移期间两套真相。** 任何时刻只允许一个写入口；P1 之后 buffer 只做存储；P5 的
   命令层扫描审计是硬门禁。
2. **切换时性能回退。** P0 先把基线入库，P2/P3 用 shadow 对照；不允许"切了再看"。
3. **IME / 光标 / 滚动最难迁。** T5a 先只读 + 开关；T5b 才切可编辑并删旧实现；
   `check-ime`、`check-soft-wrap`、`check-variable-text-layout`、`check-main-surface`、
   `check-window-switch`、`check-document-editor*` 是 T5b/T6 的验收标准。
4. **line view 未决会拖垮 T7/T8。** D1 必须在 W4 前落纸；A 只读源码视图，B 保留
   可编辑并补 range 操作。T8 的删除清单按 D1 改写。
5. **Markdown 无法全树化。** 坚持源码 span 真相：编辑改源码，document 负责显示与坐标，
   序列化走源码重写，不靠节点反序列化。
6. **聊天流式旧问题复现。** T3 的 message-node 缓存是硬前提；T5b/T5c 以 120 条消息的
   帧时间作为门禁，并同时跑 surface 开/关两种状态。
7. **包 API 兼容。** `eikonal.api` 升 v6（新增盒协议/布局符号）；T9a 负责
   `+runtime-api-version+`、`eikonal.api.asd`、包清单、审计与文档；math / image / link
   先继续用 `inline-object-metrics`，T9a 再提供盒协议适配。
8. **Cluffer 去留。** 本规划采用 §3.9.1 的方案 B：Cluffer 保留为 txt/md 的文本叶子
   与行级变更源，投影做成它的"文档视图"组件；只去掉 Cluffer 的显示与编辑 API 职责。
   对 Cluffer 的改动只放新增文件并记进 [MIGRATION.md](../MIGRATION.md)，保持 upstream
   可合并。若将来要彻底去掉，替换点是 `standard-buffer`（rope / piece table），不影响
   document 协议与 typesetting。

## 7. 立即可做的五个 PR

1. `document-layout-link-at` 改 `render-context-link`，并加"只读 surface 点击文本与
   链接"的审计。
2. `document-surface-layout` 缓存键加文档对象身份（或内容戳），配一条"新 document
   同 revision/宽度/注解数"的回归。
3. `invalidate-layout-tops` 的 prune 按需化，配 20k 行键入回归（审查实测 2.7 s →
   31 ms）。
4. `document-node-at` / `-nodes` 先加按 revision 的全量节点缓存（临时），P1 再收进
   `eikonal.cluffer.document`；两步都只为把点击路径的 O(全文) 拿掉。
5. 新建 `code/typesetting/` 骨架与 `documentation/typesetting.md`（盒模型、度量协议、
   查询 API、不变量），只加空实现与固定度量桩的冒烟测试，先钉接口。

这五个 PR 都不改变用户可见行为，但把 P1/P2 的地基和门禁先立起来；之后每一步迁移都以
"基线不退化"作为放行条件。它们合起来就是 [T1](tasks/T1-stopgap.md) 的范围（T1 另含
并行 FASL 缓存与主聊天 surface 止血）。

TeX 引擎迁出（P0b）是跨仓改动，不与这五个 PR 混在一起，但它必须在新子系统启用
`eikonal.typesetting` 名字之前完成，对应 [T2](tasks/T2-tex-move.md)。

## 8. 未决问题

1. **Markdown 是否最终树化**：维持 roadmap §3（数据真相）的建议——先源码 span，
   结构命令跨块编辑成为瓶颈时再评估。
2. **Cluffer 的最终形态**：§3.9.1 已定采用方案 B（文本叶子 + 变更源，投影是它的文档
   视图）。剩下的唯一问题是"将来是否把 `standard-buffer` 换成 rope / piece table"；
   替换点单一，不影响 document 协议与 typesetting。
3. **line view 的最终形态**：已提升为 [D1](tasks/D1-line-view.md) 决策，最晚 W4
   前落纸。A 只读源码视图（推荐，命令表可删）；B 保留可编辑（需要让 line view 也走
   session）。T7/T8 的范围按 D1 调整。
4. **块级排版的范围**：P3a 先只读 surface/段落；表格、引用、代码块的盒子模型在
   P7b（T9b）定，避免在 P2 就把表格语义塞进断行器。
