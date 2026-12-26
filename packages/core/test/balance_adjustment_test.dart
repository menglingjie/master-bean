import 'package:master_bean_core/master_bean_core.dart';
import 'package:test/test.dart';

const book = '''
2026-01-01 open Assets:Bank
2026-01-01 open Assets:Cash
2026-01-01 open Liabilities:CreditCard
2026-01-01 open Equity:Opening-Balances

2026-01-05 * "工资"
  Assets:Bank  20000 CNY
  Income:Salary  -20000 CNY

2026-01-10 * "午餐"
  Expenses:Food  35 CNY
  Assets:Cash  -35 CNY
''';

void main() {
  group('planBalanceAdjustment 期初', () {
    test('空账户按实际余额入账，对方为期初权益', () {
      final plan = planBalanceAdjustment(
        doc: LedgerDocument.parse(book),
        account: 'Assets:Bank',
        date: '2026-01-01',
        actualAmounts: {'CNY': Decimal.fromInt(1000)},
      );
      expect(plan.isOpening, isTrue);
      expect(plan.hasAdjustment, isTrue);
      expect(plan.transaction, isNotNull);
      expect(
        formatTransaction(plan.transaction!).join('\n'),
        '2026-01-01 * "" "期初余额"\n'
        '  Assets:Bank  1000.00 CNY\n'
        '  Equity:Opening-Balances  -1000.00 CNY',
      );
    });

    test('差额为零时不生成交易', () {
      final plan = planBalanceAdjustment(
        doc: LedgerDocument.parse(book),
        account: 'Assets:Cash',
        date: '2026-02-01',
        actualAmounts: {'CNY': Decimal.parse('-35')},
      );
      expect(plan.isOpening, isFalse);
      expect(plan.hasAdjustment, isFalse);
      expect(plan.transaction, isNull);
      expect(
        () => buildBalanceAdjustment(
          doc: LedgerDocument.parse(book),
          account: 'Assets:Cash',
          date: '2026-02-01',
          actualAmounts: {'CNY': Decimal.parse('-35')},
        ),
        throwsStateError,
      );
    });
  });

  group('planBalanceAdjustment 对账', () {
    test('补记差额并落到 Balance-Adjustments', () {
      final plan = planBalanceAdjustment(
        doc: LedgerDocument.parse(book),
        account: 'Assets:Bank',
        date: '2026-02-01',
        actualAmounts: {'CNY': Decimal.fromInt(20020)},
      );
      expect(plan.isOpening, isFalse);
      expect(
        formatTransaction(plan.transaction!).join('\n'),
        '2026-02-01 * "" "余额调整"\n'
        '  Assets:Bank  20.00 CNY\n'
        '  Equity:Balance-Adjustments  -20.00 CNY',
      );
    });

    test('多币种按货币分别计算', () {
      final doc = LedgerDocument.parse(
        '2026-01-01 open Assets:Alipay\n'
        '2026-02-01 * "消费"\n'
        '  Expenses:Food  10 CNY\n'
        '  Assets:Alipay  -10 CNY\n'
        '2026-02-02 * "买美股"\n'
        '  Assets:Alipay  5.00 USD\n'
        '  Expenses:Travel  -5.00 USD\n',
      );
      final plan = planBalanceAdjustment(
        doc: doc,
        account: 'Assets:Alipay',
        date: '2026-03-01',
        actualAmounts: {'CNY': Decimal.parse('90'), 'USD': Decimal.parse('6')},
      );
      expect(
        formatTransaction(plan.transaction!).join('\n'),
        '2026-03-01 * "" "余额调整"\n'
        '  Assets:Alipay  100.00 CNY\n'
        '  Assets:Alipay  1.00 USD\n'
        '  Equity:Balance-Adjustments  -100.00 CNY\n'
        '  Equity:Balance-Adjustments  -1.00 USD',
      );
    });

    test('多币种部分填写：未填写币种保持不变，且可被识别为未调整', () {
      final doc = LedgerDocument.parse(
        '2026-01-01 open Assets:Alipay\n'
        '2026-02-01 * "消费"\n'
        '  Expenses:Food  10 CNY\n'
        '  Assets:Alipay  -10 CNY\n'
        '2026-02-02 * "买美股"\n'
        '  Assets:Alipay  5.00 USD\n'
        '  Expenses:Travel  -5.00 USD\n',
      );
      // 只填 CNY，USD 留空。
      final plan = planBalanceAdjustment(
        doc: doc,
        account: 'Assets:Alipay',
        date: '2026-03-01',
        actualAmounts: {'CNY': Decimal.parse('90')},
      );
      // 只有 CNY 产生差额，USD 不产生差额（保持不变）。
      expect(plan.differences.keys, contains('CNY'));
      expect(plan.differences.containsKey('USD'), isFalse);
      // USD 账面余额非零且未填写，被识别为未调整币种。
      expect(plan.hasUnadjustedBalances, isTrue);
      expect(plan.unadjustedBalances['USD']!.toPlainString(), '5.00');
      // 交易里不含 USD posting。
      expect(
        formatTransaction(plan.transaction!).join('\n'),
        '2026-03-01 * "" "余额调整"\n'
        '  Assets:Alipay  100.00 CNY\n'
        '  Equity:Balance-Adjustments  -100.00 CNY',
      );
    });

    test('账面余额为零的币种即便未填写也不算未调整', () {
      final doc = LedgerDocument.parse(
        '2026-01-01 open Assets:Alipay\n'
        '2026-01-05 * "买入又卖出"\n'
        '  Assets:Alipay  5.00 USD\n'
        '  Assets:Alipay  -5.00 USD\n'
        '  Expenses:Travel  -5.00 USD\n'
        '  Income:Refund  5.00 USD\n',
      );
      // USD 账面净额为 0，未填写。
      final plan = planBalanceAdjustment(
        doc: doc,
        account: 'Assets:Alipay',
        date: '2026-03-01',
        actualAmounts: const {},
      );
      expect(plan.unadjustedBalances, isEmpty);
      expect(plan.hasUnadjustedBalances, isFalse);
    });

    test('指定日期只统计该日期之前的流水', () {
      final plan = planBalanceAdjustment(
        doc: LedgerDocument.parse(book),
        account: 'Assets:Bank',
        date: '2026-01-02', // 工资还没发
        actualAmounts: {'CNY': Decimal.fromInt(500)},
      );
      expect(plan.bookBalances['CNY'], isNull);
      expect(plan.isOpening, isTrue);
    });
  });

  group('planBalanceAdjustment 符号口径', () {
    test('负债账户界面正数、写回为负', () {
      final plan = planBalanceAdjustment(
        doc: LedgerDocument.parse(book),
        account: 'Liabilities:CreditCard',
        date: '2026-02-01',
        actualAmounts: {'CNY': Decimal.fromInt(100)},
        negated: true,
      );
      // 账面 -0（无流水），实际显示 100，差额显示 100，写回 -100。
      expect(plan.displayDifferences['CNY']!.toPlainString(), '100');
      expect(
        formatTransaction(plan.transaction!).join('\n'),
        '2026-02-01 * "" "期初余额"\n'
        '  Liabilities:CreditCard  -100.00 CNY\n'
        '  Equity:Opening-Balances  100.00 CNY',
      );
    });
  });

  group('planBalanceAdjustment 校验', () {
    test('账户未 open 抛异常', () {
      expect(
        () => planBalanceAdjustment(
          doc: LedgerDocument.parse(book),
          account: 'Assets:Unknown',
          date: '2026-02-01',
          actualAmounts: const {},
        ),
        throwsStateError,
      );
    });

    test('持有成本批次的账户拒绝走现金对账', () {
      final doc = LedgerDocument.parse(
        '2026-01-01 open Assets:Fund\n'
        '2026-01-05 * "买入"\n'
        '  Assets:Fund  10 AAPL {150 USD}\n'
        '  Assets:Cash  -1500 CNY\n',
      );
      expect(
        () => planBalanceAdjustment(
          doc: doc,
          account: 'Assets:Fund',
          date: '2026-02-01',
          actualAmounts: {'USD': Decimal.fromInt(1500)},
        ),
        throwsArgumentError,
      );
    });

    test('非法日期与货币被拒绝', () {
      expect(
        () => planBalanceAdjustment(
          doc: LedgerDocument.parse(book),
          account: 'Assets:Bank',
          date: '2026/02/01',
          actualAmounts: const {},
        ),
        throwsArgumentError,
      );
      expect(
        () => planBalanceAdjustment(
          doc: LedgerDocument.parse(book),
          account: 'Assets:Bank',
          date: '2026-02-01',
          actualAmounts: {'cny': Decimal.fromInt(1)},
        ),
        throwsArgumentError,
      );
    });

    test('非法日历日期被拒绝', () {
      expect(
        () => planBalanceAdjustment(
          doc: LedgerDocument.parse(book),
          account: 'Assets:Bank',
          date: '2026-02-30',
          actualAmounts: const {},
        ),
        throwsArgumentError,
      );
      expect(
        () => planBalanceAdjustment(
          doc: LedgerDocument.parse(book),
          account: 'Assets:Bank',
          date: '2026-13-01',
          actualAmounts: const {},
        ),
        throwsArgumentError,
      );
    });

    test('合法闰年日期通过', () {
      final plan = planBalanceAdjustment(
        doc: LedgerDocument.parse(book),
        account: 'Assets:Bank',
        date: '2024-02-29',
        actualAmounts: {'CNY': Decimal.fromInt(1000)},
      );
      expect(plan.transaction, isNotNull);
      expect(plan.transaction!.date, '2024-02-29');
    });
  });

  test('生成的交易可直接入账且试算平衡', () {
    final doc = LedgerDocument.parse(book);
    doc.appendOpen(
      date: '2026-02-01',
      account: adjustmentEquityAccount,
      name: '余额调整',
    );
    final txn = buildBalanceAdjustment(
      doc: doc,
      account: 'Assets:Bank',
      date: '2026-02-01',
      actualAmounts: {'CNY': Decimal.fromInt(20020)},
    );
    // 非期初对账默认落到 Balance-Adjustments，而非 Opening-Balances。
    expect(
      txn.postings.firstWhere((p) => p.account != 'Assets:Bank').account,
      adjustmentEquityAccount,
    );
    doc.appendTransaction(txn);
    final report = LedgerReport.build(doc);
    expect(report.trialResiduals['CNY']!.toPlainString(), '0');
    expect(
      report.lines
          .firstWhere((l) => l.account == 'Assets:Bank')
          .amounts['CNY']!
          .toPlainString(),
      '20020',
    );
  });

  test('buildBalanceAdjustment 默认权益账户按场景自动选择', () {
    final doc = LedgerDocument.parse(book);
    doc.appendOpen(
      date: '2026-02-01',
      account: adjustmentEquityAccount,
      name: '余额调整',
    );

    // 期初（账户在调整日前无余额）→ Opening-Balances。
    doc.appendOpen(date: '2026-01-01', account: 'Assets:NewAccount');
    final openingTxn = buildBalanceAdjustment(
      doc: doc,
      account: 'Assets:NewAccount',
      date: '2026-01-01',
      actualAmounts: {'CNY': Decimal.fromInt(500)},
    );
    expect(
      openingTxn.postings
          .firstWhere((p) => p.account != 'Assets:NewAccount')
          .account,
      openingEquityAccount,
    );

    // 对账（账户已有余额）→ Balance-Adjustments。
    final adjustmentTxn = buildBalanceAdjustment(
      doc: doc,
      account: 'Assets:Bank',
      date: '2026-02-01',
      actualAmounts: {'CNY': Decimal.fromInt(20020)},
    );
    expect(
      adjustmentTxn.postings
          .firstWhere((p) => p.account != 'Assets:Bank')
          .account,
      adjustmentEquityAccount,
    );

    // 显式传入时以传入值为准。
    const explicit = 'Equity:Custom';
    final explicitTxn = buildBalanceAdjustment(
      doc: doc,
      account: 'Assets:Bank',
      date: '2026-02-01',
      actualAmounts: {'CNY': Decimal.fromInt(20020)},
      equityAccount: explicit,
    );
    expect(
      explicitTxn.postings
          .firstWhere((p) => p.account != 'Assets:Bank')
          .account,
      explicit,
    );
  });

  test('默认摘要按 languageCode 生成英文，显式摘要与默认中文保持不变', () {
    final doc = LedgerDocument.parse(book);
    doc.appendOpen(date: '2026-01-01', account: 'Assets:NewAccount');

    final openingEn = buildBalanceAdjustment(
      doc: doc,
      account: 'Assets:NewAccount',
      date: '2026-01-01',
      actualAmounts: {'CNY': Decimal.fromInt(500)},
      languageCode: 'en',
    );
    expect(openingEn.narration, 'Opening balance');

    final adjustmentEn = buildBalanceAdjustment(
      doc: doc,
      account: 'Assets:Bank',
      date: '2026-02-01',
      actualAmounts: {'CNY': Decimal.fromInt(20020)},
      languageCode: 'en-US',
    );
    expect(adjustmentEn.narration, 'Balance adjustment');

    final custom = buildBalanceAdjustment(
      doc: doc,
      account: 'Assets:Bank',
      date: '2026-02-01',
      actualAmounts: {'CNY': Decimal.fromInt(20020)},
      narration: 'Custom narration',
      languageCode: 'en',
    );
    expect(custom.narration, 'Custom narration');

    final openingZh = buildBalanceAdjustment(
      doc: doc,
      account: 'Assets:NewAccount',
      date: '2026-01-01',
      actualAmounts: {'CNY': Decimal.fromInt(500)},
    );
    expect(openingZh.narration, '期初余额');
  });

  test('负债账户展示口径与未调整币种展示均取正', () {
    final doc = LedgerDocument.parse(
      '2026-01-01 open Liabilities:CreditCard\n'
      '2026-01-05 * "刷卡"\n'
      '  Expenses:Shopping  100 CNY\n'
      '  Liabilities:CreditCard  -100 CNY\n'
      '2026-01-06 * "美元消费"\n'
      '  Expenses:Travel  20 USD\n'
      '  Liabilities:CreditCard  -20 USD\n',
    );
    final plan = planBalanceAdjustment(
      doc: doc,
      account: 'Liabilities:CreditCard',
      date: '2026-02-01',
      actualAmounts: {'CNY': Decimal.fromInt(150)},
      negated: true,
    );
    expect(plan.displayBookBalances['CNY']!.toPlainString(), '100');
    expect(plan.displayBookBalances['USD']!.toPlainString(), '20');
    expect(plan.displayDifferences['CNY']!.toPlainString(), '50');
    expect(plan.unadjustedBalances['USD']!.toPlainString(), '-20');
    expect(plan.displayUnadjustedBalances['USD']!.toPlainString(), '20');
    expect(plan.bookBalances['CNY']!.toPlainString(), '-100');
    expect(plan.differences['CNY']!.toPlainString(), '-50');
    expect(checkBalance(plan.transaction!).balanced, isTrue);
  });

  test('部分更新空映射不生成调整，但保留未调整币种提示', () {
    final doc = LedgerDocument.parse(
      '2026-01-01 open Assets:Bank\n'
      '2026-01-02 * "工资"\n'
      '  Assets:Bank  100 CNY\n'
      '  Equity:Opening-Balances  -100 CNY\n',
    );
    final plan = planBalanceAdjustment(
      doc: doc,
      account: 'Assets:Bank',
      date: '2026-02-01',
      actualAmounts: const {},
    );
    expect(plan.hasAdjustment, isFalse);
    expect(plan.transaction, isNull);
    expect(plan.unadjustedBalances['CNY']!.toPlainString(), '100');
  });

  test('非法账户路径返回 invalidAccount 而非 accountNotOpen', () {
    try {
      planBalanceAdjustment(
        doc: LedgerDocument.parse(book),
        account: 'Foo:Bar',
        date: '2026-02-01',
        actualAmounts: const {},
      );
      fail('应拒绝非法账户');
    } on ArgumentError catch (error) {
      expect(
        (error as CoreStructuredError).coreError.code,
        CoreErrorCode.invalidAccount,
      );
    }
  });

  test('显式空摘要按传入值保留，不覆盖为默认摘要', () {
    final txn = buildBalanceAdjustment(
      doc: LedgerDocument.parse(book),
      account: 'Assets:Bank',
      date: '2026-02-01',
      actualAmounts: {'CNY': Decimal.fromInt(20020)},
      narration: '',
    );
    expect(txn.narration, '');
  });
}
