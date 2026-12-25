import 'package:material_ui/material_ui.dart';
import 'package:master_bean_core/master_bean_core.dart';

import '../account_templates.dart';
import '../investment_accounts.dart';
import '../l10n/app_localizations.dart';
import '../ledger_controller.dart';
import 'investment_cash.dart';
import 'theme.dart';
import 'widgets/account_name_editor.dart';
import 'widgets/account_tree.dart';
import 'widgets/amount_text.dart';
import 'widgets/empty_state.dart';

/// 账户页（UI-2026-12-06 §6.4）：按账户路径分层分组，
/// 显示各账户余额（复用 core 报表）；已关闭账户归入末尾单独分组。
/// 大账户树默认收起二级分组，并支持按路径/别名搜索。
class AccountsPage extends StatefulWidget {
  final LedgerController controller;
  final VoidCallback onAdd;
  final void Function(OpenEntry) onEdit;
  final void Function(OpenEntry) onAdjustBalance;
  final void Function(OpenEntry) onClose;
  final void Function(OpenEntry) onReopen;
  final void Function(OpenEntry broker) onOpenInvestments;
  final void Function(OpenEntry broker) onManageBroker;

  const AccountsPage({
    super.key,
    required this.controller,
    required this.onAdd,
    required this.onEdit,
    required this.onAdjustBalance,
    required this.onClose,
    required this.onReopen,
    required this.onOpenInvestments,
    required this.onManageBroker,
  });

  @override
  State<AccountsPage> createState() => _AccountsPageState();
}

class _AccountsPageState extends State<AccountsPage> {
  final _search = TextEditingController();

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final controller = widget.controller;
    final accounts = controller.accounts;
    final closed = controller.closedAccounts;
    final balances = {
      for (final l in controller.report.lines) l.account: l.amounts,
    };
    final open = accounts.where((a) => !closed.contains(a.account)).toList();
    final closedList = accounts
        .where((a) => closed.contains(a.account))
        .toList();

    // 投资证券与平台现金由平台汇总行展示；平台主账户仍作为账户树叶子出现。
    // 关闭平台后其子账户仍按投资账户隐藏，避免现金子账户漏回普通列表。
    final visibleOpen = open
        .where((a) => a.isBroker || !controller.isInvestmentAccount(a))
        .toList();
    final normalClosed = closedList
        .where((a) => a.isBroker || !controller.isInvestmentAccount(a))
        .toList();

    if (accounts.isEmpty) {
      return EmptyState(
        icon: Icons.account_tree_outlined,
        message: context.tr('账本中还没有 open 的账户，点击下方"添加账户"'),
        actionLabel: context.tr('添加账户'),
        onAction: widget.onAdd,
      );
    }

    final entries = <AccountTreeEntry>[
      for (final account in visibleOpen) AccountTreeEntry(account),
      for (final account in normalClosed)
        AccountTreeEntry(account, treePath: 'Closed:${account.account}'),
    ];

    return LayoutBuilder(
      builder: (context, constraints) {
        final compact = constraints.maxWidth < Breakpoints.compact;
        return Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.lg,
                AppSpacing.md,
                AppSpacing.lg,
                AppSpacing.xs,
              ),
              child: TextField(
                key: const Key('accounts_search'),
                controller: _search,
                textAlignVertical: TextAlignVertical.center,
                decoration: InputDecoration(
                  hintText: context.tr('搜索账户路径或别名'),
                  prefixIcon: const Icon(Icons.search),
                  suffixIcon: _search.text.isEmpty
                      ? null
                      : IconButton(
                          key: const Key('accounts_search_clear'),
                          icon: const Icon(Icons.close, size: 18),
                          tooltip: context.tr('清空搜索'),
                          onPressed: () => setState(_search.clear),
                        ),
                ),
                onChanged: (_) => setState(() {}),
              ),
            ),
            Expanded(
              child: AccountTreeList(
                keyPrefix: 'accounts_page',
                query: _search.text,
                entries: entries,
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 96),
                itemBuilder: (context, a, depth) {
                  if (a.isBroker) {
                    final isClosed = closed.contains(a.account);
                    return _BrokerRow(
                      controller: controller,
                      entry: a,
                      closed: isClosed,
                      compact: compact,
                      onOpen: isClosed
                          ? null
                          : () => widget.onOpenInvestments(a),
                      onManage: () => widget.onManageBroker(a),
                      onEdit: () => widget.onEdit(a),
                      onClose: isClosed ? null : () => widget.onClose(a),
                      onReopen: isClosed ? () => widget.onReopen(a) : null,
                    );
                  }
                  final negated = const {
                    'Liabilities',
                    'Income',
                  }.contains(_rootOf(a.account));
                  return _AccountRow(
                    entry: a,
                    amounts: balances[a.account],
                    negated: negated,
                    closed: closed.contains(a.account),
                    hasActivity: balances.containsKey(a.account),
                    compact: compact,
                    onAdjustBalance: () => widget.onAdjustBalance(a),
                    onEdit: () => widget.onEdit(a),
                    onClose: () => widget.onClose(a),
                    onReopen: () => widget.onReopen(a),
                  );
                },
              ),
            ),
          ],
        );
      },
    );
  }
}

String _rootOf(String account) {
  final i = account.indexOf(':');
  return i < 0 ? account : account.substring(0, i);
}

/// 负债/收入账户在界面按正数展示（与报表页一致）。
bool isNegatedAccount(String account) =>
    const {'Liabilities', 'Income'}.contains(_rootOf(account));

/// 紧凑屏行尾溢出菜单项：图标 + 文案，按键保持与原平铺按钮一致。
PopupMenuItem<String> _actionMenuItem({
  required Key key,
  required String value,
  required IconData icon,
  required String label,
}) {
  return PopupMenuItem<String>(
    key: key,
    value: value,
    child: Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 18),
        const SizedBox(width: AppSpacing.sm),
        Flexible(child: Text(label)),
      ],
    ),
  );
}

/// 单行账户：别名/账户路径 + 余额 + 对账/编辑/关闭。
///
/// 紧凑屏（手机）将右侧三个操作收纳进单个溢出菜单，为名称与余额留出空间；
/// 中/大屏仍平铺图标按钮。
class _AccountRow extends StatelessWidget {
  final OpenEntry entry;
  final Map<String, Decimal>? amounts;
  final bool negated;
  final bool closed;
  final bool hasActivity;
  final bool compact;
  final VoidCallback onAdjustBalance;
  final VoidCallback onEdit;
  final VoidCallback onClose;
  final VoidCallback onReopen;

  const _AccountRow({
    required this.entry,
    required this.amounts,
    required this.negated,
    required this.closed,
    required this.hasActivity,
    required this.compact,
    required this.onAdjustBalance,
    required this.onEdit,
    required this.onClose,
    required this.onReopen,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = AppTheme.colorsOf(context);
    final values = (amounts ?? const <String, Decimal>{}).map(
      (k, v) => MapEntry(k, negated ? -v : v),
    );
    final adjustTooltip = hasActivity
        ? context.tr('余额调整（对账）')
        : context.tr('设置初始金额');
    final menuItems = <PopupMenuItem<String>>[
      if (!closed)
        _actionMenuItem(
          key: Key('adjust_balance_${entry.account}'),
          value: 'adjust',
          icon: Icons.balance_outlined,
          label: adjustTooltip,
        ),
      _actionMenuItem(
        key: Key('edit_account_${entry.account}'),
        value: 'edit',
        icon: Icons.edit_outlined,
        label: context.tr('编辑账户'),
      ),
      if (closed)
        _actionMenuItem(
          key: Key('reopen_account_${entry.account}'),
          value: 'reopen',
          icon: Icons.lock_open_outlined,
          label: context.tr('重新开启'),
        )
      else
        _actionMenuItem(
          key: Key('close_account_${entry.account}'),
          value: 'close',
          icon: Icons.lock_outline,
          label: context.tr('关闭账户'),
        ),
    ];

    return Container(
      margin: const EdgeInsets.only(bottom: AppSpacing.sm),
      decoration: BoxDecoration(
        color: colors.card,
        border: Border.all(color: colors.border),
        borderRadius: BorderRadius.circular(AppRadius.card),
      ),
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.lg,
        AppSpacing.sm,
        AppSpacing.sm,
        AppSpacing.sm,
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Wrap(
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: AppSpacing.xs,
                  runSpacing: 2,
                  children: [
                    Text(
                      accountDisplay(entry),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleSmall,
                    ),
                    if (closed)
                      Text(
                        context.tr('已关闭'),
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: colors.muted,
                        ),
                      ),
                  ],
                ),
                if (entry.name != null && entry.name!.isNotEmpty)
                  Text(
                    entry.account,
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
          if (compact)
            PopupMenuButton<String>(
              key: Key('account_more_${entry.account}'),
              tooltip: context.tr('账户操作'),
              icon: const Icon(Icons.more_vert, size: 20),
              onSelected: (action) {
                switch (action) {
                  case 'adjust':
                    onAdjustBalance();
                  case 'edit':
                    onEdit();
                  case 'close':
                    onClose();
                  case 'reopen':
                    onReopen();
                }
              },
              itemBuilder: (_) => menuItems,
            )
          else ...[
            if (!closed)
              IconButton(
                key: Key('adjust_balance_${entry.account}'),
                icon: const Icon(Icons.balance_outlined, size: 18),
                tooltip: adjustTooltip,
                onPressed: onAdjustBalance,
              ),
            IconButton(
              key: Key('edit_account_${entry.account}'),
              icon: const Icon(Icons.edit_outlined, size: 18),
              tooltip: context.tr('编辑账户'),
              onPressed: onEdit,
            ),
            if (closed)
              IconButton(
                key: Key('reopen_account_${entry.account}'),
                icon: const Icon(Icons.lock_open_outlined, size: 18),
                tooltip: context.tr('重新开启'),
                onPressed: onReopen,
              )
            else
              IconButton(
                key: Key('close_account_${entry.account}'),
                icon: const Icon(Icons.lock_outline, size: 18),
                tooltip: context.tr('关闭账户'),
                onPressed: onClose,
              ),
          ],
        ],
      ),
    );
  }
}

/// 投资平台汇总行：现金、持仓数、成本/市值；打开状态点击进入投资 tab。
///
/// 紧凑屏同样将管理/编辑/关闭收纳进溢出菜单，并保留进入详情的箭头。
class _BrokerRow extends StatelessWidget {
  final LedgerController controller;
  final OpenEntry entry;
  final bool closed;
  final bool compact;
  final VoidCallback? onOpen;
  final VoidCallback onManage;
  final VoidCallback onEdit;
  final VoidCallback? onClose;
  final VoidCallback? onReopen;

  const _BrokerRow({
    required this.controller,
    required this.entry,
    required this.closed,
    required this.compact,
    required this.onOpen,
    required this.onManage,
    required this.onEdit,
    required this.onClose,
    required this.onReopen,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = AppTheme.colorsOf(context);
    final investment = controller.investmentReport;
    final holdings = investment.holdingsUnderBrokerAccount(entry.account);
    final cashAccounts = controller.brokerCashAccounts(entry);
    final cash = sumReportLines(
      brokerCashLines(controller.report, entry.account),
    );
    final value = InvestmentReport.totalsFor(
      holdings,
      basis: controller.valuationBasis,
    );
    final cost = InvestmentReport.totalsFor(
      holdings,
      basis: ValuationBasis.cost,
    );
    final menuItems = <PopupMenuItem<String>>[
      _actionMenuItem(
        key: Key('manage_broker_${entry.account}'),
        value: 'manage',
        icon: Icons.account_tree_outlined,
        label: context.tr('管理子账户'),
      ),
      _actionMenuItem(
        key: Key('edit_account_${entry.account}'),
        value: 'edit',
        icon: Icons.edit_outlined,
        label: context.tr('编辑投资平台'),
      ),
      if (closed)
        _actionMenuItem(
          key: Key('reopen_account_${entry.account}'),
          value: 'reopen',
          icon: Icons.lock_open_outlined,
          label: context.tr('重新开启投资平台'),
        )
      else
        _actionMenuItem(
          key: Key('close_account_${entry.account}'),
          value: 'close',
          icon: Icons.lock_outline,
          label: context.tr('关闭投资平台'),
        ),
    ];
    return Container(
      margin: const EdgeInsets.only(bottom: AppSpacing.sm),
      decoration: BoxDecoration(
        color: colors.card,
        border: Border.all(color: colors.border),
        borderRadius: BorderRadius.circular(AppRadius.card),
      ),
      child: InkWell(
        key: Key('open_broker_${entry.account}'),
        borderRadius: BorderRadius.circular(AppRadius.card),
        onTap: onOpen,
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.lg),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            accountDisplay(entry),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.titleSmall,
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
                    Text(
                      context.tf(
                        '{accounts} 个现金账户 · {holdings} 只持仓\n现金 {cash}\n成本 {cost} · {basis} {value}',
                        {
                          'accounts': cashAccounts.length,
                          'holdings': holdings.length,
                          'cash': formatAmountsMap(cash),
                          'cost': formatAmountsMap(cost),
                          'basis':
                              controller.valuationBasis == ValuationBasis.market
                              ? context.tr('市值')
                              : context.tr('估值'),
                          'value': formatAmountsMap(value),
                        },
                      ),
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colors.muted,
                      ),
                    ),
                  ],
                ),
              ),
              if (compact)
                PopupMenuButton<String>(
                  key: Key('account_more_${entry.account}'),
                  tooltip: context.tr('投资平台操作'),
                  icon: const Icon(Icons.more_vert, size: 20),
                  onSelected: (action) {
                    switch (action) {
                      case 'manage':
                        onManage();
                      case 'edit':
                        onEdit();
                      case 'close':
                        onClose?.call();
                      case 'reopen':
                        onReopen?.call();
                    }
                  },
                  itemBuilder: (_) => menuItems,
                )
              else ...[
                IconButton(
                  key: Key('manage_broker_${entry.account}'),
                  icon: const Icon(Icons.account_tree_outlined, size: 18),
                  tooltip: context.tr('管理子账户（调整余额/份额与成本）'),
                  onPressed: onManage,
                ),
                IconButton(
                  key: Key('edit_account_${entry.account}'),
                  icon: const Icon(Icons.edit_outlined, size: 18),
                  tooltip: context.tr('编辑投资平台'),
                  onPressed: onEdit,
                ),
                if (closed)
                  IconButton(
                    key: Key('reopen_account_${entry.account}'),
                    icon: const Icon(Icons.lock_open_outlined, size: 18),
                    tooltip: context.tr('重新开启投资平台'),
                    onPressed: onReopen,
                  )
                else
                  IconButton(
                    key: Key('close_account_${entry.account}'),
                    icon: const Icon(Icons.lock_outline, size: 18),
                    tooltip: context.tr('关闭投资平台'),
                    onPressed: onClose,
                  ),
              ],
              if (!closed) const Icon(Icons.chevron_right),
            ],
          ),
        ),
      ),
    );
  }
}

/// 添加账户对话框：固定根账户 + 常用/自定义二级分类 + 可选更深层级。
/// 可传入预填的账户路径/别名/币种/日期（例如 LLM 建议的新账户）。
/// 返回 (日期, 账户名, 货币, 备注名称?)。
class AddAccountDialog extends StatefulWidget {
  final List<OpenEntry> accounts;
  final AccountNameSuggester? suggester;
  final String initialAccount;
  final String? initialName;
  final String initialCurrency;
  final String? initialDate;
  final bool suggestedByAi;

  const AddAccountDialog({
    super.key,
    this.accounts = const [],
    this.suggester,
    this.initialAccount = 'Assets:Cash',
    this.initialName,
    this.initialCurrency = 'CNY',
    this.initialDate,
    this.suggestedByAi = false,
  });

  @override
  State<AddAccountDialog> createState() => _AddAccountDialogState();
}

class _AddAccountDialogState extends State<AddAccountDialog> {
  final _formKey = GlobalKey<FormState>();
  late final _account = TextEditingController(text: widget.initialAccount);
  late final _currency = TextEditingController(text: widget.initialCurrency);
  late final _date = TextEditingController();
  late final _name = TextEditingController(text: widget.initialName ?? '');
  String? _error;

  @override
  void initState() {
    super.initState();
    _date.text = widget.initialDate ?? LedgerController.today();
  }

  @override
  void dispose() {
    _account.dispose();
    _currency.dispose();
    _date.dispose();
    _name.dispose();
    super.dispose();
  }

  void _submit() {
    if (!_formKey.currentState!.validate()) return;
    final account = _account.text.trim();
    if (isInvestmentAccountPath(account)) {
      setState(() {
        _error = context.tr('投资账户请使用“添加投资账户”入口，避免创建缺少平台标记的账户。');
      });
      return;
    }
    if (widget.accounts.any((entry) => entry.account == account)) {
      setState(
        () => _error = context.tf('账户已存在: {account}', {'account': account}),
      );
      return;
    }
    setState(() => _error = null);
    final name = _name.text.trim();
    Navigator.pop(context, (
      _date.text.trim(),
      account,
      _currency.text.trim(),
      name.isEmpty ? null : name,
    ));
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
                Text(context.tr('添加账户'), style: theme.textTheme.titleLarge),
                if (widget.suggestedByAi) ...[
                  const SizedBox(height: AppSpacing.xs),
                  Text(
                    context.tr('已填入 AI 建议，请检查后添加。'),
                    key: const Key('account_ai_suggestion_notice'),
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: AppTheme.colorsOf(context).muted,
                    ),
                  ),
                ],
                const SizedBox(height: AppSpacing.lg),
                AccountNameEditor(
                  controller: _account,
                  initialAccount: widget.initialAccount,
                  accounts: widget.accounts,
                  suggester: widget.suggester,
                  onAliasSuggested: (alias) => _name.text = alias,
                ),
                const SizedBox(height: AppSpacing.lg),
                TextFormField(
                  key: const Key('account_name'),
                  controller: _name,
                  decoration: InputDecoration(
                    labelText: context.tr('备注名称（中文别名，可空）'),
                    hintText: context.tr('如 招行信用卡'),
                  ),
                ),
                const SizedBox(height: AppSpacing.md),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: TextFormField(
                        key: const Key('account_date'),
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
                        key: const Key('account_currency'),
                        controller: _currency,
                        decoration: InputDecoration(
                          labelText: context.tr('货币'),
                        ),
                        validator: (value) =>
                            Amount.isValidCurrency(value?.trim() ?? '')
                            ? null
                            : context.tr('如 CNY'),
                      ),
                    ),
                  ],
                ),
                if (_error != null) ...[
                  const SizedBox(height: AppSpacing.sm),
                  Text(
                    _error!,
                    key: const Key('account_add_error'),
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ],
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
                      key: const Key('account_submit'),
                      onPressed: _submit,
                      child: Text(context.tr('添加')),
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

String? _validateDate(BuildContext context, String? value) {
  return isValidIsoDate(value?.trim())
      ? null
      : context.tr('请输入有效的 YYYY-MM-DD 日期');
}
