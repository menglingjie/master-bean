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

1. **分红收入按证券账户（平台 + 证券）建子账户**
   - 约定路径：`Income:Investments:Dividends:<broker>:<commodity>`，例如
     `Income:Investments:Dividends:HTZQ:SH-600519`、
     `Income:Investments:Dividends:ALIPAY:FUND-005827`；非标准平台路径用扁平化路径段
     （如 `Assets-Broker-HTZQ`），避免不同父路径下的同代码平台共用分红账户。
   - core 提供 `dividendIncomeAccountFor(commodity, brokerAccount: ...)`、
     `dividendCommodityForAccount(account)` 与 `dividendBrokerComponentForAccount(account)`；
     不传平台时退化为按证券子账户 `Dividends:<commodity>`，供无平台上下文的调用方使用。
   - 分红专用表单始终写入当前持仓所属平台的子账户；`addTransaction(..., withInvestmentAccounts: true)`
     在同一写操作内自动补建对应 `open` 账户，名称包含证券名与平台名。
   - 既有账本中的汇总账户 `Income:Investments:Dividends` 继续有效并计入总分红，
     但无法归属到具体证券/账户；仅有按证券子账户 `Dividends:<commodity>` 的旧记录
     仍可归属到证券维度，且仅当该证券只在一个账户持有时才会落到该账户详情。

2. **按证券与证券账户双层归集分红和已实现盈亏**
   - `InvestmentReport` 新增：
     - `dividendsByCommodity` / `realizedGainByCommodity`：跨平台按证券汇总；
     - `dividendsBySecurityAccount` / `realizedGainBySecurityAccount`：按证券账户区分平台；
   - 同时保留原有按货币汇总的 `dividends` / `realizedGain`，避免破坏既有报表与汇总。
   - 显式收益 posting 仍可写在 `Income:Investments:Gains`，交易内只有一只证券时按该
     证券账户与证券归属；`Income:Investments:Gains:<commodity>` 子账户也支持直接归属。
   - 红冲/冲减沿用 posting 方向，按证券与证券账户同步冲减。
   - 证券详情页按当前证券账户展示累计分红、已实现盈亏与累计收益，跨平台同股票互不混淆；
     证券维度 `totalReturnForCommodity` 仍可汇总该股票全部平台的分红与收益。

3. **证券累计收益口径**
   - 证券账户累计收益 = 当前账户浮动盈亏 + 该账户已实现盈亏 + 该账户累计分红（按货币分列）。
   - 投资页汇总新增“累计收益”；证券详情页展示账户级累计分红、已实现盈亏与累计收益，
     并提示除息导致的价格回落不是亏损。

## 理由

- 子账户是原生 beancount 账户结构，fava 可直接查看，且无需给交易引入新的元数据语法。
- 平台 + 证券两级子账户同时支撑平台维度与证券维度汇总：同一股票在多家券商分别归属，
  不会出现多个证券账户共用一个分红账户而无法区分的问题。
- 汇总账户与按证券/平台子账户并存，旧账本零迁移；统计层既保留全局汇总，也能下钻到账户与证券。
- 分红不是成本调整：维持 FIFO 成本批次不变，只通过累计收益还原真实回报，避免破坏
  beancount 成本语义与卖出已实现盈亏计算。

## 后果

- 新分红会为每个平台/证券组合生成 `Income:Investments:Dividends:<broker>:<commodity>` 账户，
  账户页/报表中按平台与证券可见；旧账本已有汇总分红仍归入总分红但不显示归属，
  `Dividends:<commodity>` 旧子账户仅在没有同证券多平台歧义时回退到账户详情。
- 自定义报表若直接匹配旧的 `Income:Investments:Dividends:<commodity>` 路径，需要改为
  匹配前缀 `Income:Investments:Dividends:` 或读取 `InvestmentReport` 的归集结果。
