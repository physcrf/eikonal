# RD10 输入响应：光标滚动与编辑的分配/GC 优化

> 状态：`completed`（待效果确认）（2026-12-30 立案；2026-12-30 完成 RD10.1–10.3，余下问题见 §4.5 与 [RD9](../roadmap.md#5-rd9-规模文档的增量布局与分配gc)）。
> 来源：作者 2026-12-30 报告「当前 eikonal 光标移动和编辑还是卡顿不咋跟手」，要求看如何优化。
> 范围：主编辑区的光标滚动、正文/公式编辑热路径的分配与 GC；保持布局、公式排版、绘制结果与交互语义不变。
> 不做：不改文档/页面格式；不引入新的渲染后端；不降低 AA/公式绘制质量；不把公式布局交给外部引擎；不重开 RD8 的公式键入刷新框架。
> 相关：[debugging.md](../debugging.md)、[公式键入探针](../../dev/probes/check-rd1-formula.lisp)、[RD9 规模布局](../roadmap.md#5-rd9-规模文档的增量布局与分配gc)。

## 0. 一句话

把光标带动滚动和连续编辑时的每步分配与 GC 压下来：先消除标题带每次查询字段都复制整份节点表的浪费，再为公式轮廓 AA 绘制加可复用的掩码缓存，最后用 `derivations.eikon` 的每步墙钟、分配、GC 数据验收。

## 1. 现状（2026-12-30，离屏 SDL，`.scratch/derivations-copy.eikon`）

- 文档：1629 节点、约 25k 字符、公式密集；主题 eikonal-default，UI scale 0.7。
- 光标连续向下 120 步（99 步带动滚动）：
  - 每步墙钟 p50≈10ms、p90≈25ms、p95≈27–29ms、max≈175ms；
  - 累计分配约 **1.59GB**（约 13MB/步），28 步触发 GC，GC 累计 331ms；
  - 多步出现 150–175ms 长尾（其中约 164ms 是 GC）。
- 连续退格 20 次：
  - 多数 6–23ms，个别 84/139ms；每键约 5.4MB 分配，部分步触发 42ms GC。
- 分配 profile（游标滚动）：`%AA-UPDATE-STATE` 所在的公式轮廓填充约 58%，路径构建约 10%，标题带重复字段查询约 11%；其余为文本 glyph、拷贝、布局。
- 分配 profile（退格）：AA 轮廓约 25%，标题带约 9%，行盒克隆约 10%，普通文本 glyph 约 9%。

## 2. 目标

- 光标滚动和连续编辑不再是「大部分 CPU 花在 AA/临时对象分配，随后长 GC 停顿」。
- 不改变像素结果（同一位置滚动后像素 == 整块刷新后像素），不改变公式字形/间距/命中/选区。
- 用可重复的离屏数据记录每步 p50/p95、alloc/步、GC 次数与总 GC 时间；至少把 GC/分配显著压低，不能只让 CPU 采样少几个点。

## 3. 切片

| 切片 | 内容 | 出口 |
| :--- | :--- | :--- |
| RD10.1 标题带字段查询 | `eikonal-document-field` 查标题节点时不要调用 `document-nodes` 复制整份节点表；保持标题/副标题字段语义 | 标题带热路径不再随节点数线性分配；标题带测试与 eikonal 测试通过 |
| RD10.2 公式轮廓掩码缓存 | 公式 outline 的 AA 轮廓按 glyph 形状 + 设备线性变换 + 亚像素相位缓存 alpha 掩码；缓存命中直接 `fill-image-mask`，不命中才构建 path/AA | 滚动/编辑的 AA 路径与分配显著下降；像素对比和现有公式探针通过 |
| RD10.3 复测与余量 | 复测 `derivations-copy.eikon` 的滚动/退格 p50/p95、alloc、GC；按 profile 决定是否继续做行盒克隆、普通 glyph 或其它缓存 | 记录前后对比；若仍 >目标，按证据再开下一小片 |

**总体验收**：`make test`、`make test-fast`、相关离屏探针通过；光标滚动/编辑的每步分配和 GC 明显下降；滚动像素对比无差异；不引入新的视觉或布局回归。

## 4. 实现记录

### 4.1 改动文件

- `code/eikon/eikonal-document.lisp`
  - 标题带字段查询查标题节点时不再调 `document-nodes`（`SIMPLE-DOCUMENT` 上会把整份节点表复制成 list），改用 `document-node-count` + `document-node-at` 只取第一个顶层节点；标题/副标题的字段语义不变。
- `code/math/formula-draw.lisp`
  - `medium-draw-polygon-contours*` 增加 `&key cache-key`；`outline-contours-output-record` 保存该 key，`replay-output-record` 重放时继续传递；`draw-glyph-outline` 传入 glyph 名、亚像素位置和设备线性变换。
  - 新增公式轮廓 alpha 掩码缓存：键为 glyph 形状 key + 设备线性变换 + 亚像素相位 + 掩码宽高；命中直接 `fill-image-mask`，未命中才走 AA 路径并保存 8-bit alpha 掩码。缓存是 ink 无关的，填充颜色仍在绘制时从 `medium-ink` 取；上限 8192，超限清空；`*outline-mask-cache-enabled-p*` 供像素对照回退直接 AA。
  - 新增 `%draw-cached-outline-contours`、`%outline-contours-device-bounds`、`%outline-contours-mask-paths`、`%make-outline-contours-mask`、`%fill-outline-contours-mask`。轮廓边界计算与掩码路径构建改为 double-float 未装箱算术；`%make-outline-contours-mask` 用行循环清 ARGB 图（二维数组不能直接 `fill`）。
  - 曾尝试把轮廓专用变换改成 double-float 数组并替换通用 `transform-positions`，实测分配反而升高（约 550MB 对 453MB），已回退，最终仍走通用 `transform-positions`。
- `eikonal.clim/extensions/render/vectors.lisp`
  - `aa-line-f` 不再调 `aa::line-f`：它内部的 `(* +cell-width+ n)` 通用算术会逐坐标装箱；改为先转 double-float、声明类型，按 `aa::line-f` 相同的 `round` 取整后直接调 `aa::line`。只改算术表示，取整语义与像素结果保持一致。

### 4.2 前后数字（离屏 SDL，`.scratch/derivations-copy.eikon`，同机）

- 光标连续向下 120 步（99 步滚屏）：
  - 前：p50≈10ms、p90≈25ms、p95≈27–29ms、max≈175–193ms；累计分配约 **1.59GB**（约 13MB/步）；28 步触发 GC，GC 累计约 331ms。
  - 后：p50≈5ms、p90≈14ms、p95≈16–18ms、max≈104–110ms；累计分配约 **446–453MB**（约 3.7–3.8MB/步）；8 步触发 GC，GC 累计约 100ms。
  - 每步分配约降 71%，GC 触发从 28 步降到 8 步。
- 连续退格（20/60 键）：
  - 热键典型 6–10ms（60 键样本 p50=6ms、p90=13–14ms）；分配约 4.5–5.9MB/键；
  - 仍有偶发 70–120ms GC 尖峰（20 键样本 75–79ms；60 键样本 109–123ms）；部分样本还伴随 SBCL 自身的 `Problem forcing cache flushes` 内部告警。这不是 AA 导致的，见 §4.5。
- 公式键入探针 `dev/probes/check-rd1-formula.lisp`：
  - display/inline 连打 30 字、连删 15 字的 repaint p95 为 **4–10ms**（此前约 15–17ms）；每键仍落局部行带，full=0、fallback=0。

### 4.3 验证命令

- `make test` → 核心检查 388/0，`TEST-OK`（含 doc-refs 文档引用检查）。
- `make test-fast` → 539/0，`TEST-FAST-OK`。
- `eikonal.clim/test` → 2655/0（需 `XDG_CACHE_HOME` 指向可写目录）。
- `eikonal.clim.raster-image/test` → 96/0。
- `eikonal.clim.sdl3/test`（`SDL_VIDEODRIVER=offscreen`）→ 180 checks，0 failures。
- `dev/probes/check-rd1-formula.lisp` → `RD8-FORMULA-OK`。
- `dev/probes/check-formula-retained-translation.lisp` → 通过。
- 像素等价探针 `.scratch/check-mask-pixel-equivalence.lisp`：缓存开启 vs 关闭（强制直接 AA）在文档顶部与滚动后重绘均为 **0 像素差异**；缓存条目数 510 / 612。

### 4.4 分配 profile 剩余热点

- 光标滚动（每步约 3.8MB）：公式掩码生成约 27%（首次绘制/新相位）、通用 `transform-positions` 约 23%、轮廓边界计算约 15%；其余为文本 glyph、标题带、视口重录等。
- 退格编辑：`%CLONE-LINE`/整篇布局重建约 25%，公式掩码绘制合计约 19%，普通文本 glyph 约 12%。

### 4.5 遗留

- 连续编辑仍有偶发 70–120ms GC 尖峰，主要来自 `%CLONE-LINE`/整篇 layout 重建，属于 RD9（规模文档的增量布局与分配/GC）范畴；本轮不继续微调 AA 来掩盖它。
- 滚动剩余分配中约 27% 来自新亚像素相位的公式掩码生成。减少相位数量会影响亚像素对齐，需单独评估视觉差异，本轮不动。
- `dev/deps.sexp` 的 pin 已过期（与本任务无关，未更新）。
- 任务按规则标为 `completed`（待效果确认）；请作者在真窗确认跟手程度。若仍感编辑卡顿，按 §4.4 开 RD9 切片处理布局重建，而不是继续改 AA。
