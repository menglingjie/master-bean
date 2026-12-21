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
}
