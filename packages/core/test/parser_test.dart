import 'package:master_bean_core/master_bean_core.dart';
import 'package:master_bean_core/src/parser.dart' show parseSingleEntry;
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

  group('解析器边界与异常输入', () {
    test('支持 txn / ! 标记及单字符串摘要规则', () {
      const text =
          '2026-01-02 txn "只有摘要"\n'
          '  Expenses:Food  10 CNY\n'
          '  Assets:Bank  -10 CNY\n'
          '2026-01-03 ! "商家" "备注"\n'
          '  Expenses:Food  20 CNY\n'
          '  Assets:Bank  -20 CNY\n';
      final doc = LedgerDocument.parse(text);
      final txns = doc.transactions.toList();
      expect(txns, hasLength(2));
      expect(txns.first.txn.payee, isNull);
      expect(txns.first.txn.narration, '只有摘要');
      expect(txns.last.txn.payee, '商家');
      expect(txns.last.txn.narration, '备注');
      expect(doc.toText(), text);
    });

    test('posting 行内注释被忽略，metadata 与非法缩进行不参与 posting', () {
      const text =
          '2026-01-02 * "午餐"\n'
          '  Expenses:Food  35.00 CNY ; 备注\n'
          '  note: "不应成为 posting"\n'
          '  bad\n'
          '  Assets:Bank  -35.00 CNY ; 另一条备注\n';
      final doc = LedgerDocument.parse(text);
      final txn = doc.transactions.single.txn;
      expect(txn.postings, hasLength(2));
      expect(txn.postings.first.account, 'Expenses:Food');
      expect(txn.postings.first.amount.toString(), '35.00 CNY');
      expect(txn.postings.last.account, 'Assets:Bank');
      expect(doc.transactions.single.hasComplexPostings, isFalse);
      expect(doc.toText(), text);
    });

    test('不支持的 posting 语法标为 complex 且保留账户', () {
      final cases = <String, String>{
        '总价语法 @@': '  Assets:Stock  10 AAPL {150 USD} @@ 1500 USD',
        '总成本语法 {{}}': '  Assets:Stock  10 AAPL {{1500 USD}}',
        '成本缺少右花括号': '  Assets:Stock  10 AAPL {150 USD',
        '成本非正数': '  Assets:Stock  10 AAPL {0 USD}',
        '成本非法日期': '  Assets:Stock  10 AAPL {150 USD, 2026-02-30}',
        '成本部分过多':
            '  Assets:Stock  10 AAPL {150 USD, 2026-01-01, "a", "b"}',
        '成交价为零': '  Assets:Stock  10 AAPL @ 0 CNY',
        '成交价为负': '  Assets:Stock  10 AAPL @ -1 CNY',
        '小写币种': '  Assets:Stock  10 aapl',
        '金额非数字': '  Assets:Stock  abc CNY',
        '多余尾部内容': '  Assets:Stock  10 AAPL extra',
        '成交价不完整': '  Assets:Stock  10 AAPL @',
      };
      for (final entry in cases.entries) {
        final text = '2026-01-02 * "复杂"\n${entry.value}\n  Assets:Cash  -1 CNY\n';
        final doc = LedgerDocument.parse(text);
        final txnEntry = doc.transactions.single;
        expect(
          txnEntry.hasComplexPostings,
          isTrue,
          reason: entry.key,
        );
        expect(
          txnEntry.txn.postings.first.account,
          'Assets:Stock',
          reason: entry.key,
        );
        expect(doc.toText(), text, reason: entry.key);
      }
    });

    test('成本 label 支持逗号与转义引号', () {
      const text =
          '2026-01-02 * "买入"\n'
          '  Assets:Stock  2 AAPL {10 USD, 2026-01-05, "批次, \\"甲\\""}\n'
          '  Assets:Cash  -20 USD\n';
      final doc = LedgerDocument.parse(text);
      final entry = doc.transactions.single;
      expect(entry.hasComplexPostings, isFalse);
      final cost = entry.txn.postings.first.cost!;
      expect(cost.date, '2026-01-05');
      expect(cost.label, '批次, "甲"');
      expect(cost.number.toPlainString(), '10');
    });

    test('参数缺失或非法的指令保留为 RawEntry 且 round-trip 无损', () {
      const text =
          '2026-01-01 open\n'
          '2026-01-01 open Foo:Bar\n'
          '2026-01-01 close\n'
          '2026-01-01 commodity\n'
          '2026-01-01 balance Assets:Bank 10\n'
          '2026-01-01 balance Assets:Bank abc CNY\n'
          '2026-01-01 price AAPL 10\n'
          '2026-01-01 price aapl 10 CNY\n'
          '2026-01-01 price AAPL 10 cny\n'
          '2026-01-01 price AAPL abc CNY\n'
          '2026-01-01 pad Assets:Bank Equity:Opening-Balances\n';
      final doc = LedgerDocument.parse(text);
      expect(doc.entries.every((e) => e is RawEntry), isTrue);
      expect(
        doc.entries
            .whereType<RawEntry>()
            .where((e) => e.rawLines.any((l) => l.isNotEmpty))
            .length,
        11,
      );
      expect(doc.toText(), text);
    });

    test('parseSingleEntry 空列表安全返回 RawEntry', () {
      final empty = parseSingleEntry(const []);
      expect(empty, isA<RawEntry>());
      expect(empty.rawLines, isEmpty);

      final raw = parseSingleEntry(const ['option "title" "x"']);
      expect(raw, isA<RawEntry>());
      expect(raw.rawLines, ['option "title" "x"']);

      final parsed = parseSingleEntry(const [
        '2026-01-01 open Assets:Bank CNY',
      ]);
      expect(parsed, isA<OpenEntry>());
      expect((parsed as OpenEntry).account, 'Assets:Bank');
    });
  });
}
