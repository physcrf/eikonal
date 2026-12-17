# HiDPI（SDL3 原生 2x）

> 状态：current；最后核对：2026-12-17。SDL3 原生 2x 渲染已落地，**仍需真实 2x 显示器
> 验收**；SDL2 显式回退保留逻辑帧 + 缩放呈现路径。

## 1. 实现（SDL3）

- **镜像图像按像素密度分配**：`eikonal.clim.render:mirror-image-scale` 取代写死的 1x 图像
  尺寸；`%set-image-region` 按 `ceil(逻辑尺寸 × scale)` 分配 `image-mirror`。
  `sdl3.mirror` 在窗口创建时读 `SDL_GetWindowPixelDensity`，`EIKONAL_HIDPI=1` 时使用实际
  密度，默认仍是 1x。
- **逻辑坐标不变**：render medium 的 device/native transformation 与 region 在图像侧乘
  pixel scale；sheet geometry、窗口尺寸、指针和输入法坐标仍是逻辑坐标；
  `medium-copy-area` 也在同一图像坐标系工作。
- **原生字形**：`font-at-scale` 按 pixel scale 生成 zpb-ttf 或 FreeType 字体；普通水平/
  垂直文本用缩放后的字形 mask 与 advance，排版/对齐仍用逻辑字体。旋转或 `transform-glyphs`
  的仿射字形路径仍用逻辑 1x mask 放大。scale 变化事件（`:window-shown`、
  `:window-display-scale-changed`、`:window-pixel-size-changed`、`:window-display-changed`）
  重新读窗口像素密度；变化时经专用 window-configuration 事件重新分配镜像图像并整帧重绘。
- **测试覆盖**：`EIKONAL_HIDPI_SCALE=<n>` 在 1x 显示器上强制图像像素比例（测试/调试，不
  改变真实窗口显示比例）；`note-unexpected-downscale` 比较逻辑尺寸。逻辑缩放
  `EIKONAL_UI_SCALE` 仍可用：只放大逻辑布局，不请求物理像素。

## 2. 验证

`SDL_VIDEODRIVER=offscreen`、X11、Wayland 下 `eikonal.clim.sdl3/test` 覆盖强制 2x 图像尺寸/
颜色/文字位置、逻辑字号放大的字形盒测量，以及两条 scale 事件路径；`eikonal.clim/test`、
`eikonal.clim.raster-image/test` 与 SDL2 回退 `eikonal.clim.sdl2/test`、`eikonal.sdl2/test`
是回归面。`make smoke` 在普通 1x 与 `EIKONAL_HIDPI_SCALE=2.0` 强制 2x 下都应通过；强制 2x
下滚动探针 `check-caret-editor-scroll`、`check-caret-code-scroll` 验证滚动后的像素与整块刷新
一致；`check-sdl-click-translator` 的已知失败（caret 不移动）不是缩放回归。

## 3. 仍未验证

无真实 2x 显示器：原生清晰度、1.5x 分数缩放、跨显示器切换和窗口系统实际呈现未做人工截图
验收（强制 scale 只验证几何、像素数据与事件路径）；仿射/旋转文字不是原生字形（普通编辑
文本是）；SDL2 后端未升级，仍是逻辑帧 + 缩放呈现。
