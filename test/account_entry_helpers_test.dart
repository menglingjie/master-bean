import 'package:flutter_test/flutter_test.dart';
import 'package:master_bean/account_templates.dart';
import 'package:master_bean/ui/account_entry_helpers.dart';
import 'package:master_bean_core/master_bean_core.dart';

void main() {
  group('suggestedAccountCurrency', () {
    final draft = Transaction(
      date: '2026-01-02',
      narration: '买猫粮',
      postings: [
        Posting(
          'Expenses:Pets',
          Amount(Decimal.parse('100'), 'USD'),
        ),
        const Posting('Assets:Cash'),
      ],
    );

    test('优先使用建议币种并去除空白', () {
      expect(
        suggestedAccountCurrency(
          const NewAccountSuggestion(
            account: 'Expenses:Pets',
            currency: '  HKD ',
          ),
          draft,
        ),
        'HKD',
      );
    });

    test('建议币种缺失时沿用草稿中该账户的金额币种', () {
      expect(
        suggestedAccountCurrency(
          const NewAccountSuggestion(account: 'Expenses:Pets'),
          draft,
        ),
        'USD',
      );
      expect(
        suggestedAccountCurrency(
          const NewAccountSuggestion(
            account: 'Expenses:Pets',
            currency: '  ',
          ),
          draft,
        ),
        'USD',
      );
    });

    test('无匹配 posting 或金额为空时回退 CNY', () {
      expect(
        suggestedAccountCurrency(
          const NewAccountSuggestion(account: 'Expenses:Other'),
          draft,
        ),
        'CNY',
      );
      final emptyAmountDraft = Transaction(
        date: '2026-01-02',
        postings: const [Posting('Expenses:Pets')],
      );
      expect(
        suggestedAccountCurrency(
          const NewAccountSuggestion(account: 'Expenses:Pets'),
          emptyAmountDraft,
        ),
        'CNY',
      );
    });
  });

  group('remapDraftAccount', () {
    test('相同路径原样返回同一对象', () {
      final draft = Transaction(
        date: '2026-01-02',
        postings: const [Posting('Expenses:Pets')],
      );
      expect(
        remapDraftAccount(draft, from: 'Expenses:Pets', to: 'Expenses:Pets'),
        same(draft),
      );
    });

    test('只替换匹配账户并保留成本、价格与其他字段', () {
      final draft = Transaction(
        date: '2026-01-02',
        payee: '商店',
        narration: '买猫粮',
        postings: [
          Posting(
            'Expenses:Pets',
            Amount(Decimal.parse('100'), 'CNY'),
            Cost(Decimal.parse('10'), 'CNY', date: '2026-01-01'),
            Amount(Decimal.parse('12'), 'CNY'),
          ),
          const Posting('Assets:Cash'),
        ],
      );
      final remapped = remapDraftAccount(
        draft,
        from: 'Expenses:Pets',
        to: 'Expenses:Food',
      );
      expect(remapped, isNot(same(draft)));
      expect(remapped.date, draft.date);
      expect(remapped.payee, draft.payee);
      expect(remapped.narration, draft.narration);
      expect(remapped.postings.first.account, 'Expenses:Food');
      expect(remapped.postings.first.amount, same(draft.postings.first.amount));
      expect(remapped.postings.first.cost, same(draft.postings.first.cost));
      expect(remapped.postings.first.price, same(draft.postings.first.price));
      expect(remapped.postings.last.account, 'Assets:Cash');
      expect(draft.postings.first.account, 'Expenses:Pets');
    });
  });

  group('account_templates', () {
    test('别名按语言选择，未知语言回退中文', () {
      const template = AccountTemplate(
        'Assets:Cash',
        '现金',
        labelEn: 'Cash',
      );
      expect(template.labelFor('zh'), '现金');
      expect(template.labelFor('zh-CN'), '现金');
      expect(template.labelFor('en'), 'Cash');
      expect(template.labelFor('en-US'), 'Cash');
      expect(template.labelFor('fr'), '现金');
      expect(template.labelFor(null), '现金');

      const noEnglish = AccountTemplate('Expenses:Food', '餐饮');
      expect(noEnglish.labelFor('en'), '餐饮');
    });

    test('默认账户模板与根账户中文标签', () {
      expect(defaultAccountTemplates, isNotEmpty);
      expect(
        defaultAccountTemplates.map((t) => t.account).toSet(),
        hasLength(defaultAccountTemplates.length),
      );
      expect(accountRootLabels.keys, Account.roots);
      expect(accountRootLabels['Assets'], '资产');
    });

    test('accountDisplay 有别名时附带账户路径', () {
      final withName = LedgerDocument.parse(
        '2026-01-01 open Assets:Bank CNY\n  name: "银行卡"\n',
      ).openDirectives.single;
      final noName = LedgerDocument.parse(
        '2026-01-01 open Assets:Cash CNY\n',
      ).openDirectives.single;
      expect(accountDisplay(withName), '银行卡（Assets:Bank）');
      expect(accountDisplay(noName), 'Assets:Cash');
    });
  });
}
