#!/bin/bash
# 容器以 root 启动时 HOME 会被置为 /root，这里统一指向 gemfield 的家目录
export HOME="${TORCHPOD_HOME:-$HOME}"
echo "apply workaound......"

#code
mkdir -p $HOME/.local/share/applications/
cp /gemfield/code.desktop "$HOME/.local/share/applications/code.desktop"
cat /gemfield/code.desktop > "$HOME/Desktop/code.desktop"
