#!/usr/bin/env python3
"""预建 XWayland 的 X11 socket，然后 exec kwin_wayland 并把 fd 传给它。

移植自 3bb(webtop) 的 /kwin-xwayland.py。

为什么需要这层包装：
    KWin 的 --xwayland 是「按需懒启动」的——没有 X11 客户端时不会创建 X server，
    也不会有 DISPLAY。要让 X11 应用（GTK portal、部分输入法/工具）随时可用，
    必须自己预建 X socket 并通过 --xwayland-fd 传进去。
    这样做还带来一个好处：display 号被固定成 DISPLAY 指定的（TorchPod 用 :1），
    而不是 KWin 自己挑一个空闲号——s6 服务里写死的 DISPLAY=:1 才对得上。

为什么用 Python 而不是 shell：
    需要一个「已 listen 但还没 accept」的 Unix socket fd，并且要跨 exec 保持可继承。
    shell 里没有干净的做法；Python 用 os.set_inheritable() 即可。

用法（由 startwm_wayland.sh 调用）：
    WAYLAND_DISPLAY=wayland-1 DISPLAY=:1 python3 /defaults/kwin-xwayland.py
"""
import os
import socket
import sys

display_env = os.environ.get("DISPLAY", ":1")
display_num = display_env.lstrip(":")
path = f"/tmp/.X11-unix/X{display_num}"

# 上一轮残留的 socket 会让 bind 直接 EADDRINUSE
if os.path.exists(path):
    try:
        os.remove(path)
    except OSError as exc:
        print(f"[kwin-xwayland] cannot remove stale socket {path}: {exc}", file=sys.stderr)
        sys.exit(1)

os.makedirs("/tmp/.X11-unix", exist_ok=True)

s = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
try:
    s.bind(path)
except OSError as exc:
    print(f"[kwin-xwayland] cannot bind {path}: {exc}", file=sys.stderr)
    sys.exit(1)
s.listen(128)

fd = s.fileno()
os.set_inheritable(fd, True)

# 保留 fd 编号，exec 后由 kwin_wayland 接管
os.execlp(
    "kwin_wayland",
    "kwin_wayland",
    "--no-lockscreen",
    "--xwayland",
    f"--xwayland-display=:{display_num}",
    f"--xwayland-fd={fd}",
)
