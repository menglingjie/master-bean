# 2026-12-06 Android 无法选择 .bean 文件修复

## 问题

Android 可以保存 `.bean` 账本，但重新打开时文件在系统选择器中置灰，无法选择。

## 原因

`android_file_picker 2.2.2` 会把 `FileType.custom` 的扩展名转换为 MIME 类型。设备的 `MimeTypeMap` 不认识 `.bean` 和 `.beancount`，插件会跳过它们；由于同时配置了 `.txt`，最终只按 `text/plain` 过滤。保存未知扩展名时插件使用 `*/*`，文件提供方不一定将其报告为 `text/plain`，因此已保存的 `.bean` 会被置灰。

## 已完成

- `lib/ui/ledger_home_page.dart`：Android 打开账本改用 `FileType.any`，不再依赖系统对自定义扩展名的 MIME 推断；其他平台保留原扩展名过滤。
- Android 选中文件后按扩展名校验，仅接受 `.bean`、`.beancount`、`.txt`，不区分大小写；其他文件显示错误提示。
- `test/widget_test.dart`：新增账本文件扩展名大小写与非法文件测试。

## 验证

- 已核对 `android_file_picker 2.2.2` 原生实现，确认上述过滤行为。
- `git diff --check` 通过。
- 本机文档所述 `~/sdk/flutter/bin/flutter` 不存在，且 PATH 中无 Flutter/Dart，暂无法运行 `flutter test`、`flutter analyze` 和 Android 构建。

## 下一步

- 在具备 Flutter SDK 的环境运行 UI 测试与静态检查，并构建 Android APK 实机验证保存后可重新选择打开。
