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

  group('LedgerDocument 成本、价格与指令校验', () {
    Transaction txnWith(Posting posting) => Transaction(
      date: '2026-01-02',
      postings: [
        posting,
        Posting('Assets:Cash', Amount(Decimal.parse('-10'), 'CNY')),
      ],
    );

    test('非法成本被拒绝且保留结构化错误码，文档不变', () {
      final doc = LedgerDocument.parse('');
      final cases = <Posting, CoreErrorCode>{
        Posting(
          'Assets:Stock',
          Amount(Decimal.parse('1'), 'AAPL'),
          Cost(Decimal.parse('10'), 'cny'),
        ): CoreErrorCode.invalidCost,
        Posting(
          'Assets:Stock',
          Amount(Decimal.parse('1'), 'AAPL'),
          Cost(Decimal.parse('0'), 'USD'),
        ): CoreErrorCode.invalidCost,
        Posting(
          'Assets:Stock',
          Amount(Decimal.parse('1'), 'AAPL'),
          Cost(Decimal.parse('-1'), 'USD'),
        ): CoreErrorCode.invalidCost,
        Posting(
          'Assets:Stock',
          Amount(Decimal.parse('1'), 'AAPL'),
          Cost(Decimal.parse('10'), 'USD', date: '2026-02-30'),
        ): CoreErrorCode.invalidCostDate,
      };
      for (final entry in cases.entries) {
        try {
          doc.appendTransaction(txnWith(entry.key));
          fail('应拒绝非法成本');
        } on ArgumentError catch (error) {
          expect(error, isA<CoreStructuredError>());
          expect(
            (error as CoreStructuredError).coreError.code,
            entry.value,
          );
        }
        expect(doc.transactions, isEmpty);
        expect(doc.toText(), isEmpty);
        expect(doc.revision, 0);
      }
    });

    test('非法价格被拒绝且保留结构化错误码，文档不变', () {
      final doc = LedgerDocument.parse('');
      final cases = <Posting, CoreErrorCode>{
        Posting(
          'Assets:Stock',
          Amount(Decimal.parse('1'), 'AAPL'),
          null,
          Amount(Decimal.parse('10'), 'cny'),
        ): CoreErrorCode.invalidPrice,
        Posting(
          'Assets:Stock',
          Amount(Decimal.parse('1'), 'AAPL'),
          null,
          Amount(Decimal.parse('0'), 'USD'),
        ): CoreErrorCode.invalidPrice,
        Posting(
          'Assets:Stock',
          Amount(Decimal.parse('1'), 'AAPL'),
          null,
          Amount(Decimal.parse('-1'), 'USD'),
        ): CoreErrorCode.invalidPrice,
      };
      for (final entry in cases.entries) {
        try {
          doc.appendTransaction(txnWith(entry.key));
          fail('应拒绝非法价格');
        } on ArgumentError catch (error) {
          expect(
            (error as CoreStructuredError).coreError.code,
            entry.value,
          );
        }
        expect(doc.transactions, isEmpty);
        expect(doc.revision, 0);
      }
    });

    test('appendCommodity 拒绝重复代码、非法日期/币种/metadata', () {
      final doc = LedgerDocument.parse('');
      doc.appendCommodity(
        date: '2026-01-01',
        currency: 'AAPL',
        metadata: const {'name': '苹果', 'type': 'stock'},
      );
      final before = doc.toText();
      final revision = doc.revision;

      expect(
        () => doc.appendCommodity(date: '2026-01-02', currency: 'AAPL'),
        throwsStateError,
      );
      expect(
        () => doc.appendCommodity(date: '2026-02-30', currency: 'MSFT'),
        throwsArgumentError,
      );
      expect(
        () => doc.appendCommodity(date: '2026-01-02', currency: 'msft'),
        throwsArgumentError,
      );
      expect(
        () => doc.appendCommodity(
          date: '2026-01-02',
          currency: 'MSFT',
          metadata: const {'Name': '微软'},
        ),
        throwsArgumentError,
      );
      expect(doc.toText(), before);
      expect(doc.revision, revision);
      expect(doc.commodities, hasLength(1));
    });

    test('appendPrice 拒绝非法 metadata/日期/代码/价格，文档不变', () {
      final doc = LedgerDocument.parse('');
      final amount = Amount(Decimal.parse('10'), 'CNY');
      expect(
        () => doc.appendPrice(
          date: '2026-01-02',
          commodity: 'AAPL',
          amount: amount,
          metadata: const {'Source': 'manual'},
        ),
        throwsArgumentError,
      );
      expect(
        () => doc.appendPrice(
          date: '2026-02-30',
          commodity: 'AAPL',
          amount: amount,
        ),
        throwsArgumentError,
      );
      expect(
        () => doc.appendPrice(
          date: '2026-01-02',
          commodity: 'aapl',
          amount: amount,
        ),
        throwsArgumentError,
      );
      expect(
        () => doc.appendPrice(
          date: '2026-01-02',
          commodity: 'AAPL',
          amount: Amount(Decimal.parse('10'), 'cny'),
        ),
        throwsArgumentError,
      );
      expect(
        () => doc.appendPrice(
          date: '2026-01-02',
          commodity: 'AAPL',
          amount: Amount(Decimal.parse('-1'), 'CNY'),
        ),
        throwsArgumentError,
      );
      expect(doc.prices, isEmpty);
      expect(doc.revision, 0);
    });

    test('appendOpen 支持 booking method 并可与币种同时往返解析', () {
      final doc = LedgerDocument.parse('');
      doc.appendOpen(
        date: '2026-01-01',
        account: 'Assets:Fund',
        currencies: ['CNY', 'USD'],
        name: '基金',
        bookingMethod: 'FIFO',
      );
      expect(
        doc.toText(),
        '2026-01-01 open Assets:Fund CNY,USD "FIFO"\n'
        '  name: "基金"\n',
      );
      final open = LedgerDocument.parse(doc.toText()).openDirectives.single;
      expect(open.currencies, ['CNY', 'USD']);
      expect(open.bookingMethod, 'FIFO');
      expect(open.name, '基金');
    });

    test('editAccount 传空别名删除 name 行，只推进一次 revision', () {
      final doc = LedgerDocument.parse(
        '2026-01-01 open Assets:Bank CNY\n'
        '  name: "银行卡"\n'
        '  note: "保留"\n',
      );
      final entry = doc.openDirectives.single;
      final before = doc.revision;
      final updated = doc.editAccount(entry, name: '');
      expect(updated.name, isNull);
      expect(doc.openDirectives.single.name, isNull);
      expect(doc.toText(), isNot(contains('name: "')));
      expect(doc.toText(), contains('  note: "保留"'));
      expect(doc.revision, before + 1);
    });

    test('renameAccount 非法目标账户不修改文档且 revision 不变', () {
      final doc = LedgerDocument.parse(
        '2026-01-01 open Assets:Bank CNY\n'
        '2026-01-02 * "午餐"\n'
        '  Expenses:Food  10 CNY\n'
        '  Assets:Bank  -10 CNY\n',
      );
      final before = doc.toText();
      final revision = doc.revision;
      expect(
        () => doc.renameAccount('Assets:Bank', 'Foo:Bar'),
        throwsArgumentError,
      );
      expect(doc.toText(), before);
      expect(doc.revision, revision);
    });

    test('失效或外来的交易条目替换/删除抛 StateError 且不推进 revision', () {
      final doc = LedgerDocument.parse(
        '2026-01-02 * "午餐"\n'
        '  Expenses:Food  10 CNY\n'
        '  Assets:Bank  -10 CNY\n',
      );
      final other = LedgerDocument.parse(
        '2026-01-03 * "地铁"\n'
        '  Expenses:Transport  5 CNY\n'
        '  Assets:Bank  -5 CNY\n',
      );
      final foreign = other.transactions.single;
      final before = doc.toText();
      final revision = doc.revision;
      expect(() => doc.deleteTransaction(foreign), throwsStateError);
      expect(
        () => doc.replaceTransaction(
          foreign,
          Transaction(
            date: '2026-01-04',
            postings: [
              Posting('Expenses:Food', Amount(Decimal.parse('1'), 'CNY')),
              Posting('Assets:Bank', Amount(Decimal.parse('-1'), 'CNY')),
            ],
          ),
        ),
        throwsStateError,
      );
      expect(doc.toText(), before);
      expect(doc.revision, revision);
    });

    test('全空白文档追加指令不会在开头留下空行', () {
      final doc = LedgerDocument.parse('\n\n');
      doc.appendOpen(date: '2026-01-01', account: 'Assets:Cash');
      expect(doc.toText(), '2026-01-01 open Assets:Cash\n');
    });
  });
}
