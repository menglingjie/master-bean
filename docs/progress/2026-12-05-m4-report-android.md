# 2026-12-05 M4 报表 + Android

## 已完成

### 报表（core + GUI）

- core `lib/src/report.dart`：`LedgerReport.build(doc)` 按账户/货币累计余额（complex 跳过计数）；`linesUnder/totalUnder` 根账户聚合；`trialResiduals` 总差额、不平衡与 complex 计数；`negate()` 用于负债/收入正数展示
- 测试：余额、根账户合计、净资产（资产+负债代数和）、试算平衡、complex 计数（core 41 全绿）
- GUI `lib/ui/report_page.dart`：NavigationRail 新增"报表"，TabBar 资产负债/收支/试算平衡；账户显示账本别名
- UI 报表用例（tab 切换与合计断言）；修复"试算平衡"文本与 Tab 重名断言

### Android

- 配置路径：core 新增 `LlmConfig.configPathOverride`；`main()` 在 Android/iOS 用 path_provider 设置应用文档目录
- SAF 适配：`controller.openText(text, path)`；`_open()` 无本地路径时 `file.readAsBytes()` 读取；`_save()` 非 file scheme 时 `markSaved(null)`（下次仍走系统保存对话框，saveFile bytes 天然 SAF 兼容）
- CI 新增 `build-android` job：`flutter build apk --release --split-per-abi`，产出 `master_bean-android-arm64-v8a.apk`，release job 依赖改为 `[build, build-android]`

### 验证

- core 41 + CLI 9 + UI 8 = 58 测试全绿；三包 analyze 零问题

## 发布

- 版本 0.3.0+8，tag v0.3.0；CI run 47531740083 成功（含首次 Android 构建，一次通过）
- Release 8 个产物：三端 GUI + Android APK（16.8MB）+ 三端 CLI + SHA256SUMS
- 下载页：https://github.com/menglingjie/master-bean/releases/tag/v0.3.0

## 遗留

- Android 仅 arm64-v8a（armeabi-v7a/x86_64 模拟器未出包，可按需加）
- Android 实机验证待用户；SAF 下无"直接覆写原文件"，每次保存走系统对话框（移动端合理行为）
- 报表为全时间段，无月度/自定义区间筛选；无图表（M5 候选）
- CLI 暂无报表命令（core 已具备能力）
