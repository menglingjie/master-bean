import 'package:master_bean_core/master_bean_core.dart';
import 'package:test/test.dart';

Posting p(String account, [String? amount, String currency = 'CNY']) => Posting(
  account,
  amount == null ? null : Amount(Decimal.parse(amount), currency),
);

void main() {
  group('checkBalance', () {
    test('平衡交易', () {
      final txn = Transaction(
        date: '2026-12-04',
        postings: [p('Expenses:Food', '35.00'), p('Assets:Bank', '-35.00')],
      );
      expect(checkBalance(txn).balanced, isTrue);
    });

    test('不平衡交易报告差额', () {
      final txn = Transaction(
        date: '2026-12-04',
        postings: [p('Expenses:Food', '35.00'), p('Assets:Bank', '-30.00')],
      );
      final report = checkBalance(txn);
      expect(report.balanced, isFalse);
      expect(report.residuals['CNY']!.toPlainString(), '5.00');
    });

    test('空 posting 视为未平衡', () {
      final txn = Transaction(
        date: '2026-12-04',
        postings: [p('Expenses:Food', '35.00'), p('Assets:Bank')],
      );
      final report = checkBalance(txn);
      expect(report.balanced, isFalse);
      expect(report.hasEmptyPosting, isTrue);
    });

    test('成本优先于价格计算 weight', () {
      final txn = Transaction(
        date: '2026-03-01',
        postings: [
          Posting(
            'Assets:Investments:HTZQ:SH-600519',
            Amount(Decimal.parse('-100'), 'SH-600519'),
            Cost(Decimal.parse('1500'), 'CNY', date: '2026-01-05'),
            Amount(Decimal.parse('1680'), 'CNY'),
          ),
          p('Assets:Investments:HTZQ:Cash', '167995'),
          p('Expenses:Investments:Fees', '5'),
          p('Income:Investments:Gains', '-18000'),
        ],
      );
      expect(checkBalance(txn).balanced, isTrue);
      expect(txn.postings.first.weight.toString(), '-150000.00 CNY');
    });

    test('只有价格时按价格计算 weight', () {
      final txn = Transaction(
        date: '2026-01-01',
        postings: [
          Posting(
            'Assets:US',
            Amount(Decimal.parse('10'), 'USD'),
            null,
            Amount(Decimal.parse('7.2'), 'CNY'),
          ),
          p('Assets:Cash', '-72'),
        ],
      );
      expect(checkBalance(txn).balanced, isTrue);
    });
  });

  group('autoBalance', () {
    test('补全唯一空 posting', () {
      final txn = Transaction(
        date: '2026-12-04',
        postings: [
          p('Expenses:Food', '35.00'),
          p('Expenses:Transport', '5.50'),
          p('Assets:Bank'),
        ],
      );
      final balanced = autoBalance(txn);
      expect(balanced.postings.last.amount.toString(), '-40.50 CNY');
      expect(checkBalance(balanced).balanced, isTrue);
    });

    test('多条空 posting 抛错', () {
      final txn = Transaction(
        date: '2026-12-04',
        postings: [p('Expenses:Food'), p('Assets:Bank')],
      );
      expect(() => autoBalance(txn), throwsStateError);
    });

    test('多币种拒绝自动平衡', () {
      final txn = Transaction(
        date: '2026-12-04',
        postings: [
          p('Expenses:Food', '35.00'),
          p('Assets:Bank', '-5.00', 'USD'),
          p('Assets:Cash'),
        ],
      );
      expect(() => autoBalance(txn), throwsStateError);
    });

    test('带成本或价格的空 posting 拒绝自动平衡', () {
      final txn = Transaction(
        date: '2026-12-04',
        postings: [
          p('Expenses:Food', '35.00'),
          Posting(
            'Assets:Bank',
            null,
            Cost(Decimal.parse('1'), 'CNY'),
          ),
        ],
      );
      try {
        autoBalance(txn);
        fail('应抛出 StateError');
      } on StateError catch (error) {
        expect(
          (error as CoreStructuredError).coreError.code,
          CoreErrorCode.autoBalanceEmptyPostingWithCostOrPrice,
        );
      }
    });

    test('没有空 posting 且不平衡时拒绝自动平衡', () {
      final txn = Transaction(
        date: '2026-12-04',
        postings: [
          p('Expenses:Food', '35.00'),
          p('Assets:Bank', '-30.00'),
        ],
      );
      try {
        autoBalance(txn);
        fail('应抛出 StateError');
      } on StateError catch (error) {
        expect(
          (error as CoreStructuredError).coreError.code,
          CoreErrorCode.autoBalanceNeedsOneEmptyPosting,
        );
      }
    });

    test('空 posting 视为未平衡且多币种分别保留差额', () {
      final txn = Transaction(
        date: '2026-12-04',
        postings: [
          p('Expenses:Food', '35.00'),
          p('Assets:Bank', '-30.00'),
          p('Assets:US', '5.00', 'USD'),
          p('Expenses:Travel', '-2.00', 'USD'),
        ],
      );
      final report = checkBalance(txn);
      expect(report.balanced, isFalse);
      expect(report.residuals['CNY']!.toPlainString(), '5.00');
      expect(report.residuals['USD']!.toPlainString(), '3.00');
      expect(const BalanceReport({}, hasEmptyPosting: true).balanced, isFalse);
    });
  });
}
