# ADR-0013: 行情网关（可选联网获取净值/价格）

- 日期：2026-12-13
- 状态：已接受（客户端对接完成；网关服务端另立项目）

## 背景

投资记账的“批量更新净值/价格”目前是纯手动输入。公开行情接口都是非官方的：字段
会变、编码不统一（GBK/JSONP）、会限流，部分已失效。若直接写进 App，上游变更就要
发版；且中国大陆网络对海外接口不稳定，App 不宜依赖单一上游。

需求文档 `mb-quote-gateway-requirements.md`（独立项目）定义了一套版本化的
`/v1/quotes` 网关 API，本期只启用国内数据源（腾讯/新浪/东财），国外源降为可选。

## 决策

1. **App 只做客户端对接**：核心库新增 `packages/core/lib/src/quote_gateway.dart`
   （纯 Dart、可注入 HTTP），提供 `QuoteGatewayConfig`、`GatewayQuote`、
   `QuoteGatewayClient`。HTTP 失败、超时、非法响应在客户端归一化为
   `QuoteGatewayException`，不污染 UI。
2. **配置独立成文件**：`~/.master_bean/quotes.json`（移动端为应用文档目录下的
   `quotes.json`），字段 `enabled`、`endpoint`、`apiKey`、`timeoutMs`。不并入
   `config.json`，避免 LLM 配置保存时覆盖行情配置。`enabled=false` 或 endpoint 为空
   时视为未配置。
3. **未配置不出现入口**：批量更新对话框中“从网络获取”按钮仅在
   `QuoteGatewayClient.fromConfig()` 返回非空时渲染；设置页提供网关 API 地址与 API
   Key 配置。
4. **只填充不落盘**：点击后拉取一次，把价格/净值填入现有输入框，用户确认后走原有
   `updatePrices` 写入。网络获取且未改动过数值的行情，使用接口返回的数据日期与
   `source`（`tencent`/`sina`/`eastmoney`）写入 `price` 指令，并附 `fetched_at`；
   用户改过数值则按手动处理（`source: manual`，用对话框日期）。不同证券的网络日期
   可能不同，写入时按日期分组。
5. **失败不阻断**：单只证券失败只影响该只；整体失败提示错误，用户仍可手动保存。
   客户端对超过 50 个代码自动分批（与网关契约一致）。单批（≤50 个代码）请求失败时
   整体抛出 `QuoteGatewayException`；多批场景中单批失败只把该批 symbol 记入
   `QuoteFetchResult.errors`（原因如 `request_failed_502`），其余批次的成功结果予以保留，
   UI 汇总“成功 N 项、失败 M 项”，与“部分失败不影响其他证券”的语义一致。
6. **隐私最小**：请求只发送证券代码，不上传账本、金额或账户。

## 理由

- 网关把上游变更隔离在服务端，App 只需遵守版本化契约。
- 独立配置文件与“未配置不显示按钮”保证默认零行为变化，也符合数据自主定位。
- 只填充 + 用户确认延续了 ADR-0009 的手动更新原则，错误价格不会静默写入。

## 后果

- 用户需自行部署网关并配置地址；不提供默认公共 endpoint。
- 网关不可用或用户关闭时，完全退化为原手动流程，无功能损失。
- 基金净值仍依赖国内源，国外源（Twelve Data 等）作为后续可选扩展。
