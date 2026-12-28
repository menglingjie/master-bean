import 'data_language.dart';

/// core 结构化错误码（见 ADR-0023）。
///
/// 枚举名即稳定错误码，供日志、测试与前端定位/本地化使用；不要重命名既有值。
/// 每个错误码在 [_templateFor] 中必须有中文与英文模板，模板参数通过
/// [CoreError.params] 传入。
enum CoreErrorCode {
  // 通用 / 文档校验
  invalidDate,
  invalidAccount,
  invalidCurrency,
  invalidCurrencyCode,
  invalidCurrencyCodeValue,
  accountNotOpen,
  accountClosed,
  accountNotClosed,
  accountAlreadyExists,
  targetAccountAlreadyExists,
  accountEntryNotFound,
  transactionEntryNotFound,
  transactionNeedsTwoPostings,
  transactionNotBalanced,
  invalidCost,
  invalidCostDate,
  invalidPrice,
  invalidCommodityCode,
  commodityAlreadyExists,
  priceMustBePositive,
  invalidMetadataKey,
  invalidNumber,
  cannotBeNegative,
  divisorCannotBeZero,
  invalidAmountCurrency,
  invalidAmountCurrencyEmpty,
  autoBalanceNeedsOneEmptyPosting,
  autoBalanceEmptyPostingWithCostOrPrice,
  autoBalanceSingleCurrencyOnly,

  // 余额调整
  securityCostLotsUseHoldingAdjustment,
  balanceMatchesNoAdjustment,

  // 投资交易与持仓
  invalidInvestmentBrokerAccount,
  invalidSecurityCode,
  invalidCashCurrency,
  invalidQuoteCurrency,
  invalidSecurityType,
  investmentBrokerNotFound,
  investmentBrokerClosed,
  accountClosedReopenFirst,
  invalidBrokerCode,
  brokerNameEmpty,
  securityNameAndCodeEmpty,
  noSavePath,
  buyUnitsMustBePositive,
  buyPriceMustBePositive,
  feeCannotBeNegative,
  targetUnitsCannotBeNegative,
  costPerUnitCannotBeNegative,
  costPerUnitMustBePositive,
  investmentBrokerNoHoldingAdjustment,
  notSecurityAccountOrCodeMismatch,
  securityAccountCurrencyMismatch,
  negativeHoldingLots,
  invalidAcquiredDate,
  acquiredDateAfterAdjustment,
  buyAmountNetMustBePositive,
  navMustBePositive,
  sellUnitsMustBePositive,
  sellPriceMustBePositive,
  insufficientUnitsToSell,
  dividendAmountMustBePositive,
  reinvestUnitsMustBePositive,
  reinvestPriceMustBePositive,

  // 持仓警告
  holdingReversalMissingLot,
  holdingSaleCostCurrencyMismatch,
  holdingSaleExceedsAvailableLots,
  holdingTradePriceCurrencyMismatch,

  // 行情网关
  quoteGatewayNotConfigured,
  quoteMissingFields,
  quoteInvalidDate,
  quotePriceMustBePositive,
  quoteResponseNotJsonObject,
  quoteGatewayRequestFailed,
  quoteGatewayRequestFailedWithDetail,

  // LLM
  llmNotConfigured,
  llmConnectionFailed,
  llmRequestTimeout,
  accountPurposeCannotBeEmpty,
  llmNoJsonObject,
  llmAccountSuggestionMustBeJsonObject,
  llmInvalidAccountPath,
  llmAccountAliasMustBeStringOrNull,
  llmRequestFailed,
  llmDraftMustBeJsonObject,
  llmNewAccountMustBeJsonObjectOrNull,
  llmSuggestedNewAccountPathInvalid,
  llmNewAccountAliasMustBeStringOrNull,
  llmNewAccountCurrencyMustBeStringOrNull,
  llmNewAccountCurrencyInvalid,
  llmDraftNeedsTwoPostings,
  llmDraftPostingMustBeJsonObject,
  llmAccountNotOpen,
  llmInvalidDate,

  // 金额脱敏
  maskChineseAmountUnsupported,
  maskInvalidNumberFormat,
  maskUnsupportedScientificNotation,
  maskUnsupportedAmountNotation,
  maskUnsupportedAmountUnit,
  maskUnsupportedLetterAfterNumber,
  maskUnrecognizedAmount,
  amountMaskingIncomplete,

  // 应用与文件（GUI 前端错误也复用同一错误模型）
  unsupportedUriLedgerRestore,
  unsupportedIosBookmarkLedgerRestore,
  androidFileNoContent,
  androidFileIncompleteLocation,
  iosFileNoContent,
  iosFileIncompleteLocation,
  githubReleaseNotJsonObject,
  githubReleaseMissingTagName,
  githubReleaseRequestFailed,

  // 未知 / 旧异常兼容兜底：原样输出 message，不做文案解析或翻译
  rawMessage,
}

/// 结构化错误值：稳定错误码 + 命名参数。
///
/// 中文为默认/兼容语言（`zhMessage`），英文通过 `messageIn(DataLanguage.en)`
/// 或 `enMessage` 获取。
final class CoreError {
  final CoreErrorCode code;
  final Map<String, Object?> params;

  const CoreError(this.code, [this.params = const {}]);

  String get zhMessage => messageIn(DataLanguage.zh);

  String get enMessage => messageIn(DataLanguage.en);

  String messageIn(DataLanguage language) {
    final template = _templateFor(code);
    final raw = language.isEnglish ? template.en : template.zh;
    return _format(raw, params);
  }

  String messageForLanguageCode(String? languageCode) =>
      messageIn(DataLanguage.fromCode(languageCode));

  @override
  String toString() => zhMessage;
}

String _format(String template, Map<String, Object?> params) {
  var result = template;
  for (final entry in params.entries) {
    result = result.replaceAll('{${entry.key}}', '${entry.value}');
  }
  return result;
}

({String zh, String en}) _templateFor(CoreErrorCode code) => switch (code) {
  // 通用 / 文档校验
  CoreErrorCode.invalidDate => (zh: '非法日期: {date}', en: 'Invalid date: {date}'),
  CoreErrorCode.invalidAccount => (
    zh: '非法账户: {account}',
    en: 'Invalid account: {account}',
  ),
  CoreErrorCode.invalidCurrency => (
    zh: '非法货币: {currency}',
    en: 'Invalid currency: {currency}',
  ),
  CoreErrorCode.invalidCurrencyCode => (
    zh: '非法货币代码',
    en: 'Invalid currency code',
  ),
  CoreErrorCode.invalidCurrencyCodeValue => (
    zh: '非法货币代码: {currency}',
    en: 'Invalid currency code: {currency}',
  ),
  CoreErrorCode.accountNotOpen => (
    zh: '账户未 open: {account}',
    en: 'Account not open: {account}',
  ),
  CoreErrorCode.accountClosed => (
    zh: '账户已关闭: {account}',
    en: 'Account closed: {account}',
  ),
  CoreErrorCode.accountNotClosed => (
    zh: '账户未关闭: {account}',
    en: 'Account not closed: {account}',
  ),
  CoreErrorCode.accountAlreadyExists => (
    zh: '账户已存在: {account}',
    en: 'Account already exists: {account}',
  ),
  CoreErrorCode.targetAccountAlreadyExists => (
    zh: '目标账户已存在: {account}',
    en: 'Target account already exists: {account}',
  ),
  CoreErrorCode.accountEntryNotFound => (
    zh: '账户条目不存在',
    en: 'Account entry not found',
  ),
  CoreErrorCode.transactionEntryNotFound => (
    zh: '交易条目不存在',
    en: 'Transaction entry not found',
  ),
  CoreErrorCode.transactionNeedsTwoPostings => (
    zh: '交易至少需要两条 posting',
    en: 'A transaction needs at least two postings',
  ),
  CoreErrorCode.transactionNotBalanced => (
    zh: '交易未平衡，无法入账',
    en: 'Transaction is not balanced and cannot be posted',
  ),
  CoreErrorCode.invalidCost => (
    zh: '非法成本: {number} {currency}',
    en: 'Invalid cost: {number} {currency}',
  ),
  CoreErrorCode.invalidCostDate => (
    zh: '非法成本日期: {date}',
    en: 'Invalid cost date: {date}',
  ),
  CoreErrorCode.invalidPrice => (
    zh: '非法价格: {price}',
    en: 'Invalid price: {price}',
  ),
  CoreErrorCode.invalidCommodityCode => (
    zh: '非法商品代码: {commodity}',
    en: 'Invalid commodity code: {commodity}',
  ),
  CoreErrorCode.commodityAlreadyExists => (
    zh: '商品已存在: {commodity}',
    en: 'Commodity already exists: {commodity}',
  ),
  CoreErrorCode.priceMustBePositive => (
    zh: '价格必须大于零',
    en: 'Price must be greater than zero',
  ),
  CoreErrorCode.invalidMetadataKey => (
    zh: '非法 metadata key: {key}',
    en: 'Invalid metadata key: {key}',
  ),
  CoreErrorCode.invalidNumber => (
    zh: '不是合法数字: {input}',
    en: 'Not a valid number: {input}',
  ),
  CoreErrorCode.cannotBeNegative => (zh: '不能为负数', en: 'Cannot be negative'),
  CoreErrorCode.divisorCannotBeZero => (
    zh: '除数不能为零',
    en: 'Divisor cannot be zero',
  ),
  CoreErrorCode.invalidAmountCurrency => (
    zh: '非法金额币种: "{currency}"（账户 {account}）',
    en: 'Invalid amount currency: "{currency}" (account {account})',
  ),
  CoreErrorCode.invalidAmountCurrencyEmpty => (
    zh: '非法金额币种: 空字符串（账户 {account}）',
    en: 'Invalid amount currency: empty string (account {account})',
  ),
  CoreErrorCode.autoBalanceNeedsOneEmptyPosting => (
    zh: '自动平衡要求恰好一条金额留空的 posting',
    en: 'Auto-balance requires exactly one posting with an empty amount',
  ),
  CoreErrorCode.autoBalanceEmptyPostingWithCostOrPrice => (
    zh: '带成本/价格的空 posting 不支持自动平衡',
    en: 'Auto-balance does not support empty postings with cost or price',
  ),
  CoreErrorCode.autoBalanceSingleCurrencyOnly => (
    zh: 'M1 仅支持单币种自动平衡',
    en: 'Auto-balance supports only a single currency',
  ),

  // 余额调整
  CoreErrorCode.securityCostLotsUseHoldingAdjustment => (
    zh: '该账户持有证券成本批次，请使用账户页的「持仓调整」',
    en: 'This account holds security cost lots; use "Adjust units/cost" on the Accounts page',
  ),
  CoreErrorCode.balanceMatchesNoAdjustment => (
    zh: '账面与实际一致，无需调整',
    en: 'Book balance matches the actual balance; no adjustment needed',
  ),

  // 投资交易与持仓
  CoreErrorCode.invalidInvestmentBrokerAccount => (
    zh: '非法投资平台账户: {account}',
    en: 'Invalid investment platform account: {account}',
  ),
  CoreErrorCode.invalidSecurityCode => (
    zh: '非法证券代码: {code}',
    en: 'Invalid security code: {code}',
  ),
  CoreErrorCode.invalidCashCurrency => (
    zh: '非法现金货币: {currency}',
    en: 'Invalid cash currency: {currency}',
  ),
  CoreErrorCode.invalidQuoteCurrency => (
    zh: '非法计价货币: {currency}',
    en: 'Invalid quote currency: {currency}',
  ),
  CoreErrorCode.invalidSecurityType => (
    zh: '非法证券类型: {type}',
    en: 'Invalid security type: {type}',
  ),
  CoreErrorCode.investmentBrokerNotFound => (
    zh: '投资平台账户不存在: {account}',
    en: 'Investment platform account not found: {account}',
  ),
  CoreErrorCode.investmentBrokerClosed => (
    zh: '投资平台已关闭，请先重新开启: {account}',
    en: 'Investment platform is closed; reopen it first: {account}',
  ),
  CoreErrorCode.accountClosedReopenFirst => (
    zh: '账户已关闭，请先重新开启: {account}',
    en: 'Account is closed; reopen it first: {account}',
  ),
  CoreErrorCode.invalidBrokerCode => (
    zh: '平台代码需以字母开头，只能包含字母、数字和短横线',
    en: 'Platform code must start with a letter and contain only letters, digits, and hyphens',
  ),
  CoreErrorCode.brokerNameEmpty => (
    zh: '平台名称不能为空',
    en: 'Platform name cannot be empty',
  ),
  CoreErrorCode.securityNameAndCodeEmpty => (
    zh: '证券名称和代码不能为空',
    en: 'Security name and code cannot be empty',
  ),
  CoreErrorCode.noSavePath => (zh: '未指定保存路径', en: 'No save path specified'),
  CoreErrorCode.buyUnitsMustBePositive => (
    zh: '买入份额必须大于零',
    en: 'Buy units must be greater than zero',
  ),
  CoreErrorCode.buyPriceMustBePositive => (
    zh: '买入价格必须大于零',
    en: 'Buy price must be greater than zero',
  ),
  CoreErrorCode.feeCannotBeNegative => (
    zh: '手续费不能为负数',
    en: 'Fee cannot be negative',
  ),
  CoreErrorCode.targetUnitsCannotBeNegative => (
    zh: '目标份额不能为负数',
    en: 'Target units cannot be negative',
  ),
  CoreErrorCode.costPerUnitCannotBeNegative => (
    zh: '每份成本不能为负数',
    en: 'Cost per unit cannot be negative',
  ),
  CoreErrorCode.costPerUnitMustBePositive => (
    zh: '每份成本必须大于零',
    en: 'Cost per unit must be greater than zero',
  ),
  CoreErrorCode.investmentBrokerNoHoldingAdjustment => (
    zh: '投资平台账户不支持持仓调整',
    en: 'Investment platform accounts do not support holding adjustments',
  ),
  CoreErrorCode.notSecurityAccountOrCodeMismatch => (
    zh: '非证券账户或证券代码不匹配: {account} {commodity}',
    en: 'Not a security account or security code mismatch: {account} {commodity}',
  ),
  CoreErrorCode.securityAccountCurrencyMismatch => (
    zh: '证券账户货币与证券代码不一致: {account}',
    en: 'Security account currency does not match the security code: {account}',
  ),
  CoreErrorCode.negativeHoldingLots => (
    zh: '存在负持仓批次，无法按目标份额调整: {account} {commodity}',
    en: 'Negative holding lots exist; cannot adjust to target units: {account} {commodity}',
  ),
  CoreErrorCode.invalidAcquiredDate => (
    zh: '非法取得日期: {date}',
    en: 'Invalid acquired date: {date}',
  ),
  CoreErrorCode.acquiredDateAfterAdjustment => (
    zh: '取得日期不能晚于调整日期',
    en: 'Acquired date cannot be later than the adjustment date',
  ),
  CoreErrorCode.buyAmountNetMustBePositive => (
    zh: '买入金额扣除手续费后必须大于零',
    en: 'Buy amount minus fees must be greater than zero',
  ),
  CoreErrorCode.navMustBePositive => (
    zh: '净值必须大于零',
    en: 'NAV must be greater than zero',
  ),
  CoreErrorCode.sellUnitsMustBePositive => (
    zh: '卖出份额必须大于零',
    en: 'Sell units must be greater than zero',
  ),
  CoreErrorCode.sellPriceMustBePositive => (
    zh: '卖出价格必须大于零',
    en: 'Sell price must be greater than zero',
  ),
  CoreErrorCode.insufficientUnitsToSell => (
    zh: '可卖份额不足：当前 {available}，尝试卖出 {requested}',
    en: 'Insufficient units to sell: available {available}, trying to sell {requested}',
  ),
  CoreErrorCode.dividendAmountMustBePositive => (
    zh: '分红金额必须大于零',
    en: 'Dividend amount must be greater than zero',
  ),
  CoreErrorCode.reinvestUnitsMustBePositive => (
    zh: '再投份额必须大于零',
    en: 'Reinvest units must be greater than zero',
  ),
  CoreErrorCode.reinvestPriceMustBePositive => (
    zh: '再投价格必须大于零',
    en: 'Reinvest price must be greater than zero',
  ),

  // 持仓警告
  CoreErrorCode.holdingReversalMissingLot => (
    zh: '{date} {account} 红冲缺少原持仓批次 {commodity}，已保留负批次',
    en: '{date} {account} reversal is missing the original holding lot for {commodity}; negative lot kept',
  ),
  CoreErrorCode.holdingSaleCostCurrencyMismatch => (
    zh: '{date} {account} 卖出/转出成本币种 {currency} 与现有持仓批次币种不一致，未扣减持仓或计算已实现收益',
    en: '{date} {account} sell/transfer cost currency {currency} differs from existing lot currencies; holdings were not reduced and realized P&L was not calculated',
  ),
  CoreErrorCode.holdingSaleExceedsAvailableLots => (
    zh: '{date} {account} 卖出/转出超过可用批次 {remaining} {commodity}',
    en: '{date} {account} sell/transfer exceeds available lots: {remaining} {commodity}',
  ),
  CoreErrorCode.holdingTradePriceCurrencyMismatch => (
    zh: '{date} {account} 成交价币种 {priceCurrency} 与结转成本币种 {costCurrency} 不一致，未计算已实现收益',
    en: '{date} {account} trade price currency {priceCurrency} differs from cost currency {costCurrency}; realized P&L was not calculated',
  ),

  // 行情网关
  CoreErrorCode.quoteGatewayNotConfigured => (
    zh: '行情网关未配置或已关闭',
    en: 'Quote gateway is not configured or disabled',
  ),
  CoreErrorCode.quoteMissingFields => (
    zh: 'quote 缺少 symbol/price/currency',
    en: 'Quote is missing symbol/price/currency',
  ),
  CoreErrorCode.quoteInvalidDate => (
    zh: 'quote 日期非法: {date}',
    en: 'Invalid quote date: {date}',
  ),
  CoreErrorCode.quotePriceMustBePositive => (
    zh: 'quote 价格必须大于零: {price}',
    en: 'Quote price must be greater than zero: {price}',
  ),
  CoreErrorCode.quoteResponseNotJsonObject => (
    zh: '行情网关响应不是 JSON 对象',
    en: 'Quote gateway response is not a JSON object',
  ),
  CoreErrorCode.quoteGatewayRequestFailed => (
    zh: '行情网关请求失败',
    en: 'Quote gateway request failed',
  ),
  CoreErrorCode.quoteGatewayRequestFailedWithDetail => (
    zh: '行情网关请求失败：{detail}',
    en: 'Quote gateway request failed: {detail}',
  ),

  // LLM
  CoreErrorCode.llmNotConfigured => (
    zh: '未配置 LLM，请先在设置中填写 API 地址与模型',
    en: 'LLM is not configured. Set the API URL and model in Settings first.',
  ),
  CoreErrorCode.llmConnectionFailed => (
    zh: '无法连接 LLM 服务: {detail}',
    en: 'Cannot connect to LLM service: {detail}',
  ),
  CoreErrorCode.llmRequestTimeout => (
    zh: 'LLM 请求超时',
    en: 'LLM request timed out',
  ),
  CoreErrorCode.accountPurposeCannotBeEmpty => (
    zh: '账户用途描述不能为空',
    en: 'Account purpose description cannot be empty',
  ),
  CoreErrorCode.llmNoJsonObject => (
    zh: 'LLM 输出中未找到 JSON 对象',
    en: 'No JSON object found in LLM output',
  ),
  CoreErrorCode.llmAccountSuggestionMustBeJsonObject => (
    zh: 'LLM 账户建议必须是 JSON 对象',
    en: 'LLM account suggestion must be a JSON object',
  ),
  CoreErrorCode.llmInvalidAccountPath => (
    zh: 'LLM 返回了非法账户路径',
    en: 'LLM returned an invalid account path',
  ),
  CoreErrorCode.llmAccountAliasMustBeStringOrNull => (
    zh: 'LLM 返回的账户别名必须是字符串或 null',
    en: 'LLM account alias must be a string or null',
  ),
  CoreErrorCode.llmRequestFailed => (
    zh: 'LLM 请求失败 ({statusCode}): {body}',
    en: 'LLM request failed ({statusCode}): {body}',
  ),
  CoreErrorCode.llmDraftMustBeJsonObject => (
    zh: 'LLM 草稿必须是 JSON 对象',
    en: 'LLM draft must be a JSON object',
  ),
  CoreErrorCode.llmNewAccountMustBeJsonObjectOrNull => (
    zh: 'LLM 返回的 newAccount 必须是 JSON 对象或 null',
    en: 'LLM newAccount must be a JSON object or null',
  ),
  CoreErrorCode.llmSuggestedNewAccountPathInvalid => (
    zh: 'LLM 建议的新账户路径非法: {account}',
    en: 'LLM suggested new account path is invalid: {account}',
  ),
  CoreErrorCode.llmNewAccountAliasMustBeStringOrNull => (
    zh: 'LLM 返回的新账户别名必须是字符串或 null',
    en: 'LLM new account alias must be a string or null',
  ),
  CoreErrorCode.llmNewAccountCurrencyMustBeStringOrNull => (
    zh: 'LLM 返回的新账户币种必须是字符串或 null',
    en: 'LLM new account currency must be a string or null',
  ),
  CoreErrorCode.llmNewAccountCurrencyInvalid => (
    zh: 'LLM 返回的新账户币种非法: {currency}',
    en: 'LLM new account currency is invalid: {currency}',
  ),
  CoreErrorCode.llmDraftNeedsTwoPostings => (
    zh: 'LLM 草稿至少需要两条 posting',
    en: 'LLM draft needs at least two postings',
  ),
  CoreErrorCode.llmDraftPostingMustBeJsonObject => (
    zh: 'LLM 草稿的 posting 必须是 JSON 对象',
    en: 'LLM draft postings must be JSON objects',
  ),
  CoreErrorCode.llmAccountNotOpen => (
    zh: 'LLM 使用了未 open 的账户: {account}',
    en: 'LLM used an account that is not open: {account}',
  ),
  CoreErrorCode.llmInvalidDate => (
    zh: 'LLM 返回非法日期: {date}',
    en: 'LLM returned an invalid date: {date}',
  ),

  // 金额脱敏
  CoreErrorCode.maskChineseAmountUnsupported => (
    zh: '中文金额“{value}”暂不支持自动处理',
    en: 'Chinese amount "{value}" is not supported for automatic masking',
  ),
  CoreErrorCode.maskInvalidNumberFormat => (
    zh: '数字“{value}”的格式无法安全处理',
    en: 'Number "{value}" has a format that cannot be masked safely',
  ),
  CoreErrorCode.maskUnsupportedScientificNotation => (
    zh: '数字“{value}”的写法暂不支持自动还原',
    en: 'Number "{value}" uses notation that is not supported for restoration',
  ),
  CoreErrorCode.maskUnsupportedAmountNotation => (
    zh: '金额写法“{value}”暂不支持自动还原',
    en: 'Amount "{value}" is not supported for restoration',
  ),
  CoreErrorCode.maskUnsupportedAmountUnit => (
    zh: '金额单位“{value}”暂不支持自动还原',
    en: 'Amount unit "{value}" is not supported for restoration',
  ),
  CoreErrorCode.maskUnsupportedLetterAfterNumber => (
    zh: '数字后的字母“{value}”暂不支持自动换算',
    en: 'Letter "{value}" after a number is not supported for conversion',
  ),
  CoreErrorCode.maskUnrecognizedAmount => (
    zh: '检测到货币单位，但没有识别出可安全脱敏的阿拉伯数字金额',
    en: 'A currency unit was detected, but no Arabic-numeral amount could be masked safely',
  ),
  CoreErrorCode.amountMaskingIncomplete => (
    zh: '金额脱敏未完成: {details}',
    en: 'Amount masking incomplete: {details}',
  ),

  // 应用与文件
  CoreErrorCode.unsupportedUriLedgerRestore => (
    zh: '当前平台不支持恢复 URI 账本',
    en: 'This platform does not support restoring URI ledgers',
  ),
  CoreErrorCode.unsupportedIosBookmarkLedgerRestore => (
    zh: '当前平台不支持恢复 iOS 书签账本',
    en: 'This platform does not support restoring iOS bookmark ledgers',
  ),
  CoreErrorCode.androidFileNoContent => (
    zh: 'Android 文件通道未返回文件内容',
    en: 'Android file channel returned no file content',
  ),
  CoreErrorCode.androidFileIncompleteLocation => (
    zh: 'Android 文件通道返回了不完整的位置信息',
    en: 'Android file channel returned incomplete location info',
  ),
  CoreErrorCode.iosFileNoContent => (
    zh: 'iOS 文件通道未返回文件内容',
    en: 'iOS file channel returned no file content',
  ),
  CoreErrorCode.iosFileIncompleteLocation => (
    zh: 'iOS 文件通道返回了不完整的位置信息',
    en: 'iOS file channel returned incomplete location info',
  ),
  CoreErrorCode.githubReleaseNotJsonObject => (
    zh: 'GitHub Release 响应不是 JSON 对象',
    en: 'GitHub Release response is not a JSON object',
  ),
  CoreErrorCode.githubReleaseMissingTagName => (
    zh: 'GitHub Release 缺少 tag_name',
    en: 'GitHub Release is missing tag_name',
  ),
  CoreErrorCode.githubReleaseRequestFailed => (
    zh: 'GitHub Releases 请求失败 ({statusCode})',
    en: 'GitHub Releases request failed ({statusCode})',
  ),

  // 未知 / 旧异常兼容兜底
  CoreErrorCode.rawMessage => (zh: '{message}', en: '{message}'),
};

/// 结构化异常/可本地化错误契约。
///
/// 既有异常类型（ArgumentError/StateError/FormatException/UnsupportedError/
/// QuoteGatewayException 等）通过子类或实现该接口保留原类型兼容性。
abstract interface class CoreStructuredError {
  CoreError get coreError;

  String messageIn(DataLanguage language);
}

/// [ArgumentError] 的结构化子类，仍可被 `on ArgumentError` 捕获。
class CodedArgumentError extends ArgumentError implements CoreStructuredError {
  @override
  final CoreError coreError;

  CodedArgumentError(CoreError error, {String? name})
    : coreError = error,
      super(error.zhMessage, name);

  CodedArgumentError.value(
    CoreError error,
    Object? invalidValue, [
    String? name,
  ]) : coreError = error,
       super.value(invalidValue, name, error.zhMessage);

  @override
  String messageIn(DataLanguage language) => coreError.messageIn(language);
}

/// [StateError] 的结构化子类，仍可被 `on StateError` 捕获。
class CodedStateError extends StateError implements CoreStructuredError {
  @override
  final CoreError coreError;

  CodedStateError(CoreError error) : coreError = error, super(error.zhMessage);

  @override
  String messageIn(DataLanguage language) => coreError.messageIn(language);
}

/// [FormatException] 的结构化子类，仍可被 `on FormatException` 捕获。
class CodedFormatException extends FormatException
    implements CoreStructuredError {
  @override
  final CoreError coreError;

  CodedFormatException(CoreError error, {dynamic source, int? offset})
    : coreError = error,
      super(error.zhMessage, source, offset);

  @override
  String messageIn(DataLanguage language) => coreError.messageIn(language);
}

/// [UnsupportedError] 的结构化子类，仍可被 `on UnsupportedError` 捕获。
class CodedUnsupportedError extends UnsupportedError
    implements CoreStructuredError {
  @override
  final CoreError coreError;

  CodedUnsupportedError(CoreError error)
    : coreError = error,
      super(error.zhMessage);

  @override
  String messageIn(DataLanguage language) => coreError.messageIn(language);
}

/// 按语言格式化任意错误。
///
/// 回退策略（ADR-0023）：
/// - 实现 [CoreStructuredError] 的错误按错误码与参数生成指定语言文案；
/// - 未迁移的旧标准异常（ArgumentError/StateError/FormatException/
///   UnsupportedError）保留原 message，不做中文文案正则匹配；
/// - 其他未知错误保留 `toString()`，不崩溃、不丢失信息。
String formatCoreError(
  Object error, {
  DataLanguage language = DataLanguage.zh,
}) {
  if (error is CoreStructuredError) return error.messageIn(language);
  if (error is CoreError) return error.messageIn(language);
  if (error is ArgumentError) {
    return error.message?.toString() ?? error.toString();
  }
  if (error is StateError) return error.message;
  if (error is FormatException) return error.message;
  if (error is UnsupportedError) {
    return error.message?.toString() ?? error.toString();
  }
  return error.toString();
}
