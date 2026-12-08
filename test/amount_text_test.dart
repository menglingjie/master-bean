import 'package:flutter_test/flutter_test.dart';
import 'package:master_bean/ui/widgets/amount_text.dart';
import 'package:master_bean_core/master_bean_core.dart';

void main() {
  test('展示数字统一四舍五入到两位小数并添加千分位', () {
    expect(formatDecimalValue(Decimal.parse('35')), '35.00');
    expect(formatDecimalValue(Decimal.parse('100.12345')), '100.12');
    expect(formatDecimalValue(Decimal.parse('1.235')), '1.24');
    expect(formatCurrencyValue(Decimal.parse('-12000.12345')), '-12,000.12');
  });

  test('多币种金额也统一保留两位小数', () {
    expect(
      formatAmountsMap({
        'CNY': Decimal.parse('1234.5'),
        'USD': Decimal.parse('2.3456'),
      }),
      '1,234.50 CNY · 2.35 USD',
    );
  });
}
