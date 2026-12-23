# ADR-0020：投资分红按证券归属与累计收益

- 日期：2026-12-23
- 状态：已接受
- 关联：补充 ADR-0009 §5/§9；延续 ADR-0002 的 beancount 子集

## 背景

原有分红交易只写入汇总账户 `Income:Investments:Dividends`：

```beancount
2026-03-01 * "现金分红 贵州茅台"
  Assets:Investments:HTZQ:Cash  500.00 CNY
  Income:Investments:Dividends  -500.00 CNY
```

投资报表也只能按货币汇总 `dividends` 与 `realizedGain`，无法回答“哪只股票/基金分了多少”。
同时估值只看 `持仓市值 - 成本`：除息日价格回落会显示为浮亏，而现金分红在汇总里
与具体证券脱节，用户会误以为该证券没有收益甚至亏损。

## 决策

1. **分红收入按证券建子账户**
   - 约定路径：`Income:Investments:Dividends:<commodity>`，例如
     `Income:Investments:Dividends:SH-600519`、`Income:Investments:Dividends:FUND-110020`。
   - core 提供 `dividendIncomeAccountFor(commodity)` 与 `dividendCommodityForAccount(account)`。
   - 分红专用表单始终写入按证券子账户；`addTransaction(..., withInvestmentAccounts: true)`
     在同一写操作内自动补建对应 `open` 账户，名称优先用证券名（如“分红收入 贵州茅台”）。
   - 既有账本中的汇总账户 `Income:Investments:Dividends` 继续有效并计入总分红，
     但无法归属到具体证券；纯子账户路径或同一交易内仅有一只证券的 posting
     （如红利再投、带显式收益的卖出）可归属到该 commodity。

2. **按证券归集分红与已实现盈亏**
   - `InvestmentReport` 新增 `dividendsByCommodity` / `realizedGainByCommodity`，
     同时保留原有按货币汇总的 `dividends` / `realizedGain`，避免破坏既有报表与汇总。
   - 显式收益 posting 仍可写在 `Income:Investments:Gains`，交易内只有一只证券时按该
     证券归属；`Income:Investments:Gains:<commodity>` 子账户也支持直接归属。
   - 红冲/冲减沿用 posting 方向，按证券归属同步冲减。

3. **证券累计收益口径**
   - 证券累计收益 = 浮动盈亏 + 已实现盈亏 + 累计分红（按货币分列，不折算汇率）。
   - 投资页汇总新增“累计收益”；证券详情页展示累计分红、已实现盈亏与累计收益，
     并提示除息导致的价格回落不是亏损。
   - 同一 commodity 在多个平台持有时，累计分红与已实现盈亏按证券汇总展示；
     浮动盈亏仍按证券账户展示。

## 理由

- 子账户是原生 beancount 账户结构，fava 可直接查看，且无需给交易引入新的元数据语法。
- 汇总账户与按证券子账户并存，旧账本零迁移；统计层既保留全局汇总，也能下钻到证券。
- 分红不是成本调整：维持 FIFO 成本批次不变，只通过累计收益还原真实回报，避免破坏
  beancount 成本语义与卖出已实现盈亏计算。

## 后果

- 新分红会多一个 `Income:Investments:Dividends:<commodity>` 账户，账户页/报表中按
  证券可见；旧账本已有分红仍归入总分红但不显示证券归属，需手工迁移才能按证券统计。
- 同一证券跨平台时，当前无法区分现金分红来自哪个平台；如需平台级归属，后续可扩展
  交易/凭证元数据或平台分红子账户，不改变本 ADR 的证券级口径。
