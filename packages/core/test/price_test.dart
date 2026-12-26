import 'package:master_bean_core/master_bean_core.dart';
import 'package:test/test.dart';

void main() {
  group('PriceBook', () {
    test('无报价时返回空历史与 null', () {
      final book = PriceBook.fromDocument(LedgerDocument.parse(''));
      expect(book.history('AAPL'), isEmpty);
      expect(book.latest('AAPL'), isNull);
    });

    test('price 指令优先于同日交易 @ 价格，与文件顺序无关', () {
      const text =
          '2026-03-01 price AAPL 110 USD\n'
          '2026-03-01 * "买入"\n'
          '  Assets:Investments:IB:AAPL  1 AAPL @ 100 USD\n'
          '  Assets:Cash  -100 USD\n';
      final book = PriceBook.fromDocument(LedgerDocument.parse(text));
      final quotes = book.history('AAPL');
      expect(quotes, hasLength(1));
      expect(quotes.single.amount.number.toPlainString(), '110');
      expect(quotes.single.fromPriceDirective, isTrue);
      expect(book.latest('AAPL')!.amount.number.toPlainString(), '110');
    });

    test('没有 price 指令时回退交易 @，同日多条最后一条生效', () {
      const text =
          '2026-03-01 * "买入一"\n'
          '  Assets:Investments:IB:AAPL  1 AAPL @ 100 USD\n'
          '  Assets:Cash  -100 USD\n'
          '2026-03-01 * "买入二"\n'
          '  Assets:Investments:IB:AAPL  1 AAPL @ 105 USD\n'
          '  Assets:Cash  -105 USD\n'
          '2026-03-02 * "卖出"\n'
          '  Assets:Investments:IB:AAPL  -1 AAPL @ 120 USD\n'
          '  Assets:Cash  120 USD\n';
      final book = PriceBook.fromDocument(LedgerDocument.parse(text));
      final quotes = book.history('AAPL');
      expect(quotes.map((q) => q.date), ['2026-03-01', '2026-03-02']);
      expect(quotes.first.amount.number.toPlainString(), '105');
      expect(quotes.first.fromPriceDirective, isFalse);
      expect(book.latest('AAPL')!.amount.number.toPlainString(), '120');
    });

    test('历史列表不可变，onOrBefore 过滤未来报价', () {
      const text =
          '2026-03-01 price AAPL 100 USD\n'
          '2026-03-10 price AAPL 120 USD\n'
          '2026-03-20 price AAPL 130 USD\n';
      final book = PriceBook.fromDocument(LedgerDocument.parse(text));
      final history = book.history('AAPL');
      expect(() => history.add(history.first), throwsUnsupportedError);
      expect(
        book.latest('AAPL', onOrBefore: '2026-03-09')!
            .amount
            .number
            .toPlainString(),
        '100',
      );
      expect(
        book.latest('AAPL', onOrBefore: '2026-03-10')!
            .amount
            .number
            .toPlainString(),
        '120',
      );
      expect(book.latest('AAPL', onOrBefore: '2026-02-28'), isNull);
      expect(
        book.latest('AAPL')!.amount.number.toPlainString(),
        '130',
      );
    });

    test('同日多条 price 指令最后一条生效且不重复保存', () {
      const text =
          '2026-03-01 price AAPL 100 USD\n'
          '2026-03-01 price AAPL 101 USD\n'
          '2026-03-02 price AAPL 102 USD\n';
      final book = PriceBook.fromDocument(LedgerDocument.parse(text));
      final history = book.history('AAPL');
      expect(history, hasLength(2));
      expect(history.first.amount.number.toPlainString(), '101');
      expect(history.last.date, '2026-03-02');
    });
  });
}
