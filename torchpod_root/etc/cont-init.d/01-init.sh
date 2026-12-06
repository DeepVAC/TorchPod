#!/command/with-contenv bash

set -eu
set -o pipefail

# 容器以 root 启动时 HOME 会被置为 /root，这里统一指向 gemfield 的家目录
export HOME="$TORCHPOD_HOME"

# /usr/bin/kwin_wayland 带文件能力 cap_sys_nice=ep（用于提升合成器线程调度优先级）。
# 容器若未授予 CAP_SYS_NICE，exec 会被内核直接拒绝（Operation not permitted，
# 连 root 也不行），KWin 起不来会导致整个桌面会话崩掉。这里自适应处理：
# 容器给了该 capability 就保留文件能力（可享受调度优先级），没给就摘掉，
# 让 KWin 以普通调度策略运行——这样不加 --cap-add 也能跑。
#
# 仅 Wayland 路线需要；x11（xrdp）路线用的是 kwin_x11，没有这个文件能力。
if [[ "${PROTOCOL,,}" == "wayland" ]] && ! /usr/bin/kwin_wayland --version >/dev/null 2>&1; then
    echo "GEMFIELD: container lacks CAP_SYS_NICE, strip file capability from kwin_wayland"
    setcap -r /usr/bin/kwin_wayland
fi

#dbus, or dbus-daemon[233]: Failed to start message bus: Failed to bind socket "/run/dbus/system_bus_socket"
mkdir -p /var/run/dbus
chown messagebus:messagebus /var/run/dbus
dbus-uuidgen --ensure

#or Missing privilege separation directory: /run/sshd
mkdir -p /run/sshd

#rosetta will create $HOME/.cache dir first, apply wa
directory="$HOME/.cache"
if [ ! -d "$directory" ]; then
  s6-setuidgid $TORCHPOD_USER  mkdir -p "$directory"
else
  chown $TORCHPOD_USER:$TORCHPOD_USER "$directory"
fi

#apply wa for x server's lock file
file="/tmp/.X0-lock"
[ -f "$file" ] && rm -f "$file"

#kde
cp /gemfield.png $HOME/.face.icon
mkdir -p $HOME/.config/

# 仅首次启动写入默认配置，避免每次重启覆盖用户的个性化设置
if [ ! -f "$HOME/.config/kdeglobals" ]; then
    cat <<EOT > "$HOME/.config/kdeglobals"
[KDE]
ColorScheme=BreezeLight
SingleClick=false
contrast=4
widgetStyle=Breeze
EOT
fi

# desktop
s6-setuidgid $TORCHPOD_USER mkdir -p "$HOME/Desktop"
cat /usr/share/applications/org.kde.dolphin.desktop > "$HOME/Desktop/dolphin.desktop"
cat /usr/share/applications/org.kde.konsole.desktop > "$HOME/Desktop/konsole.desktop"

# 以上文件由 root 写入，这里统一归还给用户
chown $TORCHPOD_USER:$TORCHPOD_USER "$HOME/.face.icon"
chown -R $TORCHPOD_USER:$TORCHPOD_USER "$HOME/.config" "$HOME/Desktop"

#welcome
if ! grep -q "Welcome to TorchPod" /etc/bash.bashrc; then
    echo "echo \"Welcome to TorchPod $TORCHPOD_VER (跨平台的容器化开发环境)...\"" >> /etc/bash.bashrc
fi
