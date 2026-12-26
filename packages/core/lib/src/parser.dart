import 'account.dart';
import 'amount.dart';
import 'beancount_string.dart';
import 'decimal.dart';
import 'entries.dart';
import 'iso_date.dart';
import 'transaction.dart';

final RegExp _dateLinePrefix = RegExp(r'^(\d{4}-\d{2}-\d{2})\s');
final RegExp _indented = RegExp(r'^\s+\S');
final RegExp _number = RegExp(r'^[+-]?(?:\d+(?:\.\d*)?|\.\d+)$');

bool _isDateLine(String line) {
  final match = _dateLinePrefix.firstMatch(line);
  return match != null && isValidIsoDate(match[1]);
}

/// 把账本行切分并解析为条目；无法识别的内容一律 [RawEntry] 原样保留。
List<LedgerEntry> parseEntries(List<String> lines) {
  final groups = <List<String>>[];
  List<String>? current;
  var currentIsDated = false;

  for (final line in lines) {
    if (_isDateLine(line)) {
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
///
/// 空行列表没有可解析内容，按未识别条目原样保留，避免越界崩溃。
LedgerEntry parseSingleEntry(List<String> rawLines) =>
    rawLines.isEmpty ? RawEntry(const []) : _parseEntry(rawLines);

Map<String, String> _parseMetadata(List<String> lines) {
  final metadata = <String, String>{};
  for (final line in lines) {
    final parsed = parseBeancountMetadataLine(line);
    if (parsed != null) metadata[parsed.key] = parsed.value;
  }
  return metadata;
}

LedgerEntry _parseEntry(List<String> lines) {
  final first = lines.first;
  if (!_isDateLine(first)) return RawEntry(lines);
  final tokens = first.trim().split(RegExp(r'\s+'));
  if (tokens.length < 2) return RawEntry(lines);
  final date = tokens[0];
  switch (tokens[1]) {
    case 'open':
      if (tokens.length < 3 || !Account.isValid(tokens[2])) {
        return RawEntry(lines);
      }
      var next = 3;
      var currencies = const <String>[];
      if (tokens.length > next && !tokens[next].startsWith('"')) {
        currencies = tokens[next].split(',');
        next++;
      }
      String? bookingMethod;
      if (tokens.length > next) {
        final token = tokens[next];
        final parsed = parseBeancountQuotedString(token, 0);
        if (parsed != null &&
            parsed.end == token.length &&
            RegExp(r'^[A-Z]+$').hasMatch(parsed.value)) {
          bookingMethod = parsed.value;
        }
      }
      final metadata = _parseMetadata(lines.skip(1).toList());
      return OpenEntry(
        lines,
        date: date,
        account: tokens[2],
        currencies: currencies,
        name: metadata['name'],
        metadata: metadata,
        bookingMethod: bookingMethod,
      );
    case 'close':
      if (tokens.length < 3) return RawEntry(lines);
      return CloseEntry(lines, date: date, account: tokens[2]);
    case 'commodity':
      if (tokens.length < 3) return RawEntry(lines);
      return CommodityEntry(
        lines,
        date: date,
        currency: tokens[2],
        metadata: _parseMetadata(lines.skip(1).toList()),
      );
    case 'balance':
      if (tokens.length < 5) return RawEntry(lines);
      try {
        final amount = Amount(Decimal.parse(tokens[3]), tokens[4]);
        return BalanceEntry(
          lines,
          date: date,
          account: tokens[2],
          amount: amount,
        );
      } on FormatException {
        return RawEntry(lines);
      }
    case 'price':
      if (tokens.length != 5 ||
          !Amount.isValidCurrency(tokens[2]) ||
          !Amount.isValidCurrency(tokens[4])) {
        return RawEntry(lines);
      }
      try {
        return PriceEntry(
          lines,
          date: date,
          commodity: tokens[2],
          amount: Amount(Decimal.parse(tokens[3]), tokens[4]),
          metadata: _parseMetadata(lines.skip(1).toList()),
        );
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
  final strings = parseBeancountQuotedStrings(header);
  // beancount 交易头：第一个字符串是收款方，第二个是摘要；只有一个字符串
  // 时按官方规则视为摘要（收款方缺省）。空收款方归一为无收款方。
  final String? payee =
      strings.length >= 2 && strings[0].isNotEmpty ? strings[0] : null;
  final String narration = strings.length >= 2
      ? strings[1]
      : (strings.isEmpty ? '' : strings[0]);

  final postings = <Posting>[];
  var complex = false;
  for (final line in lines.skip(1)) {
    final m = RegExp(r'^\s+([A-Za-z0-9:-]+)\s*(.*)$').firstMatch(line);
    if (m == null) continue; // meta、注释等缩进行，仅保留原文
    final accountName = m[1]!;
    if (!Account.isValid(accountName)) continue;
    final rest = m[2]!.split(';').first.trim();
    final parsed = _parsePosting(accountName, rest);
    postings.add(parsed.$1);
    if (parsed.$2) complex = true;
  }

  return TransactionEntry(
    lines,
    txn: Transaction(
      date: date,
      payee: payee,
      narration: narration,
      postings: postings,
    ),
    hasComplexPostings: complex,
  );
}

/// 返回 (posting, 是否为不支持复杂语法)。不支持时仍保留 rawLines，
/// 结构化 posting 退化为仅账户，且整笔交易不参与计算。
(Posting, bool) _parsePosting(String account, String rest) {
  if (rest.isEmpty) return (Posting(account), false);
  // 第一版明确不支持总价、总成本与金额表达式。
  if (rest.contains('{{') || rest.contains('@@')) {
    return (Posting(account), true);
  }
  try {
    final amountMatch = RegExp(r'^(\S+)\s+(\S+)(?:\s+(.*))?$').firstMatch(rest);
    if (amountMatch == null ||
        !_number.hasMatch(amountMatch[1]!) ||
        !Amount.isValidCurrency(amountMatch[2]!)) {
      return (Posting(account), true);
    }
    final units = Decimal.parse(amountMatch[1]!);
    final currency = amountMatch[2]!;
    var remainder = amountMatch[3]?.trim() ?? '';

    Cost? cost;
    if (remainder.startsWith('{')) {
      final end = remainder.indexOf('}');
      if (end < 0) return (Posting(account), true);
      final content = remainder.substring(1, end).trim();
      cost = _parseCost(content);
      if (cost == null) return (Posting(account), true);
      remainder = remainder.substring(end + 1).trim();
    }

    Amount? price;
    if (remainder.startsWith('@')) {
      final match = RegExp(r'^@\s+(\S+)\s+(\S+)\s*$').firstMatch(remainder);
      if (match == null ||
          !_number.hasMatch(match[1]!) ||
          !Amount.isValidCurrency(match[2]!)) {
        return (Posting(account), true);
      }
      final value = Decimal.parse(match[1]!);
      if (value.compareTo(Decimal.fromInt(0)) <= 0) {
        return (Posting(account), true);
      }
      price = Amount(value, match[2]!);
      remainder = '';
    }
    if (remainder.isNotEmpty) return (Posting(account), true);
    return (Posting(account, Amount(units, currency), cost, price), false);
  } on FormatException {
    return (Posting(account), true);
  }
}

Cost? _parseCost(String content) {
  final parts = _splitCostParts(content);
  if (parts.isEmpty || parts.length > 3) return null;
  final amountParts = parts.first.split(RegExp(r'\s+'));
  if (amountParts.length != 2 ||
      !_number.hasMatch(amountParts[0]) ||
      !Amount.isValidCurrency(amountParts[1])) {
    return null;
  }
  final number = Decimal.parse(amountParts[0]);
  if (number.compareTo(Decimal.fromInt(0)) <= 0) return null;
  String? date;
  String? label;
  for (final part in parts.skip(1)) {
    if (isValidIsoDate(part) && date == null) {
      date = part;
      continue;
    }
    final quoted = part.startsWith('"')
        ? parseBeancountQuotedString(part, 0)
        : null;
    if (quoted != null && quoted.end == part.length && label == null) {
      label = quoted.value;
      continue;
    }
    return null;
  }
  return Cost(number, amountParts[1], date: date, label: label);
}

/// 按不在引号内的逗号切分成本内容，支持 label 中含逗号与转义引号。
List<String> _splitCostParts(String content) {
  final parts = <String>[];
  final buffer = StringBuffer();
  var inQuotes = false;
  var escaped = false;
  for (var index = 0; index < content.length; index++) {
    final char = content[index];
    if (escaped) {
      buffer.write(char);
      escaped = false;
      continue;
    }
    if (char == r'\') {
      buffer.write(char);
      escaped = true;
      continue;
    }
    if (char == '"') {
      inQuotes = !inQuotes;
      buffer.write(char);
      continue;
    }
    if (char == ',' && !inQuotes) {
      parts.add(buffer.toString().trim());
      buffer.clear();
      continue;
    }
    buffer.write(char);
  }
  parts.add(buffer.toString().trim());
  return parts;
}
