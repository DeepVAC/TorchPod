# TorchPod
TorchPod是跨平台的容器化Linux桌面环境，它
- 以Docker image形式封装（遵循OCI规范的image），
- 支持multi-arch（目前是amd64、arm64），
- 以GNU/Linux KDE桌面系统呈现（neon），
- 托管在docker hub上，
- 可以在Linux、macOS、Windows操作系统上部署。


# TorchPod的主要组件

以目前最新版本gemfield/torchpod:latest为例：

|gemfield/torchpod  |版本号                 |
|-------------------|----------------------|
|Ubuntu             |24.04                 |
|KDE Plasma         |6.3                   |
|KDE Framework      |6.11                  |
|Qt                 |6.8                   |
|Python             |3.12                  |
|openjdk            |21                    |
|firefox            |135                   |
|fcitx5             |5.1                   |
|vs code            |1.92                  |
|libreoffice        |24.2                  |
|vlc                |3.0                   |


# 部署和运行TorchPod
TorchPod可以部署在如下平台上：
- Linux
- Windows
- macOS

都支持intel处理器和arm64处理器（包含Apple Silicon）。需要注意两点：
- 由于TorchPod是multi-arch的，自动拉取的镜像将会是和host上cpu arch一致的镜像版本。如果要拉取不同cpu arch的版本，则使用docker pull的--platform参数；
- 由于macOS（Apple Silicon）上有出色的Rosetta2指令集转译程序，它允许用户在Apple silicon 上运行包含x86_64指令集的程序，因此你可以在macOS（Apple Silicon）上使用TorchPod的amd64版本。结合上一条，可以这样拉取镜像：
```bash
docker pull --platform linux/amd64 gemfield/torchpod
```

## 1, Linux
部署后可以在 rdp 客户端、浏览器中访问图形界面。共有如下3种部署方法：

|protocol| mode  | 部署方式 |备注 |
|--------|-------|----------|---------|
|x11     | rdp   |命令1     |同时支持ssh，推荐|
|x11     | web   |命令2     |浏览器访问，同时支持ssh、rdp，推荐|
|wayland | rdp   |命令3     |同时支持ssh，尚未开发完成|

> **不支持的模式**：`local`（使用宿主机 X/Wayland 服务端）和 `vnc` 都没有实现，
> 传入 `TORCHPOD_MODE=local` 或 `VNC` 时不会有任何图形界面服务启动。
> 请使用下面的命令1（x11 + rdp）或命令2（x11 + web）。


- 命令1：启动图形化容器（X11），通过RDP来访问（xrdp + Xorg/xorgxrdp，开箱即用）
```bash
docker run -it --rm -eTORCHPOD_MODE=RDP -ePROTOCOL=x11 -p 3389:3389 gemfield/torchpod
```
RDP 客户端连 `宿主机IP:3389`，用户名/密码取 `TORCHPOD_USER` / `TORCHPOD_PASSWORD`（默认 `gemfield` / `gemfield`）。
容器内由 `xrdp-sesman` 在收到连接时按需拉起 `Xorg`（加载 `xorgxrdp` 模块）与 `startplasma-x11`，
画面由 Xorg 直接推送给客户端，不依赖 KWin 的 screencast 插件。
支持 krdc、mstsc、xfreerdp 等任意 RDP 客户端；同一用户断开后重连会回到原会话。

- 命令2：启动图形化容器（X11），通过浏览器来访问（selkies WebRTC + nginx，开箱即用）
```bash
docker run -it --rm -eTORCHPOD_MODE=WEB -ePROTOCOL=x11 -p 3000:3000 -p 3001:3001 -p 3389:3389 gemfield/torchpod
```
浏览器打开 `http://宿主机IP:3000`（或 `https://宿主机IP:3001`，自签证书需点「继续」）。
用户名/密码取 `TORCHPOD_USER` / `TORCHPOD_PASSWORD`（默认 `gemfield` / `gemfield`）。

容器内会拉起一个**常驻** Xvfb（`:11`，分辨率取 `SCR_WIDTH`x`SCR_HEIGHT`，默认 1920x1080）
+ KDE X11 会话，`selkies` 持续抓这个 X11 屏并通过 WebRTC 推给浏览器，
`nginx` 在 3000/3001 上反代（3001 为自签 TLS 证书）。
selkies 走的是 X11 帧缓冲捕获（pixelflux），**不依赖 KWin screencast 插件**，
所以同样不受下面命令3 里 kRDP 黑屏问题的影响。

> 这里用 Xvfb 而不是 xorgxrdp 的 xorg.conf：xorgxrdp 的 `rdp0` 输出只接受
> RDP 客户端协商出的分辨率（`rdpRRScreenSetSize: not allowing resize`），
> 初始固定 1024x768 且 `xrandr --mode` 一律 BadMatch；selkies 不是 RDP 客户端，
> 拿不到这个协商通道，浏览器窗口就永远对不上桌面。Xvfb 可直接指定分辨率，
> 且支持 selkies 通过 RANDR 动态 resize。

可用环境变量：`WEB_PORT` / `WEB_HTTPS_PORT` / `SELKIES_PORT` / `WEB_DISPLAY` /
`SCR_WIDTH` / `SCR_HEIGHT` / `SELKIES_BASIC_AUTH`（设 `false` 可免登录，仅建议内网使用）。
凭证通过环境变量传给 selkies（`SELKIES_BASIC_AUTH_USER` / `SELKIES_BASIC_AUTH_PASSWORD`），
不会出现在 `ps` 的命令行里。

`TORCHPOD_MODE` 只要含 `WEB`（或含 `RDP`）就会同时提供 3389：web 用固定的 `:11`，
xrdp 从 `X11DisplayOffset=10` 起按需分配 display，两者互不撞号、可并存。
只想开 web 不要 RDP 时加 `-eXRDP_ENABLE=false`。

- 命令3：启动图形化容器（wayland），通过RDP来访问（备注：仍需要你手动在“系统设置”中打开“远程桌面”，并设置用户名密码，并手动启动/usr/bin/krdpserver，并在连接时点击确认按钮等）

> **已知问题**：在当前镜像（KWin 6.6.7）中，kRDP 路线**无法正常出图**。
> kRDP 依赖 KWin 暴露 `zkde_screencast_unstable_v1`，而容器环境下 KWin 的
> `kwin/plugins/*.so` 二进制插件全部加载失败（`/proc/<pid>/maps` 中不存在、
> `LoadPlugin` 对 screencast/screenshot/nightlight/eis 均返回 false），
> 该接口始终注册不出来。结果是 `--virtual-monitor` 段错误（exit 139）、
> `--monitor 0` 连接成功但画面全黑。
> **请改用命令1（x11 + xrdp）或命令2（x11 + web）**，两者都不经过 KWin screencast，已验证可正常出图。
```bash
docker run -it --rm --cap-add SYS_NICE --device=/dev/dri -eTORCHPOD_MODE=RDP -ePROTOCOL=wayland -v /tmp/.X11-unix:/tmp/.X11-unix -v $XDG_RUNTIME_DIR/$WAYLAND_DISPLAY:/run/gemfield/wayland-0 -v $XDG_RUNTIME_DIR/$WAYLAND_DISPLAY.lock:/run/gemfield/wayland-0.lock  -p 3389:3389 gemfield/torchpod
```

参数中的端口号用途：

|端口号 | 协议 | 用途 |
|-------|------|------|
|3389   |rdp   |通过rdp客户端，Windows远程桌面连接客户端|
|3000   |http  |通过浏览器来访问图形界面（web 模式，selkies）|
|3001   |https |同上，TLS 自签证书|
|20022  |ssh   |用于ssh客户端、sftp客户端、KDE Dolphin、vscode remote ssh等|

注意，上表中的ssh端口号用于vscode remote ssh功能时，首先在vscode上新建ssh target，然后在"Enter SSH Connection Command"输入框中输入：
```bash
#密码为:gemfield（$TORCHPOD_PASSWORD)
ssh -p 20022 gemfield@<your_host_running_torchpod>
```

此外，如果要使用k8s集群部署方式（需要k8s集群运维经验，适合团队的协作管理），请访问[基于k8s部署torchpod](./docs/k8s_usage.md)以获得更多部署信息。

## 2, macOS
下载并安装最新版docker desktop。启动docker desktop后：
- 1，在docker desktop的设置——General中，配置虚拟机选项：

![docker desktop 设置界面](https://github.com/user-attachments/assets/5123848f-78d0-4e27-b096-ec76089f706a)
注意：如果在Apple Silicon上使用amd64处理器架构的TorchPod，则必须按照上图配置，因为docker desktop在Apple Silicon上需要借助Rosetta2来运行TorchPod的x86_64/amd64版本。

- 2，在docker desktop的设置-Resources中，可以配置CPU、内存、磁盘资源。如果需要设置代理，可以参考下图：
![HTTP/HTTPS代理](https://github.com/user-attachments/assets/a49f97a7-36c1-478f-b136-82746b934115)

除了HTTP/HTTPS代理外，也支持SOCKS5代理：
![SOCKS5代理](https://github.com/user-attachments/assets/ff70bf85-eee8-458d-93df-dcf105a0fc32)


- 3，下载gemfield/torchpod镜像（在中国大陆境内可能需要按照上述方式设置代理），点击pull按钮：

![TorchPod镜像名称](https://github.com/user-attachments/assets/5b740fe9-a0b1-43b6-87fa-35ffe316f9e9)


以上是GUI操作方式，对应的还有命令行方式。

当用命令行的方式时，你可以在docker desktop的Terminal中使用docker pull命令：
![docker pull](https://github.com/user-attachments/assets/3e69c965-1bb4-49d5-8da4-19258813297d)



- 4，启动容器，在docker desktop的Images界面，点击启动按钮，进行如下配置：
![docker desktop](https://github.com/user-attachments/assets/4f3d510c-7d21-4a0b-85ad-149b0abc726d)

当然你也可以在docker desktop的Terminal中使用docker run命令。

注意1：Volumes区域自定义。

注意2：VNC 模式未实现，请将 `TORCHPOD_MODE` 配置为 `RDP`（启用 3389）或 `WEB`（启用 3000/3001）。

注意3：macOS默认的文件系统不支持区分文件名大小写，如果要将宿主机的目录挂载到TorchPod容器中，务必注意这个问题！你也可以在macOS宿主机上新建“宗卷”，选择区分文件名大小写的文件系统格式。

- 5，用 RDP 客户端连接 `localhost:3389`，或用浏览器打开 `http://localhost:3000`：

![RDP 客户端](https://github.com/user-attachments/assets/604c0d17-47db-4a12-b7b4-6482475a985f)

输入主机 `localhost`、用户名 `gemfield`、密码 `gemfield`，点击“连接”即可。


## 3, Windows
下载并安装最新版docker desktop。启动docker desktop后：
- 1，在docker desktop的设置——General中，配置虚拟机选项：WSL2。该项为默认配置，也就是在Windows系统上默认是用WSL2来运行TorchPod镜像（Linux镜像）；
- 2，配置代理，参考上述macOS中的示意图；
- 3，下载gemfield/torchpod镜像（在中国大陆境内可能需要按照上述方式设置代理），参考上述macOS中的示意图；
- 4，启动容器，在docker desktop的Images界面，点击启动按钮，进行如下配置：

![启动容器时的配置参数](https://github.com/user-attachments/assets/6d025681-596f-4f05-a012-c35e7d873ff2)

启动后docker desktop的界面可能会出现“等待转圈”的现象，这可能是bug所致。这个时候可以在docker desktop的Terminal中用命令来查看容器的启动情况：
![查看容器状态](https://github.com/user-attachments/assets/2868d55c-8fb7-4b73-b572-d5756e0b2ceb)

当然你也可以在docker desktop的Terminal中使用docker run命令。

注意1：Volumes区域自定义。

注意2：VNC 模式未实现，请将 `TORCHPOD_MODE` 配置为 `RDP`（启用 3389）或 `WEB`（启用 3000/3001）。

注意3：Windows默认的文件系统不支持区分文件名大小写，如果要将宿主机的目录挂载到TorchPod容器中，务必注意这个问题！你也可以在宿主机上新建区分文件名大小写的文件系统格式。

- 5，打开Windows自带的远程桌面连接，输入localhost、用户名（$TORCHPOD_USER)、密码($TORCHPOD_PASSWORD)来连接。

# 登录
上面已经演示过了一些TorchPod的登录方式。总共有4种方式：
- 1，docker命令：```docker exec -it```
- 2，rdp客户端，比如KRDC、remmina、Windows远程桌面等;
- 3，浏览器：http://your_host:3000
- 4，docker desktop的GUI界面上登陆：
  ![Exec tab页面](https://github.com/user-attachments/assets/4afc2d72-b427-4778-8a83-21fb61de1a0f)


# 账户信息
TorchPod默认提供了如下账户：
- 用户:gemfield
- 密码:gemfield
- HOME:/home/gemfield

如果要改变该默认行为，可以在docker命令行上（或者k8s yaml中）通过-e参数注入以下环境变量：
- TORCHPOD_USER=<my_name>
- TORCHPOD_PASSWORD=<my_password>
- HOME=<my_home_path>

为了安全，用户在初始登录TorchPod后，最好使用```passwd```命令来修改账户密码。

# 中文输入法
要启动中文输入法，非常简单，只需要点击桌面左下角的Applications——>系统——>Fcitx 5即可启动，然后就可以使用中文输入法了（通过桌面右下角输入法图标右键切换，或者ctrl+space组合键来切换）。

# 基于TorchPod的生态
目前有如下项目基于TorchPod：
- torchpod-ai: 基于TorchPod的PyTorch、ollama开发运行环境；
- ![torchpod-oh](https://github.com/CivilNet/torchpod-oh)：基于TorchPod的OpenHarmony开发和编译环境。

# 在TorchPod中运行Electron/Chromium应用

TorchPod 里的很多桌面应用都是基于 Electron（或直接基于 Chromium）构建的，例如
VS Code、WorkBuddy、小米 MiMo Desktop 等。这类应用在容器里启动时会遇到一组
**共性问题**，根源都在于容器环境的隔离能力弱于普通 Linux 主机。下面先说明
Chromium 的几个关键机制，再给出容器中的正确启动方法。

## 1, 沙箱机制（sandbox）

Chromium 采用**分层沙箱**架构，启动时会通过 zygote 进程 `clone()` 出新的
PID namespace 和 network namespace，把渲染进程（renderer）、GPU 进程等放进
隔离环境里执行。即使是 root 用户，这一步也必须成功。

在容器中，这一步通常会失败：

```
Failed to move to new namespace: PID namespaces supported,
Network namespace supported, but failed: errno = Operation not permitted
FATAL:zygote_host_impl_linux.cc:211] Check failed: . : Invalid argument (22)
```

进程直接以 **exit code 133** 退出。原因是 Docker 默认的 seccomp 策略禁止了
`clone` 的相关 flag，且容器默认没有 `CAP_SYS_ADMIN`——**这与用户是否为 root 无关**，
root 在容器里同样受 seccomp 限制。

> 注意：不要误以为是缺依赖库。`ldd` 检查二进制时会显示所有库都能找到，
> 问题纯粹出在运行时创建 namespace 这一步。

## 2, 共享内存（/dev/shm）

Chromium 的渲染进程之间通过 `/dev/shm` 共享内存传递数据（图片、字体缓存、
大块 DOM 数据等）。Docker 默认只给 `/dev/shm` **64MB**，而普通 Linux 主机是
物理内存的一半。

应用体量较小时 64MB 够用，但页面稍复杂就可能触发渲染进程崩溃，表现为
**标签页/窗口突然白屏、崩溃**。这类问题比较隐蔽，常被误判为显卡问题。

## 3, 显示后端（X11 / Wayland）

Chromium 通过 **Ozone** 抽象层选择显示后端。当环境变量 `WAYLAND_DISPLAY`
存在时，Electron 应用通常会优先选择 Wayland 后端。

TorchPod 的镜像中设置了 `WAYLAND_DISPLAY=wayland-0`，但只有在
`PROTOCOL=wayland` 时该 socket 才真实存在。在 `PROTOCOL=x11`（推荐使用的
命令1、命令2 两种部署方式）下，这个 socket 并不存在，应用却仍然走了
Wayland 后端，结果是**窗口能创建、进程也存活，但内容一片空白**。

判断方法很简单，看 GPU 进程的启动参数：

```bash
pgrep -af "type=gpu-process" | grep -oE "ozone-platform=[a-z0-9]+"
```

如果输出 `ozone-platform=wayland`，而当前是 X11 会话，就是这个问题。

## 4, GPU 与硬件加速

容器里通常没有 `/dev/dri` 设备，也没有可用的 VA-API 驱动，日志中常见：

```
ERROR:media/gpu/vaapi/vaapi_wrapper.cc:1796] vaInitialize failed: unknown libva error
```

Chromium 会自动回退到 SwiftShader 软件渲染，**这本身不影响功能**，无需特别处理。
只有在确认白屏与 GPU 有关时才需要加 `--disable-gpu`，因为关掉它会让
渲染全部走 CPU，界面明显变卡。

## 5, 文件描述符限制

容器默认的 soft `ulimit -n` 只有 **1024**（hard limit 通常是 524288）。
Electron 会为每个被监视的目录消耗 inotify watch 和 fd，文件一多就耗尽：

```
ERROR:base/files/file_path_watcher_inotify.cc:338] inotify_init() failed: Too many open files (24)
```

这会导致文件变更监听失效、插件热重载不工作，严重时渲染进程因拿不到资源而白屏。

## 6, 路径含空格

部分应用安装在带空格的路径下（如 `/opt/Xiaomi MiMo`）。若 `.desktop` 文件中
`Exec=` 的引号处理不当，启动时会报：

```
LaunchProcess: failed to execvp: /opt/Xiaomi
```

解决办法是把包装脚本放在**不含空格**的路径下（如 `/usr/local/bin`），
再让 `.desktop` 和 alternatives 指向它。

## 容器中的正确启动方法

推荐做法是**不要直接改原二进制**，而是创建一个包装脚本统一注入这些参数。
下面以小米 MiMo Desktop 为例：

```bash
cat > /usr/local/bin/xiaomi-mimo-desktop-launch << 'EOF'
#!/bin/bash
# 1) 沙箱：容器无 CAP_SYS_ADMIN + seccomp 限制，zygote 无法创建 namespace
# 2) /dev/shm 仅 64MB，渲染进程易崩溃
# 3) soft ulimit -n 仅 1024，inotify 会耗尽 fd
# 4) PROTOCOL=x11 时 wayland-0 socket 不存在，必须强制 X11 后端，否则白屏
ulimit -n 524288 2>/dev/null || true
unset WAYLAND_DISPLAY
export QT_QPA_PLATFORM=xcb
exec "/opt/Xiaomi MiMo/xiaomi-mimo-desktop" \
    --no-sandbox --disable-dev-shm-usage --ozone-platform=x11 "$@"
EOF
chmod 755 /usr/local/bin/xiaomi-mimo-desktop-launch
```

然后把桌面入口和命令行入口都指向它：

```bash
# 桌面图标
cp /usr/share/applications/xiaomi-mimo.desktop /usr/share/applications/xiaomi-mimo.desktop.bak
sed -i 's|^Exec=.*|Exec=/usr/local/bin/xiaomi-mimo-desktop-launch %U|' \
    /usr/share/applications/xiaomi-mimo.desktop

# 命令行（让 xiaomi-mimo-desktop 命令也走包装脚本）
update-alternatives --install /usr/bin/xiaomi-mimo-desktop xiaomi-mimo-desktop \
    /usr/local/bin/xiaomi-mimo-desktop-launch 200
```

### 各参数的作用

| 参数 | 解决的问题 | 不加会怎样 |
|------|-----------|-----------|
| `--no-sandbox` | zygote 无法创建 namespace | 启动即崩溃，exit 133 |
| `--disable-dev-shm-usage` | /dev/shm 仅 64MB | 页面复杂时渲染进程崩溃 |
| `--ozone-platform=x11` | 误选 Wayland 后端 | 窗口白屏，进程存活 |
| `unset WAYLAND_DISPLAY` | 同上，从源头避免误判 | 同上 |
| `ulimit -n 524288` | fd 被 inotify 耗尽 | 文件监听失效、偶发白屏 |
| `--disable-gpu` | GPU 硬件加速不可用 | 一般不需要加，会变卡 |

## 排查步骤

遇到 Electron 应用起不来或白屏时，按这个顺序排查：

```bash
# 1. 先直接运行看退出码和报错
"/opt/Xiaomi MiMo/xiaomi-mimo-desktop"
echo "EXIT=$?"

# 2. exit 133 + "Failed to move to new namespace" → 沙箱问题，加 --no-sandbox
# 3. 进程活着但白屏 → 查显示后端是否选错
pgrep -af "type=gpu-process" | grep -oE "ozone-platform=[a-z0-9]+"

# 4. 确认容器里的会话类型
echo "PROTOCOL=$PROTOCOL"
ls /tmp/.X11-unix/ /run/$TORCHPOD_USER/wayland* 2>/dev/null

# 5. 检查 fd 限制和 shm
ulimit -n && df -h /dev/shm
```

> 小技巧：`pgrep -x` 按进程名匹配时，名字会被截断到 15 个字符
> （`xiaomi-mimo-desktop` → `xiaomi-mimo-des`），容易误报"进程不存在"。
> 建议用 `pgrep -af` 配合完整路径来判断。

## 关于 --no-sandbox 的安全性

`--no-sandbox` 会让 Chromium 的渲染进程失去隔离，**这是内网/自用容器环境的
常规做法**。如果容器需要运行不可信内容，更稳妥的方案是给容器授予相应能力，
让沙箱能正常启用，从而不必加这个参数：

```bash
docker run --cap-add=SYS_ADMIN ...          # 或
docker run --security-opt seccomp=unconfined ...
```

注意：这会显著扩大容器的权限边界，需要根据实际安全要求权衡。

## 持久化

上述包装脚本是写在容器内的，**容器重建后会丢失**。如果希望固化到镜像中，
可以把脚本放进仓库的 `torchpod_root/` 目录（该目录会在构建时整体 COPY 到 `/`），
并在 `Dockerfile` 中补充对应的安装步骤；或者在 `torchpod_root/etc/cont-init.d/`
下新增一个初始化脚本，在容器每次启动时自动创建包装脚本、修正 `.desktop`
与 alternatives 链接。

# 已知问题
- macOS（Apple Silicon）上使用amd64处理器架构的TorchPod时，vscode无法正常运行，应该是vscode的chromium被Rosetta2翻译为arm指令时有问题；
- PROTOCOL设置为wayland时，rdp的服务端需要手工运行多步才能开启，因为截至目前该服务还没有命令行启动方式；
- `TORCHPOD_MODE=local` 与 `TORCHPOD_MODE=VNC` 均未实现，传入后不会有图形界面服务启动。
- Electron/Chromium 类应用（VS Code、WorkBuddy、MiMo Desktop 等）在容器中常见沙箱崩溃、白屏、fd 耗尽等问题，详见[在TorchPod中运行Electron/Chromium应用](#在torchpod中运行electronchromium应用)。

