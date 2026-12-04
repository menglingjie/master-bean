import 'amount.dart';
import 'transaction.dart';

/// 账本条目：所有条目都保留原始行文本，保证无损 round-trip（ADR-0002）。
sealed class LedgerEntry {
  final List<String> rawLines;
  const LedgerEntry(this.rawLines);
}

/// 未识别/不参与计算的条目（注释、空行、option、include 等），原样保留。
final class RawEntry extends LedgerEntry {
  const RawEntry(super.rawLines);
}

final class OpenEntry extends LedgerEntry {
  final String date;
  final String account;
  final List<String> currencies;

  /// 账户备注名称（中文别名），来自 open 的 `name: "..."` meta 行。
  final String? name;

  const OpenEntry(super.rawLines,
      {required this.date,
      required this.account,
      this.currencies = const [],
      this.name});
}

final class CloseEntry extends LedgerEntry {
  final String date;
  final String account;
  const CloseEntry(super.rawLines, {required this.date, required this.account});
}

final class CommodityEntry extends LedgerEntry {
  final String date;
  final String currency;
  const CommodityEntry(super.rawLines,
      {required this.date, required this.currency});
}

final class BalanceEntry extends LedgerEntry {
  final String date;
  final String account;
  final Amount amount;
  const BalanceEntry(super.rawLines,
      {required this.date, required this.account, required this.amount});
}

final class TransactionEntry extends LedgerEntry {
  final Transaction txn;

  /// 含成本/价格/无法解析的 posting，M1 不参与平衡校验与报表。
  final bool hasComplexPostings;

  const TransactionEntry(super.rawLines,
      {required this.txn, this.hasComplexPostings = false});
}
