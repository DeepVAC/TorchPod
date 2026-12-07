# TorchPod 运行时环境加载器（替代 s6-overlay 的 with-contenv）。
#
# 为什么不用 #!/command/with-contenv bash：
#   with-contenv 是 execlineb 脚本，内部子命令（ifelse 等）靠 PATH 查找；
#   而 s6-rc-oneshot-run / s6-supervise 拉起脚本时 PATH 不含 /command，
#   内核解析 shebang 时也不跟随目录符号链接，于是 exec 直接 127。
#   3bb(webtop) 靠镜像 PATH 恰好可用，TorchPod 不依赖这个巧合。
#
# 用法：在 run 脚本的 shebang 之后 source 本文件。

# s6-overlay 把容器环境变量（镜像 ENV + 各 init-* 写入的值）放在这里
if [ -d /run/s6/container_environment ]; then
    for _f in /run/s6/container_environment/*; do
        [ -f "$_f" ] || continue
        _n=$(basename "$_f")
        # 跳过 s6 内部控制变量与已存在的变量
        case "$_n" in
            S6_*|PATH|IFS) continue ;;
        esac
        # 用 printf -v 保留值里的特殊字符；空文件表示设为空串
        printf -v "$_n" '%s' "$(cat "$_f")" 2>/dev/null || true
        export "$_n" 2>/dev/null || true
    done
    unset _f _n
fi

# ---- fd 上限 ----
# 容器默认 nofile=1024，selkies 的 pixelflux 虚拟输入设备 + KDE 的 inotify watch
# 会把它耗尽（dbus-daemon 报 "Cannot initialize inotify: Too many open files"）。
# init-system 里写进 container_environment 的 S6_RLIMIT_NOFILE_* 只对「之后新建的
# s6-supervise 进程」有效，而本加载器会跳过 S6_* 变量，所以这里直接给每个
# svc-*/init-* 进程自己抬一次，保证 longrun 一定继承到。
# 用 TORCHPOD_NOFILE 可覆盖；失败不致命（容器 hard limit 可能更低）。
if [ -z "${TORCHPOD_NOFILE:-}" ]; then
    TORCHPOD_NOFILE=65536
fi
ulimit -n "${TORCHPOD_NOFILE}" 2>/dev/null || true

export PATH=/command:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin
