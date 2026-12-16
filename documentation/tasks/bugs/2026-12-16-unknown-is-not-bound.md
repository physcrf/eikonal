# 2026-12-16 启动后迷你缓冲显示 `<unknown> is not bound`

- 状态：fixed
- 用户报告：启动 eikonal 之后 minibuffer 显示 `<unknown> is not bound`
- 目标运行态：X11/XWayland 冷启动，用户没有按键
- 种类：input / ui

## 现场

- 冷启动真实 frame 后查询 minibuffer：`message-string` 为
  `"<unknown> is not bound"`。
- `dev/repl.sh --trace` 看到启动后 `:KEY` 事件持续以约 33 次/秒到达，
  目标窗格是聊天输入框；不是一次性的启动提示。
- 在 SDL3 的 `:KEY-DOWN` 处理前抓原始事件：
  `window-id=2 scancode=0 key=0 mod=0 raw=248 down=1 repeat=0`。
- X11 `XQueryKeymap` 显示 **keycode 248 一直处于按下状态**；`xmodmap -pke`
  里 `keycode 248 =` 是空映射。Xwayland 下它对应 evdev 240（`KEY_UNKNOWN`）。
- 用 `XTestFakeKeyEvent` release 248 无效：该键由 Xwayland 的物理键盘设备持有，
  不是 XTEST 设备。把 X11 焦点移到 root 后原始事件仍继续，说明不是 eikonal
  的窗口焦点问题。

## 假设

| # | 假设 | 验证 | 结果 | 下一步 |
| - | --- | --- | --- | --- |
| 1 | SDL3 切默认后启动期自动发了一个键 | 离屏 frame 启动后无键事件；真实 X11 frame 有 | 排除“启动代码按键” | 抓 X11 原始事件 |
| 2 | 键释放事件被当成命令手势 | `stream-process-gesture` 只转发 key-press；抓到的也是 key-down | 排除 | 继续看 SDL 层 |
| 3 | 输入法在窗口聚焦时发合成键 | 原始事件 scancode/key 都是 0、raw 固定 248，且 X 层 248 处于按下状态 | 排除 | 在 X 层确认键状态 |
| 4 | eikonal 自己 push 了 SDL 键事件 | 搜索全部 `push-event`/合成输入路径；无启动期调用 | 排除 | 结论 |

## 结论

- **根因在输入栈，不在 eikonal 启动逻辑**：XWayland 收到一个 `KEY_UNKNOWN`
  （evdev 240）的按下后没有收到释放，系统自动重复把它以 X keycode 248
  持续送给聚焦窗口。SDLK_UNKNOWN=0，CLIM 把它当成合法手势，于是每个重复
  都显示 `<unknown> is not bound`。
- **防御性修复**（eikonal.clim `8712db3`）：SDL2/SDL3 后端的
  `process-keyboard-event` 丢弃 `SDLK_UNKNOWN`（keycode 0）事件；这类事件
  没有可绑定的键名，不应进入 CLIM 事件流。两个后端测试各新增一条
  “key without a keycode is ignored”。
- 验证：
  - `eikonal.clim.sdl3/test`：180 checks，0 failures（offscreen）。
  - `eikonal.clim.sdl2/test`：140 checks，0 failures（offscreen）。
  - 仍保持 X keycode 248 按下的真实 X11 冷启动：minibuffer
    `message-string` 为 NIL，输入 trace 中 key 事件数为 0。
  - `make test`：`@@@ TEST-OK`，388/0。
- 该键仍卡在 XWayland/输入设备层；代码修复只屏蔽无效事件。若要让系统停止
  33 Hz 的重复，需要在该输入设备上释放它（按一下产生它的键，或重插该键盘/
  鼠标），eikonal 无法从应用层释放另一个设备的按键状态。
