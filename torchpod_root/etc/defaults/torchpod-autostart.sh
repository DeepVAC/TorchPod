#!/bin/bash
# TorchPod 桌面 autostart 钩子。
#
# 由 startwm_wayland.sh 创建的 ~/.config/autostart/autostart.desktop 触发。
# 3bb 的对应文件是 /defaults/autostart_wayland（内容就一行 `foot`，即启动终端），
# TorchPod 用 konsole 代替，并把 fcitx5 输入法守护进程拉起来。
#
# 需要更多自启动项时直接改这个文件，或在 ~/.config/autostart/ 下加 .desktop。

# fcitx5 输入法守护进程
if command -v fcitx5 >/dev/null 2>&1; then
    fcitx5 -d >/dev/null 2>&1 &
fi

# 终端（对应 3bb 的 foot）
if command -v konsole >/dev/null 2>&1; then
    konsole >/dev/null 2>&1 &
fi

exit 0
