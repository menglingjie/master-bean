import 'amount.dart';
import 'beancount_string.dart';
import 'transaction.dart';

/// 序列化本软件新写入的交易（格式约定见 ADR-0002）。
///
/// beancount 交易头的两个字符串依次是「收款方」「摘要」。收款方未知时仍保留
/// 该位置并写空串（`2026-12-04 * "" "买早餐"`），使写入形状统一：
/// 之后补写收款方不必改动整行结构，解析时也能按位置区分收款方与摘要。
List<String> formatTransaction(Transaction txn) {
  final payee = encodeBeancountString(txn.payee ?? '');
  final narration = encodeBeancountString(txn.narration);
  final header = '${txn.date} * "$payee" "$narration"';
  return [header, for (final p in txn.postings) '  ${formatPosting(p)}'];
}

/// 序列化单条 posting，包含成本、买入日期与每份价格。
String formatPosting(Posting p) {
  final buffer = StringBuffer(p.account);
  final amount = p.amount;
  if (amount != null) buffer.write('  $amount');
  final cost = p.cost;
  if (cost != null) {
    buffer.write(' {${Amount(cost.number, cost.currency)}');
    if (cost.date != null) buffer.write(', ${cost.date}');
    if (cost.label != null) {
      buffer.write(', "${encodeBeancountString(cost.label!)}"');
    }
    buffer.write('}');
  }
  final price = p.price;
  if (price != null) buffer.write(' @ $price');
  return buffer.toString();
}
