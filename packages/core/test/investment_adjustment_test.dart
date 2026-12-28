import 'package:master_bean_core/master_bean_core.dart';
import 'package:test/test.dart';

const brokerAccount = 'Assets:Investments:HTZQ';
const cashAccount = '$brokerAccount:Cash';
const securityAccount = '$brokerAccount:SH-600519';
const commodity = 'SH-600519';

Decimal d(String value) => Decimal.parse(value);

String baseDoc({String transactions = ''}) =>
    '''
2026-01-01 open $brokerAccount
  type: "broker"
2026-01-01 open $cashAccount CNY
2026-01-01 open $securityAccount $commodity
2026-01-01 open Equity:Opening-Balances
2026-01-01 commodity $commodity
  name: "贵州茅台"
  code: "600519"
  market: "A"
  type: "stock"
  quote: "CNY"
$transactions
''';

const buyCny = '''
2026-01-05 * "" "买入"
  Assets:Investments:HTZQ:Cash  -150000 CNY
  Assets:Investments:HTZQ:SH-600519  100 SH-600519 {1500 CNY, 2026-01-05}
''';

const buyCnySecond = '''
2026-02-10 * "" "买入"
  Assets:Investments:HTZQ:Cash  -80000 CNY
  Assets:Investments:HTZQ:SH-600519  50 SH-600519 {1600 CNY, 2026-02-10}
''';

void main() {
  group('期初持仓', () {
    test('空账户按目标份额与每份成本建立期初批次', () {
      final doc = LedgerDocument.parse(baseDoc());
      final plan = planInvestmentAdjustment(
        doc: doc,
        account: securityAccount,
        commodity: commodity,
        date: '2026-01-01',
        currency: 'CNY',
        targetUnits: d('100'),
        targetCostPerUnit: d('1400'),
      );

      expect(plan.isOpening, isTrue);
      expect(plan.currentLots, isEmpty);
      expect(plan.currentUnits, d('0'));
      expect(plan.currentCostBasis, d('0'));
      expect(plan.currentAverageCost, d('0'));
      expect(plan.targetCostBasis, d('140000'));
      expect(plan.acquiredDate, '2026-01-01');
      expect(plan.hasAdjustment, isTrue);

      final txn = plan.transaction!;
      expect(formatTransaction(txn), [
        '2026-01-01 * "" "期初持仓"',
        '  $securityAccount  100.00 $commodity {1400.00 CNY, 2026-01-01}',
        '  Equity:Opening-Balances  -140000.00 CNY',
      ]);
      expect(checkBalance(txn).balanced, isTrue);

      doc.appendTransaction(txn);
      final parsed = LedgerDocument.parse(doc.toText());
      expect(parsed.transactions.single.hasComplexPostings, isFalse);
      final report = InvestmentReport.build(parsed);
      final holding = report.holdings.single;
      expect(holding.units, d('100'));
      expect(holding.costBasis, d('140000'));
      expect(holding.averageCost, d('1400'));
      expect(report.realizedGain, isEmpty);
      expect(LedgerReport.build(parsed).trialResiduals['CNY'], d('0'));
    });

    test('空账户目标份额为 0 不生成交易', () {
      final doc = LedgerDocument.parse(baseDoc());
      final plan = planInvestmentAdjustment(
        doc: doc,
        account: securityAccount,
        commodity: commodity,
        date: '2026-01-01',
        currency: 'CNY',
        targetUnits: d('0'),
        targetCostPerUnit: d('0'),
      );
      expect(plan.isOpening, isTrue);
      expect(plan.hasAdjustment, isFalse);
      expect(plan.transaction, isNull);
      expect(
        () => buildInvestmentAdjustment(
          doc: doc,
          account: securityAccount,
          commodity: commodity,
          date: '2026-01-01',
          currency: 'CNY',
          targetUnits: d('0'),
          targetCostPerUnit: d('0'),
        ),
        throwsStateError,
      );
    });

    test('期初批次参与后续 FIFO 卖出', () {
      final doc = LedgerDocument.parse(baseDoc());
      final plan = planInvestmentAdjustment(
        doc: doc,
        account: securityAccount,
        commodity: commodity,
        date: '2026-01-01',
        currency: 'CNY',
        targetUnits: d('100'),
        targetCostPerUnit: d('1400'),
        acquiredDate: '2025-06-15',
      );
      doc.appendTransaction(plan.transaction!);
      doc.appendTransaction(
        buildBuy(
          date: '2026-01-05',
          securityAccount: securityAccount,
          cashAccount: cashAccount,
          feeAccount: 'Expenses:Investments:Fees',
          commodity: commodity,
          units: d('100'),
          price: d('1600'),
          currency: 'CNY',
        ),
      );
      final sale = planSell(
        doc,
        date: '2026-02-01',
        securityAccount: securityAccount,
        commodity: commodity,
        cashAccount: cashAccount,
        feeAccount: 'Expenses:Investments:Fees',
        gainAccount: 'Income:Investments:Gains',
        units: d('150'),
        price: d('1700'),
        currency: 'CNY',
      );
      expect(sale.lots.map((lot) => lot.lot.acquiredDate), [
        '2025-06-15',
        '2026-01-05',
      ]);
      expect(sale.lots.map((lot) => lot.units.toPlainString()), ['100', '50']);
      expect(sale.costBasis.toPlainString(), '220000');
      expect(sale.gain.toPlainString(), '35000');
    });
  });

  group('planInvestmentAdjustment 对账', () {
    test('已有持仓：平掉旧批次并重建目标批次，差额进入余额调整权益', () {
      final doc = LedgerDocument.parse(baseDoc(transactions: buyCny));
      final plan = planInvestmentAdjustment(
        doc: doc,
        account: securityAccount,
        commodity: commodity,
        date: '2026-02-01',
        currency: 'CNY',
        targetUnits: d('120'),
        targetCostPerUnit: d('1400'),
      );

      expect(plan.isOpening, isFalse);
      expect(plan.currentLots, hasLength(1));
      expect(plan.currentUnits, d('100'));
      expect(plan.currentCostBasis, d('150000'));
      expect(plan.currentAverageCost, d('1500'));
      expect(plan.acquiredDate, '2026-01-05');
      expect(plan.unitsDelta, d('20'));
      expect(plan.targetCostBasis, d('168000'));
      expect(plan.costBasisDelta, d('18000'));
      expect(plan.hasAdjustment, isTrue);

      final txn = plan.transaction!;
      expect(formatTransaction(txn), [
        '2026-02-01 * "" "持仓调整"',
        '  $securityAccount  -100.00 $commodity {1500.00 CNY, 2026-01-05}',
        '  $securityAccount  120.00 $commodity {1400.00 CNY, 2026-01-05}',
        '  Equity:Balance-Adjustments  -18000.00 CNY',
      ]);
      expect(checkBalance(txn).balanced, isTrue);

      doc.appendOpen(
        date: '2026-02-01',
        account: adjustmentEquityAccount,
        name: '余额调整',
      );
      doc.appendTransaction(txn);
      final parsed = LedgerDocument.parse(doc.toText());
      final report = InvestmentReport.build(parsed);
      final holding = report.holdings.single;
      expect(holding.units, d('120'));
      expect(holding.costBasis, d('168000'));
      expect(holding.averageCost, d('1400'));
      expect(report.realizedGain, isEmpty);
      expect(report.warnings, isEmpty);
      expect(LedgerReport.build(parsed).trialResiduals['CNY'], d('0'));
    });

    test('多个旧批次合并为目标单一批次，默认沿用最早取得日期', () {
      final doc = LedgerDocument.parse(
        baseDoc(transactions: '$buyCny$buyCnySecond'),
      );
      final plan = planInvestmentAdjustment(
        doc: doc,
        account: securityAccount,
        commodity: commodity,
        date: '2026-03-01',
        currency: 'CNY',
        targetUnits: d('120'),
        targetCostPerUnit: d('1400'),
        acquiredDate: '2025-06-15',
      );

      expect(plan.currentLots, hasLength(2));
      expect(plan.currentUnits, d('150'));
      expect(plan.currentCostBasis, d('230000'));
      expect(plan.acquiredDate, '2025-06-15');
      final txn = plan.transaction!;
      expect(txn.postings, hasLength(4));
      expect(txn.postings[0].amount.toString(), '-100.00 $commodity');
      expect(txn.postings[0].cost!.date, '2026-01-05');
      expect(txn.postings[1].amount.toString(), '-50.00 $commodity');
      expect(txn.postings[1].cost!.date, '2026-02-10');
      expect(txn.postings[2].amount.toString(), '120.00 $commodity');
      expect(txn.postings[2].cost!.date, '2025-06-15');
      expect(txn.postings[3].account, adjustmentEquityAccount);
      expect(txn.postings[3].amount.toString(), '62000.00 CNY');
      expect(checkBalance(txn).balanced, isTrue);

      doc.appendOpen(
        date: '2026-03-01',
        account: adjustmentEquityAccount,
        name: '余额调整',
      );
      doc.appendTransaction(txn);
      final report = InvestmentReport.build(LedgerDocument.parse(doc.toText()));
      final holding = report.holdings.single;
      expect(holding.units, d('120'));
      expect(holding.costBasis, d('168000'));
      expect(report.realizedGain, isEmpty);
      expect(report.warnings, isEmpty);
    });

    test('只调整每份成本时份额不变、差额进入权益', () {
      final doc = LedgerDocument.parse(baseDoc(transactions: buyCny));
      final plan = planInvestmentAdjustment(
        doc: doc,
        account: securityAccount,
        commodity: commodity,
        date: '2026-02-01',
        currency: 'CNY',
        targetUnits: d('100'),
        targetCostPerUnit: d('1400'),
      );

      expect(plan.unitsDelta, d('0'));
      expect(plan.costBasisDelta, d('-10000'));
      final txn = plan.transaction!;
      expect(checkBalance(txn).balanced, isTrue);
      expect(
        txn.postings
            .firstWhere((p) => p.account == adjustmentEquityAccount)
            .amount
            .toString(),
        '10000.00 CNY',
      );

      doc.appendTransaction(txn);
      final holding = InvestmentReport.build(doc).holdings.single;
      expect(holding.units, d('100'));
      expect(holding.costBasis, d('140000'));
      expect(holding.averageCost, d('1400'));
    });

    test('目标份额为 0 时清空持仓并冲回成本权益', () {
      final doc = LedgerDocument.parse(baseDoc(transactions: buyCny));
      final plan = planInvestmentAdjustment(
        doc: doc,
        account: securityAccount,
        commodity: commodity,
        date: '2026-02-01',
        currency: 'CNY',
        targetUnits: d('0'),
        targetCostPerUnit: d('0'),
      );

      expect(plan.isOpening, isFalse);
      expect(plan.hasAdjustment, isTrue);
      expect(plan.targetCostPerUnit, d('0'));
      final txn = plan.transaction!;
      expect(txn.postings, hasLength(2));
      expect(txn.postings[0].amount.toString(), '-100.00 $commodity');
      expect(txn.postings[1].account, adjustmentEquityAccount);
      expect(txn.postings[1].amount.toString(), '150000.00 CNY');
      expect(checkBalance(txn).balanced, isTrue);

      doc.appendTransaction(txn);
      final report = InvestmentReport.build(doc);
      expect(report.holdings, isEmpty);
      expect(report.realizedGain, isEmpty);
      expect(report.warnings, isEmpty);
    });

    test('指定日期只统计该日期之前的流水', () {
      final doc = LedgerDocument.parse(
        baseDoc(transactions: '$buyCny$buyCnySecond'),
      );
      final plan = planInvestmentAdjustment(
        doc: doc,
        account: securityAccount,
        commodity: commodity,
        date: '2026-01-10',
        currency: 'CNY',
        targetUnits: d('100'),
        targetCostPerUnit: d('1500'),
      );
      expect(plan.currentLots, hasLength(1));
      expect(plan.currentUnits, d('100'));
      expect(plan.currentCostBasis, d('150000'));
      expect(plan.hasAdjustment, isFalse);
      expect(plan.transaction, isNull);
    });

    test('份额与每份成本一致时不生成交易', () {
      final doc = LedgerDocument.parse(baseDoc(transactions: buyCny));
      final plan = planInvestmentAdjustment(
        doc: doc,
        account: securityAccount,
        commodity: commodity,
        date: '2026-02-01',
        currency: 'CNY',
        targetUnits: d('100'),
        targetCostPerUnit: d('1500'),
      );
      expect(plan.hasAdjustment, isFalse);
      expect(plan.transaction, isNull);
      expect(
        () => buildInvestmentAdjustment(
          doc: doc,
          account: securityAccount,
          commodity: commodity,
          date: '2026-02-01',
          currency: 'CNY',
          targetUnits: d('100'),
          targetCostPerUnit: d('1500'),
        ),
        throwsStateError,
      );
    });

    test('多成本币种只调整所选币种，其他成本币种持仓保持不变', () {
      final doc = LedgerDocument.parse(
        baseDoc(
          transactions:
              '$buyCny'
              '2026-01-06 * "" "美元买入"\n'
              '  Equity:Opening-Balances  -1500 USD\n'
              '  $securityAccount  1 $commodity {1500 USD, 2026-01-06}\n',
        ),
      );
      final plan = planInvestmentAdjustment(
        doc: doc,
        account: securityAccount,
        commodity: commodity,
        date: '2026-02-01',
        currency: 'CNY',
        targetUnits: d('80'),
        targetCostPerUnit: d('1400'),
      );
      expect(plan.currentUnits, d('100'));
      expect(plan.currentLots.single.currency, 'CNY');
      final txn = plan.transaction!;
      expect(txn.postings.every((p) => p.amount!.currency != 'USD'), isTrue);
      expect(checkBalance(txn).balanced, isTrue);

      doc.appendOpen(
        date: '2026-02-01',
        account: adjustmentEquityAccount,
        name: '余额调整',
      );
      doc.appendTransaction(txn);
      final holdings = InvestmentReport.build(doc).holdings;
      expect(holdings, hasLength(2));
      final cny = holdings.firstWhere((h) => h.costCurrency == 'CNY');
      final usd = holdings.firstWhere((h) => h.costCurrency == 'USD');
      expect(cny.units, d('80'));
      expect(cny.costBasis, d('112000'));
      expect(usd.units, d('1'));
      expect(usd.costBasis, d('1500'));
    });

    test('显式指定对方权益账户时以传入值为准', () {
      final doc = LedgerDocument.parse(baseDoc(transactions: buyCny));
      final txn = buildInvestmentAdjustment(
        doc: doc,
        account: securityAccount,
        commodity: commodity,
        date: '2026-02-01',
        currency: 'CNY',
        targetUnits: d('120'),
        targetCostPerUnit: d('1400'),
        equityAccount: 'Equity:Custom',
        narration: '自定义',
      );
      expect(txn.narration, '自定义');
      expect(
        txn.postings.firstWhere((p) => p.account == 'Equity:Custom').account,
        'Equity:Custom',
      );
    });
  });

  group('planInvestmentAdjustment 校验', () {
    test('非法日期、份额与成本被拒绝', () {
      final doc = LedgerDocument.parse(baseDoc(transactions: buyCny));
      for (final call in [
        () => planInvestmentAdjustment(
          doc: doc,
          account: securityAccount,
          commodity: commodity,
          date: '2026-02-30',
          currency: 'CNY',
          targetUnits: d('10'),
          targetCostPerUnit: d('10'),
        ),
        () => planInvestmentAdjustment(
          doc: doc,
          account: securityAccount,
          commodity: commodity,
          date: '2026-02-01',
          currency: 'CNY',
          targetUnits: d('-1'),
          targetCostPerUnit: d('10'),
        ),
        () => planInvestmentAdjustment(
          doc: doc,
          account: securityAccount,
          commodity: commodity,
          date: '2026-02-01',
          currency: 'CNY',
          targetUnits: d('10'),
          targetCostPerUnit: d('0'),
        ),
        () => planInvestmentAdjustment(
          doc: doc,
          account: securityAccount,
          commodity: commodity,
          date: '2026-02-01',
          currency: 'CNY',
          targetUnits: d('10'),
          targetCostPerUnit: d('10'),
          acquiredDate: '2026-02-02',
        ),
        () => planInvestmentAdjustment(
          doc: doc,
          account: securityAccount,
          commodity: commodity,
          date: '2026-02-01',
          currency: 'cny',
          targetUnits: d('10'),
          targetCostPerUnit: d('10'),
        ),
      ]) {
        expect(call, throwsArgumentError);
      }
    });

    test('账户未 open、平台账户与现金账户被拒绝', () {
      final doc = LedgerDocument.parse(baseDoc(transactions: buyCny));
      expect(
        () => planInvestmentAdjustment(
          doc: doc,
          account: 'Assets:Investments:HTZQ:SH-000001',
          commodity: commodity,
          date: '2026-02-01',
          currency: 'CNY',
          targetUnits: d('10'),
          targetCostPerUnit: d('10'),
        ),
        throwsStateError,
      );
      expect(
        () => planInvestmentAdjustment(
          doc: doc,
          account: brokerAccount,
          commodity: commodity,
          date: '2026-02-01',
          currency: 'CNY',
          targetUnits: d('10'),
          targetCostPerUnit: d('10'),
        ),
        throwsArgumentError,
      );
      expect(
        () => planInvestmentAdjustment(
          doc: doc,
          account: cashAccount,
          commodity: 'CNY',
          date: '2026-02-01',
          currency: 'CNY',
          targetUnits: d('10'),
          targetCostPerUnit: d('1'),
        ),
        throwsArgumentError,
      );
    });
  });

  group('默认摘要语言', () {
    test('期初与持仓调整按 languageCode 生成英文摘要', () {
      final doc = LedgerDocument.parse(baseDoc());
      final opening = buildInvestmentAdjustment(
        doc: doc,
        account: securityAccount,
        commodity: commodity,
        date: '2026-01-01',
        currency: 'CNY',
        targetUnits: d('100'),
        targetCostPerUnit: d('1400'),
        languageCode: 'en',
      );
      expect(opening.narration, 'Opening holding');

      final adjustment = buildInvestmentAdjustment(
        doc: LedgerDocument.parse(baseDoc(transactions: buyCny)),
        account: securityAccount,
        commodity: commodity,
        date: '2026-02-01',
        currency: 'CNY',
        targetUnits: d('120'),
        targetCostPerUnit: d('1400'),
        languageCode: 'en-US',
      );
      expect(adjustment.narration, 'Holding adjustment');

      final custom = buildInvestmentAdjustment(
        doc: doc,
        account: securityAccount,
        commodity: commodity,
        date: '2026-01-01',
        currency: 'CNY',
        targetUnits: d('100'),
        targetCostPerUnit: d('1400'),
        narration: 'Custom holding',
        languageCode: 'en',
      );
      expect(custom.narration, 'Custom holding');

      final chinese = buildInvestmentAdjustment(
        doc: doc,
        account: securityAccount,
        commodity: commodity,
        date: '2026-01-01',
        currency: 'CNY',
        targetUnits: d('100'),
        targetCostPerUnit: d('1400'),
      );
      expect(chinese.narration, '期初持仓');
    });
  });
}
