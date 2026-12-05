import 'decimal.dart';

/// 金额 = 精确数字 + 货币代码。
final class Amount {
  final Decimal number;
  final String currency;

  const Amount(this.number, this.currency);

  static final RegExp _currency = RegExp(r'^[A-Z][A-Z0-9._-]{0,23}$');

  static bool isValidCurrency(String code) => _currency.hasMatch(code);

  /// 显示与序列化统一至少两位小数（财务惯例）。
  @override
  String toString() => '${number.toPlainString(minScale: 2)} $currency';
}
