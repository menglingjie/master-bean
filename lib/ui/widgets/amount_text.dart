import 'package:material_ui/material_ui.dart';
import 'package:master_bean_core/master_bean_core.dart';

import '../theme.dart';

/// Decimal 便捷判定（core 未提供，展示层使用）。
extension DecimalDisplay on Decimal {
  bool get isNegative => compareTo(Decimal.fromInt(0)) < 0;

  Decimal get abs => isNegative ? -this : this;
}

/// 金额语义色角色。
enum AmountTone { income, expense, neutral }

/// 数字展示格式化：统一四舍五入到 [scale] 位小数并添加千分位。
///
/// 35 → 35.00，-12000.12345 → -12,000.12。
String formatDecimalValue(Decimal value, {int scale = 2}) {
  final plain = value.round(scale).toPlainString(minScale: scale);
  final negative = plain.startsWith('-');
  final body = negative ? plain.substring(1) : plain;
  final dot = body.indexOf('.');
  final intPart = dot < 0 ? body : body.substring(0, dot);
  final rest = dot < 0 ? '' : body.substring(dot);
  final grouped = intPart.replaceAllMapped(
    RegExp(r'(\d)(?=(\d{3})+(?!\d))'),
    (m) => '${m[1]},',
  );
  return '${negative ? '-' : ''}$grouped$rest';
}

/// 金额展示格式化，默认保留两位小数。
String formatCurrencyValue(Decimal value, {int scale = 2}) =>
    formatDecimalValue(value, scale: scale);

/// 取各货币绝对值：配合语义色 + showSign 展示「正负方向由颜色/前缀表达」的
/// 场景（结余/净资产），避免数字自身符号与 tone 前缀叠加成 `--`。
Map<String, Decimal> absAmounts(Map<String, Decimal> values) => {
  for (final e in values.entries) e.key: e.value.abs,
};

/// 多币种同时含正数和负数，不能共用一个语义符号/颜色。
bool hasMixedSigns(Iterable<Decimal> values) {
  var positive = false;
  var negative = false;
  for (final value in values) {
    positive |= value.compareTo(Decimal.fromInt(0)) > 0;
    negative |= value.isNegative;
    if (positive && negative) return true;
  }
  return false;
}

/// 按金额整体方向选择语义色；混合币种正负时使用中性色并保留原始符号。
AmountTone toneForSignedAmounts(
  Iterable<Decimal> values,
  AmountTone positiveTone,
) {
  final items = values.toList();
  if (hasMixedSigns(items)) return AmountTone.neutral;
  final negative = items.any((v) => v.isNegative);
  if (!negative) return positiveTone;
  return switch (positiveTone) {
    AmountTone.income => AmountTone.expense,
    AmountTone.expense => AmountTone.income,
    AmountTone.neutral => AmountTone.neutral,
  };
}

/// 多货币汇总的展示文本（如 `1,280.00 CNY · 12.00 USD`）。
String formatAmountsMap(Map<String, Decimal> amounts, {int scale = 2}) {
  if (amounts.isEmpty) return '0.00';
  return amounts.entries
      .map((e) => '${formatCurrencyValue(e.value, scale: scale)} ${e.key}')
      .join(' · ');
}

/// 金额文本：等宽数字（tabular figures）+ 语义色 + 右对齐工具（§4.2）。
///
/// [AmountTone.expense]/[AmountTone.income] 配 [showSign] 时加 `-`/`+` 前缀；
/// neutral 按数值正负自动加 `-`。
class AmountText extends StatelessWidget {
  /// 单币种金额。
  const AmountText(
    this.value, {
    super.key,
    required this.currency,
    this.tone = AmountTone.neutral,
    this.showSign = false,
    this.size = 15,
    this.style,
  }) : amounts = null;

  /// 多币种汇总（key 为货币代码）。
  const AmountText.multi(
    this.amounts, {
    super.key,
    this.tone = AmountTone.neutral,
    this.showSign = false,
    this.size = 15,
    this.style,
  }) : value = null,
       currency = null;

  final Decimal? value;
  final Map<String, Decimal>? amounts;
  final String? currency;
  final AmountTone tone;
  final bool showSign;
  final double size;
  final TextStyle? style;

  /// 前缀：仅在 showSign 且指定语义色时加 +/-；数字自身符号已由格式化保留。
  String _prefix() {
    if (!showSign) return '';
    return switch (tone) {
      AmountTone.income => '+',
      AmountTone.expense => '-',
      AmountTone.neutral => '',
    };
  }

  Color _color(BuildContext context) {
    final colors = AppTheme.colorsOf(context);
    return switch (tone) {
      AmountTone.income => colors.income,
      AmountTone.expense => colors.expense,
      AmountTone.neutral => Theme.of(context).colorScheme.onSurface,
    };
  }

  String _text() {
    final multi = amounts;
    if (multi != null) {
      if (multi.isEmpty) return '0.00';
      return multi.entries
          .map((e) => '${_prefix()}${formatCurrencyValue(e.value)} ${e.key}')
          .join(' · ');
    }
    return '${_prefix()}${formatCurrencyValue(value!)} $currency';
  }

  @override
  Widget build(BuildContext context) {
    final base = style ?? AppText.amountMd(_color(context));
    final resolved = size > 0 ? base.copyWith(fontSize: size) : base;
    return Text(
      _text(),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: resolved,
    );
  }
}
