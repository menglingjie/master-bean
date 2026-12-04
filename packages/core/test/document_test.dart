import 'package:master_bean_core/master_bean_core.dart';
import 'package:test/test.dart';

void main() {
  group('appendTransaction', () {
    test('自动平衡并追加到文件末尾', () {
      final doc = LedgerDocument.parse(
          '2026-01-01 open Expenses:Food\n2026-01-01 open Assets:Bank\n');
      doc.appendTransaction(Transaction(
        date: '2026-01-02',
        payee: '公司楼下',
        narration: '午餐',
        postings: [
          Posting('Expenses:Food', Amount(Decimal.parse('35'), 'CNY')),
          const Posting('Assets:Bank'),
        ],
      ));
      expect(doc.toText(),
          '2026-01-01 open Expenses:Food\n2026-01-01 open Assets:Bank\n'
          '\n'
          '2026-01-02 * "公司楼下" "午餐"\n'
          '  Expenses:Food  35 CNY\n'
          '  Assets:Bank  -35 CNY\n');
      // 追加后重新解析仍平衡
      final reparsed = LedgerDocument.parse(doc.toText());
      expect(checkBalance(reparsed.transactions.single.txn).balanced, isTrue);
    });

    test('连续追加两笔，格式与平衡均正确', () {
      final doc = LedgerDocument.parse('');
      for (final (i, day) in ['02', '03'].indexed) {
        doc.appendTransaction(Transaction(
          date: '2026-01-$day',
          narration: '午餐$i',
          postings: [
            Posting('Expenses:Food', Amount(Decimal.parse('35'), 'CNY')),
            const Posting('Assets:Bank'),
          ],
        ));
      }
      expect(doc.toText(),
          '2026-01-02 * "午餐0"\n'
          '  Expenses:Food  35 CNY\n'
          '  Assets:Bank  -35 CNY\n'
          '\n'
          '2026-01-03 * "午餐1"\n'
          '  Expenses:Food  35 CNY\n'
          '  Assets:Bank  -35 CNY\n');
      final reparsed = LedgerDocument.parse(doc.toText());
      expect(reparsed.transactions, hasLength(2));
      for (final t in reparsed.transactions) {
        expect(checkBalance(t.txn).balanced, isTrue);
      }
    });

    test('appendOpen 追加账户并拒绝重复', () {
      final doc = LedgerDocument.parse('');
      doc.appendOpen(
          date: '2026-12-04', account: 'Assets:Cash', currencies: ['CNY']);
      doc.appendOpen(date: '2026-12-04', account: 'Expenses:Food');
      expect(doc.toText(),
          '2026-12-04 open Assets:Cash CNY\n'
          '\n'
          '2026-12-04 open Expenses:Food\n');
      expect(doc.openDirectives, hasLength(2));
      expect(
        () => doc.appendOpen(date: '2026-12-04', account: 'Assets:Cash'),
        throwsStateError,
      );
      expect(
        () => doc.appendOpen(date: '2026-12-04', account: 'Foo:Bar'),
        throwsArgumentError,
      );
      expect(
        () => doc.appendOpen(
            date: '2026-12-04', account: 'Assets:Bank', currencies: ['cny']),
        throwsArgumentError,
      );
    });

    test('不平衡且无法补全时抛 StateError', () {
      final doc = LedgerDocument.parse('');
      expect(
        () => doc.appendTransaction(Transaction(date: '2026-01-02', postings: [
          Posting('Expenses:Food', Amount(Decimal.parse('35'), 'CNY')),
          Posting('Assets:Bank', Amount(Decimal.parse('-30'), 'CNY')),
        ])),
        throwsStateError,
      );
    });

    test('非法账户与日期抛 ArgumentError', () {
      final doc = LedgerDocument.parse('');
      expect(
        () => doc.appendTransaction(Transaction(date: '2026-01-02', postings: [
          Posting('Foo:Bar', Amount(Decimal.parse('35'), 'CNY')),
          const Posting('Assets:Bank'),
        ])),
        throwsArgumentError,
      );
      expect(
        () => doc.appendTransaction(Transaction(date: '01/02', postings: [
          Posting('Expenses:Food', Amount(Decimal.parse('35'), 'CNY')),
          const Posting('Assets:Bank'),
        ])),
        throwsArgumentError,
      );
    });
  });
}
