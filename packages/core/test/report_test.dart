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
      final net =
          report.totalUnder('Assets')['CNY']! +
          report.totalUnder('Liabilities')['CNY']!;
      expect(net.toPlainString(), '29901.5');
      expect(report.totalUnder('Expenses')['CNY']!.toPlainString(), '98.5');
      expect(report.totalUnder('Income')['CNY']!.toPlainString(), '-20000');
    });

    test('试算平衡、证券余额分离与 complex 计数', () {
      expect(report.trialResiduals['CNY']!.isZero, isTrue);
      // 成本交易现在参与试算：10 AAPL × 150 USD，现金腿留空。
      expect(report.trialResiduals['USD']!.toPlainString(), '1500');
      expect(report.unbalancedCount, 1);
      expect(report.complexCount, 0);
      // 证券份额不计入货币余额，资产行仍只有银行和现金。
      expect(report.linesUnder('Assets').length, 2);
      expect(report.totalUnder('Assets')['USD'], isNull);
    });

    test('取负用于负债/收入展示', () {
      final neg = LedgerReport.negate(report.totalUnder('Income'));
      expect(neg['CNY']!.toPlainString(), '20000');
    });
  });

  group('LedgerReport 时间范围', () {
    final doc = LedgerDocument.parse(book);

    test('from/to 为闭区间，覆盖两端当日', () {
      // 01-04 当天起 → 刷卡购物 + 地铁（complex 跳过）
      final r = LedgerReport.build(doc, from: DateTime(2026, 1, 4));
      expect(r.totalUnder('Expenses')['CNY']!.toPlainString(), '63.5');
      // 到 01-03 当天止 → 午餐 + 工资（不含 01-04/01-05）
      final r2 = LedgerReport.build(doc, to: DateTime(2026, 1, 3));
      expect(r2.totalUnder('Expenses')['CNY']!.toPlainString(), '35');
      expect(r2.totalUnder('Income')['CNY']!.toPlainString(), '-20000');
      // 01-03 ~ 01-04：午餐 + 刷卡购物
      final r3 = LedgerReport.build(
        doc,
        from: DateTime(2026, 1, 3),
        to: DateTime(2026, 1, 4),
      );
      expect(r3.totalUnder('Expenses')['CNY']!.toPlainString(), '93.5');
      expect(r3.totalUnder('Income'), isEmpty);
    });

    test('区间内无交易 → 空报表', () {
      final r = LedgerReport.build(
        doc,
        from: DateTime(2026, 1, 7),
        to: DateTime(2026, 1, 31),
      );
      expect(r.lines, isEmpty);
      expect(r.trialResiduals, isEmpty);
      expect(r.complexCount, 0);
      expect(r.unbalancedCount, 0);
      expect(
        LedgerReport.build(
          doc,
          from: DateTime(2025, 12, 1),
          to: DateTime(2025, 12, 31),
        ).lines,
        isEmpty,
      );
      // 范围内仅剩投资交易：证券份额不进入货币余额，但参与试算。
      final onlyInvestment = LedgerReport.build(
        doc,
        from: DateTime(2026, 1, 6),
        to: DateTime(2026, 1, 6),
      );
      expect(onlyInvestment.lines, isEmpty);
      expect(onlyInvestment.complexCount, 0);
      expect(onlyInvestment.unbalancedCount, 1);
      expect(onlyInvestment.trialResiduals['USD']!.toPlainString(), '1500');
    });

    test('单日区间只含当日交易', () {
      final r = LedgerReport.build(
        doc,
        from: DateTime(2026, 1, 2),
        to: DateTime(2026, 1, 2),
      );
      expect(r.totalUnder('Income')['CNY']!.toPlainString(), '-20000');
      expect(r.totalUnder('Expenses'), isEmpty);
      expect(
        r.linesUnder('Assets').single.amounts['CNY']!.toPlainString(),
        '20000',
      );
    });

    test('null 端不限制：与全量一致', () {
      final all = LedgerReport.build(doc);
      final open = LedgerReport.build(doc, from: DateTime(2000, 1, 1));
      expect(
        open.totalUnder('Expenses')['CNY']!.toPlainString(),
        all.totalUnder('Expenses')['CNY']!.toPlainString(),
      );
      expect(open.lines.length, all.lines.length);
      expect(open.complexCount, all.complexCount);
    });
  });
}
