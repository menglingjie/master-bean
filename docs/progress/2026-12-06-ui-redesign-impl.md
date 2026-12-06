# 2026-12-06 UI 重构实现（P1–P6）

## 背景

按 `docs/design/2026-12-06-ui-redesign.md`（与用户 2026-12-06 讨论定稿，决策见 ADR-0005）实施，分 6 期小步提交，每期 `flutter analyze` + `flutter test` 全绿。

## 已完成

- **P1 设计系统 + 响应式外壳**（`8f0e23f`）：`lib/ui/theme.dart`（深蓝主色、语义色 ThemeExtension、4/8 间距、等宽数字排版、浅/深双主题）；外壳改 `LayoutBuilder` 响应式（<600 底部导航 / 600+ Rail）、文件操作收纳进溢出菜单、AppBar 标题=文件名+未保存圆点、FAB 横排。
- **P2 交易页**（`eb0c499`）：`transactions_page.dart`（收支概览卡、搜索框、月份 chips、按日分组列表、分类色点、语义金额）；`widgets/`（section_card / amount_text / empty_state）；`controller.summary()`。
- **P3 记账编辑器**（`9783456`）：`transaction_editor_page.dart`（compact 全屏页 / 中屏对话框；hero 金额卡双向联动、日历选择器、数字键盘、实时平衡徽标）；`llm_entry_dialog.dart` 重写为 compact 底部弹板（示例 chips + 未配置直达设置）。
- **P4 账户页**（`f7a6608`）：`accounts_page.dart`（按 资产/负债/权益/收入/支出 分组、余额复用 `controller.report`、已关闭归尾）；添加账户改模板 chips 网格；`controller.report` getter；修复 `AmountText` 负值重复负号。
- **P5 报表页**（`2e0d89b`）：净资产大卡、分区卡、收支占比条（手绘无依赖）、试算平衡状态卡，金额千分位。
- **P6 打磨**：设置页改自适应（`settings_page.dart`，compact 全屏 / 中屏对话框）；保存成功 SnackBar；宽屏内容限宽 960 居中；编辑账户对话框统一新风格；契约：暗色无硬编码色值。
- 提交时误纳入 `.opencode/` 与 Android 构建产物，已撤回并补 `.gitignore`。

## 验证

- `flutter analyze` 无问题；`flutter test` **18 项全过**（新增：响应式外壳、概览卡语义色、紧凑屏编辑器全链路、账户分组余额、负结余/负净资产防叠符号）。
- Linux release 构建通过（`flutter build linux --release`）。
- 视觉自测：headless 渲染快照核对 5 屏（紧凑浅色/深色、桌面、编辑器、报表），布局与语义色均符合设计稿（快照为环境无 CJK 字体下的 tofu 渲染，仅作结构核对，未作为 golden 提交，避免跨平台字体差异误报）。
- 新增 ADR-0005；README 里程碑更新。

## 用户反馈修复（2026-12-06 晚）

- 负结余/净资产出现 `--` 双负号：`AmountText` 的 tone 前缀与数字自身负号叠加。
  修复：带符号值（结余/净资产）经 `absAmounts()` 取绝对值，方向由 tone/颜色表达（`lib/ui/widgets/amount_text.dart` 新增 helper），两处调用（交易页概览、报表净资产大卡）同步修正，并补负值回归测试 2 项。
- 顺带修正：编辑器未选账户时平衡徽标显示"已平衡"（空 postings 被判平衡），改为"待填写"。

## 下一步 / 遗留

1. 实机目检：Linux 桌面 + Android 模拟器逐屏走查（亮/暗、手机/宽屏）。
2. 左滑删除 + SnackBar 撤销（需 controller 恢复能力）留待后续。
3. 日志开关接入 GUI 设置页（README 提到的既有计划项）。
4. v0.4.0 版本号与发布说明（用户择机）。