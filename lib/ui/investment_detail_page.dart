import 'package:material_ui/material_ui.dart';
import 'package:master_bean_core/master_bean_core.dart';

import '../l10n/app_localizations.dart';
import '../ledger_controller.dart';
import 'theme.dart';
import 'widgets/amount_text.dart';
import 'widgets/section_card.dart';

/// 单个证券账户的持仓、交易与净值历史。
class InvestmentDetailPage extends StatelessWidget {
  final LedgerController controller;
  final Holding initialHolding;
  final bool closed;
  final VoidCallback onBuy;
  final VoidCallback onSell;
  final VoidCallback onAdjust;
  final VoidCallback onCashDividend;
  final VoidCallback onReinvestDividend;
  final VoidCallback onUpdatePrices;
  final void Function(TransactionEntry) onEdit;

  const InvestmentDetailPage({
    super.key,
    required this.controller,
    required this.initialHolding,
    required this.closed,
    required this.onBuy,
    required this.onSell,
    required this.onAdjust,
    required this.onCashDividend,
    required this.onReinvestDividend,
    required this.onUpdatePrices,
    required this.onEdit,
  });

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final report = controller.investmentReport;
        final holding =
            report.holdings
                .where(
                  (h) =>
                      h.account == initialHolding.account &&
                      h.costCurrency == initialHolding.costCurrency,
                )
                .firstOrNull ??
            initialHolding;
        final isClosed =
            closed || controller.isBrokerClosedByAccount(holding.brokerAccount);
        final info = controller.securityByCommodity[holding.commodity];
        final theme = Theme.of(context);
        final colors = AppTheme.colorsOf(context);
        final transactions = controller.transactionsWhere(
          (entry) =>
              entry.txn.postings.any((p) => p.account == holding.account),
        );
        final prices = report.prices.history(holding.commodity).toList()
          ..sort((a, b) => b.date.compareTo(a.date));
        final dividends = report.dividendsForHolding(holding);
        final realized = report.realizedGainForHolding(holding);
        final totalReturn = report.totalReturnForHolding(holding);
        final sameCommodityHoldings = report
            .holdingsForCommodity(holding.commodity)
            .length;
        return Scaffold(
          appBar: AppBar(
            title: Text(info?.name ?? holding.commodity),
            actions: [
              IconButton(
                key: const Key('detail_update_price'),
                icon: const Icon(Icons.price_change_outlined),
                tooltip: context.tr('更新净值/价格'),
                onPressed: onUpdatePrices,
              ),
            ],
          ),
          body: ListView(
            padding: const EdgeInsets.all(AppSpacing.lg),
            children: [
              if (isClosed) ...[
                SectionCard(
                  child: Text(
                    context.tr('所属投资平台已关闭，当前为只读；请在账户页重新开启后再交易。'),
                    key: const Key('detail_broker_closed'),
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colors.muted,
                    ),
                  ),
                ),
                const SizedBox(height: AppSpacing.md),
              ],
              SectionCard(
                title: Text(
                  holding.commodity,
                  style: theme.textTheme.titleMedium,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      context.tf('{units} {unit} · 成本 {cost} {currency}', {
                        'units': holding.units.toPlainString(),
                        'unit': context.tr(info?.type == 'fund' ? '份' : '股'),
                        'cost': holding.averageCost.toPlainString(minScale: 2),
                        'currency': holding.costCurrency,
                      }),
                    ),
                    const SizedBox(height: AppSpacing.sm),
                    _amountRow(
                      context,
                      context.tr('持仓成本'),
                      holding.costBasis,
                      holding.costCurrency,
                    ),
                    _amountRow(
                      context,
                      context.tr('持仓市值'),
                      holding.marketValue,
                      holding.marketCurrency,
                    ),
                    if (holding.hasCurrencyMismatch)
                      _amountRow(
                        context,
                        context.tr('浮动盈亏'),
                        null,
                        holding.costCurrency,
                        unconvertedLabel: context.tf(
                          '成本 {costCurrency} 与报价 {marketCurrency} 币种不同，未折算',
                          {
                            'costCurrency': holding.costCurrency,
                            'marketCurrency': holding.marketCurrency,
                          },
                        ),
                      )
                    else
                      _amountRow(
                        context,
                        context.tr('浮动盈亏'),
                        holding.unrealizedGain,
                        holding.costCurrency,
                        colored: true,
                      ),
                    _multiAmountRow(
                      context,
                      context.tr('累计分红'),
                      dividends,
                      rowKey: 'detail_dividends',
                    ),
                    _multiAmountRow(
                      context,
                      context.tr('已实现盈亏'),
                      realized,
                      rowKey: 'detail_realized_gain',
                      colored: true,
                    ),
                    _multiAmountRow(
                      context,
                      context.tr('累计收益'),
                      totalReturn,
                      rowKey: 'detail_total_return',
                      colored: true,
                    ),
                    if (sameCommodityHoldings > 1)
                      Padding(
                        padding: const EdgeInsets.only(top: AppSpacing.xs),
                        child: Text(
                          context.tr('累计分红与已实现盈亏按当前证券账户统计（不含其他平台）'),
                          key: const Key('detail_security_aggregate_note'),
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: colors.muted,
                          ),
                        ),
                      ),
                    Padding(
                      padding: const EdgeInsets.only(top: AppSpacing.xs),
                      child: Text(
                        context.tr('累计收益 = 浮动盈亏 + 已实现盈亏 + 累计分红；除息导致的价格回落不是亏损'),
                        key: const Key('detail_total_return_note'),
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: colors.muted,
                        ),
                      ),
                    ),
                    if (holding.price == null)
                      Text(
                        context.tr('净值未更新，当前按成本估值'),
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: colors.muted,
                        ),
                      )
                    else
                      Text(
                        context.tf('价格 {price} {currency}（{date}）', {
                          'price': holding.price!.amount.number.toPlainString(
                            minScale: 2,
                          ),
                          'currency': holding.price!.amount.currency,
                          'date': holding.price!.date,
                        }),
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: colors.muted,
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: AppSpacing.md),
              Row(
                children: [
                  Expanded(
                    child: FilledButton.icon(
                      key: const Key('detail_buy'),
                      onPressed: isClosed ? null : onBuy,
                      icon: const Icon(Icons.add),
                      label: Text(context.tr('买入')),
                    ),
                  ),
                  const SizedBox(width: AppSpacing.md),
                  Expanded(
                    child: OutlinedButton.icon(
                      key: const Key('detail_sell'),
                      onPressed: isClosed ? null : onSell,
                      icon: const Icon(Icons.remove),
                      label: Text(context.tr('卖出')),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.sm),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      key: const Key('detail_cash_dividend'),
                      onPressed: isClosed ? null : onCashDividend,
                      icon: const Icon(Icons.payments_outlined),
                      label: Text(context.tr('现金分红')),
                    ),
                  ),
                  const SizedBox(width: AppSpacing.md),
                  Expanded(
                    child: OutlinedButton.icon(
                      key: const Key('detail_reinvest_dividend'),
                      onPressed: isClosed ? null : onReinvestDividend,
                      icon: const Icon(Icons.autorenew),
                      label: Text(context.tr('红利再投')),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.sm),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  key: const Key('detail_adjust_position'),
                  onPressed: isClosed ? null : onAdjust,
                  icon: const Icon(Icons.tune_outlined),
                  label: Text(context.tr('调整份额/每份成本')),
                ),
              ),
              const SizedBox(height: AppSpacing.lg),
              SectionCard(
                title: Text(
                  context.tr('交易记录'),
                  style: theme.textTheme.titleMedium,
                ),
                child: transactions.isEmpty
                    ? Text(context.tr('暂无交易'))
                    : Column(
                        children: [
                          for (final (index, entry) in transactions.indexed)
                            Material(
                              color: Colors.transparent,
                              child: ListTile(
                                contentPadding: EdgeInsets.zero,
                                onTap: () => onEdit(entry),
                                title: Text(
                                  entry.txn.narration.isEmpty
                                      ? context.tr('投资交易')
                                      : entry.txn.narration,
                                ),
                                subtitle: Text(entry.txn.date),
                                trailing: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Text(
                                      '${entry.txn.postings.where((p) => p.account == holding.account).map((p) => p.amount?.number.toPlainString() ?? '').join(', ')}'
                                      ' ${holding.commodity}',
                                    ),
                                    IconButton(
                                      key: Key(
                                        'detail_edit_transaction_$index',
                                      ),
                                      icon: const Icon(Icons.edit_outlined),
                                      tooltip: context.tr('编辑投资记录'),
                                      onPressed: () => onEdit(entry),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                        ],
                      ),
              ),
              const SizedBox(height: AppSpacing.md),
              SectionCard(
                title: Text(
                  context.tr('净值记录'),
                  style: theme.textTheme.titleMedium,
                ),
                child: prices.isEmpty
                    ? Text(context.tr('暂无净值记录'))
                    : Column(
                        children: [
                          for (final price in prices)
                            ListTile(
                              contentPadding: EdgeInsets.zero,
                              title: Text(price.amount.toString()),
                              subtitle: Text(
                                price.fromPriceDirective
                                    ? price.date
                                    : context.tf('{date} · 来自交易', {
                                        'date': price.date,
                                      }),
                              ),
                            ),
                        ],
                      ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _multiAmountRow(
    BuildContext context,
    String label,
    Map<String, Decimal> values, {
    required String rowKey,
    bool colored = false,
  }) {
    final colors = AppTheme.colorsOf(context);
    final mixed = hasMixedSigns(values.values);
    final display = colored && !mixed ? absAmounts(values) : values;
    final tone = colored
        ? toneForSignedAmounts(values.values, AmountTone.income)
        : AmountTone.neutral;
    final color = switch (tone) {
      AmountTone.income => colors.income,
      AmountTone.expense => colors.expense,
      AmountTone.neutral => Theme.of(context).colorScheme.onSurface,
    };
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
            Text(label),
            AmountText.multi(
              display,
              key: Key(rowKey),
              tone: tone,
              showSign: colored && !mixed,
              style: colored ? AppText.amountMd(color) : null,
            ),
          ],
        ),
      ),
    );
  }

  Widget _amountRow(
    BuildContext context,
    String label,
    Decimal? value,
    String currency, {
    bool colored = false,
    String? unconvertedLabel,
  }) {
    final colors = AppTheme.colorsOf(context);
    if (value == null) {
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
              Text(label),
              Text(
                unconvertedLabel ?? context.tr('未折算'),
                key: const Key('detail_unrealized_gain_unconverted'),
                style: Theme.of(context).textTheme.bodySmall
                    ?.copyWith(color: colors.muted),
              ),
            ],
          ),
        ),
      );
    }
    final negative = value.isNegative;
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
            Text(label),
            AmountText(
              colored ? value.abs : value,
              currency: currency,
              tone: colored
                  ? (negative ? AmountTone.expense : AmountTone.income)
                  : AmountTone.neutral,
              showSign: colored,
              style: colored
                  ? AppText.amountMd(negative ? colors.expense : colors.income)
                  : null,
            ),
          ],
        ),
      ),
    );
  }
}
