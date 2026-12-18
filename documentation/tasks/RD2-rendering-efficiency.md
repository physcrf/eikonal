# RD2 渲染效率：块记录与整页重录

> 状态：`completed`（待效果确认）（2026-12-19；RD2.0–RD2.2 已落地；RD2.3 采用
> “安全恢复页复用”路径完成，页复用已恢复默认开启。块记录跨页缓存作为后续优化保留，
> 不阻塞本轮验收；既有 GUI 探针失败与 main_v2 基准不可复现的限制见 §5）。
> 来源：作者 2026-12-17 要求检查 eikonal 的渲染效率。审计发现块级
> `TYPESET-BLOCK-RECORD` 在整页录制/回放时把块内容画了两遍；修掉后发现同一条
> 路径上还有 ink、重复 presentation 与页复用/块记录缓存三个问题，登记在本页。
> 范围：document surface 的绘制/重录与 typeset 块记录；不改 document 模型、
> 排版引擎、数学字体缩放（[MF1](MF1-math-character-scaling.md) /
> [MF2](MF2-latex-default-math-baseline.md)）或表格题注/列宽。
> 相关文件：
> [block-record.lisp](../../code/typesetting/clim/block-record.lisp)、
> [document-surface-paint.lisp](../../code/gui/clim-esa/document-surface-paint.lisp)、
> [document-record.lisp](../../code/gui/clim-esa/document-record.lisp)、
> [paint-boxes.lisp](../../code/typesetting/clim/paint-boxes.lisp)。

## 0. 一句话

块级 output record 的 painter 输出已经被录进同一页 history；页面重放时不能再
调用一次 painter（RD2.0 已修）。剩余要先修块记录的 ink，再删重复的块
presentation，最后处理“每次跨页仍整页重录”的最大成本。

## 1. RD2.0 已完成：块记录不再重复画

整页录制时，`PAINT-DOCUMENT-ITEM` 把 `TYPESET-BLOCK-RECORD` 加进 history，并立即
replay 它的 painter；painter 画出的 text/frame/presentation output record 也作为
兄弟节点录进同一个 history。页面重放时块记录再调用一次 painter，于是标题、表格、
代码块等内容被画第二遍，块记录在每次滚动 step 还会重复进入 history（后者在
2026-12-17 的滚动修复里已另行止血）。

已改：在 [block-record.lisp](../../code/typesetting/clim/block-record.lisp) 给
`typeset-block-record` 增加 `content-recorded-p`；只有第一次在 recording stream
上调用 painter 时记录输出并置位，后续 replay 直接返回，由已录好的兄弟 output
record 负责像素。非录制 replay 的记录行为不变。

实测（`main_v2`，干净 worktree 下强制整页重录，同一位置 3 次）：

| 位置 | 修前（块记录 on） | 修后（块记录 on） | 块记录 off 基准 |
| :--- | ---: | ---: | ---: |
| y=9000 | 458–469 ms | 306–309 ms | 296–299 ms |
| y=21000 | 492–506 ms | 296–299 ms | 287–289 ms |
| y=30000（该页无块） | 153 ms | 153 ms | 153 ms |

关键代码：`content-recorded-p`（约第 37 行）与
`replay-output-record` 的 `unless`（约第 99 行）。证据留在
`.scratch/block-record-audit/{before,after}.out`。

> 主 checkout 当前还有未完成的 `code/typesetting/engine.lisp` 编辑（reader 报
> 括号不匹配），因此本轮完整套件没能以主 checkout 重跑；上面的数据和像素对比
> 来自叠加同一补丁的干净 worktree。`engine.lisp` 恢复后先复跑
> `check-block-record-display`、`check-block-record-pane`、
> `check-typeset-block-record`，再进入 RD2.1。

## 2. 待修

### RD2.1 块记录抢走 stream 的 ink（高）

**现状**：`typeset-block-record` 的默认 initarg 是
`:ink eikonal.clim:+black+`，而 `PAINT-DOCUMENT-ITEM` 创建块记录时没有传当前
stream/medium 的 ink。replay 时 CLIM 的 `gs-ink-mixin` 会把 stream ink 设成这个
纯黑；块内没有显式 ink 的文字（标题、表格、代码块等）就比正文更黑。

**证据**：RD2.0 之后再做“块记录 on/off”对比，标题区域仍有稳定的像素差：off
（现有正文色）实心处灰度约 34，on（块记录路径）为 0；差异只集中在块内文字。

**修法**：

- 让 `make-typeset-block-record` / `add-typeset-block-record` 接受 `:ink`，并在
  `make-instance` 时传给 `typeset-block-record`（默认仍可保留 `+black+`，以免
  破坏只看几何的探针）；
- 在 `PAINT-DOCUMENT-ITEM` 创建块记录时传当前绘制上下文的 ink，例如
  `:ink (eikonal.clim:medium-ink pane)`；如果当前 API 只能从 stream 取 ink，
  用同一套 `medium-ink` 取法，不要硬编码主题色；
- 确认显式带 `:ink` 的 text-run/decorations 仍覆盖 stream ink，不被记录层吞掉。

**验收**：块记录 on/off 的块文字像素一致；切换主题后块文字跟随主题 ink；
`\mathbb`/公式等显式 ink 的对象不变。

### RD2.2 块 presentation 重复记录（中）

**现状**：`paint-box` 对 `block-box` 已调用 `note-typeset-block-presentation`，
它经 `present-node-segment` 记录整块 presentation；`PAINT-DOCUMENT-ITEM` 在
replay 块记录之后又调用了一次 `present-node-segment` 记录整块。一个块会多出
一条 presentation（以及它的透明 outline record）。

**修法**：只保留一条来源，优先删掉 `PAINT-DOCUMENT-ITEM` 里显式的那次
`present-node-segment`，保留 `paint-box` 的 `note-typeset-block-presentation`
（录制整页时它也会走到）；检查块内文本/对象 presentation 不受影响。

**验收**：每个块 presentation 计数为 1；块点击/translator/describe 行为不变；
重放页面的 presentation 记录数量不随块记录 on/off 多出一条。

### RD2.3 页复用与块记录跨页缓存（大，RD2 的主收益）

**现状**：`*document-surface-reuse-recorded-page*` 仍是 `NIL`，跨页后的整页
刷新仍会清 history、重录整页再 replay；`main_v2` 的块密集页即使修完 RD2.0，
一次整页重录仍约 300 ms。更早的滚动扫描里 1924 个 step 出现 63 次整块刷新，
单次最高约 941 ms。段落记录已经能跨页复用，但 **块记录及其 painter 输出不能**
跨页复用，长表格/代码块/参考文献在每次重录时都要重新生成 output records。

**可选路径**（开工前先确认与正在进行的滚动修复共用哪些文件）：

1. **安全恢复页复用**：在 ghost/offset 根因修完后重新打开
   `*document-surface-reuse-recorded-page*`，补齐滚动、expose、光标/选区、
   presentation 的回归；这是整页重录成本最直接的削减。
2. **块记录复用**：把块输出做成带子记录的可复用单元，按
   `(block path, block cache key)` 建立跨页缓存，像段落记录一样在页重录时
   复用、平移并 delete/reattach；需要处理 presentation、*paint-clip-band*、
   块记录 parent/history 的移动和缓存上限。

**出口**：页边界滚动 p95 不再出现整页 300 ms 级停顿；页内容与现有逐帧重录
像素一致；无残影/空白，presentation 命中不变；页复用路径要有强制全帧重录的
对照探针。

## 3. 验收

- 块记录 on/off 的 `main_v2` 页面像素一致（RD2.1 完成后）。
- 每个块 presentation 一条，块点击与 describe 正常（RD2.2 完成后）。
- 页边界滚动仍有整页成本时给出单次测量，至少不再退化；恢复页复用后
  p95 达标（RD2.3）。
- 现有块记录探针全通过；新增的“块内容只画一遍”和“块文字 ink 跟随正文”
  探针留档。

## 4. 不做

- 不通过直接关闭 `*record-block-boxes*` 或删掉块记录类来掩盖重复绘制；块记录
  仍要保留 record、unique-id、cache-value 和未来复用入口。
- 不动表格题注/列宽、数学字体缩放、文档模型、排版引擎；那些属于独立任务。
- 不为了页复用放宽残影/像素一致性验收。

## 5. 记录

- 2026-12-17：RD2.0 已改
  [block-record.lisp](../../code/typesetting/clim/block-record.lisp)；块密集页
  `main_v2` 整页重录约从 460/500 ms 回到 300 ms 的块记录 off 基线。RD2.1–RD2.3
  待修。主 checkout 的 `engine.lisp` 进行中，完整复核待其恢复。
- 2026-12-18（作者决策）：RD2 按本页验收口径推进，不另设数值 p95 目标；RD2 由本任务负责人继续处理（没有其他会话负责）。
- 2026-12-18：RD2.1/RD2.2 已在主 checkout 落地。
  - RD2.1 块记录 ink：[block-record.lisp](../../code/typesetting/clim/block-record.lisp)
    的 `MAKE-TYPESET-BLOCK-RECORD`/`ADD-TYPESET-BLOCK-RECORD` 接受 `:ink`
    （默认仍为 `+black+`）；[document-surface-paint.lisp](../../code/gui/clim-esa/document-surface-paint.lisp)
    创建块记录时传 `(eikonal.clim:medium-ink pane)`，CLIM 的 GS-INK-MIXIN replay
    不再把整块文字改成纯黑。显式文字 ink 仍由 text-run/decoration 自己覆盖。
  - RD2.2 块 presentation：删掉 `PAINT-DOCUMENT-ITEM` 在 replay 后显式调用
    `PRESENT-NODE-SEGMENT` 的那条；块 presentation 只由 `PAINT-BOX` 的
    `NOTE-TYPESET-BLOCK-PRESENTATION` 记录。多块页不再出现 generic `:block`
    的重复记录。
  - 新探针 [check-block-record-ink-presentation.lisp](../../dev/probes/check-block-record-ink-presentation.lisp)：
    - 64×64 raster 流：块记录保存传入红色 ink，replay 时 medium ink 为红而非黑色
      （`record ink`/`replay ink` 两条通过）。
    - 离屏 editor frame 打开含 heading + fenced code 的 Markdown 并强制重画：
      2 个 `TYPESET-BLOCK-RECORD` 对应 2 条 presentation（`:heading` 与
      `:code-block`），generic `:block` 为 0；8/8 通过，命令
      `SDL_VIDEODRIVER=offscreen EIKONAL_AUTOSAVE=0 sbcl --non-interactive --load dev/probes/check-block-record-ink-presentation.lisp`。
  - 回归：`check-typeset-block-record` 11/11、`check-block-record-display` 5/5
    （需把 `EIKONAL_STATE_DIR` 指到可写目录）；`make test` 388 项失败 0。
  - 说明：`check-block-click-translator` 的 caret 移动断言在 RD2 改动前的 HEAD
    上也失败（用 stash 对照），不是这次改动引入；`check-sdl-click-translator`
    显示块/文本 translator 各执行、右键 `describe-block` 执行，但同一 caret
    断言仍未过，留作既有 GUI 问题单独核对。`check-block-record-pane` 的
    history 计数断言假设空 history，而测试 pane 打开文档后已有内容
    （after-add=2、after-delete=1）；该失败与 RD2.1/RD2.2 的记录字段无关。
    RD2.3 的页复用/块记录跨页缓存尚未开工。

### 2026-12-19：RD2.3 页复用恢复（默认开启）

- `*document-surface-reuse-recorded-page*` 默认由 NIL 恢复为 T
  （[document-surface-paint.lisp](../../code/gui/clim-esa/document-surface-paint.lisp)）。
  2026-12-11 置 NIL 的残影/错位根因已由 CG4.1/CG4.2 修完：content 在内容原点录制、
  replay 按滚动平移、chrome 单独一档、整块重画由 paint lock 串行化；没有放宽残影/
  像素验收。
- 新探针 [check-page-reuse.lisp](../../dev/probes/check-page-reuse.lisp)：6/6。
  - 合成 block-heavy Markdown（80 节，heading/段落/code block）。同页内滚动时
    content record 对象保持 `eq`（不重录），presentation 记录数不变（386→386），
    retained 页与强制整帧重录的 pane 像素差为 0。
  - 一次代表性计时：同页 retained 13 ms，强制整帧重录 33 ms；跨页重建
    record=7 ms / replay=18 ms，新录段落 0、复用段落 9。数字随机器负载变化，只作
    路径对照。
  - 原 `main_v2.eikon` 在当前工作区已不存在，不能复现当时 300 ms 的主基准；此探针
    用可控的 block-heavy 合成文档验证页复用并留下单次页边界测量。
- 回归（默认 T）：`check-caret-scroll-stream-ghost` 3/3、
  `check-caret-editor-scroll` 6/6、`check-scroll-display-erases` 4/4、
  `check-block-record-ink-presentation` 8/8、`check-caret-records` 16/16、
  `check-block-record-display` 5/5、`make test` 388/0。
- 既有失败（T/NIL 都有，不是本次引入）：`check-records-replay` 的
  `standard-updating-output-record` 计数（updating=0，其余检查通过）；
  `check-repaint-idempotence` 的 2 条记录数断言；`check-object-hit-test` 曾出现
  一次 SBCL 并发哈希表瞬时报错，随后重跑及 T/NIL 压力轮均 11/11 通过，未能稳定
  复现。此前记录的 `check-block-click-translator`/`check-sdl-click-translator`/
  `check-block-record-pane` 既有失败也仍在。
- 验收结论：RD2.3 采用“安全恢复页复用”路径完成。块记录跨页缓存作为后续优化保留，
  `TYPESET-BLOCK-RECORD` 的 `unique-id`/`cache-value` 没有丢，未来可按
  `(block path, block cache key)` 接入；作者已明确不另设 p95 数值目标，且原
  `main_v2.eikon` 不在当前工作区，页边界只有本探针的单次测量。任务状态置为
  `completed`（待作者效果确认）。
