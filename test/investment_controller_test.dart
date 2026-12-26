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

  test('addBroker 校验失败时不修改文档、不标记 dirty、不通知', () {
    final controller = LedgerController();
    var notifications = 0;
    controller.addListener(() => notifications++);

    final cases = <void Function()>[
      () => controller.addBroker(
        date: '2026-01-01',
        code: 'HTZQ',
        name: '   ',
      ),
      () => controller.addBroker(
        date: '2026-01-01',
        code: 'HTZQ',
        name: '华泰',
        cashCurrency: 'cny',
      ),
      () => controller.addBroker(
        date: '2026-02-30',
        code: 'HTZQ',
        name: '华泰',
      ),
    ];
    for (final call in cases) {
      expect(call, throwsArgumentError);
    }
    expect(controller.doc.toText(), isEmpty);
    expect(controller.doc.openDirectives, isEmpty);
    expect(controller.dirty, isFalse);
    expect(notifications, 0);
  });

  test('addBrokerCash 重复币种追加序号，自定义别名去除空白', () {
    final controller = LedgerController();
    final broker = controller.addBroker(
      date: '2026-01-01',
      code: 'HTZQ',
      name: '华泰证券',
    );
    expect(
      controller.addBrokerCash(
        date: '2026-01-02',
        brokerAccount: broker,
        currency: ' usd ',
      ),
      '$broker:Cash-USD',
    );
    expect(
      controller.addBrokerCash(
        date: '2026-01-02',
        brokerAccount: broker,
        currency: 'USD',
        name: '  美元账户  ',
      ),
      '$broker:Cash-USD-2',
    );
    expect(
      controller.addBrokerCash(
        date: '2026-01-02',
        brokerAccount: broker,
        currency: 'USD',
      ),
      '$broker:Cash-USD-3',
    );
    final custom = controller.accountByPath('$broker:Cash-USD-2')!;
    expect(custom.name, '美元账户');
    expect(custom.currencies, ['USD']);
    final defaultZh = controller.accountByPath('$broker:Cash-USD')!;
    expect(defaultZh.name, '华泰证券USD现金');
  });

  test('addSecurity 参数与平台校验失败不留半成品', () {
    final controller = LedgerController();
    final broker = controller.addBroker(
      date: '2026-01-01',
      code: 'HTZQ',
      name: '华泰证券',
    );
    controller.dirty = false;
    final before = controller.doc.toText();
    final revision = controller.doc.revision;
    var notifications = 0;
    controller.addListener(() => notifications++);

    final cases = <void Function(), CoreErrorCode>{
      () => controller.addSecurity(
        date: '2026-01-02',
        brokerAccount: broker,
        commodity: 'aapl',
        name: '苹果',
        code: 'AAPL',
        market: 'US',
        type: 'stock',
        quoteCurrency: 'USD',
      ): CoreErrorCode.invalidSecurityCode,
      () => controller.addSecurity(
        date: '2026-01-02',
        brokerAccount: broker,
        commodity: 'US-AAPL',
        name: '苹果',
        code: 'AAPL',
        market: 'US',
        type: 'stock',
        quoteCurrency: 'usd',
      ): CoreErrorCode.invalidQuoteCurrency,
      () => controller.addSecurity(
        date: '2026-01-02',
        brokerAccount: broker,
        commodity: 'US-AAPL',
        name: ' ',
        code: 'AAPL',
        market: 'US',
        type: 'stock',
        quoteCurrency: 'USD',
      ): CoreErrorCode.securityNameAndCodeEmpty,
      () => controller.addSecurity(
        date: '2026-01-02',
        brokerAccount: broker,
        commodity: 'US-AAPL',
        name: '苹果',
        code: 'AAPL',
        market: 'US',
        type: 'bond',
        quoteCurrency: 'USD',
      ): CoreErrorCode.invalidSecurityType,
      () => controller.addSecurity(
        date: '2026-02-30',
        brokerAccount: broker,
        commodity: 'US-AAPL',
        name: '苹果',
        code: 'AAPL',
        market: 'US',
        type: 'stock',
        quoteCurrency: 'USD',
      ): CoreErrorCode.invalidDate,
    };
    for (final entry in cases.entries) {
      try {
        entry.key();
        fail('应拒绝非法证券参数');
      } on ArgumentError catch (error) {
        expect(
          (error as CoreStructuredError).coreError.code,
          entry.value,
        );
      }
      expect(controller.doc.toText(), before);
      expect(controller.doc.revision, revision);
      expect(controller.doc.commodities, isEmpty);
      expect(controller.dirty, isFalse);
      expect(notifications, 0);
    }

    void missingBroker() => controller.addSecurity(
      date: '2026-01-02',
      brokerAccount: 'Assets:Investments:UNKNOWN',
      commodity: 'US-AAPL',
      name: '苹果',
      code: 'AAPL',
      market: 'US',
      type: 'stock',
      quoteCurrency: 'USD',
    );
    expect(missingBroker, throwsStateError);
    expect(controller.doc.commodities, isEmpty);
    expect(controller.dirty, isFalse);
  });

  test('addSecurity 在已关闭平台下拒绝且不写入证券数据', () {
    final controller = LedgerController();
    final broker = controller.addBroker(
      date: '2026-01-01',
      code: 'HTZQ',
      name: '华泰证券',
    );
    controller.closeAccount(controller.accountByPath(broker)!);
    controller.dirty = false;
    final before = controller.doc.toText();
    expect(
      () => controller.addSecurity(
        date: '2026-01-02',
        brokerAccount: broker,
        commodity: 'SH-600519',
        name: '贵州茅台',
        code: '600519',
        market: 'A',
        type: 'stock',
        quoteCurrency: 'CNY',
      ),
      throwsStateError,
    );
    expect(controller.doc.toText(), before);
    expect(controller.doc.commodities, isEmpty);
    expect(controller.dirty, isFalse);
  });

  test('addTransaction 带投资账户补建时交易非法不留部分修改', () {
    final controller = LedgerController(
      document: LedgerDocument.parse(
        '2026-01-01 open Expenses:Food CNY\n'
        '2026-01-01 open Assets:Cash CNY\n',
      ),
    );
    final before = controller.doc.toText();
    final revision = controller.doc.revision;
    var notifications = 0;
    controller.addListener(() => notifications++);

    expect(
      () => controller.addTransaction(
        Transaction(
          date: '2026-01-02',
          postings: [
            Posting('Expenses:Food', Amount(Decimal.parse('10'), 'cny')),
            const Posting('Assets:Cash'),
          ],
        ),
        withInvestmentAccounts: true,
      ),
      throwsArgumentError,
    );
    expect(controller.doc.toText(), before);
    expect(controller.doc.revision, revision);
    expect(controller.dirty, isFalse);
    expect(notifications, 0);
    expect(
      controller.accounts.map((a) => a.account),
      isNot(contains('Expenses:Investments:Fees')),
    );
  });

  test('save 未指定路径抛出结构化 noSavePath', () {
    final controller = LedgerController();
    try {
      controller.save();
      fail('应抛出 StateError');
    } on StateError catch (error) {
      expect(error, isA<CoreStructuredError>());
      expect(
        (error as CoreStructuredError).coreError.code,
        CoreErrorCode.noSavePath,
      );
      expect(error.message, '未指定保存路径');
    }
  });

  test('估值口径持久化开关开启时写入配置并通知一次', () {
    final tmp = Directory.systemTemp.createTempSync('investment_basis_persist');
    final old = AppConfig.configPathOverride;
    final path = '${tmp.path}/config.json';
    AppConfig.configPathOverride = path;
    addTearDown(() {
      AppConfig.configPathOverride = old;
      tmp.deleteSync(recursive: true);
    });

    final controller = LedgerController()..persistInvestmentConfig = true;
    var notifications = 0;
    controller.addListener(() => notifications++);
    controller.setValuationBasis(ValuationBasis.cost);
    expect(InvestmentConfig.load(path: path).basis, ValuationBasis.cost);
    expect(notifications, 1);
    expect(controller.dirty, isFalse);
    controller.setValuationBasis(ValuationBasis.cost);
    expect(notifications, 1);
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
