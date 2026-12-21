import 'package:master_bean_core/master_bean_core.dart';
import 'package:test/test.dart';

const sample = '''; 示例账本
option "title" "示例"
2026-01-01 open Assets:Bank:ICBC CNY
2026-01-01 open Expenses:Food
2026-01-01 commodity CNY

2026-01-02 * "午餐"
  Expenses:Food  35.00 CNY
  Assets:Bank:ICBC  -35.00 CNY

2026-01-03 balance Assets:Bank:ICBC  9965.00 CNY
2026-01-04 pad Assets:Bank:ICBC Equity:Opening-Balances
2026-01-05 close Expenses:Old
2026-12-31 * "含成本的交易"
  Assets:Stock  10 AAPL {150.00 USD}
  Assets:Bank:ICBC
''';

void main() {
  group('LedgerDocument.parse', () {
    final doc = LedgerDocument.parse(sample);

    test('识别各类指令', () {
      expect(doc.openDirectives.length, 2);
      expect(doc.openDirectives.first.account, 'Assets:Bank:ICBC');
      expect(doc.openDirectives.first.currencies, ['CNY']);
      expect(doc.entries.whereType<CommodityEntry>().length, 1);
      expect(
        doc.entries.whereType<BalanceEntry>().single.amount.toString(),
        '9965.00 CNY',
      );
      expect(
        doc.entries.whereType<CloseEntry>().single.account,
        'Expenses:Old',
      );
      // option、注释、pad 等保留为 RawEntry
      expect(doc.entries.whereType<RawEntry>().length, greaterThan(0));
    });

    test('解析交易与 posting', () {
      final txns = doc.transactions.toList();
      expect(txns.length, 2);
      final t = txns.first;
      expect(t.txn.date, '2026-01-02');
      expect(t.txn.narration, '午餐');
      expect(t.txn.postings, hasLength(2));
      expect(t.txn.postings.first.account, 'Expenses:Food');
      expect(t.txn.postings.first.amount!.number.toPlainString(), '35.00');
      expect(t.hasComplexPostings, isFalse);
      expect(checkBalance(t.txn).balanced, isTrue);
    });

    test('含成本 posting 解析为支持的投资交易', () {
      final t = doc.transactions.last;
      expect(t.hasComplexPostings, isFalse);
      final posting = t.txn.postings.first;
      expect(posting.amount!.currency, 'AAPL');
      expect(posting.cost!.number.toPlainString(), '150.00');
      expect(posting.cost!.currency, 'USD');
      // 留空的现金腿仍保留，等待补全。
      expect(t.txn.postings.last.amount, isNull);
    });

    test('payee 与 narration 分离', () {
      const text =
          '2026-01-02 * "麦当劳" "午餐"\n'
          '  Expenses:Food  35.00 CNY\n'
          '  Assets:Bank:ICBC  -35.00 CNY\n';
      final doc = LedgerDocument.parse(text);
      final txn = doc.transactions.single.txn;
      expect(txn.payee, '麦当劳');
      expect(txn.narration, '午餐');
    });

    test('空收款方占位解析为无收款方', () {
      const text =
          '2026-12-04 * "" "买早餐"\n'
          '  Expenses:Food:Groceries  221.70 CNY\n'
          '  Assets:Alipay:YuEBao  -221.70 CNY\n';
      final txn = LedgerDocument.parse(text).transactions.single.txn;
      expect(txn.payee, isNull);
      expect(txn.narration, '买早餐');
    });

    test('round-trip 无损', () {
      expect(doc.toText(), sample);
    });

    test('CRLF round-trip 无损', () {
      const text =
          '2026-01-01 open Assets:Bank\r\n'
          '2026-01-02 * "午餐"\r\n'
          '  Expenses:Food  35.00 CNY\r\n';
      final doc = LedgerDocument.parse(text);
      expect(doc.toText(), text);
    });

    test('非法日历日期保留为 RawEntry，不解析成交易', () {
      const text =
          '2026-02-30 open Assets:Bank\n'
          '2026-02-30 * "非法日期"\n'
          '  Expenses:Food  35.00 CNY\n'
          '  Assets:Bank  -35.00 CNY\n';
      final doc = LedgerDocument.parse(text);
      expect(doc.transactions, isEmpty);
      expect(doc.openDirectives, isEmpty);
      expect(doc.entries.whereType<RawEntry>(), isNotEmpty);
      expect(doc.toText(), text);
    });
  });
}
