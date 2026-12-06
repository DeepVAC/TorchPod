#!/bin/bash

#https://github.com/just-containers/s6-overlay/releases
S6_OVERLAY_VERSION=3.2.3.2

arch="none"
if [ "$1" == "arm64" ]; then
    arch="aarch64"
elif [ "$1" == "amd64" ]; then
    arch="x86_64"
else
    echo "ERROR: unknown arch: $1"
    exit 1
fi

echo "TARGETARCH: $1 | arch: ${arch} "

curl -L https://github.com/just-containers/s6-overlay/releases/download/v${S6_OVERLAY_VERSION}/s6-overlay-noarch.tar.xz -o s6-overlay-noarch.tar.xz
curl -L https://github.com/just-containers/s6-overlay/releases/download/v${S6_OVERLAY_VERSION}/s6-overlay-${arch}.tar.xz -o s6-overlay-${arch}.tar.xz

tar -C / -Jxpf s6-overlay-noarch.tar.xz && tar -C / -Jxpf s6-overlay-${arch}.tar.xz
rm -f s6-overlay-noarch.tar.xz s6-overlay-${arch}.tar.xz

#clean
file="/etc/apt/apt.conf"
[ -f $file ] && rm -f $file

file="/gemfield/prepare.sh"
[ -f $file ] && rm -f $file
