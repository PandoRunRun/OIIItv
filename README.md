# OIIItv (tvOS)

OIII Music 原生 Apple TV 客户端（SwiftUI），直连芒果国内 CDN 播放 4K 内容，支持原生硬解（`AVPlayer`）与软解兼容（`KSPlayer` / FFmpeg）双引擎切换、手机扫码配对登录、多机位直播切换与本地播放历史。

## 特性

- **双引擎播放器**：默认 `AVPlayer` 原生硬解（4K / HDR），异常编码自动回退 `KSPlayer` / FFmpeg 软解，也可在下滑信息栏随时手动切换
- **原生 tvOS 体验**：适配 tvOS 17~26（tvOS 26 自动启用原生 Liquid Glass 液态玻璃）、16:9 横版海报墙、焦点滚动标题、全圆角胶囊按钮
- **符合规范的播放交互**：标题通过 `externalMetadata` 原生显示在进度条上方；播放时有进度条先按返回隐藏进度条，再按退出；下滑呼出 Infuse 风格信息抽屉（封面、标题、时间、能量剩余、分辨率 / 码率 / 编码、引擎 / 机位切换）
- **扫码登录**：复用 OIII Music 账号体系（Device Code 扫码授权）
- **正片筛选与倒序**：影集详情默认筛选正片且最新更新排在最前，支持切换全部/最早
- **多机位直播与播放历史**：接入真实多视角直播接口，支持无直播空状态提示和本地历史续播
- **分层图标**：基于 `oiiitv.svg` 的 Apple tvOS 规范纯黑背景分层视差图标与 Top Shelf

---

## 软路由 / Linux 一键部署 atvloadly（7 天自动续签）

无需 Mac 长期开机，在软路由（OpenWrt / iStoreOS）或 Debian / Ubuntu / Alpine Linux 上运行一键脚本即可自动完成检查、安装 Docker 与 `avahi-daemon`、`dbus`、自动选择最大空闲挂载目录并启动 `atvloadly`（默认 `host` 网络、端口 `5533`）：

```bash
curl -fsSL https://raw.githubusercontent.com/PandoRunRun/OIIItv/main/scripts/install-atvloadly.sh | sh
```

自定义端口或数据目录：

```bash
curl -fsSL https://raw.githubusercontent.com/PandoRunRun/OIIItv/main/scripts/install-atvloadly.sh | SERVICE_PORT=5533 MOUNT_DIR=/opt/atvloadly sh
```

### 手动 Docker 部署

```bash
mkdir -p /opt/atvloadly
/etc/init.d/avahi-daemon enable
/etc/init.d/avahi-daemon start

docker run --security-opt seccomp:unconfined -d \
  --name=atvloadly \
  --restart=always \
  --network=host \
  -e SERVICE_PORT=5533 \
  -v /opt/atvloadly:/data \
  -v /var/run/dbus:/var/run/dbus \
  -v /var/run/avahi-daemon:/var/run/avahi-daemon \
  bitxeno/atvloadly:latest
```

---

## atvloadly 安装与自动续签教程

1. **打开管理页面**：浏览器访问 `http://<软路由IP>:5533`。
2. **添加 Apple ID**：右上角 **选项 → 帐号 → 添加帐号**，建议使用专门注册的免费 Apple ID 小号登录（按提示完成双重认证）。
3. **配对 Apple TV**：
   - 在 Apple TV 上打开 **设置 → 遥控器与设备 → 远程 App 与设备**。
   - 在 `atvloadly` 首页点击 **添加新设备**，选择你的 Apple TV 并输入电视屏幕上的 **6 位配对码**。
   - 配对成功后，首页「已连接设备」会显示 `已连接 · RPPairing`。
4. **安装 OIIItv**：
   - 首页点击你的 Apple TV 卡片进入安装页。
   - **方式 A（推荐，支持自动追踪更新）**：切到 **来源** → 选择 **GitHub** → 填入 `PandoRunRun/OIIItv` → 点击 **获取** → 勾选 **自动安装更新** → 点击 **安装**。
   - **方式 B（网络不稳定时）**：从 [Releases](https://github.com/PandoRunRun/OIIItv/releases) 下载 `OIIItv-unsigned.ipa`，在安装页选 **IPA 文件** 本地上传并点击 **安装**。
5. **自动续签**：安装完成后无需手动操作，`atvloadly` 会在 7 天免费证书到期前自动在后台重签并推送至 Apple TV。

### 常见问题

- **下载 GitHub Release 报 `local error: tls: bad record MAC`**：通常是软路由代理节点对 `release-assets.githubusercontent.com` 大文件偶发断流，重试一次、切换代理节点，或直接使用「方式 B」本地上传 `OIIItv-unsigned.ipa` 即可。
- **搜不到 Apple TV**：确认软路由与 Apple TV 在同一局域网网段，且宿主机 `avahi-daemon` 和 `dbus` 正常运行；容器使用 `--network=host`。

---

## 从源码构建（macOS）

```bash
brew install xcodegen
xcodegen generate
open AppleTVOne.xcodeproj
```

或在终端导出未签名真机 IPA：

```bash
xcodebuild -project AppleTVOne.xcodeproj -scheme AppleTVOne \
  -destination "generic/platform=tvOS" -configuration Release \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY="" build
```
