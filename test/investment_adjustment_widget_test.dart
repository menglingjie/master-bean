import 'package:flutter_test/flutter_test.dart';
import 'package:master_bean/ledger_controller.dart';
import 'package:master_bean/main.dart';
import 'package:master_bean/ui/investment_adjustment_dialog.dart';
import 'package:master_bean/ui/theme.dart';
import 'package:material_ui/material_ui.dart';
import 'package:master_bean_core/master_bean_core.dart';

const brokerAccount = 'Assets:Investments:HTZQ';
const cashAccount = '$brokerAccount:Cash';
const securityAccount = '$brokerAccount:SH-600519';
const commodity = 'SH-600519';

Decimal d(String value) => Decimal.parse(value);

String docText({String transactions = ''}) =>
    '''
2026-01-01 open $brokerAccount
  type: "broker"
  name: "华泰证券"
2026-01-01 open $cashAccount CNY
2026-01-01 open $securityAccount $commodity
  name: "贵州茅台"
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

OpenEntry securityEntryOf(LedgerDocument doc) =>
    doc.openDirectives.firstWhere((e) => e.account == securityAccount);

LedgerController emptyController() {
  final controller = LedgerController();
  controller.addBroker(date: '2026-01-01', code: 'HTZQ', name: '华泰证券');
  controller.addSecurity(
    date: '2026-01-01',
    brokerAccount: brokerAccount,
    commodity: commodity,
    name: '贵州茅台',
    code: '600519',
    market: 'A',
    type: 'stock',
    quoteCurrency: 'CNY',
  );
  return controller;
}

LedgerController controllerWithBuy() {
  final controller = emptyController();
  controller.addTransaction(
    buildBuy(
      date: '2026-01-05',
      securityAccount: securityAccount,
      cashAccount: cashAccount,
      feeAccount: 'Expenses:Investments:Fees',
      commodity: commodity,
      units: d('100'),
      price: d('1500'),
      currency: 'CNY',
      narration: '买入 贵州茅台',
    ),
  );
  return controller;
}

void main() {
  testWidgets('空证券账户对话框可初始化期初份额和每份成本', (tester) async {
    final doc = LedgerDocument.parse(docText());
    final entry = securityEntryOf(doc);
    InvestmentAdjustmentDraft? result;

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                result = await showDialog<InvestmentAdjustmentDraft>(
                  context: context,
                  builder: (_) =>
                      InvestmentAdjustmentDialog(entry: entry, doc: doc),
                );
              },
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    expect(find.text('设置期初持仓'), findsOneWidget);
    expect(find.text('无持仓'), findsOneWidget);
    expect(
      tester
          .widget<FilledButton>(
            find.byKey(const Key('investment_adjust_submit')),
          )
          .onPressed,
      isNull,
    );

    await tester.enterText(
      find.byKey(const Key('investment_adjust_units')),
      '100',
    );
    await tester.enterText(
      find.byKey(const Key('investment_adjust_cost')),
      '1400',
    );
    await tester.pump();

    expect(find.byKey(const Key('investment_adjust_preview')), findsOneWidget);
    expect(find.textContaining('建立期初持仓：100.00 股'), findsOneWidget);
    expect(find.textContaining('每份成本 1,400.00 CNY'), findsOneWidget);
    expect(find.textContaining('对方账户 Equity:Opening-Balances'), findsOneWidget);
    await tester.ensureVisible(
      find.byKey(const Key('investment_adjust_submit')),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('investment_adjust_submit')));
    await tester.pumpAndSettle();

    expect(result, isNotNull);
    expect(result!.date, LedgerController.today());
    expect(result!.targetUnits, d('100'));
    expect(result!.targetCostPerUnit, d('1400'));
    expect(result!.commodity, commodity);
    expect(result!.currency, 'CNY');
  });

  testWidgets('已有持仓对话框预览份额与成本差额，可提交调整目标', (tester) async {
    final doc = LedgerDocument.parse(docText(transactions: buyCny));
    final entry = securityEntryOf(doc);
    InvestmentAdjustmentDraft? result;

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                result = await showDialog<InvestmentAdjustmentDraft>(
                  context: context,
                  builder: (_) =>
                      InvestmentAdjustmentDialog(entry: entry, doc: doc),
                );
              },
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    expect(find.text('持仓调整（对账）'), findsOneWidget);
    expect(find.textContaining('100.00 股'), findsOneWidget);
    expect(find.text('账面与实际一致，无需调整'), findsOneWidget);
    expect(
      tester
          .widget<FilledButton>(
            find.byKey(const Key('investment_adjust_submit')),
          )
          .onPressed,
      isNull,
    );

    await tester.enterText(
      find.byKey(const Key('investment_adjust_units')),
      '120',
    );
    await tester.enterText(
      find.byKey(const Key('investment_adjust_cost')),
      '1400',
    );
    await tester.pump();

    expect(find.byKey(const Key('investment_adjust_preview')), findsOneWidget);
    expect(find.textContaining('份额：100.00 → 120.00 股（+20.00）'), findsOneWidget);
    expect(find.textContaining('每份成本：1,500.00 → 1,400.00 CNY'), findsOneWidget);
    expect(find.textContaining('（+18,000.00 CNY）'), findsOneWidget);
    expect(
      find.textContaining('对方账户 Equity:Balance-Adjustments'),
      findsOneWidget,
    );

    await tester.ensureVisible(
      find.byKey(const Key('investment_adjust_submit')),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('investment_adjust_submit')));
    await tester.pumpAndSettle();

    expect(result, isNotNull);
    expect(result!.targetUnits, d('120'));
    expect(result!.targetCostPerUnit, d('1400'));
  });

  testWidgets('只填份额时每份成本沿用当前值，非法输入及时提示', (tester) async {
    final doc = LedgerDocument.parse(docText(transactions: buyCny));
    final entry = securityEntryOf(doc);

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: Scaffold(
          body: InvestmentAdjustmentDialog(entry: entry, doc: doc),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byKey(const Key('investment_adjust_date')),
      '2026-02-30',
    );
    await tester.pump();
    expect(find.text('日期应为有效的 YYYY-MM-DD'), findsOneWidget);
    expect(
      tester
          .widget<FilledButton>(
            find.byKey(const Key('investment_adjust_submit')),
          )
          .onPressed,
      isNull,
    );

    await tester.enterText(
      find.byKey(const Key('investment_adjust_date')),
      '2026-02-01',
    );
    await tester.enterText(
      find.byKey(const Key('investment_adjust_units')),
      '120',
    );
    await tester.pump();
    expect(find.textContaining('每份成本：1,500.00 → 1,500.00 CNY'), findsOneWidget);
    expect(
      find.textContaining('成本合计：150,000.00 → 180,000.00 CNY（+30,000.00 CNY）'),
      findsOneWidget,
    );

    await tester.enterText(
      find.byKey(const Key('investment_adjust_units')),
      '-1',
    );
    await tester.pump();
    expect(find.text('份额不能为负数'), findsOneWidget);

    await tester.enterText(
      find.byKey(const Key('investment_adjust_units')),
      '100',
    );
    await tester.enterText(
      find.byKey(const Key('investment_adjust_cost')),
      '0',
    );
    await tester.pump();
    expect(find.text('每份成本必须大于零'), findsOneWidget);
    expect(
      tester
          .widget<FilledButton>(
            find.byKey(const Key('investment_adjust_submit')),
          )
          .onPressed,
      isNull,
    );
  });

  testWidgets('账户页平台子账户可打开证券期初与现金余额调整', (tester) async {
    final controller = emptyController();
    await tester.binding.setSurfaceSize(const Size(1200, 1600));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(MasterBeanApp(locale: const Locale('zh'), controller: controller));

    await tester.tap(find.text('账户'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('manage_broker_$brokerAccount')));
    await tester.pumpAndSettle();

    expect(
      find.byKey(const Key('manage_broker_adjust_$securityAccount')),
      findsOneWidget,
    );
    expect(
      find.byKey(const Key('manage_broker_adjust_$cashAccount')),
      findsOneWidget,
    );

    await tester.tap(
      find.byKey(const Key('manage_broker_adjust_$securityAccount')),
    );
    await tester.pumpAndSettle();
    expect(find.text('设置期初持仓'), findsOneWidget);

    await tester.enterText(
      find.byKey(const Key('investment_adjust_units')),
      '100',
    );
    await tester.enterText(
      find.byKey(const Key('investment_adjust_cost')),
      '1400',
    );
    await tester.pump();
    await tester.tap(find.byKey(const Key('investment_adjust_submit')));
    await tester.pumpAndSettle();

    final holding = controller.investmentReport.holdings.single;
    expect(holding.units, d('100'));
    expect(holding.costBasis, d('140000'));

    await tester.tap(find.byKey(const Key('manage_broker_close')));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('manage_broker_$brokerAccount')));
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(const Key('manage_broker_adjust_$cashAccount')),
    );
    await tester.pumpAndSettle();
    expect(find.text('设置初始金额'), findsOneWidget);

    await tester.enterText(
      find.byKey(const Key('balance_adjust_actual_CNY')),
      '500',
    );
    await tester.pump();
    await tester.tap(find.byKey(const Key('balance_adjust_submit')));
    await tester.pumpAndSettle();
    expect(
      controller.report.lines
          .firstWhere((l) => l.account == cashAccount)
          .amounts['CNY'],
      d('500'),
    );
  });

  testWidgets('投资页持仓菜单与详情页都可进入持仓调整', (tester) async {
    final controller = controllerWithBuy();
    await tester.binding.setSurfaceSize(const Size(1200, 1600));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(MasterBeanApp(locale: const Locale('zh'), controller: controller));

    await tester.tap(find.text('投资'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('holding_more_$securityAccount')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('调整份额/成本'));
    await tester.pumpAndSettle();
    expect(find.text('持仓调整（对账）'), findsOneWidget);

    await tester.enterText(
      find.byKey(const Key('investment_adjust_units')),
      '120',
    );
    await tester.enterText(
      find.byKey(const Key('investment_adjust_cost')),
      '1400',
    );
    await tester.pump();
    await tester.tap(find.byKey(const Key('investment_adjust_submit')));
    await tester.pumpAndSettle();

    var holding = controller.investmentReport.holdings.single;
    expect(holding.units, d('120'));
    expect(holding.costBasis, d('168000'));
    expect(controller.investmentReport.realizedGain, isEmpty);

    await tester.tap(find.byKey(const Key('holding_$securityAccount')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('detail_adjust_position')), findsOneWidget);
    await tester.tap(find.byKey(const Key('detail_adjust_position')));
    await tester.pumpAndSettle();
    expect(find.text('持仓调整（对账）'), findsOneWidget);
    await tester.tap(find.byKey(const Key('investment_adjust_cancel')));
    await tester.pumpAndSettle();

    // 关闭平台后详情页的调整按钮禁用，符合关闭平台只读规则。
    final broker = controller.accounts
        .where((a) => a.account == brokerAccount)
        .single;
    controller.closeAccount(broker);
    await tester.pumpAndSettle();
    final closed = tester.widget<OutlinedButton>(
      find.byKey(const Key('detail_adjust_position')),
    );
    expect(closed.onPressed, isNull);
    holding = controller.investmentReport.holdings.single;
    expect(holding.units, d('120'));
  });
}
