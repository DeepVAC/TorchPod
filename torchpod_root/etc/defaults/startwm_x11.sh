#!/bin/bash
# TorchPod X11 桌面会话启动脚本（PROTOCOL=x11 分支）。
#
# 由 svc-de 在 Xvfb 就绪后调用（web 模式），或由 xrdp-sesman 在
# Xorg(xorgxrdp) 就绪后调用（RDP 模式）。
#
# 与 Wayland 分支完全独立：这里跑的是 X11 桌面，画面由 Xorg 的 xorgxrdp 模块
# 直接推给 RDP 客户端（或由 selkies 抓 Xvfb 帧缓冲），不经过 KWin screencast。
#
# 与旧版 /etc/xrdp/startwm.sh 的关系：逻辑一致，但抽到 /defaults 下统一管理，
# xrdp 的 sesman.ini 仍然指向 /etc/xrdp/startwm.sh（那个文件会 exec 本脚本）。

set -u

ulimit -n 65536 2>/dev/null || true

# /etc/profile.d 下的脚本（apps-bin-path.sh 等）会引用容器 ENV 里没定义的变量
# （XDG_DATA_DIRS / XDG_CONFIG_DIRS …），在 set -u 下会直接终止本脚本。
# 临时关闭 -u 加载 profile，加载完再恢复。
set +u
if test -r /etc/profile; then
    . /etc/profile
fi
if test -r "$HOME/.profile"; then
    . "$HOME/.profile"
fi
set -u

# 兜底：profile 没提供时补上，避免后续 KDE 组件找不到数据目录
export XDG_DATA_DIRS="${XDG_DATA_DIRS:-/usr/local/share:/usr/share:/var/lib/flatpak/exports/share}"
export XDG_CONFIG_DIRS="${XDG_CONFIG_DIRS:-/etc/xdg}"

# 镜像的 ENV 是按 Wayland 会话准备的（WAYLAND_DISPLAY / QT_QPA_PLATFORM=wayland）。
# X11 会话必须走 X11，不清掉的话 Qt/KDE 会去找 wayland socket 直接失败。
export XDG_SESSION_TYPE=x11
unset WAYLAND_DISPLAY
unset QT_QPA_PLATFORM

export XDG_RUNTIME_DIR="${XDG_RUNTIME_DIR:-/run/gemfield}"
export SHELL=/bin/bash
export XDG_SESSION_CLASS=user
export XDG_SESSION_DESKTOP=KDE

# fcitx5 输入法
export XMODIFIERS=@im=fcitx
export GTK_IM_MODULE=fcitx
export QT_IM_MODULE=fcitx

# 关闭自动锁屏：无人值守的容器里锁屏会把会话锁死，且远端看不到解锁界面。
# 无条件写入——镜像预置的 kscreenlockerrc 也可能被用户改回 Autolock=true。
kwriteconfig6 --file "$HOME/.config/kscreenlockerrc" --group Daemon --key Autolock false

# 合成：xorgxrdp / Xvfb 是软件渲染，KWin 合成会带来明显卡顿。
# 镜像已经预置了 kwinrc（init-desktop 会复制），所以这里只在它不存在时才写，
# 避免覆盖用户自己的合成设置。
if [ ! -f "$HOME/.config/kwinrc" ]; then
    kwriteconfig6 --file "$HOME/.config/kwinrc" --group Compositing --key Enabled false
fi

echo "[torchpod] starting KDE X11 session on DISPLAY=${DISPLAY:-unset}"

# dbus-launch 负责为这个会话拉起独立的 session bus；
# --exit-with-session 保证桌面退出时 bus 一起收掉，不会残留。
exec /usr/bin/dbus-launch --exit-with-session /usr/bin/startplasma-x11
