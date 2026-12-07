import 'package:material_ui/material_ui.dart';
import 'package:master_bean_core/master_bean_core.dart';

import '../ledger_controller.dart';
import 'theme.dart';

/// 批量更新持仓证券价格/净值，仅返回发生变化的 commodity。
Future<({String date, Map<String, Amount> prices})?> showUpdatePricesDialog(
  BuildContext context, {
  required LedgerController controller,
}) {
  return showDialog<({String date, Map<String, Amount> prices})>(
    context: context,
    builder: (_) => UpdatePricesDialog(controller: controller),
  );
}

class UpdatePricesDialog extends StatefulWidget {
  final LedgerController controller;

  const UpdatePricesDialog({super.key, required this.controller});

  @override
  State<UpdatePricesDialog> createState() => _UpdatePricesDialogState();
}

class _UpdatePricesDialogState extends State<UpdatePricesDialog> {
  final _date = TextEditingController();
  final _inputs = <String, TextEditingController>{};
  final _original = <String, PriceQuote?>{};
  String? _error;

  @override
  void initState() {
    super.initState();
    _date.text = LedgerController.today();
    final prices = widget.controller.investmentReport.prices;
    final commodities =
        widget.controller.investmentReport.holdings
            .map((h) => h.commodity)
            .toSet()
            .toList()
          ..sort();
    for (final commodity in commodities) {
      final latest = prices.latest(commodity);
      _original[commodity] = latest;
      _inputs[commodity] = TextEditingController(
        text: latest?.amount.number.toPlainString() ?? '',
      );
    }
  }

  @override
  void dispose() {
    _date.dispose();
    for (final input in _inputs.values) {
      input.dispose();
    }
    super.dispose();
  }

  void _submit() {
    final changed = <String, Amount>{};
    try {
      for (final entry in _inputs.entries) {
        final commodity = entry.key;
        final text = entry.value.text.trim();
        final original = _original[commodity];
        final info = widget.controller.securityByCommodity[commodity];
        final currency =
            original?.amount.currency ?? info?.quoteCurrency ?? 'CNY';
        if (text.isEmpty) {
          if (original != null) {
            throw FormatException('${info?.name ?? commodity} 价格不能为空');
          }
          continue;
        }
        final number = Decimal.parse(text);
        if (number.compareTo(Decimal.fromInt(0)) <= 0) {
          throw FormatException('${info?.name ?? commodity} 价格必须大于零');
        }
        if (original != null &&
            original.amount.number == number &&
            original.amount.currency == currency) {
          continue;
        }
        changed[commodity] = Amount(number, currency);
      }
      if (!RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(_date.text.trim())) {
        throw const FormatException('日期应为 YYYY-MM-DD');
      }
    } on FormatException catch (e) {
      setState(() => _error = e.message);
      return;
    }
    Navigator.pop(context, (date: _date.text.trim(), prices: changed));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Dialog(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 560, maxHeight: 720),
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.xl),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('更新净值/价格', style: theme.textTheme.titleLarge),
              const SizedBox(height: AppSpacing.lg),
              TextField(
                key: const Key('price_update_date'),
                controller: _date,
                decoration: const InputDecoration(labelText: '价格日期'),
              ),
              const SizedBox(height: AppSpacing.md),
              Flexible(
                child: ListView(
                  shrinkWrap: true,
                  children: [
                    for (final entry in _inputs.entries) ...[
                      _priceRow(entry.key, entry.value),
                      const Divider(height: AppSpacing.lg),
                    ],
                  ],
                ),
              ),
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                  child: Text(
                    _error!,
                    style: TextStyle(color: theme.colorScheme.error),
                  ),
                ),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  TextButton(
                    onPressed: () => Navigator.pop(context),
                    child: const Text('取消'),
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  FilledButton(
                    key: const Key('price_update_save'),
                    onPressed: _submit,
                    child: const Text('保存'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _priceRow(String commodity, TextEditingController input) {
    final theme = Theme.of(context);
    final colors = AppTheme.colorsOf(context);
    final info = widget.controller.securityByCommodity[commodity];
    final original = _original[commodity];
    final currency = original?.amount.currency ?? info?.quoteCurrency ?? 'CNY';
    return Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(info?.name ?? commodity, style: theme.textTheme.titleSmall),
              Text(
                original == null
                    ? '$commodity · 暂无价格'
                    : '$commodity · 上次 ${original.amount.number.toPlainString(minScale: 2)}'
                          ' $currency（${original.date}）',
                style: theme.textTheme.bodySmall?.copyWith(color: colors.muted),
              ),
            ],
          ),
        ),
        const SizedBox(width: AppSpacing.md),
        SizedBox(
          width: 150,
          child: TextField(
            key: Key('price_input_$commodity'),
            controller: input,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(
              labelText: info?.type == 'fund' ? '最新净值' : '最新价格',
              suffixText: currency,
            ),
          ),
        ),
      ],
    );
  }
}
