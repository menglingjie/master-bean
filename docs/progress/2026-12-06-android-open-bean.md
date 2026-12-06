# 2026-12-06 Android 无法选择 .bean 文件修复

## 问题

Android 可以保存 `.bean` 账本，但重新打开时文件在系统选择器中置灰，无法选择。

## 原因

`android_file_picker 2.2.2` 会把 `FileType.custom` 的扩展名转换为 MIME 类型。设备的 `MimeTypeMap` 不认识 `.bean` 和 `.beancount`，插件会跳过它们；由于同时配置了 `.txt`，最终只按 `text/plain` 过滤。保存未知扩展名时插件使用 `*/*`，文件提供方不一定将其报告为 `text/plain`，因此已保存的 `.bean` 会被置灰。

## 已完成

- `lib/ui/ledger_home_page.dart`：Android 打开账本改用 `FileType.any`，不再依赖系统对自定义扩展名的 MIME 推断；其他平台保留原扩展名过滤。
- Android 选中文件后按扩展名校验，仅接受 `.bean`、`.beancount`、`.txt`，不区分大小写；其他文件显示错误提示。
- `test/widget_test.dart`：新增账本文件扩展名大小写与非法文件测试。
- Android Gradle 增加 Google 官方 Maven Central 镜像，解决 CI 连续两次因 Central HTTP 429 限流导致的 APK 构建失败。

## 验证

- 已核对 `android_file_picker 2.2.2` 原生实现，确认上述过滤行为。
- 本机 `flutter analyze` 零问题，UI 12 个测试全绿。
- Release CI 强制测试通过（core 43 + CLI 9 + UI 12 = 64），静态检查零问题。
- 三桌面端、Android APK 与 Release 任务全部成功；实机选择文件仍待用户验证。

## 发布

- 版本 0.3.2+10，tag `v0.3.2`，发布提交 `ca970a1ddac10bc1a2e262d761a048cf8d19f4af`。
- CI run 47606935476 成功；Release 8 个产物齐全（含 Android APK 与 SHA256SUMS）。
- 下载页：https://github.com/menglingjie/master-bean/releases/tag/v0.3.2
