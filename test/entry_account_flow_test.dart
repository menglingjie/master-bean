import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:master_bean/ledger_controller.dart';
import 'package:master_bean/main.dart';
import 'package:master_bean_core/master_bean_core.dart';

void main() {
  Future<void> ensureVisible(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
  }

  Future<void> selectOption(WidgetTester tester, Key key, String label) async {
    await ensureVisible(tester, find.byKey(key));
    await tester.tap(find.byKey(key));
    await tester.pumpAndSettle();
    await tester.tap(find.text(label).last);
    await tester.pumpAndSettle();
  }

  testWidgets('记账页账户选择器可直接新增账户并自动选中', (tester) async {
    final controller = LedgerController()..newLedger();
    await tester.pumpWidget(MasterBeanApp(locale: const Locale('zh'), controller: controller));

    await tester.tap(find.byKey(const Key('add_txn')));
    await tester.pumpAndSettle();

    await ensureVisible(tester, find.byKey(const Key('editor_account_0')));
    await tester.tap(find.byKey(const Key('editor_account_0')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('account_picker_add')), findsOneWidget);

    await tester.tap(find.byKey(const Key('account_picker_add')));
    await tester.pumpAndSettle();
    expect(find.text('添加账户'), findsOneWidget);

    await selectOption(tester, const Key('account_root'), '支出（Expenses）');
    await selectOption(tester, const Key('account_second'), '自定义…');
    await tester.enterText(
      find.byKey(const Key('account_second_custom')),
      'Books',
    );
    await ensureVisible(tester, find.byKey(const Key('account_submit')));
    await tester.tap(find.byKey(const Key('account_submit')));
    await tester.pumpAndSettle();

    expect(
      controller.accounts.map((a) => a.account),
      contains('Expenses:Books'),
    );
    // 新增完成后回到记账页，并已选中新账户。
    expect(find.byKey(const Key('editor_submit')), findsOneWidget);
    expect(find.text('Expenses:Books'), findsOneWidget);
  });

  testWidgets('空账本记账时点击账户栏直接新增并选中', (tester) async {
    final controller = LedgerController();
    await tester.pumpWidget(MasterBeanApp(locale: const Locale('zh'), controller: controller));

    await tester.tap(find.byKey(const Key('add_txn')));
    await tester.pumpAndSettle();
    await ensureVisible(tester, find.byKey(const Key('editor_account_0')));
    await tester.tap(find.byKey(const Key('editor_account_0')));
    await tester.pumpAndSettle();

    expect(find.text('添加账户'), findsOneWidget);
    await ensureVisible(tester, find.byKey(const Key('account_submit')));
    await tester.tap(find.byKey(const Key('account_submit')));
    await tester.pumpAndSettle();

    expect(controller.accounts.single.account, 'Assets:Cash');
    expect(find.byKey(const Key('editor_submit')), findsOneWidget);
    expect(find.text('Assets:Cash'), findsOneWidget);
  });

  testWidgets('一句话记账建议新增账户：预填建议、添加后回到编辑器并同步修改的路径', (tester) async {
    final controller = LedgerController()..newLedger();
    final draft = Transaction(
      date: '2026-12-04',
      narration: '买猫粮',
      postings: [
        Posting('Expenses:PetCare', Amount(Decimal.parse('100'), 'CNY')),
        const Posting('Assets:Bank'),
      ],
    );
    await tester.pumpWidget(
      MasterBeanApp(locale: const Locale('zh'), 
        controller: controller,
        llmParser: (input) async => LlmEntryDraft(
          transaction: draft,
          newAccount: const NewAccountSuggestion(
            account: 'Expenses:PetCare',
            name: '宠物',
            currency: 'CNY',
          ),
        ),
      ),
    );

    await tester.tap(find.byKey(const Key('ai_entry')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('llm_input')), '买猫粮 100 元');
    await tester.tap(find.byKey(const Key('llm_generate')));
    await tester.pumpAndSettle();

    // 自动弹出新增账户界面，并预填 LLM 建议的路径、别名、日期与币种。
    expect(find.text('添加账户'), findsOneWidget);
    expect(
      find.byKey(const Key('account_ai_suggestion_notice')),
      findsOneWidget,
    );
    expect(
      tester
          .widget<TextFormField>(find.byKey(const Key('account_path')))
          .controller!
          .text,
      'Expenses:PetCare',
    );
    expect(
      tester
          .widget<TextFormField>(find.byKey(const Key('account_name')))
          .controller!
          .text,
      '宠物',
    );
    expect(
      tester
          .widget<TextFormField>(find.byKey(const Key('account_currency')))
          .controller!
          .text,
      'CNY',
    );
    expect(
      tester
          .widget<TextFormField>(find.byKey(const Key('account_date')))
          .controller!
          .text,
      '2026-12-04',
    );

    // 用户把二级分类从 PetCare 改为 Pets，交易草稿里的账户引用应随之更新。
    await tester.enterText(
      find.byKey(const Key('account_second_custom')),
      'Pets',
    );
    await ensureVisible(tester, find.byKey(const Key('account_submit')));
    await tester.tap(find.byKey(const Key('account_submit')));
    await tester.pumpAndSettle();

    expect(
      controller.accounts.map((a) => a.account),
      contains('Expenses:Pets'),
    );
    expect(
      controller.accounts.map((a) => a.account),
      isNot(contains('Expenses:PetCare')),
    );
    expect(controller.accounts.last.name, '宠物');

    // 添加账户后自动打开记账页，并填好 LLM 给出的记账建议。
    expect(find.byKey(const Key('editor_submit')), findsOneWidget);
    expect(
      tester
          .widget<TextField>(find.byKey(const Key('editor_narration')))
          .controller!
          .text,
      '买猫粮',
    );
    expect(find.text('宠物（Expenses:Pets）'), findsOneWidget);

    await ensureVisible(tester, find.byKey(const Key('editor_submit')));
    await tester.tap(find.byKey(const Key('editor_submit')));
    await tester.pumpAndSettle();

    final txn = controller.doc.transactions.single.txn;
    expect(txn.postings.first.account, 'Expenses:Pets');
    expect(txn.postings.first.amount!.number.toPlainString(), '100');
    expect(checkBalance(txn).balanced, isTrue);
  });

  testWidgets('记账页内 AI 填充同样支持先确认新增账户再填表', (tester) async {
    final controller = LedgerController()..newLedger();
    final draft = Transaction(
      date: '2026-12-04',
      narration: '买猫粮',
      postings: [
        Posting('Expenses:Pets', Amount(Decimal.parse('100'), 'CNY')),
        const Posting('Assets:Bank'),
      ],
    );
    await tester.pumpWidget(
      MasterBeanApp(locale: const Locale('zh'), 
        controller: controller,
        llmParser: (input) async => LlmEntryDraft(
          transaction: draft,
          newAccount: const NewAccountSuggestion(
            account: 'Expenses:Pets',
            name: '宠物',
            currency: 'CNY',
          ),
        ),
      ),
    );

    await tester.tap(find.byKey(const Key('add_txn')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('editor_ai')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('llm_input')), '买猫粮 100 元');
    await tester.tap(find.byKey(const Key('llm_generate')));
    await tester.pumpAndSettle();

    expect(find.text('添加账户'), findsOneWidget);
    await ensureVisible(tester, find.byKey(const Key('account_submit')));
    await tester.tap(find.byKey(const Key('account_submit')));
    await tester.pumpAndSettle();

    expect(
      controller.accounts.map((a) => a.account),
      contains('Expenses:Pets'),
    );
    expect(find.byKey(const Key('editor_submit')), findsOneWidget);
    expect(
      tester
          .widget<TextField>(find.byKey(const Key('editor_narration')))
          .controller!
          .text,
      '买猫粮',
    );
    expect(find.text('宠物（Expenses:Pets）'), findsOneWidget);
  });

  testWidgets('一句话记账建议新增账户时取消添加则不进入记账页', (tester) async {
    final controller = LedgerController()..newLedger();
    final draft = Transaction(
      date: '2026-12-04',
      narration: '买猫粮',
      postings: [
        Posting('Expenses:Pets', Amount(Decimal.parse('100'), 'CNY')),
        const Posting('Assets:Bank'),
      ],
    );
    await tester.pumpWidget(
      MasterBeanApp(locale: const Locale('zh'), 
        controller: controller,
        llmParser: (input) async => LlmEntryDraft(
          transaction: draft,
          newAccount: const NewAccountSuggestion(
            account: 'Expenses:Pets',
            name: '宠物',
          ),
        ),
      ),
    );

    await tester.tap(find.byKey(const Key('ai_entry')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('llm_input')), '买猫粮 100 元');
    await tester.tap(find.byKey(const Key('llm_generate')));
    await tester.pumpAndSettle();
    expect(find.text('添加账户'), findsOneWidget);

    await ensureVisible(tester, find.text('取消'));
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();

    expect(find.text('添加账户'), findsNothing);
    expect(find.byKey(const Key('editor_submit')), findsNothing);
    expect(controller.doc.transactions, isEmpty);
    expect(
      controller.accounts.map((a) => a.account),
      isNot(contains('Expenses:Pets')),
    );
  });
}
