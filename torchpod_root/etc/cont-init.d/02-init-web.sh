#!/command/with-contenv bash

set -eu
set -o pipefail

# web 桌面模式（TORCHPOD_MODE 含 web）的初始化。
if [[ "${TORCHPOD_MODE,,}" != *"web"* ]]; then
    echo "GEMFIELD: TORCHPOD_MODE=${TORCHPOD_MODE}, skip web init."
    exit 0
fi

# 容器以 root 启动时 HOME 会被置为 /root，这里统一指向 gemfield 的家目录
export HOME="$TORCHPOD_HOME"

echo "GEMFIELD: init web desktop..."

# selkies 是 pip 装的，命令落在 /usr/local/bin；确认存在，避免服务脚本静默失败
if ! command -v selkies >/dev/null 2>&1; then
    echo "GEMFIELD ERROR: selkies not found. The image must be rebuilt (Dockerfile installs it via pip)."
    exit 1
fi

# nginx 站点模板由 nginx-web 服务渲染，这里只准备目录
mkdir -p /etc/nginx/sites-available /etc/nginx/sites-enabled /etc/nginx/ssl
chmod 755 /etc/nginx/sites-available/torchpod-web.template 2>/dev/null || true

# 清理上一轮残留的 X 锁（web 模式固定用 :11）
web_num="${WEB_DISPLAY#:}"
rm -f "/tmp/.X${web_num}-lock" "/tmp/.X11-unix/X${web_num}" 2>/dev/null || true
mkdir -p /tmp/.X11-unix
chmod 1777 /tmp/.X11-unix

echo "GEMFIELD: web init done (display ${WEB_DISPLAY}, http ${WEB_PORT}, https ${WEB_HTTPS_PORT})."
