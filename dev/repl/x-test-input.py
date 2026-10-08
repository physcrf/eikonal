#!/usr/bin/env python3
"""在 X 服务器层面合成真实的键盘/鼠标事件（XTEST 扩展）。

为什么需要它：合成事件有两种，差别很大。

  * CLIM 层的 `clim:distribute-event`（dev/repl/climacs-tools.lisp 的 PUSH-KEY /
    PUSH-BUTTON）把事件直接塞给某个 sheet，**绕过了后端**，所以它只能证明「那段代码
    收到事件会怎样」，证明不了「真实输入能不能到达」。
  * XTEST 是**服务器层**的合成：X 服务器把它当成真的按键/点击发给焦点窗口/指针所在
    的窗口，SDL2 后端完全分辨不出来。所以它能验证的正是「真人敲键盘/点鼠标行不行」。

用法：
    x-test-input.py key a b c        # 依次敲这些字符
    x-test-input.py key --keysym Tab --control
    x-test-input.py click 300 200    # 在窗口坐标 (300, 200) 点一下左键
    x-test-input.py focus            # 把焦点给 climacs 窗口（敲键前需要）

窗口是按 WM_CLASS 里的 sbcl + 窗口名 Climacs 找的（mutter 的边框窗口不算）。
"""

import ctypes
import ctypes.util
import sys
import time

# 两个库必须来自同一套（系统那套）：conda 的 libX11 和系统的 libXtst 混用会段错误。
SYSTEM_LIB = "/usr/lib/x86_64-linux-gnu"
X11 = ctypes.CDLL(f"{SYSTEM_LIB}/libX11.so.6")
XTST = ctypes.CDLL(f"{SYSTEM_LIB}/libXtst.so.6")

X11.XOpenDisplay.restype = ctypes.c_void_p
X11.XOpenDisplay.argtypes = [ctypes.c_char_p]
X11.XCloseDisplay.argtypes = [ctypes.c_void_p]
X11.XDefaultRootWindow.restype = ctypes.c_ulong
X11.XDefaultRootWindow.argtypes = [ctypes.c_void_p]
X11.XInternAtom.restype = ctypes.c_ulong
X11.XInternAtom.argtypes = [ctypes.c_void_p, ctypes.c_char_p, ctypes.c_int]
X11.XStringToKeysym.restype = ctypes.c_ulong
X11.XStringToKeysym.argtypes = [ctypes.c_char_p]
X11.XKeysymToKeycode.restype = ctypes.c_ubyte
X11.XKeysymToKeycode.argtypes = [ctypes.c_void_p, ctypes.c_ulong]
X11.XSetInputFocus.argtypes = [ctypes.c_void_p, ctypes.c_ulong, ctypes.c_int, ctypes.c_ulong]
X11.XRaiseWindow.argtypes = [ctypes.c_void_p, ctypes.c_ulong]
X11.XFlush.argtypes = [ctypes.c_void_p]
X11.XSync.argtypes = [ctypes.c_void_p, ctypes.c_int]
X11.XSendEvent.argtypes = [ctypes.c_void_p, ctypes.c_ulong, ctypes.c_int,
                           ctypes.c_long, ctypes.c_void_p]
X11.XTranslateCoordinates.argtypes = [
    ctypes.c_void_p, ctypes.c_ulong, ctypes.c_ulong,
    ctypes.c_int, ctypes.c_int,
    ctypes.POINTER(ctypes.c_int), ctypes.POINTER(ctypes.c_int),
    ctypes.POINTER(ctypes.c_ulong)]

# XTestFakeKeyEvent(display, keycode, is_press, delay)
XTST.XTestFakeKeyEvent.argtypes = [ctypes.c_void_p, ctypes.c_uint, ctypes.c_int, ctypes.c_ulong]
XTST.XTestFakeButtonEvent.argtypes = [ctypes.c_void_p, ctypes.c_uint, ctypes.c_int, ctypes.c_ulong]
XTST.XTestFakeMotionEvent.argtypes = [ctypes.c_void_p, ctypes.c_int, ctypes.c_int, ctypes.c_int, ctypes.c_ulong]

BUTTON_LEFT = 1


class XClientMessageEvent(ctypes.Structure):
    _fields_ = [("type", ctypes.c_int),
                ("serial", ctypes.c_ulong),
                ("send_event", ctypes.c_int),
                ("display", ctypes.c_void_p),
                ("window", ctypes.c_ulong),
                ("message_type", ctypes.c_ulong),
                ("format", ctypes.c_int),
                ("data", ctypes.c_long * 5)]


class XEvent(ctypes.Union):
    _fields_ = [("type", ctypes.c_int),
                ("xclient", XClientMessageEvent),
                ("pad", ctypes.c_long * 24)]


def display():
    d = X11.XOpenDisplay(None)
    if not d:
        sys.exit("打不开 DISPLAY")
    return d


def climacs_windows(d):
    """屏幕上 climacs 的客户区窗口 id（从 xwininfo 的树里挑 WM_CLASS 是 sbcl 的）。"""
    import subprocess

    tree = subprocess.run(["xwininfo", "-root", "-tree"], capture_output=True, text=True).stdout
    ids = []
    for line in tree.splitlines():
        if '"Eikonal"' in line and '("sbcl" "sbcl")' in line:
            ids.append(int(line.split()[0], 16))
    return ids


def focus(d):
    """把输入焦点给第一个 climacs 窗口。

只调 XSetInputFocus 不够：有窗口管理器（这里是 mutter）时它会按自己的策略重新分配
焦点，于是按键都跑掉了。要先给窗口管理器发 _NET_ACTIVE_WINDOW，请它把窗口激活。"""
    ids = climacs_windows(d)
    if not ids:
        sys.exit("屏幕上没有 climacs 窗口")
    win = ids[0]
    root = X11.XDefaultRootWindow(d)
    ev = XEvent()
    ev.type = 33  # ClientMessage
    ev.xclient.window = win
    ev.xclient.message_type = X11.XInternAtom(d, b"_NET_ACTIVE_WINDOW", False)
    ev.xclient.format = 32
    ev.xclient.data[0] = 1  # source indication: application
    ev.xclient.data[1] = 0  # timestamp
    ev.xclient.data[2] = 0  # requestor
    # SubstructureRedirectMask | SubstructureNotifyMask
    X11.XSendEvent(d, ctypes.c_ulong(root), False, ctypes.c_long(0x180000),
                   ctypes.byref(ev))
    X11.XSetInputFocus(d, ctypes.c_ulong(win), 1, 0)  # RevertToPointerRoot
    X11.XRaiseWindow(d, ctypes.c_ulong(win))
    X11.XFlush(d)
    time.sleep(0.5)
    print(f"焦点 -> 0x{win:x}")
    return win


def fake_key(d, keysym_name, control=False):
    keysym = X11.XStringToKeysym(keysym_name.encode())
    if keysym == 0:
        sys.exit(f"认不出 keysym {keysym_name}")
    keycode = X11.XKeysymToKeycode(d, keysym)
    ctrl = X11.XKeysymToKeycode(d, X11.XStringToKeysym(b"Control_L"))
    if control:
        XTST.XTestFakeKeyEvent(d, ctrl, True, 0)
    XTST.XTestFakeKeyEvent(d, keycode, True, 0)
    XTST.XTestFakeKeyEvent(d, keycode, False, 0)
    if control:
        XTST.XTestFakeKeyEvent(d, ctrl, False, 0)
    X11.XFlush(d)


def fake_click(d, x, y):
    """在窗口坐标 (x, y) 点击：先真的把指针移过去，再按下/松开。"""
    win = focus(d)
    # 窗口坐标 -> 根坐标需要窗口的位置；用 XTranslateCoordinates 问服务器。
    root = X11.XDefaultRootWindow(d)
    dst = ctypes.c_int(0)
    dst_x = ctypes.c_int(x)
    dst_y = ctypes.c_int(y)
    child = ctypes.c_ulong(0)
    X11.XTranslateCoordinates(d, ctypes.c_ulong(win), ctypes.c_ulong(root),
                              x, y, ctypes.byref(dst_x), ctypes.byref(dst_y),
                              ctypes.byref(child))
    XTST.XTestFakeMotionEvent(d, -1, dst_x.value, dst_y.value, 0)
    X11.XFlush(d)
    time.sleep(0.2)
    XTST.XTestFakeButtonEvent(d, BUTTON_LEFT, True, 0)
    XTST.XTestFakeButtonEvent(d, BUTTON_LEFT, False, 0)
    X11.XFlush(d)


def main():
    if len(sys.argv) < 2:
        sys.exit(__doc__)
    d = display()
    what = sys.argv[1]
    if what == "focus":
        focus(d)
    elif what == "key":
        focus(d)
        args = sys.argv[2:]
        control = "--control" in args
        args = [a for a in args if a != "--control"]
        keysym = None
        if "--keysym" in args:
            i = args.index("--keysym")
            keysym = args[i + 1]
            args = args[:i] + args[i + 2:]
        if keysym:
            fake_key(d, keysym, control)
        for ch in "".join(args):
            fake_key(d, ch, control)
            time.sleep(0.08)
    elif what == "click":
        x, y = int(sys.argv[2]), int(sys.argv[3])
        fake_click(d, x, y)
    else:
        sys.exit(__doc__)
    X11.XFlush(d)
    time.sleep(0.3)


if __name__ == "__main__":
    main()
