/// 期初余额对方权益账户：普通账户初始化与投资期初持仓共用。
const String openingEquityAccount = 'Equity:Opening-Balances';

/// 日常对账/持仓调整差额的对方权益账户。
///
/// 来路不明的差额走权益而不是 Income/Expenses，避免污染月度收支统计；
/// 净资产数字仍然正确。
const String adjustmentEquityAccount = 'Equity:Balance-Adjustments';
