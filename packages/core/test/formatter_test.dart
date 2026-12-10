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

    test('写入后可再解析出同样的收款方与摘要', () {
      final doc = LedgerDocument.parse('');
      doc.appendTransaction(_txn());
      final txn = LedgerDocument.parse(doc.toText()).transactions.single.txn;
      expect(txn.payee, isNull);
      expect(txn.narration, '买早餐');
    });
  });
}
