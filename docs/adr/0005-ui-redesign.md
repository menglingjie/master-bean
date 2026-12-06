# ADR-0005：UI 重构（响应式 + 设计系统）

- 状态：已接受（2026-12-06 与用户讨论定稿，当日实现完成）
- 影响范围：`lib/ui/` 全部重写；`lib/main.dart`、`lib/ledger_controller.dart` 小改；`test/widget_test.dart` 同步改版；core/cli 零改动

## 背景

原有 UI 为桌面优先（`NavigationRail` + `AlertDialog` 表单），手机上被 rail 挤占宽度、AppBar 5 个图标溢出、交易列表需展开才见金额、编辑器一行四控件错乱；视觉只有默认 M3 种子色，无间距/字号体系与暗色适配。用户要求先设计后编码（设计稿：`docs/design/2026-12-06-ui-redesign.md`）。

## 决策

1. **Mobile-first 三档断点**：`<600` 紧凑屏（底部导航、单列、全屏录入）、`600–1023` 中屏（左侧 Rail、居中对话框）、`≥1024` 宽屏（Rail + 内容限宽 960 居中）。档位判定用 `LayoutBuilder`（约束变化即时可靠），不用 `MediaQuery.sizeOf`（调用点在布局切换期可能不准，且 widget 测试绑定不改写 `MediaQuery`）。
2. **底部导航 3 项**（交易/报表/账户），本月收支概览做交易页顶部卡片，不设独立概览页。
   - 补充（2026-12-06 晚，用户反馈）：概览卡 / 搜索框 / 月份 chips 三块收进工具条开关（默认收起，手风琴式互斥展开），时间筛选默认选中当前自然月。
3. **交易列表交互**：点行=编辑，行尾 ⋮ 菜单=编辑/删除（保留二次确认）；不选左滑删除（撤销需 controller 新增恢复能力，后续再说）。
4. **录入界面**：紧凑屏全屏页（大金额 hero 卡 + 底部固定操作栏 + 安全区），中/大屏居中对话框+遮罩；统一走路由，页面按自身宽度渲染形态。
5. **设计系统**（`lib/ui/theme.dart`）：深蓝金融风主色（`#1E40AF`）、语义色（收入绿/支出红/收入支出 token 走 `ThemeExtension`，因 `ColorScheme` 无对应角色）、4/8 间距栅格、两级高程（平铺卡片带描边 / 浮层）、金额一律等宽数字（`FontFeature.tabularFigures()`）与千分位、分类色点固定 6 色。
6. **暗色模式跟随系统**，全套 token 双值；UI 层禁止硬编码色值（仅对话框遮罩与 transparent 例外）。
7. **零新依赖**：占比条用手绘 `FractionallySizedBox`，图标继续 Material Icons，字体继续系统字体回退链。
8. **测试策略**：既有 widget 测试键（`add_txn`/`ai_entry`/`editor_*`/`llm_*`/`account_*`/`edit_account_*`/`delete_txn_confirm` 等）全部保留；依赖旧交互（ExpansionTile 展开、模板下拉）的用例随新交互改版。窄屏用例用 `setSurfaceSize` + `ensureVisible` 验证（注意：测试绑定只改渲染树约束，`MediaQuery` 不随之更新）。

## 备选与理由

- **4 项底部导航（独立概览页）**：信息架构更清晰，但多一个低价值页面；概览卡随月份筛选联动，体验已覆盖。
- **左滑删除**：主流记账 App 手势，但需要"撤销删除"能力（core 新增恢复），超出本次 UI 重构范围。
- **引入图表库（fl_chart 等）**：报表占比条用原生 `FractionallySizedBox` 已满足，省一个依赖。
- **主色沿用青绿**：与旧版差异小但用户明确选择深蓝金融风，以用户决策为准。

## 影响

- 改动集中在 `lib/ui/` 约 2800 行（新增 7 文件、删除 3 文件）。
- `LedgerController` 新增 `summary()`（月度收支汇总）与 `report` getter（各账户余额，复用 core `LedgerReport`），均为纯读取。
- 后续如需图表/同步等功能，直接基于本设计系统的 token 与组件扩展，不再引入平行风格。