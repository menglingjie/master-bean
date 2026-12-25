import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:master_bean/ledger_controller.dart';
import 'package:master_bean/main.dart';
import 'package:master_bean_core/master_bean_core.dart';

Decimal d(String value) => Decimal.parse(value);

String isoDate(DateTime date) =>
    '${date.year.toString().padLeft(4, '0')}-'
    '${date.month.toString().padLeft(2, '0')}-'
    '${date.day.toString().padLeft(2, '0')}';

void main() {
  const compact = Size(360, 800);

  /// 英文紧凑屏专项：每次 pump 后主动取出 Flutter 异常，
  /// 让 RenderFlex overflow 等布局错误立即带上步骤定位信息。
  Future<void> settle(WidgetTester tester, String step) async {
    await tester.pumpAndSettle();
    final error = tester.takeException();
    expect(error, isNull, reason: 'Flutter exception after: $step');
  }

  Future<void> pumpEnglishApp(
    WidgetTester tester,
    LedgerController controller, {
    Size size = compact,
    Future<LlmEntryDraft> Function(String input)? llmParser,
  }) async {
    await tester.binding.setSurfaceSize(size);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MasterBeanApp(
        locale: const Locale('en'),
        controller: controller,
        llmParser: llmParser,
      ),
    );
    await settle(tester, 'pump MasterBeanApp(locale: en) at ${size.width}px');
  }

  /// 隔离配置文件，避免读到本机真实设置或写入用户目录。
  Directory isolateConfigs() {
    final tmp = Directory.systemTemp.createTempSync('en_compact_layout_');
    final oldConfig = AppConfig.configPathOverride;
    final oldLogDir = LogConfig.directoryOverride;
    AppConfig.configPathOverride = '${tmp.path}/config.json';
    LogConfig.directoryOverride = '${tmp.path}/logs';
    AppLogger.instance.configure(enabled: false);
    addTearDown(() {
      AppConfig.configPathOverride = oldConfig;
      LogConfig.directoryOverride = oldLogDir;
      AppLogger.instance.configure(enabled: false);
      if (tmp.existsSync()) tmp.deleteSync(recursive: true);
    });
    return tmp;
  }

  Future<void> visible(WidgetTester tester, Finder finder, String step) async {
    await tester.ensureVisible(finder);
    await settle(tester, 'ensureVisible $step');
  }

  /// 懒加载 ListView 中尚未构建的目标先滚动到可见。
  Future<void> scrollTo(
    WidgetTester tester,
    Finder finder,
    String step, {
    Finder? within,
  }) async {
    if (finder.evaluate().isEmpty) {
      final scope = within ?? find.byType(ListView).last;
      final scrollable = find
          .descendant(
            of: scope,
            matching: find.byWidgetPredicate(
              (widget) =>
                  widget is Scrollable &&
                  widget.axisDirection == AxisDirection.down,
            ),
          )
          .first;
      await tester.scrollUntilVisible(
        finder,
        200,
        scrollable: scrollable,
        maxScrolls: 40,
      );
      await settle(tester, 'scrollTo $step');
    }
    await visible(tester, finder, step);
  }

  Future<void> openTxnPanel(
    WidgetTester tester,
    String key,
    String step,
  ) async {
    await tester.tap(find.byKey(Key(key)));
    await settle(tester, step);
  }

  /// 长英文别名 + 大金额 + 同日多笔/单笔（覆盖英文单复数）。
  LedgerController longTransactionsController() {
    final now = DateTime.now();
    final day1 = isoDate(DateTime(now.year, now.month, 1));
    final day2 = isoDate(DateTime(now.year, now.month, 2));
    return LedgerController(
      document: LedgerDocument.parse(
        '2026-01-01 open Assets:Bank CNY\n'
        '  name: "Everyday High-Yield Checking Account With A Remarkably Long Alias"\n'
        '2026-01-01 open Expenses:Food\n'
        '  name: "Dining Out and Neighborhood Restaurants With Friends"\n'
        '2026-01-01 open Income:Salary\n'
        '  name: "Monthly Salary and Annual Performance Bonus"\n'
        '2026-01-01 open Equity:Opening-Balances\n'
        '  name: "Opening Balance Equity"\n'
        '$day1 * "Long business lunch with international clients and partners"\n'
        '  Expenses:Food  12345.67 CNY\n'
        '  Assets:Bank  -12345.67 CNY\n'
        '$day2 * "Monthly salary deposit from employer"\n'
        '  Income:Salary  -987654.32 CNY\n'
        '  Assets:Bank  987654.32 CNY\n'
        '$day2 * "Annual performance bonus payout"\n'
        '  Income:Salary  -250000.00 CNY\n'
        '  Assets:Bank  250000.00 CNY\n',
      ),
    );
  }

  LedgerController investmentController({
    bool currencyMismatch = false,
    bool closeBroker = false,
  }) {
    final controller = LedgerController();
    final broker = controller.addBroker(
      date: '2026-01-01',
      code: 'HTZQ',
      name: 'Huatai Securities International Wealth Management',
      languageCode: 'en',
    );
    controller.addBrokerCash(
      date: '2026-01-01',
      brokerAccount: broker,
      currency: 'USD',
      name: 'Huatai US Dollar Cash Settlement Account With Long Alias',
      languageCode: 'en',
    );
    controller.addSecurity(
      date: '2026-01-01',
      brokerAccount: broker,
      commodity: 'SH-600519',
      name: 'Kweichow Moutai Distillery Long Security Name',
      code: '600519',
      market: 'A',
      type: 'stock',
      quoteCurrency: 'CNY',
      languageCode: 'en',
    );
    final currency = currencyMismatch ? 'USD' : 'CNY';
    final cashAccount = currencyMismatch ? '$broker:Cash-USD' : '$broker:Cash';
    controller.addTransaction(
      buildBuy(
        date: '2026-01-05',
        securityAccount: '$broker:SH-600519',
        cashAccount: cashAccount,
        feeAccount: 'Expenses:Investments:Fees',
        commodity: 'SH-600519',
        units: d('100'),
        price: d('1500'),
        currency: currency,
        fee: d('5'),
        narration: 'Buy Moutai',
      ),
    );
    controller.updatePrice(
      date: '2026-02-01',
      commodity: 'SH-600519',
      amount: Amount(d('1700'), 'CNY'),
    );
    if (closeBroker) {
      final entry = controller.accountByPath(broker)!;
      controller.closeAccount(entry);
    }
    return controller;
  }

  group('English compact layout (360x800)', () {
    testWidgets('底部导航、文件菜单与空状态无溢出', (tester) async {
      isolateConfigs();
      final controller = LedgerController();
      await pumpEnglishApp(tester, controller);

      expect(find.byType(NavigationBar), findsOneWidget);
      expect(find.byType(NavigationRail), findsNothing);
      for (final label in [
        'Transactions',
        'Accounts',
        'Investments',
        'Reports',
      ]) {
        expect(find.text(label), findsWidgets, reason: label);
      }
      expect(
        find.text(
          'No transactions yet. Tap "Add transaction" at the bottom right to start.',
        ),
        findsOneWidget,
      );
      expect(find.text('Add transaction'), findsWidgets);

      // 文件菜单：长英文菜单项需完整可见。
      await tester.tap(find.byKey(const Key('ledger_menu')));
      await settle(tester, 'open ledger menu');
      for (final label in ['New ledger', 'Open ledger', 'Save', 'Save as']) {
        expect(find.text(label), findsOneWidget, reason: label);
      }
      await tester.tapAt(const Offset(8, 8));
      await settle(tester, 'close ledger menu');

      // 底部导航依次切换主要页面，检查 AppBar/标签/按钮布局。
      await tester.tap(find.text('Accounts'));
      await settle(tester, 'Accounts tab');
      expect(find.text('Add account'), findsWidgets);
      expect(
        find.text('No open accounts in the ledger. Tap "Add account" below.'),
        findsOneWidget,
      );

      await tester.tap(find.text('Investments'));
      await settle(tester, 'Investments tab');
      expect(find.text('Portfolio'), findsOneWidget);
      expect(find.text('Total cost'), findsOneWidget);
      expect(find.text('Cumulative return'), findsOneWidget);

      await tester.tap(find.text('Reports'));
      await settle(tester, 'Reports tab');
      for (final label in ['Balance sheet', 'Cash flow', 'Trial balance']) {
        expect(find.text(label), findsOneWidget, reason: label);
      }
    });

    testWidgets('交易列表、概览、搜索、账户与月份筛选在长英文文案下无溢出', (tester) async {
      isolateConfigs();
      final controller = longTransactionsController();
      await pumpEnglishApp(tester, controller);

      // 列表：长摘要/长别名、单复数计数
      expect(find.textContaining('Long business lunch'), findsOneWidget);
      expect(find.text('1 transaction'), findsOneWidget);
      expect(find.text('2 transactions'), findsOneWidget);
      expect(
        find.textContaining('Dining Out and Neighborhood Restaurants'),
        findsOneWidget,
      );

      // 概览卡：支出/收入/结余
      await openTxnPanel(tester, 'txn_toggle_overview', 'open overview');
      expect(find.text('Expenses'), findsWidgets);
      expect(find.text('Income'), findsWidgets);
      expect(find.text('Net'), findsWidgets);
      expect(find.textContaining('Cash flow overview'), findsOneWidget);

      // 搜索面板：输入不存在的长关键词 → 英文筛选空态
      await openTxnPanel(tester, 'txn_toggle_search', 'open search');
      await tester.enterText(
        find.byKey(const Key('txn_search')),
        'no-such-transaction-keyword',
      );
      await settle(tester, 'search no result');
      expect(find.text('No transactions match the filters'), findsOneWidget);
      expect(find.byKey(const Key('txn_search_clear')), findsOneWidget);
      await tester.tap(find.byKey(const Key('txn_search_clear')));
      await settle(tester, 'clear search');
      expect(find.textContaining('Long business lunch'), findsOneWidget);

      // 账户筛选：打开账户选择对话框并选中长别名账户
      await openTxnPanel(tester, 'txn_toggle_account', 'open account filter');
      await tester.tap(find.byKey(const Key('txn_account_filter')));
      await settle(tester, 'open account filter picker');
      expect(find.text('Filter by account'), findsWidgets);
      expect(find.byKey(const Key('account_picker_search')), findsOneWidget);
      await scrollTo(
        tester,
        find.byKey(const Key('txn_account_Expenses:Food')),
        'food account option',
        within: find.byType(Dialog),
      );
      await tester.tap(find.byKey(const Key('txn_account_Expenses:Food')));
      await settle(tester, 'select food account filter');
      expect(find.textContaining('Long business lunch'), findsOneWidget);
      expect(find.textContaining('Monthly salary deposit'), findsNothing);

      // 清除账户筛选
      await tester.tap(find.byKey(const Key('txn_account_filter')));
      await settle(tester, 'reopen account filter picker');
      await tester.tap(find.byKey(const Key('txn_account_all')));
      await settle(tester, 'select all accounts');

      // 时间筛选 chips
      await openTxnPanel(tester, 'txn_toggle_month', 'open month chips');
      expect(find.text('All months'), findsOneWidget);
      await tester.tap(find.byKey(const Key('txn_month_all')));
      await settle(tester, 'select all months');

      // 交易行溢出菜单（英文编辑/删除）
      await tester.tap(
        find.byKey(
          Key('txn_more_${isoDate(DateTime.now()).substring(0, 8)}01'),
        ),
      );
      await settle(tester, 'open transaction more menu');
      expect(find.text('Edit'), findsWidgets);
      expect(find.text('Delete'), findsWidgets);
      await tester.tapAt(const Offset(8, 8));
      await settle(tester, 'close transaction more menu');
    });

    testWidgets('交易编辑器长文案、校验错误、成本字段与增删分录无溢出', (tester) async {
      isolateConfigs();
      final controller = longTransactionsController();
      await pumpEnglishApp(tester, controller);

      await tester.tap(find.byKey(const Key('add_txn')));
      await settle(tester, 'open transaction editor');
      expect(find.text('Add transaction'), findsWidgets);
      expect(find.text('Amount'), findsWidgets);
      expect(find.text('Postings'), findsOneWidget);
      expect(find.text('Post'), findsOneWidget);

      // 过长摘要/收款方
      await visible(
        tester,
        find.byKey(const Key('editor_narration')),
        'narration field',
      );
      await tester.enterText(
        find.byKey(const Key('editor_narration')),
        'Dinner with friends and a very long narration that keeps going',
      );
      await visible(
        tester,
        find.byKey(const Key('editor_payee')),
        'payee field',
      );
      await tester.enterText(
        find.byKey(const Key('editor_payee')),
        'International Business Partners Association',
      );

      // 空分录校验错误（长英文提示）
      await visible(
        tester,
        find.byKey(const Key('editor_submit')),
        'submit button',
      );
      await tester.tap(find.byKey(const Key('editor_submit')));
      await settle(tester, 'submit empty postings');
      expect(
        find.text('Select at least two postings (accounts) before posting'),
        findsOneWidget,
      );

      // 第一行账户：长英文别名
      await visible(
        tester,
        find.byKey(const Key('editor_account_0')),
        'account 0',
      );
      await tester.tap(find.byKey(const Key('editor_account_0')));
      await settle(tester, 'open account picker 0');
      await tester.enterText(
        find.byKey(const Key('account_picker_search')),
        'Dining Out',
      );
      await settle(tester, 'search dining account');
      await tester.tap(
        find.byKey(const Key('account_picker_option_Expenses:Food')),
      );
      await settle(tester, 'select dining account');

      // 非法金额错误（英文）
      await visible(
        tester,
        find.byKey(const Key('editor_amount_0')),
        'amount 0',
      );
      await tester.enterText(find.byKey(const Key('editor_amount_0')), 'abc');
      await visible(
        tester,
        find.byKey(const Key('editor_account_1')),
        'account 1',
      );
      await tester.tap(find.byKey(const Key('editor_account_1')));
      await settle(tester, 'open account picker 1');
      await tester.enterText(
        find.byKey(const Key('account_picker_search')),
        'Everyday',
      );
      await settle(tester, 'search bank account');
      await tester.tap(
        find.byKey(const Key('account_picker_option_Assets:Bank')),
      );
      await settle(tester, 'select bank account');

      await visible(
        tester,
        find.byKey(const Key('editor_submit')),
        'submit invalid amount',
      );
      await tester.tap(find.byKey(const Key('editor_submit')));
      await settle(tester, 'submit invalid amount validation');
      expect(find.textContaining('Invalid amount format: abc'), findsOneWidget);

      // 高级成本/价格字段：英文长标签在紧凑屏下不溢出
      await visible(
        tester,
        find.byKey(const Key('editor_advanced')),
        'advanced toggle',
      );
      await tester.tap(find.byKey(const Key('editor_advanced')));
      await settle(tester, 'toggle advanced cost fields');
      await visible(
        tester,
        find.byKey(const Key('editor_cost_0')),
        'cost field',
      );
      expect(find.text('Cost per unit'), findsWidgets);
      expect(find.text('Cost currency'), findsWidgets);
      expect(find.text('Cost date (optional)'), findsWidgets);
      expect(find.text('Price per unit @'), findsWidgets);
      expect(find.text('Price currency'), findsWidgets);

      // 成本日期无成本价错误（先将金额改回合法值，避免先触发金额格式错误）
      await visible(
        tester,
        find.byKey(const Key('editor_amount_0')),
        'amount 0 legal',
      );
      await tester.enterText(find.byKey(const Key('editor_amount_0')), '35');
      await visible(
        tester,
        find.byKey(const Key('editor_cost_date_0')),
        'cost date 0',
      );
      await tester.enterText(
        find.byKey(const Key('editor_cost_date_0')),
        '2026-01-01',
      );
      await visible(
        tester,
        find.byKey(const Key('editor_submit')),
        'submit cost date',
      );
      await tester.tap(find.byKey(const Key('editor_submit')));
      await settle(tester, 'submit cost date without cost');
      expect(
        find.text('Enter a cost price before a cost date'),
        findsOneWidget,
      );

      // 添加/删除分录行
      await visible(tester, find.byKey(const Key('editor_add_row')), 'add row');
      await tester.tap(find.byKey(const Key('editor_add_row')));
      await settle(tester, 'add posting row');
      await visible(
        tester,
        find.byKey(const Key('editor_remove_2')),
        'remove third row',
      );
      await tester.tap(find.byKey(const Key('editor_remove_2')));
      await settle(tester, 'remove posting row');

      // 底部取消按钮可见可点
      expect(find.byKey(const Key('editor_cancel')), findsOneWidget);
      await tester.tap(find.byKey(const Key('editor_cancel')));
      await settle(tester, 'cancel transaction editor');
      expect(find.byKey(const Key('editor_submit')), findsNothing);
    });

    testWidgets('投资页、买卖编辑器、分红编辑器与详情页英文紧凑布局无溢出', (tester) async {
      isolateConfigs();
      final controller = investmentController(currencyMismatch: true);
      await pumpEnglishApp(tester, controller);

      await tester.tap(find.text('Investments'));
      await settle(tester, 'Investments tab');

      expect(find.text('Portfolio'), findsOneWidget);
      expect(find.text('Total cost'), findsWidgets);
      expect(find.text('Cumulative return'), findsOneWidget);
      expect(find.text('Unrealized P&L'), findsWidgets);
      expect(find.text('1 holdings not converted'), findsWidgets);
      expect(
        find.text(
          'Cost and quote currencies differ; unrealized P&L not converted',
        ),
        findsOneWidget,
      );
      await scrollTo(
        tester,
        find.textContaining('Kweichow Moutai'),
        'holding security name',
      );
      expect(find.textContaining('Kweichow Moutai'), findsWidgets);
      expect(
        find.textContaining('Huatai Securities International'),
        findsWidgets,
      );

      // 持仓溢出菜单
      await tester.tap(
        find.byKey(const Key('holding_more_Assets:Investments:HTZQ:SH-600519')),
      );
      await settle(tester, 'open holding more menu');
      for (final label in [
        'Buy',
        'Sell',
        'Adjust units/cost',
        'Cash dividend',
        'Dividend reinvestment',
        'Details',
      ]) {
        expect(find.text(label), findsWidgets, reason: label);
      }
      await tester.tapAt(const Offset(8, 8));
      await settle(tester, 'close holding more menu');

      // 买入编辑器全表单（包含新建平台/证券字段）
      await tester.tap(find.byKey(const Key('buy_investment')));
      await settle(tester, 'open buy editor');
      expect(find.text('Buy security'), findsWidgets);
      expect(find.text('Transaction info'), findsOneWidget);
      expect(find.text('Confirm buy'), findsOneWidget);
      await visible(
        tester,
        find.byKey(const Key('investment_broker')),
        'broker picker',
      );
      await tester.tap(find.byKey(const Key('investment_broker')));
      await settle(tester, 'open broker picker in buy editor');
      await tester.tap(find.text('+ New investment platform'));
      await settle(tester, 'select new investment platform');
      await visible(
        tester,
        find.byKey(const Key('investment_new_broker_name')),
        'new broker name',
      );
      expect(
        find.text('Platform name, e.g. Huatai Securities / Alipay'),
        findsWidgets,
      );
      expect(find.text('Code, e.g. HTZQ'), findsWidgets);
      expect(find.text('Market'), findsWidgets);
      expect(find.text('Type'), findsWidgets);
      expect(find.text('Security name, e.g. Kweichow Moutai'), findsWidgets);

      // 空表单提交校验错误
      await visible(
        tester,
        find.byKey(const Key('investment_editor_submit')),
        'buy submit',
      );
      await tester.tap(find.byKey(const Key('investment_editor_submit')));
      await settle(tester, 'submit empty buy form');
      await scrollTo(
        tester,
        find.byKey(const Key('investment_editor_error')),
        'investment editor error',
        within: find.byType(ListView).last,
      );

      // 按金额模式切换（SegmentedButton）
      await visible(
        tester,
        find.byKey(const Key('investment_buy_mode')),
        'buy mode',
      );
      await tester.tap(find.text('By amount'));
      await settle(tester, 'switch buy mode by amount');
      expect(find.byKey(const Key('investment_amount')), findsOneWidget);

      await tester.tap(find.byKey(const Key('investment_editor_cancel')));
      await settle(tester, 'cancel buy editor');

      // 卖出编辑器
      await tester.tap(find.byKey(const Key('sell_investment')));
      await settle(tester, 'open sell editor');
      expect(find.text('Sell security'), findsWidgets);
      expect(find.text('Select holding'), findsOneWidget);
      expect(find.textContaining('Available 100 SH-600519'), findsOneWidget);
      await visible(
        tester,
        find.byKey(const Key('investment_editor_submit')),
        'sell submit',
      );
      await tester.tap(find.byKey(const Key('investment_editor_submit')));
      await settle(tester, 'submit empty sell form');
      await scrollTo(
        tester,
        find.byKey(const Key('investment_editor_error')),
        'sell editor error',
        within: find.byType(ListView).last,
      );
      expect(
        find.text('Complete units and price for the sell'),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const Key('investment_editor_cancel')));
      await settle(tester, 'cancel sell editor');

      // 现金分红编辑器 + 切换红利再投
      await tester.tap(find.byKey(const Key('dividend_investment')));
      await settle(tester, 'open dividend editor');
      expect(find.text('Record dividend'), findsWidgets);
      expect(find.text('Dividend holding'), findsOneWidget);
      expect(find.text('Cash dividend'), findsWidgets);
      expect(find.text('Dividend reinvestment'), findsWidgets);
      await visible(
        tester,
        find.byKey(const Key('dividend_editor_submit')),
        'dividend submit',
      );
      await tester.tap(find.byKey(const Key('dividend_editor_submit')));
      await settle(tester, 'submit empty dividend');
      await scrollTo(
        tester,
        find.byKey(const Key('dividend_editor_error')),
        'dividend editor error',
        within: find.byKey(const Key('dividend_editor_body')),
      );
      expect(
        find.text('Enter a dividend amount greater than zero'),
        findsOneWidget,
      );
      // 回到顶部切换为红利再投
      await tester.drag(
        find.byKey(const Key('dividend_editor_body')),
        const Offset(0, 700),
      );
      await settle(tester, 'scroll dividend editor to top');
      await visible(
        tester,
        find.text('Dividend reinvestment'),
        'reinvest option',
      );
      await tester.tap(find.text('Dividend reinvestment'));
      await settle(tester, 'switch dividend to reinvest');
      expect(find.byKey(const Key('dividend_units')), findsOneWidget);
      expect(find.byKey(const Key('dividend_price')), findsOneWidget);
      await tester.tap(find.byKey(const Key('dividend_editor_submit')));
      await settle(tester, 'submit empty reinvest');
      await scrollTo(
        tester,
        find.byKey(const Key('dividend_editor_error')),
        'reinvest editor error',
        within: find.byKey(const Key('dividend_editor_body')),
      );
      expect(
        find.text('Enter reinvest units and price/NAV greater than zero'),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const Key('dividend_editor_cancel')));
      await settle(tester, 'cancel dividend editor');

      // 持仓详情页
      await tester.tap(
        find.byKey(const Key('holding_Assets:Investments:HTZQ:SH-600519')),
      );
      await settle(tester, 'open investment detail');
      expect(find.text('Cumulative dividends'), findsOneWidget);
      expect(find.text('Realized P&L'), findsOneWidget);
      expect(find.text('Cumulative return'), findsOneWidget);
      expect(
        find.textContaining('Total return = unrealized P&L'),
        findsOneWidget,
      );
      await scrollTo(
        tester,
        find.byKey(const Key('detail_cash_dividend')),
        'detail cash dividend button',
      );
      expect(find.byKey(const Key('detail_cash_dividend')), findsOneWidget);
      expect(find.byKey(const Key('detail_reinvest_dividend')), findsOneWidget);
      await scrollTo(
        tester,
        find.byKey(const Key('detail_adjust_position')),
        'detail adjust position',
      );

      // 从详情页打开持仓调整对话框
      await visible(
        tester,
        find.byKey(const Key('detail_adjust_position')),
        'detail adjust position',
      );
      await tester.tap(find.byKey(const Key('detail_adjust_position')));
      await settle(tester, 'open holding adjustment dialog');
      expect(find.text('Holding adjustment (reconcile)'), findsOneWidget);
      expect(find.byKey(const Key('investment_adjust_units')), findsOneWidget);
      await visible(
        tester,
        find.byKey(const Key('investment_adjust_submit')),
        'adjust submit',
      );
      await tester.tap(find.byKey(const Key('investment_adjust_submit')));
      await settle(tester, 'submit unchanged adjustment');
      await visible(
        tester,
        find.byKey(const Key('investment_adjust_cancel')),
        'adjust cancel',
      );
      await tester.tap(find.byKey(const Key('investment_adjust_cancel')));
      await settle(tester, 'cancel adjustment dialog');
      await tester.pageBack();
      await settle(tester, 'back from detail to investments');
    });

    testWidgets('账户页分组、长别名、溢出菜单、管理子账户与平台/证券对话框无溢出', (tester) async {
      isolateConfigs();
      final controller = investmentController();
      // 添加长别名普通账户和已关闭账户，覆盖分组/关闭态布局。
      controller.addTransaction(
        Transaction(
          date: '2026-01-06',
          narration: 'Opening balance for long alias account',
          postings: [
            Posting('Assets:Bank', Amount(Decimal.parse('1000'), 'CNY')),
            const Posting('Equity:Opening-Balances'),
          ],
        ),
      );
      // 使用 open 指令直接补充长别名账户
      final doc = controller.doc;
      final tmp = LedgerDocument.parse(
        '${doc.toText()}\n'
        '2026-01-01 open Assets:Bank CNY\n'
        '  name: "Primary Household Checking Account With A Very Long Bank Alias"\n'
        '2026-01-01 open Expenses:Food\n'
        '  name: "Dining Out and Neighborhood Restaurants With Friends"\n'
        '2026-01-01 open Expenses:Closed-Long-Alias\n'
        '  name: "Closed Expense Account With An Extremely Long Alias Name"\n'
        '2026-06-01 close Expenses:Closed-Long-Alias\n',
      );
      controller.openText(tmp.toText(), null);
      await pumpEnglishApp(tester, controller);

      await tester.tap(find.text('Accounts'));
      await settle(tester, 'Accounts tab');

      expect(find.text('Assets'), findsOneWidget);
      expect(find.textContaining('Primary Household Checking'), findsOneWidget);
      expect(
        find.textContaining(
          'Huatai Securities International Wealth Management',
        ),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('account_more_Assets:Investments:HTZQ')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('manage_broker_Assets:Investments:HTZQ')),
        findsNothing,
      );

      // 投资平台溢出菜单：长英文项
      await tester.tap(
        find.byKey(const Key('account_more_Assets:Investments:HTZQ')),
      );
      await settle(tester, 'open broker more menu');
      for (final label in [
        'Manage subaccounts',
        'Edit investment platform',
        'Close investment platform',
      ]) {
        expect(find.text(label), findsOneWidget, reason: label);
      }
      await tester.tap(
        find.byKey(const Key('manage_broker_Assets:Investments:HTZQ')),
      );
      await settle(tester, 'open manage subaccounts');

      expect(find.byKey(const Key('manage_broker_list')), findsOneWidget);
      expect(find.text('Manage subaccounts'), findsOneWidget);
      expect(find.text('New cash account'), findsOneWidget);
      expect(find.text('New security account'), findsOneWidget);
      expect(find.textContaining('Adjust units/cost'), findsOneWidget);
      expect(
        find.byKey(
          const Key('manage_broker_account_Assets:Investments:HTZQ:SH-600519'),
        ),
        findsOneWidget,
      );

      // 从子账户管理进入新增现金账户对话框
      await tester.tap(find.byKey(const Key('manage_broker_add_cash')));
      await settle(tester, 'open add broker cash dialog');
      expect(find.text('New platform cash account'), findsOneWidget);
      expect(find.text('Create cash account'), findsOneWidget);
      expect(find.text('New platform cash account'), findsOneWidget);
      await visible(
        tester,
        find.byKey(const Key('broker_cash_submit')),
        'cash submit',
      );
      await tester.tap(find.byKey(const Key('broker_cash_submit')));
      await settle(tester, 'submit cash dialog');
      expect(find.text('New platform cash account'), findsNothing);

      // 从子账户管理进入新增证券账户对话框
      await tester.tap(find.byKey(const Key('manage_broker_add_security')));
      await settle(tester, 'open add security dialog');
      expect(find.text('New security account'), findsWidgets);
      expect(find.text('Create security account'), findsOneWidget);
      await visible(
        tester,
        find.byKey(const Key('security_account_submit')),
        'security submit',
      );
      await tester.tap(find.byKey(const Key('security_account_submit')));
      await settle(tester, 'submit empty security dialog');
      expect(find.text('Enter a security name'), findsOneWidget);
      expect(find.text('Enter a security code'), findsOneWidget);
      await tester.tapAt(const Offset(8, 8));
      await settle(tester, 'dismiss security dialog');

      await tester.tap(find.byKey(const Key('manage_broker_close')));
      await settle(tester, 'close manage subaccounts');

      // 普通账户溢出菜单 → 编辑账户对话框
      await tester.tap(find.byKey(const Key('account_more_Assets:Bank')));
      await settle(tester, 'open bank more menu');
      expect(find.text('Edit account'), findsOneWidget);
      await tester.tap(find.byKey(const Key('edit_account_Assets:Bank')));
      await settle(tester, 'open edit account dialog');
      expect(find.text('Edit account'), findsWidgets);
      expect(find.text('Alias (leave blank to remove)'), findsOneWidget);
      await visible(
        tester,
        find.byKey(const Key('edit_account_submit')),
        'edit account submit',
      );
      await tester.tap(find.byKey(const Key('edit_account_submit')));
      await settle(tester, 'save edit account dialog');

      // 余额调整对话框（长英文说明/字段）
      await tester.tap(find.byKey(const Key('account_more_Assets:Bank')));
      await settle(tester, 'reopen bank more menu');
      await tester.tap(find.byKey(const Key('adjust_balance_Assets:Bank')));
      await settle(tester, 'open balance adjustment dialog');
      expect(find.text('Balance adjustment (reconcile)'), findsOneWidget);
      expect(find.text('Set opening balance'), findsNothing);
      expect(find.textContaining('Account:'), findsOneWidget);
      expect(
        find.textContaining('Align the book balance with the actual balance'),
        findsOneWidget,
      );
      await tester.enterText(
        find.byKey(const Key('balance_adjust_actual_CNY')),
        'not-a-number',
      );
      await settle(tester, 'enter invalid balance adjustment');
      expect(find.textContaining('is not a valid amount'), findsOneWidget);
      await scrollTo(
        tester,
        find.descendant(of: find.byType(Dialog), matching: find.text('Cancel')),
        'balance adjustment cancel',
        within: find.byType(Dialog),
      );
      await tester.tap(
        find.descendant(of: find.byType(Dialog), matching: find.text('Cancel')),
      );
      await settle(tester, 'cancel balance adjustment dialog');

      // 关闭账户确认对话框（长提示）
      await tester.tap(find.byKey(const Key('account_more_Assets:Bank')));
      await settle(tester, 'reopen bank menu for close');
      await tester.tap(find.byKey(const Key('close_account_Assets:Bank')));
      await settle(tester, 'open close account confirm');
      expect(find.text('Close account'), findsOneWidget);
      expect(find.textContaining('Close "Primary Household'), findsOneWidget);
      await tester.tap(find.byKey(const Key('close_account_confirm')));
      await settle(tester, 'confirm close account');

      // 滚动到已关闭分组，检查 Closed 标记与重新开启菜单。
      await tester.fling(
        find.byType(ListView).first,
        const Offset(0, -2000),
        2500,
      );
      await settle(tester, 'scroll accounts to closed');
      expect(find.text('Closed accounts'), findsOneWidget);
      expect(find.text('Closed'), findsWidgets);

      // 已关闭账户：溢出菜单与重新开启确认对话框
      await tester.tap(find.byKey(const Key('account_more_Assets:Bank')));
      await settle(tester, 'open closed bank menu');
      expect(find.text('Reopen'), findsOneWidget);
      await tester.tap(find.byKey(const Key('reopen_account_Assets:Bank')));
      await settle(tester, 'open reopen account confirm');
      expect(find.text('Reopen account'), findsOneWidget);
      expect(find.textContaining('Reopen "Primary Household'), findsOneWidget);
      await tester.tap(find.byKey(const Key('reopen_account_confirm')));
      await settle(tester, 'confirm reopen account');
      expect(
        controller.activeAccounts.map((a) => a.account),
        contains('Assets:Bank'),
      );

      // 添加普通账户对话框（长英文标签 + 校验错误）
      await tester.tap(find.byKey(const Key('add_account')));
      await settle(tester, 'open add account action sheet');
      expect(find.text('Regular account'), findsOneWidget);
      expect(find.text('Investment platform'), findsWidgets);
      expect(find.text('Platform cash account'), findsOneWidget);
      expect(find.text('Security account'), findsOneWidget);
      await tester.tap(find.byKey(const Key('account_add_normal')));
      await settle(tester, 'open add normal account dialog');
      expect(find.text('Add account'), findsWidgets);
      expect(find.text('Root account type'), findsOneWidget);
      expect(find.text('Second-level category'), findsOneWidget);
      expect(find.text('Full account path (generated)'), findsOneWidget);
      await visible(
        tester,
        find.byKey(const Key('account_date')),
        'account date',
      );
      await tester.enterText(find.byKey(const Key('account_date')), 'bad-date');
      await visible(
        tester,
        find.byKey(const Key('account_submit')),
        'account submit',
      );
      await tester.tap(find.byKey(const Key('account_submit')));
      await settle(tester, 'submit invalid normal account');
      expect(find.text('Enter a valid YYYY-MM-DD date'), findsOneWidget);
      await scrollTo(
        tester,
        find.descendant(of: find.byType(Dialog), matching: find.text('Cancel')),
        'add account cancel',
        within: find.byType(Dialog),
      );
      await tester.tap(
        find.descendant(of: find.byType(Dialog), matching: find.text('Cancel')),
      );
      await settle(tester, 'cancel add normal account');

      // 添加账户操作表 + 新增投资平台对话框
      await tester.tap(find.byKey(const Key('add_account')));
      await settle(tester, 'reopen add account action sheet');
      await tester.tap(find.byKey(const Key('add_investment_platform')));
      await settle(tester, 'open new investment platform dialog');
      expect(find.text('New investment platform'), findsOneWidget);
      expect(find.text('Create platform'), findsOneWidget);
      await visible(
        tester,
        find.byKey(const Key('investment_platform_submit')),
        'platform submit',
      );
      await tester.tap(find.byKey(const Key('investment_platform_submit')));
      await settle(tester, 'submit empty platform dialog');
      expect(find.text('Enter a platform name'), findsOneWidget);
      expect(find.text('Enter a platform code'), findsOneWidget);
      await tester.tapAt(const Offset(8, 8));
      await settle(tester, 'dismiss platform dialog');
    });

    testWidgets('设置页全部英文分区滚动到底部与语言选择器无溢出', (tester) async {
      isolateConfigs();
      final controller = LedgerController()..newLedger(languageCode: 'en');
      await pumpEnglishApp(tester, controller);

      await tester.tap(find.byKey(const Key('settings')));
      await settle(tester, 'open settings');

      expect(find.text('Language'), findsOneWidget);
      expect(find.text('Auto-save'), findsOneWidget);
      expect(find.text('LLM service (quick entry)'), findsOneWidget);

      // 语言选择器完整展开，英文选项可见。
      await visible(
        tester,
        find.byKey(const Key('locale_language')),
        'language selector',
      );
      await tester.tap(find.byKey(const Key('locale_language')));
      await settle(tester, 'open language dropdown');
      expect(find.text('Follow system'), findsWidgets);
      expect(find.text('English'), findsWidgets);
      expect(find.text('简体中文'), findsWidgets);
      await tester.tap(find.text('English').last);
      await settle(tester, 'close language dropdown');

      // 逐个分区滚动检查长英文说明/开关/字段。
      for (final key in [
        'autosave_enabled',
        'llm_mask_amounts',
        'llm_default_payment',
        'quote_gateway_enabled',
        'logging_enabled',
        'open_log_viewer',
      ]) {
        await visible(tester, find.byKey(Key(key)), 'settings $key');
      }
      expect(find.text('Default payment account'), findsWidgets);
      expect(
        find.textContaining('Auto-save requires a saved ledger file'),
        findsOneWidget,
      );
      expect(find.textContaining('Config file:'), findsOneWidget);

      // 默认扣款账户选择器
      await visible(
        tester,
        find.byKey(const Key('llm_default_payment')),
        'default payment picker',
      );
      await tester.tap(find.byKey(const Key('llm_default_payment')));
      await settle(tester, 'open default payment account picker');
      expect(find.text('Choose default payment account'), findsOneWidget);
      await tester.tap(find.byKey(const Key('account_picker_close')));
      await settle(tester, 'close default payment picker');

      // 诊断日志查看器（空状态）
      await visible(
        tester,
        find.byKey(const Key('open_log_viewer')),
        'open log viewer',
      );
      await tester.tap(find.byKey(const Key('open_log_viewer')));
      await settle(tester, 'log viewer page');
      expect(find.text('Diagnostic logs'), findsOneWidget);
      expect(find.textContaining('No log files.'), findsOneWidget);
      await tester.pageBack();
      await settle(tester, 'back from log viewer');

      // 底部保存按钮在设置页滚动后仍可见可点（取消退出，避免写盘依赖）
      expect(find.byKey(const Key('llm_settings_save')), findsOneWidget);
      await tester.tap(find.byKey(const Key('settings_close')));
      await settle(tester, 'close settings');
    });

    testWidgets('报表页资产负债、收支筛选、试算平衡与空态英文布局无溢出', (tester) async {
      isolateConfigs();
      final controller = longTransactionsController();
      await pumpEnglishApp(tester, controller);

      await tester.tap(find.text('Reports'));
      await settle(tester, 'Reports tab');

      // 资产负债
      expect(find.text('Net worth (Assets − Liabilities)'), findsOneWidget);
      await scrollTo(
        tester,
        find.textContaining('Everyday High-Yield'),
        'balance sheet asset row',
      );
      expect(find.text('Assets'), findsWidgets, reason: 'assets section');
      expect(find.textContaining('Everyday High-Yield'), findsOneWidget);
      await scrollTo(
        tester,
        find.text('Liabilities'),
        'balance sheet liabilities',
      );

      // 收支
      await tester.tap(find.text('Cash flow'));
      await settle(tester, 'Cash flow tab');
      expect(find.text('Expenses total'), findsOneWidget);
      expect(find.text('Income total'), findsOneWidget);
      expect(find.textContaining('Dining Out'), findsOneWidget);

      // 时间范围菜单英文长文案
      await tester.tap(find.byKey(const Key('report_range')));
      await settle(tester, 'open report range menu');
      for (final label in [
        'By calendar month',
        'By calendar year',
        'Custom range…',
        'All time',
      ]) {
        expect(find.text(label), findsOneWidget, reason: label);
      }
      await tester.tap(find.text('All time'));
      await settle(tester, 'select all time range');
      expect(find.text('All time'), findsOneWidget);

      // 试算平衡
      await tester.tap(find.text('Trial balance'));
      await settle(tester, 'Trial balance tab');
      expect(
        find.text('Unbalanced transactions (excluding complex)'),
        findsOneWidget,
      );
      expect(find.text('Complex transactions (skipped)'), findsOneWidget);
      expect(find.text('0 transactions'), findsWidgets);

      // 空账本报表空态
      final empty = LedgerController()..newLedger(languageCode: 'en');
      await pumpEnglishApp(tester, empty);
      await tester.tap(find.text('Reports'));
      await settle(tester, 'empty Reports tab');
      await tester.tap(find.text('Cash flow'));
      await settle(tester, 'empty Cash flow tab');
      expect(
        find.text('No income or expense records in this range'),
        findsOneWidget,
      );
    });

    testWidgets('一句话记账英文弹板与脱敏失败对话框（长文案按钮）无溢出', (tester) async {
      isolateConfigs();
      final controller = LedgerController()..newLedger(languageCode: 'en');
      final draft = Transaction(
        date: '2026-12-25',
        narration: 'Salary',
        postings: [
          Posting('Assets:Bank', Amount(d('2000'), 'CNY')),
          const Posting('Income:Salary'),
        ],
      );
      final issues = LlmAmountMasker.mask('salary 2k').issues;
      var calls = 0;
      await pumpEnglishApp(
        tester,
        controller,
        llmParser: (input) async {
          calls++;
          if (calls < 3) throw LlmAmountMaskingException(issues);
          return LlmEntryDraft(transaction: draft);
        },
      );

      await tester.tap(find.byKey(const Key('ai_entry')));
      await settle(tester, 'open quick entry sheet');
      expect(find.text('Quick entry'), findsWidgets);
      expect(find.text('lunch 35'), findsOneWidget);
      expect(find.text('Cancel'), findsOneWidget);
      expect(find.text('Generate'), findsOneWidget);

      await tester.enterText(find.byKey(const Key('llm_input')), 'salary 2k');
      await tester.tap(find.byKey(const Key('llm_generate')));
      await settle(tester, 'generate triggers masking dialog');

      expect(find.byKey(const Key('llm_mask_dialog')), findsOneWidget);
      expect(
        find.text('Paused: some content could not be masked safely'),
        findsOneWidget,
      );
      expect(
        find.textContaining('Letter "k" after a number is not supported'),
        findsOneWidget,
      );
      // 两个英文长按钮都应可见且可点击
      expect(find.byKey(const Key('llm_mask_edit')), findsOneWidget);
      expect(find.byKey(const Key('llm_mask_send_raw')), findsOneWidget);
      await tester.tap(find.byKey(const Key('llm_mask_edit')));
      await settle(tester, 'back to edit from mask dialog');
      expect(find.byKey(const Key('llm_mask_dialog')), findsNothing);

      // 再次生成并允许本次发送原文 → 进入编辑器
      await tester.tap(find.byKey(const Key('llm_generate')));
      await settle(tester, 'generate again');
      await tester.tap(find.byKey(const Key('llm_mask_send_raw')));
      await settle(tester, 'send original text this time');
      expect(find.byKey(const Key('editor_narration')), findsOneWidget);
      expect(find.text('Edit transaction'), findsOneWidget);
      expect(
        tester
            .widget<TextField>(find.byKey(const Key('editor_narration')))
            .controller!
            .text,
        'Salary',
      );
    });

    testWidgets('一句话记账未配置英文提示与长错误文本无溢出', (tester) async {
      isolateConfigs();
      final controller = LedgerController()..newLedger(languageCode: 'en');
      await pumpEnglishApp(tester, controller);

      await tester.tap(find.byKey(const Key('ai_entry')));
      await settle(tester, 'open quick entry sheet unconfigured');
      expect(find.text('LLM not configured'), findsOneWidget);
      expect(find.text('Open settings'), findsOneWidget);
      expect(
        find.text(
          'The draft opens in the editor; review or edit it before saving.',
        ),
        findsNothing,
      );
      // 未配置时 hint 与按钮换行显示
      await tester.enterText(find.byKey(const Key('llm_input')), 'lunch 35');
      await tester.tap(find.byKey(const Key('llm_generate')));
      await settle(tester, 'generate without LLM configured');
      expect(
        find.text(
          'LLM is not configured. Set the API URL and model in Settings first.',
        ),
        findsOneWidget,
      );
      await tester.tap(find.text('Cancel'));
      await settle(tester, 'close quick entry sheet unconfigured');
    });

    testWidgets('更新价格对话框与多语言长文案在紧凑屏无溢出', (tester) async {
      isolateConfigs();
      final controller = investmentController();
      final gateway = QuoteGatewayClient(
        config: const QuoteGatewayConfig(
          enabled: true,
          endpoint: 'https://quote.test',
        ),
        httpGet: (uri, headers) async => jsonEncode({
          'asOf': '2026-12-11',
          'quotes': [
            {
              'symbol': 'SH-600519',
              'name': 'Kweichow Moutai Distillery Long Security Name',
              'price': '1700.00',
              'currency': 'CNY',
              'date': '2026-12-11',
              'source': 'tencent',
              'stale': false,
            },
          ],
          'errors': [],
        }),
      );
      await tester.binding.setSurfaceSize(compact);
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        MasterBeanApp(
          locale: const Locale('en'),
          controller: controller,
          quoteGateway: gateway,
        ),
      );
      await settle(tester, 'pump app with quote gateway');

      await tester.tap(find.text('Investments'));
      await settle(tester, 'Investments tab');
      await scrollTo(
        tester,
        find.byKey(const Key('investment_update_prices')),
        'update prices button',
      );
      await tester.tap(find.byKey(const Key('investment_update_prices')));
      await settle(tester, 'open update prices dialog');
      expect(find.text('Update NAV / prices'), findsOneWidget);
      expect(find.text('Fetch online'), findsOneWidget);
      await tester.tap(find.byKey(const Key('price_fetch_online')));
      await settle(tester, 'fetch online prices');
      expect(find.text('Fetched 1 quote'), findsOneWidget);
      expect(find.textContaining('Online 2026-12-11'), findsOneWidget);
      // 修改非法价格
      await tester.enterText(
        find.byKey(const Key('price_input_SH-600519')),
        '0',
      );
      await tester.tap(find.byKey(const Key('price_update_save')));
      await settle(tester, 'save invalid price');
      expect(
        find.textContaining('price must be greater than zero'),
        findsOneWidget,
      );
      await tester.tap(find.text('Cancel'));
      await settle(tester, 'cancel update prices dialog');
    });
  });
}
