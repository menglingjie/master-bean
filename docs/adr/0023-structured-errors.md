# ADR-0023：core 结构化错误码与界面/CLI 本地化

- 日期：2026-12-25
- 状态：已接受
- 关联：补充 ADR-0021（界面多语言支持）第 6 条；涉及 ADR-0011/ADR-0012（金额脱敏提示）、ADR-0013（行情网关）

## 背景

ADR-0021 落地时，core 仍以中文异常文案作为契约，UI 的 `lib/l10n/error_l10n.dart`
通过一组正则匹配中文报错后再翻译英文。随着文档校验、投资交易、余额调整、行情网关、
LLM 解析与金额脱敏错误种类增加，正则规则难以穷举且任何文案改动都可能导致漏译；
同时新前端错误（controller、Android 文件通道、应用更新）也依赖同一套正则映射。

## 决策

1. **core 定义结构化错误模型**（`packages/core/lib/src/errors.dart`，纯 Dart）：
   - `CoreErrorCode` 稳定错误码枚举，枚举名即错误码；每个错误码在 `_templateFor`
     的穷举 `switch` 中绑定中文与英文字符串模板，新增错误码时必须同时补齐中英文
     模板（编译期强制）。
   - `CoreError` 值对象携带 `code` 与命名参数 `params`（日期、账户、币种、份额、
     状态码等），通过 `messageIn(DataLanguage)` / `zhMessage` / `enMessage` 生成对应
     语言文案；`formatCoreError(Object, language:)` 提供统一格式化入口。
   - `CoreStructuredError` 接口暴露 `CoreError get coreError` 与
     `messageIn(DataLanguage)`，供 GUI/CLI 按错误码而不是文案内容做本地化。
2. **保持既有异常类型与中文契约兼容**：
   - `CodedArgumentError` / `CodedStateError` / `CodedFormatException` /
     `CodedUnsupportedError` 分别继承既有标准异常类型，并实现
     `CoreStructuredError`；调用方现有 `on ArgumentError`、`on StateError`、
     `on FormatException` 等捕获逻辑不变。
   - `QuoteGatewayException`、`LlmAmountMaskingException` 保留原类型与构造方式，
     同时实现 `CoreStructuredError`；`QuoteGatewayException.fromCore` 构造结构化
     实例并继续保留 `statusCode` 后缀行为。
   - 中文 `message` / `toString()` 仍输出与迁移前一致的中文文案；旧 API
     `postingAmountCurrencyError(Posting)` 继续返回中文 `String?`，新增
     `postingAmountCurrencyCoreError` 提供结构化版本。
3. **迁移范围**：
   - `packages/core` 的 document、investment、balance_adjustment、transaction、
     decimal、quote_gateway、llm、llm_amount_mask、beancount_string 全部 throw 点。
   - GUI 前端中原本走正则翻译的错误：`lib/ledger_controller.dart`、
     `lib/ledger_session.dart`、`lib/android_ledger_file.dart`、`lib/app_update.dart`
     （含保留 `HttpException` 类型的 `CodedHttpException`）。
   - 投资持仓警告改为结构化：`InvestmentReport.warningDetails` 为
     `List<CoreError>`；保留 `warnings` getter 返回中文 `List<String>` 兼容旧调用方。
   - `LlmMaskIssue` 增加可选 `error: CoreError?`，内部脱敏器全部填充结构化错误码与
     展示参数；保留 `kind`、`snippet` 与 `message` 兼容旧构造/CLI，旧仅传 `message`
     的调用按原始文案回退。
4. **UI 与 CLI 使用错误码本地化**：
   - 删除 `lib/l10n/error_l10n.dart` 的正则规则表；`BuildContext.localizeError`
     直接调用 `formatCoreError`，并新增 `localizeCoreError(CoreError)`、
     `localizeMaskIssue(LlmMaskIssue)`。页面分别改为读取 `warningDetails` 与
     `issue.localizedMessage`。
   - CLI 的 `runMbean` 增加可选 `errorLanguage`（默认 `DataLanguage.zh`），异常输出
     统一经 `formatCoreError`；`QuickCommand` 的脱敏提示也按该语言输出。默认中文
     输出与现有 CLI 行为/测试保持不变，后续 CLI 全面多语言（issue #23）可直接复用。
5. **未知与旧错误回退策略**：
   - 实现 `CoreStructuredError` 的错误按错误码模板生成目标语言；
   - 未迁移的旧标准异常（ArgumentError/StateError/FormatException/UnsupportedError）
     保留原始 `message`；
   - 其他未知错误保留 `toString()`；
   - 旧构造的 `QuoteGatewayException`、仅传 `message` 的 `LlmMaskIssue` 通过
     `rawMessage` 模板原样输出，不做中文文案正则匹配；
   - 因此任何未迁移或未知错误都不会崩溃、不会丢失原始信息，未翻译内容保持原文。

## 理由

- 错误码 + 参数是稳定契约：界面/CLI 只依赖错误码，调整文案不破坏翻译或调用方；
- 继承既有标准异常类型可平滑迁移 core/UI/CLI 与测试，无需一次性改掉所有 catch；
- 中文默认输出保持不变，避免影响现有 CLI、日志与中文界面测试；
- 显式回退策略替代隐式正则映射，行为可预测且便于逐步补齐迁移。

## 后果

- 新增 core 或 GUI 错误时必须先在 `CoreErrorCode` 增加错误码与中英文模板，并以
  `Coded*` / 实现 `CoreStructuredError` 的方式抛出；测试需覆盖错误码、参数与中英文
  文案。
- `error_l10n.dart` 不再包含文案正则规则；旧式中文异常在英文界面将原样回退显示，
  发现遗漏应迁移对应抛出点到结构化错误。
- 结构化持仓警告与脱敏提示的英文文案由 core 模板统一维护；`warnings` 与
  `LlmMaskIssue.message` 仅作为中文兼容层保留。
