import 'package:master_bean_core/master_bean_core.dart';
import 'package:test/test.dart';

void main() {
  group('LedgerDocument 写前校验', () {
    test('validateOpen 不修改文档，appendOpen 仍复用同一校验', () {
      final doc = LedgerDocument.parse('2026-01-01 open Assets:Cash CNY\n');
      final before = doc.toText();
      final revision = doc.revision;

      doc.validateOpen(date: '2026-01-02', account: 'Assets:Bank');
      expect(doc.toText(), before);
      expect(doc.revision, revision);

      expect(
        () => doc.validateOpen(date: '2026-01-02', account: 'Assets:Cash'),
        throwsStateError,
      );
      expect(
        () => doc.validateOpen(
          date: '2026-01-02',
          account: 'Assets:Bank',
          currencies: ['cny'],
        ),
        throwsArgumentError,
      );
      expect(doc.toText(), before);
      expect(doc.revision, revision);

      doc.appendOpen(
        date: '2026-01-02',
        account: 'Assets:Bank',
        currencies: ['USD'],
      );
      expect(doc.openDirectives, hasLength(2));
    });

    test('validatePrice 不修改文档，appendPrice 仍复用同一校验', () {
      final doc = LedgerDocument.parse('');
      final revision = doc.revision;

      doc.validatePrice(
        date: '2026-01-02',
        commodity: 'SH-600519',
        amount: Amount(Decimal.parse('1680'), 'CNY'),
      );
      expect(doc.prices, isEmpty);
      expect(doc.revision, revision);

      expect(
        () => doc.validatePrice(
          date: '2026-01-02',
          commodity: 'SH-600519',
          amount: Amount(Decimal.fromInt(0), 'CNY'),
        ),
        throwsArgumentError,
      );
      expect(
        () => doc.validatePrice(
          date: '2026-01-02',
          commodity: 'SH-600519',
          amount: Amount(Decimal.parse('1.5'), 'cny'),
        ),
        throwsArgumentError,
      );
      expect(doc.prices, isEmpty);
      expect(doc.revision, revision);

      doc.appendPrice(
        date: '2026-01-02',
        commodity: 'SH-600519',
        amount: Amount(Decimal.parse('1680'), 'CNY'),
      );
      expect(doc.prices, hasLength(1));
    });
  });

  group('LedgerDocument 严格日历日期校验', () {
    test('非法日历日期在所有写入路径被拒绝', () {
      final doc = LedgerDocument.parse(
        '2026-01-01 open Assets:Bank CNY\n'
        '2026-01-01 open Assets:Fund CNY\n',
      );

      expect(
        () => doc.appendOpen(date: '2026-13-01', account: 'Assets:Cash'),
        throwsArgumentError,
      );
      expect(
        () => doc.appendClose(date: '2026-00-10', account: 'Assets:Bank'),
        throwsArgumentError,
      );
      expect(
        () => doc.appendTransaction(
          Transaction(
            date: '2026-02-30',
            postings: [
              Posting('Assets:Bank', Amount(Decimal.parse('1'), 'CNY')),
              Posting('Expenses:Food', Amount(Decimal.parse('-1'), 'CNY')),
            ],
          ),
        ),
        throwsArgumentError,
      );
      expect(
        () => doc.appendTransaction(
          Transaction(
            date: '2026-01-05',
            postings: [
              Posting(
                'Assets:Fund',
                Amount(Decimal.parse('1'), 'AAPL'),
                Cost(Decimal.parse('10'), 'CNY', date: '2026-02-30'),
              ),
              Posting('Assets:Bank', Amount(Decimal.parse('-10'), 'CNY')),
            ],
          ),
        ),
        throwsArgumentError,
      );
      expect(
        () => doc.appendCommodity(date: '2026-13-01', currency: 'AAPL'),
        throwsArgumentError,
      );
      expect(
        () => doc.appendPrice(
          date: '2026-02-30',
          commodity: 'AAPL',
          amount: Amount(Decimal.parse('10'), 'CNY'),
        ),
        throwsArgumentError,
      );

      final entry = doc.openDirectives.first;
      expect(
        () => doc.editAccount(entry, date: '2026-02-30'),
        throwsArgumentError,
      );
    });

    test('合法闰年日期通过', () {
      final doc = LedgerDocument.parse('');
      doc.appendOpen(
        date: '2024-02-29',
        account: 'Assets:Bank',
        currencies: ['CNY'],
      );
      doc.appendTransaction(
        Transaction(
          date: '2024-02-29',
          postings: [
            Posting('Assets:Bank', Amount(Decimal.parse('1'), 'CNY')),
            Posting('Expenses:Food', Amount(Decimal.parse('-1'), 'CNY')),
          ],
        ),
      );
      expect(doc.transactions.single.txn.date, '2024-02-29');
    });
  });
}
