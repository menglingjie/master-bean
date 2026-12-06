import 'package:material_ui/material_ui.dart';
import 'package:master_bean_core/master_bean_core.dart';

import '../ledger_controller.dart';
import 'theme.dart';
import 'widgets/amount_text.dart';
import 'widgets/empty_state.dart';
import 'widgets/section_card.dart';

/// 交易页（UI-2026-12-06 §6.1）：收支概览卡 + 搜索 + 月份 chips + 按日分组列表。
///
/// 交互定稿：点行 = 编辑；行尾 ⋮ 菜单 = 编辑/删除。
class TransactionsPage extends StatelessWidget {
  final LedgerController controller;
  final String? month;
  final String query;
  final ValueChanged<String?> onMonthChanged;
  final ValueChanged<String> onQueryChanged;
  final void Function(TransactionEntry) onEdit;
  final void Function(TransactionEntry) onDelete;
  final VoidCallback onAdd;

  const TransactionsPage({
    super.key,
    required this.controller,
    required this.month,
    required this.query,
    required this.onMonthChanged,
    required this.onQueryChanged,
    required this.onEdit,
    required this.onDelete,
    required this.onAdd,
  });

  String get _emptyMessage => month != null || query.isNotEmpty
      ? '没有符合筛选条件的交易'
      : '还没有交易，点击右下角"记账"开始';

  @override
  Widget build(BuildContext context) {
    final names = {for (final a in controller.accounts) a.account: a.name};
    final txns = filterTransactions(controller, month, query);
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(
              AppSpacing.lg, AppSpacing.lg, AppSpacing.lg, AppSpacing.sm),
          child: _OverviewCard(controller: controller, month: month),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
          child: _SearchField(query: query, onChanged: onQueryChanged),
        ),
        const SizedBox(height: AppSpacing.md),
        _MonthChips(
          months: controller.txnMonths,
          month: month,
          onChanged: onMonthChanged,
        ),
        const SizedBox(height: AppSpacing.sm),
        Expanded(
          child: txns.isEmpty
              ? EmptyState(
                  icon: Icons.receipt_long_outlined,
                  message: _emptyMessage,
                  actionLabel: '记一笔',
                  onAction: onAdd,
                )
              : _GroupedList(
                  entries: txns,
                  names: names,
                  onEdit: onEdit,
                  onDelete: onDelete,
                ),
        ),
      ],
    );
  }
}

/// 月份 + 关键词过滤（沿用原有谓词，来源 ledger_home_page）。
List<TransactionEntry> filterTransactions(
  LedgerController controller,
  String? month,
  String query,
) {
  return controller.transactions.where((e) {
    final t = e.txn;
    if (month != null && !t.date.startsWith(month)) return false;
    if (query.isNotEmpty) {
      final hay =
          '${t.narration} ${t.payee ?? ''} ${t.postings.map((p) => p.account).join(' ')}'
              .toLowerCase();
      if (!hay.contains(query.toLowerCase())) return false;
    }
    return true;
  }).toList();
}

/// 某月/全部收支概览：支出、收入双栏 + 结余大数字。
class _OverviewCard extends StatelessWidget {
  final LedgerController controller;
  final String? month;

  const _OverviewCard({required this.controller, required this.month});

  @override
  Widget build(BuildContext context) {
    final summary = controller.summary(month: month);
    final colors = AppTheme.colorsOf(context);
    final theme = Theme.of(context);
    final netNegative = summary.net.values
        .any((v) => v.isNegative);
    final netTone =
        netNegative ? AmountTone.expense : AmountTone.income;

    Widget stat(String label, Map<String, Decimal> value, AmountTone tone) {
      return Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(label, style: theme.textTheme.bodySmall?.copyWith(color: colors.muted)),
            const SizedBox(height: AppSpacing.xs),
            AmountText.multi(
              value,
              tone: tone,
              showSign: true,
              style: AppText.amountMd(
                  tone == AmountTone.income ? colors.income : colors.expense),
            ),
          ],
        ),
      );
    }

    return SectionCard(
      title: Text(
        month == null ? '全部月份 · 收支概览' : '$month · 收支概览',
        style: theme.textTheme.titleMedium,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              stat('支出', summary.expense, AmountTone.expense),
              Container(
                width: 1,
                height: 36,
                margin: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
                color: colors.border,
              ),
              stat('收入', summary.income, AmountTone.income),
            ],
          ),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: AppSpacing.md),
            child: Divider(height: 1, color: colors.border),
          ),
          Row(
            children: [
              Text('结余',
                  style: theme.textTheme.bodySmall
                      ?.copyWith(color: colors.muted)),
              const Spacer(),
              AmountText.multi(
                summary.net,
                tone: netTone,
                showSign: true,
                style: AppText.amountLg(netNegative ? colors.expense : colors.income),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// 搜索框：摘要 / 收款方 / 账户。
class _SearchField extends StatefulWidget {
  final String query;
  final ValueChanged<String> onChanged;

  const _SearchField({required this.query, required this.onChanged});

  @override
  State<_SearchField> createState() => _SearchFieldState();
}

class _SearchFieldState extends State<_SearchField> {
  late final TextEditingController _controller =
      TextEditingController(text: widget.query);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _clear() {
    _controller.clear();
    widget.onChanged('');
    FocusScope.of(context).unfocus();
  }

  @override
  Widget build(BuildContext context) {
    return SectionCard(
      padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.md, vertical: AppSpacing.xs),
      child: TextField(
        key: const Key('txn_search'),
        controller: _controller,
        decoration: InputDecoration(
          hintText: '搜索摘要 / 收款方 / 账户',
          prefixIcon: const Icon(Icons.search),
          suffixIcon: _controller.text.isEmpty
              ? null
              : IconButton(
                  key: const Key('txn_search_clear'),
                  icon: const Icon(Icons.close, size: 18),
                  tooltip: '清空搜索',
                  onPressed: _clear,
                ),
          border: InputBorder.none,
          enabledBorder: InputBorder.none,
          focusedBorder: InputBorder.none,
          filled: false,
        ),
        onChanged: (q) {
          setState(() {}); // 刷新清除按钮显隐
          widget.onChanged(q.trim());
        },
      ),
    );
  }
}

/// 月份筛选：横滑 chips（替代手机端下拉）。
class _MonthChips extends StatelessWidget {
  final List<String> months;
  final String? month;
  final ValueChanged<String?> onChanged;

  const _MonthChips({
    required this.months,
    required this.month,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    if (months.isEmpty) return const SizedBox.shrink();
    final colors = AppTheme.colorsOf(context);
    final theme = Theme.of(context);
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
      child: ChipTheme(
        data: ChipThemeData(
          backgroundColor: colors.card,
          selectedColor: theme.colorScheme.primaryContainer,
          side: BorderSide(color: colors.border),
          labelStyle: theme.textTheme.labelLarge!,
          secondaryLabelStyle: theme.textTheme.labelLarge!.copyWith(
              color: theme.colorScheme.onPrimaryContainer,
              fontWeight: FontWeight.w600),
          showCheckmark: false,
          shape: const RoundedRectangleBorder(
              borderRadius: BorderRadius.all(Radius.circular(AppRadius.chip))),
          padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.md, vertical: AppSpacing.sm),
        ),
        child: Row(
          children: [
            ChoiceChip(
              key: const Key('txn_month_all'),
              label: const Text('全部月份'),
              selected: month == null,
              onSelected: (_) => onChanged(null),
            ),
            for (final m in months) ...[
              const SizedBox(width: AppSpacing.sm),
              ChoiceChip(
                key: Key('txn_month_$m'),
                label: Text(m),
                selected: month == m,
                onSelected: (v) => onChanged(v ? m : null),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// 按日分组的交易列表。
class _GroupedList extends StatelessWidget {
  final List<TransactionEntry> entries;
  final Map<String, String?> names;
  final void Function(TransactionEntry) onEdit;
  final void Function(TransactionEntry) onDelete;

  const _GroupedList({
    required this.entries,
    required this.names,
    required this.onEdit,
    required this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    // 按日期分组（Dart Map 保持插入顺序，entries 已按时间倒序）。
    final groups = <String, List<TransactionEntry>>{};
    for (final e in entries) {
      groups.putIfAbsent(e.txn.date, () => []).add(e);
    }
    // 平铺为「日期头 / 交易卡」序列，交给 ListView.builder。
    final items = <_ListItem>[
      for (final g in groups.entries) ...[
        _ListItem.header(g.key),
        for (final e in g.value) _ListItem.txn(e),
      ],
    ];
    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(
          AppSpacing.lg, AppSpacing.xs, AppSpacing.lg, 96),
      itemCount: items.length,
      itemBuilder: (context, index) {
        final item = items[index];
        if (item.isHeader) {
          return _DateGroupHeader(
              date: item.date!, count: groups[item.date]!.length);
        }
        return _TxnCard(
          entry: item.entry!,
          names: names,
          onEdit: onEdit,
          onDelete: onDelete,
        );
      },
    );
  }
}

/// 列表行：日期分组头 或 交易卡片。
class _ListItem {
  final String? date;
  final TransactionEntry? entry;

  const _ListItem.header(this.date) : entry = null;

  const _ListItem.txn(this.entry) : date = null;

  bool get isHeader => entry == null;
}

class _DateGroupHeader extends StatelessWidget {
  final String date;
  final int count;

  const _DateGroupHeader({required this.date, required this.count});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = AppTheme.colorsOf(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(
          AppSpacing.xs, AppSpacing.lg, AppSpacing.xs, AppSpacing.sm),
      child: Row(
        children: [
          Text(
            _dateLabel(date),
            style: theme.textTheme.labelLarge
                ?.copyWith(fontWeight: FontWeight.w600),
          ),
          const Spacer(),
          Text('$count 笔',
              style:
                  theme.textTheme.bodySmall?.copyWith(color: colors.muted)),
        ],
      ),
    );
  }
}

/// 单条交易：分类色点 + 摘要/账户 + 右对齐金额；点击编辑，⋮ 菜单删除。
class _TxnCard extends StatelessWidget {
  final TransactionEntry entry;
  final Map<String, String?> names;
  final void Function(TransactionEntry) onEdit;
  final void Function(TransactionEntry) onDelete;

  const _TxnCard({
    required this.entry,
    required this.names,
    required this.onEdit,
    required this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    final t = entry.txn;
    final theme = Theme.of(context);
    final colors = AppTheme.colorsOf(context);
    final title = t.payee == null || t.payee!.isEmpty
        ? (t.narration.isEmpty ? '（无摘要）' : t.narration)
        : '${t.payee} · ${t.narration}';
    final accounts =
        t.postings.map((p) => names[p.account] ?? p.account).join(' · ');

    // 主 posting 展示金额：支出/收入按语义色，其余中性。
    Posting? primary = _primaryPosting(t);
    Decimal? shown;
    AmountTone tone = AmountTone.neutral;
    String? currency;
    if (!entry.hasComplexPostings && primary?.amount != null) {
      final a = primary!.amount!;
      currency = a.currency;
      if (primary.account.startsWith('Expenses:')) {
        shown = a.number.abs;
        tone = AmountTone.expense;
      } else if (primary.account.startsWith('Income:')) {
        shown = a.number.abs;
        tone = AmountTone.income;
      } else {
        shown = a.number;
        tone = AmountTone.neutral;
      }
    }
    final dotColor = AppColors.categoryColor(
        primary?.account ??
            (t.postings.isNotEmpty ? t.postings.first.account : ''));

    return Container(
      margin: const EdgeInsets.only(bottom: AppSpacing.sm),
      decoration: BoxDecoration(
        color: colors.card,
        border: Border.all(color: colors.border),
        borderRadius: BorderRadius.circular(AppRadius.card),
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(AppRadius.card),
          onTap: () => onEdit(entry),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(AppSpacing.lg, AppSpacing.md,
                AppSpacing.sm, AppSpacing.md),
            child: Row(
              children: [
                Container(
                  width: 8,
                  height: 8,
                  margin: const EdgeInsets.only(right: AppSpacing.md),
                  decoration: BoxDecoration(color: dotColor, shape: BoxShape.circle),
                ),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.titleSmall),
                      if (accounts.isNotEmpty)
                        Text(accounts,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodySmall
                                ?.copyWith(color: colors.muted)),
                    ],
                  ),
                ),
                const SizedBox(width: AppSpacing.sm),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (shown != null)
                      AmountText(
                        shown,
                        currency: currency,
                        tone: tone,
                        showSign: tone != AmountTone.neutral,
                      ),
                    if (entry.hasComplexPostings)
                      Text('complex',
                          style: theme.textTheme.bodySmall
                              ?.copyWith(color: colors.muted)),
                    PopupMenuButton<String>(
                      key: Key('txn_more_${t.date}'),
                      tooltip: '更多操作',
                      padding: EdgeInsets.zero,
                      splashRadius: 18,
                      icon: const Icon(Icons.more_horiz, size: 18),
                      onSelected: (v) =>
                          v == 'edit' ? onEdit(entry) : onDelete(entry),
                      itemBuilder: (_) => [
                        const PopupMenuItem(
                          value: 'edit',
                          child: _MenuRow(Icons.edit_outlined, '编辑'),
                        ),
                        PopupMenuItem(
                          key: Key('txn_delete_${t.date}'),
                          value: 'delete',
                          child: _MenuRow(Icons.delete_outline, '删除',
                              color: theme.colorScheme.error),
                        ),
                      ],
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

class _MenuRow extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color? color;

  const _MenuRow(this.icon, this.label, {this.color});

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Icon(icon, size: 18, color: color),
        const SizedBox(width: AppSpacing.sm),
        Text(label, style: TextStyle(color: color)),
      ],
    );
  }
}

/// 主 posting：优先首个 Expenses/Income 账户，否则首个带金额的 posting。
Posting? _primaryPosting(Transaction t) {
  for (final p in t.postings) {
    if (p.account.startsWith('Expenses:') ||
        p.account.startsWith('Income:')) {
      return p;
    }
  }
  for (final p in t.postings) {
    if (p.amount != null) return p;
  }
  return null;
}

/// 日期分组头：`12月06日 周六`。
String _dateLabel(String date) {
  final d = DateTime.tryParse(date);
  if (d == null) return date;
  const weekdays = ['一', '二', '三', '四', '五', '六', '日'];
  final md = '${d.month.toString().padLeft(2, '0')}月'
      '${d.day.toString().padLeft(2, '0')}日';
  return '$md 周${weekdays[d.weekday - 1]}';
}