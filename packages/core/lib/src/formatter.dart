import 'amount.dart';
import 'transaction.dart';

/// 序列化本软件新写入的交易（格式约定见 ADR-0002）。
List<String> formatTransaction(Transaction txn) {
  final header = txn.payee == null
      ? '${txn.date} * "${txn.narration}"'
      : '${txn.date} * "${txn.payee}" "${txn.narration}"';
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
    if (cost.label != null) buffer.write(', "${cost.label}"');
    buffer.write('}');
  }
  final price = p.price;
  if (price != null) buffer.write(' @ $price');
  return buffer.toString();
}
