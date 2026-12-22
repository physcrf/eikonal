# RD5 显示热路径收尾：跨页重建与呈现脏区

> 状态：`completed`（待效果确认）（2026-12-21 立案；RD5.1 归因后按实测把 RD5.2
> 改为状态栏图标光栅缓存；RD5.3/5.4 条件未触发）。
> 来源：作者 2026-12-21 要求「实话评价，eikonal 的 gui 是否卡顿」后追问修改规划，
> 要求把规划写进 tasks。评价结论是常规输入/光标移动已经不卡，剩余可感知成本是
> 滚动跨过 retained page 边界时重建一页（约 18ms 一次）与每步仍接近整窗的 present。
> 范围：先确认尖峰归因，再消跨页重建；present 脏区与重内容只有在前一片后仍构成
> 目标障碍时才做。不改 document 模型、排版算法、字体映射和交互语义。
> 相关：
> [profile-editor-caret-long.lisp](../../dev/probes/profile-editor-caret-long.lisp)、
> [key-latency.lisp](../../dev/tools/key-latency.lisp)、
> [check-page-reuse.lisp](../../dev/probes/check-page-reuse.lisp)、
> [document-surface-paint.lisp](../../code/gui/clim-esa/document-surface-paint.lisp)、
> [document-surface-repaint.lisp](../../code/gui/clim-esa/document-surface-repaint.lisp)、
> 已归档的 RD4 与 RD2/RD3（历史查 git 提交）。
>
> 本页登记计划，不是已开窗的实现记录。开工前由作者确认切片与顺序；结果写回 §5。
>
> **2026-12-21 实测更正**：RD5.1 逐页计数显示普通滚动步 `refresh=0`、`rebuild=0`，
> 跨页步反而是 4–5ms；周期性 15–19ms 尖峰与 GC 对应（状态栏图标每次光标移动
> 重画，抗锯齿 stroke 路径每步分配约 1MiB）。原「跨页重建」前提不成立，RD5.2
> 按证据改为图标位图缓存，详见 §5。

## 0. 一句话

普通滚动步已经 4–5ms；剩下的 p95 是每约 20 步跨一次 retained page 边界时重建、
replay 一页（约 18ms），且每步 present 仍覆盖接近整个 pane。先确认尖峰来源，
再用重叠/滑动页或 tile 消掉跨页重建；present 脏区作为条件切片排在后面。

## 1. 基线（2026-12-21，工作树实测）

环境：SBCL 2.6.0.debian、SDL3 3.4.2 硬件端口、offscreen 驱动、本机
TRX40 / Ryzen Threadripper 3990X；**不是真实显示器与 2× HiDPI 验收**。

```sh
SDL_VIDEODRIVER=offscreen sbcl --non-interactive \
  --load dev/probes/profile-editor-caret-long.lisp
EIKONAL_KEY_TRANSCRIPT=1000 SDL_VIDEODRIVER=offscreen sbcl --non-interactive \
  --load dev/tools/key-latency.lisp
```

- 400 行文本、300 步光标移动，其中 278 步带动滚动：
  - 滚动步每步毫秒大多 4–5ms，每约 20 步出现一次 18–19ms；另见 21/34/45ms 的
    启动期离群值。全部滚动步 p50 约 4–5ms、p95 约 18–19ms。
  - 非滚动步 1–4ms（p50 约 2–3ms）。
  - 探针 6/6 通过：没有 `WINDOW-CLEAR`、非滚动不整块重录、最终像素与整块刷新一致。
    证据 `.scratch/eval-caret-profile.out`、`.scratch/profile-editor-caret-long.flat.txt`。
- 聊天输入框、20 键：60 条对话中位 7ms / 最大 18ms；1000 条对话中位仍 7ms /
  最大 27ms。打字延迟与对话条数基本无关；证据
  `.scratch/eval-key-latency.out`、`.scratch/eval-key-latency-1000.out`。
- 现有页复用探针最新记录（2026-12-21 01:03，markdown 文档）：
  同页 retained wall=12ms、强制重录 wall=27ms；跨页重建 record=6ms、replay=7ms。
  证据 `.scratch/rd43-final-check-page-reuse.out`。
- RD4.1 已测但性能目标未达：去掉了 blit-scroll 末尾的整 pane 补报，但搬运目的区 +
  露出带 + 光标区本就覆盖整个 pane，present 面积仍约 633916（正文 pane 610812 +
  info 条），p50/p95 不变。依据：RD4 归档任务页（git 历史）。
- 代码现状明确写着「跨页仍会按 window-start 重建」：
  `document-surface-paint.lisp` 的 `*document-surface-reuse-recorded-page*` 文档串。
  这与 profile 中每约 20 步一次 18ms 的周期性尖峰吻合，但**尚未用逐页计数证实**。
- 当前 worktree 还有其它未提交改动；本任务立案只动了本页与 tasks/README，未改生产代码。

## 2. 目标与非目标

目标：
- RD5.1 把 18–19ms 周期尖峰归因到跨页 retained page 重建（若是 GC 或其它路径，
  按测量结果改计划，不硬套本页）。
- RD5.2 让日常滚动跨过 page 边界时不再重建整页：300 步 profile 的 p95 从
  18–19ms 向基础步（约 5–7ms）收敛，目标 <10ms；跨页 record-ms 接近 0。
  目标是方向，不设数值门禁；达不到就记录数字与原因，不为追数破坏不变量。
- present 与重内容只在 RD5.2 后仍妨碍日常体感时立项，先量后改。
- 像素与整块重录一致；selection、caret/decoration、presentation 命中、
  hit-test、滚动条、页复用、跨页残影都不回归；真实 X11/Wayland 有验收证据。

非目标：
- 不引入 HarfBuzz/Pango 或新的文字整形依赖；不重写 SDL 事件循环或上 GPU
  文本排版栈（沿用 RD4 已确认的结论）。
- 不改文档模型、排版算法、字体映射、交互语义；不通过缩小每页内容来「消灭」
  跨页重建成本。
- 不重开 RD4 已完成项：硬件默认端口、轴对齐 stroke 快路、字形合成快路、
  output-record setter 快路、info 条直接绘制。
- 不新增 CI 或 p95 数值门禁；不把离屏探针通过当作交互完成。

## 3. 切片（待开工，默认顺序 5.1 → 5.2 → 条件 5.3/5.4）

### RD5.1 定位周期尖峰（小，只测量；先做）

**现状**：profile 已能给出每步毫秒与 `WINDOW-CLEAR`/整块刷新计数，但没有每步
是否跨 retained page 边界、是否触发 GC、是否重建/复用页的标记；因此 18ms 周期
目前只是与页边界时间吻合的假设。

**做法**：

- 在探针侧（不是生产常开 instrumentation）记录每步：页边界是否变化、内容
  record 是否重建、record/replay 毫秒、`get-bytes-consed` 量或 GC 计数；
  必要时复用 `document-surface-last-record-ms`/`last-replay-ms`。
- 同探针重跑 offscreen、真实 X11、Wayland，以及 `EIKONAL_HIDPI_SCALE=2.0`
  的 2× 场景；分别记基础步与边界步的 p50/p95。
- 若确认是跨页重建，进入 RD5.2；若是 GC/其它，先把证据写回 §5 再改切片。

**验收**：给出「18ms 步 = 跨页重建」的逐页计数或同等证据；记录各驱动/2× 基线；
不修改生产绘制路径。探针改动可重复运行。

### RD5.2 消跨页重建（大，主收益）

**现状**：`document-surface-redraw` 的 retained 命中要求 window-start/window-height
与录制时一致；滚动到页外就按新 window-start 重录当前页并 replay。普通步已走
`document-surface-blit-scroll` 的像素搬运，所以成本集中在跨页那一步。

**做法**（先做最小可验证的一种，不并行铺两条）：

1. 重叠/滑动 retained page：录制时向页边界两侧多覆盖一屏左右（或让页随滚动
   滑窗扩展/裁剪），window-start 在小幅移动时仍落在已录范围内；replay 偏移按
   现有 `页起点 - 滚动` 规则处理。页缓存必须有明确的上界与失效条件。
2. 若重叠页在 presentation 坐标、命中或内存上代价过大，再评估按行/按块 tile
   录制，跨页只重录新露出的 tile，并合并 presentation 索引。
3. 不改变像素结果；不恢复整 pane `WINDOW-CLEAR`；`*document-surface-reuse-recorded-page*`
   的既有开关/探针语义保留。

**风险**：retained 记录坐标、presentation 命中/describe、selection 高亮、
scrollbar thumb、跨页残影/空白、页缓存随滚动无界增长。

**验收**：同一 300 步 profile 下边界步不再出现 18–19ms 周期尖峰，p95 向 <10ms
收敛或给出未达原因；跨页 record/replay 毫秒记录前后对照；
[check-page-reuse.lisp](../../dev/probes/check-page-reuse.lisp)、
`check-caret-editor-scroll`、`check-scroll-display-erases`、
`check-caret-scroll-stream-ghost`、selection/hit-test/presentation 相关探针通过；
像素与整块重录差 0；至少一次真实窗口跨页滚动验收。

### RD5.3 收窄 present 脏区（中，条件：RD5.2 后基础步仍偏慢）

**现状**：RD4.1 证明滚动的搬运目的区加露出带/光标区在并集上覆盖整个 pane，
只去补报不能缩小 present；每步仍呈现接近整窗。基础步若在 2×/软件端口上成为
体感瓶颈再做。

**做法**（先测后选）：

- 评估窗口表面跟随滚动或保留上一帧纹理/tile 呈现，避免整窗上传；
  保留现有 `COPY-AREA` 与精确重画路径作为回退；需要改 `eikonal.clim` 时同步
  pin 并跑其测试。
- 只改 present/上传，不改变记录坐标与命中语义；不恢复影子帧/双重录制。
- 硬件与软件端口都要有像素与残影验证；硬件端口失败回退路径不破坏。

**验收**：present 面积/次数、p50/p95、事件循环 CPU 前后对照至少一项改善且无
>10% 回归；真实 X11/Wayland 滚动、按住方向键、滚轮、滚动条拖动无残影；
`eikonal.clim` 三套件与应用探针通过。收益不足或风险过高就只留测量并关闭。

### RD5.4 重内容滚动专项（中，条件：实测有热点）

**现状**：本页基线只覆盖纯文本与聊天输入；1000 条对话打字中位 7ms。公式/表格/
图片/超长对话的**滚动**尚未在本次评价中单独测量，不能预先假设是热点。

**做法**：

- 先给公式、表格、图片页和 19k 节点级转录各跑一次滚动/光标移动 profile，
  记录 p50/p95 与热点；没有实测热点的类别不立项优化。
- 只有确认某类内容主导 re-record/replay 或合成时，才复用 RD2/RD3/RD4 已有
  图片/公式缓存与快路；不重复实现页复用，不引入新依赖。

**验收**：每类有前后数字与可重复探针；不改变导出、字体、点击/presentation
语义；不做无测量依据的大重构。

### 顺序与边界

- 默认一次只推进一个切片：RD5.1 → RD5.2 → 视结果决定 RD5.3 / RD5.4。
- RD5.2 若需改 `document-surface-paint.lisp` 的记录/页复用结构，先确认 RD2/RD3
  的验收边界（共享文件、像素与命中探针），不要与 RD5.3 同时改同一文件。
- 切片可逆；不达标可只留探针与数字并关闭，不放松像素/命中/残影验收换速度。

## 4. 验收（合起来）

- 日常滚动跨页不再出现周期性 18–19ms 重建步；p50/p95 与每步毫秒列表有前后
  对照，目标 p95 <10ms（不设门禁）。
- 滚动/编辑/选择/命中/呈现与整块重录像素一致；无残影、无空白、无滑行。
- 记录改动命令、数字、参与测试的文件与遗留；相关离屏探针按上列逐一切片跑。
- 至少一次真实 X11/Wayland 的跨页滚动与按住方向键验收；2× 与软件端口若未
  单独验收必须写明。

## 5. 记录

- 2026-12-21：立案（`design`，未开工）。只新增本任务页并在
  [tasks/README.md](README.md) 当前队列登记；未改生产代码。基线见 §1：
  300 步/278 滚动步 p50 4–5ms、p95 18–19ms，周期 18–19ms 步疑似跨页重建；
  同页 retained 12ms vs 跨页 record 6+replay 7ms；1000 条对话打字中位 7ms。
  下一步从 RD5.1 的逐页计数开始，确认归因后再动 RD5.2。
- 2026-12-21：RD5.1（只改探针）完成。[profile-editor-caret-long.lisp](../../dev/probes/profile-editor-caret-long.lisp)
  每步记录 `:page-changed`、`record-ms/replay-ms/clear-ms/refresh-ms`、`:gc-ms`、
  `:consed`、`refresh`，并写 `profile-editor-caret-long.steps.txt`。复测 278 个滚动步：
  - offscreen：`refresh=0`、`page-changed=7`、`rebuild=0`；周期 15–19ms 步与 GC 时间
    对齐（`gc-ms` 总计 114ms；12/278 步 ≥10ms，max 27ms）。
  - 真实 X11、Wayland、2× offscreen 也均 `refresh=0`/`rebuild=0`，同一批周期尖峰
    （基线 12/12/16/11 步 ≥10ms）。按 nearest-rank 取的滚动步 p95 为 5–10ms；任务页
    立案时记的 18–19ms 在本机没有以分位数值复现，但周期尖峰复现。结论是 **GC，不是
    跨页重建**：原因在状态栏每次光标移动重画 `draw-editor-status-bar`，`draw-ui-icon`
    的圆角矩形反复重组抗锯齿 stroke 路径（分配采样里约占 47% 分配）。
- 2026-12-21：RD5.2（按实测改切：状态栏图标位图缓存）。[ui-icons.lisp](../../code/gui/clim-esa/ui-icons.lisp)
  为带明确不透明背景、整数尺寸/坐标的 `draw-ui-icon` 缓存 pixmap；状态栏调用传
  `:background (pane-background pane)`，先填背景再画图标，之后整块拷贝。缓存按
  图标/尺寸/线宽/墨色/背景/镜像像素比例/端口分键，并在 HiDPI 镜像下按物理像素
  比例绘制位图；没有可靠背景或非整数坐标时仍走矢量路径，像素不变。结果（278 滚动步，
  nearest-rank p95）：

  | 驱动/场景 | 基线 p50/p95/max，≥10ms 步数，GC ms | 改后 p50/p95/max，≥10ms 步数，GC ms |
  | :--- | :--- | :--- |
  | offscreen | 4/6/26，12，114 | 4/4/17，5，54 |
  | X11 | 4/6/39，12，178 | 4/5/17，6，52 |
  | 2× offscreen | 7.5/10/45，16，133 | 7/9/50，6，92 |
  | Wayland | 5/6/44，11，144 | 5/6/41，5，95 |

  普通滚动步没有跨页重建，页面复用仍由 `*document-surface-reuse-recorded-page*` 与既有
  blit-scroll 快路负责，所以没有改 `document-surface-paint.lisp` 的记录/页复用结构。
- 2026-12-21：验证。`check-page-reuse.lisp`、`check-caret-editor-scroll.lisp`、
  `check-scroll-display-erases.lisp`、`check-caret-scroll-stream-ghost.lisp`、
  `check-scroll-dirty-region.lisp`、`check-selection-single-truth.lisp`、
  `check-hit-test-fallback.lisp` 通过；dired 同尺寸截图与迁移前基线在 1× 与 2× 均
  diff=0；真实 X11 与 Wayland 各跑过 300 步 profile；`make test`/`make doc-refs` 通过。
  `check-cursor-motion.lisp` 的块内 C-k 用例在当前 HEAD 与基线 worktree 同样失败，
  是既有问题，与本任务改动无关。
- 2026-12-21：RD5.3/5.4 条件未触发。RD5.2 后日常基础步 4–9ms，已低于 10ms 目标；
  剩余离群是 retained history 整棵平移的分配触发 GC（采样仍集中在
  `document-surface-translate-content`），不是 present 面积或重内容主导。若以后要消
  剩余 GC 尖峰，先评估把 history 平移延迟到 expose/replay/hit-test 再做（要同时改
  光标安全网与指针命中前的同步），不要在 RD5.3 里顺手改。
