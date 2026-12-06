# ADR-0007: Android 账本通过 SAF content URI 读写

- 日期：2026-12-06
- 状态：已接受

## 背景

Android 上打开 `.bean` 账本、记账并点「保存」后提示成功，但重新打开原文件时看不到新交易。

`file_picker 13.4.1` 在 Android 默认 `copyToCache: true`：选中的文件会先复制到应用缓存，`PlatformFile.path` 返回的是缓存副本路径。应用把这个路径当成账本原文件：

- 打开时读的是缓存副本；
- 保存时写入的也是缓存副本；
- 原文件（`content://` SAF 文档）从未被修改；
- 缓存被清理或重新选择原文件后，缓存副本重新由旧内容生成，交易看起来「消失」了。

即使走 `FilePicker.saveFile`，插件也只返回被截断的 content URI path，无法据此覆盖原文档，只会在新位置另存一份，界面仍会提示保存成功。

## 决策

1. Android 打开/保存账本不再使用 `file_picker` 的缓存路径，改为通过应用原生 MethodChannel 直接操作 SAF 文档。
   - 打开：`ACTION_OPEN_DOCUMENT`，申请读 + 写 + 可持久化授权，读取 `content://` 内容。
   - 保存：`ContentResolver.openOutputStream(uri, "wt")` 覆盖写回用户选中的原文档。
   - 另存为：`ACTION_CREATE_DOCUMENT`，写入用户指定的新文档，并把后续保存目标切换到该文档。
2. 账本状态新增 `contentUri` 与 `displayName`：前者是保存目标，后者用于标题栏；`filePath` 仍只表示真正的本地文件路径。
3. 新建账本、打开本地文件或本地保存时清空 SAF 目标，避免误写回上一个文档。
4. 桌面端与 iOS 继续使用原有 `file_picker` / `dart:io` 路径；本次不改动其行为。

## 后果

- Android 保存成功即代表原 `content://` 文档已写入；写入失败（只读文档、提供方不支持写）会显示「保存失败」，不再假报成功。
- 首次打开账本时系统文件选择器仍无法按 `.bean` 扩展名过滤，保持「选中后按扩展名校验」的方案。
- iOS 可能同样存在「写入临时副本而非原文档」的问题，需后续用 `UIDocumentPicker` + security-scoped URL 单独修复。
- 原生通道未覆盖 Android 进程在文件选择期间被系统回收后的恢复场景（`file_picker` 的 lost-data 机制未复用）；用户重新打开应用后可再次选择文件。
