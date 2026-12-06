#!/command/with-contenv bash

set -eu
set -o pipefail

# 容器以 root 启动时 HOME 会被置为 /root，这里统一指向 gemfield 的家目录
export HOME="$TORCHPOD_HOME"

if [[ -z $TORCHPOD_USER || -z $TORCHPOD_PASSWORD ]]; then
    echo "ERROR: Please add TORCHPOD_USER & TORCHPOD_PASSWORD env to docker run command"
    exit 1 
fi

if [ -z $RENDER_ID ]; then
    echo "ERROR: Please add RENDER_ID env to docker run command"
    exit 1
fi

if [ -z $XDG_RUNTIME_DIR ]; then
    echo "ERROR: Please add XDG_RUNTIME_DIR env to docker run command"
    exit 1
fi

if [ -z $HOME ]; then
    echo "ERROR: Please add HOME env to docker run command"
    exit 1
fi


echo "Step1: change username, usergroup and home dir"
if [[ "${TORCHPOD_USER}" == "gemfield" ]]; then
    echo "NOTE: user is ${TORCHPOD_USER}, nothing need to be changed."
else
    echo "NOTE: will change user from gemfield to ${TORCHPOD_USER}"
    echo "Command: usermod -md $HOME -s /bin/bash -l $TORCHPOD_USER gemfield && groupmod -n $TORCHPOD_USER gemfield"
    usermod -md $HOME -s /bin/bash -l $TORCHPOD_USER gemfield && groupmod -n $TORCHPOD_USER gemfield
    if [ $? != 0 ]; then
        echo "ERROR: command failed."
        exit 1
    fi
fi

echo "Step2: check render group id"
if [[ "${RENDER_ID}" == "109" ]]; then
    echo "NOTE: RENDER_ID is ${RENDER_ID}, nothing need to be changed."
else
    echo "NOTE: will set render group id to ${RENDER_ID}"
    echo "Command: groupmod -g $RENDER_ID render"
    groupmod -g $RENDER_ID render
    if [ $? != 0 ]; then
        echo "ERROR: change render group id to ${RENDER_ID} failed, may be ${RENDER_ID} already exists in container."
        exit 1
    fi
fi

echo "Step3: mkdir XDG_RUNTIME_DIR"
echo "Command: mkdir -p $XDG_RUNTIME_DIR && chown $TORCHPOD_USER:$TORCHPOD_USER $XDG_RUNTIME_DIR && chmod 7700 $XDG_RUNTIME_DIR"
mkdir -p $XDG_RUNTIME_DIR && chown $TORCHPOD_USER:$TORCHPOD_USER $XDG_RUNTIME_DIR && chmod 7700 $XDG_RUNTIME_DIR

echo "Step4: change password for $TORCHPOD_USER"
echo "$TORCHPOD_USER:$TORCHPOD_PASSWORD" | chpasswd

echo "Step5: add user $TORCHPOD_USER to sudo group"
echo "$TORCHPOD_USER ALL=(ALL) NOPASSWD:ALL" >> /etc/sudoers
echo "$TORCHPOD_USER ALL=(ALL) NOPASSWD:ALL" >> /etc/sudoers.d/default

# kRDP 的 NLA/NTLM 认证要读 /etc/shadow 取密码哈希（640 root:shadow），
# 而 krdpserver 以普通用户运行，读不到会报 "Could not find user in SAM database"。
# 加入 shadow 组即可。该用户本就有 NOPASSWD sudo，不构成权限提升。
echo "Step6: add user $TORCHPOD_USER to shadow group (required by kRDP NTLM auth)"
usermod -aG shadow "$TORCHPOD_USER"

echo "NOTE: user config succeeded."



