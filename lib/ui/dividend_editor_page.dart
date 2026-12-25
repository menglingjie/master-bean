import 'package:material_ui/material_ui.dart';
import 'package:master_bean_core/master_bean_core.dart';

import '../l10n/app_localizations.dart';
import '../ledger_controller.dart';
import 'theme.dart';
import 'widgets/account_picker_field.dart';
import 'widgets/amount_text.dart';
import 'widgets/section_card.dart';

enum DividendEditorAction { cash, reinvest }

Future<Transaction?> showDividendEditor(
  BuildContext context, {
  required LedgerController controller,
  required DividendEditorAction action,
  Holding? initialHolding,
}) {
  return Navigator.of(context).push<Transaction>(
    MaterialPageRoute(
      fullscreenDialog: true,
      builder: (_) => DividendEditorPage(
        controller: controller,
        action: action,
        initialHolding: initialHolding,
      ),
    ),
  );
}

class DividendEditorPage extends StatefulWidget {
  final LedgerController controller;
  final DividendEditorAction action;
  final Holding? initialHolding;

  const DividendEditorPage({
    super.key,
    required this.controller,
    required this.action,
    this.initialHolding,
  });

  @override
  State<DividendEditorPage> createState() => _DividendEditorPageState();
}

class _DividendEditorPageState extends State<DividendEditorPage> {
  final _date = TextEditingController();
  final _amount = TextEditingController();
  final _units = TextEditingController();
  final _price = TextEditingController();
  final _payee = TextEditingController();
  final _narration = TextEditingController();

  late DividendEditorAction _action;
  String? _securityAccount;
  String? _holdingCostCurrency;
  String? _cashAccount;
  String? _error;

  bool get _isCash => _action == DividendEditorAction.cash;
  InvestmentReport get _report => widget.controller.investmentReport;
  List<Holding> get _holdings => _report.holdings
      .where(
        (h) =>
            h.units.compareTo(Decimal.fromInt(0)) > 0 &&
            !widget.controller.isBrokerClosedByAccount(h.brokerAccount),
      )
      .toList();

  Holding? get _selectedHolding {
    final account = _securityAccount;
    if (account == null) return null;
    final costCurrency = _holdingCostCurrency;
    return _holdings
        .where(
          (h) =>
              h.account == account &&
              (costCurrency == null || h.costCurrency == costCurrency),
        )
        .firstOrNull;
  }

  String _holdingSelectionValue(Holding holding) =>
      '${holding.account}\u0000${holding.costCurrency}';

  void _selectHoldingValue(String value) {
    final separator = value.indexOf('\u0000');
    _securityAccount = separator < 0 ? value : value.substring(0, separator);
    _holdingCostCurrency = separator < 0
        ? null
        : value.substring(separator + 1);
  }

  String get _selectedCommodity => _selectedHolding?.commodity ?? '';

  String get _currency =>
      _selectedHolding?.costCurrency ??
      widget
          .controller
          .securityByCommodity[_selectedCommodity]
          ?.quoteCurrency ??
      'CNY';

  String get _selectedSecurityName =>
      widget.controller.securityByCommodity[_selectedCommodity]?.name ??
      _selectedCommodity;

  @override
  void initState() {
    super.initState();
    _action = widget.action;
    _date.text = LedgerController.today();
    final initial = widget.initialHolding;
    final holdings = _holdings;
    final selected = initial == null
        ? holdings.firstOrNull
        : holdings
                  .where(
                    (h) =>
                        h.account == initial.account &&
                        h.costCurrency == initial.costCurrency,
                  )
                  .firstOrNull ??
              holdings.firstOrNull;
    _securityAccount = selected?.account;
    _holdingCostCurrency = selected?.costCurrency;
    _price.text = selected?.price?.amount.number.toPlainString() ?? '';
    _cashAccount = _defaultCashAccount();
  }

  @override
  void dispose() {
    for (final controller in [
      _date,
      _amount,
      _units,
      _price,
      _payee,
      _narration,
    ]) {
      controller.dispose();
    }
    super.dispose();
  }

  String? _defaultCashAccount() {
    final holding = _selectedHolding;
    final accounts = widget.controller.investmentCashAccounts;
    if (holding != null && holding.brokerAccount.isNotEmpty) {
      final brokerCash = '${holding.brokerAccount}:Cash';
      for (final account in accounts) {
        if (account.account == brokerCash) return brokerCash;
      }
    }
    return accounts.isEmpty ? null : accounts.first.account;
  }

  Decimal? _decimal(TextEditingController controller) {
    final text = controller.text.trim();
    if (text.isEmpty) return null;
    try {
      return Decimal.parse(text);
    } on FormatException {
      return null;
    }
  }

  CashDividendPlan? _cashPreview() {
    final holding = _selectedHolding;
    final cash = _cashAccount;
    final amount = _decimal(_amount);
    if (holding == null || cash == null || amount == null) return null;
    try {
      return planCashDividend(
        date: _date.text.trim(),
        cashAccount: cash,
        incomeAccount: dividendIncomeAccountFor(
          holding.commodity,
          brokerAccount: holding.brokerAccount,
        ),
        amount: amount,
        currency: _currency,
        payee: _payee.text.trim().isEmpty ? null : _payee.text.trim(),
        narration: _narration.text.trim().isEmpty
            ? '现金分红 $_selectedSecurityName'
            : _narration.text.trim(),
      );
    } on Object {
      return null;
    }
  }

  ReinvestDividendPlan? _reinvestPreview() {
    final holding = _selectedHolding;
    final units = _decimal(_units);
    final price = _decimal(_price);
    if (holding == null || units == null || price == null) return null;
    try {
      return planReinvestDividend(
        date: _date.text.trim(),
        securityAccount: holding.account,
        incomeAccount: dividendIncomeAccountFor(
          holding.commodity,
          brokerAccount: holding.brokerAccount,
        ),
        commodity: holding.commodity,
        units: units,
        price: price,
        currency: _currency,
        payee: _payee.text.trim().isEmpty ? null : _payee.text.trim(),
        narration: _narration.text.trim().isEmpty
            ? '红利再投 $_selectedSecurityName'
            : _narration.text.trim(),
      );
    } on Object {
      return null;
    }
  }

  void _submit() {
    try {
      if (!isValidIsoDate(_date.text.trim())) {
        throw FormatException(context.tr('日期应为有效的 YYYY-MM-DD'));
      }
      if (_selectedHolding == null) {
        throw FormatException(context.tr('请选择分红持仓'));
      }
      if (_isCash) {
        if (_cashAccount == null) throw FormatException(context.tr('请选择收款账户'));
        final plan = _cashPreview();
        if (plan == null) throw FormatException(context.tr('请填写大于零的分红金额'));
        Navigator.pop(context, plan.transaction);
      } else {
        final plan = _reinvestPreview();
        if (plan == null) {
          throw FormatException(context.tr('请填写大于零的再投份额和价格/净值'));
        }
        Navigator.pop(context, plan.transaction);
      }
    } on Object catch (e) {
      final message = e is FormatException
          ? e.message
          : e is ArgumentError
          ? e.message
          : e.toString();
      setState(() => _error = message);
    }
  }

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: tryParseIsoDate(_date.text) ?? DateTime.now(),
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
    );
    if (picked != null && mounted) {
      setState(() => _date.text = _formatDate(picked));
    }
  }

  static String _formatDate(DateTime date) =>
      '${date.year.toString().padLeft(4, '0')}-'
      '${date.month.toString().padLeft(2, '0')}-'
      '${date.day.toString().padLeft(2, '0')}';

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          key: const Key('dividend_editor_close'),
          icon: const Icon(Icons.close),
          tooltip: context.tr('关闭'),
          onPressed: () => Navigator.pop(context),
        ),
        title: Text(context.tr('记录分红')),
      ),
      body: SafeArea(
        top: false,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: ListView(
              key: const Key('dividend_editor_body'),
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.lg,
                AppSpacing.lg,
                AppSpacing.lg,
                120,
              ),
              children: [
                SectionCard(
                  title: Text(
                    context.tr('分红持仓'),
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  child: _holdingForm(),
                ),
                const SizedBox(height: AppSpacing.md),
                SectionCard(
                  title: Text(
                    context.tr('分红信息'),
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  child: _transactionForm(),
                ),
                const SizedBox(height: AppSpacing.md),
                _previewCard(),
                if (_error != null) ...[
                  const SizedBox(height: AppSpacing.sm),
                  Text(
                    _error!,
                    key: const Key('dividend_editor_error'),
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
      bottomNavigationBar: SafeArea(
        top: false,
        child: Container(
          decoration: BoxDecoration(
            color: AppTheme.colorsOf(context).card,
            border: Border(
              top: BorderSide(color: AppTheme.colorsOf(context).border),
            ),
          ),
          child: Center(
            heightFactor: 1,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 720),
              child: Padding(
                padding: const EdgeInsets.all(AppSpacing.lg),
                child: Row(
                  key: const Key('dividend_editor_actions'),
                  children: [
                    Expanded(
                      child: TextButton(
                        key: const Key('dividend_editor_cancel'),
                        onPressed: () => Navigator.pop(context),
                        child: Text(context.tr('取消')),
                      ),
                    ),
                    const SizedBox(width: AppSpacing.md),
                    Expanded(
                      flex: 2,
                      child: FilledButton(
                        key: const Key('dividend_editor_submit'),
                        onPressed: _submit,
                        child: Text(
                          _isCash ? context.tr('确认现金分红') : context.tr('确认红利再投'),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _holdingForm() {
    final holdings = _holdings;
    if (holdings.isEmpty) return Text(context.tr('当前没有可记录分红的持仓'));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        DropdownMenu<String>(
          key: const Key('dividend_holding'),
          expandedInsets: EdgeInsets.zero,
          label: Text(context.tr('持仓')),
          initialSelection: _selectedHolding == null
              ? null
              : _holdingSelectionValue(_selectedHolding!),
          dropdownMenuEntries: [
            for (final holding in holdings)
              DropdownMenuEntry(
                value: _holdingSelectionValue(holding),
                label: context.tf('{name}（{units} · {currency}）', {
                  'name':
                      widget
                          .controller
                          .securityByCommodity[holding.commodity]
                          ?.name ??
                      holding.commodity,
                  'units': holding.units.toPlainString(),
                  'currency': holding.costCurrency,
                }),
              ),
          ],
          onSelected: (value) {
            if (value == null) return;
            setState(() {
              _selectHoldingValue(value);
              final holding = _selectedHolding;
              _price.text =
                  (holding?.price ??
                          _report.prices.latest(holding?.commodity ?? ''))
                      ?.amount
                      .number
                      .toPlainString() ??
                  '';
              _cashAccount = _defaultCashAccount();
              _error = null;
            });
          },
        ),
        const SizedBox(height: AppSpacing.md),
        SegmentedButton<DividendEditorAction>(
          key: const Key('dividend_action'),
          segments: [
            ButtonSegment(
              value: DividendEditorAction.cash,
              label: Text(context.tr('现金分红')),
              icon: Icon(Icons.payments_outlined),
            ),
            ButtonSegment(
              value: DividendEditorAction.reinvest,
              label: Text(context.tr('红利再投')),
              icon: Icon(Icons.autorenew),
            ),
          ],
          selected: {_action},
          onSelectionChanged: (selection) => setState(() {
            _action = selection.single;
            _error = null;
          }),
        ),
      ],
    );
  }

  Widget _transactionForm() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          key: const Key('dividend_date'),
          controller: _date,
          decoration: InputDecoration(
            labelText: context.tr('日期 YYYY-MM-DD'),
            suffixIcon: IconButton(
              key: const Key('dividend_date_pick'),
              icon: const Icon(Icons.calendar_today_outlined),
              tooltip: context.tr('选择日期'),
              onPressed: _pickDate,
            ),
          ),
          onChanged: (_) => setState(() {}),
        ),
        if (_isCash) ...[
          const SizedBox(height: AppSpacing.md),
          AccountPickerField(
            key: const Key('dividend_cash_account'),
            accounts: widget.controller.investmentCashAccounts,
            value: _cashAccount,
            label: context.tr('收款账户'),
            dialogTitle: context.tr('选择收款账户'),
            onSelected: (value) => setState(() => _cashAccount = value),
          ),
          const SizedBox(height: AppSpacing.md),
          TextField(
            key: const Key('dividend_amount'),
            controller: _amount,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(
              labelText: context.tf('分红金额（{currency}）', {
                'currency': _currency,
              }),
            ),
            onChanged: (_) => setState(() {}),
          ),
        ] else ...[
          const SizedBox(height: AppSpacing.md),
          Row(
            children: [
              Expanded(
                child: TextField(
                  key: const Key('dividend_units'),
                  controller: _units,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: InputDecoration(labelText: context.tr('再投份额')),
                  onChanged: (_) => setState(() {}),
                ),
              ),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: TextField(
                  key: const Key('dividend_price'),
                  controller: _price,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: InputDecoration(
                    labelText: context.tf('再投价格/净值（{currency}）', {
                      'currency': _currency,
                    }),
                  ),
                  onChanged: (_) => setState(() {}),
                ),
              ),
            ],
          ),
        ],
        const SizedBox(height: AppSpacing.md),
        TextField(
          key: const Key('dividend_payee'),
          controller: _payee,
          decoration: InputDecoration(labelText: context.tr('对方（可空）')),
          onChanged: (_) => setState(() {}),
        ),
        const SizedBox(height: AppSpacing.md),
        TextField(
          key: const Key('dividend_narration'),
          controller: _narration,
          decoration: InputDecoration(
            labelText: context.tf('摘要（默认“{action} 证券名”）', {
              'action': context.tr(_isCash ? '现金分红' : '红利再投'),
            }),
          ),
          onChanged: (_) => setState(() {}),
        ),
      ],
    );
  }

  Widget _previewCard() {
    final colors = AppTheme.colorsOf(context);
    final cash = _isCash ? _cashPreview() : null;
    final reinvest = _isCash ? null : _reinvestPreview();
    return SectionCard(
      title: Text(
        context.tr('入账预览'),
        style: Theme.of(context).textTheme.titleMedium,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (cash != null) ...[
            Text(
              context.tf('预计到账 {amount} {currency}', {
                'amount': formatCurrencyValue(cash.amount),
                'currency': cash.currency,
              }),
            ),
            const SizedBox(height: AppSpacing.xs),
            Text(
              context.tr('确认分红收入，不增加持仓'),
              style: Theme.of(context).textTheme.bodySmall
                  ?.copyWith(color: colors.muted),
            ),
          ] else if (reinvest != null) ...[
            Text(
              context.tf('新增 {units} {commodity} · 再投 {amount} {currency}', {
                'units': reinvest.units.toPlainString(),
                'commodity': _selectedCommodity,
                'amount': formatCurrencyValue(reinvest.amount),
                'currency': reinvest.currency,
              }),
            ),
            const SizedBox(height: AppSpacing.xs),
            Text(
              context.tr('确认分红收入并形成新成本批次，不经过现金账户'),
              style: Theme.of(context).textTheme.bodySmall
                  ?.copyWith(color: colors.muted),
            ),
          ] else
            Text(
              _isCash
                  ? context.tr('填写完整后显示到账金额')
                  : context.tr('填写完整后显示新增份额与再投金额'),
              style: Theme.of(context).textTheme.bodySmall
                  ?.copyWith(color: colors.muted),
            ),
        ],
      ),
    );
  }
}
