# ADR-0026: iOS 账本通过 UIDocumentPicker 原地读写与安全作用域书签恢复

- 日期：2026-12-28
- 状态：已接受

## 背景

- iOS 端此前与桌面端共用 `file_picker` / `dart:io` 路径。`file_picker 13.4.1`
  （`file_picker_darwin 2.5.2`）在 iOS 以 `asCopy: true` 打开/保存文档，选中的文件会被复制或移动到应用临时目录，`PlatformFile.path` 是沙箱副本路径。
- 自动保存与手动保存只写副本，Working Copy 等 Files 文件提供方中的原文档不会变化；重新打开还会被旧内容覆盖，无法配合 Git 同步。
- iOS 系统本身支持其他应用通过文件选择器原地编辑 Working Copy 仓库中的文件（open-in-place + security-scoped bookmark）。

## 决策

1. 新增 iOS 原生 MethodChannel `LedgerFileChannel`（与 Android SAF 共用
   `io.github.menglingjie.master_bean/ledger_file` 通道名，方法 `open` / `read` / `write` / `saveAs`）：
   - 打开：`UIDocumentPickerViewController(forOpeningContentTypes: [.data], asCopy: false)`
     原地选择，读取后生成 security-scoped bookmark（`.minimalBookmark`，base64）。
   - 保存：解析书签并取得安全作用域访问，通过 `NSFileCoordinator`
     （`.forReplacing` + 原子写）覆盖原文档。
   - 另存为：导出临时文件到系统导出选择器（`forExporting`），对目标文档生成新书签并切换后续保存目标。
   - 书签失效（stale）时在读取阶段重建并回传。
2. `LedgerController` 新增 `iosBookmark` 字段，与 `contentUri`（Android SAF）、`filePath`（桌面）并列互斥；`LastLedgerLocation` / `last_ledger.json` 持久化 `iosBookmark`，启动时通过该通道恢复最近账本。
3. iOS 打开/保存/自动保存改走该通道，不再使用 `file_picker`。App 回到前台时通过书签重新读取文档：
   - 内容未变但书签刷新时静默更新书签；
   - 内容被其他应用（如 Working Copy pull）修改且本地无未保存改动时自动重新加载并提示；
   - 本地有未保存改动时只提示、不自动覆盖。
4. `Info.plist` 增加 `LSSupportsOpeningDocumentsInPlace` 与 `UTImportedTypeDeclarations`（声明 `.bean` / `.beancount` 为 `public.plain-text` 导入类型）。不开启 `UIFileSharingEnabled`，避免暴露应用 Documents 中的 `config.json`（含 API Key）与日志。
5. 保留 Android SAF、桌面 `file_picker` / `dart:io` 逻辑不变。
6. `.github/workflows/release.yml` 新增 macOS 构建任务，产出未签名
   `master_bean-ios-arm64-unsigned.ipa` 随 Release 发布；签名与安装由用户自行使用 Xcode / Sideloadly / AltStore 完成。

## 后果

- 在 iOS 上通过 Files 的 Working Copy 位置打开 `.bean` 后可原地读写；Working Copy 能感知文件修改并提交推送；电脑端 push/pull 后回到 MasterBean 前台即可重新加载。
- 自动保存/手动保存失败（如文件提供方只读、书签失效）仍会保留未保存标记并提示保存失败，不再假报成功。
- 前台刷新按文档全文对比，账本较大时回前台会读取整个文件；当前文本账本规模可接受。
- iOS 原生通道及 Swift 代码无法在 Linux CI 编译验证，需在 macOS/真机验证；CI 已构建未签名 IPA，但不包含 Apple 签名、TestFlight 或 App Store 发布。
