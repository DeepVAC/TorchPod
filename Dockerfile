FROM ubuntu:26.04
# 避免 dpkg 在 conffile 冲突时等待 stdin（Docker 构建无 TTY），保留 torchpod_root 中的定制配置
ARG DEBIAN_FRONTEND=noninteractive
ARG TARGETARCH

# ============================================================================
# 层级顺序原则（2026-12-06 调整）
# ----------------------------------------------------------------------------
# Docker 的构建缓存是「顺序失效」：某一层的指令或输入变了，它自己和它**之后所有层**
# 都要重建。所以顺序必须按「变化频率从低到高」排列：
#
#   1. 重型 apt 层（工具链 + KDE 桌面）      —— 最贵，10+ 分钟
#   2. s6-overlay（下载解压已内联，不 COPY 仓库文件）—— 只随 s6 版本变
#   3. 账户 + render 组                      —— 改它不该触发 apt 重跑
#   4. selkies pip 层（47MB wheel）          —— 只随 SELKIES_VERSION 变
#   5. 运行期配置 COPY torchpod_root/        —— **改动最频繁**（脚本/配置）
#   6. 收尾：软链、chmod、s6-rc 编译校验     —— 秒级
#   7. ENV / LABEL / EXPOSE / WORKDIR        —— 纯元数据，改它们不该触发重装
#
# === 调整前的致命问题 ===
# 原第 25 行是 `COPY torchpod_root/ /`，位于 apt 层**之前**。仓库里任何一个文件变动
# （哪怕只改一个 s6 脚本、一张壁纸）都会让这一层失效，于是它之后的 prepare.sh、
# 整个 apt 层、selkies pip 层全部重跑 —— 每次都从头构建。
# 现在第 3 步的下载解压逻辑已内联进 Dockerfile（本层不再 COPY 任何仓库文件），
# 把 s6-overlay 安装与仓库其余内容彻底解耦；完整仓库推迟到第 5 步（apt/pip 之后）再 COPY。
#
# === 账户层为什么放在 apt 之后 ===
# 账户层（usermod/groupmod/groupadd）原先排在 apt 之前，理由是要先抢到 gid 109 建 render 组
# （apt 装的包会用 adduser 按「首个空闲 gid ≥ 100」建系统组，109 可能被它们占走）。
# 但这样一来，改账户相关配置就会连带让上面 10+ 分钟的 apt 层重建，得不偿失。
# 现改为：构建期只无条件建 render 组（不指定 gid，让系统分配），
# gid 对齐全部交给运行期 init-user 动态完成（见该脚本 Step2）。
#
# === 顺序调整不影响产物 ===
# - apt 层不依赖仓库任何文件（torchpod_root 内无 apt 配置）。
# - s6 下载解压所需的 curl + xz 由 apt 层提供（已显式列出 curl 与 xz-utils），
#   因此它可以安全地放在 apt 之后，还省掉一层独立的 apt update。
# - 仓库文件在 apt 之后 COPY，与原顺序的最终状态一致（原顺序靠第二次 COPY 覆盖回来）。
# - 实测确认 `ENV SHELL=/bin/bash` **不会**改变 RUN 的 shell（RUN 仍用 /bin/sh），
#   所以把 ENV 块整体挪到末尾不影响任何 RUN 的行为。
# ============================================================================

# ---- 1. Base packages, locale, Firefox - single layer ----
RUN echo 'debconf debconf/frontend select Noninteractive' | debconf-set-selections && \
    echo keyboard-configuration keyboard-configuration/layout select 'English (US)' | debconf-set-selections && \
    echo keyboard-configuration keyboard-configuration/layoutcode select 'us' | debconf-set-selections && \
    echo "resolvconf resolvconf/linkify-resolvconf boolean false" | debconf-set-selections && \
    apt update && \
    apt -o Dpkg::Options::="--force-confold" dist-upgrade -y && \
    apt -o Dpkg::Options::="--force-confold" install -y --no-install-recommends build-essential vim wget curl bzip2 git git-lfs python3-pip bison flex autoconf automake libtool make unzip xz-utils g++ binutils cmake locales \
        ca-certificates apt-transport-https gnupg gnupg2 software-properties-common iputils-ping net-tools tree openssh-server && \
    apt update && \
    apt -o Dpkg::Options::="--force-confold" install -y ubuntu-minimal ubuntu-standard kde-standard plasma-desktop kwin-wayland kwin-x11 plasma-session-x11 plasma-session-wayland xrdp xorgxrdp dbus-x11 xvfb krdp nginx supervisor supervisor-doc fcitx5 fcitx5-chinese-addons okular kdiff3 kompare gwenview kinfocenter libcap2-bin \
        xdg-desktop-portal xdg-desktop-portal-kde xdg-user-dirs breeze-cursor-theme psmisc procps iproute2 \
        pulseaudio pulseaudio-utils libpulse-mainloop-glib0 \
        pipewire pipewire-pulse wireplumber && \
    ln -fs /usr/bin/python3 /usr/bin/python && \
    apt purge -y firefox grub* linux-headers* linux-modules-extra* linux-firmware* firmware-sof-signed* linux-tools-* hplip hplip-data fwupd printer-driver-* *-driver-* wireless-regdb && \
    rm -rf /usr/share/hplip/ /boot /usr/lib/modules && \
    cd /usr/share/wallpapers/ && rm -rf $(ls | grep -v Next) && \
    cd /usr/share/wallpapers/Next/contents/images_dark && find . -name '[3-7]*' -exec rm -f {} \; && \
    cd /usr/share/wallpapers/Next/contents/images && find . -name '[3-7]*' -exec rm -f {} \; && \
    ln -fs /usr/share/zoneinfo/Asia/Shanghai /etc/localtime && \
    dpkg-reconfigure -f noninteractive tzdata && \
    locale-gen zh_CN.utf8 && \
    wget -q https://packages.mozilla.org/apt/repo-signing-key.gpg -O- | tee /etc/apt/keyrings/packages.mozilla.org.asc && \
    echo "deb [signed-by=/etc/apt/keyrings/packages.mozilla.org.asc] https://packages.mozilla.org/apt mozilla main" | tee -a /etc/apt/sources.list.d/mozilla.list > /dev/null && \
    bash -c 'echo -e "\nPackage: *\nPin: origin packages.mozilla.org\nPin-Priority: 1000\n" | tee /etc/apt/preferences.d/mozilla' && \
    apt update && \
    apt -o Dpkg::Options::="--force-confold" install -y firefox-nightly && \
    apt autoremove -y && \
    apt clean && \
    ln -sf /usr/bin/firefox-nightly /usr/bin/firefox && \
    rm -rf /var/lib/apt/lists/*

# ---- 3. s6-overlay ----
# 放在 apt 之后：下载与解压需要 curl + xz，而基础镜像两者都没有（实测）。
# 这两个由上面的 apt 层提供（curl 与 xz-utils 均已显式列出），
# 所以不需要为它单独跑一层 apt update。
# 原先这段逻辑在仓库的 torchpod_root/gemfield/prepare.sh 里，2026-12-06 起内联到此：
# 它只下载并解压 s6-overlay，不依赖仓库其他内容，内联后本层不再 COPY 任何仓库文件，
# 因此改仓库里的脚本/配置不会连带让上面昂贵的 apt 层失效。
# 版本用 ARG 声明（与 SELKIES_VERSION 一致）：改版本只重建本层及之后，不会触发 apt 重跑。
# 末尾的 rm -f /etc/apt/apt.conf 与原 prepare.sh 保持一致（清理可能残留的 apt 配置）。
ARG S6_OVERLAY_VERSION=3.2.3.2
RUN set -eux; \
    case "${TARGETARCH}" in \
        arm64) arch="aarch64" ;; \
        amd64) arch="x86_64" ;; \
        *) echo "ERROR: unknown arch: ${TARGETARCH}"; exit 1 ;; \
    esac; \
    echo "TARGETARCH: ${TARGETARCH} | arch: ${arch}"; \
    base="https://github.com/just-containers/s6-overlay/releases/download/v${S6_OVERLAY_VERSION}"; \
    curl -L "${base}/s6-overlay-noarch.tar.xz"    -o /tmp/s6-overlay-noarch.tar.xz; \
    curl -L "${base}/s6-overlay-${arch}.tar.xz"   -o "/tmp/s6-overlay-${arch}.tar.xz"; \
    tar -C / -Jxpf /tmp/s6-overlay-noarch.tar.xz; \
    tar -C / -Jxpf "/tmp/s6-overlay-${arch}.tar.xz"; \
    rm -f /tmp/s6-overlay-noarch.tar.xz "/tmp/s6-overlay-${arch}.tar.xz" /etc/apt/apt.conf

# ---- 3. 账户 + render 组 ----
# 放在 apt 之后：改账户相关配置不再连带触发上面 10+ 分钟的 apt 层重建。
# 注意：apt 装的包会用 adduser 按「首个空闲 gid ≥ 100」创建系统组，所以到这里时
# 109 等常见 gid 可能已被占用。因此这里只无条件建 render 组、不指定 gid，
# 真正的 gid 对齐交给运行期 init-user：它优先读 RENDER_ID，否则从挂载进来的
# /dev/dri 设备节点探测宿主机 render gid；若目标 gid 已被容器内其它组占用，
# 会先把占用者挪到空闲 gid 再让 render 占住（均已实测）。
RUN usermod -md /home/gemfield -s /bin/bash -l gemfield ubuntu && \
    groupmod -n gemfield ubuntu && \
    (getent group render >/dev/null || groupadd render) && \
    usermod -aG render gemfield

# ---- 4. selkies ----
# selkies：WebRTC 远程桌面服务端，供浏览器访问（web 通道恒定开启）。
# 单独一层，因为它要拉 47MB 的 wheel（含内嵌 web 前端与 pixelflux 编码器），
# 和上面的 apt 层分开可以避免改 selkies 版本时重跑整个 apt 链。
# pip 源用阿里云（实测 2.3MB/s，官方源只有几十 KB/s）。
ARG SELKIES_VERSION=2.3.0
RUN python3 -m pip install --break-system-packages --no-cache-dir \
        -i https://mirrors.aliyun.com/pypi/simple/ --trusted-host mirrors.aliyun.com \
        "selkies==${SELKIES_VERSION}" && \
    python3 -c "import selkies" && \
    rm -rf /root/.cache/pip

# ---- 5. 运行期配置（改动最频繁，放在昂贵的 apt/pip 层之后）----
COPY torchpod_root/ /

# ---- 6. 收尾：软链、权限、依赖图校验（秒级）----
# 桌面启动脚本统一放在 /etc/defaults（仓库内路径），但所有脚本引用的都是
# /defaults——这是 webtop(3bb) 的约定，移植时保留了。建个软链对齐，
# 否则 svc-de 会以 "/defaults/startwm_wayland.sh: No such file or directory"
# 陷入重启循环。
RUN ln -sfn /etc/defaults /defaults

# s6-rc 的 run / up / finish 脚本必须可执行，否则 s6-rc 编译依赖图时会跳过它们。
# COPY 会保留源文件权限，但 git 仓库里可能丢失可执行位，这里统一兜底。
# 原先这里还调用 /gemfield/clean.sh（删 /etc/apt/apt.conf），2026-12-06 起移除：
# 该清理已在第 3 步 s6 内联段完成（rm -f /etc/apt/apt.conf），此处重复且无其他作用。
RUN chmod 755 /etc/s6-overlay/s6-rc.d/*/run /etc/s6-overlay/s6-rc.d/*/up \
             /etc/s6-overlay/s6-rc.d/*/finish 2>/dev/null; \
    chmod 755 /etc/defaults/*.sh /etc/defaults/*.py /etc/xrdp/startwm.sh 2>/dev/null; \
    true

# 校验 s6-rc 依赖图能通过编译（放在构建期，失败比运行时才发现好）。
# sources 是仓库目录（内含 user bundle），s6-rc-compile 会自己解析 bundle。
RUN export PATH=/command:$PATH && \
    s6-rc-compile /tmp/torchpod-check /etc/s6-overlay/s6-rc.d 2>&1 | tail -5 && \
    test -d /tmp/torchpod-check/servicedirs && \
    echo "s6-rc dependency graph OK" && \
    rm -rf /tmp/torchpod-check

# ---- 7. 元数据与环境变量（改它们不会触发上面任何一层重建）----
# Environment variables
ENV KDE_FULL_SESSION=true
ENV SHELL=/bin/bash
ENV LC_ALL=zh_CN.UTF-8 \
    LANG=zh_CN.UTF-8 \
    LANGUAGE=zh_CN.UTF-8 \
    XMODIFIERS=@im=fcitx \
    GTK_IM_MODULE=fcitx \
    QT_IM_MODULE=fcitx \
    WAYLAND_DISPLAY=wayland-0 \
    QT_QPA_PLATFORM=wayland \
    PROTOCOL=wayland \
    SCR_WIDTH=1920 \
    SCR_HEIGHT=1080 \
    TORCHPOD_VER=2.0 \
    WEB_DISPLAY=:11 \
    WEB_PORT=3000 \
    WEB_HTTPS_PORT=3001 \
    SELKIES_PORT=8082 \
    SELKIES_BASIC_AUTH=true \
    SELKIES_CAPTURE_WAYLAND_DISPLAY=wayland-1 \
    XWAYLAND_DISPLAY_NUM=1 \
    DE_SOCKET_TIMEOUT=120 \
    SELKIES_UI_TITLE=TorchPod \
    AUDIO_BACKEND=pipewire \
    KRDP_CAPTURE_MODE=monitor \
    KRDP_USE_PORTAL=true \
    TORCHPOD_NOFILE=65536 \
    S6_RLIMIT_NOFILE_SOFT=65536 \
    S6_RLIMIT_NOFILE_HARD=65536 \
    SELKIES_ALLOWED_ORIGINS=* \
    TORCHPOD_USER=gemfield \
    TORCHPOD_PASSWORD=gemfield \
    TORCHPOD_HOME=/home/gemfield \
    XDG_RUNTIME_DIR=/run/gemfield \
    DBUS_SESSION_BUS_ADDRESS=unix:path=/run/gemfield/bus \
    HOME=/home/gemfield

LABEL maintainer="gemfield@civilnet.cn"
EXPOSE 3389 20022 3000 3001

WORKDIR $HOME
ENTRYPOINT ["/init"]
