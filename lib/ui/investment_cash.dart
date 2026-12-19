import 'package:master_bean_core/master_bean_core.dart';

/// 投资平台现金明细：同时包含平台主账户及其所有子账户。
///
/// 传入完整平台账户路径，避免 UI 层重复拼接 `Assets:Investments:<code>`。
Iterable<ReportLine> brokerCashLines(
  LedgerReport report,
  String brokerAccount,
) {
  return report.lines.where(
    (line) =>
        line.account == brokerAccount ||
        line.account.startsWith('$brokerAccount:'),
  );
}

/// 按币种汇总报表明细。
Map<String, Decimal> sumReportLines(Iterable<ReportLine> lines) {
  final result = <String, Decimal>{};
  for (final line in lines) {
    for (final entry in line.amounts.entries) {
      result.update(
        entry.key,
        (value) => value + entry.value,
        ifAbsent: () => entry.value,
      );
    }
  }
  return result;
}
