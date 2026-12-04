import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:master_bean/ledger_controller.dart';
import 'package:master_bean/main.dart';
import 'package:master_bean_core/master_bean_core.dart';

void main() {
  testWidgets('记账 → 自动平衡 → 保存到文件', (tester) async {
    final controller = LedgerController();
    await tester.pumpWidget(MasterBeanApp(controller: controller));
    expect(find.text('还没有交易，点击右下角"记账"开始'), findsOneWidget);

    await tester.tap(find.byKey(const Key('add_txn')));
    await tester.pumpAndSettle();

    await tester.enterText(
        find.byKey(const Key('editor_narration')), '午餐');
    await tester.enterText(
        find.byKey(const Key('editor_account_0')), 'Expenses:Food');
    await tester.enterText(
        find.byKey(const Key('editor_amount_0')), '35');
    await tester.enterText(
        find.byKey(const Key('editor_account_1')), 'Assets:Bank:ICBC');
    // 第二行金额留空，自动平衡

    await tester.tap(find.byKey(const Key('editor_submit')));
    await tester.pumpAndSettle();

    expect(controller.doc.transactions, hasLength(1));
    final txn = controller.doc.transactions.single.txn;
    expect(checkBalance(txn).balanced, isTrue);
    expect(txn.postings.last.amount.toString(), '-35 CNY');
    expect(controller.dirty, isTrue);
    expect(find.text('午餐'), findsOneWidget);

    // 保存：无路径时弹出路径对话框
    final tmp = Directory.systemTemp.createTempSync('master_bean_ui_test');
    addTearDown(() => tmp.deleteSync(recursive: true));
    final path = '${tmp.path}/main.bean';
    await tester.tap(find.byKey(const Key('save_ledger')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('path_input')), path);
    await tester.tap(find.byKey(const Key('path_submit')));
    await tester.pumpAndSettle();

    expect(controller.dirty, isFalse);
    final text = File(path).readAsStringSync();
    expect(text, contains('2026-'));
    expect(text, contains('  Assets:Bank:ICBC  -35 CNY'));
    // 保存内容可被 core 重新解析且平衡
    final doc = LedgerDocument.parse(text);
    expect(checkBalance(doc.transactions.single.txn).balanced, isTrue);
  });

  testWidgets('账户页展示 open 账户与关闭标记', (tester) async {
    final controller = LedgerController(
      document: LedgerDocument.parse(
        '2026-01-01 open Assets:Bank:ICBC CNY\n'
        '2026-01-01 open Expenses:Old\n'
        '2026-06-01 close Expenses:Old\n',
      ),
    );
    await tester.pumpWidget(MasterBeanApp(controller: controller));

    await tester.tap(find.text('账户'));
    await tester.pumpAndSettle();

    expect(find.text('Assets:Bank:ICBC'), findsOneWidget);
    expect(find.text('Expenses:Old'), findsOneWidget);
    expect(find.text('已关闭'), findsOneWidget);
  });
}
