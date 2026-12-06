import 'package:material_ui/material_ui.dart';
import 'package:master_bean_core/master_bean_core.dart';

import '../ledger_controller.dart';
import 'theme.dart';
import 'widgets/amount_text.dart';
import 'widgets/section_card.dart';

/// 报表页（UI-2026-12-06 §6.5）：资产负债 / 收支 / 试算平衡。
/// 净资产大卡置顶；收支带占比条；试算平衡状态卡。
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
          TabBar(
            tabs: const [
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

/// 资产负债表：净资产大卡 + 资产/负债分区卡。
class _BalanceSheet extends StatelessWidget {
  final LedgerReport report;
  final Map<String, String?> names;

  const _BalanceSheet({required this.report, required this.names});

  @override
  Widget build(BuildContext context) {
    final assets = report.totalUnder('Assets');
    final liabilities = report.totalUnder('Liabilities');
    final net = <String, Decimal>{};
    for (final c in {...assets.keys, ...liabilities.keys}) {
      net[c] = (assets[c] ?? Decimal.fromInt(0)) +
          (liabilities[c] ?? Decimal.fromInt(0));
    }
    final netNegative = net.values.any((v) => v.compareTo(Decimal.fromInt(0)) < 0);

    return ListView(
      padding: const EdgeInsets.fromLTRB(
          AppSpacing.lg, AppSpacing.lg, AppSpacing.lg, 96),
      children: [
        // 净资产大卡
        SectionCard(
          title: Text('净资产（资产 - 负债）',
              style: Theme.of(context).textTheme.titleMedium),
          child: Align(
            alignment: Alignment.centerRight,
            child: AmountText.multi(
              absAmounts(net),
              tone: netNegative ? AmountTone.expense : AmountTone.income,
              showSign: true,
              style: AppText.amountLg(netNegative
                  ? AppTheme.colorsOf(context).expense
                  : AppTheme.colorsOf(context).income),
            ),
          ),
        ),
        _Section(
          title: '资产',
          lines: report.linesUnder('Assets'),
          total: assets,
          names: names,
        ),
        _Section(
          title: '负债',
          lines: report.linesUnder('Liabilities'),
          total: liabilities,
          names: names,
          negated: true,
        ),
      ],
    );
  }
}

/// 收支表：支出/收入分区卡 + 占比条。
class _IncomeStatement extends StatelessWidget {
  final LedgerReport report;
  final Map<String, String?> names;

  const _IncomeStatement({required this.report, required this.names});

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(
          AppSpacing.lg, AppSpacing.lg, AppSpacing.lg, 96),
      children: [
        _Section(
          title: '支出',
          lines: report.linesUnder('Expenses'),
          total: report.totalUnder('Expenses'),
          names: names,
          bars: true,
          barTone: AmountTone.expense,
        ),
        _Section(
          title: '收入',
          lines: report.linesUnder('Income'),
          total: report.totalUnder('Income'),
          names: names,
          negated: true,
          bars: true,
          barTone: AmountTone.income,
        ),
      ],
    );
  }
}

/// 试算平衡：状态卡 + 计数 + 差额。
class _TrialBalance extends StatelessWidget {
  final LedgerReport report;

  const _TrialBalance({required this.report});

  @override
  Widget build(BuildContext context) {
    final balanced = report.trialResiduals.values.every((v) => v.isZero) &&
        report.unbalancedCount == 0;
    final theme = Theme.of(context);
    final colors = AppTheme.colorsOf(context);
    return ListView(
      padding: const EdgeInsets.fromLTRB(
          AppSpacing.lg, AppSpacing.lg, AppSpacing.lg, 96),
      children: [
        SectionCard(
          child: Row(
            children: [
              Icon(
                balanced ? Icons.check_circle : Icons.error,
                color: balanced ? colors.income : colors.expense,
              ),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: Text(balanced ? '试算平衡' : '存在不平衡',
                    style: theme.textTheme.titleMedium),
              ),
            ],
          ),
        ),
        SectionCard(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('不平衡交易（不含 complex）'),
                trailing: Text('${report.unbalancedCount} 笔'),
              ),
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('complex 交易（已跳过）'),
                trailing: Text('${report.complexCount} 笔'),
              ),
              const Divider(),
              for (final e in report.trialResiduals.entries)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text('${e.key} 总差额'),
                  trailing: AmountText(e.value, currency: e.key),
                ),
              if (report.trialResiduals.isEmpty)
                const ListTile(
                    contentPadding: EdgeInsets.zero, title: Text('暂无交易')),
            ],
          ),
        ),
      ],
    );
  }
}

/// 报表分区卡：明细行（可带占比条）+ 合计行。
class _Section extends StatelessWidget {
  final String title;
  final List<ReportLine> lines;
  final Map<String, Decimal> total;
  final Map<String, String?> names;
  final bool negated;

  /// 是否显示占比条（收支表）。
  final bool bars;

  /// 占比条语义色。
  final AmountTone barTone;

  const _Section({
    required this.title,
    required this.lines,
    required this.total,
    required this.names,
    this.negated = false,
    this.bars = false,
    this.barTone = AmountTone.expense,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = AppTheme.colorsOf(context);
    final shown = negated ? LedgerReport.negate(total) : total;
    // 占比条基准：各货币内取最大绝对值。
    final maxAbs = <String, Decimal>{};
    for (final l in lines) {
      final values = negated ? l.negated().amounts : l.amounts;
      for (final e in values.entries) {
        final abs = e.value.compareTo(Decimal.fromInt(0)) < 0 ? -e.value : e.value;
        final cur = maxAbs[e.key];
        if (cur == null || abs.compareTo(cur) > 0) maxAbs[e.key] = abs;
      }
    }

    return SectionCard(
      title: Text(title, style: theme.textTheme.titleMedium),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final l in lines) ...[
            _Line(
              line: l,
              name: names[l.account],
              negated: negated,
              bars: bars,
              barTone: barTone,
              maxAbs: maxAbs,
            ),
            const SizedBox(height: AppSpacing.sm),
          ],
          const Divider(),
          Row(
            children: [
              Text('$title合计',
                  style: theme.textTheme.titleSmall
                      ?.copyWith(fontWeight: FontWeight.w700)),
              const Spacer(),
              AmountText.multi(
                shown,
                tone: bars ? barTone : AmountTone.neutral,
                showSign: bars,
                style: AppText.amountMd(bars
                    ? (barTone == AmountTone.income
                        ? colors.income
                        : colors.expense)
                    : theme.colorScheme.onSurface),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// 分区内单行：账户名 + 金额（+ 可选占比条）。
class _Line extends StatelessWidget {
  final ReportLine line;
  final String? name;
  final bool negated;
  final bool bars;
  final AmountTone barTone;
  final Map<String, Decimal> maxAbs;

  const _Line({
    required this.line,
    required this.name,
    required this.negated,
    required this.bars,
    required this.barTone,
    required this.maxAbs,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = AppTheme.colorsOf(context);
    final values = negated ? line.negated().amounts : line.amounts;
    final barColor =
        barTone == AmountTone.income ? colors.income : colors.expense;
    // 主货币占比（单币种场景的标准路径）。
    var ratio = 0.0;
    if (bars) {
      final entry = values.entries.firstWhere(
        (e) => (maxAbs[e.key]?.compareTo(Decimal.fromInt(0)) ?? 0) > 0,
        orElse: () => values.entries.first,
      );
      final abs = entry.value.compareTo(Decimal.fromInt(0)) < 0
          ? -entry.value
          : entry.value;
      final base = maxAbs[entry.key];
      if (base != null && base.compareTo(Decimal.fromInt(0)) > 0) {
        final absD = double.tryParse(abs.toPlainString()) ?? 0;
        final baseD = double.tryParse(base.toPlainString()) ?? 0;
        if (baseD > 0) ratio = (absD / baseD).clamp(0.0, 1.0);
      }
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(name ?? line.account,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodyMedium),
                  if (name != null)
                    Text(line.account,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall
                            ?.copyWith(color: colors.muted)),
                ],
              ),
            ),
            const SizedBox(width: AppSpacing.sm),
            AmountText.multi(values, style: AppText.amountSm(theme.colorScheme.onSurface)),
          ],
        ),
        if (bars) ...[
          const SizedBox(height: AppSpacing.xs),
          Container(
            height: 6,
            decoration: BoxDecoration(
              color: colors.border,
              borderRadius: BorderRadius.circular(3),
            ),
            child: FractionallySizedBox(
              widthFactor: ratio,
              child: Container(
                decoration: BoxDecoration(
                  color: barColor,
                  borderRadius: BorderRadius.circular(3),
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }
}