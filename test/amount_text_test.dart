import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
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

  test('金额格式化支持负数、零、自定义精度与空集合', () {
    expect(formatDecimalValue(Decimal.parse('-1.235')), '-1.24');
    expect(formatDecimalValue(Decimal.parse('-0.005')), '-0.01');
    expect(formatDecimalValue(Decimal.parse('0')), '0.00');
    expect(formatDecimalValue(Decimal.parse('1234.5678'), scale: 3),
        '1,234.568');
    expect(formatDecimalValue(Decimal.parse('1234.6'), scale: 0), '1,235');
    expect(formatAmountsMap(const {}), '0.00');
  });

  test('金额符号判定、绝对值与语义色互为反向', () {
    expect(Decimal.parse('-1').isNegative, isTrue);
    expect(Decimal.parse('0').isNegative, isFalse);
    expect(Decimal.parse('-1.5').abs.toPlainString(), '1.5');
    expect(Decimal.parse('2').abs.toPlainString(), '2');

    final abs = absAmounts({
      'CNY': Decimal.parse('-10'),
      'USD': Decimal.parse('2'),
    });
    expect(abs['CNY']!.toPlainString(), '10');
    expect(abs['USD']!.toPlainString(), '2');

    expect(hasMixedSigns([Decimal.parse('-1'), Decimal.parse('0')]), isFalse);
    expect(hasMixedSigns([Decimal.parse('-1'), Decimal.parse('1')]), isTrue);

    expect(
      toneForSignedAmounts([Decimal.parse('10')], AmountTone.income),
      AmountTone.income,
    );
    expect(
      toneForSignedAmounts([Decimal.parse('-10')], AmountTone.income),
      AmountTone.expense,
    );
    expect(
      toneForSignedAmounts([Decimal.parse('-10')], AmountTone.expense),
      AmountTone.income,
    );
    expect(
      toneForSignedAmounts([Decimal.parse('-10')], AmountTone.neutral),
      AmountTone.neutral,
    );
    expect(
      toneForSignedAmounts(
        [Decimal.parse('-10'), Decimal.parse('5')],
        AmountTone.income,
      ),
      AmountTone.neutral,
    );
    expect(toneForSignedAmounts(const [], AmountTone.expense),
        AmountTone.expense);
  });

  testWidgets('AmountText 展示单币种、多币种与空多币种金额', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Column(
            children: [
              AmountText(
                Decimal.parse('12.345'),
                currency: 'CNY',
                tone: AmountTone.expense,
                showSign: true,
              ),
              AmountText.multi(const {}),
              AmountText.multi(
                {
                  'CNY': Decimal.parse('1234.5'),
                  'USD': Decimal.parse('2.3'),
                },
                tone: AmountTone.income,
                showSign: true,
              ),
              AmountText(
                Decimal.parse('-2.3'),
                currency: 'USD',
              ),
            ],
          ),
        ),
      ),
    );
    expect(find.text('-12.35 CNY'), findsOneWidget);
    expect(find.text('0.00'), findsOneWidget);
    expect(find.text('+1,234.50 CNY · +2.30 USD'), findsOneWidget);
    expect(find.text('-2.30 USD'), findsOneWidget);
  });
}
