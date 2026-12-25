import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:master_bean/ledger_controller.dart';
import 'package:master_bean/main.dart';
import 'package:master_bean/ui/investment_cash.dart';
import 'package:master_bean/ui/investment_editor_page.dart';
import 'package:master_bean_core/master_bean_core.dart';

const securityAccount = 'Assets:Investments:HTZQ:SH-600519';
const cashAccount = 'Assets:Investments:HTZQ:Cash';
const feeAccount = 'Expenses:Investments:Fees';
const gainAccount = 'Income:Investments:Gains';
const dividendAccount = 'Income:Investments:Dividends';
const dividendSecurityAccount = '$dividendAccount:HTZQ:$commodity';
const commodity = 'SH-600519';

Decimal d(String value) => Decimal.parse(value);

Future<void> visible(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
}

LedgerController investmentController({bool secondBuy = false}) {
  final controller = LedgerController();
  controller.addBroker(date: '2026-01-01', code: 'HTZQ', name: '华泰证券');
  controller.addSecurity(
    date: '2026-01-01',
    brokerAccount: 'Assets:Investments:HTZQ',
    commodity: commodity,
    name: '贵州茅台',
    code: '600519',
    market: 'A',
    type: 'stock',
    quoteCurrency: 'CNY',
  );
  controller.addTransaction(
    buildBuy(
      date: '2026-01-05',
      securityAccount: securityAccount,
      cashAccount: cashAccount,
      feeAccount: feeAccount,
      commodity: commodity,
      units: d('100'),
      price: d('1500'),
      currency: 'CNY',
      fee: d('5'),
      narration: '买入 贵州茅台',
    ),
  );
  if (secondBuy) {
    controller.addTransaction(
      buildBuy(
        date: '2026-02-10',
        securityAccount: securityAccount,
        cashAccount: cashAccount,
        feeAccount: feeAccount,
        commodity: commodity,
        units: d('100'),
        price: d('1600'),
        currency: 'CNY',
        fee: d('5'),
        narration: '买入 贵州茅台',
      ),
    );
  }
  return controller;
}

void main() {
  test('平台现金同时匹配主账户和子账户，不误配相近前缀平台', () {
    final report = LedgerReport.build(
      LedgerDocument.parse(
        '2026-01-01 * "平台现金"\n'
        '  Assets:Investments:HTZQ  100 CNY\n'
        '  Assets:Investments:HTZQ:Cash  20 CNY\n'
        '  Assets:Investments:HTZQ2  7 CNY\n'
        '  Equity:Opening-Balances  -127 CNY\n',
      ),
    );

    final lines = brokerCashLines(report, 'Assets:Investments:HTZQ').toList();
    expect(lines.map((line) => line.account), [
      'Assets:Investments:HTZQ',
      'Assets:Investments:HTZQ:Cash',
    ]);
    expect(sumReportLines(lines)['CNY'], d('120'));
  });

  testWidgets('紧凑屏账户页：投资平台操作收纳进溢出菜单', (tester) async {
    final controller = LedgerController();
    controller.addBroker(date: '2026-01-01', code: 'HTZQ', name: '华泰证券');
    await tester.binding.setSurfaceSize(const Size(360, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(MasterBeanApp(locale: const Locale('zh'), controller: controller));

    await tester.tap(find.text('账户'));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const Key('account_more_Assets:Investments:HTZQ')),
      findsOneWidget,
    );
    expect(
      find.byKey(const Key('manage_broker_Assets:Investments:HTZQ')),
      findsNothing,
    );
    expect(
      find.byKey(const Key('edit_account_Assets:Investments:HTZQ')),
      findsNothing,
    );
    expect(
      find.byKey(const Key('close_account_Assets:Investments:HTZQ')),
      findsNothing,
    );

    await tester.tap(
      find.byKey(const Key('account_more_Assets:Investments:HTZQ')),
    );
    await tester.pumpAndSettle();
    expect(find.text('管理子账户'), findsOneWidget);
    expect(find.text('编辑投资平台'), findsOneWidget);
    expect(find.text('关闭投资平台'), findsOneWidget);

    await tester.tap(
      find.byKey(const Key('close_account_Assets:Investments:HTZQ')),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('close_account_confirm')), findsOneWidget);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('close_account_confirm')), findsNothing);
  });

  testWidgets('紧凑屏管理子账户：全屏页展示且无溢出', (tester) async {
    final controller = investmentController();
    await tester.binding.setSurfaceSize(const Size(360, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(MasterBeanApp(locale: const Locale('zh'), controller: controller));

    await tester.tap(find.text('账户'));
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(const Key('account_more_Assets:Investments:HTZQ')),
    );
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(const Key('manage_broker_Assets:Investments:HTZQ')),
    );
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.text('管理子账户'), findsOneWidget);
    expect(find.byKey(const Key('manage_broker_list')), findsOneWidget);
    expect(
      find.byKey(const Key('manage_broker_account_$cashAccount')),
      findsOneWidget,
    );
    expect(
      find.byKey(const Key('manage_broker_account_$securityAccount')),
      findsOneWidget,
    );
    expect(
      find.byKey(const Key('manage_broker_adjust_$cashAccount')),
      findsOneWidget,
    );
    expect(
      find.byKey(const Key('manage_broker_edit_$securityAccount')),
      findsOneWidget,
    );
    expect(find.byKey(const Key('manage_broker_add_cash')), findsOneWidget);
    expect(find.byKey(const Key('manage_broker_add_security')), findsOneWidget);

    await tester.tap(find.byKey(const Key('manage_broker_close')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('manage_broker_list')), findsNothing);
  });

  testWidgets('账户页可新建空投资平台，无需先发生买入', (tester) async {
    final controller = LedgerController();
    await tester.binding.setSurfaceSize(const Size(1200, 1600));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(MasterBeanApp(locale: const Locale('zh'), controller: controller));

    await tester.tap(find.text('账户'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('add_account')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('add_investment_platform')));
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byKey(const Key('investment_platform_name')),
      '华泰证券',
    );
    await tester.enterText(
      find.byKey(const Key('investment_platform_code')),
      'HTZQ',
    );
    await tester.tap(find.byKey(const Key('investment_platform_submit')));
    await tester.pumpAndSettle();

    expect(
      controller.allBrokerAccounts.single.account,
      'Assets:Investments:HTZQ',
    );
    expect(controller.investmentReport.holdings, isEmpty);
    expect(find.text('华泰证券（Assets:Investments:HTZQ）'), findsOneWidget);
    expect(
      controller.accounts.map((a) => a.account),
      contains('Assets:Investments:HTZQ:Cash'),
    );
  });

  testWidgets('平台管理可新增现金账户，并继续显示在子账户列表', (tester) async {
    final controller = LedgerController();
    controller.addBroker(date: '2026-01-01', code: 'HTZQ', name: '华泰证券');
    await tester.binding.setSurfaceSize(const Size(1200, 1600));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(MasterBeanApp(locale: const Locale('zh'), controller: controller));

    await tester.tap(find.text('账户'));
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(const Key('manage_broker_Assets:Investments:HTZQ')),
    );
    await tester.pumpAndSettle();
    expect(find.text('华泰证券（Assets:Investments:HTZQ） 的子账户'), findsOneWidget);

    await tester.tap(find.byKey(const Key('manage_broker_add_cash')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const Key('broker_cash_currency')),
      'USD',
    );
    await tester.tap(find.byKey(const Key('broker_cash_submit')));
    await tester.pumpAndSettle();

    expect(
      controller.accounts.map((a) => a.account),
      contains('Assets:Investments:HTZQ:Cash-USD'),
    );
    expect(
      find.byKey(
        const Key('manage_broker_account_Assets:Investments:HTZQ:Cash-USD'),
      ),
      findsOneWidget,
    );

    await tester.tap(find.byKey(const Key('manage_broker_close')));
    await tester.pumpAndSettle();
    // 平台汇总不逐条列出子账户，但应明确显示现金账户数量。
    expect(find.textContaining('2 个现金账户'), findsOneWidget);
  });

  testWidgets('账户页点击平台后投资页聚焦该平台，可恢复全部平台', (tester) async {
    final controller = LedgerController();
    controller.addBroker(date: '2026-01-01', code: 'HTZQ', name: '华泰证券');
    controller.addBroker(date: '2026-01-01', code: 'ALIPAY', name: '支付宝');
    await tester.binding.setSurfaceSize(const Size(1200, 1600));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(MasterBeanApp(locale: const Locale('zh'), controller: controller));

    await tester.tap(find.text('账户'));
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(const Key('open_broker_Assets:Investments:HTZQ')),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('investment_focus_label')), findsOneWidget);
    expect(find.text('正在查看：华泰证券'), findsOneWidget);
    expect(find.text('支付宝'), findsNothing);

    await tester.tap(find.byKey(const Key('investment_clear_focus')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('investment_focus_label')), findsNothing);
    expect(find.text('支付宝'), findsOneWidget);
  });

  testWidgets('从账户页进入聚焦投资页后，返回按钮与系统返回都先回账户页', (tester) async {
    final controller = LedgerController();
    controller.addBroker(date: '2026-01-01', code: 'HTZQ', name: '华泰证券');
    await tester.binding.setSurfaceSize(const Size(1200, 1600));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(MasterBeanApp(locale: const Locale('zh'), controller: controller));

    Future<void> openFocusedBroker() async {
      await tester.tap(find.text('账户'));
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const Key('open_broker_Assets:Investments:HTZQ')),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('investment_focus_label')), findsOneWidget);
      expect(find.byKey(const Key('back_to_accounts')), findsOneWidget);
    }

    Future<void> expectBackOnAccounts() async {
      expect(find.byKey(const Key('accounts_search')), findsOneWidget);
      expect(find.byKey(const Key('investment_focus_label')), findsNothing);
      expect(find.byKey(const Key('back_to_accounts')), findsNothing);
    }

    await openFocusedBroker();
    await tester.tap(find.byKey(const Key('back_to_accounts')));
    await tester.pumpAndSettle();
    await expectBackOnAccounts();

    // 系统返回键 / 侧滑返回只回退来源 tab，不直接退出应用。
    await openFocusedBroker();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await expectBackOnAccounts();

    // 手动切换导航后清空临时返回状态，再进投资页是总览。
    await openFocusedBroker();
    await tester.tap(find.text('交易'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('投资'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('investment_focus_label')), findsNothing);
    expect(find.byKey(const Key('back_to_accounts')), findsNothing);
  });

  testWidgets('非标准路径 broker 账户仍按完整路径归集现金和持仓', (tester) async {
    final controller = LedgerController(
      document: LedgerDocument.parse(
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
      ),
    );
    await tester.binding.setSurfaceSize(const Size(1200, 1600));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(MasterBeanApp(locale: const Locale('zh'), controller: controller));

    await tester.tap(find.text('账户'));
    await tester.pumpAndSettle();
    expect(find.text('华泰证券（Assets:Broker:HTZQ）'), findsOneWidget);
    expect(find.textContaining('1 只持仓'), findsOneWidget);

    await tester.tap(find.byKey(const Key('open_broker_Assets:Broker:HTZQ')));
    await tester.pumpAndSettle();
    expect(find.text('正在查看：华泰证券'), findsOneWidget);
    expect(
      find.byKey(const Key('holding_Assets:Broker:HTZQ:SH-600519')),
      findsOneWidget,
    );
  });

  testWidgets('已关闭平台在账户页隐藏子账户，投资页历史持仓只读', (tester) async {
    final controller = investmentController();
    final broker = controller.accounts
        .where((a) => a.account == 'Assets:Investments:HTZQ')
        .single;
    controller.closeAccount(broker);
    await tester.binding.setSurfaceSize(const Size(1200, 1600));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(MasterBeanApp(locale: const Locale('zh'), controller: controller));

    await tester.tap(find.text('账户'));
    await tester.pumpAndSettle();
    expect(find.text('已关闭'), findsOneWidget);
    expect(find.text(cashAccount), findsNothing);
    expect(find.text(securityAccount), findsNothing);
    expect(
      find.byKey(const Key('open_broker_Assets:Investments:HTZQ')),
      findsOneWidget,
    );

    await tester.tap(find.text('投资'));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const Key('investment_closed_Assets:Investments:HTZQ')),
      findsOneWidget,
    );
    await tester.tap(find.byKey(const Key('holding_more_$securityAccount')));
    await tester.pumpAndSettle();
    expect(find.byType(PopupMenuItem<String>), findsOneWidget);
    expect(find.text('详情'), findsOneWidget);

    await tester.tap(find.text('详情'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('detail_broker_closed')), findsOneWidget);
    final buy = tester.widget<FilledButton>(
      find.byKey(const Key('detail_buy')),
    );
    expect(buy.onPressed, isNull);
  });

  testWidgets('投资页不再提供初始化持仓入口，空状态引导到账户页设置期初', (tester) async {
    final controller = LedgerController();
    await tester.binding.setSurfaceSize(const Size(1200, 1600));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(MasterBeanApp(locale: const Locale('zh'), controller: controller));

    await tester.tap(find.text('投资'));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('initialize_investment')), findsNothing);
    expect(find.text('初始化已有持仓'), findsNothing);
    expect(find.text('还没有投资持仓，可买入或到账户页设置期初持仓'), findsOneWidget);
  });

  testWidgets('持仓菜单不再显示补记期初批次，仅保留调整份额/成本', (tester) async {
    final controller = investmentController();
    await tester.binding.setSurfaceSize(const Size(1200, 1600));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(MasterBeanApp(locale: const Locale('zh'), controller: controller));

    await tester.tap(find.text('投资'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('holding_more_$securityAccount')));
    await tester.pumpAndSettle();

    expect(find.text('补记期初批次'), findsNothing);
    expect(find.text('调整份额/成本'), findsOneWidget);
  });

  testWidgets('买入表单净值按所选证券刷新：最新价 → 最近买入成本 → 空', (tester) async {
    final controller = LedgerController();
    controller.addBroker(date: '2026-01-01', code: 'HTZQ', name: '华泰证券');
    const pricedAccount = 'Assets:Investments:HTZQ:SH-600519';
    const boughtAccount = 'Assets:Investments:HTZQ:FUND-005827';
    const emptyAccount = 'Assets:Investments:HTZQ:SZ-000001';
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
    controller.addSecurity(
      date: '2026-01-01',
      brokerAccount: 'Assets:Investments:HTZQ',
      commodity: 'FUND-005827',
      name: '易方达蓝筹精选混合',
      code: '005827',
      market: 'FUND',
      type: 'fund',
      quoteCurrency: 'CNY',
    );
    controller.addSecurity(
      date: '2026-01-01',
      brokerAccount: 'Assets:Investments:HTZQ',
      commodity: 'SZ-000001',
      name: '平安银行',
      code: '000001',
      market: 'A',
      type: 'stock',
      quoteCurrency: 'CNY',
    );
    controller.addTransaction(
      buildBuy(
        date: '2026-01-05',
        securityAccount: pricedAccount,
        cashAccount: cashAccount,
        feeAccount: feeAccount,
        commodity: 'SH-600519',
        units: d('100'),
        price: d('1500'),
        currency: 'CNY',
      ),
    );
    controller.updatePrice(
      date: '2026-02-01',
      commodity: 'SH-600519',
      amount: Amount(d('1700'), 'CNY'),
    );
    controller.addTransaction(
      buildBuy(
        date: '2026-01-06',
        securityAccount: boughtAccount,
        cashAccount: cashAccount,
        feeAccount: feeAccount,
        commodity: 'FUND-005827',
        units: d('100'),
        price: d('2.5'),
        currency: 'CNY',
      ),
    );
    controller.addTransaction(
      buildBuy(
        date: '2026-02-06',
        securityAccount: boughtAccount,
        cashAccount: cashAccount,
        feeAccount: feeAccount,
        commodity: 'FUND-005827',
        units: d('100'),
        price: d('2.8'),
        currency: 'CNY',
      ),
    );

    String priceText() => tester
        .widget<TextField>(find.byKey(const Key('investment_price')))
        .controller!
        .text;
    Future<void> pickSecurity(String account, String query) async {
      await visible(tester, find.byKey(const Key('investment_security')));
      await tester.tap(find.byKey(const Key('investment_security')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('account_picker_search')),
        query,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(Key('account_picker_option_$account')));
      await tester.pumpAndSettle();
    }

    await tester.binding.setSurfaceSize(const Size(1200, 1600));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MasterBeanApp(locale: const Locale('zh'), controller: controller),
    );
    await tester.tap(find.text('投资'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('buy_investment')));
    await tester.pumpAndSettle();

    // 默认选中第一只证券：优先最新 price 指令的 1700。
    await visible(tester, find.byKey(const Key('investment_price')));
    expect(priceText(), '1700');

    // 切换为无 price 指令的基金：回退到最近一次买入净值 2.8，而非初始的 1700。
    await pickSecurity(boughtAccount, '易方达');
    expect(priceText(), '2.8');

    // 切换为从未买入也没有价格的证券：清空，不保留上一只证券的净值。
    await pickSecurity(emptyAccount, '平安银行');
    expect(priceText(), '');

    // 再切回有最新价的证券，并按「+ 新增证券」：新增时同样不应残留旧值。
    await pickSecurity(pricedAccount, '贵州茅台');
    expect(priceText(), '1700');
    await visible(tester, find.byKey(const Key('investment_security')));
    await tester.tap(find.byKey(const Key('investment_security')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('+ 新增证券'));
    await tester.pumpAndSettle();
    expect(priceText(), '');
  });

  testWidgets('首次买入：同时创建券商、证券、现金/费用/收益账户并平衡入账', (tester) async {
    final controller = LedgerController();
    await tester.binding.setSurfaceSize(const Size(1200, 1600));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(MasterBeanApp(locale: const Locale('zh'), controller: controller));

    await tester.tap(find.text('投资'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('buy_investment')));
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byKey(const Key('investment_new_broker_name')),
      '华泰证券',
    );
    await tester.enterText(
      find.byKey(const Key('investment_new_broker_code')),
      'HTZQ',
    );
    await tester.enterText(
      find.byKey(const Key('investment_new_security_name')),
      '贵州茅台',
    );
    await tester.enterText(
      find.byKey(const Key('investment_new_security_code')),
      '600519',
    );
    await visible(tester, find.byKey(const Key('investment_units')));
    await tester.enterText(find.byKey(const Key('investment_units')), '100');
    await visible(tester, find.byKey(const Key('investment_price')));
    await tester.enterText(find.byKey(const Key('investment_price')), '1500');
    await visible(tester, find.byKey(const Key('investment_fee')));
    await tester.enterText(find.byKey(const Key('investment_fee')), '5');
    await tester.fling(find.byType(ListView).last, const Offset(0, -700), 2000);
    await tester.pumpAndSettle();
    expect(find.textContaining('支出 150,005.00 CNY'), findsOneWidget);

    await tester.tap(find.byKey(const Key('investment_editor_submit')));
    await tester.pumpAndSettle();

    expect(
      controller.doc.openDirectives.map((a) => a.account),
      containsAll([
        'Assets:Investments:HTZQ',
        cashAccount,
        securityAccount,
        feeAccount,
        gainAccount,
      ]),
    );
    expect(controller.doc.commodities.single.name, '贵州茅台');
    expect(controller.doc.commodities.single.currency, commodity);
    final entry = controller.doc.transactions.single;
    expect(entry.hasComplexPostings, isFalse);
    expect(checkBalance(entry.txn).balanced, isTrue);
    expect(entry.txn.postings[1].cost!.date, LedgerController.today());
    expect(entry.txn.postings.first.amount.toString(), '-150005.00 CNY');

    final holding = controller.investmentReport.holdings.single;
    expect(holding.units.toPlainString(), '100');
    expect(holding.costBasis.toPlainString(), '150000');
    expect(holding.broker, 'HTZQ');
    expect(find.text('贵州茅台'), findsWidgets);
  });

  testWidgets('场外基金可从余额宝付款，持仓仍归支付宝平台', (tester) async {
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
    await tester.binding.setSurfaceSize(const Size(1200, 1600));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(MasterBeanApp(locale: const Locale('zh'), controller: controller));

    await tester.tap(find.text('投资'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('buy_investment')));
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byKey(const Key('investment_new_broker_name')),
      '支付宝',
    );
    await tester.enterText(
      find.byKey(const Key('investment_new_broker_code')),
      'ALIPAY',
    );
    await tester.tap(find.byKey(const Key('investment_market')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('场外基金').last);
    await tester.pumpAndSettle();

    // 场外基金不再默认使用平台现金；标准银行卡账户优先。
    expect(find.text('招商银行卡（Assets:Bank:CMB）'), findsOneWidget);
    await tester.enterText(
      find.byKey(const Key('investment_new_security_name')),
      '易方达蓝筹精选混合',
    );
    await tester.enterText(
      find.byKey(const Key('investment_new_security_code')),
      '005827',
    );

    final cashSelector = find.byKey(const Key('investment_cash_account'));
    await visible(tester, cashSelector);
    await tester.tap(cashSelector);
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const Key('account_picker_search')),
      '余额宝',
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('余额宝（Assets:Alipay:YuEBao）'));
    await tester.pumpAndSettle();
    await visible(tester, find.byKey(const Key('investment_amount')));
    await tester.enterText(find.byKey(const Key('investment_amount')), '1000');
    await visible(tester, find.byKey(const Key('investment_price')));
    await tester.enterText(find.byKey(const Key('investment_price')), '2');

    await tester.tap(find.byKey(const Key('investment_editor_submit')));
    await tester.pumpAndSettle();

    final entry = controller.doc.transactions.single;
    expect(checkBalance(entry.txn).balanced, isTrue);
    expect(entry.txn.postings[0].account, 'Assets:Alipay:YuEBao');
    expect(entry.txn.postings[0].amount!.number.compareTo(d('-1000')), 0);
    expect(entry.txn.postings[0].amount!.currency, 'CNY');
    expect(
      entry.txn.postings[1].account,
      'Assets:Investments:ALIPAY:FUND-005827',
    );
    expect(entry.txn.postings[1].amount!.number.compareTo(d('500')), 0);
    expect(entry.txn.postings[1].amount!.currency, 'FUND-005827');
    expect(entry.txn.postings[1].cost!.number.toPlainString(), '2');
    expect(
      controller.doc.openDirectives.map((a) => a.account),
      containsAll([
        'Assets:Investments:ALIPAY',
        'Assets:Investments:ALIPAY:Cash',
        'Assets:Investments:ALIPAY:FUND-005827',
      ]),
    );
    expect(controller.investmentReport.holdings.single.broker, 'ALIPAY');
  });

  testWidgets('跨批次卖出：表单预览 FIFO，入账后剩余 50 股且已实现 22000', (tester) async {
    final controller = investmentController(secondBuy: true);
    await tester.pumpWidget(MasterBeanApp(locale: const Locale('zh'), controller: controller));
    await tester.tap(find.text('投资'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('sell_investment')));
    await tester.pumpAndSettle();

    await visible(tester, find.byKey(const Key('investment_units')));
    await tester.enterText(find.byKey(const Key('investment_units')), '150');
    await visible(tester, find.byKey(const Key('investment_price')));
    await tester.enterText(find.byKey(const Key('investment_price')), '1680');
    await visible(tester, find.byKey(const Key('investment_fee')));
    await tester.enterText(find.byKey(const Key('investment_fee')), '5');
    await tester.fling(find.byType(ListView).last, const Offset(0, -700), 2000);
    await tester.pumpAndSettle();
    expect(find.textContaining('2026-01-05'), findsWidgets);
    expect(find.textContaining('2026-02-10'), findsWidgets);
    expect(find.textContaining('预计到账 251,995.00 CNY'), findsOneWidget);
    expect(find.textContaining('净盈亏 +21,995.00 CNY'), findsOneWidget);

    await tester.tap(find.byKey(const Key('investment_editor_submit')));
    await tester.pumpAndSettle();

    final sale = controller.doc.transactions.last;
    expect(checkBalance(sale.txn).balanced, isTrue);
    final salePostings = sale.txn.postings
        .where((p) => p.cost != null)
        .toList();
    expect(salePostings, hasLength(2));
    expect(salePostings[0].cost!.date, '2026-01-05');
    expect(salePostings[1].cost!.date, '2026-02-10');
    final report = controller.investmentReport;
    expect(report.holdings.single.units.toPlainString(), '50');
    expect(report.holdings.single.costBasis.toPlainString(), '80000');
    expect(report.realizedGain['CNY']!.toPlainString(), '22000');
    expect(report.fees['CNY']!.toPlainString(), '15');
  });

  testWidgets('混合成本币种持仓按所选币种卖出', (tester) async {
    const account = 'Assets:Investments:IB:AAPL';
    const cash = 'Assets:Investments:IB:Cash';
    final controller = LedgerController();
    controller.addBroker(date: '2026-01-01', code: 'IB', name: '盈透证券');
    controller.addSecurity(
      date: '2026-01-01',
      brokerAccount: 'Assets:Investments:IB',
      commodity: 'AAPL',
      name: '苹果',
      code: 'AAPL',
      market: 'US',
      type: 'stock',
      quoteCurrency: 'USD',
    );
    for (final (date, price, currency) in [
      ('2026-01-01', '100', 'USD'),
      ('2026-01-02', '700', 'CNY'),
    ]) {
      controller.addTransaction(
        buildBuy(
          date: date,
          securityAccount: account,
          cashAccount: cash,
          feeAccount: feeAccount,
          commodity: 'AAPL',
          units: d('1'),
          price: d(price),
          currency: currency,
        ),
      );
    }
    final initial = controller.investmentReport.holdings.singleWhere(
      (holding) => holding.costCurrency == 'USD',
    );
    InvestmentEditorResult? result;
    await tester.binding.setSurfaceSize(const Size(1200, 1600));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: FilledButton(
              onPressed: () async {
                result = await showInvestmentEditor(
                  context,
                  controller: controller,
                  action: InvestmentEditorAction.sell,
                  initialHolding: initial,
                );
              },
              child: const Text('打开卖出'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('打开卖出'));
    await tester.pumpAndSettle();

    final holdingMenu = tester.widget<DropdownMenu<String>>(
      find.byKey(const Key('investment_holding')),
    );
    expect(holdingMenu.initialSelection, '$account\u0000USD');

    await visible(tester, find.byKey(const Key('investment_units')));
    await tester.enterText(find.byKey(const Key('investment_units')), '1');
    await visible(tester, find.byKey(const Key('investment_price')));
    await tester.enterText(find.byKey(const Key('investment_price')), '110');
    await visible(tester, find.byKey(const Key('investment_fee')));
    await tester.enterText(find.byKey(const Key('investment_fee')), '0');
    await tester.fling(find.byType(ListView).last, const Offset(0, -700), 2000);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('investment_editor_submit')));
    await tester.pumpAndSettle();

    expect(result, isNotNull);
    final salePostings = result!.transaction.postings
        .where((posting) => posting.cost != null)
        .toList();
    expect(salePostings, hasLength(1));
    expect(salePostings.single.cost!.currency, 'USD');
    expect(salePostings.single.cost!.number.toPlainString(), '100');
    expect(result!.transaction.postings[1].amount.toString(), '110.00 USD');
  });

  testWidgets('成本与报价币种不同的持仓显示未折算，不显示跨币种浮盈', (tester) async {
    const account = 'Assets:Investments:IB:AAPL';
    const cash = 'Assets:Investments:IB:Cash';
    final controller = LedgerController();
    controller.addBroker(date: '2026-01-01', code: 'IB', name: '盈透证券');
    controller.addSecurity(
      date: '2026-01-01',
      brokerAccount: 'Assets:Investments:IB',
      commodity: 'AAPL',
      name: '苹果',
      code: 'AAPL',
      market: 'US',
      type: 'stock',
      quoteCurrency: 'USD',
    );
    controller.addTransaction(
      buildBuy(
        date: '2026-01-02',
        securityAccount: account,
        cashAccount: cash,
        feeAccount: feeAccount,
        commodity: 'AAPL',
        units: d('1'),
        price: d('100'),
        currency: 'CNY',
      ),
    );
    controller.updatePrice(
      date: '2026-01-03',
      commodity: 'AAPL',
      amount: Amount(d('120'), 'USD'),
    );

    final report = controller.investmentReport;
    expect(report.holdings.single.costCurrency, 'CNY');
    expect(report.holdings.single.marketCurrency, 'USD');
    expect(report.unconvertedHoldings, hasLength(1));
    expect(report.totalUnrealizedGain, isEmpty);

    await tester.binding.setSurfaceSize(const Size(1200, 1600));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(MasterBeanApp(locale: const Locale('zh'), controller: controller));
    await tester.tap(find.text('投资'));
    await tester.pumpAndSettle();

    // 列表行不显示 120 USD - 100 CNY 的伪盈亏，也不伪装成 +0.00 CNY。
    expect(find.text('+20.00 CNY'), findsNothing);
    expect(find.text('+0.00 CNY'), findsNothing);
    expect(find.text('成本 CNY / 报价 USD，未折算'), findsOneWidget);
    expect(find.text('未折算 1 只持仓'), findsOneWidget);
    expect(find.text('成本币种与报价币种不同，未折算浮动盈亏'), findsOneWidget);

    await tester.tap(find.text('报表'));
    await tester.pumpAndSettle();
    final reportNote = find.byKey(
      const Key('report_unrealized_gain_unconverted'),
    );
    await visible(tester, reportNote);
    expect(reportNote, findsOneWidget);
    expect(find.text('未折算 1 只持仓'), findsOneWidget);

    await tester.tap(find.byIcon(Icons.candlestick_chart_outlined).first);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('holding_$account')));
    await tester.pumpAndSettle();

    expect(find.text('成本 CNY 与报价 USD 币种不同，未折算'), findsOneWidget);
    expect(find.text('+20.00 CNY'), findsNothing);
    expect(find.text('+0.00 CNY'), findsNothing);
  });

  testWidgets('现金分红：自动创建分红账户，现金与分红收入同步增加', (tester) async {
    final controller = investmentController();
    // 模拟功能上线前的旧账本：没有分红账户，首次入账时应自动补建。
    controller.doc.entries.removeWhere(
      (entry) => entry is OpenEntry && entry.account == dividendAccount,
    );
    expect(
      controller.doc.openDirectives.map((a) => a.account),
      isNot(contains(dividendAccount)),
    );
    await tester.pumpWidget(MasterBeanApp(locale: const Locale('zh'), controller: controller));
    await tester.tap(find.text('投资'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('dividend_investment')));
    await tester.pumpAndSettle();

    await visible(tester, find.byKey(const Key('dividend_amount')));
    await tester.enterText(find.byKey(const Key('dividend_amount')), '500');
    await tester.fling(find.byType(ListView).last, const Offset(0, -500), 1500);
    await tester.pumpAndSettle();
    expect(find.textContaining('预计到账 500.00 CNY'), findsOneWidget);

    await tester.tap(find.byKey(const Key('dividend_editor_submit')));
    await tester.pumpAndSettle();

    expect(
      controller.doc.openDirectives.map((a) => a.account),
      containsAll([dividendAccount, dividendSecurityAccount]),
    );
    final dividend = controller.doc.transactions.last;
    expect(dividend.txn.narration, '现金分红 贵州茅台');
    expect(dividend.txn.postings, hasLength(2));
    expect(dividend.txn.postings[0].account, cashAccount);
    expect(dividend.txn.postings[0].amount.toString(), '500.00 CNY');
    expect(dividend.txn.postings[1].account, dividendSecurityAccount);
    expect(dividend.txn.postings[1].amount.toString(), '-500.00 CNY');
    expect(checkBalance(dividend.txn).balanced, isTrue);
    expect(
      controller.investmentReport.dividends['CNY']!.toPlainString(),
      '500',
    );
    expect(
      controller.investmentReport
          .dividendsForCommodity(commodity)['CNY']!
          .toPlainString(),
      '500',
    );
    expect(
      controller.investmentReport.holdings.single.units.toPlainString(),
      '100',
    );
    expect(
      LedgerReport.build(controller.doc)
          .totalUnder('Assets')['CNY']!
          .toPlainString(),
      '-149505',
    );
  });

  testWidgets('红利再投：新增成本批次并确认分红收入，不经过现金账户', (tester) async {
    final controller = investmentController();
    await tester.pumpWidget(MasterBeanApp(locale: const Locale('zh'), controller: controller));
    await tester.tap(find.text('投资'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('dividend_investment')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('红利再投'));
    await tester.pumpAndSettle();

    await visible(tester, find.byKey(const Key('dividend_units')));
    await tester.enterText(find.byKey(const Key('dividend_units')), '10');
    await visible(tester, find.byKey(const Key('dividend_price')));
    await tester.enterText(find.byKey(const Key('dividend_price')), '1400');
    await tester.fling(find.byType(ListView).last, const Offset(0, -500), 1500);
    await tester.pumpAndSettle();
    expect(
      find.textContaining('新增 10 SH-600519 · 再投 14,000.00 CNY'),
      findsOneWidget,
    );

    await tester.tap(find.byKey(const Key('dividend_editor_submit')));
    await tester.pumpAndSettle();

    final dividend = controller.doc.transactions.last;
    expect(dividend.txn.narration, '红利再投 贵州茅台');
    expect(dividend.txn.postings, hasLength(2));
    expect(dividend.txn.postings[0].account, securityAccount);
    expect(dividend.txn.postings[0].cost!.date, LedgerController.today());
    expect(dividend.txn.postings[1].account, dividendSecurityAccount);
    expect(checkBalance(dividend.txn).balanced, isTrue);
    final report = controller.investmentReport;
    expect(report.dividends['CNY']!.toPlainString(), '14000');
    expect(
      report.dividendsForCommodity(commodity)['CNY']!.toPlainString(),
      '14000',
    );
    expect(report.holdings.single.units.toPlainString(), '110');
    expect(report.holdings.single.costBasis.toPlainString(), '164000');
    expect(
      LedgerReport.build(controller.doc)
          .totalUnder('Assets')['CNY']!
          .toPlainString(),
      '-150005',
    );

    await tester.tap(find.text('交易'));
    await tester.pumpAndSettle();
    expect(find.text('红利再投 贵州茅台'), findsOneWidget);
    expect(find.text('+14,000.00 CNY'), findsOneWidget);
  });

  testWidgets('证券详情显示累计分红并把除息回落抵消到累计收益', (tester) async {
    final controller = investmentController();
    controller.doc.appendPrice(
      date: '2026-03-01',
      commodity: commodity,
      amount: Amount(d('1450'), 'CNY'),
    );
    controller.addTransaction(
      buildCashDividend(
        date: '2026-03-01',
        cashAccount: cashAccount,
        incomeAccount: dividendSecurityAccount,
        amount: d('5000'),
        currency: 'CNY',
        narration: '现金分红 贵州茅台',
      ),
      withInvestmentAccounts: true,
    );
    await tester.pumpWidget(MasterBeanApp(locale: const Locale('zh'), controller: controller));
    await tester.tap(find.text('投资'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('holding_$securityAccount')));
    await tester.pumpAndSettle();

    final report = controller.investmentReport;
    expect(
      report.dividendsForCommodity(commodity)['CNY']!.toPlainString(),
      '5000',
    );
    expect(
      report.unrealizedGainForCommodity(commodity)['CNY']!.toPlainString(),
      '-5000',
    );
    expect(
      report.totalReturnForCommodity(commodity)['CNY']!.toPlainString(),
      '0',
    );
    expect(find.text('累计分红'), findsOneWidget);
    expect(find.text('累计收益'), findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(const Key('detail_dividends')),
        matching: find.text('5,000.00 CNY'),
      ),
      findsOneWidget,
    );
    expect(find.byKey(const Key('detail_total_return')), findsOneWidget);
    expect(find.byKey(const Key('detail_total_return_note')), findsOneWidget);
  });

  testWidgets('同一股票跨平台分红在各自账户详情分别显示', (tester) async {
    final controller = investmentController();
    const secondBroker = 'Assets:Investments:ZSYH';
    const secondSecurity = '$secondBroker:$commodity';
    const secondCash = '$secondBroker:Cash';
    controller.addBroker(date: '2026-01-02', code: 'ZSYH', name: '招商证券');
    controller.addSecurity(
      date: '2026-01-02',
      brokerAccount: secondBroker,
      commodity: commodity,
      name: '贵州茅台',
      code: '600519',
      market: 'A',
      type: 'stock',
      quoteCurrency: 'CNY',
    );
    controller.addTransaction(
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
    controller.addTransaction(
      buildCashDividend(
        date: '2026-03-01',
        cashAccount: cashAccount,
        incomeAccount: dividendIncomeAccountFor(
          commodity,
          brokerAccount: 'Assets:Investments:HTZQ',
        ),
        amount: d('1000'),
        currency: 'CNY',
        narration: '现金分红 贵州茅台',
      ),
      withInvestmentAccounts: true,
    );
    controller.addTransaction(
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
      withInvestmentAccounts: true,
    );
    await tester.pumpWidget(MasterBeanApp(locale: const Locale('zh'), controller: controller));
    await tester.tap(find.text('投资'));
    await tester.pumpAndSettle();
    await visible(tester, find.byKey(const Key('holding_$secondSecurity')));
    await tester.tap(find.byKey(const Key('holding_$secondSecurity')));
    await tester.pumpAndSettle();

    expect(
      controller.doc.openDirectives.map((a) => a.account),
      containsAll([
        'Income:Investments:Dividends:HTZQ:$commodity',
        'Income:Investments:Dividends:ZSYH:$commodity',
      ]),
    );
    final report = controller.investmentReport;
    final first = report.holdings.singleWhere(
      (h) => h.account == securityAccount,
    );
    final second = report.holdings.singleWhere(
      (h) => h.account == secondSecurity,
    );
    expect(report.dividendsForHolding(first)['CNY']!.toPlainString(), '1000');
    expect(report.dividendsForHolding(second)['CNY']!.toPlainString(), '2500');
    expect(
      report.dividendsForCommodity(commodity)['CNY']!.toPlainString(),
      '3500',
    );
    expect(
      find.descendant(
        of: find.byKey(const Key('detail_dividends')),
        matching: find.text('2,500.00 CNY'),
      ),
      findsOneWidget,
    );
    expect(
      find.byKey(const Key('detail_security_aggregate_note')),
      findsOneWidget,
    );
  });

  testWidgets('批量更新净值并切换报表成本/市值口径', (tester) async {
    final controller = investmentController();
    await tester.binding.setSurfaceSize(const Size(1200, 1600));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(MasterBeanApp(locale: const Locale('zh'), controller: controller));
    await tester.tap(find.text('投资'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('investment_update_prices')));
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byKey(const Key('price_input_$commodity')),
      '1700',
    );
    await tester.tap(find.byKey(const Key('price_update_save')));
    await tester.pumpAndSettle();

    expect(controller.doc.prices.single.amount.number.toPlainString(), '1700');
    expect(
      controller.investmentReport.holdings.single.marketValue.toPlainString(),
      '170000',
    );
    expect(controller.investmentReport.holdings.single.hasMarketPrice, isTrue);

    await tester.tap(find.text('报表'));
    await tester.pumpAndSettle();
    // 现金 -150005 + 市值 170000 = 净资产 19995。
    expect(find.text('+19,995.00 CNY'), findsOneWidget);
    // 资产卡片的投资汇总行与投资明细均可追溯：平台现金 + 持仓估值。
    expect(find.text('Assets:Investments'), findsOneWidget);
    expect(find.text('19,995.00 CNY'), findsWidgets);
    expect(find.text('投资明细'), findsOneWidget);
    expect(find.textContaining('平台现金 -150,005.00 CNY'), findsOneWidget);
    expect(find.textContaining('持仓市值 170,000.00 CNY'), findsOneWidget);
    expect(find.text('投资合计'), findsOneWidget);
    await tester.tap(find.byKey(const Key('report_basis_cost')));
    await tester.pumpAndSettle();
    // 现金 -150005 + 成本 150000 = -5。
    expect(find.text('-5.00 CNY'), findsWidgets);
    expect(find.textContaining('持仓成本 150,000.00 CNY'), findsOneWidget);
    expect(controller.valuationBasis, ValuationBasis.cost);
  });

  testWidgets('平台主账户现金在账户、投资与报表中一致计入', (tester) async {
    final controller = LedgerController();
    controller.addBroker(date: '2026-01-01', code: 'HTZQ', name: '华泰证券');
    controller.ensureOpeningBalancesAccount(date: '2026-01-01');
    controller.addTransaction(
      Transaction(
        date: '2026-01-01',
        narration: '直接记在平台分组账户',
        postings: [
          Posting('Assets:Investments:HTZQ', Amount(d('100'), 'CNY')),
          Posting('Equity:Opening-Balances', Amount(d('-100'), 'CNY')),
        ],
      ),
    );
    await tester.binding.setSurfaceSize(const Size(1200, 1600));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(MasterBeanApp(locale: const Locale('zh'), controller: controller));

    await tester.tap(find.text('账户'));
    await tester.pumpAndSettle();
    expect(find.textContaining('1 个现金账户 · 0 只持仓'), findsOneWidget);
    expect(find.textContaining('现金 100.00 CNY'), findsOneWidget);

    await tester.tap(find.text('投资'));
    await tester.pumpAndSettle();
    expect(
      find.textContaining('1 个现金账户 · 现金 100.00 CNY · 0 只持仓'),
      findsOneWidget,
    );
    expect(find.text('100.00 CNY'), findsOneWidget);

    await tester.tap(find.text('报表'));
    await tester.pumpAndSettle();
    expect(find.textContaining('平台现金 100.00 CNY'), findsOneWidget);
    final investmentTotalRow = find
        .ancestor(of: find.text('投资合计'), matching: find.byType(Row))
        .first;
    expect(
      find.descendant(
        of: investmentTotalRow,
        matching: find.text('100.00 CNY'),
      ),
      findsOneWidget,
    );
    expect(find.text('+100.00 CNY'), findsOneWidget);
    expect(find.text('200.00 CNY'), findsNothing);
    expect(find.text('+200.00 CNY'), findsNothing);
  });

  testWidgets('投资收益不进收支表；账户页显示券商汇总', (tester) async {
    final controller = investmentController(secondBuy: true);
    controller.addTransaction(
      buildSell(
        controller.doc,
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
        narration: '卖出 贵州茅台',
      ),
    );
    await tester.pumpWidget(MasterBeanApp(locale: const Locale('zh'), controller: controller));

    await tester.tap(find.text('报表'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('收支'));
    await tester.pumpAndSettle();
    expect(find.text(gainAccount), findsNothing);
    expect(find.text(feeAccount), findsOneWidget);
    expect(find.text('-15.00 CNY'), findsOneWidget);

    await tester.tap(find.text('账户'));
    await tester.pumpAndSettle();
    expect(find.text('华泰证券（Assets:Investments:HTZQ）'), findsOneWidget);
    expect(find.textContaining('1 只持仓'), findsOneWidget);
    // 证券账户不直接铺在账户列表。
    expect(find.text(securityAccount), findsNothing);
  });

  testWidgets('手工投资利息进入投资报表，且不进入收支表', (tester) async {
    final controller = LedgerController(
      document: LedgerDocument.parse(
        '2026-01-01 open Assets:Cash CNY\n'
        '2026-01-01 open Income:Investments:Interest CNY\n'
        '2026-01-02 * "投资利息"\n'
        '  Income:Investments:Interest  -20 CNY\n'
        '  Assets:Cash                  20 CNY\n',
      ),
    );
    await tester.pumpWidget(MasterBeanApp(locale: const Locale('zh'), controller: controller));

    await tester.tap(find.text('投资'));
    await tester.pumpAndSettle();
    expect(find.text('其他投资收入'), findsOneWidget);
    expect(find.text('20.00 CNY'), findsWidgets);

    await tester.tap(find.text('报表'));
    await tester.pumpAndSettle();
    expect(find.text('其他投资收入'), findsOneWidget);
    expect(find.text('20.00 CNY'), findsWidgets);

    await tester.tap(find.text('收支'));
    await tester.pumpAndSettle();
    expect(find.text('Income:Investments:Interest'), findsNothing);
  });

  testWidgets('投资详情交易记录提供修改入口', (tester) async {
    final controller = investmentController();
    await tester.pumpWidget(MasterBeanApp(locale: const Locale('zh'), controller: controller));

    await tester.tap(find.text('投资'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('holding_$securityAccount')));
    await tester.pumpAndSettle();

    await visible(tester, find.byKey(const Key('detail_edit_transaction_0')));
    await tester.tap(find.byKey(const Key('detail_edit_transaction_0')));
    await tester.pumpAndSettle();

    expect(find.text('编辑交易'), findsOneWidget);
    await visible(tester, find.byKey(const Key('editor_narration')));
    await tester.enterText(
      find.byKey(const Key('editor_narration')),
      '买入 贵州茅台（已修改）',
    );
    await visible(tester, find.byKey(const Key('editor_submit')));
    await tester.tap(find.byKey(const Key('editor_submit')));
    await tester.pumpAndSettle();

    final saved = controller.doc.transactions.single;
    expect(saved.txn.narration, '买入 贵州茅台（已修改）');
    expect(saved.txn.postings[1].cost!.number.toPlainString(), '1500');
    expect(find.text('买入 贵州茅台（已修改）'), findsOneWidget);
  });

  testWidgets('投资详情交易记录按交易日期倒序，而非录入顺序', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1200, 1600));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final controller = investmentController();
    controller.addTransaction(
      buildBuy(
        date: '2026-01-03',
        securityAccount: securityAccount,
        cashAccount: cashAccount,
        feeAccount: feeAccount,
        commodity: commodity,
        units: d('10'),
        price: d('1500'),
        currency: 'CNY',
        narration: '较早补记买入',
      ),
    );
    await tester.pumpWidget(MasterBeanApp(locale: const Locale('zh'), controller: controller));

    await tester.tap(find.text('投资'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('holding_$securityAccount')));
    await tester.pumpAndSettle();

    final later = find.text('买入 贵州茅台');
    final earlier = find.text('较早补记买入');
    expect(later, findsOneWidget);
    expect(earlier, findsOneWidget);
    expect(
      tester.getTopLeft(later).dy,
      lessThan(tester.getTopLeft(earlier).dy),
    );
  });

  testWidgets('编辑投资交易保留成本与买入日期', (tester) async {
    final today = LedgerController.today();
    final controller = investmentController();
    // 把 fixture 买入改到当月，使交易列表默认筛选可见。
    final doc = controller.doc;
    final old = doc.transactions.single;
    doc.replaceTransaction(
      old,
      buildBuy(
        date: today,
        securityAccount: securityAccount,
        cashAccount: cashAccount,
        feeAccount: feeAccount,
        commodity: commodity,
        units: d('100'),
        price: d('1500'),
        currency: 'CNY',
        fee: d('5'),
        narration: '买入 贵州茅台',
      ),
    );
    await tester.pumpWidget(MasterBeanApp(locale: const Locale('zh'), controller: controller));
    await tester.tap(find.text('买入 贵州茅台'));
    await tester.pumpAndSettle();

    final cost = tester.widget<TextField>(
      find.byKey(const Key('editor_cost_1')),
    );
    expect(cost.controller!.text, '1500');
    final costDate = tester.widget<TextField>(
      find.byKey(const Key('editor_cost_date_1')),
    );
    expect(costDate.controller!.text, today);

    await visible(tester, find.byKey(const Key('editor_submit')));
    await tester.tap(find.byKey(const Key('editor_submit')));
    await tester.pumpAndSettle();
    final saved = controller.doc.transactions.single;
    expect(saved.txn.postings[1].cost!.number.toPlainString(), '1500');
    expect(saved.txn.postings[1].cost!.date, today);
    expect(checkBalance(saved.txn).balanced, isTrue);
  });

  testWidgets('紧凑屏投资页与买入表单无溢出', (tester) async {
    final controller = investmentController();
    await tester.binding.setSurfaceSize(const Size(360, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(MasterBeanApp(locale: const Locale('zh'), controller: controller));
    await tester.tap(find.text('投资'));
    await tester.pumpAndSettle();
    expect(find.byType(NavigationBar), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.tap(find.byKey(const Key('buy_investment')));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await visible(tester, find.byKey(const Key('investment_price')));
    await tester.enterText(find.byKey(const Key('investment_price')), '1600');
    expect(tester.takeException(), isNull);
  });

  testWidgets('紧凑屏现金分红与红利再投表单无溢出', (tester) async {
    final controller = investmentController();
    await tester.binding.setSurfaceSize(const Size(360, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(MasterBeanApp(locale: const Locale('zh'), controller: controller));
    await tester.tap(find.text('投资'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('dividend_investment')));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    await tester.tap(find.text('红利再投'));
    await tester.pumpAndSettle();
    await visible(tester, find.byKey(const Key('dividend_price')));
    await tester.enterText(find.byKey(const Key('dividend_price')), '1400');
    expect(tester.takeException(), isNull);
  });

  testWidgets('交易列表投资主金额取现金腿，并显示证券与盈亏', (tester) async {
    final controller = investmentController(secondBuy: true);
    controller.addTransaction(
      buildSell(
        controller.doc,
        date: LedgerController.today(),
        securityAccount: securityAccount,
        commodity: commodity,
        cashAccount: cashAccount,
        feeAccount: feeAccount,
        gainAccount: gainAccount,
        units: d('150'),
        price: d('1680'),
        currency: 'CNY',
        fee: d('5'),
        narration: '卖出 贵州茅台',
      ),
    );
    await tester.pumpWidget(MasterBeanApp(locale: const Locale('zh'), controller: controller));

    expect(find.text('卖出 贵州茅台'), findsOneWidget);
    expect(find.textContaining('盈亏 +22,000.00 CNY'), findsOneWidget);
    expect(find.text('251,995.00 CNY'), findsOneWidget);
    // 手续费 5.00 不应被当作该投资交易的主金额。
    expect(find.text('5.00 CNY'), findsNothing);
  });

  testWidgets('宽屏投资汇总金额右对齐且数字统一保留两位小数', (tester) async {
    final controller = investmentController();
    await tester.binding.setSurfaceSize(const Size(1200, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(MasterBeanApp(locale: const Locale('zh'), controller: controller));
    await tester.tap(find.text('投资'));
    await tester.pumpAndSettle();

    final primaryRight = tester
        .getRect(find.byKey(const Key('investment_summary_primary')))
        .right;
    for (final label in [
      '总成本',
      '总市值',
      '浮动盈亏',
      '累计收益',
      '已实现盈亏',
      '分红收入',
      '投资费用',
    ]) {
      final amountRight = tester
          .getRect(find.byKey(Key('investment_summary_amount_$label')))
          .right;
      expect(amountRight, moreOrLessEquals(primaryRight, epsilon: 0.01));
    }
    expect(
      find.text('SH-600519 · 100.00 股\n成本 1,500.00 · 现价 未更新'),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('桌面端投资操作按钮使用清晰的常规尺寸与文字', (tester) async {
    final controller = investmentController();
    await tester.binding.setSurfaceSize(const Size(1200, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(MasterBeanApp(locale: const Locale('zh'), controller: controller));
    await tester.tap(find.text('投资'));
    await tester.pumpAndSettle();

    for (final entry in [
      (const Key('sell_investment'), '卖出'),
      (const Key('dividend_investment'), '分红'),
      (const Key('buy_investment'), '买入'),
    ]) {
      final button = find.byKey(entry.$1);
      expect(
        find.descendant(of: button, matching: find.text(entry.$2)),
        findsOneWidget,
      );
      expect(tester.getRect(button).height, greaterThan(48));
    }
  });

  testWidgets('桌面端买入与分红页底部按钮和表单内容左右对齐', (tester) async {
    final controller = investmentController();
    await tester.binding.setSurfaceSize(const Size(1200, 1000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(MasterBeanApp(locale: const Locale('zh'), controller: controller));
    await tester.tap(find.text('投资'));
    await tester.pumpAndSettle();

    Future<void> expectAligned(String bodyKey, String actionsKey) async {
      final body = tester.getRect(find.byKey(Key(bodyKey)));
      final actions = tester.getRect(find.byKey(Key(actionsKey)));
      expect(body.height, greaterThan(0));
      expect(actions.left, moreOrLessEquals(body.left + 16, epsilon: 0.01));
      expect(actions.right, moreOrLessEquals(body.right - 16, epsilon: 0.01));
    }

    await tester.tap(find.byKey(const Key('buy_investment')));
    await tester.pumpAndSettle();
    await expectAligned('investment_editor_body', 'investment_editor_actions');
    await tester.tap(find.byKey(const Key('investment_editor_cancel')));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('dividend_investment')));
    await tester.pumpAndSettle();
    await expectAligned('dividend_editor_body', 'dividend_editor_actions');
    expect(tester.takeException(), isNull);
  });

  testWidgets('竖屏手机新增券商：名称与代码字段纵向堆叠，提示不被截断', (tester) async {
    final controller = LedgerController();
    await tester.binding.setSurfaceSize(const Size(360, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(MasterBeanApp(locale: const Locale('zh'), controller: controller));

    await tester.tap(find.text('投资'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('buy_investment')));
    await tester.pumpAndSettle();

    final nameField = find.byKey(const Key('investment_new_broker_name'));
    final codeField = find.byKey(const Key('investment_new_broker_code'));
    await visible(tester, codeField);

    final nameRect = tester.getRect(nameField);
    final codeRect = tester.getRect(codeField);
    // 窄屏下改为上下两行，代码框占满整行宽度，够放下「代码，如 HTZQ」。
    expect(codeRect.top, greaterThanOrEqualTo(nameRect.bottom));
    expect(codeRect.width, greaterThan(180));
    expect(find.text('代码，如 HTZQ'), findsOneWidget);
    await tester.enterText(codeField, 'HTZQ');
    expect(tester.takeException(), isNull);
  });
}
