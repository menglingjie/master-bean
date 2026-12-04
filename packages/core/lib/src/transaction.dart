import 'amount.dart';
import 'decimal.dart';

final class Posting {
  final String account;

  /// null 表示金额留空，等待自动平衡补全（每笔交易至多一条）。
  final Amount? amount;

  const Posting(this.account, [this.amount]);
}

final class Transaction {
  /// YYYY-MM-DD，保持字符串避免时区问题。
  final String date;
  final String? payee;
  final String narration;
  final List<Posting> postings;

  const Transaction({
    required this.date,
    this.payee,
    this.narration = '',
    required this.postings,
  });
}

final class BalanceReport {
  /// 各货币的差额（借正贷负的代数和）。
  final Map<String, Decimal> residuals;

  /// 存在金额留空的 posting。
  final bool hasEmptyPosting;

  const BalanceReport(this.residuals, {this.hasEmptyPosting = false});

  bool get balanced =>
      !hasEmptyPosting && residuals.values.every((r) => r.isZero);
}

/// 按货币分别求和；M1 不做多币种换算（ADR-0002）。
BalanceReport checkBalance(Transaction txn) {
  final residuals = <String, Decimal>{};
  var hasEmpty = false;
  for (final p in txn.postings) {
    final a = p.amount;
    if (a == null) {
      hasEmpty = true;
      continue;
    }
    residuals.update(
      a.currency,
      (v) => v + a.number,
      ifAbsent: () => a.number,
    );
  }
  return BalanceReport(residuals, hasEmptyPosting: hasEmpty);
}

/// 自动补全：恰好一条空 posting 且其余为单一货币时，填入平衡金额。
/// 不满足条件则抛 [StateError]。
Transaction autoBalance(Transaction txn) {
  final empty = txn.postings.where((p) => p.amount == null).toList();
  if (empty.length != 1) {
    throw StateError('自动平衡要求恰好一条金额留空的 posting');
  }
  final report = checkBalance(txn);
  if (report.residuals.length != 1) {
    throw StateError('M1 仅支持单币种自动平衡');
  }
  final entry = report.residuals.entries.single;
  final fill = Amount(-entry.value, entry.key);
  return Transaction(
    date: txn.date,
    payee: txn.payee,
    narration: txn.narration,
    postings: [
      for (final p in txn.postings)
        p.amount == null ? Posting(p.account, fill) : p,
    ],
  );
}
