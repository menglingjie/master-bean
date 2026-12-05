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
    final t = _prepare(txn);
    _append(TransactionEntry(formatTransaction(t), txn: t));
  }

  /// 删除已有交易，其他条目不受影响。
  void deleteTransaction(TransactionEntry entry) {
    final removed = entries.remove(entry);
    if (!removed) throw StateError('交易条目不存在');
  }

  /// 替换已有交易（编辑），原位置不变，其他条目不受影响。
  void replaceTransaction(TransactionEntry entry, Transaction txn) {
    final index = entries.indexOf(entry);
    if (index < 0) throw StateError('交易条目不存在');
    final t = _prepare(txn);
    entries[index] = TransactionEntry(formatTransaction(t), txn: t);
  }

  /// 校验账户与日期，必要时自动补全空 posting，返回可入账的交易。
  Transaction _prepare(Transaction txn) {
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
    return t;
  }

  /// 追加 open 账户指令；账户重复或非法时抛异常。
  /// [name] 为账户备注名称（中文别名），以 `name` meta 行写入，beancount 兼容。
  void appendOpen({
    required String date,
    required String account,
    List<String> currencies = const [],
    String? name,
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
    _append(OpenEntry(
        [line, if (name != null && name.isNotEmpty) '  name: "$name"'],
        date: date,
        account: account,
        currencies: currencies,
        name: name));
  }

  /// 更新账户备注名称：替换/新增/删除 `name` meta 行，其他行原样保留。
  /// [name] 为 null 或空字符串时删除别名。
  void updateOpenName(OpenEntry entry, String? name) {
    final index = entries.indexOf(entry);
    if (index < 0) throw StateError('账户条目不存在');
    final effective = (name == null || name.isEmpty) ? null : name;
    final lines = <String>[entry.rawLines.first];
    var replaced = false;
    for (final line in entry.rawLines.skip(1)) {
      if (RegExp(r'^\s+name:\s*').hasMatch(line)) {
        replaced = true;
        if (effective != null) lines.add('  name: "$effective"');
      } else {
        lines.add(line);
      }
    }
    if (!replaced && effective != null) lines.add('  name: "$effective"');
    entries[index] = OpenEntry(lines,
        date: entry.date,
        account: entry.account,
        currencies: entry.currencies,
        name: effective);
  }

  /// 追加 close 指令；账户未 open 或已关闭时抛异常。
  void appendClose({required String date, required String account}) {
    if (!RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(date)) {
      throw ArgumentError('非法日期: $date');
    }
    if (!openDirectives.any((e) => e.account == account)) {
      throw StateError('账户未 open: $account');
    }
    if (entries.whereType<CloseEntry>().any((e) => e.account == account)) {
      throw StateError('账户已关闭: $account');
    }
    _append(CloseEntry(['$date close $account'], date: date, account: account));
  }

  /// 编辑账户：开户日期/货币/别名，以及账户名（级联更新所有历史引用）。
  /// 参数为 null 表示该项不变；[name] 传空字符串表示删除别名。
  void editAccount(
    OpenEntry entry, {
    String? date,
    String? account,
    List<String>? currencies,
    String? name,
  }) {
    final index = entries.indexOf(entry);
    if (index < 0) throw StateError('账户条目不存在');
    final oldAccount = entry.account;
    final newAccount = account ?? oldAccount;
    final newDate = date ?? entry.date;
    final newCurrencies = currencies ?? entry.currencies;
    if (!RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(newDate)) {
      throw ArgumentError('非法日期: $newDate');
    }
    if (!Account.isValid(newAccount)) {
      throw ArgumentError('非法账户: $newAccount');
    }
    for (final c in newCurrencies) {
      if (!Amount.isValidCurrency(c)) {
        throw ArgumentError('非法货币: $c');
      }
    }
    if (newAccount != oldAccount &&
        openDirectives.any((e) => e.account == newAccount)) {
      throw StateError('目标账户已存在: $newAccount');
    }
    final firstLine = '$newDate open $newAccount'
        '${newCurrencies.isEmpty ? '' : ' ${newCurrencies.join(',')}'}';
    entries[index] = OpenEntry(
        [firstLine, ...entry.rawLines.skip(1)],
        date: newDate,
        account: newAccount,
        currencies: newCurrencies,
        name: entry.name);
    if (name != null) {
      updateOpenName(entries[index] as OpenEntry, name);
    }
    if (newAccount != oldAccount) {
      renameAccount(oldAccount, newAccount);
    }
  }

  /// 级联重命名账户：open/close/balance/交易 posting 中的完整账户名 token
  /// 全部替换并重新解析（不会误伤更长账户名的前缀匹配）。
  void renameAccount(String oldAccount, String newAccount) {
    if (!Account.isValid(newAccount)) {
      throw ArgumentError('非法账户: $newAccount');
    }
    for (var i = 0; i < entries.length; i++) {
      final e = entries[i];
      final newLines = [
        for (final line in e.rawLines)
          line.replaceAllMapped(
            RegExp('(?<![A-Za-z0-9:-])${RegExp.escape(oldAccount)}'
                '(?![A-Za-z0-9:-])'),
            (_) => newAccount,
          ),
      ];
      entries[i] = parseSingleEntry(newLines);
    }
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
