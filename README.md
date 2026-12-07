# TorchPod

TorchPod是跨平台的容器化Linux桌面环境，它
- 以Docker image形式封装（遵循OCI规范的image），
- 支持multi-arch（目前是amd64、arm64），
- 以GNU/Linux KDE桌面系统呈现，
- 托管在docker hub上，
- 可以在Linux、macOS、Windows操作系统上部署。


当前TorchPod已经全面更新至2.0，废弃了对VNC的支持，全力支持rdp和web.

## 与 v1.0 的差异

| 维度 | v1.0 | v2.0 |
|------|-------|------|
| 服务编排 | s6 legacy-services，17 个服务无依赖图并行拉起 | s6-rc 声明式依赖图，26 个 unit |
| 默认协议 | `PROTOCOL=x11` | `PROTOCOL=wayland` |
| 支持远程桌面协议 |VNC, WEB，实验性RDP| RDP, WEB | 
| 窗口管理器 | `kwin_x11` | `kwin_wayland`（嵌套） |
| web 抓屏 | selkies 抓 Xvfb 的 X11 帧缓冲 | selkies 自带 pixelflux Wayland 合成器 |
| 分辨率 | Xvfb 固定 1920x1080 | 随浏览器窗口动态 resize，支持 HiDPI |
| 音频 | pipewire（legacy service） | pipewire + wireplumber + pipewire-pulse（s6-rc）|
| fd 上限 | 默认 1024（会耗尽）| init-system 抬到 65536 |
| 初始化 | `/etc/cont-init.d/*.sh` | `init-*` oneshot 单元 |
| 桌面入口 | `/etc/services.d/kde-web/run` 等 | `svc-de` + `/defaults/startwm_*.sh` |


> **v2.0 架构变更**：服务编排从 s6 legacy-services 升级为 **s6-rc 声明式依赖图**，
> 图形协议默认改为 **Wayland**（双合成器嵌套，窗口管理器为 `kwin_wayland`）。
> X11 分支完整保留，通过 `-ePROTOCOL=x11` 切换。详见文末「架构说明」。


> **v2.0 变更：`TORCHPOD_MODE` 参数已移除。** 容器只要启动，就**同时**提供
> web（3000/3001）与 rdp（3389）两条访问通道，无需再传任何模式参数。





# TorchPod的主要组件

以目前最新版本gemfield/torchpod:latest为例：

|gemfield/torchpod  |版本号                 |
|-------------------|----------------------|
|Ubuntu             |26.04                 |
|KDE Plasma         |6.6                   |
|KDE Framework      |6.24                  |
|Qt                 |6.10                  |
|Python             |3.14                  |
|firefox            |164                   |
|fcitx5             |5.1                   |


# 部署和运行TorchPod
TorchPod可以部署在如下平台上：
- Linux
- Windows
- macOS

都支持X86/AMD64处理器和arm64处理器（包含Apple Silicon）。需要注意两点：
- 由于TorchPod是multi-arch的，自动拉取的镜像将会是和host上cpu arch一致的镜像版本。如果要拉取不同cpu arch的版本，则使用docker pull的--platform参数；
- 由于macOS（Apple Silicon）上有出色的Rosetta2指令集转译程序，它允许用户在Apple silicon 上运行包含x86_64指令集的程序，因此你可以在macOS（Apple Silicon）上使用TorchPod的amd64版本。结合上一条，可以这样拉取镜像：
```bash
docker pull --platform linux/amd64 gemfield/torchpod
```

## 1, Linux
部署后可以在 rdp 客户端、浏览器中访问图形界面。


|protocol| 部署方式 |备注 |
|--------|----------|---------|
|wayland |命令1     |**默认**，浏览器（3000/3001）+ kRDP（3389）同时可用，双合成器嵌套，推荐|
|x11     |命令2     |Xvfb + selkies X11 抓屏 + xrdp，兼容分支，宿主机无 GPU 时的方案|



- 命令1：启动图形化容器（Wayland），web 与 rdp 同时可用
```bash
docker run -it --rm --cap-add SYS_NICE --device /dev/dri -p 3000:3000 -p 3001:3001 -p 3389:3389 gemfield/torchpod:2.0
```
浏览器打开 `http://宿主机IP:3000`（或 `https://宿主机IP:3001`，自签证书需点「继续」），
或用 RDP 客户端连 `宿主机IP:3389`。
用户名/密码取 `TORCHPOD_USER` / `TORCHPOD_PASSWORD`（默认 `gemfield` / `gemfield`）。


> **`--device /dev/dri` 如果缺省，则这种情况下无法使用rdp, 只能使用web。** KWin ≤ 6.8 的 screencast 插件硬性要求
> `OpenGLCompositing`，而 KWin 只有在容器内能打开 DRM render node 时才提供它。
> 缺了 `/dev/dri`，KWin 只能走 QPainter，所有抓屏请求都被
> `Unsupported compositing type` 拒绝——krdc 认证成功、caps 协商到 107，
> 但 20ms 内必然断开。宿主机无 GPU 时请改用命令2（x11 + xrdp）。



可用环境变量：`WEB_PORT` / `WEB_HTTPS_PORT` / `SELKIES_PORT` /
`SELKIES_CAPTURE_WAYLAND_DISPLAY`（默认 `wayland-1`）/ `XWAYLAND_DISPLAY_NUM`（默认 `1`）/
`SCR_WIDTH` / `SCR_HEIGHT` / `SELKIES_BASIC_AUTH`（设 `false` 可免登录，仅建议内网使用）/
`SELKIES_ENCODER` / `SELKIES_FRAMERATE` / `SELKIES_VIDEO_CRF` / `SELKIES_RATE_CONTROL_MODE`
（这四个默认不设，由 selkies 自动探测；`SELKIES_ENCODER` 取**单个**编码器名，
如 `h264enc` / `vp9enc` / `av1enc`，不要传逗号列表——会被静默截断成首项）。
凭证通过环境变量传给 selkies（`SELKIES_BASIC_AUTH_USER` / `SELKIES_BASIC_AUTH_PASSWORD`），
不会出现在 `ps` 的命令行里。

- 命令2：启动图形化容器（X11分支），web 与 rdp 同时可用
```bash
docker run -it --rm --cap-add SYS_NICE -ePROTOCOL=x11 -p 3000:3000 -p 3001:3001 -p 3389:3389 gemfield/torchpod:2.0
```
- 容器内会拉起一个**常驻** Xvfb（`:11`，分辨率取 `SCR_WIDTH`x`SCR_HEIGHT`，默认 1920x1080）
- KDE X11 会话，`selkies` 持续抓这个 X11 屏并通过 WebRTC 推给浏览器，
`nginx` 在 3000/3001 上反代（3001 为自签 TLS 证书）。
同时 `xrdp` 在 3389 上监听：`xrdp-sesman` 收到连接时按需拉起 `Xorg`（加载 `xorgxrdp` 模块）
与 `startplasma-x11`，画面由 Xorg 直接推送给客户端，不依赖 KWin 的 screencast 插件。
支持 krdc、mstsc、xfreerdp 等任意 RDP 客户端；同一用户断开后重连会回到原会话。

- selkies 走的是 X11 帧缓冲捕获（pixelflux），**不依赖 KWin screencast 插件**，
所以不受命令1 里 kRDP 抓屏门槛（`/dev/dri`）的影响——这是宿主机无 GPU 时可用的 RDP 方案。


参数中的端口号用途：

|端口号 | 协议 | 用途 |
|-------|------|------|
|3389   |rdp   |通过rdp客户端，Windows远程桌面连接客户端|
|3000   |http  |通过浏览器来访问图形界面（selkies WebRTC）|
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



- 4，启动容器，在docker desktop的Images界面，点击启动按钮，进行如下配置（备注：下图中的选项为legacy的1.0版本，2.0已经不支持TORCHpod-mode）：
![docker desktop](https://github.com/user-attachments/assets/4f3d510c-7d21-4a0b-85ad-149b0abc726d)

当然你也可以在docker desktop的Terminal中使用docker run命令。

注意1：Volumes区域自定义。

注意2：容器启动后 **web（3000/3001）与 rdp（3389）同时可用**，无需再配置访问模式（`TORCHPOD_MODE` 参数已移除）。

注意3：macOS默认的文件系统不支持区分文件名大小写，如果要将宿主机的目录挂载到TorchPod容器中，务必注意这个问题！你也可以在macOS宿主机上新建“宗卷”，选择区分文件名大小写的文件系统格式。

- 5，用 RDP 客户端连接 `localhost:3389`，或用浏览器打开 `http://localhost:3000`. 输入主机 `localhost`、用户名 `gemfield`、密码 `gemfield`，点击“连接”即可。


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

注意2：容器启动后 **web（3000/3001）与 rdp（3389）同时可用**，无需再配置访问模式（`TORCHPOD_MODE` 参数已移除）。

注意3：Windows默认的文件系统不支持区分文件名大小写，如果要将宿主机的目录挂载到TorchPod容器中，务必注意这个问题！你也可以在宿主机上新建区分文件名大小写的文件系统格式。

- 5，打开Windows自带的远程桌面连接，输入localhost、用户名（$TORCHPOD_USER)、密码($TORCHPOD_PASSWORD)来连接。

# 登录
上面已经演示过了一些TorchPod的登录方式。总共有4种方式：
- 1，docker命令：```docker exec -it```
- 2，rdp客户端，比如KRDC、remmina、Windows远程桌面等;
- 3，浏览器：http://your_host:3000 or https://localhost:3001;
- 4, ssh登陆;
- 5，docker desktop的GUI界面上登陆：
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

TorchPod 的镜像中设置了 `WAYLAND_DISPLAY=wayland-0`。在 v2.0 中：

- `PROTOCOL=wayland`（默认）：`wayland-0` 由 KWin 真实提供，Wayland 后端可用，**不会白屏**。
- `PROTOCOL=x11`：这个 socket 不存在，应用却仍然走了 Wayland 后端，
  结果是**窗口能创建、进程也存活，但内容一片空白**。需要按下面「容器中的正确启动方法」
  强制 `--ozone-platform=x11`。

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

镜像内部已经做了三重抬升（都到 65536），容器启动参数里的 `--ulimit nofile` 属于额外保险：
`Dockerfile` 的 `S6_RLIMIT_NOFILE_SOFT/HARD`（对 s6-supervise 生效）、
`init-system` 写入 `container_environment`（兼容旧镜像）、
`lib/torchpod-env.sh` 里的 `ulimit -n "${TORCHPOD_NOFILE}"`（保证每个 `svc-*`/`init-*`
进程自己一定抬到）。可用 `TORCHPOD_NOFILE` 覆盖。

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



## 关于 --no-sandbox 的安全性

`--no-sandbox` 会让 Chromium 的渲染进程失去隔离，**这是内网/自用容器环境的
常规做法**。如果容器需要运行不可信内容，更稳妥的方案是给容器授予相应能力，
让沙箱能正常启用，从而不必加这个参数：

```bash
docker run --cap-add=SYS_ADMIN ...          # 或
docker run --security-opt seccomp=unconfined ...
```

注意：这会显著扩大容器的权限边界，需要根据实际安全要求权衡。


# 已知问题
- `PROTOCOL=wayland` + RDP（kRDP）**必须加 `--device /dev/dri`**：KWin ≤ 6.8 的
  screencast 插件要求 `OpenGLCompositing`，而 KWin 只有在容器内能打开 DRM render node
  时才提供它。缺了 `/dev/dri` 就只能走 QPainter，所有抓屏请求被
  `Unsupported compositing type` 拒绝，客户端认证成功、caps 协商正常，但 20ms 内必然断开。
  详见上面第 5 条踩坑记录。宿主机无 GPU 时请用 `PROTOCOL=x11` 的 xrdp 通道；

- PROTOCOL=WAYLAND时，RDP画面尺寸固定，不支持动态分辨率。且浏览器WEB访问时只要resize窗口大小就会让RDP通道僵死（WEB自身不受影响），是 krdp 6.6.4 / KWin 6.6.7 的已知限制。

- Electron/Chromium 类应用（VS Code、WorkBuddy、MiMo Desktop 等）在容器中常见沙箱崩溃、白屏、fd 耗尽等问题，详见[在TorchPod中运行Electron/Chromium应用](#在torchpod中运行electronchromium应用)。

