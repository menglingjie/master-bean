import 'package:material_ui/material_ui.dart';
import 'package:master_bean_core/master_bean_core.dart';

import '../l10n/app_localizations.dart';
import '../l10n/error_l10n.dart';
import '../ledger_controller.dart';
import 'investment_cash.dart';
import 'theme.dart';
import 'widgets/amount_text.dart';
import 'widgets/empty_state.dart';
import 'widgets/section_card.dart';

/// 投资页：估值汇总 + 按投资平台分组的持仓。
class InvestmentsPage extends StatelessWidget {
  final LedgerController controller;

  /// 从账户页点击平台后只展示该平台；null 表示投资总览。
  final String? focusedBroker;
  final VoidCallback onClearFocus;
  final void Function(Holding? holding) onBuy;
  final void Function(Holding? holding) onSell;
  final void Function(Holding holding) onAdjust;
  final void Function(Holding holding) onCashDividend;
  final void Function(Holding holding) onReinvestDividend;
  final VoidCallback onUpdatePrices;
  final void Function(Holding holding) onOpenDetail;
  final void Function(ValuationBasis basis) onBasisChanged;

  const InvestmentsPage({
    super.key,
    required this.controller,
    this.focusedBroker,
    required this.onClearFocus,
    required this.onBuy,
    required this.onSell,
    required this.onAdjust,
    required this.onCashDividend,
    required this.onReinvestDividend,
    required this.onUpdatePrices,
    required this.onOpenDetail,
    required this.onBasisChanged,
  });

  @override
  Widget build(BuildContext context) {
    final report = controller.investmentReport;
    final allBrokerAccounts = <String>{
      ...controller.allBrokerAccounts.map((a) => a.account),
      ...report.holdings.map((h) => h.brokerAccount),
    }.toList()..sort();
    final focus = focusedBroker;
    final brokerAccounts = focus == null || !allBrokerAccounts.contains(focus)
        ? allBrokerAccounts
        : [focus];
    return ListView(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.lg,
        AppSpacing.lg,
        AppSpacing.lg,
        120,
      ),
      children: [
        if (focus != null && allBrokerAccounts.contains(focus)) ...[
          SectionCard(
            child: Row(
              children: [
                const Icon(Icons.filter_alt_outlined, size: 18),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: Text(
                    context.tf('正在查看：{broker}', {
                      'broker': controller.accountByPath(focus)?.name ?? focus,
                    }),
                    key: const Key('investment_focus_label'),
                  ),
                ),
                TextButton(
                  key: const Key('investment_clear_focus'),
                  onPressed: onClearFocus,
                  child: Text(context.tr('查看全部平台')),
                ),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.md),
        ],
        _SummaryCard(
          report: report,
          basis: controller.valuationBasis,
          onBasisChanged: onBasisChanged,
        ),
        if (report.warnings.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: AppSpacing.md),
            child: SectionCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    context.tr('账本持仓警告'),
                    style: Theme.of(context).textTheme.titleSmall,
                  ),
                  for (final warning in report.warningDetails)
                    Text(
                      context.localizeCoreError(warning),
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                ],
              ),
            ),
          ),
        if (brokerAccounts.isEmpty)
          SizedBox(
            height: 360,
            child: EmptyState(
              icon: Icons.candlestick_chart_outlined,
              message: context.tr('还没有投资持仓，可买入或到账户页设置期初持仓'),
              actionLabel: context.tr('买入证券'),
              onAction: () => onBuy(null),
            ),
          )
        else
          for (final brokerAccount in brokerAccounts)
            _BrokerSection(
              controller: controller,
              brokerAccount: brokerAccount,
              closed: controller.isBrokerClosedByAccount(brokerAccount),
              holdings: report.holdingsUnderBrokerAccount(brokerAccount),
              onBuy: onBuy,
              onSell: onSell,
              onAdjust: onAdjust,
              onCashDividend: onCashDividend,
              onReinvestDividend: onReinvestDividend,
              onOpenDetail: onOpenDetail,
            ),
        if (brokerAccounts.isNotEmpty)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              key: const Key('investment_update_prices'),
              onPressed: onUpdatePrices,
              icon: const Icon(Icons.price_change_outlined),
              label: Text(context.tr('批量更新净值/价格')),
            ),
          ),
      ],
    );
  }
}

class _SummaryCard extends StatelessWidget {
  final InvestmentReport report;
  final ValuationBasis basis;
  final void Function(ValuationBasis basis) onBasisChanged;

  const _SummaryCard({
    required this.report,
    required this.basis,
    required this.onBasisChanged,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = AppTheme.colorsOf(context);
    final primary = InvestmentReport.totalsFor(report.holdings, basis: basis);
    final unrealized = report.totalUnrealizedGain;
    final unconverted = report.unconvertedHoldings;
    final unrealizedMixed = hasMixedSigns(unrealized.values);
    final unrealizedTone = toneForSignedAmounts(
      unrealized.values,
      AmountTone.income,
    );
    return SectionCard(
      title: Text(context.tr('投资组合'), style: theme.textTheme.titleMedium),
      trailing: Wrap(
        spacing: AppSpacing.xs,
        children: [
          ChoiceChip(
            key: const Key('investment_basis_cost'),
            showCheckmark: false,
            label: Text(context.tr('成本')),
            selected: basis == ValuationBasis.cost,
            onSelected: (_) => onBasisChanged(ValuationBasis.cost),
          ),
          ChoiceChip(
            key: const Key('investment_basis_market'),
            showCheckmark: false,
            label: Text(context.tr('市值')),
            selected: basis == ValuationBasis.market,
            onSelected: (_) => onBasisChanged(ValuationBasis.market),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            basis == ValuationBasis.market
                ? context.tr('总市值')
                : context.tr('总成本'),
            style: theme.textTheme.bodySmall?.copyWith(color: colors.muted),
          ),
          Align(
            alignment: Alignment.centerRight,
            child: AmountText.multi(
              primary,
              key: const Key('investment_summary_primary'),
              style: AppText.amountLg(theme.colorScheme.onSurface),
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
          _summaryRow(context, context.tr('总成本'), report.totalCost),
          _summaryRow(context, context.tr('总市值'), report.totalMarketValue),
          _summaryRow(
            context,
            context.tr('浮动盈亏'),
            unrealizedMixed ? unrealized : absAmounts(unrealized),
            tone: unrealizedTone,
            showSign: !unrealizedMixed,
            emptyLabel: unconverted.isEmpty
                ? null
                : context.tf('未折算 {n} 只持仓', {'n': unconverted.length}),
          ),
          if (unconverted.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: AppSpacing.xs),
              child: Text(
                context.tr('成本币种与报价币种不同，未折算浮动盈亏'),
                key: const Key('investment_unrealized_gain_unconverted'),
                style: theme.textTheme.bodySmall?.copyWith(color: colors.muted),
              ),
            ),
          _summaryRow(context, context.tr('累计收益'), report.totalReturn),
          _summaryRow(context, context.tr('已实现盈亏'), report.realizedGain),
          _summaryRow(context, context.tr('分红收入'), report.dividends),
          _summaryRow(context, context.tr('其他投资收入'), report.otherIncome),
          _summaryRow(context, context.tr('投资费用'), report.fees),
        ],
      ),
    );
  }

  Widget _summaryRow(
    BuildContext context,
    String label,
    Map<String, Decimal> values, {
    AmountTone tone = AmountTone.neutral,
    bool showSign = false,
    String? emptyLabel,
  }) {
    final colors = AppTheme.colorsOf(context);
    final color = switch (tone) {
      AmountTone.income => colors.income,
      AmountTone.expense => colors.expense,
      AmountTone.neutral => Theme.of(context).colorScheme.onSurface,
    };
    if (values.isEmpty && emptyLabel != null) {
      return Padding(
        padding: const EdgeInsets.only(top: AppSpacing.xs),
        child: SizedBox(
          width: double.infinity,
          child: Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.xs,
            children: [
              Text(label, style: const TextStyle(fontSize: 13)),
              Text(
                emptyLabel,
                key: Key('investment_summary_amount_$label'),
                style: AppText.amountSm(color),
              ),
            ],
          ),
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.only(top: AppSpacing.xs),
      child: SizedBox(
        width: double.infinity,
        child: Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: AppSpacing.sm,
          runSpacing: AppSpacing.xs,
          children: [
            Text(label, style: const TextStyle(fontSize: 13)),
            AmountText.multi(
              values,
              key: Key('investment_summary_amount_$label'),
              tone: tone,
              showSign: showSign,
              style: AppText.amountSm(color),
            ),
          ],
        ),
      ),
    );
  }
}

class _BrokerSection extends StatelessWidget {
  final LedgerController controller;
  final String brokerAccount;
  final bool closed;
  final List<Holding> holdings;
  final void Function(Holding? holding) onBuy;
  final void Function(Holding? holding) onSell;
  final void Function(Holding holding) onAdjust;
  final void Function(Holding holding) onCashDividend;
  final void Function(Holding holding) onReinvestDividend;
  final void Function(Holding holding) onOpenDetail;

  const _BrokerSection({
    required this.controller,
    required this.brokerAccount,
    required this.closed,
    required this.holdings,
    required this.onBuy,
    required this.onSell,
    required this.onAdjust,
    required this.onCashDividend,
    required this.onReinvestDividend,
    required this.onOpenDetail,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = AppTheme.colorsOf(context);
    final brokerOpen = controller.accountByPath(brokerAccount);
    final cashAccounts = brokerOpen == null
        ? const <OpenEntry>[]
        : controller.brokerCashAccounts(brokerOpen);
    final cash = sumReportLines(
      brokerCashLines(controller.report, brokerAccount),
    );
    final value = InvestmentReport.totalsFor(
      holdings,
      basis: controller.valuationBasis,
    );
    final total = _addMaps(cash, value);
    return Padding(
      padding: const EdgeInsets.only(top: AppSpacing.md),
      child: SectionCard(
        title: Row(
          children: [
            Flexible(
              child: Text(
                brokerOpen?.name ??
                    (brokerAccount.isEmpty
                        ? context.tr('未分组投资')
                        : brokerAccount),
                style: theme.textTheme.titleMedium,
              ),
            ),
            if (closed)
              Padding(
                padding: const EdgeInsets.only(left: AppSpacing.xs),
                child: Text(
                  context.tr('已关闭'),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colors.muted,
                  ),
                ),
              ),
          ],
        ),
        trailing: AmountText.multi(
          total,
          style: AppText.amountMd(theme.colorScheme.onSurface),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              context.tf('{accounts} 个现金账户 · 现金 {cash} · {holdings} 只持仓', {
                'accounts': cashAccounts.length,
                'cash': formatAmountsMap(cash),
                'holdings': holdings.length,
              }),
              style: theme.textTheme.bodySmall?.copyWith(color: colors.muted),
            ),
            if (closed)
              Padding(
                padding: const EdgeInsets.only(top: AppSpacing.xs),
                child: Text(
                  context.tr('平台已关闭，历史持仓只读；请在账户页重新开启后再交易。'),
                  key: Key('investment_closed_$brokerAccount'),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colors.muted,
                  ),
                ),
              ),
            for (final holding in holdings) ...[
              const Divider(height: AppSpacing.lg),
              _HoldingRow(
                controller: controller,
                holding: holding,
                closed: closed,
                onBuy: () => onBuy(holding),
                onSell: () => onSell(holding),
                onAdjust: () => onAdjust(holding),
                onCashDividend: () => onCashDividend(holding),
                onReinvestDividend: () => onReinvestDividend(holding),
                onOpenDetail: () => onOpenDetail(holding),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _HoldingRow extends StatelessWidget {
  final LedgerController controller;
  final Holding holding;
  final bool closed;
  final VoidCallback onBuy;
  final VoidCallback onSell;
  final VoidCallback onAdjust;
  final VoidCallback onCashDividend;
  final VoidCallback onReinvestDividend;
  final VoidCallback onOpenDetail;

  const _HoldingRow({
    required this.controller,
    required this.holding,
    required this.closed,
    required this.onBuy,
    required this.onSell,
    required this.onAdjust,
    required this.onCashDividend,
    required this.onReinvestDividend,
    required this.onOpenDetail,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = AppTheme.colorsOf(context);
    final info = controller.securityByCommodity[holding.commodity];
    final isFund = info?.type == 'fund';
    final unitLabel = isFund ? context.tr('份') : context.tr('股');
    final priceLabel = isFund ? context.tr('净值') : context.tr('现价');
    final basis = controller.valuationBasis;
    final value = basis == ValuationBasis.market
        ? holding.marketValue
        : holding.costBasis;
    final currency = basis == ValuationBasis.market
        ? holding.marketCurrency
        : holding.costCurrency;
    final gain = holding.unrealizedGain;
    final gainNegative = gain.isNegative;
    final nameWidget = Text(
      info?.name ?? holding.commodity,
      style: theme.textTheme.titleSmall,
    );
    final metaWidgets = <Widget>[
      Text(
        context.tf(
          '{commodity} · {units} {unit}\n成本 {cost} · {priceLabel} {price}',
          {
            'commodity': holding.commodity,
            'units': formatDecimalValue(holding.units),
            'unit': unitLabel,
            'cost': formatCurrencyValue(holding.averageCost),
            'priceLabel': priceLabel,
            'price': holding.price == null
                ? context.tr('未更新')
                : formatCurrencyValue(holding.price!.amount.number),
          },
        ),
        style: theme.textTheme.bodySmall?.copyWith(color: colors.muted),
      ),
      if (holding.price != null)
        Text(
          context.tf('价格日期 {date}', {'date': holding.price!.date}),
          style: theme.textTheme.bodySmall?.copyWith(color: colors.muted),
        ),
    ];
    final valueWidgets = <Widget>[
      AmountText(value, currency: currency),
      if (holding.hasCurrencyMismatch)
        Text(
          context.tf('成本 {cost} / 报价 {market}，未折算', {
            'cost': holding.costCurrency,
            'market': holding.marketCurrency,
          }),
          key: Key(
            'holding_unconverted_${holding.account}_${holding.costCurrency}',
          ),
          textAlign: TextAlign.end,
          style: theme.textTheme.bodySmall?.copyWith(color: colors.muted),
        )
      else
        Text(
          '${gainNegative ? '' : '+'}${formatCurrencyValue(gain)} ${holding.costCurrency}',
          textAlign: TextAlign.end,
          style: theme.textTheme.bodySmall?.copyWith(
            color: gainNegative ? colors.expense : colors.income,
          ),
        ),
    ];
    final menuButton = PopupMenuButton<String>(
      key: Key('holding_more_${holding.account}'),
      tooltip: context.tr('持仓操作'),
      onSelected: (value) {
        switch (value) {
          case 'buy':
            onBuy();
          case 'sell':
            onSell();
          case 'adjust':
            onAdjust();
          case 'cashDividend':
            onCashDividend();
          case 'reinvestDividend':
            onReinvestDividend();
          case 'detail':
            onOpenDetail();
        }
      },
      itemBuilder: (_) => closed
          ? [PopupMenuItem(value: 'detail', child: Text(context.tr('详情')))]
          : [
              PopupMenuItem(value: 'buy', child: Text(context.tr('买入'))),
              PopupMenuItem(value: 'sell', child: Text(context.tr('卖出'))),
              PopupMenuItem(
                value: 'adjust',
                child: Text(context.tr('调整份额/成本')),
              ),
              PopupMenuItem(
                value: 'cashDividend',
                child: Text(context.tr('现金分红')),
              ),
              PopupMenuItem(
                value: 'reinvestDividend',
                child: Text(context.tr('红利再投')),
              ),
              PopupMenuItem(value: 'detail', child: Text(context.tr('详情'))),
            ],
    );
    return InkWell(
      key: Key('holding_${holding.account}'),
      onTap: onOpenDetail,
      child: LayoutBuilder(
        builder: (context, constraints) {
          // 紧凑屏/长英文文案下金额与说明换到下方，避免挤压证券名称或溢出；
          // 中/大屏保留左右布局，保持原有列表密度。
          if (constraints.maxWidth < 480) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: nameWidget),
                    menuButton,
                  ],
                ),
                ...metaWidgets,
                const SizedBox(height: AppSpacing.xs),
                Wrap(
                  alignment: WrapAlignment.end,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: AppSpacing.sm,
                  runSpacing: AppSpacing.xs,
                  children: valueWidgets,
                ),
              ],
            );
          }
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [nameWidget, ...metaWidgets],
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 280),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: valueWidgets,
                ),
              ),
              menuButton,
            ],
          );
        },
      ),
    );
  }
}

Map<String, Decimal> _addMaps(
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
