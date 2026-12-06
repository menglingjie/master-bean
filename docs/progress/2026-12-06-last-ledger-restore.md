# 2026-12-06 启动时自动恢复上次账本

## 需求

记录上次打开/编辑的账本；应用再次启动时自动打开该账本，无需用户再次选择文件。

## 已完成

- 新增 `lib/ledger_session.dart`：
  - `LastLedgerStore` 将账本位置保存到 `~/.master_bean/last_ledger.json`；Windows 使用 `%USERPROFILE%\.master_bean\last_ledger.json`，移动端使用应用文档目录。
  - 本地账本记录绝对路径；Android SAF 账本记录 `content://` URI 与显示名。
  - `LedgerSession` 监听账本控制器：打开、切换、保存或新建账本时同步更新记录；仅位置变化时写盘，避免每次记账都重复写状态文件。
  - 启动时恢复上次账本；文件缺失、损坏或无权限时不让应用崩溃，并通过 SnackBar 提示失败原因，保留记录以便用户改选账本。
- `lib/main.dart` 启动流程接入会话恢复；桌面端恢复本地路径，Android 通过 SAF 的持久授权重新读取 `content://` 文档。
- `lib/android_ledger_file.dart` 新增按已知 URI 读取账本的平台通道调用，与 Android 原生 `read` 方法对接。
- `test/ledger_session_test.dart` 新增 6 项测试：本地账本恢复、切换账本、新建后清除、文件缺失降级、URI 账本恢复、状态文件损坏降级。
- README 特性列表补充“会话恢复”。

## 验证

- `flutter analyze`：无问题。
- `flutter test`：45 项全部通过。
- `flutter test test/ledger_session_test.dart`：6 项全部通过。
- core `dart test`：58 项全部通过；CLI `dart test`：9 项全部通过。
- `flutter build apk --debug`：构建成功，产出 `build/app/outputs/flutter-apk/app-debug.apk`。

## 遗留 / 下一步

- Android 真机需验证：应用完全退出后重新启动，系统仍保留 SAF 读取授权并能恢复原账本；文件被删除或移动时应显示错误且不崩溃。
- iOS 文件提供方目前可能只返回内容、不返回可持久化路径，暂不支持自动恢复该类账本；后续需补原生文档授权通道。
