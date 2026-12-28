import 'package:master_bean_core/master_bean_core.dart';
import 'package:test/test.dart';

const brokerAccount = 'Assets:Investments:HTZQ';
const securityAccount = 'Assets:Investments:HTZQ:SH-600519';
const cashAccount = 'Assets:Investments:HTZQ:Cash';
const feeAccount = 'Expenses:Investments:Fees';
const gainAccount = 'Income:Investments:Gains';
const dividendAccount = 'Income:Investments:Dividends';
const dividendSecurityAccount = '$dividendAccount:HTZQ:$commodity';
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

  group('现金分红与红利再投', () {
    test('手续费退款冲减投资费用', () {
      final doc = LedgerDocument.parse(
        '2026-03-01 * "买入手续费"\n'
        '  Expenses:Investments:Fees  15 CNY\n'
        '  Assets:Investments:HTZQ:Cash  -15 CNY\n'
        '2026-03-02 * "手续费退回"\n'
        '  Expenses:Investments:Fees  -5 CNY\n'
        '  Assets:Investments:HTZQ:Cash  5 CNY\n',
      );

      final report = InvestmentReport.build(doc);
      expect(report.fees['CNY']!.toPlainString(), '10');
    });

    test('分红红冲冲减分红收入', () {
      final doc = LedgerDocument.parse(
        '2026-03-03 * "现金分红"\n'
        '  Income:Investments:Dividends  -500 CNY\n'
        '  Assets:Investments:HTZQ:Cash  500 CNY\n'
        '2026-03-04 * "分红红冲"\n'
        '  Income:Investments:Dividends  200 CNY\n'
        '  Assets:Investments:HTZQ:Cash  -200 CNY\n',
      );

      final report = InvestmentReport.build(doc);
      expect(report.dividends['CNY']!.toPlainString(), '300');
    });

    test('现金分红增加现金并确认股息收入', () {
      final doc = buildTwoBuys();
      final plan = planCashDividend(
        date: '2026-03-01',
        cashAccount: cashAccount,
        incomeAccount: dividendAccount,
        amount: d('500'),
        currency: 'CNY',
        narration: '现金分红 贵州茅台',
      );
      expect(plan.amount.toPlainString(), '500');
      expect(plan.transaction.postings, hasLength(2));
      expect(plan.transaction.postings[0].amount.toString(), '500.00 CNY');
      expect(plan.transaction.postings[1].amount.toString(), '-500.00 CNY');
      expect(checkBalance(plan.transaction).balanced, isTrue);

      doc.appendTransaction(plan.transaction);
      final report = InvestmentReport.build(doc);
      expect(report.dividends['CNY']!.toPlainString(), '500');
      expect(report.holdings.single.units.toPlainString(), '200');
      expect(report.holdings.single.costBasis.toPlainString(), '310000');
      expect(
        LedgerReport.build(doc).totalUnder('Assets')['CNY']!.toPlainString(),
        '-309510',
      );
    });

    test('红利再投形成新成本批次，后续卖出继续按 FIFO 结转', () {
      final doc = buildTwoBuys();
      final plan = planReinvestDividend(
        date: '2026-02-15',
        securityAccount: securityAccount,
        incomeAccount: dividendAccount,
        commodity: commodity,
        units: d('10'),
        price: d('1400'),
        currency: 'CNY',
        narration: '红利再投 贵州茅台',
      );
      expect(plan.amount.toPlainString(), '14000');
      expect(plan.transaction.postings, hasLength(2));
      expect(plan.transaction.postings[0].cost!.date, '2026-02-15');
      expect(plan.transaction.postings[1].amount.toString(), '-14000.00 CNY');
      expect(checkBalance(plan.transaction).balanced, isTrue);

      doc.appendTransaction(plan.transaction);
      var report = InvestmentReport.build(doc);
      expect(report.dividends['CNY']!.toPlainString(), '14000');
      expect(report.holdings.single.units.toPlainString(), '210');
      expect(report.holdings.single.costBasis.toPlainString(), '324000');

      final sale = planSell(
        doc,
        date: '2026-03-01',
        securityAccount: securityAccount,
        commodity: commodity,
        cashAccount: cashAccount,
        feeAccount: feeAccount,
        gainAccount: gainAccount,
        units: d('205'),
        price: d('1700'),
        currency: 'CNY',
      );
      expect(sale.lots.map((lot) => lot.lot.acquiredDate), [
        '2026-01-05',
        '2026-02-10',
        '2026-02-15',
      ]);
      expect(sale.lots.last.units.toPlainString(), '5');
      expect(sale.costBasis.toPlainString(), '317000');
      expect(checkBalance(sale.transaction).balanced, isTrue);
      doc.appendTransaction(sale.transaction);
      report = InvestmentReport.build(doc);
      expect(report.holdings.single.units.toPlainString(), '5');
      expect(report.holdings.single.costBasis.toPlainString(), '7000');
    });

    test('分红交易可序列化并重新解析，非法金额与份额被拒绝', () {
      final doc = LedgerDocument.parse('');
      doc.appendTransaction(
        buildReinvestDividend(
          date: '2026-02-15',
          securityAccount: 'Assets:Investments:HTZQ:FUND-110020',
          incomeAccount: dividendAccount,
          commodity: 'FUND-110020',
          units: d('80.125'),
          price: d('1.2345'),
          currency: 'CNY',
        ),
      );
      final parsed = LedgerDocument.parse(doc.toText());
      expect(parsed.transactions.single.hasComplexPostings, isFalse);
      expect(checkBalance(parsed.transactions.single.txn).balanced, isTrue);
      expect(
        InvestmentReport.build(parsed).holdings.single.costBasis
            .toPlainString(),
        '98.9143125',
      );

      expect(
        () => planCashDividend(
          date: '2026-03-01',
          cashAccount: cashAccount,
          incomeAccount: dividendAccount,
          amount: d('0'),
          currency: 'CNY',
        ),
        throwsArgumentError,
      );
      expect(
        () => planReinvestDividend(
          date: '2026-03-01',
          securityAccount: securityAccount,
          incomeAccount: dividendAccount,
          commodity: commodity,
          units: d('-1'),
          price: d('10'),
          currency: 'CNY',
        ),
        throwsArgumentError,
      );
      expect(
        () => planReinvestDividend(
          date: '2026-03-01',
          securityAccount: securityAccount,
          incomeAccount: dividendAccount,
          commodity: commodity,
          units: d('1'),
          price: d('0'),
          currency: 'CNY',
        ),
        throwsArgumentError,
      );
    });

    test('按证券与平台分红子账户归属并计入该证券累计收益', () {
      expect(
        dividendIncomeAccountFor(commodity, brokerAccount: brokerAccount),
        dividendSecurityAccount,
      );
      expect(dividendCommodityForAccount(dividendSecurityAccount), commodity);
      expect(
        dividendBrokerComponentForAccount(dividendSecurityAccount),
        'HTZQ',
      );
      expect(dividendCommodityForAccount(dividendAccount), isNull);
      expect(
        dividendIncomeAccountFor(commodity),
        '$dividendAccount:$commodity',
      );

      final doc = buildTwoBuys();
      doc.appendPrice(
        date: '2026-03-01',
        commodity: commodity,
        amount: Amount(d('1500'), 'CNY'),
      );
      doc.appendTransaction(
        buildCashDividend(
          date: '2026-03-01',
          cashAccount: cashAccount,
          incomeAccount: dividendIncomeAccountFor(
            commodity,
            brokerAccount: brokerAccount,
          ),
          amount: d('10000'),
          currency: 'CNY',
          narration: '现金分红 贵州茅台',
        ),
      );

      final report = InvestmentReport.build(doc);
      final holding = report.holdings.single;
      expect(report.dividends['CNY']!.toPlainString(), '10000');
      expect(
        report.dividendsForCommodity(commodity)['CNY']!.toPlainString(),
        '10000',
      );
      expect(
        report.dividendsForAccount(securityAccount)['CNY']!.toPlainString(),
        '10000',
      );
      expect(
        report.dividendsForHolding(holding)['CNY']!.toPlainString(),
        '10000',
      );
      expect(
        report.unrealizedGainForCommodity(commodity)['CNY']!.toPlainString(),
        '-10000',
      );
      // 除息价格回落 -10000 与分红 +10000 在证券累计收益中抵消。
      expect(
        report.totalReturnForCommodity(commodity)['CNY']!.toPlainString(),
        '0',
      );
      expect(
        report.totalReturnForHolding(holding)['CNY']!.toPlainString(),
        '0',
      );
      expect(report.totalReturn['CNY']!.toPlainString(), '0');
      expect(report.dividendsForCommodity('FUND-110020'), isEmpty);
    });

    test('同一股票在不同证券公司的分红按证券账户分别归属', () {
      const secondBroker = 'Assets:Investments:ZSYH';
      const secondSecurity = '$secondBroker:$commodity';
      const secondCash = '$secondBroker:Cash';
      final doc = buildTwoBuys();
      doc.appendTransaction(
        buildBuy(
          date: '2026-02-20',
          securityAccount: secondSecurity,
          cashAccount: secondCash,
          feeAccount: feeAccount,
          commodity: commodity,
          units: d('100'),
          price: d('1600'),
          currency: 'CNY',
          narration: '买入 贵州茅台',
        ),
      );
      doc.appendTransaction(
        buildCashDividend(
          date: '2026-03-01',
          cashAccount: cashAccount,
          incomeAccount: dividendIncomeAccountFor(
            commodity,
            brokerAccount: brokerAccount,
          ),
          amount: d('1000'),
          currency: 'CNY',
          narration: '现金分红 贵州茅台',
        ),
      );
      doc.appendTransaction(
        buildCashDividend(
          date: '2026-03-02',
          cashAccount: secondCash,
          incomeAccount: dividendIncomeAccountFor(
            commodity,
            brokerAccount: secondBroker,
          ),
          amount: d('2500'),
          currency: 'CNY',
          narration: '现金分红 贵州茅台',
        ),
      );

      final report = InvestmentReport.build(doc);
      final first = report.holdings.singleWhere(
        (h) => h.account == securityAccount,
      );
      final second = report.holdings.singleWhere(
        (h) => h.account == secondSecurity,
      );
      expect(report.dividendsForHolding(first)['CNY']!.toPlainString(), '1000');
      expect(
        report.dividendsForHolding(second)['CNY']!.toPlainString(),
        '2500',
      );
      expect(
        report.dividendsForAccount(securityAccount)['CNY']!.toPlainString(),
        '1000',
      );
      expect(
        report.dividendsForAccount(secondSecurity)['CNY']!.toPlainString(),
        '2500',
      );
      // 证券维度仍能合计同一股票跨平台的分红。
      expect(
        report.dividendsForCommodity(commodity)['CNY']!.toPlainString(),
        '3500',
      );
      expect(report.dividends['CNY']!.toPlainString(), '3500');
      expect(
        report.totalReturnForHolding(first)['CNY']!.toPlainString(),
        '1000',
      );
      expect(
        report.totalReturnForHolding(second)['CNY']!.toPlainString(),
        '2500',
      );
      expect(
        report.totalReturnForCommodity(commodity)['CNY']!.toPlainString(),
        '3500',
      );
    });

    test('非标准平台路径使用扁平化路径段避免同代码平台冲突', () {
      expect(
        dividendIncomeAccountFor(
          commodity,
          brokerAccount: 'Assets:Broker:HTZQ',
        ),
        '$dividendAccount:Assets-Broker-HTZQ:$commodity',
      );
    });

    test('红利再投与卖出收益按证券归属，并分别统计证券累计收益', () {
      final doc = buildTwoBuys();
      doc.appendTransaction(
        buildReinvestDividend(
          date: '2026-02-15',
          securityAccount: securityAccount,
          incomeAccount: dividendSecurityAccount,
          commodity: commodity,
          units: d('10'),
          price: d('1400'),
          currency: 'CNY',
        ),
      );
      final sale = planSell(
        doc,
        date: '2026-03-01',
        securityAccount: securityAccount,
        commodity: commodity,
        cashAccount: cashAccount,
        feeAccount: feeAccount,
        gainAccount: gainAccount,
        units: d('100'),
        price: d('1700'),
        currency: 'CNY',
      );
      doc.appendTransaction(sale.transaction);

      final report = InvestmentReport.build(doc);
      expect(report.realizedGain['CNY']!.toPlainString(), '20000');
      expect(
        report.realizedGainForCommodity(commodity)['CNY']!.toPlainString(),
        '20000',
      );
      expect(
        report.dividendsForCommodity(commodity)['CNY']!.toPlainString(),
        '14000',
      );
      expect(
        report
            .dividendsForHolding(report.holdings.single)['CNY']!
            .toPlainString(),
        '14000',
      );
      expect(
        report
            .realizedGainForHolding(report.holdings.single)['CNY']!
            .toPlainString(),
        '20000',
      );
      // 剩余 110 股成本 174000（100@1600 + 10@1400），按最近成交价 1700
      // 估值 187000，浮动盈亏 13000；累计收益 = 20000 + 14000 + 13000。
      expect(
        report.totalReturnForCommodity(commodity)['CNY']!.toPlainString(),
        '47000',
      );
    });

    test('分红红冲同步冲减按证券归属的分红', () {
      final doc = LedgerDocument.parse(
        '2026-03-03 * "现金分红"\n'
        '  Income:Investments:Dividends:SH-600519  -500 CNY\n'
        '  Assets:Investments:HTZQ:Cash  500 CNY\n'
        '2026-03-04 * "分红红冲"\n'
        '  Income:Investments:Dividends:SH-600519  200 CNY\n'
        '  Assets:Investments:HTZQ:Cash  -200 CNY\n',
      );

      final report = InvestmentReport.build(doc);
      expect(report.dividends['CNY']!.toPlainString(), '300');
      expect(
        report.dividendsForCommodity(commodity)['CNY']!.toPlainString(),
        '300',
      );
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

    test('同日不同成本批次按录入顺序 FIFO 结转，预览与入账一致', () {
      final doc = LedgerDocument.parse('');
      for (final (narration, price) in [('买入 A', '100'), ('买入 B', '120')]) {
        doc.appendTransaction(
          buildBuy(
            date: '2026-01-05',
            securityAccount: securityAccount,
            cashAccount: cashAccount,
            feeAccount: feeAccount,
            commodity: commodity,
            units: d('10'),
            price: d(price),
            currency: 'CNY',
            narration: narration,
          ),
        );
      }

      SellPlan sell() => planSell(
        doc,
        date: '2026-01-06',
        securityAccount: securityAccount,
        commodity: commodity,
        cashAccount: cashAccount,
        feeAccount: feeAccount,
        gainAccount: gainAccount,
        units: d('10'),
        price: d('150'),
        currency: 'CNY',
      );

      final preview = sell();
      expect(preview.lots, hasLength(1));
      expect(preview.lots.single.lot.costPerUnit, d('100'));
      expect(preview.lots.single.units.toPlainString(), '10');
      expect(preview.costBasis.toPlainString(), '1000');
      expect(preview.gain.toPlainString(), '500');
      expect(preview.transaction.postings.first.cost!.number, d('100'));

      // 多次运行必须选择同一批次，不依赖 List.sort 的稳定性。
      for (var i = 0; i < 5; i++) {
        final again = sell();
        expect(again.lots.single.lot.costPerUnit, d('100'));
        expect(again.costBasis.toPlainString(), '1000');
      }

      doc.appendTransaction(preview.transaction);
      final report = InvestmentReport.build(doc);
      expect(report.warnings, isEmpty);
      expect(report.realizedGain['CNY']!.toPlainString(), '500');
      expect(report.holdings.single.units.toPlainString(), '10');
      // 首批 100 已结转，剩余为同日第二批 120。
      expect(report.holdings.single.costBasis.toPlainString(), '1200');
      expect(report.holdings.single.averageCost.toPlainString(), '120.000000');
    });

    test('同日批次按录入顺序而非成本高低结转', () {
      final doc = LedgerDocument.parse('');
      for (final (narration, price) in [('买入 B', '120'), ('买入 A', '100')]) {
        doc.appendTransaction(
          buildBuy(
            date: '2026-01-05',
            securityAccount: securityAccount,
            cashAccount: cashAccount,
            feeAccount: feeAccount,
            commodity: commodity,
            units: d('10'),
            price: d(price),
            currency: 'CNY',
            narration: narration,
          ),
        );
      }

      final sale = planSell(
        doc,
        date: '2026-01-06',
        securityAccount: securityAccount,
        commodity: commodity,
        cashAccount: cashAccount,
        feeAccount: feeAccount,
        gainAccount: gainAccount,
        units: d('10'),
        price: d('150'),
        currency: 'CNY',
      );
      expect(sale.lots.single.lot.costPerUnit, d('120'));
      expect(sale.costBasis.toPlainString(), '1200');
      expect(sale.gain.toPlainString(), '300');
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

    test('仅有 @ 价格的买入和卖出按 FIFO 结转', () {
      final doc = LedgerDocument.parse(
        '2026-01-01 * "买入"\n'
        '  Assets:Investments:IB:AAPL   2 AAPL @ 50 USD\n'
        '  Assets:Cash                -100 USD\n'
        '2026-01-02 * "卖出"\n'
        '  Assets:Investments:IB:AAPL  -1 AAPL @ 60 USD\n'
        '  Assets:Cash                  60 USD\n',
      );

      for (final entry in doc.transactions) {
        expect(entry.hasComplexPostings, isFalse);
        expect(checkBalance(entry.txn).balanced, isTrue);
      }
      final report = InvestmentReport.build(doc);
      expect(report.warnings, isEmpty);
      expect(report.realizedGain['USD']!.toPlainString(), '10');
      expect(report.holdings, hasLength(1));
      final holding = report.holdings.single;
      expect(holding.units.toPlainString(), '1');
      expect(holding.costBasis.toPlainString(), '50');
      expect(holding.marketValue.toPlainString(), '60');

      final cashReport = LedgerReport.build(doc);
      expect(cashReport.totalUnder('Assets')['USD']!.toPlainString(), '-40');
      expect(cashReport.totalUnder('Assets')['AAPL'], isNull);
    });

    test('卖出有成本但没有 @ 时，显式投资收益进入投资统计', () {
      final doc = LedgerDocument.parse(
        '2026-01-01 * "买入"\n'
        '  Assets:Investments:IB:AAPL  10 AAPL {100 CNY}\n'
        '  Assets:Cash                -1000 CNY\n'
        '2026-02-01 * "卖出"\n'
        '  Assets:Investments:IB:AAPL  -5 AAPL {100 CNY}\n'
        '  Assets:Cash                  600 CNY\n'
        '  Income:Investments:Gains    -100 CNY\n',
      );

      final report = InvestmentReport.build(doc);
      expect(report.realizedGain['CNY']!.toPlainString(), '100');
      expect(report.holdings.single.units.toPlainString(), '5');
      expect(report.holdings.single.costBasis.toPlainString(), '500');
      expect(report.warnings, isEmpty);
    });

    test('显式收益与 @ 同时存在时不重复计算', () {
      final doc = LedgerDocument.parse(
        '2026-01-01 * "买入"\n'
        '  Assets:Investments:IB:AAPL  10 AAPL {100 CNY}\n'
        '  Assets:Cash                -1000 CNY\n'
        '2026-02-01 * "卖出"\n'
        '  Assets:Investments:IB:AAPL  -5 AAPL {100 CNY} @ 120 CNY\n'
        '  Assets:Cash                  600 CNY\n'
        '  Income:Investments:Gains    -100 CNY\n',
      );

      final report = InvestmentReport.build(doc);
      expect(report.realizedGain['CNY']!.toPlainString(), '100');
      expect(report.holdings.single.costBasis.toPlainString(), '500');
    });

    test('完整红冲会恢复持仓并冲回成交价格推导的收益', () {
      final doc = LedgerDocument.parse(
        '2026-01-01 * "买入"\n'
        '  Assets:Investments:IB:AAPL   2 AAPL @ 50 USD\n'
        '  Assets:Cash                -100 USD\n'
        '2026-01-02 * "卖出"\n'
        '  Assets:Investments:IB:AAPL  -1 AAPL @ 60 USD\n'
        '  Assets:Cash                  60 USD\n'
        '2026-01-03 * "卖出红冲"\n'
        '  Assets:Investments:IB:AAPL   1 AAPL @ 60 USD\n'
        '  Assets:Cash                 -60 USD\n',
      );

      final report = InvestmentReport.build(doc);
      expect(report.realizedGain['USD']!.toPlainString(), '0');
      expect(report.holdings.single.units.toPlainString(), '2');
      expect(report.holdings.single.costBasis.toPlainString(), '100');
      expect(report.warnings, isEmpty);
    });

    test('完整红冲显式收益卖出后，持仓与收益一致冲回', () {
      final doc = LedgerDocument.parse(
        '2026-01-01 * "买入"\n'
        '  Assets:Investments:IB:AAPL  10 AAPL {100 CNY}\n'
        '  Assets:Cash                -1000 CNY\n'
        '2026-02-01 * "卖出"\n'
        '  Assets:Investments:IB:AAPL  -5 AAPL {100 CNY} @ 120 CNY\n'
        '  Assets:Cash                  600 CNY\n'
        '  Income:Investments:Gains    -100 CNY\n'
        '2026-02-02 * "卖出红冲"\n'
        '  Assets:Investments:IB:AAPL   5 AAPL {100 CNY} @ 120 CNY\n'
        '  Assets:Cash                 -600 CNY\n'
        '  Income:Investments:Gains     100 CNY\n',
      );

      final report = InvestmentReport.build(doc);
      expect(report.realizedGain['CNY']!.toPlainString(), '0');
      expect(report.holdings.single.units.toPlainString(), '10');
      expect(report.holdings.single.costBasis.toPlainString(), '1000');
      expect(report.warnings, isEmpty);
    });

    test('手工投资利息等其他收入有独立统计去向', () {
      final doc = LedgerDocument.parse(
        '2026-03-01 * "利息"\n'
        '  Income:Investments:Interest  -20 CNY\n'
        '  Assets:Cash                  20 CNY\n'
        '2026-03-02 * "其他投资收入"\n'
        '  Income:Investments:Other     -5 CNY\n'
        '  Assets:Cash                   5 CNY\n',
      );

      final report = InvestmentReport.build(doc);
      expect(report.otherIncome['CNY']!.toPlainString(), '25');
      expect(report.realizedGain, isEmpty);
      expect(report.dividends, isEmpty);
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

    test('表单参考价优先最新 price，缺失时回退最近一次买入成本', () {
      final doc = buildTwoBuys();
      var report = InvestmentReport.build(doc);
      // 只有买入成本时取日期最近的一笔（1600），不取平均成本或最早一笔。
      final fallback = report.referencePrice(commodity)!;
      expect(fallback.amount.number.toPlainString(), '1600');
      expect(fallback.amount.currency, 'CNY');
      expect(fallback.date, '2026-02-10');
      expect(fallback.fromPriceDirective, isFalse);

      doc.appendPrice(
        date: '2026-03-01',
        commodity: commodity,
        amount: Amount(d('1700'), 'CNY'),
      );
      report = InvestmentReport.build(doc);
      final latest = report.referencePrice(commodity)!;
      expect(latest.amount.number.toPlainString(), '1700');
      expect(latest.date, '2026-03-01');
      expect(latest.fromPriceDirective, isTrue);
      expect(report.referencePrice('UNKNOWN'), isNull);
    });

    test('最新交易 @ 价优先于买入成本，负份额卖出不参与买入成本回退', () {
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
          units: d('100'),
          price: d('1800'),
          currency: 'CNY',
        ),
      );
      final report = InvestmentReport.build(doc);
      expect(
        report.referencePrice(commodity)!.amount.number.toPlainString(),
        '1800',
      );

      final manual = LedgerDocument.parse(
        '2026-01-05 * "买入"\n'
        '  Assets:Investments:HTZQ:SH-600519  10 SH-600519 {100 CNY}\n'
        '  Assets:Cash  -1000 CNY\n'
        '2026-03-01 * "卖出"\n'
        '  Assets:Investments:HTZQ:SH-600519  -4 SH-600519 {100 CNY}\n'
        '  Assets:Cash  400 CNY\n',
      );
      final manualReport = InvestmentReport.build(manual);
      expect(
        manualReport.referencePrice(commodity)!.amount.number.toPlainString(),
        '100',
      );
      expect(manualReport.latestBuyPrices[commodity]!.date, '2026-01-05');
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

    test('同一证券按成本币种拆分持仓，浮动盈亏不跨币种计算', () {
      final doc = LedgerDocument.parse(
        '2026-01-01 * "美元批次"\n'
        '  Assets:Investments:IB:AAPL  1 AAPL {100 USD}\n'
        '  Assets:Cash                -100 USD\n'
        '2026-01-02 * "人民币批次"\n'
        '  Assets:Investments:IB:AAPL  1 AAPL {700 CNY}\n'
        '  Assets:Cash                -700 CNY\n',
      );
      doc.appendPrice(
        date: '2026-01-03',
        commodity: 'AAPL',
        amount: Amount(d('110'), 'USD'),
      );

      final report = InvestmentReport.build(doc);

      expect(report.holdings, hasLength(2));
      final usd = report.holdings.singleWhere(
        (holding) => holding.costCurrency == 'USD',
      );
      expect(usd.units.toPlainString(), '1');
      expect(usd.costBasis.toPlainString(), '100');
      expect(usd.averageCost.toPlainString(), '100.000000');
      expect(usd.marketValue.toPlainString(), '110');
      expect(usd.unrealizedGain.toPlainString(), '10');

      final cny = report.holdings.singleWhere(
        (holding) => holding.costCurrency == 'CNY',
      );
      expect(cny.units.toPlainString(), '1');
      expect(cny.costBasis.toPlainString(), '700');
      expect(cny.averageCost.toPlainString(), '700.000000');
      expect(cny.marketValue.toPlainString(), '110');
      expect(cny.marketCurrency, 'USD');
      expect(cny.hasCurrencyMismatch, isTrue);
      expect(cny.unrealizedGain.isZero, isTrue);

      expect(report.totalCost['USD']!.toPlainString(), '100');
      expect(report.totalCost['CNY']!.toPlainString(), '700');
      expect(report.totalMarketValue['USD']!.toPlainString(), '220');
      expect(report.totalUnrealizedGain, hasLength(1));
      expect(report.totalUnrealizedGain['USD']!.toPlainString(), '10');
      expect(report.unconvertedHoldings, hasLength(1));
      expect(report.unconvertedHoldings.single, same(cny));
    });

    test('成本 CNY 报价 USD 时不计算跨币种浮盈，汇总与明细均标记未折算', () {
      final doc = LedgerDocument.parse(
        '2026-01-01 * "人民币买入"\n'
        '  Assets:Investments:IB:AAPL  1 AAPL {100 CNY}\n'
        '  Assets:Cash                -100 CNY\n',
      );
      doc.appendPrice(
        date: '2026-01-03',
        commodity: 'AAPL',
        amount: Amount(d('120'), 'USD'),
      );

      final report = InvestmentReport.build(doc);
      expect(report.holdings, hasLength(1));
      final holding = report.holdings.single;

      expect(holding.costCurrency, 'CNY');
      expect(holding.marketCurrency, 'USD');
      expect(holding.costBasis.toPlainString(), '100');
      expect(holding.marketValue.toPlainString(), '120');
      expect(holding.hasComparableCurrency, isFalse);
      expect(holding.hasCurrencyMismatch, isTrue);

      // 不能得到 120 USD - 100 CNY = 20，也不能伪装成 20 CNY。
      expect(holding.unrealizedGain.toPlainString(), '0');

      // 汇总静默排除跨币种持仓，同时通过 unconvertedHoldings 显式暴露未折算项。
      expect(report.totalUnrealizedGain, isEmpty);
      expect(report.unconvertedHoldings, hasLength(1));
      expect(report.unconvertedHoldings.single, same(holding));

      // 未报价的持仓始终可比较（marketCurrency 回退成本币种）。
      final noPrice = InvestmentReport.build(
        LedgerDocument.parse(
          '2026-01-01 * "人民币买入"\n'
          '  Assets:Investments:IB:AAPL  1 AAPL {100 CNY}\n'
          '  Assets:Cash                -100 CNY\n',
        ),
      );
      expect(noPrice.unconvertedHoldings, isEmpty);
      expect(noPrice.holdings.single.hasComparableCurrency, isTrue);
    });

    test('混合成本币种卖出只结转匹配币种批次', () {
      final account = 'Assets:Investments:IB:AAPL';
      final doc = LedgerDocument.parse(
        '2026-01-01 * "美元批次"\n'
        '  $account  1 AAPL {100 USD}\n'
        '  Assets:Cash  -100 USD\n'
        '2026-01-02 * "人民币批次"\n'
        '  $account  1 AAPL {700 CNY}\n'
        '  Assets:Cash  -700 CNY\n',
      );

      final sale = planSell(
        doc,
        date: '2026-01-03',
        securityAccount: account,
        commodity: 'AAPL',
        cashAccount: 'Assets:Cash',
        feeAccount: feeAccount,
        gainAccount: gainAccount,
        units: d('1'),
        price: d('110'),
        currency: 'USD',
      );

      expect(sale.lots, hasLength(1));
      expect(sale.lots.single.lot.currency, 'USD');
      expect(sale.costBasis.toPlainString(), '100');
      expect(sale.gain.toPlainString(), '10');
      expect(checkBalance(sale.transaction).balanced, isTrue);

      doc.appendTransaction(sale.transaction);
      final report = InvestmentReport.build(doc);
      expect(report.holdings, hasLength(1));
      expect(report.holdings.single.costCurrency, 'CNY');
      expect(report.holdings.single.units.toPlainString(), '1');
      expect(report.holdings.single.costBasis.toPlainString(), '700');
      expect(report.realizedGain['USD']!.toPlainString(), '10');
      expect(report.warnings, isEmpty);
    });

    test('成本币种不匹配时不跨币种扣减批次，显式收益仍按 posting 统计', () {
      final doc = LedgerDocument.parse(
        '2026-01-01 * "美元买入"\n'
        '  Assets:Investments:IB:AAPL  10 AAPL {100 USD}\n'
        '  Assets:Cash                -1000 USD\n'
        '2026-02-01 * "错误币种卖出"\n'
        '  Assets:Investments:IB:AAPL  -5 AAPL {100 CNY} @ 120 CNY\n'
        '  Assets:Cash                  600 CNY\n'
        '  Income:Investments:Gains    -100 CNY\n',
      );

      final report = InvestmentReport.build(doc);

      expect(report.holdings, hasLength(1));
      final holding = report.holdings.single;
      expect(holding.units.toPlainString(), '10');
      expect(holding.costBasis.toPlainString(), '1000');
      expect(holding.costCurrency, 'USD');
      expect(report.realizedGain['CNY']!.toPlainString(), '100');
      expect(report.warnings, hasLength(1));
      expect(report.warnings.single, contains('成本币种'));
    });

    test('成交价币种与成本币种不同则不计算已实现收益', () {
      final doc = LedgerDocument.parse(
        '2026-01-01 * "人民币买入"\n'
        '  Assets:Investments:IB:AAPL  10 AAPL {100 CNY}\n'
        '  Assets:Cash                -1000 CNY\n'
        '2026-02-01 * "美元报价卖出"\n'
        '  Assets:Investments:IB:AAPL  -5 AAPL {100 CNY} @ 120 USD\n'
        '  Assets:Cash                  600 USD\n',
      );

      final report = InvestmentReport.build(doc);

      expect(report.holdings, hasLength(1));
      final holding = report.holdings.single;
      expect(holding.units.toPlainString(), '5');
      expect(holding.costBasis.toPlainString(), '500');
      expect(holding.costCurrency, 'CNY');
      expect(report.realizedGain, isEmpty);
      expect(report.warnings, hasLength(1));
      expect(report.warnings.single, contains('成交价币种'));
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

  test('broker 账户不必位于 Assets:Investments 下也能归入平台', () {
    final doc = LedgerDocument.parse(
      '2026-01-01 open Assets:Broker:HTZQ\n'
      '  name: "华泰证券"\n'
      '  type: "broker"\n'
      '2026-01-01 open Assets:Broker:HTZQ:Cash CNY\n'
      '2026-01-01 commodity SH-600519\n'
      '  name: "贵州茅台"\n'
      '  code: "600519"\n'
      '  market: "A"\n'
      '  type: "stock"\n'
      '  quote: "CNY"\n'
      '2026-01-01 open Assets:Broker:HTZQ:SH-600519 SH-600519\n'
      '2026-01-05 * "买入"\n'
      '  Assets:Broker:HTZQ:Cash  -150000 CNY\n'
      '  Assets:Broker:HTZQ:SH-600519  100 SH-600519 {1500 CNY, 2026-01-05}\n',
    );
    final report = InvestmentReport.build(doc);
    final holding = report.holdings.single;
    expect(holding.brokerAccount, 'Assets:Broker:HTZQ');
    expect(holding.broker, 'HTZQ');
    expect(
      report.holdingsUnderBrokerAccount('Assets:Broker:HTZQ'),
      hasLength(1),
    );
    expect(report.holdingsUnderBroker('HTZQ'), hasLength(1));
  });

  group('投资交易严格日期校验', () {
    test('非法日历日期被拒绝', () {
      expect(
        () => planBuy(
          date: '2026-02-30',
          securityAccount: securityAccount,
          cashAccount: cashAccount,
          feeAccount: feeAccount,
          commodity: commodity,
          units: d('1'),
          price: d('10'),
          currency: 'CNY',
        ),
        throwsArgumentError,
      );
      expect(
        () => planCashDividend(
          date: '2026-13-01',
          cashAccount: cashAccount,
          incomeAccount: dividendAccount,
          amount: d('10'),
          currency: 'CNY',
        ),
        throwsArgumentError,
      );
      expect(
        () => planReinvestDividend(
          date: '2026-00-10',
          securityAccount: securityAccount,
          incomeAccount: dividendAccount,
          commodity: commodity,
          units: d('1'),
          price: d('10'),
          currency: 'CNY',
        ),
        throwsArgumentError,
      );
    });

    test('合法闰年日期通过', () {
      final plan = planBuy(
        date: '2024-02-29',
        securityAccount: securityAccount,
        cashAccount: cashAccount,
        feeAccount: feeAccount,
        commodity: commodity,
        units: d('1'),
        price: d('10'),
        currency: 'CNY',
      );
      expect(plan.transaction.date, '2024-02-29');
    });
  });

  group('投资交易构造参数校验', () {
    test('planBuy 拒绝非法份额、价格、手续费与币种', () {
      BuyPlan call({
        String commodity = commodity,
        String currency = 'CNY',
        String units = '1',
        String price = '10',
        String? fee,
      }) => planBuy(
        date: '2026-01-02',
        securityAccount: securityAccount,
        cashAccount: cashAccount,
        feeAccount: feeAccount,
        commodity: commodity,
        units: d(units),
        price: d(price),
        currency: currency,
        fee: fee == null ? null : d(fee),
      );

      final cases = <void Function(), CoreErrorCode>{
        () => call(units: '0'): CoreErrorCode.buyUnitsMustBePositive,
        () => call(units: '-1'): CoreErrorCode.buyUnitsMustBePositive,
        () => call(price: '0'): CoreErrorCode.buyPriceMustBePositive,
        () => call(price: '-1'): CoreErrorCode.buyPriceMustBePositive,
        () => call(fee: '-0.01'): CoreErrorCode.feeCannotBeNegative,
        () => call(commodity: 'aapl'): CoreErrorCode.invalidCurrencyCode,
        () => call(currency: 'cny'): CoreErrorCode.invalidCurrencyCode,
      };
      for (final entry in cases.entries) {
        try {
          entry.key();
          fail('应拒绝非法买入参数');
        } on ArgumentError catch (error) {
          expect(
            (error as CoreStructuredError).coreError.code,
            entry.value,
          );
        }
      }
    });

    test('planSell 拒绝非法份额、价格、手续费与币种', () {
      final doc = buildTwoBuys();
      SellPlan call({
        String currency = 'CNY',
        String units = '1',
        String price = '10',
        String? fee,
      }) => planSell(
        doc,
        date: '2026-03-01',
        securityAccount: securityAccount,
        commodity: commodity,
        cashAccount: cashAccount,
        feeAccount: feeAccount,
        gainAccount: gainAccount,
        units: d(units),
        price: d(price),
        currency: currency,
        fee: fee == null ? null : d(fee),
      );

      final cases = <void Function(), CoreErrorCode>{
        () => call(units: '0'): CoreErrorCode.sellUnitsMustBePositive,
        () => call(units: '-1'): CoreErrorCode.sellUnitsMustBePositive,
        () => call(price: '0'): CoreErrorCode.sellPriceMustBePositive,
        () => call(price: '-1'): CoreErrorCode.sellPriceMustBePositive,
        () => call(fee: '-1'): CoreErrorCode.feeCannotBeNegative,
        () => call(currency: 'cny'): CoreErrorCode.invalidCurrencyCode,
        () => call(currency: ''): CoreErrorCode.invalidCurrencyCode,
      };
      for (final entry in cases.entries) {
        try {
          entry.key();
          fail('应拒绝非法卖出参数');
        } on ArgumentError catch (error) {
          expect(
            (error as CoreStructuredError).coreError.code,
            entry.value,
          );
        }
      }
    });

    test('unitsForAmount 拒绝非法金额、净值与负手续费', () {
      final cases = <void Function(), CoreErrorCode>{
        () => unitsForAmount(
          amount: d('1'),
          price: d('1'),
          fee: d('1'),
        ): CoreErrorCode.buyAmountNetMustBePositive,
        () => unitsForAmount(
          amount: d('10'),
          price: d('0'),
        ): CoreErrorCode.navMustBePositive,
        () => unitsForAmount(
          amount: d('10'),
          price: d('-1'),
        ): CoreErrorCode.navMustBePositive,
        () => unitsForAmount(
          amount: d('10'),
          price: d('2'),
          fee: d('-1'),
        ): CoreErrorCode.feeCannotBeNegative,
      };
      for (final entry in cases.entries) {
        try {
          entry.key();
          fail('应拒绝非法申购参数');
        } on ArgumentError catch (error) {
          expect(
            (error as CoreStructuredError).coreError.code,
            entry.value,
          );
        }
      }
    });

    test('现金分红与红利再投拒绝非法币种', () {
      expect(
        () => planCashDividend(
          date: '2026-03-01',
          cashAccount: cashAccount,
          incomeAccount: dividendAccount,
          amount: d('10'),
          currency: 'cny',
        ),
        throwsArgumentError,
      );
      expect(
        () => planReinvestDividend(
          date: '2026-03-01',
          securityAccount: securityAccount,
          incomeAccount: dividendAccount,
          commodity: 'aapl',
          units: d('1'),
          price: d('10'),
          currency: 'CNY',
        ),
        throwsArgumentError,
      );
      expect(
        () => planReinvestDividend(
          date: '2026-03-01',
          securityAccount: securityAccount,
          incomeAccount: dividendAccount,
          commodity: commodity,
          units: d('1'),
          price: d('10'),
          currency: 'cny',
        ),
        throwsArgumentError,
      );
    });
  });
}
