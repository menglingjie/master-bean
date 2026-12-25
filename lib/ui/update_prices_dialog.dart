import 'package:material_ui/material_ui.dart';
import 'package:master_bean_core/master_bean_core.dart';

import '../l10n/app_localizations.dart';
import '../l10n/error_l10n.dart';
import '../ledger_controller.dart';
import 'theme.dart';

/// 批量更新结果。
/// [online] 是本次从网关获取且未被用户修改的行情，写入时用其数据日期与来源。
typedef PriceUpdateResult = ({
  String date,
  Map<String, Amount> prices,
  Map<String, GatewayQuote> online,
});

/// 批量更新持仓证券价格/净值，仅返回发生变化的 commodity。
Future<PriceUpdateResult?> showUpdatePricesDialog(
  BuildContext context, {
  required LedgerController controller,
  QuoteGatewayClient? gateway,
}) {
  return showDialog<PriceUpdateResult>(
    context: context,
    builder: (_) =>
        UpdatePricesDialog(controller: controller, gateway: gateway),
  );
}

class UpdatePricesDialog extends StatefulWidget {
  final LedgerController controller;

  /// 测试可注入；生产环境为 null 时按本机统一配置文件构造。
  /// 未配置网关（enabled=false 或地址为空）时不显示“从网络获取”按钮。
  final QuoteGatewayClient? gateway;

  const UpdatePricesDialog({super.key, required this.controller, this.gateway});

  @override
  State<UpdatePricesDialog> createState() => _UpdatePricesDialogState();
}

class _UpdatePricesDialogState extends State<UpdatePricesDialog> {
  final _date = TextEditingController();
  final _inputs = <String, TextEditingController>{};
  final _original = <String, PriceQuote?>{};
  final _online = <String, GatewayQuote>{};
  final _onlineErrors = <String, String>{};
  QuoteGatewayClient? _gateway;
  bool _fetching = false;
  String? _fetchSummary;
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
    _gateway = widget.gateway ?? QuoteGatewayClient.fromConfig();
  }

  @override
  void dispose() {
    _date.dispose();
    for (final input in _inputs.values) {
      input.dispose();
    }
    super.dispose();
  }

  /// 只填充表单，不落盘；用户确认后才写入账本。
  Future<void> _fetchOnline() async {
    final gateway = _gateway;
    if (gateway == null || _fetching) return;
    setState(() {
      _fetching = true;
      _error = null;
      _fetchSummary = null;
      _onlineErrors.clear();
    });
    try {
      final result = await gateway.fetch(_inputs.keys);
      if (!mounted) return;
      setState(() {
        _online.clear();
        for (final entry in result.quotes.entries) {
          final input = _inputs[entry.key];
          if (input == null) continue; // 网关返回了持仓之外的代码
          input.text = entry.value.price.toPlainString();
          _online[entry.key] = entry.value;
        }
        _onlineErrors.addAll(result.errors);
        if (result.asOf != null) _date.text = result.asOf!;
        final success = _online.length;
        final failed = _onlineErrors.length;
        _fetchSummary = success == 0 && failed > 0
            ? context.tr('未获取到有效行情')
            : failed > 0
            ? context.tf('已获取 {success} 项，{failed} 项失败', {
                'success': success,
                'failed': failed,
              })
            : context.plural('已获取 {n} 项', success);
      });
    } on Object catch (e) {
      if (!mounted) return;
      setState(
        () => _error = context.tf('获取行情失败：{error}', {
          'error': context.localizeError(e),
        }),
      );
    } finally {
      if (mounted) setState(() => _fetching = false);
    }
  }

  void _submit() {
    final changed = <String, Amount>{};
    final online = <String, GatewayQuote>{};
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
            throw FormatException(
              context.tf('{name} 价格不能为空', {'name': info?.name ?? commodity}),
            );
          }
          continue;
        }
        final number = Decimal.parse(text);
        if (number.compareTo(Decimal.fromInt(0)) <= 0) {
          throw FormatException(
            context.tf('{name} 价格必须大于零', {'name': info?.name ?? commodity}),
          );
        }
        if (original != null &&
            original.amount.number == number &&
            original.amount.currency == currency) {
          continue;
        }
        changed[commodity] = Amount(number, currency);
        // 用户改动过数值就视为手工价格，不再使用网关来源。
        final quote = _online[commodity];
        if (quote != null &&
            quote.price == number &&
            quote.currency == currency) {
          online[commodity] = quote;
        }
      }
      final needsManualDate = changed.keys.any(
        (commodity) => !online.containsKey(commodity),
      );
      if (needsManualDate && !isValidIsoDate(_date.text.trim())) {
        throw FormatException(context.tr('日期应为有效的 YYYY-MM-DD'));
      }
    } on FormatException catch (e) {
      setState(() => _error = context.localizeError(e));
      return;
    }
    var date = _date.text.trim();
    if (!isValidIsoDate(date)) {
      date = online.values.isEmpty
          ? LedgerController.today()
          : online.values.first.date;
    }
    Navigator.pop(context, (date: date, prices: changed, online: online));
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
              Text(context.tr('更新净值/价格'), style: theme.textTheme.titleLarge),
              const SizedBox(height: AppSpacing.lg),
              TextField(
                key: const Key('price_update_date'),
                controller: _date,
                decoration: InputDecoration(labelText: context.tr('价格日期')),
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
              if (_fetchSummary != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                  child: Text(_fetchSummary!, style: theme.textTheme.bodySmall),
                ),
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                  child: Text(
                    _error!,
                    style: TextStyle(color: theme.colorScheme.error),
                  ),
                ),
              if (_gateway != null)
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    key: const Key('price_fetch_online'),
                    onPressed: _fetching ? null : _fetchOnline,
                    icon: _fetching
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.cloud_download_outlined),
                    label: Text(
                      _fetching ? context.tr('获取中…') : context.tr('从网络获取'),
                    ),
                  ),
                ),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  TextButton(
                    onPressed: () => Navigator.pop(context),
                    child: Text(context.tr('取消')),
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  FilledButton(
                    key: const Key('price_update_save'),
                    onPressed: _submit,
                    child: Text(context.tr('保存')),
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
    final online = _online[commodity];
    final onlineError = _onlineErrors[commodity];
    final currency = original?.amount.currency ?? info?.quoteCurrency ?? 'CNY';
    final details = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(info?.name ?? commodity, style: theme.textTheme.titleSmall),
        Text(
          original == null
              ? context.tf('{commodity} · 暂无价格', {'commodity': commodity})
              : context.tf('{commodity} · 上次 {price} {currency}（{date}）', {
                  'commodity': commodity,
                  'price': original.amount.number.toPlainString(minScale: 2),
                  'currency': currency,
                  'date': original.date,
                }),
          style: theme.textTheme.bodySmall?.copyWith(color: colors.muted),
        ),
        if (online != null)
          Text(
            online.stale
                ? context.tf('网络 {date} · {source} · 数据可能过期', {
                    'date': online.date,
                    'source': online.source,
                  })
                : context.tf('网络 {date} · {source}', {
                    'date': online.date,
                    'source': online.source,
                  }),
            key: Key('price_online_$commodity'),
            style: theme.textTheme.bodySmall?.copyWith(color: colors.muted),
          ),
        if (onlineError != null)
          Text(
            context.tf('获取失败：{error}', {'error': onlineError}),
            key: Key('price_online_error_$commodity'),
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.error,
            ),
          ),
      ],
    );
    final field = TextField(
      key: Key('price_input_$commodity'),
      controller: input,
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      decoration: InputDecoration(
        labelText: info?.type == 'fund'
            ? context.tr('最新净值')
            : context.tr('最新价格'),
        suffixText: currency,
      ),
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        // 紧凑屏对话框内宽较窄：价格输入框换到下一行，避免左侧名称/日期被挤成
        // 很窄的列，也避免较长的英文标签截断。
        if (constraints.maxWidth < 360) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              details,
              const SizedBox(height: AppSpacing.sm),
              field,
            ],
          );
        }
        return Row(
          children: [
            Expanded(child: details),
            const SizedBox(width: AppSpacing.md),
            SizedBox(width: 150, child: field),
          ],
        );
      },
    );
  }
}
