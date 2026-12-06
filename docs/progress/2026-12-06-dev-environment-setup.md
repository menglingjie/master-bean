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

## Android 工具链补充

按用户要求补装 Android 开发环境，所有大文件均使用国内镜像：

- Android SDK 安装到 `~/sdk/android-sdk`，包含 command-line tools **24.0**、platform-tools **37.0.3**、platform **android-36**、build-tools **36.0.0**、NDK **28.2.13676358**（匹配 Flutter 3.50.1 默认版本）；Gradle 构建时另自动补齐 platform **android-35** 与 CMake **3.22.1**。
- SDK 组件经腾讯云镜像 `https://mirrors.cloud.tencent.com/AndroidSDK/` 下载，command-line tools SHA1 校验通过：`004febf4fc1c08a429c3a8bb9811ce5b48c69652`。
- `~/bin/android`、`~/bin/sdkmanager` 增加镜像包装器，后续安装/升级 SDK 组件仍走腾讯云；`~/.bashrc`、`~/.profile` 增加 `ANDROID_HOME`、`ANDROID_SDK_ROOT`、`SDK_TEST_BASE_URL` 与相关 PATH。
- `flutter config --android-sdk ~/sdk/android-sdk` 已持久化 Flutter 使用的 SDK 路径；SDK licenses 已接受。
- Gradle **9.5.0** 发行包经腾讯云镜像下载并预热 wrapper 缓存；`~/.gradle/init.d/domestic-mirrors.gradle` 将 Google Maven / Maven Central / Gradle Plugin Portal 重定向到阿里云镜像，Flutter 构件重定向到 `storage.flutter-io.cn`。
- `flutter build apk --debug` 成功，产物为 `build/app/outputs/flutter-apk/app-debug.apk`（约 159MB），Android 构建链路端到端可用。
- 验证结果：
  - `flutter doctor -v`：Android toolchain ✓（SDK 36.0.0、platform android-36、build-tools 36.0.0、licenses accepted）；
  - `packages/core` 43 测试、`packages/cli` 9 测试全部通过；
  - 根工程 `flutter test` 有 2 个交易编辑器交互用例失败，原因是同时进行的 P3 全屏交易编辑器重构改变了旧测试的点击层级，与 Android 环境安装无关；其余用例通过。

## 环境状态（flutter doctor）

- Flutter 3.50.1 / Dart 3.14.0 ✓（未入 PATH，按 AGENTS.md 约定用 `~/sdk/flutter/bin/flutter` 全路径调用）
- Linux 桌面工具链 ✓（clang/cmake/ninja/GTK 等已由用户 apt 安装，release 构建验证通过）
- Android 工具链 ✓：`~/sdk/android-sdk`，SDK 36.0.0 / platform android-36 / build-tools 36.0.0 / NDK 28.2.13676358，licenses accepted，APK 构建验证通过。
- Chrome ✓（Web 目标可用）
- PATH 提示（flutter/dart not on path）为 AGENTS.md 约定行为，有意忽略。

## 下一步

1. 桌面与 Android 构建环境均已完备。可直接运行 `flutter run -d linux`、`flutter build apk`，或在 `flutter doctor --android-licenses` 后连接真机调试。
2. 继续完成正在进行的 P3 交易编辑器重构，并同步调整 `test/widget_test.dart` 中旧版弹窗交互的 2 个失败用例。
3. 在具备环境的前提下继续 `2026-12-06-android-open-bean.md` 的下一步：Android 打开账真实机验证。

## 遗留问题

- `flutter --version` 首次运行时会 `git fetch` GitHub 检查更新，国内网络可能失败（RPC failed），仅提示、不影响使用；每日一次的版本检查同样。
- 系统 apt 包 `/usr/lib/android-sdk/platform-tools/adb` 与 SDK 内 adb 并存，`flutter doctor` 会提示 multiple adb binaries；当前 PATH 优先使用 `~/sdk/android-sdk` 版本，不影响构建。
- 未安装 Android Emulator 与系统镜像；当前可通过 USB 真机调试，如需模拟器再单独安装。
- iOS 目标需 macOS 机器，本机不涉及。