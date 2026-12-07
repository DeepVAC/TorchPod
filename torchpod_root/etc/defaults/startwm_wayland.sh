#!/bin/bash
# TorchPod Wayland 桌面会话启动脚本。
#
# 移植自 3bb(webtop) 的 /defaults/startwm_wayland.sh，适配 TorchPod 的差异：
#   - 用户从 abc 换成 $TORCHPOD_USER（默认 gemfield）
#   - XDG_RUNTIME_DIR 从 /config/.XDG 换成 /run/gemfield
#   - 音频由 s6 的 svc-pipewire / svc-wireplumber / svc-pipewire-pulse 提供，
#     脚本内不再重复启动（3bb 是在会话里起 pipewire 的）
#   - session bus 复用 svc-sessionbus 提供的固定地址 bus，而非 dbus-run-session
#   - 保留 fcitx5 输入法环境变量（3bb 没有）
#
# === 双合成器嵌套架构 ===
#   wayland-1  selkies 2.3 的 pixelflux headless 合成器（抓屏 + 编码，WebRTC 推流）
#   wayland-0  kwin_wayland 嵌套在 wayland-1 上，KDE 应用跑这一层
#   :1         KWin 的 XWayland，供 X11 应用使用
# selkies 会自动探测 wayland-0 并把输入/剪贴板注入过去，抓屏留在 wayland-1。

set -u

ulimit -c 0

# 抬高 fd 上限：selkies 的虚拟输入设备 + KDE 的 inotify watch 在 1024 下会耗尽
ulimit -n 65536 2>/dev/null || true

# ---- 合成与锁屏 ----
# 合成：kRDP 走的是 KWin 的 zkde_screencast 协议，KWin 6.6 的 screencast 插件有硬门槛：
#
#     static bool isSupportedCompositingType() {
#         return Compositor::self()->backend()->compositingType() == OpenGLCompositing;
#     }
#
#   window / virtual_output / wayland_output 三条抓屏路径全都先过这个检查，不满足就
#   直接 sendFailed("Unsupported compositing type")。于是 krdp 拿不到 PipeWire 节点，
#   客户端表现为「认证成功、caps 协商到 107，但 20ms 内必然断连」。
#   容器启动即同时提供 web + rdp，所以合成恒定打开（不再按模式区分）。
#
#   === 决定性结论（2026-12-06 实测，容器 1ee）===
#   要拿到 OpenGLCompositing，唯一的硬条件是容器里能打开 DRM render node，
#   即启动时加 `--device /dev/dri`。实测日志：
#       [Wayland] Renderer: GL on /dev/dri/renderD128.
#       kpipewire_dmabuf_logging: eglChooseConfig returned this many configs: 1
#   PipeWire 里随即出现 kwin_wayland(Stream/Output/Video) 与 krdpserver(Stream/Input/Video)，
#   krdpserver 打印 "Video stream initialized" + "Started Plasma session"，krdc 正常出画面。
#
#   反过来，不给 /dev/dri 时 KWin 只能走 QPainter，KWIN_COMPOSE=O2 完全无效
#   （候选列表里没有 OpenGL 时该变量被静默忽略）。
#
#   注意：这里**不要**再 export LIBGL_ALWAYS_SOFTWARE=1。实测能用的 1ee 容器并没有
#   这个变量，KWin 用的是 i915 硬件 GL；强行软件化只会把已经可用的硬件路径废掉。
# 锁屏：无人值守容器里锁屏会把会话锁死，远端只看到锁屏界面且无法解锁。
HAVE_DRI=false
if [ -d /dev/dri ] && ls /dev/dri/renderD* >/dev/null 2>&1; then
  HAVE_DRI=true
fi
# screencast 插件必须打开（KWin 6.6 默认也是开的，这里显式写死防止发行版打包差异）。
kwriteconfig6 --file "$HOME/.config/kwinrc" --group Plugins --key screencastEnabled true
# RDP 通道恒定开启，所以合成也恒定打开。
# init-desktop 每次启动都会 cp /gemfield/kwinrc（其中没有 Enabled 键），
# 所以这里必须无条件覆写，不能只在 kwinrc 不存在时才写。
kwriteconfig6 --file "$HOME/.config/kwinrc" --group Compositing --key Enabled true
if [ "${HAVE_DRI}" != "true" ]; then
  echo "[torchpod] ERROR: 容器内没有 /dev/dri/renderD*，KWin 只能走 QPainter。"
  echo "[torchpod] ERROR:   screencast 会被拒绝（failed(\"Unsupported compositing type\")），"
  echo "[torchpod] ERROR:   krdc 必然断连。修复：docker run 时加 --device /dev/dri"
fi
echo "[torchpod] KWin compositing=true, dri=${HAVE_DRI}, screencast plugin enabled"
if [ ! -f "$HOME/.config/kscreenlockerrc" ]; then
  kwriteconfig6 --file "$HOME/.config/kscreenlockerrc" --group Daemon --key Autolock false
fi

# ---- 电源相关 ----
setterm blank 0 2>/dev/null || true
setterm powerdown 0 2>/dev/null || true

# ---- KWin 剪贴板规则 ----
# wl-clipboard（wl-copy / wl-paste）在 KWin 下需要一条放行规则，否则会被当成
# 普通窗口显示在任务栏里。3bb 的做法是在 kwinrulesrc 里加一条 wmclass 匹配规则。
KWIN_RULES_FILE="$HOME/.config/kwinrulesrc"
RULE_DESC="wl-clipboard support"
if ! grep -q "$RULE_DESC" "$KWIN_RULES_FILE" 2>/dev/null; then
  echo "[torchpod] Applying KWin clipboard rule..."
  if command -v uuidgen > /dev/null 2>&1; then
    RULE_ID=$(uuidgen)
  else
    RULE_ID=$(cat /proc/sys/kernel/random/uuid)
  fi
  count=$(kreadconfig6 --file "$KWIN_RULES_FILE" --group General --key count --default 0)
  new_count=$((count + 1))
  kwriteconfig6 --file "$KWIN_RULES_FILE" --group General --key count "$new_count"
  existing_rules=$(kreadconfig6 --file "$KWIN_RULES_FILE" --group General --key rules)
  if [ -z "$existing_rules" ]; then
    kwriteconfig6 --file "$KWIN_RULES_FILE" --group General --key rules "$RULE_ID"
  else
    kwriteconfig6 --file "$KWIN_RULES_FILE" --group General --key rules "$existing_rules,$RULE_ID"
  fi
  kwriteconfig6 --file "$KWIN_RULES_FILE" --group "$RULE_ID" --key Description "$RULE_DESC"
  kwriteconfig6 --file "$KWIN_RULES_FILE" --group "$RULE_ID" --key wmclass "wl-(copy|paste)"
  kwriteconfig6 --file "$KWIN_RULES_FILE" --group "$RULE_ID" --key wmclassmatch 3
  kwriteconfig6 --file "$KWIN_RULES_FILE" --group "$RULE_ID" --key skiptaskbar --type bool "true"
  kwriteconfig6 --file "$KWIN_RULES_FILE" --group "$RULE_ID" --key skiptaskbarrule 2
  kwriteconfig6 --file "$KWIN_RULES_FILE" --group "$RULE_ID" --key skipswitcher --type bool "true"
  kwriteconfig6 --file "$KWIN_RULES_FILE" --group "$RULE_ID" --key skipswitcherrule 2
  kwriteconfig6 --file "$KWIN_RULES_FILE" --group "$RULE_ID" --key fsplevel 3
  kwriteconfig6 --file "$KWIN_RULES_FILE" --group "$RULE_ID" --key fsplevelrule 2
  kwriteconfig6 --file "$KWIN_RULES_FILE" --group "$RULE_ID" --key noborder --type bool "true"
  kwriteconfig6 --file "$KWIN_RULES_FILE" --group "$RULE_ID" --key noborderrule 2
fi

# ---- 目录 ----
mkdir -p "${HOME}/.config/autostart" "${HOME}/.local/share/"
touch "${HOME}/.local/share/user-places.xbel"
if ! mkdir -p /tmp/.X11-unix 2>/dev/null || ! chmod 1777 /tmp/.X11-unix 2>/dev/null; then
  sudo mkdir -p /tmp/.X11-unix 2>/dev/null || true
  sudo chmod 1777 /tmp/.X11-unix 2>/dev/null || true
fi

# ---- autostart 入口（首次启动时创建）----
STARTUP_FILE="${HOME}/.config/autostart/autostart.desktop"
if [ ! -f "${STARTUP_FILE}" ]; then
  cat > "${STARTUP_FILE}" <<'AUTOSTART_EOF'
[Desktop Entry]
Exec=bash /defaults/torchpod-autostart.sh
Icon=dialog-scripts
Name=TorchPod autostart
Path=
Type=Application
X-KDE-AutostartScript=true
AUTOSTART_EOF
  chmod +x "${STARTUP_FILE}"
fi

# ---- Plasma 会话环境 ----
export XDG_CURRENT_DESKTOP=KDE
export XDG_SESSION_TYPE=wayland
export XDG_MENU_PREFIX=plasma-
export KDE_FULL_SESSION=true
export KDE_SESSION_VERSION=6
KDE_SESSION_UID="$(id -u)"
export KDE_SESSION_UID
export QT_QPA_PLATFORM=wayland
export XWAYLAND_DISPLAY_NUM="${XWAYLAND_DISPLAY_NUM:-1}"
export DISPLAY=":${XWAYLAND_DISPLAY_NUM}"
export MOZ_ENABLE_WAYLAND=0
export KWIN_WAYLAND_NO_PERMISSION_CHECKS=1
# 容器里没有 logind，KWin 的权限检查会拦住一些操作
export XDG_SESSION_CLASS=user
export XDG_SESSION_DESKTOP=KDE

# 光标主题（KWin 嵌套时缺失会刷 "Failed to load cursor theme"）
XCURSOR_THEME=$(kreadconfig6 --file kcminputrc --group Mouse --key cursorTheme --default breeze_cursors)
XCURSOR_SIZE=$(kreadconfig6 --file kcminputrc --group Mouse --key cursorSize --default 24)
export XCURSOR_THEME XCURSOR_SIZE

# fcitx5 输入法（TorchPod 保留项，3bb 没有）
export XMODIFIERS=@im=fcitx
export GTK_IM_MODULE=fcitx
export QT_IM_MODULE=fcitx

# ---- Plasma 环境脚本 ----
for ENV_SCRIPT in /etc/xdg/plasma-workspace/env/*.sh "${HOME}"/.config/plasma-workspace/env/*.sh; do
  if [ -r "${ENV_SCRIPT}" ]; then
    # shellcheck disable=SC1090
    . "${ENV_SCRIPT}"
  fi
done

# 全局主题默认层
mkdir -p "${HOME}/.config/kdedefaults"
export XDG_CONFIG_DIRS="${HOME}/.config/kdedefaults:${XDG_CONFIG_DIRS:-/etc/xdg}"

# 应用数据库
kbuildsycoca6 2>/dev/null || true

# ---- Plasma 会话初始化 ----
# 与 3bb 的差异：音频由 s6 服务提供，这里不重复起 pipewire/wireplumber；
# session bus 复用 svc-sessionbus 的固定地址，因此不需要 dbus-run-session。
start_session() {
  echo "[torchpod] starting KWin (nested on ${SELKIES_CAPTURE_WAYLAND_DISPLAY:-wayland-1})"
  WAYLAND_DISPLAY="${SELKIES_CAPTURE_WAYLAND_DISPLAY:-wayland-1}" \
    python3 /defaults/kwin-xwayland.py &
  KWIN_PID=$!

  # KWin 必须先建好 wayland-0，后续组件才能连上
  for _ in $(seq 1 300); do
    if [ -S "${XDG_RUNTIME_DIR}/wayland-0" ]; then
      break
    fi
    sleep 0.1
  done
  if [ ! -S "${XDG_RUNTIME_DIR}/wayland-0" ]; then
    echo "[torchpod] ERROR: KWin did not create wayland-0 within 30s"
    return 1
  fi

  export WAYLAND_DISPLAY=wayland-0
  dbus-update-activation-environment --all 2>/dev/null || true

  # 音频：svc-pipewire / svc-wireplumber / svc-pipewire-pulse 已由 s6 拉起，
  # 这里只等 socket 就绪，确保 kcminit / kded6 的音频模块能连上。
  for _ in $(seq 1 100); do
    if [ -S "${XDG_RUNTIME_DIR}/pipewire-0" ]; then
      break
    fi
    sleep 0.1
  done

  echo "[torchpod] kcminit_startup"
  kcminit_startup

  echo "[torchpod] kded6"
  kded6 &

  echo "[torchpod] xembedsniproxy + plasmashell"
  xembedsniproxy &
  plasmashell &
  PLASMA_PID=$!

  # 等 plasmashell 真正注册到 session bus，而不是只看进程存活
  for _ in $(seq 1 300); do
    if dbus-send --session --print-reply --dest=org.freedesktop.DBus \
       /org/freedesktop/DBus org.freedesktop.DBus.NameHasOwner \
       string:org.kde.plasmashell 2>/dev/null | grep -q true; then
      echo "[torchpod] plasmashell registered on session bus"
      break
    fi
    sleep 0.1
  done

  xdg-user-dirs-update 2>/dev/null || true
  gmenudbusmenuproxy &

  # 允许 root 访问 XWayland（部分系统工具需要）
  xhost +si:localuser:root 2>/dev/null || true

  # 用户自定的 autostart 项
  for ENTRY in "${HOME}"/.config/autostart/*.desktop; do
    if [ ! -f "${ENTRY}" ] || grep -q "^Hidden=true" "${ENTRY}"; then
      continue
    fi
    ENTRY_CMD=$(grep -m1 "^Exec=" "${ENTRY}" | cut -d= -f2- | sed 's/ %[a-zA-Z]//g')
    if [ -n "${ENTRY_CMD}" ]; then
      bash -c "${ENTRY_CMD}" &
    fi
  done

  echo "[torchpod] KDE Wayland session is up (capture=wayland-1, session=wayland-0, XWayland=:${XWAYLAND_DISPLAY_NUM})"

  # 会话以 plasmashell 为锚点；它退出即视为会话结束
  wait "${PLASMA_PID}"
  echo "[torchpod] plasmashell exited, tearing down session"
  kill "${KWIN_PID}" 2>/dev/null || true
}

start_session
