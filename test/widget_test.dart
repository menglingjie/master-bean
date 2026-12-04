import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:master_bean/ledger_controller.dart';
import 'package:master_bean/main.dart';
import 'package:master_bean_core/master_bean_core.dart';

void main() {
  testWidgets('新建账本带常用账户，记账下拉选择账户并自动平衡', (tester) async {
    final controller = LedgerController()..newLedger();
    await tester.pumpWidget(MasterBeanApp(controller: controller));
    expect(controller.accounts, hasLength(10));

    await tester.tap(find.byKey(const Key('add_txn')));
    await tester.pumpAndSettle();

    await tester.enterText(find.byKey(const Key('editor_narration')), '午餐');

    // 账户 1：下拉选择 餐饮（Expenses:Food）
    await tester.tap(find.byKey(const Key('editor_account_0')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('餐饮（Expenses:Food）').last);
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('editor_amount_0')), '35');

    // 账户 2：下拉选择 银行卡（Assets:Bank），金额留空自动平衡
    await tester.tap(find.byKey(const Key('editor_account_1')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('银行卡（Assets:Bank）').last);
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('editor_submit')));
    await tester.pumpAndSettle();

    expect(controller.doc.transactions, hasLength(1));
    final txn = controller.doc.transactions.single.txn;
    expect(checkBalance(txn).balanced, isTrue);
    expect(txn.postings.first.account, 'Expenses:Food');
    expect(txn.postings.last.amount.toString(), '-35 CNY');
    expect(controller.dirty, isTrue);
    expect(find.text('午餐'), findsOneWidget);

    // 保存到文件（文件选择器为平台通道，widget 层直接测 controller）
    final tmp = Directory.systemTemp.createTempSync('master_bean_ui_test');
    addTearDown(() => tmp.deleteSync(recursive: true));
    final path = '${tmp.path}/main.bean';
    controller.save(path: path);
    expect(controller.dirty, isFalse);
    final doc = LedgerDocument.parse(File(path).readAsStringSync());
    expect(doc.openDirectives, hasLength(10));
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

  testWidgets('添加自定义账户后出现在账户列表', (tester) async {
    final controller = LedgerController()..newLedger();
    await tester.pumpWidget(MasterBeanApp(controller: controller));

    await tester.tap(find.text('账户'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('add_account')));
    await tester.pumpAndSettle();

    await tester.enterText(
        find.byKey(const Key('account_custom')), 'Expenses:Books');
    await tester.tap(find.byKey(const Key('account_submit')));
    await tester.pumpAndSettle();

    expect(controller.activeAccountNames, contains('Expenses:Books'));
    // 新账户在列表末尾，需滚动使其被 ListView 构建
    await tester.fling(find.byType(ListView), const Offset(0, -800), 2000);
    await tester.pumpAndSettle();
    expect(find.text('Expenses:Books'), findsOneWidget);
    // 账本中包含对应 open 指令
    expect(controller.doc.toText(), contains('open Expenses:Books CNY'));
  });
}
