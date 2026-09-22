#!/usr/bin/env python3
"""关掉屏幕上的 climacs 僵尸窗口。

客户端被强杀（kill -9 / job 被杀）时，窗口有可能留在屏幕上：mutter 的边框没有回收，
而边框窗口没有客户端可接收「关闭」请求，于是点关闭没反应。这个脚本直接跟 X 说话：

  * 销毁已经死掉的客户区窗口（XDestroyWindow），mutter 收到 DestroyNotify 会收掉边框；
  * 顺手把对应的 mutter 边框取消映射（XUnmapWindow）。

用法：  python3 close-stray-windows.py            # 只看
        python3 close-stray-windows.py --close    # 动手
"""
import ctypes
import ctypes.util
import os
import re
import subprocess
import sys

CLOSE = "--close" in sys.argv
display = os.environ.get("DISPLAY", ":0")

path = ctypes.util.find_library("X11") or "/home/crf/.miniforge3/lib/libX11.so.6"
x11 = ctypes.CDLL(path)
x11.XOpenDisplay.restype = ctypes.c_void_p
x11.XOpenDisplay.argtypes = [ctypes.c_char_p]
x11.XDestroyWindow.argtypes = [ctypes.c_void_p, ctypes.c_ulong]
x11.XUnmapWindow.argtypes = [ctypes.c_void_p, ctypes.c_ulong]
x11.XSync.argtypes = [ctypes.c_void_p, ctypes.c_int]
x11.XCloseDisplay.argtypes = [ctypes.c_void_p]

tree = subprocess.run(["xwininfo", "-root", "-tree", "-display", display],
                      capture_output=True, text=True).stdout


def windows(pattern):
    return re.findall(r'(0x[0-9a-f]+) "Climacs"[^\n]*' + pattern, tree)


clients = windows(r'\("sbcl" "sbcl"\)')
frames = windows(r'\("mutter-x11-frames" "mutter-x11-frames"\)')
print("climacs 客户区:", clients or "无", " mutter 边框:", frames or "无")
if not CLOSE:
    print("加上 --close 才会动手")
    sys.exit(0)

dpy = x11.XOpenDisplay(display.encode())
if not dpy:
    print("打不开 display", display)
    sys.exit(1)
for wid in clients:
    print("销毁客户区", wid)
    x11.XDestroyWindow(dpy, int(wid, 16))
for wid in frames:
    print("取消映射边框", wid)
    x11.XUnmapWindow(dpy, int(wid, 16))
x11.XSync(dpy, 0)
x11.XCloseDisplay(dpy)
print("完成")
