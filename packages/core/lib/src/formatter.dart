import 'transaction.dart';

/// 序列化本软件新写入的交易（格式约定见 ADR-0002）。
List<String> formatTransaction(Transaction txn) {
  final header = txn.payee == null
      ? '${txn.date} * "${txn.narration}"'
      : '${txn.date} * "${txn.payee}" "${txn.narration}"';
  return [
    header,
    for (final p in txn.postings)
      '  ${p.account}${p.amount == null ? '' : '  ${p.amount}'}',
  ];
}
