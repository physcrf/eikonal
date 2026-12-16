# SDL3 eikonal.clim 后端迁移到 SDL3

> 状态：`completed`（待效果确认；SDL3.0–SDL3.7 已落，2026-12-16 默认已切 sdl3）。
> 复核：2026-12-15 按审查补入基线提交/工作树事实、SDL3 类型层与事件关键字变化、
> 窗口逻辑/像素尺寸区分、surface 格式与渲染返回值、测试隔离、主线程约束和跨仓引用清单。
> 来源：作者 2026-12-15「规划一下sdl3」「sdl2先不动」「就按你现在规划的来，规划写入tasks」。
> 范围：在 eikonal.clim 新建 SDL3 FFI 绑定系统与并行 CLIM 后端；现有 sdl2 后端保持原样；默认切换原定另行确认，2026-12-16 已确认并切换。
> 相关：[eikonal.clim README](../../../eikonal.clim/README.md)、[eikonal.clim.asd](../../../eikonal.clim/eikonal.clim.asd)、[SDL2 后端说明](../../../eikonal.clim/backends/sdl2/README.org)、[SDL2 绑定 autowrap](../../../eikonal.clim/sdl2/src/autowrap.lisp)、[CLIM 能力矩阵](../../../eikonal.clim/documentation/clim-capabilities.md)。

## 0. 一句话

用 `autowrap` + `c2ffi` 从 SDL3 头文件生成绑定，新建 `eikonal.clim.sdl3` 后端，与现有 sdl2 后端并存；先让离屏测试和实际窗口验证齐平，再单独决定是否切换默认后端。2026-12-16 作者确认后默认已切到 sdl3，sdl2 保留为显式回退。

## 1. 现状（2026-12-15，代码与环境事实）

> 以下是开工前快照；SDL3 实现与最终结果见 §5。

- 当前只有 SDL2 后端。CLIM 后端系统/包是 `eikonal.clim.sdl2`，源码在 `backends/sdl2/`；SDL FFI 绑定系统/包是 `eikonal.sdl2`（生成层为 `eikonal.sdl2.ffi`），源码在 `sdl2/`。两者都在本仓库，但仍是两个系统、两套包；CLIM 后端依赖绑定系统，绑定不依赖 CLIM。
- 绑定用 `cl-autowrap` + `c2ffi`，`sdl2/src/spec/` 里的 spec 预生成并提交，不在加载时根据头文件生成。重新生成需要 `c2ffi` 可执行文件。
- 后端、扩展和测试直接引用了 78 个不同的 `eikonal.sdl2.ffi.functions:` 函数名，另有 `eikonal.sdl2:` 下的少量高层辅助函数。事件分发由 11 个 `define-sdl2-handler` 定义承担，后端测试约 1233 行。
- 绑定与后端包含本地补丁（例如 `sdl2/src/events.lisp` 的并发保护与 SBCL core 恢复、`backends/sdl2/utilities.lisp` 的 X11 错误处理器），不能只移植生成的 FFI 代码。
- 外部引用面：`eikonal.clim.asd` 默认依赖 `eikonal.clim.sdl2`；`silex/windowing/ports.lisp` 的 `*server-path-search-order*` 当前是 `(:sdl2 :null)`；eikonal 仓库有 35 个文件引用 sdl2 符号（含约 26 行 `eikonal.sdl2.ffi:` 引用），探针和文档直接引用 `eikonal.sdl2.ffi` 与 `eikonal.clim.sdl2` 内部符号。
- 当前环境：已安装 `libsdl3-dev`（`pkg-config --modversion sdl3` = 3.4.2），头文件在 `/usr/include/SDL3`；尚未安装 `c2ffi`、`clang`、`cmake`。当前会话有 `DISPLAY=:0` 与 `WAYLAND_DISPLAY=wayland-0`。
- 主线程边界（2026-12-15 用 C 探针对 3.4.2 核对）：在子线程调用 `SDL_Init(SDL_INIT_VIDEO)` 并创建隐藏窗，offscreen、X11、Wayland 都成功；SDL3 文档在非 Apple 平台把“主线程”定义为调用 `SDL_Init` 的线程，但 video/event API 仍标为主线程调用，Apple 平台要求真正的进程主线程。当前后端在独立 Lisp 进程上跑 SDL 循环（`backends/sdl2/port.lisp` 的 `%init-port`/`%loop-port`），Linux 初始范围可沿用，但这是后续平台的前置约束。
- 仓库 TODO 已明确方向：`drop cl-sdl2 in favor of raw libsdl3 bindings (use autowrap)`。
- 当前基线：README 记录 `eikonal.clim.sdl2/test` 离屏 139/139；但当前 `eikonal.clim` 工作树有 10 个已改文件与 1 个未跟踪文件（含 `backends/sdl2/keyboard.lisp`、`tests/keyboard.lisp`），HEAD 为 `d28a7a0`，而 `eikonal/dev/deps.sexp` 仍 pin `30b4504`。开工前必须把对照基线绑到具体 commit+工作树状态，复跑 `eikonal.clim.sdl2/test` 与 `eikonal.sdl2/test` 并记录检查数。

## 2. 目标与非目标

### 目标

- 新建可独立加载、测试的 SDL3 绑定系统 `eikonal.clim.sdl3.ffi`，不依赖 `eikonal.sdl2`、不加载 `libSDL2`。
- 新建并行后端 `eikonal.clim.sdl3`，提供 `:sdl3-soft` 与 `:sdl3-hw`，功能与现有 sdl2 后端对齐。
- 移植现有绑定测试与后端测试，离屏和真实窗口验证都通过。
- 文档中能清楚看到 sdl3 的加载方式、端口类型和已知差异。

### 非目标

- 不改、不删除、不重命名现有 `eikonal.clim.sdl2` 与 `eikonal.sdl2`；迁移期间它们仍是可用实现和对照基线。
- 不把绑定包和后端包合并成一个 Lisp 包；不引入顶层 `eikonal.sdl3` 名字（以后若外部需要可加别名系统）。
- 不因为 SDL3 迁移改动 CLIM 绘制语义、界面行为或无关的渲染优化。
- 不移植 audio、joystick、haptic、gamecontroller/gamepad、syswm 等当前后端不用的手写 wrapper 与后端支持；`SDL3.h` 生成的声明仍会包含这些头文件（是否过滤 spec 在 SDL3.0 决定），不把“不移植”理解为排除生成声明。
- 初始只生成 x86_64 Linux spec；其他架构后续按平台补。
- 默认后端和 `eikonal.clim.asd` 的依赖在任务完成并确认前不动；2026-12-16 确认后已按单独一步切换，见 §4/§5。

## 3. 切片

| 切片 | 状态 | 目标 | 出口 |
| :--- | :--- | :--- | :--- |
| SDL3.0 工具链与版本基线 | completed | 解决 `c2ffi`，确定 SDL3 目标版本，记录迁移前基线与主线程约束 | `c2ffi` 可用；目标版本、基线（commit/工作树）和主线程结论写入 §5 |
| SDL3.1 独立绑定系统 | completed | 新建 `eikonal.clim.sdl3.ffi` 并生成 SDL3 spec | 能 `asdf:load-system`，完成一次 `SDL_Init`/`SDL_Quit`，不依赖 sdl2 |
| SDL3.2 后端骨架 | completed | 复制后端结构、系统、包与端口类型 | `eikonal.clim.sdl3` 可加载，`:sdl3-soft`/`:sdl3-hw` 可被 `find-port-type` 识别；进程不加载 sdl2 |
| SDL3.3 初始化、事件、窗口与显示器 | completed | 适配 `utilities.lisp`、`window.lisp`、`screen.lisp` | 离屏能创建/隐藏/销毁窗口并处理事件；显示器查询可用 |
| SDL3.4 输入与剪贴板 | completed | 适配键盘、文本输入、指针、剪贴板和合成事件 | 离屏事件探针与剪贴板检查通过；输入法接口改为按窗口 |
| SDL3.5 渲染与呈现 | completed | 适配软件与硬件 medium、staging、资源释放 | `:sdl3-soft` 与 `:sdl3-hw` 都能离屏出帧并回读像素 |
| SDL3.6 测试移植 | completed | 移植绑定测试与后端测试，离屏跑通 | 记录 sdl3 套件通过与检查数；复跑 sdl2 套件证明未受影响 |
| SDL3.7 实机、文档与切换决策 | completed | X11/Wayland 验证、更新文档、决定是否切默认 | 实机证据与文档更新落盘；切换另开提交或明确不做 |

### SDL3.0 工具链与版本基线

- 安装 `clang`、`cmake` 并构建 `c2ffi`，或提供可执行文件并通过 `autowrap:*c2ffi-program*` 指定；记录版本。
- 决定目标 SDL3 版本：当前机器是 3.4.2。若要求兼容 3.2，必须在生成 spec 前使用 3.2 头文件，不能拿 3.4 头文件生成的绑定假设 3.2 可用。
- 在改动前记录基线：绑定到具体 commit 与工作树状态（当前工作树不干净，见 §1），`SDL_VIDEODRIVER=offscreen` 下运行 `eikonal.clim.sdl2/test` 与 `eikonal.sdl2/test`，并记录检查数。
- 记录 c2ffi/clang 版本与生成命令，确保 spec 能从目标头文件重现而非手改；同时量化 SDL3 全量 spec 的编译/加载时间。
- 确认所选 SDL3 版本的主线程行为（Linux 当前可沿用独立 SDL 循环线程；Apple 平台的要求单列），并决定事件循环线程模型是否保持不变。
- 决定生成范围：使用 `SDL3.h` 是否过滤 audio/joystick/gamepad/haptic/camera 等模块，避免与“不移植模块”的非目标冲突。
- 若 `c2ffi` 构建受阻，先停下评估，不要直接换用 `cl-sdl3`/`cl-claw-sdl3`（其 API 与本仓库的 autowrap/plus-c 访问方式不兼容，会扩大改动面）。

### SDL3.1 独立绑定系统

- 新建 `sdl3/`，系统名 `eikonal.clim.sdl3.ffi`，包规划：
  - `eikonal.clim.sdl3.ffi`：生成的类型、常量；
  - `eikonal.clim.sdl3.ffi.functions`：生成的函数；
  - `eikonal.clim.sdl3.ffi.accessors`：生成的访问器；
  - `eikonal.clim.sdl3.bindings`：手写便利函数。
- `SDL3.h` 使用 `#include <SDL3/SDL.h>`；SDL3 已无 `SDL_syswm.h`，不生成 syswm 绑定。
- 库名改为 `libSDL3.so.0`/`SDL3.dll`，系统名、feature、导出符号同步改；`autowrap:c-include` 的 include source 改为 `"SDL3"`。
- 按 SDL3 头文件重做类型层：`SDL_bool` 移除（改 C `bool`），`SDL_Keymod` 改 `Uint16`+`SDL_KMOD_*` 宏，`SDL_Keysym` 结构移除，`SDL_PixelFormat` 改枚举（掩码走 `SDL_PixelFormatDetails`），`SDL_WindowFlags`/`SDL_BlendMode`/`SDL_InitFlags` 等为 `Uint*`+宏；`SDL_EventType` 关键字整体改名（`:key-down`、`:text-input`、`:window-resized`、`:display-*` 等）。不要启用 `SDL_ENABLE_OLD_NAMES`；生成后逐项对照 `SDL_Event`、`SDL_KeyboardEvent`、`SDL_Surface`、`SDL_MouseWheelEvent` 等布局与函数签名。
- 同步重写绑定层 helper：`check-rc`/`check-zero`/`check-false`、`sdl-true-p`、`sdl2.bool`、keymod/window-flags 的 bitmask 构造、keysym/scancode 访问器、`get-event-code`/`get-event-type`、用户事件注册（`SDL_RegisterEvents` 失败值为 0，不是 `#xFFFFFFFF`）与 `SDL_PushEvent` 的真值判断。
- 更新 `autowrap.lisp` 的 `sysincludes`/`include-sources`/`exclude-sources`/`exclude-definitions`：现有配置写死 `/usr/lib/clang/13.0.1/include/` 并按 SDL2/系统头排除，必须按实际 c2ffi/clang 路径与 SDL3 头重做。
- 只为必要模块移植手写高层函数：事件类型/代码映射、用户事件注册与 `push-user-event`、`with-sdl-event`、`make-rect`、surface 尺寸、scancode 映射、文本输入辅助。其余子系统不移植。
- 移植本地补丁，并检查后端里硬编码的生成包名（例如 `backends/sdl2/text-input.lisp` 用 `alx:format-symbol "EIKONAL.SDL2.FFI"` 构造 keysym）。
- 出口：单独加载绑定系统并执行 `SDL_Init`、`SDL_GetError`、`SDL_Quit`；整个加载不依赖 `eikonal.sdl2`。

### SDL3.2 后端骨架

- 新建 `backends/sdl3/`，移植 `eikonal.clim.sdl3` 及 `/base`、`/staging`、`/slow`、`/fast`、`/full`、`/test` 子系统结构。
- 包改名为 `eikonal.clim.sdl3`，类名前缀改为 `sdl3.`；端口类型使用 `:sdl3-soft`、`:sdl3-hw`，并注册到 `silex/windowing/ports.lisp` 的端口类型表。
- 暂不修改 `eikonal.clim.asd` 的默认依赖，也不修改 `*server-path-search-order*` 的默认顺序。
- 出口：能够加载 `eikonal.clim.sdl3`，能通过 `find-port-type` 找到两个 sdl3 端口；加载进程里没有 `EIKONAL.SDL2` 包、未映射 `libSDL2`（测试系统依赖边界见 SDL3.6）。

### SDL3.3 初始化、事件、窗口与显示器

- `utilities.lisp`：SDL_Init 与多数 bool 返回值从“0 成功”改为“true 成功”；`SDL_Init` 的 flags 集合变化（`SDL_INIT_TIMER`、`SDL_INIT_NOPARACHUTE` 移除，`SDL_INIT_GAMECONTROLLER`→`SDL_INIT_GAMEPAD`，`*sdl2.init-flags*` 不能再引用 `:timer`）；重做 `*event-type-accessors*`、事件关键字与 union 访问器；调整 wait/poll 判断；确认用户事件分配与 `SDL_RegisterEvents` 的失败值（0）。
- `window.lisp`：`SDL_CreateWindow(title,w,h,flags)` 不再接收 x/y，创建后调用 `SDL_SetWindowPosition`；高 DPI flag 改为 `SDL_WINDOW_HIGH_PIXEL_DENSITY`；grab 拆成 mouse/keyboard 两个接口；窗口事件从统一 `:windowevent` 拆成顶层 `SDL_EVENT_WINDOW_*`，事件字段改为 `window-id`/`data1`/`data2`。
- `window.lisp` 补充：`SDL_EVENT_WINDOW_RESIZED` 是逻辑窗口尺寸，用它更新 sheet 几何；`SDL_EVENT_WINDOW_PIXEL_SIZE_CHANGED` 只用于 drawable/medium，不能用 SDL2 `SIZE_CHANGED` 的 oldname 映射把像素尺寸灌进 sheet；drawable 尺寸用 `SDL_GetWindowSizeInPixels`/render output size，保留 `EIKONAL_HIDPI=1` 的 opt-in 语义；`SDL_Event.timestamp` 从毫秒 `Uint32` 改为纳秒 `Uint64`，检查传给 CLIM 的 timestamp（如 close 事件）。
- `window.lisp` grab 展开：SDL3 移除 `SDL_SetWindowGrab`/`SDL_GetWindowGrab`，改用 `SDL_SetWindowMouseGrab`/`SDL_GetWindowMouseGrab` 与 `SDL_SetWindowKeyboardGrab`/`SDL_GetWindowKeyboardGrab`；`port-grab-pointer`/`port-ungrab-pointer` 要明确用哪一套（SDL2 的 grab 同时抓鼠标与键盘），`SDL_CaptureMouse` 返回 bool。
- `screen.lisp`：显示器改用 `SDL_DisplayID`；用 `SDL_GetPrimaryDisplay` 取主显示器 ID，不再把 0 当显示索引；`SDL_GetNumVideoDisplays` 改为 `SDL_GetDisplays`（返回数组要 `SDL_free`）；`SDL_GetDisplayDPI` 移除后用 content scale / window display scale 重建 DPI 计算（scale 不是 DPI，保留 96 fallback 与 `*metrics-dpi*` 契约）；orientation 接口改名 `SDL_GetCurrentDisplayOrientation`。
- 出口：离屏创建、显示/隐藏、关闭并销毁窗口；事件循环能消费合成事件；显示器查询（名称、边界、方向、DPI 替代值）可用。

### SDL3.4 输入与剪贴板

- `keyboard.lisp`/`text-input.lisp`：`SDL_StartTextInput`、`SDL_StopTextInput` 改为接收 window；`SDL_SetTextInputRect` 改为 `SDL_SetTextInputArea(window,rect,cursor)`；`SDL_GetKeyFromScancode` 增加 modstate 与 key_event 参数；核对 SDLK_* 常量名。键盘事件不能再用 `SDL_Keysym`：`SDL_KeyboardEvent` 用 `scancode`/`key`/`mod`/`raw`/`down`/`repeat`，`state`→`down`；`SDL_GetKeyboardState` 返回 `const bool*`；`SDL_Keymod` 按宏常量构造 bitmask。
- `pointer.lisp`：鼠标坐标从整数改为 float 并统一转换；按键事件用 `down` bool；滚轮字段改为 SDL3 命名；grab/capture 的 bool 语义；光标枚举改名（如 `IBEAM`→`TEXT`、`HAND`→`POINTER`、`SIZEWE`→`EW_RESIZE`、`SIZENS`→`NS_RESIZE`、`SIZEALL`→`MOVE`、`NO`→`NOT_ALLOWED`）。
- `pointer.lisp` 补充：滚轮字段是 `x`/`y`（float 滚动量）、`direction`、`mouse_x`/`mouse_y`，`integer_x`/`integer_y` 为 3.2.12+（受目标版本约束）；`SDL_CaptureMouse` 与 grab/capture 都改 true 成功；`SDL_CreateSystemCursor` 的枚举保留新方向的 cursor 名。
- `clipboard.lisp`：返回 bool 取反语义（`Has*`/`Set*` 改 true 判断）；SDL3 原生提供 primary selection API，去掉手工 `%sdl-*` `defcfun` 与 `primary-selection-supported-p` 的条件方法注册；`SDL_GetClipboardText` 返回内存仍用 `SDL_free`；确认 X11 错误处理补丁在 SDL3 下是否仍需保留。
- `input-events.lisp`：适配键、鼠标、滚轮事件字段。键盘 synthetic event 要填 `key`/`scancode`/`mod`/`down`/`repeat`，鼠标坐标填 float，button 用 `down`，滚轮用 SDL3 字段；`SDL_PushEvent` 返回 true 成功，失败不能再用 `minusp` 判断。注意 SDL3 的 `SDL_TextInputEvent.text` 是 `const char*`，SDL2 是固定数组；合成文本事件要管理字符串指针的生命周期，避免悬空指针。
- 出口：离屏合成键盘、文本、鼠标、滚轮事件测试通过；输入法矩形调用、剪贴板与 primary selection 检查通过。

### SDL3.5 渲染与呈现

- `medium-sw.lisp`/`staging.lisp`：`SDL_CreateRGBSurface`/`SDL_CreateRGBSurfaceFrom`→`SDL_CreateSurface`/`SDL_CreateSurfaceFrom`（参数从 depth+masks 改为 `SDL_PixelFormat`），按现有 ARGB8888 布局选定格式；`SDL_FillRect`→`SDL_FillSurfaceRect`；`SDL_FreeSurface`→`SDL_DestroySurface`；`SDL_Surface.format` 是枚举，格式检查/掩码用 `SDL_GetPixelFormatDetails`；`SDL_UpperBlitScaled`→`SDL_BlitSurfaceScaled(..., scaleMode)`，显式选 `SDL_SCALEMODE_NEAREST` 以保持 SDL2 最近邻行为（若改线性要在任务页记录可见变化）；`SDL_UpdateWindowSurface`/`SDL_UpdateWindowSurfaceRects`/`SDL_LockSurface`/`SDL_FillSurfaceRect` 都按 true 成功检查。
- `medium-hw.lisp`：`SDL_CreateRenderer(window,name)` 不再传 index/flags；驱动列表仍用 `SDL_GetNumRenderDrivers` + `SDL_GetRenderDriver(index)`；`SDL_RendererInfo`、`SDL_GetRendererInfo`、`SDL_GetRenderDriverInfo` 都移除，诊断/测试改用 `SDL_GetRendererName`；`SDL_GetRendererOutputSize`→`SDL_GetRenderOutputSize`（返回 bool；选“真实输出像素尺寸”，不要选受逻辑呈现影响的 `SDL_GetCurrentRenderOutputSize`）；`SDL_RenderCopy`→`SDL_RenderTexture`（`SDL_FRect`）；`SDL_RenderClear`/`SDL_RenderPresent`/`SDL_UpdateTexture`/`SDL_SetTextureBlendMode` 都按 true 成功；`SDL_RenderReadPixels(renderer,rect)` 返回新 `SDL_Surface*`，用 `SDL_DestroySurface` 释放。
- `resources.lisp`：按新的返回值语义检查窗口、renderer、texture、surface 的销毁与错误路径；cursor 释放是 `SDL_FreeCursor`→`SDL_DestroyCursor`，测试里还在使用 `SDL_CreateRGBSurface`，不能只改 `...From`。
- 出口：`:sdl3-soft` 和 `:sdl3-hw` 都能在 offscreen 下出帧；现有像素/截图回读测试通过；记录像素格式/缩放模式的可见差异（如有）。

### SDL3.6 测试移植

- 移植 `sdl2/test/test-eikonal-sdl2.lisp` 为 sdl3 绑定测试；移植 `sdl2-backend-tests.lisp` 为 sdl3 后端测试。测试里有大量 sdl2 内部符号（`sdl2-backend-tests.lisp` 约 91 行含 `eikonal.sdl2`），事件合成 helper、user-event 注册路径、版本断言（现测 `major >= 2`）都要改，不能只改端口名。
- 测试系统依赖边界：`eikonal.clim.sdl3/test` 只依赖 `eikonal.clim.core`/`render`/`raster-image` 等不拉 sdl2 的系统；切换前主 `eikonal.clim` 默认 depends-on sdl2，不能依赖它；切换后仍保持这个独立加载边界，并在测试入口断言进程未加载 `eikonal.sdl2`/`libSDL2`。
- 运行：
  ```sh
  SDL_VIDEODRIVER=offscreen sbcl --non-interactive \
    --eval '(asdf:test-system "eikonal.clim.sdl3/test")'
  ```
- 同时复跑 `eikonal.clim.sdl2/test` 和绑定测试，证明 sdl2 未受影响。
- 出口：sdl3 测试套件通过，检查数不低于 SDL3.0 复跑的 sdl2 后端基线（README 目前记 `eikonal.clim.sdl2/test` 139/139），并按行为清单（软/硬渲染、剪贴板、IME、pointer cache、teardown 等）逐项有对应测试；结果写入 §5。

### SDL3.7 实机验证、文档与切换决策

- eikonal 侧引用清单：切换前 35 个文件引用 sdl2 符号，需分类为“sdl2 专属/需改到 sdl3/不再需要”；2026-12-16 已把应用侧 `platform-ui.lisp` 改为按 mirror 类型选择，并迁移 6 个 dev 探针，见 §5。
- 实机验证入口：切换前 eikonal 入口依赖 `eikonal.clim`（默认加载 sdl2），需明确如何显式选择 `:sdl3-soft`/`:sdl3-hw` 并记录同时加载 `libSDL2` 的情况；切换后默认即 SDL3，应用侧探针已迁移。
- 真实 X11/Wayland 窗口验证：窗口创建/关闭/移动/缩放/最大化/最小化，键盘与自动重复，输入法组合文本与候选窗，剪贴板/primary selection，鼠标位置/滚轮/抓取/光标形状，HiDPI 缩放，截图与 `capture-mirror-frame` 回读。
- 更新 `eikonal.clim` 的 README、系统表、端口说明和文档中的 SDL2 假设；为 sdl3 记录已知差异。
- 默认切换（`eikonal.clim.asd` 依赖和 `*server-path-search-order*`）原定单独决策；2026-12-16 已确认并切换，sdl2 仍保留为显式回退。
- sdl3 已采用：eikonal 仓库里引用 `eikonal.sdl2.ffi`/`eikonal.clim.sdl2` 内部符号的探针和文档已迁移；`dev/deps.sexp` 的 `eikonal.clim` pin 已更新到新提交；提交后的冷启动复验未重跑。
- 出口：实机证据、文档和切换决定落盘；sdl2 套件仍通过，或明确记录后续仍保留 sdl2 作为回退。

## 4. 依赖、风险与已定事项

### 顺序

- 先做 SDL3.0；没有 `c2ffi` 就无法生成 SDL3 spec，后续切片不要并行启动。
- SDL3.1 → SDL3.2 → SDL3.3 是主链；SDL3.4 与 SDL3.5 在 SDL3.2 后文件边界基本不重叠，但共享 `utilities.lisp` 的事件/请求机制，必须先定稿该部分再并行。默认仍一次只推进一个切片。
- SDL3.6 在窗口、输入、渲染都有可测行为后开始；SDL3.7 在 SDL3.6 通过后进行。

### 已定

- **sdl2 不动**：不重命名、不合并、不删除现有 sdl2 后端与绑定；sdl2 测试继续作为回归基线。
- **绑定仍是独立层**：使用独立的 ASDF 系统和独立包，但放在 `eikonal.clim.sdl3.ffi` 命名空间下；不建顶层 `eikonal.sdl3`，以后需要再加别名。
- **绑定方式**：`autowrap` + `c2ffi`，不用现成 `cl-sdl3` 直接替代。
- **默认切换（2026-12-16 确认后）**：`eikonal.clim.asd` 改为依赖 `eikonal.clim.sdl3`，`*server-path-search-order*` 改为 `(:sdl3 :null)`；SDL2 仍保留，作为显式 `(:sdl2-soft)`/`(:sdl2-hw)` 回退。
- **初始范围**：x86_64 Linux；不移植 audio/joystick/haptic/gamecontroller/syswm。
- **目标与工具链（2026-12-16 收口）**：目标 SDL 3.4.2；`c2ffi` 用上游 `llvm-21.1.0` 分支（`f52a6c9`）本地构建，Clang 21.1.8、CMake 4.2.3；加载时用 `SDL_GetVersion` 检查运行时不低于 3.4.2。
- **spec 生成范围**：`SDL3.h` 包含全部 SDL3 头（不按模块过滤声明）；`SDL3.h` 跳过 `SDL_oldnames.h`，宏白名单只保留后端需要的 `SDL_`/`SDLK_` 常量；只提交 x86_64 Linux spec。
- **eikonal 应用侧**：`platform-ui.lisp` 的合成输入改为按 mirror 类型在 `EIKONAL.CLIM.SDL3`/`EIKONAL.CLIM.SDL2` 中取函数；SDL3 绑定接受旧 `:SCANCODE-*` scancode 关键字和 `:MOUSEBUTTONDOWN`/`:MOUSEBUTTONUP` 事件关键字，迁移后的探针可继续用现有 token；应用侧文档与运行前提改为 SDL3；`dev/deps.sexp` pin 已更新。
- **事件循环线程模型（Linux）**：保留独立 SDL 循环线程；Apple 等平台要求进程主线程，后续平台支持前另定。

### 待定

- 其他架构（darwin/windows/arm 等）与更低 SDL3 最低版本的 spec 生成时间；目前只承诺 x86_64 Linux + SDL 3.4.2。
- Apple 等平台的事件循环主线程模型和其他平台支持时间。
- 是否/何时删除 `:sdl2` 端口作为回退；目前保留。
- 本轮已提交：`eikonal.clim` 开工前已有的工作树改动与 SDL3 改动、eikonal 应用侧改动均已提交；eikonal 的 `dev/deps.sexp` pin 已更新。提交后的冷启动复验未重跑。

### 风险

- **类型层与事件关键字**：`SDL_bool`/`SDL_Keymod`/`SDL_Keysym`/`SDL_PixelFormat`/`SDL_WindowFlags` 的类型或表示变化，以及 `SDL_EVENT_*` 关键字改名，是“照名字替换”最容易编译过但语义错的部分；SDL3.1 要先过一遍 spec 对照清单。
- **bool 返回值**：`SDL_BlitSurfaceScaled`、`SDL_UpdateTexture`、`SDL_RenderClear`/`Present`、`SDL_GetRenderOutputSize`、`SDL_PushEvent`、`SDL_SetClipboardText`、`SDL_CaptureMouse` 等从 0/负值成功改成 true 成功；binding 的 `check-*` 和 backend 的 `zerop`/`minusp` 判断要统一审计。
- **窗口逻辑尺寸与像素尺寸**：SDL3 把 `SDL_EVENT_WINDOW_RESIZED` 与 `SDL_EVENT_WINDOW_PIXEL_SIZE_CHANGED` 分开；sheet 几何用逻辑窗口尺寸，drawable 用像素尺寸，保留 `EIKONAL_HIDPI` opt-in。
- **Surface 格式**：`SDL_CreateSurfaceFrom` 的 `SDL_PixelFormat` 取代 depth+masks，表面格式检查走 `SDL_GetPixelFormatDetails`；ARGB8888 枚举选择与拷贝布局要验证。
- **事件 API**：窗口事件拆分、键盘字段、鼠标 float 坐标、滚轮字段是主要语义差异，容易造成“编译通过但交互不对”。
- **renderer API**：驱动选择从 index 改为 name、`SDL_RendererInfo` 移除、`SDL_RenderReadPixels` 返回 surface，截图回读路径要重点测。
- **输入法**：SDL3 的文本输入按窗口状态化，旧代码假设的“进程级输入法矩形”需要重做。
- **合成文本事件**：`text` 指针的生命周期只影响测试/探针，但处理不好会产生悬空指针。
- **HiDPI/DPI 计算**：`SDL_GetDisplayDPI` 移除，旧 fallback 逻辑不能直接照搬。
- **测试依赖隔离**：切换前主 `eikonal.clim` 默认依赖 sdl2；sdl3 测试因此只挂 core/render/raster-image，避免测试系统自己加载 libSDL2；切换后仍保留这一独立边界。
- **主线程**：当前独立 SDL 循环线程在 Linux 3.4.2 可用，但 SDL3 API 文档要求主线程，Apple 平台会约束这个模型；初始 Linux 范围可先不动，但必须在 SDL3.0 记录并作为后续平台前置项。
- **X11 补丁**：SDL3 对 X11 错误的处理可能已变化，旧 `XSetErrorHandler` 补丁需重新验证。
- **跨仓**：任务页在 eikonal 仓库；本轮已切换默认并迁移 eikonal 应用侧探针/文档；`eikonal.clim` 改动已提交，`dev/deps.sexp` pin 已更新；冷启动复验未重跑。

## 5. 结果

### SDL3.0 基线（2026-12-15）

- 对照状态：`eikonal.clim` HEAD `d28a7a0ea8db5ff350d2377055365402db651797`，工作树 10 个已改文件 + 1 个未跟踪文件（见 §1）；`eikonal/dev/deps.sexp` 仍 pin `30b4504`。
- `SDL_VIDEODRIVER=offscreen` 下 `eikonal.clim.sdl2/test`：**139 checks，0 failures**。
- `eikonal.sdl2/test`（测试内设 dummy video/audio）：**85 passed，0 failed**。
- 基线时仍待：`c2ffi`/`clang`/`cmake` 安装、SDL3 目标版本与主线程/生成范围决定；已在下一节收口。

### SDL3.0–SDL3.7 结果（2026-12-16）

- **工具链**：目标 SDL 3.4.2；`c2ffi` 由上游 `llvm-21.1.0` 分支（`f52a6c9`）构建；Clang 21.1.8、CMake 4.2.3。
- **绑定**：新建 `sdl3/`（系统 `eikonal.clim.sdl3.ffi` + `/test`）；预生成 `sdl3/src/spec/SDL3.x86_64-pc-linux-gnu.spec`；`sdl3/src/spec/generate-spec.sh` 可重建 spec（`SDL3.h` 跳过 oldnames，宏白名单，`c2ffi` 二次生成）。加载时检查 libSDL3 >= 3.4.2；包为 `.ffi`、`.ffi.functions`、`.ffi.accessors`、`.bindings`。
- **Spec 体量**：`SDL3.x86_64-pc-linux-gnu.spec` 约 1.1 MB；已有 FASL 缓存时加载 `eikonal.clim.sdl3.ffi` 约 0.57 s（本机 2026-12-16）。
- **后端**：新建 `backends/sdl3/`（`eikonal.clim.sdl3` 及 `/base`、`/staging`、`/slow`、`/fast`、`/full`、`/test`）；提供 `:sdl3-soft`、`:sdl3-hw`。`eikonal.clim.sdl3/test` 和 `/full` 加载后无 `EIKONAL.SDL2` 包、进程无 `libSDL2`；`/full` 不再依赖主 `eikonal.clim`。
- **文档**：新增 [`sdl3/README.md`](../../../eikonal.clim/sdl3/README.md) 与 `sdl3/src/spec/generate-spec.sh`；`backends/sdl3/README.org` 增加迁移说明并去掉过时系统名；更新 `eikonal.clim/README.md`、[`clim-capabilities.md`](../../../eikonal.clim/documentation/clim-capabilities.md) 的系统表、端口与测试结果。
- **测试**（2026-12-16，全部 0 failures）：
  - `eikonal.clim.sdl3.ffi/test`：**44 passed**（`SDL_VIDEODRIVER=offscreen`）。
  - `eikonal.clim.sdl3/test`：**179 checks**，offscreen、X11、Wayland 各一次（含 2026-12-16 后续加入的强制 2x HiDPI 与 scale/pixel-size 事件测试）。
  - 回归：`eikonal.clim.sdl2/test` **139 checks**、`eikonal.sdl2/test` **85 passed**。
  - 覆盖：窗口创建/显示/隐藏/移动/缩放/关闭、键盘/文本/鼠标/滚轮合成事件、剪贴板与 primary selection、软/硬渲染与像素回读、`test-device-comparison`、teardown；X11 与 Wayland 上为真实窗口路径。
  - 绑定测试范围只覆盖本轮实际移植的 helper 与生成层（事件/用户事件、rect、surface、scancode、窗口、hint、计时）；sdl2 绑定测试里属于未移植 helper 的 rect/point/f-rect/event-loop 等用例没有对应移植。
- **未做/待效果确认**：
  - 未在物理显示器上人工验证输入法候选窗、光标外观和 HiDPI 缩放的实际效果；SDL3 原生 HiDPI 已有强制 2x 测试（见 [HIDPI 任务页](HIDPI-sdl3-native.md)），真实 2x 显示器验收仍未做。
  - X11 错误处理补丁从 sdl2 保留，未专门针对新版 SDL3 环境再次触发错误路径。
  - 本轮改动与开工前既有的 `eikonal.clim` 工作树改动均已提交；冷启动复验未重跑。

### 默认切换与回归（2026-12-16，用户确认「切换到sdl3，测试」）

- **提交**：`eikonal.clim` `dc55631`（SDL3 绑定/后端、默认切换与累计修复）；`eikonal` `b1a70e90`（SDL3 切换、应用侧迁移与文档对齐）；本页的 pin/提交状态更新与 `dev/deps.sexp` 单独提交。
- **切换**：`eikonal.clim.asd` 的默认依赖从 `eikonal.clim.sdl2` 改为 `eikonal.clim.sdl3`；`silex/windowing/ports.lisp` 的 `*server-path-search-order*` 改为 `(:sdl3 :null)`。SDL2 后端与绑定不删除，仍通过 `(ql:quickload "eikonal.clim.sdl2")` 和 `:sdl2-soft`/`:sdl2-hw` 显式回退。
- **默认选择验证**：`(ql:quickload :eikonal.clim)` 后 `*server-path-search-order*` 为 `(:SDL3 :NULL)`，默认 `find-port` 得到 `EIKONAL.CLIM.SDL3::SDL3.SW.PORT`；同一进程没有 `EIKONAL.CLIM.SDL2`/`EIKONAL.SDL2` 包、`/proc/self/maps` 无 `libSDL2`。`eikonal.editor` 的默认加载同样只有 `EIKONAL.CLIM.SDL3`，无 SDL2 包/库。
- **eikonal.clim 回归**（2026-12-16，全部 0 failures）：
  - `eikonal.clim/test`：**2236/2236**；`eikonal.clim.raster-image/test`：**81/81**。
  - `eikonal.clim.sdl3.ffi/test`：**44 passed**；`eikonal.clim.sdl3/test`：**179 checks**（offscreen/X11/Wayland）。
  - SDL2 回退回归：`eikonal.clim.sdl2/test` **139 checks**、`eikonal.sdl2/test` **85 passed**。
- **eikonal 应用回归**：(offscreen 环境，默认 SDL3)
  - `make test`：**TEST-OK**，核心检查合计 388 / 0，加载+运行约 6.0 s。
  - `make smoke`：**SMOKE-OK**，25 检查 / 0 失败。
  - `make test-fast`：**TEST-FAST-OK**，539/539，约 2.8 s（预算 5 s）。
  - 迁移的手工探针：`check-ask-form-pane` 18/0、`check-surface-accept` 10/0、`check-gui-paint-report` 10/0、`check-formula-key-path` 5/0、`check-key-repeat-coalesce` 12/0；`check-sdl-click-translator` 仍为 **6/1**，失败项是切换前 CL2 任务已记录的「SDL click 后 caret 移动」，不属于本次切换回归。
- **应用侧迁移**：`code/gui/clim-esa/platform-ui.lisp` 的合成输入按 mirror 类型选择 `EIKONAL.CLIM.SDL3` 或 `EIKONAL.CLIM.SDL2`；SDL3 绑定接受旧 `:SCANCODE-*` 与 `:MOUSEBUTTONDOWN`/`:MOUSEBUTTONUP` 关键字；6 个引用 SDL2 内部符号的 dev 探针迁移到 backend-aware helper 或 SDL3 内部接口；eikonal 的 `README.md`、`documentation/runbook.md`、`documentation/architecture.md`、`dev/Containerfile`、`dev/restore-drill.sh` 和 `run.lisp` 缓存提示同步改为 SDL3 前提（容器基镜像改 `ubuntu:26.04`，并保留 SDL2 包供回退）。
- **仍待**：物理输入法/光标仍需人工确认；原生 HiDPI 已完成强制 2x 测试，真实 2x 显示器未验收；提交后的冷启动复验未重跑。
