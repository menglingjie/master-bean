import 'package:material_ui/material_ui.dart';
import 'package:master_bean_core/master_bean_core.dart';

import '../account_templates.dart';
import '../ledger_controller.dart';
import 'theme.dart';
import 'widgets/amount_text.dart';
import 'widgets/empty_state.dart';

/// 账户页（UI-2026-12-06 §6.4）：按 资产/负债/权益/收入/支出 分组，
/// 显示各账户余额（复用 core 报表）；已关闭账户归入末尾单独分组。
class AccountsPage extends StatelessWidget {
  final LedgerController controller;
  final VoidCallback onAdd;
  final void Function(OpenEntry) onEdit;
  final void Function(OpenEntry) onAdjustBalance;
  final void Function(OpenEntry) onClose;
  final void Function(OpenEntry) onReopen;
  final void Function(String broker) onOpenInvestments;

  const AccountsPage({
    super.key,
    required this.controller,
    required this.onAdd,
    required this.onEdit,
    required this.onAdjustBalance,
    required this.onClose,
    required this.onReopen,
    required this.onOpenInvestments,
  });

  /// 分组定义（beancount 惯例顺序）。
  static const _groups = [
    ('Assets', '资产'),
    ('Liabilities', '负债'),
    ('Equity', '权益'),
    ('Income', '收入'),
    ('Expenses', '支出'),
  ];

  /// 负债/收入以正数呈现（与报表页一致）。
  static const _negated = {'Liabilities', 'Income'};

  @override
  Widget build(BuildContext context) {
    final accounts = controller.accounts;
    final closed = controller.closedAccounts;
    final balances = {
      for (final l in controller.report.lines) l.account: l.amounts,
    };
    final open = accounts.where((a) => !closed.contains(a.account)).toList();
    final closedList = accounts
        .where((a) => closed.contains(a.account))
        .toList();
    final brokers = open.where((a) => a.isBroker).toList();
    final securities = securityCommodities(controller.doc);

    bool isInvestmentAccount(OpenEntry account) {
      return account.currencies.any(securities.contains) ||
          brokers.any(
            (broker) =>
                account.account == broker.account ||
                account.account.startsWith('${broker.account}:'),
          );
    }

    final normalOpen = open.where((a) => !isInvestmentAccount(a)).toList();
    final normalClosed = closedList
        .where((a) => !isInvestmentAccount(a))
        .toList();

    if (accounts.isEmpty) {
      return EmptyState(
        icon: Icons.account_tree_outlined,
        message: '账本中还没有 open 的账户，点击下方"添加账户"',
        actionLabel: '添加账户',
        onAction: onAdd,
      );
    }

    final items = <_AccountItem>[];
    for (final (root, label) in _groups) {
      final rows = normalOpen.where((a) => _rootOf(a.account) == root).toList();
      final brokerRows = root == 'Assets' ? brokers : const <OpenEntry>[];
      if (rows.isEmpty && brokerRows.isEmpty) continue;
      items.add(_AccountItem.header(label, root));
      for (final a in rows) {
        items.add(_AccountItem.row(a, false));
      }
      for (final broker in brokerRows) {
        items.add(_AccountItem.broker(broker));
      }
    }
    // 未归入已知根的自定义账户。
    final others = normalOpen
        .where((a) => !_groups.any((g) => g.$1 == _rootOf(a.account)))
        .toList();
    if (others.isNotEmpty) {
      items.add(_AccountItem.header('其他', 'Other'));
      for (final a in others) {
        items.add(_AccountItem.row(a, false));
      }
    }
    if (normalClosed.isNotEmpty) {
      for (final a in normalClosed) {
        items.add(_AccountItem.row(a, true));
      }
    }

    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
      itemCount: items.length,
      itemBuilder: (context, index) {
        final item = items[index];
        if (item.isHeader) {
          return Padding(
            padding: const EdgeInsets.fromLTRB(4, 20, 4, 8),
            child: Text(
              item.header!,
              style: Theme.of(context).textTheme.labelLarge
                  ?.copyWith(fontWeight: FontWeight.w600),
            ),
          );
        }
        if (item.brokerEntry != null) {
          return _BrokerRow(
            controller: controller,
            entry: item.brokerEntry!,
            onOpen: () =>
                onOpenInvestments(item.brokerEntry!.account.split(':')[2]),
            onEdit: () => onEdit(item.brokerEntry!),
          );
        }
        final a = item.entry!;
        final negated = _negated.contains(_rootOf(a.account));
        return _AccountRow(
          entry: a,
          amounts: balances[a.account],
          negated: negated,
          closed: item.closed,
          hasActivity: balances.containsKey(a.account),
          onAdjustBalance: () => onAdjustBalance(a),
          onEdit: () => onEdit(a),
          onClose: () => onClose(a),
          onReopen: () => onReopen(a),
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

class _AccountItem {
  final String? header;
  final OpenEntry? entry;
  final OpenEntry? brokerEntry;
  final bool closed;

  const _AccountItem.header(this.header, String root)
    : entry = null,
      brokerEntry = null,
      closed = false;

  const _AccountItem.row(this.entry, this.closed)
    : header = null,
      brokerEntry = null;

  const _AccountItem.broker(this.brokerEntry)
    : header = null,
      entry = null,
      closed = false;

  bool get isHeader => entry == null && brokerEntry == null;
}

/// 单行账户：别名/账户路径 + 余额 + 对账/编辑/关闭。
class _AccountRow extends StatelessWidget {
  final OpenEntry entry;
  final Map<String, Decimal>? amounts;
  final bool negated;
  final bool closed;
  final bool hasActivity;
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
                          '已关闭',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: colors.muted,
                          ),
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
          if (!closed)
            IconButton(
              key: Key('adjust_balance_${entry.account}'),
              icon: const Icon(Icons.balance_outlined, size: 18),
              tooltip: hasActivity ? '余额调整（对账）' : '设置初始金额',
              onPressed: onAdjustBalance,
            ),
          IconButton(
            key: Key('edit_account_${entry.account}'),
            icon: const Icon(Icons.edit_outlined, size: 18),
            tooltip: '编辑账户',
            onPressed: onEdit,
          ),
          if (closed)
            IconButton(
              key: Key('reopen_account_${entry.account}'),
              icon: const Icon(Icons.lock_open_outlined, size: 18),
              tooltip: '重新开启',
              onPressed: onReopen,
            )
          else
            IconButton(
              key: Key('close_account_${entry.account}'),
              icon: const Icon(Icons.lock_outline, size: 18),
              tooltip: '关闭账户',
              onPressed: onClose,
            ),
        ],
      ),
    );
  }
}

/// 投资平台汇总行：现金、持仓数、成本/市值；点击进入投资 tab。
class _BrokerRow extends StatelessWidget {
  final LedgerController controller;
  final OpenEntry entry;
  final VoidCallback onOpen;
  final VoidCallback onEdit;

  const _BrokerRow({
    required this.controller,
    required this.entry,
    required this.onOpen,
    required this.onEdit,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = AppTheme.colorsOf(context);
    final broker = entry.account.split(':')[2];
    final investment = controller.investmentReport;
    final holdings = investment.holdingsUnderBroker(broker);
    final cash = <String, Decimal>{};
    for (final line in controller.report.lines) {
      if (!line.account.startsWith('${entry.account}:')) continue;
      for (final amount in line.amounts.entries) {
        cash.update(
          amount.key,
          (v) => v + amount.value,
          ifAbsent: () => amount.value,
        );
      }
    }
    final value = InvestmentReport.totalsFor(
      holdings,
      basis: controller.valuationBasis,
    );
    final cost = InvestmentReport.totalsFor(
      holdings,
      basis: ValuationBasis.cost,
    );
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
                    Text(
                      accountDisplay(entry),
                      style: theme.textTheme.titleSmall,
                    ),
                    Text(
                      '现金 ${formatAmountsMap(cash)} · ${holdings.length} 只持仓\n'
                      '成本 ${formatAmountsMap(cost)} · '
                      '${controller.valuationBasis == ValuationBasis.market ? '市值' : '估值'} '
                      '${formatAmountsMap(value)}',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colors.muted,
                      ),
                    ),
                  ],
                ),
              ),
              IconButton(
                key: Key('edit_account_${entry.account}'),
                icon: const Icon(Icons.edit_outlined, size: 18),
                tooltip: '编辑投资平台',
                onPressed: onEdit,
              ),
              const Icon(Icons.chevron_right),
            ],
          ),
        ),
      ),
    );
  }
}

/// 添加账户对话框（UI-2026-12-06 §6.4）：常用模板 chips 网格 + 自定义字段。
/// 返回 (日期, 账户名, 货币, 备注名称?)。
class AddAccountDialog extends StatefulWidget {
  const AddAccountDialog({super.key});

  @override
  State<AddAccountDialog> createState() => _AddAccountDialogState();
}

class _AddAccountDialogState extends State<AddAccountDialog> {
  final _custom = TextEditingController();
  final _currency = TextEditingController(text: 'CNY');
  final _date = TextEditingController();
  final _name = TextEditingController();
  AccountTemplate _template = defaultAccountTemplates.first;

  @override
  void initState() {
    super.initState();
    _date.text = LedgerController.today();
  }

  @override
  void dispose() {
    _custom.dispose();
    _currency.dispose();
    _date.dispose();
    _name.dispose();
    super.dispose();
  }

  void _select(AccountTemplate t) {
    setState(() {
      _template = t;
      _currency.text = t.currency;
      if (_name.text.trim().isEmpty) _name.text = t.label;
    });
  }

  void _submit() {
    final custom = _custom.text.trim();
    final account = custom.isNotEmpty ? custom : _template.account;
    if (account.isEmpty) return;
    final currency = _currency.text.trim().isEmpty
        ? _template.currency
        : _currency.text.trim();
    final name = _name.text.trim();
    Navigator.pop(context, (
      _date.text.trim(),
      account,
      currency,
      name.isEmpty ? null : name,
    ));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = AppTheme.colorsOf(context);
    return Dialog(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 480),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(AppSpacing.xl),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('添加账户', style: theme.textTheme.titleLarge),
              const SizedBox(height: AppSpacing.lg),
              Text(
                '常用账户模板',
                style: theme.textTheme.labelLarge?.copyWith(
                  color: colors.muted,
                ),
              ),
              const SizedBox(height: AppSpacing.sm),
              Wrap(
                spacing: AppSpacing.sm,
                runSpacing: AppSpacing.sm,
                children: [
                  for (final t in defaultAccountTemplates)
                    ChoiceChip(
                      key: Key('account_template_${t.account}'),
                      label: Text(t.label),
                      selected: _template == t,
                      onSelected: (_) => _select(t),
                    ),
                ],
              ),
              const SizedBox(height: AppSpacing.lg),
              TextField(
                key: const Key('account_custom'),
                controller: _custom,
                decoration: const InputDecoration(
                  labelText: '自定义账户名（填写后优先于模板）',
                  hintText: '如 Liabilities:CreditCard:CMB（仅英文/数字）',
                ),
              ),
              const SizedBox(height: AppSpacing.md),
              TextField(
                key: const Key('account_name'),
                controller: _name,
                decoration: const InputDecoration(
                  labelText: '备注名称（中文别名，可空）',
                  hintText: '如 招行信用卡',
                ),
              ),
              const SizedBox(height: AppSpacing.md),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      key: const Key('account_date'),
                      controller: _date,
                      decoration: const InputDecoration(
                        labelText: '开户日期 YYYY-MM-DD',
                      ),
                    ),
                  ),
                  const SizedBox(width: AppSpacing.md),
                  SizedBox(
                    width: 120,
                    child: TextField(
                      key: const Key('account_currency'),
                      controller: _currency,
                      decoration: const InputDecoration(labelText: '货币'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.xl),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  TextButton(
                    onPressed: () => Navigator.pop(context),
                    child: const Text('取消'),
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  FilledButton(
                    key: const Key('account_submit'),
                    onPressed: _submit,
                    child: const Text('添加'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
