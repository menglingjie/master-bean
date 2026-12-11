# ADR-0009：投资（股票/基金）支持

- 日期：2026-12-07
- 状态：已接受；第一阶段买卖/估值已完成（2026-12-07），现金分红/红利再投已完成（2026-12-08）
- 影响范围：`packages/core` 账本模型/解析/报表；`lib/ui` 新增投资页与买卖表单；CLI 后续复用 core
- 关联：扩展 ADR-0002 的 beancount 子集；UI 延续 ADR-0005 设计系统
- 设计稿：`docs/design/2026-12-07-investment-ui.md`

## 背景

当前 MasterBean 只支持简单 posting（账户 + 金额），含成本 `{}` / 价格 `@` 的交易被标记为 `complex` 并跳过报表（ADR-0002）。用户需要：

- 记录股票/基金的买入、卖出；
- 手动更新股票价格 / 基金净值，将来可自动更新；
- 统计时既能按成本，也能按市值；
- 能按券商、按证券分别汇总。

beancount 原生支持 commodity、成本 lot、`price` 指令，适合作为唯一事实来源。本 ADR 明确投资功能的数据模型、成本核算、估值口径和 UI 入口。

## 决策

### 1. 账户结构：一只证券一个账户，带券商一级

```text
Assets:Investments:HTZQ                 券商分组（只挂名字，不放金额）
Assets:Investments:HTZQ:Cash            券商现金
Assets:Investments:HTZQ:SH-600519       证券账户（一只证券一个）
```

- 券商分组账户用 `type: "broker"` meta 标记，UI 不作为普通账户展示。
- 券商统计按 `Assets:Investments:<券商>:` 前缀汇总。
- 证券跨券商统计按 commodity 汇总。
- 证券账户的货币约束就是该证券的 commodity，一个账户只放一只证券。
- 同一只证券在两家券商：两个账户，共用一个 commodity。

### 2. 证券 commodity 命名：市场前缀

统一使用市场前缀，账户组件和 commodity 都合法：

| 市场/类型 | 示例 |
| --- | --- |
| 沪市股票 | `SH-600519` |
| 深市股票 | `SZ-000001` |
| 港股 | `HK-00700` |
| 美股 | `US-AAPL` |
| 场外基金 | `FUND-110020` |

证券主数据放在 `commodity` 指令的 meta 中：

```beancount
2026-12-07 commodity SH-600519
  name: "贵州茅台"
  code: "600519"
  market: "A"
  type: "stock"
  quote: "CNY"
```

- `name`：显示名；
- `code`：原始代码；
- `market`：A/HK/US 等；
- `type`：stock/fund/etf；
- `quote`：计价货币，用于价格/净值默认币种。

### 3. Posting 扩展：成本、价格、显式批次

`Posting` 增加：

- `cost`：成本价、货币、买入日期、可选 label；
- `price`：成交价/净值（每份）。

平衡按 beancount 的 **weight** 规则：

1. 有成本：`份额 × 成本`（忽略 price）；
2. 只有价格：`份额 × 价格`；
3. 都没有：份额本身。

买入示例：

```beancount
2026-01-05 * "买入 贵州茅台"
  Assets:Investments:HTZQ:Cash       -150005.00 CNY
  Assets:Investments:HTZQ:SH-600519       100 SH-600519 {1500.00 CNY}
  Expenses:Investments:Fees                 5.00 CNY
```

卖出示例（FIFO 自动拆成两批）：

```beancount
2026-03-01 * "卖出 贵州茅台"
  Assets:Investments:HTZQ:SH-600519   -100 SH-600519 {1500.00 CNY, 2026-01-05} @ 1680.00 CNY
  Assets:Investments:HTZQ:SH-600519    -50 SH-600519 {1600.00 CNY, 2026-02-10} @ 1680.00 CNY
  Assets:Investments:HTZQ:Cash     251995.00 CNY
  Expenses:Investments:Fees             5.00 CNY
  Income:Investments:Gains         -22000.00 CNY
```

关键点：

- **FIFO 只是自动选择策略，账本写显式批次**：卖出时把实际结转的每个 lot 写成一条 posting，带 `{成本, 买入日期}`。
- 这样 beancount 默认 `STRICT` 就能通过，不需要给账户设置 booking method。
- core 校验一笔交易时只按分录里的成本算 weight，不用回放整个账本。
- fava 能明确看到卖的是哪一批。
- 同一天同一价格的多笔买入合并成一个 lot，保证 `{成本, 日期}` 唯一。
- 手续费单列 `Expenses:Investments:Fees`，不计入持仓成本。
- 第一版不提供批次选择器；卖出表单只读展示成本结转明细。后续可在高级模式允许调整每批数量。

### 4. 净值/价格：`price` 指令

```beancount
2026-12-20 price SH-600519 1680.00 CNY
2026-12-20 price FUND-110020 1.3100 CNY
```

- 手动更新净值 = 追加 `price` 指令；
- 同一证券同一天多条 `price`，以文件中最后一条为准（beancount 语义）；
- 最新价格用于市值统计；没有价格时回退成本并标记“净值未更新”；
- 将来自动更新复用同一个写入口，可加 `source: "manual"|"auto"` meta（beancount 允许任意指令带 meta）。

### 5. 统计口径

- 持仓成本 = 剩余 FIFO lot 成本合计；
- 持仓市值 = 份额 × 最新价格/净值；
- 浮动盈亏 = 市值 - 成本；
- 已实现盈亏 = 卖出净收入 - FIFO 结转成本（手续费单列）；
- 净资产（成本）= 现金 + 持仓成本 - 负债；
- 净资产（市值）= 现金 + 持仓市值 - 负债；
- 默认按 **市值** 统计，并显示价格日期；用户可切换到成本口径；
- 第一版多币种按币种分列，不做汇率折算。

### 6. 报表与 UI

- 新增“投资”tab（交易 / 账户 / 投资 / 报表）。
- 投资页：总市值、总成本、浮动/已实现盈亏、成本/市值切换、按券商分组的持仓。
- 账户页：投资账户显示为券商汇总行，证券账户默认不铺开。
- 记账入口：投资 tab 提供买入/卖出/分红及持仓操作，使用专用表单；普通记账保持原流程，通用编辑器提供成本/价格高级模式。
- 净值更新：批量对话框，只对改动行追加 `price`。
- 报表页：资产负债增加成本/市值切换与投资小节；试算平衡按 weight。
- **投资收益从“收支”报表剔除**，在投资页/报表单独展示；手续费仍算支出，避免月度收支失真。
- 交易列表：买入/卖出显示友好标题，主金额取现金腿；红利再投显示分红收入；去掉 `complex` 标记。
- 分红收入与已实现盈亏、费用分开汇总，仍从日常“收支”报表剔除。

### 7. 子集边界

第一版支持：

- `{成本 货币}`、`{成本 货币, 买入日期}`；
- `@` 每份价格；
- `price` 指令；
- open/commodity 的 meta。

暂不支持，遇到时保持 `complex` 并按原文保留：

- `@@` 总价；
- `{{...}}` 总成本；
- 复合成本（compound cost）；
- 金额算术表达式。

其他暂缓：

- 负持仓/做空；
- 送股、拆分；
- 指定批次卖出；
- 跨券商转仓；
- 汇率折算；
- 自动净值抓取；
- 证券改名/删除。

### 8. core 改动

| 模块 | 内容 |
| --- | --- |
| `decimal.dart` | 增加 `*`、带精度 `/`、`round`，半进位规则 |
| `transaction.dart` | `Posting` 增加 `cost`、`price`；weight 计算 |
| `entries.dart` | `Cost`、`PriceEntry`；`OpenEntry`/`CommodityEntry` 增加 meta |
| `parser.dart` | 成本/价格/`price` 指令/open/commodity meta 解析 |
| `formatter.dart` | 成本/价格/`price` 序列化，保证 round-trip |
| `document.dart` | `appendPrice`、`latestPrice`、`appendCommodity`、open meta |
| `report.dart` | 货币余额与证券持仓分离；试算按 weight |
| `investment.dart`（新） | `Lot`、`Holding`、`InvestmentReport`、买卖/现金分红/红利再投构造器、FIFO 结转、券商/证券汇总 |
| `price.dart`（新） | `PriceBook`、最新价、按日期取价 |

### 9. 现金分红与红利再投（2026-12-08 补充）

默认分红收入账户为 `Income:Investments:Dividends`，不限制币种。新建券商/证券时自动确保账户存在；已有账本在首次分红入账前自动补建，已存在则复用，无需用户手工创建。

现金分红示例：

```beancount
2026-03-01 * "现金分红 贵州茅台"
  Assets:Investments:HTZQ:Cash           500.00 CNY
  Income:Investments:Dividends          -500.00 CNY
```

- 现金增加并确认等额分红收入，不改变证券份额与持仓成本；
- 专用表单填写实际分红金额与收款账户；
- 分红收入单独汇总，不计入卖出已实现盈亏，也不混入日常收支。

红利再投示例：

```beancount
2026-02-15 * "红利再投 贵州茅台"
  Assets:Investments:HTZQ:SH-600519       10 SH-600519 {1400.00 CNY, 2026-02-15}
  Income:Investments:Dividends       -14000.00 CNY
```

- 专用表单填写券商/基金公司确认的再投份额与再投价格/净值；
- 分红金额严格等于 `再投份额 × 再投价格`，不由金额反算并舍入份额，避免收入与成本出现尾差；
- 证券 posting 带显式成本与再投日期，形成新 lot，后续卖出继续按 FIFO 结转；
- 不增加现金 posting，避免虚构“先到账、后扣款”的现金流；
- core 提供 `planCashDividend` / `buildCashDividend` 与 `planReinvestDividend` / `buildReinvestDividend`，GUI 与后续 CLI 共用。

### 10. 投资平台、基金公司与资金账户（2026-12-11 补充）

“券商”在数据模型中扩展为广义的**投资平台**：既可以是华泰证券等券商，也可以是支付宝、天天基金、银行或基金公司直销等基金销售渠道。账户路径按实际查看、管理和交割持仓的平台组织，基金公司不作为强制账户层级：

```text
Assets:Bank:CMB                           招商银行卡（付款账户）
Assets:Alipay:YuEBao                      余额宝（现金类付款账户）
Assets:Investments:ALIPAY                 支付宝投资平台分组
Assets:Investments:ALIPAY:Cash            平台现金（没有独立余额时可一直为 0）
Assets:Investments:ALIPAY:FUND-005827     在支付宝持有的易方达蓝筹精选混合
```

- **平台与付款账户相互独立**：基金持有在支付宝，不代表申购款一定从平台现金支出；实际从银行卡扣款就记银行卡，从余额宝扣款就记余额宝。
- **基金公司是产品主数据，不是持仓位置**：基金代码已经唯一标识产品；需要展示管理人时，可在 commodity meta 中增加管理人信息，而不是把同一平台持仓按基金公司重复建账。
- **同一基金跨平台共用 commodity、分设证券账户**：例如 `ALIPAY:FUND-005827` 与 `EFUND:FUND-005827` 分别反映两个平台的份额和批次，又能按 `FUND-005827` 合并查看总持仓。
- **余额宝按现金类资产管理**：日常账本可放在 `Assets:Alipay:YuEBao`，参与净资产和付款账户选择；若未来需要单独核算其基金收益，再改为投资持仓，但不能同时按现金和基金重复计价。
- 内部账户 meta 的 `type: "broker"` 仅为兼容既有账本与代码，UI 统一称“投资平台”，无需迁移已有数据。

默认结算账户按交易类型区分：股票/ETF 仍优先平台现金；场外基金优先标准银行卡，其次其他非平台资金账户，没有外部账户时才回退平台现金。默认值不限制用户，买入和卖出均可手动选择任一有效资产/负债账户。

例如从余额宝申购 1000 元、净值为 2 元的基金：

```beancount
2026-12-11 * "买入 易方达蓝筹精选混合"
  Assets:Alipay:YuEBao                         -1000.00 CNY
  Assets:Investments:ALIPAY:FUND-005827  500.00 FUND-005827 {2.00 CNY, 2026-12-11}
```

## 理由

- **账户结构贴合用户心智**：一只证券一个账户，同时保留券商一级，买卖和券商统计都直观。
- **commodity 仍然必要**：`price` 指令按 commodity 记账，份额也需要计量单位；账户负责归属，commodity 负责份额和价格。
- **显式批次是最稳的 beancount 写法**：默认 `STRICT` 可用，core 校验无状态，fava 可读；FIFO 只是自动选批次的策略，不改变账本语义。
- **`price` 指令是净值更新的标准入口**：手动和将来的自动更新共用，历史净值天然保留。
- **成本/市值双口径**：满足投资视角和保守会计视角。
- **投资收益剔除收支**：买入/卖出是资产转移，收益不是日常现金流，混在一起会让月度收支失真。

## 后果

- 已有含成本/价格的交易升级后会从 `complex` 变为参与报表，试算平衡和净资产数字可能变化；需要测试和迁移提示。
- 编辑器必须支持成本/价格字段，或对不支持的复杂语法只读，否则编辑会丢数据。
- 多 lot 卖出的账本会多几行；这是显式批次的代价，可接受。
- 净值过期时市值会回退成本，UI 必须显示价格日期和“未更新”提示。
- 多币种暂不折算，美股/港股会单独按币种统计。
- 证券改名/删除、公司行为等暂不支持，但模型留好扩展空间。

## 备选方案

| 方案 | 未采用原因 |
| --- | --- |
| 一个券商账户放多只证券（纯 commodity 模型） | 更贴近部分 beancount 用法，但不满足“一只证券一个账户”和券商一级的 UI 诉求 |
| 直接用原始代码 `600519` 当 commodity | beancount 货币必须以大写字母开头，`600519` 非法 |
| 每笔卖出让用户选批次 | 操作最重；FIFO 自动结转已覆盖大多数场景 |
| `{}` + 账户级 `"FIFO"` booking | 账本更短，但依赖 booking method，core 校验需要回放库存；显式批次更简单 |
| 移动加权平均/摊薄成本 | 与 beancount lot 语义不一致；用户明确选择跟 beancount 保持一致 |
| 用 SQLite/JSON 单独存价格 | 破坏“账本即文件、文本为唯一事实来源”；`price` 指令已足够 |

## 实施阶段

详见设计稿 §10：

0. `Decimal` 乘除/舍入；本 ADR；修订 ADR-0002。
1. core：成本/价格模型、解析/序列化、weight 平衡、`price` 指令、lot/FIFO、`InvestmentReport` + 单测。
2. UI：券商/证券创建、买入/卖出表单、净值批量更新、高级模式。
3. UI：投资 tab、账户页券商行、报表口径、交易列表、证券详情 + widget 测试。
4. 现金分红、红利再投、分红收入汇总与 GUI 专用表单（2026-12-08 已完成）。
5. 后续：自动净值、送股/拆分、指定批次、跨券商转仓、汇率、CSV、净值曲线。
