import 'package:material_ui/material_ui.dart';
import 'package:master_bean_core/master_bean_core.dart';

import '../account_templates.dart';
import '../investment_accounts.dart';
import '../l10n/app_localizations.dart';
import '../ledger_controller.dart';
import 'theme.dart';
import 'widgets/section_card.dart';

/// 账户页“添加账户”入口可选的动作。
enum AddAccountAction { normal, platform, cash, security }

Future<AddAccountAction?> showAddAccountActionSheet(
  BuildContext context, {
  required bool hasBrokers,
}) {
  return showModalBottomSheet<AddAccountAction>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (context) => SafeArea(
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: EdgeInsets.fromLTRB(
                AppSpacing.lg,
                AppSpacing.xs,
                AppSpacing.lg,
                AppSpacing.sm,
              ),
              child: Text(
                context.tr('添加账户'),
                style: TextStyle(fontWeight: FontWeight.w600),
              ),
            ),
            ListTile(
              key: const Key('account_add_normal'),
              leading: const Icon(Icons.account_tree_outlined),
              title: Text(context.tr('普通账户')),
              subtitle: Text(context.tr('资产、负债、权益、收入、支出等账户')),
              onTap: () => Navigator.pop(context, AddAccountAction.normal),
            ),
            ListTile(
              key: const Key('add_investment_platform'),
              leading: const Icon(Icons.account_balance_outlined),
              title: Text(context.tr('投资平台')),
              subtitle: Text(context.tr('券商、基金销售平台等分组账户，可先建平台再设置期初持仓')),
              onTap: () => Navigator.pop(context, AddAccountAction.platform),
            ),
            ListTile(
              key: const Key('add_investment_cash'),
              enabled: hasBrokers,
              leading: const Icon(Icons.account_balance_wallet_outlined),
              title: Text(context.tr('平台现金账户')),
              subtitle: Text(
                hasBrokers
                    ? context.tr('在已有投资平台下新建现金账户，可指定币种')
                    : context.tr('请先新增投资平台'),
              ),
              onTap: hasBrokers
                  ? () => Navigator.pop(context, AddAccountAction.cash)
                  : null,
            ),
            ListTile(
              key: const Key('add_investment_security'),
              enabled: hasBrokers,
              leading: const Icon(Icons.candlestick_chart_outlined),
              title: Text(context.tr('证券账户')),
              subtitle: Text(
                hasBrokers
                    ? context.tr('先建立证券账户，稍后可买入或设置期初持仓')
                    : context.tr('请先新增投资平台'),
              ),
              onTap: hasBrokers
                  ? () => Navigator.pop(context, AddAccountAction.security)
                  : null,
            ),
          ],
        ),
      ),
    ),
  );
}

class NewInvestmentPlatformDraft {
  final String date;
  final String code;
  final String name;
  final String cashCurrency;

  const NewInvestmentPlatformDraft({
    required this.date,
    required this.code,
    required this.name,
    required this.cashCurrency,
  });
}

Future<NewInvestmentPlatformDraft?> showAddInvestmentPlatformDialog(
  BuildContext context,
) {
  return showDialog<NewInvestmentPlatformDraft>(
    context: context,
    builder: (_) => const _AddInvestmentPlatformDialog(),
  );
}

class _AddInvestmentPlatformDialog extends StatefulWidget {
  const _AddInvestmentPlatformDialog();

  @override
  State<_AddInvestmentPlatformDialog> createState() =>
      _AddInvestmentPlatformDialogState();
}

class _AddInvestmentPlatformDialogState
    extends State<_AddInvestmentPlatformDialog> {
  final _formKey = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _code = TextEditingController();
  final _date = TextEditingController(text: LedgerController.today());
  final _currency = TextEditingController(text: 'CNY');

  @override
  void dispose() {
    _name.dispose();
    _code.dispose();
    _date.dispose();
    _currency.dispose();
    super.dispose();
  }

  void _submit() {
    if (!_formKey.currentState!.validate()) return;
    Navigator.pop(
      context,
      NewInvestmentPlatformDraft(
        date: _date.text.trim(),
        code: normalizedBrokerCode(_code.text),
        name: _name.text.trim(),
        cashCurrency: _currency.text.trim().toUpperCase(),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Dialog(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 520),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(AppSpacing.xl),
          child: Form(
            key: _formKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(context.tr('新增投资平台'), style: theme.textTheme.titleLarge),
                const SizedBox(height: AppSpacing.xs),
                Text(
                  context.tr('平台代码用于账户路径 Assets:Investments:<代码>，名称用于展示。'),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: AppTheme.colorsOf(context).muted,
                  ),
                ),
                const SizedBox(height: AppSpacing.lg),
                TextFormField(
                  key: const Key('investment_platform_name'),
                  controller: _name,
                  decoration: InputDecoration(
                    labelText: context.tr('平台名称'),
                    hintText: context.tr('如 华泰证券 / 支付宝'),
                  ),
                  validator: (value) => value?.trim().isEmpty ?? true
                      ? context.tr('请填写平台名称')
                      : null,
                ),
                const SizedBox(height: AppSpacing.md),
                TextFormField(
                  key: const Key('investment_platform_code'),
                  controller: _code,
                  textCapitalization: TextCapitalization.characters,
                  decoration: InputDecoration(
                    labelText: context.tr('平台代码'),
                    hintText: context.tr('如 HTZQ / ALIPAY'),
                  ),
                  validator: (value) {
                    final code = normalizedBrokerCode(value ?? '');
                    if (code.isEmpty) return context.tr('请填写平台代码');
                    return RegExp(r'^[A-Z][A-Z0-9-]*$').hasMatch(code)
                        ? null
                        : context.tr('以字母开头，只能包含字母、数字和短横线');
                  },
                ),
                const SizedBox(height: AppSpacing.md),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: TextFormField(
                        key: const Key('investment_platform_date'),
                        controller: _date,
                        decoration: InputDecoration(
                          labelText: context.tr('开户日期 YYYY-MM-DD'),
                        ),
                        validator: (value) => _validateDate(context, value),
                      ),
                    ),
                    const SizedBox(width: AppSpacing.md),
                    SizedBox(
                      width: 120,
                      child: TextFormField(
                        key: const Key('investment_platform_currency'),
                        controller: _currency,
                        textCapitalization: TextCapitalization.characters,
                        decoration: InputDecoration(
                          labelText: context.tr('现金币种'),
                        ),
                        validator: (value) =>
                            Amount.isValidCurrency(
                              (value ?? '').trim().toUpperCase(),
                            )
                            ? null
                            : context.tr('如 CNY'),
                      ),
                    ),
                  ],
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
                      key: const Key('investment_platform_submit'),
                      onPressed: _submit,
                      child: Text(context.tr('创建平台')),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class NewBrokerCashDraft {
  final String date;
  final String brokerAccount;
  final String currency;
  final String? name;

  const NewBrokerCashDraft({
    required this.date,
    required this.brokerAccount,
    required this.currency,
    this.name,
  });
}

Future<NewBrokerCashDraft?> showAddBrokerCashDialog(
  BuildContext context, {
  required List<OpenEntry> brokers,
  OpenEntry? initialBroker,
}) {
  if (brokers.isEmpty) return Future.value(null);
  return showDialog<NewBrokerCashDraft>(
    context: context,
    builder: (_) =>
        _AddBrokerCashDialog(brokers: brokers, initialBroker: initialBroker),
  );
}

class _AddBrokerCashDialog extends StatefulWidget {
  final List<OpenEntry> brokers;
  final OpenEntry? initialBroker;

  const _AddBrokerCashDialog({required this.brokers, this.initialBroker});

  @override
  State<_AddBrokerCashDialog> createState() => _AddBrokerCashDialogState();
}

class _AddBrokerCashDialogState extends State<_AddBrokerCashDialog> {
  final _formKey = GlobalKey<FormState>();
  final _date = TextEditingController(text: LedgerController.today());
  final _currency = TextEditingController(text: 'CNY');
  final _name = TextEditingController();
  late String _brokerAccount;

  @override
  void initState() {
    super.initState();
    final initial = widget.initialBroker?.account;
    _brokerAccount =
        initial != null && widget.brokers.any((b) => b.account == initial)
        ? initial
        : widget.brokers.first.account;
  }

  @override
  void dispose() {
    _date.dispose();
    _currency.dispose();
    _name.dispose();
    super.dispose();
  }

  String get _previewAccount {
    final broker = widget.brokers
        .where((b) => b.account == _brokerAccount)
        .firstOrNull;
    final account = broker?.account ?? _brokerAccount;
    // 预览只用于提示常见路径；最终去重由 controller 完成。
    return '$account:Cash';
  }

  void _submit() {
    if (!_formKey.currentState!.validate()) return;
    final name = _name.text.trim();
    Navigator.pop(
      context,
      NewBrokerCashDraft(
        date: _date.text.trim(),
        brokerAccount: _brokerAccount,
        currency: _currency.text.trim().toUpperCase(),
        name: name.isEmpty ? null : name,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = AppTheme.colorsOf(context);
    return Dialog(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 520),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(AppSpacing.xl),
          child: Form(
            key: _formKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(context.tr('新增平台现金账户'), style: theme.textTheme.titleLarge),
                const SizedBox(height: AppSpacing.lg),
                DropdownButtonFormField<String>(
                  key: const Key('broker_cash_platform'),
                  initialValue: _brokerAccount,
                  isExpanded: true,
                  decoration: InputDecoration(labelText: context.tr('投资平台')),
                  items: [
                    for (final broker in widget.brokers)
                      DropdownMenuItem(
                        value: broker.account,
                        child: Text(accountDisplay(broker)),
                      ),
                  ],
                  onChanged: (value) {
                    if (value == null) return;
                    setState(() => _brokerAccount = value);
                  },
                ),
                const SizedBox(height: AppSpacing.md),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: TextFormField(
                        key: const Key('broker_cash_date'),
                        controller: _date,
                        decoration: InputDecoration(
                          labelText: context.tr('开户日期 YYYY-MM-DD'),
                        ),
                        validator: (value) => _validateDate(context, value),
                      ),
                    ),
                    const SizedBox(width: AppSpacing.md),
                    SizedBox(
                      width: 120,
                      child: TextFormField(
                        key: const Key('broker_cash_currency'),
                        controller: _currency,
                        textCapitalization: TextCapitalization.characters,
                        decoration: InputDecoration(
                          labelText: context.tr('币种'),
                        ),
                        validator: (value) =>
                            Amount.isValidCurrency(
                              (value ?? '').trim().toUpperCase(),
                            )
                            ? null
                            : context.tr('如 CNY / USD'),
                        onChanged: (_) => setState(() {}),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.md),
                TextFormField(
                  key: const Key('broker_cash_name'),
                  controller: _name,
                  decoration: InputDecoration(
                    labelText: context.tr('备注名称（可空）'),
                    hintText: context.tr('如 华泰美元现金'),
                  ),
                ),
                const SizedBox(height: AppSpacing.sm),
                Text(
                  context.tf('账户路径：{account}（已有 Cash 时会按币种自动生成 Cash-USD 等）', {
                    'account': _previewAccount,
                  }),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colors.muted,
                  ),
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
                      key: const Key('broker_cash_submit'),
                      onPressed: _submit,
                      child: Text(context.tr('创建现金账户')),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class NewInvestmentSecurityDraft {
  final String date;
  final String brokerAccount;
  final String commodity;
  final String name;
  final String code;
  final String market;
  final String type;
  final String quoteCurrency;

  const NewInvestmentSecurityDraft({
    required this.date,
    required this.brokerAccount,
    required this.commodity,
    required this.name,
    required this.code,
    required this.market,
    required this.type,
    required this.quoteCurrency,
  });
}

Future<NewInvestmentSecurityDraft?> showAddInvestmentSecurityDialog(
  BuildContext context, {
  required List<OpenEntry> brokers,
  OpenEntry? initialBroker,
}) {
  if (brokers.isEmpty) return Future.value(null);
  return showDialog<NewInvestmentSecurityDraft>(
    context: context,
    builder: (_) => _AddInvestmentSecurityDialog(
      brokers: brokers,
      initialBroker: initialBroker,
    ),
  );
}

class _AddInvestmentSecurityDialog extends StatefulWidget {
  final List<OpenEntry> brokers;
  final OpenEntry? initialBroker;

  const _AddInvestmentSecurityDialog({
    required this.brokers,
    this.initialBroker,
  });

  @override
  State<_AddInvestmentSecurityDialog> createState() =>
      _AddInvestmentSecurityDialogState();
}

class _AddInvestmentSecurityDialogState
    extends State<_AddInvestmentSecurityDialog> {
  final _formKey = GlobalKey<FormState>();
  final _date = TextEditingController(text: LedgerController.today());
  final _name = TextEditingController();
  final _code = TextEditingController();
  final _quoteCurrency = TextEditingController(text: 'CNY');
  late String _brokerAccount;
  String _market = 'A';
  String _type = 'stock';

  @override
  void initState() {
    super.initState();
    final initial = widget.initialBroker?.account;
    _brokerAccount =
        initial != null && widget.brokers.any((b) => b.account == initial)
        ? initial
        : widget.brokers.first.account;
  }

  @override
  void dispose() {
    _date.dispose();
    _name.dispose();
    _code.dispose();
    _quoteCurrency.dispose();
    super.dispose();
  }

  String get _commodity =>
      securityCommodityCode(market: _market, code: _code.text);

  void _submit() {
    if (!_formKey.currentState!.validate()) return;
    Navigator.pop(
      context,
      NewInvestmentSecurityDraft(
        date: _date.text.trim(),
        brokerAccount: _brokerAccount,
        commodity: _commodity,
        name: _name.text.trim(),
        code: _code.text.trim().toUpperCase(),
        market: _market,
        type: _type,
        quoteCurrency: _quoteCurrency.text.trim().toUpperCase(),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = AppTheme.colorsOf(context);
    return Dialog(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 560),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(AppSpacing.xl),
          child: Form(
            key: _formKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(context.tr('新增证券账户'), style: theme.textTheme.titleLarge),
                const SizedBox(height: AppSpacing.xs),
                Text(
                  context.tr('只建立证券主数据和空账户，不产生持仓；之后可买入或通过持仓调整设置期初持仓。'),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colors.muted,
                  ),
                ),
                const SizedBox(height: AppSpacing.lg),
                DropdownButtonFormField<String>(
                  key: const Key('security_account_platform'),
                  initialValue: _brokerAccount,
                  isExpanded: true,
                  decoration: InputDecoration(labelText: context.tr('投资平台')),
                  items: [
                    for (final broker in widget.brokers)
                      DropdownMenuItem(
                        value: broker.account,
                        child: Text(accountDisplay(broker)),
                      ),
                  ],
                  onChanged: (value) {
                    if (value == null) return;
                    setState(() => _brokerAccount = value);
                  },
                ),
                const SizedBox(height: AppSpacing.md),
                LayoutBuilder(
                  builder: (context, constraints) {
                    final marketField = DropdownButtonFormField<String>(
                      key: const Key('security_account_market'),
                      initialValue: _market,
                      decoration: InputDecoration(labelText: context.tr('市场')),
                      items: [
                        DropdownMenuItem(
                          value: 'A',
                          child: Text(context.tr('A股')),
                        ),
                        DropdownMenuItem(
                          value: 'HK',
                          child: Text(context.tr('港股')),
                        ),
                        DropdownMenuItem(
                          value: 'US',
                          child: Text(context.tr('美股')),
                        ),
                        DropdownMenuItem(
                          value: 'FUND',
                          child: Text(context.tr('场外基金')),
                        ),
                      ],
                      onChanged: (value) {
                        if (value == null) return;
                        setState(() {
                          _market = value;
                          _type = value == 'FUND' ? 'fund' : 'stock';
                          _quoteCurrency.text = switch (value) {
                            'HK' => 'HKD',
                            'US' => 'USD',
                            _ => 'CNY',
                          };
                        });
                      },
                    );
                    final typeField = DropdownButtonFormField<String>(
                      key: const Key('security_account_type'),
                      initialValue: _type,
                      decoration: InputDecoration(labelText: context.tr('类型')),
                      items: [
                        DropdownMenuItem(
                          value: 'stock',
                          child: Text(context.tr('股票')),
                        ),
                        DropdownMenuItem(
                          value: 'fund',
                          child: Text(context.tr('基金')),
                        ),
                        DropdownMenuItem(value: 'etf', child: Text('ETF')),
                      ],
                      onChanged: (value) {
                        if (value == null) return;
                        setState(() => _type = value);
                      },
                    );
                    // 紧凑屏/大字号下两个下拉框并排会把英文选项（如 A-shares）
                    // 挤压溢出，改为纵向堆叠。
                    if (constraints.maxWidth < 360) {
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          marketField,
                          const SizedBox(height: AppSpacing.md),
                          typeField,
                        ],
                      );
                    }
                    return Row(
                      children: [
                        Expanded(child: marketField),
                        const SizedBox(width: AppSpacing.md),
                        Expanded(child: typeField),
                      ],
                    );
                  },
                ),
                const SizedBox(height: AppSpacing.md),
                TextFormField(
                  key: const Key('security_account_name'),
                  controller: _name,
                  decoration: InputDecoration(
                    labelText: context.tr('证券名称'),
                    hintText: context.tr('如 贵州茅台 / 易方达蓝筹精选混合'),
                  ),
                  validator: (value) => value?.trim().isEmpty ?? true
                      ? context.tr('请填写证券名称')
                      : null,
                ),
                const SizedBox(height: AppSpacing.md),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      flex: 2,
                      child: TextFormField(
                        key: const Key('security_account_code'),
                        controller: _code,
                        textCapitalization: TextCapitalization.characters,
                        decoration: InputDecoration(
                          labelText: context.tr('代码'),
                          hintText: context.tr('如 600519 / 005827'),
                        ),
                        onChanged: (_) => setState(() {}),
                        validator: (value) => value?.trim().isEmpty ?? true
                            ? context.tr('请填写证券代码')
                            : null,
                      ),
                    ),
                    const SizedBox(width: AppSpacing.md),
                    Expanded(
                      child: TextFormField(
                        key: const Key('security_account_quote_currency'),
                        controller: _quoteCurrency,
                        textCapitalization: TextCapitalization.characters,
                        decoration: InputDecoration(
                          labelText: context.tr('计价货币'),
                        ),
                        validator: (value) =>
                            Amount.isValidCurrency(
                              (value ?? '').trim().toUpperCase(),
                            )
                            ? null
                            : context.tr('如 CNY'),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.md),
                TextFormField(
                  key: const Key('security_account_date'),
                  controller: _date,
                  decoration: InputDecoration(
                    labelText: context.tr('开户日期 YYYY-MM-DD'),
                  ),
                  validator: (value) => _validateDate(context, value),
                ),
                if (_commodity.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: AppSpacing.sm),
                    child: Text(
                      context.tf('账本代码：{code}', {'code': _commodity}),
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colors.muted,
                      ),
                    ),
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
                      key: const Key('security_account_submit'),
                      onPressed: _submit,
                      child: Text(context.tr('创建证券账户')),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 投资平台子账户管理：列出被主列表隐藏的现金/证券账户，并提供新增入口。
///
/// 紧凑屏使用全屏页（卡片列表 + 底部新增栏），中/大屏使用居中对话框。
class InvestmentPlatformAccountsDialog extends StatelessWidget {
  final LedgerController controller;
  final OpenEntry broker;
  final VoidCallback? onAddCash;
  final VoidCallback? onAddSecurity;
  final void Function(OpenEntry account)? onEdit;
  final void Function(OpenEntry account)? onAdjust;

  const InvestmentPlatformAccountsDialog({
    super.key,
    required this.controller,
    required this.broker,
    this.onAddCash,
    this.onAddSecurity,
    this.onEdit,
    this.onAdjust,
  });

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final compact = constraints.maxWidth < Breakpoints.compact;
        return ListenableBuilder(
          listenable: controller,
          builder: (context, _) {
            final children = controller.brokerDescendants(broker);
            final currentBroker =
                controller.accounts
                    .where((a) => a.account == broker.account)
                    .firstOrNull ??
                broker;
            final isClosed = controller.closedAccounts.contains(
              currentBroker.account,
            );
            final securities = securityCommodities(controller.doc);
            if (compact) {
              return _buildCompactPage(
                context,
                currentBroker: currentBroker,
                children: children,
                isClosed: isClosed,
                securities: securities,
              );
            }
            return _buildWideDialog(
              context,
              children: children,
              currentBroker: currentBroker,
              isClosed: isClosed,
              securities: securities,
            );
          },
        );
      },
    );
  }

  Widget _buildCompactPage(
    BuildContext context, {
    required OpenEntry currentBroker,
    required List<OpenEntry> children,
    required bool isClosed,
    required Set<String> securities,
  }) {
    final theme = Theme.of(context);
    final colors = AppTheme.colorsOf(context);
    final brokerName = currentBroker.name?.trim();
    final title = brokerName == null || brokerName.isEmpty
        ? currentBroker.account
        : brokerName;

    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          key: const Key('manage_broker_close'),
          icon: const Icon(Icons.close),
          tooltip: context.tr('关闭'),
          onPressed: () => Navigator.pop(context),
        ),
        title: Text(context.tr('管理子账户')),
      ),
      body: SafeArea(
        top: false,
        child: ListView(
          key: const Key('manage_broker_list'),
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.lg,
            AppSpacing.md,
            AppSpacing.lg,
            AppSpacing.xl,
          ),
          children: [
            SectionCard(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(
                      color: theme.colorScheme.primaryContainer,
                      borderRadius: BorderRadius.circular(AppSpacing.md),
                    ),
                    child: Icon(
                      Icons.account_balance_outlined,
                      color: theme.colorScheme.onPrimaryContainer,
                    ),
                  ),
                  const SizedBox(width: AppSpacing.md),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Flexible(
                              child: Text(
                                title,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.titleMedium?.copyWith(
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                            if (isClosed)
                              Padding(
                                padding: const EdgeInsets.only(
                                  left: AppSpacing.xs,
                                ),
                                child: Text(
                                  context.tr('已关闭'),
                                  style: theme.textTheme.bodySmall?.copyWith(
                                    color: colors.muted,
                                  ),
                                ),
                              ),
                          ],
                        ),
                        const SizedBox(height: AppSpacing.xs),
                        Text(
                          currentBroker.account,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: colors.muted,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            if (isClosed) ...[
              const SizedBox(height: AppSpacing.md),
              Container(
                padding: const EdgeInsets.all(AppSpacing.md),
                decoration: BoxDecoration(
                  color: theme.colorScheme.surfaceContainerHighest,
                  borderRadius: BorderRadius.circular(AppRadius.card),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(Icons.lock_outline, size: 18, color: colors.muted),
                    const SizedBox(width: AppSpacing.sm),
                    Expanded(
                      child: Text(
                        context.tr('平台已关闭，不能新增或交易；历史子账户仍可查看和编辑账户信息。'),
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: colors.muted,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
            const SizedBox(height: AppSpacing.lg),
            Row(
              children: [
                Expanded(
                  child: Text(
                    context.tr('子账户'),
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                Text(
                  context.plural('{n} 个', children.length),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colors.muted,
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.sm),
            if (children.isEmpty)
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.lg,
                  vertical: AppSpacing.xl,
                ),
                decoration: BoxDecoration(
                  color: colors.card,
                  border: Border.all(color: colors.border),
                  borderRadius: BorderRadius.circular(AppRadius.card),
                ),
                child: Column(
                  children: [
                    Icon(
                      Icons.account_balance_wallet_outlined,
                      size: 32,
                      color: colors.muted,
                    ),
                    const SizedBox(height: AppSpacing.sm),
                    Text(
                      context.tr('还没有现金或证券子账户'),
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: colors.muted,
                      ),
                    ),
                    if (!isClosed) ...[
                      const SizedBox(height: AppSpacing.xs),
                      Text(
                        context.tr('可在下方添加现金账户或证券账户'),
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: colors.muted,
                        ),
                      ),
                    ],
                  ],
                ),
              )
            else
              for (final child in children)
                _compactChildCard(
                  context,
                  child,
                  platformClosed: isClosed,
                  isSecurity: child.currencies.any(securities.contains),
                ),
          ],
        ),
      ),
      bottomNavigationBar: isClosed ? null : _compactAddBar(context),
    );
  }

  Widget _compactChildCard(
    BuildContext context,
    OpenEntry child, {
    required bool platformClosed,
    required bool isSecurity,
  }) {
    final theme = Theme.of(context);
    final colors = AppTheme.colorsOf(context);
    final childClosed = controller.closedAccounts.contains(child.account);
    final childName = child.name?.trim();
    final title = childName == null || childName.isEmpty
        ? child.account
        : childName;
    final canAdjust = !platformClosed && !childClosed;

    return Container(
      key: Key('manage_broker_account_${child.account}'),
      margin: const EdgeInsets.only(bottom: AppSpacing.sm),
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.md,
        AppSpacing.md,
        AppSpacing.sm,
        AppSpacing.xs,
      ),
      decoration: BoxDecoration(
        color: colors.card,
        border: Border.all(color: colors.border),
        borderRadius: BorderRadius.circular(AppRadius.card),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: theme.colorScheme.surfaceContainerHighest,
                  borderRadius: BorderRadius.circular(10),
                ),
                alignment: Alignment.center,
                child: Icon(
                  isSecurity
                      ? Icons.candlestick_chart_outlined
                      : Icons.account_balance_wallet_outlined,
                  size: 18,
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.titleSmall,
                          ),
                        ),
                        if (childClosed)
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
                    const SizedBox(height: 2),
                    Text(
                      child.account,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colors.muted,
                      ),
                    ),
                    if (child.currencies.isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text(
                        context.tf('币种：{currencies}', {
                          'currencies': child.currencies.join(', '),
                        }),
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: colors.muted,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
          if (onAdjust != null || onEdit != null)
            Wrap(
              alignment: WrapAlignment.end,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: AppSpacing.xs,
              runSpacing: AppSpacing.xs,
              children: [
                if (onAdjust != null)
                  TextButton.icon(
                    key: Key('manage_broker_adjust_${child.account}'),
                    style: TextButton.styleFrom(
                      padding: const EdgeInsets.symmetric(
                        horizontal: AppSpacing.sm,
                      ),
                    ),
                    icon: const Icon(Icons.balance_outlined, size: 18),
                    label: Text(
                      isSecurity ? context.tr('调整份额/成本') : context.tr('调整余额'),
                    ),
                    onPressed: canAdjust ? () => onAdjust!(child) : null,
                  ),
                if (onEdit != null)
                  TextButton.icon(
                    key: Key('manage_broker_edit_${child.account}'),
                    style: TextButton.styleFrom(
                      padding: const EdgeInsets.symmetric(
                        horizontal: AppSpacing.sm,
                      ),
                    ),
                    icon: const Icon(Icons.edit_outlined, size: 18),
                    label: Text(context.tr('编辑')),
                    onPressed: () => onEdit!(child),
                  ),
              ],
            ),
        ],
      ),
    );
  }

  Widget _compactAddBar(BuildContext context) {
    final colors = AppTheme.colorsOf(context);
    return SafeArea(
      top: false,
      child: Container(
        decoration: BoxDecoration(
          color: colors.card,
          border: Border(top: BorderSide(color: colors.border)),
        ),
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.lg,
          AppSpacing.md,
          AppSpacing.lg,
          AppSpacing.md,
        ),
        child: Row(
          children: [
            Expanded(
              child: OutlinedButton.icon(
                key: const Key('manage_broker_add_cash'),
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size.fromHeight(48),
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.sm,
                  ),
                ),
                onPressed: onAddCash,
                icon: const Icon(Icons.add_card_outlined, size: 18),
                label: Text(
                  context.tr('新增现金账户'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ),
            const SizedBox(width: AppSpacing.sm),
            Expanded(
              child: OutlinedButton.icon(
                key: const Key('manage_broker_add_security'),
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size.fromHeight(48),
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.sm,
                  ),
                ),
                onPressed: onAddSecurity,
                icon: const Icon(Icons.add_chart_outlined, size: 18),
                label: Text(
                  context.tr('新增证券账户'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildWideDialog(
    BuildContext context, {
    required List<OpenEntry> children,
    required OpenEntry currentBroker,
    required bool isClosed,
    required Set<String> securities,
  }) {
    final theme = Theme.of(context);
    final colors = AppTheme.colorsOf(context);
    return AlertDialog(
      title: Text(
        context.tf('{broker} 的子账户', {'broker': accountDisplay(broker)}),
      ),
      content: SizedBox(
        width: 560,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              currentBroker.account,
              style: theme.textTheme.bodySmall?.copyWith(color: colors.muted),
            ),
            if (isClosed)
              Padding(
                padding: const EdgeInsets.only(top: AppSpacing.sm),
                child: Text(
                  context.tr('平台已关闭，不能新增或交易；历史子账户仍可查看和编辑账户信息。'),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colors.muted,
                  ),
                ),
              ),
            const SizedBox(height: AppSpacing.md),
            if (children.isEmpty)
              Text(context.tr('还没有现金或证券子账户'))
            else
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 360),
                child: SingleChildScrollView(
                  child: Column(
                    children: [
                      for (final child in children)
                        ListTile(
                          key: Key('manage_broker_account_${child.account}'),
                          contentPadding: EdgeInsets.zero,
                          leading: Icon(
                            child.currencies.any(securities.contains)
                                ? Icons.candlestick_chart_outlined
                                : Icons.account_balance_wallet_outlined,
                          ),
                          title: Text(accountDisplay(child)),
                          subtitle: Text(
                            '${child.account}'
                            '${child.currencies.isEmpty ? '' : ' · ${child.currencies.join(', ')}'}'
                            '${controller.closedAccounts.contains(child.account) ? context.tr(' · 已关闭') : ''}',
                          ),
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if (onAdjust != null)
                                IconButton(
                                  key: Key(
                                    'manage_broker_adjust_${child.account}',
                                  ),
                                  icon: const Icon(
                                    Icons.balance_outlined,
                                    size: 18,
                                  ),
                                  tooltip: context.tr('调整余额/份额与成本'),
                                  onPressed:
                                      isClosed ||
                                          controller.closedAccounts.contains(
                                            child.account,
                                          )
                                      ? null
                                      : () => onAdjust!(child),
                                ),
                              if (onEdit != null)
                                IconButton(
                                  key: Key(
                                    'manage_broker_edit_${child.account}',
                                  ),
                                  icon: const Icon(
                                    Icons.edit_outlined,
                                    size: 18,
                                  ),
                                  tooltip: context.tr('编辑子账户'),
                                  onPressed: () => onEdit!(child),
                                ),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            if (!isClosed) ...[
              const SizedBox(height: AppSpacing.md),
              Wrap(
                spacing: AppSpacing.sm,
                runSpacing: AppSpacing.sm,
                children: [
                  OutlinedButton.icon(
                    key: const Key('manage_broker_add_cash'),
                    onPressed: onAddCash,
                    icon: const Icon(Icons.add_card_outlined),
                    label: Text(context.tr('新增现金账户')),
                  ),
                  OutlinedButton.icon(
                    key: const Key('manage_broker_add_security'),
                    onPressed: onAddSecurity,
                    icon: const Icon(Icons.add_chart_outlined),
                    label: Text(context.tr('新增证券账户')),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          key: const Key('manage_broker_close'),
          onPressed: () => Navigator.pop(context),
          child: Text(context.tr('关闭')),
        ),
      ],
    );
  }
}

String? _validateDate(BuildContext context, String? value) {
  return isValidIsoDate(value?.trim())
      ? null
      : context.tr('请输入有效的 YYYY-MM-DD 日期');
}
