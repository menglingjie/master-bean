# ADR-0019: 投资期初持仓入口收敛到持仓调整对话框

- 日期：2026-12-23
- 状态：已接受
- 关联：延续 ADR-0009 §11（期初持仓）、ADR-0017（投资持仓调整）、ADR-0015（投资账户生命周期）

## 背景

投资持仓设置此前有三处入口：

- 投资页底部「初始化已有持仓」：打开 `InvestmentEditorPage` 的 initialize 模式，
  可新建平台/证券并录入一个期初批次；
- 持仓菜单「补记期初批次」：同一 initialize 模式，对已有持仓再追加一个期初批次；
- 账户页/持仓菜单/详情页「调整份额/成本」：打开 `InvestmentAdjustmentDialog`，
  空账户自动显示「设置期初持仓」，已有持仓则对账重建目标批次。

问题：

- 对已存在的空证券账户，投资页初始化与持仓调整对话框的期初分支效果等价，入口重复；
- `planInitialPosition` 不检查已有持仓，对已初始化的证券再次执行会直接追加份额造成重复，
  而 `InvestmentEditorPage` 与 `InvestmentAdjustmentDialog` 各自维护了一套期初表单与
  校验、预览逻辑；
- 多批次期初初始化并非高频需求，却增加了两个入口和三处交互路径的认知与维护成本。

## 决策

1. **移除独立的期初初始化入口与实现**：
   - 删除投资页底部「初始化已有持仓」按钮；
   - 删除持仓菜单「补记期初批次」项；
   - 删除 `InvestmentEditorAction.initialize` 及 `InvestmentEditorPage` 的 initialize 模式，
     编辑器只保留买入/卖出；
   - 删除 core 的 `InitialPositionPlan`、`planInitialPosition`、`buildInitialPosition`
     及其专用测试；原「期初批次参与后续 FIFO 卖出」覆盖迁移到
     `planInvestmentAdjustment` 期初测试。
2. **统一到期初/持仓调整对话框**：
   - 所有期初和持仓设置统一走 `InvestmentAdjustmentDialog` +
     `LedgerController.adjustInvestmentPosition` + `planInvestmentAdjustment`；
   - 空证券账户从账户页平台「管理子账户」的调整入口进入时，对话框自动识别
     `isOpening` 并显示「设置期初持仓」，对方为 `Equity:Opening-Balances`；
   - 已有持仓时继续走「持仓调整（对账）」，平旧批次重建目标批次，差额走
     `Equity:Balance-Adjustments`。
3. **账户创建与期初设置解耦**：
   - 新建投资平台、平台现金、证券账户继续使用账户页「+」下的专用入口；
   - 空账户建立后可随时从账户页子账户管理进入持仓调整，或通过买入建立持仓；
   - 收紧用户文案与余额调整错误提示，明确期初持仓由账户页「持仓调整」设置。
4. **兼容性**：
   - 账本格式、账户路径与既有期初交易保持不变；
   - 已有持仓的份额/成本仍可随时通过持仓调整修正；但不再支持在同一账户手工追加
     多个不同取得日期/成本的期初批次，一次调整会合并为一个目标批次。

## 理由

- 单一入口避免用户把「初始化」误当成「重新设置」，防止重复记账份额；
- 期初与对账共享同一套校验、预览、权益账户选择和交易构造，减少两套实现长期漂移；
- 仍保留显式交易作为唯一事实来源与 FIFO 可卖批次，不降低账本与 beancount 兼容性；
- 新建账户已有独立入口，删除原初始化按钮不造成创建能力缺口。

## 后果

- 删除 `InvestmentEditorAction.initialize`、初始化表单与独立预览分支；
- 删除 core `planInitialPosition` / `buildInitialPosition` 公开函数，后续如需批量导入
  多个期初批次可再单独设计结构化导入，不恢复双入口表单；
- 使用旧期初交易或 `Equity:Opening-Balances` 的既有账本继续可读可编辑；
- 相关 GUI、core 测试和 ADR-0009 §11、ADR-0017 补充说明同步更新。
