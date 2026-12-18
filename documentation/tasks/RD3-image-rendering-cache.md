# RD3 图片对象绘制与显示缓存

> 状态：`completed`（待效果确认）（2026-12-19；RD3.0–RD3.2 已落地；RD3.4 与页复用
> 整合验收通过，Figure 4 页首次绘制 69ms、同页 retained 15ms、强制整帧重录 34ms；
> RD3.3 清晰度复核：当前 96dpi 325×238 → 954×699 显示可读，按“按清晰度需要决定”
> 未额外改默认 DPI/预渲染）。
> 来源：作者 2026-12-18 报 Figure 4 在 eikonal 中被缩小且偏左；诊断发现图片
> 缩放没有生效。修正后图片能按目标尺寸显示，但 main_v2 上 Figure 4 的强制整页
> 历史重建约 546ms。范围：图片对象显示尺寸缓存、渲染后端的图片 pattern 快速
> 绘制、必要时 PDF 显示 DPI/预渲染；与 RD2.3 页复用衔接，不重做 RD2 的块记录/
> 页复用。
> 相关文件：
> [image.lisp](../../code/eikon/image/image.lisp)、
> [paint-boxes.lisp](../../code/typesetting/clim/paint-boxes.lisp)、
> [document-surface-paint.lisp](../../code/gui/clim-esa/document-surface-paint.lisp)；
> `eikonal.clim` 的 `extensions/render/`、`silex/drawing/`，以及
> `eikonal.pdf/image-provider.lisp`。

## 0. 一句话

图片缩放修好后，954×660 的 Figure 4 每页重建要花数百 ms；首要嫌疑是通用
pattern ink 的逐像素合成，而不是缺少目标尺寸的 pattern 缓存。下一步先做图片
显示尺寸缓存和渲染后端的图片快速路径，再与 RD2.3 的页复用合并验收。

## 1. 输入事实与 RD3.0（已完成，工作树）

- 用户症状：Figure 4 被缩小、偏左、没有居中。
- 根因：图片盒自身是 954×660，content x=62.5，版心宽 1079，盒本身居中；
  绘制通过 `WITH-DRAWING-OPTIONS :TRANSFORMATION` 缩放，但
  `MEDIUM-DRAW-PATTERN*` 只变换 x/y 后把 medium 变换恢复为 identity，pattern
  自身不随变换缩放，于是以原生 325×224 画在盒的左上角。
- 修正（[image.lisp](../../code/eikon/image/image.lisp)）：把 pattern 包成带
  缩放变换的 `TRANSFORMED-PATTERN`，再在目标位置、identity 变换下绘制。
- 当前显示：325×224 → 954×660，content x=62.5，版心 1079；离屏 app 截图
  `.scratch/user-fig4.png`。新 PDF 本身是 325×224（5.9cm 高），旧图约
  325×290（7.7cm 高）；高度变矮来自新图资产，本任务不改图源或 `.eikon` 的
  图片宽度。
- 性能基线（本轮离屏探针与 main_v2 整页，非 p95；纯层图片探针与整页口径不同）：
  - 强制整页历史重建：约 **546ms**（离屏 main_v2）；此前在 live app 中图片误以
    小尺寸绘制时约 170ms。
   证据 `.scratch/probe-user-fig4-timing.out`。
  - 当前 `DRAW-INLINE-OBJECT` 图片绘制单次探针：约 **647ms**。
    证据 `.scratch/probe-image-time.out`。
  - 预先把 325×224 nearest 放大到 954×658：约 **6ms**；但再以
    native image-pattern 走通用 pattern fill 绘制：约 **484ms**。
    证据 `.scratch/probe-image-prescale.out`。
  - 结论：目标尺寸 pattern 缓存只解决缩放计算，主成本在渲染后端的 pattern
    ink 路径；先要 profile 页重建中的图片占比，再改路径。
- 点击路径上更早的两个问题已另修，不在本任务重复：Figure 4 的
  nearest-cursor 回退从 6493ms 降到 0ms；retained history 的页窗口顶部对齐
  修复后，跨页滚动本身不再每次点击都整页重录；剩余的是首次跨页后点击的
  页历史重建。
- 本轮只做了离屏 app 与纯层探针验证，未复跑完整测试套件；图片改动的回归
  测试随 RD3.1/RD3.2 补。

## 2. 目标与非目标

目标：
- 保持 Figure 4 954×660、x=62.5、居中的显示，同时让页重建不再被图片绘制
  的数百 ms 主导。粗目标（待复测确认）：图片绘制 ≤ 约 50ms，Figure 4 强制
  重建 ≤ 约 200ms；不设滚动 p95 数值门槛，以 RD2 的验收口径为准。
- alpha、深色主题背景、缩放质量、点击/presentation 行为不变；显示缓存有界，
  源文件、页号、DPI、pattern 代际变化能正确失效。
- 与 RD2.3 页复用衔接，不重复实现页复用。

非目标：
- 不通过把图画小/改回原生像素来掩盖性能；不改 Figure 4 PDF 尺寸比例、
  `.eikon` 图片宽度或图源。
- 不改 document 模型、排版引擎、数学字体缩放、表格题注/列宽。
- 不重做 RD2.1–RD2.3 的块记录 ink、重复 presentation 或页复用；需要共享
  `document-surface-paint.lisp`/记录缓存文件的切片先与 RD2 负责人约定边界。

## 3. 切片（待开工）

### RD3.1 显示尺寸 pattern 缓存（中）

**现状**：`DRAW-INLINE-OBJECT` 每次绘制都按 `image-display-size-for` 求目标
宽高；图片对象现有的 `%pattern` 是源像素尺寸（PDF 为 96dpi 页 raster），
并非显示尺寸。nearest 放大 954×658 只要约 6ms，但复用缓存不应改变
`IMAGE-OBJECT-PATTERN` 的原生像素语义（导出仍走源/原生 pattern）。

**做法**：

- 为实际显示尺寸缓存一个目标尺寸 pattern/像素数组；目标来自显式 `:width`、
  `:max-width` 或版心 auto-fit。
- 缓存键包含源/缓存键、目标宽高、pattern 代际；`REFRESH-IMAGE-OBJECT` 清掉
  显示缓存；APNG/动画不能缓存成固定帧。按对象或全局设置字节预算与淘汰。
- 先量清缩放计算是否仍在首击重建关键路径，避免把 6ms 的活当成主收益。

**验收**：同图后续重建不重复缩放；源文件、页号、DPI、图片内容变化后像素
更新；透明 PNG、白底 PDF、深色主题不出现黑边/透明错误；内存不随页面重放
无限增长。

### RD3.2 渲染后端图片快速路径（高，主收益）

**现状**：`MEDIUM-DRAW-PATTERN*` 的 basic-medium fallback 会把 pattern 包成
translation 后的 transformed-pattern，`with-brushes` 因而不是直接
`%rgba-pattern` 分支，而是通用 `otherwise` 逐像素 `design-ink` 取样再合成；
954×658 约 484ms。单纯预缩放仍走这条路径，所以数字没有明显改善。

**做法**（先 profile，再选一个）：

1. 对“纯平移的 image-pattern”做快速路径：在渲染层直接按 offset 索引 pattern
   数组，保留现有 alpha 合成和裁剪，避免通用 transformed-pattern 取样。
   旋转/任意仿射 pattern 继续走通用分支。
2. 若快速路径需要缩放，用已有 `copy-image`/`%medium-draw-image` 或优化的
   nearest/双线性采样输出目标尺寸；全不透明 pattern 可用快速复制，透明 pattern
   不能直接覆盖目标像素，必须保留 alpha 合成。
3. 通用路径兜底；不以关闭 alpha、裁剪或 presentation 换速度。

**验收**：同一探针下图片绘制从数百 ms 降到几十 ms 量级；Figure 4 强制重建
目标回到约 200ms；透明 PNG、PDF 白底、深色主题、缩放/裁剪/滚动无残影；
presentation 命中、点击行为和像素一致；有前后计时与像素对比证据。

### RD3.3 PDF 显示分辨率/预渲染（中，按清晰度需要决定）

**现状**：325×224 的 PDF 页 raster 放大到 954×660，清晰度上限是 96dpi。
快速路径完成后如果画面仍明显发糊，再考虑按目标显示尺寸选择 PDF DPI，或在
异步解码线程生成显示位图。不要直接把“提高全局默认 DPI”作为默认改法。

**约束/验收**：缓存键含页号/DPI/目标尺寸；导出仍用原 PDF；后台解码不能占
整页重建线程；缓存有界；大 PDF/多图页不出现解码或内存退化；Figure 4 清晰度
可接受。

### RD3.4 与 RD2.3 页复用整合（大，最终收益）

首次跨页后点击仍会触发页历史重建；RD2.3 负责页复用，RD3 只负责让图片在
重建/重放中不再成为数百 ms 的主成本。先在 RD2.3 之外测量图片部分，不要在
RD3 里复制页复用代码。与 RD2 负责人约定共享文件和验收时间窗。

**出口**：Figure 4 所在页在滚动后首次点击不再出现 500ms 级图片阻塞；无图片页
的滚动/点击不退化；RD2.3 页复用命中与 RD3 快速路径一起验收。

## 4. 验收（合起来）

- 图片显示正确：954×660、x=62.5、居中；透明/深色主题/缩放/裁剪正常。
- 强制重建与滚动有前后对照；大图不再主导页重建；RD2.3 页复用仍正常。
- 为图片绘制尺寸/快速路径至少补一条可重复探针或测试，留档命令与数字。
- 显示缓存/预渲染有失效与内存上限验证。

## 5. 记录

- 2026-12-18：立案。RD3.0 前置缩放修正已在工作树；证据
  `.scratch/user-fig4.png`、`.scratch/probe-user-fig4-timing.out`、
  `.scratch/probe-image-time.out`、`.scratch/probe-image-prescale.out`。
  RD3.1–RD3.4 优化切片未开工；RD2.3 页复用仍由 RD2 负责人推进。
- 2026-12-18：RD3.1 显示尺寸 pattern 缓存落地
  [image.lisp](../../code/eikon/image/image.lisp)。
  - 图片对象新增 `%DISPLAY-PATTERN` / `%DISPLAY-PATTERN-KEY` 单槽缓存；
    `%IMAGE-DISPLAY-PATTERN` 的键含源 pattern 对象（解码代际）、目标宽高、
    PDF 页号与 DPI。只缓存静态图片；有 `%ANIMATION` 的对象返回 NIL，不把固定
    帧钉死在显示缓存；安装动画时也清掉这两个槽。目标尺寸等于原生尺寸时不生成副本。
  - `%SCALED-IMAGE-PATTERN` 按渲染器 transformed-pattern 的像素映射
    `floor(x*sw/dw+0.5)` 生成最近邻 ARGB 副本，右/下边界夹到最后一个源像素，
    避免旧路径越界取样；不是 image-pattern 的目标或超过每对象 64MB 预算时，
    继续走原来的 transformed-pattern 兜底。`REFRESH-IMAGE-OBJECT` 清两槽，
    源文件、页号、DPI、对象内容变化都重新生成。
  - 快速路径只在命中缓存时直接 `DRAW-PATTERN*` 原生目标尺寸 pattern；
    重复重放不再缩放，第二次绘制复用同一个 pattern 对象。
  - 新探针 [check-image-display-cache.lisp](../../dev/probes/check-image-display-cache.lisp)：
    10 项全过（首次生成、尺寸/像素/alpha 保留、二次复用、重复重放不增长、
    目标尺寸变化重算、源 pattern 换新重算、refresh 清空、动画跳过）。
  - 回归：`check-image` 42/42、`check-image-cache` 16/16、
    `check-image-render` 6/6、`check-image-apng` 51/51、
    `check-image-provider` 42/42、`check-image-async` 7/7。
  - 量级（`probe-image-prescale-now.out`，325x238 → 954x658）：缩放宽高约
    **7ms**，缓存后的原生 pattern 绘制约 **371ms**。因此 RD3.1 的收益是避免
    每次重放重复缩放与重复分配，约 7ms 的缩放不是主成本；RD3.2 渲染后端
    图片快速路径仍是数百 ms 的主要来源。
- 2026-12-18：RD3.2 渲染后端图片快速路径落地。配套改动在
  `eikonal.clim` commit `03f085b`（`extensions/render/backend/medium.lisp`、
  `extensions/render/image.lisp`）。
  - 给 `EIKONAL.CLIM.INTERNALS::MEDIUM-DRAW-PATTERN*` 加
    `RENDER-MEDIUM-MIXIN` 的 primary method：plain `IMAGE-PATTERN`、identity
    sheet transformation 时直接处理；不透明区域用 `COPY-IMAGE`，半透明区域用
    `BLEND-IMAGE`，矩形裁剪按整数像素切，非矩形裁剪/非 identity 变换回退到
    `CALL-NEXT-METHOD` 通用路径。绘制后通知 mirror dirty region。
  - 修复 `BLEND-IMAGE` 在不同源/目标数组且 `sx=sy=dx=dy=0` 时落入 `(t nil)`
    静默不画的 bug；不同数组现在直接走前向合成。
  - 新探针 [check-image-render-fast-path.lisp](../../dev/probes/check-image-render-fast-path.lisp)：
    8 项全过。它用同一 ARGB 数组的 plain `%RGBA-PATTERN` 作为通用逐像素参考，
    对比 native `IMAGE-PATTERN` 快速路径：不透明/半透明、透明/深色背景、小数
    坐标、矩形裁剪、负坐标裁剪、非矩形裁剪回退，像素完全一致。
  - 量级：954x658 不透明 pattern 快速路径约 **2ms**，通用逐像素路径约
    **275ms**（warm，含新建 canvas；实测脚本输出在
    `.scratch/rd3-image-render-fast-path.out`）。eikonal 的 Figure 4 内联图片
    重复绘制：首绘约 **37ms**（含 RD3.1 显示缓存缩放），后续约 **1–2ms**；
    单次探针含 canvas 创建约 145ms（改前约 647ms）。
  - 回归：`check-image` 42/42、`check-image-cache` 16/16、
    `check-image-render` 6/6、`check-image-apng` 51/51、
    `check-image-provider` 42/42、`check-image-async` 7/7；
    [check-image-display-cache.lisp](../../dev/probes/check-image-display-cache.lisp)
    10/10。
  - 注意：当前快速路径要求 sheet native/device transformation 均为 identity，
    有缩放（HiDPI）或旋转的 sheet 仍走通用路径，行为正确但无此加速；标准矩形
    裁剪外的复杂裁剪也回退。旧的 `probe-user-fig4-timing.sh` 在当前 main_v2
    上拿不到强制整页重建（输出 `:PATTERN NIL`、covers-before T，刷新 1ms），
    因此页级强制重录的最终数字还需在 RD2.3/页复用验收时用新的场景复测。

### 2026-12-19：RD3.3 清晰度复核与 RD3.4 页复用整合验收

- RD3.3（按清晰度需要决定）：实际 Figure 4 PDF 页面在 96dpi 下为 325×238，
  页面 `:width 954` 时显示为 954×699。查看真实离屏 frame 截图
  `.scratch/rd3-image-page.png`：图例、坐标标签和曲线在 954×699 下可读，未见
  明显“发糊到不可用”的退化；按任务页“按清晰度需要决定”和“不要把提高全局默认
  DPI 作为默认改法”的口径，本轮不改默认 DPI，也不增加额外的预渲染缓存路径。
  现有显示缓存键已含页号/DPI/目标尺寸，导出仍走原 PDF，后台解码也已经是现有路径。
- RD3.4 与 RD2.3 页复用整合：新增探针
  [check-rd3-image-page.lisp](../../dev/probes/check-rd3-image-page.lisp)：7/7。
  - 页方言 `.eikon` 中放入实际 Figure 4 PDF 图片（`:page 1 :width 954`）和足够
    上下填充文本；离屏 editor frame 隐藏聊天面板后打开，图片先走现有后台异步解码。
  - 图片基础 pattern 为 325×238，RD3.1 显示缓存生成 954×699；同页第二次刷新
    复用 RD2.3 的 content record（wrapper `eq`）；首绘图片页 69ms、同页 retained
    15ms、强制整帧重录 34ms，均低于 500ms 的 RD3.4 阻塞阈值。图片已不再是数百 ms
    的页重建主成本。
  - 截图：`.scratch/rd3-image-page.ppm`（查看副本 `.scratch/rd3-image-page.png`）。
  - 无图片页的滚动/点击回归由 RD2.3 的 `check-page-reuse`（6/6）和
    `check-caret-scroll-stream-ghost`、`check-caret-editor-scroll`、
    `check-scroll-display-erases` 覆盖；图片绘制本身由
    `check-image-render-fast-path`（8/8）和 `check-image-display-cache`（10/10）
    覆盖。
  - 限制：原 `main_v2.eikon` 不在当前工作区，无法直接复现当时的 546ms 页面
    重建；该探针使用真实 Figure 4 PDF 图片和合成填充页，结果用于图片页成本与
    页复用整合的验收，而不是 main_v2 全页基准的替代品。
