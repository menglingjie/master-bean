import 'package:master_bean_core/master_bean_core.dart';

/// 投资平台现金明细：同时包含平台主账户及其所有子账户。
///
/// 子账户必须带 `:` 分隔符，避免把名称前缀相近的其他平台计入。
Iterable<ReportLine> brokerCashLines(LedgerReport report, String broker) {
  final brokerAccount = 'Assets:Investments:$broker';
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
