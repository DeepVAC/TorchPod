#!/usr/bin/env bash
# TorchPod 多架构镜像：构建并推送到 DockerHub。
#
# 等价于手工执行：
#   docker buildx build --platform linux/amd64,linux/arm64 -t gemfield/torchpod --push .
#
# 用法：
#   bash build-multiarch.sh                        # 默认 gemfield/torchpod
#   bash build-multiarch.sh gemfield/torchpod:2.0  # 指定标签
#   PLATFORMS=linux/amd64 bash build-multiarch.sh  # 只构建单个架构

set -euo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")"

IMAGE="${1:-gemfield/torchpod}"
PLATFORMS="${PLATFORMS:-linux/amd64,linux/arm64}"

exec docker buildx build \
    --platform "${PLATFORMS}" \
    -t "${IMAGE}" \
    --push \
    .
