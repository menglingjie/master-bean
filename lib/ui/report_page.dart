import 'package:material_ui/material_ui.dart';
import 'package:master_bean_core/master_bean_core.dart';

import '../investment_accounts.dart';
import '../ledger_controller.dart';
import 'investment_cash.dart';
import 'theme.dart';
import 'widgets/amount_text.dart';
import 'widgets/empty_state.dart';
import 'widgets/section_card.dart';

/// 投资平台现金账户：标准 `Assets:Investments:` 旧账本路径，或账本中任何
/// 带 `type: "broker"` 元数据的平台及其子账户（不要求固定路径层级）。
bool _isInvestmentCashAccount(LedgerController controller, String account) {
  if (account.startsWith('$investmentRootAccount:')) return true;
  return controller.allBrokerAccounts.any(
    (broker) =>
        account == broker.account || account.startsWith('${broker.account}:'),
  );
}

/// 报表页（UI-2026-12-06 §6.5）：资产负债 / 收支 / 试算平衡。
/// 净资产大卡置顶；收支带占比条与时间范围筛选；试算平衡状态卡。
class ReportPage extends StatefulWidget {
  final LedgerController controller;

  /// 初始子页签（0 资产负债 / 1 收支 / 2 试算平衡）。
  /// 从收支页跳转交易页后返回时，由上层恢复原位置。
  final int initialTab;

  /// 子页签切换回调，供上层记住当前子页签。
  final ValueChanged<int>? onTabChanged;

  /// 点击收支明细中的账户：跳转交易页并按该账户筛选。
  final ValueChanged<String>? onOpenAccount;

  const ReportPage({
    super.key,
    required this.controller,
    this.initialTab = 0,
    this.onTabChanged,
    this.onOpenAccount,
  });

  @override
  State<ReportPage> createState() => _ReportPageState();
}

class _ReportPageState extends State<ReportPage>
    with SingleTickerProviderStateMixin {
  LedgerController get controller => widget.controller;

  late final TabController _tabs = TabController(
    length: 3,
    vsync: this,
    initialIndex: widget.initialTab < 0
        ? 0
        : (widget.initialTab > 2 ? 2 : widget.initialTab),
  );

  /// 收支表时间范围（闭区间）；null = 不限制该端（全部时间）。
  /// 默认当前自然月；当月无交易时回退全部时间（避免打开就是空报表）。
  DateTime? _from;
  DateTime? _to;

  @override
  void initState() {
    super.initState();
    _tabs.addListener(_reportTabChanged);
    final now = DateTime.now();
    if (controller.txnMonths.contains(_monthKey(now))) {
      _from = DateTime(now.year, now.month);
      _to = DateTime(now.year, now.month + 1, 0);
    }
  }

  void _reportTabChanged() {
    widget.onTabChanged?.call(_tabs.index);
  }

  @override
  void dispose() {
    _tabs.removeListener(_reportTabChanged);
    _tabs.dispose();
    super.dispose();
  }

  void _setRange(DateTime? from, DateTime? to) {
    setState(() {
      _from = from;
      _to = to;
    });
  }

  @override
  Widget build(BuildContext context) {
    final names = {
      for (final a in controller.accounts) a.account: a.name,
      // 资产卡片中的投资汇总行；明细在下方投资卡片中按券商展开。
      'Assets:Investments': '投资',
    };
    return Column(
      children: [
        TabBar(
          controller: _tabs,
          tabs: const [
            Tab(text: '资产负债'),
            Tab(text: '收支'),
            Tab(text: '试算平衡'),
          ],
        ),
        Expanded(
          child: TabBarView(
            controller: _tabs,
            children: [
              _BalanceSheet(controller: controller, names: names),
              _IncomeStatement(
                controller: controller,
                names: names,
                from: _from,
                to: _to,
                onRangeChanged: _setRange,
                onOpenAccount: widget.onOpenAccount,
              ),
              _TrialBalance(report: controller.report),
            ],
          ),
        ),
      ],
    );
  }
}

/// 资产负债表：净资产大卡 + 资产/负债分区卡。
class _BalanceSheet extends StatelessWidget {
  final LedgerController controller;
  final Map<String, String?> names;

  const _BalanceSheet({required this.controller, required this.names});

  LedgerReport get report => controller.report;

  Map<String, Decimal> _netWith(ValuationBasis basis) {
    final investment = InvestmentReport.totalsFor(
      controller.investmentReport.holdings,
      basis: basis,
    );
    final assets = _addAmounts(report.totalUnder('Assets'), investment);
    final liabilities = report.totalUnder('Liabilities');
    final net = <String, Decimal>{};
    for (final c in {...assets.keys, ...liabilities.keys}) {
      net[c] =
          (assets[c] ?? Decimal.fromInt(0)) +
          (liabilities[c] ?? Decimal.fromInt(0));
    }
    return net;
  }

  @override
  Widget build(BuildContext context) {
    final basis = controller.valuationBasis;
    final investmentReport = controller.investmentReport;
    final investmentValue = InvestmentReport.totalsFor(
      investmentReport.holdings,
      basis: basis,
    );
    // 投资证券不在普通资产行中，现金余额仍保留在 LedgerReport 中。
    // 先汇总平台现金，再和持仓估值合并，避免合计里出现不可见余额。
    final investmentPlatform = sumReportLines(
      report
          .linesUnder('Assets')
          .where((line) => _isInvestmentCashAccount(controller, line.account)),
    );
    final investmentAssets = _addAmounts(investmentPlatform, investmentValue);
    final regularAssetLines = report
        .linesUnder('Assets')
        .where((line) => !_isInvestmentCashAccount(controller, line.account))
        .toList();
    final assetLines = [
      ...regularAssetLines,
      if (investmentAssets.isNotEmpty)
        ReportLine('Assets:Investments', investmentAssets),
    ];
    // 手工录入的收益/分红/利息可能没有证券持仓，也必须进入投资小节。
    final hasInvestmentActivity =
        investmentAssets.isNotEmpty ||
        investmentReport.realizedGain.isNotEmpty ||
        investmentReport.dividends.isNotEmpty ||
        investmentReport.otherIncome.isNotEmpty ||
        investmentReport.fees.isNotEmpty;
    final assets = sumReportLines(assetLines);
    final liabilities = report.totalUnder('Liabilities');
    final net = _netWith(basis);
    final netMixed = hasMixedSigns(net.values);
    final netTone = toneForSignedAmounts(net.values, AmountTone.income);

    return ListView(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.lg,
        AppSpacing.lg,
        AppSpacing.lg,
        96,
      ),
      children: [
        Align(
          alignment: Alignment.centerLeft,
          child: Wrap(
            spacing: AppSpacing.sm,
            children: [
              ChoiceChip(
                key: const Key('report_basis_cost'),
                label: const Text('按成本'),
                selected: basis == ValuationBasis.cost,
                onSelected: (_) =>
                    controller.setValuationBasis(ValuationBasis.cost),
              ),
              ChoiceChip(
                key: const Key('report_basis_market'),
                label: const Text('按市值'),
                selected: basis == ValuationBasis.market,
                onSelected: (_) =>
                    controller.setValuationBasis(ValuationBasis.market),
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.sm),
        // 净资产大卡
        SectionCard(
          title: Text(
            '净资产（资产 - 负债）',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Align(
                alignment: Alignment.centerRight,
                child: AmountText.multi(
                  netMixed ? net : absAmounts(net),
                  tone: netTone,
                  showSign: !netMixed,
                  style: AppText.amountLg(switch (netTone) {
                    AmountTone.income => AppTheme.colorsOf(context).income,
                    AmountTone.expense => AppTheme.colorsOf(context).expense,
                    AmountTone.neutral => Theme.of(
                      context,
                    ).colorScheme.onSurface,
                  }),
                ),
              ),
              if (investmentReport.holdings.isNotEmpty)
                Align(
                  alignment: Alignment.centerRight,
                  child: Text(
                    '${basis == ValuationBasis.market ? '成本' : '市值'}口径 '
                    '${formatAmountsMap(_netWith(basis == ValuationBasis.market ? ValuationBasis.cost : ValuationBasis.market))}',
                    style: Theme.of(context).textTheme.bodySmall
                        ?.copyWith(color: AppTheme.colorsOf(context).muted),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.md),
        _Section(title: '资产', lines: assetLines, total: assets, names: names),
        if (hasInvestmentActivity) ...[
          const SizedBox(height: AppSpacing.md),
          _InvestmentBalanceSection(controller: controller),
        ],
        const SizedBox(height: AppSpacing.md),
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

class _InvestmentBalanceSection extends StatelessWidget {
  final LedgerController controller;

  const _InvestmentBalanceSection({required this.controller});

  @override
  Widget build(BuildContext context) {
    final investment = controller.investmentReport;
    final report = controller.report;
    final basis = controller.valuationBasis;
    final theme = Theme.of(context);
    final colors = AppTheme.colorsOf(context);
    final brokerAccounts = <String>{
      ...controller.allBrokerAccounts.map((a) => a.account),
      ...investment.holdings.map((h) => h.brokerAccount),
    }.toList()..sort();
    final platformCash = sumReportLines(
      report
          .linesUnder('Assets')
          .where((line) => _isInvestmentCashAccount(controller, line.account)),
    );
    final investmentAssets = _addAmounts(
      platformCash,
      InvestmentReport.totalsFor(investment.holdings, basis: basis),
    );
    return SectionCard(
      title: Text('投资明细', style: theme.textTheme.titleMedium),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final brokerAccount in brokerAccounts) ...[
            Builder(
              builder: (context) {
                final open = controller.accountByPath(brokerAccount);
                final holdings = investment.holdingsUnderBrokerAccount(
                  brokerAccount,
                );
                final value = InvestmentReport.totalsFor(
                  holdings,
                  basis: basis,
                );
                final cost = InvestmentReport.totalsFor(
                  holdings,
                  basis: ValuationBasis.cost,
                );
                final cash = sumReportLines(
                  brokerCashLines(report, brokerAccount),
                );
                final total = _addAmounts(cash, value);
                final holdingsText =
                    '持仓${basis == ValuationBasis.market ? '市值' : '成本'} '
                    '${formatAmountsMap(value)}'
                    '${basis == ValuationBasis.market ? ' · 成本 ${formatAmountsMap(cost)}' : ''}';
                final closed =
                    open != null &&
                    controller.closedAccounts.contains(open.account);
                return Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '${open?.name ?? brokerAccount}${closed ? '（已关闭）' : ''}',
                            style: theme.textTheme.bodyMedium,
                          ),
                          Text(
                            '平台现金 ${formatAmountsMap(cash)}\n$holdingsText',
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: colors.muted,
                            ),
                          ),
                        ],
                      ),
                    ),
                    AmountText.multi(
                      total,
                      style: AppText.amountSm(theme.colorScheme.onSurface),
                    ),
                  ],
                );
              },
            ),
            const SizedBox(height: AppSpacing.sm),
          ],
          const Divider(),
          _reportTotalRow(context, '投资合计', investmentAssets),
          _reportTotalRow(
            context,
            '浮动盈亏',
            investment.totalUnrealizedGain,
            colored: true,
            emptyLabel: investment.unconvertedHoldings.isEmpty
                ? null
                : '未折算 ${investment.unconvertedHoldings.length} 只持仓',
          ),
          if (investment.unconvertedHoldings.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: AppSpacing.xs),
              child: Text(
                '成本币种与报价币种不同，未折算浮动盈亏',
                key: const Key('report_unrealized_gain_unconverted'),
                style: theme.textTheme.bodySmall?.copyWith(color: colors.muted),
              ),
            ),
          _reportTotalRow(context, '已实现盈亏', investment.realizedGain),
          _reportTotalRow(context, '分红收入', investment.dividends),
          _reportTotalRow(context, '其他投资收入', investment.otherIncome),
          _reportTotalRow(context, '投资费用', investment.fees),
        ],
      ),
    );
  }
}

Widget _reportTotalRow(
  BuildContext context,
  String label,
  Map<String, Decimal> values, {
  bool colored = false,
  String? emptyLabel,
}) {
  final mixed = hasMixedSigns(values.values);
  final tone = colored
      ? toneForSignedAmounts(values.values, AmountTone.income)
      : AmountTone.neutral;
  final colors = AppTheme.colorsOf(context);
  return Padding(
    padding: const EdgeInsets.only(top: AppSpacing.xs),
    child: Row(
      children: [
        Text(label, style: Theme.of(context).textTheme.bodySmall),
        const Spacer(),
        if (values.isEmpty && emptyLabel != null)
          Text(emptyLabel, style: Theme.of(context).textTheme.bodySmall)
        else
          AmountText.multi(
            colored && !mixed ? absAmounts(values) : values,
            tone: tone,
            showSign: colored && !mixed,
            style: AppText.amountSm(
              colored
                  ? switch (tone) {
                      AmountTone.income => colors.income,
                      AmountTone.expense => colors.expense,
                      AmountTone.neutral => Theme.of(
                        context,
                      ).colorScheme.onSurface,
                    }
                  : Theme.of(context).colorScheme.onSurface,
            ),
          ),
      ],
    ),
  );
}

Map<String, Decimal> _addAmounts(
  Map<String, Decimal> first,
  Map<String, Decimal> second,
) {
  final result = <String, Decimal>{...first};
  for (final entry in second.entries) {
    result.update(
      entry.key,
      (v) => v + entry.value,
      ifAbsent: () => entry.value,
    );
  }
  return result;
}

/// 收支表：时间范围选择 + 支出/收入分区卡 + 占比条。
class _IncomeStatement extends StatelessWidget {
  final LedgerController controller;
  final Map<String, String?> names;
  final DateTime? from;
  final DateTime? to;
  final void Function(DateTime? from, DateTime? to) onRangeChanged;

  /// 点击账户行：跳转交易页并按该账户筛选。
  final ValueChanged<String>? onOpenAccount;

  const _IncomeStatement({
    required this.controller,
    required this.names,
    required this.from,
    required this.to,
    required this.onRangeChanged,
    this.onOpenAccount,
  });

  @override
  Widget build(BuildContext context) {
    // 账本中出现过的月份（YYYY-MM，倒序），供自然月/年快捷筛选。
    final months = controller.txnMonths;
    // 收支按时间范围汇总（core 侧过滤，复杂交易跳过）。
    final report = LedgerReport.build(controller.doc, from: from, to: to);
    final expenseLines = report.linesUnder('Expenses');
    // 投资收入不是日常现金流，从收支表剔除，在投资小节按类别单独展示。
    final incomeLines = report
        .linesUnder('Income')
        .where((line) => !isInvestmentIncomeAccount(line.account))
        .toList();
    final hasData = expenseLines.isNotEmpty || incomeLines.isNotEmpty;
    return Column(
      children: [
        // 时间范围选择器：固定不随列表滚动。
        Padding(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.lg,
            AppSpacing.lg,
            AppSpacing.lg,
            AppSpacing.sm,
          ),
          child: Align(
            alignment: Alignment.centerLeft,
            child: _RangeChip(
              from: from,
              to: to,
              months: months,
              onPick: onRangeChanged,
            ),
          ),
        ),
        Expanded(
          child: hasData
              ? ListView(
                  padding: const EdgeInsets.fromLTRB(
                    AppSpacing.lg,
                    0,
                    AppSpacing.lg,
                    96,
                  ),
                  children: [
                    _Section(
                      title: '支出',
                      lines: expenseLines,
                      total: report.totalUnder('Expenses'),
                      names: names,
                      bars: true,
                      barTone: AmountTone.expense,
                      onTapAccount: onOpenAccount,
                    ),
                    const SizedBox(height: AppSpacing.md),
                    _Section(
                      title: '收入',
                      lines: incomeLines,
                      total: sumReportLines(incomeLines),
                      names: names,
                      negated: true,
                      bars: true,
                      barTone: AmountTone.income,
                      onTapAccount: onOpenAccount,
                    ),
                  ],
                )
              : const EmptyState(
                  icon: Icons.bar_chart_outlined,
                  message: '该时间范围内暂无收支记录',
                ),
        ),
      ],
    );
  }
}

/// 时间范围菜单项载荷。
enum _RangeKind { thisMonth, thisYear, month, year, all, custom }

class _RangePick {
  final _RangeKind kind;

  /// 自然月 `YYYY-MM` 或自然年 `YYYY`（仅 month/year 使用）。
  final String? key;

  const _RangePick(this.kind, {this.key});
}

/// 时间范围 chip：点击弹出菜单——本月/本年、自然月/自然年列表、
/// 自定义范围（日期区间选择器）、全部时间。
class _RangeChip extends StatefulWidget {
  final DateTime? from;
  final DateTime? to;
  final List<String> months;
  final void Function(DateTime? from, DateTime? to) onPick;

  const _RangeChip({
    required this.from,
    required this.to,
    required this.months,
    required this.onPick,
  });

  @override
  State<_RangeChip> createState() => _RangeChipState();
}

class _RangeChipState extends State<_RangeChip> {
  /// 是否处于生效的范围筛选（全部时间时为中性样式）。
  bool get _filtered => widget.from != null && widget.to != null;

  void _pickRange(DateTime? from, DateTime? to) => widget.onPick(from, to);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = AppTheme.colorsOf(context);
    final fg = _filtered
        ? theme.colorScheme.onPrimaryContainer
        : theme.colorScheme.onSurface;
    return PopupMenuButton<_RangePick>(
      key: const Key('report_range'),
      tooltip: '时间范围',
      onSelected: _select,
      itemBuilder: (context) => _items(context),
      child: Container(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.md,
          vertical: AppSpacing.sm,
        ),
        decoration: BoxDecoration(
          color: _filtered ? theme.colorScheme.primaryContainer : colors.card,
          border: Border.all(
            color: _filtered ? theme.colorScheme.primary : colors.border,
          ),
          borderRadius: BorderRadius.circular(AppRadius.chip),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.date_range, size: 18),
            const SizedBox(width: AppSpacing.xs),
            Text(
              _rangeLabel(widget.from, widget.to),
              style: theme.textTheme.labelLarge?.copyWith(
                color: fg,
                fontWeight: _filtered ? FontWeight.w600 : null,
              ),
            ),
            const SizedBox(width: AppSpacing.xs),
            Icon(Icons.expand_more, size: 18, color: fg),
          ],
        ),
      ),
    );
  }

  List<PopupMenuEntry<_RangePick>> _items(BuildContext context) {
    final now = DateTime.now();
    final theme = Theme.of(context);
    final colors = AppTheme.colorsOf(context);
    final headerStyle = theme.textTheme.labelMedium?.copyWith(
      color: colors.muted,
    );
    final years = {for (final m in widget.months) m.substring(0, 4)}.toList()
      ..sort((a, b) => b.compareTo(a));
    return [
      PopupMenuItem(
        value: const _RangePick(_RangeKind.thisMonth),
        child: Text('本月 · ${now.year}年${now.month}月'),
      ),
      PopupMenuItem(
        value: const _RangePick(_RangeKind.thisYear),
        child: Text('本年 · ${now.year}年'),
      ),
      const PopupMenuDivider(),
      if (widget.months.isNotEmpty) ...[
        PopupMenuItem<_RangePick>(
          enabled: false,
          height: 36,
          child: Text('按自然月份', style: headerStyle),
        ),
        for (final m in widget.months)
          PopupMenuItem(
            value: _RangePick(_RangeKind.month, key: m),
            child: Text(_monthLabel(m)),
          ),
        PopupMenuItem<_RangePick>(
          enabled: false,
          height: 36,
          child: Text('按自然年份', style: headerStyle),
        ),
        for (final y in years)
          PopupMenuItem(
            value: _RangePick(_RangeKind.year, key: y),
            child: Text('$y年'),
          ),
        const PopupMenuDivider(),
      ],
      const PopupMenuItem(
        value: _RangePick(_RangeKind.custom),
        child: Text('自定义范围…'),
      ),
      const PopupMenuItem(
        value: _RangePick(_RangeKind.all),
        child: Text('全部时间'),
      ),
    ];
  }

  void _select(_RangePick pick) {
    switch (pick.kind) {
      case _RangeKind.thisMonth:
        final now = DateTime.now();
        _emitMonth(now.year, now.month);
      case _RangeKind.thisYear:
        final now = DateTime.now();
        _emitYear(now.year);
      case _RangeKind.month:
        final p = pick.key!.split('-');
        _emitMonth(int.parse(p[0]), int.parse(p[1]));
      case _RangeKind.year:
        _emitYear(int.parse(pick.key!));
      case _RangeKind.all:
        _pickRange(null, null);
      case _RangeKind.custom:
        _pickCustomRange();
    }
  }

  void _emitMonth(int year, int month) =>
      _pickRange(DateTime(year, month), DateTime(year, month + 1, 0));

  void _emitYear(int year) =>
      _pickRange(DateTime(year), DateTime(year, 12, 31));

  /// 自定义范围：Material 日期区间选择器（闭区间，起止当日均计入）。
  Future<void> _pickCustomRange() async {
    final now = DateTime.now();
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(now.year - 20),
      lastDate: DateTime(now.year + 5, 12, 31),
      initialDateRange: widget.from != null && widget.to != null
          ? DateTimeRange(start: widget.from!, end: widget.to!)
          : null,
      helpText: '选择收支时间范围',
      // 全屏日历模式的确认按钮文案取 saveText（confirmText 仅输入模式用）。
      saveText: '确定',
      cancelText: '取消',
    );
    if (picked == null || !mounted) return;
    _pickRange(
      DateTime(picked.start.year, picked.start.month, picked.start.day),
      DateTime(picked.end.year, picked.end.month, picked.end.day),
    );
  }
}

/// 试算平衡：状态卡 + 计数 + 差额。
class _TrialBalance extends StatelessWidget {
  final LedgerReport report;

  const _TrialBalance({required this.report});

  @override
  Widget build(BuildContext context) {
    final balanced =
        report.trialResiduals.values.every((v) => v.isZero) &&
        report.unbalancedCount == 0;
    final theme = Theme.of(context);
    final colors = AppTheme.colorsOf(context);
    return ListView(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.lg,
        AppSpacing.lg,
        AppSpacing.lg,
        96,
      ),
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
                child: Text(
                  balanced ? '试算平衡' : '存在不平衡',
                  style: theme.textTheme.titleMedium,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.md),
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
                  contentPadding: EdgeInsets.zero,
                  title: Text('暂无交易'),
                ),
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

  /// 点击账户行回调（收支页跳转交易页）；null 时行不可点击。
  final ValueChanged<String>? onTapAccount;

  const _Section({
    required this.title,
    required this.lines,
    required this.total,
    required this.names,
    this.negated = false,
    this.bars = false,
    this.barTone = AmountTone.expense,
    this.onTapAccount,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = AppTheme.colorsOf(context);
    final shown = negated ? LedgerReport.negate(total) : total;
    // 收支合计按资金方向加符号；净退款/收入红冲时反转语义色。
    // 多币种正负混合时保留原始符号，避免给所有币种统一加错方向。
    final totalMixed = hasMixedSigns(shown.values);
    final totalTone = toneForSignedAmounts(shown.values, barTone);
    // 占比条基准：各货币内取最大绝对值。
    final maxAbs = <String, Decimal>{};
    for (final l in lines) {
      final values = negated ? l.negated().amounts : l.amounts;
      for (final e in values.entries) {
        final abs = e.value.compareTo(Decimal.fromInt(0)) < 0
            ? -e.value
            : e.value;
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
              onTap: onTapAccount == null
                  ? null
                  : () => onTapAccount!(l.account),
            ),
            const SizedBox(height: AppSpacing.sm),
          ],
          const Divider(),
          Row(
            children: [
              Text(
                '$title合计',
                style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              const Spacer(),
              AmountText.multi(
                bars && !totalMixed ? absAmounts(shown) : shown,
                tone: bars ? totalTone : AmountTone.neutral,
                showSign: bars && !totalMixed,
                style: AppText.amountMd(
                  bars
                      ? switch (totalTone) {
                          AmountTone.income => colors.income,
                          AmountTone.expense => colors.expense,
                          AmountTone.neutral => theme.colorScheme.onSurface,
                        }
                      : theme.colorScheme.onSurface,
                ),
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

  /// 点击整行回调；null 时仅展示不可点击。
  final VoidCallback? onTap;

  const _Line({
    required this.line,
    required this.name,
    required this.negated,
    required this.bars,
    required this.barTone,
    required this.maxAbs,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = AppTheme.colorsOf(context);
    final values = negated ? line.negated().amounts : line.amounts;
    final barColor = barTone == AmountTone.income
        ? colors.income
        : colors.expense;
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

    final content = Column(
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
                  Text(
                    name ?? line.account,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodyMedium,
                  ),
                  if (name != null)
                    Text(
                      line.account,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colors.muted,
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(width: AppSpacing.sm),
            AmountText.multi(
              values,
              style: AppText.amountSm(theme.colorScheme.onSurface),
            ),
            // 可点击时给出可跳转提示，明确该账户可查看对应交易。
            if (onTap != null) ...[
              const SizedBox(width: AppSpacing.xs),
              Icon(Icons.chevron_right, size: 18, color: colors.muted),
            ],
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

    if (onTap == null) return content;
    // 包一层透明 Material，让 InkWell 的水波在卡片背景上可见。
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(AppSpacing.sm),
        child: content,
      ),
    );
  }
}

/// 当前自然月 key（YYYY-MM，与账本交易月份同格式）。
String _monthKey(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}';

/// 日期 → YYYY-MM-DD。
String _dateKey(DateTime d) =>
    '${_monthKey(d)}-${d.day.toString().padLeft(2, '0')}';

/// 月份 key（YYYY-MM）→ `2026年12月`。
String _monthLabel(String month) {
  final p = month.split('-');
  if (p.length != 2) return month;
  final m = int.tryParse(p[1]);
  return m == null ? month : '${p[0]}年$m月';
}

/// 范围标签：整月 → `2026年12月`；整年 → `2026年`；
/// 其余 → `起 ~ 止`（同日只显示一天）；无范围 → `全部时间`。
String _rangeLabel(DateTime? from, DateTime? to) {
  if (from == null || to == null) return '全部时间';
  final fullMonth =
      from.day == 1 &&
      to.day == DateUtils.getDaysInMonth(to.year, to.month) &&
      from.year == to.year &&
      from.month == to.month;
  if (fullMonth) return '${from.year}年${from.month}月';
  final fullYear =
      from.day == 1 &&
      from.month == 1 &&
      to.day == 31 &&
      to.month == 12 &&
      from.year == to.year;
  if (fullYear) return '${from.year}年';
  final f = _dateKey(from);
  final t = _dateKey(to);
  return f == t ? f : '$f ~ $t';
}
