import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:master_bean/ledger_controller.dart';
import 'package:master_bean/main.dart';
import 'package:master_bean/ui/ledger_home_page.dart';
import 'package:master_bean/ui/settings_page.dart';
import 'package:master_bean/ui/widgets/section_card.dart';
import 'package:master_bean_core/master_bean_core.dart';

void main() {
  /// 编辑器字段可能在对话框滚动区内，先滚动到可见再操作。
  Future<void> ensureVisible(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
  }

  Future<void> selectAccountOption(
    WidgetTester tester,
    Key dropdownKey,
    String label,
  ) async {
    await ensureVisible(tester, find.byKey(dropdownKey));
    await tester.tap(find.byKey(dropdownKey));
    await tester.pumpAndSettle();
    await tester.tap(find.text(label).last);
    await tester.pumpAndSettle();
  }

  /// 交易页工具条面板（概览/搜索/时间筛选）默认收起，测试按需展开。
  Future<void> openTxnPanel(WidgetTester tester, String key) async {
    await tester.tap(find.byKey(Key(key)));
    await tester.pumpAndSettle();
  }

  /// ISO 日期（YYYY-MM-DD），便于按「当前月」构造账本。
  String isoDate(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-'
      '${d.month.toString().padLeft(2, '0')}-'
      '${d.day.toString().padLeft(2, '0')}';

  /// 当前自然月 key（YYYY-MM）。
  String monthKeyOf(DateTime d) => isoDate(d).substring(0, 7);

  /// 英文月份名（日期选择器语义标签用，测试默认 en_US 本地化）。
  const monthNamesEn = [
    'January',
    'February',
    'March',
    'April',
    'May',
    'June',
    'July',
    'August',
    'September',
    'October',
    'November',
    'December',
  ];

  /// 日期区间选择器中「当月 d 日」的单元格（按语义标签定位，避免相邻月份干扰）。
  ///
  /// 同时兼容中文与英文 Material 本地化的完整日期格式。
  Finder dayCell(WidgetTester tester, int day) {
    final now = DateTime.now();
    return find.bySemanticsLabel(
      RegExp(
        '^$day, (?:[A-Za-z]+, '
        '${monthNamesEn[now.month - 1]} $day, ${now.year}'
        '|${now.year}年${now.month}月$day日)',
      ),
    );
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
    await tester.pumpWidget(MasterBeanApp(locale: const Locale('zh'), controller: controller));
    expect(controller.accounts, hasLength(10));

    await tester.tap(find.byKey(const Key('add_txn')));
    await tester.pumpAndSettle();

    await ensureVisible(tester, find.byKey(const Key('editor_narration')));
    await tester.enterText(find.byKey(const Key('editor_narration')), '午餐');

    // 账户 1：下拉选择 餐饮（Expenses:Food）
    await ensureVisible(tester, find.byKey(const Key('editor_account_0')));
    await tester.tap(find.byKey(const Key('editor_account_0')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const Key('account_picker_search')),
      '餐饮',
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('餐饮（Expenses:Food）'));
    await tester.pumpAndSettle();
    await ensureVisible(tester, find.byKey(const Key('editor_amount_0')));
    await tester.enterText(find.byKey(const Key('editor_amount_0')), '35');

    // 账户 2：下拉选择 银行卡（Assets:Bank），金额留空自动平衡
    await ensureVisible(tester, find.byKey(const Key('editor_account_1')));
    await tester.tap(find.byKey(const Key('editor_account_1')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const Key('account_picker_search')),
      '银行卡',
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('银行卡（Assets:Bank）'));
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

  testWidgets('交易编辑器拒绝非法币种并保留表单内容', (tester) async {
    final controller = LedgerController()..newLedger();
    await tester.pumpWidget(MasterBeanApp(locale: const Locale('zh'), controller: controller));

    await tester.tap(find.byKey(const Key('add_txn')));
    await tester.pumpAndSettle();

    await ensureVisible(tester, find.byKey(const Key('editor_narration')));
    await tester.enterText(find.byKey(const Key('editor_narration')), '午餐');

    await ensureVisible(tester, find.byKey(const Key('editor_account_0')));
    await tester.tap(find.byKey(const Key('editor_account_0')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const Key('account_picker_search')),
      '餐饮',
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('餐饮（Expenses:Food）'));
    await tester.pumpAndSettle();
    await ensureVisible(tester, find.byKey(const Key('editor_amount_0')));
    await tester.enterText(find.byKey(const Key('editor_amount_0')), '35');
    await ensureVisible(tester, find.byKey(const Key('editor_currency_0')));
    await tester.enterText(find.byKey(const Key('editor_currency_0')), 'cny');

    await ensureVisible(tester, find.byKey(const Key('editor_account_1')));
    await tester.tap(find.byKey(const Key('editor_account_1')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const Key('account_picker_search')),
      '银行卡',
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('银行卡（Assets:Bank）'));
    await tester.pumpAndSettle();

    await ensureVisible(tester, find.byKey(const Key('editor_submit')));
    await tester.tap(find.byKey(const Key('editor_submit')));
    await tester.pumpAndSettle();

    // 未写入账本，编辑器仍打开，表单内容与错误提示均保留
    expect(controller.doc.transactions, isEmpty);
    expect(find.byKey(const Key('editor_submit')), findsOneWidget);
    expect(find.textContaining('非法金额币种'), findsOneWidget);
    expect(
      tester
          .widget<TextField>(find.byKey(const Key('editor_narration')))
          .controller!
          .text,
      '午餐',
    );
    expect(
      tester
          .widget<TextField>(find.byKey(const Key('editor_currency_0')))
          .controller!
          .text,
      'cny',
    );

    // 修正币种后可正常入账，重新解析不是 complex
    await tester.enterText(find.byKey(const Key('editor_currency_0')), 'CNY');
    await ensureVisible(tester, find.byKey(const Key('editor_submit')));
    await tester.tap(find.byKey(const Key('editor_submit')));
    await tester.pumpAndSettle();

    expect(controller.doc.transactions, hasLength(1));
    expect(controller.doc.transactions.single.hasComplexPostings, isFalse);
    final reparsed = LedgerDocument.parse(controller.doc.toText());
    expect(reparsed.transactions.single.hasComplexPostings, isFalse);
  });

  testWidgets('交易编辑器拒绝提交少于两条分录的空交易', (tester) async {
    final controller = LedgerController()..newLedger();
    await tester.pumpWidget(MasterBeanApp(locale: const Locale('zh'), controller: controller));

    await tester.tap(find.byKey(const Key('add_txn')));
    await tester.pumpAndSettle();

    await ensureVisible(tester, find.byKey(const Key('editor_narration')));
    await tester.enterText(find.byKey(const Key('editor_narration')), '午餐');

    // 不选择任何账户，直接入账：应被拒绝并给出提示，账本不新增空交易。
    await ensureVisible(tester, find.byKey(const Key('editor_submit')));
    await tester.tap(find.byKey(const Key('editor_submit')));
    await tester.pumpAndSettle();

    expect(controller.doc.transactions, isEmpty);
    expect(find.byKey(const Key('editor_submit')), findsOneWidget);
    expect(find.textContaining('请至少选择两条分录'), findsOneWidget);

    // 补充第二行账户后可正常入账，验证正常交易不受影响。
    await tester.tap(find.byKey(const Key('editor_account_0')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const Key('account_picker_search')),
      '餐饮',
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('餐饮（Expenses:Food）'));
    await tester.pumpAndSettle();
    await ensureVisible(tester, find.byKey(const Key('editor_amount_0')));
    await tester.enterText(find.byKey(const Key('editor_amount_0')), '35');

    await tester.tap(find.byKey(const Key('editor_account_1')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const Key('account_picker_search')),
      '银行卡',
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('银行卡（Assets:Bank）'));
    await tester.pumpAndSettle();

    await ensureVisible(tester, find.byKey(const Key('editor_submit')));
    await tester.tap(find.byKey(const Key('editor_submit')));
    await tester.pumpAndSettle();

    expect(controller.doc.transactions, hasLength(1));
    expect(
      checkBalance(controller.doc.transactions.single.txn).balanced,
      isTrue,
    );
  });

  testWidgets('账户页展示 open 账户与关闭标记', (tester) async {
    final controller = LedgerController(
      document: LedgerDocument.parse(
        '2026-01-01 open Assets:Bank:ICBC CNY\n'
        '2026-01-01 open Expenses:Old\n'
        '2026-06-01 close Expenses:Old\n',
      ),
    );
    await tester.pumpWidget(MasterBeanApp(locale: const Locale('zh'), controller: controller));

    await tester.tap(find.text('账户'));
    await tester.pumpAndSettle();

    expect(find.text('Assets:Bank:ICBC'), findsOneWidget);
    expect(find.text('Expenses:Old'), findsOneWidget);
    expect(find.text('已关闭'), findsOneWidget);
  });

  testWidgets('交易、账户、投资的右下角按钮使用一致的切换动画', (tester) async {
    final controller = LedgerController()..newLedger();
    await tester.pumpWidget(MasterBeanApp(locale: const Locale('zh'), controller: controller));
    await tester.pumpAndSettle();

    Future<void> expectSameFabTransition(String tab, Key buttonKey) async {
      await tester.tap(find.text(tab));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      // Scaffold 对按钮组使用 ScaleTransition + RotationTransition；账户页不能
      // 因为直接返回 FloatingActionButton.extended 而单独走扩展 FAB 动画。
      expect(
        find.ancestor(
          of: find.byKey(buttonKey),
          matching: find.byType(RotationTransition),
        ),
        findsOneWidget,
      );
      await tester.pumpAndSettle();
    }

    await expectSameFabTransition('账户', const Key('add_account'));
    await expectSameFabTransition('投资', const Key('buy_investment'));
    await expectSameFabTransition('交易', const Key('add_txn'));
  });

  testWidgets('添加自定义账户后出现在账户列表', (tester) async {
    final controller = LedgerController()..newLedger();
    await tester.pumpWidget(MasterBeanApp(locale: const Locale('zh'), controller: controller));

    await tester.tap(find.text('账户'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('add_account')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('account_add_normal')));
    await tester.pumpAndSettle();

    // 一级选择支出，二级选择自定义 Books；完整路径由控件生成。
    await selectAccountOption(
      tester,
      const Key('account_root'),
      '支出（Expenses）',
    );
    await selectAccountOption(tester, const Key('account_second'), '自定义…');
    await tester.enterText(
      find.byKey(const Key('account_second_custom')),
      'Books',
    );
    await ensureVisible(tester, find.byKey(const Key('account_submit')));
    await tester.tap(find.byKey(const Key('account_submit')));
    await tester.pumpAndSettle();

    expect(
      controller.activeAccounts.map((a) => a.account),
      contains('Expenses:Books'),
    );
    // 新账户在列表末尾，需滚动使其被 ListView 构建
    await tester.fling(find.byType(ListView), const Offset(0, -800), 2000);
    await tester.pumpAndSettle();
    expect(find.text('Expenses:Books'), findsOneWidget);
    // 账本中包含对应 open 指令
    expect(controller.doc.toText(), contains('open Expenses:Books CNY'));
  });

  testWidgets('添加账户可指定开户日期与中文备注名称', (tester) async {
    final controller = LedgerController();
    await tester.pumpWidget(MasterBeanApp(locale: const Locale('zh'), controller: controller));

    await tester.tap(find.text('账户'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('add_account')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('account_add_normal')));
    await tester.pumpAndSettle();

    // 选择负债 → 信用卡，再添加三级机构代码。
    await selectAccountOption(
      tester,
      const Key('account_root'),
      '负债（Liabilities）',
    );
    await selectAccountOption(
      tester,
      const Key('account_second'),
      '信用卡（CreditCard）',
    );
    await tester.tap(find.byKey(const Key('account_add_segment')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('account_segment_3')), 'CMB');
    await tester.enterText(find.byKey(const Key('account_name')), '招行信用卡');
    await tester.enterText(find.byKey(const Key('account_date')), '2024-05-01');
    await ensureVisible(tester, find.byKey(const Key('account_submit')));
    await tester.tap(find.byKey(const Key('account_submit')));
    await tester.pumpAndSettle();

    final open = controller.accounts.single;
    expect(open.account, 'Liabilities:CreditCard:CMB');
    expect(open.date, '2024-05-01');
    expect(open.name, '招行信用卡');
    expect(
      controller.doc.toText(),
      contains('2024-05-01 open Liabilities:CreditCard:CMB CNY'),
    );
    expect(controller.doc.toText(), contains('name: "招行信用卡"'));
    expect(find.text('招行信用卡（Liabilities:CreditCard:CMB）'), findsOneWidget);
  });

  testWidgets('编辑交易：预填并保存修改', (tester) async {
    final controller = LedgerController()..newLedger();
    await tester.pumpWidget(MasterBeanApp(locale: const Locale('zh'), controller: controller));

    // 先记一笔
    await tester.tap(find.byKey(const Key('add_txn')));
    await tester.pumpAndSettle();
    await ensureVisible(tester, find.byKey(const Key('editor_narration')));
    await tester.enterText(find.byKey(const Key('editor_narration')), '午餐');
    await tester.tap(find.byKey(const Key('editor_account_0')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const Key('account_picker_search')),
      '餐饮',
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('餐饮（Expenses:Food）'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('editor_amount_0')), '35');
    await tester.tap(find.byKey(const Key('editor_account_1')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const Key('account_picker_search')),
      '银行卡',
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('银行卡（Assets:Bank）'));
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
      find.byKey(const Key('editor_narration')),
    );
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
    await tester.pumpWidget(MasterBeanApp(locale: const Locale('zh'), controller: controller));
    // 时间筛选默认当前自然月：先展开面板切到全部月份
    await openTxnPanel(tester, 'txn_toggle_month');
    await tester.tap(find.byKey(const Key('txn_month_all')));
    await tester.pumpAndSettle();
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
    await tester.pumpWidget(MasterBeanApp(locale: const Locale('zh'), controller: controller));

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

  testWidgets('交易筛选：按月份、关键词与账户中文别名', (tester) async {
    final controller = LedgerController(
      document: LedgerDocument.parse(
        '2026-01-01 open Expenses:Food\n'
        '  name: "餐饮"\n'
        '2026-01-01 open Expenses:Transport\n'
        '  name: "地铁卡"\n'
        '2026-01-01 open Assets:Bank\n'
        '2026-01-02 * "午餐"\n'
        '  Expenses:Food  35.00 CNY\n'
        '  Assets:Bank  -35.00 CNY\n'
        '2026-02-03 * "地铁"\n'
        '  Expenses:Transport  5.00 CNY\n'
        '  Assets:Bank  -5.00 CNY\n',
      ),
    );
    await tester.pumpWidget(MasterBeanApp(locale: const Locale('zh'), controller: controller));
    // 搜索框自身也匹配文本，断言一律限定在交易列表内
    Finder txnRow(String text) =>
        find.descendant(of: find.byType(ListView), matching: find.text(text));

    // 时间筛选默认当前自然月（无数据）：展开面板切到全部月份
    await openTxnPanel(tester, 'txn_toggle_month');
    await tester.tap(find.byKey(const Key('txn_month_all')));
    await tester.pumpAndSettle();
    expect(txnRow('午餐'), findsOneWidget);
    expect(txnRow('地铁'), findsOneWidget);

    // 月份筛选：2026-02 只剩地铁（面板已展开，chips 常驻）
    await tester.tap(find.byKey(const Key('txn_month_2026-02')));
    await tester.pumpAndSettle();
    expect(txnRow('地铁'), findsOneWidget);
    expect(txnRow('午餐'), findsNothing);

    // 关键词搜索：回到全部月份后展开搜索框搜"午餐"
    await tester.tap(find.byKey(const Key('txn_month_all')));
    await tester.pumpAndSettle();
    await openTxnPanel(tester, 'txn_toggle_search');
    await tester.enterText(find.byKey(const Key('txn_search')), '午餐');
    await tester.pumpAndSettle();
    expect(txnRow('午餐'), findsOneWidget);
    expect(txnRow('地铁'), findsNothing);

    // 账户中文别名搜索：餐饮 → 午餐（仍支持账户路径搜索）
    await tester.enterText(find.byKey(const Key('txn_search')), '餐饮');
    await tester.pumpAndSettle();
    expect(txnRow('午餐'), findsOneWidget);
    expect(txnRow('地铁'), findsNothing);
    await tester.enterText(
      find.byKey(const Key('txn_search')),
      'Expenses:Transport',
    );
    await tester.pumpAndSettle();
    expect(txnRow('午餐'), findsNothing);
    expect(txnRow('地铁'), findsOneWidget);

    // 无结果提示
    await tester.enterText(find.byKey(const Key('txn_search')), '不存在');
    await tester.pumpAndSettle();
    expect(find.text('没有符合筛选条件的交易'), findsOneWidget);
  });

  testWidgets('交易筛选：账户下拉精确匹配账户路径，不做关键字匹配', (tester) async {
    tester.view.physicalSize = const Size(375, 812);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final controller = LedgerController(
      document: LedgerDocument.parse(
        '2026-01-01 open Expenses:Food\n'
        '  name: "餐饮"\n'
        '2026-01-01 open Expenses:Food:Snacks\n'
        '  name: "零食"\n'
        '2026-01-01 open Assets:Bank\n'
        '  name: "银行卡"\n'
        '2026-01-02 * "午餐"\n'
        '  Expenses:Food  35.00 CNY\n'
        '  Assets:Bank  -35.00 CNY\n'
        '2026-01-03 * "薯片"\n'
        '  Expenses:Food:Snacks  8.00 CNY\n'
        '  Assets:Bank  -8.00 CNY\n',
      ),
    );
    await tester.pumpWidget(MasterBeanApp(locale: const Locale('zh'), controller: controller));
    Finder txnRow(String text) =>
        find.descendant(of: find.byType(ListView), matching: find.text(text));

    // 时间筛选默认当前月；切到全部月份后两笔交易都可见。
    await openTxnPanel(tester, 'txn_toggle_month');
    await tester.tap(find.byKey(const Key('txn_month_all')));
    await tester.pumpAndSettle();
    expect(txnRow('午餐'), findsOneWidget);
    expect(txnRow('薯片'), findsOneWidget);

    // 选择「餐饮（Expenses:Food）」：只保留分录账户完全匹配的记录，
    // 不会像关键字搜索那样命中 Expenses:Food:Snacks。
    await openTxnPanel(tester, 'txn_toggle_account');
    expect(find.byKey(const Key('txn_account_filter')), findsOneWidget);
    await tester.tap(find.byKey(const Key('txn_account_filter')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const Key('account_picker_search')),
      '餐饮',
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('餐饮（Expenses:Food）'));
    await tester.pumpAndSettle();
    expect(txnRow('午餐'), findsOneWidget);
    expect(txnRow('薯片'), findsNothing);

    // 收起面板后账户筛选仍生效。
    await openTxnPanel(tester, 'txn_toggle_account');
    expect(find.byKey(const Key('txn_account_filter')), findsNothing);
    expect(txnRow('午餐'), findsOneWidget);
    expect(txnRow('薯片'), findsNothing);

    // 选择「全部账户」清除筛选。
    await openTxnPanel(tester, 'txn_toggle_account');
    await tester.tap(find.byKey(const Key('txn_account_filter')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('全部账户').last);
    await tester.pumpAndSettle();
    expect(txnRow('午餐'), findsOneWidget);
    expect(txnRow('薯片'), findsOneWidget);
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
    await tester.pumpWidget(MasterBeanApp(locale: const Locale('zh'), controller: controller));

    // 概览卡默认收起：先切到全部月份，再展开概览卡
    await openTxnPanel(tester, 'txn_toggle_month');
    await tester.tap(find.byKey(const Key('txn_month_all')));
    await tester.pumpAndSettle();
    await openTxnPanel(tester, 'txn_toggle_overview');

    // 概览卡（页面第一张 SectionCard）：支出/收入/结余
    Finder overview(String text) => find.descendant(
      of: find.byType(SectionCard).first,
      matching: find.text(text),
    );
    expect(overview('支出'), findsOneWidget);
    expect(overview('收入'), findsOneWidget);
    expect(overview('结余'), findsOneWidget);
    expect(overview('-35.00 CNY'), findsOneWidget);
    expect(overview('+12,000.00 CNY'), findsOneWidget);
    expect(overview('+11,965.00 CNY'), findsOneWidget);

    // 筛选到 2026-01 月份后概览联动（该账本全部交易均在 1 月）
    await openTxnPanel(tester, 'txn_toggle_month');
    await tester.tap(find.byKey(const Key('txn_month_2026-01')));
    await tester.pumpAndSettle();
    await openTxnPanel(tester, 'txn_toggle_overview');
    expect(overview('+11,965.00 CNY'), findsOneWidget);
  });

  testWidgets('多币种正负混合时各币种保留自己的金额方向', (tester) async {
    final controller = LedgerController(
      document: LedgerDocument.parse(
        '2026-01-02 * "人民币支出"\n'
        '  Expenses:Food  100 CNY\n'
        '  Assets:Bank  -100 CNY\n'
        '2026-01-03 * "美元支出"\n'
        '  Expenses:Food  50 USD\n'
        '  Assets:Cash  -50 USD\n'
        '2026-01-04 * "美元净退款"\n'
        '  Expenses:Food  -100 USD\n'
        '  Assets:Cash  100 USD\n',
      ),
    );
    await tester.pumpWidget(MasterBeanApp(locale: const Locale('zh'), controller: controller));
    await openTxnPanel(tester, 'txn_toggle_month');
    await tester.tap(find.byKey(const Key('txn_month_all')));
    await tester.pumpAndSettle();
    await openTxnPanel(tester, 'txn_toggle_overview');

    // 支出：CNY +100、USD -50；结余/净资产：CNY -100、USD +50。
    expect(find.text('100.00 CNY · -50.00 USD'), findsOneWidget);
    expect(find.text('-100.00 CNY · 50.00 USD'), findsOneWidget);
    expect(find.textContaining('--'), findsNothing);

    await tester.tap(find.text('报表'));
    await tester.pumpAndSettle();
    expect(
      find.descendant(
        of: find.byType(SectionCard).first,
        matching: find.text('-100.00 CNY · 50.00 USD'),
      ),
      findsOneWidget,
    );

    await tester.tap(find.text('收支'));
    await tester.pumpAndSettle();
    // 同一账户的明细与支出合计均保留各币种原始方向。
    expect(find.text('100.00 CNY · -50.00 USD'), findsNWidgets(2));
    expect(find.textContaining('--'), findsNothing);
    expect(find.textContaining('+-'), findsNothing);
  });

  testWidgets('退款与收入红冲在列表和报表中显示正确资金方向', (tester) async {
    final controller = LedgerController(
      document: LedgerDocument.parse(
        '2026-01-01 open Expenses:Food\n'
        '2026-01-01 open Income:Salary\n'
        '2026-01-01 open Assets:Bank\n'
        '2026-01-02 * "消费"\n'
        '  Expenses:Food  10.00 CNY\n'
        '  Assets:Bank  -10.00 CNY\n'
        '2026-01-03 * "退款"\n'
        // 资产行故意放在最前，确保列表不是照抄第一行金额。
        '  Assets:Bank  20.00 CNY\n'
        '  Expenses:Food  -20.00 CNY\n'
        '2026-01-04 * "工资"\n'
        '  Income:Salary  -1000.00 CNY\n'
        '  Assets:Bank  1000.00 CNY\n'
        '2026-01-05 * "工资红冲"\n'
        '  Income:Salary  200.00 CNY\n'
        '  Assets:Bank  -200.00 CNY\n',
      ),
    );
    await tester.pumpWidget(MasterBeanApp(locale: const Locale('zh'), controller: controller));

    await openTxnPanel(tester, 'txn_toggle_month');
    await tester.tap(find.byKey(const Key('txn_month_all')));
    await tester.pumpAndSettle();

    Finder txnRow(String text) =>
        find.descendant(of: find.byType(ListView), matching: find.text(text));
    expect(txnRow('+20.00 CNY'), findsOneWidget);
    expect(txnRow('+1,000.00 CNY'), findsOneWidget);
    expect(txnRow('-200.00 CNY'), findsOneWidget);
    // 最早一笔可能被 ListView 懒加载移出屏幕，滚动后再验证普通支出。
    await tester.fling(find.byType(ListView), const Offset(0, -600), 1000);
    await tester.pumpAndSettle();
    expect(txnRow('-10.00 CNY'), findsOneWidget);

    await openTxnPanel(tester, 'txn_toggle_overview');
    Finder overview(String text) => find.descendant(
      of: find.byType(SectionCard).first,
      matching: find.text(text),
    );
    // 支出 10 - 退款 20 = 净退款 10；收入 1000 - 红冲 200 = 800。
    expect(overview('+10.00 CNY'), findsOneWidget);
    expect(overview('+800.00 CNY'), findsOneWidget);
    expect(overview('+810.00 CNY'), findsOneWidget);
    expect(find.textContaining('--'), findsNothing);

    // 报表页「收支」合计也使用相同口径，净退款不能出现双负号。
    await tester.tap(find.text('报表'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('收支'));
    await tester.pumpAndSettle();
    final reportCards = find.byType(SectionCard);
    expect(
      find.descendant(of: reportCards.first, matching: find.text('+10.00 CNY')),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: reportCards.at(1),
        matching: find.text('+800.00 CNY'),
      ),
      findsOneWidget, // 只有合计带符号，明细为 800.00 CNY
    );
    expect(find.textContaining('--'), findsNothing);
    expect(find.textContaining('+-'), findsNothing);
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
    await tester.pumpWidget(MasterBeanApp(locale: const Locale('zh'), controller: controller));

    // 概览卡默认收起：先切到全部月份，再展开概览卡
    await openTxnPanel(tester, 'txn_toggle_month');
    await tester.tap(find.byKey(const Key('txn_month_all')));
    await tester.pumpAndSettle();
    await openTxnPanel(tester, 'txn_toggle_overview');

    // 概览卡：1 月净支出 1280（负结余）→ -1,280.00 CNY，不得出现 --
    Finder overview(String text) => find.descendant(
      of: find.byType(SectionCard).first,
      matching: find.text(text),
    );
    expect(overview('-35.00 CNY'), findsNothing);
    // 默认全部月份：净 +18,720
    expect(overview('+18,720.00 CNY'), findsOneWidget);
    // 切到 1 月（纯支出月）→ 负结余（支出与结余同值，共两处）
    await openTxnPanel(tester, 'txn_toggle_month');
    await tester.tap(find.byKey(const Key('txn_month_2026-01')));
    await tester.pumpAndSettle();
    await openTxnPanel(tester, 'txn_toggle_overview');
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
    await tester.pumpWidget(MasterBeanApp(locale: const Locale('zh'), controller: controller));

    await tester.tap(find.text('报表'));
    await tester.pumpAndSettle();
    expect(find.text('-35.00 CNY'), findsWidgets);
    expect(find.textContaining('--'), findsNothing);
  });

  testWidgets('关闭账户后不再出现在可选账户中', (tester) async {
    final controller = LedgerController()..newLedger();
    await tester.pumpWidget(MasterBeanApp(locale: const Locale('zh'), controller: controller));
    expect(controller.activeAccounts.length, 10);

    await tester.tap(find.text('账户'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('close_account_Assets:Cash')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('close_account_confirm')));
    await tester.pumpAndSettle();

    expect(controller.activeAccounts.length, 9);
    expect(
      controller.activeAccounts.map((a) => a.account),
      isNot(contains('Assets:Cash')),
    );
    expect(controller.doc.toText(), contains('close Assets:Cash'));
    // 已关闭账户排在列表末尾，滚动到底再断言
    await tester.fling(find.byType(ListView), const Offset(0, -2000), 2000);
    await tester.pumpAndSettle();
    expect(find.text('已关闭'), findsOneWidget);
  });

  testWidgets('已关闭账户可重新开启', (tester) async {
    final controller = LedgerController()..newLedger();
    await tester.pumpWidget(MasterBeanApp(locale: const Locale('zh'), controller: controller));

    await tester.tap(find.text('账户'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('close_account_Assets:Cash')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('close_account_confirm')));
    await tester.pumpAndSettle();
    expect(controller.activeAccounts.length, 9);

    // 已关闭账户排在列表末尾
    await tester.fling(find.byType(ListView), const Offset(0, -2000), 2000);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('reopen_account_Assets:Cash')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('reopen_account_confirm')));
    await tester.pumpAndSettle();

    expect(controller.activeAccounts.length, 10);
    expect(
      controller.activeAccounts.map((a) => a.account),
      contains('Assets:Cash'),
    );
    expect(controller.doc.toText(), isNot(contains('close Assets:Cash')));
    expect(find.text('已关闭'), findsNothing);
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
    await tester.pumpWidget(MasterBeanApp(locale: const Locale('zh'), controller: controller));

    await tester.tap(find.text('账户'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('edit_account_Assets:Bank')));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('edit_account_add_segment')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const Key('edit_account_segment_3')),
      'CMB',
    );
    await tester.enterText(
      find.byKey(const Key('edit_account_alias')),
      '招行储蓄卡',
    );
    await ensureVisible(tester, find.byKey(const Key('edit_account_submit')));
    await tester.tap(find.byKey(const Key('edit_account_submit')));
    await tester.pumpAndSettle();

    expect(controller.accounts.first.account, 'Assets:Bank:CMB');
    expect(controller.accounts.first.name, '招行储蓄卡');
    expect(
      controller.doc.transactions.single.txn.postings.last.account,
      'Assets:Bank:CMB',
    );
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
    await tester.pumpWidget(MasterBeanApp(locale: const Locale('zh'), controller: controller));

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

  testWidgets('紧凑屏账户页：行尾操作收纳进溢出菜单', (tester) async {
    final controller = LedgerController()..newLedger();
    await tester.pumpWidget(MasterBeanApp(locale: const Locale('zh'), controller: controller));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.binding.setSurfaceSize(const Size(360, 800));
    await tester.pumpAndSettle();

    await tester.tap(find.text('账户'));
    await tester.pumpAndSettle();

    // 紧凑屏不再平铺三个图标按钮，只保留单个溢出菜单入口
    expect(find.byKey(const Key('account_more_Assets:Cash')), findsOneWidget);
    expect(find.byKey(const Key('adjust_balance_Assets:Cash')), findsNothing);
    expect(find.byKey(const Key('edit_account_Assets:Cash')), findsNothing);
    expect(find.byKey(const Key('close_account_Assets:Cash')), findsNothing);

    await tester.tap(find.byKey(const Key('account_more_Assets:Cash')));
    await tester.pumpAndSettle();
    expect(find.text('设置初始金额'), findsOneWidget);
    expect(find.text('编辑账户'), findsOneWidget);
    expect(find.text('关闭账户'), findsOneWidget);

    // 菜单项仍执行原操作：打开编辑账户对话框
    await tester.tap(find.byKey(const Key('edit_account_Assets:Cash')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('edit_account_submit')), findsOneWidget);
  });

  testWidgets('响应式外壳：手机用底部导航，桌面用侧边导航，文件操作收纳进菜单', (tester) async {
    final controller = LedgerController()..newLedger();
    await tester.pumpWidget(MasterBeanApp(locale: const Locale('zh'), controller: controller));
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

  testWidgets('紧凑屏记账：全屏编辑器 + hero金额联动 + 实时平衡徽标', (tester) async {
    final controller = LedgerController()..newLedger();
    await tester.pumpWidget(MasterBeanApp(locale: const Locale('zh'), controller: controller));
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
      '35',
    );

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
    await tester.enterText(
      find.byKey(const Key('account_picker_search')),
      '餐饮',
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('餐饮（Expenses:Food）'));
    await tester.pumpAndSettle();

    // 账户 2 留空 → 「自动平衡」；填入 40 → 差额 5；改 35 → 已平衡
    await ensureVisible(tester, find.byKey(const Key('editor_account_1')));
    await tester.tap(find.byKey(const Key('editor_account_1')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const Key('account_picker_search')),
      '银行卡',
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('银行卡（Assets:Bank）'));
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
    expect(
      checkBalance(controller.doc.transactions.single.txn).balanced,
      isTrue,
    );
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
    await tester.pumpWidget(MasterBeanApp(locale: const Locale('zh'), controller: controller));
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

  testWidgets('设置页可打开日志查看器，查看并删除日志文件', (tester) async {
    final tmp = Directory.systemTemp.createTempSync('master_bean_log_view');
    final oldLogDir = LogConfig.directoryOverride;
    final logDir = '${tmp.path}/logs';
    LogConfig.directoryOverride = logDir;
    addTearDown(() {
      LogConfig.directoryOverride = oldLogDir;
      tmp.deleteSync(recursive: true);
    });

    // 预置两个日志文件（每天一个，JSON 行）。
    Directory(logDir).createSync(recursive: true);
    File('$logDir/mbean-2026-12-09.log').writeAsStringSync(
      '{"time":"2026-12-09T10:00:00","level":"info",'
      '"category":"ledger.open","data":{"path":"a.bean"}}\n',
    );
    File('$logDir/mbean-2026-12-10.log').writeAsStringSync(
      '{"time":"2026-12-10T11:30:00","level":"error",'
      '"category":"llm.error","error":"boom"}\n',
    );

    final controller = LedgerController()..newLedger();
    await tester.pumpWidget(MasterBeanApp(locale: const Locale('zh'), controller: controller));
    await tester.tap(find.byKey(const Key('settings')));
    await tester.pumpAndSettle();

    await ensureVisible(tester, find.byKey(const Key('open_log_viewer')));
    await tester.tap(find.byKey(const Key('open_log_viewer')));
    await tester.pumpAndSettle();

    // 列表含两个日志文件。
    expect(find.text('mbean-2026-12-10.log'), findsOneWidget);
    expect(find.text('mbean-2026-12-09.log'), findsOneWidget);

    // 打开 12-10，按行解析展示类别、级别、时间与数据。
    await tester.tap(find.byKey(const Key('log_file_mbean-2026-12-10.log')));
    await tester.pumpAndSettle();
    expect(find.text('llm.error'), findsOneWidget);
    expect(find.text('ERROR'), findsOneWidget);
    expect(find.text('11:30:00'), findsOneWidget);
    expect(find.byType(SelectableText), findsWidgets);

    // 删除该文件（详情页确认对话框），返回后列表只剩一个。
    await tester.tap(find.byKey(const Key('log_file_delete_detail')));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(TextButton, '删除'));
    await tester.pumpAndSettle();
    expect(File('$logDir/mbean-2026-12-10.log').existsSync(), isFalse);
    expect(find.text('mbean-2026-12-10.log'), findsNothing);
    expect(find.text('mbean-2026-12-09.log'), findsOneWidget);
  });

  testWidgets('设置页可关闭金额脱敏并持久化', (tester) async {
    final tmp = Directory.systemTemp.createTempSync('master_bean_mask_ui');
    final oldLlmPath = LlmConfig.configPathOverride;
    final path = '${tmp.path}/config.json';
    LlmConfig.configPathOverride = path;
    const LlmConfig(
      baseUrl: 'https://api.example.com/v1',
      apiKey: 'secret',
      model: 'test-model',
    ).save(path: path);
    addTearDown(() {
      LlmConfig.configPathOverride = oldLlmPath;
      tmp.deleteSync(recursive: true);
    });

    final controller = LedgerController()..newLedger();
    await tester.pumpWidget(MasterBeanApp(locale: const Locale('zh'), controller: controller));
    await tester.tap(find.byKey(const Key('settings')));
    await tester.pumpAndSettle();

    final maskSwitch = find.byKey(const Key('llm_mask_amounts'));
    await ensureVisible(tester, maskSwitch);
    expect(tester.widget<Switch>(maskSwitch).value, isTrue);
    await tester.tap(maskSwitch);
    await tester.pumpAndSettle();
    await ensureVisible(tester, find.byKey(const Key('llm_settings_save')));
    await tester.tap(find.byKey(const Key('llm_settings_save')));
    await tester.pumpAndSettle();

    expect(LlmConfig.load(path: path)!.maskAmounts, isFalse);
  });

  testWidgets('设置页保存保留行情网关自定义 timeoutMs', (tester) async {
    final tmp = Directory.systemTemp.createTempSync('master_bean_quote_ui');
    final oldPath = LlmConfig.configPathOverride;
    final path = '${tmp.path}/config.json';
    LlmConfig.configPathOverride = path;
    File(path).writeAsStringSync(
      '{"quoteGateway":{"enabled":true,'
      '"endpoint":"https://quote.example.com","apiKey":"qk",'
      '"timeoutMs":1500}}',
    );
    addTearDown(() {
      LlmConfig.configPathOverride = oldPath;
      tmp.deleteSync(recursive: true);
    });

    final controller = LedgerController()..newLedger();
    await tester.pumpWidget(MasterBeanApp(locale: const Locale('zh'), controller: controller));
    await tester.tap(find.byKey(const Key('settings')));
    await tester.pumpAndSettle();

    await ensureVisible(tester, find.byKey(const Key('llm_settings_save')));
    await tester.tap(find.byKey(const Key('llm_settings_save')));
    await tester.pumpAndSettle();

    final loaded = QuoteGatewayConfig.load(path: path);
    expect(loaded.enabled, isTrue);
    expect(loaded.endpoint, 'https://quote.example.com');
    expect(loaded.apiKey, 'qk');
    expect(loaded.timeoutMs, 1500);
  });

  testWidgets('设置页保存后弹出「设置已保存」提示并关闭页面（紧凑屏）', (tester) async {
    final tmp = Directory.systemTemp.createTempSync('master_bean_save_toast');
    final oldLlmPath = LlmConfig.configPathOverride;
    final oldLogPath = LogConfig.configPathOverride;
    final oldLogDir = LogConfig.directoryOverride;
    final oldSavePath = AutoSaveConfig.configPathOverride;
    LlmConfig.configPathOverride = '${tmp.path}/config.json';
    LogConfig.configPathOverride = '${tmp.path}/logging.json';
    LogConfig.directoryOverride = '${tmp.path}/logs';
    AutoSaveConfig.configPathOverride = '${tmp.path}/save.json';
    AppLogger.instance.configure(enabled: false);
    addTearDown(() {
      LlmConfig.configPathOverride = oldLlmPath;
      LogConfig.configPathOverride = oldLogPath;
      LogConfig.directoryOverride = oldLogDir;
      AutoSaveConfig.configPathOverride = oldSavePath;
      AppLogger.instance.configure(enabled: false);
      tmp.deleteSync(recursive: true);
    });

    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final controller = LedgerController()..newLedger();
    await tester.pumpWidget(MasterBeanApp(locale: const Locale('zh'), controller: controller));
    await tester.tap(find.byKey(const Key('settings')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('llm_settings_save')));
    await tester.pumpAndSettle();

    expect(find.byType(SettingsPage), findsNothing);
    final toast = find.text('设置已保存');
    expect(toast, findsOneWidget);
    final rect = tester.getRect(toast);
    expect(rect.top, greaterThanOrEqualTo(0));
    expect(rect.bottom, lessThanOrEqualTo(800));
  });

  testWidgets('配置写盘失败也关闭设置页并提示错误，不卡死（Android 无 HOME 场景）', (tester) async {
    final tmp = Directory.systemTemp.createTempSync('master_bean_save_err');
    final oldLlmPath = LlmConfig.configPathOverride;
    final oldLogPath = LogConfig.configPathOverride;
    final oldLogDir = LogConfig.directoryOverride;
    final oldSavePath = AutoSaveConfig.configPathOverride;
    LlmConfig.configPathOverride = '${tmp.path}/config.json';
    LogConfig.configPathOverride = '${tmp.path}/logging.json';
    LogConfig.directoryOverride = '${tmp.path}/logs';
    // 把 AutoSaveConfig 指向一个「目录」，createSync/writeAsStringSync 会抛异常，
    // 模拟 Android 没有 HOME 时默认路径不可写。
    Directory('${tmp.path}/save.json').createSync();
    AutoSaveConfig.configPathOverride = '${tmp.path}/save.json';
    AppLogger.instance.configure(enabled: false);
    addTearDown(() {
      LlmConfig.configPathOverride = oldLlmPath;
      LogConfig.configPathOverride = oldLogPath;
      LogConfig.directoryOverride = oldLogDir;
      AutoSaveConfig.configPathOverride = oldSavePath;
      AppLogger.instance.configure(enabled: false);
      tmp.deleteSync(recursive: true);
    });

    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final controller = LedgerController()..newLedger();
    await tester.pumpWidget(MasterBeanApp(locale: const Locale('zh'), controller: controller));
    await tester.tap(find.byKey(const Key('settings')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('llm_settings_save')));
    await tester.pumpAndSettle();

    // 关键：页面必须关闭（不再卡死），且给出错误反馈。
    expect(find.byType(SettingsPage), findsNothing);
    expect(find.textContaining('保存失败'), findsOneWidget);
    expect(find.text('设置已保存'), findsNothing);
  });

  /// 面板默认收起 + 时间筛选默认当前自然月。
  testWidgets('交易页：概览/搜索/账户/时间筛选默认收起，默认当前月', (tester) async {
    final now = DateTime.now();
    final monthKey = monthKeyOf(now);
    final controller = LedgerController(
      document: LedgerDocument.parse(
        '2026-01-01 open Expenses:Food\n'
        '2026-01-01 open Assets:Bank\n'
        '2026-02-03 * "地铁"\n'
        '  Expenses:Food  5.00 CNY\n'
        '  Assets:Bank  -5.00 CNY\n'
        '${isoDate(now)} * "咖啡"\n'
        '  Expenses:Food  22.00 CNY\n'
        '  Assets:Bank  -22.00 CNY\n',
      ),
    );
    await tester.pumpWidget(MasterBeanApp(locale: const Locale('zh'), controller: controller));

    // 默认收起：四枚开关在，面板内容一律不渲染（不占用列表空间）
    for (final key in [
      'txn_toggle_overview',
      'txn_toggle_search',
      'txn_toggle_account',
      'txn_toggle_month',
    ]) {
      expect(find.byKey(Key(key)), findsOneWidget, reason: key);
    }
    expect(find.byKey(const Key('txn_search')), findsNothing);
    expect(find.byKey(const Key('txn_account_filter')), findsNothing);
    expect(find.byKey(const Key('txn_month_all')), findsNothing);
    expect(find.text('结余'), findsNothing);

    // 默认选中当前自然月：工具条显示 YYYY-MM，列表只剩当月交易
    expect(
      find.descendant(
        of: find.byKey(const Key('txn_toggle_month')),
        matching: find.text(monthKey),
      ),
      findsOneWidget,
    );
    Finder txnRow(String text) =>
        find.descendant(of: find.byType(ListView), matching: find.text(text));
    expect(txnRow('咖啡'), findsOneWidget);
    expect(txnRow('地铁'), findsNothing);

    // 展开时间面板：chips 出现且当前月被选中
    await openTxnPanel(tester, 'txn_toggle_month');
    expect(find.byKey(const Key('txn_month_all')), findsOneWidget);
    expect(
      tester
          .widget<ChoiceChip>(find.byKey(Key('txn_month_$monthKey')))
          .selected,
      isTrue,
    );

    // 手风琴：展开概览会收起时间面板；概览只统计当前月（支出 22）
    await openTxnPanel(tester, 'txn_toggle_overview');
    expect(find.byKey(const Key('txn_month_all')), findsNothing);
    Finder overview(String text) => find.descendant(
      of: find.byType(SectionCard).first,
      matching: find.text(text),
    );
    expect(overview('结余'), findsOneWidget);
    // 支出与结余同值（当月无收入），共两处
    expect(overview('-22.00 CNY'), findsNWidgets(2));

    // 搜索面板：展开 → 输入过滤；收起后面板消失但关键词仍生效
    await openTxnPanel(tester, 'txn_toggle_search');
    expect(find.byKey(const Key('txn_search')), findsOneWidget);
    expect(
      tester
          .widget<TextField>(find.byKey(const Key('txn_search')))
          .textAlignVertical,
      TextAlignVertical.center,
    );
    await tester.enterText(find.byKey(const Key('txn_search')), '咖啡');
    await tester.pumpAndSettle();
    expect(txnRow('咖啡'), findsOneWidget);
    await openTxnPanel(tester, 'txn_toggle_search');
    expect(find.byKey(const Key('txn_search')), findsNothing);
    expect(txnRow('咖啡'), findsOneWidget);
  });

  testWidgets('时间筛选默认当前月：当月无交易时显示筛选空态，chips 仍含当月', (tester) async {
    final now = DateTime.now();
    final monthKey = monthKeyOf(now);
    final controller = LedgerController(
      document: LedgerDocument.parse(
        '2026-01-01 open Expenses:Food\n'
        '2026-01-01 open Assets:Bank\n'
        '2026-02-03 * "地铁"\n'
        '  Expenses:Food  5.00 CNY\n'
        '  Assets:Bank  -5.00 CNY\n',
      ),
    );
    await tester.pumpWidget(MasterBeanApp(locale: const Locale('zh'), controller: controller));

    // 当前月无数据 → 筛选空态（而非引导空态）
    expect(find.text('没有符合筛选条件的交易'), findsOneWidget);
    expect(find.text('还没有交易，点击右下角"记账"开始'), findsNothing);

    // 展开时间面板：当月仍在 chips 中且选中
    await openTxnPanel(tester, 'txn_toggle_month');
    expect(
      tester
          .widget<ChoiceChip>(find.byKey(Key('txn_month_$monthKey')))
          .selected,
      isTrue,
    );

    // 切到全部月份后恢复
    await tester.tap(find.byKey(const Key('txn_month_all')));
    await tester.pumpAndSettle();
    Finder txnRow(String text) =>
        find.descendant(of: find.byType(ListView), matching: find.text(text));
    expect(txnRow('地铁'), findsOneWidget);
  });

  testWidgets('报表-收支：按时间范围/自然月/年/自定义范围筛选', (tester) async {
    final now = DateTime.now();
    final prevMonth = DateTime(now.year, now.month, 0);
    final prevInThisYear = prevMonth.year == now.year;
    final lastYear = now.year - 1;
    final controller = LedgerController(
      document: LedgerDocument.parse(
        '2026-01-01 open Expenses:Food\n'
        '2026-01-01 open Expenses:Transport\n'
        '2026-01-01 open Income:Salary\n'
        '2026-01-01 open Assets:Bank\n'
        '${isoDate(DateTime(lastYear, 6, 1))} * "打车"\n'
        '  Expenses:Transport  50.00 CNY\n'
        '  Assets:Bank  -50.00 CNY\n'
        '${isoDate(prevMonth)} * "午餐"\n'
        '  Expenses:Food  40.00 CNY\n'
        '  Assets:Bank  -40.00 CNY\n'
        '${isoDate(DateTime(now.year, now.month, 20))} * "咖啡"\n'
        '  Expenses:Food  10.00 CNY\n'
        '  Assets:Bank  -10.00 CNY\n'
        '${isoDate(DateTime(now.year, now.month, 25))} * "工资"\n'
        '  Income:Salary  -5000.00 CNY\n'
        '  Assets:Bank  5000.00 CNY\n',
      ),
    );
    await tester.pumpWidget(MasterBeanApp(locale: const Locale('zh'), controller: controller));
    await tester.tap(find.text('报表'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('收支'));
    await tester.pumpAndSettle();

    // 默认当前自然月（当月有交易）：支出 10、收入 5,000，旧数据不可见
    expect(find.text('支出合计'), findsOneWidget);
    expect(find.text('-10.00 CNY'), findsOneWidget);
    expect(find.text('+5,000.00 CNY'), findsOneWidget);
    expect(find.text('Expenses:Transport'), findsNothing);
    expect(
      find.descendant(
        of: find.byKey(const Key('report_range')),
        matching: find.text('${now.year}年${now.month}月'),
      ),
      findsOneWidget,
    );

    // 菜单 → 全部时间：10 + 40 + 50 = 100（餐饮 50 + 交通 50 两行同值）
    await tester.tap(find.byKey(const Key('report_range')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('全部时间'));
    await tester.pumpAndSettle();
    expect(find.text('-100.00 CNY'), findsOneWidget);
    expect(find.text('50.00 CNY'), findsNWidgets(2));
    expect(find.text('Expenses:Transport'), findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(const Key('report_range')),
        matching: find.text('全部时间'),
      ),
      findsOneWidget,
    );

    // 菜单 → 本年（自然年口径：1 月起算；1 月时上月属去年）
    await tester.tap(find.byKey(const Key('report_range')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('本年 · ${now.year}年'));
    await tester.pumpAndSettle();
    final yearTotal = prevInThisYear ? '50.00' : '10.00';
    expect(find.text('-$yearTotal CNY'), findsOneWidget);
    expect(find.text('Expenses:Transport'), findsNothing); // 去年数据不含在本年内

    // 菜单 → 自然月（上月）
    await tester.tap(find.byKey(const Key('report_range')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('${prevMonth.year}年${prevMonth.month}月'));
    await tester.pumpAndSettle();
    expect(find.text('-40.00 CNY'), findsOneWidget);
    expect(find.text('10.00 CNY'), findsNothing); // 当月咖啡不在上月

    // 菜单 → 自然年（去年；1 月时上月属去年，合计 90）
    await tester.tap(find.byKey(const Key('report_range')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('$lastYear年'));
    await tester.pumpAndSettle();
    final lastYearTotal = prevInThisYear ? '50.00' : '90.00';
    expect(find.text('-$lastYearTotal CNY'), findsOneWidget);
    expect(find.text('Expenses:Transport'), findsOneWidget);

    // 自定义范围：先回到全部时间（让选择器从当月打开），再选当月 20 ~ 25 日
    // （闭区间，起止当日均计入）
    await tester.tap(find.byKey(const Key('report_range')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('全部时间'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('report_range')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('自定义范围…'));
    await tester.pumpAndSettle();
    expect(find.byType(DateRangePickerDialog), findsOneWidget);
    await tester.tap(dayCell(tester, 20));
    await tester.pumpAndSettle();
    await tester.tap(dayCell(tester, 25));
    await tester.pumpAndSettle();
    await tester.tap(find.text('确定'));
    await tester.pumpAndSettle();
    expect(find.text('-10.00 CNY'), findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(const Key('report_range')),
        matching: find.text(
          '${isoDate(DateTime(now.year, now.month, 20))} ~ '
          '${isoDate(DateTime(now.year, now.month, 25))}',
        ),
      ),
      findsOneWidget,
    );

    // 自定义范围内无数据 → 空态提示
    await tester.tap(find.byKey(const Key('report_range')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('自定义范围…'));
    await tester.pumpAndSettle();
    await tester.tap(dayCell(tester, 5));
    await tester.pumpAndSettle();
    await tester.tap(dayCell(tester, 10));
    await tester.pumpAndSettle();
    await tester.tap(find.text('确定'));
    await tester.pumpAndSettle();
    expect(find.text('该时间范围内暂无收支记录'), findsOneWidget);
    expect(find.text('支出合计'), findsNothing);
  });

  testWidgets('报表-收支：点击账户跳转交易页并按账户筛选，可返回收支页', (tester) async {
    final now = DateTime.now();
    final controller = LedgerController(
      document: LedgerDocument.parse(
        '2026-01-01 open Expenses:Food\n'
        '2026-01-01 open Expenses:Transport\n'
        '2026-01-01 open Assets:Bank\n'
        '${isoDate(DateTime(now.year, now.month, 10))} * "午餐"\n'
        '  Expenses:Food  35.00 CNY\n'
        '  Assets:Bank  -35.00 CNY\n'
        '${isoDate(DateTime(now.year, now.month, 11))} * "地铁"\n'
        '  Expenses:Transport  5.00 CNY\n'
        '  Assets:Bank  -5.00 CNY\n',
      ),
    );
    await tester.binding.setSurfaceSize(const Size(1200, 1600));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(MasterBeanApp(locale: const Locale('zh'), controller: controller));
    await tester.tap(find.text('报表'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('收支'));
    await tester.pumpAndSettle();

    // 默认当前月：支出两项；收支页没有返回按钮。
    expect(find.text('Expenses:Food'), findsOneWidget);
    expect(find.text('Expenses:Transport'), findsOneWidget);
    expect(find.byKey(const Key('back_to_report')), findsNothing);

    Finder txnRow(String text) =>
        find.descendant(of: find.byType(ListView), matching: find.text(text));

    // 点击「餐饮」账户 → 跳转交易页，账户面板展开且只显示该账户交易。
    await tester.tap(find.text('Expenses:Food'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('txn_account_filter')), findsOneWidget);
    expect(txnRow('午餐'), findsOneWidget);
    expect(txnRow('地铁'), findsNothing);
    expect(find.byKey(const Key('back_to_report')), findsOneWidget);

    // 返回按钮 → 回到收支页（仍停在收支子页签）。
    await tester.tap(find.byKey(const Key('back_to_report')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('back_to_report')), findsNothing);
    expect(find.text('支出合计'), findsOneWidget);
    expect(find.text('Expenses:Food'), findsOneWidget);

    // 系统返回键同样先回收支页，而不是退出应用。
    await tester.tap(find.text('Expenses:Food'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('back_to_report')), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('back_to_report')), findsNothing);
    expect(find.text('支出合计'), findsOneWidget);
  });

  testWidgets('报表-收支：跳转交易页带上时间范围，返回后范围保留', (tester) async {
    final now = DateTime.now();
    final lastYear = now.year - 1;
    final controller = LedgerController(
      document: LedgerDocument.parse(
        '2026-01-01 open Expenses:Food\n'
        '2026-01-01 open Assets:Bank\n'
        '${isoDate(DateTime(lastYear, 6, 1))} * "去年午餐"\n'
        '  Expenses:Food  20.00 CNY\n'
        '  Assets:Bank  -20.00 CNY\n'
        '${isoDate(DateTime(now.year, now.month, 10))} * "今年午餐"\n'
        '  Expenses:Food  35.00 CNY\n'
        '  Assets:Bank  -35.00 CNY\n',
      ),
    );
    await tester.binding.setSurfaceSize(const Size(1200, 1600));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(MasterBeanApp(locale: const Locale('zh'), controller: controller));
    await tester.tap(find.text('报表'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('收支'));
    await tester.pumpAndSettle();

    // 时间范围切到「本年」。
    await tester.tap(find.byKey(const Key('report_range')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('本年 · ${now.year}年'));
    await tester.pumpAndSettle();
    expect(
      find.descendant(
        of: find.byKey(const Key('report_range')),
        matching: find.text('${now.year}年'),
      ),
      findsOneWidget,
    );

    // 点击账户 → 交易页沿用「本年」范围，只显示今年交易。
    await tester.tap(find.text('Expenses:Food'));
    await tester.pumpAndSettle();
    expect(
      find.descendant(
        of: find.byKey(const Key('txn_toggle_month')),
        matching: find.text('${now.year}年'),
      ),
      findsOneWidget,
    );
    Finder txnRow(String text) =>
        find.descendant(of: find.byType(ListView), matching: find.text(text));
    expect(txnRow('今年午餐'), findsOneWidget);
    expect(txnRow('去年午餐'), findsNothing);

    // 返回收支页：时间范围仍是「本年」。
    await tester.tap(find.byKey(const Key('back_to_report')));
    await tester.pumpAndSettle();
    expect(
      find.descendant(
        of: find.byKey(const Key('report_range')),
        matching: find.text('${now.year}年'),
      ),
      findsOneWidget,
    );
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
    await tester.pumpWidget(
      MasterBeanApp(locale: const Locale('zh'), 
        controller: controller,
        llmParser: (input) async {
          receivedInput = input;
          return LlmEntryDraft(transaction: draft);
        },
      ),
    );

    await tester.tap(find.byKey(const Key('ai_entry')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('llm_input')), '午饭 35 元');
    await tester.tap(find.byKey(const Key('llm_generate')));
    await tester.pumpAndSettle();

    expect(receivedInput, '午饭 35 元');
    // 自动打开编辑器并预填
    final narration = tester.widget<TextField>(
      find.byKey(const Key('editor_narration')),
    );
    expect(narration.controller!.text, '午饭');

    await tester.tap(find.byKey(const Key('editor_submit')));
    await tester.pumpAndSettle();

    expect(controller.doc.transactions, hasLength(1));
    final txn = controller.doc.transactions.single.txn;
    expect(txn.narration, '午饭');
    expect(checkBalance(txn).balanced, isTrue);
    expect(txn.postings.last.amount.toString(), '-35.00 CNY');
  });

  testWidgets('一句话记账：脱敏失败先暂停，用户可选择修改或本次发送原文', (tester) async {
    final controller = LedgerController()..newLedger();
    final draft = Transaction(
      date: '2026-12-04',
      narration: '工资',
      postings: [
        Posting('Assets:Bank', Amount(Decimal.parse('20000'), 'CNY')),
        const Posting('Income:Salary'),
      ],
    );
    var calls = 0;
    await tester.pumpWidget(
      MasterBeanApp(locale: const Locale('zh'), 
        controller: controller,
        llmParser: (input) async {
          calls++;
          if (calls < 3) {
            throw const LlmAmountMaskingException([
              LlmMaskIssue(
                kind: LlmMaskIssueKind.unsupportedAmountUnit,
                snippet: '2万',
                message: '金额写法“2万”暂不支持自动还原',
              ),
            ]);
          }
          return LlmEntryDraft(transaction: draft);
        },
      ),
    );

    await tester.tap(find.byKey(const Key('ai_entry')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('llm_input')), '工资 2 万元');
    await tester.tap(find.byKey(const Key('llm_generate')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('llm_mask_dialog')), findsOneWidget);
    expect(find.textContaining('尚未发送给 LLM'), findsOneWidget);
    expect(calls, 1);

    // 返回修改：不发送，输入仍保留在弹板中。
    await tester.tap(find.byKey(const Key('llm_mask_edit')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('llm_mask_dialog')), findsNothing);
    expect(find.byKey(const Key('llm_input')), findsOneWidget);
    expect(calls, 1);

    // 再次生成并明确同意：本次允许继续，随后进入编辑器。
    await tester.tap(find.byKey(const Key('llm_generate')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('llm_mask_dialog')), findsOneWidget);
    expect(calls, 2);
    await tester.tap(find.byKey(const Key('llm_mask_send_raw')));
    await tester.pumpAndSettle();

    expect(calls, 3);
    expect(find.byKey(const Key('editor_narration')), findsOneWidget);
    expect(
      tester
          .widget<TextField>(find.byKey(const Key('editor_narration')))
          .controller!
          .text,
      '工资',
    );
  });
}
