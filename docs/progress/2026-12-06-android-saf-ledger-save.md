# 2026-12-06 Android 保存交易后原账本未更新修复

## 问题

Android 上打开一个 `.bean` 账本，新增交易并点「保存」后提示「已保存」；重新打开应用、再次选择同一个账本时，新交易不存在。

## 原因

`file_picker 13.4.1` 在 Android 默认把选中文件复制到应用缓存，`PlatformFile.path` 返回缓存副本路径（不是 `null`）。应用据此：

1. `controller.open(path)` 读取缓存副本；
2. 保存时 `File(path).writeAsStringSync()` 只写缓存副本；
3. 用户选中的原 SAF 文档（`content://`）从未被修改，界面却因为缓存写入成功而提示「已保存」。

缓存被清理或重新选择原文件时，缓存副本重新由旧内容生成，于是交易看起来丢失。

## 已完成

- 新增 `lib/android_ledger_file.dart`：MethodChannel 客户端，负责 Android SAF 文档的打开、另存为与覆盖写入。
- `android/.../MainActivity.kt`：
  - `ACTION_OPEN_DOCUMENT` 申请读/写/可持久化权限，读取选中文档内容；
  - `ACTION_CREATE_DOCUMENT` 支持另存为；
  - `ContentResolver.openOutputStream(uri, "wt")` 覆盖写回原文档，失败时明确报错；
  - 记录 `OpenableColumns.DISPLAY_NAME` 供标题栏显示。
- `lib/ledger_controller.dart`：新增 `contentUri`、`displayName`；`openText`、`markSaved` 支持 SAF 目标；新建账本和本地保存会清空 SAF 状态。
- `lib/ui/ledger_home_page.dart`：
  - Android 打开走原生 SAF 通道，不再使用缓存路径；
  - 保存时若有 `contentUri` 则覆盖写回原文档；
  - Android 另存为走 `ACTION_CREATE_DOCUMENT`，并切换后续保存目标；
  - 标题栏在无本地路径时显示 SAF 文档名。
- `test/ledger_controller_test.dart`：覆盖 SAF 目标设置、打开本地文件清空、新建账本清空、`markSaved` 同步。
- `docs/adr/0007-android-saf-ledger-io.md`：记录决策与影响。

## 验证

- `flutter analyze`：零问题。
- `flutter test`：全部通过（含新增 4 个 controller 用例）。
- `flutter build apk --debug`：构建成功，Kotlin 原生通道编译通过。

## 遗留

- 需用户用 Android 真机验证：打开账本 → 记账 → 保存 → 杀掉应用 → 重新打开同一账本，交易应存在。
- 只读文档或云盘提供方不支持写入时会显示「保存失败」，这是预期行为。
- iOS 仍使用 `file_picker` 临时路径，可能存在同类问题，需后续单独修复。
