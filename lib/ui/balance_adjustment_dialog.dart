import 'package:material_ui/material_ui.dart';
import 'package:master_bean_core/master_bean_core.dart';

import '../account_templates.dart';
import '../l10n/app_localizations.dart';
import '../l10n/error_l10n.dart';
import 'theme.dart';
import 'widgets/amount_text.dart';

/// 余额调整（期初/对账）对话框：展示账面余额，填写实际余额，实时预览差额。
/// 返回 (日期, 各币种实际余额)；差额由 `LedgerController.adjustBalance` 入账。
class BalanceAdjustmentDialog extends StatefulWidget {
  final OpenEntry entry;
  final LedgerDocument doc;

  /// 负债/收入账户界面按正数展示，提交与预览由 core 负责符号转换。
  final bool negated;

  const BalanceAdjustmentDialog({
    super.key,
    required this.entry,
    required this.doc,
    this.negated = false,
  });

  @override
  State<BalanceAdjustmentDialog> createState() =>
      _BalanceAdjustmentDialogState();
}

class _BalanceAdjustmentDialogState extends State<BalanceAdjustmentDialog> {
  late final _date = TextEditingController(text: _today());
  final Map<String, TextEditingController> _inputs = {};

  static String _today() {
    final n = DateTime.now();
    return '${n.year.toString().padLeft(4, '0')}-'
        '${n.month.toString().padLeft(2, '0')}-'
        '${n.day.toString().padLeft(2, '0')}';
  }

  @override
  void initState() {
    super.initState();
    _date.addListener(_refresh);
  }

  @override
  void dispose() {
    _date.dispose();
    for (final c in _inputs.values) {
      c.dispose();
    }
    super.dispose();
  }

  void _refresh() => setState(() {});

  TextEditingController _inputFor(String currency) => _inputs.putIfAbsent(
    currency,
    () => TextEditingController()..addListener(_refresh),
  );

  /// 需要展示的币种：账户声明的货币 + 账面出现过的货币，至少一个。
  Set<String> _currencies(LedgerReport? book) {
    final set = <String>{...widget.entry.currencies};
    if (book != null) {
      for (final line in book.lines) {
        if (line.account == widget.entry.account) set.addAll(line.amounts.keys);
      }
    }
    if (set.isEmpty) set.add('CNY');
    return set;
  }

  /// 解析实际余额输入；空字段跳过，格式错误返回错误文案。
  ({Map<String, Decimal> amounts, String? error}) _actualAmounts(
    Iterable<String> currencies,
  ) {
    final amounts = <String, Decimal>{};
    for (final currency in currencies) {
      final text = _inputs[currency]?.text.trim() ?? '';
      if (text.isEmpty) continue;
      try {
        amounts[currency] = Decimal.parse(text);
      } on FormatException {
        return (
          amounts: amounts,
          error: context.tf('「{text}」不是合法金额', {'text': text}),
        );
      }
    }
    return (amounts: amounts, error: null);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = AppTheme.colorsOf(context);

    final date = _date.text.trim();
    final dateValid = isValidIsoDate(date);

    LedgerReport? book;
    BalanceAdjustmentPlan? plan;
    String? error;
    if (dateValid) {
      book = LedgerReport.build(widget.doc, to: tryParseIsoDate(date));
      final parsed = _actualAmounts(_currencies(book));
      if (parsed.error != null) {
        error = parsed.error;
      } else {
        try {
          plan = planBalanceAdjustment(
            doc: widget.doc,
            account: widget.entry.account,
            date: date,
            actualAmounts: parsed.amounts,
            negated: widget.negated,
          );
        } on Object catch (e) {
          error = context.localizeError(e);
        }
      }
    } else {
      error = context.tr('日期应为有效的 YYYY-MM-DD');
    }

    final currencies = _currencies(book);
    final opening = plan?.isOpening ?? false;
    final hasAdjustment = plan?.hasAdjustment ?? false;
    final hasUnadjusted = plan?.hasUnadjustedBalances ?? false;
    final unadjustedText = plan == null
        ? ''
        : formatAmountsMap(plan.displayUnadjustedBalances);
    final equityAccount = opening
        ? openingEquityAccount
        : adjustmentEquityAccount;

    return Dialog(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 520),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(AppSpacing.xl),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                opening ? context.tr('设置初始金额') : context.tr('余额调整（对账）'),
                style: theme.textTheme.titleLarge,
              ),
              const SizedBox(height: AppSpacing.xs),
              Text(
                opening
                    ? context.tr('账户还没有余额，按真实现有金额入账，不产生收支。')
                    : context.tr('把账面余额与真实余额对齐，差额会生成一笔调整交易，不计入收支统计。'),
                style: theme.textTheme.bodySmall?.copyWith(color: colors.muted),
              ),
              const SizedBox(height: AppSpacing.lg),
              Text(
                context.tf('账户：{account}', {
                  'account': accountDisplay(widget.entry),
                }),
                style: theme.textTheme.titleSmall,
              ),
              const SizedBox(height: AppSpacing.md),
              TextField(
                key: const Key('balance_adjust_date'),
                controller: _date,
                decoration: InputDecoration(
                  labelText: context.tr('调整日期（只统计该日期之前的流水）'),
                ),
              ),
              const SizedBox(height: AppSpacing.lg),
              for (final currency in currencies)
                Padding(
                  padding: const EdgeInsets.only(bottom: AppSpacing.md),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              context.tr('账面余额'),
                              style: theme.textTheme.labelSmall?.copyWith(
                                color: colors.muted,
                              ),
                            ),
                            Text(
                              _bookText(plan, currency),
                              style: theme.textTheme.titleSmall,
                            ),
                          ],
                        ),
                      ),
                      SizedBox(
                        width: 200,
                        child: TextField(
                          key: Key('balance_adjust_actual_$currency'),
                          controller: _inputFor(currency),
                          keyboardType: const TextInputType.numberWithOptions(
                            decimal: true,
                            signed: true,
                          ),
                          decoration: InputDecoration(
                            labelText: context.tr('实际余额'),
                            suffixText: currency,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              if (error != null)
                Text(
                  error,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.error,
                  ),
                )
              else ...[
                if (plan != null && hasAdjustment)
                  Text(
                    context.tf('差额：{amount}', {
                      'amount': formatAmountsMap(plan.displayDifferences),
                    }),
                    key: const Key('balance_adjust_preview'),
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: theme.colorScheme.onSurface,
                    ),
                  ),
                if (hasUnadjusted)
                  Text(
                    context.tf(
                      '未调整（留空、账面余额保持不变）：{amount}。仍有币种未对齐，请在上方逐币种填写实际余额。',
                      {'amount': unadjustedText},
                    ),
                    key: const Key('balance_adjust_unadjusted'),
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colors.muted,
                    ),
                  ),
                if (plan != null && !hasAdjustment && !hasUnadjusted)
                  Text(
                    context.tr('账面与实际一致，无需调整'),
                    key: const Key('balance_adjust_preview'),
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: colors.muted,
                    ),
                  ),
              ],
              const SizedBox(height: AppSpacing.sm),
              Text(
                context.tf('对方账户：{account}', {'account': equityAccount}),
                style: theme.textTheme.bodySmall?.copyWith(color: colors.muted),
              ),
              const SizedBox(height: AppSpacing.xl),
              Wrap(
                alignment: WrapAlignment.end,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: AppSpacing.sm,
                runSpacing: AppSpacing.xs,
                children: [
                  TextButton(
                    onPressed: () => Navigator.pop(context),
                    child: Text(context.tr('取消')),
                  ),
                  FilledButton(
                    key: const Key('balance_adjust_submit'),
                    onPressed: plan == null || !hasAdjustment
                        ? null
                        : () => _submit(date, currencies),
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

  String _bookText(BalanceAdjustmentPlan? plan, String currency) {
    final value = plan?.displayBookBalances[currency];
    if (value == null) return '0.00 $currency';
    return '${formatCurrencyValue(value)} $currency';
  }

  void _submit(String date, Set<String> currencies) {
    final parsed = _actualAmounts(currencies);
    if (parsed.error != null || parsed.amounts.isEmpty) return;
    Navigator.pop(context, (date, parsed.amounts));
  }
}
