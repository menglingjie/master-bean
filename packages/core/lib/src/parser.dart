import 'account.dart';
import 'amount.dart';
import 'decimal.dart';
import 'entries.dart';
import 'transaction.dart';

final RegExp _dateLine = RegExp(r'^\d{4}-\d{2}-\d{2}\s');
final RegExp _indented = RegExp(r'^\s+\S');
final RegExp _quoted = RegExp(r'"([^"]*)"');

/// 把账本行切分并解析为条目；无法识别的内容一律 [RawEntry] 原样保留。
List<LedgerEntry> parseEntries(List<String> lines) {
  final groups = <List<String>>[];
  List<String>? current;
  var currentIsDated = false;

  for (final line in lines) {
    if (_dateLine.hasMatch(line)) {
      current = [line];
      currentIsDated = true;
      groups.add(current);
    } else if (_indented.hasMatch(line) && currentIsDated && current != null) {
      current.add(line);
    } else {
      current = [line];
      currentIsDated = false;
      groups.add(current);
    }
  }
  return [for (final g in groups) _parseEntry(g)];
}

/// 重新解析单个条目（rawLines 被外部修改后同步结构化数据）。
LedgerEntry parseSingleEntry(List<String> rawLines) => _parseEntry(rawLines);

LedgerEntry _parseEntry(List<String> lines) {
  final first = lines.first;
  if (!_dateLine.hasMatch(first)) return RawEntry(lines);
  final tokens = first.trim().split(RegExp(r'\s+'));
  if (tokens.length < 2) return RawEntry(lines);
  final date = tokens[0];
  switch (tokens[1]) {
    case 'open':
      if (tokens.length < 3 || !Account.isValid(tokens[2])) {
        return RawEntry(lines);
      }
      String? name;
      for (final line in lines.skip(1)) {
        final m = RegExp(r'^\s+name:\s*"([^"]*)"').firstMatch(line);
        if (m != null) name = m[1];
      }
      return OpenEntry(lines,
          date: date,
          account: tokens[2],
          currencies: tokens.length > 3 ? tokens[3].split(',') : const [],
          name: name);
    case 'close':
      if (tokens.length < 3) return RawEntry(lines);
      return CloseEntry(lines, date: date, account: tokens[2]);
    case 'commodity':
      if (tokens.length < 3) return RawEntry(lines);
      return CommodityEntry(lines, date: date, currency: tokens[2]);
    case 'balance':
      if (tokens.length < 5) return RawEntry(lines);
      try {
        final amount = Amount(Decimal.parse(tokens[3]), tokens[4]);
        return BalanceEntry(lines,
            date: date, account: tokens[2], amount: amount);
      } on FormatException {
        return RawEntry(lines);
      }
    case 'txn':
    case '*':
    case '!':
      return _parseTransaction(lines, date);
    default:
      return RawEntry(lines);
  }
}

LedgerEntry _parseTransaction(List<String> lines, String date) {
  final header = lines.first;
  final strings = _quoted.allMatches(header).map((m) => m[1]!).toList();
  final String? payee = strings.length >= 2 ? strings[0] : null;
  final String narration = strings.isEmpty ? '' : strings.last;

  final postings = <Posting>[];
  var complex = false;
  for (final line in lines.skip(1)) {
    final m = RegExp(r'^\s+([A-Za-z0-9:-]+)\s*(.*)$').firstMatch(line);
    if (m == null) continue; // meta、注释等缩进行，仅保留原文
    final accountName = m[1]!;
    if (!Account.isValid(accountName)) continue;
    final rest = m[2]!.split(';').first.trim();
    if (rest.isEmpty) {
      postings.add(Posting(accountName));
      continue;
    }
    if (rest.contains('{') || rest.contains('@')) {
      complex = true;
      postings.add(Posting(accountName));
      continue;
    }
    final parts = rest.split(RegExp(r'\s+'));
    if (parts.length != 2 || !Amount.isValidCurrency(parts[1])) {
      complex = true;
      postings.add(Posting(accountName));
      continue;
    }
    try {
      postings.add(
          Posting(accountName, Amount(Decimal.parse(parts[0]), parts[1])));
    } on FormatException {
      complex = true;
      postings.add(Posting(accountName));
    }
  }

  return TransactionEntry(lines,
      txn: Transaction(
          date: date, payee: payee, narration: narration, postings: postings),
      hasComplexPostings: complex);
}
