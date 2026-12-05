import 'decimal.dart';
import 'document.dart';
import 'transaction.dart';

/// 单个账户的余额（按货币分列）。
class ReportLine {
  final String account;
  final Map<String, Decimal> amounts;

  const ReportLine(this.account, this.amounts);

  /// 显示用取负（负债/收入账户以正数呈现）。
  ReportLine negated() => ReportLine(account,
      {for (final e in amounts.entries) e.key: -e.value});
}

/// 账本报表：余额明细 + 试算平衡信息。complex 交易跳过并计数（ADR-0002）。
class LedgerReport {
  final List<ReportLine> lines;

  /// 全部非 complex posting 按货币的代数和（试算平衡应为 0）。
  final Map<String, Decimal> trialResiduals;
  final int unbalancedCount;
  final int complexCount;

  const LedgerReport({
    required this.lines,
    required this.trialResiduals,
    required this.unbalancedCount,
    required this.complexCount,
  });

  static LedgerReport build(LedgerDocument doc) {
    final balances = <String, Map<String, Decimal>>{};
    final residuals = <String, Decimal>{};
    var unbalanced = 0;
    var complex = 0;

    void accumulate(Map<String, Decimal> map, String key, Decimal value) {
      map.update(key, (v) => v + value, ifAbsent: () => value);
    }

    for (final e in doc.transactions) {
      if (e.hasComplexPostings) {
        complex++;
        continue;
      }
      if (!checkBalance(e.txn).balanced) unbalanced++;
      for (final p in e.txn.postings) {
        final a = p.amount;
        if (a == null) continue;
        accumulate(
            balances.putIfAbsent(p.account, () => {}), a.currency, a.number);
        accumulate(residuals, a.currency, a.number);
      }
    }

    final lines = [
      for (final e in balances.entries) ReportLine(e.key, e.value),
    ]..sort((a, b) => a.account.compareTo(b.account));
    return LedgerReport(
      lines: lines,
      trialResiduals: residuals,
      unbalancedCount: unbalanced,
      complexCount: complex,
    );
  }

  /// 某根账户（Assets/Liabilities/Equity/Income/Expenses）下的明细。
  List<ReportLine> linesUnder(String root) =>
      lines.where((l) => l.account.startsWith('$root:')).toList();

  /// 某根账户下按货币的合计。
  Map<String, Decimal> totalUnder(String root) {
    final total = <String, Decimal>{};
    for (final l in linesUnder(root)) {
      for (final e in l.amounts.entries) {
        total.update(e.key, (v) => v + e.value, ifAbsent: () => e.value);
      }
    }
    return total;
  }

  static Map<String, Decimal> negate(Map<String, Decimal> amounts) =>
      {for (final e in amounts.entries) e.key: -e.value};
}
