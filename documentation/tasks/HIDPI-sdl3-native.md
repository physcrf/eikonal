# SDL3 原生 HiDPI（2x）渲染

> 状态：`completed`（待效果确认，2026-12-16；无真实 2x 显示器，强制 scale 验证）。
> 来源：作者 2026-12-16「sdl3的hidpi是否比sdl2好些」「好的，继续做。不过目前没有2x显示器」。
> 相关：[hidpi.md](../hidpi.md)、[SDL3 任务页](SDL3-sdl3-migration.md)、[eikonal.clim README](../../../eikonal.clim/README.md)、[SDL3 绑定说明](../../../eikonal.clim/sdl3/README.md)。
> 提交：`eikonal.clim` `f30b221`。

## 目标

让 SDL3 后端按窗口像素密度在物理像素网格上分配帧图像和字形，
同时保持 sheet、窗口和输入坐标的逻辑语义；处理窗口 display-scale /
pixel-size 变化；在没有 2x 显示器时也能用可复跑的强制 scale 测试验证。

## 改动

- **图像像素比例**：新增 `eikonal.clim.render:mirror-image-scale` 通用函数；
  `%set-image-region` 按 `ceil(逻辑尺寸 × scale)` 分配镜像图像。SDL3 mirror
  记录 `pixel-scale`，创建窗口时从 `SDL_GetWindowPixelDensity` 取值。
- **逻辑坐标与图像坐标分离**：`render-medium-mixin` 的 device/native
  transformation 与 device/native region 在图像侧乘上 scale；sheet geometry、
  指针、剪贴板、IME 坐标保持逻辑坐标。
- **原生字形**：新增 `font-at-scale`；zpb-ttf 按 scale 提高 DPI，FreeType 按
  scale 提高像素尺寸。普通文本快路使用缩放字体的字形 mask 与 advance，
  排版/对齐仍使用逻辑字体；仿射（旋转/`transform-glyphs`）路径仍使用逻辑
  1x mask 经矩阵放大。
- **scale 事件**：`:window-shown`、`:window-display-scale-changed`、
  `:window-pixel-size-changed`、`:window-display-changed` 刷新 mirror 的
  pixel scale；变化时通过专用 window-configuration 事件重新分配图像并整帧
  重画。
- **测试钩子**：`EIKONAL_HIDPI_SCALE=<n>`（或内部 `*sdl3-hidpi-scale-override*`）
  允许在 1x 显示器上强制图像像素比例；`EIKONAL_HIDPI=1` 仍为真实高密度
  窗口的 opt-in。
- **SDL2**：未改；SDL2 仍是逻辑帧缩放到 drawable。

## 验证

- `SDL_VIDEODRIVER=offscreen`、X11、Wayland 的 `eikonal.clim.sdl3/test` 均为
  **179 checks，0 failures**。新增测试强制 2x 图像并检查尺寸、颜色与文字
  位置、字形盒尺寸随 scale 增长，以及 `:window-display-scale-changed` 和
  `:window-pixel-size-changed` 事件会更新 scale 并重分配图像。
- `eikonal.clim/test` 2236/2236、`eikonal.clim.raster-image/test` 81/81；
  SDL2 回退测试 `eikonal.clim.sdl2/test` 139/139、`eikonal.sdl2/test`
  85/85。
- eikonal `make smoke`：普通 1x 和 `EIKONAL_HIDPI_SCALE=2.0` 强制 2x 均
  **25 检查 / 0 失败**。
- 强制 2x 下 eikonal 滚动探针 `check-caret-editor-scroll`、
  `check-caret-code-scroll` 均为 6/0；`check-sdl-click-translator` 6/1
  （切换前已知的 caret 失败，非缩放回归）。

## 仍未验证 / 后续

- 没有真实 2x 显示器：原生清晰度、1.5x 分数缩放、跨显示器移动和窗口系统
  实际呈现尚未人工截图验收；强制 scale 只验证几何、像素数据和事件路径。
- 旋转/`transform-glyphs` 的仿射文字仍是逻辑 1x 字形经矩阵放大，不是原生
  2x。
- SDL2 后端没有升级到原生 HiDPI。
