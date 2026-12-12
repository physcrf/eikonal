# dev/tools

一次性/人工工具。不是门禁，不进 `make test`。

## mutter-keys —— 向活窗口注入真实键盘事件（FM1.7.6）

```sh
dev/tools/mutter-keys --delay 40 ctrl+s           # 打开 isearch
dev/tools/mutter-keys h e l l o Return            # 逐键输入
dev/tools/mutter-keys Escape                      # 取消
dev/tools/mutter-keys ctrl+x o                    # C-x o 切分窗
```

- 每个参数是一个 `[ctrl+alt+shift+super+]key` 序列；多个参数按顺序注入，默认
  间隔 25ms（`--delay MS` 可改）。
- 支持的 key：单个可打印 ASCII 字符、`Return` `Escape` `Tab` `BackSpace`
  `Delete` `space` `Left/Right/Up/Down` `Home/End` `Page_Up/Page_Down`
  `Control_L/Alt_L/Shift_L/Super_L`、`F1..F12`。
- 第一次运行会用 `pkg-config gio-2.0` 编译 `mutter-keys.c` 到同目录
  `.mutter-keys`（已 gitignore）；`CC` 可覆盖编译器。

**为什么不用 xdotool**：XWayland 客户端收不到 XTEST（2026-12-12 实测；同机
xterm 对照也不收）。Mutter 的 `org.gnome.Mutter.RemoteDesktop` 走合成器注入，
Wayland/XWayland 客户端都能收到。工具自己建一个 RemoteDesktop session
（`CreateSession` → `Start`），每次按键发一对 `NotifyKeyboardKeysym(u, b)`。

### 活窗 L3 最小配方（本机，2026-12-12 核对）

```sh
# 1) 冷启动（XWayland + 隔离状态目录，避免污染日常状态）
SDL_VIDEODRIVER=x11 EIKONAL_STATE_DIR=$(mktemp -d) ./run.sh &

# 2) 等窗口出现（标题/进程就绪），再用 mutter-keys 注键
dev/tools/mutter-keys Escape
```

- 环境事实：`DISPLAY=:0`、`WAYLAND_DISPLAY=wayland-0`、session bus 上
  `org.gnome.Mutter.RemoteDesktop` 可 introspect，`SupportedDeviceTypes=7`、
  `Version=1`。
- 截图：`editor-act {op:"snapshot"}`（活 image 的 DSH 工具）或外部截图工具；
  截图落 `documentation/tasks/` 并在任务页引用。
- 最小化的清理：`kill %1`，不要复用日常状态目录。
