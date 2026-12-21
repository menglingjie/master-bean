import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:master_bean/ledger_controller.dart';
import 'package:master_bean_core/master_bean_core.dart';

void main() {
  test('券商/证券创建可复用 commodity，批量价格只追加改动项', () {
    final controller = LedgerController();
    controller.addAccount(
      date: '2026-01-01',
      account: 'Assets:Bank:CMB',
      name: '招商银行卡',
    );
    controller.addAccount(
      date: '2026-01-01',
      account: 'Assets:Alipay:YuEBao',
      name: '余额宝',
    );
    controller.addBroker(date: '2026-01-01', code: 'htzq', name: '华泰证券');
    controller.addSecurity(
      date: '2026-01-01',
      brokerAccount: 'Assets:Investments:HTZQ',
      commodity: 'SH-600519',
      name: '贵州茅台',
      code: '600519',
      market: 'A',
      type: 'stock',
      quoteCurrency: 'CNY',
    );
    controller.addBroker(date: '2026-01-01', code: 'ZTSY', name: '招商证券');
    controller.addSecurity(
      date: '2026-01-01',
      brokerAccount: 'Assets:Investments:ZTSY',
      commodity: 'SH-600519',
      name: '贵州茅台',
      code: '600519',
      market: 'A',
      type: 'stock',
      quoteCurrency: 'CNY',
    );
    // 同一 commodity 只声明一次，但两个券商各有证券账户。
    expect(controller.doc.commodities, hasLength(1));
    expect(
      controller.accounts.map((a) => a.account),
      containsAll([
        'Assets:Investments:HTZQ:SH-600519',
        'Assets:Investments:ZTSY:SH-600519',
      ]),
    );
    expect(
      controller.postingAccounts.map((a) => a.account),
      isNot(contains('Assets:Investments:HTZQ:SH-600519')),
    );
    expect(
      controller.investmentCashAccounts.map((a) => a.account),
      containsAll([
        'Assets:Investments:HTZQ:Cash',
        'Assets:Bank:CMB',
        'Assets:Alipay:YuEBao',
      ]),
    );

    controller.updatePrices(
      date: '2026-01-02',
      prices: {'SH-600519': Amount(Decimal.parse('1680'), 'CNY')},
    );
    expect(controller.doc.prices.single.commodity, 'SH-600519');
    expect(controller.doc.prices.single.metadata['source'], 'manual');
    expect(
      controller.investmentReport.prices
          .latest('SH-600519')!
          .amount
          .number
          .toPlainString(),
      '1680',
    );
  });

  test('估值口径可切换并持久化，损坏配置回退市值', () {
    final tmp = Directory.systemTemp.createTempSync('investment_config_test');
    addTearDown(() => tmp.deleteSync(recursive: true));
    final path = '${tmp.path}/investment.json';
    const InvestmentConfig(basis: ValuationBasis.cost).save(path: path);
    expect(InvestmentConfig.load(path: path).basis, ValuationBasis.cost);
    File(path).writeAsStringSync('{broken');
    expect(InvestmentConfig.load(path: path).basis, ValuationBasis.market);

    final controller = LedgerController();
    controller.setValuationBasis(ValuationBasis.cost);
    expect(controller.valuationBasis, ValuationBasis.cost);
    // 展示设置不是账本改动，不应产生未保存标记。
    expect(controller.dirty, isFalse);
  });

  test('账户页可先建平台、现金和证券账户，不依赖买入交易', () {
    final controller = LedgerController();
    final broker = controller.addBroker(
      date: '2026-01-01',
      code: 'HTZQ',
      name: '华泰证券',
    );
    expect(broker, 'Assets:Investments:HTZQ');

    final usdCash = controller.addBrokerCash(
      date: '2026-01-01',
      brokerAccount: broker,
      currency: 'usd',
    );
    expect(usdCash, 'Assets:Investments:HTZQ:Cash-USD');
    expect(
      controller.accounts.where((a) => a.account == usdCash).single.currencies,
      ['USD'],
    );

    final security = controller.addSecurity(
      date: '2026-01-01',
      brokerAccount: broker,
      commodity: 'FUND-005827',
      name: '易方达蓝筹精选混合',
      code: '005827',
      market: 'FUND',
      type: 'fund',
      quoteCurrency: 'CNY',
    );
    expect(security, 'Assets:Investments:HTZQ:FUND-005827');
    expect(controller.doc.commodities.single.currency, 'FUND-005827');
    // 只建账户、不建持仓；之后仍可从投资页初始化份额。
    expect(controller.investmentReport.holdings, isEmpty);
    expect(controller.brokerAccounts.single.account, 'Assets:Investments:HTZQ');
  });

  test('关闭投资平台级联关闭子账户，重新开启时一并恢复', () {
    final controller = LedgerController();
    final broker = controller.addBroker(
      date: '2026-01-01',
      code: 'HTZQ',
      name: '华泰证券',
    );
    final usdCash = controller.addBrokerCash(
      date: '2026-01-01',
      brokerAccount: broker,
      currency: 'USD',
    );
    final security = controller.addSecurity(
      date: '2026-01-01',
      brokerAccount: broker,
      commodity: 'SH-600519',
      name: '贵州茅台',
      code: '600519',
      market: 'A',
      type: 'stock',
      quoteCurrency: 'CNY',
    );
    final brokerEntry = controller.accounts
        .where((a) => a.account == broker)
        .single;

    controller.closeAccount(brokerEntry);
    expect(
      controller.closedAccounts,
      containsAll([broker, 'Assets:Investments:HTZQ:Cash', usdCash, security]),
    );
    expect(
      controller.accounts
          .where((a) => a.account == 'Assets:Investments:HTZQ:Cash')
          .single
          .isBroker,
      isFalse,
    );
    // 关闭后子账户仍按投资账户识别，不会漏回普通账户列表。
    expect(
      controller.isInvestmentAccount(
        controller.accounts.where((a) => a.account == usdCash).single,
      ),
      isTrue,
    );
    expect(controller.brokerAccounts, isEmpty);
    expect(
      () => controller.addBrokerCash(
        date: '2026-01-02',
        brokerAccount: broker,
        currency: 'HKD',
      ),
      throwsStateError,
    );

    controller.reopenAccount(brokerEntry);
    expect(controller.closedAccounts, isEmpty);
    expect(controller.brokerAccounts.single.account, broker);
  });

  test('非法券商代码和重复价格校验', () {
    final controller = LedgerController();
    expect(
      () => controller.addBroker(date: '2026-01-01', code: '华泰', name: '华泰'),
      throwsArgumentError,
    );
    expect(
      () => controller.updatePrice(
        date: '2026-01-01',
        commodity: 'SH-600519',
        amount: Amount(Decimal.parse('0'), 'CNY'),
      ),
      throwsArgumentError,
    );
  });

  test('外币兑换 @ 不把货币当证券，现金账户仍可记账与付款', () {
    final controller = LedgerController(
      document: LedgerDocument.parse(
        '2026-01-01 open Assets:Cash CNY\n'
        '2026-01-01 open Assets:USDCash USD\n'
        '2026-01-01 * "换汇"\n'
        '  Assets:Cash     -720 CNY\n'
        '  Assets:USDCash   100 USD @ 7.2 CNY\n',
      ),
    );

    expect(controller.investmentReport.holdings, isEmpty);
    expect(
      controller.postingAccounts.map((a) => a.account),
      containsAll(['Assets:Cash', 'Assets:USDCash']),
    );
    expect(
      controller.investmentCashAccounts.map((a) => a.account),
      containsAll(['Assets:Cash', 'Assets:USDCash']),
    );
  });
}
