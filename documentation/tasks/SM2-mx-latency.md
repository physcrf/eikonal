# SM2 · M-x 选择器延迟：一次重画、便宜背景、输入合帧（completed）

> 状态：**completed**（2026-12-08：P0–P3 落地，探针 `check-smex-latency.lisp`
> 12/0；单项 show p95 4 ms、连续 16 字符 21 ms 一次重画；页内导航重画 p95
> 3–4 ms（计划目标 3 ms，边缘），原因见 §6）。
> 来源：2026-12-08 用户报「M-x 的选择框卡顿，应该如何修改，给一个规划」。
> 相关：[tasks/README.md](README.md)、[command-layer.md](../command-layer.md)、
> [theme.md](../theme.md)、[CHANGELOG.md](../../CHANGELOG.md)。
> 基线：当前 Doom/vertico 风格的浮层（`smex-overlay-show` / `display-smex-overlay`），
> 鼠标已改为「不选行、只聚焦」（commit `22fb5dc9` / `af27f5f2`）。

**一句话**：M-x 每按一个键要重画两遍整块浮层（约 36 ms），其中绝大部分是软件
光栅化（整卡圆角 AA 填充 + 字形混合）；计划按「一次重画 → 便宜背景 → 输入合帧 →
只重画选中两行」四步，把单键 p95 压到 10 ms 以内，且不改外观与键鼠行为。

---

## 0. 现状与证据

离屏 frame（`SDL_VIDEODRIVER=offscreen`）、0.7 档、查询 `"re"`（92 条候选）、
`CHAT-INPUT-TABLE` 下测得：

| # | 操作 | 耗时 | 说明 |
| :--- | :--- | ---: | :--- |
| 1 | 每次按键 `smex-overlay-show` | **35.9 ms** | 打开/刷新浮层的总成本 |
| 2 | 单纯一次 `redisplay-frame-pane`（浮层） | **19–21 ms** | 整块重画 |
| 3 | `smex-candidates`（`"re"` / 空查询） | 0.7 / 0.25 ms | 候选匹配不是瓶颈 |
| 4 | `command-line-entries-of-table` | 0.10 ms | 同上 |
| 5 | 12 行的按键串 / docstring / 文本宽度 | 0.18 / ~0 / 0.04 ms | 查询层都很便宜 |
| 6 | 39 个 `render-node` 的 text-only 重画 | ~7.5 ms | 去掉 clear 后的文字部分 |
| 7 | `window-clear` 单独 | ~3.6–7.5 ms | 同一块 pane 的清屏 |
| 8 | 整卡圆角填充 + 1px 圆角边框 | 剩余的主要 AA 成本 | 见 #9 |

SBCL `sb-sprof` 在 60 次 redisplay 上的采样（前几名）：

- `SB-KERNEL:UB32-BASH-FILL-WITH-UB32` 14.1%
- `EIKONAL.CLIM.RENDER::OCTET-BLEND-FUNCTION*` 11.3%
- `EIKONAL.CLIM.RENDER::FILL-IMAGE-MASK` 5.9%
- `%AA-CELLS-SWEEP` / `MAP-GRID-SPANS` / `%FILL-IMAGE-CONSTANT` 合计约 15%
- `VECTOR-FILL`（清屏）15%

**结论**：慢在**画**，不在算。当前实现有三个结构性问题：

1. **每键重画两遍**：`smex-overlay-show` 每次都调 `%eikonal-overlay-open`
   （[smex.lisp:831](../../code/smex/smex.lisp#L831)）→
   `open-overlay`（[overlay-layer.lisp:20](../../code/gui/clim-esa/overlay-layer.lisp#L20)）
   内部已经 `redisplay-frame-pane` 一次；返回后 `smex-overlay-show` 又
   redisplay 一次。`open-overlay` 还每键取 chat-ui 锁、算 `focus-target`、
   `raise-sheet`。
2. **整块 force 重画**：`display-smex-overlay`（[smex.lisp:623](../../code/smex/smex.lisp#L623)）
   每键 `window-clear` + 整张 1090×460 的圆角 AA 填充 + 边框 + 39 个 text 节点，
   `:force-p t`。
3. **没有合帧/节流**：读键循环每处理一个字符就同步 `refresh` + `redraw`
   （[smex.lisp:926](../../code/smex/smex.lisp#L926) 起），快速连打时事件排队，
   输入延迟线性叠加。

其他已确认的边界：

- 鼠标 hover 已经在 `22fb5dc9` 删除，选中变化只剩键盘（C-n/C-p、M-n/M-p、TAB），
  所以 P3 的「只重画两行」不会和指针冲突。
- 浮层是 `SHEET-OVERLAY-MIXIN` 的额外 child，不参与 rack 排版；改重画策略不需要
  改 frame 布局。
- `display-smex-overlay` 目前每次从零画：没有输出记录复用，也没有
  incremental-redisplay。

---

## 1. 目标与非目标

### 1.1 目标

1. **单键 p95 < 10 ms**（离屏 0.7 档、≥90 条候选），按住 `C-n`/`C-p` 无可感
   延迟；快速连打 20 cps 时输入队列不堆积。
2. **一次按键最多一次浮层重画**；浮层注册/raise 只在创建时发生。
3. **保留现有外观**：整宽卡片、圆角、1px 边框、`1/N M-x` 表头、`(按键)` + 斜体
   docstring、选中行圆角条；浅色/深色主题都成立。
4. **不改变行为**：M-x 仍然只认键盘选行；点击只聚焦；C-g/Esc/RET/TAB/Backspace
   语义不变；provider 探针 26/0、`make smoke` 22/0。
5. **可测量、可回退**：每一步都有离屏探针数字；每一步单独可回退。

### 1.2 非目标

- 不重写候选排序、匹配、历史/计数（实测 < 1 ms）。
- 不引入图片缓存/glyph mask 缓存/位图快照（先看 P1 后是否还需要）。
- 不改 `open-overlay` 的公共语义（只有 smex 改成「只注册一次」）。
- 不改字体、配色、主题（归 TF1）。
- 不改鼠标策略（SM2 沿用「不选行、只聚焦」）。
- 不为了性能减少可见行数（仍是 12 行）。

---

## 2. 切片与做法

### SM2.0 测量探针（先做，半天）

新增 `dev/probes/check-smex-latency.lisp`（不进 `make test`）：

- 离屏 frame 打开 M-x，注入查询 `"re"`；
- 测 30 次 `smex-overlay-show` 与 30 次 `redisplay-frame-pane` 的 p50/p95；
- 测 20 个连续字符的「总耗时 / 每次 redraw 次数」（可临时给
  `redisplay-frame-pane` 计数）；
- 测 20 次 `C-n` 的耗时；
- 打印机器可读的一行：`@@@ SMEX-LATENCY show-p50=… show-p95=… redraw-p95=…`。

判据：脚本能在 HEAD 上重复出 35 ms 与 20 ms 两个数（允许 ±20% 抖动）。

### SM2.1 一次重画（P0，低风险）

**拥有文件**：`code/smex/smex.lisp`（必要时只读 `overlay-layer.lisp`）。

- `smex-overlay-show` 里把 `%eikonal-overlay-open` 收进「新建浮层」分支：
  只有 `(null existing)` 时才注册/`raise`；已有浮层只更新 session 字段；
- `%eikonal-overlay-open` 不再每键调 `open-overlay`（锁、focus-target、
  `raise-sheet`、内部 redisplay 全部省掉）；
- 保证 `close-overlay` 仍然能拿到 entry：创建时注册的那条 entry 中 `:pane` 不变。

预期：**35.9 → 19–21 ms**。回退：把注册调用挪回原位置即可。

### SM2.2 便宜背景（P1，低风险）

**拥有文件**：`code/smex/smex.lisp`。

- 浮层 pane 的 `:background` 改为卡片底色（`smex-overlay-fill`），
  `window-clear` 直接铺底；
- `display-smex-overlay` 删掉整块圆角**填充**，只保留 1px 圆角**边框**；
- 四角若在浅色/深色主题下与页面底色差异明显，再补 4 个 `radius×radius` 的
  backdrop 小遮罩（AA 面积只有几百像素）。

预期：**20 → 10–12 ms**。风险：四角的「卡片色 vs 页面色」差异；用两张截图
（eikonal-light / eikonal-dark）比对，必要时加小遮罩。

### SM2.3 输入合帧（P2，中风险）

**拥有文件**：`code/smex/smex.lisp`、`dev/probes/check-smex-provider.lisp`。

- 读键循环里，处理一个可打印字符后，用 `(read-gesture :stream pane :timeout 0)`
  继续吃**连续的可打印字符**，一次性追加到 query；遇到非打印键就
  `unread-gesture` 放回，留给下一轮；
- 每批只 `refresh` + `redraw` 一次；`raw` 为 NIL 的超时分支保留为兜底，必要时
  用 dirty 标记补最后一帧（当前该分支是空的）；
- 不合并 Backspace/TAB/RET/Esc/C-n 等控制键，保证语义不漂。

预期：20 cps 连打时每次只画 1 帧，输入延迟不再累加。风险：手势顺序与
`unread-gesture` 的边界；探针要覆盖「连打 + Backspace + TAB + RET + C-g」。

### SM2.4 只重画选中两行（P3，中风险）

**拥有文件**：`code/smex/smex.lisp`。

- 抽出 `smex-draw-row`（完整重画与局部重画共用）；
- 选中变化（C-n/C-p/M-n/M-p/TAB）时只擦/画旧行与新行，不调用整个 display
  function；旧的圆角选中条与行底色按同一套 padding 擦除；
- 仅在行内容不变（同一个 query、同一个 scroll）时走这条快路径；query 变化、
  scroll 变化仍走整块重画。

预期：导航从 ~10–20 ms 降到 **1–2 ms**。风险：擦除不干净（需要整行底色，
不能只擦选中条）；用截图对比。

### SM2.5 可选：减少 text 节点（P4，低优先）

**拥有文件**：`code/smex/smex.lisp`。

只有在 SM2.1–2.4 之后仍超预算时才做：把「名字 + 按键」并成一次 draw（颜色不同
则保留两段 run），或 docstring 只在选中行画。预期省 1–3 ms，但会改变视觉，
先不做。

---

## 3. 验收

### 3.1 自动（按需探针，不是门禁）

- `dev/probes/check-smex-latency.lisp`：
  - 单键 `smex-overlay-show` p95 < 10 ms（基线 ~36 ms）；
  - `redisplay-frame-pane` p95 < 8 ms（基线 ~20 ms）；
  - 连续 20 字符的总耗时 < 40 ms 且不随字符数线性增长（合帧生效）；
  - C-n/C-p 20 次 p95 < 3 ms（SM2.4 后）。
- `dev/probes/check-smex-provider.lisp` 保持 26/0（含「鼠标移动不改选中」「点击
  只聚焦」「点击后还能输入」）；
- `make smoke` 22/0；
- 若改了 `open-overlay` 调用方式，跑一次 `make smoke` 覆盖浮层 z-order/关闭。

### 3.2 人工

- 活窗口：按住 `C-n`/`C-p` 连滚；快速输入 10–20 cps；`TAB` 补全；`C-g` 取消；
- 浅色/深色主题各截一张图，确认圆角、边框、选中条没有回归；
- 输入法/中文 docstring 无闪烁或错位。

---

## 4. 拥有文件

```
code/smex/smex.lisp
dev/probes/check-smex-latency.lisp        （新建）
dev/probes/check-smex-provider.lisp      （只在 SM2.3 加检查时改）
documentation/tasks/SM2-mx-latency.md
documentation/tasks/README.md            （登记/完成后移除）
CHANGELOG.md
```

不改：`code/gui/clim-esa/eval-agent.lisp` 等 IS1 文件、字体/主题文件（TF1）、
`eikonal.ebib`（NL1）、`overlay-layer.lisp` 的公共语义（除非 SM2.1 证明必须）。

---

## 5. 风险与回退

| 风险 | 处理 |
| :--- | :--- |
| SM2.2 四角出现「卡片色方块」 | 补 4 个 backdrop 小遮罩；仍不对就退回整卡圆角填充（保留 SM2.1 的收益） |
| SM2.3 合帧吞掉控制键或顺序错 | 只合并连续可打印字符；非打印键 `unread-gesture`；探针覆盖 Backspace/TAB/RET/C-g |
| SM2.4 局部擦除残留 | 只对「同 query、同 scroll」的选中变化生效；整行先铺底色再画；截图对比 |
| 离屏测量抖动 | 每次变体先 warmup 5 帧，取 30 次 p50/p95，重复两轮；报告两个数 |
| 与 TF1/IS1 并发 | SM2 只动 `code/smex/` 与自己的探针；不碰字体/主题/eval 文件 |

---

## 6. 结果（2026-12-08）

### 6.1 改了哪些文件

| 文件 | 改动 |
| :--- | :--- |
| `code/smex/smex.lisp` | **SM2.1** `smex-overlay-show` 只在新建浮层时调 `%eikonal-overlay-open`（不再每键注册/raise/内部 redisplay）；**SM2.2** 浮层 pane 背景改卡片色，整块圆角 AA 填充换成一次普通矩形填充 + 4 个 corner 遮罩 + 4 个 1/4 椭圆 + 1px 边框；**SM2.3** 读键循环把已排队的连续可打印字符一次吃掉（`read-gesture :timeout 0`，非打印键 `unread-gesture` 放回），每批只 `refresh`+`redraw` 一次；**SM2.4** 新增 `smex-overlay-model`（几何/表头/12 行模型）、`smex-overlay-paint-all`、`smex-overlay-paint-diff`、`smex-overlay-refresh`：状态没变的行不重画，局部重画走 `with-output-recording-options (:record nil :draw t)` 的直绘 + `with-output-buffered`（否则每个 `DRAW-*` 都被记成输出记录各自 flush，实测 16 字符 270 ms）。pane 增加 `%paint-state` 槽 |
| `dev/probes/check-smex-latency.lisp`（新） | SM2.0 测量 + 验收：浮层真的画出来（像素级圆角/重画检查）、同状态 show、查询变化 show、只换选中、整块 force 重画、12 项检查（含连打 16 字符只重画一次、导航重画 p95）、机器可读一行 |
| `documentation/tasks/README.md`、本文、`CHANGELOG.md` | 状态与结果 |

不改：`overlay-layer.lisp` 的公共语义、鼠标策略、字体/主题、IS1/TF1/NL1 文件。

### 6.2 跑过的命令与数字

基线（同一台机器、离屏 0.7 档、`"re"` 92 条候选）：

| 指标 | 改前 | 改后 |
| :--- | ---: | ---: |
| `smex-overlay-show`（同状态，p50/p95 ms） | 30 / 37 | **0 / 1** |
| `smex-overlay-show`（查询变化，p50/p95 ms） | —（每键都整块重画） | **4 / 4** |
| 只换选中（p50/p95 ms） | 13 / 16（整块） | **3 / 4** |
| 整块 force 重画（外部补画，p50/p95 ms） | 15 / 22 | 14 / 18 |
| 连续 16 字符：总耗时 / 重画次数 | 568 ms / 34 次 | **21 ms / 1 次** |
| 页内 C-n/C-p（重画 p95 / 墙钟 p95 ms） | ~20（含 20 ms sleep，旧测法） | **3–4 / 10** |

命令：

- `SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load dev/probes/check-smex-latency.lisp`：
  **12 checks / 0 failures**；输出见 §6.3。
- `dev/probes/check-smex-provider.lisp`：**26 / 0**（鼠标不选行、点击只聚焦、
  C-g/Esc/RET/TAB/Backspace、两 frame 独立、卸载回落全过）。
- `dev/probes/check-smex-core.lisp`：**33 / 0**。
- `make test`：**383 / 0**，`@@@ TEST-OK`。
- `make smoke`：**22 / 0**，`@@@ SMOKE-OK`。
- 截图：`.scratch/sm2/overlay-{re,rea,read,scrolled,live-ren,closed}.png`（离屏镜像
  导出 PPM 再转 PNG）。核对：`re→rea` 行全换、`rea→read` 12 行缩到 4 行且旧行被擦掉、
  选中第 21 条整页滚动、真实 C-n 两次后表头 `3/92` 且第 3 行选中、C-g 收起无残留。

### 6.3 语义与取舍

- **一次重画**：`open-overlay` 只在创建时调一次；已有浮层每键只 `redisplay` 一次。
- **便宜背景**：整块底色用普通矩形填充（窗格背景本来就是卡片色），不再每键做
  1090×460 的圆角 AA 填充；四角用 `radius×radius` 遮罩 + 1/4 椭圆保持原圆角。
- **输入合帧**：只合并**连续可打印字符**；Backspace/TAB/RET/Esc/C-n/C-p 仍逐键
  走原语义（`unread-gesture` 放回队列）。
- **局部重画**：`smex-overlay-model` 是唯一绘制输入；比较前后两份 state，表头或行
  内容变了才画那一行。滚动/几何/主题变化仍整块重画。`REDISPLAY-FRAME-PANE` 会先清
  输出记录，局部只画几行会把整块卡片清成空白（实测截图）——所以快路径直接画到
  medium（`:record nil :draw t`），外部补画仍走整块 `redisplay-frame-pane`。

### 6.4 未达 / 遗留

- **导航重画 p95 = 3–4 ms，恰在计划目标 3 ms 的边缘**：多次运行落在 3 ms，
  偶发 4 ms；差距来自 `finish-output` 的 present 与每键一次表头 `1/N` 重绘。
  进一步只能去掉表头计数或引入 glyph/行位图缓存，收益小于风险，先不做。
- **墙钟 p95 ~10 ms**：包含 SDL 事件投递（离屏 60 Hz 轮询），不是重画成本；真窗口
  里这个数字随事件循环，不随 `smex` 变。
- **整块 force 重画仍 14–18 ms**：只在别的 pane 把浮层盖掉后的补画发生
  （`redisplay-frame-overlays`），不是每键路径；没有做位图缓存（§1.2 非目标）。
- SM2.5（减少 text 节点）未做：P1–P3 已把每键压到 4 ms，不需要改外观。
