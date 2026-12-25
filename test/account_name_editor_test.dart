import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:master_bean/ledger_controller.dart';
import 'package:master_bean/main.dart';
import 'package:master_bean/ui/widgets/account_name_editor.dart';
import 'package:master_bean_core/master_bean_core.dart';

void main() {
  Future<void> pumpEditor(
    WidgetTester tester,
    TextEditingController controller, {
    String initialAccount = 'Assets:Cash',
    GlobalKey<FormState>? formKey,
    AccountNameSuggester? suggester,
    ValueChanged<String>? onAliasSuggested,
  }) {
    final editor = AccountNameEditor(
      controller: controller,
      initialAccount: initialAccount,
      suggester: suggester,
      onAliasSuggested: onAliasSuggested,
    );
    return tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: formKey == null ? editor : Form(key: formKey, child: editor),
          ),
        ),
      ),
    );
  }

  Future<void> selectOption(WidgetTester tester, Key key, String label) async {
    await tester.tap(find.byKey(key));
    await tester.pumpAndSettle();
    await tester.tap(find.text(label).last);
    await tester.pumpAndSettle();
  }

  testWidgets('一级固定五类，常用二级与三级四级路径可逐级编辑', (tester) async {
    final controller = TextEditingController();
    addTearDown(controller.dispose);
    await pumpEditor(tester, controller);

    await tester.tap(find.byKey(const Key('account_root')));
    await tester.pumpAndSettle();
    for (final label in [
      '资产（Assets）',
      '负债（Liabilities）',
      '权益（Equity）',
      '收入（Income）',
      '支出（Expenses）',
    ]) {
      expect(find.text(label), findsWidgets, reason: label);
    }
    expect(find.text('自定义…'), findsNothing);
    await tester.tap(find.text('资产（Assets）').last);
    await tester.pumpAndSettle();
    expect(controller.text, 'Assets:Cash');

    await selectOption(tester, const Key('account_root'), '支出（Expenses）');
    await selectOption(tester, const Key('account_second'), '餐饮（Food）');
    await tester.tap(find.byKey(const Key('account_add_segment')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const Key('account_segment_3')),
      'Coffee',
    );
    await tester.tap(find.byKey(const Key('account_add_segment')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('account_segment_4')), 'Work');
    expect(controller.text, 'Expenses:Food:Coffee:Work');

    await tester.tap(find.byKey(const Key('account_remove_segment_4')));
    await tester.pumpAndSettle();
    expect(controller.text, 'Expenses:Food:Coffee');
    expect(find.byKey(const Key('account_segment_4')), findsNothing);
  });

  testWidgets('收入二级模板区分存款利息与投资收益', (tester) async {
    final controller = TextEditingController();
    addTearDown(controller.dispose);
    await pumpEditor(tester, controller);

    await selectOption(tester, const Key('account_root'), '收入（Income）');
    await selectOption(tester, const Key('account_second'), '存款利息（Interest）');
    expect(controller.text, 'Income:Interest');

    await tester.tap(find.byKey(const Key('account_second')));
    await tester.pumpAndSettle();
    expect(find.text('存款利息（Interest）'), findsWidgets);
    expect(find.text('投资收益（Investments）'), findsWidgets);
  });

  testWidgets('非预设二级和已有深层分类在编辑时完整回填', (tester) async {
    final controller = TextEditingController();
    addTearDown(controller.dispose);
    await pumpEditor(
      tester,
      controller,
      initialAccount: 'Assets:WeChat:Wallet:Family',
    );

    expect(
      tester
          .widget<TextFormField>(find.byKey(const Key('account_second_custom')))
          .controller!
          .text,
      'WeChat',
    );
    expect(
      tester
          .widget<TextFormField>(find.byKey(const Key('account_segment_3')))
          .controller!
          .text,
      'Wallet',
    );
    expect(
      tester
          .widget<TextFormField>(find.byKey(const Key('account_segment_4')))
          .controller!
          .text,
      'Family',
    );
    expect(controller.text, 'Assets:WeChat:Wallet:Family');
  });

  testWidgets('自定义分类在表单中校验，修正后生成合法路径', (tester) async {
    final controller = TextEditingController();
    final formKey = GlobalKey<FormState>();
    addTearDown(controller.dispose);
    await pumpEditor(tester, controller, formKey: formKey);

    await selectOption(tester, const Key('account_second'), '自定义…');
    await tester.enterText(
      find.byKey(const Key('account_second_custom')),
      'we chat',
    );
    expect(formKey.currentState!.validate(), isFalse);
    await tester.pumpAndSettle();
    expect(find.text('以英文大写字母或数字开头，仅含字母、数字和短横线'), findsOneWidget);
    expect(Account.isValid(controller.text), isFalse);

    await tester.enterText(
      find.byKey(const Key('account_second_custom')),
      'WeChat',
    );
    expect(formKey.currentState!.validate(), isTrue);
    expect(controller.text, 'Assets:WeChat');
  });

  testWidgets('AI 建议仅预填分级路径和中文别名', (tester) async {
    final controller = TextEditingController();
    addTearDown(controller.dispose);
    String? description;
    String? alias;
    await pumpEditor(
      tester,
      controller,
      suggester: (input, accounts) async {
        description = input;
        return const AccountNameSuggestion(
          account: 'Expenses:Food:Coffee',
          name: '咖啡',
        );
      },
      onAliasSuggested: (value) => alias = value,
    );

    expect(controller.text, 'Assets:Cash');
    await tester.tap(find.byKey(const Key('account_ai_toggle')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const Key('account_ai_input')),
      '公司楼下的咖啡支出',
    );
    await tester.pump();
    expect(
      tester
          .widget<TextField>(find.byKey(const Key('account_ai_input')))
          .controller!
          .text,
      '公司楼下的咖啡支出',
    );
    expect(
      tester
          .widget<FilledButton>(find.byKey(const Key('account_ai_generate')))
          .onPressed,
      isNotNull,
    );
    await tester.ensureVisible(find.byKey(const Key('account_ai_generate')));
    await tester.tap(find.byKey(const Key('account_ai_generate')));
    await tester.pumpAndSettle();

    expect(description, '公司楼下的咖啡支出');
    expect(controller.text, 'Expenses:Food:Coffee');
    expect(alias, '咖啡');
    expect(find.byKey(const Key('account_ai_input')), findsNothing);
    expect(find.text('支出（Expenses）'), findsOneWidget);
    expect(find.text('餐饮（Food）'), findsOneWidget);
  });

  testWidgets('紧凑屏账户对话框可滚动并保存', (tester) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final controller = LedgerController();
    await tester.pumpWidget(MasterBeanApp(locale: const Locale('zh'), controller: controller));

    await tester.tap(find.text('账户'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('add_account')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('account_add_normal')));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    final submit = find.byKey(const Key('account_submit'));
    await tester.ensureVisible(submit);
    await tester.pumpAndSettle();
    await tester.tap(submit);
    await tester.pumpAndSettle();

    expect(controller.accounts.single.account, 'Assets:Cash');
    expect(tester.takeException(), isNull);
  });
}
