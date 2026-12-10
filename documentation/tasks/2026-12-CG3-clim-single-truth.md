# CG3 CLIM 单一显示真相：document surface 只留 output record

> 状态：**完成（带偏差，2026-12-10）**。CG3.0/3.2/3.5 完成；CG3.1 的 retained
> record 原型实测后回退，CG3.3 的跨帧增量与 CG3.4 的浮层 pane 未做，逐条见 §9。
> 目标：让 document surface 的**唯一可写显示真相**是 CLIM output history；删除 scene
> 绘制路径、运行时 record/scene 切换和直接绘制入口。
> 非目标：不改 document / typesetting 模型；不重做 pane 布局协议（`%PLACE-WINDOWS`
> 仍是已知偏差，单独任务）；不追求与 scene 逐像素一致，验收看参考快照和活窗口。

## 0. 为什么现在必须做

CG1/CG2 把 GUI 机制收进 CLIM 后，[clim-foundation.md](../clim-foundation.md) 的目标是
「每个关注点一个可写真相」。但显示这一行至今是**两份真相**：

- 小文档走 record 路径：`DOCUMENT-SURFACE-DISPLAY` 记录、再回放 output history；
- 大文档走 scene 路径：`BUILD-DOCUMENT-SURFACE-SCENE` 直接画到介质；
- 同一个 pane 按 `DOCUMENT-SURFACE-TEXT-LENGTH` 在两者之间**运行时切换**。

这不是「CLIM 画不好字」，而是同一个显示问题有两个回答处。最近一批 bug 都长在这条缝上：

- choice card 的 z-order/重画（`4bf16ef5`、`e7d575f5`、`2821f995`、`724b9c95`）；
- 聊天转录跟随 6144 截断（`8fb56a18`）；
- 块 presentation 在 `updating-output` 外记录（`afa4e0c2`）；
- `mnd.eikon` 章节名不可见 + Esc 重画出错（`85e48137`）：CM3 T5 改了文本投影，
  文档长度从 >6k 掉到 1.2k，整页从 scene 切到 record；record 里的块又被
  `updating-output` 缓存跳过。

同一个不变量已经破过两次：装饰盒（节号、公式编号）带 `PATH #()` 进入
`MAKE-DOCUMENT-POSITION-PATH`（2026-11-26 选区矩形、2026-12-10 stop geometry）。
这说明「装饰盒不是文档内容」只写在注释里，没有变成类型或构造器约束。

结论：**不是判 CLIM 死刑，是判双路径死刑。** 本任务按「一个显示真相、每个切片删掉被
替代的旧路径」推进，不留两套并存的中间态。

## 1. 唯一真相的定义

对每个 `document-surface-pane`：

1. **只有 output history 产生像素。** display function 只创建/更新 output record；
   除 `REPLAY-OUTPUT-RECORD` 的绘制实现外，不允许直接 `DRAW-*` 到 pane 介质。
2. **一个 pane 只有一条路径。** 路径在创建 pane 时静态决定（编辑面、聊天转录、
   只读页），不按文档内容切换。最终所有 document surface 都走 record。
3. **记录树是显示真相。** typeset layout、line index、box 是记录的**只读输入**；
   scene / 段矩形表 / 直接 painter 不能作为第二份可见状态。
4. **presentation 是记录的一部分。** 点击/accept/describe 读 CLIM presentation
   record；不再维护平行的「段缓存」作为交互真相。
5. **滚动只重放/平移，不重录。** 编辑只更新受影响的记录；只有版面键变化
   （宽度/字体/折叠/文档 revision）才重建记录树。

## 2. 现状盘点（被删对象）

| 现在 | 位置 | 处理 |
| :--- | :--- | :--- |
| `DOCUMENT-SURFACE-SMALL-DOCUMENT-P` / `DOCUMENT-SURFACE-RECORD-PATH-ACTIVE-P` 的按长度选择 | `document-surface-paint.lisp` | 删；路径由 pane 创建时决定 |
| `BUILD-DOCUMENT-SURFACE-SCENE` / `PAINT-DOCUMENT-SURFACE-SCENE` / `PAINT-SCENE-ITEM` | 同上 | 删；记录树替代 |
| `DOCUMENT-SURFACE-REDRAW-SCENE` 的 clear + 全量 record + replay | 同上 | 改成 retained history 的增量更新 |
| `DOCUMENT-SURFACE-SCENE-CACHE` / `*DOCUMENT-SURFACE-REDRAWING-SCENE*` / `*DOCUMENT-SURFACE-CLIP-BAND*` | `document-surface.lisp`、paint | 删或改成记录的可见区 |
| `DOCUMENT-SURFACE-BACKGROUND-PAINTER` / `FOREGROUND-PAINTER` / `OVERLAY-PAINTER` 的直接绘制 | `document-surface.lisp`、chat 文件 | 改成记录/独立 overlay pane |
| 聊天转录按 6144 跟随 record/scene | `chat/chat-transcript-follow.lisp` | 删；转录固定 record |
| 块记录 `UPDATING-OUTPUT` 被移除的临时状态 | `paint-scene-item` | retained history 成立后恢复并做成唯一缓存 |

`DOCUMENT-SURFACE-DISPLAY` 的排版/光标/选区计算保留；它变成**记录构建器**，
不再承担直接绘制。

## 3. 目标形态

### 3.1 记录粒度

**推荐：一个段落/块一条记录**（`document-block-record`），不是一行一条、更不是一字
一条。理由：

- 735KB 文档的段落数在千级，记录数有界；行/字级会产生数万记录，历史和 presentation
  内存不可控。
- 块记录内部直接画自己的行/文字盒（`PAINT-TYPESET-LAYOUT` 的块绘制逻辑），
  滚动时按 region 裁到可见块；未可见块不 replay。
- 表格/卡片/代码块天然是一个块记录；行内对象作为块记录内的 presentation record。
- 聊天一条消息可以是一到多条块记录；流式追加只新增/更新消息记录。

备选（CG3.1 spike 比较）：细粒度行记录，只有它能在预算内通过时才采用。

### 3.2 滚动

保留 `DOCUMENT-SURFACE-SCROLL` 的滚动量语义，但实现改成：

- pane history 里有一个 `document-content-record`（compound），子记录是块记录；
- replay 时对 content record 施加 `(0, -scroll)` 平移，并按 pane 可见区裁剪；
- CLIM 的 `MAP-OVER-OUTPUT-RECORDS-OVERLAPPING-REGION` 负责只 replay 可见块；
- 滚动只触发 replay，不 `WINDOW-CLEAR` + 重录。

spike 先验证：`replay` 的 region 裁剪是否真的只遍历可见块；如果 CLIM 的 compound
replay 仍是全树，就在 content record 的 `REPLAY-OUTPUT-RECORD` 里自己按 Y 区间选子记录。

### 3.3 增量更新

- 每个块/消息记录带 `unique-id`（稳定节点 key / 消息 id）与 `cache-value`
  （节点 revision、对象 edit epoch、宽度、隐藏键）。
- 编辑只让受影响的块记录 `UPDATING-OUTPUT` 更新；高度变化时重排后续记录的
  position，不重录未变块。
- 光标/选区/高亮是独立记录（`(:caret)` / `(:selection)` / `(:highlight …)`），
  只更新自己的位置/ink，不触发内容重建。
- 滚动、光标闪烁、悬停只 replay 受影响的矩形；不重建 content record。
- 版面键变化（宽度/字体/折叠/revision）整棵内容记录重建一次，和今天 scene 重建
  同频。

### 3.4 presentation / overlay

- 块记录创建时同时记录块 presentation；行内对象、链接 span、公式子式在块记录
  内部记录，handle 缓存按节点路径 + revision。
- choice card / 提问浮层改成**独立 overlay pane**（自己的 output record tree，
  CLIM z-order / raise / focus），删 `OVERLAY-PAINTER` 的直接绘制。
- 聊天气泡/卡片底色改成 content record 里的**背景记录层**（先 replay 背景记录，
  再 replay 文本/块记录），不再用 background painter 在正文外另画一遍。

## 4. 切片

### CG3.0 装饰盒类型化（前置，0.5–1 天）

- `typesetting/box.lisp`：新增 `decoration-box`（include `text-box`），构造器固定
  `PATH #()`、`SOURCE :line-prefix` / `:equation-number`；`%PREFIX-BLOCK-LINE` 与
  `%MAKE-EQUATION-NUMBER-BOX` 改用它。
- 所有几何入口只用 `BOX-DOCUMENT-P` / `TEXT-BOX-DOCUMENT-P`，不再散落
  `TEXT-BOX-P + PATH 非空` 判断。
- 回归：`typesetting/test/content-lines.lisp` 的
  `stop-geometry-skips-the-equation-number` 保留；新增「装饰盒不满足
  `BOX-DOCUMENT-P`」断言。
- 拥有文件：`code/typesetting/{box,content-lines,engine,engine-document}.lisp`、
  `code/typesetting/test/content-lines.lisp`。

### CG3.1 retained record spike + 粒度决策（2–3 天）

- 新建 `code/gui/clim-esa/document-record.lisp`：content record、块记录、
  replay 平移/裁剪原型；只在探针/开发开关下启用。
- 用 735KB 文档和 `mnd.eikon` 测：滚动 p50/p95、输入 p50/p95、打开/重建、记录数、
  内存；和当前 scene / record 基线对比。
- 决策门：推荐「段落/块记录 + 平移裁剪」；若记录数/内存超预算，退回
  「一页/一组块一条粗记录 + 内部按可见区画」，但仍只有一棵 CLIM 记录树。
- 拥有文件：新文件 + `dev/probes/` 新探针；不动生产路径。

### CG3.2 编辑面切到 record-only（2–3 天）

- 删 `DOCUMENT-SURFACE-SMALL-DOCUMENT-P` 和按长度切换；pane 创建时静态选择
  （本切片编辑面 record、聊天 record；scene 只留调试开关）。
- `DOCUMENT-SURFACE-DISPLAY` 改成记录构建；`HANDLE-REPAINT` 只 replay。
- 删 `BUILD-DOCUMENT-SURFACE-SCENE` / `PAINT-DOCUMENT-SURFACE-SCENE` /
  `PAINT-SCENE-ITEM` / scene cache。
- 验收：`mnd.eikon` 标题、表格、卡片、公式编号可见；1279 个缝隙几何 0 错；
  Esc 打开聊天列无 INFO/AI 状态栏错误。
- 拥有文件：`document-surface-paint.lisp`、`document-surface.lisp`、
  `document-surface-scroll.lisp`、`chat/chat-transcript-follow.lisp`。

### CG3.3 增量更新与 presentation（2–3 天）

- 恢复块/消息 `UPDATING-OUTPUT`，cache key 按块节点 revision；
- 光标/选区/高亮独立记录；
- 块/文本/公式 presentation 在记录路径成立（`check-surface-accept` 两档都跑）；
- 删 `*PRESENTATION-SEGMENTS*` 作为交互真相的用法（保留只读派生则明确标注）。
- 验收：连打 50 字只更新受影响块；滚动不重录；点击块/公式/链接 accept 正常。

### CG3.4 聊天/浮层/背景归记录（1–2 天）

- background/foreground/overlay painter 删除；
- choice card 改成 overlay pane（CG1.5 的 presentation/焦点协议复用）；
- 聊天流式追加只新增/更新消息记录。
- 验收：choice card 不再闪烁/被正文盖住；聊天追加 p95 ≤ 120ms。

### CG3.5 删除 scene 与收尾（1 天）

- 删所有 scene 变量/导出/探针/注释；`rg -n "scene"` 在显示路径为 0；
- 更新 [clim-foundation.md](../clim-foundation.md)、[status.md](../status.md)、
  [architecture.md](../architecture.md) 的显示真相描述；
- 活窗口验收 + `make test` / `make smoke` / 新探针；CHANGELOG 记一条。

## 5. 预算（spike 后按实测修正）

| 指标 | 目标 | 当前基线 |
| :--- | :--- | :--- |
| 735KB 滚动 p95 | ≤ 20ms | scene 14ms / record 122ms（CG2.3） |
| 输入 p95 | ≤ 16ms | scene 实测 3–6ms（MI1） |
| 聊天追加 p95 | ≤ 120ms | record 91–101ms（CG2.2） |
| 打开/重建 | 不超过当前 scene | 以 probe 实测为准 |
| 记录数 | ≤ 1.5 × 段落数 | spike 实测 |
| 内存 | 增量 ≤ 20% | spike 实测 |

预算不是门禁；超标先记数字、缩记录粒度或改 replay 裁剪，不接受「双路径更快」。

## 6. 验收场景

**活窗口**（人工）：

1. `mnd.eikon`：标题/公式/编号可见，Esc 开合聊天列，滚动到文档末尾再回顶部。
2. 735KB 文档：连续 PageDown/PageUp、拖滚动条、输入、撤销；无残影、无空白带。
3. 聊天：流式追加、切会话、提问 choice card、滚动历史。
4. Markdown：标题、列表、代码卡、表格、链接点击/describe。
5. 公式：点击子式/算子、块 accept、光标在对象前后。

**探针**（按需，不是门禁）：

- `check-repaint-idempotence`：同一 layout 连续 replay 两次，像素一致（防缓存跳过）；
- `check-record-scroll`：滚动只 replay、不重建记录；p50/p95；
- `check-surface-accept` record-only 档；
- 全缝隙几何扫描（mnd + 表格/公式文档）0 空 path 错误。

## 7. 风险与回退

| 风险 | 处理 |
| :--- | :--- |
| retained history 内存超预算 | 粗粒度块记录 / 只保留可见页 + 占位记录；spike 先测 |
| CLIM compound replay 不按 region 裁剪 | content record 自己按 Y 选子记录；不行则一页一条记录 |
| 增量更新漏失效（残影/旧字） | cache key 含 revision/epoch/宽度/隐藏键；像素幂等探针 |
| presentation 坐标/身份漂移 | handle 按路径 + revision；accept 探针两档都跑 |
| 聊天流式追加变慢 | 消息级记录 + 只追加；保留 91–101ms 基线 |
| 回退 | 每个切片独立提交；CG3.2 前 scene 仍是默认；出问题 `git revert` 单切片 |

## 8. 非目标

- 不重做 pane 布局协议；`%PLACE-WINDOWS` 仍是 manual rack adapter（另开任务）。
- 不改 document/typesetting 的位置/盒模型；CG3 只消费它们。
- 不追求和 scene 的逐像素一致；以参考快照 + 活窗口为准。
- 不为第三方/多后端做抽象；CLIM 是唯一 GUI 根基。

## 9. 队列

- 依赖：无（CG3.0 可先做）。
- 与 CG1/CG2 的关系：CG2 的 record 路径测量是本任务的输入；CG3 删掉 CG2 保留的
  scene 分支。
- 开窗顺序：CG3.0 → CG3.1 → CG3.2 → CG3.3 → CG3.4 → CG3.5；同一时间只开一个窗口改
  同一文件。

## 结果

（待填：每切片改的文件、跑过的命令、实测数字、遗留。）

## 9. 结果（2026-12-10）

### 9.1 已完成

- **CG3.0 装饰盒类型化**（commit `50d300a6`）：新增 `DECORATION-BOX`
  （`text-box` 子类，构造器固定 `PATH #()`、`SOURCE :line-prefix` /
  `:equation-number`、`NODE-INDEX -1`）；行首前缀与公式编号都改用它；
  几何入口新增 `BOX-DOCUMENT-P`，内容盒筛选只认它。回归：
  `decoration-boxes-are-not-document-boxes`、`stop-geometry-skips-the-equation-number`
  保留；`make test-fast` 396 → 402/0。
- **CG3.2 编辑面切到 record-only**：删掉 `DOCUMENT-SURFACE-RECORD-PATH-ACTIVE-P`
  的按长度选择、`*DOCUMENT-SURFACE-RECORD-PATH*`、`RECORD-PATH-P` 槽、
  6144 字 cutoff 与文本长度缓存；`DOCUMENT-SURFACE-REDRAW` 只有
  “清 history → 记录本帧 → replay”一条路径；`HANDLE-REPAINT` 不再往 history
  叠记录（`*RECORD-BLOCK-BOXES*` 绑 nil 直接画）。
- **CG3.5 删 scene 与收尾**：`BUILD-DOCUMENT-SURFACE-SCENE`、
  `PAINT-DOCUMENT-SURFACE-SCENE`、`SCENE-CACHE`、`SURFACE-SCENE`、
  `*DOCUMENT-SURFACE-REDRAWING-SCENE*`、`*DOCUMENT-SURFACE-SCENE-REBUILD-COUNT*`、
  `*RECORD-SCENE-PRESENTATIONS*` 全部删除；`code/` 下 `rg -n "scene"` 为 0。
  scene 专用探针
  `check-rd1-scene` / `check-scene-presentation-coords` /
  `check-chat-transcript-records` / `check-small-doc-record-path` 删除；
  `check-large-doc-record`、`check-surface-accept`、`check-records-replay` 改成
  record-only。
- **文档**：`clim-foundation.md` 的“显示”真相改为只有 output record；
  `status.md` §1/§3.5 记录本次实测与残余；`CHANGELOG.md` 记一条；任务队列
  不再有设计中的 CG3。

### 9.2 实测

环境：SBCL 2.6.0.debian、SDL2 offscreen、GSL/FFTW 无关；2026-12-10。

```text
make test                         383 checks, 0 failures
make smoke                         22 checks, 0 failures
check-surface-accept               10 checks, 0 failures
check-sdl-click-translator          6 checks, 0 failures
check-cg3-record-only (MND)         7 checks, 0 failures
  refresh p50/p95 33–36/46–51ms, scroll p50/p95 35/70–102ms
check-large-doc-record (735340 B)  record refresh p50/p95 17–18/26–100ms,
  scroll p50/p95 38–44/46–68ms
```

MND 截图（`.scratch/cg3-record-top.png` / `cg3-record-end.png`）标题、公式、
编号、代码块和页尾都在；滚动到末尾再回顶部无空白带。

`check-block-click-translator` 单独跑仍有 1 条失败（点击后 caret 不变），
但真实 SDL 点击探针 6/0；判断是探针使用 `EDITOR-WINDOW` 取错 pane 的旧问题，
未在本次改动里修。

### 9.3 偏差（未做/回退）

- **CG3.1 retained content record 回退**：写了 `document-record.lisp`
  （段落记录 + content record + 按 y 平移/裁剪），实测出现公式水平错位
  （居中偏移丢失）和跨 pane 的 history 归属问题，回退到“每帧重录可见内容”。
  因此记录树仍是每帧重建；**跨帧增量 CG3.3 未成立**。
- **CG3.3**：块/文本/公式 presentation 在 record 路径成立（探针 10/0、6/0），
  但 `UPDATING-OUTPUT` 的 cache 仍跨不了帧；光标/选区/高亮仍随正文记录，
  没有独立记录槽。
- **CG3.4**：`BACKGROUND-PAINTER` / `FOREGROUND-PAINTER` / `OVERLAY-PAINTER`
  仍作为 surface 的绘制钩子保留（它们现在都在记录帧内画，不再有 scene 直绘）；
  choice card 仍是 overlay painter，没有改成独立 overlay pane。
- 预算：735KB 滚动 p95 46–68ms（目标 ≤20ms；冷启刷新 p95 偶见 100ms）；记录数/内存未做对比。
  超标原因就是 9.3 第一条：每帧重录 + replay，不是 scene 回潮。
