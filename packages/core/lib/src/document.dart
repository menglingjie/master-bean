import 'account.dart';
import 'amount.dart';
import 'entries.dart';
import 'formatter.dart';
import 'parser.dart';
import 'transaction.dart';

/// 账本文档：条目列表 + 行尾符，序列化即拼接原始行，保证无损。
final class LedgerDocument {
  final List<LedgerEntry> entries;
  final String lineSeparator;

  LedgerDocument._(this.entries, this.lineSeparator);

  factory LedgerDocument.parse(String text) {
    final sep = text.contains('\r\n') ? '\r\n' : '\n';
    final lines = text.replaceAll('\r\n', '\n').split('\n');
    return LedgerDocument._(parseEntries(lines), sep);
  }

  String toText() => entries
      .map((e) => e.rawLines.join(lineSeparator))
      .join(lineSeparator);

  Iterable<TransactionEntry> get transactions =>
      entries.whereType<TransactionEntry>();

  Iterable<OpenEntry> get openDirectives => entries.whereType<OpenEntry>();

  /// 追加交易：校验账户与日期，必要时自动补全空 posting；
  /// 不平衡且无法补全时抛 [StateError]，非法输入抛 [ArgumentError]。
  void appendTransaction(Transaction txn) {
    if (!RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(txn.date)) {
      throw ArgumentError('非法日期: ${txn.date}');
    }
    for (final p in txn.postings) {
      if (!Account.isValid(p.account)) {
        throw ArgumentError('非法账户: ${p.account}');
      }
    }
    var t = txn;
    if (!checkBalance(t).balanced) {
      t = autoBalance(t);
      if (!checkBalance(t).balanced) {
        throw StateError('交易未平衡，无法入账');
      }
    }
    _append(TransactionEntry(formatTransaction(t), txn: t));
  }

  /// 追加 open 账户指令；账户重复或非法时抛异常。
  void appendOpen({
    required String date,
    required String account,
    List<String> currencies = const [],
  }) {
    if (!RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(date)) {
      throw ArgumentError('非法日期: $date');
    }
    if (!Account.isValid(account)) {
      throw ArgumentError('非法账户: $account');
    }
    for (final c in currencies) {
      if (!Amount.isValidCurrency(c)) {
        throw ArgumentError('非法货币: $c');
      }
    }
    if (openDirectives.any((e) => e.account == account)) {
      throw StateError('账户已存在: $account');
    }
    final line = '$date open $account'
        '${currencies.isEmpty ? '' : ' ${currencies.join(',')}'}';
    _append(OpenEntry([line],
        date: date, account: account, currencies: currencies));
  }

  void _append(LedgerEntry entry) {
    // 空白文档（只有空行）视为空文档，避免追加后开头多余换行。
    if (entries.every((e) => e.rawLines.every((l) => l.trim().isEmpty))) {
      entries.clear();
    }
    if (entries.isNotEmpty && entries.last.rawLines.last.trim().isNotEmpty) {
      entries.add(const RawEntry(['']));
    }
    entries.add(entry);
    // 保证文件以换行结尾；该空行也充当与下一条追加内容的分隔。
    entries.add(const RawEntry(['']));
  }
}
