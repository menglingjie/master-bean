import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:master_bean/ledger_controller.dart';
import 'package:master_bean/main.dart';
import 'package:master_bean/ui/ledger_home_page.dart';
import 'package:master_bean/ui/widgets/section_card.dart';
import 'package:master_bean_core/master_bean_core.dart';

void main() {
  /// 编辑器字段可能在对话框滚动区内，先滚动到可见再操作。
  Future<void> ensureVisible(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
  }

  test('账本文件扩展名校验支持大小写并拒绝其他文件', () {
    for (final name in [
      'main.bean',
      'MAIN.BEAN',
      'ledger.Beancount',
      'a.txt',
    ]) {
      expect(isSupportedLedgerFileName(name), isTrue, reason: name);
    }
    for (final name in ['mainbean', 'main.bean.bak', 'main.pdf', 'bean']) {
      expect(isSupportedLedgerFileName(name), isFalse, reason: name);
    }
  });

  testWidgets('新建账本带常用账户，记账下拉选择账户并自动平衡', (tester) async {
    final controller = LedgerController()..newLedger();
    await tester.pumpWidget(MasterBeanApp(controller: controller));
    expect(controller.accounts, hasLength(10));

    await tester.tap(find.byKey(const Key('add_txn')));
    await tester.pumpAndSettle();

    await ensureVisible(tester, find.byKey(const Key('editor_narration')));
    await tester.enterText(find.byKey(const Key('editor_narration')), '午餐');

    // 账户 1：下拉选择 餐饮（Expenses:Food）
    await ensureVisible(tester, find.byKey(const Key('editor_account_0')));
    await tester.tap(find.byKey(const Key('editor_account_0')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('餐饮（Expenses:Food）').last);
    await tester.pumpAndSettle();
    await ensureVisible(tester, find.byKey(const Key('editor_amount_0')));
    await tester.enterText(find.byKey(const Key('editor_amount_0')), '35');

    // 账户 2：下拉选择 银行卡（Assets:Bank），金额留空自动平衡
    await ensureVisible(tester, find.byKey(const Key('editor_account_1')));
    await tester.tap(find.byKey(const Key('editor_account_1')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('银行卡（Assets:Bank）').last);
    await tester.pumpAndSettle();

    await ensureVisible(tester, find.byKey(const Key('editor_submit')));
    await tester.tap(find.byKey(const Key('editor_submit')));
    await tester.pumpAndSettle();

    expect(controller.doc.transactions, hasLength(1));
    final txn = controller.doc.transactions.single.txn;
    expect(checkBalance(txn).balanced, isTrue);
    expect(txn.postings.first.account, 'Expenses:Food');
    expect(txn.postings.last.amount.toString(), '-35.00 CNY');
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

    // 选择模板 chip「餐饮」，再填写自定义账户名（优先于模板）
    await tester.tap(find.text('餐饮'));
    await tester.pumpAndSettle();
    await tester.enterText(
        find.byKey(const Key('account_custom')), 'Expenses:Books');
    await tester.tap(find.byKey(const Key('account_submit')));
    await tester.pumpAndSettle();

    expect(controller.activeAccounts.map((a) => a.account),
        contains('Expenses:Books'));
    // 新账户在列表末尾，需滚动使其被 ListView 构建
    await tester.fling(find.byType(ListView), const Offset(0, -800), 2000);
    await tester.pumpAndSettle();
    expect(find.text('Expenses:Books'), findsOneWidget);
    // 账本中包含对应 open 指令
    expect(controller.doc.toText(), contains('open Expenses:Books CNY'));
  });

  testWidgets('添加账户可指定开户日期与中文备注名称', (tester) async {
    final controller = LedgerController();
    await tester.pumpWidget(MasterBeanApp(controller: controller));

    await tester.tap(find.text('账户'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('add_account')));
    await tester.pumpAndSettle();

    // 选择模板 chip「信用卡」验证默认货币联动，再填自定义名
    await tester.tap(find.text('信用卡'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('account_custom')),
        'Liabilities:CreditCard:CMB');
    await tester.enterText(
        find.byKey(const Key('account_name')), '招行信用卡');
    await tester.enterText(
        find.byKey(const Key('account_date')), '2024-05-01');
    await tester.tap(find.byKey(const Key('account_submit')));
    await tester.pumpAndSettle();

    final open = controller.accounts.single;
    expect(open.account, 'Liabilities:CreditCard:CMB');
    expect(open.date, '2024-05-01');
    expect(open.name, '招行信用卡');
    expect(controller.doc.toText(),
        contains('2024-05-01 open Liabilities:CreditCard:CMB CNY'));
    expect(controller.doc.toText(), contains('name: "招行信用卡"'));
    expect(find.text('招行信用卡（Liabilities:CreditCard:CMB）'), findsOneWidget);
  });

  testWidgets('编辑交易：预填并保存修改', (tester) async {
    final controller = LedgerController()..newLedger();
    await tester.pumpWidget(MasterBeanApp(controller: controller));

    // 先记一笔
    await tester.tap(find.byKey(const Key('add_txn')));
    await tester.pumpAndSettle();
    await ensureVisible(tester, find.byKey(const Key('editor_narration')));
    await tester.enterText(find.byKey(const Key('editor_narration')), '午餐');
    await tester.tap(find.byKey(const Key('editor_account_0')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('餐饮（Expenses:Food）').last);
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('editor_amount_0')), '35');
    await tester.tap(find.byKey(const Key('editor_account_1')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('银行卡（Assets:Bank）').last);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('editor_submit')));
    await tester.pumpAndSettle();
    expect(controller.doc.transactions, hasLength(1));

    // 点击交易行直接打开编辑器（新交互：点行=编辑）
    await tester.tap(find.text('午餐'));
    await tester.pumpAndSettle();

    // 编辑器预填原内容
    expect(find.text('编辑交易'), findsOneWidget);
    final narration = tester.widget<TextField>(
        find.byKey(const Key('editor_narration')));
    expect(narration.controller!.text, '午餐');

    // 修改金额与摘要；第二行金额清空以重新自动平衡
    await ensureVisible(tester, find.byKey(const Key('editor_narration')));
    await tester.enterText(find.byKey(const Key('editor_narration')), '午餐改');
    await ensureVisible(tester, find.byKey(const Key('editor_amount_0')));
    await tester.enterText(find.byKey(const Key('editor_amount_0')), '40');
    await ensureVisible(tester, find.byKey(const Key('editor_amount_1')));
    await tester.enterText(find.byKey(const Key('editor_amount_1')), '');
    await ensureVisible(tester, find.byKey(const Key('editor_submit')));
    await tester.tap(find.byKey(const Key('editor_submit')));
    await tester.pumpAndSettle();

    expect(controller.doc.transactions, hasLength(1));
    final txn = controller.doc.transactions.single.txn;
    expect(txn.narration, '午餐改');
    expect(txn.postings.first.amount!.number.toPlainString(), '40');
    expect(txn.postings.last.amount.toString(), '-40.00 CNY');
    expect(checkBalance(txn).balanced, isTrue);
    expect(find.text('午餐改'), findsOneWidget);
  });

  testWidgets('删除交易：确认后从账本移除', (tester) async {
    final controller = LedgerController(
      document: LedgerDocument.parse(
        '2026-01-01 open Expenses:Food\n'
        '2026-01-01 open Assets:Bank\n'
        '2026-01-02 * "午餐"\n'
        '  Expenses:Food  35 CNY\n'
        '  Assets:Bank  -35 CNY\n',
      ),
    );
    await tester.pumpWidget(MasterBeanApp(controller: controller));
    expect(find.text('午餐'), findsOneWidget);

    // 新交互：行尾 ⋮ 菜单 → 删除
    await tester.tap(find.byKey(const Key('txn_more_2026-01-02')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('删除'));
    await tester.pumpAndSettle();

    // 确认对话框
    expect(find.text('删除交易'), findsOneWidget);
    await tester.tap(find.byKey(const Key('delete_txn_confirm')));
    await tester.pumpAndSettle();

    expect(controller.doc.transactions, isEmpty);
    expect(controller.dirty, isTrue);
    expect(find.text('午餐'), findsNothing);
    expect(find.text('还没有交易，点击右下角"记账"开始'), findsOneWidget);
  });

  testWidgets('报表页：资产负债、收支、试算平衡', (tester) async {
    final controller = LedgerController(
      document: LedgerDocument.parse(
        '2026-01-01 open Assets:Bank CNY\n'
        '  name: "银行卡"\n'
        '2026-01-01 open Expenses:Food\n'
        '  name: "餐饮"\n'
        '2026-01-01 open Equity:Opening-Balances\n'
        '2026-01-01 * "期初"\n'
        '  Assets:Bank  10000 CNY\n'
        '  Equity:Opening-Balances  -10000 CNY\n'
        '2026-01-02 * "午餐"\n'
        '  Expenses:Food  35 CNY\n'
        '  Assets:Bank  -35 CNY\n',
      ),
    );
    await tester.pumpWidget(MasterBeanApp(controller: controller));

    await tester.tap(find.text('报表'));
    await tester.pumpAndSettle();
    expect(find.text('资产合计'), findsOneWidget);
    expect(find.text('9,965.00 CNY'), findsWidgets); // 资产合计 + 净资产大卡
    expect(find.text('净资产（资产 - 负债）'), findsOneWidget);

    await tester.tap(find.text('收支'));
    await tester.pumpAndSettle();
    expect(find.text('支出合计'), findsOneWidget);
    expect(find.text('35.00 CNY'), findsWidgets);

    // 收支占比条（重排后的可视元素）
    expect(find.byType(FractionallySizedBox), findsWidgets);

    await tester.tap(find.text('试算平衡'));
    await tester.pumpAndSettle();
    expect(find.text('试算平衡'), findsWidgets);
    expect(find.text('不平衡交易（不含 complex）'), findsOneWidget);
  });

  testWidgets('交易筛选：按月份与关键词', (tester) async {
    final controller = LedgerController(
      document: LedgerDocument.parse(
        '2026-01-01 open Expenses:Food\n'
        '2026-01-01 open Expenses:Transport\n'
        '2026-01-01 open Assets:Bank\n'
        '2026-01-02 * "午餐"\n'
        '  Expenses:Food  35.00 CNY\n'
        '  Assets:Bank  -35.00 CNY\n'
        '2026-02-03 * "地铁"\n'
        '  Expenses:Transport  5.00 CNY\n'
        '  Assets:Bank  -5.00 CNY\n',
      ),
    );
    await tester.pumpWidget(MasterBeanApp(controller: controller));
    // 搜索框自身也匹配文本，断言一律限定在交易列表内
    Finder txnRow(String text) =>
        find.descendant(of: find.byType(ListView), matching: find.text(text));
    expect(txnRow('午餐'), findsOneWidget);
    expect(txnRow('地铁'), findsOneWidget);

    // 月份筛选：2026-02 只剩地铁（月份 chips）
    await tester.tap(find.text('2026-02'));
    await tester.pumpAndSettle();
    expect(txnRow('地铁'), findsOneWidget);
    expect(txnRow('午餐'), findsNothing);

    // 关键词搜索：回到全部月份后搜"午餐"
    await tester.tap(find.text('全部月份'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('txn_search')), '午餐');
    await tester.pumpAndSettle();
    expect(txnRow('午餐'), findsOneWidget);
    expect(txnRow('地铁'), findsNothing);

    // 无结果提示
    await tester.enterText(find.byKey(const Key('txn_search')), '不存在');
    await tester.pumpAndSettle();
    expect(find.text('没有符合筛选条件的交易'), findsOneWidget);
  });

  testWidgets('交易页概览卡：支出/收入/结余与金额语义色', (tester) async {
    final controller = LedgerController(
      document: LedgerDocument.parse(
        '2026-01-01 open Expenses:Food\n'
        '2026-01-01 open Income:Salary\n'
        '2026-01-01 open Assets:Bank\n'
        '2026-01-02 * "午餐"\n'
        '  Expenses:Food  35.00 CNY\n'
        '  Assets:Bank  -35.00 CNY\n'
        '2026-01-05 * "工资"\n'
        '  Income:Salary  -12000.00 CNY\n'
        '  Assets:Bank  12000.00 CNY\n',
      ),
    );
    await tester.pumpWidget(MasterBeanApp(controller: controller));

    // 概览卡（页面第一张 SectionCard）：支出/收入/结余
    Finder overview(String text) => find.descendant(
        of: find.byType(SectionCard).first, matching: find.text(text));
    expect(overview('支出'), findsOneWidget);
    expect(overview('收入'), findsOneWidget);
    expect(overview('结余'), findsOneWidget);
    expect(overview('-35.00 CNY'), findsOneWidget);
    expect(overview('+12,000.00 CNY'), findsOneWidget);
    expect(overview('+11,965.00 CNY'), findsOneWidget);

    // 筛选到 2026-01 月份后概览联动（该账本全部交易均在 1 月）
    await tester.tap(find.text('2026-01'));
    await tester.pumpAndSettle();
    expect(overview('+11,965.00 CNY'), findsOneWidget);
  });

  testWidgets('负结余不叠符号：概览卡与净资产显示单个负号', (tester) async {
    final controller = LedgerController(
      document: LedgerDocument.parse(
        '2026-01-01 open Expenses:Food\n'
        '2026-01-01 open Assets:Bank\n'
        '2026-01-01 open Income:Salary\n'
        '2026-01-02 * "午餐"\n'
        '  Expenses:Food  1280.00 CNY\n'
        '  Assets:Bank  -1280.00 CNY\n'
        '2026-02-03 * "工资"\n'
        '  Income:Salary  -20000.00 CNY\n'
        '  Assets:Bank  20000.00 CNY\n',
      ),
    );
    await tester.pumpWidget(MasterBeanApp(controller: controller));

    // 概览卡：1 月净支出 1280（负结余）→ -1,280.00 CNY，不得出现 --
    Finder overview(String text) => find.descendant(
        of: find.byType(SectionCard).first, matching: find.text(text));
    expect(overview('-35.00 CNY'), findsNothing);
    // 默认全部月份：净 +18,720
    expect(overview('+18,720.00 CNY'), findsOneWidget);
    // 切到 1 月（纯支出月）→ 负结余（支出与结余同值，共两处）
    await tester.tap(find.text('2026-01'));
    await tester.pumpAndSettle();
    expect(overview('-1,280.00 CNY'), findsNWidgets(2));
    expect(overview('--1,280.00 CNY'), findsNothing);

    // 报表净资产：1 月筛选同样只影响概览；全账本净资产 = 20000-1280 > 0
    await tester.tap(find.text('报表'));
    await tester.pumpAndSettle();
    expect(find.text('+18,720.00 CNY'), findsOneWidget);
    expect(find.textContaining('--'), findsNothing);
  });

  testWidgets('净资产为负时显示单个负号', (tester) async {
    final controller = LedgerController(
      document: LedgerDocument.parse(
        '2026-01-01 open Expenses:Food\n'
        '2026-01-01 open Assets:Bank\n'
        '2026-01-02 * "午餐"\n'
        '  Expenses:Food  35.00 CNY\n'
        '  Assets:Bank  -35.00 CNY\n',
      ),
    );
    await tester.pumpWidget(MasterBeanApp(controller: controller));

    await tester.tap(find.text('报表'));
    await tester.pumpAndSettle();
    expect(find.text('-35.00 CNY'), findsWidgets);
    expect(find.textContaining('--'), findsNothing);
  });

  testWidgets('关闭账户后不再出现在可选账户中', (tester) async {
    final controller = LedgerController()..newLedger();
    await tester.pumpWidget(MasterBeanApp(controller: controller));
    expect(controller.activeAccounts.length, 10);

    await tester.tap(find.text('账户'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('close_account_Assets:Cash')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('close_account_confirm')));
    await tester.pumpAndSettle();

    expect(controller.activeAccounts.length, 9);
    expect(controller.activeAccounts.map((a) => a.account),
        isNot(contains('Assets:Cash')));
    expect(controller.doc.toText(), contains('close Assets:Cash'));
    // 已关闭账户排在列表末尾，滚动到底再断言
    await tester.fling(find.byType(ListView), const Offset(0, -2000), 2000);
    await tester.pumpAndSettle();
    expect(find.text('已关闭'), findsOneWidget);
  });

  testWidgets('编辑账户：修改账户名级联更新历史交易', (tester) async {
    final controller = LedgerController(
      document: LedgerDocument.parse(
        '2026-01-01 open Assets:Bank CNY\n'
        '2026-01-01 open Expenses:Food\n'
        '2026-01-02 * "午餐"\n'
        '  Expenses:Food  35.00 CNY\n'
        '  Assets:Bank  -35.00 CNY\n',
      ),
    );
    await tester.pumpWidget(MasterBeanApp(controller: controller));

    await tester.tap(find.text('账户'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('edit_account_Assets:Bank')));
    await tester.pumpAndSettle();

    await tester.enterText(
        find.byKey(const Key('edit_account_name')), 'Assets:Bank:CMB');
    await tester.enterText(
        find.byKey(const Key('edit_account_alias')), '招行储蓄卡');
    await tester.tap(find.byKey(const Key('edit_account_submit')));
    await tester.pumpAndSettle();

    expect(controller.accounts.first.account, 'Assets:Bank:CMB');
    expect(controller.accounts.first.name, '招行储蓄卡');
    expect(controller.doc.transactions.single.txn.postings.last.account,
        'Assets:Bank:CMB');
  });

  testWidgets('账户页：按组展示并显示各账户余额', (tester) async {
    final controller = LedgerController(
      document: LedgerDocument.parse(
        '2026-01-01 open Assets:Bank CNY\n'
        '  name: "银行卡"\n'
        '2026-01-01 open Expenses:Food\n'
        '  name: "餐饮"\n'
        '2026-01-01 open Equity:Opening-Balances\n'
        '2026-01-01 * "期初"\n'
        '  Assets:Bank  10000 CNY\n'
        '  Equity:Opening-Balances  -10000 CNY\n'
        '2026-01-02 * "午餐"\n'
        '  Expenses:Food  35 CNY\n'
        '  Assets:Bank  -35 CNY\n',
      ),
    );
    await tester.pumpWidget(MasterBeanApp(controller: controller));

    await tester.tap(find.text('账户'));
    await tester.pumpAndSettle();

    // 分组表头
    expect(find.text('资产'), findsOneWidget);
    expect(find.text('权益'), findsOneWidget);
    expect(find.text('支出'), findsOneWidget);
    // 别名/账户路径两行展示
    expect(find.text('银行卡（Assets:Bank）'), findsOneWidget);
    expect(find.text('Assets:Bank'), findsOneWidget);
    // 余额：银行 9965、期初 -10,000、餐饮 35（列表懒加载，逐屏断言先滚动）
    expect(find.text('9,965.00 CNY'), findsOneWidget);
    await tester.fling(find.byType(ListView), const Offset(0, -600), 2000);
    await tester.pumpAndSettle();
    expect(find.text('-10,000.00 CNY'), findsOneWidget);
    expect(find.text('35.00 CNY'), findsOneWidget);
  });

  testWidgets('响应式外壳：手机用底部导航，桌面用侧边导航，文件操作收纳进菜单',
      (tester) async {
    final controller = LedgerController()..newLedger();
    await tester.pumpWidget(MasterBeanApp(controller: controller));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    // 手机宽度：底部导航，无侧边栏
    await tester.binding.setSurfaceSize(const Size(360, 800));
    await tester.pumpAndSettle();
    expect(find.byType(NavigationBar), findsOneWidget);
    expect(find.byType(NavigationRail), findsNothing);

    // 桌宽宽度：侧边导航，无底部栏
    await tester.binding.setSurfaceSize(const Size(1200, 800));
    await tester.pumpAndSettle();
    expect(find.byType(NavigationRail), findsOneWidget);
    expect(find.byType(NavigationBar), findsNothing);

    // 文件操作收纳进溢出菜单（不再平铺 5 个图标）
    await tester.tap(find.byKey(const Key('ledger_menu')));
    await tester.pumpAndSettle();
    for (final label in ['新建账本', '打开账本', '保存', '另存为']) {
      expect(find.text(label), findsOneWidget, reason: label);
    }
    await tester.tap(find.byKey(const Key('save_ledger')));
    await tester.pumpAndSettle();
    expect(find.text('新建账本'), findsNothing);
  });

  testWidgets('紧凑屏记账：全屏编辑器 + hero金额联动 + 实时平衡徽标',
      (tester) async {
    final controller = LedgerController()..newLedger();
    await tester.pumpWidget(MasterBeanApp(controller: controller));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.binding.setSurfaceSize(const Size(360, 800));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('add_txn')));
    await tester.pumpAndSettle();

    // 紧凑屏 = 全屏页：关闭按钮与底部操作栏（而非对话框）
    expect(find.byKey(const Key('editor_close')), findsOneWidget);
    expect(find.byKey(const Key('editor_cancel')), findsOneWidget);

    // hero 金额双向联动到第一行分录
    await tester.enterText(find.byKey(const Key('editor_amount_top')), '35');
    await tester.pumpAndSettle();
    expect(
        tester
            .widget<TextField>(find.byKey(const Key('editor_amount_0')))
            .controller!
            .text,
        '35');

    // 日期：日历选择器可打开
    await ensureVisible(tester, find.byKey(const Key('editor_date_pick')));
    await tester.tap(find.byKey(const Key('editor_date_pick')));
    await tester.pumpAndSettle();
    expect(find.byType(CalendarDatePicker), findsOneWidget);
    // 点遮罩关闭（对话框按钮在测试视口外时更稳）
    await tester.tapAt(const Offset(4, 4));
    await tester.pumpAndSettle();
    expect(find.byType(CalendarDatePicker), findsNothing);

    // 分录账户 1：餐饮
    await ensureVisible(tester, find.byKey(const Key('editor_narration')));
    await tester.enterText(find.byKey(const Key('editor_narration')), '午餐');
    await ensureVisible(tester, find.byKey(const Key('editor_account_0')));
    await tester.tap(find.byKey(const Key('editor_account_0')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('餐饮（Expenses:Food）').last);
    await tester.pumpAndSettle();

    // 账户 2 留空 → 「自动平衡」；填入 40 → 差额 5；改 35 → 已平衡
    await ensureVisible(tester, find.byKey(const Key('editor_account_1')));
    await tester.tap(find.byKey(const Key('editor_account_1')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('银行卡（Assets:Bank）').last);
    await tester.pumpAndSettle();
    expect(find.text('自动平衡'), findsOneWidget);

    await ensureVisible(tester, find.byKey(const Key('editor_amount_1')));
    await tester.enterText(find.byKey(const Key('editor_amount_1')), '40');
    await tester.pumpAndSettle();
    expect(find.text('差额 75.00 CNY'), findsOneWidget);

    await tester.enterText(find.byKey(const Key('editor_amount_1')), '-35');
    await tester.pumpAndSettle();
    expect(find.text('已平衡'), findsOneWidget);

    await ensureVisible(tester, find.byKey(const Key('editor_submit')));
    await tester.tap(find.byKey(const Key('editor_submit')));
    await tester.pumpAndSettle();
    // 回到交易页（全屏页关闭），交易已写入
    expect(find.byKey(const Key('editor_close')), findsNothing);
    expect(controller.doc.transactions, hasLength(1));
    expect(checkBalance(controller.doc.transactions.single.txn).balanced,
        isTrue);
  });

  testWidgets('设置页可开关日志并立即生效', (tester) async {
    final tmp = Directory.systemTemp.createTempSync('master_bean_log_ui');
    final oldLlmPath = LlmConfig.configPathOverride;
    final oldLogPath = LogConfig.configPathOverride;
    final oldLogDir = LogConfig.directoryOverride;
    LlmConfig.configPathOverride = '${tmp.path}/config.json';
    LogConfig.configPathOverride = '${tmp.path}/logging.json';
    LogConfig.directoryOverride = '${tmp.path}/logs';
    AppLogger.instance.configure(enabled: false);
    addTearDown(() {
      LlmConfig.configPathOverride = oldLlmPath;
      LogConfig.configPathOverride = oldLogPath;
      LogConfig.directoryOverride = oldLogDir;
      AppLogger.instance.configure(enabled: false);
      tmp.deleteSync(recursive: true);
    });

    final controller = LedgerController()..newLedger();
    await tester.pumpWidget(MasterBeanApp(controller: controller));
    await tester.tap(find.byKey(const Key('settings')));
    await tester.pumpAndSettle();

    expect(AppLogger.instance.enabled, isFalse);
    await ensureVisible(tester, find.byKey(const Key('logging_enabled')));
    await tester.tap(find.byKey(const Key('logging_enabled')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('llm_settings_save')));
    await tester.pumpAndSettle();

    expect(AppLogger.instance.enabled, isTrue);
    final logConfigFile = File('${tmp.path}/logging.json');
    expect(logConfigFile.existsSync(), isTrue);
    expect(logConfigFile.readAsStringSync(), contains('"enabled": true'));
  });

  testWidgets('一句话记账：LLM 草稿预填编辑器并保存', (tester) async {
    final controller = LedgerController()..newLedger();
    final draft = Transaction(
      date: '2026-12-04',
      narration: '午饭',
      postings: [
        Posting('Expenses:Food', Amount(Decimal.parse('35'), 'CNY')),
        const Posting('Assets:Bank'),
      ],
    );
    String? receivedInput;
    await tester.pumpWidget(MasterBeanApp(
      controller: controller,
      llmParser: (input) async {
        receivedInput = input;
        return draft;
      },
    ));

    await tester.tap(find.byKey(const Key('ai_entry')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('llm_input')), '午饭 35 元');
    await tester.tap(find.byKey(const Key('llm_generate')));
    await tester.pumpAndSettle();

    expect(receivedInput, '午饭 35 元');
    // 自动打开编辑器并预填
    final narration = tester.widget<TextField>(
        find.byKey(const Key('editor_narration')));
    expect(narration.controller!.text, '午饭');

    await tester.tap(find.byKey(const Key('editor_submit')));
    await tester.pumpAndSettle();

    expect(controller.doc.transactions, hasLength(1));
    final txn = controller.doc.transactions.single.txn;
    expect(txn.narration, '午饭');
    expect(checkBalance(txn).balanced, isTrue);
    expect(txn.postings.last.amount.toString(), '-35.00 CNY');
  });
}
