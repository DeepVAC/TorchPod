#!/command/with-contenv bash

set -eu
set -o pipefail

# 容器以 root 启动时 HOME 会被置为 /root，这里统一指向 gemfield 的家目录
export HOME="$TORCHPOD_HOME"

s6-setuidgid $TORCHPOD_USER mkdir -p "$HOME/.config"
s6-setuidgid $TORCHPOD_USER mkdir -p "$HOME/.local/share/konsole"
s6-setuidgid $TORCHPOD_USER mkdir -p "$HOME/.local/share/fcitx5/pinyin"
s6-setuidgid $TORCHPOD_USER mkdir -p "$HOME/.local/state"

#screenlocker
s6-setuidgid $TORCHPOD_USER cp /gemfield/kscreenlockerrc "$HOME/.config/kscreenlockerrc"
#default console
s6-setuidgid $TORCHPOD_USER cp /gemfield/konsolerc "$HOME/.config/konsolerc"
s6-setuidgid $TORCHPOD_USER cp /gemfield/Default.profile "$HOME/.local/share/konsole/Default.profile"

#compositor
s6-setuidgid $TORCHPOD_USER cp /gemfield/kwinrc "$HOME/.config/kwinrc"

#fcitx5
s6-setuidgid $TORCHPOD_USER cp /gemfield/.xinputrc "$HOME/.xinputrc"
s6-setuidgid $TORCHPOD_USER ln -sf /gemfield/dictionaries "$HOME/.local/share/fcitx5/pinyin/dictionaries"

#torchpod_init
s6-setuidgid $TORCHPOD_USER /gemfield/torchpod_init.sh
