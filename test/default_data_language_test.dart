import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:master_bean/ledger_controller.dart';
import 'package:master_bean/l10n/app_localizations.dart';
import 'package:master_bean/locale_controller.dart';
import 'package:master_bean/main.dart';
import 'package:master_bean_core/master_bean_core.dart';

Decimal d(String value) => Decimal.parse(value);

Future<void> visible(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
}

Map<String, String?> accountNames(LedgerController controller) => {
  for (final account in controller.accounts) account.account: account.name,
};

LedgerController englishInvestmentController() {
  final controller = LedgerController();
  controller.addBroker(
    date: '2026-01-01',
    code: 'HTZQ',
    name: 'Huatai',
    languageCode: 'en',
  );
  controller.addSecurity(
    date: '2026-01-01',
    brokerAccount: 'Assets:Investments:HTZQ',
    commodity: 'SH-600519',
    name: 'Moutai',
    code: '600519',
    market: 'A',
    type: 'stock',
    quoteCurrency: 'CNY',
    languageCode: 'en',
  );
  controller.addTransaction(
    buildBuy(
      date: '2026-01-05',
      securityAccount: 'Assets:Investments:HTZQ:SH-600519',
      cashAccount: 'Assets:Investments:HTZQ:Cash',
      feeAccount: 'Expenses:Investments:Fees',
      commodity: 'SH-600519',
      units: d('100'),
      price: d('1500'),
      currency: 'CNY',
      fee: d('5'),
      narration: 'Buy Moutai',
    ),
  );
  return controller;
}

void main() {
  group('新数据默认语言（controller/core）', () {
    test('newLedger 英文写入英文模板别名，中文与未知语言保持/回退中文', () {
      final en = LedgerController()..newLedger(languageCode: 'en');
      expect(accountNames(en), {
        'Assets:Cash': 'Cash',
        'Assets:Bank': 'Bank card',
        'Liabilities:CreditCard': 'Credit card',
        'Expenses:Food': 'Dining',
        'Expenses:Transport': 'Transport',
        'Expenses:Shopping': 'Shopping',
        'Expenses:Housing': 'Housing',
        'Expenses:Entertainment': 'Entertainment',
        'Income:Salary': 'Salary',
        'Equity:Opening-Balances': 'Opening balance',
      });

      final zh = LedgerController()..newLedger();
      expect(accountNames(zh), {
        'Assets:Cash': '现金',
        'Assets:Bank': '银行卡',
        'Liabilities:CreditCard': '信用卡',
        'Expenses:Food': '餐饮',
        'Expenses:Transport': '交通',
        'Expenses:Shopping': '购物',
        'Expenses:Housing': '居住',
        'Expenses:Entertainment': '娱乐',
        'Income:Salary': '工资',
        'Equity:Opening-Balances': '期初余额',
      });

      final fallback = LedgerController()..newLedger(languageCode: 'fr');
      expect(fallback.accountByPath('Assets:Cash')!.name, '现金');
    });

    test('addBroker/addBrokerCash 按语言生成别名，账户路径与用户输入不变', () {
      final en = LedgerController();
      final broker = en.addBroker(
        date: '2026-01-01',
        code: 'HTZQ',
        name: 'Huatai',
        languageCode: 'en',
      );
      expect(broker, 'Assets:Investments:HTZQ');
      expect(en.accountByPath(broker)!.name, 'Huatai');
      expect(en.accountByPath('$broker:Cash')!.name, 'Huatai Cash');
      expect(
        en.accountByPath('Expenses:Investments:Fees')!.name,
        'Investment fees',
      );
      expect(
        en.accountByPath('Income:Investments:Gains')!.name,
        'Investment income',
      );
      expect(
        en.accountByPath('Income:Investments:Dividends')!.name,
        'Dividend income',
      );
      expect(
        en.accountByPath('Income:Investments:Interest')!.name,
        'Investment interest',
      );

      final usd = en.addBrokerCash(
        date: '2026-01-02',
        brokerAccount: broker,
        currency: 'USD',
        languageCode: 'en',
      );
      expect(usd, '$broker:Cash-USD');
      expect(en.accountByPath(usd)!.name, 'Huatai USD Cash');
      final custom = en.addBrokerCash(
        date: '2026-01-02',
        brokerAccount: broker,
        currency: 'HKD',
        name: 'My HKD cash',
        languageCode: 'en',
      );
      expect(en.accountByPath(custom)!.name, 'My HKD cash');

      final zh = LedgerController();
      final zhBroker = zh.addBroker(
        date: '2026-01-01',
        code: 'HTZQ',
        name: '华泰证券',
      );
      expect(zh.accountByPath('$zhBroker:Cash')!.name, '华泰证券现金');
      expect(zh.accountByPath('Income:Investments:Interest')!.name, '投资利息');
      final zhUsd = zh.addBrokerCash(
        date: '2026-01-02',
        brokerAccount: zhBroker,
        currency: 'USD',
      );
      expect(zh.accountByPath(zhUsd)!.name, '华泰证券USD现金');
    });

    test('自动补建分红/权益账户与摘要按语言生成，自定义摘要不变', () {
      final en = LedgerController();
      final broker = en.addBroker(
        date: '2026-01-01',
        code: 'HTZQ',
        name: 'Huatai',
        languageCode: 'en',
      );
      en.addSecurity(
        date: '2026-01-01',
        brokerAccount: broker,
        commodity: 'SH-600519',
        name: 'Moutai',
        code: '600519',
        market: 'A',
        type: 'stock',
        quoteCurrency: 'CNY',
        languageCode: 'en',
      );
      final txn = Transaction(
        date: '2026-01-02',
        narration: 'Cash dividend Moutai',
        postings: [
          Posting(
            'Income:Investments:Dividends:HTZQ:SH-600519',
            Amount(d('500'), 'CNY'),
          ),
          const Posting('Assets:Investments:HTZQ:Cash'),
        ],
      );
      en.addTransaction(txn, withInvestmentAccounts: true, languageCode: 'en');
      expect(
        en.accountByPath('Income:Investments:Dividends:HTZQ:SH-600519')!.name,
        'Dividend income Moutai·Huatai',
      );

      final balance = LedgerController(
        document: LedgerDocument.parse('2026-01-01 open Assets:Cash\n'),
      );
      balance.adjustBalance(
        account: 'Assets:Cash',
        date: '2026-01-01',
        actualAmounts: {'CNY': d('1000')},
        languageCode: 'en',
      );
      expect(balance.doc.transactions.last.txn.narration, 'Opening balance');
      expect(
        balance.accountByPath(openingEquityAccount)!.name,
        'Opening balance',
      );

      final reconcile = LedgerController(
        document: LedgerDocument.parse(
          '2026-01-01 open Assets:Bank\n'
          '2026-01-02 * "" "Salary"\n'
          '  Assets:Bank  20000 CNY\n'
          '  Equity:Opening-Balances  -20000 CNY\n',
        ),
      );
      reconcile.adjustBalance(
        account: 'Assets:Bank',
        date: '2026-02-01',
        actualAmounts: {'CNY': d('19950')},
        languageCode: 'en',
      );
      expect(
        reconcile.doc.transactions.last.txn.narration,
        'Balance adjustment',
      );
      expect(
        reconcile.accountByPath(adjustmentEquityAccount)!.name,
        'Balance adjustment',
      );

      reconcile.adjustBalance(
        account: 'Assets:Bank',
        date: '2026-02-01',
        actualAmounts: {'CNY': d('19900')},
        narration: 'Custom reconcile',
        languageCode: 'en',
      );
      expect(reconcile.doc.transactions.last.txn.narration, 'Custom reconcile');

      final zh = LedgerController(
        document: LedgerDocument.parse('2026-01-01 open Assets:Cash\n'),
      );
      zh.ensureOpeningBalancesAccount(date: '2026-01-01');
      zh.ensureBalanceAdjustmentsAccount(date: '2026-01-01');
      expect(zh.accountByPath(openingEquityAccount)!.name, '期初余额');
      expect(zh.accountByPath(adjustmentEquityAccount)!.name, '余额调整');
    });

    test('投资持仓调整默认摘要与自动权益账户按语言生成，自定义摘要不变', () {
      final controller = englishInvestmentController();
      controller.adjustInvestmentPosition(
        account: 'Assets:Investments:HTZQ:SH-600519',
        commodity: 'SH-600519',
        currency: 'CNY',
        date: '2026-02-01',
        targetUnits: d('120'),
        targetCostPerUnit: d('1400'),
        languageCode: 'en',
      );
      expect(
        controller.doc.transactions.last.txn.narration,
        'Holding adjustment Moutai',
      );
      expect(
        controller.accountByPath(adjustmentEquityAccount)!.name,
        'Balance adjustment',
      );

      final opening = LedgerController();
      final broker = opening.addBroker(
        date: '2026-01-01',
        code: 'HTZQ',
        name: 'Huatai',
        languageCode: 'en',
      );
      opening.addSecurity(
        date: '2026-01-01',
        brokerAccount: broker,
        commodity: 'SH-600519',
        name: 'Moutai',
        code: '600519',
        market: 'A',
        type: 'stock',
        quoteCurrency: 'CNY',
        languageCode: 'en',
      );
      opening.adjustInvestmentPosition(
        account: '$broker:SH-600519',
        commodity: 'SH-600519',
        currency: 'CNY',
        date: '2026-01-01',
        targetUnits: d('100'),
        targetCostPerUnit: d('1400'),
        languageCode: 'en',
      );
      expect(
        opening.doc.transactions.last.txn.narration,
        'Opening holding Moutai',
      );
      expect(
        opening.accountByPath(openingEquityAccount)!.name,
        'Opening balance',
      );

      opening.adjustInvestmentPosition(
        account: '$broker:SH-600519',
        commodity: 'SH-600519',
        currency: 'CNY',
        date: '2026-02-01',
        targetUnits: d('80'),
        targetCostPerUnit: d('1400'),
        narration: 'Custom holding',
        languageCode: 'en',
      );
      expect(opening.doc.transactions.last.txn.narration, 'Custom holding');
    });
  });

  group('新数据默认语言（UI）', () {
    testWidgets('英文界面新建账本写入英文默认别名', (tester) async {
      final controller = LedgerController();
      await tester.pumpWidget(
        MasterBeanApp(locale: const Locale('en'), controller: controller),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('ledger_menu')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('new_ledger')));
      await tester.pumpAndSettle();

      expect(controller.accountByPath('Assets:Cash')!.name, 'Cash');
      expect(
        controller.accountByPath('Equity:Opening-Balances')!.name,
        'Opening balance',
      );
      expect(controller.accountByPath('Assets:Bank')!.name, 'Bank card');
    });

    testWidgets('英文界面首次买入：账户别名与默认摘要为英文', (tester) async {
      final controller = LedgerController();
      await tester.binding.setSurfaceSize(const Size(1200, 1600));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        MasterBeanApp(locale: const Locale('en'), controller: controller),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Investments'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('buy_investment')));
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byKey(const Key('investment_new_broker_name')),
        'Huatai',
      );
      await tester.enterText(
        find.byKey(const Key('investment_new_broker_code')),
        'HTZQ',
      );
      await tester.enterText(
        find.byKey(const Key('investment_new_security_name')),
        'Moutai',
      );
      await tester.enterText(
        find.byKey(const Key('investment_new_security_code')),
        '600519',
      );
      await visible(tester, find.byKey(const Key('investment_units')));
      await tester.enterText(find.byKey(const Key('investment_units')), '100');
      await visible(tester, find.byKey(const Key('investment_price')));
      await tester.enterText(find.byKey(const Key('investment_price')), '1500');
      await tester.fling(
        find.byType(ListView).last,
        const Offset(0, -700),
        2000,
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('investment_editor_submit')));
      await tester.pumpAndSettle();

      expect(controller.doc.transactions.single.txn.narration, 'Buy Moutai');
      expect(
        controller.accountByPath('Assets:Investments:HTZQ')!.name,
        'Huatai',
      );
      expect(
        controller.accountByPath('Assets:Investments:HTZQ:Cash')!.name,
        'Huatai Cash',
      );
      expect(
        controller.accountByPath('Assets:Investments:HTZQ:SH-600519')!.name,
        'Moutai',
      );
      expect(
        controller.accountByPath('Expenses:Investments:Fees')!.name,
        'Investment fees',
      );
      expect(
        controller.accountByPath('Income:Investments:Gains')!.name,
        'Investment income',
      );
    });

    testWidgets('英文界面卖出、现金分红与红利再投默认摘要为英文', (tester) async {
      final controller = englishInvestmentController();
      // 模拟旧账本：删掉汇总分红账户，验证写入时自动补建英文别名。
      controller.doc.entries.removeWhere(
        (entry) =>
            entry is OpenEntry &&
            entry.account == 'Income:Investments:Dividends',
      );
      await tester.binding.setSurfaceSize(const Size(1200, 1600));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        MasterBeanApp(locale: const Locale('en'), controller: controller),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Investments'));
      await tester.pumpAndSettle();

      // 卖出默认摘要。
      await tester.tap(find.byKey(const Key('sell_investment')));
      await tester.pumpAndSettle();
      await visible(tester, find.byKey(const Key('investment_units')));
      await tester.enterText(find.byKey(const Key('investment_units')), '10');
      await visible(tester, find.byKey(const Key('investment_price')));
      await tester.enterText(find.byKey(const Key('investment_price')), '1600');
      await visible(tester, find.byKey(const Key('investment_fee')));
      await tester.fling(
        find.byType(ListView).last,
        const Offset(0, -700),
        2000,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('investment_editor_submit')));
      await tester.pumpAndSettle();
      expect(controller.doc.transactions.last.txn.narration, 'Sell Moutai');

      // 现金分红默认摘要与自动补建分红子账户英文别名。
      await tester.tap(find.byKey(const Key('dividend_investment')));
      await tester.pumpAndSettle();
      await visible(tester, find.byKey(const Key('dividend_amount')));
      await tester.enterText(find.byKey(const Key('dividend_amount')), '500');
      await tester.fling(
        find.byType(ListView).last,
        const Offset(0, -500),
        1500,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('dividend_editor_submit')));
      await tester.pumpAndSettle();
      expect(
        controller.doc.transactions.last.txn.narration,
        'Cash dividend Moutai',
      );
      expect(
        controller.accountByPath('Income:Investments:Dividends')!.name,
        'Dividend income',
      );
      expect(
        controller
            .accountByPath('Income:Investments:Dividends:HTZQ:SH-600519')!
            .name,
        'Dividend income Moutai·Huatai',
      );

      // 红利再投默认摘要。
      await tester.tap(find.byKey(const Key('dividend_investment')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Dividend reinvestment'));
      await tester.pumpAndSettle();
      await visible(tester, find.byKey(const Key('dividend_units')));
      await tester.enterText(find.byKey(const Key('dividend_units')), '2');
      await visible(tester, find.byKey(const Key('dividend_price')));
      await tester.enterText(find.byKey(const Key('dividend_price')), '1600');
      await tester.fling(
        find.byType(ListView).last,
        const Offset(0, -500),
        1500,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('dividend_editor_submit')));
      await tester.pumpAndSettle();
      expect(
        controller.doc.transactions.last.txn.narration,
        'Dividend reinvestment Moutai',
      );
    });

    testWidgets('切换界面语言不改写已有账本数据', (tester) async {
      final controller = LedgerController()..newLedger(languageCode: 'en');
      final before = controller.doc.toText();
      final localeController = LocaleController.fixed(const Locale('en'));
      await tester.pumpWidget(
        MasterBeanApp(
          controller: controller,
          localeController: localeController,
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Transactions'), findsOneWidget);

      localeController.setLanguage(LocaleConfig.chinese);
      await tester.pumpAndSettle();

      expect(find.text('交易'), findsOneWidget);
      expect(controller.doc.toText(), before);
      expect(controller.accountByPath('Assets:Cash')!.name, 'Cash');
      expect(
        controller.accountByPath('Equity:Opening-Balances')!.name,
        'Opening balance',
      );
    });

    testWidgets('英文界面无 delegate 回退中文时仍写中文默认数据', (tester) async {
      final controller = LedgerController();
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) {
              expect(context.dataLanguageCode, 'zh');
              return const SizedBox();
            },
          ),
        ),
      );
      controller.newLedger();
      expect(controller.accountByPath('Assets:Cash')!.name, '现金');
    });
  });
}
