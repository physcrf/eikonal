# HiDPI 审计与方案（T3a）

> 状态：T3a 审计完成；T3b 作者已批准（2026-12-07），第一切片已落地
> （`EIKONAL_HIDPI=1` opt-in + drawable/window ratio），**原生 2x 渲染未完成**，
> 仍需带缩放的真显示器验证。
> 本文只读 `../eikonal.clim` 的 SDL2 后端，不改它。背景见
> git 历史。

> 2026-12-16 默认后端切换到 SDL3；同一个 `EIKONAL_HIDPI` opt-in 和
> `MIRROR-FRAMEBUFFER-SCALE` 已随 SDL3 后端移植
> （`../eikonal.clim/backends/sdl3/window.lisp`、`medium-hw.lisp`），原生 2x
> 仍未完成。以下 T3a/T3b 审计保留 SDL2 时期原文。

## 1. 现状（代码事实）

| 项 | 事实 | 位置 |
| --- | --- | --- |
| 高质量 DPI 窗口标志 | 窗口 flag 只有 `(:hidden :resizable)`，**没有** `:allow-highdpi` / `SDL_WINDOW_ALLOW_HIGHDPI` | `../eikonal.clim/backends/sdl2/window.lisp:38`、`medium-hw.lisp:320`、`medium-sw.lisp:51` |
| 窗口尺寸 | `SDL_GetWindowSize` 返回窗口坐标（逻辑像素） | `../eikonal.clim/backends/sdl2/window.lisp:176` |
| renderer 输出尺寸 | `SDL_GetRendererOutputSize` 已有绑定，注释明确「framebuffer 可能和窗口尺寸不同（HiDPI）」 | `../eikonal.clim/backends/sdl2/window.lisp:170`（注释）、`../eikonal.clim/sdl2/src/render.lisp:220` |
| display DPI | `SDL_GetDisplayDPI` 绑定存在，**没有调用点** | `../eikonal.clim/sdl2/src/spec/*.spec`、`video.lisp` 无包装 |
| 逻辑缩放 | `*ui-scale*` 由 `EIKONAL_UI_SCALE` / 桌面配置探测；只放大逻辑布局，不请求物理像素 | `code/gui/clim-esa/base/ui-scale.lisp` |
| 字体度量 | CLIM text style 的 size 按当前 scale 计算，渲染仍走 window 坐标 | `ui-scale.lisp`、`typesetting/clim/metrics.lisp` |
| 发丝线 | 1px 在逻辑坐标下画，HiDPI 时会被后端放大成 1.5/2 物理像素 | `chat-presentation-draw-*` 的 1px 边框 |

**结论**：当前是「逻辑缩放」，不是真 HiDPI。`EIKONAL_UI_SCALE=1.5` 会让
布局/字体变大，但 SDL 仍以 1x framebuffer 渲染；发丝线和字形不会按物理像素
变清晰。

## 2. 候选方案（T3b，跨仓）

### 方案 A：`SDL_WINDOW_ALLOW_HIGHDPI` + renderer 输出尺寸

- 在 `create-window` 的 flags 加 `:allow-highdpi`（window.lisp 与 medium-hw 两处）。
- 启动时取 `SDL_GetRendererOutputSize`，得到 `framebuffer/window` 比例（1.5/2）。
- CLIM 的 sheet 单位仍是窗口坐标；绘制时由 medium 把坐标/线宽/字体 size 乘
  framebuffer ratio，或在 renderer 上设置逻辑尺寸（SDL_RenderSetLogicalSize）
  并把输出尺寸交给字体度量。
- 输入坐标（指针）保持窗口坐标，不需要反算；只有**像素级**绘制（发丝线、
  光标块、图片）要按物理像素对齐。
- 回退：`SDL_GetDisplayDPI`/输出尺寸拿不到时 ratio=1.0，行为与今天一致。

代价：改 `eikonal.clim` 的 window/medium 层（跨仓，需作者批准）；字体度量要
知道 ratio，否则「字体放大但布局按逻辑」；图片/SVG 的像素密度要单独处理。
风险：foreign 指针/窗口生命周期；与 core dump 的兼容性需要重测（U7b 已证
core 开窗可行，但 HiDPI 是新路径）。

### 方案 B：只用 SDL_RenderSetLogicalSize

- 不请求 ALLOW_HIGHDPI，仅设置 logical size；SDL 内部可能仍按 1x 输出，清晰度
  不保证。**不作为候选**。

### 方案 C：桌面 1x + `EIKONAL_UI_SCALE`

- 今天的行为。0.7/1.0/1.5 只改逻辑尺寸；清晰度不变。保留为回退。

## 3. 验收（T3b 才适用）

- 1x/1.5x/2x 三档截图在**原生分辨率**下清晰（不是把逻辑图放大）。
- 1px 发丝线是 1 物理像素；布局不漂；`EIKONAL_UI_SCALE` 语义不变。
- 没有 high-DPI 时回退 1x 不出错。
- 多显示器动态切换、Wayland fractional scaling 不在本轮。

## 4. 本轮做了什么

- 只读审计（本文件）；没有改 `../eikonal.clim`。
- 没有 1.5x/2x 原生截图：需要 T3b 的跨仓实现，不能拿逻辑缩放冒充。

## 5. T3b 第一切片（2026-12-07）

作者批准后，`../eikonal.clim` 加了两个小东西（commit `bba62db`）：

- `EIKONAL_HIDPI=1` 时顶层窗口 flags 加 `:allow-highdpi`（sdl2-hw 与 sdl2-sw
  两个后端）；默认关闭，1x 桌面行为不变。
- `MIRROR-FRAMEBUFFER-SCALE`：用 `SDL_GetRendererOutputSize` 与
  `SDL_GetWindowSize` 算 drawable/window 比例；未知/1x 给 NIL，调用方按 1.0。

**这不是原生渲染**：frame/texture 仍按窗口坐标分配，`copy-texture-to-output`
仍把逻辑帧缩放到 drawable。要真正 1 物理像素发丝线与清晰字形，下一步必须让
render medium 按 framebuffer 比例分配图像/字体度量，同时保持窗口坐标不变；
这需要重做 `image-mirror` 的 region→image 映射与输入坐标换算。

验证：`EIKONAL_HIDPI=1 make smoke` 5/5（offscreen display 是 1x，所以只证明
flag 不炸，不证明 2x 清晰度）；没有 1.5x/2x 原生截图。T3b 只落了第一切片、原生 2x
未完成（未开任务窗口；后续按本地 `tasks/bugs/README.md` 建 ledger）。
