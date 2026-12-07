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

  /// open 的字符串 meta（含 name）。原始行始终完整保留。
  final Map<String, String> metadata;

  /// 可选 booking method（如 FIFO）。本软件生成的显式批次不依赖它。
  final String? bookingMethod;

  const OpenEntry(
    super.rawLines, {
    required this.date,
    required this.account,
    this.currencies = const [],
    this.name,
    this.metadata = const {},
    this.bookingMethod,
  });

  bool get isBroker => metadata['type'] == 'broker';
}

final class CloseEntry extends LedgerEntry {
  final String date;
  final String account;
  const CloseEntry(super.rawLines, {required this.date, required this.account});
}

final class CommodityEntry extends LedgerEntry {
  final String date;
  final String currency;
  final Map<String, String> metadata;

  const CommodityEntry(
    super.rawLines, {
    required this.date,
    required this.currency,
    this.metadata = const {},
  });

  String? get name => metadata['name'];
  String? get code => metadata['code'];
  String? get market => metadata['market'];
  String? get type => metadata['type'];
  String? get quoteCurrency => metadata['quote'];

  bool get isSecurity => const {'stock', 'fund', 'etf'}.contains(type);
}

/// 证券价格/基金净值指令：`YYYY-MM-DD price COMMODITY amount CURRENCY`。
final class PriceEntry extends LedgerEntry {
  final String date;
  final String commodity;
  final Amount amount;
  final Map<String, String> metadata;

  const PriceEntry(
    super.rawLines, {
    required this.date,
    required this.commodity,
    required this.amount,
    this.metadata = const {},
  });
}

final class BalanceEntry extends LedgerEntry {
  final String date;
  final String account;
  final Amount amount;
  const BalanceEntry(
    super.rawLines, {
    required this.date,
    required this.account,
    required this.amount,
  });
}

final class TransactionEntry extends LedgerEntry {
  final Transaction txn;

  /// 含成本/价格/无法解析的 posting，M1 不参与平衡校验与报表。
  final bool hasComplexPostings;

  const TransactionEntry(
    super.rawLines, {
    required this.txn,
    this.hasComplexPostings = false,
  });
}
