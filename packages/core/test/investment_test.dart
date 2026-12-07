import 'package:master_bean_core/master_bean_core.dart';
import 'package:test/test.dart';

const securityAccount = 'Assets:Investments:HTZQ:SH-600519';
const cashAccount = 'Assets:Investments:HTZQ:Cash';
const feeAccount = 'Expenses:Investments:Fees';
const gainAccount = 'Income:Investments:Gains';
const commodity = 'SH-600519';

Decimal d(String value) => Decimal.parse(value);

LedgerDocument buildTwoBuys() {
  final doc = LedgerDocument.parse('');
  for (final (date, price) in [
    ('2026-01-05', '1500'),
    ('2026-02-10', '1600'),
  ]) {
    doc.appendTransaction(
      buildBuy(
        date: date,
        securityAccount: securityAccount,
        cashAccount: cashAccount,
        feeAccount: feeAccount,
        commodity: commodity,
        units: d('100'),
        price: d(price),
        currency: 'CNY',
        fee: d('5'),
        narration: '买入 贵州茅台',
      ),
    );
  }
  return doc;
}

void main() {
  group('买入构造', () {
    test('现金、成本与手续费严格平衡', () {
      final plan = planBuy(
        date: '2026-01-05',
        securityAccount: securityAccount,
        cashAccount: cashAccount,
        feeAccount: feeAccount,
        commodity: commodity,
        units: d('100'),
        price: d('1500'),
        currency: 'CNY',
        fee: d('5'),
      );
      expect(plan.tradeAmount.toPlainString(), '150000');
      expect(plan.cashAmount.toPlainString(), '150005');
      expect(plan.transaction.postings, hasLength(3));
      expect(checkBalance(plan.transaction).balanced, isTrue);
      expect(plan.transaction.postings[1].cost!.date, '2026-01-05');
    });

    test('按金额申购估算份额，最终金额以份额×净值为准', () {
      final units = unitsForAmount(
        amount: d('1000'),
        price: d('1.25'),
        fee: d('1'),
      );
      expect(units.toPlainString(), '799.2000');
      final plan = planBuy(
        date: '2026-01-05',
        securityAccount: 'Assets:Investments:HTZQ:FUND-110020',
        cashAccount: cashAccount,
        feeAccount: feeAccount,
        commodity: 'FUND-110020',
        units: units,
        price: d('1.25'),
        currency: 'CNY',
        fee: d('1'),
      );
      expect(plan.cashAmount.toPlainString(), '1000.000000');
      expect(checkBalance(plan.transaction).balanced, isTrue);
    });

    test('零手续费不生成费用 posting', () {
      final plan = planBuy(
        date: '2026-01-05',
        securityAccount: securityAccount,
        cashAccount: cashAccount,
        feeAccount: feeAccount,
        commodity: commodity,
        units: d('1'),
        price: d('100'),
        currency: 'CNY',
      );
      expect(plan.transaction.postings, hasLength(2));
      expect(checkBalance(plan.transaction).balanced, isTrue);
    });
  });

  group('FIFO 卖出与投资报表', () {
    test('跨批次卖出生成显式成本并计算收益', () {
      final doc = buildTwoBuys();
      final plan = planSell(
        doc,
        date: '2026-03-01',
        securityAccount: securityAccount,
        commodity: commodity,
        cashAccount: cashAccount,
        feeAccount: feeAccount,
        gainAccount: gainAccount,
        units: d('150'),
        price: d('1680'),
        currency: 'CNY',
        fee: d('5'),
      );
      expect(plan.lots, hasLength(2));
      expect(plan.lots[0].units.toPlainString(), '100');
      expect(plan.lots[0].lot.acquiredDate, '2026-01-05');
      expect(plan.lots[1].units.toPlainString(), '50');
      expect(plan.lots[1].lot.acquiredDate, '2026-02-10');
      expect(plan.costBasis.toPlainString(), '230000');
      expect(plan.proceeds.toPlainString(), '252000');
      expect(plan.gain.toPlainString(), '22000');
      expect(plan.cashAmount.toPlainString(), '251995');
      expect(plan.netGain.toPlainString(), '21995');
      expect(checkBalance(plan.transaction).balanced, isTrue);
      // 两条证券 posting + 现金 + 费用 + 收益。
      expect(plan.transaction.postings, hasLength(5));
      expect(plan.transaction.postings[0].cost!.date, '2026-01-05');
      expect(plan.transaction.postings[1].cost!.date, '2026-02-10');
    });

    test('剩余持仓、成本/市值、已实现盈亏与费用', () {
      final doc = buildTwoBuys();
      doc.appendTransaction(
        buildSell(
          doc,
          date: '2026-03-01',
          securityAccount: securityAccount,
          commodity: commodity,
          cashAccount: cashAccount,
          feeAccount: feeAccount,
          gainAccount: gainAccount,
          units: d('150'),
          price: d('1680'),
          currency: 'CNY',
          fee: d('5'),
        ),
      );
      doc.appendPrice(
        date: '2026-03-02',
        commodity: commodity,
        amount: Amount(d('1700'), 'CNY'),
      );

      final report = InvestmentReport.build(doc);
      expect(report.warnings, isEmpty);
      expect(report.holdings, hasLength(1));
      final holding = report.holdings.single;
      expect(holding.account, securityAccount);
      expect(holding.broker, 'HTZQ');
      expect(holding.units.toPlainString(), '50');
      expect(holding.costBasis.toPlainString(), '80000');
      expect(holding.averageCost.toPlainString(), '1600.000000');
      expect(holding.marketValue.toPlainString(), '85000');
      expect(holding.unrealizedGain.toPlainString(), '5000');
      expect(report.realizedGain['CNY']!.toPlainString(), '22000');
      expect(report.fees['CNY']!.toPlainString(), '15');
      expect(report.totalCost['CNY']!.toPlainString(), '80000');
      expect(report.totalMarketValue['CNY']!.toPlainString(), '85000');
      expect(report.totalUnrealizedGain['CNY']!.toPlainString(), '5000');
      expect(report.holdingsUnderBroker('HTZQ'), hasLength(1));
      expect(report.holdingsForCommodity(commodity), hasLength(1));

      // 货币报表不把 50 股当作 50 CNY；现金腿仍准确汇总。
      final cashReport = LedgerReport.build(doc);
      expect(cashReport.linesUnder('Assets'), hasLength(1));
      expect(cashReport.totalUnder('Assets')['CNY']!.toPlainString(), '-58015');
      for (final entry in doc.transactions) {
        expect(checkBalance(entry.txn).balanced, isTrue);
      }
    });

    test('无净值时回退成本估值', () {
      final doc = buildTwoBuys();
      final report = InvestmentReport.build(doc);
      final holding = report.holdings.single;
      expect(holding.hasMarketPrice, isFalse);
      // 交易中的价格优先作为回退；本例买入只有成本，因此回退成本。
      expect(holding.marketValue, holding.costBasis);
    });

    test('没有 price 指令时回退到最近交易价格', () {
      final doc = buildTwoBuys();
      doc.appendTransaction(
        buildSell(
          doc,
          date: '2026-03-01',
          securityAccount: securityAccount,
          commodity: commodity,
          cashAccount: cashAccount,
          feeAccount: feeAccount,
          gainAccount: gainAccount,
          units: d('150'),
          price: d('1680'),
          currency: 'CNY',
        ),
      );
      final holding = InvestmentReport.build(doc).holdings.single;
      expect(holding.price!.fromPriceDirective, isFalse);
      expect(holding.marketValue.toPlainString(), '84000');
    });

    test('多币种成本与市值按币种分列', () {
      final doc = buildTwoBuys();
      doc.appendTransaction(
        buildBuy(
          date: '2026-02-11',
          securityAccount: 'Assets:Investments:HTZQ:US-AAPL',
          cashAccount: cashAccount,
          feeAccount: feeAccount,
          commodity: 'US-AAPL',
          units: d('10'),
          price: d('150'),
          currency: 'USD',
          fee: d('1'),
        ),
      );
      doc.appendPrice(
        date: '2026-03-01',
        commodity: commodity,
        amount: Amount(d('1700'), 'CNY'),
      );
      doc.appendPrice(
        date: '2026-03-01',
        commodity: 'US-AAPL',
        amount: Amount(d('160'), 'USD'),
      );
      final report = InvestmentReport.build(doc);
      expect(report.totalCost['CNY']!.toPlainString(), '310000');
      expect(report.totalCost['USD']!.toPlainString(), '1500');
      expect(report.totalMarketValue['CNY']!.toPlainString(), '340000');
      expect(report.totalMarketValue['USD']!.toPlainString(), '1600');
    });

    test('同日 price 最后一条覆盖，且早于价格日期可取历史价', () {
      final doc = buildTwoBuys();
      doc.appendPrice(
        date: '2026-03-02',
        commodity: commodity,
        amount: Amount(d('1700'), 'CNY'),
      );
      doc.appendPrice(
        date: '2026-03-02',
        commodity: commodity,
        amount: Amount(d('1710'), 'CNY'),
      );
      final prices = PriceBook.fromDocument(doc);
      expect(prices.latest(commodity)!.amount.number.toPlainString(), '1710');
      expect(prices.latest(commodity, onOrBefore: '2026-03-01'), isNull);
    });

    test('超额卖出与买入日期前卖出均拒绝', () {
      final doc = buildTwoBuys();
      expect(
        () => planSell(
          doc,
          date: '2026-03-01',
          securityAccount: securityAccount,
          commodity: commodity,
          cashAccount: cashAccount,
          feeAccount: feeAccount,
          gainAccount: gainAccount,
          units: d('201'),
          price: d('1680'),
          currency: 'CNY',
        ),
        throwsStateError,
      );
      expect(
        () => planSell(
          doc,
          date: '2026-01-04',
          securityAccount: securityAccount,
          commodity: commodity,
          cashAccount: cashAccount,
          feeAccount: feeAccount,
          gainAccount: gainAccount,
          units: d('1'),
          price: d('1500'),
          currency: 'CNY',
        ),
        throwsStateError,
      );
    });
  });
}
