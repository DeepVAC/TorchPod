#!/bin/bash
# xrdp 会话启动入口。
#
# xrdp-sesman 在 Xorg(xorgxrdp) 就绪后调用本文件（sesman.ini 的
# UserWindowManager / DefaultWindowManager 指向这里）。
#
# 实际逻辑已抽到 /defaults/startwm_x11.sh，与 web 模式的 X11 桌面共用同一份，
# 这样两条 X11 路径的环境配置不会漂移。
# 这条路径与 Wayland 分支完全无关：画面由 Xorg 的 xorgxrdp 模块直接推给
# RDP 客户端，不经过 KWin screencast。

exec /bin/bash /defaults/startwm_x11.sh
