#!/command/with-contenv bash

set -eu
set -o pipefail

# xrdp + Xorg(xorgxrdp) 路线的初始化。
# 仅在 PROTOCOL=x11 时需要；Wayland/kRDP 路线直接跳过。
if [[ "${PROTOCOL,,}" != "x11" ]]; then
    echo "GEMFIELD: PROTOCOL=${PROTOCOL}, skip xrdp init."
    exit 0
fi

# 容器以 root 启动时 HOME 会被置为 /root，这里统一指向 gemfield 的家目录
export HOME="$TORCHPOD_HOME"

echo "GEMFIELD: init xrdp..."

# 运行时目录：sesman 的 socket 目录、日志目录
mkdir -p /run/xrdp/sockdir /var/log/xrdp
chmod 755 /run/xrdp/sockdir

# 清理上一轮容器可能残留的 X 锁文件。
# xrdp-sesman 从 X11DisplayOffset=10 开始分配 display，残留的锁会让 Xorg 起不来。
rm -f /tmp/.X1*-lock /tmp/.X11-unix/X1* 2>/dev/null || true

# TLS 证书：xrdp 强制要求，否则 TLS 握手阶段直接拒绝连接。
# 镜像构建时 ssl-cert 包会生成 snakeoil 证书并被 xrdp 软链到 /etc/xrdp/，
# 这里只在缺失时现场自签一张兜底。
if [[ ! -s /etc/xrdp/cert.pem || ! -s /etc/xrdp/key.pem ]]; then
    echo "GEMFIELD: generate self-signed TLS cert for xrdp..."
    openssl req -x509 -newkey rsa:2048 -nodes -days 3650 \
        -keyout /etc/xrdp/key.pem \
        -out /etc/xrdp/cert.pem \
        -subj "/CN=torchpod" >/dev/null 2>&1
fi

# xrdp 以 xrdp 用户读私钥，需要 ssl-cert 组权限
if getent passwd xrdp >/dev/null 2>&1; then
    chown root:xrdp /etc/xrdp/key.pem 2>/dev/null || true
    chmod 640 /etc/xrdp/key.pem
fi
chmod 644 /etc/xrdp/cert.pem

# startwm.sh 必须是可执行的：它是 sesman 拉起桌面会话的入口
chmod 755 /etc/xrdp/startwm.sh

# 桌面图标与快捷方式由 01-init.sh / torchpod_init.sh 准备，
# 这里确认 Desktop 目录存在，避免 startplasma-x11 首次启动时缺失。
s6-setuidgid "$TORCHPOD_USER" mkdir -p "$HOME/Desktop"

echo "GEMFIELD: xrdp init done."
