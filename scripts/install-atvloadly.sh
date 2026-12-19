#!/usr/bin/env sh
# OIIItv - atvloadly Soft-Router / Linux One-Click Installer
# Supports: OpenWrt / iStoreOS (opkg), Debian / Ubuntu (apt-get), Alpine (apk)
set -eu

SERVICE_PORT="${SERVICE_PORT:-5533}"
CONTAINER_NAME="${CONTAINER_NAME:-atvloadly}"
IMAGE="${IMAGE:-bitxeno/atvloadly:latest}"

say() { printf "\n[%s] %s\n" "OIIItv" "$1"; }
warn() { printf "\n[%s] WARN: %s\n" "OIIItv" "$1" >&2; }
die() { printf "\n[%s] ERROR: %s\n" "OIIItv" "$1" >&2; exit 1; }

if [ "$(id -u)" -ne 0 ]; then
  die "请使用 root 权限运行此脚本（例如: sudo sh $0）"
fi

# 1. Detect OS / package manager
OS_TYPE="linux"
if [ -f /etc/openwrt_release ]; then
  OS_TYPE="openwrt"
elif command -v apt-get >/dev/null 2>&1; then
  OS_TYPE="debian"
elif command -v apk >/dev/null 2>&1; then
  OS_TYPE="alpine"
fi
say "检测到系统类型: $OS_TYPE"

# 2. Check / install Docker
if ! command -v docker >/dev/null 2>&1; then
  say "未检测到 Docker，尝试自动安装..."
  case "$OS_TYPE" in
    openwrt)
      if command -v opkg >/dev/null 2>&1; then
        opkg update || true
        opkg install dockerd docker || warn "OpenWrt 自动安装 docker 失败，请先在后台软件源或 iStore 商店中安装 Docker。"
        if [ -x /etc/init.d/dockerd ]; then
          /etc/init.d/dockerd enable || true
          /etc/init.d/dockerd start || true
        fi
      fi
      ;;
    debian)
      apt-get update -y
      apt-get install -y curl ca-certificates
      curl -fsSL https://get.docker.com | sh
      if command -v systemctl >/dev/null 2>&1; then
        systemctl enable --now docker || true
      fi
      ;;
    alpine)
      apk add --no-cache docker docker-cli
      rc-update add docker boot 2>/dev/null || true
      service docker start 2>/dev/null || true
      ;;
    *)
      die "未检测到 Docker，且当前系统不支持自动安装，请先手动安装 Docker 后重试。"
      ;;
  esac
fi

command -v docker >/dev/null 2>&1 || die "Docker 未就绪，请先安装并启动 Docker。"
if ! docker info >/dev/null 2>&1; then
  if [ -x /etc/init.d/dockerd ]; then
    /etc/init.d/dockerd start || true
  elif command -v systemctl >/dev/null 2>&1; then
    systemctl start docker || true
  fi
  sleep 2
fi
docker info >/dev/null 2>&1 || die "Docker 守护进程未运行，请先启动 Docker 后重试。"
say "Docker 状态正常"

# 3. Check / install & start avahi-daemon + dbus (required for mDNS Apple TV discovery)
install_avahi() {
  case "$OS_TYPE" in
    openwrt)
      opkg update || true
      opkg install avahi-dbus-daemon dbus || true
      if [ -x /etc/init.d/dbus ]; then
        /etc/init.d/dbus enable || true
        /etc/init.d/dbus start || true
      fi
      if [ -x /etc/init.d/avahi-daemon ]; then
        /etc/init.d/avahi-daemon enable || true
        /etc/init.d/avahi-daemon start || true
      fi
      ;;
    debian)
      apt-get update -y
      apt-get install -y avahi-daemon dbus
      if command -v systemctl >/dev/null 2>&1; then
        systemctl enable --now dbus avahi-daemon || true
      fi
      ;;
    alpine)
      apk add --no-cache avahi dbus
      rc-update add dbus default 2>/dev/null || true
      rc-update add avahi-daemon default 2>/dev/null || true
      service dbus start 2>/dev/null || true
      service avahi-daemon start 2>/dev/null || true
      ;;
  esac
}

if [ ! -d /var/run/avahi-daemon ] || [ ! -d /var/run/dbus ]; then
  say "未检测到 /var/run/avahi-daemon 或 /var/run/dbus，正在自动安装并启动..."
  install_avahi
  sleep 2
fi

if [ ! -d /var/run/dbus ] || [ ! -d /var/run/avahi-daemon ]; then
  warn "仍未检测到 /var/run/dbus 或 /var/run/avahi-daemon，尝试创建目录后继续，但 Apple TV 自动发现可能异常。"
  mkdir -p /var/run/dbus /var/run/avahi-daemon
else
  say "avahi-daemon 与 dbus 已就绪"
fi

# 4. Auto-select persistent mount directory (largest free disk among common paths)
if [ -n "${MOUNT_DIR:-}" ]; then
  DATA_DIR="$MOUNT_DIR"
else
  BEST_PATH=""
  BEST_KB=0

  for candidate in /opt /mnt /volume1 /srv /data; do
    if [ -d "$candidate" ]; then
      # If /mnt, inspect first-level submounts (e.g. /mnt/sata1-1, /mnt/sda1)
      if [ "$candidate" = "/mnt" ]; then
        for sub in /mnt/*; do
          [ -d "$sub" ] || continue
          avail=$(df -Pk "$sub" 2>/dev/null | awk 'NR==2 {print $4}' || echo 0)
          case "$avail" in ''|*[!0-9]*) avail=0 ;; esac
          if [ "$avail" -gt "$BEST_KB" ]; then
            BEST_KB="$avail"
            BEST_PATH="$sub/atvloadly"
          fi
        done
      else
        avail=$(df -Pk "$candidate" 2>/dev/null | awk 'NR==2 {print $4}' || echo 0)
        case "$avail" in ''|*[!0-9]*) avail=0 ;; esac
        if [ "$avail" -gt "$BEST_KB" ]; then
          BEST_KB="$avail"
          BEST_PATH="$candidate/atvloadly"
        fi
      fi
    fi
  done

  if [ -z "$BEST_PATH" ]; then
    DATA_DIR="/opt/atvloadly"
  else
    DATA_DIR="$BEST_PATH"
  fi
fi

mkdir -p "$DATA_DIR"
say "数据持久化目录: $DATA_DIR"

# 5. Pull image & recreate container cleanly
say "正在拉取镜像 $IMAGE ..."
docker pull "$IMAGE"

if docker ps -a --format '{{.Names}}' | grep -qx "$CONTAINER_NAME"; then
  say "检测到已有容器 $CONTAINER_NAME，正在停止并重建..."
  docker rm -f "$CONTAINER_NAME" >/dev/null
fi

say "正在启动容器 $CONTAINER_NAME (host 网络, 端口 $SERVICE_PORT)..."
docker run --security-opt seccomp:unconfined -d \
  --name="$CONTAINER_NAME" \
  --restart=always \
  --network=host \
  -e SERVICE_PORT="$SERVICE_PORT" \
  -v "$DATA_DIR:/data" \
  -v /var/run/dbus:/var/run/dbus \
  -v /var/run/avahi-daemon:/var/run/avahi-daemon \
  "$IMAGE" >/dev/null

# 6. Detect router LAN IP for friendly output
LAN_IP=""
if command -v ip >/dev/null 2>&1; then
  LAN_IP=$(ip -4 route get 1.1.1.1 2>/dev/null | awk '{for (i=1;i<=NF;i++) if ($i=="src") {print $(i+1); exit}}' || true)
fi
if [ -z "$LAN_IP" ] && command -v hostname >/dev/null 2>&1; then
  LAN_IP=$(hostname -I 2>/dev/null | awk '{print $1}' || true)
fi
if [ -z "$LAN_IP" ]; then
  LAN_IP="<软路由IP>"
fi

say "部署完成"
printf "\n"
printf "  管理后台:  http://%s:%s\n" "$LAN_IP" "$SERVICE_PORT"
printf "  数据目录:  %s\n" "$DATA_DIR"
printf "  容器名称:  %s\n" "$CONTAINER_NAME"
printf "\n"
printf "下一步:\n"
printf "  1. 浏览器打开 http://%s:%s\n" "$LAN_IP" "$SERVICE_PORT"
printf "  2. 菜单 -> 选项 -> 帐号 -> 添加免费 Apple ID 小号\n"
printf "  3. Apple TV 打开 设置 -> 遥控器与设备 -> 远程 App 与设备\n"
printf "  4. 首页点击「添加新设备」完成 6 位配对码配对\n"
printf "  5. 点击已配对的 Apple TV -> 切到「来源」-> 选择 GitHub -> 填入 PandoRunRun/OIIItv -> 获取 -> 安装\n"
printf "     （如 GitHub 下载遇网络抖动，可下载 Release 中的 OIIItv-unsigned.ipa 用「IPA 文件」本地上传）\n"
printf "\n"
