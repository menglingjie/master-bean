import 'package:master_bean_core/master_bean_core.dart';
import 'package:test/test.dart';

void main() {
  group('投资语法解析', () {
    test('open/commodity meta、成本日期、价格与 price 指令', () {
      const text = '''2026-01-01 open Assets:Investments:HTZQ
  name: "华泰证券"
  type: "broker"
2026-01-01 open Assets:Investments:HTZQ:SH-600519 SH-600519 "FIFO"
2026-01-01 commodity SH-600519
  name: "贵州茅台"
  code: "600519"
  market: "A"
  type: "stock"
  quote: "CNY"
2026-01-05 * "买入"
  Assets:Investments:HTZQ:Cash  -150000.00 CNY
  Assets:Investments:HTZQ:SH-600519  100 SH-600519 {1500.00 CNY, 2026-01-05}
2026-03-01 * "卖出"
  Assets:Investments:HTZQ:SH-600519  -100 SH-600519 {1500.00 CNY, 2026-01-05} @ 1680.00 CNY
  Assets:Investments:HTZQ:Cash  168000.00 CNY
  Income:Investments:Gains  -18000.00 CNY
2026-03-02 price SH-600519 1700.1234 CNY
  source: "manual"
''';
      final doc = LedgerDocument.parse(text);
      final broker = doc.openDirectives.first;
      expect(broker.isBroker, isTrue);
      expect(broker.name, '华泰证券');
      expect(doc.openDirectives.last.bookingMethod, 'FIFO');
      final commodity = doc.commodities.single;
      expect(commodity.isSecurity, isTrue);
      expect(commodity.code, '600519');
      expect(commodity.quoteCurrency, 'CNY');

      final sale = doc.transactions.last.txn.postings.first;
      expect(sale.cost!.date, '2026-01-05');
      expect(sale.price!.number.toPlainString(), '1680.00');
      expect(doc.prices.single.amount.number.toPlainString(), '1700.1234');
      expect(doc.prices.single.metadata['source'], 'manual');
      expect(doc.toText(), text);
    });

    test('不支持的 @@ 与 {{...}} 保持 complex 且 round-trip 无损', () {
      const text = '''2026-01-01 * "总价"
  Assets:Stock  10 AAPL {150.00 USD} @@ 1600.00 USD
  Assets:Cash  -1600.00 USD
2026-01-02 * "总成本"
  Assets:Stock  10 AAPL {{1500.00 USD}}
  Assets:Cash  -1500.00 USD
''';
      final doc = LedgerDocument.parse(text);
      expect(
        doc.transactions.map((e) => e.hasComplexPostings),
        everyElement(isTrue),
      );
      expect(doc.toText(), text);
    });

    test('formatPosting 序列化成本、日期与价格后可重新解析', () {
      final posting = Posting(
        'Assets:Investments:HTZQ:SH-600519',
        Amount(Decimal.parse('-50'), 'SH-600519'),
        Cost(Decimal.parse('1600'), 'CNY', date: '2026-02-10'),
        Amount(Decimal.parse('1680'), 'CNY'),
      );
      expect(
        formatPosting(posting),
        'Assets:Investments:HTZQ:SH-600519  -50.00 SH-600519 '
        '{1600.00 CNY, 2026-02-10} @ 1680.00 CNY',
      );
      final doc = LedgerDocument.parse(
        '2026-03-01 * "卖出"\n'
        '  ${formatPosting(posting)}\n',
      );
      final parsed = doc.transactions.single.txn.postings.single;
      expect(doc.transactions.single.hasComplexPostings, isFalse);
      expect(parsed.cost!.date, '2026-02-10');
      expect(parsed.price!.number.toPlainString(), '1680.00');
    });
  });
}
