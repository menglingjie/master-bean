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

    test('仅有 @ 价格的证券不计入货币余额并形成投资持仓', () {
      final doc = LedgerDocument.parse(
        '2026-01-01 commodity AAPL\n'
        '  type: "stock"\n'
        '2026-01-01 * "带价格的股票"\n'
        '  Assets:Stock   2 AAPL @ 50 USD\n'
        '  Assets:Cash  -100 USD\n',
      );

      expect(doc.transactions.single.hasComplexPostings, isFalse);
      expect(checkBalance(doc.transactions.single.txn).balanced, isTrue);
      expect(securityCommodities(doc), contains('AAPL'));
      expect(securityCommodities(doc), isNot(contains('USD')));

      final cashReport = LedgerReport.build(doc);
      expect(cashReport.trialResiduals['USD']!.isZero, isTrue);
      expect(cashReport.linesUnder('Assets'), hasLength(1));
      expect(cashReport.linesUnder('Assets').single.account, 'Assets:Cash');
      expect(cashReport.totalUnder('Assets')['USD']!.toPlainString(), '-100');
      expect(cashReport.totalUnder('Assets')['AAPL'], isNull);

      final holding = InvestmentReport.build(doc).holdings.single;
      expect(holding.commodity, 'AAPL');
      expect(holding.units.toPlainString(), '2');
      expect(holding.costBasis.toPlainString(), '100');
      expect(holding.costCurrency, 'USD');
      expect(holding.marketValue.toPlainString(), '100');
    });

    test('普通外汇 price 指令不会把货币误判为证券', () {
      final doc = LedgerDocument.parse(
        '2026-01-01 * "持有美元"\n'
        '  Assets:Cash             100 USD\n'
        '  Equity:Opening-Balances -100 USD\n'
        '2026-01-02 price USD 7.2 CNY\n',
      );

      expect(securityCommodities(doc), isEmpty);
      expect(InvestmentReport.build(doc).holdings, isEmpty);
      expect(
        LedgerReport.build(doc).totalUnder('Assets')['USD']!.toPlainString(),
        '100',
      );
    });

    test('取负用于负债/收入展示', () {
      final neg = LedgerReport.negate(report.totalUnder('Income'));
      expect(neg['CNY']!.toPlainString(), '20000');
    });
  });

  group('外币兑换与证券识别', () {
    test('USD @ CNY 换汇不把 USD 误判为证券', () {
      final doc = LedgerDocument.parse(
        '2026-01-01 open Assets:Cash CNY\n'
        '2026-01-01 open Assets:USDCash USD\n'
        '2026-01-01 * "换汇"\n'
        '  Assets:Cash     -720 CNY\n'
        '  Assets:USDCash   100 USD @ 7.2 CNY\n',
      );

      expect(securityCommodities(doc), isEmpty);
      expect(InvestmentReport.build(doc).holdings, isEmpty);

      final report = LedgerReport.build(doc);
      expect(report.totalUnder('Assets')['USD']!.toPlainString(), '100');
      expect(report.totalUnder('Assets')['CNY']!.toPlainString(), '-720');
      expect(
        report.lines
            .firstWhere((l) => l.account == 'Assets:USDCash')
            .amounts['USD']!
            .toPlainString(),
        '100',
      );
      // 换汇按 weight 参与试算：100 USD × 7.2 = 720 CNY，与现金腿平衡。
      expect(report.trialResiduals['CNY']!.isZero, isTrue);
    });

    test('CNY @ USD 反向换汇同样不把 CNY 误判为证券', () {
      final doc = LedgerDocument.parse(
        '2026-01-02 open Assets:USDCash USD\n'
        '2026-01-02 open Assets:CNYCash CNY\n'
        '2026-01-02 * "反向换汇"\n'
        '  Assets:USDCash   -100 USD\n'
        '  Assets:CNYCash    800 CNY @ 0.125 USD\n',
      );

      expect(securityCommodities(doc), isEmpty);
      expect(InvestmentReport.build(doc).holdings, isEmpty);

      final report = LedgerReport.build(doc);
      expect(report.totalUnder('Assets')['CNY']!.toPlainString(), '800');
      expect(report.totalUnder('Assets')['USD']!.toPlainString(), '-100');
      expect(report.trialResiduals['USD']!.isZero, isTrue);
    });

    test('显式声明的股票/基金/ETF 仍识别为证券并形成持仓', () {
      final doc = LedgerDocument.parse(
        '2026-01-01 commodity AAPL\n'
        '  type: "stock"\n'
        '2026-01-01 commodity FUND-005827\n'
        '  type: "fund"\n'
        '2026-01-01 commodity SPY\n'
        '  type: "etf"\n'
        '2026-01-01 * "买入股票"\n'
        '  Assets:Stock   2 AAPL @ 50 USD\n'
        '  Assets:Cash  -100 USD\n'
        '2026-01-02 * "买入基金"\n'
        '  Assets:Fund   10 FUND-005827 @ 2 CNY\n'
        '  Assets:Cash  -20 CNY\n'
        '2026-01-03 * "买入ETF"\n'
        '  Assets:ETF   1 SPY @ 400 USD\n'
        '  Assets:Cash  -400 USD\n',
      );

      expect(
        securityCommodities(doc),
        containsAll(['AAPL', 'FUND-005827', 'SPY']),
      );
      expect(securityCommodities(doc), isNot(contains('USD')));
      expect(securityCommodities(doc), isNot(contains('CNY')));

      final holdings = InvestmentReport.build(doc).holdings;
      expect(
        holdings.map((h) => h.commodity),
        containsAll(['AAPL', 'FUND-005827', 'SPY']),
      );

      // 证券份额不计入货币余额，但现金腿的 USD/CNY 余额保留。
      final report = LedgerReport.build(doc);
      expect(report.totalUnder('Assets')['USD']!.toPlainString(), '-500');
      expect(report.totalUnder('Assets')['CNY']!.toPlainString(), '-20');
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

  group('LedgerReport 收支基本统计', () {
    test('费用退款与收入红冲保留代数和', () {
      final report = LedgerReport.build(
        LedgerDocument.parse(
          '2026-01-02 * "消费"\n'
          '  Expenses:Food  100 CNY\n'
          '  Assets:Cash  -100 CNY\n'
          '2026-01-03 * "退款"\n'
          '  Expenses:Food  -30 CNY\n'
          '  Assets:Cash  30 CNY\n'
          '2026-01-04 * "工资"\n'
          '  Income:Salary  -1000 CNY\n'
          '  Assets:Cash  1000 CNY\n'
          '2026-01-05 * "工资红冲"\n'
          '  Income:Salary  200 CNY\n'
          '  Assets:Cash  -200 CNY\n',
        ),
      );

      expect(report.totalUnder('Expenses')['CNY']!.toPlainString(), '70');
      expect(report.totalUnder('Income')['CNY']!.toPlainString(), '-800');
    });

    test('资产与负债之间的转账不产生收支记录', () {
      final report = LedgerReport.build(
        LedgerDocument.parse(
          '2026-01-01 * "期初"\n'
          '  Assets:Bank  1000 CNY\n'
          '  Liabilities:CreditCard  -200 CNY\n'
          '  Equity:Opening-Balances  -800 CNY\n'
          '2026-01-02 * "银行取现"\n'
          '  Assets:Cash  100 CNY\n'
          '  Assets:Bank  -100 CNY\n'
          '2026-01-03 * "偿还信用卡"\n'
          '  Liabilities:CreditCard  50 CNY\n'
          '  Assets:Bank  -50 CNY\n',
        ),
      );

      expect(report.linesUnder('Expenses'), isEmpty);
      expect(report.linesUnder('Income'), isEmpty);
      expect(
        report.totalUnder('Assets')['CNY']!.toPlainString(),
        '950',
      );
      expect(
        report.totalUnder('Liabilities')['CNY']!.toPlainString(),
        '-150',
      );
    });

    test('多币种余额与收支按币种分别累计', () {
      final report = LedgerReport.build(
        LedgerDocument.parse(
          '2026-01-02 * "多币种消费"\n'
          '  Expenses:Food  100 CNY\n'
          '  Expenses:Transport  10 USD\n'
          '  Assets:Cash  -100 CNY\n'
          '  Assets:Cash  -10 USD\n'
          '2026-01-03 * "收入"\n'
          '  Income:Salary  -1000 CNY\n'
          '  Income:Salary  -100 USD\n'
          '  Assets:Cash  1000 CNY\n'
          '  Assets:Cash  100 USD\n',
        ),
      );

      final expenses = report.totalUnder('Expenses');
      expect(expenses['CNY']!.toPlainString(), '100');
      expect(expenses['USD']!.toPlainString(), '10');
      final income = report.totalUnder('Income');
      expect(income['CNY']!.toPlainString(), '-1000');
      expect(income['USD']!.toPlainString(), '-100');
    });

    test('from 晚于 to 时返回空报表', () {
      final report = LedgerReport.build(
        LedgerDocument.parse(
          '2026-01-02 * "午餐"\n'
          '  Expenses:Food  10 CNY\n'
          '  Assets:Cash  -10 CNY\n',
        ),
        from: DateTime(2026, 2, 1),
        to: DateTime(2026, 1, 1),
      );
      expect(report.lines, isEmpty);
      expect(report.trialResiduals, isEmpty);
      expect(report.unbalancedCount, 0);
      expect(report.complexCount, 0);
    });

    test('范围过滤同样限制不平衡与 complex 计数', () {
      final doc = LedgerDocument.parse(
        '2026-01-02 * "范围内不平衡"\n'
        '  Expenses:Food  10 CNY\n'
        '  Assets:Cash  -9 CNY\n'
        '2026-02-02 * "范围外 complex"\n'
        '  Assets:Stock  1 AAPL {{10 USD}}\n'
        '  Assets:Cash  -10 USD\n',
      );
      final january = LedgerReport.build(
        doc,
        from: DateTime(2026, 1, 1),
        to: DateTime(2026, 1, 31),
      );
      expect(january.unbalancedCount, 1);
      expect(january.complexCount, 0);
      expect(january.trialResiduals['CNY']!.toPlainString(), '1');

      final february = LedgerReport.build(
        doc,
        from: DateTime(2026, 2, 1),
        to: DateTime(2026, 2, 28),
      );
      expect(february.unbalancedCount, 0);
      expect(february.complexCount, 1);
      expect(february.lines, isEmpty);
    });

    test('ReportLine.negated 与 LedgerReport.negate 取负且不修改原值', () {
      final amounts = {
        'CNY': Decimal.parse('10'),
        'USD': Decimal.parse('-2.5'),
      };
      final line = ReportLine('Assets:Cash', amounts);
      final negated = line.negated();
      expect(negated.account, 'Assets:Cash');
      expect(negated.amounts['CNY']!.toPlainString(), '-10');
      expect(negated.amounts['USD']!.toPlainString(), '2.5');
      expect(amounts['CNY']!.toPlainString(), '10');

      final negatedMap = LedgerReport.negate(amounts);
      expect(negatedMap['CNY']!.toPlainString(), '-10');
      expect(negatedMap['USD']!.toPlainString(), '2.5');
      expect(amounts['USD']!.toPlainString(), '-2.5');
      expect(LedgerReport.negate(const {}), isEmpty);
    });
  });
}
