#!/bin/bash
# xrdp 会话启动脚本：由 xrdp-sesman 在 Xorg(xorgxrdp) 就绪后调用。
#
# 与镜像里原有的 Wayland + kRDP 路线完全无关：这里跑的是 X11 桌面，
# 画面由 Xorg 的 xorgxrdp 模块直接推给 RDP 客户端，不经过 KWin screencast。

if test -r /etc/profile; then
    . /etc/profile
fi
if test -r "$HOME/.profile"; then
    . "$HOME/.profile"
fi

# 镜像的 ENV 是按 Wayland 会话准备的（WAYLAND_DISPLAY / QT_QPA_PLATFORM=wayland）。
# xrdp 会话必须走 X11，不清掉的话 Qt/KDE 会去找 wayland socket 直接失败。
export XDG_SESSION_TYPE=x11
unset WAYLAND_DISPLAY
unset QT_QPA_PLATFORM

export XDG_RUNTIME_DIR="${XDG_RUNTIME_DIR:-/run/gemfield}"
export SHELL=/bin/bash

# 关闭自动锁屏：无人值守的容器里锁屏会把会话锁死，且 RDP 侧看不到解锁界面。
# 无条件写入——镜像预置的 kscreenlockerrc 也可能被用户改回 Autolock=true。
kwriteconfig6 --file "$HOME/.config/kscreenlockerrc" --group Daemon --key Autolock false

# 合成：xorgxrdp 是软件/半软件渲染，KWin 合成会带来明显卡顿。
# 镜像已经预置了 kwinrc（03-user-op.sh 会复制），所以这里只在它不存在时才写，
# 避免覆盖用户自己的合成设置。实测合成开启时画面也正常。
if [ ! -f "$HOME/.config/kwinrc" ]; then
    kwriteconfig6 --file "$HOME/.config/kwinrc" --group Compositing --key Enabled false
fi

# dbus-launch 负责为这个 RDP 会话拉起独立的 session bus；
# --exit-with-session 保证桌面退出时 bus 一起收掉，不会残留。
exec /usr/bin/dbus-launch --exit-with-session /usr/bin/startplasma-x11
