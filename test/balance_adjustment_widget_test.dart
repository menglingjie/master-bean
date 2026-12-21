import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:master_bean/ui/balance_adjustment_dialog.dart';
import 'package:master_bean/ui/theme.dart';
import 'package:master_bean_core/master_bean_core.dart';

void main() {
  OpenEntry entryOf(LedgerDocument doc) =>
      doc.openDirectives.firstWhere((e) => e.account == 'Assets:Cash');

  testWidgets('空账户显示设置初始金额，输入后预览差额并返回实际余额', (tester) async {
    final doc = LedgerDocument.parse('2020-01-01 open Assets:Cash\n');
    final entry = entryOf(doc);
    (String, Map<String, Decimal>)? result;

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                result = await showDialog<(String, Map<String, Decimal>)>(
                  context: context,
                  builder: (_) =>
                      BalanceAdjustmentDialog(entry: entry, doc: doc),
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

    expect(find.text('设置初始金额'), findsOneWidget);
    expect(find.text('账面与实际一致，无需调整'), findsOneWidget);
    expect(
      tester
          .widget<FilledButton>(find.byKey(const Key('balance_adjust_submit')))
          .onPressed,
      isNull,
    );

    await tester.enterText(
      find.byKey(const Key('balance_adjust_actual_CNY')),
      '1000',
    );
    await tester.pump();

    expect(find.text('差额：1,000.00 CNY'), findsOneWidget);
    expect(
      tester
          .widget<FilledButton>(find.byKey(const Key('balance_adjust_submit')))
          .onPressed,
      isNotNull,
    );

    await tester.tap(find.byKey(const Key('balance_adjust_submit')));
    await tester.pumpAndSettle();

    expect(result, isNotNull);
    expect(result!.$2['CNY']!.toPlainString(), '1000');
  });

  testWidgets('有余额的账户按对账处理，差额以账面为基准', (tester) async {
    final doc = LedgerDocument.parse(
      '2020-01-01 open Assets:Cash\n'
      '2020-01-05 * "" "消费"\n'
      '  Expenses:Food  35 CNY\n'
      '  Assets:Cash  -35 CNY\n',
    );
    final entry = entryOf(doc);

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: Scaffold(
          body: BalanceAdjustmentDialog(entry: entry, doc: doc),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('余额调整（对账）'), findsOneWidget);
    expect(find.text('-35.00 CNY'), findsOneWidget);

    await tester.enterText(
      find.byKey(const Key('balance_adjust_actual_CNY')),
      '65',
    );
    await tester.pump();

    expect(find.text('差额：100.00 CNY'), findsOneWidget);
  });

  testWidgets('多币种只填部分币种时提示未调整币种，不显示“全部一致”', (tester) async {
    final doc = LedgerDocument.parse(
      '2020-01-01 open Assets:Alipay\n'
      '2020-01-05 * "消费"\n'
      '  Expenses:Food  10 CNY\n'
      '  Assets:Alipay  -10 CNY\n'
      '2020-01-06 * "买美股"\n'
      '  Assets:Alipay  5.00 USD\n'
      '  Expenses:Travel  -5.00 USD\n',
    );
    final entry = doc.openDirectives.firstWhere((e) => e.account == 'Assets:Alipay');

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: Scaffold(
          body: BalanceAdjustmentDialog(entry: entry, doc: doc),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // 初始：CNY 与 USD 都有账面余额，都未填写 → 提示未调整，且不显示“全部一致”。
    expect(find.text('账面与实际一致，无需调整'), findsNothing);
    expect(find.byKey(const Key('balance_adjust_unadjusted')), findsOneWidget);

    // 只填 CNY，USD 留空。
    await tester.enterText(
      find.byKey(const Key('balance_adjust_actual_CNY')),
      '90',
    );
    await tester.pump();

    // CNY 有差额、USD 仍未调整。
    expect(find.text('差额：100.00 CNY'), findsOneWidget);
    expect(find.byKey(const Key('balance_adjust_unadjusted')), findsOneWidget);
    expect(find.text('账面与实际一致，无需调整'), findsNothing);

    // 补上 USD 后，未调整提示消失。
    await tester.enterText(
      find.byKey(const Key('balance_adjust_actual_USD')),
      '6',
    );
    await tester.pump();

    expect(find.byKey(const Key('balance_adjust_unadjusted')), findsNothing);
    expect(
      tester
          .widget<FilledButton>(find.byKey(const Key('balance_adjust_submit')))
          .onPressed,
      isNotNull,
    );
  });

  testWidgets('非法日历日期不能提交，合法闰年日期通过', (tester) async {
    final doc = LedgerDocument.parse('2020-01-01 open Assets:Cash\n');
    final entry = entryOf(doc);

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: Scaffold(
          body: BalanceAdjustmentDialog(entry: entry, doc: doc),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byKey(const Key('balance_adjust_date')),
      '2026-02-30',
    );
    await tester.enterText(
      find.byKey(const Key('balance_adjust_actual_CNY')),
      '1000',
    );
    await tester.pump();

    expect(find.text('日期应为有效的 YYYY-MM-DD'), findsOneWidget);
    expect(
      tester
          .widget<FilledButton>(find.byKey(const Key('balance_adjust_submit')))
          .onPressed,
      isNull,
    );

    await tester.enterText(
      find.byKey(const Key('balance_adjust_date')),
      '2024-02-29',
    );
    await tester.pump();

    expect(find.text('差额：1,000.00 CNY'), findsOneWidget);
    expect(
      tester
          .widget<FilledButton>(find.byKey(const Key('balance_adjust_submit')))
          .onPressed,
      isNotNull,
    );
  });
}
