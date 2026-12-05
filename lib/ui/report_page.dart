import 'package:material_ui/material_ui.dart';
import 'package:master_bean_core/master_bean_core.dart';

import '../ledger_controller.dart';

/// 报表页：资产负债 / 收支 / 试算平衡。
class ReportPage extends StatelessWidget {
  final LedgerController controller;

  const ReportPage({super.key, required this.controller});

  @override
  Widget build(BuildContext context) {
    final report = LedgerReport.build(controller.doc);
    final names = {for (final a in controller.accounts) a.account: a.name};
    return DefaultTabController(
      length: 3,
      child: Column(
        children: [
          const TabBar(
            tabs: [
              Tab(text: '资产负债'),
              Tab(text: '收支'),
              Tab(text: '试算平衡'),
            ],
          ),
          Expanded(
            child: TabBarView(
              children: [
                _BalanceSheet(report: report, names: names),
                _IncomeStatement(report: report, names: names),
                _TrialBalance(report: report),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

String _fmt(Map<String, Decimal> amounts) {
  if (amounts.isEmpty) return '0';
  return amounts.entries
      .map((e) => '${e.value.toPlainString(minScale: 2)} ${e.key}')
      .join('\n');
}

class _Section extends StatelessWidget {
  final String title;
  final List<ReportLine> lines;
  final Map<String, Decimal> total;
  final Map<String, String?> names;
  final bool negated;

  const _Section({
    required this.title,
    required this.lines,
    required this.total,
    required this.names,
    this.negated = false,
  });

  @override
  Widget build(BuildContext context) {
    final shown = negated ? LedgerReport.negate(total) : total;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
          child: Text(title, style: Theme.of(context).textTheme.titleMedium),
        ),
        for (final l in lines)
          ListTile(
            dense: true,
            title: Text(names[l.account] ?? l.account),
            subtitle: names[l.account] == null ? null : Text(l.account),
            trailing: Text(
                _fmt(negated ? l.negated().amounts : l.amounts),
                textAlign: TextAlign.end),
          ),
        const Divider(),
        ListTile(
          title: Text('$title合计',
              style: const TextStyle(fontWeight: FontWeight.bold)),
          trailing: Text(_fmt(shown),
              textAlign: TextAlign.end,
              style: const TextStyle(fontWeight: FontWeight.bold)),
        ),
      ],
    );
  }
}

class _BalanceSheet extends StatelessWidget {
  final LedgerReport report;
  final Map<String, String?> names;

  const _BalanceSheet({required this.report, required this.names});

  @override
  Widget build(BuildContext context) {
    final net = <String, Decimal>{};
    final assets = report.totalUnder('Assets');
    final liabilities = report.totalUnder('Liabilities');
    for (final c in {...assets.keys, ...liabilities.keys}) {
      net[c] = (assets[c] ?? Decimal.fromInt(0)) +
          (liabilities[c] ?? Decimal.fromInt(0));
    }
    return ListView(
      children: [
        _Section(
            title: '资产',
            lines: report.linesUnder('Assets'),
            total: assets,
            names: names),
        _Section(
            title: '负债',
            lines: [for (final l in report.linesUnder('Liabilities')) l],
            total: liabilities,
            names: names,
            negated: true),
        ListTile(
          title: const Text('净资产（资产 - 负债）',
              style: TextStyle(fontWeight: FontWeight.bold)),
          trailing: Text(_fmt(net),
              style: const TextStyle(fontWeight: FontWeight.bold)),
        ),
      ],
    );
  }
}

class _IncomeStatement extends StatelessWidget {
  final LedgerReport report;
  final Map<String, String?> names;

  const _IncomeStatement({required this.report, required this.names});

  @override
  Widget build(BuildContext context) {
    return ListView(
      children: [
        _Section(
            title: '支出',
            lines: report.linesUnder('Expenses'),
            total: report.totalUnder('Expenses'),
            names: names),
        _Section(
            title: '收入',
            lines: report.linesUnder('Income'),
            total: report.totalUnder('Income'),
            names: names,
            negated: true),
      ],
    );
  }
}

class _TrialBalance extends StatelessWidget {
  final LedgerReport report;

  const _TrialBalance({required this.report});

  @override
  Widget build(BuildContext context) {
    final balanced = report.trialResiduals.values.every((v) => v.isZero) &&
        report.unbalancedCount == 0;
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        ListTile(
          leading: Icon(
            balanced ? Icons.check_circle_outline : Icons.error_outline,
            color: balanced ? Colors.green : Colors.red,
          ),
          title: Text(balanced ? '试算平衡' : '存在不平衡'),
        ),
        ListTile(
            title: const Text('不平衡交易（不含 complex）'),
            trailing: Text('${report.unbalancedCount} 笔')),
        ListTile(
            title: const Text('complex 交易（已跳过）'),
            trailing: Text('${report.complexCount} 笔')),
        const Divider(),
        for (final e in report.trialResiduals.entries)
          ListTile(
            title: Text('${e.key} 总差额'),
            trailing: Text(e.value.toPlainString(minScale: 2)),
          ),
        if (report.trialResiduals.isEmpty)
          const ListTile(title: Text('暂无交易')),
      ],
    );
  }
}
