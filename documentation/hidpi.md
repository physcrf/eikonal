# HiDPI 审计与方案（T3a/T3b，含 SDL3 原生 2x）

> 状态：T3a 审计完成；T3b 第一切片已落地（2026-12-07）；SDL3 原生 2x 渲染
> 已落地（2026-12-16），**仍需真实 2x 显示器验收**。
> 本文的 T3a/T3b 审计基于当时的 SDL2 后端；SDL3 原生实现见 §6。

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

## 5. T3b 第一切片（2026-12-07，SDL2 时期）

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

## 6. SDL3 原生 2x（2026-12-16）

默认后端切到 SDL3 后，原生 HiDPI 路径在 SDL3 后端实现；SDL2 后端保留 §5 的
逻辑帧 + 缩放呈现路径。

### 6.1 实现

- **镜像图像按像素密度分配**：`eikonal.clim.render:mirror-image-scale` 取代
  写死的 1x 图像尺寸；`%set-image-region` 按
  `ceil(逻辑尺寸 × scale)` 分配 `image-mirror`。`sdl3.mirror` 在窗口创建时读取
  `SDL_GetWindowPixelDensity`，`EIKONAL_HIDPI=1` 时使用实际密度，默认仍是 1x。
- **逻辑坐标不变**：render medium 的 device/native transformation 与
  device/native region 在图像侧乘上 pixel scale；sheet geometry、窗口尺寸、
  指针和输入法坐标仍是逻辑坐标。缓存/滚动用的 `medium-copy-area` 也在同一
  图像坐标系中工作。
- **原生字形**：`font-at-scale` 按 pixel scale 生成 zpb-ttf（提高 dpi）或
  FreeType（提高像素尺寸）字体；普通水平/垂直文本使用缩放后的字形 mask 和
  advance，而排版/对齐仍用逻辑字体。旋转或 `transform-glyphs` 的仿射字形
  路径仍用逻辑 1x mask 由矩阵放大，这一条路径不是原生 2x。
- **scale 变化**：`:window-shown`、`:window-display-scale-changed`、
  `:window-pixel-size-changed`、`:window-display-changed` 会重新读取窗口像素
  密度；变化时通过专用 window-configuration 事件重新分配镜像图像并整帧重绘。
- **测试覆盖**：`EIKONAL_HIDPI_SCALE=<n>` 可在 1x 显示器上强制图像像素比例，
  用于强制 2x/2.5x 的镜像图像、字形盒、颜色和 scale 事件测试。这是测试/调试
  覆盖，不改变真实窗口的显示比例。`note-unexpected-downscale` 改为比较逻辑
  尺寸，避免高密度 back buffer 被误判为布局 downscale。

### 6.2 验证

- `SDL_VIDEODRIVER=offscreen` 下 `eikonal.clim.sdl3/test` **179/179**；
  X11、Wayland 同为 **179/179**。测试包含强制 2x 图像尺寸/颜色/文字位置、
  逻辑字号放大的字形盒测量，以及 `:window-display-scale-changed`、
  `:window-pixel-size-changed` 两条事件路径。
- `eikonal.clim/test` 2236/2236、`eikonal.clim.raster-image/test` 81/81、
  SDL2 回退 `eikonal.clim.sdl2/test` 139/139、`eikonal.sdl2/test` 85/85。
- `make smoke` 在普通 1x 环境和 `EIKONAL_HIDPI_SCALE=2.0` 强制 2x 环境均通过
  （25 检查/0 失败）。
- 强制 2x 下 eikonal 的两个滚动探针 `check-caret-editor-scroll`、
  `check-caret-code-scroll` 均为 6/0（滚动后的像素与整块刷新一致）；
  `check-sdl-click-translator` 仍为切换前已记录的 6/1（caret 不移动），
  不是缩放回归。

### 6.3 仍未验证

- 没有真实 2x 显示器：原生清晰度、1.5x 分数缩放、跨显示器切换和窗口系统
  实际呈现未做人工截图验收；强制 scale 测试只验证几何、像素数据与事件路径。
- 仿射/旋转文字仍不是原生字形；普通编辑文本是原生字形。
- SDL2 后端没有升级；`hidpi.md` §5 的第一切片仍是它的 HiDPI 行为。
