import 'package:material_ui/material_ui.dart';
import 'package:master_bean_core/master_bean_core.dart';

import '../investment_accounts.dart';
import '../l10n/app_localizations.dart';
import '../ledger_controller.dart';
import 'theme.dart';
import 'widgets/account_picker_field.dart';
import 'widgets/amount_text.dart';
import 'widgets/section_card.dart';

const _newOption = '__new__';
const _feeAccount = 'Expenses:Investments:Fees';
const _gainAccount = 'Income:Investments:Gains';

/// 两字段并排所需的最小可用宽度（未计入字号缩放）。
///
/// 名称/代码按 2:1 分配时，代码框宽度约为总宽的 1/3；
/// 「代码，如 HTZQ」这类浮动标签需要约 148dp，故 (148 × 3 + 12) 向上取整，
/// 低于该宽度就改为纵向堆叠，避免提示文案被截成「代码，如……」。
const double _fieldPairMinWidth = 480;

enum InvestmentEditorAction { buy, sell }

class NewBrokerDraft {
  final String code;
  final String name;
  final String cashCurrency;

  const NewBrokerDraft(this.code, this.name, this.cashCurrency);
}

class NewSecurityDraft {
  final String brokerAccount;
  final String commodity;
  final String name;
  final String code;
  final String market;
  final String type;
  final String quoteCurrency;

  const NewSecurityDraft({
    required this.brokerAccount,
    required this.commodity,
    required this.name,
    required this.code,
    required this.market,
    required this.type,
    required this.quoteCurrency,
  });
}

class InvestmentEditorResult {
  final Transaction transaction;
  final NewBrokerDraft? newBroker;
  final NewSecurityDraft? newSecurity;

  const InvestmentEditorResult({
    required this.transaction,
    this.newBroker,
    this.newSecurity,
  });
}

Future<InvestmentEditorResult?> showInvestmentEditor(
  BuildContext context, {
  required LedgerController controller,
  required InvestmentEditorAction action,
  Holding? initialHolding,
}) {
  return Navigator.of(context).push<InvestmentEditorResult>(
    MaterialPageRoute(
      fullscreenDialog: true,
      builder: (_) => InvestmentEditorPage(
        controller: controller,
        action: action,
        initialHolding: initialHolding,
      ),
    ),
  );
}

class InvestmentEditorPage extends StatefulWidget {
  final LedgerController controller;
  final InvestmentEditorAction action;
  final Holding? initialHolding;

  const InvestmentEditorPage({
    super.key,
    required this.controller,
    required this.action,
    this.initialHolding,
  });

  @override
  State<InvestmentEditorPage> createState() => _InvestmentEditorPageState();
}

class _InvestmentEditorPageState extends State<InvestmentEditorPage> {
  final _date = TextEditingController();
  final _payee = TextEditingController();
  final _narration = TextEditingController();
  final _units = TextEditingController();
  final _amount = TextEditingController();
  final _price = TextEditingController();
  final _fee = TextEditingController();
  final _brokerCode = TextEditingController();
  final _brokerName = TextEditingController();
  final _securityCode = TextEditingController();
  final _securityName = TextEditingController();
  final _quoteCurrency = TextEditingController(text: 'CNY');

  String? _brokerAccount;
  String? _securityAccount;
  String? _holdingCostCurrency;
  String? _cashAccount;
  String _market = 'A';
  String _type = 'stock';
  var _byAmount = false;
  String? _error;

  bool get _isBuy => widget.action == InvestmentEditorAction.buy;
  bool get _isSell => widget.action == InvestmentEditorAction.sell;
  InvestmentReport get _report => widget.controller.investmentReport;

  @override
  void initState() {
    super.initState();
    _date.text = LedgerController.today();
    final initial = widget.initialHolding;
    if (initial != null) {
      _brokerAccount = initial.brokerAccount.isEmpty
          ? null
          : initial.brokerAccount;
      _securityAccount = initial.account;
      _holdingCostCurrency = initial.costCurrency;
      _price.text = initial.price?.amount.number.toPlainString() ?? '';
    } else if (_isSell && _report.holdings.isNotEmpty) {
      final holding = _report.holdings.first;
      _brokerAccount = holding.brokerAccount;
      _securityAccount = holding.account;
      _holdingCostCurrency = holding.costCurrency;
      _price.text = holding.price?.amount.number.toPlainString() ?? '';
    } else if (_isBuy && widget.controller.brokerAccounts.isNotEmpty) {
      _brokerAccount = widget.controller.brokerAccounts.first.account;
      final securities = _securityAccounts(_brokerAccount!);
      if (securities.isNotEmpty) _securityAccount = securities.first.account;
    }
    _securityAccount ??= _isBuy ? _newOption : null;
    _brokerAccount ??= _isBuy ? _newOption : null;
    if (_isSell) {
      final positive = _report.holdings
          .where(
            (h) =>
                h.units.compareTo(Decimal.fromInt(0)) > 0 &&
                !widget.controller.isBrokerClosedByAccount(h.brokerAccount),
          )
          .toList();
      if (!positive.any((h) => h.account == _securityAccount)) {
        final holding = positive.firstOrNull;
        _securityAccount = holding?.account;
        _holdingCostCurrency = holding?.costCurrency;
        if (holding != null) {
          _brokerAccount = holding.brokerAccount;
          _price.text = holding.price?.amount.number.toPlainString() ?? '';
        }
      }
    }
    final initialType = _selectedSecurityInfo?.type;
    if (initialType != null) {
      _type = initialType;
      _byAmount = _isBuy && initialType == 'fund';
    }
    if (_price.text.isEmpty) {
      final latest = _report.prices.latest(_selectedCommodity);
      if (latest != null) _price.text = latest.amount.number.toPlainString();
    }
    _cashAccount = _defaultCashAccount();
  }

  @override
  void dispose() {
    for (final controller in [
      _date,
      _payee,
      _narration,
      _units,
      _amount,
      _price,
      _fee,
      _brokerCode,
      _brokerName,
      _securityCode,
      _securityName,
      _quoteCurrency,
    ]) {
      controller.dispose();
    }
    super.dispose();
  }

  List<OpenEntry> _securityAccounts(String brokerAccount) {
    final securities = securityCommodities(widget.controller.doc);
    return [
      for (final account in widget.controller.activeAccounts)
        if (account.account.startsWith('$brokerAccount:') &&
            account.currencies.any(securities.contains))
          account,
    ];
  }

  String _commodityOf(String account) {
    final open = widget.controller.accounts
        .where((a) => a.account == account)
        .firstOrNull;
    if (open != null && open.currencies.isNotEmpty) {
      return open.currencies.first;
    }
    return account.split(':').last;
  }

  Holding? get _selectedHolding {
    final account = _securityAccount;
    if (account == null) return null;
    final costCurrency = _holdingCostCurrency;
    return _report.holdings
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

  String get _selectedCommodity {
    if (_isSell) return _selectedHolding?.commodity ?? '';
    if (_securityAccount != _newOption) {
      return _commodityOf(_securityAccount!);
    }
    return _commodityCode();
  }

  CommodityEntry? get _selectedSecurityInfo =>
      widget.controller.securityByCommodity[_selectedCommodity];

  bool get _isFundSecurity {
    if (_securityAccount == _newOption && _isBuy) {
      return _type == 'fund' || _market == 'FUND';
    }
    return _selectedSecurityInfo?.type == 'fund';
  }

  String get _currency {
    if (_securityAccount == _newOption && _isBuy) {
      return _quoteCurrency.text.trim().toUpperCase();
    }
    return _selectedHolding?.costCurrency ??
        _selectedSecurityInfo?.quoteCurrency ??
        'CNY';
  }

  String get _selectedSecurityName {
    if (_securityAccount == _newOption && _isBuy) {
      final name = _securityName.text.trim();
      return name.isEmpty ? _securityCode.text.trim() : name;
    }
    return _selectedSecurityInfo?.name ??
        widget.controller.accounts
            .where((a) => a.account == _securityAccount)
            .firstOrNull
            ?.name ??
        _selectedCommodity;
  }

  String _commodityCode() =>
      securityCommodityCode(market: _market, code: _securityCode.text);

  String? get _effectiveBrokerAccount {
    if (_brokerAccount != _newOption) return _brokerAccount;
    final code = normalizedBrokerCode(_brokerCode.text);
    return code.isEmpty ? null : brokerAccountForCode(code);
  }

  String? get _effectiveSecurityAccount {
    if (!_isBuy) return _securityAccount;
    final broker = _effectiveBrokerAccount;
    if (broker == null) return null;
    if (_securityAccount != _newOption) return _securityAccount;
    final commodity = _commodityCode();
    return commodity.isEmpty ? null : '$broker:$commodity';
  }

  List<OpenEntry> get _cashAccounts {
    final accounts = widget.controller.investmentCashAccounts.toList();
    if (_brokerAccount == _newOption) {
      final broker = _effectiveBrokerAccount;
      if (broker != null) {
        accounts.insert(
          0,
          OpenEntry(
            const [],
            date: _date.text,
            account: '$broker:Cash',
            currencies: [_currency],
            name: '${_brokerName.text.trim()}现金',
          ),
        );
      }
    }
    return accounts;
  }

  /// 平台现金（含尚未落账的新平台虚拟现金）只用于证券买卖结算；
  /// 场外基金通常从银行卡、余额宝等外部资金账户扣款。
  bool _isPlatformCash(String account) {
    final broker = _effectiveBrokerAccount;
    if (broker != null &&
        (account == broker || account.startsWith('$broker:'))) {
      return true;
    }
    return widget.controller.allBrokerAccounts.any(
      (b) => account == b.account || account.startsWith('${b.account}:'),
    );
  }

  String? _defaultCashAccount() {
    final accounts = _cashAccounts;
    String? platformCash;
    if (_effectiveBrokerAccount != null) {
      for (final account in accounts) {
        if (account.account == '${_effectiveBrokerAccount!}:Cash') {
          platformCash = account.account;
          break;
        }
      }
      if (platformCash == null) {
        for (final account in accounts) {
          if (_isPlatformCash(account.account)) {
            platformCash = account.account;
            break;
          }
        }
      }
    }

    if (_isFundSecurity) {
      // 优先标准银行卡账户；没有时选第一个非平台资金账户，避免把
      // 场外基金申购默认记成从证券资金账户扣款。用户仍可手动改选。
      for (final account in accounts) {
        if (!_isPlatformCash(account.account) &&
            account.account.startsWith('Assets:Bank')) {
          return account.account;
        }
      }
      for (final account in accounts) {
        if (!_isPlatformCash(account.account)) return account.account;
      }
    }

    if (platformCash != null) return platformCash;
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

  Decimal? get _plannedUnits {
    final price = _decimal(_price);
    if (_isBuy && _byAmount) {
      final amount = _decimal(_amount);
      if (amount == null || price == null) return null;
      try {
        return unitsForAmount(
          amount: amount,
          price: price,
          fee: _decimal(_fee),
        );
      } on ArgumentError {
        return null;
      }
    }
    return _decimal(_units);
  }

  BuyPlan? _buyPreview() {
    final account = _effectiveSecurityAccount;
    final cash = _cashAccount;
    final units = _plannedUnits;
    final price = _decimal(_price);
    final commodity = _selectedCommodity;
    if (account == null ||
        cash == null ||
        units == null ||
        price == null ||
        commodity.isEmpty) {
      return null;
    }
    try {
      return planBuy(
        date: _date.text.trim(),
        securityAccount: account,
        cashAccount: cash,
        feeAccount: _feeAccount,
        commodity: commodity,
        units: units,
        price: price,
        currency: _currency,
        fee: _decimal(_fee),
        payee: _payee.text.trim().isEmpty ? null : _payee.text.trim(),
        narration: _narration.text.trim().isEmpty
            ? '买入 $_selectedSecurityName'
            : _narration.text.trim(),
      );
    } on Object {
      return null;
    }
  }

  SellPlan? _sellPreview() {
    final account = _securityAccount;
    final cash = _cashAccount;
    final units = _decimal(_units);
    final price = _decimal(_price);
    final commodity = _selectedCommodity;
    if (account == null ||
        cash == null ||
        units == null ||
        price == null ||
        commodity.isEmpty) {
      return null;
    }
    try {
      return planSell(
        widget.controller.doc,
        date: _date.text.trim(),
        securityAccount: account,
        commodity: commodity,
        cashAccount: cash,
        feeAccount: _feeAccount,
        gainAccount: _gainAccount,
        units: units,
        price: price,
        currency: _currency,
        fee: _decimal(_fee),
        payee: _payee.text.trim().isEmpty ? null : _payee.text.trim(),
        narration: _narration.text.trim().isEmpty
            ? '卖出 $_selectedSecurityName'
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
      if (_isBuy) {
        if (_effectiveBrokerAccount == null) {
          throw FormatException(context.tr('请选择或新建投资平台'));
        }
        if (_brokerAccount == _newOption && _brokerName.text.trim().isEmpty) {
          throw FormatException(context.tr('请填写平台名称'));
        }
        if (_securityAccount == _newOption &&
            (_securityName.text.trim().isEmpty ||
                _securityCode.text.trim().isEmpty)) {
          throw FormatException(context.tr('请填写证券名称和代码'));
        }
        if (_cashAccount == null) throw FormatException(context.tr('请选择付款账户'));
        final plan = _buyPreview();
        if (plan == null) {
          throw FormatException(context.tr('请完整填写买入份额/金额和价格'));
        }
        Navigator.pop(
          context,
          InvestmentEditorResult(
            transaction: plan.transaction,
            newBroker: _brokerAccount == _newOption
                ? NewBrokerDraft(
                    _brokerCode.text.trim().toUpperCase(),
                    _brokerName.text.trim(),
                    _currency,
                  )
                : null,
            newSecurity: _securityAccount == _newOption
                ? NewSecurityDraft(
                    brokerAccount: _effectiveBrokerAccount!,
                    commodity: _commodityCode(),
                    name: _securityName.text.trim(),
                    code: _securityCode.text.trim().toUpperCase(),
                    market: _market,
                    type: _type,
                    quoteCurrency: _currency,
                  )
                : null,
          ),
        );
      } else {
        if (_cashAccount == null) throw FormatException(context.tr('请选择收款账户'));
        final plan = _sellPreview();
        if (plan == null) {
          final units = _decimal(_units);
          final available = _selectedHolding?.units;
          if (units != null &&
              available != null &&
              units.compareTo(available) > 0) {
            throw FormatException(
              context.tf('可卖份额不足，当前 {available}', {
                'available': available.toPlainString(),
              }),
            );
          }
          throw FormatException(context.tr('请完整填写卖出份额和价格'));
        }
        Navigator.pop(
          context,
          InvestmentEditorResult(transaction: plan.transaction),
        );
      }
    } on Object catch (e) {
      final message = e is FormatException
          ? e.message
          : e is StateError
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
    final title = _isBuy ? context.tr('买入证券') : context.tr('卖出证券');
    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          key: const Key('investment_editor_close'),
          icon: const Icon(Icons.close),
          onPressed: () => Navigator.pop(context),
        ),
        title: Text(title),
      ),
      body: SafeArea(
        top: false,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: ListView(
              key: const Key('investment_editor_body'),
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.lg,
                AppSpacing.lg,
                AppSpacing.lg,
                120,
              ),
              children: [
                SectionCard(
                  title: Text(
                    _isSell ? context.tr('选择持仓') : context.tr('投资标的'),
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  child: _isSell ? _sellTargetForm() : _buyTargetForm(),
                ),
                const SizedBox(height: AppSpacing.md),
                SectionCard(
                  title: Text(
                    context.tr('交易信息'),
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
                    key: const Key('investment_editor_error'),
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
                  key: const Key('investment_editor_actions'),
                  children: [
                    Expanded(
                      child: TextButton(
                        key: const Key('investment_editor_cancel'),
                        onPressed: () => Navigator.pop(context),
                        child: Text(context.tr('取消')),
                      ),
                    ),
                    const SizedBox(width: AppSpacing.md),
                    Expanded(
                      flex: 2,
                      child: FilledButton(
                        key: const Key('investment_editor_submit'),
                        onPressed: _submit,
                        child: Text(
                          _isBuy ? context.tr('确认买入') : context.tr('确认卖出'),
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

  Widget _buyTargetForm() {
    final brokers = widget.controller.brokerAccounts;
    final securities = _brokerAccount == null || _brokerAccount == _newOption
        ? const <OpenEntry>[]
        : _securityAccounts(_brokerAccount!);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AccountPickerField(
          key: const Key('investment_broker'),
          accounts: brokers,
          value: _brokerAccount,
          label: context.tr('投资平台'),
          dialogTitle: context.tr('选择投资平台'),
          additionalOptions: [
            AccountPickerOption(
              value: _newOption,
              label: context.tr('+ 新增投资平台'),
              icon: Icons.add_circle_outline,
            ),
          ],
          onSelected: (value) {
            if (value == null) return;
            setState(() {
              _brokerAccount = value;
              final accounts = value == _newOption
                  ? const <OpenEntry>[]
                  : _securityAccounts(value);
              _securityAccount = accounts.isEmpty
                  ? _newOption
                  : accounts.first.account;
              _holdingCostCurrency = null;
              _cashAccount = _defaultCashAccount();
              _error = null;
            });
          },
        ),
        if (_brokerAccount == _newOption) ...[
          const SizedBox(height: AppSpacing.md),
          _fieldPair(
            firstFlex: 2,
            first: TextField(
              key: const Key('investment_new_broker_name'),
              controller: _brokerName,
              decoration: InputDecoration(
                labelText: context.tr('平台名称，如 华泰证券 / 支付宝'),
              ),
              onChanged: (_) => setState(() {}),
            ),
            second: TextField(
              key: const Key('investment_new_broker_code'),
              controller: _brokerCode,
              decoration: InputDecoration(labelText: context.tr('代码，如 HTZQ')),
              textCapitalization: TextCapitalization.characters,
              onChanged: (_) => setState(() {
                _cashAccount = _defaultCashAccount();
              }),
            ),
          ),
        ],
        const SizedBox(height: AppSpacing.md),
        AccountPickerField(
          key: const Key('investment_security'),
          accounts: securities,
          value: _securityAccount,
          label: context.tr('证券'),
          dialogTitle: context.tr('选择证券'),
          additionalOptions: [
            AccountPickerOption(
              value: _newOption,
              label: context.tr('+ 新增证券'),
              icon: Icons.add_circle_outline,
            ),
          ],
          onSelected: (value) {
            if (value == null) return;
            setState(() {
              _securityAccount = value;
              _holdingCostCurrency = null;
              final holding = _selectedHolding;
              final type = _selectedSecurityInfo?.type;
              if (type != null) {
                _type = type;
                _byAmount = type == 'fund';
              }
              final latest =
                  holding?.price ?? _report.prices.latest(_selectedCommodity);
              if (latest != null) {
                _price.text = latest.amount.number.toPlainString();
              }
              _cashAccount = _defaultCashAccount();
              _error = null;
            });
          },
        ),
        if (_securityAccount == _newOption) ...[
          const SizedBox(height: AppSpacing.md),
          Row(
            children: [
              Expanded(
                child: DropdownMenu<String>(
                  key: const Key('investment_market'),
                  expandedInsets: EdgeInsets.zero,
                  label: Text(context.tr('市场')),
                  initialSelection: _market,
                  dropdownMenuEntries: [
                    DropdownMenuEntry(value: 'A', label: context.tr('A股')),
                    DropdownMenuEntry(value: 'HK', label: context.tr('港股')),
                    DropdownMenuEntry(value: 'US', label: context.tr('美股')),
                    DropdownMenuEntry(value: 'FUND', label: context.tr('场外基金')),
                  ],
                  onSelected: (value) {
                    if (value == null) return;
                    setState(() {
                      _market = value;
                      _type = value == 'FUND' ? 'fund' : 'stock';
                      _byAmount = value == 'FUND';
                      _quoteCurrency.text = switch (value) {
                        'HK' => 'HKD',
                        'US' => 'USD',
                        _ => 'CNY',
                      };
                      _cashAccount = _defaultCashAccount();
                    });
                  },
                ),
              ),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: DropdownMenu<String>(
                  key: const Key('investment_type'),
                  expandedInsets: EdgeInsets.zero,
                  label: Text(context.tr('类型')),
                  initialSelection: _type,
                  dropdownMenuEntries: [
                    DropdownMenuEntry(value: 'stock', label: context.tr('股票')),
                    DropdownMenuEntry(value: 'fund', label: context.tr('基金')),
                    DropdownMenuEntry(value: 'etf', label: 'ETF'),
                  ],
                  onSelected: (value) => setState(() {
                    _type = value ?? 'stock';
                    _byAmount = _type == 'fund';
                    _cashAccount = _defaultCashAccount();
                  }),
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.md),
          TextField(
            key: const Key('investment_new_security_name'),
            controller: _securityName,
            decoration: InputDecoration(labelText: context.tr('证券名称，如 贵州茅台')),
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: AppSpacing.md),
          _fieldPair(
            firstFlex: 2,
            first: TextField(
              key: const Key('investment_new_security_code'),
              controller: _securityCode,
              decoration: InputDecoration(labelText: context.tr('代码，如 600519')),
              onChanged: (_) => setState(() {}),
            ),
            second: TextField(
              key: const Key('investment_quote_currency'),
              controller: _quoteCurrency,
              decoration: InputDecoration(labelText: context.tr('计价货币')),
              textCapitalization: TextCapitalization.characters,
              onChanged: (_) => setState(() {}),
            ),
          ),
          if (_commodityCode().isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: AppSpacing.sm),
              child: Text(
                context.tf('账本代码：{code}', {'code': _commodityCode()}),
                style: Theme.of(context).textTheme.bodySmall
                    ?.copyWith(color: AppTheme.colorsOf(context).muted),
              ),
            ),
        ],
      ],
    );
  }

  /// 两字段横向并排；宽度不足（如竖屏手机）时改为纵向堆叠，
  /// 保证「代码，如 HTZQ」这类浮动标签能完整显示。
  Widget _fieldPair({
    required Widget first,
    required Widget second,
    int firstFlex = 1,
    int secondFlex = 1,
  }) {
    return LayoutBuilder(
      builder: (context, constraints) {
        // 大字号系统设置下标签更宽，阈值随字号缩放同步放大。
        final scale = MediaQuery.textScalerOf(context).scale(1);
        if (constraints.maxWidth < _fieldPairMinWidth * scale) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              first,
              const SizedBox(height: AppSpacing.md),
              second,
            ],
          );
        }
        return Row(
          children: [
            Expanded(flex: firstFlex, child: first),
            const SizedBox(width: AppSpacing.md),
            Expanded(flex: secondFlex, child: second),
          ],
        );
      },
    );
  }

  Widget _sellTargetForm() {
    final holdings = _report.holdings
        .where(
          (h) =>
              h.units.compareTo(Decimal.fromInt(0)) > 0 &&
              !widget.controller.isBrokerClosedByAccount(h.brokerAccount),
        )
        .toList();
    if (holdings.isEmpty) {
      return Text(context.tr('当前没有可卖出的持仓'));
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        DropdownMenu<String>(
          key: const Key('investment_holding'),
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
              if (holding != null && holding.brokerAccount.isNotEmpty) {
                _brokerAccount = holding.brokerAccount;
              }
              _price.text =
                  (holding?.price ?? _report.prices.latest(_selectedCommodity))
                      ?.amount
                      .number
                      .toPlainString() ??
                  '';
              _cashAccount = _defaultCashAccount();
              _error = null;
            });
          },
        ),
        if (_selectedHolding != null)
          Padding(
            padding: const EdgeInsets.only(top: AppSpacing.sm),
            child: Text(
              context.tf('可卖 {units} {commodity}', {
                'units': _selectedHolding!.units.toPlainString(),
                'commodity': _selectedCommodity,
              }),
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
      ],
    );
  }

  Widget _transactionForm() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          key: const Key('investment_date'),
          controller: _date,
          decoration: InputDecoration(
            labelText: context.tr('日期 YYYY-MM-DD'),
            suffixIcon: IconButton(
              key: const Key('investment_date_pick'),
              icon: const Icon(Icons.calendar_today_outlined),
              onPressed: _pickDate,
            ),
          ),
          onChanged: (_) => setState(() {}),
        ),
        const SizedBox(height: AppSpacing.md),
        AccountPickerField(
          key: const Key('investment_cash_account'),
          accounts: _cashAccounts,
          value: _cashAccount,
          label: _isBuy ? context.tr('付款账户') : context.tr('收款账户'),
          hintText: _isBuy ? context.tr('选择付款账户') : context.tr('选择收款账户'),
          enabled: _cashAccounts.isNotEmpty,
          dialogTitle: _isBuy ? context.tr('选择付款账户') : context.tr('选择收款账户'),
          onSelected: (value) => setState(() => _cashAccount = value),
        ),
        if (_isFundSecurity)
          Padding(
            padding: const EdgeInsets.only(top: AppSpacing.sm),
            child: Text(
              _isBuy
                  ? context.tr('基金持仓平台与付款账户相互独立，可选择银行卡、余额宝或平台现金。')
                  : context.tr('赎回款可到账银行卡、余额宝或平台现金，请按实际到账账户选择。'),
              style: Theme.of(context).textTheme.bodySmall
                  ?.copyWith(color: AppTheme.colorsOf(context).muted),
            ),
          ),
        if (_isBuy) ...[
          const SizedBox(height: AppSpacing.md),
          SegmentedButton<bool>(
            key: const Key('investment_buy_mode'),
            segments: [
              ButtonSegment(value: false, label: Text(context.tr('按份额'))),
              ButtonSegment(value: true, label: Text(context.tr('按金额'))),
            ],
            selected: {_byAmount},
            onSelectionChanged: (selection) =>
                setState(() => _byAmount = selection.single),
          ),
        ],
        const SizedBox(height: AppSpacing.md),
        Row(
          children: [
            Expanded(
              child: TextField(
                key: Key(
                  _byAmount && _isBuy
                      ? 'investment_amount'
                      : 'investment_units',
                ),
                controller: _byAmount && _isBuy ? _amount : _units,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: InputDecoration(
                  labelText: _byAmount && _isBuy
                      ? context.tr('买入金额')
                      : context.tr('份额'),
                ),
                onChanged: (_) => setState(() {}),
              ),
            ),
            const SizedBox(width: AppSpacing.md),
            Expanded(
              child: TextField(
                key: const Key('investment_price'),
                controller: _price,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: InputDecoration(
                  labelText: context.tf('{label}（{currency}）', {
                    'label': context.tr(_isFundSecurity ? '净值' : '成交价'),
                    'currency': _currency,
                  }),
                ),
                onChanged: (_) => setState(() {}),
              ),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.md),
        Row(
          children: [
            Expanded(
              child: TextField(
                key: const Key('investment_fee'),
                controller: _fee,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: InputDecoration(
                  labelText: context.tf('手续费（{currency}，可空）', {
                    'currency': _currency,
                  }),
                ),
                onChanged: (_) => setState(() {}),
              ),
            ),
            const SizedBox(width: AppSpacing.md),
            Expanded(
              child: TextField(
                key: const Key('investment_payee'),
                controller: _payee,
                decoration: InputDecoration(labelText: context.tr('对方（可空）')),
                onChanged: (_) => setState(() {}),
              ),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.md),
        TextField(
          key: const Key('investment_narration'),
          controller: _narration,
          decoration: InputDecoration(
            labelText: context.tf('摘要（默认“{action} 证券名”）', {
              'action': context.tr(_isBuy ? '买入' : '卖出'),
            }),
          ),
          onChanged: (_) => setState(() {}),
        ),
      ],
    );
  }

  Widget _previewCard() {
    final colors = AppTheme.colorsOf(context);
    final buy = _isBuy ? _buyPreview() : null;
    final sell = _isSell ? _sellPreview() : null;
    return SectionCard(
      title: Text(
        context.tr('入账预览'),
        style: Theme.of(context).textTheme.titleMedium,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (buy != null) ...[
            Text(
              context.tf('支出 {amount} {currency}', {
                'amount': formatCurrencyValue(buy.cashAmount),
                'currency': buy.currency,
              }),
            ),
            const SizedBox(height: AppSpacing.xs),
            Text(
              context.tf('获得 {units} {commodity} · 成本价 {price} {currency}', {
                'units': _plannedUnits!.toPlainString(),
                'commodity': _selectedCommodity,
                'price': formatCurrencyValue(_decimal(_price)!),
                'currency': buy.currency,
              }),
              style: Theme.of(context).textTheme.bodySmall
                  ?.copyWith(color: colors.muted),
            ),
          ] else if (sell != null) ...[
            Text(
              context.tf('预计到账 {amount} {currency}', {
                'amount': formatCurrencyValue(sell.cashAmount),
                'currency': sell.currency,
              }),
            ),
            const SizedBox(height: AppSpacing.xs),
            Text(
              context.tf('成本 {cost} {currency} · 净盈亏 {pnl}', {
                'cost': formatCurrencyValue(sell.costBasis),
                'currency': sell.currency,
                'pnl':
                    '${sell.netGain.isNegative ? '' : '+'}'
                    '${formatCurrencyValue(sell.netGain)} ${sell.currency}',
              }),
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: sell.netGain.isNegative ? colors.expense : colors.income,
              ),
            ),
            const SizedBox(height: AppSpacing.sm),
            Text(
              context.tr('成本结转（先进先出）'),
              style: Theme.of(context).textTheme.labelMedium,
            ),
            for (final lot in sell.lots)
              Text(
                context.tf('{date}  {units} {unit} @ {price} {currency}', {
                  'date': lot.lot.acquiredDate,
                  'units': lot.units.toPlainString(),
                  'unit': context.tr('份'),
                  'price': lot.lot.costPerUnit.toPlainString(minScale: 2),
                  'currency': lot.lot.currency,
                }),
                style: Theme.of(context).textTheme.bodySmall
                    ?.copyWith(color: colors.muted),
              ),
          ] else
            Text(
              context.tr('填写完整后显示现金、成本与盈亏'),
              style: Theme.of(context).textTheme.bodySmall
                  ?.copyWith(color: colors.muted),
            ),
        ],
      ),
    );
  }
}
