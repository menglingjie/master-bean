# 2026-12-06 开发环境安装

## 背景

本机此前仅有 git 与系统 gh，无 Flutter/Dart SDK，`~/sdk/flutter` 不存在，导致 `flutter test` / `flutter analyze` / Android 构建均无法运行（见 `2026-12-06-android-open-bean.md` 遗留问题）。

## 已完成

- 安装 Flutter **3.50.1 stable**（CI 固定版本，与 AGENTS.md 一致）到 `~/sdk/flutter`，自带 Dart **3.14.0**（满足三个 package 的 `sdk: ^3.14.0` 约束）、DevTools 2.61.0。
  - SDK 包经 `storage.flutter-io.cn` 镜像下载（Google 源仅 ~150KB/s，镜像 7MB/s），SHA256 校验通过：`4ad17fc8…cdb92678`。
- `~/.bashrc` 增加 `FLUTTER_STORAGE_BASE_URL=https://storage.flutter-io.cn`（仅影响 Flutter 工具/SDK 制品下载，不改写 pubspec.lock）。
  - 未设置 `PUB_HOSTED_URL`：镜像 URL 会写入已提交的 `pubspec.lock`/`packages/cli/pubspec.lock`，造成工作区噪音；pub 包解析仍走默认 pub.dev（实测可用）。缓存已由镜像预热，后续取包快。
- 三个 package 依赖解析完成（root `flutter pub get`；`packages/core`、`packages/cli` `dart pub get`），lock 文件与已提交版本**完全一致**，工作区未新增改动。
- `flutter precache --linux`：Linux 桌面引擎构件预下载完成。
- 用户执行 `sudo apt install clang cmake ninja-build pkg-config libgtk-3-dev libblkid-dev liblzma-dev` 后，`flutter doctor` 的 Linux toolchain 转 ✓。
- `flutter build linux --release` 成功：`build/linux/x64/release/bundle/master_bean`，桌面目标端到端可用。
- 验证（全部通过）：
  - `packages/core`：`dart analyze` 无问题，43 测试全过；
  - `packages/cli`：`dart analyze` 无问题，9 测试全过；
  - 根工程：`flutter analyze` 仅 1 个 info（`lib/ui/ledger_home_page.dart` 多余 `dart:typed_data` import，属在改文件，未动）；`flutter test` 12 测试全过。合计 64 测试。

## 环境状态（flutter doctor）

- Flutter 3.50.1 / Dart 3.14.0 ✓（未入 PATH，按 AGENTS.md 约定用 `~/sdk/flutter/bin/flutter` 全路径调用）
- Linux 桌面工具链 ✓（clang/cmake/ninja/GTK 等已由用户 apt 安装，release 构建验证通过）
- Android 工具链 ✗：`/usr/lib/android-sdk` 只有 platform-tools，缺 cmdline-tools/platforms/build-tools；Java 17 已有。经用户确认暂不安装。
- Chrome ✓（Web 目标可用）
- PATH 提示（flutter/dart not on path）为 AGENTS.md 约定行为，有意忽略。

## 下一步

1. 环境本身已完备（桌面目标）。可直接 `flutter run -d linux`、`flutter test`、`flutter analyze`。
2. Android SDK：经确认**暂不安装**（AGENTS.md 环境约定只列 Flutter/Dart/gh）。待需要构建 APK 时再装 cmdline-tools + platforms + build-tools 到 `~/sdk/android-sdk`。
3. 修复 `ledger_home_page.dart` 的 `unnecessary_import` info（用户在手改动中）。
4. 在具备环境的前提下继续 `2026-12-06-android-open-bean.md` 的下一步：Android 打开账真实机验证。

## 遗留问题

- `flutter --version` 首次运行时会 `git fetch` GitHub 检查更新，国内网络可能失败（RPC failed），仅提示、不影响使用；每日一次的版本检查同样。
- iOS 目标需 macOS 机器，本机不涉及。