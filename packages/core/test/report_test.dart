import 'package:master_bean_core/master_bean_core.dart';
import 'package:test/test.dart';

const book = '''2026-01-01 open Assets:Bank
2026-01-01 open Assets:Cash
2026-01-01 open Liabilities:CreditCard
2026-01-01 open Expenses:Food
2026-01-01 open Expenses:Transport
2026-01-01 open Income:Salary
2026-01-01 open Equity:Opening-Balances

2026-01-01 * "期初"
  Assets:Bank  10000 CNY
  Equity:Opening-Balances  -10000 CNY

2026-01-02 * "工资"
  Assets:Bank  20000 CNY
  Income:Salary  -20000 CNY

2026-01-03 * "午餐"
  Expenses:Food  35 CNY
  Assets:Cash  -35 CNY

2026-01-04 * "刷卡购物"
  Expenses:Food  58.5 CNY
  Liabilities:CreditCard  -58.5 CNY

2026-01-05 * "地铁"
  Expenses:Transport  5 CNY
  Assets:Cash  -5 CNY

2026-01-06 * "股票（complex 跳过）"
  Assets:Stock  10 AAPL {150 USD}
  Assets:Bank
''';

void main() {
  final report = LedgerReport.build(LedgerDocument.parse(book));

  group('LedgerReport', () {
    test('账户余额按货币求和', () {
      Map<String, Decimal> of(String account) =>
          report.lines.firstWhere((l) => l.account == account).amounts;
      expect(of('Assets:Bank')['CNY']!.toPlainString(), '30000');
      expect(of('Assets:Cash')['CNY']!.toPlainString(), '-40');
      expect(of('Liabilities:CreditCard')['CNY']!.toPlainString(), '-58.5');
      expect(of('Expenses:Food')['CNY']!.toPlainString(), '93.5');
      expect(of('Income:Salary')['CNY']!.toPlainString(), '-20000');
      expect(of('Equity:Opening-Balances')['CNY']!.toPlainString(), '-10000');
    });

    test('根账户合计与净资产', () {
      expect(report.totalUnder('Assets')['CNY']!.toPlainString(), '29960');
      expect(report.totalUnder('Liabilities')['CNY']!.toPlainString(), '-58.5');
      // 净资产 = 资产 + 负债（负债为负）= 29960 - 58.5
      final net = report.totalUnder('Assets')['CNY']! +
          report.totalUnder('Liabilities')['CNY']!;
      expect(net.toPlainString(), '29901.5');
      expect(report.totalUnder('Expenses')['CNY']!.toPlainString(), '98.5');
      expect(report.totalUnder('Income')['CNY']!.toPlainString(), '-20000');
    });

    test('试算平衡与 complex 计数', () {
      expect(report.trialResiduals['CNY']!.isZero, isTrue);
      expect(report.unbalancedCount, 0);
      expect(report.complexCount, 1);
      expect(report.linesUnder('Assets').length, 2);
    });

    test('取负用于负债/收入展示', () {
      final neg = LedgerReport.negate(report.totalUnder('Income'));
      expect(neg['CNY']!.toPlainString(), '20000');
    });
  });
}
