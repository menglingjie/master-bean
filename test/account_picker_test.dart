import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:master_bean/ledger_controller.dart';
import 'package:master_bean/main.dart';
import 'package:master_bean/ui/widgets/account_picker_field.dart';
import 'package:master_bean/ui/widgets/account_tree.dart';
import 'package:master_bean_core/master_bean_core.dart';

void main() {
  test('账户搜索同时匹配路径与别名，并支持多关键词', () {
    final account = LedgerDocument.parse(
      '2026-01-01 open Assets:Bank:CMB CNY\n'
      '  name: "招商银行"\n',
    ).openDirectives.single;

    expect(accountMatches(account, '招商'), isTrue);
    expect(accountMatches(account, 'CMB'), isTrue);
    expect(accountMatches(account, ' 招商   CMB '), isTrue);
    expect(accountMatches(account, '招商 ICBC'), isFalse);
    expect(accountMatches(account, ''), isTrue);
  });

  testWidgets('账户树大列表默认收起二级分组，搜索时自动展开', (tester) async {
    final entries = [
      for (var i = 1; i <= 18; i++)
        AccountTreeEntry(
          LedgerDocument.parse('2026-01-01 open Assets:Bank:Account$i\n')
              .openDirectives
              .single,
        ),
    ];
    Widget tree(String query) => MaterialApp(
      home: Scaffold(
        body: AccountTreeList(
          keyPrefix: 'test_tree',
          entries: entries,
          query: query,
          itemBuilder: (context, account, depth) =>
              Text(account.account, key: ValueKey(account.account)),
        ),
      ),
    );

    await tester.pumpWidget(tree(''));
    expect(find.byKey(const Key('test_tree_group_Assets')), findsOneWidget);
    expect(
      find.byKey(const Key('test_tree_group_Assets:Bank')),
      findsOneWidget,
    );
    expect(find.text('Assets:Bank:Account1'), findsNothing);

    await tester.tap(find.byKey(const Key('test_tree_group_Assets:Bank')));
    await tester.pumpAndSettle();
    expect(find.text('Assets:Bank:Account1'), findsOneWidget);

    await tester.pumpWidget(tree('account 7'));
    await tester.pumpAndSettle();
    expect(find.text('Assets:Bank:Account7'), findsOneWidget);
    expect(find.text('Assets:Bank:Account1'), findsNothing);
  });

  testWidgets('账户选择器支持搜索并选择账户', (tester) async {
    final accounts = LedgerDocument.parse(
      '2026-01-01 open Assets:Bank:CMB CNY\n'
      '  name: "招商银行"\n'
      '2026-01-01 open Assets:Cash CNY\n',
    ).openDirectives.toList();
    String? selected;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: AccountPickerField(
            key: const Key('account_test_field'),
            accounts: accounts,
            value: selected,
            label: '账户',
            onSelected: (value) => selected = value,
          ),
        ),
      ),
    );

    await tester.tap(find.byKey(const Key('account_test_field')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const Key('account_picker_search')),
      '招商',
    );
    await tester.pumpAndSettle();
    expect(find.text('招商银行（Assets:Bank:CMB）'), findsOneWidget);
    await tester.tap(
      find.byKey(const Key('account_picker_option_Assets:Bank:CMB')),
    );
    await tester.pumpAndSettle();

    expect(selected, 'Assets:Bank:CMB');
  });

  testWidgets('账户选择器可显示并回传额外的空值选项', (tester) async {
    final accounts = LedgerDocument.parse(
      '2026-01-01 open Assets:Bank:CMB CNY\n',
    ).openDirectives.toList();
    String? selected = 'Assets:Bank:CMB';

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: AccountPickerField(
            key: const Key('nullable_account_field'),
            accounts: accounts,
            value: selected,
            label: '账户',
            additionalOptions: const [
              AccountPickerOption(
                key: Key('account_all'),
                value: null,
                label: '全部账户',
              ),
            ],
            onSelected: (value) => selected = value,
          ),
        ),
      ),
    );

    expect(find.text('Assets:Bank:CMB'), findsOneWidget);
    await tester.tap(find.byKey(const Key('nullable_account_field')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('account_all')));
    await tester.pumpAndSettle();
    expect(selected, isNull);
  });

  testWidgets('账户页支持搜索并默认收起深层分组', (tester) async {
    final document = StringBuffer(
      '2026-01-01 open Assets:Bank:CMB CNY\n'
      '  name: "招商银行"\n'
      '2026-01-01 open Assets:Cash CNY\n',
    );
    for (var i = 1; i <= 16; i++) {
      document.writeln('2026-01-01 open Expenses:Category$i:Item$i CNY');
    }
    final controller = LedgerController(
      document: LedgerDocument.parse(document.toString()),
    );

    await tester.pumpWidget(MasterBeanApp(locale: const Locale('zh'), controller: controller));
    await tester.tap(find.text('账户'));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('accounts_search')), findsOneWidget);
    expect(
      find.byKey(const Key('accounts_page_group_Expenses:Category1')),
      findsOneWidget,
    );
    expect(find.text('Expenses:Category1:Item1'), findsNothing);

    await tester.enterText(find.byKey(const Key('accounts_search')), '招商银行');
    await tester.pumpAndSettle();
    expect(find.text('招商银行（Assets:Bank:CMB）'), findsOneWidget);
    expect(find.text('Expenses:Category1:Item1'), findsNothing);

    await tester.tap(find.byKey(const Key('accounts_search_clear')));
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(const Key('accounts_page_group_Expenses:Category1')),
    );
    await tester.pumpAndSettle();
    expect(find.text('Expenses:Category1:Item1'), findsOneWidget);
  });
}
