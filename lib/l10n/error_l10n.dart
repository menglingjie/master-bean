import 'package:material_ui/material_ui.dart';
import 'package:master_bean_core/master_bean_core.dart';

import 'app_localizations.dart';

/// 把 core / controller 抛出的中文异常文案转换为当前界面语言。
///
/// 中文界面返回去掉 Dart 异常前缀后的原始 message；英文界面按规则翻译，
/// 未匹配的文案回退原文（不丢信息）。
extension CoreErrorL10n on BuildContext {
  String localizeError(Object error) {
    final raw = _extractMessage(error);
    if (!l10n.isEnglish) return raw;
    if (error is LlmAmountMaskingException) {
      final issues = error.issues
          .map((issue) => localizeCoreMessage(issue.message))
          .join('; ');
      return 'Amount masking incomplete: $issues';
    }
    return localizeCoreMessage(raw);
  }

  /// 翻译 core 返回的短文案（如脱敏 issue.message）；中文原样返回。
  String localizeCoreMessage(String message) {
    if (!l10n.isEnglish) return message;
    return _translateCoreMessage(message);
  }
}

String _extractMessage(Object error) {
  if (error is ArgumentError) {
    return error.message?.toString() ?? error.toString();
  }
  if (error is StateError) return error.message;
  if (error is FormatException) return error.message;
  if (error is UnsupportedError) {
    return error.message?.toString() ?? error.toString();
  }
  if (error is QuoteGatewayException) {
    return error.statusCode == null
        ? error.message
        : '${error.message} (HTTP ${error.statusCode})';
  }
  return error.toString();
}

final _rules = <(RegExp, String Function(RegExpMatch))>[
  // 账户 / 文档校验
  (RegExp(r'^非法日期: (.*)$'), (m) => 'Invalid date: ${m[1]}'),
  (RegExp(r'^非法账户: (.*)$'), (m) => 'Invalid account: ${m[1]}'),
  (RegExp(r'^非法货币代码: (.*)$'), (m) => 'Invalid currency code: ${m[1]}'),
  (RegExp(r'^非法货币代码$'), (_) => 'Invalid currency code'),
  (RegExp(r'^非法货币: (.*)$'), (m) => 'Invalid currency: ${m[1]}'),
  (RegExp(r'^账户未 open: (.*)$'), (m) => 'Account not open: ${m[1]}'),
  (RegExp(r'^账户已关闭: (.*)$'), (m) => 'Account closed: ${m[1]}'),
  (RegExp(r'^账户未关闭: (.*)$'), (m) => 'Account not closed: ${m[1]}'),
  (RegExp(r'^账户已存在: (.*)$'), (m) => 'Account already exists: ${m[1]}'),
  (RegExp(r'^目标账户已存在: (.*)$'), (m) => 'Target account already exists: ${m[1]}'),
  (RegExp(r'^账户条目不存在$'), (_) => 'Account entry not found'),
  (RegExp(r'^交易条目不存在$'), (_) => 'Transaction entry not found'),
  (
    RegExp(r'^交易至少需要两条 posting$'),
    (_) => 'A transaction needs at least two postings',
  ),
  (
    RegExp(r'^交易未平衡，无法入账$'),
    (_) => 'Transaction is not balanced and cannot be posted',
  ),
  (RegExp(r'^非法成本: (.*)$'), (m) => 'Invalid cost: ${m[1]}'),
  (RegExp(r'^非法成本日期: (.*)$'), (m) => 'Invalid cost date: ${m[1]}'),
  (RegExp(r'^非法价格: (.*)$'), (m) => 'Invalid price: ${m[1]}'),
  (RegExp(r'^非法商品代码: (.*)$'), (m) => 'Invalid commodity code: ${m[1]}'),
  (RegExp(r'^商品已存在: (.*)$'), (m) => 'Commodity already exists: ${m[1]}'),
  (RegExp(r'^价格必须大于零$'), (_) => 'Price must be greater than zero'),
  (RegExp(r'^非法 metadata key: (.*)$'), (m) => 'Invalid metadata key: ${m[1]}'),
  (RegExp(r'^不是合法数字: (.*)$'), (m) => 'Not a valid number: ${m[1]}'),
  (RegExp(r'^不能为负数$'), (_) => 'Cannot be negative'),
  (RegExp(r'^除数不能为零$'), (_) => 'Divisor cannot be zero'),

  // 金额与自动平衡
  (
    RegExp(r'^非法金额币种: (.*)$'),
    (m) =>
        'Invalid amount currency: ${m[1]!.replaceAll('空字符串', 'empty string').replaceAllMapped(RegExp(r'（账户 (.*)）'), (n) => ' (account ${n[1]})')}',
  ),
  (
    RegExp(r'^自动平衡要求恰好一条金额留空的 posting$'),
    (_) => 'Auto-balance requires exactly one posting with an empty amount',
  ),
  (
    RegExp(r'^带成本/价格的空 posting 不支持自动平衡$'),
    (_) => 'Auto-balance does not support empty postings with cost or price',
  ),
  (
    RegExp(r'^M1 仅支持单币种自动平衡$'),
    (_) => 'Auto-balance supports only a single currency',
  ),

  // 余额调整
  (
    RegExp(r'^该账户持有证券成本批次，请使用账户页的「持仓调整」$'),
    (_) => 'This account holds security cost lots; use "Adjust units/cost" on the Accounts page',
  ),
  (
    RegExp(r'^账面与实际一致，无需调整$'),
    (_) => 'Book balance matches the actual balance; no adjustment needed',
  ),

  // 投资交易与持仓
  (
    RegExp(r'^非法投资平台账户: (.*)$'),
    (m) => 'Invalid investment platform account: ${m[1]}',
  ),
  (RegExp(r'^非法证券代码: (.*)$'), (m) => 'Invalid security code: ${m[1]}'),
  (RegExp(r'^非法现金货币: (.*)$'), (m) => 'Invalid cash currency: ${m[1]}'),
  (RegExp(r'^非法计价货币: (.*)$'), (m) => 'Invalid quote currency: ${m[1]}'),
  (RegExp(r'^非法证券类型: (.*)$'), (m) => 'Invalid security type: ${m[1]}'),
  (
    RegExp(r'^投资平台账户不存在: (.*)$'),
    (m) => 'Investment platform account not found: ${m[1]}',
  ),
  (
    RegExp(r'^投资平台已关闭，请先重新开启: (.*)$'),
    (m) => 'Investment platform is closed; reopen it first: ${m[1]}',
  ),
  (
    RegExp(r'^账户已关闭，请先重新开启: (.*)$'),
    (m) => 'Account is closed; reopen it first: ${m[1]}',
  ),
  (
    RegExp(r'^平台代码需以字母开头，只能包含字母、数字和短横线$'),
    (_) => 'Platform code must start with a letter and contain only letters, digits, and hyphens',
  ),
  (RegExp(r'^平台名称不能为空$'), (_) => 'Platform name cannot be empty'),
  (RegExp(r'^证券名称和代码不能为空$'), (_) => 'Security name and code cannot be empty'),
  (RegExp(r'^未指定保存路径$'), (_) => 'No save path specified'),
  (RegExp(r'^买入份额必须大于零$'), (_) => 'Buy units must be greater than zero'),
  (RegExp(r'^买入价格必须大于零$'), (_) => 'Buy price must be greater than zero'),
  (RegExp(r'^手续费不能为负数$'), (_) => 'Fee cannot be negative'),
  (RegExp(r'^目标份额不能为负数$'), (_) => 'Target units cannot be negative'),
  (RegExp(r'^每份成本不能为负数$'), (_) => 'Cost per unit cannot be negative'),
  (RegExp(r'^每份成本必须大于零$'), (_) => 'Cost per unit must be greater than zero'),
  (
    RegExp(r'^投资平台账户不支持持仓调整$'),
    (_) => 'Investment platform accounts do not support holding adjustments',
  ),
  (
    RegExp(r'^非证券账户或证券代码不匹配: (.*)$'),
    (m) => 'Not a security account or security code mismatch: ${m[1]}',
  ),
  (
    RegExp(r'^证券账户货币与证券代码不一致: (.*)$'),
    (m) =>
        'Security account currency does not match the security code: ${m[1]}',
  ),
  (
    RegExp(r'^存在负持仓批次，无法按目标份额调整: (.*)$'),
    (m) =>
        'Negative holding lots exist; cannot adjust to target units: ${m[1]}',
  ),
  (RegExp(r'^非法取得日期: (.*)$'), (m) => 'Invalid acquired date: ${m[1]}'),
  (
    RegExp(r'^取得日期不能晚于调整日期$'),
    (_) => 'Acquired date cannot be later than the adjustment date',
  ),
  (
    RegExp(r'^买入金额扣除手续费后必须大于零$'),
    (_) => 'Buy amount minus fees must be greater than zero',
  ),
  (RegExp(r'^净值必须大于零$'), (_) => 'NAV must be greater than zero'),
  (RegExp(r'^卖出份额必须大于零$'), (_) => 'Sell units must be greater than zero'),
  (RegExp(r'^卖出价格必须大于零$'), (_) => 'Sell price must be greater than zero'),
  (
    RegExp(r'^可卖份额不足：当前 (.*)，尝试卖出 (.*)$'),
    (m) =>
        'Insufficient units to sell: available ${m[1]}, trying to sell ${m[2]}',
  ),
  (RegExp(r'^分红金额必须大于零$'), (_) => 'Dividend amount must be greater than zero'),
  (RegExp(r'^再投份额必须大于零$'), (_) => 'Reinvest units must be greater than zero'),
  (RegExp(r'^再投价格必须大于零$'), (_) => 'Reinvest price must be greater than zero'),

  // 投资持仓警告
  (
    RegExp(r'^(\d{4}-\d{2}-\d{2}) (\S+) 红冲缺少原持仓批次 (.*)，已保留负批次$'),
    (m) =>
        '${m[1]} ${m[2]} reversal is missing the original holding lot for ${m[3]}; negative lot kept',
  ),
  (
    RegExp(
      r'^(\d{4}-\d{2}-\d{2}) (\S+) 卖出/转出成本币种 (.*) 与现有持仓批次币种不一致，未扣减持仓或计算已实现收益$',
    ),
    (m) =>
        '${m[1]} ${m[2]} sell/transfer cost currency ${m[3]} differs from existing lot currencies; holdings were not reduced and realized P&L was not calculated',
  ),
  (
    RegExp(r'^(\d{4}-\d{2}-\d{2}) (\S+) 卖出/转出超过可用批次 (.*)$'),
    (m) => '${m[1]} ${m[2]} sell/transfer exceeds available lots: ${m[3]}',
  ),
  (
    RegExp(r'^(\d{4}-\d{2}-\d{2}) (\S+) 成交价币种 (.*) 与结转成本币种 (.*) 不一致，未计算已实现收益$'),
    (m) =>
        '${m[1]} ${m[2]} trade price currency ${m[3]} differs from cost currency ${m[4]}; realized P&L was not calculated',
  ),

  // 行情网关
  (
    RegExp(r'^行情网关未配置或已关闭$'),
    (_) => 'Quote gateway is not configured or disabled',
  ),
  (
    RegExp(r'^quote 缺少 symbol/price/currency$'),
    (_) => 'Quote is missing symbol/price/currency',
  ),
  (RegExp(r'^quote 日期非法: (.*)$'), (m) => 'Invalid quote date: ${m[1]}'),
  (
    RegExp(r'^quote 价格必须大于零: (.*)$'),
    (m) => 'Quote price must be greater than zero: ${m[1]}',
  ),
  (
    RegExp(r'^行情网关响应不是 JSON 对象$'),
    (_) => 'Quote gateway response is not a JSON object',
  ),
  (
    RegExp(r'^行情网关请求失败(?: \(HTTP (\d+)\))?$'),
    (m) => m[1] == null
        ? 'Quote gateway request failed'
        : 'Quote gateway request failed (HTTP ${m[1]})',
  ),

  // LLM
  (
    RegExp(r'^无法连接 LLM 服务: (.*)$'),
    (m) => 'Cannot connect to LLM service: ${m[1]}',
  ),
  (RegExp(r'^LLM 请求超时$'), (_) => 'LLM request timed out'),
  (
    RegExp(r'^账户用途描述不能为空$'),
    (_) => 'Account purpose description cannot be empty',
  ),
  (
    RegExp(r'^LLM 输出中未找到 JSON 对象$'),
    (_) => 'No JSON object found in LLM output',
  ),
  (
    RegExp(r'^LLM 账户建议必须是 JSON 对象$'),
    (_) => 'LLM account suggestion must be a JSON object',
  ),
  (RegExp(r'^LLM 返回了非法账户路径$'), (_) => 'LLM returned an invalid account path'),
  (
    RegExp(r'^LLM 返回的账户别名必须是字符串或 null$'),
    (_) => 'LLM account alias must be a string or null',
  ),
  (
    RegExp(r'^LLM 请求失败 \((\d+)\): (.*)$'),
    (m) => 'LLM request failed (${m[1]}): ${m[2]}',
  ),
  (RegExp(r'^LLM 草稿必须是 JSON 对象$'), (_) => 'LLM draft must be a JSON object'),
  (
    RegExp(r'^LLM 返回的 newAccount 必须是 JSON 对象或 null$'),
    (_) => 'LLM newAccount must be a JSON object or null',
  ),
  (
    RegExp(r'^LLM 建议的新账户路径非法: (.*)$'),
    (m) => 'LLM suggested new account path is invalid: ${m[1]}',
  ),
  (
    RegExp(r'^LLM 返回的新账户别名必须是字符串或 null$'),
    (_) => 'LLM new account alias must be a string or null',
  ),
  (
    RegExp(r'^LLM 返回的新账户币种必须是字符串或 null$'),
    (_) => 'LLM new account currency must be a string or null',
  ),
  (
    RegExp(r'^LLM 返回的新账户币种非法: (.*)$'),
    (m) => 'LLM new account currency is invalid: ${m[1]}',
  ),
  (
    RegExp(r'^LLM 草稿至少需要两条 posting$'),
    (_) => 'LLM draft needs at least two postings',
  ),
  (
    RegExp(r'^LLM 使用了未 open 的账户: (.*)$'),
    (m) => 'LLM used an account that is not open: ${m[1]}',
  ),
  (
    RegExp(r'^LLM 返回非法日期: (.*)$'),
    (m) => 'LLM returned an invalid date: ${m[1]}',
  ),

  // 金额脱敏提示
  (
    RegExp(r'^中文金额“(.*)”暂不支持自动处理$'),
    (m) => 'Chinese amount "${m[1]}" is not supported for automatic masking',
  ),
  (
    RegExp(r'^数字“(.*)”的格式无法安全处理$'),
    (m) => 'Number "${m[1]}" has a format that cannot be masked safely',
  ),
  (
    RegExp(r'^数字“(.*)”的写法暂不支持自动还原$'),
    (m) =>
        'Number "${m[1]}" uses notation that is not supported for restoration',
  ),
  (
    RegExp(r'^金额写法“(.*)”暂不支持自动还原$'),
    (m) => 'Amount "${m[1]}" is not supported for restoration',
  ),
  (
    RegExp(r'^金额单位“(.*)”暂不支持自动还原$'),
    (m) => 'Amount unit "${m[1]}" is not supported for restoration',
  ),
  (
    RegExp(r'^数字后的字母“(.*)”暂不支持自动换算$'),
    (m) => 'Letter "${m[1]}" after a number is not supported for conversion',
  ),
  (
    RegExp(r'^检测到货币单位，但没有识别出可安全脱敏的阿拉伯数字金额$'),
    (_) => 'A currency unit was detected, but no Arabic-numeral amount could be masked safely',
  ),
  (RegExp(r'^金额脱敏未完成: (.*)$'), (m) => 'Amount masking incomplete: ${m[1]}'),

  // 应用与文件
  (
    RegExp(r'^当前平台不支持恢复 URI 账本$'),
    (_) => 'This platform does not support restoring URI ledgers',
  ),
  (
    RegExp(r'^Android 文件通道未返回文件内容$'),
    (_) => 'Android file channel returned no file content',
  ),
  (
    RegExp(r'^Android 文件通道返回了不完整的位置信息$'),
    (_) => 'Android file channel returned incomplete location info',
  ),
  (
    RegExp(r'^当前平台不支持恢复 iOS 书签账本$'),
    (_) => 'This platform does not support restoring iOS bookmark ledgers',
  ),
  (
    RegExp(r'^iOS 文件通道未返回文件内容$'),
    (_) => 'iOS file channel returned no file content',
  ),
  (
    RegExp(r'^iOS 文件通道返回了不完整的位置信息$'),
    (_) => 'iOS file channel returned incomplete location info',
  ),
  (
    RegExp(r'^GitHub Release 响应不是 JSON 对象$'),
    (_) => 'GitHub Release response is not a JSON object',
  ),
  (
    RegExp(r'^GitHub Release 缺少 tag_name$'),
    (_) => 'GitHub Release is missing tag_name',
  ),
  (
    RegExp(r'^GitHub Releases 请求失败 \((\d+)\)$'),
    (m) => 'GitHub Releases request failed (${m[1]})',
  ),
];

String _translateCoreMessage(String raw) {
  for (final (pattern, build) in _rules) {
    final match = pattern.firstMatch(raw);
    if (match != null) return build(match);
  }
  return raw;
}
