import 'package:master_bean_core/master_bean_core.dart';
import 'package:test/test.dart';

Transaction _txn({String? payee, String narration = '买早餐'}) => Transaction(
  date: '2026-12-04',
  payee: payee,
  narration: narration,
  postings: [
    Posting('Expenses:Food:Groceries', Amount(Decimal.parse('221.70'), 'CNY')),
    Posting('Assets:Alipay:YuEBao', Amount(Decimal.parse('-221.70'), 'CNY')),
  ],
);

Transaction _specialCharTxn() => Transaction(
  date: '2026-01-01',
  payee: '他说"你好" C:\\temp',
  narration: '含引号的摘要\n第二行',
  postings: [
    Posting('Expenses:Food', Amount(Decimal.parse('35'), 'CNY')),
    const Posting('Assets:Bank'),
  ],
);

void main() {
  group('formatTransaction 交易头', () {
    test('有收款方时写收款方与摘要两个字符串', () {
      final lines = formatTransaction(_txn(payee: '包子铺'));
      expect(lines.first, '2026-12-04 * "包子铺" "买早餐"');
    });

    test('无收款方时保留收款方位置并写空串', () {
      final lines = formatTransaction(_txn());
      expect(lines.first, '2026-12-04 * "" "买早餐"');
    });

    test('收款方为空字符串时同样写空串', () {
      final lines = formatTransaction(_txn(payee: ''));
      expect(lines.first, '2026-12-04 * "" "买早餐"');
    });

    test('特殊字符被转义且不产生额外条目', () {
      final lines = formatTransaction(_specialCharTxn());
      expect(lines.first, r'2026-01-01 * "他说\"你好\" C:\\temp" "含引号的摘要\n第二行"');
      expect(lines, hasLength(3));

      final doc = LedgerDocument.parse('');
      doc.appendTransaction(_specialCharTxn());
      final reparsed = LedgerDocument.parse(doc.toText());
      expect(reparsed.transactions, hasLength(1));
      final txn = reparsed.transactions.single.txn;
      expect(txn.payee, '他说"你好" C:\\temp');
      expect(txn.narration, '含引号的摘要\n第二行');
    });

    test('写入后可再解析出同样的收款方与摘要', () {
      final doc = LedgerDocument.parse('');
      doc.appendTransaction(_txn());
      final txn = LedgerDocument.parse(doc.toText()).transactions.single.txn;
      expect(txn.payee, isNull);
      expect(txn.narration, '买早餐');
    });
  });

  group('formatPosting 成本 label', () {
    test('特殊字符被转义且可再解析', () {
      const label = '批次"一"\n第二行 C:\\temp';
      final txn = Transaction(
        date: '2026-01-01',
        narration: '买入',
        postings: [
          Posting(
            'Assets:Stock',
            Amount(Decimal.parse('10'), 'AAPL'),
            Cost(Decimal.parse('150'), 'USD', date: '2026-01-01', label: label),
          ),
          Posting('Assets:Cash', Amount(Decimal.parse('-1500'), 'USD')),
        ],
      );
      final line = formatPosting(txn.postings.first);
      expect(
        line,
        contains(r'{150.00 USD, 2026-01-01, "批次\"一\"\n第二行 C:\\temp"}'),
      );

      final doc = LedgerDocument.parse('');
      doc.appendTransaction(txn);
      final reparsed = LedgerDocument.parse(doc.toText());
      final cost = reparsed.transactions.single.txn.postings.first.cost!;
      expect(cost.label, label);
    });
  });
}
