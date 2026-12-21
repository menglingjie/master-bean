/// 投资账户路径约定（ADR-0009）：
/// - 平台分组：`Assets:Investments:<CODE>`，open 指令带 `type: "broker"`；
/// - 平台现金：平台分组下的普通货币账户，如 `:Cash`、`:Cash-USD`；
/// - 证券账户：平台分组下的 commodity 账户，如 `:SH-600519`。
///
/// 平台身份始终以 open 指令的 `type: "broker"` 元数据为准；这里的路径工具
/// 只负责生成/解析约定路径，避免 UI 各处以 `split(':')[2]` 和字符串拼接
/// 重复实现同一套规则。
const investmentRootAccount = 'Assets:Investments';

/// 是否为投资账户路径（平台根或平台下的子账户）。
bool isInvestmentAccountPath(String account) {
  return account == investmentRootAccount ||
      account.startsWith('$investmentRootAccount:');
}

String normalizedBrokerCode(String code) => code.trim().toUpperCase();

String brokerAccountForCode(String code) =>
    '$investmentRootAccount:${normalizedBrokerCode(code)}';

/// 从平台账户路径提取平台代码。
///
/// 标准路径返回 `Assets:Investments:` 后的一段；账本中若存在其他位置的
/// broker 账户，则退回最后一段，至少不会因为层级不足而越界。
String brokerCodeOfAccount(String account) {
  final prefix = '$investmentRootAccount:';
  if (account.startsWith(prefix)) {
    final rest = account.substring(prefix.length);
    if (rest.isNotEmpty) return rest.split(':').first;
  }
  final parts = account.split(':');
  return parts.isEmpty ? account : parts.last;
}

/// 按市场与原始代码生成 commodity 名称，与投资表单保持一致。
String securityCommodityCode({required String market, required String code}) {
  var normalized = code.trim().toUpperCase();
  if (normalized.isEmpty) return '';
  // 港股行情接口要求 5 位代码；用户常只输入 1810，这里补齐前导零。
  if (market == 'HK' && RegExp(r'^\d{1,4}$').hasMatch(normalized)) {
    normalized = normalized.padLeft(5, '0');
  }
  final prefix = switch (market) {
    'HK' => 'HK',
    'US' => 'US',
    'FUND' => 'FUND',
    _ =>
      (normalized.startsWith('5') || normalized.startsWith('6')) ? 'SH' : 'SZ',
  };
  return '$prefix-$normalized';
}
