# AppleTVOne (tvOS)

原生 SwiftUI Apple TV 客户端，直连芒果国内 CDN 拉取 4K 流，支持原生硬解 (`AVPlayer`) 与软解兼容 (`KSPlayer` / FFmpeg) 双引擎切换，并通过手机扫码对接 `applemusic.one` Better Auth 会话。

## 生成工程并运行

1. 安装 Xcode（含 tvOS 平台组件）
2. 安装 XcodeGen（可选，推荐）：
   ```bash
   brew install xcodegen
   cd apps/tvos
   xcodegen generate
   open AppleTVOne.xcodeproj
   ```
3. 在 Xcode -> Signing & Capabilities 中选择你的 Apple ID Team，并在 Apple TV 上信任/运行。

## 液态玻璃适配

项目使用原生 SwiftUI `TabView`、`NavigationStack` 与 `Material` / `glassEffect`（在 tvOS 26 SDK 编译时自动启用原生 Liquid Glass 外观，tvOS 17/18 自动回退到系统毛玻璃材质）。
