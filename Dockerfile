FROM ubuntu:26.04
# 避免 dpkg 在 conffile 冲突时等待 stdin（Docker 构建无 TTY），保留 torchpod_root 中的定制配置
ARG DEBIAN_FRONTEND=noninteractive
LABEL maintainer="gemfield@civilnet.cn"

EXPOSE 3389 20022 3000 3001


ARG TARGETARCH
RUN usermod -md /home/gemfield -s /bin/bash -l gemfield ubuntu && \
    groupmod -n gemfield ubuntu && \
    groupadd -g 109 render && \
    usermod -aG render gemfield && \
    echo 'debconf debconf/frontend select Noninteractive' | debconf-set-selections && \
    echo keyboard-configuration keyboard-configuration/layout select 'English (US)' | debconf-set-selections && \
    echo keyboard-configuration keyboard-configuration/layoutcode select 'us' | debconf-set-selections && \
    echo "resolvconf resolvconf/linkify-resolvconf boolean false" | debconf-set-selections && \
    apt update && \
    apt install -y curl xz-utils && \
    apt autoremove -y && \
    apt clean && \
    rm -rf /var/lib/apt/lists/*
## S6 Overlay

COPY torchpod_root/ /
RUN /gemfield/prepare.sh ${TARGETARCH}

ENV KDE_FULL_SESSION=true
ENV SHELL=/bin/bash
ENV SCR_WIDTH=1920 \
    SCR_HEIGHT=1080

# Base packages, locale, Firefox - single layer
RUN echo 'debconf debconf/frontend select Noninteractive' | debconf-set-selections && \
    echo keyboard-configuration keyboard-configuration/layout select 'English (US)' | debconf-set-selections && \
    echo keyboard-configuration keyboard-configuration/layoutcode select 'us' | debconf-set-selections && \
    echo "resolvconf resolvconf/linkify-resolvconf boolean false" | debconf-set-selections && \
    apt update && \
    apt -o Dpkg::Options::="--force-confold" dist-upgrade -y && \
    apt -o Dpkg::Options::="--force-confold" install -y --no-install-recommends build-essential vim wget curl bzip2 git git-lfs python3-pip bison flex autoconf automake libtool make unzip g++ binutils cmake locales \
        ca-certificates apt-transport-https gnupg gnupg2 software-properties-common iputils-ping net-tools tree openssh-server && \
    apt update && \
    apt -o Dpkg::Options::="--force-confold" install -y ubuntu-minimal ubuntu-standard kde-standard plasma-desktop kwin-wayland kwin-x11 plasma-session-x11 xrdp xorgxrdp dbus-x11 xvfb krdp nginx supervisor supervisor-doc fcitx5 fcitx5-chinese-addons okular kdiff3 kompare gwenview kinfocenter libcap2-bin && \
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

# selkies：WebRTC 远程桌面服务端，供 TORCHPOD_MODE=web（浏览器访问）使用。
# 单独一层，因为它要拉 47MB 的 wheel（含内嵌 web 前端与 pixelflux 编码器），
# 和上面的 apt 层分开可以避免改 selkies 版本时重跑整个 apt 链。
# pip 源用阿里云（实测 2.3MB/s，官方源只有几十 KB/s）。
ARG SELKIES_VERSION=2.3.0
RUN python3 -m pip install --break-system-packages --no-cache-dir \
        -i https://mirrors.aliyun.com/pypi/simple/ --trusted-host mirrors.aliyun.com \
        "selkies==${SELKIES_VERSION}" && \
    python3 -c "import selkies" && \
    rm -rf /root/.cache/pip

# Environment variables
ENV LC_ALL=zh_CN.UTF-8 \
    LANG=zh_CN.UTF-8 \
    LANGUAGE=zh_CN.UTF-8 \
    XMODIFIERS=@im=fcitx \
    GTK_IM_MODULE=fcitx \
    QT_IM_MODULE=fcitx \
    WAYLAND_DISPLAY=wayland-0 \
    QT_QPA_PLATFORM=wayland \
    KWIN_RENDER=auto \
    KWIN_FALLBACK=true \
    KWIN_READY_TIMEOUT=30 \
    KWIN_XWAYLAND=false \
    KCMINIT_TIMEOUT=90 \
    PIPEWIRE_WAIT_TIMEOUT=30 \
    KRDP_CAPTURE_MODE=monitor \
    RENDER_ID=109 \
    PROTOCOL=x11 \
    SCR_WIDTH=1920 \
    SCR_HEIGHT=1080 \
    TORCHPOD_VER=1.0 \
    TORCHPOD_MODE=RDP \
    WEB_DISPLAY=:11 \
    WEB_PORT=3000 \
    WEB_HTTPS_PORT=3001 \
    SELKIES_PORT=8082 \
    SELKIES_BASIC_AUTH=true \
    TORCHPOD_USER=gemfield \
    TORCHPOD_PASSWORD=gemfield \
    TORCHPOD_HOME=/home/gemfield \
    XDG_RUNTIME_DIR=/run/gemfield \
    DBUS_SESSION_BUS_ADDRESS=unix:path=/run/gemfield/bus \
    HOME=/home/gemfield

COPY torchpod_root/ /
RUN /gemfield/clean.sh

WORKDIR $HOME
ENTRYPOINT ["/init"]
