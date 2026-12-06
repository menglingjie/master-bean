# 2026-12-06 Android / Apple 平台无法连接 LLM 服务修复

## 问题

Android release APK 在一句话记账时提示「无法连接 LLM 服务」。

## 原因

1. **Android**：Flutter 工程模板只在
   `android/app/src/debug/AndroidManifest.xml` 和
   `android/app/src/profile/AndroidManifest.xml` 中声明了 `INTERNET` 权限，
   `src/main/AndroidManifest.xml` 没有。debug 构建依赖 debug 清单合并，能联网；
   release APK 缺少该权限，所有 socket 连接都会失败。
2. **Android 明文 HTTP**：`LlmConfig` 允许配置 `http://` 的 OpenAI 兼容服务
   （如局域网 Ollama / LM Studio），而 Android 9+ 默认禁止明文 HTTP。
3. **macOS**：sandbox 开启但 entitlements 缺少
   `com.apple.security.network.client`，App 无法发起任何出站连接。
4. **iOS / macOS 局域网访问**：iOS 14+ / macOS 15+ 访问局域网设备需要本地网络
   权限说明；ATS 默认也不允许明文 HTTP。

## 已完成

- `android/app/src/main/AndroidManifest.xml`：
  - 新增 `<uses-permission android:name="android.permission.INTERNET"/>`；
  - `application` 增加 `android:usesCleartextTraffic="true"`，支持用户自建的 http
    LLM 端点（注释说明原因）。
- `ios/Runner/Info.plist`、`macos/Runner/Info.plist`：
  - `NSAppTransportSecurity` → `NSAllowsLocalNetworking = true`，仅放开局域网
    明文 HTTP，公网仍强制 HTTPS（`NSAllowsArbitraryLoads` 不常开，避免放宽全部）；
  - `NSLocalNetworkUsageDescription`，用于局域网 LLM 服务的系统授权提示。
- `macos/Runner/DebugProfile.entitlements`、`Release.entitlements`：
  增加 `com.apple.security.network.client = true`（sandbox 出站网络必需）。

## 验证

- `flutter build apk --release` 成功（52.3MB），合并清单
  `build/app/intermediates/merged_manifests/release/.../AndroidManifest.xml` 已确认
  包含 `INTERNET` 权限与 `usesCleartextTraffic="true"`。
- 四个 plist / entitlements 文件用 `plistlib` 解析通过，键值正确。
- `flutter analyze` 零问题。
- 无 Dart 代码改动，`flutter analyze` 与既有测试不受影响。

## 遗留

- iOS / macOS 改动需在 macOS CI 或真机验证：局域网 Ollama 首次连接应弹出
  本地网络授权。
- 需用户用 release APK 实机验证 LLM 连接。
