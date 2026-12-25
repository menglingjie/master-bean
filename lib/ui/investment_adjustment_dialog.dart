import 'package:material_ui/material_ui.dart';
import 'package:master_bean_core/master_bean_core.dart';

import '../account_templates.dart';
import '../l10n/app_localizations.dart';
import 'theme.dart';
import 'widgets/amount_text.dart';

/// 投资持仓调整（初始化/对账）结果：日期、目标份额与每份成本。
class InvestmentAdjustmentDraft {
  final String date;
  final Decimal targetUnits;
  final Decimal targetCostPerUnit;
  final String commodity;
  final String currency;
  final String? acquiredDate;

  const InvestmentAdjustmentDraft({
    required this.date,
    required this.targetUnits,
    required this.targetCostPerUnit,
    required this.commodity,
    required this.currency,
    this.acquiredDate,
  });
}

/// 投资持仓调整（期初/对账）对话框：展示当前持仓，填写实际份额与每份成本，
/// 实时预览调整交易；差额由 `LedgerController.adjustInvestmentPosition` 入账。
class InvestmentAdjustmentDialog extends StatefulWidget {
  final OpenEntry entry;
  final LedgerDocument doc;

  /// 可选：从持仓行打开时用于预选证券品种与成本币种。
  final Holding? holding;

  const InvestmentAdjustmentDialog({
    super.key,
    required this.entry,
    required this.doc,
    this.holding,
  });

  @override
  State<InvestmentAdjustmentDialog> createState() =>
      _InvestmentAdjustmentDialogState();
}

class _InvestmentAdjustmentDialogState
    extends State<InvestmentAdjustmentDialog> {
  static final _zero = Decimal.fromInt(0);

  late final _date = TextEditingController(text: _today());
  final _units = TextEditingController();
  final _cost = TextEditingController();
  final _acquiredDate = TextEditingController();
  late final String _commodity;
  late String _currency;

  static String _today() {
    final n = DateTime.now();
    return '${n.year.toString().padLeft(4, '0')}-'
        '${n.month.toString().padLeft(2, '0')}-'
        '${n.day.toString().padLeft(2, '0')}';
  }

  @override
  void initState() {
    super.initState();
    _commodity = _resolveCommodity();
    _currency = _resolveCurrency();
    for (final controller in [_date, _units, _cost, _acquiredDate]) {
      controller.addListener(_refresh);
    }
  }

  @override
  void dispose() {
    _date.dispose();
    _units.dispose();
    _cost.dispose();
    _acquiredDate.dispose();
    super.dispose();
  }

  void _refresh() => setState(() {});

  String _resolveCommodity() {
    final holding = widget.holding;
    if (holding != null) return holding.commodity;
    if (widget.entry.currencies.isNotEmpty) {
      return widget.entry.currencies.first;
    }
    return widget.entry.account.split(':').last;
  }

  String _resolveCurrency() {
    final holding = widget.holding;
    if (holding != null) return holding.costCurrency;
    final holdings = InvestmentReport.build(widget.doc).holdings.where(
      (h) => h.account == widget.entry.account && h.commodity == _commodity,
    );
    if (holdings.isNotEmpty) return holdings.first.costCurrency;
    final info = widget.doc.commodities
        .where((c) => c.currency == _commodity)
        .firstOrNull;
    final quote = info?.quoteCurrency;
    return quote != null && Amount.isValidCurrency(quote) ? quote : 'CNY';
  }

  String get _unitLabel {
    final info = widget.doc.commodities
        .where((c) => c.currency == _commodity)
        .firstOrNull;
    return info?.type == 'fund' ? context.tr('份') : context.tr('股');
  }

  String get _securityName {
    final info = widget.doc.commodities
        .where((c) => c.currency == _commodity)
        .firstOrNull;
    return info?.name ?? _commodity;
  }

  _AdjustmentEvaluation _evaluate() {
    final date = _date.text.trim();
    final fallbackOpening = InvestmentReport.build(widget.doc).holdings
        .where(
          (h) =>
              h.account == widget.entry.account &&
              h.commodity == _commodity &&
              h.costCurrency == _currency,
        )
        .every((h) => h.units.isZero);
    if (!isValidIsoDate(date)) {
      return _AdjustmentEvaluation(
        date: date,
        dateValid: false,
        currency: _currency,
        availableCurrencies: [_currency],
        opening: fallbackOpening,
        error: context.tr('日期应为有效的 YYYY-MM-DD'),
      );
    }

    final report = InvestmentReport.build(widget.doc, onOrBefore: date);
    final holdings = report.holdings
        .where(
          (h) => h.account == widget.entry.account && h.commodity == _commodity,
        )
        .toList();
    final currencies = <String>{
      _currency,
      for (final holding in holdings)
        if (!holding.units.isZero) holding.costCurrency,
    }.toList()..sort();
    final current = holdings
        .where((h) => h.costCurrency == _currency)
        .firstOrNull;
    final currentUnits = current?.units ?? _zero;
    final currentAverageCost = current?.averageCost ?? _zero;
    final opening = current == null || currentUnits.isZero;

    _AdjustmentEvaluation fail(String message) => _AdjustmentEvaluation(
      date: date,
      dateValid: true,
      currency: _currency,
      availableCurrencies: currencies,
      current: current,
      opening: opening,
      error: message,
    );

    final unitsText = _units.text.trim();
    Decimal targetUnits;
    if (unitsText.isEmpty) {
      targetUnits = currentUnits;
    } else {
      try {
        targetUnits = Decimal.parse(unitsText);
      } on FormatException {
        return fail(context.tf('「{text}」不是合法份额', {'text': unitsText}));
      }
      if (targetUnits.compareTo(_zero) < 0) {
        return fail(context.tr('份额不能为负数'));
      }
    }

    final costText = _cost.text.trim();
    Decimal targetCost;
    if (costText.isEmpty) {
      if (targetUnits.isZero) {
        targetCost = _zero;
      } else if (currentUnits.compareTo(_zero) > 0) {
        targetCost = currentAverageCost;
      } else {
        return fail(context.tr('请填写每份成本'));
      }
    } else {
      try {
        targetCost = Decimal.parse(costText);
      } on FormatException {
        return fail(context.tf('「{text}」不是合法每份成本', {'text': costText}));
      }
      if (targetCost.compareTo(_zero) < 0) {
        return fail(context.tr('每份成本不能为负数'));
      }
      if (targetUnits.compareTo(_zero) > 0 &&
          targetCost.compareTo(_zero) <= 0) {
        return fail(context.tr('每份成本必须大于零'));
      }
    }

    final acquiredText = _acquiredDate.text.trim();
    InvestmentAdjustmentPlan plan;
    try {
      plan = planInvestmentAdjustment(
        doc: widget.doc,
        account: widget.entry.account,
        commodity: _commodity,
        date: date,
        currency: _currency,
        targetUnits: targetUnits,
        targetCostPerUnit: targetCost,
        acquiredDate: acquiredText.isEmpty ? null : acquiredText,
      );
    } on Object catch (e) {
      return fail(_messageOf(e));
    }
    return _AdjustmentEvaluation(
      date: date,
      dateValid: true,
      currency: _currency,
      availableCurrencies: currencies,
      current: current,
      opening: plan.isOpening,
      plan: plan,
    );
  }

  static String _messageOf(Object error) => switch (error) {
    FormatException(:final message) => message,
    StateError(:final message) => message,
    ArgumentError(:final message) => message?.toString() ?? error.toString(),
    _ => error.toString(),
  };

  String _trim(Decimal value, {int scale = 6, int minScale = 2}) {
    final text = value.round(scale).toPlainString(minScale: minScale);
    final dot = text.indexOf('.');
    String trimmed;
    if (dot < 0) {
      trimmed = text;
    } else {
      var end = text.length;
      while (end > dot + 1 + minScale && text[end - 1] == '0') {
        end--;
      }
      trimmed = text.substring(0, end);
    }
    final negative = trimmed.startsWith('-');
    final body = negative ? trimmed.substring(1) : trimmed;
    final bodyDot = body.indexOf('.');
    final intPart = bodyDot < 0 ? body : body.substring(0, bodyDot);
    final rest = bodyDot < 0 ? '' : body.substring(bodyDot);
    final grouped = intPart.replaceAllMapped(
      RegExp(r'(\d)(?=(\d{3})+(?!\d))'),
      (m) => '${m[1]},',
    );
    return '${negative ? '-' : ''}$grouped$rest';
  }

  String _signed(Decimal value) {
    final sign = value.compareTo(_zero) > 0 ? '+' : '';
    return '$sign${_trim(value)}';
  }

  String _signedMoney(Decimal value) {
    final sign = value.compareTo(_zero) > 0 ? '+' : '';
    return '$sign${formatCurrencyValue(value)}';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = AppTheme.colorsOf(context);
    final evaluation = _evaluate();
    final opening = evaluation.opening;
    final unitLabel = _unitLabel;
    final plan = evaluation.plan;
    final current = evaluation.current;
    final canSubmit =
        evaluation.dateValid &&
        evaluation.error == null &&
        plan != null &&
        plan.hasAdjustment;

    return Dialog(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 560),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(AppSpacing.xl),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                opening ? context.tr('设置期初持仓') : context.tr('持仓调整（对账）'),
                style: theme.textTheme.titleLarge,
              ),
              const SizedBox(height: AppSpacing.xs),
              Text(
                opening
                    ? context.tr('该证券账户还没有当前成本币种持仓，按真实份额与每份成本建立期初批次，不经过现金账户。')
                    : context.tr(
                        '把当前持仓调整为实际份额与每份成本；会平掉旧批次并重建一个目标批次，成本差额计入权益，不计入收支或已实现盈亏。',
                      ),
                style: theme.textTheme.bodySmall?.copyWith(color: colors.muted),
              ),
              const SizedBox(height: AppSpacing.lg),
              Text(
                context.tf('账户：{account} · {name}（{commodity}）', {
                  'account': accountDisplay(widget.entry),
                  'name': _securityName,
                  'commodity': _commodity,
                }),
                style: theme.textTheme.titleSmall,
              ),
              const SizedBox(height: AppSpacing.md),
              if (evaluation.availableCurrencies.length > 1) ...[
                Text(
                  context.tr('成本币种'),
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: colors.muted,
                  ),
                ),
                const SizedBox(height: AppSpacing.xs),
                Wrap(
                  spacing: AppSpacing.sm,
                  runSpacing: AppSpacing.xs,
                  children: [
                    for (final currency in evaluation.availableCurrencies)
                      ChoiceChip(
                        key: Key('investment_adjust_currency_$currency'),
                        label: Text(currency),
                        selected: currency == _currency,
                        onSelected: (_) {
                          if (currency == _currency) return;
                          setState(() {
                            _currency = currency;
                            _units.clear();
                            _cost.clear();
                            _acquiredDate.clear();
                          });
                        },
                      ),
                  ],
                ),
                const SizedBox(height: AppSpacing.md),
              ],
              TextField(
                key: const Key('investment_adjust_date'),
                controller: _date,
                decoration: InputDecoration(
                  labelText: opening
                      ? context.tr('期初日期 YYYY-MM-DD')
                      : context.tr('调整日期 YYYY-MM-DD（只统计截至当日流水）'),
                ),
              ),
              const SizedBox(height: AppSpacing.md),
              Container(
                key: const Key('investment_adjust_current'),
                padding: const EdgeInsets.all(AppSpacing.md),
                decoration: BoxDecoration(
                  color: colors.card,
                  border: Border.all(color: colors.border),
                  borderRadius: BorderRadius.circular(AppRadius.card),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      context.tr('账面持仓'),
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: colors.muted,
                      ),
                    ),
                    const SizedBox(height: AppSpacing.xs),
                    if (current != null &&
                        current.units.compareTo(_zero) > 0) ...[
                      Text(
                        '${_trim(current.units)} $unitLabel',
                        style: theme.textTheme.titleSmall,
                      ),
                      Text(
                        context.tf(
                          '成本合计 {cost} {currency} · 每份成本 {avg} {currency}',
                          {
                            'cost': formatCurrencyValue(current.costBasis),
                            'avg': _trim(current.averageCost),
                            'currency': _currency,
                          },
                        ),
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: colors.muted,
                        ),
                      ),
                    ] else
                      Text(
                        context.tr('无持仓'),
                        style: theme.textTheme.titleSmall,
                      ),
                  ],
                ),
              ),
              const SizedBox(height: AppSpacing.lg),
              LayoutBuilder(
                builder: (context, constraints) {
                  final scale = MediaQuery.textScalerOf(context).scale(1);
                  final unitsField = TextField(
                    key: const Key('investment_adjust_units'),
                    controller: _units,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: InputDecoration(
                      labelText: opening
                          ? context.tf('期初{unit}', {'unit': unitLabel})
                          : context.tr('实际份额'),
                      suffixText: unitLabel,
                    ),
                  );
                  final costField = TextField(
                    key: const Key('investment_adjust_cost'),
                    controller: _cost,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: InputDecoration(
                      labelText: context.tf('每份成本（{currency}）', {
                        'currency': _currency,
                      }),
                    ),
                  );
                  if (constraints.maxWidth < 360 * scale) {
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        unitsField,
                        const SizedBox(height: AppSpacing.md),
                        costField,
                      ],
                    );
                  }
                  return Row(
                    children: [
                      Expanded(child: unitsField),
                      const SizedBox(width: AppSpacing.md),
                      Expanded(child: costField),
                    ],
                  );
                },
              ),
              if (!opening)
                Padding(
                  padding: const EdgeInsets.only(top: AppSpacing.xs),
                  child: Text(
                    context.tr('留空表示保持当前值；份额填 0 表示清空该成本币种持仓。'),
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colors.muted,
                    ),
                  ),
                ),
              const SizedBox(height: AppSpacing.md),
              TextField(
                key: const Key('investment_adjust_acquired_date'),
                controller: _acquiredDate,
                decoration: InputDecoration(labelText: context.tr('取得日期（可空）')),
              ),
              if (plan != null)
                Padding(
                  padding: const EdgeInsets.only(top: AppSpacing.xs),
                  child: Text(
                    context.tf('默认取得日期：{date}', {'date': plan.acquiredDate}),
                    key: const Key('investment_adjust_acquired_default'),
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colors.muted,
                    ),
                  ),
                ),
              const SizedBox(height: AppSpacing.md),
              if (evaluation.error != null)
                Text(
                  evaluation.error!,
                  key: const Key('investment_adjust_error'),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.error,
                  ),
                )
              else if (plan == null)
                Text(
                  context.tr('填写完整后显示调整预览'),
                  key: const Key('investment_adjust_unchanged'),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colors.muted,
                  ),
                )
              else if (!plan.hasAdjustment)
                Text(
                  opening
                      ? context.tr('填写期初份额和每份成本')
                      : context.tr('账面与实际一致，无需调整'),
                  key: const Key('investment_adjust_unchanged'),
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: colors.muted,
                  ),
                )
              else ...[
                Column(
                  key: const Key('investment_adjust_preview'),
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (plan.isOpening)
                      Text(
                        context.tf(
                          '建立期初持仓：{units} {unit} · 每份成本 {cost} {currency} · 成本合计 {total} {currency}',
                          {
                            'units': _trim(plan.targetUnits),
                            'unit': unitLabel,
                            'cost': _trim(plan.targetCostPerUnit),
                            'currency': _currency,
                            'total': formatCurrencyValue(plan.targetCostBasis),
                          },
                        ),
                        style: theme.textTheme.bodyMedium,
                      )
                    else ...[
                      Text(
                        context.tf('份额：{from} → {to} {unit}（{delta}）', {
                          'from': _trim(plan.currentUnits),
                          'to': _trim(plan.targetUnits),
                          'unit': unitLabel,
                          'delta': _signed(plan.unitsDelta),
                        }),
                        style: theme.textTheme.bodyMedium,
                      ),
                      const SizedBox(height: AppSpacing.xs),
                      Text(
                        context.tf('每份成本：{from} → {to} {currency}', {
                          'from': _trim(plan.currentAverageCost),
                          'to': _trim(plan.targetCostPerUnit),
                          'currency': _currency,
                        }),
                        style: theme.textTheme.bodyMedium,
                      ),
                      const SizedBox(height: AppSpacing.xs),
                      Text(
                        context.tf(
                          '成本合计：{from} → {to} {currency}（{delta} {currency}）',
                          {
                            'from': formatCurrencyValue(plan.currentCostBasis),
                            'to': formatCurrencyValue(plan.targetCostBasis),
                            'currency': _currency,
                            'delta': _signedMoney(plan.costBasisDelta),
                          },
                        ),
                        style: theme.textTheme.bodyMedium,
                      ),
                    ],
                    const SizedBox(height: AppSpacing.xs),
                    Text(
                      context.tf('取得日期 {date} · 对方账户 {account}', {
                        'date': plan.acquiredDate,
                        'account': plan.isOpening
                            ? openingEquityAccount
                            : adjustmentEquityAccount,
                      }),
                      key: const Key('investment_adjust_equity'),
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colors.muted,
                      ),
                    ),
                  ],
                ),
              ],
              const SizedBox(height: AppSpacing.sm),
              Text(
                context.tr('调整交易不涉及现金、手续费或已实现收益；差额由权益承接，不改变月度收支统计。'),
                style: theme.textTheme.bodySmall?.copyWith(color: colors.muted),
              ),
              const SizedBox(height: AppSpacing.xl),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  TextButton(
                    key: const Key('investment_adjust_cancel'),
                    onPressed: () => Navigator.pop(context),
                    child: Text(context.tr('取消')),
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  FilledButton(
                    key: const Key('investment_adjust_submit'),
                    onPressed: canSubmit ? () => _submit(evaluation) : null,
                    child: Text(
                      opening ? context.tr('设置期初') : context.tr('保存调整'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _submit(_AdjustmentEvaluation evaluation) {
    final plan = evaluation.plan;
    if (plan == null || !plan.hasAdjustment) return;
    final acquiredText = _acquiredDate.text.trim();
    Navigator.pop(
      context,
      InvestmentAdjustmentDraft(
        date: plan.date,
        targetUnits: plan.targetUnits,
        targetCostPerUnit: plan.targetCostPerUnit,
        commodity: _commodity,
        currency: _currency,
        acquiredDate: acquiredText.isEmpty ? null : acquiredText,
      ),
    );
  }
}

class _AdjustmentEvaluation {
  final String date;
  final bool dateValid;
  final String currency;
  final List<String> availableCurrencies;
  final Holding? current;
  final bool opening;
  final InvestmentAdjustmentPlan? plan;
  final String? error;

  const _AdjustmentEvaluation({
    required this.date,
    required this.dateValid,
    required this.currency,
    required this.availableCurrencies,
    this.current,
    required this.opening,
    this.plan,
    this.error,
  });
}
